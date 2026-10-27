-- Development only: drives the chess screen through a short game and saves a screenshot
-- after each step. Started when KOReader runs with CARTA_AUTOTEST=<output folder>.
local Device = require("device")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")
local Screen = Device.screen

local M = {}

function M.run(outdir)
    -- KOReader's first-run notices would sit on top of the board in the screenshots.
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w and w.name ~= "filemanager" and w.modal ~= nil or (w and w.text and w.timeout ~= nil) then
            UIManager:close(w)
        end
    end
    local CartaScreen = require("carta_screen")
    local screen = CartaScreen:new{}
    UIManager:show(screen)
    local log = io.open(outdir .. "/log.txt", "w")
    local function note(s)
        log:write(s .. "\n"); log:flush()
        logger.info("carta autotest:", s)
    end

    local function tap(sqname)
        local x, y = screen:squareRect(sqname)
        local c = math.floor(screen.sq / 2)
        screen:onTap(nil, { pos = Geom:new{ x = x + c, y = y + c, w = 0, h = 0 } })
    end
    local function tapRect(r)
        screen:onTap(nil, { pos = Geom:new{ x = r.x + math.floor(r.w / 2), y = r.y + math.floor(r.h / 2), w = 0, h = 0 } })
    end
    local shots = 0
    local function shot(name)
        UIManager:forceRePaint()
        shots = shots + 1
        local path = string.format("%s/%02d-%s.png", outdir, shots, name)
        Screen:shot(path)
        note(string.format("shot %s | status=%s | mode=%s | results=%d | moves=%s",
            path, tostring(screen.status), screen.mode, #screen.results, table.concat(screen.sans, " ")))
    end

    local steps = {
        function() shot("start") end,
        function() tap("e2") end,
        function() shot("pawn-selected") end,
        function() tap("e4") end,
        function() shot("thinking") end,
        "wait",
        function() shot("reply") end,
        function() screen:runSearch("nf3") end,
        "wait",
        function() shot("after-search-nf3") end,
        function() screen:runSearch("b") end,
        function() shot("search-b") end,
        function() screen:onPageFwd(); screen:onPageFwd() end,
        function() shot("cursor-moved") end,
        function() screen:clearSelection(); screen:refresh("select") end,
        function() tap("g1") end,
        function() shot("knight-none-or-selected") end,
        function() screen:clearSelection(); tapRect(screen.hint_zones[1].rect) end,  -- undo
        function() shot("after-undo") end,
        function() screen:openMenu() end,
        function() shot("menu") end,
    }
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
                if screen.thinking and time.to_s(time.now() - t0) < 30 then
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
        UIManager:scheduleIn(0.4, next_step)
    end
    UIManager:scheduleIn(1, next_step)
end

return M
