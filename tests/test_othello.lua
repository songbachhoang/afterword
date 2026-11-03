-- Othello engine: perft, flips, passes, game end, undo/hash consistency, search and solver.
-- Usage: luajit tests/test_othello.lua          (perft to depth 9, about a second)
--        luajit tests/test_othello.lua full     (perft to depth 11, about 25 s more)
--
-- Perft convention (Edax's): a pass counts as a move when the side to move has none but the
-- other side has; a finished game has no moves. Depths 1–8 are the widely published counts;
-- 9–11 match Edax 4.6 (`-count games`) and OEIS A124004, and depths 1–10 were reproduced by
-- an independent Python bitboard implementation.
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local E = require("afterword/games/othello/engine")

local failed = 0
local function check(name, ok, detail)
    if not ok then
        failed = failed + 1
        print("FAIL " .. name .. (detail and (": " .. tostring(detail)) or ""))
    end
end

-- Board text helper: 8 rows, rank 1 first, files a–h.
local function board(rows) return table.concat(rows) end

---------------------------------------------------------------------------
-- Perft
---------------------------------------------------------------------------
local PERFT = { 4, 12, 56, 244, 1396, 8200, 55092, 390216, 3005288, 24571056, 212258216 }
local maxd = (arg[1] == "full") and 11 or 9
E.new_game()
local t0 = os.clock()
for d = 1, maxd do
    local got = E.perft(d)
    check("perft " .. d, got == PERFT[d], got .. " want " .. PERFT[d])
end
print(string.format("perft 1-%d: %.2fs", maxd, os.clock() - t0))
check("perft leaves the board as it was", E.get_board() == board{
    "--------", "--------", "--------", "---OX---", "---XO---", "--------", "--------", "--------" })

---------------------------------------------------------------------------
-- Start position and flips
---------------------------------------------------------------------------
E.new_game()
local legal = E.legal_moves()
table.sort(legal)
check("black opens with c4 d3 e6 f5", table.concat(legal, " ") == "c4 d3 e6 f5", table.concat(legal, " "))
check("black moves first", E.side_to_move() == "b")
check("e4 is black, d4 white", E.disc_at("e4") == "b" and E.disc_at("d4") == "w")

-- Black plays d4 inside a ring of white discs with black behind each: all eight lines
-- close and flip. A lone white disc on h3 has no black beyond it and stays.
E.set_board(board{
    "--------",
    "-X-X-X--",   -- rank 2: b2, d2, f2
    "--OOO--O",   -- rank 3: c3, d3, e3, h3
    "-XO-OX--",   -- rank 4: b4, c4, (d4 empty), e4, f4
    "--OOO---",   -- rank 5: c5, d5, e5
    "-X-X-X--",   -- rank 6: b6, d6, f6
    "--------", "--------" }, "b")
local before_b, before_w = E.counts()
check("d4 is legal", E.is_legal("d4"))
check("play d4", E.play("d4"))
local last, flips = E.last_move()
table.sort(flips)
check("last move is d4", last == "d4", last)
check("d4 flips in all eight directions", table.concat(flips, " ") == "c3 c4 c5 d3 d5 e3 e4 e5", table.concat(flips, " "))
local after_b, after_w = E.counts()
check("counts after flips", after_b == before_b + 9 and after_w == before_w - 8, after_b .. "/" .. after_w)
check("h3 stays white", E.disc_at("h3") == "w")
check("white to move after", E.side_to_move() == "w")
E.undo()
check("undo restores the board", E.counts() == before_b and E.disc_at("c3") == "w" and E.disc_at("d4") == nil)

-- All eight directions, one at a time.
local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
for _i, d in ipairs(dirs) do
    local cells = {}
    for i = 1, 64 do cells[i] = "-" end
    local function put(f, r, ch) cells[(r - 1) * 8 + f] = ch end
    put(4 + d[1], 4 + d[2], "O")
    put(4 + 2 * d[1], 4 + 2 * d[2], "O")
    put(4 + 3 * d[1], 4 + 3 * d[2], "X")
    E.set_board(table.concat(cells), "b")
    local ok = E.play("d4")
    local _m, f = E.last_move()
    check("flip direction " .. d[1] .. "," .. d[2], ok and #f == 2, #f)
end

check("occupied square is illegal", not E.is_legal("d4") and not E.play("d4"))
E.new_game()
check("a1 is illegal at the start", not E.play("a1"))
check("pass is illegal with moves", not E.play("pass"))

---------------------------------------------------------------------------
-- Passes and game end
---------------------------------------------------------------------------
-- Black has only b1 (next to white's corner): no move. White can take c1.
E.set_board(board{ "OX------", "--------", "--------", "--------", "--------", "--------", "--------", "--------" }, "b")
check("black must pass", E.must_pass() and #E.legal_moves() == 0)
check("game is not over", not E.game_over() and E.result() == nil)
check("pass plays", E.play("pass") and E.side_to_move() == "w")
check("white then plays c1", E.play("c1"))
check("white wiped black out: game over", E.game_over() and E.result() == "w")
check("no pass at game end", not E.must_pass() and not E.play("pass"))

-- A real game where black has to pass at ply 9.
E.new_game()
for m in ("f5 f6 c4 g5 h5 h4 g7 h6"):gmatch("%S+") do check("pass game " .. m, E.play(m)) end
check("black passes at ply 9", E.must_pass() and E.side_to_move() == "b")
E.play("pass")
check("white moves after the pass", #E.legal_moves() > 0 and E.side_to_move() == "w")
check("history records the pass", E.history()[9] == "pass")
E.undo()
check("undo the pass", E.side_to_move() == "b" and #E.history() == 8)

-- The shortest possible game: nine moves, all discs black.
E.new_game()
for m in ("d3 c3 b3 d2 e1 d6 d7 e3 f4"):gmatch("%S+") do check("short game " .. m, E.play(m)) end
local b, w = E.counts()
check("shortest game is over", E.game_over() and E.result() == "b" and w == 0, b .. "-" .. w)

-- Full board, draw.
E.set_board(string.rep("XO", 32), "b")
check("full board is over", E.game_over() and E.result() == "draw" and E.empties() == 0)

---------------------------------------------------------------------------
-- Incremental state (hash, counts, empties) against a rebuild, over random games
---------------------------------------------------------------------------
math.randomseed(2)
local mismatches = 0
for _g = 1, 100 do
    E.new_game()
    while not E.game_over() do
        local moves = E.legal_moves()
        E.play((#moves == 0) and "pass" or moves[math.random(#moves)])
        local a = { E.debug_state() }
        local text, side = E.get_board(), E.side_to_move()
        local h = E.history()
        E.set_board(text, side)
        local c = { E.debug_state() }
        for i = 1, #a do if a[i] ~= c[i] then mismatches = mismatches + 1 break end end
        -- set_board clears the history; replay it so undo keeps working below.
        E.new_game()
        for _i, m in ipairs(h) do E.play(m) end
    end
    -- Undo everything: back to the start.
    while E.undo() do end
    if E.get_board() ~= board{ "--------", "--------", "--------", "---OX---", "---XO---", "--------", "--------",
        "--------" } then mismatches = mismatches + 1 end
end
check("incremental state matches a rebuild (100 random games)", mismatches == 0, mismatches)

---------------------------------------------------------------------------
-- Search and endgame solver
---------------------------------------------------------------------------
-- Plain minimax on the final disc difference, for small endgames.
local function minimax()
    if E.game_over() then
        local bb, ww = E.counts()
        return (E.side_to_move() == "b") and (bb - ww) or (ww - bb)
    end
    local moves = E.legal_moves()
    if #moves == 0 then moves = { "pass" } end
    local best = -100
    for _i, m in ipairs(moves) do
        E.play(m)
        local v = -minimax()
        E.undo()
        if v > best then best = v end
    end
    return best
end

math.randomseed(5)
local solver_bad = 0
for _g = 1, 20 do
    E.new_game()
    while E.empties() > 9 and not E.game_over() do
        local moves = E.legal_moves()
        E.play((#moves == 0) and "pass" or moves[math.random(#moves)])
    end
    if not E.game_over() then
        local want = minimax()
        local got = E.solve()
        if got ~= want then solver_bad = solver_bad + 1 end
        -- think() with a solve must pick a move that keeps the exact value.
        local text, side = E.get_board(), E.side_to_move()
        local m, _s, info = E.think{ depth = 4, solve = 12 }
        if m ~= "pass" and #E.legal_moves() > 1 then
            check("think solved the endgame", info.solved and info.exact == want, tostring(info.exact) .. " want " .. want)
        end
        E.set_board(text, side)
        if m and m ~= "pass" then
            E.play(m)
            local after = (E.must_pass() or E.game_over()) and (function()
                if E.game_over() then return -minimax() end
                E.play("pass")
                local v = minimax()
                return v
            end)() or -minimax()
            if after ~= want then solver_bad = solver_bad + 1 end
        end
    end
end
check("solver matches minimax (20 endgames, 9 empties)", solver_bad == 0, solver_bad)

-- think() returns a legal move, from the start and mid-game, within its time.
E.new_game()
local text = E.get_board()
local m, _, info = E.think{ depth = 6 }
check("think picks a legal opening", m == "c4" or m == "d3" or m == "e6" or m == "f5", m)
check("think leaves the board alone", E.get_board() == text)
check("think reached depth 6", info.depth == 6, info.depth)
E.play("f5"); E.play("d6"); E.play("c3"); E.play("d3"); E.play("c4")
local t = os.clock()
m, _, info = E.think{ depth = 60, movetime = 100 }
local dt = os.clock() - t
check("timed think stays near its limit", dt < 0.2, dt)
check("timed think searched past depth 4", info.depth > 4, info.depth)
check("timed think plays a legal move", E.is_legal(m), m)
-- Noise (easy level) still returns legal moves.
for _i = 1, 5 do
    m = E.think{ depth = 2, noise = 40 }
    check("noisy think is legal", E.is_legal(m), m)
end
-- Takes a free corner.
E.set_board(board{ "-OOOOOOX", "--------", "--------", "--------", "--------", "--------", "--------", "--------" }, "b")
E.set_board(board{
    "-OOOOOX-", "X-------", "--------", "---OX---", "---XO---", "--------", "--------", "--------" }, "b")
local corner = E.think{ depth = 4 }
check("grabs the corner a1", corner == "a1", corner)
-- No move: think returns nil.
E.set_board(board{ "OX------", "--------", "--------", "--------", "--------", "--------", "--------", "--------" }, "b")
check("no move: think returns nil", E.think{ depth = 4 } == nil)

if failed > 0 then
    print(failed .. " failed")
    os.exit(1)
end
print("othello: ok")
