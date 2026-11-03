-- luacheck: no max line length
-- Self-test: Guess the link. Two teams play a card (clues, answer, a steal, the scoreboard),
-- the rest of the deck to the winner, a game resumes after closing, and a new deck is
-- written through a fake Claude (no network; the real API is never called).
local json = require("json")

-- A streamed Messages API reply carrying `text`, the way api.anthropic.com sends it.
local function sse(text)
    local out = {
        "event: message_start",
        'data: {"type":"message_start","message":{"id":"msg_test","type":"message","role":"assistant","content":[]}}',
        "",
        "event: content_block_start",
        'data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}',
        "",
    }
    for i = 1, #text, 50 do
        -- Split on byte boundaries like the real stream never does; the client joins them anyway.
        table.insert(out, "event: content_block_delta")
        table.insert(out, "data: " .. json.encode({ type = "content_block_delta", index = 0,
            delta = { type = "text_delta", text = text:sub(i, i + 49) } }))
        table.insert(out, "")
    end
    table.insert(out, 'data: {"type":"content_block_stop","index":0}')
    table.insert(out, 'data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":900}}')
    table.insert(out, 'data: {"type":"message_stop"}')
    return table.concat(out, "\n") .. "\n"
end

-- What the fake Claude writes (test data; only the shape matters).
local VPOP = {
    { "Mỹ Tâm", "Tôi sinh ra ở Đà Nẵng năm 1981.", "Người hâm mộ gọi tôi là Họa Mi Tóc Nâu.", "Tôi đóng phim 'Chị trợ lý của anh'.", "'Ước gì' là bài hát nổi tiếng của tôi.", "Nữ ca sĩ tóc nâu, tên gồm hai chữ: Mỹ và ___." },
    { "Đàm Vĩnh Hưng", "Tên thật của tôi là Huỳnh Minh Hưng.", "Tôi hát 'Xin lỗi tình yêu'.", "Tôi nổi tiếng với những bộ trang phục lộng lẫy.", "Khán giả gọi tôi là Mr. ___.", "Tôi là ông hoàng nhạc Việt, Mr. Đàm." },
    { "Lam Trường", "Tôi là nam ca sĩ nổi tiếng từ thập niên 90.", "Bài 'Tình thôi xót xa' là của tôi.", "Tên tôi có một màu xanh.", "Họ của tôi là Lam.", "Lam ___: tên tôi nghĩa là dài lâu." },
}

