-- Xiangqi engine checks: perft node counts, the rules a beginner trips over,
-- notation, draws, and a make/unmake consistency check.
-- Usage: luajit tests/test_xiangqi.lua   (prints "xiangqi: ok", exits 1 on any failure)
--
-- Every perft number below was computed independently with Fairy-Stockfish (pyffish 0.0.90,
-- variant "xiangqi") by walking legal_moves/get_fen in Python. Its legal move lists also
-- matched this engine's in 75,198 positions from 400 random games.
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local E = require("afterword/games/xiangqi/engine")

local failed = 0
local function check(name, ok, detail)
    if not ok then
        failed = failed + 1
        print("FAIL " .. name .. (detail and (": " .. tostring(detail)) or ""))
    end
end

---------------------------------------------------------------------------
-- Perft
---------------------------------------------------------------------------
local cases = {
    { "start", E.STARTPOS, { 44, 1920, 79666, 3290240 } },
    { "midgame", "r2a1abn1/4k2c1/2n1br3/p1p1p1p2/8p/P2cP4/2P2CP1P/N5NCB/6R2/R1BAKA3 w - - 30 16",
      { 43, 1771, 75935, 3172150 } },
    { "open", "1nrak1b1r/4a4/b4c3/p1p1P3n/6p2/4C1c1p/PRP3P1P/2N3R1B/3C5/2BAKA1N1 w - - 47 31",
      { 59, 2035, 113393, 3841484 } },
    { "late", "3a1a1n1/2r2k3/4bnc2/1C7/8R/1pP1p1p1P/9/rN2B4/4K4/R2A1A2N w - - 2 46",
      { 41, 1618, 64066, 2570255 } },
    { "in check", "2ra2b2/cC1n1k1r1/5a1cn/P5p2/2b5p/2p6/RCPp2P1P/N3B3R/N8/2BAKA3 b - - 19 30",
      { 9, 310, 11082, 383871 } },
    { "check 2", "r1bRkar2/9/2n5b/2p3p1p/1n2p2C1/4Pc3/2P3PcC/4BR3/3K5/1N1A1AB2 b - - 0 29",
      { 2, 76, 3433, 128487 } },
    { "one file", "3k5/4a4/4c4/9/4C4/9/9/4R4/9/4K4 w - - 0 1", { 8, 122, 2139, 37797, 1046500 } },
}

local t0 = os.clock()
local total = 0
for _, c in ipairs(cases) do
    E.set_fen(c[2])
    for d, want in ipairs(c[3]) do
        local got = E.perft(d)
        total = total + got
        check(string.format("perft %s depth %d", c[1], d), got == want, "got " .. got .. ", want " .. want)
    end
end
local dt = os.clock() - t0
print(string.format("perft: %d nodes in %.2fs (%.0f nodes/s)", total, dt, total / dt))

