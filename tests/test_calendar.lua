-- luacheck: no max line length
-- Family calendar engine: dates, time zones, iCal parsing and repeating events.
-- Usage: luajit tests/test_calendar.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local Tz = require("afterword/day/tz")
local Ical = require("afterword/day/ical")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-52s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end

---------------------------------------------------------------------------
-- Dates
---------------------------------------------------------------------------
local roundtrip_ok = true
for day = -800000, 800000, 997 do
    local t = os.date("!*t", day * 86400)
    local y, m, d = Tz.ymd(day)
    if y ~= t.year or m ~= t.month or d ~= t.day or Tz.dayOf(y, m, d) ~= day or Tz.weekday(day) ~= t.wday - 1 then
        roundtrip_ok = false
    end
end
check("dates match the C library across 4,000 years", roundtrip_ok, true)
check("2026-11-17 is a Tuesday", Tz.weekday(Tz.dayOf(2026, 11, 17)), 2)
check("second Sunday of March 2026", Tz.nthWeekday(2026, 3, 0, 2), Tz.dayOf(2026, 3, 8))
check("last Friday of November 2026", Tz.nthWeekday(2026, 11, 5, -1), Tz.dayOf(2026, 11, 27))
check("no fifth Monday in February 2026", Tz.nthWeekday(2026, 2, 1, 5), nil)

---------------------------------------------------------------------------
-- Time zones
---------------------------------------------------------------------------
local function utc(y, m, d, hh, mm, ss) return Tz.civil(y, m, d, hh, mm, ss) end
local function hours(zone, t) return Tz.offset(Tz.zone(zone), t) / 3600 end
check("Toronto in July: UTC-4", hours("America/Toronto", utc(2026, 7, 1, 12)), -4)
check("Toronto in December: UTC-5", hours("America/Toronto", utc(2026, 12, 1, 12)), -5)
check("Toronto a second before spring forward", hours("America/Toronto", utc(2026, 3, 8, 6, 59, 59)), -5)
check("Toronto at spring forward", hours("America/Toronto", utc(2026, 3, 8, 7)), -4)
check("Toronto a second before fall back", hours("America/Toronto", utc(2026, 11, 1, 5, 59, 59)), -4)
check("Toronto at fall back", hours("America/Toronto", utc(2026, 11, 1, 6)), -5)
check("London summer time starts Mar 29 01:00 UTC", hours("Europe/London", utc(2026, 3, 29, 1)), 1)
check("London winter time from Oct 25 01:00 UTC", hours("Europe/London", utc(2026, 10, 25, 1)), 0)
check("Sydney summer until Apr 5 03:00 local", hours("Australia/Sydney", utc(2026, 4, 4, 15, 59, 59)), 11)
check("Sydney winter from then", hours("Australia/Sydney", utc(2026, 4, 4, 16)), 10)
check("Sydney summer again from Oct 4", hours("Australia/Sydney", utc(2026, 10, 3, 16)), 11)
check("Ho Chi Minh City never changes", hours("Asia/Ho_Chi_Minh", utc(2026, 7, 1)), 7)
check("fixed offset +05:30", Tz.offset(Tz.zone("+05:30"), 0), 19800)
check("unknown zone name -> nil", Tz.zone("Mars/Olympus_Mons"), nil)
local toronto = Tz.zone("America/Toronto")
check("local 09:00 in November -> 14:00 UTC", Tz.toUtc(toronto, utc(2026, 11, 2, 9)), utc(2026, 11, 2, 14))
check("fall-back hour picks the earlier instant", Tz.toUtc(toronto, utc(2026, 11, 1, 1, 30)), utc(2026, 11, 1, 5, 30))
check("spring-forward gap uses standard time", Tz.toUtc(toronto, utc(2026, 3, 8, 2, 30)), utc(2026, 3, 8, 7, 30))

