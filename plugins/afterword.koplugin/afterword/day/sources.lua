--[[--
What the day apps read from each other, never touching the network: calendar events from the
offline copy, the Top 3 list as it stands today, and the books on the planner's "now" shelf.
--]]

local DocSettings = require("docsettings")
local lfs = require("libs/libkoreader-lfs")
local Agenda = require("afterword/day/agenda")
local Feeds = require("afterword/day/feeds")
local Model = require("afterword/planner/model")
local Store = require("afterword/store")
local Top3 = require("afterword/day/top3")
local Tz = require("afterword/day/tz")

local Sources = {}

local function configPath()
    return require("afterword/day/calendar_screen").configPath()
end

-- Rows { time, title } for today (offset 0) or tomorrow (1); empty without a calendar.
function Sources.events(offset)
    local ok, rows = pcall(function()
        local path = configPath()
        if lfs.attributes(path, "mode") ~= "file" then return {} end
        local st, cfg = Feeds.load({ config_path = path, dir = Store.dir() .. "/calendars", store = Store.open("calendar") })
        if #cfg.calendars == 0 then return {} end
        local home = Tz.zone(st.zone or "UTC") or Tz.zone("UTC")
        local day = Agenda.today(home, Agenda.nowUtc(home)) + (offset or 0)
        local twelve = G_reader_settings:isTrue("twelve_hour_clock")
        local out = {}
        local groups = Agenda.group(st.items or {}, day, day + 1, home)
        for _i, o in ipairs(groups[1] and groups[1].items or {}) do
            table.insert(out, { time = Agenda.timeText(o, day, home, twelve), title = o.title or "" })
        end
        return out
    end)
    return ok and rows or {}
end

-- The Top 3 list as it would show today: a copy, moved to today if it was made earlier.
function Sources.top3(today)
    local saved = Store.open("top3"):readSetting("state")
    if not saved then return nil end
    local copy = { day = saved.day, history = {}, items = {} }
    for i, it in ipairs(saved.items or {}) do
        copy.items[i] = { text = it.text, done = it.done, carried = it.carried }
    end
    copy = Top3.normalize(copy, today)
    Top3.roll(copy, today)
    return copy
end

-- The planner's "now" books: { title, percent, daily, target }.
function Sources.reading(now)
    local out = {}
    for path, s in pairs(Store.open("planner"):readSetting("books") or {}) do
        if s.shelf == "now" and lfs.attributes(path, "mode") == "file" then
            local percent = 0
            if DocSettings:hasSidecarFile(path) then
                percent = DocSettings:open(path):readSetting("percent_finished") or 0
            end
            local e = { pages = s.pages, percent = percent, spp = s.spp, target = s.target }
            local daily = (s.target and s.target >= now) and Model.dailySeconds(e, now) or nil
            table.insert(out, { title = s.title or path:match("([^/]+)$"), percent = percent, daily = daily, target = s.target })
        end
    end
    return out
end

return Sources
