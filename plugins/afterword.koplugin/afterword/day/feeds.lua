--[[--
The family calendar's downloads and offline copy. No KOReader dependencies: the screen passes
a context, so the same code runs in plain LuaJIT tests with a fake web server and store.

ctx = {
  config_path   the afterword-calendars.txt file
  dir           folder for the downloaded .ics files
  store         a LuaSettings-like object (readSetting, saveSetting, flush)
  transport     afterword/net/http: transport{ url } -> status, body
}

The store keeps, under "calendar":
  zone      home time-zone name
  status    { name = { ok, error, at, events } } per calendar (at: the device clock, os.time())
  window    { from, to } days the saved occurrences cover
  items     occurrences in that window (see Ical.expand)
  config    the config text they were made from (a change means expanding again)
--]]

local Agenda = require("afterword/day/agenda")
local Ical = require("afterword/day/ical")
local Tz = require("afterword/day/tz")

local Feeds = {}

Feeds.AHEAD = 62      -- days of occurrences saved after today
Feeds.MIN_AHEAD = 31  -- expand again once fewer than this many days are saved

local function readFile(path)
    local fh = io.open(path, "rb")
    if not fh then return nil end
    local s = fh:read("*a")
    fh:close()
    return s
end

local function writeFile(path, s)
    local fh = io.open(path, "wb")
    if not fh then return false end
    fh:write(s)
    fh:close()
    return true
end

-- The config; writes the commented template the first time so it is there to fill in.
-- Returns parsed config, raw text, and true when the template was just created.
function Feeds.config(ctx)
    local text = readFile(ctx.config_path)
    local created = false
    if not text then
        created = writeFile(ctx.config_path, Agenda.CONFIG_TEMPLATE)
        text = ""
    end
    return Agenda.parseConfig(text), text, created
end

-- A file name for a calendar's offline copy.
function Feeds.fileFor(ctx, name)
    local slug = name:lower():gsub("[^%w]+", "-"):gsub("^-+", ""):gsub("-+$", "")
    if slug == "" then slug = "calendar" end
    return ctx.dir .. "/" .. slug .. ".ics"
end

local function state(ctx)
    return ctx.store:readSetting("calendar") or {}
end

local function save(ctx, st)
    ctx.store:saveSetting("calendar", st)
    ctx.store:flush()
end

-- Parses every saved .ics file and expands the window starting at `today` - 1.
local function expand(ctx, cfg, text, st, now_utc)
    local cals = {}
    for _i, c in ipairs(cfg.calendars) do
        local body = readFile(Feeds.fileFor(ctx, c.name))
        if body then
            local ok, cal = pcall(Ical.parse, body)
            if ok then
                cal.label = c.name
                table.insert(cals, cal)
                st.status = st.status or {}
                st.status[c.name] = st.status[c.name] or {}
                st.status[c.name].events = #cal.events
            end
        end
    end
    local zone_name = cfg.zone
    if not zone_name then
        for _i, cal in ipairs(cals) do
            if cal.zone then zone_name = cal.zone_name break end
        end
    end
    st.zone = zone_name or "UTC"
    local home = Tz.zone(st.zone)
    local today = Agenda.today(home, now_utc or Agenda.nowUtc(home))
    local from, to = today - 1, today + Feeds.AHEAD
    st.items = Ical.expand(cals, Tz.toUtc(home, from * 86400), Tz.toUtc(home, to * 86400), home)
    st.window = { from = from, to = to }
    st.config = text
    save(ctx, st)
    return st
end

-- Downloads every calendar in the config, keeps the copy that worked last for any that
-- fails, and expands the result. Returns the saved state.
function Feeds.refresh(ctx, now_utc)
    local cfg, text = Feeds.config(ctx)
    local st = state(ctx)
    local old = st.status or {}
    st.status = {}
    for _i, c in ipairs(cfg.calendars) do
        local code, body = ctx.transport{ url = c.url, headers = { ["Accept"] = "text/calendar" } }
        local problem
        if code then
            problem = Agenda.checkBody(code, body)
        else
            problem = "couldn't connect · " .. tostring(body)
        end
        local prev = old[c.name] or {}
        if problem then
            st.status[c.name] = { ok = false, error = problem, at = prev.at }
        elseif writeFile(Feeds.fileFor(ctx, c.name), body) then
            st.status[c.name] = { ok = true, at = now_utc or os.time() }
        else
            st.status[c.name] = { ok = false, error = "couldn't save the offline copy", at = prev.at }
        end
    end
    return expand(ctx, cfg, text, st, now_utc), cfg
end

-- The saved state, expanded again first when the config changed or too few days are left.
-- Never touches the network.
function Feeds.load(ctx, now_utc)
    local cfg, text, created = Feeds.config(ctx)
    local st = state(ctx)
    local home = Tz.zone(st.zone or cfg.zone or "UTC") or Tz.zone("UTC")
    local today = Agenda.today(home, now_utc or Agenda.nowUtc(home))
    local stale = not st.window or st.config ~= text or today + Feeds.MIN_AHEAD > st.window.to or today - 1 < st.window.from
    if stale and #cfg.calendars > 0 then st = expand(ctx, cfg, text, st, now_utc) end
    return st, cfg, created
end

-- Oldest successful download among the configured calendars, or nil if one never worked.
function Feeds.oldest(st, cfg)
    local oldest
    for _i, c in ipairs(cfg.calendars) do
        local s = st.status and st.status[c.name]
        if not s or not s.at then return nil end
        oldest = math.min(oldest or s.at, s.at)
    end
    return oldest
end

return Feeds
