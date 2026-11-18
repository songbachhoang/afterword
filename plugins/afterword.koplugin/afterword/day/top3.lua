--[[--
Top 3 today: the three things that would make today a good day. No KOReader dependencies
(tested in plain LuaJIT).

state = {
  day      the day (days since 1970-01-01) the list belongs to
  items    three slots { text, done, carried } ; an empty slot has text ""
  history  { [day] = how many were done } for the last few weeks
}
On a new day, finished items are counted and cleared; unfinished ones stay, marked
`carried` ("from yesterday"), in the same slots.
--]]

local Tz = require("afterword/day/tz")

local Top3 = {}

Top3.SLOTS = 3
Top3.KEEP_DAYS = 28

-- Today on the device's clock (Kobos keep local time).
function Top3.localDay(t)
    local d = os.date("*t", t or os.time())
    return Tz.dayOf(d.year, d.month, d.day)
end

local function empty() return { text = "" } end

function Top3.new(today)
    local s = { day = today, items = {}, history = {} }
    for i = 1, Top3.SLOTS do s.items[i] = empty() end
    return s
end

-- Makes a saved state safe to use: right number of slots, known fields.
function Top3.normalize(s, today)
    if type(s) ~= "table" or type(s.items) ~= "table" then return Top3.new(today) end
    s.history = s.history or {}
    for i = 1, Top3.SLOTS do
        local it = s.items[i]
        if type(it) ~= "table" or type(it.text) ~= "string" then s.items[i] = empty() end
    end
    s.day = s.day or today
    return s
end

function Top3.doneCount(s)
    local n = 0
    for i = 1, Top3.SLOTS do if s.items[i].done then n = n + 1 end end
    return n
end

function Top3.filledCount(s)
    local n = 0
    for i = 1, Top3.SLOTS do if s.items[i].text ~= "" then n = n + 1 end end
    return n
end

-- Moves the list to `today`. Returns how many unfinished items carried over.
function Top3.roll(s, today)
    if s.day == today then return 0 end
    if today < s.day then        -- the clock went backwards (a flat battery): start over
        s.day = today
        return 0
    end
    if Top3.filledCount(s) > 0 then s.history[s.day] = Top3.doneCount(s) end
    local carried = 0
    for i = 1, Top3.SLOTS do
        local it = s.items[i]
        if it.done or it.text == "" then
            s.items[i] = empty()
        else
            it.carried = true
            carried = carried + 1
        end
    end
    for d in pairs(s.history) do
        if d <= today - Top3.KEEP_DAYS then s.history[d] = nil end
    end
    s.day = today
    return carried
end

function Top3.set(s, slot, text)
    text = (text or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if text == "" then
        s.items[slot] = empty()
    elseif s.items[slot].text ~= text then
        s.items[slot] = { text = text }
    end
end

function Top3.toggle(s, slot)
    local it = s.items[slot]
    if it.text == "" then return false end
    it.done = not it.done or nil
    return true
end

-- Done in the last 7 days, today included.
function Top3.weekDone(s, today)
    local n = Top3.doneCount(s)
    for d = today - 6, today - 1 do n = n + (s.history[d] or 0) end
    return n
end

-- Days in a row, up to today, with all three done (today counts once it is complete).
function Top3.streak(s, today)
    local n = (Top3.doneCount(s) == Top3.SLOTS) and 1 or 0
    local d = today - 1
    while (s.history[d] or 0) >= Top3.SLOTS do
        n = n + 1
        d = d - 1
    end
    return n
end

return Top3