---------------------------------------------------------------------------
-- A family calendar, as Google Calendar exports it
---------------------------------------------------------------------------
local ICS = table.concat({
    "BEGIN:VCALENDAR",
    "PRODID:-//Google Inc//Google Calendar 70.9054//EN",
    "X-WR-CALNAME:Family",
    "X-WR-TIMEZONE:America/Toronto",
    -- one-off, in UTC, with escaped text
    "BEGIN:VEVENT", "UID:dentist", "DTSTART:20261117T150000Z", "DTEND:20261117T160000Z",
    "SUMMARY:Dentist\\, Mia", "LOCATION:12 King St\\nUnit 4", "END:VEVENT",
    -- school run, Mondays and Wednesdays, across the end of daylight saving (Nov 1)
    "BEGIN:VEVENT", "UID:school", "DTSTART;TZID=America/Toronto:20261005T090000",
    "DTEND;TZID=America/Toronto:20261005T093000", "RRULE:FREQ=WEEKLY;BYDAY=MO,WE",
    "EXDATE;TZID=America/Toronto:20261104T090000", "SUMMARY:School run", "END:VEVENT",
    -- one school run moved an hour later, one cancelled
    "BEGIN:VEVENT", "UID:school", "RECURRENCE-ID;TZID=America/Toronto:20261109T090000",
    "DTSTART;TZID=America/Toronto:20261109T100000", "DTEND;TZID=America/Toronto:20261109T103000",
    "SUMMARY:School run (late start)", "END:VEVENT",
    "BEGIN:VEVENT", "UID:school", "RECURRENCE-ID;TZID=America/Toronto:20261111T090000",
    "DTSTART;TZID=America/Toronto:20261111T090000", "STATUS:CANCELLED", "SUMMARY:School run", "END:VEVENT",
    -- multi-day all-day event, and a timed one the same morning
    "BEGIN:VEVENT", "UID:cottage", "DTSTART;VALUE=DATE:20261120", "DTEND;VALUE=DATE:20261123",
    "SUMMARY:Cottage weekend", "END:VEVENT",
    "BEGIN:VEVENT", "UID:pack", "DTSTART;TZID=America/Toronto:20261120T080000", "DURATION:PT1H",
    "SUMMARY:Pack the car", "END:VEVENT",
    -- folded long line, with an alarm block whose fields must not leak into the event
    "BEGIN:VEVENT", "UID:piano", "DTSTART;TZID=America/Toronto:20261118T170000",
    "SUMMARY:Piano les", " son", "BEGIN:VALARM", "ACTION:DISPLAY", "TRIGGER:-PT30M",
    "SUMMARY:Alarm", "DESCRIPTION:Reminder", "END:VALARM", "END:VEVENT",
    -- 2nd Tuesday of the month, three times
    "BEGIN:VEVENT", "UID:tutor", "DTSTART;TZID=America/Toronto:20260908T180000",
    "RRULE:FREQ=MONTHLY;BYDAY=2TU;COUNT=3", "SUMMARY:Tutoring", "END:VEVENT",
    -- last Friday of the month, floating time (no zone)
    "BEGIN:VEVENT", "UID:club", "DTSTART:20260130T190000", "RRULE:FREQ=MONTHLY;BYDAY=-1FR",
    "SUMMARY:Book club", "END:VEVENT",
    -- the 31st of every month: skipped in months without one
    "BEGIN:VEVENT", "UID:rent", "DTSTART;VALUE=DATE:20261031", "RRULE:FREQ=MONTHLY", "SUMMARY:Rent", "END:VEVENT",
    -- daily until a UTC instant
    "BEGIN:VEVENT", "UID:swim", "DTSTART;TZID=America/Toronto:20261115T070000",
    "RRULE:FREQ=DAILY;UNTIL=20261118T235959Z", "SUMMARY:Swim camp", "END:VEVENT",
    -- quoted parameter containing a colon; unknown zone name falls back to the calendar's
    "BEGIN:VEVENT", "UID:gym", "DTSTART;TZID=\"America/Toronto\":20261119T063000",
    "LOCATION;ALTREP=\"http://example.com/gym\":Gym", "SUMMARY:Gym", "END:VEVENT",
    "BEGIN:VEVENT", "UID:bake", "DTSTART;TZID=Customized Time Zone:20261119T080000", "SUMMARY:Bake sale", "END:VEVENT",
    -- born on Feb 29
    "BEGIN:VEVENT", "UID:bday", "DTSTART;VALUE=DATE:19880229", "RRULE:FREQ=YEARLY",
    "SUMMARY:Grandpa's birthday", "END:VEVENT",
    "END:VCALENDAR", "",
}, "\r\n")

local cal = Ical.parse(ICS)
check("calendar name", cal.name, "Family")
check("calendar zone", cal.zone and cal.zone.name, "America/Toronto")

-- "11-02 09:00 School run" / "11-20 all day Cottage weekend (3 days)"
local function line(o)
    if o.all_day then
        local _y, m, d = Tz.ymd(o.start)
        local n = o.stop - o.start
        return string.format("%02d-%02d all day %s%s", m, d, o.title, (n > 1) and (" (" .. n .. " days)") or "")
    end
    local civil = Tz.toCivil(toronto, o.start)
    local _y, m, d = Tz.ymd(math.floor(civil / 86400))
    local s = civil % 86400
    return string.format("%02d-%02d %02d:%02d %s", m, d, math.floor(s / 3600), math.floor(s % 3600 / 60), o.title)
end
local function window(y1, m1, d1, y2, m2, d2)
    local list = Ical.expand({ cal }, Tz.toUtc(toronto, Tz.civil(y1, m1, d1)), Tz.toUtc(toronto, Tz.civil(y2, m2, d2)), toronto)
    local set, lines = {}, {}
    for _i, o in ipairs(list) do
        local l = line(o)
        set[l] = true
        table.insert(lines, l)
    end
    return set, lines, list
