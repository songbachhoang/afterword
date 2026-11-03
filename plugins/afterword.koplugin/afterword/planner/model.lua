--[[--
Reading planner rules, with no KOReader dependencies (tested in plain LuaJIT).

A book entry: { path, title, authors, shelf, added, target, percent, pages, spp, status }
  shelf    "now" | "next" | "someday" | "letgo" | "done"
  target   end of the day (epoch seconds) the reader wants to finish by, or nil
  percent  0..1 read so far; pages  page count; spp  seconds per page at this reader's pace
--]]

local Model = {}

Model.SHELVES = { "now", "next", "someday", "letgo", "done" }
Model.NOW_LIMIT = 3
Model.DEFAULT_SPP = 60        -- seconds per page before KOReader has any reading history
local DAY = 86400

-- Where a book first found on the device goes.
function Model.initialShelf(info)
    local percent = info.percent or 0
    if info.status == "complete" or percent >= 0.995 then return "done" end
    if info.status == "abandoned" then return "letgo" end
    if info.from_inbox or percent > 0 then return "next" end
    return "someday"
end

function Model.secondsLeft(e)
    if not e.pages or e.pages <= 0 then return nil end
    local pages_left = math.max(0, e.pages * (1 - (e.percent or 0)))
    return pages_left * (e.spp or Model.DEFAULT_SPP)
end

local function startOfDay(t)
    local d = os.date("*t", t)
    return os.time{ year = d.year, month = d.month, day = d.day, hour = 0, min = 0, sec = 0 }
end

local function endOfDay(t)
    local d = os.date("*t", t)
    return os.time{ year = d.year, month = d.month, day = d.day, hour = 23, min = 59, sec = 59 }
end

-- Reading days left until the target, counting today; at least 1.
function Model.daysUntil(target, now)
    return math.max(1, math.floor((target - startOfDay(now)) / DAY) + 1)
end

-- Seconds a day needed to finish by the target, or nil without a target or page count.
function Model.dailySeconds(e, now)
    if not e.target then return nil end
    local left = Model.secondsLeft(e)
    if not left then return nil end
    return left / Model.daysUntil(e.target, now)
end

function Model.formatDuration(sec)
    if not sec then return nil end
    local minutes = math.floor(sec / 60 + 0.5)
    if minutes < 1 then return "<1 min" end
    if minutes < 60 then return minutes .. " min" end
    local h, m = math.floor(minutes / 60), minutes % 60
    if m == 0 then return h .. "h" end
    return string.format("%dh %02dm", h, m)
end

function Model.formatDate(t)
    return os.date("%b %d", t):lower():gsub(" 0", " ")
end

-- Tonight's plan: total minutes for "now" books with targets, and the one to start with.
function Model.tonight(entries, now)
    local total, best, best_daily = 0, nil, -1
    for _, e in ipairs(entries) do
        if e.shelf == "now" then
            local daily = Model.dailySeconds(e, now)
            if daily then
                total = total + daily
                if daily > best_daily then best, best_daily = e, daily end
            elseif not best and Model.secondsLeft(e) then
                best = e
            end
        end
    end
    if not best then
        for _, e in ipairs(entries) do
            if e.shelf == "now" then best = e break end
        end
    end
    return { seconds = (total > 0) and total or nil, book = best }
end

function Model.countShelf(entries, shelf)
    local n = 0
    for _, e in ipairs(entries) do if e.shelf == shelf then n = n + 1 end end
    return n
end

-- Moves e to shelf. Returns false and a reason when "now" is full.
function Model.move(entries, e, shelf)
    if shelf == "now" and e.shelf ~= "now" and Model.countShelf(entries, "now") >= Model.NOW_LIMIT then
        return false, "now_full"
    end
    e.shelf = shelf
    if shelf ~= "now" then e.target = nil end
    return true
end

-- Target choices that need no date typing: label and end-of-day time.
function Model.targetPresets(now)
    local d = os.date("*t", now)
    local days_to_sunday = (8 - d.wday) % 7          -- wday: 1 = Sunday
    local presets = {
        { label = "this week", time = endOfDay(now + days_to_sunday * DAY) },
        { label = "in 2 weeks", time = endOfDay(now + 14 * DAY) },
        { label = "end of month", time = endOfDay(os.time{ year = d.year, month = d.month + 1, day = 0, hour = 12 }) },
        { label = "end of next month", time = endOfDay(os.time{ year = d.year, month = d.month + 2, day = 0, hour = 12 }) },
    }
    return presets
end

-- The wake-up nudge: one line about the "now" book with a target that needs the most time
-- per day, or nil when no book has a target. books: { title, target, seconds_left }.
Model.NUDGE_HEAVY = 60 * 60     -- more than an hour a day suggests moving the date
function Model.nudge(books, now)
    local pick, pick_daily
    for _, b in ipairs(books) do
        if b.target and b.seconds_left and b.seconds_left > 0 then
            local daily = (b.target < now) and math.huge or b.seconds_left / Model.daysUntil(b.target, now)
            if not pick or daily > pick_daily then pick, pick_daily = b, daily end
        end
    end
    if not pick then return nil end
    local date = Model.formatDate(pick.target)
    if pick.target < now then
        return string.format("Missed %s for %s · pick a new date in the planner", date, pick.title)
    elseif pick_daily > Model.NUDGE_HEAVY then
        return string.format("%s needs %s a day to finish by %s · maybe move the date", pick.title,
            Model.formatDuration(pick_daily), date)
    end
    return string.format("Tonight: %s of %s → done by %s", Model.formatDuration(pick_daily), pick.title, date)
end

-- The Kobo's clock resets to 2012 when its battery runs flat; dates would be nonsense.
function Model.clockLooksWrong(now)
    return os.date("*t", now).year < 2024
end

-- Shelf order: "now" by nearest target, "next" newest first, the rest by title.
function Model.sorted(entries, shelf)
    local list = {}
    for _, e in ipairs(entries) do if e.shelf == shelf then table.insert(list, e) end end
    table.sort(list, function(a, b)
        if shelf == "now" then
            local ta, tb = a.target or math.huge, b.target or math.huge
            if ta ~= tb then return ta < tb end
        elseif shelf == "next" then
            if (a.added or 0) ~= (b.added or 0) then return (a.added or 0) > (b.added or 0) end
        end
        return (a.title or ""):lower() < (b.title or ""):lower()
    end)
    return list
end

-- A readable title and author from a file name such as
-- "(Series) Author Name - Book Title_ Subtitle-Publisher (2014).epub".
function Model.titleFromFilename(name)
    local base = name:gsub("^.*/", ""):gsub("%.[^%.]+$", "")
    base = base:gsub("^%b() *", "")
    local author, title = base:match("^(.-) %- (.+)$")
    title = title or base
    title = title:gsub("%-[^%-]-%(%d%d%d%d%)$", ""):gsub(" *%(%d%d%d%d%)$", "")
    title = title:gsub("_ .*$", ""):gsub("_", " ")
    title = title:gsub("^%s+", ""):gsub("%s+$", "")
    return title, author
end

return Model