return function(T)
    local requests = {}
    local function fakeClaude(status, body)
        return function(req)
            table.insert(requests, req)
            return status, body
        end
    end
    local function teamChip(name)
        for i, item in ipairs(T.current.results) do
            if item.team and T.current.game.teams[item.team].name == name then return i end
        end
    end
    return {
        function() T:open("guess") end,
        function()
            T:check("opens on setup", T.current:phase() == "setup", T.current:phase())
            T:check("two default teams", #T.current.team_names == 2)
            T:check("four decks offered", #T.current.results >= 4, #T.current.results)
            T.current:setTeams("Rồng, Phượng")
            T.current:selectDeck("people")
        end,
        function() T:shot("guess-setup") end,
        function()
            T:check("game starts", T.current:startGame())
            T:check("Rồng holds the Kobo first", T.current.game:turnTeam().name == "Rồng")
        end,
        function() T.current:onPageFwd() end,
        function() T.current:onPageFwd() end,
        function()
            T:check("page forward shows clue 3", T.current.game.clue == 3, T.current.game.clue)
            T:check("clue 3 is worth 3", T.current.game:points() == 3)
            T:shot("guess-clue")
        end,
        function() T.current:onPageBack() end,
        function()
            T:check("page back reveals the answer", T.current:phase() == "answer", T.current:phase())
            T:check("team chips and nobody", #T.current.results == 3, #T.current.results)
            T:shot("guess-answer")
        end,
        function() T.current:onChoose(teamChip("Phượng")) end,
        function()
            local g = T.current.game
            T:check("Phượng steals for 3", g.teams[2].score == 3, g.teams[2].score)
            T:check("scoreboard between cards", T.current:phase() == "scores")
            T:shot("guess-scores")
        end,
        function() T.current:onPageFwd() end,
        function()
            T:check("Kobo passes to Phượng", T.current.game:turnTeam().name == "Phượng")
            T:check("back to clue 1", T.current.game.clue == 1 and T.current:phase() == "clue")
            T.current:onPageFwd()
        end,
        -- Close mid-card and reopen: the game resumes on the same card and clue.
        function()
            T.current:onClose()
            T.current = T.hub
        end,
        function() T:open("guess") end,
        function()
            local g = T.current.game
            T:check("game resumes after closing", g and g.card == 2 and g.clue == 2 and g.teams[2].score == 3,
                g and (g.card .. "/" .. g.clue))
        end,
        -- Play out the rest: Rồng gets every card on the first clue.
        function()
            local s = T.current
            s:reveal()
            s:award(nil)
            while s.game.phase ~= "over" do
                s:nextCard()
                if s.game.phase == "clue" then
                    s:reveal()
                    s:award(1)
                end
            end
            T:check("deck ends", s:phase() == "over")
            T:check("Rồng wins", s.game:winners()[1].name == "Rồng", s:testSummary())
        end,
        function() T:shot("guess-winner") end,
        -- A new deck from Claude, through a fake transport.
        function()
            T.current:onHint("again")
            T:check("play again goes to setup", T.current:phase() == "setup")
            T.current:saveKey(" sk-ant-test-key ")
            local cards = {}
            for i, c in ipairs(VPOP) do cards[i] = { answer = c[1], clues = { c[2], c[3], c[4], c[5], c[6] } } end
            table.insert(cards, { answer = "bad card", clues = { "only one clue" } })
            local reply = "```json\n" .. json.encode(cards) .. "\n```"
            T.current.transport = fakeClaude(200, sse(reply))
            local deck = T.current:generateDeck("90s Vietnamese pop", "vi")
            local req = requests[#requests]
            T:check("request to the Messages API", req and req.url == "https://api.anthropic.com/v1/messages" and req.method == "POST")
            T:check("key and version headers", req and req.headers["x-api-key"] == "sk-ant-test-key"
                and req.headers["anthropic-version"] == "2023-06-01" and req.headers["content-type"] == "application/json")
            local body = req and json.decode(req.body)
            T:check("model and topic in the body", body and body.model == "claude-haiku-5-5"
                and body.messages[1].content:find("90s Vietnamese pop", 1, true) ~= nil)
            T:check("deck made, bad card dropped", deck and #deck.cards == 3, deck and #deck.cards)
            T:check("Vietnamese text intact", deck and deck.cards[1].answer == "Mỹ Tâm", deck and deck.cards[1].answer)
            T:check("new deck selected", T.current:deck() == deck)
            local saved = require("afterword/store").open("guess"):readSetting("decks")
            T:check("deck saved for offline play", saved and #saved == 1 and saved[1].title == "90s Vietnamese pop")
        end,
        function() T:shot("guess-new-deck") end,
        function()
            T.current:setTeams("Rồng, Phượng, Hổ")
            T:check("3 teams, 3 cards: one each", T.current:startGame() and #T.current.game.cards == 3)
            T.current:nextClue()
        end,
        function() T:shot("guess-claude-clue") end,
        function()
            T.current:newGame()
            T.current.transport = fakeClaude(401, json.encode({ type = "error",
                error = { type = "authentication_error", message = "invalid x-api-key" } }))
            local deck, code = T.current:generateDeck("dogs", "en")
            T:check("401 shows the bad-key message", deck == nil and code == "bad_key", code)
        end,
        function() T:shot("guess-bad-key") end,
        function()
            T:closeNotices()
            T.current.transport = fakeClaude(529, json.encode({ type = "error", error = { type = "overloaded_error", message = "Overloaded" } }))
            local _, busy = T.current:generateDeck("dogs", "en")
            T:closeNotices()
            T.current.transport = fakeClaude(nil, "timeout")
            local _, net = T.current:generateDeck("dogs", "en")
            T:closeNotices()
            T:check("529 is busy, no reply is network", busy == "busy" and net == "network", tostring(busy) .. "/" .. tostring(net))
            T:check("failed decks are not saved", #T.current.custom == 1, #T.current.custom)
        end,
        function() T.current:askKey() end,
        function() T:shot("guess-key-prompt") end,
        function() T:closeTop() end,
    }
end
