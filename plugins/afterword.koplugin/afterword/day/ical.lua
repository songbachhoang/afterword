--[[--
Reads iCalendar (.ics) feeds, such as Google Calendar's "secret address in iCal format", and
lists the events that fall in a time window, with repeating events expanded.

Ical.parse(text) -> calendar { name, zone, events }
Ical.expand(calendars, from_utc, to_utc, home_zone) -> occurrences, sorted by start:
  { title, location, calendar, all_day, start, stop, day }
    day: the local day it falls on in the home zone (default: each calendar's own zone)
    timed events: start/stop are UTC instants
    all-day events: start/stop are days (stop exclusive)

Repeat rules (RRULE) cover what calendar apps write: DAILY, WEEKLY, MONTHLY and YEARLY with
INTERVAL, COUNT, UNTIL, BYDAY (with ordinals such as 2TU or -1FR), BYMONTHDAY and BYMONTH,
plus EXDATE (skipped dates) and RECURRENCE-ID (one changed or cancelled occurrence).
--]]

local Tz = require("afterword/day/tz")

local floor, max = math.floor, math.max

local Ical = {}

local WEEKDAYS = { SU = 0, MO = 1, TU = 2, WE = 3, TH = 4, FR = 5, SA = 6 }

---------------------------------------------------------------------------
-- Parsing
---------------------------------------------------------------------------
local function unescape(s)
    return (s:gsub("\\(.)", function(c)
        if c == "n" or c == "N" then return "\n" end
        return c
    end))
end

-- "NAME;P1=a;P2="x:y":value" -> NAME, params, value
local function splitLine(line)
    local i, in_quotes = 1, false
    while i <= #line do
        local c = line:sub(i, i)
        if c == '"' then
            in_quotes = not in_quotes
        elseif c == ":" and not in_quotes then
            break
        end
        i = i + 1
    end
    local head, value = line:sub(1, i - 1), line:sub(i + 1)
    local name, rest = head:match("^([^;]+)(.*)$")
    local params = {}
    for k, v in (rest or ""):gmatch(';([^=;]+)=("[^"]*"[^;]*)') do params[k:upper()] = v:gsub('"', "") end
    for k, v in (rest or ""):gmatch(";([^=;]+)=([^\";]+)") do
        params[k:upper()] = params[k:upper()] or v
    end
    return (name or ""):upper(), params, value
end

-- A DATE or DATE-TIME value -> { day } for a date, { civil, zone } for a time.
-- zone is a Tz zone; UTC ("Z") values get the UTC zone; floating times get nil (home zone).
local function parseTime(value, params, cal_zone)
    local y, m, d = value:match("^(%d%d%d%d)(%d%d)(%d%d)")
    if not y then return nil end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    local hh, mm, ss, z = value:match("^%d%d%d%d%d%d%d%dT(%d%d)(%d%d)(%d%d)(Z?)")
    if not hh or (params and params.VALUE == "DATE") then
        return { day = Tz.dayOf(y, m, d) }
    end
    local civil = Tz.civil(y, m, d, tonumber(hh), tonumber(mm), tonumber(ss))
    if z == "Z" then return { civil = civil, zone = Tz.zone("UTC") } end
    local tzid = params and params.TZID
    if tzid then
        -- An unknown zone falls back to the calendar's own zone: right for most family
        -- calendars, where every event is in the same place.
        return { civil = civil, zone = Tz.zone(tzid) or cal_zone, floating = not Tz.zone(tzid) and not cal_zone }
    end
    return { civil = civil, floating = true }
end

-- "PT1H30M", "P1D", "-PT15M" -> seconds
local function parseDuration(s)
    local sign, body = s:match("^([+-]?)P(.*)$")
    if not body then return nil end
    local secs = 0
    local date, time = body:match("^([^T]*)T?(.*)$")
    for n, u in date:gmatch("(%d+)([WD])") do secs = secs + tonumber(n) * ((u == "W") and 604800 or 86400) end
    for n, u in time:gmatch("(%d+)([HMS])") do
        secs = secs + tonumber(n) * ((u == "H") and 3600 or (u == "M") and 60 or 1)
    end
    return (sign == "-") and -secs or secs
end

local function parseRule(s)
    local r = { interval = 1 }
    for k, v in s:gmatch("([^;=]+)=([^;]+)") do
        k = k:upper()
        if k == "FREQ" then r.freq = v:upper()
        elseif k == "INTERVAL" then r.interval = max(1, tonumber(v) or 1)
        elseif k == "COUNT" then r.count = tonumber(v)
        elseif k == "UNTIL" then r.until_raw = v
        elseif k == "WKST" then r.wkst = WEEKDAYS[v:upper()]
        elseif k == "BYDAY" then
            r.byday = {}
            for ord, wd in v:upper():gmatch("([+-]?%d*)(%u%u)") do
                if WEEKDAYS[wd] then table.insert(r.byday, { ord = tonumber(ord), wd = WEEKDAYS[wd] }) end
            end
        elseif k == "BYMONTHDAY" then
            r.bymonthday = {}
            for n in v:gmatch("[+-]?%d+") do table.insert(r.bymonthday, tonumber(n)) end
        elseif k == "BYMONTH" then
            r.bymonth = {}
            for n in v:gmatch("%d+") do table.insert(r.bymonth, tonumber(n)) end
        end
    end
    return r.freq and r or nil
end

function Ical.parse(text)
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("\n[ \t]", "")
    local cal = { events = {} }
    local raw_events = {}
    local ev, depth_skip = nil, 0
    for line in text:gmatch("[^\n]+") do
        local name, params, value = splitLine(line)
        if name == "BEGIN" and value:upper() == "VEVENT" and not ev then
            ev = { exdates = {} }
        elseif name == "BEGIN" and ev then
            depth_skip = depth_skip + 1       -- VALARM and other nested blocks
        elseif name == "END" and depth_skip > 0 then
            depth_skip = depth_skip - 1
        elseif name == "END" and value:upper() == "VEVENT" and ev then
            table.insert(raw_events, ev)
            ev = nil
        elseif ev and depth_skip == 0 then
            if name == "SUMMARY" then ev.title = unescape(value)
            elseif name == "LOCATION" then ev.location = unescape(value)
            elseif name == "UID" then ev.uid = value
            elseif name == "STATUS" then ev.status = value:upper()
            elseif name == "RRULE" then ev.rule = parseRule(value)
            elseif name == "DURATION" then ev.duration = parseDuration(value)
            elseif name == "DTSTART" or name == "DTEND" or name == "RECURRENCE-ID" then
                ev[name] = { value = value, params = params }
            elseif name == "EXDATE" then
                for v in value:gmatch("[^,]+") do table.insert(ev.exdates, { value = v, params = params }) end
            end
        elseif not ev then
            if name == "X-WR-CALNAME" then cal.name = unescape(value)
            elseif name == "X-WR-TIMEZONE" then cal.zone_name = value
            end
        end
    end
    cal.zone = Tz.zone(cal.zone_name)

    -- Resolve times now that the calendar's zone is known.
    for _i, e in ipairs(raw_events) do
        local start = e.DTSTART and parseTime(e.DTSTART.value, e.DTSTART.params, cal.zone)
        if start then
            local out = { title = e.title or "", location = e.location, uid = e.uid, rule = e.rule,
                cancelled = e.status == "CANCELLED", start = start, exdates = {} }
            local stop = e.DTEND and parseTime(e.DTEND.value, e.DTEND.params, cal.zone)
            if start.day then
                out.all_day = true
                out.days = (stop and stop.day and stop.day > start.day) and (stop.day - start.day)
                    or (e.duration and max(1, floor(e.duration / 86400))) or 1
            else
                if stop and stop.civil then
                    -- Compare as instants, in case start and end use different zones.
                    local s_utc = Tz.toUtc(start.zone, start.civil)
                    out.length = max(0, Tz.toUtc(stop.zone or start.zone, stop.civil) - s_utc)
                else
                    out.length = e.duration or 0
                end
            end
            for _j, x in ipairs(e.exdates) do
                local t = parseTime(x.value, x.params, cal.zone)
                if t then table.insert(out.exdates, t) end
            end
            if e["RECURRENCE-ID"] then
                out.recurrence_id = parseTime(e["RECURRENCE-ID"].value, e["RECURRENCE-ID"].params, cal.zone)
            end
            if out.rule and out.rule.until_raw then
                out.rule.until_t = parseTime(out.rule.until_raw, nil, cal.zone)
            end
            table.insert(cal.events, out)
        end
    end
    return cal
end

---------------------------------------------------------------------------
-- Expansion
---------------------------------------------------------------------------
-- A key that identifies one occurrence: its day for all-day events, its instant otherwise.
local function key(t, home)
    if t.day then return "d" .. t.day end
    return "t" .. Tz.toUtc(t.zone or home, t.civil)
end

local function sortedUnique(list)
    table.sort(list)
    local out, last = {}, nil
    for _i, v in ipairs(list) do
        if v ~= last then table.insert(out, v) end
        last = v
    end
    return out
end

-- Days of one month matching a rule's BYDAY/BYMONTHDAY, or the start's day of month.
local function monthDays(y, m, r, start_dom)
    local len = Tz.monthLength(y, m)
    local by_md, by_wd
    if r.bymonthday then
        by_md = {}
        for _i, n in ipairs(r.bymonthday) do
            local d = (n > 0) and n or (len + n + 1)
            if d >= 1 and d <= len then by_md[Tz.dayOf(y, m, d)] = true end
        end
    end
    if r.byday then
        by_wd = {}
        for _i, b in ipairs(r.byday) do
            if b.ord and b.ord ~= 0 then
                local day = Tz.nthWeekday(y, m, b.wd, b.ord)
                if day then by_wd[day] = true end
            else
                for d = 1, len do
                    local day = Tz.dayOf(y, m, d)
                    if Tz.weekday(day) == b.wd then by_wd[day] = true end
                end
            end
        end
    end
    local out = {}
    if by_md and by_wd then
        for day in pairs(by_md) do if by_wd[day] then table.insert(out, day) end end
    elseif by_md or by_wd then
        for day in pairs(by_md or by_wd) do table.insert(out, day) end
    elseif start_dom <= len then
        table.insert(out, Tz.dayOf(y, m, start_dom))
    end
    return sortedUnique(out)
end

local function inList(list, v)
    if not list then return true end
    for _i, x in ipairs(list) do if x == v then return true end end
    return false
end

-- Calls emit(day) for each day the rule produces, in order, from the start day, until emit
-- returns false. `first_day` lets rules without COUNT skip ahead to the window.
local function eachDay(r, d0, first_day, emit)
    local y0, m0, dom0 = Tz.ymd(d0)
    local k = 0
    local count_matters = r.count ~= nil
    if r.freq == "DAILY" then
        if not count_matters then k = max(0, floor((first_day - d0) / r.interval) - 1) end
        for i = k, k + 200000 do
            local day = d0 + i * r.interval
            local _y, m = Tz.ymd(day)
            if inList(r.bymonth, m) and (not r.byday or (function()
                for _j, b in ipairs(r.byday) do if b.wd == Tz.weekday(day) then return true end end
                return false
            end)()) then
                if emit(day) == false then return end
            end
        end
    elseif r.freq == "WEEKLY" then
        local wkst = r.wkst or 1
        local week0 = d0 - (Tz.weekday(d0) - wkst) % 7
        local wds = {}
        for _j, b in ipairs(r.byday or { { wd = Tz.weekday(d0) } }) do table.insert(wds, (b.wd - wkst) % 7) end
        wds = sortedUnique(wds)
        if not count_matters then k = max(0, floor((first_day - week0) / (7 * r.interval)) - 1) end
        for i = k, k + 50000 do
            local ws = week0 + i * 7 * r.interval
            for _j, off in ipairs(wds) do
                local day = ws + off
                if day >= d0 and inList(r.bymonth, select(2, Tz.ymd(day))) then
                    if emit(day) == false then return end
                end
            end
        end
    elseif r.freq == "MONTHLY" then
        if not count_matters then
            local fy, fm = Tz.ymd(first_day)
            k = max(0, floor(((fy - y0) * 12 + fm - m0) / r.interval) - 1)
        end
        for i = k, k + 20000 do
            local idx = (m0 - 1) + i * r.interval
            local y, m = y0 + floor(idx / 12), idx % 12 + 1
            if inList(r.bymonth, m) then
                for _j, day in ipairs(monthDays(y, m, r, dom0)) do
                    if day >= d0 and emit(day) == false then return end
                end
            end
        end
    elseif r.freq == "YEARLY" then
        if not count_matters then
            local fy = Tz.ymd(first_day)
            k = max(0, floor((fy - y0) / r.interval) - 1)
        end
        for i = k, k + 2000 do
            local y = y0 + i * r.interval
            local days = {}
            for _j, m in ipairs(r.bymonth or { m0 }) do
                local sub = { byday = r.byday, bymonthday = r.bymonthday }
                for _l, day in ipairs(monthDays(y, m, sub, dom0)) do table.insert(days, day) end
            end
            for _j, day in ipairs(sortedUnique(days)) do
                if day >= d0 and emit(day) == false then return end
            end
        end
    end
end

-- Occurrences of one event that overlap [from_utc, to_utc), as { start, stop, recurrence key }.
local function occurrences(e, from_utc, to_utc, home)
    local out = {}
    local zone = e.start.zone or home
    -- Window in days (a day of margin each side covers zone differences).
    local from_day = floor(from_utc / 86400) - 1
    local to_day = floor(to_utc / 86400) + 1

    local function add(t)
        if e.all_day then
            -- An all-day event covers whole days in the home zone.
            local s = Tz.toUtc(home, t.day * 86400)
            local stop = Tz.toUtc(home, (t.day + e.days) * 86400)
            if stop > from_utc and s < to_utc then
                table.insert(out, { start = t.day, stop = t.day + e.days, key = key(t, home) })
            end
        else
            local s = Tz.toUtc(zone, t.civil)
            local stop = s + e.length
            if (stop > from_utc or (e.length == 0 and s >= from_utc)) and s < to_utc then
                table.insert(out, { start = s, stop = stop, key = key(t, home) })
            end
        end
    end

    if not e.rule then
        add(e.start)
        return out
    end

    local r = e.rule
    local d0 = e.start.day or floor(e.start.civil / 86400)
    local sod = e.start.civil and (e.start.civil - d0 * 86400) or 0
    local until_day, until_utc
    if r.until_t then
        if r.until_t.day then until_day = r.until_t.day
        else until_utc = Tz.toUtc(r.until_t.zone or zone, r.until_t.civil) end
    end
    local span = e.all_day and e.days or (floor(e.length / 86400) + 1)
    local n = 0
    eachDay(r, d0, from_day - span, function(day)
        if day > to_day then return false end
        local t = e.all_day and { day = day } or { civil = day * 86400 + sod, zone = e.start.zone }
        if until_day and day > until_day then return false end
        if until_utc and not e.all_day and Tz.toUtc(zone, t.civil) > until_utc then return false end
        n = n + 1
        if r.count and n > r.count then return false end
        add(t)
        return true
    end)
    return out
end

function Ical.expand(calendars, from_utc, to_utc, home_zone)
    local result = {}
    for _i, cal in ipairs(calendars) do
        local home = home_zone or cal.zone
        -- Changed or cancelled single occurrences, by event and original start.
        local overridden = {}
        for _j, e in ipairs(cal.events) do
            if e.recurrence_id and e.uid then
                overridden[e.uid .. "|" .. key(e.recurrence_id, home)] = true
            end
        end
        for _j, e in ipairs(cal.events) do
            if not e.cancelled or e.recurrence_id then
                local skip = {}
                for _l, x in ipairs(e.exdates) do
                    if x.day and not e.all_day then
                        -- A date-only EXDATE on a timed event skips that whole day.
                        skip["day" .. x.day] = true
                    else
                        skip[key(x, home)] = true
                    end
                end
                for _l, o in ipairs(occurrences(e, from_utc, to_utc, home)) do
                    local is_override = e.recurrence_id ~= nil
                    local dropped = skip[o.key]
                        or (not e.all_day and skip["day" .. floor(Tz.toCivil(e.start.zone or home, o.start) / 86400)])
                        or (not is_override and e.uid and overridden[e.uid .. "|" .. o.key])
                        or (is_override and e.cancelled)
                    if not dropped then
                        table.insert(result, { title = e.title, location = e.location, calendar = cal.label or cal.name,
                            all_day = e.all_day or false, start = o.start, stop = o.stop,
                            day = e.all_day and o.start or floor(Tz.toCivil(home, o.start) / 86400) })
                    end
                end
            end
        end
    end
    -- By local day; all-day events first on their day, then by time.
    table.sort(result, function(a, b)
        if a.day ~= b.day then return a.day < b.day end
        if a.all_day ~= b.all_day then return a.all_day end
        if a.start ~= b.start then return a.start < b.start end
        return a.title < b.title
    end)
    return result
end

return Ical
