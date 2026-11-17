-- luacheck: no max line length
-- Sudoku logic: solver, uniqueness check, generator difficulty, grader steps and hints.
-- Usage: luajit tests/test_sudoku.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local Logic = require("afterword/games/sudoku/logic")
local bit = require("bit")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-52s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end

-- A small seeded generator, so runs repeat exactly.
local function rng(seed)
    local s = seed
    return function(n)
        s = (s * 1103515245 + 12345) % 2147483648
        return math.floor(s / 65536) % n + 1
    end
end

-- Known puzzles
local WIKI = "53..7....6..195....98....6.8...6...34..8.3..17...2...6.6....28....419..5....8..79"
local WIKI_SOL = "534678912672195348198342567859761423426853791713924856961537284287419635345286179"
local INKALA = "8..........36......7..9.2...5...7.......457.....1...3...1....68..85...1..9....4.."
local INKALA_SOL = "812753649943682175675491283154237896369845721287169534521974368438526917796318452"

check("solve wikipedia puzzle", Logic.format(Logic.solve(Logic.parse(WIKI))), WIKI_SOL)
check("solve Inkala's 'hardest' puzzle", Logic.format(Logic.solve(Logic.parse(INKALA))), INKALA_SOL)
check("wikipedia puzzle has one solution", Logic.countSolutions(Logic.parse(WIKI), 2), 1)
check("Inkala puzzle has one solution", Logic.countSolutions(Logic.parse(INKALA), 2), 1)
local first_row = Logic.parse("534678912" .. string.rep(".", 72))
check("one given row: several solutions (stops at 2)", Logic.countSolutions(first_row, 2), 2)
check("empty grid: counts up to the limit", Logic.countSolutions({}, 5), 5)
local clash = Logic.parse("55" .. string.rep(".", 79))
check("two 5s in a row: no solution", Logic.countSolutions(clash, 2), 0)
check("no solution -> solve returns nil", Logic.solve(clash), nil)
-- Remove one clue from a unique puzzle until it stops being unique.
local loose = Logic.parse(WIKI)
local removed = 0
for i = 1, 81 do
    if loose[i] ~= 0 then
        local v = loose[i]
        loose[i] = 0
        if Logic.countSolutions(loose, 2) == 2 then removed = i break end
        loose[i] = v
    end
end
check("removing clues eventually breaks uniqueness", removed > 0, true)

check("wikipedia puzzle needs singles only", Logic.grade(Logic.parse(WIKI)).level, 1)
check("Inkala puzzle is beyond these techniques", Logic.grade(Logic.parse(INKALA)).level, 4)
check("a solved grid grades 0", Logic.grade(Logic.parse(WIKI_SOL)).level, 0)

-- Every step the grader takes must agree with the solution.
local function stepsValid(puzzle, solution)
    local trace = {}
    Logic.grade(puzzle, 3, trace)
    for _i, s in ipairs(trace) do
        if s.cell then
            if solution[s.cell] ~= s.digit then return false, s.kind end
        else
            for _j, e in ipairs(s.elims) do
                if bit.band(e[2], Logic.BIT[solution[e[1]]]) ~= 0 then return false, s.kind end
            end
        end
    end
    return true, #trace
end

