-- luacheck: no max line length
--[[--
The family calendar's rules, with no KOReader dependencies (tested in plain LuaJIT): the
config file, which days a view covers, grouping events by day, and how times read.

Days are days since 1970-01-01 (see afterword/day/tz.lua); occurrences come from Ical.expand.
--]]

local Tz = require("afterword/day/tz")

local floor = math.floor

local Agenda = {}

-- Translation hook: the screen sets this to KOReader's gettext.
Agenda.tr = function(s) return s end

---------------------------------------------------------------------------
-- Config file: afterword-calendars.txt at the top of the Kobo's drive
---------------------------------------------------------------------------
Agenda.CONFIG_NAME = "afterword-calendars.txt"

Agenda.CONFIG_TEMPLATE = [[
# Afterword · family calendar
#
# One calendar per line:   Name = secret address in iCal format
#
# Google Calendar, on a computer: Settings → pick the calendar under "Settings for my
# calendars" → Integrate calendar → "Secret address in iCal format". Copy it here.
# Apple iCloud: share the calendar as a public calendar and copy its webcal:// link.
# Outlook: Settings → Calendar → Shared calendars → Publish a calendar → ICS link.
#
# Anyone with the address can read the calendar, so keep this file private.
#
# Family = https://calendar.google.com/calendar/ical/.../basic.ics
# School = webcal://example.com/school-holidays.ics
#
# Your time zone, if the calendar shows times an hour or more off:
# zone = America/Toronto
]]

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Reads the config text. Returns { calendars = { {name, url} }, zone = name or nil,
-- problems = { "line 4: ..." } }. Problems name the fix, not just the symptom.
function Agenda.parseConfig(text)
    local out = { calendars = {}, problems = {} }
    local seen = {}
    local n = 0
    for line in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do
        n = n + 1
        line = trim(line:gsub("\r$", ""))
        if line ~= "" and line:sub(1, 1) ~= "#" then
            local name, value = line:match("^([^=]-)%s*=%s*(.-)$")
            name = name and trim(name)
            if not name or name == "" or value == "" then
                table.insert(out.problems, string.format("line %d: write it as  Name = address", n))
            elseif name:lower() == "zone" then
                if Tz.known(value) then
                    out.zone = value
                else
                    table.insert(out.problems, string.format("line %d: unknown zone %s (try a name like America/Toronto, or +07:00)", n, value))
                end
            else
                local url = value:gsub("^webcals?://", "https://")
                if not url:match("^https?://") then
                    table.insert(out.problems, string.format("line %d: %s needs a web address starting with https://", n, name))
                elseif url:match("^https?://calendar%.google%.com/calendar/embed") or url:match("[?&]cid=") then
                    table.insert(out.problems, string.format("line %d: %s is a web page link · use the \"Secret address in iCal format\"", n, name))
                elseif seen[name] then
                    table.insert(out.problems, string.format("line %d: %s is listed twice", n, name))
                else
                    seen[name] = true
                    table.insert(out.calendars, { name = name, url = url })
                end
            end
        end
    end
    return out
end

-- What a downloaded body is: nil when it is an iCal file, else a problem to show.
function Agenda.checkBody(code, body)
    if code ~= 200 then
        if code == 404 or code == 410 then return "address not found · was the secret address reset?" end
        if code == 401 or code == 403 then return "not allowed · use the secret (private) address" end
        return "server answered " .. tostring(code)
    end
    if not body or not body:find("BEGIN:VCALENDAR", 1, true) then
        if body and body:find("<html", 1, true) then return "that address is a web page, not an iCal feed" end
        return "not an iCal feed"
    end
    return nil
end

---------------------------------------------------------------------------
-- Time
---------------------------------------------------------------------------
-- Seconds the C library adds to UTC to get local time, at instant t.
function Agenda.systemOffset(t)
    local l, u = os.date("*t", t), os.date("!*t", t)
    u.isdst = l.isdst
    return os.difftime(os.time(l), os.time(u))
end

-- The current instant. Kobos keep their clock in local time with no time zone set, so
-- when the system reports no offset, the clock is read as wall-clock time in `home`.
function Agenda.nowUtc(home, t, offset)
    t = t or os.time()
    offset = offset or Agenda.systemOffset(t)
    if offset ~= 0 or not home then return t end
    return Tz.toUtc(home, t)
end

-- True when the device clock is clearly unset (a Kobo whose battery ran flat restarts in 2012).
function Agenda.clockLooksWrong(t)
    return os.date("*t", t or os.time()).year < 2025
end

Agenda.CLOCK_WARNING = "the Kobo's clock is wrong · turn Wi-Fi on to set it"

function Agenda.today(home, utc)
    return floor(Tz.toCivil(home, utc) / 86400)
