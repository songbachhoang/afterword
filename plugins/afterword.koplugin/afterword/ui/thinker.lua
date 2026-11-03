--[[--
Runs slow work (an engine search, later a sync) in short slices, so the screen keeps
answering taps. The work receives a `yield` function and must call it often; each call
hands control back to KOReader once the current slice is used up.
--]]

local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")

local Thinker = {}
Thinker.__index = Thinker

function Thinker.new(slice_ms)
    return setmetatable({ slice = time.ms(slice_ms or 120) }, Thinker)
end

function Thinker:busy()
    return self.co ~= nil
end

-- work(yield) returns a result; on_done(ok, result) runs afterwards, unless cancelled.
function Thinker:start(work, on_done)
    if self.co then return end
    self.cancelled = false
    self.co = coroutine.create(function()
        return work(function()
            if time.now() - self.slice_start > self.slice then coroutine.yield() end
        end)
    end)
    local step
    step = function()
        if not self.co then return end
        self.slice_start = time.now()
        local ok, result = coroutine.resume(self.co)
        if not ok then
            logger.err("afterword: background work failed:", result)
            self.co = nil
            on_done(false, result)
        elseif coroutine.status(self.co) == "dead" then
            self.co = nil
            if not self.cancelled then on_done(true, result) end
        else
            UIManager:scheduleIn(0.01, step)
        end
    end
    self.step = step
    -- A short delay lets the "thinking…" line reach the screen before the first slice.
    UIManager:scheduleIn(0.15, step)
end

-- stop() asks the work to finish early; the work then unwinds before we return.
function Thinker:cancel(stop)
    if not self.co then return end
    self.cancelled = true
    if stop then stop() end
    if self.step then UIManager:unschedule(self.step) end
    while self.co and coroutine.status(self.co) ~= "dead" do
        self.slice_start = time.now()
        coroutine.resume(self.co)
    end
    self.co = nil
end

return Thinker
