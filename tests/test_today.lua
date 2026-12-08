-- luacheck: no max line length
-- The Today sleep screen's page: sections, the evening switch to tomorrow, and the redraw key.
-- Usage: luajit tests/test_today.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local Today = require("afterword/day/today")
local Tz = require("afterword/day/tz")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-56s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end

local tue = Tz.dayOf(2026, 12, 8)
local target = os.time{ year = 2026, month = 12, day = 20, hour = 23 }
local function input(hour)
    return {
        day = tue, hour = hour,
        reading = {
            { title = "Atomic Habits", percent = 0.1 },
            { title = "The Three-Body Problem", percent = 0.37, daily = 24 * 60, target = target },
            { title = "A third book", percent = 0.5 },
        },
        top3 = { day = tue, items = { { text = "Call the plumber" }, { text = "Run 5 km", done = true }, { text = "" } } },
        today = { { time = "all day", title = "Pizza day" }, { time = "16:30", title = "Swim class" } },
        tomorrow = { { time = "10:00", title = "Dentist" } },
    }
end

local p = Today.build(input(9))
check("morning: today's label", p.label, "today · Tuesday")
check("morning: the date", p.date, "8 December")
check("three sections", #p.sections, 3)
check("reading first, book with a target on top", p.sections[1].rows[1].text, "The Three-Body Problem")
check("reading line", p.sections[1].rows[1].sub, "24 min today · 37% read · done by 20 dec")
check("at most two books", #p.sections[1].rows, 2)
check("top 3 counts what's done", p.sections[2].title, "top 3 · 1/2 done")
check("top 3 shows ticked items in the morning", p.sections[2].rows[2].box, "done")
check("today's events", p.sections[3].rows[2].text, "Swim class")

local e = Today.build(input(19))
check("evening: tomorrow's label", e.label, "tomorrow · Wednesday")
check("evening: tomorrow's date", e.date, "9 December")
check("evening: reading says tonight", e.sections[1].title, "tonight's reading")
check("evening: minutes tonight", e.sections[1].rows[1].sub:sub(1, 14), "24 min tonight")
check("evening: only unfinished items", #e.sections[2].rows, 1)
check("evening: they carry over", e.sections[2].title, "still to do · carries to tomorrow")
check("evening: tomorrow's events", e.sections[3].rows[1].text, "Dentist")

local all_done = input(20)
all_done.top3.items[1].done = true
local d = Today.build(all_done)
check("evening, all done: a heading with no rows", d.sections[2].title .. "|" .. #d.sections[2].rows, "top 3 · all done today|0")

local empty = Today.build{ day = tue, hour = 9 }
check("nothing planned: a hint instead", empty.empty ~= nil and #empty.sections, 0)
check("clock unset: says so", Today.build{ day = 0, hour = 9, clock_wrong = true }.empty, "the Kobo's clock is wrong · turn Wi-Fi on to set it")

local many = input(9)
for i = 1, 9 do table.insert(many.today, { time = "1" .. i .. ":00", title = "Event " .. i }) end
local m = Today.build(many)
check("long day: six events and a count", m.sections[3].rows[7].text, "+ 5 more")

-- The key changes only when something drawn changes.
check("same input, same key", Today.build(input(9)).key, p.key)
check("later the same morning, same key", Today.build(input(11)).key, p.key)
local ticked = input(9)
ticked.top3.items[1].done = true
check("ticking an item changes the key", Today.build(ticked).key ~= p.key, true)
check("evening changes the key", e.key ~= p.key, true)

print(failed == 0 and "today: ok" or ("today: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
