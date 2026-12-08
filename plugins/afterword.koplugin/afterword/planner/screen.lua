--[[--
The reading planner: shelves (now, next, someday, let go, done), time left at your own
pace, "finish by" dates turned into minutes a day, and a Dropbox inbox for new books.
--]]

local Device = require("device")
local Geom = require("ui/geometry")
local InfoMessage = require("ui/widget/infomessage")
local NetworkMgr = require("ui/network/manager")
local QRMessage = require("ui/widget/qrmessage")
local UIManager = require("ui/uimanager")
local util = require("util")
local _ = require("gettext")
local T = require("ffi/util").template
local BaseScreen = require("afterword/ui/screen")
local Inbox = require("afterword/planner/inbox")
local Kit = require("afterword/ui/kit")
local Library = require("afterword/planner/library")
local Model = require("afterword/planner/model")
local Nudge = require("afterword/planner/nudge")
local Store = require("afterword/store")
local Screen = Device.screen

local TABS = { "now", "next", "someday", "letgo", "done" }
local LABEL = { now = _("now"), next = _("next"), someday = _("someday"), letgo = _("let go"), done = _("done") }
local EMPTY = {
    now = _("nothing here yet · pick up to 3 books from next"),
    next = _("books you want to read soon · new Dropbox books land here"),
    someday = _("everything else on the device"),
    letgo = _("books you decided not to finish"),
    done = _("finished books"),
}

local function short(s, n)
    if not s then return "" end
    if #s <= n then return s end
    -- Cut on a character boundary, not inside a UTF-8 sequence.
    local cut = s:sub(1, n):gsub("[\194-\244][\128-\191]*$", "")
    return cut .. "…"
end

local PlannerScreen = BaseScreen:extend{
    name = "afterword_planner",
    app_title = "afterword · reading",
    results_count = false,
}

function PlannerScreen:setup()
    self.store = Store.open("planner")
    self.shelf = self.store:readSetting("shelf") or "now"
    self.row_cursor = 1
    self:loadBooks()
    self:updateActions()
end

