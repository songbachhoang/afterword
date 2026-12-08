-- luacheck: no max line length
--[[--
What the "Today" sleep screen says, with no KOReader dependencies (tested in plain LuaJIT).

Today.build(input) -> page
  input = {
    day          today (days since 1970-01-01, the device's local date)
    hour         the local hour, 0-23; from EVENING on, the page looks at tomorrow
    clock_wrong  true when the device clock is unset
    reading      { {title, percent, daily (seconds a day, or nil), target (time, or nil)} } "now" books
    top3         Top 3 state for today (see afterword/day/top3.lua), or nil
    today, tomorrow   calendar rows { {time, title} } for each day
  }
  page = { label, date, sections = { {title, rows} }, empty, key }
    rows: { text, sub, box (nil | "open" | "done"), time }
    key: changes whenever anything on the page changes, so drawing can be skipped otherwise
--]]

local Tz = require("afterword/day/tz")

local floor = math.floor

local Today = {}

Today.EVENING = 18
Today.MAX_EVENTS = 6
Today.MAX_BOOKS = 2

Today.tr = function(s) return s end

local WEEKDAY = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local MONTH = { "January", "February", "March", "April", "May", "June", "July", "August", "September",
                "October", "November", "December" }
local MON = { "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec" }

function Today.longDate(day)
    local _y, m, d = Tz.ymd(day)
    return Today.tr(WEEKDAY[Tz.weekday(day) + 1]), d .. " " .. Today.tr(MONTH[m])
end

local function minutes(sec)
    local n = floor(sec / 60 + 0.5)
    if n < 1 then return "<1 min" end
    if n < 60 then return n .. " min" end
    local h, mm = floor(n / 60), n % 60
    return (mm == 0) and (h .. "h") or string.format("%dh %02dm", h, mm)
end

local function readingRows(books, evening)
    local list = {}
    for _i, b in ipairs(books or {}) do table.insert(list, b) end
    table.sort(list, function(a, b) return (a.daily or -1) > (b.daily or -1) end)
    local rows = {}
    for i = 1, math.min(#list, Today.MAX_BOOKS) do
        local b = list[i]
        local parts = {}
        if b.daily then
            table.insert(parts, minutes(b.daily) .. " " .. Today.tr(evening and "tonight" or "today"))
        end
        if (b.percent or 0) > 0 then table.insert(parts, floor(b.percent * 100) .. "% " .. Today.tr("read")) end
        if b.target then
            local t = os.date("*t", b.target)
            table.insert(parts, Today.tr("done by") .. " " .. t.day .. " " .. Today.tr(MON[t.month]))
        end
        table.insert(rows, { text = b.title or "", sub = (#parts > 0) and table.concat(parts, " · ") or nil })
    end
    return rows
end

local function top3Rows(state, evening)
    if not state or not state.items then return nil, {} end
    local rows, open, filled = {}, 0, 0
    for _i, it in ipairs(state.items) do
        if it.text and it.text ~= "" then
            filled = filled + 1
            if not it.done then open = open + 1 end
            if not (evening and it.done) then
                table.insert(rows, { text = it.text, box = it.done and "done" or "open" })
            end
        end
    end
    if filled == 0 then return nil, {} end
    if evening then
        if open == 0 then return Today.tr("top 3 · all done today"), {} end
        return Today.tr("still to do · carries to tomorrow"), rows
    end
    local done = filled - open
    return Today.tr("top 3") .. ((done > 0) and (" · " .. done .. "/" .. filled .. " " .. Today.tr("done")) or ""), rows
end

local function eventRows(list)
    local rows = {}
    for i = 1, math.min(#(list or {}), Today.MAX_EVENTS) do
        table.insert(rows, { time = list[i].time, text = list[i].title })
    end
    if #(list or {}) > Today.MAX_EVENTS then
        table.insert(rows, { text = "+ " .. (#list - Today.MAX_EVENTS) .. " " .. Today.tr("more") })
    end
    return rows
end

function Today.build(input)
    local page = { sections = {} }
    if input.clock_wrong then
        page.label, page.date = "afterword", ""
        page.empty = Today.tr("the Kobo's clock is wrong · turn Wi-Fi on to set it")
    else
        local evening = (input.hour or 0) >= Today.EVENING
        local day = evening and (input.day + 1) or input.day
        local weekday, date = Today.longDate(day)
        page.label = Today.tr(evening and "tomorrow" or "today") .. " · " .. weekday
        page.date = date
        local reading = readingRows(input.reading, evening)
        if #reading > 0 then
            table.insert(page.sections, { title = Today.tr(evening and "tonight's reading" or "today's reading"), rows = reading })
        end
        local t3_title, t3_rows = top3Rows(input.top3, evening)
        if t3_title then table.insert(page.sections, { title = t3_title, rows = t3_rows }) end
        local events = eventRows(evening and input.tomorrow or input.today)
        if #events > 0 then
            table.insert(page.sections, { title = Today.tr("on the calendar"), rows = events })
        end
        if #page.sections == 0 then
            page.empty = Today.tr("nothing planned · open Afterword → Top 3 today to plan the day")
        end
    end
    -- The key: everything that is drawn.
    local parts = { page.label, page.date, page.empty or "" }
    for _i, s in ipairs(page.sections) do
        table.insert(parts, "#" .. s.title)
        for _j, r in ipairs(s.rows) do
            table.insert(parts, table.concat({ r.time or "", r.text or "", r.sub or "", r.box or "" }, "|"))
        end
    end
    page.key = table.concat(parts, "\n")
    return page
end

return Today
