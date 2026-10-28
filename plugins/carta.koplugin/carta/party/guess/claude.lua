--[[--
Writes a new Guess the link deck with Claude (the Anthropic Messages API).

Everything that touches the network is passed in, so tests run against a fake:
  transport(req) -> status, body     req = { method, url, headers, body }
  json = { encode, decode }          decode may throw on bad input

The request streams (server-sent events): KOReader's transport gives up when no byte
arrives for 15 seconds, and a whole deck can take longer than that to write. A plain JSON
reply is understood too.
--]]

local Claude = {}
Claude.__index = Claude

Claude.URL = "https://api.anthropic.com/v1/messages"
Claude.VERSION = "2023-06-01"
Claude.MODEL = "claude-haiku-5-5"
Claude.MAX_TOKENS = 3000
Claude.CARDS = 10
Claude.CLUES = 5

local LANGS = {
    en = "English",
    vi = "Vietnamese (tiếng Việt, with correct diacritics)",
}

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Cuts a UTF-8 string to at most n bytes without splitting a character.
local function cut(s, n)
    if #s <= n then return s end
    s = s:sub(1, n)
    -- Drop a trailing partial character.
    local i = #s
    while i > 0 and s:byte(i) >= 0x80 and s:byte(i) < 0xC0 do i = i - 1 end
    if i > 0 and s:byte(i) >= 0xC0 then
        local need = s:byte(i) >= 0xF0 and 4 or s:byte(i) >= 0xE0 and 3 or 2
        if #s - i + 1 < need then s = s:sub(1, i - 1) end
    end
    return s
end

function Claude.cleanTopic(topic)
    return cut(trim((tostring(topic or "")):gsub("[%c]", " ")), 200)
end

function Claude.prompt(topic, lang)
    return table.concat({
        'Write a deck of ' .. Claude.CARDS .. ' cards for "Guess the link", a party game where teams guess aloud.',
        "Topic: " .. Claude.cleanTopic(topic),
        "Language: write every answer and clue in " .. (LANGS[lang] or LANGS.en) .. ".",
        "",
        "Each card has a hidden answer (a person, thing, place, number, or the link that several things share) "
            .. "and exactly " .. Claude.CLUES .. " clues that lead to it.",
        "- Order the clues from hardest to easiest: clue 1 should stump most players, clue 5 should make it almost obvious.",
        "- Never put the answer, or a word from it, inside a clue.",
        "- Keep each clue under 15 words, and each answer to 1-5 words.",
        "- Use only facts you are sure are true. Make the " .. Claude.CARDS .. " answers different from each other.",
        "",
        "Reply with ONLY a JSON array and no other text:",
        '[{"answer": "...", "clues": ["hardest", "...", "...", "...", "easiest"]}]',
    }, "\n")
end

-- The HTTP request for a deck about `topic` in `lang` ("en" or "vi").
function Claude.request(key, topic, lang, json)
    local body = json.encode({
        model = Claude.MODEL,
        max_tokens = Claude.MAX_TOKENS,
        stream = true,
        thinking = { type = "disabled" },
        messages = { { role = "user", content = Claude.prompt(topic, lang) } },
    })
    return {
        method = "POST",
        url = Claude.URL,
        headers = {
            ["x-api-key"] = key,
            ["anthropic-version"] = Claude.VERSION,
            ["content-type"] = "application/json",
        },
        body = body,
    }
end

local function decode(json, s)
    local ok, v = pcall(json.decode, s)
    if ok then return v end
end

---------------------------------------------------------------------------
-- Reading the reply
---------------------------------------------------------------------------
-- The model's text from a streamed reply (or a plain JSON message), its stop reason, and an
-- error table if the stream carried one.
function Claude.replyText(body, json)
    body = body or ""
    if body:match("^%s*{") then
        local msg = decode(json, body)
        if type(msg) ~= "table" then return nil end
        if msg.type == "error" then return nil, nil, msg.error or {} end
        local parts = {}
        for _i, block in ipairs(msg.content or {}) do
            if block.type == "text" and type(block.text) == "string" then table.insert(parts, block.text) end
        end
        return table.concat(parts), msg.stop_reason
    end
    local parts, stop, err = {}, nil, nil
    for line in body:gmatch("[^\r\n]+") do
        local data = line:match("^data:%s?(.*)$")
        local ev = data and decode(json, data)
        if type(ev) == "table" then
            if ev.type == "content_block_delta" and type(ev.delta) == "table" and ev.delta.type == "text_delta" then
                table.insert(parts, ev.delta.text or "")
            elseif ev.type == "message_delta" and type(ev.delta) == "table" and ev.delta.stop_reason then
                stop = ev.delta.stop_reason
            elseif ev.type == "error" then
                err = ev.error or {}
            end
        end
    end
    return table.concat(parts), stop, err
