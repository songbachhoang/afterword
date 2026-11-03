-- Self-test: chess. Old saves carry over; a short game against the engine; search; undo.
local DataStorage = require("datastorage")

return function(T)
    local function tapSquare(name)
        T:tapCell(name:byte(1) - 97, tonumber(name:sub(2, 2)) - 1)
    end
    return {
        -- Saves from before the rename (settings/carta/) must carry over to settings/afterword/.
        function()
            local Store = require("afterword/store")
            Store.deleteAll()
            local old_dir = DataStorage:getSettingsDir() .. "/carta"
            require("libs/libkoreader-lfs").mkdir(old_dir)
            local old = require("luasettings"):open(old_dir .. "/renamecheck.lua")
            old:saveSetting("kept", "yes")
            old:flush()
            local got = Store.open("renamecheck"):readSetting("kept")
            T:check("saves from Carta move to settings/afterword", got == "yes", got)
            T:check("old settings/carta folder is gone",
                require("libs/libkoreader-lfs").attributes(old_dir, "mode") == nil)
            Store.deleteAll()
        end,
        -- A chess game saved by the first version (settings/carta.lua) must carry over.
        function()
            local old = require("luasettings"):open(DataStorage:getSettingsDir() .. "/carta.lua")
            old:saveSetting("moves", { "e2e4", "e7e5" })
            old:flush()
            local chess = require("afterword/games/chess/screen"):new{}
            local got = table.concat(chess.sans, " ")
            T:check("old chess save migrates", got == "e4 e5", got)
            chess:onClosing()
            chess.store:saveSetting("moves", {})
            chess.store:flush()
        end,
        function() T:open("chess") end,
        function() T:shot("chess-start") end,
        function() tapSquare("e2") end,
        function()
            T:check("pawn shows two moves", #T.current.results == 2, #T.current.results)
            T:shot("chess-pawn-selected")
        end,
        function() tapSquare("e4") end,
        -- A repaint in the middle of the engine's search must still show the real position.
        function()
            local busy = T.current.thinker:busy()
            T:check("engine is thinking", busy)
            T:check("drawing uses the position from before the search",
                busy and T.current.view and T.current.view.e4 == "P" and T.current.view.e2 == nil)
            require("ui/uimanager"):setDirty(T.current, "ui")
            T:shot("chess-repaint-while-thinking")
        end,
        { wait = function() return not T.current.thinker:busy() end, timeout = 30, label = "engine replied" },
        function()
            T:check("engine answered", #T.current.moves == 2, table.concat(T.current.sans, " "))
            T:shot("chess-reply")
        end,
        function() T.current:runSearch("b") end,
        function() T.current:onPageFwd(); T.current:onPageFwd() end,
        function() T:shot("chess-search-cursor") end,
        function() T.current:clearSelection(); T.current:onHint("undo") end,
        function() T:check("undo goes back to the start", #T.current.moves == 0, #T.current.moves) end,
    }
end
