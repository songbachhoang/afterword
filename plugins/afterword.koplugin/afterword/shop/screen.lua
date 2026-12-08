--[[--
The store: every Afterword app with one line about it. Tap "get" to put an app on your
shelf in one tap, or tap the app for its page (screenshot, what it needs, phone setup).
Every app already ships in the plugin, so getting one needs no download.
--]]

local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local AppList = require("afterword/ui/applist")
local Apps = require("afterword/apps")
local BaseScreen = require("afterword/ui/screen")
local Shelf = require("afterword/shelf")
local Shop = require("afterword/shop/shop")

local StoreScreen = BaseScreen:extend{
    name = "afterword_store",
    app_title = "afterword · store",
    no_results = true,
}

local REQUEST = { id = "request", title = _("+ request an app") }

function StoreScreen:setup()
    self.shop, self.shelf = Shop.open()
    Shelf.markSeen(self.shop)
    self.cursor_app = 1
    self:rebuild()
end

function StoreScreen:rebuild()
    local rows = {}
    for _i, sec in ipairs(Apps.sections) do
        table.insert(rows, { kind = "section", text = sec.title })
        for _i, app in ipairs(Apps.apps) do
            if app.section == sec.id then
                local on = Shelf.has(self.shelf, app.id)
                table.insert(rows, { kind = "item", title = app.title, sub = app.pitch, app = app,
                    button = (not on) and _("get") or nil, right = on and _("✓ on shelf") or nil })
            end
        end
    end
    table.insert(rows, { kind = "section", text = _("more") })
    table.insert(rows, { kind = "item", title = REQUEST.title, sub = _("tell us what to build next"), app = REQUEST })
    self.rows = rows
    self.items = AppList.items(rows)
    if self.cursor_app > #self.items then self.cursor_app = 1 end
end

function StoreScreen:promptText()
    if self.note then return self.note end
    if Shelf.count(self.shelf, Apps.apps) == 0 then return _("tap get to add an app to your shelf") end
    return _("get apps")
end

function StoreScreen:promptRight()
    return string.format(_("%d / %d on your shelf"), Shelf.count(self.shelf, Apps.apps), #Apps.apps)
end

function StoreScreen:mainTitle()
    return _("store")
end

-- The page holding the cursor. The panel title (page 2 / 3) is drawn before the list, so
-- both ask here rather than keep a count from the last paint.
function StoreScreen:currentPage()
    local page
    page, self.page_index, self.page_count = AppList.page(self.m, self.rows, self.main.h, self.cursor_app)
    return page
end

function StoreScreen:mainRight()
    self:currentPage()
    if self.page_count > 1 then return string.format("page %d / %d", self.page_index, self.page_count) end
end

function StoreScreen:hint()
    return _("STORE"), { { id = "all", text = _("get all") }, { id = "shelf", text = _("your shelf") } }
end

function StoreScreen:paintMain(bb, area)
    self.row_hits = AppList.paint(bb, self.m, area, self:currentPage(), self.cursor_app)
end

function StoreScreen:get(app)
    Shelf.add(self.shop, self.shelf, app.id)
    self.note = app.title .. " · " .. _("on your shelf")
    self:rebuild()
    self:refresh("status")
end

function StoreScreen:openPage(app)
    if app.id == "request" then
        local screen = require("afterword/shop/request_screen"):new{ on_close = function() self:refresh("all") end }
        UIManager:show(screen)
        return screen
    end
    local screen = require("afterword/shop/app_screen"):new{ hub = self.hub, app = app, on_close = function()
        self:rebuild()
        self:refresh("all")
    end }
    UIManager:show(screen)
    return screen
end

function StoreScreen:onTapMain(x, y)
    local hit, on_button = AppList.hitAt(self.row_hits, x, y)
    if not hit then return end
    self.cursor_app = hit.row.index
    if on_button and hit.row.button then return self:get(hit.row.app) end
    self:refresh("select")
    return self:openPage(hit.row.app)
end

function StoreScreen:onPageIdle(dir)
    local n = #self.items
    if n == 0 then return end
    self.cursor_app = (self.cursor_app - 1 + dir) % n + 1
    self:refresh("select")
end

function StoreScreen:onPrompt()
    local item = self.items[self.cursor_app]
    if item then self:openPage(item.app) end
end

function StoreScreen:onHint(id)
    if id == "shelf" then
        self:onClose()
    elseif id == "all" then
        for _i, app in ipairs(Apps.apps) do Shelf.add(self.shop, self.shelf, app.id) end
        self.note = _("every app is on your shelf")
        self:rebuild()
        self:refresh("status")
        UIManager:show(InfoMessage:new{ text = _("All apps are on your shelf."), timeout = 2 })
    end
end

return StoreScreen
