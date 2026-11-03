-- luacheck: no max line length
--[[--
Development only: helpers shared by the self-test suites in afterword/dev/suites/.

A suite is a module returning function(T) -> steps. Each step is either a function, or
{ wait = function() return done end, timeout = seconds, label = "..." } to wait for
something (an engine's move, a download). Useful fields and methods on T:
  T.hub                     the Afterword launcher, already shown
  T.current                 the screen under test (set it when you open one)
  T:open(app_id)            opens an app from the launcher and makes it T.current
  T:shot(name)              screenshot after a repaint, logged with a one-line summary
  T:check(name, ok, detail) logs "check <name>: ok" or "FAILED" (the run fails on FAILED)
  T:note(text)              logs a line
  T:tap(x, y)               a tap at screen coordinates on T.current
  T:tapCell(c, r)           a tap on T.current.board's cell or point (c, r)
  T:closeTop()              closes the topmost widget (a dialog, a QR code)
--]]

local Device = require("device")
local Geom = require("ui/geometry")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")
local Screen = Device.screen

local Harness = {}
Harness.__index = Harness

function Harness.new(outdir)
    local T = setmetatable({ outdir = outdir, shots = 0 }, Harness)
    T.log = io.open(outdir .. "/log.txt", "w")
    return T
end

function Harness:note(s)
    self.log:write(s .. "\n")
    self.log:flush()
    logger.info("afterword autotest:", s)
end

function Harness:check(name, ok, detail)
    self:note(string.format("check %s: %s%s", name, ok and "ok" or "FAILED", detail and (" (" .. tostring(detail) .. ")") or ""))
end

-- KOReader's own notices (first-run tips) would sit on top of the screenshots.
function Harness:closeNotices()
    for i = #UIManager._window_stack, 1, -1 do
        local w = UIManager._window_stack[i].widget
        if w and w.text and w.dismiss_callback == nil and w.name ~= "afterword_hub" and not w.board and not w.m then
            UIManager:close(w)
        end
    end
end

-- keep_notices: leave messages on screen (to photograph one of ours).
function Harness:shot(name, keep_notices)
    if not keep_notices then self:closeNotices() end
    UIManager:forceRePaint()
    self.shots = self.shots + 1
    local path = string.format("%s/%02d-%s.png", self.outdir, self.shots, name)
    Screen:shot(path)
    local summary = ""
    local cur = self.current
    if cur and cur.testSummary then
        local ok, s = pcall(cur.testSummary, cur)
        summary = ok and (" | " .. tostring(s)) or ""
    end
    self:note(string.format("%02d-%s%s", self.shots, name, summary))
end

function Harness:app(id)
    for _, a in ipairs(require("afterword/apps").apps) do if a.id == id then return a end end
end

function Harness:open(id)
    self.current = self.hub:openApp(self:app(id))
    return self.current
end

function Harness:tap(x, y)
    self.current:onTap(nil, { pos = Geom:new{ x = x, y = y, w = 0, h = 0 } })
end

function Harness:tapCell(c, r)
    local x, y = self.current.board:center(c, r)
    self:tap(x, y)
end

function Harness:closeTop()
    local top = UIManager._window_stack[#UIManager._window_stack].widget
    top.dismiss_callback = nil
    UIManager:close(top)
end

-- Runs the steps one after another, half a second apart, then quits KOReader.
function Harness:run(steps)
    local i = 0
    local next_step
    next_step = function()
        i = i + 1
        local s = steps[i]
        if not s then
            self:note("done")
            self.log:close()
            UIManager:quit()
            return
        end
        if type(s) == "table" and s.wait then
            local t0 = time.now()
            local limit = s.timeout or 30
            local function poll()
                local ok, done = pcall(s.wait)
                if ok and not done and time.to_s(time.now() - t0) < limit then
                    UIManager:scheduleIn(0.2, poll)
                else
                    self:note(string.format("%s after %.1fs%s", s.label or "waited", time.to_s(time.now() - t0),
                        (ok and done) and "" or " (timed out)"))
                    UIManager:scheduleIn(0.3, next_step)
                end
            end
            UIManager:scheduleIn(0.3, poll)
            return
        end
        local ok, err = pcall(s)
        if not ok then self:note("step " .. i .. " failed: " .. tostring(err)) end
        UIManager:scheduleIn(0.5, next_step)
    end
    UIManager:scheduleIn(0.5, next_step)
end

return Harness
