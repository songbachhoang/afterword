-- Self-test: Texas Hold'em. A seeded hand played by tapping the action chips: you call
-- down to a showdown against the bots; then the next hand, and a save/resume round trip.
return function(T)
    local function bots_done() return not T.current.thinker:busy() end
    -- Taps the chip with this id, like a finger would.
    local function tapChip(id)
        local cur = T.current
        for _i, c in ipairs(cur.chips or {}) do
            if c.item.id == id then
                T:tap(c.rect.x + math.floor(c.rect.w / 2), c.rect.y + math.floor(c.rect.h / 2))
                return true
            end
        end
        T:note("no chip " .. id)
        return false
    end
    -- You call or check until the hand is over.
    local function callDown()
        local g = T.current.game
        if g.turn == 1 then tapChip("call") end
    end
    local wait = { wait = bots_done, timeout = 30, label = "bots acted" }
    local steps = {
        function() T:open("holdem") end,
        -- Seed 22: you hold two kings; called down, three players reach the showdown.
        function() T.current:newGame(22) end,
        wait,
        function()
            local g = T.current.game
            T:check("your turn before the flop", g.turn == 1 and g.street == "preflop", g.street .. " " .. tostring(g.turn))
            T:check("action chips offered", #T.current.results >= 3, #T.current.results)
            T:shot("holdem-preflop")
        end,
        function() tapChip("call") end,
        wait,
        function()
            local g = T.current.game
            T:check("flop dealt", #g.board == 3, #g.board)
            T:shot("holdem-flop")
        end,
    }
    for _k = 1, 6 do
        table.insert(steps, callDown)
        table.insert(steps, wait)
    end
    local more = {
        function()
            local g = T.current.game
            T:check("hand reached the showdown", g.street == "done" and g.result and not g.result.uncontested,
                g.street)
            T:check("result explained", #T.current:resultLines() > 0, table.concat(T.current:resultLines(), " / "))
            T:check("chips conserved", g:chips() == 4000, g:chips())
            T:shot("holdem-showdown")
        end,
        function() tapChip("next") end,
        wait,
        function()
            local g = T.current.game
            T:check("second hand dealt", g.hand_no == 2, g.hand_no)
            T:shot("holdem-hand2")
        end,
        -- Leave and come back: the same hand, the same stacks.
        function()
            T.saved = T.current:testSummary():match("^(.-) |")
            T.current:onClose()
            T:open("holdem")
        end,
        wait,
        function()
            local now = T.current:testSummary():match("^(.-) |")
            T:check("resumes the same hand", now == T.saved, now)
        end,
        function() T.current:onHint("menu") end,
        function() T:shot("holdem-menu") end,
        function() T:closeTop() end,
    }
    for _i, s in ipairs(more) do table.insert(steps, s) end
    return steps
end
