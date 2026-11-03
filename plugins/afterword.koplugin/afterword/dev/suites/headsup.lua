-- Self-test: heads up. Menu, a short English round with buttons and taps, a Vietnamese
-- round, a long phrase, landscape, stopping a round by holding.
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
        function() T:open("headsup") end,
        function()
            T:check("opens on the menu", S().phase == "menu", S().phase)
            T:shot("headsup-menu")
        end,
        -- Taps on the menu: language, round length, a deck off and on again.
        function()
            tapHit("lang", "en")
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
            T:check("an English word shows", e ~= nil and S().lang == "en", e and e.text)
            T:shot("headsup-word-en")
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
            T:shot("headsup-results-en")
        end,
        -- Vietnamese round.
        function() S():toMenu() end,
        function()
            tapHit("lang", "vi")
            T:check("Vietnamese decks only", S():shownDecks()[1].lang == "vi", S():shownDecks()[1].id)
            T:shot("headsup-menu-vi")
        end,
        function() S():startRound{ seconds = 4, ready = 2 } end,
        function() T:shot("headsup-ready") end,
        { wait = playing, timeout = 5, label = "word showing" },
        function()
            local e = S().round:current()
            local vi = false
            for _i, d in ipairs(require("afterword/party/headsup/decks")) do
                if d.id == e.deck then vi = d.lang == "vi" end
            end
            T:check("a Vietnamese word shows", vi, e.text)
            T:shot("headsup-word-vi")
        end,
        function()
            for _i = 1, 5 do S():onPageFwd() end
            S():onPageBack()
        end,
        { wait = done, timeout = 15, label = "round ended on time" },
        function()
            T:check("Vietnamese score 5", S().round:score() == 5, S().round:score())
            T:check("recent words remembered", #S().recent >= 10, #S().recent)
            T:shot("headsup-results-vi")
        end,
        -- The longest phrase, then landscape, then hold to stop.
        function() S():startRound{ seconds = 30, ready = 0.3 } end,
        { wait = playing, timeout = 5, label = "word showing" },
        function()
            local r = S().round
            r.order[r.pos] = { text = "Phố đi bộ Nguyễn Huệ", deck = "diadanh", title = "Địa danh" }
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
            S():onHold()
            T:check("hold stops the round", S().phase == "done" and S().round.reason == "stopped", S().round.reason)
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
            tapHit("lang", "both")
            T:shot("headsup-menu-both")
            local start
            for _i, h in ipairs(S().hits) do if h.kind == "start" then start = h.rect end end
            T:check("start button inside the panel with every deck shown",
                start and start.y + start.h <= S().main.y + S().main.h, start and (start.y + start.h))
        end,
    }
end
