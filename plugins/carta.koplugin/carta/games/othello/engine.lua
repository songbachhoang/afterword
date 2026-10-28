--[[--
Othello (cờ lật) engine: rules, move generation and search, in plain Lua for LuaJIT.

The board is a 10×10 mailbox with a wall around the 8×8 playing area: square index =
rank * 10 + file, files a–h = 1–8, ranks 1–8 from the top (standard Othello notation, so
black's first moves are d3, c4, f5 and e6). The empty squares are kept in a linked list,
so move generation only looks at empty squares, which matters most in the endgame.

Search: alpha-beta (principal variation search) with iterative deepening and a
transposition table; evaluation from square weights, mobility, potential mobility and
stable edge discs; an exact endgame solve (disc difference) once few squares are empty.
Like the chess engine, the whole game lives in this module (one game at a time).
--]]

local bit = require("bit")
local band, bxor = bit.band, bit.bxor
local floor, random = math.floor, math.random

local M = {}

local EMPTY, BLACK, WHITE, WALL = 0, 1, 2, 3
M.BLACK, M.WHITE = BLACK, WHITE
local DIRS = { -11, -10, -9, -1, 1, 9, 10, 11 }
local INF = 1000000000
local DISC = 10000            -- a final disc of difference outweighs any heuristic score

-- Square weights for the evaluation. X and C squares (next to a corner) are only bad
-- while that corner is empty; their penalty is applied separately below.
local WEIGHTS = {
    100, -10,  10,   5,   5,  10, -10, 100,
    -10, -25,  -2,  -2,  -2,  -2, -25, -10,
     10,  -2,   2,   1,   1,   2,  -2,  10,
      5,  -2,   1,   0,   0,   1,  -2,   5,
      5,  -2,   1,   0,   0,   1,  -2,   5,
     10,  -2,   2,   1,   1,   2,  -2,  10,
    -10, -25,  -2,  -2,  -2,  -2, -25, -10,
    100, -10,  10,   5,   5,  10, -10, 100,
}

local sq = {}               -- 0..99: EMPTY, BLACK, WHITE or WALL
local W = {}                -- square index -> static weight (X/C squares: 0)
local SQUARES = {}          -- the 64 playing squares
for i = 0, 99 do sq[i], W[i] = WALL, 0 end
for rank = 1, 8 do
    for file = 1, 8 do
        local s = rank * 10 + file
        table.insert(SQUARES, s)
        W[s] = WEIGHTS[(rank - 1) * 8 + file]
    end
end
-- Each corner with its X square and two C squares, and the two edge directions from it.
local CORNERS = {
    { 11, 22, 12, 21, 1, 10 }, { 18, 27, 17, 28, -1, 10 },
    { 81, 72, 82, 71, 1, -10 }, { 88, 77, 87, 78, -1, -10 },
}
for _i, c in ipairs(CORNERS) do W[c[2]], W[c[3]], W[c[4]] = 0, 0, 0 end
local X_PENALTY, C_PENALTY = 30, 12

-- Linked list of empty squares (index 0 is the head). Removing a square leaves its own
-- links intact, so reinserting it in reverse order restores the list exactly.
local nxt, prv = {}, {}
local nEmpty = 0
local cnt = { 0, 0 }        -- discs per colour
local side = BLACK

-- Undo stack shared by the game and the search: flipped squares, then count, then square.
local stack, sp = {}, 0
local history = {}          -- moves played in the game: square index, or 0 for a pass

-- Zobrist hashing with two 31-bit halves: hA picks the table slot, hB checks it.
local zA, zB, zFA, zFB = {}, {}, {}, {}
local zSideA, zSideB
local hA, hB = 0, 0
do
    local seed = 12345
    local function rnd()
        seed = (seed * 1103515245 + 12345) % 2147483648
        local hi = seed
        seed = (seed * 1103515245 + 12345) % 2147483648
        return bxor(hi, floor(seed / 65536))
    end
    for _i, s in ipairs(SQUARES) do
        zA[s * 4 + BLACK], zA[s * 4 + WHITE] = rnd(), rnd()
        zB[s * 4 + BLACK], zB[s * 4 + WHITE] = rnd(), rnd()
        zFA[s] = bxor(zA[s * 4 + BLACK], zA[s * 4 + WHITE])
        zFB[s] = bxor(zB[s * 4 + BLACK], zB[s * 4 + WHITE])
    end
    zSideA, zSideB = rnd(), rnd()
end

---------------------------------------------------------------------------
-- Board setup
---------------------------------------------------------------------------
-- Empty squares are listed best-first (corners first, X squares last), which gives the
-- endgame solver a sensible move order for free.
local ORDER = {}
for _i, s in ipairs(SQUARES) do table.insert(ORDER, s) end
local function staticOrder(s)
    for _i, c in ipairs(CORNERS) do
        if s == c[2] then return -50 end
        if s == c[3] or s == c[4] then return -20 end
    end
    return W[s]
end
local ORDER_W = {}
for _i, s in ipairs(SQUARES) do ORDER_W[s] = staticOrder(s) end
table.sort(ORDER, function(a, b)
    local wa, wb = staticOrder(a), staticOrder(b)
    if wa ~= wb then return wa > wb end
    return a < b
end)

local function rebuild()
    nxt[0], prv[0] = 0, 0
    local last = 0
    nEmpty, cnt[1], cnt[2] = 0, 0, 0
    hA, hB = 0, 0
    for _i, s in ipairs(ORDER) do
        local v = sq[s]
        if v == EMPTY then
            nxt[last], prv[s] = s, last
            last = s
            nEmpty = nEmpty + 1
        else
            cnt[v] = cnt[v] + 1
            hA, hB = bxor(hA, zA[s * 4 + v]), bxor(hB, zB[s * 4 + v])
        end
    end
    nxt[last], prv[0] = 0, last
    if side == WHITE then hA, hB = bxor(hA, zSideA), bxor(hB, zSideB) end
    sp = 0
end

---------------------------------------------------------------------------
-- Moves
---------------------------------------------------------------------------
local function canMove(m, me, op)
    for d = 1, 8 do
        local dir = DIRS[d]
        local s = m + dir
        if sq[s] == op then
            repeat s = s + dir until sq[s] ~= op
            if sq[s] == me then return true end
        end
    end
    return false
end

local function countMoves(me)
    local op, n = 3 - me, 0
    local e = nxt[0]
    while e ~= 0 do
        if canMove(e, me, op) then n = n + 1 end
        e = nxt[e]
    end
    return n
end

-- Plays m for the side to move. Returns the number of discs flipped; 0 means the move
-- is illegal and nothing changed.
local function make(m)
    local me = side
    local op = 3 - me
    local n = 0
    for d = 1, 8 do
        local dir = DIRS[d]
        local s = m + dir
        if sq[s] == op then
            repeat s = s + dir until sq[s] ~= op
            if sq[s] == me then
                s = s - dir
                while s ~= m do
                    sq[s] = me
                    sp = sp + 1
                    stack[sp] = s
                    hA, hB = bxor(hA, zFA[s]), bxor(hB, zFB[s])
                    n = n + 1
                    s = s - dir
                end
            end
        end
    end
    if n == 0 then return 0 end
    sq[m] = me
    hA, hB = bxor(hA, zA[m * 4 + me]), bxor(hB, zB[m * 4 + me])
    hA, hB = bxor(hA, zSideA), bxor(hB, zSideB)
    nxt[prv[m]], prv[nxt[m]] = nxt[m], prv[m]
    nEmpty = nEmpty - 1
    cnt[me], cnt[op] = cnt[me] + n + 1, cnt[op] - n
    stack[sp + 1], stack[sp + 2] = n, m
    sp = sp + 2
    side = op
    return n
end

local function unmake()
    local m, n = stack[sp], stack[sp - 1]
    sp = sp - 2
    local op = side             -- the side whose discs were flipped
    local me = 3 - op
    for i = sp - n + 1, sp do
        local s = stack[i]
        sq[s] = op
        hA, hB = bxor(hA, zFA[s]), bxor(hB, zFB[s])
    end
    sp = sp - n
    sq[m] = EMPTY
    hA, hB = bxor(hA, zA[m * 4 + me]), bxor(hB, zB[m * 4 + me])
    hA, hB = bxor(hA, zSideA), bxor(hB, zSideB)
    nxt[prv[m]], prv[nxt[m]] = m, m
    nEmpty = nEmpty + 1
    cnt[me], cnt[op] = cnt[me] - n - 1, cnt[op] + n
    side = me
end

local function pass()
    side = 3 - side
    hA, hB = bxor(hA, zSideA), bxor(hB, zSideB)
end

---------------------------------------------------------------------------
-- Perft, Edax's convention: a pass counts as a move, but only when the other side can
-- move; a finished game has no moves, so it adds no leaves below it.
---------------------------------------------------------------------------
local function perft(depth)
    if depth == 0 then return 1 end
    local me = side
    local total, any = 0, false
    local e = nxt[0]
    while e ~= 0 do
        if canMove(e, me, 3 - me) then
            any = true
            if depth == 1 then
                total = total + 1
            else
                make(e)
                total = total + perft(depth - 1)
                unmake()
            end
        end
        e = nxt[e]
    end
    if not any and countMoves(3 - me) > 0 then
        pass()
        total = perft(depth - 1)
        pass()
    end
    return total
end

function M.perft(depth) return perft(depth) end

---------------------------------------------------------------------------
-- Evaluation, from the side to move
---------------------------------------------------------------------------
local function evaluate()
    local me = side
    local op = 3 - me
    local score = 0
    for i = 1, 64 do
        local s = SQUARES[i]
        local v = sq[s]
        if v == me then score = score + W[s] elseif v == op then score = score - W[s] end
    end
    -- Corners: X/C penalties while a corner is empty; stable edge runs from a taken corner.
    for i = 1, 4 do
        local c = CORNERS[i]
        local owner = sq[c[1]]
        if owner == EMPTY then
            local x, c1, c2 = sq[c[2]], sq[c[3]], sq[c[4]]
            if x == me then score = score - X_PENALTY elseif x == op then score = score + X_PENALTY end
            if c1 == me then score = score - C_PENALTY elseif c1 == op then score = score + C_PENALTY end
            if c2 == me then score = score - C_PENALTY elseif c2 == op then score = score + C_PENALTY end
        else
            local stable = 0
            for k = 5, 6 do
                local dir = c[k]
                local s = c[1] + dir
                while sq[s] == owner do
                    stable = stable + 1
                    s = s + dir
                end
            end
            if owner == me then score = score + 12 * stable else score = score - 12 * stable end
        end
    end
    -- Mobility and potential mobility (empty squares next to the opponent's discs).
    local myMob, opMob, myPot, opPot = 0, 0, 0, 0
    local e = nxt[0]
    while e ~= 0 do
        local nearMe, nearOp = false, false
        for d = 1, 8 do
            local v = sq[e + DIRS[d]]
            if v == me then nearMe = true elseif v == op then nearOp = true end
        end
        if nearOp then
            myPot = myPot + 1
            if canMove(e, me, op) then myMob = myMob + 1 end
        end
        if nearMe then
            opPot = opPot + 1
            if canMove(e, op, me) then opMob = opMob + 1 end
        end
        e = nxt[e]
    end
    score = score + 10 * (myMob - opMob) + 3 * (myPot - opPot)
    if myMob + opMob > 0 then
        score = score + floor(60 * (myMob - opMob) / (myMob + opMob + 2))
    end
    return score
end

local function finalDiff()
    return cnt[side] - cnt[3 - side]
end

---------------------------------------------------------------------------
-- Search
---------------------------------------------------------------------------
M.now = os.clock            -- seconds; KOReader swaps in a wall clock
local nodes, stopped, aborted = 0, false, false
local startTime, hardLimit, yieldFn = 0, nil, nil

local TT_SIZE = 65536
local ttMask = TT_SIZE - 1
local ttKey, ttVal, ttInfo = {}, {}, {}   -- info = depth * 4 + flag, best move in ttMove
local ttMove = {}
local LOWER, UPPER, EXACT = 1, 2, 3
for i = 0, ttMask do ttKey[i], ttVal[i], ttInfo[i], ttMove[i] = -1, 0, 0, 0 end

local histScore = {}
for i = 0, 99 do histScore[i] = 0 end

local mv, ms = {}, {}         -- per-ply move buffers: ply * 40 + i

local function checkTime()
    if aborted or (hardLimit and M.now() - startTime >= hardLimit) then stopped = true end
    if yieldFn then yieldFn() end
end

local function search(depth, alpha, beta, ply, passed)
    nodes = nodes + 1
    if band(nodes, 1023) == 0 then checkTime() end
    if stopped then return 0 end
    if depth <= 0 or nEmpty == 0 then
        if nEmpty == 0 then return finalDiff() * DISC end
        return evaluate()
    end
    local slot = band(hA, ttMask)
    local best_tt = 0
    if ttKey[slot] == hB then
        best_tt = ttMove[slot]
        local info = ttInfo[slot]
        if floor(info / 4) >= depth then
            local v, flag = ttVal[slot], info % 4
            if flag == EXACT or (flag == LOWER and v >= beta) or (flag == UPPER and v <= alpha) then return v end
        end
    end
    local me = side
    local op = 3 - me
    local base, n = ply * 40, 0
    local e = nxt[0]
    while e ~= 0 do
        if canMove(e, me, op) then
            n = n + 1
            mv[base + n] = e
            ms[base + n] = (e == best_tt) and INF or (histScore[e] + 8 * ORDER_W[e])
        end
        e = nxt[e]
    end
    if n == 0 then
        if passed then return finalDiff() * DISC end
        pass()
        local v = -search(depth, -beta, -alpha, ply + 1, true)
        pass()
        return v
    end
    local alpha0 = alpha
    local best, bestMove = -INF, 0
    for i = 1, n do
        -- Pick the most promising remaining move.
        local bi, bs = i, ms[base + i]
        for j = i + 1, n do
            if ms[base + j] > bs then bi, bs = j, ms[base + j] end
        end
        local m = mv[base + bi]
        mv[base + bi], ms[base + bi] = mv[base + i], ms[base + i]
        make(m)
        local v
        if i == 1 then
            v = -search(depth - 1, -beta, -alpha, ply + 1, false)
        else
            v = -search(depth - 1, -alpha - 1, -alpha, ply + 1, false)
            if v > alpha and v < beta then v = -search(depth - 1, -beta, -alpha, ply + 1, false) end
        end
        unmake()
        if stopped then return 0 end
        if v > best then
            best, bestMove = v, m
            if v > alpha then
                alpha = v
                if alpha >= beta then
                    histScore[m] = histScore[m] + depth * depth
                    break
                end
            end
        end
    end
    local flag = (best <= alpha0) and UPPER or ((best >= beta) and LOWER or EXACT)
    ttKey[slot], ttVal[slot], ttInfo[slot], ttMove[slot] = hB, best, depth * 4 + flag, bestMove
    return best
end

-- Exact endgame: returns the final disc difference for the side to move.
local FASTEST_FIRST = 7       -- above this many empties, try moves that leave the opponent fewest replies first
local function solve(alpha, beta, ply, passed)
    nodes = nodes + 1
    if band(nodes, 1023) == 0 then checkTime() end
    if stopped then return 0 end
    local me = side
    local op = 3 - me
    if nEmpty == 0 then return cnt[me] - cnt[op] end
    local best = -INF
    local any = false
    if nEmpty > FASTEST_FIRST then
        local base, n = ply * 40, 0
        local e = nxt[0]
        while e ~= 0 do
            if make(e) > 0 then
                n = n + 1
                mv[base + n] = e
                ms[base + n] = -countMoves(op) * 16 + W[e]
                unmake()
            end
            e = nxt[e]
        end
        any = n > 0
        for i = 1, n do
            local bi, bs = i, ms[base + i]
            for j = i + 1, n do
                if ms[base + j] > bs then bi, bs = j, ms[base + j] end
            end
            local m = mv[base + bi]
            mv[base + bi], ms[base + bi] = mv[base + i], ms[base + i]
            make(m)
            local v
            if i == 1 then
                v = -solve(-beta, -alpha, ply + 1, false)
            else
                v = -solve(-alpha - 1, -alpha, ply + 1, false)
                if v > alpha and v < beta then v = -solve(-beta, -alpha, ply + 1, false) end
            end
            unmake()
            if stopped then return 0 end
            if v > best then
                best = v
                if v > alpha then
                    alpha = v
                    if alpha >= beta then return best end
                end
            end
        end
    else
        local e = nxt[0]
        while e ~= 0 do
            if make(e) > 0 then
                any = true
                local v = -solve(-beta, -alpha, ply + 1, false)
                unmake()
                if stopped then return 0 end
                if v > best then
                    best = v
                    if v > alpha then
                        alpha = v
                        if alpha >= beta then return best end
                    end
                end
            end
            e = nxt[e]
        end
    end
    if not any then
        if passed then return cnt[me] - cnt[op] end
        pass()
        local v = -solve(-beta, -alpha, ply + 1, true)
        pass()
        return v
    end
    return best
end

local function rootMoves()
    local out = {}
    local e = nxt[0]
    while e ~= 0 do
        if canMove(e, side, 3 - side) then table.insert(out, e) end
        e = nxt[e]
    end
    return out
end

-- One iteration at the root: moves in order, scores filled in. With `full`, every move gets an
-- exact score (needed to add noise); otherwise later moves get null-window bounds.
local function rootSearch(depth, moves, scores, full, exact)
    local alpha, beta = -INF, INF
    local best, bestMove = -INF, nil
    for i, m in ipairs(moves) do
        make(m)
        local v
        if exact then
            if i == 1 or full then
                v = -solve(-64, 64, 1, false)
            else
                v = -solve(-alpha - 1, -alpha, 1, false)
                if v > alpha then v = -solve(-64, -alpha, 1, false) end
            end
        else
            if i == 1 or full then
                v = -search(depth - 1, -beta, -alpha, 1, false)
            else
                v = -search(depth - 1, -alpha - 1, -alpha, 1, false)
                if v > alpha then v = -search(depth - 1, -beta, -alpha, 1, false) end
            end
        end
        unmake()
        if stopped then break end
        scores[m] = v
        if v > best then
            best, bestMove = v, m
            if v > alpha and not full then alpha = v end
        end
    end
    return bestMove, best
end

-- Orders the root moves for the next iteration. Only the best move's score is exact; the
-- others are bounds that can tie with it, so the best move is put first explicitly (a
-- stopped iteration may only have searched the first move).
local function sortByScore(moves, scores, best)
    table.sort(moves, function(a, b)
        if a == best or b == best then return a == best end
        local sa, sb = scores[a] or -INF, scores[b] or -INF
        if sa ~= sb then return sa > sb end
        return a < b
    end)
end

--[[
Search the current position. opts (all optional):
  depth     deepest midgame iteration (default 60)
  movetime  ms; the search stops by then and plays the best move found
  solve     solve exactly once this many squares (or fewer) are empty
  noise     random spread added to root scores (weaker play); forces full-width root scores
  yield()   called every 1024 nodes, e.g. to coroutine.yield() back to a UI loop
Returns the best move's name (nil when the side to move must pass), its score, and
info = { depth, nodes, time, solved, exact }.
--]]
function M.think(opts)
    opts = opts or {}
    nodes, stopped, aborted = 0, false, false
    startTime = M.now()
    yieldFn = opts.yield
    for i = 0, 99 do histScore[i] = floor(histScore[i] / 8) end
    local moves = rootMoves()
    local info = { depth = 0, nodes = 0, solved = false }
    if #moves == 0 then return nil, 0, info end
    if #moves == 1 then return M.square_name(moves[1]), 0, info end
    local noise = opts.noise or 0
    local maxDepth = math.min(opts.depth or 60, 60)
    -- When an exact solve is due, the midgame search gets 30% of the time (it orders the
    -- moves, and is the answer if the solve runs out of time) and the solver the rest.
    local solving = opts.solve and nEmpty <= opts.solve and noise == 0
    local total = opts.movetime and opts.movetime / 1000 or nil
    hardLimit = total and (solving and total * 0.3 or total) or nil
    local soft = hardLimit and hardLimit * 0.4 or nil
    local scores = {}
    local bestMove, bestScore = moves[1], 0
    for d = 1, maxDepth do
        local m, v = rootSearch(d, moves, scores, noise > 0, false)
        if stopped then
            -- A partly searched iteration still searched the previous best first.
            if m and v > -INF then bestMove, bestScore = m, v end
            break
        end
        bestMove, bestScore = m, v
        info.depth = d
        sortByScore(moves, scores, bestMove)
        if d >= nEmpty then break end
        if soft and M.now() - startTime > soft then break end
    end
    if solving and not aborted then
        stopped, hardLimit = false, total
        local m, v = rootSearch(nEmpty, moves, {}, false, true)
        if not stopped and m then
            bestMove, bestScore = m, v * DISC
            info.solved, info.exact = true, v
        end
    end
    if noise > 0 then
        local pick, top = bestMove, -INF
        for _i, m in ipairs(moves) do
            local s = scores[m]
            if s then
                s = s + random(-noise, noise)
                if s > top then pick, top = m, s end
            end
        end
        bestMove = pick
    end
    stopped, yieldFn = false, nil
    info.nodes, info.time = nodes, M.now() - startTime
    return M.square_name(bestMove), bestScore, info
end

-- Asks a running think() to return now (the screen cancels the thinker with this).
function M.stop() stopped, aborted = true, true end

-- Exact final disc difference for the side to move (tests and analysis; no time limit).
function M.solve()
    nodes, stopped, aborted, hardLimit, yieldFn = 0, false, false, nil, nil
    return solve(-64, 64, 0, false), nodes
end

---------------------------------------------------------------------------
-- Game API
---------------------------------------------------------------------------
function M.square_name(s)
    if not s or s == 0 then return "pass" end
    return string.char(96 + s % 10) .. tostring(floor(s / 10))
end

function M.square_index(name)
    if name == "pass" then return 0 end
    local file, rank = name:byte(1) - 96, tonumber(name:sub(2))
    if not rank or file < 1 or file > 8 or rank < 1 or rank > 8 then return nil end
    return rank * 10 + file
end

-- Board kit coordinates (c from the left, r from the bottom) <-> square names.
function M.name_at(c, r) return string.char(97 + c) .. tostring(8 - r) end
function M.coords(name)
    return name:byte(1) - 97, 8 - tonumber(name:sub(2))
end

function M.new_game()
    for _i, s in ipairs(SQUARES) do sq[s] = EMPTY end
    sq[44], sq[55] = WHITE, WHITE     -- d4, e5
    sq[45], sq[54] = BLACK, BLACK     -- e4, d5
    side = BLACK
    history = {}
    rebuild()
end

-- 64 characters, rank 1 first, files a–h: "X" black, "O" white, anything else empty.
function M.set_board(text, to_move)
    local i = 0
    for ch in text:gmatch("%S") do
        i = i + 1
        local s = SQUARES[i]
        if s then sq[s] = (ch == "X") and BLACK or ((ch == "O") and WHITE or EMPTY) end
    end
    side = (to_move == "w") and WHITE or BLACK
    history = {}
    rebuild()
end

function M.get_board()
    local out = {}
    for _i, s in ipairs(SQUARES) do
        local v = sq[s]
        table.insert(out, (v == BLACK) and "X" or ((v == WHITE) and "O" or "-"))
    end
    return table.concat(out)
end

function M.legal_moves()
    local out = {}
    for _i, s in ipairs(SQUARES) do
        if sq[s] == EMPTY and canMove(s, side, 3 - side) then table.insert(out, M.square_name(s)) end
    end
    return out
end

function M.is_legal(name)
    local s = M.square_index(name)
    if not s then return false end
    if s == 0 then return M.must_pass() end
    return sq[s] == EMPTY and canMove(s, side, 3 - side)
end

-- The side to move has no move, but the other side does.
function M.must_pass()
    return countMoves(side) == 0 and countMoves(3 - side) > 0
end

function M.game_over()
    return countMoves(side) == 0 and countMoves(3 - side) == 0
end

-- Plays a square name, or "pass" when the side to move has no move. Returns true if played.
function M.play(name)
    local s = M.square_index(name)
    if not s then return false end
    if s == 0 then
        if not M.must_pass() then return false end
        pass()
    else
        if sq[s] ~= EMPTY or make(s) == 0 then return false end
    end
    table.insert(history, s)
    return true
end

function M.undo()
    local s = table.remove(history)
    if s == nil then return false end
    if s == 0 then pass() else unmake() end
    return true
end

function M.history()
    local out = {}
    for i, s in ipairs(history) do out[i] = M.square_name(s) end
    return out
end

function M.side_to_move() return (side == BLACK) and "b" or "w" end

function M.disc_at(name)
    local v = sq[M.square_index(name)]
    if v == BLACK then return "b" elseif v == WHITE then return "w" end
    return nil
end

function M.counts() return cnt[BLACK], cnt[WHITE] end
function M.empties() return nEmpty end

-- The last disc placed (skipping a pass after it) and the names of the discs it flipped.
function M.last_move()
    local out = {}
    local last = history[#history]
    if last == 0 then last = history[#history - 1] end
    if not last or last == 0 then return nil, out end
    -- A pass pushes nothing, so the top of the undo stack is still this move.
    local n = stack[sp - 1]
    for i = sp - 1 - n, sp - 2 do table.insert(out, M.square_name(stack[i])) end
    return M.square_name(last), out
end

-- nil while the game goes on; otherwise "b", "w" or "draw".
function M.result()
    if not M.game_over() then return nil end
    if cnt[BLACK] > cnt[WHITE] then return "b" elseif cnt[WHITE] > cnt[BLACK] then return "w" end
    return "draw"
end

-- Internal state for tests: hash halves recomputed from scratch must match.
function M.debug_state() return hA, hB, cnt[1], cnt[2], nEmpty end

M.new_game()

return M
