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

return Carta
