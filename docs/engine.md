# Afterword engine notes

`plugins/afterword.koplugin/afterword/games/chess/engine.lua` is one file of pure Lua for LuaJIT 2.1, the runtime
KOReader uses. It has no dependencies beyond LuaJIT's `bit` library; `ffi` is used for the
transposition table when available.

## Design

- **Board:** 10×12 mailbox (a1 = 21, h8 = 98) with off-board sentinels. Moves are packed into
  one integer: `from + to*128 + promo*16384 + special*131072`.
- **Make/unmake** keeps the Zobrist key (two 32-bit halves) and the PeSTO middlegame and
  endgame scores up to date, so evaluation is a single blend.
- **Search:** iterative deepening, aspiration windows, principal variation search,
  transposition table, check extension, null move (R = 3 + depth/6), reverse futility pruning,
  late move pruning, futility pruning, late move reductions (log formula), internal iterative
  reduction, killer moves and history, mate-distance pruning, repetition and fifty-move draws.
- **Quiescence:** captures and queen promotions, MVV-LVA order, delta pruning, and skipping
  captures that look losing (a more valuable piece taking onto a defended square).
- **Evaluation:** PeSTO tapered piece-square tables, bishop pair, tempo, and scaling toward a
  draw when the side ahead has no pawns and too little material to win.
- **UI integration:** `think{ yield = fn }` calls `fn` every 1,024 nodes, so KOReader can run
  the search inside a coroutine and hand control back to the screen between slices.
  `stop()` ends a search cleanly.

## Correctness

`tests/test_perft.lua` counts leaf nodes for the six standard positions from the
Chess Programming Wiki's perft results: 26 depths, 16.5 million positions, all exact. It
also plays 200 random games and checks after every move that the incrementally kept key and
scores match a fresh setup from the same FEN.

`tests/test_san.lua` checks notation: castling, captures, en passant, promotion with check,
mate, and file/rank disambiguation.

## Strength

Measured with `tools/engine/match.py`: 40 games per row, openings played from both sides,
real clocks, Stockfish 19 with `UCI_LimitStrength` (anchored to CCRL Blitz ratings, 1320–3190)
on an Apple M4 Pro.

| Opponent | Afterword's time | Result | Estimate |
|---|---|---|---|
| Stockfish 2000 | 10+0.1 clock | +29 =5 −6 | ~2230 |
| Stockfish 2400 | 10+0.1 clock | +12 =6 −22 | ~2310 |
| Stockfish 2000 | 200 ms a move | +27 =3 −10 | ~2160 |
| Stockfish 2200 | 200 ms a move, after the JIT fix | +25 =10 −5 | ~2390 |

Caveats:
- 40 games give an uncertainty of roughly ±100–150 Elo per row.
- Stockfish's limited mode is a calibration, not a rated opponent.
- "200 ms a move" stands in for 3 s on the Kobo, assuming the Kobo is about 15× slower than
  the M4. On a Libra 2 the hard level (3 s target) takes about 3–4 s a move in practice.
- The first two rows were measured before the JIT fix below, so they understate the current engine.

## Things that mattered, and one that didn't

- **LuaJIT's trace cache.** The search outgrew LuaJIT's default limit of 1,000 traces, which
  flushed and recompiled constantly. `jit.opt.start("maxtrace=4000", "maxmcode=8192")`
  raised speed from 477k to 1.1M nodes per second, 2.3× for two lines.
- **Extra evaluation did not pay.** Passed, isolated and doubled pawns (cached by a pawn hash)
  plus a king pawn shield cost 25% of search speed and lost an A/B match against the plain
  PeSTO version, −38 Elo (95% interval −99 to +20, 100 games). PeSTO's tables already capture
  much of this, so it was removed.
