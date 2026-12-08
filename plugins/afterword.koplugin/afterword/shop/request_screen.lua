--[[--
Request an app: a QR code that opens the request form on GitHub, and the most-wanted
requests so far. Tap one for its own code, to add a 👍 vote from your phone.
--]]

local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local Apps = require("afterword/apps")
local BaseScreen = require("afterword/ui/screen")
local Geom = require("ui/geometry")
local Kit = require("afterword/ui/kit")
local Requests = require("afterword/shop/requests")
local Store = require("afterword/store")

local RequestScreen = BaseScreen:extend{
    name = "afterword_request",
    app_title = "afterword · request an app",
    no_results = true,
    -- Tests replace this with a stand-in for the network.
    transport = nil,
}

function RequestScreen:setup()
    self.store = Store.open("shop")
    self.saved = self.store:readSetting("requests")
    self.chosen = nil
end

function RequestScreen:onShown()
    if Requests.stale(self.saved, os.time()) and NetworkMgr:isConnected() then
        UIManager:nextTick(function() self:fetch() end)
    end
end

function RequestScreen:fetch()
    local transport = self.transport or require("afterword/net/http")
    local ok, code, body = pcall(transport, { url = Requests.searchUrl(Apps.REPO),
        headers = { Accept = "application/vnd.github+json", ["User-Agent"] = "Afterword-KOReader" } })
    if not ok or code ~= 200 then return end
    local decoded_ok, data = pcall(function() return require("json").decode(body) end)
    local list = decoded_ok and Requests.parse(data)
    if not list then return end
    self.saved = { at = os.time(), list = list }
    self.store:saveSetting("requests", self.saved)
    self.store:flush()
    self:refresh("status")
end

function RequestScreen:promptText()
    if self.chosen then return string.format(_("scan to vote for %s"), self.chosen.title) end
    return _("scan with your phone to ask for an app")
end

function RequestScreen:mainTitle()
    return self.chosen and _("vote") or _("new request")
end

function RequestScreen:list()
    return (self.saved and self.saved.list) or {}
end

function RequestScreen:paintMain(bb, area)
    local m = self.m
    local list = self:list()
    local list_h = (#list > 0) and (m.small_h + 2 * m.pad + #list * m.tap) or (m.body_h * 2 + m.pad)
    local size = math.min(area.w, area.h - list_h - m.body_h - 2 * m.pad)
    local url = self.chosen and self.chosen.url or Requests.formUrl(Apps.REPO)
    Kit.paintQR(bb, area.x + math.floor((area.w - size) / 2), area.y, size, url)
    local y = area.y + size + m.pad
    local caption = self.chosen and _("open it on your phone, then tap the thumbs-up") or _("opens a short form on GitHub")
    local cw = Kit.textWidth(m.f_small, caption)
    Kit.drawText(bb, area.x + math.max(0, math.floor((area.w - cw) / 2)), y, m.f_small, caption, Kit.DIM, area.w)
    y = y + m.small_h + 2 * m.pad
    self.hits = {}
    if #list == 0 then
        Kit.drawText(bb, area.x, y, m.f_small, _("most requested: shown when the Kobo is online"), Kit.DIM, area.w)
        return
    end
    Kit.drawText(bb, area.x, y, m.f_small, _("most requested · tap one to vote"), Kit.DIM)
    y = y + m.small_h + m.pad
    for i, r in ipairs(list) do
        local on = self.chosen == r
        if on then bb:paintRect(area.x - m.pad, y, area.w + 2 * m.pad, m.tap, Kit.BLACK) end
        local fg = on and Kit.WHITE or Kit.BLACK
        local votes = (r.votes == 1) and _("1 vote") or string.format(_("%d votes"), r.votes)
        local vw = Kit.textWidth(m.f_small, votes)
        local ty = y + math.floor((m.tap - m.body_h) / 2)
        Kit.drawText(bb, area.x, ty, m.f_body, r.title, fg, area.w - vw - 2 * m.pad)
        Kit.drawText(bb, area.x + area.w - vw, y + math.floor((m.tap - m.small_h) / 2), m.f_small, votes,
            on and Kit.WHITE or Kit.DIM)
        table.insert(self.hits, { index = i, rect = Geom:new{ x = area.x - m.pad, y = y, w = area.w + 2 * m.pad, h = m.tap } })
        y = y + m.tap
    end
end

function RequestScreen:onTapMain(x, y)
    local p = Geom:new{ x = x, y = y, w = 0, h = 0 }
    for _i, hit in ipairs(self.hits or {}) do
        if hit.rect:contains(p) then
            local r = self:list()[hit.index]
            self.chosen = (self.chosen == r) and nil or r
            self:refresh("status")
            return
        end
    end
    if self.chosen then
        self.chosen = nil
        self:refresh("status")
    end
end

function RequestScreen:hint()
    local items = { { id = "back", text = _("back") } }
    if self.chosen then table.insert(items, 1, { id = "new", text = _("new request") }) end
    return _("REQUEST"), items
end

function RequestScreen:onHint(id)
    if id == "back" then
        self:onClose()
    elseif id == "new" then
        self.chosen = nil
        self:refresh("status")
    end
end

return RequestScreen
