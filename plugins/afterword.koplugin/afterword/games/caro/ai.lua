--[[--
Gomoku (five in a row): the rules and the computer player. Pure Lua with no KOReader modules, so
the unit tests run it under plain LuaJIT.

Board: 15×15 points. A point is an index i = r * 15 + c + 1, with (c, r) counted from the
bottom-left and both starting at 0; names run a1 (bottom-left) to o15, h8 is the centre.
Black (1) moves first, white is 2.

Winning: five or more in a row. An overline (six or more) wins too, as in free-style
gomoku. With `block2` (the no-blocked-fives rule, also called the Caro rule) a line whose
two ends are both blocked by the opponent's stones does not win; the board edge does not
count as a block.

The computer player:
  - every empty point within two of a stone is a candidate;
  - each candidate gets a score for both players from the shapes it would make in its four
    lines (five, open four, four, open three, three, open two, ...), classified once per
    line pattern and remembered, so the no-blocked-fives rule is part of every shape;
  - a five is always played, an opponent's four is always blocked;
  - easy picks among its three best candidates; medium searches 2 plies; hard looks for a
    win by continuous fours (VCF), then searches 4 plies with alpha-beta, iterative
    deepening and a time budget.
--]]

local floor = math.floor

local N = 15
local NN = N * N
local AI = { N = N, BLACK = 1, WHITE = 2 }

local function idx(c, r) return r * N + c + 1 end
local function coords(i) return (i - 1) % N, floor((i - 1) / N) end
AI.idx, AI.coords = idx, coords

function AI.name(i)
    local c, r = coords(i)
    return string.char(97 + c) .. tostring(r + 1)
end

function AI.parse(s)
    local c, r = s:byte(1) - 97, tonumber(s:sub(2))
    if not r or c < 0 or c >= N or r < 1 or r > N then return nil end
    return idx(c, r - 1)
end

local function inside(c, r) return c >= 0 and c < N and r >= 0 and r < N end

---------------------------------------------------------------------------
-- Board geometry, computed once
---------------------------------------------------------------------------
local DIRS = { { 1, 0 }, { 0, 1 }, { 1, 1 }, { 1, -1 } }
AI.DIRS = DIRS

-- LINES[d][i][k]: the point at offset k - 6 from i along direction d (k = 1..11), 0 off the board.
local LINES = {}
for d = 1, 4 do
    LINES[d] = {}
    local dc, dr = DIRS[d][1], DIRS[d][2]
    for i = 1, NN do
        local c, r = coords(i)
        local L = {}
        for k = -5, 5 do
            local cc, rr = c + k * dc, r + k * dr
            L[k + 6] = inside(cc, rr) and idx(cc, rr) or 0
        end
        LINES[d][i] = L
    end
end

-- NEAR[i]: points within two of i (a 5×5 square), where the next stones are likely.
local NEAR = {}
for i = 1, NN do
    local c, r = coords(i)
    local list = {}
    for dc = -2, 2 do
        for dr = -2, 2 do
            if (dc ~= 0 or dr ~= 0) and inside(c + dc, r + dr) then table.insert(list, idx(c + dc, r + dr)) end
        end
    end
    NEAR[i] = list
end

---------------------------------------------------------------------------
-- Rules
---------------------------------------------------------------------------
-- The winning line through point i (sorted along the line), or nil.
function AI.winLine(board, i, block2)
    local col = board[i]
    if not col or col == 0 then return nil end
    local opp = 3 - col
    local c, r = coords(i)
    for d = 1, 4 do
        local dc, dr = DIRS[d][1], DIRS[d][2]
        local line = { i }
        local ends = {}
        for s = -1, 1, 2 do
            local cc, rr = c + s * dc, r + s * dr
            while inside(cc, rr) and board[idx(cc, rr)] == col do
                table.insert(line, idx(cc, rr))
                cc, rr = cc + s * dc, rr + s * dr
            end
            ends[s] = inside(cc, rr) and board[idx(cc, rr)] or -1
        end
        if #line >= 5 and not (block2 and ends[-1] == opp and ends[1] == opp) then
            table.sort(line)
            return line
        end
    end
    return nil
end

local Game = {}
Game.__index = Game

-- opts.block2: the no-blocked-fives rule.
function AI.newGame(opts)
    local g = setmetatable({ block2 = (opts and opts.block2) and true or false, board = {}, moves = {} }, Game)
    for i = 1, NN do g.board[i] = 0 end
    return g
end

