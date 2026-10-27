-- Development only: drives Carta through the hub, a short chess game and the board gallery,
-- saving a screenshot after each step. Runs when KOReader starts with CARTA_AUTOTEST=<folder>.
local Device = require("device")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")
local Screen = Device.screen

local M = {}

function M.run(outdir)
    -- KOReader's first-run notices would sit on top of the screenshots.
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w and w.text and w.timeout ~= nil then UIManager:close(w) end
    end
    require("carta/store").deleteAll()

    local log = io.open(outdir .. "/log.txt", "w")
    local function note(s)
        log:write(s .. "\n"); log:flush()
        logger.info("carta autotest:", s)
    end
    local shots = 0
    local current
    local function closeNotices()
        for i = #UIManager._window_stack, 1, -1 do
            local w = UIManager._window_stack[i].widget
            if w and w.text and w.name ~= "carta_hub" and not w.board then UIManager:close(w) end
        end
    end
    local function shot(name)
        closeNotices()
        UIManager:forceRePaint()
        shots = shots + 1
        local path = string.format("%s/%02d-%s.png", outdir, shots, name)
        Screen:shot(path)
        local info = ""
        if current and current.sans then
            info = string.format(" | status=%s | mode=%s | results=%d | moves=%s", tostring(current.status),
                current.mode, #current.results, table.concat(current.sans, " "))
        end
        note(string.format("%02d-%s%s", shots, name, info))
    end
    local function tapSquare(name)
        local b = current.board
        local x, y = b:center(name:byte(1) - 97, tonumber(name:sub(2, 2)) - 1)
        current:onTap(nil, { pos = Geom:new{ x = x, y = y, w = 0, h = 0 } })
    end

    local Hub = require("carta/hub")
    local hub = Hub:new{}
    local apps = require("carta/apps").apps

    local steps = {
        -- A chess game saved by the first version (settings/carta.lua) must carry over.
        function()
            local old = require("luasettings"):open(require("datastorage"):getSettingsDir() .. "/carta.lua")
            old:saveSetting("moves", { "e2e4", "e7e5" })
            old:flush()
            local chess = require("carta/games/chess/screen"):new{}
            note("migration: " .. ((table.concat(chess.sans, " ") == "e4 e5") and "ok" or
                ("FAILED, got '" .. table.concat(chess.sans, " ") .. "'")))
            chess:onClosing()
            require("carta/store").deleteAll()
        end,
        function() UIManager:show(hub); current = hub end,
        function() shot("hub") end,
        function() hub.filter = "co"; hub:rebuild(); hub:refresh("status") end,
        function() shot("hub-search-co") end,
        function() hub.filter = ""; hub:rebuild(); hub:onPageIdle(1); hub:onPageIdle(1) end,
        function() shot("hub-cursor") end,
        function()
            hub.cursor_app = 1
            current = hub:openApp(apps[1])
        end,
        function() shot("chess-start") end,
        function() tapSquare("e2") end,
        function() shot("chess-pawn-selected") end,
        function() tapSquare("e4") end,
        function() shot("chess-thinking") end,
        "wait",
        function() shot("chess-reply") end,
        function() current:runSearch("b") end,
        function() current:onPageFwd(); current:onPageFwd() end,
        function() shot("chess-search-cursor") end,
        function() current:clearSelection(); current:onHint("undo") end,
        function() shot("chess-after-undo") end,
        function() current:onClose(); current = hub end,
        function() shot("hub-after-chess") end,
    }
    for _, demo in ipairs({ "xiangqi", "go", "ganh", "caro" }) do
        table.insert(steps, function()
            current = require("carta/dev/gallery"):new{ demo = demo }
            UIManager:show(current)
        end)
        table.insert(steps, function() shot("gallery-" .. demo) end)
        table.insert(steps, function() current:onClose(); current = hub end)
    end

    local i = 0
    local next_step
    next_step = function()
        i = i + 1
        local s = steps[i]
        if not s then
            note("done")
            log:close()
            UIManager:quit()
            return
        end
        if s == "wait" then
            local t0 = time.now()
            local function poll()
                if current.thinker:busy() and time.to_s(time.now() - t0) < 30 then
                    UIManager:scheduleIn(0.2, poll)
                else
                    note(string.format("engine replied after %.1fs", time.to_s(time.now() - t0)))
                    UIManager:scheduleIn(0.3, next_step)
                end
            end
            UIManager:scheduleIn(0.3, poll)
            return
        end
        local ok, err = pcall(s)
        if not ok then note("step " .. i .. " failed: " .. tostring(err)) end
        UIManager:scheduleIn(0.5, next_step)
    end
    UIManager:scheduleIn(0.5, next_step)
end

return M
