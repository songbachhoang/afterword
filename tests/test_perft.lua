-- Move-generation check: perft node counts against the standard reference positions
-- (chessprogramming.org "Perft Results"), plus a make/unmake consistency check.
-- Usage: luajit tests/test_perft.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/carta.koplugin/?.lua;" .. package.path
local E = require("carta_engine")

local cases = {
    { "start", E.STARTPOS, { 20, 400, 8902, 197281, 4865609 } },
    { "kiwipete", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
      { 48, 2039, 97862, 4085603 } },
    { "pos3", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", { 14, 191, 2812, 43238, 674624 } },
    { "pos4", "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1",
      { 6, 264, 9467, 422333 } },
    { "pos5", "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", { 44, 1486, 62379, 2103487 } },
    { "pos6", "r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10",
      { 46, 2079, 89890, 3894594 } },
}

local failed = 0
local t0 = os.clock()
local total = 0
for _, c in ipairs(cases) do
    E.set_fen(c[2])
    for d, want in ipairs(c[3]) do
        local got = E.perft(d)
        total = total + got
        local ok = got == want
        if not ok then failed = failed + 1 end
        print(string.format("%-9s depth %d  %9d  %s", c[1], d, got, ok and "ok" or ("FAIL, want " .. want)))
    end
end
local dt = os.clock() - t0
print(string.format("perft: %d nodes in %.2fs (%.0f nodes/s)", total, dt, total / dt))

-- Random games: after every move, the incremental hash/eval must equal a fresh set_fen.
math.randomseed(1)
local mismatches = 0
for game = 1, 200 do
    E.set_fen((game % 2 == 0) and E.STARTPOS or cases[2][2])
    for ply = 1, 120 do
        local moves = E.legal_moves()
        if #moves == 0 then break end
        E.play(moves[math.random(#moves)])
        local a = { E.debug_state() }
        local fen = E.get_fen()
        local saved = {}
        -- Recompute from the FEN, compare, then continue from the recomputed position.
        E.set_fen(fen)
        local b = { E.debug_state() }
        for i = 1, #a do if a[i] ~= b[i] then mismatches = mismatches + 1; print("mismatch", game, ply, fen, i) break end end
        if E.get_fen() ~= fen then mismatches = mismatches + 1; print("fen round-trip", fen, E.get_fen()) end
    end
end
print("consistency: " .. ((mismatches == 0) and "ok (200 random games)" or (mismatches .. " mismatches")))
if failed > 0 or mismatches > 0 then os.exit(1) end