---------------------------------------------------------------------------
-- Rules
---------------------------------------------------------------------------
local function movesFrom(fen, from)
    E.set_fen(fen)
    local out = {}
    for _, m in ipairs(E.legal_moves()) do
        if m:sub(1, #from) == from and not m:sub(#from + 1, #from + 1):match("%d") then
            out[#out + 1] = m:sub(#from + 1)
        end
    end
    table.sort(out)
    return table.concat(out, " ")
end
local function expect(name, fen, from, want)
    local got = movesFrom(fen, from)
    check(name, got == want, "got [" .. got .. "], want [" .. want .. "]")
end

-- Flying general: the red general may not step onto the black general's open file...
expect("flying general: no facing", "3k5/9/9/9/9/9/9/9/9/4K4 w - - 0 1", "e1", "e2 f1")
-- ...and the only piece between the generals is pinned.
expect("flying general: pinned horse", "4k4/9/9/9/4N4/9/9/9/9/4K4 w - - 0 1", "e6", "")
expect("flying general: general beside", "4k4/9/9/9/4N4/9/9/9/9/4K4 w - - 0 1", "e1", "d1 e2 f1")

-- Cannon: moves like a chariot, captures only by jumping exactly one piece (the screen).
local cannon = "9/1r7/9/1p7/9/9/9/1C2n4/9/9 w - - 0 1"
expect("cannon screens", cannon, "b3", "a3 b1 b2 b4 b5 b6 b9 c3 d3")
-- Two pieces in between: the first is the screen, the chariot behind the second is safe.
expect("cannon needs exactly one screen", "9/1r7/1p7/1p7/9/9/9/1C7/9/9 w - - 0 1", "b3",
    "a3 b1 b2 b4 b5 b6 b8 c3 d3 e3 f3 g3 h3 i3")

-- Horse: blocked by a piece on its leg.
expect("horse leg", "9/9/9/9/4P4/4N4/2r6/9/9/9 w - - 0 1", "e5", "c4 c6 d3 f3 g4 g6")
expect("horse free", "9/9/9/9/9/4N4/9/9/9/9 w - - 0 1", "e5", "c4 c6 d3 d7 f3 f7 g4 g6")

-- Elephant: blocked at the eye, never crosses the river.
expect("elephant eye", "9/9/9/9/9/2n6/5N3/4B4/9/9 w - - 0 1", "e3", "c1 c5 g1")
expect("elephant river", "9/9/9/9/9/2B6/9/9/9/9 w - - 0 1", "c5", "a3 e3")
expect("black elephant river", "9/9/9/9/2b6/9/9/9/9/9 b - - 0 1", "c6", "a8 e8")

-- Advisors and generals stay in the palace.
expect("advisor palace corner", "9/9/9/9/9/9/9/9/9/3A5 w - - 0 1", "d1", "e2")
expect("advisor centre", "9/9/9/9/9/9/9/9/4A4/9 w - - 0 1", "e2", "d1 d3 f1 f3")
expect("general palace", "9/9/9/9/9/9/9/5K3/9/9 w - - 0 1", "f3", "e3 f2")

-- Soldiers: forward only before the river, sideways too after it, never back.
expect("soldier before river", "9/9/9/9/9/9/2P6/9/9/9 w - - 0 1", "c4", "c5")
expect("soldier after river", "9/9/9/9/6P2/9/9/9/9/9 w - - 0 1", "g6", "f6 g7 h6")
expect("soldier last rank", "6P2/9/9/9/9/9/9/9/9/9 w - - 0 1", "g10", "f10 h10")
expect("black soldier after river", "9/9/9/9/9/2p6/9/9/9/9 b - - 0 1", "c5", "b5 c4 d5")

-- In check, only moves that end the check: move away, block, or capture.
expect("check: chariot captures", "5k3/9/9/R3r4/9/9/9/2N4C1/9/4K4 w - - 0 1", "a7", "e7")
expect("check: horse blocks", "5k3/9/9/R3r4/9/9/9/2N4C1/9/4K4 w - - 0 1", "c3", "e2 e4")
expect("check: general steps aside, not into the open file", "5k3/9/9/R3r4/9/9/9/2N4C1/9/4K4 w - - 0 1",
    "e1", "d1")

-- No legal moves loses, check or not.
E.set_fen("3k5/R8/9/9/9/9/9/9/9/4K4 b - - 0 1")
check("stalemate: no moves", #E.legal_moves() == 0)
check("stalemate: not in check", not E.in_check())
check("stalemate: status", E.status() == "stalemate", E.status())
local mv, sc = E.think{ depth = 3 }
check("stalemate: no move and a lost score", mv == nil and sc <= -30000, tostring(mv) .. " " .. tostring(sc))

-- Mate in one, and the engine finds it.
E.new_game()
E.set_fen("3k5/R8/9/9/9/9/9/9/9/1R2K4 w - - 0 1")
mv = E.think{ depth = 3 }
check("engine mates in one", mv == "b1b10", mv)
E.play("b1b10")
check("checkmate status", E.status() == "checkmate", E.status())
check("checked general", select(1, E.checked_general()) == 3)

-- Against a lone general the engine finds the win (mate, or leaving it no moves).
E.new_game()
E.set_fen("3k5/9/9/9/9/9/9/9/R8/4K4 w - - 0 1")
mv = E.think{ depth = 3 }
E.play(mv)
local st = E.status()
check("engine finds mate or stalemate", st == "stalemate" or st == "checkmate", mv .. " " .. tostring(st))

-- Threefold repetition is a draw.
E.new_game()
for _ = 1, 2 do
    for _, m in ipairs({ "b1c3", "b10c8", "c3b1", "c8b10" }) do E.play(m) end
end
check("repetition", E.status() == "repetition", E.status())

-- Only advisors and elephants left: nobody can mate.
E.set_fen("4k4/4a4/9/9/9/9/9/9/4A4/2B1K4 w - - 0 1")
check("insufficient material", E.status() == "insufficient", E.status())

---------------------------------------------------------------------------
-- WXF notation: letter, start file (1-9 from the mover's right), + forward / - back /
-- = sideways, then points moved (straight) or file reached (sideways, and A E H).
---------------------------------------------------------------------------
local function nota(fen, move, want)
    E.set_fen(fen)
    local got = E.notation(move)
    check("notation " .. move, got == want, "got " .. got .. ", want " .. want)
end
-- Red from the start: red's right is the i-file, so i = 1 ... a = 9.
nota(E.STARTPOS, "h3e3", "C2=5")      -- sideways: cannon from file 2 to file 5
nota(E.STARTPOS, "b1c3", "H8+7")      -- horse: file reached, not points
nota(E.STARTPOS, "a1a2", "R9+1")      -- straight advance: one point
nota(E.STARTPOS, "a1a3", "R9+2")
nota(E.STARTPOS, "g4g5", "P3+1")
nota(E.STARTPOS, "c1e3", "E7+5")      -- elephant: file reached
nota(E.STARTPOS, "f1e2", "A4+5")      -- advisor: file reached
nota(E.STARTPOS, "e1e2", "K5+1")
nota(E.STARTPOS, "b3b10", "C8+7")     -- cannon capture straight up the file: 7 points
-- Black from the start: black's right is the a-file, so a = 1 ... i = 9.
local black = "rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR b - - 0 1"
nota(black, "h10g8", "H8+7")
nota(black, "b8e8", "C2=5")
nota(black, "i10i9", "R9+1")
-- Retreats.
nota("9/9/9/9/9/9/9/9/4A4/9 w - - 0 1", "e2d1", "A5-6")
nota("9/9/9/9/9/2B6/9/9/9/9 w - - 0 1", "c5a3", "E7-9")
nota("9/9/9/9/9/4N4/9/9/9/9 w - - 0 1", "e5d3", "H5-6")
nota("9/9/9/9/9/9/9/5K3/9/9 w - - 0 1", "f3f2", "K4-1")
-- Two chariots on one file (a5 front, a3 rear): "+" or "-" before the letter replaces the file.
local twoR = "3k5/9/9/9/9/R8/9/R8/9/4K4 w - - 0 1"
nota(twoR, "a5a6", "+R+1")
nota(twoR, "a5f5", "+R=4")
nota(twoR, "a3a2", "-R-1")
nota(twoR, "a3b3", "-R=8")
-- For black the front chariot is the one nearer red's side (a3).
local twoRb = "4k4/9/9/9/9/r8/9/r8/9/3K5 b - - 0 1"
nota(twoRb, "a3a2", "+R+1")
nota(twoRb, "a5a6", "-R-1")
-- Two horses on one file: the marker, then the file reached.
nota("3k5/9/9/9/9/2N6/9/2N6/9/4K4 w - - 0 1", "c5d7", "+H+6")
nota("3k5/9/9/9/9/2N6/9/2N6/9/4K4 w - - 0 1", "c3b1", "-H-8")
-- Advisors and elephants on one file keep the file number: the direction tells them apart.
nota("9/9/9/9/9/9/9/3A5/9/3AK4 w - - 0 1", "d3e2", "A6-5")
nota("9/9/9/9/9/9/9/3A5/9/3AK4 w - - 0 1", "d1e2", "A6+5")
-- Three soldiers on one file are numbered from the front.
local threeP = "4k4/9/9/4P4/4P4/4P4/9/9/9/3K5 w - - 0 1"
nota(threeP, "e7e8", "1P+1")
nota(threeP, "e6d6", "2P=6")

---------------------------------------------------------------------------
-- Make/unmake consistency: after every move the incremental hash and score must equal a
-- fresh set_fen of the same position, and undo must restore the position.
---------------------------------------------------------------------------
math.randomseed(1)
local mismatches = 0
for game = 1, 200 do
    E.set_fen((game % 2 == 0) and E.STARTPOS or cases[2][2])
    for _ = 1, 150 do
        local moves = E.legal_moves()
        if #moves == 0 then break end
        local before = E.get_fen()
        local m = moves[math.random(#moves)]
        E.play(m)
        E.undo()
        if E.get_fen() ~= before then mismatches = mismatches + 1 end
        E.play(m)
        local a = { E.debug_state() }
        local fen = E.get_fen()
        E.set_fen(fen)
        local b = { E.debug_state() }
        for i = 1, #a do if a[i] ~= b[i] then mismatches = mismatches + 1; break end end
        if E.get_fen() ~= fen then mismatches = mismatches + 1 end
    end
end
check("make/unmake consistency (200 random games)", mismatches == 0, mismatches .. " mismatches")

-- A timed search returns a legal move.
E.new_game()
local best, _, nodes, depth = E.think{ movetime = 200 }
local legal = false
for _, m in ipairs(E.legal_moves()) do if m == best then legal = true end end
check("timed search returns a legal move", legal, best)
print(string.format("search: %s after %d nodes, depth %d", tostring(best), nodes, depth))
E.new_game()
best = E.think{ depth = 3, random = 30 }
check("easy search returns a move", best ~= nil)

---------------------------------------------------------------------------
-- Lessons: every position loads, the focus piece can move, and the task can be solved.
---------------------------------------------------------------------------
local Lessons = require("afterword/games/xiangqi/lessons")
for i, l in ipairs(Lessons) do
    local name = "lesson " .. i .. " (" .. l.title .. ")"
    E.set_fen(l.fen)
    check(name .. " fen round-trip", E.get_fen():match("^%S+") == l.fen:match("^%S+"), E.get_fen())
    local moves = E.legal_moves()
    check(name .. " has moves", #moves > 0)
    local solvable = false
    for _, m in ipairs(moves) do
        local focus_ok = not l.focus or (m:sub(1, #l.focus) == l.focus and not m:sub(#l.focus + 1, #l.focus + 1):match("%d"))
        if l.goal.to then
            local _c1, _r1, c2, r2 = E.parse(m)
            if focus_ok and ("abcdefghi"):sub(c2 + 1, c2 + 1) .. (r2 + 1) == l.goal.to then solvable = true end
        elseif l.goal.mate then
            E.play(m)
            if E.status() == "checkmate" then solvable = true end
            E.undo()
        elseif focus_ok then
            solvable = true
        end
    end
    check(name .. " solvable", solvable)
end
-- The flying-general lesson: d1 must not be offered.
E.set_fen(Lessons[9].fen)
check("lesson 9 forbids d1", movesFrom(Lessons[9].fen, "e1") == "e2 f1", movesFrom(Lessons[9].fen, "e1"))

if failed > 0 then
    print(string.format("xiangqi: %d FAILED", failed))
    os.exit(1)
end
print("xiangqi: ok")
