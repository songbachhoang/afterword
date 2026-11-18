--[[--
The Afterword launcher, laid out like television's channel picker: a `>` prompt that filters,
a list grouped by section with an inverted cursor row, and a hint bar.
--]]

local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local Apps = require("afterword/apps")
local BaseScreen = require("afterword/ui/screen")
local Geom = require("ui/geometry")
local Kit = require("afterword/ui/kit")
local Store = require("afterword/store")

local Hub = BaseScreen:extend{
    name = "afterword_hub",
    app_title = "afterword",
    no_results = true,
}

function Hub:setup()
    self.filter = ""
    self:rebuild()
end

-- Rows for the current filter: section headers and apps, plus the apps alone for the cursor.
function Hub:rebuild()
    local q = Kit.fold(self.filter)
    self.rows, self.app_rows = {}, {}
    for _i, sec in ipairs(Apps.sections) do
        local items = {}
        -- Section names only count for longer queries, or "co" would match "cards & casino".
        local section_match = #q >= 4 and Kit.fuzzy(q, Kit.fold(sec.title))
        for _i, app in ipairs(Apps.apps) do
            if app.section == sec.id and (Kit.fuzzy(q, Kit.fold(app.title)) or section_match) then
                table.insert(items, app)
            end
        end
        if #items > 0 then
            table.insert(self.rows, { kind = "section", text = sec.title })
            for _i, app in ipairs(items) do
                local row = { kind = "app", app = app }
                table.insert(self.rows, row)
                table.insert(self.app_rows, row)
                row.index = #self.app_rows
            end
        end
    end
    self.cursor_app = 1
    for i, row in ipairs(self.app_rows) do
        if row.app.module then self.cursor_app = i break end
    end
end

-- Splits rows into pages that fit the main panel; returns the page holding the cursor.
function Hub:pageRows()
    local m, area = self.m, self.main
    local pages, page, used = {}, {}, 0
    for _i, row in ipairs(self.rows) do
        local h = (row.kind == "section") and (m.small_h + 2 * m.pad) or m.tap
        if used + h > area.h and #page > 0 then
            table.insert(pages, page)
            page, used = {}, 0
        end
        table.insert(page, { row = row, h = h })
        used = used + h
    end
    if #page > 0 then table.insert(pages, page) end
    self.page_count = #pages
    for pi, pg in ipairs(pages) do
        for _i, e in ipairs(pg) do
            if e.row.index == self.cursor_app then
                self.page_index = pi
                return pg
            end
        end
    end
    self.page_index = 1
    return pages[1] or {}
end

---------------------------------------------------------------------------
-- Screen hooks
---------------------------------------------------------------------------
function Hub:promptText()
    if self.filter ~= "" then return self.filter end
    return _("pick something to play")
end

function Hub:promptRight()
    local ready = 0
    for _i, app in ipairs(Apps.apps) do if app.module then ready = ready + 1 end end
    return string.format("%d / %d ready", ready, #Apps.apps)
end

function Hub:mainTitle()
    return (self.filter ~= "") and ('"' .. self.filter .. '"') or _("apps")
end

function Hub:mainRight()
    if (self.page_count or 1) > 1 then return string.format("page %d / %d", self.page_index, self.page_count) end
    return nil
end

function Hub:hint()
    return "AFTERWORD", { { id = "search", text = _("search") }, { id = "menu", text = _("menu") } }
end

function Hub:paintMain(bb, area)
    local m = self.m
    local page = self:pageRows()
    self.row_hits = {}
    local y = area.y
    if #self.rows == 0 then
        Kit.drawText(bb, area.x, y, m.f_body, _("nothing matches"), Kit.DIM, area.w)
        return
    end
    for _i, e in ipairs(page) do
        local row = e.row
        if row.kind == "section" then
            local ty = y + m.pad
            Kit.drawText(bb, area.x, ty, m.f_small, row.text, Kit.DIM)
            local tw = Kit.textWidth(m.f_small, row.text)
            bb:paintRect(area.x + tw + m.pad, ty + math.floor(m.small_h / 2), area.w - tw - m.pad, m.bw, Kit.LIGHT)
        else
            local app = row.app
            local on = row.index == self.cursor_app
            local ty = y + math.floor((e.h - m.body_h) / 2)
            if on then bb:paintRect(area.x - m.pad, y, area.w + 2 * m.pad, e.h, Kit.BLACK) end
            local color = on and Kit.WHITE or (app.module and Kit.BLACK or Kit.DIM)
            Kit.drawText(bb, area.x, ty, m.f_body, (on and "> " or "  ") .. app.title, color, area.w)
            local right = app.module and (on and _("open") or "") or app.soon
            if right and right ~= "" then
                local rw = Kit.textWidth(m.f_small, right)
                Kit.drawText(bb, area.x + area.w - rw, y + math.floor((e.h - m.small_h) / 2), m.f_small, right,
                    on and Kit.WHITE or Kit.DIM)
            end
            local hit = Geom:new{ x = area.x - m.pad, y = y, w = area.w + 2 * m.pad, h = e.h }
            table.insert(self.row_hits, { row = row, rect = hit })
        end
        y = y + e.h
    end
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function Hub:openApp(app)
    if not app.module then
        UIManager:show(InfoMessage:new{ text = app.title .. " · " .. _("coming") .. " " .. app.soon, timeout = 2 })
        return
    end
    local ok, Screen = pcall(require, app.module)
    if not ok then
        require("logger").err("afterword: cannot open", app.id, Screen)
        UIManager:show(InfoMessage:new{ text = app.title .. " · " .. _("not ready yet"), timeout = 2 })
        return
    end
    local screen = Screen:new{ hub = self, on_close = function() self:refresh("all") end }
    UIManager:show(screen)
    return screen
end

function Hub:onTapMain(x, y)
    for _i, hit in ipairs(self.row_hits or {}) do
        if hit.rect:contains(Geom:new{ x = x, y = y, w = 0, h = 0 }) then
            self.cursor_app = hit.row.index
            self:refresh("select")
            self:openApp(hit.row.app)
            return
        end
    end
end

-- Page buttons move the cursor through the apps.
function Hub:onPageIdle(dir)
    local n = #self.app_rows
    if n == 0 then return end
    self.cursor_app = (self.cursor_app - 1 + dir) % n + 1
    self:refresh("select")
end

function Hub:onPrompt()
    self:askText(_("Search Afterword"), _("chess · sudoku · poker · calendar"), _("Search"), function(q)
        self.filter = (q or ""):gsub("^%s+", ""):gsub("%s+$", "")
        self:rebuild()
        self:refresh("status")
    end)
end

function Hub:onHint(id)
    if id == "search" then
        self:onPrompt()
    elseif id == "menu" then
        self:openMenu(_("Afterword"), {
            { { text = _("Clear search"), callback = function()
                self.filter = ""
                self:rebuild()
                self:refresh("status")
            end } },
            { { text = _("Delete Afterword's saved data"), callback = function() self:confirmDelete() end } },
            { { text = _("Close Afterword"), callback = function() self:onClose() end } },
        })
    end
end

function Hub:confirmDelete()
    UIManager:show(ConfirmBox:new{
        text = _("Delete all saved games and settings of Afterword?\n\nThey are stored in ") .. Store.dir(),
        ok_text = _("Delete"),
        ok_callback = function()
            Store.deleteAll()
            UIManager:show(InfoMessage:new{ text = _("Afterword's saved data was deleted."), timeout = 2 })
        end,
    })
end

return Hub
