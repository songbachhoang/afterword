--[[--
Base class for every Afterword screen: a prompt panel at the top, a main panel, an optional
results panel, and a hint bar at the bottom.

Subclasses fill in hooks (all optional):
  setup()                     after layout, before the first paint
  paintMain(bb, rect)         draw inside the main panel
  paintIdle(bb, rect)         results panel content when there are no results
  onTapMain(x, y)             a tap inside the main panel
  onChoose(index)             a tap on result chip `index`
  onPrompt()                  a tap on the prompt
  onHint(id)                  a tap on a hint-bar word
  onPageIdle(dir)             a page button with no results showing (dir = 1 or -1)
  onCursor()                  the results cursor moved
  onShown()                   after the screen first appears
  onClosing()                 before the screen closes (stop work, save)
  promptText(), promptRight(), mainTitle(), mainRight(), resultsTitle(), idleTitle(), idleRight(), hint()

Results are items {label = ...} in self.results, with self.cursor as the selected index.
--]]

local ButtonDialog = require("ui/widget/buttondialog")
local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local Kit = require("afterword/ui/kit")

local BaseScreen = InputContainer:extend{
    name = "afterword_screen",
    covers_fullscreen = true,
    app_title = "afterword",
    main_aspect = nil,     -- width/height of the main content, or nil to fill the space
    no_results = false,    -- true: no results panel; the main panel takes the room
    results_count = true,  -- show "3 / 9" on the results panel
    flash_every = 10,      -- "move" refreshes between full refreshes, to clear ghosting
}

function BaseScreen:init()
    self.m = Kit.metrics()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.m.W, h = self.m.H }
    self.results, self.cursor = {}, 1
    self.since_flash = 0
    self:layout()
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
    }
    if Device:hasKeys() then
        self.key_events = {
            Close = { { Device.input.group.Back } },
            PageFwd = { { Device.input.group.PgFwd } },
            PageBack = { { Device.input.group.PgBack } },
        }
    end
    if self.setup then self:setup() end
end

function BaseScreen:layout()
    local m = self.m
    local x, w = m.margin, m.W - 2 * m.margin
    local half = math.floor(m.title_h / 2)
    self.prompt = Geom:new{ x = x, y = m.margin, w = w, h = math.max(m.tap, m.body_h + 2 * m.pad + half) }
    local hint_h = math.max(m.tap, m.small_h + 2 * m.pad)
    self.hint_rect = Geom:new{ x = x, y = m.H - m.margin - hint_h, w = w, h = hint_h }
    local top = self.prompt.y + self.prompt.h + m.pad
    local bottom = self.hint_rect.y - m.pad
    local results_min = self.no_results and 0 or (2 * m.chip_h + 3 * m.pad + m.title_h)
    local avail_h = bottom - top - (self.no_results and 0 or (results_min + m.pad))
    if self.main_aspect then
        local cw = w - 2 * m.pad
        local ch = avail_h - 2 * m.pad - half
        local content_w = math.min(cw, math.floor(ch * self.main_aspect))
        local content_h = math.floor(content_w / self.main_aspect)
        local pw, ph = content_w + 2 * m.pad, content_h + 2 * m.pad + half
        self.main_panel = Geom:new{ x = math.floor((m.W - pw) / 2), y = top, w = pw, h = ph }
        self.main = Geom:new{ x = self.main_panel.x + m.pad, y = top + half + m.pad, w = content_w, h = content_h }
    else
        self.main_panel = Geom:new{ x = x, y = top, w = w, h = avail_h }
        self.main = Kit.inner(m, self.main_panel)
    end
    if not self.no_results then
        local ry = self.main_panel.y + self.main_panel.h + m.pad
        self.results_panel = Geom:new{ x = x, y = ry, w = w, h = bottom - ry }
    end
end

---------------------------------------------------------------------------
-- Default hooks
---------------------------------------------------------------------------
function BaseScreen:promptText() return "" end
function BaseScreen:promptRight() return nil end
function BaseScreen:mainTitle() return nil end
function BaseScreen:mainRight() return nil end
function BaseScreen:resultsTitle() return _("results") end
function BaseScreen:idleTitle() return nil end
function BaseScreen:idleRight() return nil end
function BaseScreen:hint() return nil, {} end

