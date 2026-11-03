-- luacheck: no max line length
-- Reading planner rules: shelves, time left, daily minutes, target dates, file-name titles.
-- Usage: luajit tests/test_planner.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local Model = require("afterword/planner/model")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-46s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end

-- Fixed "now": Wednesday 2026-11-04, 20:00 local time.
local now = os.time{ year = 2026, month = 11, day = 4, hour = 20 }

check("new unread book -> someday", Model.initialShelf{ percent = 0 }, "someday")
check("half-read book -> next", Model.initialShelf{ percent = 0.4 }, "next")
check("inbox arrival -> next", Model.initialShelf{ from_inbox = true }, "next")
check("finished book -> done", Model.initialShelf{ percent = 1 }, "done")
check("marked complete -> done", Model.initialShelf{ percent = 0.2, status = "complete" }, "done")
check("abandoned -> letgo", Model.initialShelf{ status = "abandoned" }, "letgo")

local book = { pages = 400, percent = 0.25, spp = 72 }      -- 300 pages left at 72 s/page
check("seconds left", Model.secondsLeft(book), 21600)
check("no page count -> unknown", Model.secondsLeft{ percent = 0.5 }, nil)
check("format 6 hours", Model.formatDuration(21600), "6h")
check("format 3h 10m", Model.formatDuration(11400), "3h 10m")
check("format 22 min", Model.formatDuration(1320), "22 min")
check("format under a minute", Model.formatDuration(20), "<1 min")

local nov30 = os.time{ year = 2026, month = 11, day = 30, hour = 23, min = 59, sec = 59 }
check("days until Nov 30, counting today", Model.daysUntil(nov30, now), 27)
check("target today is 1 day", Model.daysUntil(os.time{ year = 2026, month = 11, day = 4, hour = 23 }, now), 1)
check("past target still 1 day", Model.daysUntil(os.time{ year = 2026, month = 11, day = 1 }, now), 1)
book.target = nov30
check("daily minutes to finish by Nov 30", Model.formatDuration(Model.dailySeconds(book, now)), "13 min")

local presets = Model.targetPresets(now)
check("preset: this week ends Sunday Nov 8", Model.formatDate(presets[1].time), "nov 8")
check("preset: in 2 weeks", Model.formatDate(presets[2].time), "nov 18")
check("preset: end of month", Model.formatDate(presets[3].time), "nov 30")
check("preset: end of next month", Model.formatDate(presets[4].time), "dec 31")
check("presets end at 23:59:59", os.date("%H:%M:%S", presets[3].time), "23:59:59")

local entries = {
    { title = "A", shelf = "now", pages = 100, percent = 0, spp = 60, target = nov30 },
    { title = "B", shelf = "now", pages = 300, percent = 0, spp = 60, target = nov30 },
    { title = "C", shelf = "now" },
    { title = "D", shelf = "next", added = 5 },
    { title = "E", shelf = "next", added = 9 },
}
local plan = Model.tonight(entries, now)
check("tonight: starts with the biggest daily need", plan.book.title, "B")
check("tonight: total of daily minutes", Model.formatDuration(plan.seconds), "15 min")
local ok, why = Model.move(entries, entries[4], "now")
check("now holds at most 3", tostring(ok) .. "/" .. tostring(why), "false/now_full")
Model.move(entries, entries[1], "next")
check("moving out of now clears the target", entries[1].target, nil)
check("then a book fits in now", (Model.move(entries, entries[4], "now")), true)
check("next shelf: newest first", Model.sorted(entries, "next")[1].title, "E")
check("clock in 2012 looks wrong", Model.clockLooksWrong(os.time{ year = 2012, month = 5, day = 24 }), true)
check("clock in 2026 is fine", Model.clockLooksWrong(now), false)

local t, a = Model.titleFromFilename("(Collins Business Essentials) Geoffrey A. Moore - Crossing the Chasm, 3rd Edition_ Marketing and Selling Disruptive Products to Mainstream Customers-HarperCollins (2014).epub")
check("file name: title", t, "Crossing the Chasm, 3rd Edition")
check("file name: author", a, "Geoffrey A. Moore")
t, a = Model.titleFromFilename("/books/The Three-Body Problem.epub")
check("plain file name: title", t, "The Three-Body Problem")
check("plain file name: no author", a, nil)

-- Wake-up nudge
local on_track = { title = "Three-Body", target = nov30, seconds_left = 27 * 25 * 60 }      -- 25 min/day
local heavy = { title = "Dune", target = os.time{ year = 2026, month = 11, day = 6, hour = 23 }, seconds_left = 3 * 3600 * 3 }
local missed = { title = "Old", target = os.time{ year = 2026, month = 11, day = 1, hour = 23 }, seconds_left = 600 }
check("nudge: on track", Model.nudge({ on_track }, now), "Tonight: 25 min of Three-Body → done by nov 30")
check("nudge: needs too much a day", Model.nudge({ on_track, heavy }, now),
    "Dune needs 3h a day to finish by nov 6 · maybe move the date")
check("nudge: missed date comes first", Model.nudge({ on_track, heavy, missed }, now),
    "Missed nov 1 for Old · pick a new date in the planner")
check("nudge: nothing without targets", Model.nudge({ { title = "X", seconds_left = 100 } }, now), nil)
check("nudge: finished books don't nag", Model.nudge({ { title = "X", target = nov30, seconds_left = 0 } }, now), nil)

print(failed == 0 and "planner: ok" or ("planner: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