end

---------------------------------------------------------------------------
-- Views
---------------------------------------------------------------------------
Agenda.VIEWS = { "today", "tomorrow", "week", "month" }
Agenda.LABEL = { today = "today", tomorrow = "tomorrow", week = "7 days", month = "30 days" }

-- First day and the day after the last, for a view.
function Agenda.window(view, today)
    if view == "tomorrow" then return today + 1, today + 2 end
    if view == "week" then return today, today + 7 end
    if view == "month" then return today, today + 30 end
    return today, today + 1
end

-- The day an occurrence ends on (inclusive), in the home zone.
local function lastDay(o, home)
    if o.all_day then return o.stop - 1 end
    local stop = o.stop > o.start and o.stop - 1 or o.stop
    return floor(Tz.toCivil(home, stop) / 86400)
end

-- Occurrences touching [from_day, to_day) grouped by day: { {day, items}, ... }. An event that
-- began before the window (a trip, a late party) is listed on the window's first day.
function Agenda.group(occurrences, from_day, to_day, home)
    local days, by_day = {}, {}
    for _i, o in ipairs(occurrences) do
        local first, last = o.day, lastDay(o, home)
        if last >= from_day and first < to_day then
            local d = math.max(first, from_day)
            if not by_day[d] then
                by_day[d] = { day = d, items = {} }
                table.insert(days, by_day[d])
            end
            table.insert(by_day[d].items, o)
        end
    end
    table.sort(days, function(a, b) return a.day < b.day end)
    for _i, g in ipairs(days) do
        table.sort(g.items, function(a, b)
            if a.all_day ~= b.all_day then return a.all_day end
            if a.start ~= b.start then return a.start < b.start end
            return (a.title or "") < (b.title or "")
        end)
    end
    return days
end

local WD = { "sun", "mon", "tue", "wed", "thu", "fri", "sat" }
local MON = { "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec" }

function Agenda.dateText(day)
    local _y, m, d = Tz.ymd(day)
    return Agenda.tr(WD[Tz.weekday(day) + 1]) .. " " .. d .. " " .. Agenda.tr(MON[m])
end

function Agenda.dayLabel(day, today)
    local date = Agenda.dateText(day)
    if day == today then return Agenda.tr("today") .. " · " .. date end
    if day == today + 1 then return Agenda.tr("tomorrow") .. " · " .. date end
    return date
end

function Agenda.clock(civil, twelve)
    local s = civil % 86400
    local h, m = floor(s / 3600), floor(s / 60) % 60
    if not twelve then return string.format("%02d:%02d", h, m) end
    local suffix = h < 12 and "am" or "pm"
    h = h % 12
    if h == 0 then h = 12 end
    if m == 0 then return h .. suffix end
    return string.format("%d:%02d%s", h, m, suffix)
end

-- The time column for an occurrence listed on `day`.
function Agenda.timeText(o, day, home, twelve)
    local last = lastDay(o, home)
    if o.all_day then
        if last > day then return Agenda.tr("until") .. " " .. Agenda.tr(WD[Tz.weekday(last) + 1]) end
        return Agenda.tr("all day")
    end
    local start_civil = Tz.toCivil(home, o.start)
    local start_day = floor(start_civil / 86400)
    if start_day < day then
        -- Started on an earlier day: show when it ends.
        if last > day then return Agenda.tr("all day") end
        return Agenda.tr("to") .. " " .. Agenda.clock(Tz.toCivil(home, o.stop), twelve)
    end
    return Agenda.clock(start_civil, twelve)
end

-- "in 25 min" / "now" / nil, for the next timed event today.
function Agenda.soonText(o, now_utc)
    if o.all_day then return nil end
    if o.start <= now_utc and o.stop > now_utc then return Agenda.tr("now") end
    local mins = floor((o.start - now_utc) / 60)
    if mins >= 0 and mins < 120 then return Agenda.tr("in") .. " " .. math.max(1, mins) .. " " .. Agenda.tr("min") end
    return nil
end

-- "updated 5 min ago" style age of the offline copy.
function Agenda.ageText(seconds)
    if not seconds then return Agenda.tr("never updated") end
    if seconds < 90 then return Agenda.tr("updated just now") end
    if seconds < 3600 * 1.5 then return Agenda.tr("updated") .. " " .. floor(seconds / 60 + 0.5) .. " " .. Agenda.tr("min ago") end
    if seconds < 86400 * 1.5 then return Agenda.tr("updated") .. " " .. floor(seconds / 3600 + 0.5) .. " " .. Agenda.tr("h ago") end
    return Agenda.tr("updated") .. " " .. floor(seconds / 86400 + 0.5) .. " " .. Agenda.tr("days ago")
end

return Agenda
