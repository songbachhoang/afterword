--[[
Afterword — a small chess engine in pure Lua, written for LuaJIT (KOReader) and testable on desktop.

Board:  10x12 mailbox. Square index = 21 + file + 10*rank (a1 = 21, h8 = 98); border squares hold OFF.
Pieces: type + 8*color. White P N B R Q K = 1..6, black = 9..14.
Moves:  from + to*128 + promo*16384 + special*131072
        (special: 1 en passant, 2 castling, 3 double pawn push).
Search: iterative deepening, aspiration windows, PVS alpha-beta, transposition table,
        null move, reverse futility, late move reductions and pruning, killers and history,
        check extension, quiescence search.
Eval:   PeSTO tapered piece-square tables (Ronald Friederich), plus bishop pair, tempo
        and draw scaling. Kept incrementally in make/unmake.
--]]

local bit = require("bit")
local band, bor, bxor, lshift, rshift = bit.band, bit.bor, bit.bxor, bit.lshift, bit.rshift
local floor, min, max, log = math.floor, math.min, math.max, math.log
local has_ffi, ffi = pcall(require, "ffi")

-- The search overflows LuaJIT's default trace cache (1000 traces), which then flushes and
-- recompiles over and over. Raising the limits makes the engine about 2.3x faster.
if jit and jit.opt then jit.opt.start("maxtrace=4000", "maxmcode=8192") end

local M = {}

local EMPTY, OFF = 0, 16
local PAWN, KNIGHT, BISHOP, ROOK, QUEEN, KING = 1, 2, 3, 4, 5, 6
local WHITE, BLACK = 0, 1
local INF, MATE, MATE_BOUND = 32000, 31000, 30000
local MAXPLY = 64
local EXACT, LOWER, UPPER = 1, 2, 3

---------------------------------------------------------------------------
-- Position state
---------------------------------------------------------------------------
local board = {}
for i = 0, 119 do board[i] = OFF end
local side, castle, ep, halfmove = WHITE, 0, 0, 0
local kingSq = { [0] = 0, [1] = 0 }
local hlo, hhi = 0, 0          -- 64-bit Zobrist key as two 32-bit halves
local mg, eg, phase = 0, 0, 0  -- white-minus-black PST scores and game phase
local count = {}
for p = 0, 16 do count[p] = 0 end
local startSide, startFull = WHITE, 1

