-- luacheck: no max line length
--[[--
Phone setup on the Kobo: a QR code that opens a small page served by this Kobo on your home
Wi-Fi, where you paste a calendar address or a key from your phone. The page lives only
while this screen is open, for five minutes at most (afterword/phone/server.lua).
--]]

local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local BaseScreen = require("afterword/ui/screen")
local Kit = require("afterword/ui/kit")

local PhoneScreen = BaseScreen:extend{
    name = "afterword_phone_setup",
    app_title = "afterword · phone setup",
    results_count = false,
    -- Tests replace this with a stand-in server.
    server_module = "afterword/phone/server",
}

function PhoneScreen:setup()
    self.state = "starting"
    self:updateActions()
end

function PhoneScreen:onShown()
    if NetworkMgr:isConnected() then
        self:startServer()
    else
        self.state = "wifi"
        self:refresh("status")
        NetworkMgr:runWhenConnected(function()
            if not self.closed then self:startServer() end
        end)
    end
end

function PhoneScreen:startServer()
    if self.server then self.server:stop() end
    local Server = require(self.server_module)
    local server, err = Server.start{ form = self.form, on_done = function(session) self:onDone(session) end }
    if not server then
        self.state = (err == "no_wifi") and "wifi" or "failed"
        self.server = nil
    else
        self.server, self.state = server, "waiting"
        self:tick()
    end
    self:updateActions()
    self:refresh("all")
end

-- Redraws the minutes left once a minute: e-ink makes every update a visible refresh.
function PhoneScreen:tick()
    UIManager:unschedule(self.tick_fn)
    self.tick_fn = self.tick_fn or function()
        if self.state == "waiting" and not self.closed then
            self:refresh("status")
            self:tick()
        end
    end
    UIManager:scheduleIn(60, self.tick_fn)
end

function PhoneScreen:onDone(session)
    if self.closed then return end
    if session.saved then
        self.state, self.result = "saved", session.result
    elseif session.locked then
        self.state = "locked"
    else
        self.state = "timeout"
    end
    self:updateActions()
    self:refresh("all")
end

function PhoneScreen:updateActions()
    self.results, self.cursor = {}, 1
    if self.state == "saved" then
        table.insert(self.results, { id = "close", label = _("done") })
        table.insert(self.results, { id = "again", label = _("send more") })
    elseif self.state == "waiting" then
        table.insert(self.results, { id = "close", label = _("close") })
    else
        table.insert(self.results, { id = "again", label = _("start again") })
        table.insert(self.results, { id = "close", label = _("close") })
    end
end

local MESSAGES = {
    starting = _("starting…"),
    wifi = _("turn on Wi-Fi: the phone and this Kobo must be on the same network"),
    failed = _("couldn't open the setup page · tap start again"),
    timeout = _("closed after 5 minutes · tap start again"),
    locked = _("closed: too many wrong addresses tried · tap start again"),
}

function PhoneScreen:promptText()
    if self.state == "saved" then return _("sent from your phone") end
    if self.state == "waiting" then
        local mins = math.max(1, math.ceil(self.server:secondsLeft() / 60))
        return string.format(_("scan with your phone · closes in %d min"), mins)
    end
    return MESSAGES[self.state] or ""
end

function PhoneScreen:mainTitle()
    return self.form.title
end

function PhoneScreen:resultsTitle()
    return _("setup")
end

function PhoneScreen:paintMain(bb, area)
    local m = self.m
    if self.state == "waiting" then
        local lines_h = 4 * m.body_h + 3 * m.pad
        local size = math.min(area.w, area.h - lines_h)
        Kit.paintQR(bb, area.x + math.floor((area.w - size) / 2), area.y, size, self.server.url)
        local y = area.y + size + m.pad
        local lines = {
            { _("Point your phone's camera at the code."), m.f_body, Kit.BLACK },
            { _("or type this address on your phone:"), m.f_small, Kit.DIM },
            { self.server.url, m.f_body, Kit.BLACK },
            { _("Your phone must be on the same Wi-Fi as this Kobo."), m.f_small, Kit.DIM },
        }
        for _i, l in ipairs(lines) do
            local w = Kit.textWidth(l[2], l[1])
            Kit.drawText(bb, area.x + math.max(0, math.floor((area.w - w) / 2)), y, l[2], l[1], l[3], area.w)
            y = y + ((l[2] == m.f_body) and m.body_h or m.small_h) + m.pad
        end
        return
    end
    local text
    if self.state == "saved" then
        text = self.result or _("Saved.")
    elseif self.state == "wifi" then
        text = _("Phone setup sends what you paste on your phone straight to this Kobo over your home Wi-Fi. Turn on Wi-Fi, then tap start again.")
    else
        text = MESSAGES[self.state] or ""
    end
    local y = area.y + m.pad
    for _i, line in ipairs(Kit.wrap(m.f_body, text, area.w)) do
        Kit.drawText(bb, area.x, y, m.f_body, line, Kit.BLACK, area.w)
        y = y + m.body_h
    end
end

function PhoneScreen:onChoose(index)
    local action = self.results[index]
    if not action then return end
    if action.id == "close" then
        self:onClose()
    elseif action.id == "again" then
        self.result = nil
        self:onShown()
    end
end

function PhoneScreen:hint()
    return _("SETUP"), { { id = "close", text = _("close") } }
end

function PhoneScreen:onHint(id)
    if id == "close" then self:onClose() end
end

function PhoneScreen:onClosing()
    self.closed = true
    if self.tick_fn then UIManager:unschedule(self.tick_fn) end
    if self.server then self.server:stop() end
end

-- However the screen goes away, the page goes with it.
function PhoneScreen:onCloseWidget()
    self:onClosing()
end

return PhoneScreen
