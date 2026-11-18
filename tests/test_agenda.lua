-- luacheck: no max line length
-- Family calendar app: the config file, downloads with an offline copy, and the agenda views.
-- Usage: luajit tests/test_agenda.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local Agenda = require("afterword/day/agenda")
local Feeds = require("afterword/day/feeds")
local Tz = require("afterword/day/tz")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-56s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end

---------------------------------------------------------------------------
-- Config file
---------------------------------------------------------------------------
local cfg = Agenda.parseConfig(Agenda.CONFIG_TEMPLATE)
check("template: no calendars, no problems", #cfg.calendars + #cfg.problems, 0)

cfg = Agenda.parseConfig(table.concat({
    "# comment",
    "Family = https://calendar.google.com/calendar/ical/abc%40group/private-123/basic.ics",
    "  School   =   webcal://example.com/holidays.ics  \r",
    "Soccer=webcals://example.org/u.ics?token=a=b",
    "zone = America/Toronto",
    "Bad = calendar.google.com/foo",
    "Embed = https://calendar.google.com/calendar/embed?src=abc",
    "Family = https://example.com/again.ics",
    "zone = Mars/Olympus",
    "just some words",
}, "\n"))
check("three calendars read", #cfg.calendars, 3)
check("names trimmed", cfg.calendars[2].name, "School")
check("webcal:// becomes https://", cfg.calendars[2].url, "https://example.com/holidays.ics")
check("webcals:// too, and = inside the address", cfg.calendars[3].url, "https://example.org/u.ics?token=a=b")
check("zone read", cfg.zone, "America/Toronto")
check("five problems", #cfg.problems, 5)
check("missing https named", cfg.problems[1], "line 6: Bad needs a web address starting with https://")
check("embed link names the right address", cfg.problems[2]:find("Secret address in iCal format", 1, true) ~= nil, true)
check("duplicate named", cfg.problems[3], "line 8: Family is listed twice")
check("unknown zone named", cfg.problems[4]:find("unknown zone Mars/Olympus", 1, true) ~= nil, true)
check("line without = explained", cfg.problems[5], "line 10: write it as  Name = address")

check("body: iCal accepted", Agenda.checkBody(200, "BEGIN:VCALENDAR\r\nEND:VCALENDAR"), nil)
check("body: web page refused", Agenda.checkBody(200, "<!doctype html><html>"), "that address is a web page, not an iCal feed")
check("body: 404 explained", Agenda.checkBody(404, ""), "address not found · was the secret address reset?")
check("body: 403 explained", Agenda.checkBody(403, ""), "not allowed · use the secret (private) address")

---------------------------------------------------------------------------
-- Time
---------------------------------------------------------------------------
local toronto = Tz.zone("America/Toronto")
local wall = Tz.civil(2026, 11, 18, 7, 30)
check("Kobo clock (no zone set) read as Toronto time", Agenda.nowUtc(toronto, wall, 0), wall + 5 * 3600)
check("clock with a zone set is already UTC", Agenda.nowUtc(toronto, wall, -18000), wall)
check("no home zone: clock as is", Agenda.nowUtc(nil, wall, 0), wall)
check("today in Toronto", Agenda.today(toronto, wall + 5 * 3600), Tz.dayOf(2026, 11, 18))
check("24-hour clock", Agenda.clock(Tz.civil(2026, 1, 1, 9, 5)), "09:05")
check("12-hour clock", Agenda.clock(Tz.civil(2026, 1, 1, 13, 30), true), "1:30pm")
check("12-hour clock, on the hour", Agenda.clock(Tz.civil(2026, 1, 1, 0, 0), true), "12am")
check("age: minutes", Agenda.ageText(600), "updated 10 min ago")
check("age: hours", Agenda.ageText(3 * 3600), "updated 3 h ago")
check("age: days", Agenda.ageText(3 * 86400), "updated 3 days ago")
check("clock reset to 2012 is caught", Agenda.clockLooksWrong(os.time{ year = 2012, month = 6, day = 15, hour = 12 }), true)
check("today's clock is fine", Agenda.clockLooksWrong(os.time{ year = 2026, month = 11, day = 18, hour = 12 }), false)

---------------------------------------------------------------------------
-- Views and grouping
---------------------------------------------------------------------------
local today = Tz.dayOf(2026, 11, 18)   -- a Wednesday
local function utc(y, m, d, hh, mm) return Tz.toUtc(toronto, Tz.civil(y, m, d, hh, mm)) end
local function timed(title, y, m, d, hh, mm, minutes)
    local s = utc(y, m, d, hh, mm)
    return { title = title, all_day = false, start = s, stop = s + minutes * 60, day = Tz.dayOf(y, m, d) }
end
local function allday(title, y, m, d, days)
    local s = Tz.dayOf(y, m, d)
    return { title = title, all_day = true, start = s, stop = s + days, day = s }
end
local items = {
    allday("Trip", 2026, 11, 16, 4),                 -- Mon to Thu
    timed("Party", 2026, 11, 17, 21, 0, 240),        -- ends 01:00 Wednesday
    timed("Dentist", 2026, 11, 18, 10, 0, 30),
    allday("Holiday", 2026, 11, 18, 1),
    timed("Piano", 2026, 11, 19, 17, 0, 45),
    timed("Book club", 2026, 11, 27, 19, 0, 120),
    timed("New year", 2026, 12, 31, 23, 0, 0),
}
local a, b = Agenda.window("today", today)
check("today window", b - a, 1)
a, b = Agenda.window("week", today)
check("7 days window", b - a, 7)
local days = Agenda.group(items, Agenda.window("today", today))
check("today: one day listed", #days, 1)
local titles = {}
for _i, o in ipairs(days[1].items) do table.insert(titles, o.title) end
check("today: ongoing trip and late party listed, all-day first", table.concat(titles, ","), "Trip,Holiday,Party,Dentist")
check("trip shows when it ends", Agenda.timeText(days[1].items[1], today, toronto), "until thu")
check("one-day all-day event", Agenda.timeText(days[1].items[2], today, toronto), "all day")
check("party from last night shows its end", Agenda.timeText(days[1].items[3], today, toronto), "to 01:00")
check("dentist at 10:00", Agenda.timeText(days[1].items[4], today, toronto), "10:00")
check("dentist in 12-hour time", Agenda.timeText(days[1].items[4], today, toronto, true), "10am")

days = Agenda.group(items, Agenda.window("tomorrow", today))
titles = {}
for _i, o in ipairs(days[1].items) do table.insert(titles, o.title) end
check("tomorrow: trip's last day and piano", table.concat(titles, ","), "Trip,Piano")
check("trip on its last day", Agenda.timeText(days[1].items[1], today + 1, toronto), "all day")

days = Agenda.group(items, Agenda.window("week", today))
check("7 days: two days with events", #days, 2)
days = Agenda.group(items, Agenda.window("month", today))
check("30 days: book club included, new year not", #days, 3)
check("day label: today", Agenda.dayLabel(today, today), "today · wed 18 nov")
check("day label: tomorrow", Agenda.dayLabel(today + 1, today), "tomorrow · thu 19 nov")
check("day label: later", Agenda.dayLabel(today + 9, today), "fri 27 nov")

local dentist = items[3]
check("soon: 25 minutes before", Agenda.soonText(dentist, dentist.start - 25 * 60), "in 25 min")
check("soon: during", Agenda.soonText(dentist, dentist.start + 60), "now")
check("soon: hours away is quiet", Agenda.soonText(dentist, dentist.start - 5 * 3600), nil)

---------------------------------------------------------------------------
-- Downloads and the offline copy
---------------------------------------------------------------------------
local dir = os.tmpname()
os.remove(dir)
os.execute("mkdir -p '" .. dir .. "'")
local store_data = {}
local store = {
    readSetting = function(_s, k) return store_data[k] end,
    saveSetting = function(_s, k, v) store_data[k] = v end,
    flush = function() end,
}
local ICS = table.concat({
    "BEGIN:VCALENDAR", "X-WR-CALNAME:Family", "X-WR-TIMEZONE:America/Toronto",
    "BEGIN:VEVENT", "UID:d", "DTSTART;TZID=America/Toronto:20261118T100000", "DTEND;TZID=America/Toronto:20261118T103000",
    "SUMMARY:Dentist", "END:VEVENT",
    "BEGIN:VEVENT", "UID:s", "DTSTART;TZID=America/Toronto:20261102T090000", "RRULE:FREQ=WEEKLY;BYDAY=MO",
    "SUMMARY:School run", "END:VEVENT",
    "END:VCALENDAR", "" }, "\r\n")
local responses = {
    ["https://example.com/family.ics"] = { 200, ICS },
    ["https://example.com/school.ics"] = { 200, "<html>sign in</html>" },
}
local requests = 0
local ctx = {
    config_path = dir .. "/afterword-calendars.txt",
    dir = dir,
    store = store,
    transport = function(req)
        requests = requests + 1
        local r = responses[req.url]
        if not r then return nil, "timeout" end
        return r[1], r[2]
    end,
}

local now = utc(2026, 11, 18, 7, 30)
local _st, conf, created = Feeds.load(ctx, now)
check("first open writes the template", created, true)
check("template is on disk", io.open(ctx.config_path) ~= nil, true)
check("no calendars yet, nothing fetched", requests + #conf.calendars, 0)
check("second open doesn't rewrite it", select(3, Feeds.load(ctx, now)), false)

local fh = io.open(ctx.config_path, "w")
fh:write(Agenda.CONFIG_TEMPLATE .. "\nFamily = https://example.com/family.ics\nSchool = webcal://example.com/school.ics\n")
fh:close()
local st = Feeds.refresh(ctx, now)
check("both calendars asked", requests, 2)
check("family downloaded", st.status.Family.ok, true)
check("school refused with the reason", st.status.School.error, "that address is a web page, not an iCal feed")
check("home zone from the calendar", st.zone, "America/Toronto")
check("window starts yesterday", st.window.from, today - 1)
local found = {}
for _i, o in ipairs(st.items) do found[o.title .. "@" .. o.day] = o.calendar end
check("dentist today, labelled with the config name", found["Dentist@" .. today], "Family")
check("school run expanded weeks ahead", found["School run@" .. Tz.dayOf(2026, 12, 14)], "Family")
check("oldest: nil while one calendar never worked", Feeds.oldest(st, Agenda.parseConfig(st.config)), nil)

-- Offline: the network fails, the last good copy stays.
responses["https://example.com/family.ics"] = nil
st = Feeds.refresh(ctx, now + 3600)
check("offline: error recorded", st.status.Family.error, "couldn't connect · timeout")
check("offline: last good download time kept", st.status.Family.at, now)
check("offline: events still there", #st.items > 0, true)

-- A month later with no network: expands again from the saved file.
requests = 0
st = Feeds.load(ctx, now + 40 * 86400)
check("later open: no download", requests, 0)
check("later open: window moved", st.window.from, today + 39)
local later = false
for _i, o in ipairs(st.items) do if o.title == "School run" and o.day > today + 60 then later = true end end
check("later open: school runs further out", later, true)
os.execute("rm -rf '" .. dir .. "'")

print(failed == 0 and "agenda: ok" or ("agenda: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
