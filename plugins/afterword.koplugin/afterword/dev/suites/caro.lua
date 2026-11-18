-- Self-test: Gomoku. Tap to zoom, play against the computer, the page-button cursor, undo,
-- resume, the map, a hard-level move, a five in two-player mode, and no blocked fives.
local AI = require("afterword/games/caro/ai")

return function(T)
    local function S() return T.current end
    -- Plays point `name` ("h8") the way a person would: on the full board the first tap
    -- zooms in, and a point outside the zoomed part is reached through the map.
    local function tapPoint(name)
        local c, r = AI.coords(AI.parse(name))
        local x, y = S():pointXY(c, r)
        if x and not S().zoom then
            T:tap(x, y)
            x, y = S():pointXY(c, r)
        elseif not x then
            local mp, cell = S().map, S().map_cell
            T:tap(mp.x + c * cell + math.floor(cell / 2), mp.y + (AI.N - 1 - r) * cell + math.floor(cell / 2))
            x, y = S():pointXY(c, r)
        end
        T:tap(x, y)
    end
    -- The first empty point of a list.
    local function free(names)
        for name in names:gmatch("%S+") do
            if S().game.board[AI.parse(name)] == 0 then return name end
        end
    end
    local reply = { wait = function() return not S().thinker:busy() end, timeout = 30, label = "computer replied" }
    local function playSeq(seq)
        for name in seq:gmatch("%S+") do tapPoint(name) end
    end
    local saved

    return {
        function() T:open("caro") end,
        function()
            T:check("starts on the full board", S().zoom == nil and #S().game.moves == 0)
            T:shot("caro-start")
        end,
        -- First tap on the full board zooms in around it.
        function()
            local x, y = S().full:center(7, 7)
            T:tap(x, y)
        end,
        function()
            T:check("tap zooms in", S().zoom ~= nil and #S().game.moves == 0, S():testSummary())
            local mm = S().zb.cell * 25.4 / S().m.dpi
            T:note(string.format("zoomed point spacing %d px = %.1f mm at %d dpi (full board %d px = %.1f mm)",
                S().zb.cell, mm, S().m.dpi, S().full.cell, S().full.cell * 25.4 / S().m.dpi))
            T:check("zoomed points are at least 9 mm apart", mm >= 9, string.format("%.1f mm", mm))
            T:shot("caro-zoomed-empty")
        end,
        -- Second tap places the stone; the computer answers.
        function() tapPoint("h8") end,
        reply,
        function()
            T:check("computer answered", #S().game.moves == 2, S():testSummary())
            T:check("still zoomed after the reply", S().zoom ~= nil)
            T:shot("caro-reply")
        end,
        function() tapPoint(free("i9 g7 i7 g9 h9")) end,
        reply,
        function() tapPoint(free("g9 i7 g7 h7 h9 j9")) end,
        reply,
        function()
            T:check("six stones down", #S().game.moves == 6, S():testSummary())
            T:shot("caro-middle")
        end,
        -- Page buttons move a cursor; "place" plays it.
        function() S():onPageFwd(); S():onPageFwd() end,
        function()
            T:check("page buttons show a cursor", S().pt ~= nil, S():testSummary())
            T:shot("caro-cursor")
        end,
        function() S():onHint("place") end,
        reply,
        function() T:check("placed at the cursor", #S().game.moves == 8 and S().pt == nil, S():testSummary()) end,
        -- Undo takes back your move and the computer's.
        function() S():onHint("undo") end,
        reply,
        function() T:check("undo goes back two moves", #S().game.moves == 6, S():testSummary()) end,
        -- Close and reopen: the game and the zoom come back.
        function()
            saved = { moves = table.concat(S().game.moves, ","), zoom = S():mainRight() }
            S():onClose()
        end,
        function() T:open("caro") end,
        function()
            T:check("game resumes", table.concat(S().game.moves, ",") == saved.moves, S():testSummary())
            T:check("zoom resumes", S():mainRight() == saved.zoom, tostring(S():mainRight()))
        end,
        -- The map: a tap there moves the zoomed window.
        function()
            local mp, cell = S().map, S().map_cell
            T:tap(mp.x + 2 * cell, mp.y + 2 * cell)      -- near c13, top-left
        end,
        function()
            T:check("map tap moves the window", S().zoom and S().zoom.c == 0 and S().zoom.r == 8, S():testSummary())
            T:shot("caro-map-moved")
        end,
        function() S():onHint("board") end,
        function()
            T:check("board goes back to the full view", S().zoom == nil)
            T:shot("caro-full")
        end,
        -- Hard level: time one move.
        function()
            S().level = 3
            S():zoomAround()
            tapPoint(free("j10 f6 j6 f10 k11 e5"))
        end,
        { wait = function() return not S().thinker:busy() end, timeout = 30, label = "hard level replied" },
        function()
            T:check("hard level answered", #S().game.moves == 8, S():testSummary())
            T:note(string.format("hard move took %.3f s here (Kobo: roughly 15x, capped at %.1f s by the budget)",
                S().think_s or -1, AI.LEVELS[3].budget))
            T:shot("caro-hard-reply")
        end,
        -- Two players: black makes five.
        function() S():newGame("both") end,
        function() playSeq("f8 f9 g8 g9 h8 h9 i8 i9") end,
        function() T:check("no winner at four", S().game.winner == nil, S():testSummary()) end,
        function() tapPoint("j8") end,
        function()
            T:check("five in a row wins", S().game.winner == AI.BLACK, S():testSummary())
            T:check("winning line is marked", S().game.winLine and #S().game.winLine == 5)
            T:shot("caro-win-zoomed")
        end,
        function() S():onHint("board") end,
        function() T:shot("caro-win-full") end,
        -- No blocked fives: five blocked at both ends does not win.
        function()
            S().rule_block2 = true
            S():newGame("both")
        end,
        function() playSeq("f8 d8 g8 j8 h8 f11 i8 g11") end,
        function() tapPoint("e8") end,
        function()
            T:check("no blocked fives: blocked five does not win", S().game.winner == nil and #S().game.moves == 9,
                S():testSummary())
            T:check("no blocked fives: the map says why", S().note ~= nil, tostring(S().note))
            S():zoomAt(6, 7)    -- d8 to j8: the five and both blocking stones
            S():refresh("status")
            T:shot("caro-no-blocked-fives")
        end,
        function()
            S().rule_block2 = false
            S():newGame("b")
        end,
    }
end