---------------------------------------------------------------------------
-- Books
---------------------------------------------------------------------------
-- Scans the device, keeps each book's shelf and target from last time, places new books.
function PlannerScreen:loadBooks()
    local saved = self.store:readSetting("books") or {}
    local inbox = Inbox.dir(self.store)
    local roots = { Library.homeDir(), inbox }
    local speeds, global = Library.speeds()
    local now = os.time()
    self.entries = {}
    for _i, path in ipairs(Library.scan(roots)) do
        local info = Library.info(path)
        local e = { path = path, title = info.title, authors = info.authors, percent = info.percent,
                    pages = info.pages, status = info.status }
        local s = saved[path]
        if s then
            e.shelf, e.added, e.target, e.md5 = s.shelf, s.added, s.target, s.md5
        else
            info.from_inbox = path:sub(1, #inbox) == inbox
            e.shelf, e.added = Model.initialShelf(info), now
        end
        -- Finished in KOReader since we last looked.
        if e.shelf ~= "done" and (info.status == "complete" or (info.percent or 0) >= 0.995) then e.shelf = "done" end
        -- Your pace in this book if KOReader has timed it, else your overall pace.
        if e.shelf == "now" or e.shelf == "next" then
            e.md5 = e.md5 or util.partialMD5(path)
            e.spp = (e.md5 and speeds[e.md5]) or global
            e.measured = e.spp ~= nil
        end
        table.insert(self.entries, e)
    end
    self:saveBooks()
    self:clampCursor()
end

function PlannerScreen:saveBooks()
    local out = {}
    for _i, e in ipairs(self.entries) do
        -- Title, pages and pace are kept for the wake-up nudge, which doesn't scan the device.
        out[e.path] = { shelf = e.shelf, added = e.added, target = e.target, md5 = e.md5,
                        title = e.title, pages = e.pages, spp = e.spp }
    end
    self.store:saveSetting("books", out)
    self.store:saveSetting("shelf", self.shelf)
    self.store:flush()
end

function PlannerScreen:rows()
    return Model.sorted(self.entries, self.shelf)
end

function PlannerScreen:clampCursor()
    local n = #self:rows()
    if self.row_cursor > n then self.row_cursor = n end
    if self.row_cursor < 1 then self.row_cursor = 1 end
end

function PlannerScreen:current()
    return self:rows()[self.row_cursor]
end

-- Action chips for the book under the cursor.
function PlannerScreen:updateActions()
    local e = self:current()
    self.results, self.cursor = {}, 1
    if not e then return end
    table.insert(self.results, { id = "read", label = _("read") })
    if self.shelf == "now" then table.insert(self.results, { id = "target", label = _("finish by…") }) end
    for _i, shelf in ipairs(TABS) do
        if shelf ~= self.shelf and shelf ~= "done" then
            table.insert(self.results, { id = "move", shelf = shelf, label = "→ " .. LABEL[shelf] })
        end
    end
end

function PlannerScreen:detail(e, now)
    local parts = {}
    if e.authors and e.authors ~= "" then table.insert(parts, short(e.authors:match("^[^,]+"), 24)) end
    if (e.percent or 0) > 0 then table.insert(parts, math.floor(e.percent * 100) .. "%") end
    local left = Model.secondsLeft(e)
    if left and e.shelf ~= "done" then
        -- "~" until KOReader has measured this reader's pace.
        table.insert(parts, (e.measured and "" or "~") .. Model.formatDuration(left) .. " " .. _("left"))
    end
    if e.target then
        local daily = Model.dailySeconds(e, now)
        local per_day = daily and (Model.formatDuration(daily) .. _("/day") .. " ") or ""
        table.insert(parts, per_day .. "→ " .. Model.formatDate(e.target))
    end
    return table.concat(parts, " · ")
end

---------------------------------------------------------------------------
-- Screen hooks
---------------------------------------------------------------------------
-- One line for the self-test log.
function PlannerScreen:testSummary()
    return string.format("shelf=%s | prompt=%s", self.shelf, tostring(self:promptText()))
end

function PlannerScreen:promptText()
    local now = os.time()
    if Model.clockLooksWrong(now) then return _("the clock looks wrong · connect to Wi-Fi to set it") end
    if self.note then return self.note end
    local plan = Model.tonight(self.entries, now)
    if not plan.book then return _("pick up to 3 books for now") end
    local title = short(plan.book.title, 30)
    if plan.seconds then return T(_("tonight: %1 · %2"), Model.formatDuration(plan.seconds), title) end
    return T(_("tonight: %1"), title)
end

function PlannerScreen:promptRight()
    if not Inbox.isLinked(self.store) then return nil end
    local last = Inbox.config(self.store).last_sync
    return last and T(_("dropbox · %1"), os.date("%H:%M", last)) or _("dropbox")
end

function PlannerScreen:mainTitle() return _("shelves") end

function PlannerScreen:mainRight()
    if (self.page_count or 1) > 1 then return string.format("%d / %d", self.page_index, self.page_count) end
end

function PlannerScreen:resultsTitle()
    local e = self:current()
    return e and short(e.title, 28) or nil
end

function PlannerScreen:idleTitle() return _("help") end

function PlannerScreen:paintIdle(bb, rect)
    Kit.paintFlow(bb, self.m, rect, { { text = EMPTY[self.shelf], dim = true } })
end

function PlannerScreen:hint()
    return "PLANNER", { { id = "sync", text = _("sync") }, { id = "menu", text = _("menu") } }
end

function PlannerScreen:paintMain(bb, area)
    local m = self.m
    local now = os.time()
    -- Shelf tabs, as chips.
    local tabs = {}
    for _i, shelf in ipairs(TABS) do
        local n = Model.countShelf(self.entries, shelf)
        local label = LABEL[shelf] .. " " .. ((shelf == "now") and (n .. "/" .. Model.NOW_LIMIT) or tostring(n))
        table.insert(tabs, { label = label, shelf = shelf })
    end
    local selected_tab = 1
    for i, shelf in ipairs(TABS) do if shelf == self.shelf then selected_tab = i end end
    self.tab_chips = Kit.layoutChipsIn(m, area, tabs, selected_tab)
    Kit.paintChips(bb, m, self.tab_chips, selected_tab)
    local tabs_bottom = area.y
    for _i, c in ipairs(self.tab_chips) do tabs_bottom = math.max(tabs_bottom, c.rect.y + c.rect.h) end

    -- Book rows, a page at a time.
    local list = Geom:new{ x = area.x, y = tabs_bottom + m.pad, w = area.w, h = area.y + area.h - tabs_bottom - m.pad }
    local rows = self:rows()
    local row_h = math.max(m.tap, m.body_h + m.small_h + m.pad)
    local per_page = math.max(1, math.floor(list.h / row_h))
    self.page_count = math.max(1, math.ceil(#rows / per_page))
    self.page_index = math.floor((self.row_cursor - 1) / per_page) + 1
    self.row_hits = {}
    if #rows == 0 then
        Kit.drawText(bb, list.x, list.y + m.pad, m.f_body, EMPTY[self.shelf], Kit.DIM, list.w)
        return
    end
    local first = (self.page_index - 1) * per_page + 1
    local y = list.y
    for i = first, math.min(#rows, first + per_page - 1) do
        local e = rows[i]
        local on = i == self.row_cursor
        if on then bb:paintRect(list.x - m.pad, y, list.w + 2 * m.pad, row_h, Kit.BLACK) end
        local color, dim = on and Kit.WHITE or Kit.BLACK, on and Kit.WHITE or Kit.DIM
        local ty = y + math.floor((row_h - m.body_h - m.small_h) / 2)
        Kit.drawText(bb, list.x, ty, m.f_body, (on and "> " or "  ") .. e.title, color, list.w)
        Kit.drawText(bb, list.x + Kit.textWidth(m.f_body, "  "), ty + m.body_h, m.f_small, self:detail(e, now), dim,
            list.w - Kit.textWidth(m.f_body, "  "))
        local hit = Geom:new{ x = list.x - m.pad, y = y, w = list.w + 2 * m.pad, h = row_h }
        table.insert(self.row_hits, { index = i, rect = hit })
        y = y + row_h
        if not on and i < math.min(#rows, first + per_page - 1) then
            bb:paintRect(list.x, y - 1, list.w, 1, Kit.LIGHT)
        end
    end
end

---------------------------------------------------------------------------
-- Input
---------------------------------------------------------------------------
local function inside(rect, x, y)
    return x >= rect.x and y >= rect.y and x < rect.x + rect.w and y < rect.y + rect.h
end

function PlannerScreen:selectShelf(shelf)
    self.shelf, self.row_cursor, self.note = shelf, 1, nil
    self:saveBooks()
    self:updateActions()
    self:refresh("status")
end

function PlannerScreen:onTapMain(x, y)
    for _i, c in ipairs(self.tab_chips or {}) do
        if inside(c.rect, x, y) then
            self:selectShelf(c.item.shelf)
            return
        end
    end
    for _i, hit in ipairs(self.row_hits or {}) do
        if inside(hit.rect, x, y) then
            -- A second tap on the selected book opens it.
            if hit.index == self.row_cursor then
                self:openBook(self:current())
            else
                self.row_cursor = hit.index
                self:updateActions()
                self:refresh("select")
            end
            return
        end
    end
end

function PlannerScreen:moveRow(dir)
    local n = #self:rows()
    if n == 0 then return end
    self.row_cursor = (self.row_cursor - 1 + dir) % n + 1
    self:updateActions()
    self:refresh("select")
end

-- Page buttons move through the books on the shelf.
function PlannerScreen:onPageFwd() self:moveRow(1) return true end
function PlannerScreen:onPageBack() self:moveRow(-1) return true end

function PlannerScreen:onChoose(index)
    local action, e = self.results[index], self:current()
    if not (action and e) then return end
    if action.id == "read" then
        self:openBook(e)
    elseif action.id == "target" then
        self:chooseTarget(e)
    elseif action.id == "move" then
        local ok = Model.move(self.entries, e, action.shelf)
        if not ok then
            UIManager:show(InfoMessage:new{ text = _("Now holds 3 books. Move one to next first."), timeout = 3 })
            return
        end
        self.note = T(_("moved to %1 · %2"), LABEL[action.shelf], short(e.title, 26))
        self:saveBooks()
        self:clampCursor()
        self:updateActions()
        self:refresh("status")
    end
end

function PlannerScreen:chooseTarget(e)
    local rows = {}
    for _i, p in ipairs(Model.targetPresets(os.time())) do
        table.insert(rows, { { text = p.label .. " · " .. Model.formatDate(p.time), callback = function()
            e.target = p.time
            self:saveBooks()
            self:refresh("status")
        end } })
    end
    table.insert(rows, { { text = _("no date"), callback = function()
        e.target = nil
        self:saveBooks()
        self:refresh("status")
    end } })
    self:openMenu(T(_("Finish %1 by"), short(e.title, 30)), rows)
end

-- Opens the book in KOReader. A book opened from here moves to "now" if there's room.
function PlannerScreen:openBook(e)
    if not e then return end
    if e.shelf ~= "now" and Model.countShelf(self.entries, "now") < Model.NOW_LIMIT then
        Model.move(self.entries, e, "now")
    end
    self:saveBooks()
    local path = e.path
    UIManager:close(self)
    if self.hub then UIManager:close(self.hub) end
    UIManager:nextTick(function() require("apps/reader/readerui"):showReader(path) end)
end

function PlannerScreen:onPrompt()
    if self.note then
        self.note = nil
        self:refresh("status")
        return
    end
    -- Tapping tonight's plan starts reading it.
    local plan = Model.tonight(self.entries, os.time())
    if plan.book then self:openBook(plan.book) end
end

function PlannerScreen:onHint(id)
    if id == "sync" then
        self:syncInbox()
    elseif id == "menu" then
        local linked = Inbox.isLinked(self.store)
        self:openMenu(_("Reading planner"), {
            { { text = linked and _("Unlink Dropbox") or _("Link Dropbox"), callback = function()
                if linked then self:unlinkDropbox() else self:linkDropbox() end
            end } },
            { { text = linked and _("Link Dropbox again from your phone") or _("Link Dropbox from your phone"),
                callback = function() self:linkFromPhone() end } },
            { { text = _("Check Dropbox inbox now"), callback = function() self:syncInbox() end } },
            { { text = (Nudge.enabled(self.store) and "● " or "○ ") .. _("Nudge when the Kobo wakes"), callback = function()
                self.store:saveSetting("nudge", not Nudge.enabled(self.store))
                self.store:flush()
            end } },
            { { text = _("Rescan books on this device"), callback = function()
                self:loadBooks()
                self:updateActions()
                self:refresh("status")
            end } },
            { { text = _("Back to Afterword"), callback = function() self:onClose() end } },
        })
    end
end

---------------------------------------------------------------------------
-- Dropbox
---------------------------------------------------------------------------
local ERRORS = {
    not_linked = _("dropbox isn't linked · menu → link dropbox"),
    link_expired = _("dropbox link expired · link it again from the menu"),
    network = _("couldn't reach dropbox · check Wi-Fi"),
}

function PlannerScreen:syncInbox()
    if not Inbox.isLinked(self.store) then
        self:linkDropbox()
        return
    end
    NetworkMgr:runWhenOnline(function() self:doSync() end)
end

function PlannerScreen:doSync()
    local busy = InfoMessage:new{ text = _("Checking your Dropbox inbox…") }
    UIManager:show(busy)
    UIManager:forceRePaint()
    local new, problems = Inbox.sync(self.store)
    UIManager:close(busy)
    if not new then
        self.note = ERRORS[problems] or _("dropbox sync failed")
    else
        local failed = (type(problems) == "table") and #problems or 0
        if #new > 0 then
            self.note = T(_("inbox: %1 new on next"), #new) .. ((failed > 0) and T(_(" · %1 failed"), failed) or "")
        else
            self.note = (failed > 0) and T(_("inbox: %1 failed to download"), failed) or _("inbox: nothing new")
        end
    end
    local shelf = self.shelf
    self:loadBooks()
    if new and #new > 0 then shelf = "next" end
    self.shelf, self.row_cursor = shelf, 1
    self:updateActions()
    self:refresh("status")
    return new, problems
end

function PlannerScreen:linkDropbox()
    local function start(key)
        local cfg = Inbox.config(self.store)
        cfg.app_key = key
        Inbox.saveConfig(self.store, cfg)
        local url, verifier = Inbox.client(self.store):startLink()
        UIManager:show(QRMessage:new{
            title = _("Scan · Allow · tap here"),
            text = url,
            width = Screen:getWidth(),
            height = Screen:getHeight(),
            dismiss_callback = function() self:askCode(verifier) end,
        })
    end
    local key = Inbox.appKey(self.store)
    if key then
        start(key)
    else
        self:askText(_("Dropbox app key"), _("from dropbox.com/developers/apps"), _("Next"), function(k)
            k = (k or ""):gsub("%s", "")
            if k ~= "" then start(k) end
        end)
    end
end

-- Phone setup (afterword/phone/): the app key and Dropbox's code are pasted on the phone.
function PlannerScreen:linkFromPhone()
    local screen = require("afterword/phone/screen"):new{
        form = require("afterword/phone/forms").dropbox,
        on_close = function() self:refresh("all") end,
    }
    UIManager:show(screen)
    return screen
end

function PlannerScreen:askCode(verifier)
    self:askText(_("Code from Dropbox"), _("shown after you tap Allow"), _("Link"), function(code)
        code = (code or ""):gsub("%s", "")
        if code == "" then return end
        NetworkMgr:runWhenOnline(function() self:finishLink(code, verifier) end)
    end)
end

function PlannerScreen:finishLink(code, verifier)
    local refresh_token, err = Inbox.client(self.store):finishLink(code, verifier)
    if not refresh_token then
        UIManager:show(InfoMessage:new{ text = (err == "bad_code")
            and _("Dropbox didn't accept that code. Codes work once and expire quickly; try linking again.")
            or _("Couldn't reach Dropbox. Check Wi-Fi and try again.") })
        return false
    end
    local cfg = Inbox.config(self.store)
    cfg.refresh_token = refresh_token
    Inbox.saveConfig(self.store, cfg)
    UIManager:show(InfoMessage:new{
        text = _("Dropbox is linked. Put books in your app's folder (Dropbox → Apps), then tap sync."),
        timeout = 5,
    })
    self:refresh("status")
    return true
end

function PlannerScreen:unlinkDropbox()
    local cfg = Inbox.config(self.store)
    cfg.refresh_token = nil
    Inbox.saveConfig(self.store, cfg)
    self.note = _("dropbox unlinked · books already downloaded stay")
    self:refresh("status")
end

return PlannerScreen