---------------------------------------------------------------------------
-- Painting
---------------------------------------------------------------------------
function BaseScreen:paintTo(bb, x, y)
    local m = self.m
    bb:paintRect(0, 0, m.W, m.H, Kit.WHITE)
    -- Prompt
    Kit.paintPanel(bb, m, self.prompt, self.app_title, self:promptRight())
    local py = self.prompt.y + math.floor((self.prompt.h - m.body_h) / 2) + math.floor(m.title_h / 4)
    local px = self.prompt.x + 2 * m.pad
    Kit.drawText(bb, px, py, m.f_body, ">", Kit.BLACK)
    Kit.drawText(bb, px + Kit.textWidth(m.f_body, "> "), py, m.f_body, self:promptText() or "", Kit.BLACK,
        self.prompt.w - 6 * m.pad)
    -- Main
    Kit.paintPanel(bb, m, self.main_panel, self:mainTitle(), self:mainRight())
    if self.paintMain then self:paintMain(bb, self.main) end
    -- Results
    self.chips = nil
    if self.results_panel then
        if #self.results > 0 then
            local count = (self.results_count ~= false) and (self.cursor .. " / " .. #self.results) or nil
            Kit.paintPanel(bb, m, self.results_panel, self:resultsTitle(), count)
            self.chips = Kit.layoutChips(m, self.results_panel, self.results, self.cursor)
            Kit.paintChips(bb, m, self.chips, self.cursor)
        else
            Kit.paintPanel(bb, m, self.results_panel, self:idleTitle(), self:idleRight())
            if self.paintIdle then self:paintIdle(bb, self.results_panel) end
        end
    end
    -- Hint bar
    local badge, items = self:hint()
    self.hint_zones = Kit.paintHint(bb, m, self.hint_rect, badge, items or {})
end

---------------------------------------------------------------------------
-- Refreshing: only the area that changed, with a full refresh now and then
---------------------------------------------------------------------------
-- what: "select" (main + results), "status" (all panels), "move" (all panels, counts toward
-- a full refresh), "all" (whole screen).
function BaseScreen:refresh(what)
    local region, mode = self.dimen, "ui"
    if what ~= "all" then
        if what == "select" then
            region = self.main_panel
            if self.results_panel then region = region:combine(self.results_panel) end
        else
            region = self.prompt:combine(self.main_panel):combine(self.hint_rect)
            if self.results_panel then region = region:combine(self.results_panel) end
        end
    end
    if what == "move" then
        self.since_flash = self.since_flash + 1
        if self.since_flash >= self.flash_every then
            self.since_flash = 0
            mode, region = "flashui", self.dimen
        end
    end
    UIManager:setDirty(self, function() return mode, region end)
end

function BaseScreen:onShow()
    UIManager:setDirty(self, function() return "flashui", self.dimen end)
    if self.onShown then self:onShown() end
    return true
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function BaseScreen:onTap(_, ges)
    local p = ges.pos
    if p:intersectWith(self.main_panel) then
        if self.onTapMain then self:onTapMain(p.x, p.y) end
        return true
    end
    if self.chips and self.results_panel and p:intersectWith(self.results_panel) then
        for _i, c in ipairs(self.chips) do
            if p:intersectWith(c.rect) then
                if self.onChoose then self:onChoose(c.index) end
                return true
            end
        end
        return true
    end
    if p:intersectWith(self.prompt) then
        if self.onPrompt then self:onPrompt() end
        return true
    end
    for _i, z in ipairs(self.hint_zones or {}) do
        if p:intersectWith(z.rect) then
            if self.onHint then self:onHint(z.id) end
            return true
        end
    end
    return true
end

function BaseScreen:moveCursor(dir)
    local n = #self.results
    if n == 0 then return false end
    self.cursor = (self.cursor - 1 + dir) % n + 1
    if self.onCursor then self:onCursor() end
    self:refresh("select")
    return true
end

function BaseScreen:onPageFwd()
    if not self:moveCursor(1) and self.onPageIdle then self:onPageIdle(1) end
    return true
end

function BaseScreen:onPageBack()
    if not self:moveCursor(-1) and self.onPageIdle then self:onPageIdle(-1) end
    return true
end

---------------------------------------------------------------------------
-- Dialogs
---------------------------------------------------------------------------
-- Ask for a line of text; callback(text) runs on the default button. `input` pre-fills it.
function BaseScreen:askText(title, hint, button, callback, input)
    local dialog
    dialog = InputDialog:new{
        title = title,
        input = input or "",
        input_hint = hint,
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = button, is_enter_default = true, callback = function()
                local text = dialog:getInputText()
                UIManager:close(dialog)
                callback(text)
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- rows: list of rows, each a list of {text, callback}. Each button closes the menu first.
function BaseScreen:openMenu(title, rows)
    local dialog
    local buttons = {}
    for _i, row in ipairs(rows) do
        local out = {}
        for _i, b in ipairs(row) do
            table.insert(out, { text = b.text, callback = function()
                UIManager:close(dialog)
                b.callback()
            end })
        end
        table.insert(buttons, out)
    end
    dialog = ButtonDialog:new{ title = title, buttons = buttons }
    UIManager:show(dialog)
    return dialog
end

function BaseScreen:onClose()
    if self.onClosing then self:onClosing() end
    UIManager:close(self, "flashui")
    if self.on_close then self.on_close() end
    return true
end

return BaseScreen
