--[[--
Carta: games and tools for e-ink, opened from Tools → Carta.

@module koplugin.carta
--]]

local Dispatcher = require("dispatcher")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local Carta = WidgetContainer:extend{
    name = "carta",
    is_doc_only = false,
}

function Carta:onDispatcherRegisterActions()
    Dispatcher:registerAction("carta_hub", { category = "none", event = "CartaHub", title = _("Carta"), general = true })
end

function Carta:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    -- Development only: CARTA_AUTOTEST=<folder> runs the scripted self-test (carta/dev/).
    if os.getenv("CARTA_AUTOTEST") and not Carta.autotest_started then
        Carta.autotest_started = true
        UIManager:scheduleIn(3, function() require("carta/dev/autotest").run(os.getenv("CARTA_AUTOTEST")) end)
    end
end

function Carta:addToMainMenu(menu_items)
    menu_items.carta = {
        text = _("Carta"),
        sorting_hint = "more_tools",
        callback = function() self:onCartaHub() end,
    }
end

function Carta:onCartaHub()
    UIManager:show(require("carta/hub"):new{})
    return true
end

-- When the Kobo wakes, the reading planner may show one line about tonight's reading.
-- KOReader sends this to each open view, so a class-level time keeps it to one nudge.
function Carta:onResume()
    if Carta.last_resume and os.time() - Carta.last_resume < 5 then return end
    Carta.last_resume = os.time()
    UIManager:scheduleIn(1, function() require("carta/planner/nudge").onWake() end)
end

-- When Wi-Fi comes up, check the Dropbox inbox (at most every 30 minutes). KOReader sends
-- this event to each open view, so a class-level flag keeps it to one check.
function Carta:onNetworkConnected()
    if Carta.inbox_check_pending then return end
    local store = require("carta/store").open("planner")
    local Inbox = require("carta/planner/inbox")
    local cfg = Inbox.config(store)
    if not cfg.refresh_token or (cfg.last_sync and os.time() - cfg.last_sync < 1800) then return end
    Carta.inbox_check_pending = true
    UIManager:scheduleIn(3, function()
        Carta.inbox_check_pending = false
        local new = Inbox.sync(store)
        if new and #new > 0 then
            local InfoMessage = require("ui/widget/infomessage")
            local T = require("ffi/util").template
            UIManager:show(InfoMessage:new{
                text = T(_("Carta inbox: %1 new, on your Next shelf."), #new),
                timeout = 4,
            })
        end
    end)
end

return Carta
