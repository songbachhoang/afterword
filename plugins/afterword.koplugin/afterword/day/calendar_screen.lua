-- luacheck: no max line length
--[[--
The family calendar: what's on today, tomorrow, the next 7 or 30 days, from iCal feeds listed
in afterword-calendars.txt at the top of the Kobo's drive. Works offline from the last copy.
--]]

local DataStorage = require("datastorage")
local Device = require("device")
local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local T = require("ffi/util").template
local Agenda = require("afterword/day/agenda")
local BaseScreen = require("afterword/ui/screen")
local Feeds = require("afterword/day/feeds")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")
local Tz = require("afterword/day/tz")
local lfs = require("libs/libkoreader-lfs")

Agenda.tr = _

local AUTO_REFRESH_AFTER = 30 * 60   -- seconds; only when Wi-Fi is already connected

local CalendarScreen = BaseScreen:extend{
    name = "afterword_calendar",
    app_title = "afterword · calendar",
    results_count = false,
}

function CalendarScreen.configPath()
    local custom = os.getenv("AFTERWORD_CALENDAR_CONFIG")
    if custom then return custom end
    local base = Device:isKobo() and "/mnt/onboard" or DataStorage:getDataDir()
    return base .. "/" .. Agenda.CONFIG_NAME
end

function CalendarScreen:setup()
    self.store = Store.open("calendar")
    local dir = Store.dir() .. "/calendars"
    if lfs.attributes(dir, "mode") ~= "directory" then lfs.mkdir(dir) end
    self.ctx = {
        config_path = CalendarScreen.configPath(),
        dir = dir,
        store = self.store,
        transport = self.transport or require("afterword/net/http"),
    }
    self.view = self.store:readSetting("view") or "today"
    self.page = 1
    self:load()
end

function CalendarScreen:load()
    self.state, self.cfg, self.created = Feeds.load(self.ctx)
    self.home = Tz.zone(self.state.zone or self.cfg.zone or "UTC") or Tz.zone("UTC")
    self:updateChips()
end

function CalendarScreen:updateChips()
    self.results = {}
    for i, v in ipairs(Agenda.VIEWS) do
        table.insert(self.results, { id = v, label = _(Agenda.LABEL[v]) })
        if v == self.view then self.cursor = i end
    end
end

function CalendarScreen:now()
    return Agenda.nowUtc(self.home)
end

function CalendarScreen:today()
    return Agenda.today(self.home, self:now())
end

---------------------------------------------------------------------------
-- Prompt
---------------------------------------------------------------------------
function CalendarScreen:firstError()
    for _i, c in ipairs(self.cfg.calendars) do
        local s = self.state.status and self.state.status[c.name]
        if s and s.error then return c.name .. ": " .. s.error end
    end
    return nil
end

function CalendarScreen:promptText()
    if self.note then return self.note end
    if Agenda.clockLooksWrong() then return _(Agenda.CLOCK_WARNING) end
    if self.cfg.problems[1] then return Agenda.CONFIG_NAME .. " " .. self.cfg.problems[1] end
    if #self.cfg.calendars == 0 then return _("add a calendar · tap refresh to use your phone") end
    local err = self:firstError()
    if err then return err end
    local now, today = self:now(), self:today()
    local left = 0
    for _i, o in ipairs(self.state.items or {}) do
        if o.day == today and not o.all_day and o.stop > now then
            left = left + 1
            local soon = Agenda.soonText(o, now)
            if soon then return soon .. " · " .. (o.title or "") end
        end
    end
    if left == 0 then return _("nothing else today") end
    if left == 1 then return _("1 more event today") end
    return T(_("%1 more events today"), left)
end

function CalendarScreen:promptRight()
    if #self.cfg.calendars == 0 then return nil end
    local at = Feeds.oldest(self.state, self.cfg)
    return Agenda.ageText(at and math.max(0, os.time() - at))
end

---------------------------------------------------------------------------
-- Agenda
---------------------------------------------------------------------------
function CalendarScreen:mainTitle()
    local today = self:today()
    local from, to = Agenda.window(self.view, today)
    if to - from == 1 then return Agenda.dayLabel(from, today) end
    return Agenda.dateText(from) .. " – " .. Agenda.dateText(to - 1)
