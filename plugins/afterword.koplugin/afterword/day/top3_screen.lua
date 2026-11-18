--[[--
Top 3 today: three things to get done today, ticked off on the Kobo. Unfinished ones carry
over to tomorrow. Today's family-calendar events show underneath when a calendar is set up.
--]]

local Geom = require("ui/geometry")
local _ = require("gettext")
local T = require("ffi/util").template
local Agenda = require("afterword/day/agenda")
local BaseScreen = require("afterword/ui/screen")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")
local Top3 = require("afterword/day/top3")

Agenda.tr = _

local Top3Screen = BaseScreen:extend{
    name = "afterword_top3",
    app_title = "afterword · top 3",
    results_count = false,
}

function Top3Screen:setup()
    self.store = Store.open("top3")
    self.slot = 1
    self:load()
end

function Top3Screen:load()
    self.today = Top3.localDay()
    self.state = Top3.normalize(self.store:readSetting("state"), self.today)
    local carried = Top3.roll(self.state, self.today)
    if carried > 0 then
        self.note = (carried == 1) and _("1 unfinished item carried over")
            or T(_("%1 unfinished items carried over"), carried)
    end
    self:save()
    self.events = self:todayEvents()
    self:updateActions()
end

function Top3Screen:save()
    self.store:saveSetting("state", self.state)
    self.store:flush()
end

-- Today's events from the calendar's offline copy (never downloads anything).
function Top3Screen:todayEvents()
    local ok, list = pcall(function()
        local CalendarScreen = require("afterword/day/calendar_screen")
        local Feeds = require("afterword/day/feeds")
        local Tz = require("afterword/day/tz")
        local lfs = require("libs/libkoreader-lfs")
        local path = CalendarScreen.configPath()
        if lfs.attributes(path, "mode") ~= "file" then return {} end
        local dir = Store.dir() .. "/calendars"
        local st, cfg = Feeds.load({ config_path = path, dir = dir, store = Store.open("calendar") })
        if #cfg.calendars == 0 then return {} end
        local home = Tz.zone(st.zone or "UTC") or Tz.zone("UTC")
        local today = Agenda.today(home, Agenda.nowUtc(home))
        local twelve = G_reader_settings:isTrue("twelve_hour_clock")
        local out = {}
        local groups = Agenda.group(st.items or {}, today, today + 1, home)
        for _i, o in ipairs(groups[1] and groups[1].items or {}) do
            table.insert(out, Agenda.timeText(o, today, home, twelve) .. "  " .. (o.title or ""))
        end
        return out
    end)
    return ok and list or {}
end

function Top3Screen:current()
    return self.state.items[self.slot]
end

function Top3Screen:updateActions()
    local it = self:current()
    self.results, self.cursor = {}, 1
    if it.text == "" then
        table.insert(self.results, { id = "write", label = _("write it") })
    else
        table.insert(self.results, { id = "toggle", label = it.done and _("not done") or _("done ✓") })
        table.insert(self.results, { id = "write", label = _("edit") })
        table.insert(self.results, { id = "clear", label = _("clear") })
    end
end

---------------------------------------------------------------------------
-- Painting
---------------------------------------------------------------------------
function Top3Screen:promptText()
    if self.note then return self.note end
    if Agenda.clockLooksWrong() then return _(Agenda.CLOCK_WARNING) end
    local filled = Top3.filledCount(self.state)
    if filled == 0 then return _("what would make today a good day? · tap a slot") end
    local done = Top3.doneCount(self.state)
    if done == Top3.SLOTS then return _("all three done · well done") end
    return T(_("%1 of %2 done"), done, filled)
end

function Top3Screen:promptRight()
    local week = Top3.weekDone(self.state, self.today)
    if week == 0 then return nil end
    return T(_("%1 this week"), week)
end

function Top3Screen:mainTitle()
    return Agenda.dayLabel(self.today, self.today)
end

function Top3Screen:mainRight()
    local streak = Top3.streak(self.state, self.today)
    if streak >= 2 then return T(_("%1 days in a row"), streak) end
    return nil
end

function Top3Screen:resultsTitle()
    return T(_("slot %1"), self.slot)
end

