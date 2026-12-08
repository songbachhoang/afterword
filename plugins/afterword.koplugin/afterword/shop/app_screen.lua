--[[--
An app's page in the store: its screenshot, what it does, what it needs, and the buttons to
get it, open it, set it up from your phone, or take it off your shelf.
--]]

local RenderImage = require("ui/renderimage")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local BaseScreen = require("afterword/ui/screen")
local Kit = require("afterword/ui/kit")
local Shelf = require("afterword/shelf")
local Shop = require("afterword/shop/shop")

local AppScreen = BaseScreen:extend{
    name = "afterword_app_page",
    app_title = "afterword · store",
    results_count = false,
}

function AppScreen:setup()
    self.shop, self.shelf = Shop.open()
    self:updateActions()
end

function AppScreen:onShelf()
    return Shelf.has(self.shelf, self.app.id)
end

function AppScreen:form()
    if self.app.setup then return require("afterword/phone/forms")[self.app.setup] end
end

function AppScreen:updateActions()
    self.results, self.cursor = {}, 1
    local form = self:form()
    if not self:onShelf() then
        local label = (form and form.required) and _("get · set up on your phone") or _("get")
        table.insert(self.results, { id = "get", label = label })
    else
        table.insert(self.results, { id = "open", label = _("open") })
        if form then table.insert(self.results, { id = "setup", label = _("set up on your phone") }) end
        table.insert(self.results, { id = "remove", label = _("take off shelf") })
    end
end

function AppScreen:promptText()
    return self.note or self.app.pitch or ""
end

function AppScreen:mainTitle()
    return self.app.title
end

function AppScreen:mainRight()
    return Shop.sectionTitle(self.app.section)
end

function AppScreen:resultsTitle()
    return self:onShelf() and _("on your shelf") or _("free")
end

function AppScreen:freeShot()
    if self.shot then
        self.shot:free()
        self.shot = nil
    end
end

-- The screenshot on top, then what the app does and what it needs.
function AppScreen:paintMain(bb, area)
    local m = self.m
    local lines = Kit.wrap(m.f_body, self.app.about or "", area.w)
    local needs = Kit.wrap(m.f_small, _("needs: ") .. (self.app.needs or _("nothing")), area.w)
    local text_h = #lines * m.body_h + #needs * m.small_h + 3 * m.pad
    local shot_h = area.h - text_h - 2 * m.pad
    local y = area.y
    local path = Shop.shotPath(self.app.id)
    if path and shot_h > 4 * m.tap then
        if not self.shot or self.shot_h ~= shot_h then
            self:freeShot()
            local ok, img = pcall(RenderImage.renderImageFile, RenderImage, path, false)
            if ok and img then
                local iw, ih = img:getWidth(), img:getHeight()
                local scale = math.min(area.w / iw, shot_h / ih)
                self.shot = RenderImage:scaleBlitBuffer(img, math.floor(iw * scale), math.floor(ih * scale))
                if self.shot ~= img then img:free() end
                self.shot_h = shot_h
            end
        end
        if self.shot then
            local sw, sh = self.shot:getWidth(), self.shot:getHeight()
            local sx = area.x + math.floor((area.w - sw) / 2)
            bb:blitFrom(self.shot, sx, y, 0, 0, sw, sh)
            bb:paintBorder(sx, y, sw, sh, m.bw, Kit.DIM)
            y = y + sh + 2 * m.pad
        end
    end
    for _i, line in ipairs(lines) do
        Kit.drawText(bb, area.x, y, m.f_body, line, Kit.BLACK, area.w)
        y = y + m.body_h
    end
    y = y + m.pad
    for _i, line in ipairs(needs) do
        Kit.drawText(bb, area.x, y, m.f_small, line, Kit.DIM, area.w)
        y = y + m.small_h
    end
end

function AppScreen:openSetup()
    local form = self:form()
    if not form then return end
    local screen = require("afterword/phone/screen"):new{ form = form, on_close = function() self:refresh("all") end }
    UIManager:show(screen)
    return screen
end

function AppScreen:onChoose(index)
    local action = self.results[index]
    if not action then return end
    if action.id == "get" then
        Shelf.add(self.shop, self.shelf, self.app.id)
        self.note = _("on your shelf")
        self:updateActions()
        self:refresh("status")
        local form = self:form()
        if form and form.required then return self:openSetup() end
    elseif action.id == "open" then
        if self.hub then return self.hub:openApp(self.app) end
    elseif action.id == "setup" then
        return self:openSetup()
    elseif action.id == "remove" then
        Shelf.remove(self.shop, self.shelf, self.app.id)
        self.note = _("off your shelf · its saved data is kept")
        self:updateActions()
        self:refresh("status")
    end
end

function AppScreen:hint()
    return _("STORE"), { { id = "back", text = _("back") } }
end

function AppScreen:onHint(id)
    if id == "back" then self:onClose() end
end

function AppScreen:onClosing()
    self:freeShot()
end

return AppScreen
