"""Play Afterword against Stockfish's strength-limited mode and estimate Elo.

Usage: python match.py --elo 2000 --games 40 --tc 10+0.1 [--concurrency 8] [--afterword-time-factor 1.0]

Each opening is played twice with colors swapped. Clocks are real: a side that runs out of
time loses. --afterword-time-factor < 1 shrinks the clock Afterword sees and uses, to imitate a
slower device.
"""
import argparse
import math
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor

import chess
import chess.engine

HERE = os.path.dirname(os.path.abspath(__file__))
AFTERWORD = ["luajit", os.path.join(HERE, "uci.lua")]

OPENINGS = [
    "e2e4 e7e5 g1f3 b8c6 f1b5 a7a6",
    "e2e4 e7e5 g1f3 b8c6 f1c4 f8c5",
    "e2e4 c7c5 g1f3 d7d6 d2d4 c5d4 f3d4 g8f6",
    "e2e4 c7c5 b1c3 b8c6 g2g3",
    "e2e4 e7e6 d2d4 d7d5 b1c3 g8f6",
    "e2e4 c7c6 d2d4 d7d5 e4e5 c8f5",
    "e2e4 d7d6 d2d4 g8f6 b1c3 g7g6",
    "d2d4 d7d5 c2c4 e7e6 b1c3 g8f6",
    "d2d4 d7d5 c2c4 c7c6 g1f3 g8f6",
    "d2d4 g8f6 c2c4 g7g6 b1c3 f8g7 e2e4 d7d6",
    "d2d4 g8f6 c2c4 e7e6 b1c3 f8b4",
    "d2d4 g8f6 c2c4 e7e6 g1f3 b7b6",
    "c2c4 e7e5 b1c3 g8f6 g2g3",
    "g1f3 d7d5 g2g3 g8f6 f1g2",
    "d2d4 f7f5 g2g3 g8f6 f1g2",
    "e2e4 g8f6 e4e5 f6d5 d2d4 d7d6",
    "c2c4 c7c5 g1f3 b8c6 b1c3",
    "e2e4 d7d5 e4d5 d8d5 b1c3 d5a5",
    "d2d4 d7d5 c1f4 g8f6 e2e3",
    "e2e4 e7e5 f2f4 e5f4 g1f3",
]


def play_game(game_no, opening, afterword_white, args):
    base, inc = args.tc.split("+")
    base, inc = float(base), float(inc)
    board = chess.Board()
    for mv in opening.split():
        board.push_uci(mv)
    afterword = chess.engine.SimpleEngine.popen_uci(AFTERWORD)
    if args.opponent:
        sf = chess.engine.SimpleEngine.popen_uci(args.opponent.split())
    else:
        sf = chess.engine.SimpleEngine.popen_uci("stockfish")
        sf.configure({"Threads": 1, "Hash": 16, "UCI_LimitStrength": True, "UCI_Elo": args.elo})
    clocks = {chess.WHITE: base, chess.BLACK: base}
    afterword_color = chess.WHITE if afterword_white else chess.BLACK
    result = None
    try:
        while not board.is_game_over(claim_draw=True):
            if board.ply() > 400:
                result = "1/2-1/2"
                break
            mover = board.turn
            is_afterword = mover == afterword_color
            f = args.afterword_time_factor if is_afterword else 1.0
            limit = chess.engine.Limit(
                white_clock=clocks[chess.WHITE] * (f if afterword_color == chess.WHITE else 1.0),
                black_clock=clocks[chess.BLACK] * (f if afterword_color == chess.BLACK else 1.0),
                white_inc=inc * (f if afterword_color == chess.WHITE else 1.0),
                black_inc=inc * (f if afterword_color == chess.BLACK else 1.0),
            )
            if is_afterword and args.afterword_movetime:
                limit = chess.engine.Limit(time=args.afterword_movetime / 1000)
            t0 = time.monotonic()
            res = (afterword if is_afterword else sf).play(board, limit)
            used = (time.monotonic() - t0) / f
            if is_afterword and args.afterword_movetime:
                used = 0
            clocks[mover] -= used
            if clocks[mover] < 0:
                result = "0-1" if mover == chess.WHITE else "1-0"
                print(f"game {game_no}: {'Afterword' if is_afterword else 'Stockfish'} lost on time", flush=True)
                break
            clocks[mover] += inc
            board.push(res.move)
        if result is None:
            result = board.result(claim_draw=True)
    finally:
        afterword.quit()
        sf.quit()
    if result == "1/2-1/2":
        score = 0.5
    else:
        score = 1.0 if (result == "1-0") == afterword_white else 0.0
    return game_no, score, result, board.ply()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--elo", type=int, default=2000)
    ap.add_argument("--games", type=int, default=40)
    ap.add_argument("--tc", default="10+0.1")
    ap.add_argument("--concurrency", type=int, default=8)
    ap.add_argument("--afterword-time-factor", type=float, default=1.0)
    ap.add_argument("--afterword-movetime", type=int, default=0,
                    help="fixed ms per move for Afterword (no clock), e.g. to imitate the Kobo")
    ap.add_argument("--opponent", default="",
                    help="UCI command for another opponent instead of Stockfish (--elo is then its label)")
    args = ap.parse_args()

    jobs = []
    for i in range(args.games):
        opening = OPENINGS[(i // 2) % len(OPENINGS)]
        jobs.append((i + 1, opening, i % 2 == 0))
    scores = []
    with ThreadPoolExecutor(args.concurrency) as pool:
        for game_no, score, result, plies in pool.map(lambda j: play_game(*j, args), jobs):
            scores.append(score)
            print(f"game {game_no}: {result} ({plies} plies), Afterword scored {score}", flush=True)
    n = len(scores)
    w, d = scores.count(1.0), scores.count(0.5)
    l = n - w - d
    p = sum(scores) / n
    if 0 < p < 1:
        diff = -400 * math.log10(1 / p - 1)
        # Standard error of the score, then a 95% interval mapped to Elo.
        var = sum((s - p) ** 2 for s in scores) / n
        se = math.sqrt(var / n)
        lo, hi = max(p - 1.96 * se, 1e-3), min(p + 1.96 * se, 1 - 1e-3)
        elo_lo, elo_hi = -400 * math.log10(1 / lo - 1), -400 * math.log10(1 / hi - 1)
        afterword_tc = f"{args.afterword_movetime} ms/move" if args.afterword_movetime else f"time x{args.afterword_time_factor}"
        print(f"\nvs Stockfish UCI_Elo {args.elo} at {args.tc} (Afterword {afterword_tc}): "
              f"+{w} ={d} -{l}  score {p:.3f}  Elo diff {diff:+.0f} [{elo_lo:+.0f}, {elo_hi:+.0f}]  "
              f"=> Afterword ~{args.elo + diff:.0f}")
    else:
        print(f"\nvs Stockfish UCI_Elo {args.elo} at {args.tc}: +{w} ={d} -{l}  score {p:.3f} (no Elo estimate)")


if __name__ == "__main__":
    sys.exit(main())
