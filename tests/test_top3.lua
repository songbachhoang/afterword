-- Top 3 today: slots, finishing, carrying unfinished items to the next day, weekly count.
-- Usage: luajit tests/test_top3.lua
package.path = (arg[0]:match("(.*/)") or "./") .. "../plugins/afterword.koplugin/?.lua;" .. package.path
local Top3 = require("afterword/day/top3")
local Tz = require("afterword/day/tz")

local failed = 0
local function check(name, got, want)
    local ok = got == want
    if not ok then failed = failed + 1 end
    print(string.format("%-52s %s", name, ok and "ok" or ("FAIL: got " .. tostring(got) .. ", want " .. tostring(want))))
end

local mon = Tz.dayOf(2026, 11, 16)
local s = Top3.new(mon)
check("three empty slots", Top3.filledCount(s), 0)
Top3.set(s, 1, "  Call   the plumber ")
Top3.set(s, 2, "Run 5 km")
Top3.set(s, 3, "Finish chapter 4")
check("spaces tidied", s.items[1].text, "Call the plumber")
check("three filled", Top3.filledCount(s), 3)
check("toggle done", Top3.toggle(s, 2) and s.items[2].done, true)
check("one done", Top3.doneCount(s), 1)
check("toggle back", Top3.toggle(s, 2) and s.items[2].done, nil)
Top3.toggle(s, 2)
check("empty slot can't be done", Top3.toggle(Top3.new(mon), 1), false)
Top3.set(s, 1, "Call the plumber")
check("same text keeps the item", s.items[1].text, "Call the plumber")
Top3.set(s, 2, "Run 10 km")
check("new text is a new, unfinished item", s.items[2].done, nil)
Top3.toggle(s, 2)

check("same day: nothing carried", Top3.roll(s, mon), 0)
-- Tuesday: two unfinished items carry over, the finished one is cleared.
local carried = Top3.roll(s, mon + 1)
check("next day: two carried", carried, 2)
check("carried item marked", s.items[1].carried, true)
check("finished item cleared", s.items[2].text, "")
check("slot order kept", s.items[3].text, "Finish chapter 4")
check("monday's count kept", s.history[mon], 1)

-- Tuesday: all three done.
Top3.set(s, 2, "Groceries")
Top3.toggle(s, 1) Top3.toggle(s, 2) Top3.toggle(s, 3)
check("streak counts a full today", Top3.streak(s, mon + 1), 1)
-- Skip Wednesday (no Kobo), open on Thursday.
check("after a gap: nothing to carry", Top3.roll(s, mon + 3), 0)
check("all slots empty", Top3.filledCount(s), 0)
check("tuesday recorded", s.history[mon + 1], 3)
check("an unused day isn't recorded", s.history[mon + 2], nil)
check("streak broken by the gap", Top3.streak(s, mon + 3), 0)
check("week: 1 + 3 done", Top3.weekDone(s, mon + 3), 4)
check("week: monday drops off after 7 days", Top3.weekDone(s, mon + 7), 3)

-- Clock went backwards (flat battery shows 2012): start over without losing history.
Top3.set(s, 1, "Something")
check("clock backwards: nothing carried", Top3.roll(s, Tz.dayOf(2012, 1, 1)), 0)
check("clock backwards: items kept", s.items[1].text, "Something")

-- Old history is trimmed.
s = Top3.new(mon)
s.history[mon - 40] = 2
s.history[mon - 3] = 2
Top3.roll(s, mon + 1)
check("history older than 4 weeks trimmed", s.history[mon - 40], nil)
check("recent history kept", s.history[mon - 3], 2)

-- Damaged or old saves.
check("nothing saved: fresh list", Top3.filledCount(Top3.normalize(nil, mon)), 0)
local odd = Top3.normalize({ items = { { text = "A" }, "junk" } }, mon)
check("damaged save repaired", odd.items[2].text .. "|" .. odd.items[3].text .. "|" .. odd.day, "||" .. mon)
check("good item kept", odd.items[1].text, "A")

print(failed == 0 and "top3: ok" or ("top3: " .. failed .. " failed"))
if failed > 0 then os.exit(1) end
