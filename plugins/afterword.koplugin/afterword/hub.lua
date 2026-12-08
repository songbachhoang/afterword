--[[--
The Afterword launcher, laid out like television's channel picker: a `>` prompt that filters,
your shelf grouped by section with an inverted cursor row, and a hint bar. Apps come onto
the shelf from the store (afterword/shop/); searching also finds apps still in the store.
--]]

local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local AppList = require("afterword/ui/applist")
local Apps = require("afterword/apps")
local BaseScreen = require("afterword/ui/screen")
local Kit = require("afterword/ui/kit")
local Shelf = require("afterword/shelf")
local Shop = require("afterword/shop/shop")
local Store = require("afterword/store")

local Hub = BaseScreen:extend{
    name = "afterword_hub",
    app_title = "afterword",
    no_results = true,
}

local GET_MORE = { id = "store", title = _("+ get more apps"), action = true }
local REQUEST = { id = "request", title = _("+ request an app"), action = true }

function Hub:setup()
    self.filter = ""
    self:rebuild()
end

-- Rows for the current filter: your shelf by section, then (when searching) matches still in
-- the store, then the store and request rows.
function Hub:rebuild()
    self.shop, self.shelf = Shop.open()
    local q = Kit.fold(self.filter)
    local rows, store_matches = {}, {}
    for _i, sec in ipairs(Apps.sections) do
        local items = {}
        -- Section names only count for longer queries, or "co" would match "cards & casino".
        local section_match = #q >= 4 and Kit.fuzzy(q, Kit.fold(sec.title))
        for _i, app in ipairs(Apps.apps) do
            if app.section == sec.id and (Kit.fuzzy(q, Kit.fold(app.title)) or section_match) then
                if Shelf.has(self.shelf, app.id) then
                    table.insert(items, { kind = "item", title = app.title, app = app })
                elseif q ~= "" then
                    table.insert(store_matches, { kind = "item", title = app.title, app = app,
                        sub = app.pitch, button = _("get"), dim = true })
                end
            end
        end
        if #items > 0 then
            table.insert(rows, { kind = "section", text = sec.title })
            for _i, row in ipairs(items) do table.insert(rows, row) end
        end
    end
    if #store_matches > 0 then
        table.insert(rows, { kind = "section", text = _("in the store") })
        for _i, row in ipairs(store_matches) do table.insert(rows, row) end
    end
    if q == "" then
        local empty = Shelf.count(self.shelf, Apps.apps) == 0
        table.insert(rows, { kind = "section", text = empty and _("your shelf is empty") or _("more") })
        if Shelf.count(self.shelf, Apps.apps) < #Apps.apps then
            table.insert(rows, { kind = "item", title = GET_MORE.title, app = GET_MORE,
                sub = empty and _("pick the apps you want; each is one tap") or nil })
        end
        table.insert(rows, { kind = "item", title = REQUEST.title, app = REQUEST })
    end
    self.rows = rows
    self.items = AppList.items(rows)
    self.cursor_app = 1
end

---------------------------------------------------------------------------
-- Screen hooks
---------------------------------------------------------------------------
function Hub:promptText()
    if self.filter ~= "" then return self.filter end
    if Shelf.count(self.shelf, Apps.apps) == 0 then return _("get apps to start") end
    return _("pick something to play")
end

function Hub:promptRight()
    local n = Shelf.count(self.shelf, Apps.apps)
    return (n == 1) and _("1 app") or string.format(_("%d apps"), n)
end

function Hub:mainTitle()
    return (self.filter ~= "") and ('"' .. self.filter .. '"') or _("your shelf")
end

-- The page holding the cursor. The panel title (page 2 / 3) is drawn before the list, so
-- both ask here rather than keep a count from the last paint.
function Hub:currentPage()
    local page
    page, self.page_index, self.page_count = AppList.page(self.m, self.rows, self.main.h, self.cursor_app)
    return page
end

function Hub:mainRight()
    self:currentPage()
    if self.page_count > 1 then return string.format("page %d / %d", self.page_index, self.page_count) end
end

function Hub:hint()
    return "AFTERWORD", { { id = "search", text = _("search") }, { id = "store", text = _("store") },
        { id = "menu", text = _("menu") } }
end

function Hub:paintMain(bb, area)
    local m = self.m
    if #self.rows == 0 then
        self.row_hits = {}
        Kit.drawText(bb, area.x, area.y, m.f_body, _("nothing matches"), Kit.DIM, area.w)
        return
    end
    for _i, row in ipairs(self.items) do
        row.right = (row.index == self.cursor_app and not row.button) and _("open") or nil
    end
    self.row_hits = AppList.paint(bb, m, area, self:currentPage(), self.cursor_app)
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
function Hub:openApp(app)
    if app.id == "store" then return self:openStore() end
    if app.id == "request" then return self:openRequest() end
    if not Shelf.has(self.shelf, app.id) then return self:openAppPage(app) end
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

function Hub:afterStore()
    self:rebuild()
    self:refresh("all")
end

function Hub:openStore()
    local screen = require("afterword/shop/screen"):new{ hub = self, on_close = function() self:afterStore() end }
    UIManager:show(screen)
    return screen
end

function Hub:openAppPage(app)
    local screen = require("afterword/shop/app_screen"):new{ hub = self, app = app,
        on_close = function() self:afterStore() end }
    UIManager:show(screen)
    return screen
end

function Hub:openRequest()
    local screen = require("afterword/shop/request_screen"):new{ hub = self, on_close = function() self:refresh("all") end }
    UIManager:show(screen)
    return screen
end

-- The first time Afterword opens, the store opens over the empty shelf.
function Hub:onShown()
    if Shelf.firstRun(self.shop, self.shelf) then
        UIManager:nextTick(function() self:openStore() end)
    end
end

function Hub:onTapMain(x, y)
    local hit, on_button = AppList.hitAt(self.row_hits, x, y)
    if not hit then return end
    self.cursor_app = hit.row.index
    if on_button and hit.row.button then
        Shelf.add(self.shop, self.shelf, hit.row.app.id)
        self.filter = ""
        self:rebuild()
        self:refresh("status")
        UIManager:show(InfoMessage:new{ text = hit.row.app.title .. " · " .. _("on your shelf"), timeout = 2 })
        return
    end
    self:refresh("select")
    self:openApp(hit.row.app)
end

-- Page buttons move the cursor through the rows.
function Hub:onPageIdle(dir)
    local n = #self.items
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
    elseif id == "store" then
        self:openStore()
    elseif id == "menu" then
        self:openMenu(_("Afterword"), {
            { { text = _("Get more apps"), callback = function() self:openStore() end } },
            { { text = _("Request an app"), callback = function() self:openRequest() end } },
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
            self:rebuild()
            self:refresh("all")
            UIManager:show(InfoMessage:new{ text = _("Afterword's saved data was deleted."), timeout = 2 })
        end,
    })
end

return Hub