-- Undo stack, indexed by game ply.
local gp = 0
local hMove, hCap, hCastle, hEp, hHalf, hLo, hHi, hMg, hEg, hPhase = {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
local repLo, repHi = {}, {}    -- key of the position after each game ply (for repetitions)

---------------------------------------------------------------------------
-- Zobrist keys
---------------------------------------------------------------------------
local seed = 0x2545F491
local function rnd()
    seed = bxor(seed, lshift(seed, 13))
    seed = bxor(seed, rshift(seed, 17))
    seed = bxor(seed, lshift(seed, 5))
    return seed
end
local zLo, zHi = {}, {}        -- zLo[EMPTY][sq] doubles as the en-passant key
for p = 0, 16 do
    zLo[p], zHi[p] = {}, {}
    for sq = 0, 119 do zLo[p][sq] = rnd(); zHi[p][sq] = rnd() end
end
local zSideLo, zSideHi = rnd(), rnd()
local zCastleLo, zCastleHi = {}, {}
for i = 0, 15 do zCastleLo[i] = rnd(); zCastleHi[i] = rnd() end

---------------------------------------------------------------------------
-- Evaluation tables (PeSTO). Listed a8..h8 first, from white's side.
---------------------------------------------------------------------------
local mgVal = { 82, 337, 365, 477, 1025, 0 }
local egVal = { 94, 281, 297, 512, 936, 0 }
local phaseInc = { 0, 1, 1, 2, 4, 0 }

local mgTables = {
    { -- pawn
      0,   0,   0,   0,   0,   0,  0,   0,
     98, 134,  61,  95,  68, 126, 34, -11,
     -6,   7,  26,  31,  65,  56, 25, -20,
    -14,  13,   6,  21,  23,  12, 17, -23,
    -27,  -2,  -5,  12,  17,   6, 10, -25,
    -26,  -4,  -4, -10,   3,   3, 33, -12,
    -35,  -1, -20, -23, -15,  24, 38, -22,
      0,   0,   0,   0,   0,   0,  0,   0 },
    { -- knight
    -167, -89, -34, -49,  61, -97, -15, -107,
     -73, -41,  72,  36,  23,  62,   7,  -17,
     -47,  60,  37,  65,  84, 129,  73,   44,
      -9,  17,  19,  53,  37,  69,  18,   22,
     -13,   4,  16,  13,  28,  19,  21,   -8,
     -23,  -9,  12,  10,  19,  17,  25,  -16,
     -29, -53, -12,  -3,  -1,  18, -14,  -19,
    -105, -21, -58, -33, -17, -28, -19,  -23 },
    { -- bishop
    -29,   4, -82, -37, -25, -42,   7,  -8,
    -26,  16, -18, -13,  30,  59,  18, -47,
    -16,  37,  43,  40,  35,  50,  37,  -2,
     -4,   5,  19,  50,  37,  37,   7,  -2,
     -6,  13,  13,  26,  34,  12,  10,   4,
      0,  15,  15,  15,  14,  27,  18,  10,
      4,  15,  16,   0,   7,  21,  33,   1,
    -33,  -3, -14, -21, -13, -12, -39, -21 },
    { -- rook
     32,  42,  32,  51, 63,  9,  31,  43,
     27,  32,  58,  62, 80, 67,  26,  44,
     -5,  19,  26,  36, 17, 45,  61,  16,
    -24, -11,   7,  26, 24, 35,  -8, -20,
    -36, -26, -12,  -1,  9, -7,   6, -23,
    -45, -25, -16, -17,  3,  0,  -5, -33,
    -44, -16, -20,  -9, -1, 11,  -6, -71,
    -19, -13,   1,  17, 16,  7, -37, -26 },
    { -- queen
    -28,   0,  29,  12,  59,  44,  43,  45,
    -24, -39,  -5,   1, -16,  57,  28,  54,
    -13, -17,   7,   8,  29,  56,  47,  57,
    -27, -27, -16, -16,  -1,  17,  -2,   1,
     -9, -26,  -9, -10,  -2,  -4,   3,  -3,
    -14,   2, -11,  -2,  -5,   2,  14,   5,
    -35,  -8,  11,   2,   8,  15,  -3,   1,
     -1, -18,  -9,  10, -15, -25, -31, -50 },
    { -- king
    -65,  23,  16, -15, -56, -34,   2,  13,
     29,  -1, -20,  -7,  -8,  -4, -38, -29,
     -9,  24,   2, -16, -20,   6,  22, -22,
    -17, -20, -12, -27, -30, -25, -14, -36,
    -49,  -1, -27, -39, -46, -44, -33, -51,
    -14, -14, -22, -46, -44, -30, -15, -27,
      1,   7,  -8, -64, -43, -16,   9,   8,
    -15,  36,  12, -54,   8, -28,  24,  14 },
}
local egTables = {
    { -- pawn
      0,   0,   0,   0,   0,   0,   0,   0,
    178, 173, 158, 134, 147, 132, 165, 187,
     94, 100,  85,  67,  56,  53,  82,  84,
     32,  24,  13,   5,  -2,   4,  17,  17,
     13,   9,  -3,  -7,  -7,  -8,   3,  -1,
      4,   7,  -6,   1,   0,  -5,  -1,  -8,
     13,   8,   8,  10,  13,   0,   2,  -7,
      0,   0,   0,   0,   0,   0,   0,   0 },
    { -- knight
    -58, -38, -13, -28, -31, -27, -63, -99,
    -25,  -8, -25,  -2,  -9, -25, -24, -52,
    -24, -20,  10,   9,  -1,  -9, -19, -41,
    -17,   3,  22,  22,  22,  11,   8, -18,
    -18,  -6,  16,  25,  16,  17,   4, -18,
    -23,  -3,  -1,  15,  10,  -3, -20, -22,
    -42, -20, -10,  -5,  -2, -20, -23, -44,
    -29, -51, -23, -15, -22, -18, -50, -64 },
    { -- bishop
    -14, -21, -11,  -8, -7,  -9, -17, -24,
     -8,  -4,   7, -12, -3, -13,  -4, -14,
      2,  -8,   0,  -1, -2,   6,   0,   4,
     -3,   9,  12,   9, 14,  10,   3,   2,
     -6,   3,  13,  19,  7,  10,  -3,  -9,
    -12,  -3,   8,  10, 13,   3,  -7, -15,
    -14, -18,  -7,  -1,  4,  -9, -15, -27,
    -23,  -9, -23,  -5, -9, -16,  -5, -17 },
    { -- rook
     13, 10, 18, 15, 12,  12,   8,   5,
     11, 13, 13, 11, -3,   3,   8,   3,
      7,  7,  7,  5,  4,  -3,  -5,  -3,
      4,  3, 13,  1,  2,   1,  -1,   2,
      3,  5,  8,  4, -5,  -6,  -8, -11,
     -4,  0, -5, -1, -7, -12,  -8, -16,
     -6, -6,  0,  2, -9,  -9, -11,  -3,
     -9,  2,  3, -1, -5, -13,   4, -20 },
    { -- queen
     -9,  22,  22,  27,  27,  19,  10,  20,
    -17,  20,  32,  41,  58,  25,  30,   0,
    -20,   6,   9,  49,  47,  35,  19,   9,
      3,  22,  24,  45,  57,  40,  57,  36,
    -18,  28,  19,  47,  31,  34,  39,  23,
    -16, -27,  15,   6,   9,  17,  10,   5,
    -22, -23, -30, -16, -16, -23, -36, -32,
    -33, -28, -22, -43,  -5, -32, -20, -41 },
    { -- king
    -74, -35, -18, -18, -11,  15,   4, -17,
    -12,  17,  14,  17,  17,  38,  23,  11,
     10,  17,  23,  15,  20,  45,  44,  13,
     -8,  22,  24,  27,  26,  33,  26,   3,
    -18,  -4,  21,  24,  27,  23,   9, -11,
    -19,  -3,  11,  21,  23,  16,   7,  -9,
    -27, -11,   4,  13,  14,   4,  -5, -17,
    -53, -34, -21, -11, -28, -14, -24, -43 },
}

-- PSTmg[piece][sq] / PSTeg[piece][sq]: material + table, signed (black negative).
local PSTmg, PSTeg, PHASE = {}, {}, {}
for p = 0, 16 do PSTmg[p], PSTeg[p], PHASE[p] = {}, {}, 0 end
for c = WHITE, BLACK do
    for t = PAWN, KING do
        local p = t + 8 * c
        PHASE[p] = phaseInc[t]
        for sq = 0, 119 do PSTmg[p][sq], PSTeg[p][sq] = 0, 0 end
        for rank = 0, 7 do
            for file = 0, 7 do
                local sq = 21 + file + 10 * rank
                local idx = (c == WHITE) and (1 + (7 - rank) * 8 + file) or (1 + rank * 8 + file)
                local vm = mgVal[t] + mgTables[t][idx]
                local ve = egVal[t] + egTables[t][idx]
                PSTmg[p][sq] = (c == WHITE) and vm or -vm
                PSTeg[p][sq] = (c == WHITE) and ve or -ve
            end
        end
    end
end

-- Values for move ordering and pruning, by piece type.
local VAL = { [0] = 0, 100, 320, 330, 500, 900, 2000 }

-- Castling-rights mask per square: 1 = white O-O, 2 = white O-O-O, 4 = black O-O, 8 = black O-O-O.
local CMASK = {}
for sq = 0, 119 do CMASK[sq] = 15 end
CMASK[21], CMASK[25], CMASK[28] = 13, 12, 14
CMASK[91], CMASK[95], CMASK[98] = 7, 3, 11

local KN = { -21, -19, -12, -8, 8, 12, 19, 21 }
local KG = { -11, -10, -9, -1, 1, 9, 10, 11 }
local BD = { -11, -9, 9, 11 }
local RD = { -10, -1, 1, 10 }

---------------------------------------------------------------------------
-- Board primitives
---------------------------------------------------------------------------
local function putPiece(p, sq)
    board[sq] = p
    hlo = bxor(hlo, zLo[p][sq]); hhi = bxor(hhi, zHi[p][sq])
    mg = mg + PSTmg[p][sq]; eg = eg + PSTeg[p][sq]
    phase = phase + PHASE[p]; count[p] = count[p] + 1
end

local function takePiece(sq)
    local p = board[sq]
    board[sq] = EMPTY
    hlo = bxor(hlo, zLo[p][sq]); hhi = bxor(hhi, zHi[p][sq])
    mg = mg - PSTmg[p][sq]; eg = eg - PSTeg[p][sq]
    phase = phase - PHASE[p]; count[p] = count[p] - 1
    return p
end

local function attacked(sq, by)
    local kn, bi, ro, qu, ki
    if by == WHITE then
        if board[sq - 9] == 1 or board[sq - 11] == 1 then return true end
        kn, bi, ro, qu, ki = 2, 3, 4, 5, 6
    else
        if board[sq + 9] == 9 or board[sq + 11] == 9 then return true end
        kn, bi, ro, qu, ki = 10, 11, 12, 13, 14
    end
    for i = 1, 8 do
        if board[sq + KN[i]] == kn then return true end
        if board[sq + KG[i]] == ki then return true end
    end
    for i = 1, 4 do
        local d = BD[i]
        local s = sq + d
        local q = board[s]
        while q == EMPTY do s = s + d; q = board[s] end
        if q == bi or q == qu then return true end
        d = RD[i]
        s = sq + d
        q = board[s]
        while q == EMPTY do s = s + d; q = board[s] end
        if q == ro or q == qu then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Move generation (pseudo-legal; makeMove rejects moves that leave the king in check)
---------------------------------------------------------------------------
local mlists, mscores = {}, {}
for i = 0, MAXPLY + 4 do mlists[i], mscores[i] = {}, {} end
local GENPLY = MAXPLY + 2   -- scratch list for API calls

local function genMoves(ply, capsOnly)
    local list = mlists[ply]
    local n = 0
    local us = side
    local lo, hi, elo, ehi
    if us == WHITE then lo, hi, elo, ehi = 1, 6, 9, 14 else lo, hi, elo, ehi = 9, 14, 1, 6 end
    local base = 8 * us
    for sq = 21, 98 do
        local p = board[sq]
        if p >= lo and p <= hi then
            local t = p - base
            if t == PAWN then
                local fwd, promo, start
                if us == WHITE then fwd, promo, start = 10, sq >= 81, sq <= 38
                else fwd, promo, start = -10, sq <= 38, sq >= 81 end
                for dx = -1, 1, 2 do
                    local to = sq + fwd + dx
                    local q = board[to]
                    if q >= elo and q <= ehi then
                        if promo then
                            for pr = QUEEN, KNIGHT, -1 do
                                if pr == QUEEN or not capsOnly then
                                    n = n + 1; list[n] = sq + to * 128 + pr * 16384
                                end
                            end
                        else
                            n = n + 1; list[n] = sq + to * 128
                        end
                    elseif to == ep and ep ~= 0 then
                        n = n + 1; list[n] = sq + to * 128 + 131072
                    end
                end
                local to = sq + fwd
                if board[to] == EMPTY then
                    if promo then
                        for pr = QUEEN, KNIGHT, -1 do
                            if pr == QUEEN or not capsOnly then
                                n = n + 1; list[n] = sq + to * 128 + pr * 16384
                            end
                        end
                    elseif not capsOnly then
                        n = n + 1; list[n] = sq + to * 128
                        if start and board[to + fwd] == EMPTY then
                            n = n + 1; list[n] = sq + (to + fwd) * 128 + 3 * 131072
                        end
                    end
                end
            elseif t == KNIGHT or t == KING then
                local offs = (t == KNIGHT) and KN or KG
                for i = 1, 8 do
                    local to = sq + offs[i]
                    local q = board[to]
                    if q == EMPTY then
                        if not capsOnly then n = n + 1; list[n] = sq + to * 128 end
                    elseif q >= elo and q <= ehi then
                        n = n + 1; list[n] = sq + to * 128
                    end
                end
            else
                local d1, d2 = 1, 8
                if t == BISHOP then d2 = 4 elseif t == ROOK then d1 = 5 end
                for i = d1, d2 do
                    local d = (i <= 4) and BD[i] or RD[i - 4]
                    local to = sq + d
                    while true do
                        local q = board[to]
                        if q == EMPTY then
                            if not capsOnly then n = n + 1; list[n] = sq + to * 128 end
                        else
                            if q >= elo and q <= ehi then n = n + 1; list[n] = sq + to * 128 end
                            break
                        end
                        to = to + d
                    end
                end
            end
        end
    end
    if not capsOnly and castle ~= 0 then
        if us == WHITE then
            if band(castle, 1) ~= 0 and board[26] == EMPTY and board[27] == EMPTY
                and not attacked(25, BLACK) and not attacked(26, BLACK) and not attacked(27, BLACK) then
                n = n + 1; list[n] = 25 + 27 * 128 + 2 * 131072
            end
            if band(castle, 2) ~= 0 and board[24] == EMPTY and board[23] == EMPTY and board[22] == EMPTY
                and not attacked(25, BLACK) and not attacked(24, BLACK) and not attacked(23, BLACK) then
                n = n + 1; list[n] = 25 + 23 * 128 + 2 * 131072
            end
        else
            if band(castle, 4) ~= 0 and board[96] == EMPTY and board[97] == EMPTY
                and not attacked(95, WHITE) and not attacked(96, WHITE) and not attacked(97, WHITE) then
                n = n + 1; list[n] = 95 + 97 * 128 + 2 * 131072
            end
            if band(castle, 8) ~= 0 and board[94] == EMPTY and board[93] == EMPTY and board[92] == EMPTY
                and not attacked(95, WHITE) and not attacked(94, WHITE) and not attacked(93, WHITE) then
                n = n + 1; list[n] = 95 + 93 * 128 + 2 * 131072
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
    local from, to = band(m, 127), band(rshift(m, 7), 127)
    local promo, special = band(rshift(m, 14), 7), rshift(m, 17)
    side = 1 - side
    local us = side
    if special == 2 then
        if to == from + 2 then putPiece(takePiece(to - 1), to + 1)
        else putPiece(takePiece(to + 1), to - 2) end
    end
    local p = takePiece(to)
    if promo ~= 0 then putPiece(PAWN + 8 * us, from) else putPiece(p, from) end
    if p == KING + 8 * us then kingSq[us] = from end
    local cap = hCap[gp]
    if cap ~= EMPTY then
        if special == 1 then putPiece(cap, (us == WHITE) and to - 10 or to + 10)
        else putPiece(cap, to) end
    end
    castle, ep, halfmove = hCastle[gp], hEp[gp], hHalf[gp]
    hlo, hhi, mg, eg, phase = hLo[gp], hHi[gp], hMg[gp], hEg[gp], hPhase[gp]
    gp = gp - 1
end

-- Returns false (with the position unchanged) if the move leaves the mover in check.
local function makeMove(m)
    local from, to = band(m, 127), band(rshift(m, 7), 127)
    local promo, special = band(rshift(m, 14), 7), rshift(m, 17)
    gp = gp + 1
    hMove[gp], hCastle[gp], hEp[gp], hHalf[gp] = m, castle, ep, halfmove
    hLo[gp], hHi[gp], hMg[gp], hEg[gp], hPhase[gp] = hlo, hhi, mg, eg, phase
    local us = side
    local them = 1 - us
    if ep ~= 0 then
        hlo = bxor(hlo, zLo[0][ep]); hhi = bxor(hhi, zHi[0][ep]); ep = 0
    end
    local cap = board[to]
    if cap ~= EMPTY then takePiece(to) end
    local p = takePiece(from)
    if special == 1 then cap = takePiece((us == WHITE) and to - 10 or to + 10) end
    hCap[gp] = cap
    if promo ~= 0 then putPiece(promo + 8 * us, to) else putPiece(p, to) end
    local t = p - 8 * us
    if t == KING then
        kingSq[us] = to
        if special == 2 then
            if to == from + 2 then putPiece(takePiece(to + 1), to - 1)
            else putPiece(takePiece(to - 2), to + 1) end
        end
    elseif special == 3 then
        -- Only record an en-passant square if a capture is actually possible.
        local ep_pawn = PAWN + 8 * them
        if board[to - 1] == ep_pawn or board[to + 1] == ep_pawn then
            ep = (from + to) / 2
            hlo = bxor(hlo, zLo[0][ep]); hhi = bxor(hhi, zHi[0][ep])
        end
    end
    local nc = band(castle, band(CMASK[from], CMASK[to]))
    if nc ~= castle then
        hlo = bxor(hlo, zCastleLo[castle], zCastleLo[nc])
        hhi = bxor(hhi, zCastleHi[castle], zCastleHi[nc])
        castle = nc
    end
    if t == PAWN or cap ~= EMPTY then halfmove = 0 else halfmove = halfmove + 1 end
    side = them
    hlo = bxor(hlo, zSideLo); hhi = bxor(hhi, zSideHi)
    repLo[gp], repHi[gp] = hlo, hhi
    if attacked(kingSq[us], them) then
        unmakeMove()
        return false
    end
    return true
end

local function makeNull()
    gp = gp + 1
    hMove[gp], hCap[gp], hCastle[gp], hEp[gp], hHalf[gp] = 0, EMPTY, castle, ep, halfmove
    hLo[gp], hHi[gp], hMg[gp], hEg[gp], hPhase[gp] = hlo, hhi, mg, eg, phase
    if ep ~= 0 then
        hlo = bxor(hlo, zLo[0][ep]); hhi = bxor(hhi, zHi[0][ep]); ep = 0
    end
    halfmove = 0   -- repetition scans stop at a null move
    side = 1 - side
    hlo = bxor(hlo, zSideLo); hhi = bxor(hhi, zSideHi)
    repLo[gp], repHi[gp] = hlo, hhi
end

local function unmakeNull()
    side = 1 - side
    castle, ep, halfmove = hCastle[gp], hEp[gp], hHalf[gp]
    hlo, hhi = hLo[gp], hHi[gp]
    gp = gp - 1
end

local function isRepetition()
    local stop = gp - halfmove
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
local function evaluate()
    local ph = phase
    if ph > 24 then ph = 24 end
    local s = (mg * ph + eg * (24 - ph)) / 24
    if count[3] >= 2 then s = s + 35 end
    if count[11] >= 2 then s = s - 35 end
    if count[1] == 0 and count[9] == 0 then
        local wm = (count[2] + count[3]) * 3 + count[4] * 5 + count[5] * 9
        local bm = (count[10] + count[11]) * 3 + count[12] * 5 + count[13] * 9
        if wm < 4 and bm < 4 then return 0 end
        -- The side ahead cannot win without pawns and less than a rook's worth extra.
        if s > 0 and wm - bm < 4 then s = s / 8 elseif s < 0 and bm - wm < 4 then s = s / 8 end
    end
    s = floor(s)
    if side == BLACK then s = -s end
    return s + 10
end

local function hasPieces(c)
    local b = 8 * c
    return count[b + 2] + count[b + 3] + count[b + 4] + count[b + 5] > 0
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
M.set_hash_mb(16)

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
for i = 0, 16 * 128 do hist[i] = 0 end
local lmrT = {}
for d = 1, 64 do
    lmrT[d] = {}
    for n = 1, 64 do lmrT[d][n] = floor(0.75 + log(d) * log(n) / 2.25) end
end

local function ageHistory(div)
    for i = 0, 16 * 128 do hist[i] = floor(hist[i] / div) end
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
            local from, to = band(m, 127), band(rshift(m, 7), 127)
            local victim = board[to]
            local promo = band(rshift(m, 14), 7)
            if victim ~= EMPTY or rshift(m, 17) == 1 then
                local vt = (victim == EMPTY) and PAWN or band(victim, 7)
                local at = band(board[from], 7)
                if VAL[at] > VAL[vt] and attacked(to, them) then
                    s = -200000 + VAL[vt]        -- probably losing: after quiet moves
                else
                    s = 1000000 + VAL[vt] * 16 - at
                end
                if promo == QUEEN then s = s + 950000 end
            elseif promo ~= 0 then
                s = (promo == QUEEN) and 900000 or -300000
            elseif m == k1 then
                s = 800000
            elseif m == k2 then
                s = 700000
            else
                s = hist[board[from] * 128 + to]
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
        local from, to = band(m, 127), band(rshift(m, 7), 127)
        local victim = board[to]
        local vt = (victim == EMPTY) and PAWN or band(victim, 7)
        local at = band(board[from], 7)
        local promo = band(rshift(m, 14), 7) ~= 0
        if victim == EMPTY and not promo then vt = PAWN end   -- en passant
        local gain = (victim == EMPTY and promo) and 0 or VAL[vt]
        if promo then gain = gain + 800 end
        if stand + gain + 200 >= alpha and (promo or not (VAL[at] > VAL[vt] and attacked(to, them))) then
            k = k + 1
            list[k] = m
            sc[k] = gain * 16 - at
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
    local inCheck = attacked(kingSq[us], 1 - us)
    if inCheck then depth = depth + 1 end
    if depth <= 0 then return qsearch(alpha, beta, ply) end
    if ply > 0 then
        if halfmove >= 100 or isRepetition() then return 0 end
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

    local staticEval = inCheck and -INF or evaluate()
    if not pv and not inCheck and beta < MATE_BOUND and beta > -MATE_BOUND then
        if depth <= 6 and staticEval - 75 * depth >= beta then return staticEval end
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
    local them = 1 - us
    for i = 1, n do
        local bi, bs = i, sc[i]
        for j = i + 1, n do if sc[j] > bs then bi, bs = j, sc[j] end end
        local m = list[bi]
        list[bi], sc[bi] = list[i], sc[i]
        list[i], sc[i] = m, bs
        local from, to = band(m, 127), band(rshift(m, 7), 127)
        local quiet = board[to] == EMPTY and band(rshift(m, 14), 7) == 0 and rshift(m, 17) ~= 1
        local histIdx = board[from] * 128 + to
        if makeMove(m) then
            legal = legal + 1
            local givesCheck = attacked(kingSq[them], us)
            local prune = false
            if not pv and not inCheck and quiet and not givesCheck and best > -MATE_BOUND then
                if depth <= 4 and legal > 3 + depth * depth then prune = true
                elseif depth <= 3 and staticEval + 100 + 90 * depth <= alpha then prune = true end
            end
            if prune then
                unmakeMove()
            else
                local s
                if legal == 1 then
                    s = -search(depth - 1, -beta, -alpha, ply + 1, true)
                else
                    local R = 0
                    if depth >= 3 and quiet and not inCheck and not givesCheck then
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
    if legal == 0 then return inCheck and (-MATE + ply) or 0 end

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
local FILES = "abcdefgh"
local PROMO_CHAR = { [2] = "n", [3] = "b", [4] = "r", [5] = "q" }
local PIECE_OF_CHAR = { P = 1, N = 2, B = 3, R = 4, Q = 5, K = 6, p = 9, n = 10, b = 11, r = 12, q = 13, k = 14 }
local CHAR_OF_PIECE = {}
for c, p in pairs(PIECE_OF_CHAR) do CHAR_OF_PIECE[p] = c end

local function sqName(sq)
    local f, r = (sq - 21) % 10, floor((sq - 21) / 10)
    return FILES:sub(f + 1, f + 1) .. tostring(r + 1)
end

local function sqFromName(s)
    local f = FILES:find(s:sub(1, 1), 1, true)
    local r = tonumber(s:sub(2, 2))
    if not f or not r then return 0 end
    return 21 + (f - 1) + 10 * (r - 1)
end

function M.move_to_uci(m)
    if not m or m == 0 then return "0000" end
    local s = sqName(band(m, 127)) .. sqName(band(rshift(m, 7), 127))
    local promo = band(rshift(m, 14), 7)
    if promo ~= 0 then s = s .. PROMO_CHAR[promo] end
    return s
end

-- Legal moves of the current position, as move integers.
local function legalMoves()
    local n = genMoves(GENPLY, false)
    local src, out = mlists[GENPLY], {}
    for i = 1, n do
        local m = src[i]
        if makeMove(m) then unmakeMove(); out[#out + 1] = m end
    end
    return out
end

local function findMove(uci)
    for _, m in ipairs(legalMoves()) do
        if M.move_to_uci(m) == uci then return m end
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
        pv[made] = M.move_to_uci(m)
        if isRepetition() then break end
    end
    for _ = 1, made do unmakeMove() end
    return pv
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------
M.STARTPOS = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

function M.set_fen(fen)
    local parts = {}
    for w in fen:gmatch("%S+") do parts[#parts + 1] = w end
    for i = 0, 119 do board[i] = OFF end
    for r = 0, 7 do for f = 0, 7 do board[21 + f + 10 * r] = EMPTY end end
    for p = 0, 16 do count[p] = 0 end
    hlo, hhi, mg, eg, phase = 0, 0, 0, 0, 0
    local rank, file = 7, 0
    for c in parts[1]:gmatch(".") do
        if c == "/" then
            rank, file = rank - 1, 0
        elseif c:match("%d") then
            file = file + tonumber(c)
        else
            local p = PIECE_OF_CHAR[c]
            local sq = 21 + file + 10 * rank
            putPiece(p, sq)
            if band(p, 7) == KING then kingSq[(p > 8) and BLACK or WHITE] = sq end
            file = file + 1
        end
    end
    side = (parts[2] == "b") and BLACK or WHITE
    castle = 0
    for c in (parts[3] or "-"):gmatch(".") do
        if c == "K" then castle = bor(castle, 1) elseif c == "Q" then castle = bor(castle, 2)
        elseif c == "k" then castle = bor(castle, 4) elseif c == "q" then castle = bor(castle, 8) end
    end
    hlo = bxor(hlo, zCastleLo[castle]); hhi = bxor(hhi, zCastleHi[castle])
    ep = 0
    if parts[4] and parts[4] ~= "-" then
        local sq = sqFromName(parts[4])
        local pushed = (side == BLACK) and sq + 10 or sq - 10
        local capturer = PAWN + 8 * side
        if board[pushed - 1] == capturer or board[pushed + 1] == capturer then
            ep = sq
            hlo = bxor(hlo, zLo[0][ep]); hhi = bxor(hhi, zHi[0][ep])
        end
    end
    if side == BLACK then hlo = bxor(hlo, zSideLo); hhi = bxor(hhi, zSideHi) end
    halfmove = tonumber(parts[5] or "0") or 0
    startFull = tonumber(parts[6] or "1") or 1
    startSide = side
    gp = 0
    repLo[0], repHi[0] = hlo, hhi
end

function M.get_fen()
    local rows = {}
    for rank = 7, 0, -1 do
        local row, empty = "", 0
        for file = 0, 7 do
            local p = board[21 + file + 10 * rank]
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
    local cs = ""
    if band(castle, 1) ~= 0 then cs = cs .. "K" end
    if band(castle, 2) ~= 0 then cs = cs .. "Q" end
    if band(castle, 4) ~= 0 then cs = cs .. "k" end
    if band(castle, 8) ~= 0 then cs = cs .. "q" end
    if cs == "" then cs = "-" end
    local full = startFull + floor((gp + ((startSide == BLACK) and 1 or 0)) / 2)
    return table.concat(rows, "/") .. " " .. ((side == WHITE) and "w" or "b") .. " " .. cs .. " "
        .. ((ep ~= 0) and sqName(ep) or "-") .. " " .. halfmove .. " " .. full
end

function M.new_game()
    clearTT()
    for i = 0, 16 * 128 do hist[i] = 0 end
    M.set_fen(M.STARTPOS)
end

-- Plays a move given in UCI notation ("e2e4", "e7e8q"). Returns true if it was legal.
function M.play(uci)
    local m = findMove(uci)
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
    for _, m in ipairs(legalMoves()) do out[#out + 1] = M.move_to_uci(m) end
    return out
end

function M.side_to_move() return (side == WHITE) and "w" or "b" end
function M.in_check() return attacked(kingSq[side], 1 - side) end

-- Piece on a square given as "e4": a FEN letter, or nil when empty.
function M.piece_at(name)
    local p = board[sqFromName(name)]
    if p == EMPTY or p == OFF then return nil end
    return CHAR_OF_PIECE[p]
end

-- Game result of the current position, or nil while the game goes on.
function M.status()
    if #legalMoves() == 0 then return M.in_check() and "checkmate" or "stalemate" end
    if halfmove >= 100 then return "fifty-move" end
    local reps, i = 0, gp - 2
    local stop = max(gp - halfmove, 0)
    while i >= stop do
        if repLo[i] == hlo and repHi[i] == hhi then reps = reps + 1 end
        i = i - 2
    end
    if reps >= 2 then return "repetition" end
    if count[1] + count[9] + count[4] + count[12] + count[5] + count[13] == 0
        and count[2] + count[3] <= 1 and count[10] + count[11] <= 1 then
        return "insufficient"
    end
    return nil
end

-- Standard algebraic notation for a legal move given in UCI form ("g1f3" -> "Nf3").
function M.to_san(uci)
    local m = findMove(uci)
    if not m then return uci end
    local from, to = band(m, 127), band(rshift(m, 7), 127)
    local promo, special = band(rshift(m, 14), 7), rshift(m, 17)
    local p = board[from]
    local t = band(p, 7)
    local s
    if special == 2 then
        s = (to > from) and "O-O" or "O-O-O"
    else
        local capture = board[to] ~= EMPTY or special == 1
        if t == PAWN then
            s = (capture and (sqName(from):sub(1, 1) .. "x") or "") .. sqName(to)
            if promo ~= 0 then s = s .. "=" .. PROMO_CHAR[promo]:upper() end
        else
            s = ("NBRQK"):sub(t - 1, t - 1)
            local others, sameFile, sameRank = false, false, false
            for _, o in ipairs(legalMoves()) do
                local of = band(o, 127)
                if band(rshift(o, 7), 127) == to and of ~= from and board[of] == p then
                    others = true
                    if (of - 21) % 10 == (from - 21) % 10 then sameFile = true end
                    if floor((of - 21) / 10) == floor((from - 21) / 10) then sameRank = true end
                end
            end
            if others then
                if not sameFile then s = s .. sqName(from):sub(1, 1)
                elseif not sameRank then s = s .. sqName(from):sub(2, 2)
                else s = s .. sqName(from) end
            end
            s = s .. (capture and "x" or "") .. sqName(to)
        end
    end
    makeMove(m)
    if attacked(kingSq[side], 1 - side) then
        s = s .. ((#legalMoves() == 0) and "#" or "+")
    end
    unmakeMove()
    return s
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
            total = total + M.perft(depth - 1, ply + 1)
            unmakeMove()
        end
    end
    return total
end

-- For tests: incremental state, to compare with a fresh set_fen of the same position.
function M.debug_state() return hlo, hhi, mg, eg, phase end

--[[
Search the current position. opts (all optional):
  movetime (ms) | wtime, btime, winc, binc, movestogo (ms) | depth | nodes
  on_info(info)  called after each completed depth: {depth, score, mate, nodes, time, nps, pv}
  yield()        called every 1024 nodes, e.g. to coroutine.yield() back to a UI loop
Returns the best move (UCI string) and its score in centipawns from the side to move.
--]]
function M.think(opts)
    opts = opts or {}
    nodes, stopped = 0, false
    startTime = M.now()
    yieldFn = opts.yield
    nodeLimit = opts.nodes
    hardLimit = nil
    local soft
    local moves = legalMoves()
    if #moves == 0 then return nil, 0 end
    if opts.movetime then
        hardLimit = opts.movetime / 1000
        soft = hardLimit
    elseif opts.wtime or opts.btime then
        local mytime = ((side == WHITE) and opts.wtime or opts.btime) or 0
        local inc = ((side == WHITE) and opts.winc or opts.binc) or 0
        local mtg = opts.movestogo or 30
        local alloc = mytime / mtg + inc * 0.8
        hardLimit = max(min(alloc * 3, mytime * 0.3) - 20, 5) / 1000
        soft = max(alloc - 20, 5) / 1000 * 0.6
        if #moves == 1 then hardLimit = min(hardLimit, 0.05) end
    end
    ageHistory(8)
    for i = 0, MAXPLY do killer1[i], killer2[i] = 0, 0 end

    local maxDepth = min(opts.depth or (MAXPLY - 4), MAXPLY - 4)
    local bestMove, bestScore = moves[1], 0
    local prev = 0
    for d = 1, maxDepth do
        rootBest = 0
        local window = 25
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
            if window > 600 then alpha, beta = -INF, INF end
        end
        if stopped then
            if rootBest ~= 0 then bestMove, bestScore = rootBest, rootScore end
            break
        end
        bestMove, bestScore, prev = rootBest ~= 0 and rootBest or bestMove, s, s
        local elapsed = M.now() - startTime
        if opts.on_info then
            local info = { depth = d, score = s, nodes = nodes, time = floor(elapsed * 1000) }
            if s > MATE_BOUND then info.mate = floor((MATE - s + 1) / 2)
            elseif s < -MATE_BOUND then info.mate = -floor((MATE + s) / 2) end
            info.nps = (elapsed > 0) and floor(nodes / elapsed) or 0
            info.pv = getPV(d)
            opts.on_info(info)
        end
        if soft and elapsed > soft then break end
        if s > MATE_BOUND and MATE - s <= d then break end
    end
    return M.move_to_uci(bestMove), bestScore, nodes
end

M.set_fen(M.STARTPOS)

return M