function Game:toMove()
    return (#self.moves % 2 == 0) and AI.BLACK or AI.WHITE
end

function Game:at(c, r)
    return self.board[idx(c, r)]
end

function Game:over()
    return self.winner ~= nil
end

-- Plays point i for the side to move; returns false when it is not a legal move.
function Game:play(i)
    if self.winner or type(i) ~= "number" or self.board[i] ~= 0 then return false end
    self.board[i] = self:toMove()
    table.insert(self.moves, i)
    self.winLine = AI.winLine(self.board, i, self.block2)
    if self.winLine then
        self.winner = self.board[i]
    elseif #self.moves == NN then
        self.winner = 0             -- draw: the board is full
    end
    return true
end

function Game:undo()
    local i = table.remove(self.moves)
    if not i then return nil end
    self.board[i] = 0
    self.winner, self.winLine = nil, nil
    return i
end

---------------------------------------------------------------------------
-- Shapes: what one line through a point looks like for one player
---------------------------------------------------------------------------
local NONE, ONE, TWO, OPEN2, THREE, OPEN3, FOUR, OPEN4, FIVE = 0, 1, 2, 3, 4, 5, 6, 7, 8
AI.SHAPE = { NONE = NONE, ONE = ONE, TWO = TWO, OPEN2 = OPEN2, THREE = THREE, OPEN3 = OPEN3,
             FOUR = FOUR, OPEN4 = OPEN4, FIVE = FIVE }
-- A line that one more stone turns into shape s was shape PARENT[s].
local PARENT = { [OPEN4] = OPEN3, [FOUR] = THREE, [OPEN3] = OPEN2, [THREE] = TWO, [OPEN2] = ONE, [TWO] = ONE }

-- A line pattern is 11 cells around the point (the point itself in the middle), each
-- 0 empty, 1 own, 2 opponent, 3 board edge. Without the no-blocked-fives rule an edge is the same as an
-- opponent's stone, so `wall` is 2; with it, 3. Past the first blocker everything is
-- treated as that blocker, which keeps the number of patterns small.
local function lineCode(board, L, col, wall)
    local code, blk = 0, 0
    for k = 5, 1, -1 do
        local s = blk
        if s == 0 then
            local j = L[k]
            if j == 0 then s = wall
            else
                local v = board[j]
                s = (v == 0) and 0 or ((v == col) and 1 or 2)
            end
            if s >= 2 then blk = s end
        end
        code = code * 4 + s
    end
    blk = 0
    for k = 7, 11 do
        local s = blk
        if s == 0 then
            local j = L[k]
            if j == 0 then s = wall
            else
                local v = board[j]
                s = (v == 0) and 0 or ((v == col) and 1 or 2)
            end
            if s >= 2 then blk = s end
        end
        code = code * 4 + s
    end
    return code
end

local function decode(code, a)
    for k = 11, 7, -1 do
        local s = code % 4
        a[k], code = s, (code - s) / 4
    end
    for k = 1, 5 do
        local s = code % 4
        a[k], code = s, (code - s) / 4
    end
    a[6] = 1
end

local function encode(a)
    local code = 0
    for k = 5, 1, -1 do code = code * 4 + a[k] end
    for k = 7, 11 do code = code * 4 + a[k] end
    return code
end

-- Does the run of own stones through the middle win?
local function centerWin(a, block2)
    local lo, hi = 6, 6
    while lo > 1 and a[lo - 1] == 1 do lo = lo - 1 end
    while hi < 11 and a[hi + 1] == 1 do hi = hi + 1 end
    if hi - lo + 1 < 5 then return false end
    if block2 and lo > 1 and hi < 11 and a[lo - 1] == 2 and a[hi + 1] == 2 then return false end
    return true
end

local MEMO = { [2] = {}, [3] = {} }

local function classify(code, wall)
    local memo = MEMO[wall]
    local s = memo[code]
    if s then return s end
    local block2 = wall == 3
    local a = {}
    decode(code, a)
    if centerWin(a, block2) then
        s = FIVE
    else
        -- Points that would complete a winning five through the middle.
        local nf = 0
        for k = 1, 11 do
            if a[k] == 0 then
                a[k] = 1
                if centerWin(a, block2) then nf = nf + 1 end
                a[k] = 0
            end
        end
        if nf >= 2 then s = OPEN4
        elseif nf == 1 then s = FOUR
        else
            s = NONE
            for k = 1, 11 do
                if a[k] == 0 then
                    a[k] = 1
                    local p = PARENT[classify(encode(a), wall)] or NONE
                    a[k] = 0
                    if p > s then s = p end
                end
            end
        end
    end
    memo[code] = s
    return s
end

-- The shape of the line through point i along direction d, if `col` played (or has) a stone there.
function AI.shape(board, i, d, col, block2)
    local wall = block2 and 3 or 2
    local was = board[i]
    if was == 0 then board[i] = col end
    local s = classify(lineCode(board, LINES[d][i], col, wall), wall)
    board[i] = was
    return s
end

-- Scores for one empty point: what playing there would make.
local SCORE_FIVE, SCORE_WIN, SCORE_DOUBLE3 = 1e8, 1e6, 1e5
local VAL = { [ONE] = 10, [TWO] = 40, [OPEN2] = 250, [THREE] = 300, [OPEN3] = 2000, [FOUR] = 2500, [OPEN4] = 5000 }

local function pointScore(board, i, col, wall)
    local memo = MEMO[wall]
    local lines_i = LINES
    local n4, n3, sum = 0, 0, 0
    for d = 1, 4 do
        local code = lineCode(board, lines_i[d][i], col, wall)
        local s = memo[code] or classify(code, wall)
        if s == FIVE then return SCORE_FIVE, 2 end
        if s == OPEN4 then n4 = n4 + 2
        elseif s == FOUR then n4 = n4 + 1
        elseif s == OPEN3 then n3 = n3 + 1 end
        sum = sum + (VAL[s] or 0)
    end
    -- Open four, double four, four-three: wins unless the opponent already has a four.
    if n4 >= 2 or (n4 == 1 and n3 >= 1) then return SCORE_WIN + sum, n4 end
    if n3 >= 2 then return SCORE_DOUBLE3 + sum, n4 end
    return sum, n4
end
AI.SCORE_FIVE, AI.SCORE_WIN = SCORE_FIVE, SCORE_WIN

-- Empty points where `col` would make a winning five now.
function AI.fivePoints(game, col)
    local wall = game.block2 and 3 or 2
    local out = {}
    for i = 1, NN do
        if game.board[i] == 0 and pointScore(game.board, i, col, wall) >= SCORE_FIVE then table.insert(out, i) end
    end
    return out
end

---------------------------------------------------------------------------
-- Search
---------------------------------------------------------------------------
local WIN = 1e7
local INF = 1e9

local Search = {}
Search.__index = Search

local function newSearch(game, opts)
    local s = setmetatable({
        board = {}, near = {}, stones = {},
        wall = game.block2 and 3 or 2,
        nodes = 0, opts = opts, yield = opts.yield,
        now = opts.now, budget = opts.budget,
        cnt = { {}, {} },
    }, Search)
    for i = 1, NN do s.board[i], s.near[i] = 0, 0 end
    for _i, m in ipairs(game.moves) do s:place(m, game.board[m]) end
    s.t0 = s.now and s.now()
    return s
end

function Search:place(i, col)
    self.board[i] = col
    local near, nb = self.near, NEAR[i]
    for k = 1, #nb do near[nb[k]] = near[nb[k]] + 1 end
    self.stones[#self.stones + 1] = i
end

function Search:unplace(i)
    self.board[i] = 0
    local near, nb = self.near, NEAR[i]
    for k = 1, #nb do near[nb[k]] = near[nb[k]] - 1 end
    self.stones[#self.stones] = nil
end

-- Called often: hands control back to KOReader, and stops when asked or out of time.
function Search:tick()
    if self.yield then self.yield() end
    if AI.stopping then self.aborted = true end
    if self.now and self.budget and self.depth_done and self.now() - self.t0 > self.budget then self.aborted = true end
end

-- Candidate moves for `side`, best first, at most `width`. Returns (moves, win): win is
-- true when moves[1] makes five. When the opponent has a four, only its five points are
-- returned (a counter-five was found first).
function Search:genMoves(side, width, scores)
    local board, near, wall = self.board, self.near, self.wall
    local opp = 3 - side
    local topI, topP, n = {}, {}, 0
    local blocks
    for i = 1, NN do
        if board[i] == 0 and near[i] > 0 then
            local att = pointScore(board, i, side, wall)
            if att >= SCORE_FIVE then return { i }, true end
            local def = pointScore(board, i, opp, wall)
            if def >= SCORE_FIVE then
                blocks = blocks or {}
                blocks[#blocks + 1] = i
            elseif not blocks then
                local p = att + def * 0.9
                if n < width or p > topP[n] then
                    -- Insert into the sorted top list.
                    local k = (n < width) and n + 1 or n
                    while k > 1 and topP[k - 1] < p do
                        topI[k], topP[k] = topI[k - 1], topP[k - 1]
                        k = k - 1
                    end
                    topI[k], topP[k] = i, p
                    if n < width then n = n + 1 end
                end
            end
        end
    end
    if blocks then return blocks, false end
    if scores then
        for k = 1, n do scores[k] = topP[k] end
    end
    return topI, false
end

local EVAL = { [ONE] = 1, [TWO] = 6, [OPEN2] = 15, [THREE] = 20, [OPEN3] = 120, [FOUR] = 150, [OPEN4] = 2000 }

-- How good the position is for `side`, who is to move.
function Search:evaluate(side)
    local board, wall, memo, stones = self.board, self.wall, MEMO[self.wall], self.stones
    local c1, c2 = self.cnt[1], self.cnt[2]
    for s = 0, FIVE do c1[s], c2[s] = 0, 0 end
    local sum1, sum2 = 0, 0
    for k = 1, #stones do
        local j = stones[k]
        local col = board[j]
        local cnt = (col == 1) and c1 or c2
        local add = 0
        for d = 1, 4 do
            local code = lineCode(board, LINES[d][j], col, wall)
            local s = memo[code] or classify(code, wall)
            cnt[s] = cnt[s] + 1
            add = add + (EVAL[s] or 0)
        end
        if col == 1 then sum1 = sum1 + add else sum2 = sum2 + add end
    end
    local me, op = (side == 1) and c1 or c2, (side == 1) and c2 or c1
    -- A four for the side to move is a five next move.
    if me[FOUR] + me[OPEN4] > 0 then return WIN - 1 end
    -- An open four of the opponent cannot be stopped.
    if op[OPEN4] > 0 then return -(WIN - 2) end
    local mine = (side == 1) and sum1 or sum2
    local theirs = (side == 1) and sum2 or sum1
    -- An open three for the side to move becomes an open four unless the opponent must
    -- be answered first.
    if op[FOUR] == 0 and me[OPEN3] > 0 then mine = mine + 3000 end
    return floor(mine * 1.1 - theirs)
end

function Search:negamax(side, depth, alpha, beta, ply)
    self.nodes = self.nodes + 1
    if self.nodes % 32 == 0 then self:tick() end
    if self.aborted then return 0 end
    if depth <= 0 then return self:evaluate(side) end
    local moves, win = self:genMoves(side, self.widths[ply] or 6)
    if win then return WIN - ply end
    if #moves == 0 then return 0 end
    local best = -INF
    for k = 1, #moves do
        local m = moves[k]
        self:place(m, side)
        local v = -self:negamax(3 - side, depth - 1, -beta, -alpha, ply + 1)
        self:unplace(m)
        if self.aborted then return best > -INF and best or 0 end
        if v > best then best = v end
        if v > alpha then alpha = v end
        if alpha >= beta then break end
    end
    return best
end

-- Points on the lines through i where `col` now makes five.
function Search:fivePointsAround(i, col)
    local board, wall, out = self.board, self.wall, {}
    for d = 1, 4 do
        local L = LINES[d][i]
        for k = 2, 10 do
            local j = L[k]
            if j ~= 0 and board[j] == 0 then
                board[j] = col
                local s = classify(lineCode(board, LINES[d][j], col, wall), wall)
                board[j] = 0
                if s == FIVE then
                    local dup = false
                    for _i, o in ipairs(out) do if o == j then dup = true end end
                    if not dup then out[#out + 1] = j end
                end
            end
        end
    end
    return out
end

-- Victory by continuous fours: a move that starts a run of fours ending in a five, or nil.
function Search:vcf(side, depth)
    self.nodes = self.nodes + 1
    if self.nodes % 32 == 0 then self:tick() end
    if self.aborted or self.vcf_nodes <= 0 then return nil end
    self.vcf_nodes = self.vcf_nodes - 1
    local board, near, wall = self.board, self.near, self.wall
    local opp = 3 - side
    local fours = {}
    for i = 1, NN do
        if board[i] == 0 and near[i] > 0 then
            local att, n4 = pointScore(board, i, side, wall)
            if att >= SCORE_FIVE then return i end
            -- The opponent's four must be answered: no pure run of fours from here.
            if pointScore(board, i, opp, wall) >= SCORE_FIVE then return nil end
            if n4 >= 1 then fours[#fours + 1] = i end
        end
    end
    if depth <= 0 then return nil end
    for _k, i in ipairs(fours) do
        self:place(i, side)
        local fp = self:fivePointsAround(i, side)
        local found
        if #fp >= 2 then
            found = i                  -- open four or double four, and the opponent has no four
        elseif #fp == 1 then
            self:place(fp[1], opp)
            if self:vcf(side, depth - 1) then found = i end
            self:unplace(fp[1])
        end
        self:unplace(i)
        if found then return found end
        if self.aborted then return nil end
    end
    return nil
end

-- Levels: easy, medium, hard.
-- depth: alpha-beta plies (odd depths end on the computer's own move and play better);
-- widths: candidates tried at each ply; vcf: plies of the continuous-fours search for a
-- win; defend: the same search for the opponent, after each candidate; budget: seconds
-- after which deepening stops (the last finished depth's move is played).
AI.LEVELS = {
    { depth = 0, pick = 3 },
    { depth = 3, widths = { 10, 8, 6 }, vcf = 8 },
    { depth = 7, widths = { 12, 9, 7, 6, 5, 5, 4 }, vcf = 14, defend = 10, budget = 2 },
}

AI.stopping = false
function AI.stop() AI.stopping = true end

-- The computer's move for the side to move. opts: level (1..3), yield (called often),
-- now (seconds clock) and budget (seconds) to stop deepening, random (math.random-like).
-- Returns the point index, or nil when the game is over or the board full.
function AI.think(game, opts)
    opts = opts or {}
    AI.stopping = false
    if game.winner then return nil end
    local lv = AI.LEVELS[opts.level or 2] or AI.LEVELS[2]
    local rand = opts.random or math.random
    local side = game:toMove()
    local center = idx(7, 7)
    if #game.moves == 0 then return center end
    if #game.moves == 1 then
        -- Answer the first stone diagonally next to it, towards the centre.
        local c, r = coords(game.moves[1])
        local dc, dr = (c <= 7) and 1 or -1, (r <= 7) and 1 or -1
        if game.board[center] == 0 and (c ~= 7 or r ~= 7) and math.abs(c - 7) <= 1 and math.abs(r - 7) <= 1 then
            return center
        end
        return idx(c + dc, r + dr)
    end
    local S = newSearch(game, { yield = opts.yield, now = opts.now, budget = opts.budget or lv.budget })
    local scores = {}
    local moves, win = S:genMoves(side, math.max(lv.pick or 0, (lv.widths and lv.widths[1]) or 1), scores)
    if #moves == 0 then return nil end
    if win or #moves == 1 then return moves[1] end
    -- Forced: the opponent has a four (or two) — block the first.
    if not scores[1] then return moves[1] end

    if lv.depth == 0 then
        -- Easy: a weighted pick among the best few, but never miss a winning threat.
        if scores[1] >= SCORE_WIN then return moves[1] end
        local n = math.min(lv.pick, #moves)
        local weights = { 6, 3, 2 }
        local total = 0
        for k = 1, n do total = total + weights[k] end
        local x = rand() * total
        for k = 1, n do
            x = x - weights[k]
            if x <= 0 then return moves[k] end
        end
        return moves[1]
    end

    if lv.vcf then
        S.vcf_nodes = 4000
        local m = S:vcf(side, lv.vcf)
        if m then return m end
        S.aborted = false
    end

    -- Drop moves after which the opponent wins by continuous fours (unless all of them lose).
    local order = moves
    if lv.defend then
        local safe = {}
        for _k, m in ipairs(moves) do
            S:place(m, side)
            S.vcf_nodes = 600
            local threat = S:vcf(3 - side, lv.defend)
            S:unplace(m)
            if not threat then safe[#safe + 1] = m end
        end
        S.aborted = false
        if #safe > 0 then order = safe end
    end

    -- Iterative deepening over the root moves, best first.
    S.widths = {}
    for k = 1, #lv.widths do S.widths[k] = lv.widths[k] end
    local best = order[1]
    for depth = 1, lv.depth do
        local vals = {}
        local alpha = -INF
        local bestv = -INF
        local depth_best = nil
        for k = 1, #order do
            local m = order[k]
            S:place(m, side)
            local v = -S:negamax(3 - side, depth - 1, -INF, -alpha, 2)
            S:unplace(m)
            if S.aborted then break end
            vals[m] = v
            if v > bestv then bestv, depth_best = v, m end
            if v > alpha then alpha = v end
        end
        if S.aborted then break end
        best = depth_best or best
        S.depth_done = depth
        if bestv >= WIN / 2 or bestv <= -WIN / 2 and depth >= 2 then break end
        -- Next depth: best first.
        local sorted = {}
        for k = 1, #order do sorted[k] = order[k] end
        table.sort(sorted, function(a, b) return (vals[a] or -INF) > (vals[b] or -INF) end)
        order = sorted
    end
    AI.last_nodes = S.nodes
    return best
end

return AI