function Top3Screen:paintMain(bb, area)
    local m = self.m
    local events_h = 0
    if #self.events > 0 then
        events_h = m.pad + m.small_h + math.min(#self.events, 4) * m.small_h
    end
    local gap = m.pad
    local slot_h = math.floor((area.h - events_h - (Top3.SLOTS - 1) * gap) / Top3.SLOTS)
    local box = math.max(m.mm(7), m.body_h)
    self.slot_hits = {}
    for i = 1, Top3.SLOTS do
        local it = self.state.items[i]
        local y = area.y + (i - 1) * (slot_h + gap)
        local r = Geom:new{ x = area.x, y = y, w = area.w, h = slot_h }
        local on = i == self.slot
        bb:paintBorder(r.x, r.y, r.w, r.h, on and 3 * m.bw or m.bw, Kit.BLACK)
        -- Tick box
        local bx, by = r.x + 2 * m.pad, r.y + math.floor((r.h - box) / 2)
        if it.text ~= "" then
            if it.done then
                bb:paintRect(bx, by, box, box, Kit.BLACK)
                Kit.drawCentered(bb, bx + math.floor(box / 2), by + math.floor(box / 2), m.f_body, "✓", Kit.WHITE)
            else
                bb:paintBorder(bx, by, box, box, 2 * m.bw, Kit.BLACK)
            end
        else
            Kit.drawCentered(bb, bx + math.floor(box / 2), by + math.floor(box / 2), m.f_body, tostring(i), Kit.DIM)
        end
        -- Text, up to the lines that fit; a "from before" tag on carried items.
        local tx = bx + box + 2 * m.pad
        local tw = r.x + r.w - 2 * m.pad - tx
        local tag = it.carried and _("carried over") or nil
        if it.text == "" then
            Kit.drawText(bb, tx, r.y + math.floor((r.h - m.body_h) / 2), m.f_body, _("tap to write"), Kit.DIM, tw)
        else
            local lines = Kit.wrap(m.f_body, it.text, tw)
            local fit = math.max(1, math.floor((r.h - 2 * m.pad - (tag and m.small_h or 0)) / m.body_h))
            local shown = math.min(#lines, fit)
            local block = shown * m.body_h + (tag and m.small_h or 0)
            local ty = r.y + math.floor((r.h - block) / 2)
            for li = 1, shown do
                local line = lines[li]
                if li == shown and #lines > shown then line = line .. "…" end
                Kit.drawText(bb, tx, ty, m.f_body, line, it.done and Kit.DIM or Kit.BLACK, tw)
                if it.done then
                    bb:paintRect(tx, ty + math.floor(m.body_h / 2), math.min(tw, Kit.textWidth(m.f_body, line)), m.bw, Kit.DIM)
                end
                ty = ty + m.body_h
            end
            if tag then Kit.drawText(bb, tx, ty, m.f_small, tag, Kit.DIM, tw) end
        end
        table.insert(self.slot_hits, { slot = i, rect = r, box = Geom:new{ x = r.x, y = r.y, w = tx - r.x, h = r.h } })
    end
    -- Today on the family calendar.
    if #self.events > 0 then
        local y = area.y + area.h - events_h + m.pad
        Kit.drawText(bb, area.x, y, m.f_small, _("on the calendar today"), Kit.DIM, area.w)
        bb:paintRect(area.x, y + m.small_h, area.w, m.bw, Kit.LIGHT)
        y = y + m.small_h
        for i = 1, math.min(#self.events, 4) do
            local text = self.events[i]
            if i == 4 and #self.events > 4 then text = T(_("and %1 more"), #self.events - 3) end
            Kit.drawText(bb, area.x, y, m.f_small, text, Kit.BLACK, area.w)
            y = y + m.small_h
        end
    end
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
local function inside(rect, x, y)
    return x >= rect.x and y >= rect.y and x < rect.x + rect.w and y < rect.y + rect.h
end

function Top3Screen:select(slot)
    self.slot, self.note = slot, nil
    self:updateActions()
    self:refresh("status")
end

function Top3Screen:toggle(slot)
    if Top3.toggle(self.state, slot) then
        self.slot, self.note = slot, nil
        self:save()
        self:updateActions()
        self:refresh("status")
    end
end

function Top3Screen:write(slot)
    local it = self.state.items[slot]
    self:askText(T(_("Top 3 · slot %1"), slot), _("what would make today a good day?"), _("Save"), function(text)
        Top3.set(self.state, slot, text)
        self.slot, self.note = slot, nil
        self:save()
        self:updateActions()
        self:refresh("status")
    end, it.text)
end

function Top3Screen:onTapMain(x, y)
    for _i, h in ipairs(self.slot_hits or {}) do
        if inside(h.rect, x, y) then
            local it = self.state.items[h.slot]
            if it.text == "" then
                self:write(h.slot)
            elseif inside(h.box, x, y) then
                self:toggle(h.slot)
            else
                self:select(h.slot)
            end
            return
        end
    end
end

function Top3Screen:onChoose(index)
    local action = self.results[index]
    if not action then return end
    if action.id == "write" then
        self:write(self.slot)
    elseif action.id == "toggle" then
        self:toggle(self.slot)
    elseif action.id == "clear" then
        Top3.set(self.state, self.slot, "")
        self:save()
        self:updateActions()
        self:refresh("status")
    end
end

-- Page buttons move between slots.
function Top3Screen:onPageFwd()
    self:select(self.slot % Top3.SLOTS + 1)
    return true
end

function Top3Screen:onPageBack()
    self:select((self.slot - 2) % Top3.SLOTS + 1)
    return true
end

function Top3Screen:hint()
    return _("TOP 3"), { { id = "menu", text = _("menu") } }
end

function Top3Screen:onHint(id)
    if id == "menu" then self:onPrompt() end
end

function Top3Screen:onPrompt()
    self:openMenu(_("Top 3 today"), {
        { { text = _("Clear finished items"), callback = function()
            for i = 1, Top3.SLOTS do
                if self.state.items[i].done then Top3.set(self.state, i, "") end
            end
            self:save()
            self:updateActions()
            self:refresh("status")
        end } },
        { { text = _("Back to Afterword"), callback = function() self:onClose() end } },
    })
end

-- A new day while the screen is open (the Kobo woke up overnight).
function Top3Screen:onResume()
    if Top3.localDay() ~= self.today then
        self:load()
        self:refresh("all")
    end
end

return Top3Screen
