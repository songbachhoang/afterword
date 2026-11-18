-- luacheck: no max line length
-- Guess the link: decks, turns and scoring, and the Claude deck writer against a fake
-- transport (the real API is never called).
-- Usage: luajit tests/test_guess.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local Decks = require("afterword/party/guess/decks")
local Game = require("afterword/party/guess/game")
local Claude = require("afterword/party/guess/claude")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-52s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end

---------------------------------------------------------------------------
-- A minimal JSON, enough for these tests (KOReader's own is used on the device).
---------------------------------------------------------------------------
local json = {}
do
    local function enc(v, out)
        local t = type(v)
        if t == "string" then
            table.insert(out, '"' .. v:gsub('[%c"\\]', function(c)
                local named = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
                return named[c] or string.format("\\u%04x", c:byte())
            end) .. '"')
        elseif t == "number" or t == "boolean" then
            table.insert(out, tostring(v))
        elseif t == "table" then
            if #v > 0 or next(v) == nil then
                table.insert(out, "[")
                for i, x in ipairs(v) do
                    if i > 1 then table.insert(out, ",") end
                    enc(x, out)
                end
                table.insert(out, "]")
            else
                local keys = {}
                for k in pairs(v) do table.insert(keys, k) end
                table.sort(keys)
                table.insert(out, "{")
                for i, k in ipairs(keys) do
                    if i > 1 then table.insert(out, ",") end
                    enc(tostring(k), out)
                    table.insert(out, ":")
                    enc(v[k], out)
                end
                table.insert(out, "}")
            end
        else
            table.insert(out, "null")
        end
    end
    function json.encode(v)
        local out = {}
        enc(v, out)
        return table.concat(out)
    end

    function json.decode(s)
        local i = 1
        local function ws() i = s:find("[^ \t\r\n]", i) or #s + 1 end
        local value
        local function str()
            local out = {}
            i = i + 1
            while true do
                local c = s:sub(i, i)
                if c == "" then error("unterminated string") end
                if c == '"' then i = i + 1 break end
                if c == "\\" then
                    local e = s:sub(i + 1, i + 1)
                    local map = { n = "\n", t = "\t", r = "\r", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
                    if e == "u" then
                        table.insert(out, string.char(tonumber(s:sub(i + 2, i + 5), 16) % 128))
                        i = i + 6
                    else
                        table.insert(out, map[e] or error("bad escape"))
                        i = i + 2
                    end
                else
                    table.insert(out, c)
                    i = i + 1
                end
            end
            return table.concat(out)
        end
        function value()
            ws()
            local c = s:sub(i, i)
            if c == "{" then
                local t = {}
                i = i + 1
                ws()
                if s:sub(i, i) == "}" then i = i + 1 return t end
                while true do
                    ws()
                    if s:sub(i, i) ~= '"' then error("expected key at " .. i) end
                    local k = str()
                    ws()
                    if s:sub(i, i) ~= ":" then error("expected : at " .. i) end
                    i = i + 1
                    t[k] = value()
                    ws()
                    local d = s:sub(i, i)
                    i = i + 1
                    if d == "}" then return t end
                    if d ~= "," then error("expected , at " .. i) end
                end
            elseif c == "[" then
                local t = {}
                i = i + 1
                ws()
                if s:sub(i, i) == "]" then i = i + 1 return t end
                while true do
                    table.insert(t, value())
                    ws()
                    local d = s:sub(i, i)
                    i = i + 1
                    if d == "]" then return t end
                    if d ~= "," then error("expected , at " .. i) end
                end
            elseif c == '"' then
                return str()
            elseif s:sub(i, i + 3) == "true" then i = i + 4 return true
            elseif s:sub(i, i + 4) == "false" then i = i + 5 return false
            elseif s:sub(i, i + 3) == "null" then i = i + 4 return nil
            else
                local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", i)
                if not num or num == "" then error("unexpected '" .. c .. "' at " .. i) end
                i = i + #num
                return tonumber(num)
            end
        end
        local v = value()
        ws()
        if i <= #s then error("trailing text at " .. i) end
        return v
    end
end

---------------------------------------------------------------------------
-- Decks
---------------------------------------------------------------------------
local all_ok = true
for _i, deck in ipairs(Decks) do
    if #deck.cards < 10 then all_ok = false end
    for _j, c in ipairs(deck.cards) do
        if not Game.validCard(c) then all_ok = false print("bad card in " .. deck.id .. ": " .. tostring(c.answer)) end
    end
end
check("at least 4 decks", #Decks >= 4, true)
check("every deck has 10+ cards with 5 clues", all_ok, true)
local ids, every_en = {}, true
for _i, d in ipairs(Decks) do
    ids[d.id] = true
    if d.lang ~= "en" then every_en = false end
end
check("every built-in deck is English", every_en, true)
check("deck ids kept", ids.people and ids.world and ids.link and ids.animals, true)
local function deckById(id)
    for _i, d in ipairs(Decks) do if d.id == id then return d end end
end
local frida
for _i, c in ipairs(deckById("people").cards) do if c.answer == "Frida Kahlo" then frida = c end end
check("accents survive in a clue", frida ~= nil and table.concat(frida.clues, " "):find("Coyoacán", 1, true) ~= nil, true)

---------------------------------------------------------------------------
-- Game
---------------------------------------------------------------------------
check("points: clue 1 is 5", Game.pointsFor(1), 5)
check("points: clue 5 is 1", Game.pointsFor(5), 1)
check("team names from text, accents kept", table.concat(Game.parseTeams(" Zoë , José;; Tigers "), "|"), "Zoë|José|Tigers")
check("one team is too few", select(2, Game.new{ teams = { "A" }, cards = deckById("people").cards }), "too_few_teams")
check("five teams is too many", select(2, Game.new{ teams = { "A", "B", "C", "D", "E" }, cards = deckById("people").cards }), "too_many_teams")

local function fixed(i) return i end   -- no shuffle
local ten = {}
for i = 1, 10 do ten[i] = { answer = "A" .. i, clues = { "1", "2", "3", "4", "5" } } end
local g3 = Game.new{ teams = { "A", "B", "C" }, cards = ten, random = fixed }
check("3 teams: 10 cards cut to 9 (equal turns)", #g3.cards, 9)
local bad = { { answer = "x", clues = { "1", "2" } }, ten[1], ten[2] }
check("cards without 5 clues are skipped", #Game.new{ teams = { "A", "B" }, cards = bad, random = fixed }.cards, 2)

local g = Game.new{ teams = { "Dragons", "Tigers" }, cards = ten, random = fixed }
check("first card: team 1's turn", g:turnTeam().name, "Dragons")
check("starts on clue 1, worth 5", g.clue .. "/" .. g:points(), "1/5")
g:nextClue()
check("next clue: 2, worth 4", g.clue .. "/" .. g:points(), "2/4")
g:nextClue(); g:nextClue(); g:nextClue()
check("cannot go past clue 5", g:nextClue(), false)
check("award before reveal does nothing", g:award(1), nil)
g:reveal()
check("revealed", g.phase, "answer")
check("team 2 steals on clue 5: 1 point", g:award(2), 1)
check("score after steal", g.teams[2].score, 1)
g:undoAward()
check("undo takes the point back", g.teams[2].score .. "/" .. g.phase, "0/answer")
g:award(2)
g:nextCard()
check("next card: Kobo passes to team 2", g:turnTeam().name, "Tigers")
check("next card starts on clue 1", g.clue, 1)
g:nextClue()
g:reveal()
check("team 2 on clue 2 scores 4", g:award(2), 4)
g:nextCard()
g:reveal()
check("nobody gets it: 0 points", g:award(nil), 0)
for _i = 4, 10 do g:nextCard() g:reveal() g:award(1) end
g:nextCard()
check("after the last card the game is over", g:isOver(), true)
check("winner", g:winners()[1].name, "Dragons")
check("standings: highest first", g:standings()[1].score .. "," .. g:standings()[2].score, "35,5")

local saved = {}
for k, v in pairs(g) do saved[k] = v end
check("a saved game restores", Game.restore(saved) ~= nil and Game.restore(saved):isOver(), true)
check("garbage does not restore", Game.restore({ teams = {} }), nil)

local tie = Game.new{ teams = { "A", "B" }, cards = ten, random = fixed }
check("tie: both teams win", #tie:winners(), 2)

---------------------------------------------------------------------------
-- Claude: request shape
---------------------------------------------------------------------------
local req = Claude.request("sk-ant-test", "90s pop", json)
local body = json.decode(req.body)
check("POST", req.method, "POST")
check("URL", req.url, "https://api.anthropic.com/v1/messages")
check("x-api-key header", req.headers["x-api-key"], "sk-ant-test")
check("anthropic-version header", req.headers["anthropic-version"], "2023-06-01")
check("content-type header", req.headers["content-type"], "application/json")
check("model", body.model, "claude-haiku-5-5")
check("max_tokens", body.max_tokens, 3000)
check("streams", body.stream, true)
check("one user message", #body.messages .. body.messages[1].role, "1user")
check("prompt has the topic", body.messages[1].content:find("90s pop", 1, true) ~= nil, true)
check("prompt asks for English", body.messages[1].content:find("every answer and clue in English.", 1, true) ~= nil, true)
check("an old language argument is ignored", Claude.prompt("90s pop", "vi"), Claude.prompt("90s pop"))
check("prompt asks for only a JSON array", body.messages[1].content:find("ONLY a JSON array", 1, true) ~= nil, true)
check("topic: control characters and length cleaned", #Claude.cleanTopic(("a\n"):rep(300)), 200)

---------------------------------------------------------------------------
-- Claude: replies
---------------------------------------------------------------------------
local function cardsJSON(n, extra)
    local cards = {}
    for i = 1, n do
        cards[i] = { answer = "Answer " .. i, clues = { "hard " .. i, "b", "c", "d", "easy " .. i } }
    end
    for _i, c in ipairs(extra or {}) do table.insert(cards, c) end
    return json.encode(cards)
end

-- A streamed reply, the way the API sends it: the text arrives in small pieces.
local function sse(text, stop)
    local out = { "event: message_start", 'data: {"type":"message_start","message":{"id":"msg_1","content":[]}}', "" }
    table.insert(out, 'event: content_block_start')
    table.insert(out, 'data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}')
    table.insert(out, "")
    table.insert(out, 'event: ping')
    table.insert(out, 'data: {"type": "ping"}')
    table.insert(out, "")
    for i = 1, #text, 37 do
        table.insert(out, "event: content_block_delta")
        table.insert(out, "data: " .. json.encode({ type = "content_block_delta", index = 0,
            delta = { type = "text_delta", text = text:sub(i, i + 36) } }))
        table.insert(out, "")
    end
    table.insert(out, 'data: {"type":"content_block_stop","index":0}')
    table.insert(out, "data: " .. json.encode({ type = "message_delta", delta = { stop_reason = stop or "end_turn" } }))
    table.insert(out, 'data: {"type":"message_stop"}')
    return table.concat(out, "\n") .. "\n"
end

local function client(status, reply)
    local seen = {}
    local c = Claude.new{
        key = "sk-ant-test",
        json = json,
        transport = function(r)
            seen.req = r
            return status, reply
        end,
    }
    return c, seen
end

local c, seen = client(200, sse(cardsJSON(10)))
local cards, dropped = c:generate("dogs")
check("good reply: 10 cards", cards and #cards, 10)
check("good reply: none dropped", dropped, 0)
check("clues keep their order", cards and (cards[3].clues[1] .. "|" .. cards[3].clues[5]), "hard 3|easy 3")
check("the request went to the transport", seen.req and seen.req.url, Claude.URL)

c = client(200, sse("Here you go!\n```json\n" .. cardsJSON(10) .. "\n```\nHave fun."))
cards = c:generate("dogs")
check("```json fences and chatter: 10 cards", cards and #cards, 10)

local four = { answer = "Short", clues = { "a", "b", "c", "d" } }
local blank = { answer = "", clues = { "a", "b", "c", "d", "e" } }
c = client(200, sse(cardsJSON(9, { four, blank })))
cards, dropped = c:generate("dogs")
check("bad cards dropped: 9 kept", cards and #cards, 9)
check("bad cards dropped: 2 counted", dropped, 2)

local full = cardsJSON(10)
c = client(200, sse(full:sub(1, math.floor(#full * 0.75)), "max_tokens"))
cards = c:generate("dogs")
check("cut off at max_tokens: complete cards kept", cards and #cards, 7)

c = client(200, sse("Some [1] note first: " .. cardsJSON(3)))
cards = c:generate("dogs")
check("a stray [ before the array is skipped", cards and #cards, 3)

c = client(200, json.encode({ type = "message", content = { { type = "text", text = cardsJSON(10) } }, stop_reason = "end_turn" }))
cards = c:generate("dogs")
check("a plain (not streamed) reply works too", cards and #cards, 10)

local function fails(status, reply, key)
    local cl = client(status, reply)
    if key ~= nil then cl.key = key end
    local got, code, detail = cl:generate("dogs")
    return (got == nil) and code or "no error", detail
end
local err401 = json.encode({ type = "error", error = { type = "authentication_error", message = "invalid x-api-key" } })
check("401: bad key", fails(401, err401), "bad_key")
check("401: API message kept", select(2, fails(401, err401)), "invalid x-api-key")
check("429: busy", fails(429, json.encode({ type = "error", error = { type = "rate_limit_error", message = "slow down" } })), "busy")
check("529: busy", fails(529, json.encode({ type = "error", error = { type = "overloaded_error", message = "Overloaded" } })), "busy")
check("400: rejected with the API's message", select(2, fails(400, json.encode({ type = "error",
    error = { type = "invalid_request_error", message = "Your credit balance is too low" } }))), "Your credit balance is too low")
check("network failure", fails(nil, "connection refused"), "network")
check("no key: no request", fails(200, "", "  "), "no_key")
check("overloaded mid-stream: busy", fails(200, 'data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}\n'), "busy")
check("refusal", fails(200, sse("", "refusal")), "refused")
check("prose with no cards", fails(200, sse("Sorry, I can't think of any.")), "no_cards")

print(failed == 0 and "guess: ok" or ("guess: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
