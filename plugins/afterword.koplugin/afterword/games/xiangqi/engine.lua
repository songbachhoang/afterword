--[[
Afterword — a Xiangqi (Chinese chess) engine in pure Lua, written for LuaJIT (KOReader) and testable
on desktop. Same design as afterword/games/chess/engine.lua.

Board:  11x14 mailbox. Square = (rank + 2) * 11 + file, file 0..8 (a..i, from red's left),
        rank 0..9 (1..10, red's back rank is rank 1). Two border rows above and below and
        two border columns (9, 10, which also serve as -2, -1) hold OFF, so horse and
        elephant jumps never leave the array.
Pieces: type + 8*color. Red (moves first, at the bottom) K A E H R C P = 1..7, black = 9..15.
Moves:  from + to*256. As text: from and to as file letter + rank number, "h3e3", "a10a9"
        (the notation Fairy-Stockfish uses, so tests can compare move lists directly).
FEN:    Fairy-Stockfish xiangqi FEN, rank 10 first; K A B N R C P (red upper case),
        side "w" = red, "b" = black.
Rules:  generals and advisors stay in the palace; elephants move two diagonally, are blocked
        at the eye and never cross the river; horses are hobbled by a piece next to them;
        cannons capture by jumping exactly one piece; soldiers go sideways after the river;
        the generals may never face each other on an open file; a side with no legal moves
        loses; threefold repetition and 60 moves without a capture are draws (perpetual-check
        rules are not implemented).
Search: iterative deepening, aspiration windows, PVS alpha-beta, transposition table, null
        move, reverse futility, late move reductions and pruning, killers and history, check
        extension, quiescence search.
Eval:   material plus piece-square tables, kept incrementally in make/unmake.
--]]

local bit = require("bit")
local band, bxor, lshift, rshift = bit.band, bit.bxor, bit.lshift, bit.rshift
local floor, min, max, log = math.floor, math.min, math.max, math.log
local has_ffi, ffi = pcall(require, "ffi")

-- Same reason as the chess engine: the search overflows LuaJIT's default trace cache.
if jit and jit.opt then jit.opt.start("maxtrace=4000", "maxmcode=8192") end

local M = {}

local EMPTY, OFF = 0, 16
local KING, ADVISOR, ELEPHANT, HORSE, ROOK, CANNON, PAWN = 1, 2, 3, 4, 5, 6, 7
local RED, BLACK = 0, 1
local INF, MATE, MATE_BOUND = 32000, 31000, 30000
local MAXPLY = 64
local EXACT, LOWER, UPPER = 1, 2, 3
local NSQ = 154
local DRAW_PLIES = 120          -- 60 moves each without a capture

local function SQ(c, r) return (r + 2) * 11 + c end
local FILE, RANK = {}, {}
local SQUARES = {}               -- the 90 real squares, rank 1 first
for sq = 0, NSQ - 1 do FILE[sq], RANK[sq] = -1, -1 end
for r = 0, 9 do
    for c = 0, 8 do
        local sq = SQ(c, r)
        FILE[sq], RANK[sq] = c, r
        SQUARES[#SQUARES + 1] = sq
    end
end

-- PALACE[color][sq], HALF[color][sq] (that color's side of the river).
local PALACE, HALF = { [0] = {}, [1] = {} }, { [0] = {}, [1] = {} }
for sq = 0, NSQ - 1 do
    local c, r = FILE[sq], RANK[sq]
    local on = c >= 0
    PALACE[RED][sq] = on and c >= 3 and c <= 5 and r <= 2
    PALACE[BLACK][sq] = on and c >= 3 and c <= 5 and r >= 7
    HALF[RED][sq] = on and r <= 4
    HALF[BLACK][sq] = on and r >= 5
end

local ORTH = { 11, -11, 1, -1 }
local DIAG = { 12, 10, -10, -12 }
-- Horse moves: the leg (next to the horse) must be empty.
local HORSE_LEG = { 11, 11, -11, -11, 1, 1, -1, -1 }
local HORSE_TO = { 23, 21, -21, -23, 13, -9, 9, -13 }
-- Horse attacks seen from the target: a horse at sq + HA_FROM hits sq when sq + HA_LEG is empty.
local HA_LEG = { 12, 12, 10, 10, -10, -10, -12, -12 }
local HA_FROM = { 13, 23, 9, 21, -9, -21, -13, -23 }

---------------------------------------------------------------------------
-- Position state
---------------------------------------------------------------------------
local board = {}
for i = -30, NSQ + 30 do board[i] = OFF end   -- a margin, for pieces set up off their usual points
local side, rev = RED, 0         -- rev: plies since the last capture
local kingSq = { [0] = 0, [1] = 0 }
local hlo, hhi = 0, 0            -- 64-bit Zobrist key as two 32-bit halves
local score = 0                  -- red-minus-black material + piece-square score
local count = {}
for p = 0, 16 do count[p] = 0 end
local startSide, startFull = RED, 1

local gp = 0
local hMove, hCap, hRev, hLo, hHi, hScore = {}, {}, {}, {}, {}, {}
local repLo, repHi = {}, {}

---------------------------------------------------------------------------
-- Zobrist keys
---------------------------------------------------------------------------
local seed = 0x1F123BB5
local function rnd()
    seed = bxor(seed, lshift(seed, 13))
    seed = bxor(seed, rshift(seed, 17))
    seed = bxor(seed, lshift(seed, 5))
    return seed
end
local zLo, zHi = {}, {}
for p = 0, 16 do
    zLo[p], zHi[p] = {}, {}
    for sq = 0, NSQ - 1 do zLo[p][sq] = rnd(); zHi[p][sq] = rnd() end
end
local zSideLo, zSideHi = rnd(), rnd()

---------------------------------------------------------------------------
-- Evaluation tables: value of each piece on each point, from red's side, rank 10 first.
---------------------------------------------------------------------------
local TABLES = {
    [KING] = {
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0, -30, -25, -30, 0, 0, 0,
        0, 0, 0, -15, -10, -15, 0, 0, 0,
        0, 0, 0,  -5,   0,  -5, 0, 0, 0 },
    [ADVISOR] = {
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0,   0,   0,   0, 0, 0, 0,
        0, 0, 0, 115,   0, 115, 0, 0, 0,
        0, 0, 0,   0, 125,   0, 0, 0, 0,
        0, 0, 0, 120,   0, 120, 0, 0, 0 },
    [ELEPHANT] = {
          0, 0,   0, 0,   0, 0,   0, 0,   0,
          0, 0,   0, 0,   0, 0,   0, 0,   0,
          0, 0,   0, 0,   0, 0,   0, 0,   0,
          0, 0,   0, 0,   0, 0,   0, 0,   0,
          0, 0,   0, 0,   0, 0,   0, 0,   0,
          0, 0, 112, 0,   0, 0, 112, 0,   0,
          0, 0,   0, 0,   0, 0,   0, 0,   0,
        110, 0,   0, 0, 125, 0,   0, 0, 110,
          0, 0,   0, 0,   0, 0,   0, 0,   0,
          0, 0, 120, 0,   0, 0, 120, 0,   0 },
    [HORSE] = {
        260, 260, 265, 270, 260, 270, 265, 260, 260,
        265, 280, 290, 285, 270, 285, 290, 280, 265,
        270, 290, 295, 305, 290, 305, 295, 290, 270,
        270, 290, 300, 300, 300, 300, 300, 290, 270,
        265, 285, 290, 295, 295, 295, 290, 285, 265,
        265, 280, 285, 290, 290, 290, 285, 280, 265,
        260, 270, 280, 285, 280, 285, 280, 270, 260,
        255, 265, 275, 275, 275, 275, 275, 265, 255,
        250, 255, 260, 260, 245, 260, 260, 255, 250,
        240, 245, 250, 250, 240, 250, 250, 245, 240 },
    [ROOK] = {
        610, 615, 612, 620, 620, 620, 612, 615, 610,
        610, 620, 615, 625, 640, 625, 615, 620, 610,
        605, 612, 610, 620, 625, 620, 610, 612, 605,
        605, 615, 615, 620, 625, 620, 615, 615, 605,
        605, 615, 615, 620, 620, 620, 615, 615, 605,
        600, 615, 610, 615, 620, 615, 610, 615, 600,
        595, 605, 600, 610, 610, 610, 600, 605, 595,
        590, 600, 595, 605, 605, 605, 595, 600, 590,
        590, 600, 595, 605, 590, 605, 595, 600, 590,
        580, 595, 590, 600, 580, 600, 590, 595, 580 },
    [CANNON] = {
        290, 290, 285, 280, 280, 280, 285, 290, 290,
        285, 285, 285, 280, 275, 280, 285, 285, 285,
        285, 285, 285, 285, 290, 285, 285, 285, 285,
        285, 285, 285, 285, 290, 285, 285, 285, 285,
        285, 285, 285, 285, 290, 285, 285, 285, 285,
        285, 285, 290, 285, 295, 285, 290, 285, 285,
        285, 285, 285, 285, 290, 285, 285, 285, 285,
        285, 290, 290, 290, 300, 290, 290, 290, 285,
        285, 285, 285, 290, 290, 290, 285, 285, 285,
        285, 285, 285, 290, 290, 290, 285, 285, 285 },
    [PAWN] = {
        30, 30,  30,  40,  50,  40,  30, 30, 30,
        60, 80, 100, 130, 140, 130, 100, 80, 60,
        60, 80,  95, 110, 120, 110,  95, 80, 60,
        55, 70,  80,  90,  95,  90,  80, 70, 55,
        50, 55,  60,  70,  75,  70,  60, 55, 50,
        20,  0,  25,   0,  30,   0,  25,  0, 20,
        20,  0,  20,   0,  25,   0,  20,  0, 20,
         0,  0,   0,   0,   0,   0,   0,  0,  0,
         0,  0,   0,   0,   0,   0,   0,  0,  0,
         0,  0,   0,   0,   0,   0,   0,  0,  0 },
}

-- PST[piece][sq]: signed (black negative).
local PST = {}
for p = 0, 16 do
    PST[p] = {}
    for sq = 0, NSQ - 1 do PST[p][sq] = 0 end
end
for t = KING, PAWN do
    for r = 0, 9 do
        for c = 0, 8 do
            PST[t][SQ(c, r)] = TABLES[t][1 + (9 - r) * 9 + c]
            PST[t + 8][SQ(c, r)] = -TABLES[t][1 + r * 9 + (8 - c)]
        end
    end
end

-- Values for move ordering and pruning, by piece type.
local VAL = { [0] = 0, 5000, 120, 120, 270, 600, 285, 60 }

---------------------------------------------------------------------------
-- Board primitives
---------------------------------------------------------------------------
local function putPiece(p, sq)
    board[sq] = p
    hlo = bxor(hlo, zLo[p][sq]); hhi = bxor(hhi, zHi[p][sq])
    score = score + PST[p][sq]
    count[p] = count[p] + 1
end

local function takePiece(sq)
    local p = board[sq]
    board[sq] = EMPTY
    hlo = bxor(hlo, zLo[p][sq]); hhi = bxor(hhi, zHi[p][sq])
    score = score - PST[p][sq]
    count[p] = count[p] - 1
    return p
end

-- Is sq attacked by color `by`? Exact for a general's square, which is all the rules need;
-- for other squares it is used only to order moves. A general on the same open file
-- counts as an attack: that is the flying-general rule.
local function attacked(sq, by)
    local base = 8 * by
    local kR, kC, kK = base + ROOK, base + CANNON, base + KING
    for i = 1, 4 do
        local d = ORTH[i]
        local s = sq + d
        local q = board[s]
        while q == EMPTY do s = s + d; q = board[s] end
        if q == kR then return true end
        if q == kK and (i <= 2 or (s == sq + d and PALACE[by][sq])) then return true end
        if q ~= OFF then
            s = s + d
            q = board[s]
            while q == EMPTY do s = s + d; q = board[s] end
            if q == kC then return true end
        end
    end
    local kH = base + HORSE
    for i = 1, 8 do
        if board[sq + HA_FROM[i]] == kH and board[sq + HA_LEG[i]] == EMPTY then return true end
    end
    local kP = base + PAWN
    if by == RED then
        if board[sq - 11] == kP then return true end
        if HALF[BLACK][sq] and (board[sq - 1] == kP or board[sq + 1] == kP) then return true end
    else
        if board[sq + 11] == kP then return true end
        if HALF[RED][sq] and (board[sq - 1] == kP or board[sq + 1] == kP) then return true end
    end
    if PALACE[by][sq] then
        local kA = base + ADVISOR
        for i = 1, 4 do if board[sq + DIAG[i]] == kA then return true end end
    end
    if HALF[by][sq] then
        local kE = base + ELEPHANT
        for i = 1, 4 do
            local d = DIAG[i]
            if board[sq + 2 * d] == kE and board[sq + d] == EMPTY then return true end
        end
    end
    return false
end

local function inCheck(c)
    local k = kingSq[c]
    return k ~= 0 and attacked(k, 1 - c)
end

---------------------------------------------------------------------------
-- Move generation (pseudo-legal; makeMove rejects moves that leave the general attacked)
---------------------------------------------------------------------------
local mlists, mscores = {}, {}
for i = 0, MAXPLY + 4 do mlists[i], mscores[i] = {}, {} end
local GENPLY = MAXPLY + 2   -- scratch list for API calls

local function genMoves(ply, capsOnly)
    local list = mlists[ply]
    local n = 0
    local us = side
    local lo, hi, elo, ehi
    if us == RED then lo, hi, elo, ehi = 1, 7, 9, 15 else lo, hi, elo, ehi = 9, 15, 1, 7 end
    local base = 8 * us
    local palace, half = PALACE[us], HALF[us]
    for k = 1, 90 do
        local sq = SQUARES[k]
        local p = board[sq]
        if p >= lo and p <= hi then
            local t = p - base
            if t == ROOK then
                for i = 1, 4 do
                    local d = ORTH[i]
                    local to = sq + d
                    while true do
                        local q = board[to]
                        if q == EMPTY then
                            if not capsOnly then n = n + 1; list[n] = sq + to * 256 end
                        else
                            if q >= elo and q <= ehi then n = n + 1; list[n] = sq + to * 256 end
                            break
                        end
                        to = to + d
                    end
                end
            elseif t == CANNON then
                for i = 1, 4 do
                    local d = ORTH[i]
                    local to = sq + d
                    local q = board[to]
                    while q == EMPTY do
                        if not capsOnly then n = n + 1; list[n] = sq + to * 256 end
                        to = to + d
                        q = board[to]
                    end
                    if q ~= OFF then         -- the screen; capture the next piece beyond it
                        to = to + d
                        q = board[to]
                        while q == EMPTY do to = to + d; q = board[to] end
                        if q >= elo and q <= ehi then n = n + 1; list[n] = sq + to * 256 end
                    end
                end
            elseif t == HORSE then
                for i = 1, 8 do
                    if board[sq + HORSE_LEG[i]] == EMPTY then
                        local to = sq + HORSE_TO[i]
                        local q = board[to]
                        if q == EMPTY then
                            if not capsOnly then n = n + 1; list[n] = sq + to * 256 end
                        elseif q >= elo and q <= ehi then
                            n = n + 1; list[n] = sq + to * 256
                        end
                    end
                end
            elseif t == PAWN then
                local fwd = (us == RED) and 11 or -11
                local to = sq + fwd
                local q = board[to]
                if q == EMPTY then
                    if not capsOnly then n = n + 1; list[n] = sq + to * 256 end
                elseif q >= elo and q <= ehi then
                    n = n + 1; list[n] = sq + to * 256
                end
                if not half[sq] then
                    for dx = -1, 1, 2 do
                        to = sq + dx
                        q = board[to]
                        if q == EMPTY then
                            if not capsOnly then n = n + 1; list[n] = sq + to * 256 end
                        elseif q >= elo and q <= ehi then
                            n = n + 1; list[n] = sq + to * 256
                        end
                    end
                end
            else
                -- General (one step straight), advisor (one diagonal) inside the palace;
                -- elephant (two diagonal, eye empty) on its own side of the river.
                for i = 1, 4 do
                    local to, ok
                    if t == KING then
                        to = sq + ORTH[i]; ok = palace[to]
                    elseif t == ADVISOR then
                        to = sq + DIAG[i]; ok = palace[to]
                    else
                        to = sq + 2 * DIAG[i]; ok = half[to] and board[sq + DIAG[i]] == EMPTY
                    end
                    if ok then
                        local q = board[to]
                        if q == EMPTY then
                            if not capsOnly then n = n + 1; list[n] = sq + to * 256 end
                        elseif q >= elo and q <= ehi then
                            n = n + 1; list[n] = sq + to * 256
                        end
                    end
                end
            end
        end
    end
    return n
end

---------------------------------------------------------------------------
-- Make / unmake
---------------------------------------------------------------------------
local function unmakeMove()
    local m = hMove[gp]
    local from, to = band(m, 255), rshift(m, 8)
    side = 1 - side
    local p = board[to]
    board[from] = p
    board[to] = hCap[gp]
    if p == KING + 8 * side then kingSq[side] = from end
    local cap = hCap[gp]
    if cap ~= EMPTY then count[cap] = count[cap] + 1 end
    rev, hlo, hhi, score = hRev[gp], hLo[gp], hHi[gp], hScore[gp]
    gp = gp - 1
end

-- Returns false (with the position unchanged) if the move leaves the mover's general
-- attacked (which includes facing the other general).
local function makeMove(m)
    local from, to = band(m, 255), rshift(m, 8)
    gp = gp + 1
    hMove[gp], hRev[gp], hLo[gp], hHi[gp], hScore[gp] = m, rev, hlo, hhi, score
    local us = side
    local cap = board[to]
    if cap ~= EMPTY then takePiece(to) end
    hCap[gp] = cap
    local p = takePiece(from)
    putPiece(p, to)
    if p == KING + 8 * us then kingSq[us] = to end
    if cap ~= EMPTY then rev = 0 else rev = rev + 1 end
    side = 1 - us
    hlo = bxor(hlo, zSideLo); hhi = bxor(hhi, zSideHi)
    repLo[gp], repHi[gp] = hlo, hhi
    if inCheck(us) then
        unmakeMove()
        return false
    end
    return true
end

local function makeNull()
    gp = gp + 1
    hMove[gp], hCap[gp], hRev[gp], hLo[gp], hHi[gp], hScore[gp] = 0, EMPTY, rev, hlo, hhi, score
    rev = 0   -- repetition scans stop at a null move
    side = 1 - side
    hlo = bxor(hlo, zSideLo); hhi = bxor(hhi, zSideHi)
    repLo[gp], repHi[gp] = hlo, hhi
end

local function unmakeNull()
    side = 1 - side
    rev, hlo, hhi = hRev[gp], hLo[gp], hHi[gp]
    gp = gp - 1
end

local function isRepetition()
    local stop = gp - rev
    if stop < 0 then stop = 0 end
    local i = gp - 4
    while i >= stop do
        if repLo[i] == hlo and repHi[i] == hhi then return true end
        i = i - 2
    end
    return false
end

---------------------------------------------------------------------------
-- Evaluation
---------------------------------------------------------------------------
-- Chariots, horses, cannons and soldiers: without any of them a side cannot mate.
local function attackers(c)
    local b = 8 * c
    return count[b + HORSE] + count[b + ROOK] + count[b + CANNON] + count[b + PAWN]
end

local function evaluate()
    local s = score
    if s > 0 and attackers(RED) == 0 then s = floor(s / 8)
    elseif s < 0 and attackers(BLACK) == 0 then s = floor(s / 8) end
    if side == BLACK then s = -s end
    return s + 10
end

local function hasPieces(c)
    local b = 8 * c
    return count[b + HORSE] + count[b + ROOK] + count[b + CANNON] > 0
end

---------------------------------------------------------------------------
-- Transposition table
---------------------------------------------------------------------------
local ttKey, ttMove, ttScore, ttInfo, ttMask

local function newIntArray(n)
    if has_ffi then return ffi.new("int32_t[?]", n) end
    local a = {}
    for i = 0, n - 1 do a[i] = 0 end
    return a
end

function M.set_hash_mb(mb)
    local entries = 1
    while entries * 2 * 16 <= mb * 1024 * 1024 do entries = entries * 2 end
    ttKey, ttMove, ttScore, ttInfo = newIntArray(entries), newIntArray(entries), newIntArray(entries), newIntArray(entries)
    ttMask = entries - 1
end
M.set_hash_mb(8)

local function clearTT()
    for i = 0, ttMask do ttInfo[i] = 0 end
end

---------------------------------------------------------------------------
-- Search
---------------------------------------------------------------------------
M.now = os.clock      -- seconds; KOReader can swap in a wall clock
local nodes, stopped = 0, false
local startTime, hardLimit, nodeLimit = 0, nil, nil
local yieldFn = nil
local rootBest, rootScore = 0, 0
local killer1, killer2 = {}, {}
local hist = {}
for i = 0, 16 * 256 do hist[i] = 0 end
local lmrT = {}
for d = 1, 64 do
    lmrT[d] = {}
    for n = 1, 64 do lmrT[d][n] = floor(0.75 + log(d) * log(n) / 2.25) end
end

local function ageHistory(div)
    for i = 0, 16 * 256 do hist[i] = floor(hist[i] / div) end
end

local function checkTime()
    if hardLimit and M.now() - startTime >= hardLimit then stopped = true end
    if nodeLimit and nodes >= nodeLimit then stopped = true end
    if yieldFn then yieldFn() end
end

local function scoreMoves(ply, n, ttm)
    local list, sc = mlists[ply], mscores[ply]
    local k1, k2 = killer1[ply], killer2[ply]
    local them = 1 - side
    for i = 1, n do
        local m = list[i]
        local s
        if m == ttm then
            s = 10000000
        else
            local from, to = band(m, 255), rshift(m, 8)
            local victim = board[to]
            if victim ~= EMPTY then
                local vt = band(victim, 7)
                local at = band(board[from], 7)
                if VAL[at] > VAL[vt] and attacked(to, them) then
                    s = -200000 + VAL[vt]        -- probably losing: after quiet moves
                else
                    s = 1000000 + VAL[vt] * 16 - VAL[at]
                end
            elseif m == k1 then
                s = 800000
            elseif m == k2 then
                s = 700000
            else
                s = hist[board[from] * 256 + to]
            end
        end
        sc[i] = s
    end
end

local qsearch
qsearch = function(alpha, beta, ply)
    nodes = nodes + 1
    if band(nodes, 1023) == 0 then checkTime() end
    if stopped then return 0 end
    local stand = evaluate()
    if ply >= MAXPLY then return stand end
    if stand >= beta then return stand end
    if stand > alpha then alpha = stand end
    local n = genMoves(ply, true)
    local list, sc = mlists[ply], mscores[ply]
    local them = 1 - side
    local k = 0
    for i = 1, n do
        local m = list[i]
        local from, to = band(m, 255), rshift(m, 8)
        local vt = band(board[to], 7)
        local at = band(board[from], 7)
        local gain = VAL[vt]
        if stand + gain + 200 >= alpha and not (VAL[at] > gain and attacked(to, them)) then
            k = k + 1
            list[k] = m
            sc[k] = gain * 16 - VAL[at]
        end
    end
    local best = stand
    for i = 1, k do
        local bi, bs = i, sc[i]
        for j = i + 1, k do if sc[j] > bs then bi, bs = j, sc[j] end end
        local m = list[bi]
        list[bi], sc[bi] = list[i], sc[i]
        list[i], sc[i] = m, bs
        if makeMove(m) then
            local s = -qsearch(-beta, -alpha, ply + 1)
            unmakeMove()
            if stopped then return 0 end
            if s > best then
                best = s
                if s > alpha then
                    alpha = s
                    if s >= beta then break end
                end
            end
        end
    end
    return best
end

local search
search = function(depth, alpha, beta, ply, allowNull)
    nodes = nodes + 1
    if band(nodes, 1023) == 0 then checkTime() end
    if stopped then return 0 end
    local us = side
    local them = 1 - us
    local check = inCheck(us)
    if check then depth = depth + 1 end
    if depth <= 0 then return qsearch(alpha, beta, ply) end
    if ply > 0 then
        if rev >= DRAW_PLIES or isRepetition() then return 0 end
        if ply >= MAXPLY then return evaluate() end
        local ma, mb = -MATE + ply, MATE - ply - 1
        if alpha < ma then alpha = ma end
        if beta > mb then beta = mb end
        if alpha >= beta then return alpha end
    end
    local pv = beta - alpha > 1

    local idx = band(hlo, ttMask)
    local ttm = 0
    if ttKey[idx] == hhi and ttInfo[idx] ~= 0 then
        ttm = ttMove[idx]
        local info = ttInfo[idx]
        if not pv and rshift(info, 2) >= depth then
            local s = ttScore[idx]
            if s > MATE_BOUND then s = s - ply elseif s < -MATE_BOUND then s = s + ply end
            local flag = band(info, 3)
            if flag == EXACT or (flag == LOWER and s >= beta) or (flag == UPPER and s <= alpha) then
                return s
            end
        end
    end

    local staticEval = check and -INF or evaluate()
    if not pv and not check and beta < MATE_BOUND and beta > -MATE_BOUND then
        if depth <= 6 and staticEval - 90 * depth >= beta then return staticEval end
        if allowNull and depth >= 3 and staticEval >= beta and hasPieces(us) then
            makeNull()
            local s = -search(depth - 4 - floor(depth / 6), -beta, -beta + 1, ply + 1, false)
            unmakeNull()
            if stopped then return 0 end
            if s >= beta then
                if s > MATE_BOUND then s = beta end
                return s
            end
        end
    end
    if depth >= 4 and ttm == 0 then depth = depth - 1 end

    local n = genMoves(ply, false)
    scoreMoves(ply, n, ttm)
    local list, sc = mlists[ply], mscores[ply]
    local best, bestMove, legal = -INF, 0, 0
    local origAlpha = alpha
    for i = 1, n do
        local bi, bs = i, sc[i]
        for j = i + 1, n do if sc[j] > bs then bi, bs = j, sc[j] end end
        local m = list[bi]
        list[bi], sc[bi] = list[i], sc[i]
        list[i], sc[i] = m, bs
        local from, to = band(m, 255), rshift(m, 8)
        local quiet = board[to] == EMPTY
        local histIdx = board[from] * 256 + to
        if makeMove(m) then
            legal = legal + 1
            local givesCheck = inCheck(them)
            local prune = false
            if not pv and not check and quiet and not givesCheck and best > -MATE_BOUND then
                if depth <= 4 and legal > 3 + depth * depth then prune = true
                elseif depth <= 3 and staticEval + 120 + 100 * depth <= alpha then prune = true end
            end
            if prune then
                unmakeMove()
            else
                local s
                if legal == 1 then
                    s = -search(depth - 1, -beta, -alpha, ply + 1, true)
                else
                    local R = 0
                    if depth >= 3 and quiet and not check and not givesCheck then
                        R = lmrT[min(depth, 64)][min(legal, 64)]
                        if pv then R = R - 1 end
                        if m == killer1[ply] or m == killer2[ply] then R = R - 1 end
                        if R < 0 then R = 0 elseif R > depth - 2 then R = depth - 2 end
                    end
                    s = -search(depth - 1 - R, -alpha - 1, -alpha, ply + 1, true)
                    if s > alpha and R > 0 then s = -search(depth - 1, -alpha - 1, -alpha, ply + 1, true) end
                    if s > alpha and s < beta then s = -search(depth - 1, -beta, -alpha, ply + 1, true) end
                end
                unmakeMove()
                if stopped then return 0 end
                if s > best then
                    best, bestMove = s, m
                    if s > alpha then
                        alpha = s
                        if ply == 0 then rootBest, rootScore = m, s end
                        if s >= beta then
                            if quiet then
                                if killer1[ply] ~= m then killer2[ply] = killer1[ply]; killer1[ply] = m end
                                hist[histIdx] = hist[histIdx] + depth * depth
                                if hist[histIdx] > 400000 then ageHistory(2) end
                            end
                            break
                        end
                    end
                end
            end
        end
    end
    -- No legal move loses in Xiangqi, in check or not.
    if legal == 0 then return -MATE + ply end

    local flag = (best >= beta) and LOWER or ((best > origAlpha) and EXACT or UPPER)
    local s = best
    if s > MATE_BOUND then s = s + ply elseif s < -MATE_BOUND then s = s - ply end
    ttKey[idx], ttScore[idx], ttInfo[idx] = hhi, s, depth * 4 + flag
    ttMove[idx] = (bestMove ~= 0) and bestMove or ttm
    return best
end

---------------------------------------------------------------------------
-- Notation helpers
---------------------------------------------------------------------------
local FILES = "abcdefghi"
local PIECE_OF_CHAR = { K = 1, A = 2, B = 3, N = 4, R = 5, C = 6, P = 7,
                        k = 9, a = 10, b = 11, n = 12, r = 13, c = 14, p = 15 }
local CHAR_OF_PIECE = {}
for ch, p in pairs(PIECE_OF_CHAR) do CHAR_OF_PIECE[p] = ch end
-- Accept the other common letters too (E elephant, H horse).
PIECE_OF_CHAR.E, PIECE_OF_CHAR.e, PIECE_OF_CHAR.H, PIECE_OF_CHAR.h = 3, 11, 4, 12

local function sqName(sq)
    return FILES:sub(FILE[sq] + 1, FILE[sq] + 1) .. tostring(RANK[sq] + 1)
end

function M.move_to_text(m)
    if not m or m == 0 then return nil end
    return sqName(band(m, 255)) .. sqName(rshift(m, 8))
end

-- (from file, from rank, to file, to rank), 0-based, for a move given as text.
function M.parse(text)
    local f1, r1, f2, r2 = text:match("^([a-i])(%d+)([a-i])(%d+)$")
    if not f1 then return nil end
    return FILES:find(f1, 1, true) - 1, tonumber(r1) - 1, FILES:find(f2, 1, true) - 1, tonumber(r2) - 1
end

local function legalMoves()
    local n = genMoves(GENPLY, false)
    local src, out = mlists[GENPLY], {}
    for i = 1, n do
        local m = src[i]
        if makeMove(m) then unmakeMove(); out[#out + 1] = m end
    end
    return out
end

local function findMove(text)
    for _, m in ipairs(legalMoves()) do
        if M.move_to_text(m) == text then return m end
    end
    return nil
end

local function getPV(maxLen)
    local pv, made = {}, 0
    for _ = 1, maxLen do
        local idx = band(hlo, ttMask)
        if ttKey[idx] ~= hhi or ttInfo[idx] == 0 then break end
        local m = ttMove[idx]
        local ok = false
        for _, lm in ipairs(legalMoves()) do if lm == m then ok = true; break end end
        if not ok or not makeMove(m) then break end
        made = made + 1
        pv[made] = M.move_to_text(m)
        if isRepetition() then break end
    end
    for _ = 1, made do unmakeMove() end
    return pv
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------
M.STARTPOS = "rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR w - - 0 1"

-- Lessons may leave out a general; positions then simply have no checks for that side.
function M.set_fen(fen)
    local parts = {}
    for w in fen:gmatch("%S+") do parts[#parts + 1] = w end
    for i = 0, NSQ - 1 do board[i] = OFF end
    for k = 1, 90 do board[SQUARES[k]] = EMPTY end
    for p = 0, 16 do count[p] = 0 end
    hlo, hhi, score = 0, 0, 0
    kingSq[RED], kingSq[BLACK] = 0, 0
    local rank, file = 9, 0
    for ch in parts[1]:gmatch(".") do
        if ch == "/" then
            rank, file = rank - 1, 0
        elseif ch:match("%d") then
            file = file + tonumber(ch)
        else
            local p = PIECE_OF_CHAR[ch]
            if p and rank >= 0 and file <= 8 then
                local sq = SQ(file, rank)
                putPiece(p, sq)
                if band(p, 7) == KING then kingSq[(p > 8) and BLACK or RED] = sq end
            end
            file = file + 1
        end
    end
    side = (parts[2] == "b") and BLACK or RED
    if side == BLACK then hlo = bxor(hlo, zSideLo); hhi = bxor(hhi, zSideHi) end
    rev = tonumber(parts[5] or "0") or 0
    startFull = tonumber(parts[6] or "1") or 1
    startSide = side
    gp = 0
    repLo[0], repHi[0] = hlo, hhi
end

function M.get_fen()
    local rows = {}
    for rank = 9, 0, -1 do
        local row, empty = "", 0
        for file = 0, 8 do
            local p = board[SQ(file, rank)]
            if p == EMPTY then
                empty = empty + 1
            else
                if empty > 0 then row = row .. empty; empty = 0 end
                row = row .. CHAR_OF_PIECE[p]
            end
        end
        if empty > 0 then row = row .. empty end
        rows[#rows + 1] = row
    end
    local full = startFull + floor((gp + ((startSide == BLACK) and 1 or 0)) / 2)
    return table.concat(rows, "/") .. " " .. ((side == RED) and "w" or "b") .. " - - " .. rev .. " " .. full
end

function M.new_game()
    clearTT()
    for i = 0, 16 * 256 do hist[i] = 0 end
    M.set_fen(M.STARTPOS)
end

-- Plays a move given as text ("h3e3"). Returns true if it was legal.
function M.play(text)
    local m = findMove(text)
    if not m then return false end
    makeMove(m)
    return true
end

function M.undo()
    if gp > 0 then unmakeMove(); return true end
    return false
end

function M.legal_moves()
    local out = {}
    for _, m in ipairs(legalMoves()) do out[#out + 1] = M.move_to_text(m) end
    return out
end

-- "w" (red) or "b" (black), as in the FEN.
function M.side_to_move() return (side == RED) and "w" or "b" end
function M.in_check() return inCheck(side) end

-- Piece on point (file, rank), both 0-based from red's bottom left: a FEN letter or nil.
function M.piece_at(c, r)
    local p = board[SQ(c, r)]
    if p == EMPTY or p == OFF then return nil end
    return CHAR_OF_PIECE[p]
end

-- The side to move's general when it is in check: file, rank; otherwise nil.
function M.checked_general()
    if not inCheck(side) then return nil end
    local k = kingSq[side]
    return FILE[k], RANK[k]
end

-- Game result of the current position, or nil while the game goes on.
--   "checkmate" / "stalemate": the side to move has no legal move and loses
--   "repetition": the same position for the third time (draw)
--   "sixty-move": 60 moves each without a capture (draw)
--   "insufficient": neither side has a piece that can give mate (draw)
function M.status()
    if #legalMoves() == 0 then return inCheck(side) and "checkmate" or "stalemate" end
    if attackers(RED) == 0 and attackers(BLACK) == 0 then return "insufficient" end
    local reps, i = 0, gp - 2
    local stop = max(gp - rev, 0)
    while i >= stop do
        if repLo[i] == hlo and repHi[i] == hhi then reps = reps + 1 end
        i = i - 2
    end
    if reps >= 2 then return "repetition" end
    if rev >= DRAW_PLIES then return "sixty-move" end
    return nil
end

-- WXF notation for a legal move given as text, before it is played: the piece letter
-- (K general, A advisor, E elephant, H horse, R chariot, C cannon, P soldier), the file it
-- starts on (1-9, counted from the mover's right), then "+" forward, "-" back or "=" sideways,
-- then for a straight move forward or back the number of points moved, and for a sideways
-- move or any move of a diagonal piece (A, E, H) the file reached.
-- Two like pieces on one file: a front/rear marker before the letter takes the place of the
-- file number, "+" for the front one and "-" for the rear one ("+R=4", "-R+2"). Three or more
-- (soldiers only) are numbered from the front instead ("1P+1", "2P=6"). Advisors and
-- elephants keep the file number: which way they move already tells the two apart.
-- Examples: C2=5, H8+7, R9+1, K5-1, A4+5, +R=4.
local LETTER = { "K", "A", "E", "H", "R", "C", "P" }
M.LETTER = LETTER
function M.notation(text)
    local m = findMove(text)
    if not m then return text end
    local from, to = band(m, 255), rshift(m, 8)
    local p = board[from]
    local t, c = band(p, 7), (p > 8) and BLACK or RED
    local function num(f) return (c == RED) and (9 - f) or (f + 1) end
    local fwd = (c == RED) and 1 or -1
    local dr = (RANK[to] - RANK[from]) * fwd
    local s
    -- Like pieces on the same file, front first.
    local same = {}
    if t ~= ADVISOR and t ~= ELEPHANT then
        for r = 0, 9 do
            local sq = SQ(FILE[from], r)
            if board[sq] == p then same[#same + 1] = sq end
        end
    end
    if #same >= 2 then
        table.sort(same, function(a, b) return RANK[a] * fwd > RANK[b] * fwd end)
        local idx = 1
        for k, sq in ipairs(same) do if sq == from then idx = k end end
        if #same == 2 then s = ((idx == 1) and "+" or "-") .. LETTER[t]
        else s = idx .. LETTER[t] end
    else
        s = LETTER[t] .. num(FILE[from])
    end
    if dr == 0 then
        return s .. "=" .. num(FILE[to])
    end
    s = s .. ((dr > 0) and "+" or "-")
    if t == ADVISOR or t == ELEPHANT or t == HORSE then
        return s .. num(FILE[to])
    end
    return s .. math.abs(dr)
end

-- Ends a running think() as soon as possible; it still returns its best move so far.
function M.stop() stopped = true end

function M.perft(depth, ply)
    ply = ply or 0
    if depth == 0 then return 1 end
    local n = genMoves(ply, false)
    local list, total = mlists[ply], 0
    for i = 1, n do
        if makeMove(list[i]) then
            total = total + ((depth == 1) and 1 or M.perft(depth - 1, ply + 1))
            unmakeMove()
        end
    end
    return total
end

-- For tests: perft per root move, keyed by move text.
function M.divide(depth)
    local out = {}
    for _, m in ipairs(legalMoves()) do
        makeMove(m)
        out[M.move_to_text(m)] = M.perft(depth - 1, 1)
        unmakeMove()
    end
    return out
end

-- For tests: incremental state, to compare with a fresh set_fen of the same position.
function M.debug_state() return hlo, hhi, score end

--[[
Search the current position. opts (all optional):
  movetime (ms) | depth | nodes
  random (centipawns)  pick at random among root moves within this margin of the best,
                       each scored by a full search one ply shallower (for easy levels)
  on_info(info)  called after each completed depth: {depth, score, mate, nodes, time, nps, pv}
  yield()        called every 1024 nodes, e.g. to coroutine.yield() back to a UI loop
Returns the best move (text), its score in centipawns from the side to move, the nodes
searched and the deepest completed depth.
--]]
function M.think(opts)
    opts = opts or {}
    nodes, stopped = 0, false
    startTime = M.now()
    yieldFn = opts.yield
    nodeLimit = opts.nodes
    hardLimit = opts.movetime and opts.movetime / 1000 or nil
    local moves = legalMoves()
    if #moves == 0 then return nil, -MATE, 0, 0 end
    ageHistory(8)
    for i = 0, MAXPLY do killer1[i], killer2[i] = 0, 0 end

    if opts.random then
        local depth = max(1, opts.depth or 2)
        local scored, best = {}, -INF
        for _, m in ipairs(moves) do
            makeMove(m)
            local s = -search(depth - 1, -INF, INF, 1, false)
            unmakeMove()
            if stopped then break end
            scored[#scored + 1] = { m = m, s = s }
            if s > best then best = s end
        end
        local pool = {}
        for _, e in ipairs(scored) do
            if e.s >= best - opts.random then pool[#pool + 1] = e end
        end
        if #pool == 0 then return M.move_to_text(moves[1]), 0, nodes, 0 end
        local pick = pool[math.random(#pool)]
        return M.move_to_text(pick.m), pick.s, nodes, depth
    end

    local maxDepth = min(opts.depth or (MAXPLY - 4), MAXPLY - 4)
    local bestMove, bestScore, reached = moves[1], 0, 0
    local prev = 0
    for d = 1, maxDepth do
        rootBest = 0
        local window = 30
        local alpha, beta = -INF, INF
        if d >= 4 then alpha, beta = prev - window, prev + window end
        local s
        while true do
            s = search(d, alpha, beta, 0, false)
            if stopped then break end
            if s <= alpha then
                alpha = max(s - window, -INF)
            elseif s >= beta then
                beta = min(s + window, INF)
            else
                break
            end
            window = window * 2
            if window > 700 then alpha, beta = -INF, INF end
        end
        if stopped then
            if rootBest ~= 0 then bestMove, bestScore = rootBest, rootScore end
            break
        end
        bestMove, bestScore, prev, reached = rootBest ~= 0 and rootBest or bestMove, s, s, d
        local elapsed = M.now() - startTime
        if opts.on_info then
            local info = { depth = d, score = s, nodes = nodes, time = floor(elapsed * 1000) }
            if s > MATE_BOUND then info.mate = floor((MATE - s + 1) / 2)
            elseif s < -MATE_BOUND then info.mate = -floor((MATE + s) / 2) end
            info.nps = (elapsed > 0) and floor(nodes / elapsed) or 0
            info.pv = getPV(d)
            opts.on_info(info)
        end
        if s > MATE_BOUND and MATE - s <= d then break end
        if #moves == 1 then break end
        -- The next depth takes several times longer; don't start what can't finish.
        if hardLimit and elapsed > hardLimit * 0.45 then break end
    end
    return M.move_to_text(bestMove), bestScore, nodes, reached
end

M.set_fen(M.STARTPOS)

return M