end

-- Index of the bracket that closes the one at `start`, skipping brackets inside strings;
-- nil when the text ends first (a reply cut off at max_tokens).
local function closing(text, start)
    local open, close = text:sub(start, start), (text:sub(start, start) == "[") and "]" or "}"
    local depth, in_str, esc = 0, false, false
    for i = start, #text do
        local ch = text:sub(i, i)
        if in_str then
            if esc then esc = false
            elseif ch == "\\" then esc = true
            elseif ch == '"' then in_str = false end
        elseif ch == '"' then
            in_str = true
        elseif ch == open then
            depth = depth + 1
        elseif ch == close then
            depth = depth - 1
            if depth == 0 then return i end
        end
    end
end

-- Every complete {...} object at the top level of the array starting at `start`.
local function objectsIn(text, start)
    local out = {}
    local i = start + 1
    while true do
        local s = text:find("{", i, true)
        if not s then break end
        local e = closing(text, s)
        if not e then break end
        table.insert(out, text:sub(s, e))
        i = e + 1
    end
    return out
end

local function cleanCard(c)
    if type(c) ~= "table" or type(c.answer) ~= "string" or type(c.clues) ~= "table" then return nil end
    local answer = cut(trim(c.answer), 120)
    if answer == "" or #c.clues ~= Claude.CLUES then return nil end
    local clues = {}
    for i = 1, Claude.CLUES do
        if type(c.clues[i]) ~= "string" then return nil end
        clues[i] = cut(trim(c.clues[i]), 300)
        if clues[i] == "" then return nil end
    end
    return { answer = answer, clues = clues }
end

-- Cards from the model's text: code fences and chatter around the array are ignored, and a
-- reply cut off mid-array keeps its complete cards. Returns cards and how many were dropped.
local function cardsFrom(text, start, json)
    local raw
    local stop = closing(text, start)
    if stop then raw = decode(json, text:sub(start, stop)) end
    if type(raw) ~= "table" then
        raw = {}
        for _i, obj in ipairs(objectsIn(text, start)) do
            table.insert(raw, decode(json, obj) or false)
        end
    end
    local cards, dropped = {}, 0
    for _i, c in ipairs(raw) do
        local good = cleanCard(c)
        if good and #cards < Claude.CARDS then
            table.insert(cards, good)
        elseif not good then
            dropped = dropped + 1
        end
    end
    return cards, dropped
end

function Claude.parseCards(text, json)
    text = tostring(text or ""):gsub("```[%w]*", "")
    -- The first "[" that opens an array of cards ("[1]" in chatter before it doesn't count).
    local start = text:find("[", 1, true)
    while start do
        local cards, dropped = cardsFrom(text, start, json)
        if #cards > 0 then return cards, dropped end
        start = text:find("[", start + 1, true)
    end
    return {}, 0
end

---------------------------------------------------------------------------
-- The client
---------------------------------------------------------------------------
function Claude.new(o)
    return setmetatable(o, Claude)
end

local function apiMessage(json, body)
    local t = type(body) == "string" and body:match("^%s*{") and decode(json, body)
    if type(t) == "table" and type(t.error) == "table" then return t.error.message, t.error.type end
end

-- Returns cards, dropped on success; or nil, code, detail. Codes: "no_key", "bad_key",
-- "busy", "network", "refused", "no_cards", "rejected" (detail has the API's message).
function Claude:generate(topic, lang)
    local key = trim(self.key)
    if key == "" then return nil, "no_key" end
    local status, body = self.transport(Claude.request(key, topic, lang, self.json))
    if type(status) ~= "number" then return nil, "network", body end
    if status ~= 200 then
        local message, etype = apiMessage(self.json, body)
        if status == 401 or status == 403 then return nil, "bad_key", message end
        if status == 429 or status == 529 or status >= 500 or etype == "overloaded_error" then
            return nil, "busy", message
        end
        return nil, "rejected", message or ("HTTP " .. status)
    end
    local text, stop, err = Claude.replyText(body, self.json)
    if err then
        if err.type == "overloaded_error" or err.type == "rate_limit_error" or err.type == "api_error" then
            return nil, "busy", err.message
        end
        return nil, "rejected", err.message
    end
    if stop == "refusal" then return nil, "refused" end
    local cards, dropped = Claude.parseCards(text, self.json)
    if #cards == 0 then return nil, "no_cards", stop end
    return cards, dropped
end

return Claude
