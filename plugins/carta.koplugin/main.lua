--[[--
Chess for KOReader, played against the Carta engine.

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
    Dispatcher:registerAction("carta_chess", { category = "none", event = "CartaChess", title = _("Chess"), general = true })
end

function Carta:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    if os.getenv("CARTA_AUTOTEST") and not Carta.autotest_started then
        Carta.autotest_started = true
        UIManager:scheduleIn(3, function() require("carta_autotest").run(os.getenv("CARTA_AUTOTEST")) end)
    end
end

function Carta:addToMainMenu(menu_items)
    menu_items.carta_chess = {
        text = _("Chess"),
        sorting_hint = "more_tools",
        callback = function() self:onCartaChess() end,
    }
end

function Carta:onCartaChess()
    UIManager:show(require("carta_screen"):new{})
    return true
end

return Carta
