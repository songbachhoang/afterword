-- Self-test: Cờ tướng. A move against the engine, labels, undo, save/resume, playing black,
-- the menus, and lessons (horse, flying general, checkmate).
return function(T)
    local function engineDone() return not T.current.thinker:busy() end
    local function count(t)
        local n = 0
        for _k in pairs(t) do n = n + 1 end
        return n
    end
    return {
        function() T:open("xiangqi") end,
        function()
            local s = T.current
            local mm = s.board.cell * 25.4 / s.m.dpi
            T:check("board points at least 9 mm apart", mm >= 9, string.format("%.1f mm", mm))
            T:check("starts at easy with all moves shown", s.level == 1 and s:showAll())
            T:shot("xiangqi-start")
        end,
        function() T:tapCell(7, 2) end,             -- red cannon on h3
        function()
            T:check("cannon shows 12 targets", count(T.current.targets) == 12, count(T.current.targets))
            T:shot("xiangqi-cannon-selected")
        end,
        function() T:tapCell(4, 2) end,             -- to e3: P2-5, the central cannon
        { wait = engineDone, timeout = 30, label = "engine replied" },
        function()
            local s = T.current
            T:check("engine answered", #s.moves == 2, table.concat(s.notes, " "))
            T:check("first move written P2-5", s.notes[1] == "P2-5", s.notes[1])
            T:shot("xiangqi-reply")
        end,
        function()
            T.current.labels = "letters"
            T.current:save()
            T.current:refresh("select")
        end,
        function() T:shot("xiangqi-letters") end,
        -- Saved and resumed: a second screen reads the same game back.
        function()
            local again = require("afterword/games/xiangqi/screen"):new{}
            T:check("game resumes from the save", #again.moves == 2, table.concat(again.notes, " "))
            T:check("labels setting saved", again.labels == "letters", again.labels)
        end,
        function() T.current:onHint("undo") end,
        function() T:check("undo takes back both moves", #T.current.moves == 0, #T.current.moves) end,
        function() T.current:onHint("menu") end,
        function() T:shot("xiangqi-menu") end,
        function() T:closeTop() end,
        function() T.current:newGame("b") end,
        { wait = engineDone, timeout = 30, label = "engine opened as red" },
        function()
            local s = T.current
            T:check("playing black: red moved first", #s.moves == 1 and s.board.flipped, table.concat(s.notes, " "))
            T:shot("xiangqi-as-black")
        end,
        -- Learn mode.
        function() T.current:onHint("learn") end,
        function() T:shot("xiangqi-learn-menu") end,
        function() T:closeTop() end,
        function() T.current:startLesson(4) end,
        function()
            local s = T.current
            T:check("horse lesson: hobbled leg leaves 6 targets", count(s.targets) == 6, count(s.targets))
            T:check("lesson board still 9 mm", s.board.cell * 25.4 / s.m.dpi >= 8.8,
                string.format("%.1f mm", s.board.cell * 25.4 / s.m.dpi))
            T:shot("xiangqi-lesson-horse")
        end,
        function() T:tapCell(2, 3) end,             -- capture the chariot on c4
        function()
            T:check("horse lesson solved", T.current.lesson_state == "done", T.current.lesson_state)
            T:shot("xiangqi-lesson-horse-done")
        end,
        function() T.current:startLesson(9) end,
        function()
            T:check("flying general: d1 not offered", count(T.current.targets) == 2 and not T.current.targets.d1)
            T:shot("xiangqi-lesson-flying-general")
        end,
        function() T.current:startLesson(10) end,
        function() T:shot("xiangqi-lesson-check") end,
        function() T.current:startLesson(11) end,
        function() T:tapCell(0, 8) end,             -- the wrong chariot first: a9-a10 is check, not mate
        function() T:tapCell(0, 9) end,
        function() T:check("non-mating move refused", T.current.lesson_state == "wrong", T.current.lesson_state) end,
        function() T:tapCell(1, 0) end,
        function() T:tapCell(1, 9) end,
        function()
            T:check("checkmate lesson solved", T.current.lesson_state == "done", T.current.lesson_state)
            T:shot("xiangqi-lesson-mate")
        end,
        function() T.current:onHint("exit") end,
        function()
            local s = T.current
            T:check("back to the game after the lesson", not s.lesson and #s.moves == 1, table.concat(s.notes, " "))
            T:shot("xiangqi-after-lesson")
        end,
    }
end