end

local nov, nov_lines, nov_list = window(2026, 11, 1, 2026, 12, 1)
check("UTC event shown in local time", nov["11-17 10:00 Dentist, Mia"], true)
local dentist
for _i, o in ipairs(nov_list) do if o.title == "Dentist, Mia" then dentist = o end end
check("escaped newline in location", dentist and dentist.location, "12 King St\nUnit 4")
check("weekly: Monday after daylight saving ends", nov["11-02 09:00 School run"], true)
check("weekly: still 09:00 in late November", nov["11-30 09:00 School run"], true)
check("EXDATE skips Nov 4", nov["11-04 09:00 School run"], nil)
check("moved occurrence: old time gone", nov["11-09 09:00 School run"], nil)
check("moved occurrence: new time shown", nov["11-09 10:00 School run (late start)"], true)
check("cancelled occurrence gone", nov["11-11 09:00 School run"], nil)
check("multi-day all-day event", nov["11-20 all day Cottage weekend (3 days)"], true)
check("folded line joined", nov["11-18 17:00 Piano lesson"], true)
check("alarm fields don't leak into the event", nov["11-18 17:00 Alarm"], nil)
check("2nd Tuesday, third time", nov["11-10 18:00 Tutoring"], true)
check("last Friday, floating time", nov["11-27 19:00 Book club"], true)
check("no 31st in November", nov["11-30 all day Rent"], nil)
check("daily until: last day included", nov["11-18 07:00 Swim camp"], true)
check("daily until: stops after", nov["11-19 07:00 Swim camp"], nil)
check("quoted parameter with a colon", nov["11-19 06:30 Gym"], true)
check("unknown zone uses the calendar's", nov["11-19 08:00 Bake sale"], true)

local function indexOf(lines, l) for i, x in ipairs(lines) do if x == l then return i end end end
local a, b = indexOf(nov_lines, "11-20 all day Cottage weekend (3 days)"), indexOf(nov_lines, "11-20 08:00 Pack the car")
check("all-day events come first on their day", a ~= nil and b ~= nil and a < b, true)
local sorted = true
for i = 2, #nov_list do if nov_list[i].day < nov_list[i - 1].day then sorted = false end end
check("sorted by day", sorted, true)

local oct = window(2026, 10, 1, 2026, 11, 1)
check("weekly: first occurrence", oct["10-05 09:00 School run"], true)
check("weekly: 09:00 before daylight saving ends too", oct["10-26 09:00 School run"], true)
local dec = window(2026, 12, 1, 2027, 1, 1)
check("count reached: no December tutoring", dec["12-08 18:00 Tutoring"], nil)
check("31st returns in December", dec["12-31 all day Rent"], true)
check("Feb 29 birthday: none in 2027", window(2027, 2, 1, 2027, 3, 1)["02-28 all day Grandpa's birthday"], nil)
check("Feb 29 birthday: shown in 2028", window(2028, 2, 1, 2028, 3, 1)["02-29 all day Grandpa's birthday"], true)

-- East of UTC: an all-day event still comes before a 06:00 event on the same day.
local hcm = Tz.zone("Asia/Ho_Chi_Minh")
local east = Ical.parse(table.concat({
    "BEGIN:VCALENDAR", "X-WR-TIMEZONE:Asia/Ho_Chi_Minh",
    "BEGIN:VEVENT", "UID:a", "DTSTART;TZID=Asia/Ho_Chi_Minh:20261117T060000", "SUMMARY:Early run", "END:VEVENT",
    "BEGIN:VEVENT", "UID:b", "DTSTART;VALUE=DATE:20261117", "SUMMARY:Holiday", "END:VEVENT",
    "END:VCALENDAR" }, "\r\n"))
local e = Ical.expand({ east }, Tz.toUtc(hcm, Tz.civil(2026, 11, 17)), Tz.toUtc(hcm, Tz.civil(2026, 11, 18)), hcm)
check("east of UTC: all-day first", e[1] and e[1].title, "Holiday")
check("east of UTC: both on the same local day", e[2] and e[1].day == e[2].day, true)

-- Speed: a weekly event from ten years ago, without COUNT, skips ahead to the window.
local old = Ical.parse("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:x\r\nDTSTART:20160104T090000Z\r\n"
    .. "RRULE:FREQ=DAILY\r\nSUMMARY:Daily\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n")
local t0 = os.clock()
local n = 0
for _i = 1, 200 do n = #Ical.expand({ old }, utc(2026, 11, 1), utc(2026, 11, 8), Tz.zone("UTC")) end
check("daily event from 2016: 7 days in a week window", n, 7)
check("200 expansions under 0.5 s", os.clock() - t0 < 0.5, true)

print(failed == 0 and "calendar: ok" or ("calendar: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
