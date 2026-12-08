--[[--
Afterword: games and tools for e-ink, opened from Tools → Afterword.

@module koplugin.afterword
--]]

local Dispatcher = require("dispatcher")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local Afterword = WidgetContainer:extend{
    name = "afterword",
    is_doc_only = false,
}

function Afterword:onDispatcherRegisterActions()
    Dispatcher:registerAction("afterword_hub",
        { category = "none", event = "AfterwordHub", title = _("Afterword"), general = true })
end

function Afterword:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    -- A launcher (the NickelMenu entry in docs/kobo-setup.md) can open straight into the hub
    -- by setting AFTERWORD_OPEN before koreader.sh. init() runs for every view, so a class
    -- flag keeps it to one hub; the short delay lets the UI settle before it appears.
    if os.getenv("AFTERWORD_OPEN") and not Afterword.opened_from_launch then
        Afterword.opened_from_launch = true
        UIManager:scheduleIn(1.5, function() self:onAfterwordHub() end)
    end
    -- The Today sleep screen is drawn just before the Kobo sleeps. KOReader sends plugins no
    -- event before its sleep screen appears, so its setup is wrapped, once per session.
    if not Afterword.sleep_hooked then
        Afterword.sleep_hooked = true
        local Screensaver = require("ui/screensaver")
        local setup = Screensaver.setup
        Screensaver.setup = function(screensaver, event, ...)
            if event == nil then   -- sleeping, not powering off or rebooting
                local ok, err = pcall(function() require("afterword/day/today_image").beforeSleep() end)
                if not ok then require("logger").warn("Afterword: Today sleep screen:", err) end
            end
            return setup(screensaver, event, ...)
        end
    end
    -- Development only: AFTERWORD_AUTOTEST=<folder> runs the scripted self-test (afterword/dev/).
    if os.getenv("AFTERWORD_AUTOTEST") and not Afterword.autotest_started then
        Afterword.autotest_started = true
        UIManager:scheduleIn(3, function() require("afterword/dev/autotest").run(os.getenv("AFTERWORD_AUTOTEST")) end)
    end
end

function Afterword:addToMainMenu(menu_items)
    menu_items.afterword = {
        text = _("Afterword"),
        sorting_hint = "more_tools",
        callback = function() self:onAfterwordHub() end,
    }
end

function Afterword:onAfterwordHub()
    UIManager:show(require("afterword/hub"):new{})
    return true
end

-- When the Kobo wakes, the reading planner may show one line about tonight's reading.
-- KOReader sends this to each open view, so a class-level time keeps it to one nudge.
function Afterword:onResume()
    if Afterword.last_resume and os.time() - Afterword.last_resume < 5 then return end
    Afterword.last_resume = os.time()
    UIManager:scheduleIn(1, function() require("afterword/planner/nudge").onWake() end)
end

-- When Wi-Fi comes up, check the Dropbox inbox (at most every 30 minutes). KOReader sends
-- this event to each open view, so a class-level flag keeps it to one check.
function Afterword:onNetworkConnected()
    if Afterword.inbox_check_pending then return end
    local store = require("afterword/store").open("planner")
    local Inbox = require("afterword/planner/inbox")
    local cfg = Inbox.config(store)
    if not cfg.refresh_token or (cfg.last_sync and os.time() - cfg.last_sync < 1800) then return end
    Afterword.inbox_check_pending = true
    UIManager:scheduleIn(3, function()
        Afterword.inbox_check_pending = false
        local new = Inbox.sync(store)
        if new and #new > 0 then
            local InfoMessage = require("ui/widget/infomessage")
            local T = require("ffi/util").template
            UIManager:show(InfoMessage:new{
                text = T(_("Afterword inbox: %1 new, on your Next shelf."), #new),
                timeout = 4,
            })
        end
    end)
end

return Afterword
