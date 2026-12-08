--[[--
What phone setup can set: each form lists its fields and saves what the phone sends.
afterword/phone/http.lua serves them; afterword/apps.lua names the form each app offers.

A form: { id, title, intro, button, required, fields(state), current(state), links(state),
save(values, state) -> ok, message, again }. `again` keeps the page open for a next step.
`state` lives as long as one setup session.
--]]

local Agenda = require("afterword/day/agenda")

local Forms = {}

local function trim(s)
    return ((s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function readFile(path)
    local fh = io.open(path, "rb")
    if not fh then return nil end
    local s = fh:read("*a")
    fh:close()
    return s
end

local function writeFile(path, text)
    local tmp = path .. ".tmp"
    local fh = io.open(tmp, "wb")
    if not fh then return false end
    fh:write(text)
    fh:close()
    return os.rename(tmp, path)
end

---------------------------------------------------------------------------
-- Family calendar
---------------------------------------------------------------------------
Forms.CALENDAR_ROWS = 4

-- The calendar file for these calendars ({ name, url }) and time zone, with the usual notes on top.
function Forms.calendarConfig(calendars, zone)
    local lines = { Agenda.CONFIG_TEMPLATE }
    for _i, c in ipairs(calendars) do table.insert(lines, c.name .. " = " .. c.url) end
    if zone and zone ~= "" then table.insert(lines, "zone = " .. zone) end
    return table.concat(lines, "\n") .. "\n"
end

-- What the phone sent, merged with the saved calendars: an empty address keeps the saved one,
-- and calendars past the rows the page shows are kept as they are.
-- Returns calendars, zone, or nil and a problem.
function Forms.mergeCalendars(values, saved)
    local old = {}
    for _i, c in ipairs(saved.calendars or {}) do old[c.name] = c.url end
    local out, used = {}, {}
    for i = 1, Forms.CALENDAR_ROWS do
        local name, url = trim(values["name" .. i]), trim(values["url" .. i])
        -- One line per calendar in the file: no line breaks, no "=" in names, no "#" to start.
        if (name .. url):find("%c") then return nil, string.format("Calendar %d: use one line, no line breaks.", i) end
        if name == "" and url ~= "" then
            return nil, string.format("Calendar %d needs a name, like Family or School.", i)
        elseif name ~= "" then
            if name:find("=", 1, true) or name:sub(1, 1) == "#" then
                return nil, string.format("%s: a name can't contain = or start with #.", name)
            end
            if name:lower() == "zone" then return nil, "Pick another name than zone." end
            if used[name] then return nil, string.format("%s is listed twice.", name) end
            if url == "" then url = old[name] end
            if not url then return nil, string.format("%s needs its secret iCal address.", name) end
            used[name] = true
            table.insert(out, { name = name, url = url })
        end
    end
    for i, c in ipairs(saved.calendars or {}) do
        if i > Forms.CALENDAR_ROWS and not used[c.name] then table.insert(out, c) end
    end
    if #out == 0 then return nil, "Add at least one calendar." end
    local zone = trim(values.zone)
    if zone:find("%c") then return nil, "Time zone: use one line, like America/Toronto." end
    return out, zone
end

function Forms.calendarPath()
    return require("afterword/day/calendar_screen").configPath()
end

Forms.calendar = {
    id = "calendar",
    title = "Family calendar",
    required = true,
    intro = "Paste each calendar's secret iCal address. Google: Settings → the calendar → Integrate "
        .. "calendar → Secret address in iCal format. iCloud: share as a public calendar. Outlook: "
        .. "Settings → Shared calendars → Publish a calendar → ICS link.",
    fields = function()
        local f = {}
        for i = 1, Forms.CALENDAR_ROWS do
            table.insert(f, { name = "name" .. i, label = "Calendar " .. i .. " name",
                placeholder = (i == 1) and "Family" or "" })
            table.insert(f, { name = "url" .. i, label = "Calendar " .. i .. " address", type = "password",
                placeholder = "https://calendar.google.com/…/basic.ics",
                hint = "Leave empty to keep the address already on the Kobo." })
        end
        table.insert(f, { name = "zone", label = "Time zone (optional)", placeholder = "America/Toronto",
            hint = "Only if times show an hour or more off." })
        return f
    end,
    current = function()
        local saved = Agenda.parseConfig(readFile(Forms.calendarPath()) or "")
        local out = { zone = saved.zone }
        for i, c in ipairs(saved.calendars) do
            if i <= Forms.CALENDAR_ROWS then out["name" .. i] = c.name end
        end
        return out
    end,
    save = function(values)
        local path = Forms.calendarPath()
        local saved = Agenda.parseConfig(readFile(path) or "")
        local calendars, zone = Forms.mergeCalendars(values, saved)
        if not calendars then return false, zone end
        local text = Forms.calendarConfig(calendars, zone)
        local check = Agenda.parseConfig(text)
        if #check.problems > 0 then return false, (check.problems[1]:gsub("^line %d+: ", "")) end
        if #check.calendars ~= #calendars then return false, "Those calendars didn't read back the same; nothing was saved." end
        if not writeFile(path, text) then return false, "Couldn't save on the Kobo. Is its storage full?" end
        return true, string.format("%d calendar%s saved. On the Kobo, open Family calendar and tap refresh.",
            #calendars, (#calendars == 1) and "" or "s")
    end,
}

---------------------------------------------------------------------------
-- Guess the link: Claude API key
---------------------------------------------------------------------------
function Forms.checkClaudeKey(key)
    key = (key or ""):gsub("%s", "")
    if key == "" then return nil, "Paste your key first." end
    if not key:match("^sk%-ant%-[%w%-_]+$") or #key < 30 then
        return nil, "That doesn't look like a Claude API key. They start with sk-ant-."
    end
    return key
end

Forms.claude = {
    id = "claude",
    title = "Claude API key",
    intro = "Guess the link can ask Claude to write new decks on any topic. Create a key at "
        .. "console.anthropic.com, with a low monthly spending limit. It is stored on the Kobo and "
        .. "only ever sent to Anthropic.",
    fields = function()
        return { { name = "key", label = "API key", type = "password", placeholder = "sk-ant-…" } }
    end,
    save = function(values)
        local key, err = Forms.checkClaudeKey(values.key)
        if not key then return false, err end
        local store = require("afterword/store").open("guess")
        store:saveSetting("api_key", key)
        store:flush()
        return true, "Key saved. In Guess the link, open the menu and pick New deck from Claude."
    end,
}

---------------------------------------------------------------------------
-- Reading planner: Dropbox inbox
---------------------------------------------------------------------------
local function planner()
    return require("afterword/store").open("planner"), require("afterword/planner/inbox")
end

Forms.dropbox = {
    id = "dropbox",
    title = "Dropbox inbox",
    intro = "Books you put in Afterword's Dropbox folder arrive on the Kobo's Next shelf.",
    fields = function()
        local store, Inbox = planner()
        if not Inbox.appKey(store) then
            return { { name = "app_key", label = "Dropbox app key",
                hint = "From dropbox.com/developers/apps (see docs/dropbox-setup.md). Send it, and this "
                    .. "page shows the Dropbox sign-in." } }
        end
        return { { name = "code", label = "Code from Dropbox", placeholder = "shown after you tap Allow",
            hint = "Dropbox shows a code after you tap Allow. Copy it, come back, and paste it here." } }
    end,
    links = function(state)
        local store, Inbox = planner()
        if not Inbox.appKey(store) then return {} end
        if not state.url then state.url, state.verifier = Inbox.client(store):startLink() end
        return { { text = "Sign in to Dropbox and tap Allow (opens in a new tab)", url = state.url } }
    end,
    save = function(values, state)
        local store, Inbox = planner()
        local key = trim(values.app_key)
        if key ~= "" then
            if not key:match("^[%w]+$") or #key < 8 then return false, "That doesn't look like a Dropbox app key." end
            local cfg = Inbox.config(store)
            if cfg.app_key ~= key then cfg.refresh_token = nil end   -- a link belongs to one app
            cfg.app_key = key
            Inbox.saveConfig(store, cfg)
            state.url, state.verifier = nil, nil
            return true, "App key saved. Now sign in to Dropbox below.", true
        end
        local code = (values.code or ""):gsub("%s", "")
        if code == "" or not state.verifier then return false, "Sign in to Dropbox first, then paste the code." end
        local token, err = Inbox.client(store):finishLink(code, state.verifier)
        if not token then
            state.url, state.verifier = nil, nil
            return false, (err == "bad_code")
                and "Dropbox didn't accept that code. Codes work once: sign in again with the new link."
                or "The Kobo couldn't reach Dropbox. Check its Wi-Fi and try again."
        end
        local cfg = Inbox.config(store)
        cfg.refresh_token = token
        Inbox.saveConfig(store, cfg)
        return true, "Dropbox is linked. Put books in Dropbox → Apps → your Afterword folder, then tap sync on the Kobo."
    end,
}

return Forms
