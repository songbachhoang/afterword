--[[--
Sudoku logic, plain LuaJIT (no KOReader modules): a backtracking solver that counts
solutions, a generator whose puzzles have exactly one solution, a grader that rates a puzzle
by the solving techniques it needs, and a hint finder that explains the next step in words.

Grids are arrays of 81 numbers, row by row from the top-left; 0 is an empty cell. Cell i is
in row floor((i - 1) / 9) + 1 and column (i - 1) % 9 + 1. Candidate sets are bit masks:
digit d is bit d (so all nine digits are 0x3FE).

Technique levels: 1 = naked and hidden singles; 2 = pointing pairs, box-line reduction,
naked pairs; 3 = hidden pairs, naked triples, X-wing, Y-wing; 4 = needs more than these.
Easy puzzles need level 1 only, medium need level 2, hard need level 3.
--]]

local bit = require("bit")
local band, bor, bnot, bxor, lshift = bit.band, bit.bor, bit.bnot, bit.bxor, bit.lshift
local floor = math.floor

local Logic = {}

local ALL = 0x3FE
local BIT = {}
for d = 1, 9 do BIT[d] = lshift(1, d) end
Logic.BIT, Logic.ALL = BIT, ALL

-- POP[m]: how many bits; DIGITS[m]: the digits (or unit positions) in m, ascending.
local POP, DIGITS = {}, {}
for m = 0, 1023 do
    local n, list = 0, {}
    for d = 1, 9 do
        if band(m, BIT[d]) ~= 0 then n = n + 1; list[#list + 1] = d end
    end
    POP[m], DIGITS[m] = n, list
end

function Logic.count(mask) return POP[band(mask, ALL)] end
function Logic.digits(mask) return DIGITS[band(mask, ALL)] end
-- The digit when the mask holds exactly one, else nil.
function Logic.single(mask)
    mask = band(mask, ALL)
    if POP[mask] == 1 then return DIGITS[mask][1] end
end

---------------------------------------------------------------------------
-- Geometry: rows, columns, boxes, units and peers
---------------------------------------------------------------------------
local ROW, COL, BOX = {}, {}, {}
local UNITS = {}          -- 1-9 rows, 10-18 columns, 19-27 boxes; each a list of 9 cells
local PEERS = {}          -- the 20 cells sharing a unit with each cell
local SEES = {}           -- SEES[i][j] = true when j is a peer of i
for u = 1, 27 do UNITS[u] = {} end
for i = 1, 81 do
    local r, c = floor((i - 1) / 9) + 1, (i - 1) % 9 + 1
    ROW[i], COL[i], BOX[i] = r, c, floor((r - 1) / 3) * 3 + floor((c - 1) / 3) + 1
    table.insert(UNITS[r], i)
    table.insert(UNITS[9 + c], i)
    table.insert(UNITS[18 + BOX[i]], i)
end
for i = 1, 81 do
    local list, set = {}, {}
    for _i, u in ipairs({ ROW[i], 9 + COL[i], 18 + BOX[i] }) do
        for _j, j in ipairs(UNITS[u]) do
            if j ~= i and not set[j] then set[j] = true; list[#list + 1] = j end
        end
    end
    PEERS[i], SEES[i] = list, set
end
Logic.ROW, Logic.COL, Logic.BOX, Logic.UNITS, Logic.PEERS = ROW, COL, BOX, UNITS, PEERS

-- Hints look in boxes first: people find a box's last place for a number quickest.
local UNIT_ORDER = {}
for u = 19, 27 do UNIT_ORDER[#UNIT_ORDER + 1] = u end
for u = 1, 18 do UNIT_ORDER[#UNIT_ORDER + 1] = u end

function Logic.index(r, c) return (r - 1) * 9 + c end
function Logic.rowCol(i) return ROW[i], COL[i] end

-- "53..7...." (dots or zeros for empty cells) <-> arrays of 81 numbers.
function Logic.parse(s)
    local g = {}
    for ch in s:gmatch("[%d%.]") do g[#g + 1] = tonumber(ch) or 0 end
    if #g ~= 81 then return nil end
    return g
end

function Logic.format(g)
    local out = {}
    for i = 1, 81 do out[i] = (g[i] ~= 0) and tostring(g[i]) or "." end
    return table.concat(out)
end

local function copy(g)
    local out = {}
    for i = 1, 81 do out[i] = g[i] end
    return out
end
Logic.copy = copy

---------------------------------------------------------------------------
-- Backtracking solver
---------------------------------------------------------------------------
-- Searches the grid, always trying the empty cell with the fewest candidates. Stops after
-- `limit` solutions. order(digits) may shuffle the digits tried (for random full grids).
-- Returns the number of solutions found (at most limit) and the first solution.
local function search(cells, limit, order)
    local grid, rows, cols, boxes = {}, {}, {}, {}
    for k = 1, 9 do rows[k], cols[k], boxes[k] = 0, 0, 0 end
    for i = 1, 81 do
        local v = cells[i] or 0
        grid[i] = v
        if v ~= 0 then
            local b = BIT[v]
            if band(bor(rows[ROW[i]], cols[COL[i]], boxes[BOX[i]]), b) ~= 0 then return 0, nil end
            rows[ROW[i]] = bor(rows[ROW[i]], b)
            cols[COL[i]] = bor(cols[COL[i]], b)
            boxes[BOX[i]] = bor(boxes[BOX[i]], b)
        end
    end
    local count, first = 0, nil
    local function step()
        local best, best_mask, best_n = nil, 0, 10
        for i = 1, 81 do
            if grid[i] == 0 then
                local m = band(ALL, bnot(bor(rows[ROW[i]], cols[COL[i]], boxes[BOX[i]])))
                local n = POP[m]
                if n < best_n then
                    best, best_mask, best_n = i, m, n
                    if n <= 1 then break end
                end
            end
        end
        if not best then
            count = count + 1
            if not first then first = copy(grid) end
            return count >= limit
        end
        if best_n == 0 then return false end
        local r, c, x = ROW[best], COL[best], BOX[best]
        local digits = DIGITS[best_mask]
        if order then digits = order(digits) end
        for k = 1, #digits do
            local d = digits[k]
            local b = BIT[d]
            grid[best] = d
            rows[r], cols[c], boxes[x] = bor(rows[r], b), bor(cols[c], b), bor(boxes[x], b)
            if step() then return true end
            rows[r], cols[c], boxes[x] = bxor(rows[r], b), bxor(cols[c], b), bxor(boxes[x], b)
        end
        grid[best] = 0
        return false
    end
    step()
    return count, first
end

-- How many solutions the grid has, counting no further than limit (default 2).
function Logic.countSolutions(cells, limit)
    return (search(cells, limit or 2))
end

-- The first solution, or nil when there is none.
function Logic.solve(cells)
    local _n, sol = search(cells, 1)
    return sol
end

local function shuffle(t, rand)
    for k = #t, 2, -1 do
        local j = rand(k)
        t[k], t[j] = t[j], t[k]
    end
    return t
end

local function randomFull(rand)
    local _n, sol = search({}, 1, function(digits)
        local t = {}
        for k = 1, #digits do t[k] = digits[k] end
        return shuffle(t, rand)
    end)
    return sol
end

---------------------------------------------------------------------------
-- Logical solving: candidates and techniques
---------------------------------------------------------------------------
-- A state holds values v[i] and candidate masks c[i] (0 for filled cells).
local function newState(values)
    local st = { v = {}, c = {} }
    for i = 1, 81 do st.v[i] = values[i] or 0 end
    for i = 1, 81 do
        if st.v[i] == 0 then
            local m = ALL
            for _i, p in ipairs(PEERS[i]) do
                local pv = st.v[p]
                if pv ~= 0 then m = band(m, bnot(BIT[pv])) end
            end
            st.c[i] = m
        else
            st.c[i] = 0
        end
    end
    return st
end

local function place(st, i, d)
    st.v[i], st.c[i] = d, 0
    local nb = bnot(BIT[d])
    for _i, p in ipairs(PEERS[i]) do st.c[p] = band(st.c[p], nb) end
end

local function solved(st)
    for i = 1, 81 do
        if st.v[i] == 0 then return false end
    end
    return true
end

-- Cells of unit u that still have digit d as a candidate.
local function where(st, u, d)
    local b, out = BIT[d], {}
    for _i, i in ipairs(UNITS[u]) do
        if band(st.c[i], b) ~= 0 then out[#out + 1] = i end
    end
    return out
end

local function set(list)
    local s = {}
    for _i, i in ipairs(list) do s[i] = true end
    return s
end

-- Elimination steps carry elims = { {cell, mask}, ... }; only steps that remove something
-- are returned.
local function elimsFrom(st, cells, mask, skip)
    local out = {}
    for _i, i in ipairs(cells) do
        if not (skip and skip[i]) and band(st.c[i], mask) ~= 0 then
            out[#out + 1] = { i, band(st.c[i], mask) }
        end
    end
    return out
end

-- Level 1 -----------------------------------------------------------------
local function findHidden(st)
    for _i, u in ipairs(UNIT_ORDER) do
        for d = 1, 9 do
            local cells = where(st, u, d)
            if #cells == 1 then
                return { kind = "hidden", level = 1, cell = cells[1], digit = d, unit = u }
            end
        end
    end
end

local function findNaked(st)
    for i = 1, 81 do
        if st.v[i] == 0 and POP[st.c[i]] == 1 then
            return { kind = "naked", level = 1, cell = i, digit = DIGITS[st.c[i]][1] }
        end
    end
end

-- Level 2 -----------------------------------------------------------------
-- A number confined to one row or column inside a box leaves the rest of that line.
local function findPointing(st)
    for u = 19, 27 do
        for d = 1, 9 do
            local cells = where(st, u, d)
            if #cells >= 2 then
                for _i, line in ipairs({ ROW, COL }) do
                    local same = true
                    for k = 2, #cells do
                        if line[cells[k]] ~= line[cells[1]] then same = false break end
                    end
                    if same then
                        local lu = (line == ROW) and line[cells[1]] or 9 + line[cells[1]]
                        local elims = elimsFrom(st, UNITS[lu], BIT[d], set(UNITS[u]))
                        if #elims > 0 then
                            return { kind = "pointing", level = 2, unit = u, unit2 = lu, digit = d,
                                     pattern = cells, elims = elims }
                        end
                    end
                end
            end
        end
    end
end

-- A number confined to one box inside a row or column leaves the rest of that box.
local function findClaiming(st)
    for u = 1, 18 do
        for d = 1, 9 do
            local cells = where(st, u, d)
            if #cells >= 2 then
                local same = true
                for k = 2, #cells do
                    if BOX[cells[k]] ~= BOX[cells[1]] then same = false break end
                end
                if same then
                    local bu = 18 + BOX[cells[1]]
                    local elims = elimsFrom(st, UNITS[bu], BIT[d], set(UNITS[u]))
                    if #elims > 0 then
                        return { kind = "claiming", level = 2, unit = u, unit2 = bu, digit = d,
                                 pattern = cells, elims = elims }
                    end
                end
            end
        end
    end
end

-- Two cells of a unit with the same two candidates own those two numbers.
local function findNakedPair(st)
    for _i, u in ipairs(UNIT_ORDER) do
        local cells = UNITS[u]
        for a = 1, 8 do
            local ma = st.c[cells[a]]
            if POP[ma] == 2 then
                for b = a + 1, 9 do
                    if st.c[cells[b]] == ma then
                        local elims = elimsFrom(st, cells, ma, set({ cells[a], cells[b] }))
                        if #elims > 0 then
                            return { kind = "naked_pair", level = 2, unit = u, digits = DIGITS[ma],
                                     pattern = { cells[a], cells[b] }, elims = elims }
                        end
                    end
                end
            end
        end
    end
end

-- Level 3 -----------------------------------------------------------------
-- Positions (as a mask of unit slots 1-9) of digit d in unit u.
local function slots(st, u, d)
    local b, m = BIT[d], 0
    for k, i in ipairs(UNITS[u]) do
        if band(st.c[i], b) ~= 0 then m = bor(m, BIT[k]) end
    end
    return m
end

-- Two numbers that fit only in the same two cells of a unit: those cells hold nothing else.
local function findHiddenPair(st)
    for _i, u in ipairs(UNIT_ORDER) do
        local pos = {}
        for d = 1, 9 do pos[d] = slots(st, u, d) end
        for d1 = 1, 8 do
            if POP[pos[d1]] == 2 then
                for d2 = d1 + 1, 9 do
                    if pos[d2] == pos[d1] then
                        local keep = bor(BIT[d1], BIT[d2])
                        local cells = {}
                        for _j, k in ipairs(DIGITS[pos[d1]]) do cells[#cells + 1] = UNITS[u][k] end
                        local elims = elimsFrom(st, cells, band(ALL, bnot(keep)))
                        if #elims > 0 then
                            return { kind = "hidden_pair", level = 3, unit = u, digits = { d1, d2 },
                                     pattern = cells, elims = elims }
                        end
                    end
                end
            end
        end
    end
end

-- Three cells of a unit whose candidates together are only three numbers.
local function findNakedTriple(st)
    for _i, u in ipairs(UNIT_ORDER) do
        local cells = {}
        for _j, i in ipairs(UNITS[u]) do
            local n = POP[st.c[i]]
            if n == 2 or n == 3 then cells[#cells + 1] = i end
        end
        for a = 1, #cells - 2 do
            for b = a + 1, #cells - 1 do
                for c = b + 1, #cells do
                    local m = bor(st.c[cells[a]], st.c[cells[b]], st.c[cells[c]])
                    if POP[m] == 3 then
                        local trio = { cells[a], cells[b], cells[c] }
                        local elims = elimsFrom(st, UNITS[u], m, set(trio))
                        if #elims > 0 then
                            return { kind = "naked_triple", level = 3, unit = u, digits = DIGITS[m],
                                     pattern = trio, elims = elims }
                        end
                    end
                end
            end
        end
    end
end

-- A number in exactly two places in each of two rows, in the same two columns (or the other
-- way round): it is out of the rest of those columns.
local function findXWing(st)
    for d = 1, 9 do
        for base = 0, 9, 9 do                       -- 0: rows as base, 9: columns as base
            local cover = (base == 0) and 9 or -9
            for u1 = base + 1, base + 8 do
                local p1 = slots(st, u1, d)
                if POP[p1] == 2 then
                    for u2 = u1 + 1, base + 9 do
                        if slots(st, u2, d) == p1 then
                            local ks = DIGITS[p1]
                            local lines = { ks[1] + base + cover, ks[2] + base + cover }
                            local skip = set(UNITS[u1])
                            for _i, i in ipairs(UNITS[u2]) do skip[i] = true end
                            local elims = elimsFrom(st, UNITS[lines[1]], BIT[d], skip)
                            for _i, e in ipairs(elimsFrom(st, UNITS[lines[2]], BIT[d], skip)) do
                                elims[#elims + 1] = e
                            end
                            if #elims > 0 then
                                local pattern = {}
                                for _i, uu in ipairs({ u1, u2 }) do
                                    for _j, k in ipairs(ks) do pattern[#pattern + 1] = UNITS[uu][k] end
                                end
                                return { kind = (base == 0) and "xwing_rows" or "xwing_cols", level = 3,
                                         digit = d, units = { u1, u2 }, lines = lines, pattern = pattern,
                                         elims = elims }
                            end
                        end
                    end
                end
            end
        end
    end
end

-- Pivot {a,b} sees pincers {a,c} and {b,c}: one pincer is c, so c is out of cells seeing both.
local function findXYWing(st)
    for p = 1, 81 do
        local mp = st.c[p]
        if POP[mp] == 2 then
            for _i, q1 in ipairs(PEERS[p]) do
                local m1 = st.c[q1]
                if POP[m1] == 2 and POP[band(m1, mp)] == 1 then
                    for _j, q2 in ipairs(PEERS[p]) do
                        local m2 = st.c[q2]
                        if q2 ~= q1 and POP[m2] == 2 and POP[band(m2, mp)] == 1 and band(m2, m1, mp) == 0 then
                            local cm = band(m1, m2)
                            if POP[cm] == 1 then
                                local elims = {}
                                for _k, i in ipairs(PEERS[q1]) do
                                    if i ~= p and i ~= q2 and SEES[q2][i] and band(st.c[i], cm) ~= 0 then
                                        elims[#elims + 1] = { i, cm }
                                    end
                                end
                                if #elims > 0 then
                                    return { kind = "xywing", level = 3, digit = DIGITS[cm][1],
                                             pattern = { p, q1, q2 }, elims = elims }
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

-- Cheapest first, so the first step found is also the easiest one.
local ELIMINATIONS = {
    { findPointing, 2 }, { findClaiming, 2 }, { findNakedPair, 2 },
    { findHiddenPair, 3 }, { findNakedTriple, 3 }, { findXWing, 3 }, { findXYWing, 3 },
}

local function findElimination(st, max_level)
    for _i, e in ipairs(ELIMINATIONS) do
        if e[2] > max_level then return nil end
        local s = e[1](st)
        if s then return s end
    end
end

local function apply(st, s)
    if s.cell then
        place(st, s.cell, s.digit)
    else
        for _i, e in ipairs(s.elims) do st.c[e[1]] = band(st.c[e[1]], bnot(e[2])) end
    end
end

-- Rates a puzzle by solving it the way a person would. Returns { level, steps, deep, counts }:
-- level 1-3 is the hardest technique needed (0 when already solved), 4 when the techniques
-- here are not enough (or, with max_level, when something harder than that is needed). deep is
-- how many of the steps needed a level-3 technique, which separates hard from expert puzzles.
-- trace, when given, receives every step (for tests).
function Logic.grade(values, max_level, trace)
    max_level = max_level or 3
    local st = newState(values)
    local res = { level = 0, steps = 0, deep = 0, counts = {} }
    while not solved(st) do
        local s = findHidden(st) or findNaked(st) or findElimination(st, max_level)
        if not s then
            res.level = 4
            return res
        end
        apply(st, s)
        if trace then trace[#trace + 1] = s end
        if s.level > res.level then res.level = s.level end
        if s.level == 3 then res.deep = res.deep + 1 end
        res.steps = res.steps + 1
        res.counts[s.kind] = (res.counts[s.kind] or 0) + 1
    end
    return res
end

-- Five difficulty tiers, easiest first. tech is the hardest technique a tier needs: gentle and
-- easy both need only singles and differ by how many clues are left (gentle is roomy, easy is
-- lean); medium adds the level-2 moves; hard and expert both need the level-3 moves, but expert
-- leans on them (deep_min) and leaves the fewest clues, while hard uses them sparingly (deep_max).
-- floor is the fewest clues the generator will strip a puzzle down to.
local SPEC = {
    gentle = { tech = 1, floor = 50 },
    easy   = { tech = 1, floor = 38 },
    medium = { tech = 2, floor = 30 },
    hard   = { tech = 3, floor = 26, deep_max = 2 },
    expert = { tech = 3, floor = 24, deep_min = 3 },
}
Logic.LEVELS = { "gentle", "easy", "medium", "hard", "expert" }
-- The hardest technique each tier needs, for tests and labels.
Logic.TECH = {}
for name, spec in pairs(SPEC) do Logic.TECH[name] = spec.tech end

local NAME_OF = { "singles", "pairs", "advanced" }
function Logic.levelName(tech) return NAME_OF[tech] end

-- Makes a puzzle of the given difficulty (a name from Logic.LEVELS). opts:
--   random(n) -> 1..n (default math.random), yield() called often (for Thinker),
--   stopped() -> true to give up (returns nil).
-- Returns puzzle, solution, grade.
function Logic.generate(level, opts)
    opts = opts or {}
    local rand = opts.random or math.random
    local yield = opts.yield or function() end
    local spec = SPEC[level] or SPEC.easy
    local target = spec.tech
    local floor_clues = spec.floor
    for _attempt = 1, opts.attempts or 4000 do
        local solution = randomFull(rand)
        local puzzle = copy(solution)
        local clues = 81
        -- Remove cells in pairs opposite each other, so the puzzle is symmetric.
        local order = {}
        for i = 1, 41 do order[i] = i end
        shuffle(order, rand)
        for _i, i in ipairs(order) do
            if opts.stopped and opts.stopped() then return nil end
            local j = 82 - i
            local n = (i == j) and 1 or 2
            if clues - n >= floor_clues then
                local vi, vj = puzzle[i], puzzle[j]
                puzzle[i], puzzle[j] = 0, 0
                -- Never remove a cell that would need a technique above this tier, so the
                -- puzzle always solves by logic alone; the solver count double-checks it is unique.
                if Logic.grade(puzzle, target).level <= target and Logic.countSolutions(puzzle, 2) == 1 then
                    clues = clues - n
                else
                    puzzle[i], puzzle[j] = vi, vj
                end
                yield()
            end
        end
        -- Accept only a puzzle that truly sits in this tier: it needs the tier's top technique,
        -- and, for hard and expert, uses the level-3 moves the right number of times.
        local g = Logic.grade(puzzle, target)
        if g.level == target
            and (not spec.deep_min or g.deep >= spec.deep_min)
            and (not spec.deep_max or g.deep <= spec.deep_max) then
            g.clues = clues
            return puzzle, solution, g
        end
    end
end

---------------------------------------------------------------------------
-- Hints
---------------------------------------------------------------------------
-- English templates; the screen passes them through gettext.
Logic.TEXT = {
    naked = "Only %d fits in this cell: every other number is already in its row, column or box.",
    hidden = "%d fits nowhere else in %s.",
    pointing = "In %s, %d can only go in the framed cells, all in %s. So %d is out of the rest of %s.",
    claiming = "In %s, %d can only go in the framed cells, all in %s. So %d is out of the rest of that box.",
    naked_pair = "The two framed cells in %s can only hold %d and %d, so no other cell there can.",
    hidden_pair = "In %s, %d and %d fit only in the two framed cells, so those cells hold nothing else.",
    naked_triple = "The three framed cells in %s can only hold %d, %d and %d, so no other cell there can.",
    xwing_rows = "In rows %d and %d, %d fits only in columns %d and %d. So %d is out of the rest of those columns.",
    xwing_cols = "In columns %d and %d, %d fits only in rows %d and %d. So %d is out of the rest of those rows.",
    xywing = "The three framed cells form a Y-wing: one of the two outer ones must be %d, so %d is out of cells that see both.",
    wrong_row = "This %d clashes with the %d in the same row.",
    wrong_column = "This %d clashes with the %d in the same column.",
    wrong_box = "This %d clashes with the %d in the same box.",
    wrong = "This %d is not right. Erase it and look again.",
    reveal = "No simple step is left from here. This cell is %d.",
    row = "row %d",
    column = "column %d",
}
Logic.BOX_NAMES = { "the top-left box", "the top-middle box", "the top-right box",
                    "the middle-left box", "the centre box", "the middle-right box",
                    "the bottom-left box", "the bottom-middle box", "the bottom-right box" }
Logic.NAMES = {
    naked = "only number left", hidden = "only place left", pointing = "pointing pair",
    claiming = "box-line reduction", naked_pair = "naked pair", hidden_pair = "hidden pair",
    naked_triple = "naked triple", xwing_rows = "X-wing", xwing_cols = "X-wing", xywing = "Y-wing",
    wrong = "mistake", reveal = "reveal",
}

function Logic.unitName(u)
    if u <= 9 then return string.format(Logic.TEXT.row, u) end
    if u <= 18 then return string.format(Logic.TEXT.column, u - 9) end
    return Logic.BOX_NAMES[u - 18]
end

local function describe(s)
    local T, name = Logic.TEXT, Logic.unitName
    local k = s.kind
    if k == "naked" then return string.format(T.naked, s.digit) end
    if k == "hidden" then return string.format(T.hidden, s.digit, name(s.unit)) end
    if k == "pointing" or k == "claiming" then
        return string.format(T[k], name(s.unit), s.digit, name(s.unit2), s.digit, name(s.unit2))
    end
    if k == "naked_pair" or k == "hidden_pair" then
        return string.format(T[k], name(s.unit), s.digits[1], s.digits[2])
    end
    if k == "naked_triple" then return string.format(T[k], name(s.unit), s.digits[1], s.digits[2], s.digits[3]) end
    if k == "xwing_rows" or k == "xwing_cols" then
        local off = (k == "xwing_rows") and 0 or 9
        local cross = (k == "xwing_rows") and 9 or 0
        return string.format(T[k], s.units[1] - off, s.units[2] - off, s.digit,
            s.lines[1] - cross, s.lines[2] - cross, s.digit)
    end
    if k == "xywing" then return string.format(T[k], s.digit, s.digit) end
    return ""
end
Logic.describe = describe

-- Cells to shade for a step: the units it talks about.
local function shade(s)
    local cells = {}
    local function add(u) for _i, i in ipairs(UNITS[u]) do cells[i] = true end end
    if s.unit then add(s.unit) end
    if s.unit2 then add(s.unit2) end
    if s.units then add(s.units[1]); add(s.units[2]) end
    if s.kind == "naked" then
        add(ROW[s.cell]); add(9 + COL[s.cell]); add(18 + BOX[s.cell])
    end
    return cells
end

-- The next step for a person at `values` (givens plus their answers; 0 = empty).
-- Returns nil when the grid is full and right, else
--   { kind, cell, digit, parts = { { text, shade = {cell=true}, frame = {cells} }, ... } }
-- where the parts are shown one per tap of "hint": eliminations first, then the placement.
-- kind "wrong" points at a wrong answer; "reveal" when no technique here finds a step.
function Logic.hint(values, solution)
    -- A wrong answer first: logic from a wrong grid would mislead. Prefer a visible clash.
    local wrong, clash, clash_unit
    for i = 1, 81 do
        local v = values[i]
        if v ~= 0 and solution and v ~= solution[i] then
            for _i, u in ipairs({ ROW[i], 9 + COL[i], 18 + BOX[i] }) do
                for _j, p in ipairs(UNITS[u]) do
                    if p ~= i and values[p] == v and not clash then clash, clash_unit = p, u end
                end
            end
            if clash then wrong = i break end
            wrong = wrong or i
        end
    end
    if wrong then
        local v = values[wrong]
        local text
        if clash then
            local what = (clash_unit <= 9) and "wrong_row" or (clash_unit <= 18) and "wrong_column" or "wrong_box"
            text = string.format(Logic.TEXT[what], v, v)
        else
            text = string.format(Logic.TEXT.wrong, v)
        end
        return { kind = "wrong", cell = wrong, digit = v, parts = { {
            text = text, shade = clash and shade({ unit = clash_unit }) or {}, frame = { clash } } } }
    end

    local st = newState(values)
    if solved(st) then return nil end
    local steps = {}
    for _guard = 1, 100 do
        local s = findHidden(st) or findNaked(st)
        if s then
            local parts = {}
            -- Only the last few eliminations: the ones that opened up this step.
            for k = math.max(1, #steps - 1), #steps do
                local e = steps[k]
                parts[#parts + 1] = { text = describe(e), shade = shade(e), frame = e.pattern, kind = e.kind }
            end
            parts[#parts + 1] = { text = describe(s), shade = shade(s), frame = {}, kind = s.kind }
            return { kind = s.kind, cell = s.cell, digit = s.digit, parts = parts,
                     level = (#steps > 0) and steps[#steps].level or 1 }
        end
        local e = findElimination(st, 3)
        if not e then break end
        apply(st, e)
        steps[#steps + 1] = e
    end
    -- Nothing found: reveal the empty cell with the fewest candidates.
    local best, best_n = nil, 10
    for i = 1, 81 do
        if st.v[i] == 0 and POP[st.c[i]] < best_n then best, best_n = i, POP[st.c[i]] end
    end
    if not best or not solution then return nil end
    return { kind = "reveal", cell = best, digit = solution[best], parts = { {
        text = string.format(Logic.TEXT.reveal, solution[best]), shade = {}, frame = {}, kind = "reveal" } } }
end

return Logic
