-- Self-test: heads up. A language saved by an older version, the menu, a short round with
-- buttons and taps, a round from one deck, a long phrase, landscape, stopping a round by
-- its stop button.
return function(T)
    local function S() return T.current end
    local function tapHit(kind, value)
        for _i, h in ipairs(S().hits or {}) do
            if h.kind == kind and (value == nil or h.value == value) then
                T:tap(h.rect.x + math.floor(h.rect.w / 2), h.rect.y + math.floor(h.rect.h / 2))
                return true
            end
        end
        return false
    end
    local function playing() return S().phase == "play" end
    local function done() return S().phase == "done" end
    return {
        -- Older versions could save "vi"; it must open in English with no language row.
        function()
            local store = require("afterword/store").open("headsup")
            store:saveSetting("lang", "vi")
            store:flush()
            T:open("headsup")
        end,
        function()
            T:check("opens on the menu", S().phase == "menu", S().phase)
            T:check("a saved \"vi\" falls back to English", S().lang == "en", S().lang)
            local lang_row = false
            for _i, h in ipairs(S().hits or {}) do if h.kind == "lang" then lang_row = true end end
            T:check("no language row on the menu", not lang_row)
            T:check("decks to play", #S():pool() > 0, #S():pool())
            T:shot("headsup-menu")
        end,
        -- Taps on the menu: round length, a deck off and on again.
        function()
            tapHit("seconds", 90)
            T:check("round length by tap", S().seconds == 90, S().seconds)
            local before = #S():pool()
            tapHit("deck", "animals")
            T:check("deck off by tap", #S():pool() < before, #S():pool() .. " < " .. before)
            tapHit("deck", "animals")
            T:check("deck on again", #S():pool() == before, #S():pool())
            tapHit("seconds", 60)
        end,
        -- English round, 4 seconds.
        function() S():startRound{ seconds = 4, ready = 0.5 } end,
        { wait = playing, timeout = 5, label = "word showing" },
        function()
            local e = S().round:current()
            T:check("a word shows", e ~= nil, e and e.text)
            T:shot("headsup-word")
        end,
        function()
            local first = S().round:current().text
            S():onPageFwd()
            S():onPageBack()
            T:tap(math.floor(S().m.W / 2), S().m.H - 20)      -- bottom half: correct
            T:tap(math.floor(S().m.W / 2), 20)                -- top half: pass
            local r = S().round
            T:check("page fwd + bottom tap = 2 correct", #r.got == 2, #r.got)
            T:check("page back + top tap = 2 passed", #r.passed == 2, #r.passed)
            T:check("a new word after each answer", r:current().text ~= first and r.pos == 5, r.pos)
        end,
        { wait = done, timeout = 15, label = "round ended on time" },
        function()
            local r = S().round
            T:check("round over by time", r.reason == "time", r.reason)
            T:check("score 2", r:score() == 2, r:score())
            T:check("saved in history", #S().history == 1 and S().history[1].score == 2, #S().history)
            S():onPageFwd()   -- too soon after the round: ignored
            T:check("page right after the round doesn't restart", S().phase == "done", S().phase)
            T:shot("headsup-results")
        end,
        -- A round from the sports deck only.
        function() S():toMenu() end,
        function()
            for _i, d in ipairs(S():shownDecks()) do
                if S().chosen[d.id] ~= (d.id == "sports") then tapHit("deck", d.id) end
            end
            T:check("sports deck only", #S():pool() > 0 and S():roundLabel() == "Sports", S():roundLabel())
            T:shot("headsup-menu-one-deck")
        end,
        function() S():startRound{ seconds = 4, ready = 2 } end,
        function() T:shot("headsup-ready") end,
        { wait = playing, timeout = 5, label = "word showing" },
        function()
            local e = S().round:current()
            T:check("a sports word shows", e.deck == "sports", e.text)
            T:shot("headsup-word-sports")
        end,
        function()
            for _i = 1, 5 do S():onPageFwd() end
            S():onPageBack()
        end,
        { wait = done, timeout = 15, label = "round ended on time" },
        function()
            T:check("sports score 5", S().round:score() == 5, S().round:score())
            T:check("recent words remembered", #S().recent >= 10, #S().recent)
            T:shot("headsup-results-sports")
        end,
        -- The longest phrase, then landscape, then the stop button.
        function() S():startRound{ seconds = 30, ready = 0.3 } end,
        { wait = playing, timeout = 5, label = "word showing" },
        function()
            local r = S().round
            r.order[r.pos] = { text = "The Very Hungry Caterpillar", deck = "books", title = "Books & reading" }
            S():refreshStage()
        end,
        function() T:shot("headsup-long-phrase") end,
        function()
            S():onSetRotationMode(1)
            T:check("landscape layout", S().m.W > S().m.H, S().m.W .. "x" .. S().m.H)
        end,
        function() T:shot("headsup-landscape") end,
        function() S():onSetRotationMode(0) end,
        function()
            T:check("portrait again", S().m.W < S().m.H, S().m.W .. "x" .. S().m.H)
            T:shot("headsup-stop-button")
            local r = S().stop_rect
            T:check("stop button shown during a round", r ~= nil)
            T:tap(r.x + math.floor(r.w / 2), r.y + math.floor(r.h / 2))
            T:check("stop button ends the round", S().phase == "done" and S().round.reason == "stopped", S().round.reason)
            T:shot("headsup-stopped")
        end,
        function()
            S().done_at = 0
            S():onPageBack()
            T:check("page back from results = menu", S().phase == "menu", S().phase)
            T:check("stopped round with no answers not in history", #S().history == 2, #S().history)
            T:shot("headsup-menu-history")
        end,
        function()
            for _i, d in ipairs(S():shownDecks()) do
                if not S().chosen[d.id] then tapHit("deck", d.id) end
            end
            T:shot("headsup-menu-all")
            local start
            for _i, h in ipairs(S().hits) do if h.kind == "start" then start = h.rect end end
            T:check("start button inside the panel with every deck shown",
                start and start.y + start.h <= S().main.y + S().main.h, start and (start.y + start.h))
        end,
    }
end
