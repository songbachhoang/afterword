-- luacheck: no max line length
-- Self-test: sudoku. A new easy puzzle, answers and pencil marks from the pad, a hint, check,
-- undo, page buttons, resume after closing, a medium puzzle's two-part hint, finishing, menu,
-- then the two tiers at the ends of the range: a roomy gentle puzzle and a lean expert one.
local Logic = require("afterword/games/sudoku/logic")

return function(T)
    local S = function() return T.current end
    local function tapCellIndex(i)
        local r, c = Logic.rowCol(i)
        T:tapCell(c - 1, 9 - r)
    end
    local function tapKey(id)
        for _, k in ipairs(S().keys) do
            if k.id == id then
                T:tap(k.rect.x + math.floor(k.rect.w / 2), k.rect.y + math.floor(k.rect.h / 2))
                return
            end
        end
    end
    -- The n-th empty cell (no given, no answer), in reading order.
    local function empty(n)
        local seen = 0
        for i = 1, 81 do
            if S().puzzle[i] == 0 and not S():value(i) then
                seen = seen + 1
                if seen == n then return i end
            end
        end
    end
    local function ready() return S().puzzle ~= nil and not S().thinker:busy() end
    local answer_cell, pencil_cell, wrong_cell
    return {
        function() T:open("sudoku") end,
        { wait = ready, timeout = 30, label = "made an easy puzzle" },
        function()
            local p = S().puzzle
            T:check("puzzle has one solution", Logic.countSolutions(p, 2) == 1)
            T:check("puzzle is easy", Logic.grade(p).level == 1, Logic.grade(p).level)
            T:check("pad keys are at least 9 mm", S().keys[1].rect.w >= S().m.tap and S().keys[1].rect.h >= S().m.tap,
                S().keys[1].rect.w .. "x" .. S().keys[1].rect.h .. " vs " .. S().m.tap)
            T:check("cells are at least 9 mm", S().board.cell >= S().m.tap, S().board.cell .. " vs " .. S().m.tap)
            T:shot("sudoku-start")
        end,
        -- An answer: select a cell, tap its number.
        function()
            answer_cell = empty(3)
            tapCellIndex(answer_cell)
            T:check("tapping an empty cell selects it", S().sel == answer_cell, S().sel)
        end,
        function() tapKey(S().solution[answer_cell]) end,
        function()
            T:check("one number is the answer", S():value(answer_cell) == S().solution[answer_cell], S():value(answer_cell))
            T:shot("sudoku-answer")
        end,
        -- A given can't be selected for editing.
        function()
            for i = 1, 81 do if S().puzzle[i] ~= 0 then tapCellIndex(i) break end end
            T:check("a given is not selected", S().sel == nil, S().sel)
            tapKey(5)
            T:check("the pad does nothing without a cell", S().status == "tap an empty cell first", S().status)
        end,
        -- Pencil marks: four numbers, then one taken off again.
        function()
            pencil_cell = empty(5)
            tapCellIndex(pencil_cell)
            for _, d in ipairs({ 1, 3, 5, 9 }) do tapKey(d) end
        end,
        function()
            T:check("four numbers are pencil marks", Logic.count(S().marks[pencil_cell]) == 4 and S():value(pencil_cell) == nil,
                table.concat(Logic.digits(S().marks[pencil_cell]), ","))
            T:shot("sudoku-pencil")
            tapKey(5)
            T:check("tapping a number again removes it", table.concat(Logic.digits(S().marks[pencil_cell]), ",") == "1,3,9")
        end,
        -- A hint selects its cell and explains it.
        function() S():onHint("hint") end,
        function()
            local tip = S().tip
            T:check("hint found a step", tip ~= nil and tip.parts[1].text ~= "", tip and tip.parts[1].text)
            T:check("hint selects its cell", tip and S().sel == tip.cell)
            T:check("hint is right", tip and tip.digit == S().solution[tip.cell])
            T:shot("sudoku-hint")
        end,
        -- A wrong answer, circled by check, then undone.
        function()
            wrong_cell = empty(8)
            tapCellIndex(wrong_cell)
            tapKey(S().solution[wrong_cell] % 9 + 1)
        end,
        function() S():onHint("check") end,
        function()
            T:check("check circles the wrong answer", S().wrong[wrong_cell] == true, S().status)
            T:shot("sudoku-check")
            S():onHint("undo")
            T:check("undo takes it back", S():value(wrong_cell) == nil and not S().wrong[wrong_cell])
        end,
        -- Page buttons move to the next and previous empty cell.
        function()
            tapCellIndex(answer_cell)
            S():onPageFwd()
            local want
            for i = answer_cell + 1, 81 do
                if S().puzzle[i] == 0 and not S():value(i) then want = i break end
            end
            T:check("page forward goes to the next empty cell", S().sel == want, tostring(S().sel) .. " vs " .. tostring(want))
            S():onPageBack()
            T:check("page back goes to the previous empty cell", S().sel ~= nil and S().sel < want, S().sel)
        end,
        -- Close and reopen: everything is still there.
        function() S():onClose() end,
        function() T:open("sudoku") end,
        function()
            T:check("answer survives reopening", S():value(answer_cell) == S().solution[answer_cell])
            T:check("pencil marks survive reopening", Logic.count(S().marks[pencil_cell]) == 3)
            T:check("no new puzzle on reopening", not S().thinker:busy())
        end,
        -- A medium puzzle, played by hints up to a step that needs more than singles.
        function() S():newGame("medium") end,
        { wait = ready, timeout = 60, label = "made a medium puzzle" },
        function()
            local s = S()
            T:check("medium puzzle needs pointing pairs or more", Logic.grade(s.puzzle, 1).level == 4 and Logic.grade(s.puzzle).level == 2)
            for _guard = 1, 81 do
                local tip = Logic.hint(s:values(), s.solution)
                if not tip or #tip.parts > 1 then break end
                s.marks[tip.cell] = Logic.BIT[tip.digit]
            end
            s.version = s.version + 1
            s:updateStatus()
            s:onHint("hint")
        end,
        function()
            local tip = S().tip
            T:check("multi-part hint: a deduction first", tip and #tip.parts > 1 and S().tip_stage == 1, tip and tip.kind)
            T:shot("sudoku-hint-step1")
            -- Each tap shows the next part, up to the placement.
            for _ = 2, tip and #tip.parts or 0 do S():onHint("hint") end
        end,
        function()
            local tip = S().tip
            T:check("then the placement", tip and S().tip_stage == #tip.parts and S().sel == tip.cell, S().tip_stage)
            T:shot("sudoku-hint-step2")
        end,
        -- Finish: fill all but one cell, then answer the last one from the pad.
        function()
            local s = S()
            local last
            for i = 1, 81 do
                if s.puzzle[i] == 0 then
                    if last then s.marks[last] = Logic.BIT[s.solution[last]] end
                    last = i
                end
            end
            s.marks[last] = 0
            s.version = s.version + 1
            tapCellIndex(last)
            tapKey(s.solution[last])
        end,
        function()
            T:check("solving the last cell finishes", S().done == true, S().status)
            T:check("the end shows the time taken", S().status:match("^solved in ") ~= nil, S().status)
            T:shot("sudoku-solved")
        end,
        function() S():onHint("menu") end,
        function() T:shot("sudoku-menu") end,
        function() T:closeTop() end,
        function() S():newGame("hard") end,
        { wait = ready, timeout = 90, label = "made a hard puzzle" },
        function()
            T:check("hard puzzle needs harder techniques", Logic.grade(S().puzzle, 2).level == 4 and Logic.grade(S().puzzle).level == 3)
            T:check("hard puzzle has one solution", Logic.countSolutions(S().puzzle, 2) == 1)
            T:check("the menu offers five difficulties", #Logic.LEVELS == 5, #Logic.LEVELS)
            T:shot("sudoku-hard")
        end,
        -- The gentle end: singles only, and plenty of clues to start from.
        function() S():newGame("gentle") end,
        { wait = ready, timeout = 60, label = "made a gentle puzzle" },
        function()
            local clues = 0
            for i = 1, 81 do if S().puzzle[i] ~= 0 then clues = clues + 1 end end
            T:check("gentle puzzle needs only singles", Logic.grade(S().puzzle).level == 1, Logic.grade(S().puzzle).level)
            T:check("gentle puzzle is roomy (>= 46 clues)", clues >= 46, clues)
            T:shot("sudoku-gentle")
        end,
        -- The expert end: it leans on the level-3 techniques.
        function() S():newGame("expert") end,
        { wait = ready, timeout = 120, label = "made an expert puzzle" },
        function()
            local g = Logic.grade(S().puzzle)
            T:check("expert puzzle needs the advanced techniques", g.level == 3, g.level)
            T:check("expert puzzle leans on them (>= 3 deep steps)", g.deep >= 3, g.deep)
            T:check("expert puzzle has one solution", Logic.countSolutions(S().puzzle, 2) == 1)
            T:shot("sudoku-expert")
        end,
    }
end