end

function CalendarScreen:resultsTitle()
    return _("show")
end

function CalendarScreen:mainRight()
    if #self.cfg.calendars == 0 then return nil end
    self:pages()
    if self.page_count > 1 then return self.page .. " / " .. self.page_count end
    return nil
end

-- Rows for the current view: day headings and events.
function CalendarScreen:rows()
    local today = self:today()
    local from, to = Agenda.window(self.view, today)
    local twelve = G_reader_settings:isTrue("twelve_hour_clock")
    local many = #self.cfg.calendars > 1
    local rows = {}
    for _i, g in ipairs(Agenda.group(self.state.items or {}, from, to, self.home)) do
        table.insert(rows, { heading = Agenda.dayLabel(g.day, today) })
        for _j, o in ipairs(g.items) do
            local sub = {}
            if o.location and o.location ~= "" then table.insert(sub, (o.location:gsub("\n", ", "))) end
            if many and o.calendar then table.insert(sub, o.calendar) end
            table.insert(rows, { time = Agenda.timeText(o, g.day, self.home, twelve), title = o.title or "",
                                 sub = (#sub > 0) and table.concat(sub, " · ") or nil })
        end
    end
    return rows
end

function CalendarScreen:setupText()
    local path = self.ctx.config_path:gsub("^/mnt/onboard/", "")
    return _("Add your family's calendars from your phone: tap refresh, scan the code, and paste each calendar's secret iCal address.") .. "\n\n"
        .. _("Google Calendar: Settings → your calendar → Integrate calendar → \"Secret address in iCal format\". iCloud and Outlook calendars work too.") .. "\n\n"
        .. _("Or over USB: open") .. " " .. path .. " " .. _("at the top of the Kobo's drive and add a line:  Family = the address")
end

function CalendarScreen:paintText(bb, area, text, color)
    local m = self.m
    local y = area.y
    for _i, line in ipairs(Kit.wrap(m.f_body, text, area.w)) do
        if y + m.body_h > area.y + area.h then break end
        Kit.drawText(bb, area.x, y, m.f_body, line, color or Kit.BLACK, area.w)
        y = y + m.body_h
    end
end

function CalendarScreen:rowHeight(r)
    local m = self.m
    if r.heading then return m.small_h + m.pad + math.floor(m.pad / 2) end
    return m.body_h + (r.sub and m.small_h or 0) + m.pad
end

-- The agenda split into pages that fit the main panel; a page that starts mid-day repeats
-- that day's heading, and a heading never ends a page.
function CalendarScreen:pages()
    local rows = self:rows()
    local area_h = self.main.h
    local pages, page, used, heading = {}, {}, 0, nil
    for i, r in ipairs(rows) do
        local h = self:rowHeight(r)
        local need = (r.heading and rows[i + 1]) and (h + self:rowHeight(rows[i + 1])) or h
        if used + need > area_h and #page > 0 then
            table.insert(pages, page)
            page, used = {}, 0
            if not r.heading and heading then
                table.insert(page, heading)
                used = self:rowHeight(heading)
            end
        end
        if r.heading then heading = r end
        table.insert(page, r)
        used = used + h
    end
    if #page > 0 then table.insert(pages, page) end
    self.page_count = math.max(1, #pages)
    if self.page > self.page_count then self.page = 1 end
    return pages
end

function CalendarScreen:paintMain(bb, area)
    local m = self.m
    if #self.cfg.calendars == 0 then
        self:paintText(bb, area, self:setupText())
        return
    end
    local pages = self:pages()
    if #pages == 0 then
        local empty = (self.view == "today") and _("nothing on the calendar today")
            or (self.view == "tomorrow") and _("nothing on the calendar tomorrow")
            or _("nothing on the calendar")
        Kit.drawText(bb, area.x, area.y + m.pad, m.f_body, empty, Kit.DIM, area.w)
        return
    end
    local time_w = Kit.textWidth(m.f_body, "until wed ")
    local y = area.y
    for _i, r in ipairs(pages[self.page]) do
        if r.heading then
            Kit.drawText(bb, area.x, y, m.f_small, r.heading, Kit.DIM, area.w)
            bb:paintRect(area.x, y + m.small_h, area.w, m.bw, Kit.LIGHT)
        else
            Kit.drawText(bb, area.x, y, m.f_body, r.time, Kit.BLACK, time_w)
            Kit.drawText(bb, area.x + time_w, y, m.f_body, r.title, Kit.BLACK, area.w - time_w)
            if r.sub then
                Kit.drawText(bb, area.x + time_w, y + m.body_h, m.f_small, r.sub, Kit.DIM, area.w - time_w)
            end
        end
        y = y + self:rowHeight(r)
    end
end

---------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------
function CalendarScreen:doRefresh()
    local busy = InfoMessage:new{ text = _("Updating calendars…") }
    UIManager:show(busy)
    UIManager:forceRePaint()
    local ok, err = pcall(Feeds.refresh, self.ctx)
    UIManager:close(busy)
    self:load()
    if not ok then
        self.note = _("update failed") .. " · " .. tostring(err)
    else
        local failed = 0
        for _i, c in ipairs(self.cfg.calendars) do
            local s = self.state.status and self.state.status[c.name]
            if s and s.error then failed = failed + 1 end
        end
        self.note = (failed == 0) and _("calendars updated") or nil
    end
    self:refresh("status")
end

function CalendarScreen:refreshCalendars()
    if #self.cfg.calendars == 0 then
        self:setupFromPhone()
        return
    end
    NetworkMgr:runWhenOnline(function() self:doRefresh() end)
end

function CalendarScreen:onShown()
    if #self.cfg.calendars == 0 or self.no_auto_refresh then return end
    local at = Feeds.oldest(self.state, self.cfg)
    if (not at or os.time() - at > AUTO_REFRESH_AFTER) and NetworkMgr:isConnected() then
        UIManager:nextTick(function() self:doRefresh() end)
    end
end

function CalendarScreen:showSetup()
    UIManager:show(InfoMessage:new{ text = self:setupText() })
end

-- Phone setup (afterword/phone/) writes the calendar file; reload it when that screen closes.
function CalendarScreen:setupFromPhone()
    local screen = require("afterword/phone/screen"):new{
        form = require("afterword/phone/forms").calendar,
        on_close = function()
            self:load()
            self.note = nil
            self:refresh("all")
            if #self.cfg.calendars > 0 then NetworkMgr:runWhenOnline(function() self:doRefresh() end) end
        end,
    }
    UIManager:show(screen)
    return screen
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function CalendarScreen:hint()
    return _("CALENDAR"), { { id = "refresh", text = _("refresh") }, { id = "menu", text = _("menu") } }
end

function CalendarScreen:selectView(view)
    self.view, self.page, self.note = view, 1, nil
    self.store:saveSetting("view", view)
    self.store:flush()
    self:updateChips()
    self:refresh("select")
end

function CalendarScreen:onChoose(index)
    self:selectView(Agenda.VIEWS[index])
end

function CalendarScreen:onCursor()
    self.view, self.page = Agenda.VIEWS[self.cursor], 1
end

-- A tap on the agenda turns the page.
function CalendarScreen:onTapMain()
    if (self.page_count or 1) > 1 then
        self.page = self.page % self.page_count + 1
        self:refresh("select")
    end
end

function CalendarScreen:onHint(id)
    if id == "refresh" then
        self:refreshCalendars()
    elseif id == "menu" then
        self:onPrompt()
    end
end

function CalendarScreen:onPrompt()
    self:openMenu(_("Family calendar"), {
        { { text = _("Refresh now"), callback = function() self:refreshCalendars() end } },
        { { text = _("Add or change calendars from your phone"), callback = function() self:setupFromPhone() end } },
        { { text = _("How to add a calendar"), callback = function() self:showSetup() end } },
        { { text = _("Back to Afterword"), callback = function() self:onClose() end } },
    })
end

return CalendarScreen
