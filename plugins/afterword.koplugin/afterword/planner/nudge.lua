--[[--
The reading planner's wake-up nudge. When the Kobo wakes, show one line about the "now"
book with a finish-by date that needs the most time per day. E-ink has no notifications,
so waking up is the moment people look. At most once every 4 hours; can be turned off.
--]]

local DocSettings = require("docsettings")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local Model = require("afterword/planner/model")
local Store = require("afterword/store")

local Nudge = {}
Nudge.EVERY = 4 * 3600

function Nudge.enabled(store)
    return store:readSetting("nudge") ~= false
end

-- Builds the nudge text from the saved shelves and each book's current progress.
function Nudge.text(store, now)
    local books = {}
    for path, s in pairs(store:readSetting("books") or {}) do
        if s.shelf == "now" and s.target and s.pages and lfs.attributes(path, "mode") == "file" then
            local percent = 0
            if DocSettings:hasSidecarFile(path) then
                percent = DocSettings:open(path):readSetting("percent_finished") or 0
            end
            local seconds_left = Model.secondsLeft{ pages = s.pages, percent = percent, spp = s.spp }
            table.insert(books, { title = s.title or path:match("([^/]+)$"), target = s.target, seconds_left = seconds_left })
        end
    end
    return Model.nudge(books, now)
end

function Nudge.onWake()
    local store = Store.open("planner")
    if not Nudge.enabled(store) then return end
    local now = os.time()
    if Model.clockLooksWrong(now) then return end
    local last = store:readSetting("nudge_last") or 0
    if now - last < Nudge.EVERY then return end
    local text = Nudge.text(store, now)
    if not text then return end
    store:saveSetting("nudge_last", now)
    store:flush()
    UIManager:show(InfoMessage:new{ text = text, timeout = 4 })
end

return Nudge
