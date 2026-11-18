-- Self-test: the launcher, its search and cursor.
return function(T)
    local hub = T.hub
    return {
        function() T:shot("hub") end,
        function()
            hub.filter = "board"
            hub:rebuild()
            hub:refresh("status")
        end,
        function()
            local found = 0
            for _, row in ipairs(hub.app_rows) do if row.app.section == "puzzles" then found = found + 1 end end
            T:check("search 'board' finds the board-game section", found >= 5, found)
            T:shot("hub-search-board")
        end,
        function()
            hub.filter = ""
            hub:rebuild()
            hub:onPageIdle(1)
            hub:refresh("status")
        end,
        function() T:shot("hub-cursor") end,
    }
end
