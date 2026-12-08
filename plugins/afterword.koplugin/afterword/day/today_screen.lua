--[[--
Today on the sleep screen: a preview of the page the Kobo shows while asleep (tonight's
reading, Top 3, the calendar), and the switch that makes it KOReader's sleep screen.
--]]

local RenderImage = require("ui/renderimage")
local _ = require("gettext")
local BaseScreen = require("afterword/ui/screen")
local Image = require("afterword/day/today_image")
local Kit = require("afterword/ui/kit")

local TodayScreen = BaseScreen:extend{
    name = "afterword_today",
    app_title = "afterword · sleep screen",
    results_count = false,
}

function TodayScreen:setup()
    local w, h = Image.size()
    -- The preview keeps the sleep screen's proportions.
    self.main_aspect = w / h
    self:layout()
    self:updateActions()
end

function TodayScreen:updateActions()
    self.results, self.cursor = {}, 1
    if Image.enabled() then
        table.insert(self.results, { id = "off", label = _("stop using it") })
    else
        table.insert(self.results, { id = "on", label = _("use as sleep screen") })
    end
    table.insert(self.results, { id = "redraw", label = _("redraw now") })
end

function TodayScreen:freePreview()
    if self.preview then
        self.preview:free()
        self.preview = nil
    end
end

function TodayScreen:promptText()
    if self.note then return self.note end
    if Image.enabled() then return _("on · redrawn each time the Kobo sleeps") end
    return _("off · tap \"use as sleep screen\"")
end

function TodayScreen:mainTitle()
    return _("preview")
end

function TodayScreen:resultsTitle()
    return _("sleep screen")
end

function TodayScreen:paintMain(bb, area)
    if not self.preview or self.preview_w ~= area.w then
        self:freePreview()
        local w, h = Image.size()
        local full = Image.draw(Image.page(), w, h)
        self.preview = RenderImage:scaleBlitBuffer(full, area.w, area.h)
        self.preview_w = area.w
        if self.preview ~= full then full:free() end
    end
    bb:blitFrom(self.preview, area.x, area.y, 0, 0, self.preview:getWidth(), self.preview:getHeight())
    bb:paintBorder(area.x, area.y, area.w, area.h, self.m.bw, Kit.DIM)
end

function TodayScreen:onChoose(index)
    local action = self.results[index]
    if not action then return end
    if action.id == "on" then
        Image.enable()
        self.note = _("the Today page is now the sleep screen")
    elseif action.id == "off" then
        Image.disable()
        self.note = _("the earlier sleep screen is back")
    elseif action.id == "redraw" then
        self:freePreview()
        if Image.enabled() then Image.write(true) end
        self.note = _("redrawn")
    end
    self:updateActions()
    self:refresh("status")
end

function TodayScreen:hint()
    return _("SLEEP SCREEN"), { { id = "menu", text = _("menu") } }
end

function TodayScreen:onHint(id)
    if id == "menu" then self:onPrompt() end
end

function TodayScreen:onPrompt()
    self:openMenu(_("Today on the sleep screen"), {
        { { text = _("Back to Afterword"), callback = function() self:onClose() end } },
    })
end

function TodayScreen:onClosing()
    self:freePreview()
end

return TodayScreen
