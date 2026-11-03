-- Self-test: Othello (cờ lật). A game against the engine, an illegal tap, undo, legal-move
-- dots off, a forced pass and the shortest finished game with two players, resume after
-- closing, and a few moves against the hard level.
local Engine = require("afterword/games/othello/engine")

return function(T)
    local function tapSquare(name)
        T:tapCell(Engine.coords(name))
    end
    local function playAll(seq)
        for name in seq:gmatch("%S+") do tapSquare(name) end
    end
    local idle = { wait = function() return not T.current.thinker:busy() end, timeout = 30, label = "engine replied" }
    local function last() return T.current.moves[#T.current.moves] end
    local steps = {
        function() T:open("othello") end,
        function()
            local v = T.current.view
            local n = 0
            for _k in pairs(v.legal) do n = n + 1 end
            T:check("start position 2-2", v.black == 2 and v.white == 2, v.black .. "-" .. v.white)
            T:check("four legal moves", n == 4, n)
            T:check("you play black", T.current.human == "b" and T.current:humanToMove())
            T:shot("othello-start")
        end,
        function() tapSquare("f5") end,
        idle,
        function()
            T:check("engine answered", #T.current.moves == 2 and T.current:humanToMove(), table.concat(T.current.moves, " "))
            T:shot("othello-reply")
        end,
        function() tapSquare("a1") end,
        function()
            T:check("illegal tap is refused", #T.current.moves == 2 and T.current.note ~= nil, T.current.note)
            T:check("dots label hidden while dots show", T.current:idleRight() == nil)
            T:shot("othello-illegal")
        end,
        function() T.current:onHint("undo") end,
        function()
            T:check("undo goes back to the start", #T.current.moves == 0 and T.current:humanToMove(), #T.current.moves)
            T.current:setHints(false)
        end,
        function()
            T:check("dots can be hidden", T.current.hints == false)
            T:shot("othello-dots-off")
            T.current:setHints(true)
        end,
        -- Two players: black has no move at ply 9 and passes.
        function() T.current:newGame("both") end,
        function() playAll("f5 f6 c4 g5 h5 h4 g7 h6") end,
        function()
            local st = T.current.status or ""
            T:check("forced pass is recorded", last() == "pass" and Engine.side_to_move() == "w", last())
            T:check("pass is announced", st:find("black passes", 1, true) ~= nil, st)
            T:shot("othello-pass")
        end,
        function() T.current:onHint("undo") end,
        function()
            T:check("undo takes back the move and its pass", #T.current.moves == 7 and Engine.side_to_move() == "w",
                table.concat(T.current.moves, " "))
        end,
        -- The shortest game: nine moves, all black.
        function() T.current:newGame("both") end,
        function() playAll("d3 c3 b3 d2 e1 d6 d7 e3 f4") end,
        function()
            local v = T.current.view
            T:check("game over, black wins", T.current.game_over and v.result == "b", T.current.status)
            T:shot("othello-game-over")
        end,
        function() T.current:onHint("menu") end,
        function() T:shot("othello-menu") end,
        function() T:closeTop() end,
        -- Resume: close and reopen.
        function() T.current:onClose() end,
        function() T:open("othello") end,
        function()
            T:check("game resumes after closing", #T.current.moves == 9 and T.current.game_over and T.current.human == "both",
                #T.current.moves)
        end,
        -- Hard level, playing white: afterword opens.
        function()
            T.current.level = 3
            T.current:newGame("w")
        end,
        idle,
        function()
            T:check("afterword opens as black", #T.current.moves == 1 and T.current:humanToMove(),
                table.concat(T.current.moves, " "))
            T:shot("othello-hard-white")
        end,
    }
    -- A few moves against the hard level: always the first legal move.
    for _i = 1, 6 do
        table.insert(steps, function()
            local cur = T.current
            if cur.game_over or not cur:humanToMove() then return end
            local legal = Engine.legal_moves()
            if #legal > 0 then tapSquare(legal[1]) end
        end)
        table.insert(steps, idle)
    end
    table.insert(steps, function()
        T:check("hard game goes on", #T.current.moves >= 13 and not T.current.thinker:busy(), #T.current.moves)
        T:shot("othello-hard-midgame")
    end)
    return steps
end
