-- luacheck: no max line length
-- Gomoku rules and computer player: wins in all four directions, no blocked fives, the
-- computer takes a five and blocks fours, and how long each level takes per move.
-- Usage: luajit tests/test_caro.lua          (add "selfplay" for a few games between levels)
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local AI = require("afterword/games/caro/ai")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-58s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end

-- A game from black and white stones given by name; black moves first, so the counts must
-- allow it (black = white or white + 1). `last` (a name) is played last, when given.
local function position(black, white, opts, last)
    local g = AI.newGame(opts)
    local b, w = {}, {}
    for s in black:gmatch("%S+") do if s ~= last then table.insert(b, s) end end
    for s in white:gmatch("%S+") do if s ~= last then table.insert(w, s) end end
    local i = 1
    while i <= #b or i <= #w do
        if b[i] then assert(g:play(AI.parse(b[i])), "bad black " .. b[i]) end
        if w[i] then assert(g:play(AI.parse(w[i])), "bad white " .. w[i]) end
        i = i + 1
    end
    if last then assert(g:play(AI.parse(last)), "bad last " .. last) end
    return g
end

local function winner(g) return g.winner end

-- Five in a row in each direction; black plays the fifth stone last.
check("horizontal five wins", winner(position("d5 e5 f5 g5 h5", "d9 e9 f9 j2", nil, "h5")), AI.BLACK)
check("vertical five wins", winner(position("c3 c4 c5 c6 c7", "k9 k10 k11 a1", nil, "c5")), AI.BLACK)
check("diagonal five wins", winner(position("e5 f6 g7 h8 i9", "a2 a4 a6 a8", nil, "e5")), AI.BLACK)
check("anti-diagonal five wins", winner(position("k3 j4 i5 h6 g7", "a2 a4 a6 a8", nil, "i5")), AI.BLACK)
check("white can win too", winner(position("a1 a3 a5 a7 o15", "f10 g10 h10 i10 j10", nil, "j10")), AI.WHITE)
check("four is not a win", winner(position("d5 e5 f5 g5", "d9 e9 f9", nil, "g5")), nil)
check("broken five is not a win", winner(position("d5 e5 f5 h5 i5", "d9 e9 f9 j2", nil, "i5")), nil)
check("five along the board edge wins", winner(position("a1 a2 a3 a4 a5", "c9 d9 e9 f9", nil, "a5")), AI.BLACK)
check("overline (six) wins", winner(position("d5 e5 f5 h5 i5 g5", "d9 e9 f9 j2 k2", nil, "g5")), AI.BLACK)
local wl = position("e5 f6 g7 h8 i9", "a2 a4 a6 a8", nil, "g7").winLine
check("winning line has the five points", wl and #wl, 5)
check("winning line runs end to end", wl and (AI.name(wl[1]) .. "-" .. AI.name(wl[5])), "e5-i9")

-- No blocked fives: blocked by the opponent at both ends.
local B2 = { block2 = true }
check("no blocked fives: blocked both ends does not win",
    winner(position("d5 e5 f5 g5 h5", "c5 i5 a1 a3", B2, "h5")), nil)
check("same line wins without the rule", winner(position("d5 e5 f5 g5 h5", "c5 i5 a1 a3", nil, "h5")), AI.BLACK)
check("no blocked fives: blocked one end wins", winner(position("d5 e5 f5 g5 h5", "c5 a1 a3 a5", B2, "h5")), AI.BLACK)
check("no blocked fives: edge + block wins (edge is no block)",
    winner(position("a5 b5 c5 d5 e5", "f5 k1 k3 k6", B2, "c5")), AI.BLACK)
check("no blocked fives: diagonal blocked both ends",
    winner(position("e5 f6 g7 h8 i9", "d4 j10 a1 a3", B2, "g7")), nil)
check("no blocked fives: overline blocked both ends does not win",
    winner(position("d5 e5 f5 g5 h5 i5", "c5 j5 a1 a3 a5", B2, "f5")), nil)
local g = position("d5 e5 f5 g5", "c5 a1 a3", B2)
check("no blocked fives: four blocked on one side still threatens", #AI.fivePoints(g, AI.BLACK), 1)
g = position("d5 e5 f5 g5", "c5 i5 a1 a3", B2)
check("no blocked fives: four with no winning end is dead", #AI.fivePoints(g, AI.BLACK), 0)
check("the same four is live without the rule", #AI.fivePoints(position("d5 e5 f5 g5", "c5 i5 a1 a3"), AI.BLACK), 1)

-- Shapes.
local S = AI.SHAPE
g = position("f8 g8 h8", "a1 a3")
check("shape: open three", AI.shape(g.board, AI.parse("g8"), 1, AI.BLACK), S.OPEN3)
g = position("f8 g8 h8", "e8 a3")
check("shape: closed three", AI.shape(g.board, AI.parse("g8"), 1, AI.BLACK), S.THREE)
g = position("f8 g8 i8", "a1 a3")
check("shape: split three is open", AI.shape(g.board, AI.parse("g8"), 1, AI.BLACK), S.OPEN3)
g = position("f8 g8 h8 i8", "a1 a3 a5")
check("shape: open four", AI.shape(g.board, AI.parse("g8"), 1, AI.BLACK), S.OPEN4)

-- The computer: takes a five, blocks fours, prefers its own five to blocking.
local function think(game, level) return AI.name(AI.think(game, { level = level, random = function() return 0.99 end })) end
for level = 1, 3 do
    local L = ({ "easy", "medium", "hard" })[level]
    -- White to move with four in a row (closed at one end); black also has an open three.
    g = position("e7 f7 g7 c10 a1", "d10 e10 f10 g10")
    local pick = think(g, level)
    check(L .. ": takes a five", pick, "h10")
    -- White to move; black has an open four: block one end.
    g = position("e7 f7 g7 h7 a15", "d10 e10 a1 c1")
    pick = think(g, level)
    check(L .. ": blocks an open four", pick == "d7" or pick == "i7", true)
    -- Black has a closed four: the only block.
    g = position("e7 f7 g7 h7 a15", "d7 d10 e10 a1")
    check(L .. ": blocks a closed four", think(g, level), "i7")
    -- Both sides have a four; white to move wins instead of blocking.
    g = position("e7 f7 g7 h7 a15 c10", "d7 d10 e10 f10 g10")
    check(L .. ": wins rather than blocks", think(g, level), "h10")
end
-- Medium and hard stop an open three (or win first).
for level = 2, 3 do
    g = position("f8 g8 h8 c2", "g9 h10 a15")
    local pick = think(g, level)
    check(({ "", "medium", "hard" })[level] .. ": blocks an open three",
        pick == "e8" or pick == "i8" or pick == "d8" or pick == "j8", true)
end
-- Hard finds a win by continuous fours: white to move with two crossing threes.
g = position("a1 a3 a5 a7 c1 c3 c5", "g7 g8 g9 h6 i6 j6")
local pick = think(g, 3)
g:play(AI.parse(pick))
check("hard: makes an unstoppable four (" .. pick .. ")", #AI.fivePoints(g, AI.WHITE) >= 2, true)
-- No blocked fives: a dead four needs no block. Black: c5 blocked by white at b5 and h5 ...
g = position("c5 d5 e5 f5 a15", "b5 h5 k10 k11", B2)
check("no blocked fives: black's four has no live point", #AI.fivePoints(g, AI.BLACK), 0)
check("no blocked fives: hard does not block the dead point g5", think(g, 3) ~= "g5", true)

-- Time per move: each level plays a whole game against itself from the same opening.
local function clock() return os.clock() end
print("")
local hard_worst = 0
for level = 1, 3 do
    math.randomseed(3)
    local game = position("h8 i9 g9", "i8 g8")
    local total, worst, n = 0, 0, 0
    while not game.winner do
        local t0 = clock()
        local m = AI.think(game, { level = level, now = clock })
        local dt = clock() - t0
        total, n = total + dt, n + 1
        if dt > worst then worst = dt end
        if not m then break end
        game:play(m)
    end
    if level == 3 then hard_worst = worst end
    print(string.format("time per move, %-6s %3d moves  avg %6.1f ms  worst %6.1f ms  (Kobo at ~15x: worst %.1f s)",
        ({ "easy", "medium", "hard" })[level], n, total / n * 1000, worst * 1000, worst * 15))
end
-- Loose, since other work may share the CPU; on the Kobo the 2 s budget is the real cap.
-- Shared CI machines are too slow and noisy for a speed limit, so there it is only printed.
if os.getenv("CI") then
    print(string.format("hard: slowest move %.0f ms (speed not checked on CI)", hard_worst * 1000))
else
    check("hard: slowest move under 400 ms here", hard_worst < 0.4, true)
end
local busy = position("h8 i9 g9 j8 g7 f6 k10", "i8 g8 h9 h7 j10 e5")
local start = clock()
local budget_move = AI.think(busy, { level = 3, now = clock, budget = 0.005 })
check("hard: stops deepening at its time budget", budget_move ~= nil and clock() - start < 0.1, true)

-- Optional: games between levels.
if arg[1] == "selfplay" then
    math.randomseed(7)
    local function playGame(lb, lw, block2)
        local game = AI.newGame{ block2 = block2 }
        local worst = 0
        while not game.winner do
            local lv = (game:toMove() == AI.BLACK) and lb or lw
            local t0 = clock()
            local m = AI.think(game, { level = lv, now = clock })
            worst = math.max(worst, clock() - t0)
            if not m then break end
            game:play(m)
        end
        return game.winner, #game.moves, worst
    end
    for _k, pair in ipairs({ { 3, 1 }, { 1, 3 }, { 3, 2 }, { 2, 3 }, { 2, 1 }, { 3, 3 } }) do
        for _b, block2 in ipairs({ false, true }) do
            local w, n, worst = playGame(pair[1], pair[2], block2)
            print(string.format("black L%d vs white L%d%s: winner %s after %d moves, slowest move %.0f ms",
                pair[1], pair[2], block2 and " (no blocked fives)" or "", tostring(w), n, worst * 1000))
        end
    end
end

print(failed == 0 and "caro: ok" or ("caro: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