-- Plays a whole game with hints only; every hint must be right and need no reveal.
local function playByHints(puzzle, solution)
    local values = Logic.copy(puzzle)
    local n, longest = 0, 0
    while true do
        local h = Logic.hint(values, solution)
        if not h then break end
        if h.kind == "reveal" then return false, "reveal" end
        if values[h.cell] ~= 0 or h.digit ~= solution[h.cell] then return false, "wrong digit" end
        for _i, part in ipairs(h.parts) do
            if not part.text or part.text == "" then return false, "empty text" end
            longest = math.max(longest, #part.text)
        end
        values[h.cell] = h.digit
        n = n + 1
        if n > 81 then return false, "too many" end
    end
    for i = 1, 81 do
        if values[i] ~= solution[i] then return false, "unsolved" end
    end
    return true, n, longest
end

local KINDS = Logic.LEVELS       -- gentle, easy, medium, hard, expert
local PER_LEVEL = 10
local longest_text = 0
local avg_clues, avg_deep = {}, {}
for li, level in ipairs(KINDS) do
    local tech = Logic.TECH[level]
    local rand = rng(1000 + li)
    local all_unique, all_level, all_harder, all_steps, all_hints, all_deep = true, true, true, true, true, true
    local ms, worst, clues, deep_sum = 0, 0, 0, 0
    for _k = 1, PER_LEVEL do
        local t0 = os.clock()
        local puzzle, solution, g = Logic.generate(level, { random = rand })
        local t = (os.clock() - t0) * 1000
        ms, worst = ms + t, math.max(worst, t)
        if not puzzle then
            all_unique, all_level = false, false
            break
        end
        clues = clues + g.clues
        if Logic.countSolutions(puzzle, 2) ~= 1 then all_unique = false end
        if Logic.format(Logic.solve(puzzle)) ~= Logic.format(solution) then all_unique = false end
        -- It needs the tier's top technique, and nothing harder.
        if Logic.grade(puzzle).level ~= tech then all_level = false end
        -- It really needs that technique: one level lower cannot finish it.
        if tech > 1 and Logic.grade(puzzle, tech - 1).level ~= 4 then all_harder = false end
        -- hard uses the level-3 moves sparingly; expert leans on them.
        local deep = Logic.grade(puzzle).deep
        deep_sum = deep_sum + deep
        if level == "hard" and deep > 2 then all_deep = false end
        if level == "expert" and deep < 3 then all_deep = false end
        if not stepsValid(puzzle, solution) then all_steps = false end
        local ok, _n, longest = playByHints(puzzle, solution)
        if not ok then all_hints = false end
        longest_text = math.max(longest_text, longest or 0)
    end
    avg_clues[level] = clues / PER_LEVEL
    avg_deep[level] = deep_sum / PER_LEVEL
    check(level .. ": every puzzle has exactly one solution", all_unique, true)
    check(level .. ": grader rates every puzzle " .. level, all_level, true)
    if tech > 1 then check(level .. ": easier techniques are not enough", all_harder, true) end
    if level == "hard" or level == "expert" then
        check(level .. ": advanced-step count fits the tier", all_deep, true)
    end
    check(level .. ": every grader step matches the solution", all_steps, true)
    check(level .. ": hints alone solve it, all correct", all_hints, true)
    print(string.format("  %s: %.1f ms average, %.1f ms worst, %.1f clues", level, ms / PER_LEVEL, worst, clues / PER_LEVEL))
end
-- The tiers are genuinely different, not just relabelled: gentle is roomier than easy, and
-- expert leans on the advanced techniques more than hard does.
check("gentle leaves more clues than easy", avg_clues.gentle > avg_clues.easy, true)
check("expert needs more advanced steps than hard", avg_deep.expert > avg_deep.hard, true)
check("hint texts fit the message area (<= 130 chars)", longest_text <= 130, true)

-- Hints on a specific grid
local wiki, wiki_sol = Logic.parse(WIKI), Logic.parse(WIKI_SOL)
local h = Logic.hint(wiki, wiki_sol)
check("first hint on the wikipedia puzzle is right", h.digit, wiki_sol[h.cell])
check("first hint is a single", h.kind == "hidden" or h.kind == "naked", true)
-- Row 1 is 53..7....; a 5 in row 1 column 3 clashes with the 5 in column 1.
local bad = Logic.copy(wiki)
bad[3] = 5
h = Logic.hint(bad, wiki_sol)
check("a clashing answer is pointed out", h.kind .. "@" .. h.cell, "wrong@3")
check("clash text names the row", h.parts[1].text, "This 5 clashes with the 5 in the same row.")
bad = Logic.copy(wiki)
bad[3] = 1           -- the solution has 4 here; 1 clashes with nothing visible
h = Logic.hint(bad, wiki_sol)
check("a quiet wrong answer is pointed out", h.kind .. "@" .. h.cell, "wrong@3")
check("a full, right grid has no hint", Logic.hint(wiki_sol, wiki_sol), nil)
local ink, ink_sol = Logic.parse(INKALA), Logic.parse(INKALA_SOL)
local ok_ink = true
for _k = 1, 60 do
    h = Logic.hint(ink, ink_sol)
    if not h then break end
    if h.digit ~= ink_sol[h.cell] or ink[h.cell] ~= 0 then ok_ink = false break end
    ink[h.cell] = h.digit
end
check("hints (with reveals) solve Inkala's puzzle correctly", ok_ink and Logic.format(ink) == INKALA_SOL, true)

check("unit names", Logic.unitName(3) .. " / " .. Logic.unitName(14) .. " / " .. Logic.unitName(23), "row 3 / column 5 / the centre box")
check("mask helpers", table.concat(Logic.digits(bit.bor(Logic.BIT[2], Logic.BIT[7])), ","), "2,7")
check("single digit of a one-number mask", Logic.single(Logic.BIT[4]), 4)
check("no single digit for two numbers", Logic.single(bit.bor(Logic.BIT[2], Logic.BIT[7])), nil)

print(failed == 0 and "sudoku: ok" or ("sudoku: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
