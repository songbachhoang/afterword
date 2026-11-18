-- luacheck: no max line length
-- Self-test: Top 3 today. Empty start, three items written, one ticked by tapping its box,
-- then a new day: the finished item is cleared and the other two carry over.
local Top3 = require("afterword/day/top3")

return function(T)
    local function boxCenter(slot)
        for _i, h in ipairs(T.current.slot_hits or {}) do
            if h.slot == slot then return h.box.x + math.floor(h.box.w / 2), h.box.y + math.floor(h.box.h / 2) end
        end
    end
    local function textPoint(slot)
        for _i, h in ipairs(T.current.slot_hits or {}) do
            if h.slot == slot then return h.rect.x + h.rect.w - 20, h.rect.y + math.floor(h.rect.h / 2) end
        end
    end
    return {
        function() T:open("top3") end,
        function()
            T:check("starts empty", Top3.filledCount(T.current.state) == 0)
            T:check("prompt asks for today's three", T.current:promptText():find("good day", 1, true) ~= nil, T.current:promptText())
            T:shot("top3-empty")
            local s = T.current.state
            Top3.set(s, 1, "Call the plumber about the kitchen tap")
            Top3.set(s, 2, "Run 5 km before dinner")
            Top3.set(s, 3, "Finish chapter 4 of The Three-Body Problem, then write two lines about it for book club")
            T.current:save()
            T.current:updateActions()
            T.current:refresh("all")
        end,
        function()
            T:check("three written", Top3.filledCount(T.current.state) == 3)
            T:tap(boxCenter(2))
        end,
        function()
            T:check("tapping the box ticks it", T.current.state.items[2].done == true)
            T:check("prompt counts it", T.current:promptText() == "1 of 3 done", T.current:promptText())
            T:tap(textPoint(3))
        end,
        function()
            T:check("tapping the text selects the slot", T.current.slot == 3, T.current.slot)
            T:check("actions for a written item", #T.current.results == 3, #T.current.results)
            T:check("calendar events listed", #T.current.events > 0, #T.current.events)
            T:shot("top3-one-done")
            -- Pretend the list was made yesterday.
            T.current.state.day = T.current.state.day - 1
            T.current:save()
            T.current:load()
            T.current:refresh("all")
        end,
        function()
            local s = T.current.state
            T:check("new day: finished item cleared", s.items[2].text == "")
            T:check("new day: two carried over", s.items[1].carried and s.items[3].carried)
            T:check("new day: note says so", (T.current.note or ""):find("2 unfinished", 1, true) ~= nil, T.current.note)
            T:check("yesterday counted this week", Top3.weekDone(s, T.current.today) == 1)
            T:shot("top3-next-day")
        end,
    }
end
