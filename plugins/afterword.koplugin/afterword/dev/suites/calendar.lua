-- luacheck: no max line length
-- Self-test: the family calendar. First open without a config (setup text, template file
-- written), then two calendars from a fake web server: one good, one that answers with a
-- web page. Views, paging, and the offline copy when the network is down.
local Agenda = require("afterword/day/agenda")
local CalendarScreen = require("afterword/day/calendar_screen")
local Tz = require("afterword/day/tz")

local function ics(today)
    local function date(d) local y, m, dd = Tz.ymd(d) return string.format("%04d%02d%02d", y, m, dd) end
    local lines = {
        "BEGIN:VCALENDAR", "X-WR-CALNAME:Family", "X-WR-TIMEZONE:America/Toronto",
        "BEGIN:VEVENT", "UID:pizza", "DTSTART;VALUE=DATE:" .. date(today), "SUMMARY:Pizza day at school", "END:VEVENT",
        "BEGIN:VEVENT", "UID:run", "DTSTART;TZID=America/Toronto:" .. date(today - 14) .. "T081500",
        "DTEND;TZID=America/Toronto:" .. date(today - 14) .. "T084500", "RRULE:FREQ=DAILY", "SUMMARY:School run", "END:VEVENT",
        "BEGIN:VEVENT", "UID:swim", "DTSTART;TZID=America/Toronto:" .. date(today) .. "T163000",
        "DTEND;TZID=America/Toronto:" .. date(today) .. "T171500", "SUMMARY:Swim class · Mia", "LOCATION:Rec centre pool", "END:VEVENT",
        "BEGIN:VEVENT", "UID:ptm", "DTSTART;TZID=America/Toronto:" .. date(today) .. "T190000",
        "DTEND;TZID=America/Toronto:" .. date(today) .. "T200000", "SUMMARY:Parent–teacher interviews", "END:VEVENT",
        "BEGIN:VEVENT", "UID:dentist", "DTSTART;TZID=America/Toronto:" .. date(today + 1) .. "T100000",
        "DTEND;TZID=America/Toronto:" .. date(today + 1) .. "T103000", "SUMMARY:Dentist, Mia", "LOCATION:12 King St\\, Unit 4", "END:VEVENT",
        "BEGIN:VEVENT", "UID:cottage", "DTSTART;VALUE=DATE:" .. date(today + 2), "DTEND;VALUE=DATE:" .. date(today + 5),
        "SUMMARY:Cottage weekend", "END:VEVENT",
        "BEGIN:VEVENT", "UID:soccer", "DTSTART;TZID=America/Toronto:" .. date(today + 3) .. "T090000",
        "DTEND;TZID=America/Toronto:" .. date(today + 3) .. "T103000", "RRULE:FREQ=WEEKLY", "SUMMARY:Soccer · Leo", "LOCATION:Field 3", "END:VEVENT",
        "BEGIN:VEVENT", "UID:bday", "DTSTART;VALUE=DATE:" .. date(today + 9), "RRULE:FREQ=YEARLY", "SUMMARY:Grandma's birthday", "END:VEVENT",
        "END:VCALENDAR", "",
    }
    return table.concat(lines, "\r\n")
end

return function(T)
    local path = CalendarScreen.configPath()
    os.remove(path)
    local toronto = Tz.zone("America/Toronto")
    local today = Agenda.today(toronto, os.time())
    local online = true
    local asked = {}
    CalendarScreen.no_auto_refresh = true
    CalendarScreen.transport = function(req)
        table.insert(asked, req.url)
        if not online then return nil, "timeout" end
        if req.url:find("family", 1, true) then return 200, ics(today) end
        return 200, "<!doctype html><html><body>Sign in</body></html>"
    end
    local function rowsText()
        local out = {}
        for _i, r in ipairs(T.current:rows()) do table.insert(out, r.heading or (r.time .. " " .. r.title)) end
        return table.concat(out, " | ")
    end
    local function has(text) return rowsText():find(text, 1, true) ~= nil end

    return {
        function() T:open("calendar") end,
        function()
            T:check("no calendars: setup shown", #T.current.cfg.calendars == 0)
            T:check("template written", io.open(path) ~= nil, path)
            T:shot("calendar-setup")
        end,
        function()
            local fh = io.open(path, "a")
            fh:write("\nFamily = https://example.com/family.ics\nSchool = webcal://example.com/school.ics\nzone = America/Toronto\n")
            fh:close()
            T.current:load()
            T.current:doRefresh()
        end,
        function()
            T:check("both calendars asked", #asked == 2, table.concat(asked, " "))
            T:check("webcal turned into https", asked[2] == "https://example.com/school.ics", asked[2])
            T:check("family downloaded", T.current.state.status.Family.ok == true)
            T:check("web page refused, named in the prompt", T.current:promptText():find("School: that address is a web page", 1, true) ~= nil, T.current:promptText())
            T:check("today: pizza day, swim, interviews", has("Pizza day") and has("Swim class") and has("interviews"), rowsText())
            T:check("today: no dentist", not has("Dentist"), rowsText())
            T:shot("calendar-today-error")
        end,
        function()
            local fh = io.open(path, "w")
            fh:write(Agenda.CONFIG_TEMPLATE .. "\nFamily = https://example.com/family.ics\nzone = America/Toronto\n")
            fh:close()
            T.current:load()
            T.current:doRefresh()
        end,
        function()
            T:check("no error once the bad calendar is gone", T.current:firstError() == nil, T.current:firstError())
            T:shot("calendar-today")
            T.current:onChoose(2)
        end,
        function()
            T:check("tomorrow: dentist with location", has("10:00 Dentist, Mia"), rowsText())
            T:shot("calendar-tomorrow")
            T.current:onChoose(3)
        end,
        function()
            T:check("7 days: cottage shown until its last day", has("Cottage weekend"), rowsText())
            T:check("7 days: soccer", has("Soccer"), rowsText())
            T:shot("calendar-week")
            T.current:onChoose(4)
        end,
        function()
            T:check("30 days: birthday", has("Grandma's birthday"), rowsText())
            T:check("30 days: more than one page", (T.current.page_count or 1) > 1, T.current.page_count)
            T:shot("calendar-month")
            T.current:onTapMain(0, 0)
        end,
        function()
            T:check("tap turns the page", T.current.page == 2, T.current.page)
            T:shot("calendar-month-page2")
            online = false
            T.current:onChoose(1)
            T.current:doRefresh()
        end,
        function()
            T:check("offline: events kept", has("Swim class"), rowsText())
            T:check("offline: error shown", T.current:promptText():find("couldn't connect", 1, true) ~= nil, T.current:promptText())
            T:shot("calendar-offline")
            -- The config stays for the Top 3 suite, which lists today's events.
            CalendarScreen.transport, CalendarScreen.no_auto_refresh = nil, nil
        end,
    }
end
