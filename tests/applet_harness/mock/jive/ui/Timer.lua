-- Mock of jive.ui.Timer with a harness-driven clock.
-- Fidelity to the real jive.ui.Timer (verified against
-- LMS-Community/squeezeplay src/squeezeplay/share/jive/ui/Timer.lua):
-- * timers repeat by default (once=false)
-- * _runTimer fires every due timer in a while loop, rescheduling
--   repeating timers at expires+interval (or now+interval when late)
-- * callbacks are pcall-wrapped; errors are logged as "timer error: ..."
--   and the timer keeps running
local Timer = {}

Timer.all = {}

function Timer.new(ms, fn, once)
    local t = { ms = ms, fn = fn, once = once, running = false, due = nil }
    function t:start() self.running = true; self.due = (_G.__framework.now or 0) + self.ms end
    function t:stop() self.running = false; self.due = nil end
    function t:restart(ms)
        if ms then self.ms = ms end
        self.running = true
        self.due = (_G.__framework.now or 0) + self.ms
    end
    function t:isRunning() return self.running end
    function t:setInterval(ms)
        self.ms = ms
        if self.running then self:restart(ms) end
    end
    table.insert(Timer.all, t)
    return t
end

setmetatable(Timer, { __call = function(_, ms, fn, once) return Timer.new(ms, fn, once) end })

local function recordTimerError(err)
    if _G.log and _G.log.warns then
        table.insert(_G.log.warns, "timer error: " .. tostring(err))
    end
    print("  [jive timer error] " .. tostring(err))
end

-- Advance the mock clock and fire due timers like the real _runTimer:
-- every due timer fires (repeating timers reschedule and can fire again
-- within the same advance), callbacks run under pcall.
function Timer.advance(deltaMs)
    local target = (_G.__framework.now or 0) + deltaMs
    local guard = 0
    while true do
        guard = guard + 1
        if guard > 100000 then error("Timer.advance runaway") end
        -- find the earliest due timer
        local earliest = nil
        for _, t in ipairs(Timer.all) do
            if t.running and t.due and t.due <= target then
                if not earliest or t.due < earliest.due then
                    earliest = t
                end
            end
        end
        if not earliest then break end
        local now = earliest.due
        _G.__framework.now = now
        if earliest.once then
            earliest:stop()
        else
            local nextDue = earliest.due + earliest.ms
            if nextDue < now then nextDue = now + earliest.ms end
            earliest.due = nextDue
        end
        local ok, err = pcall(earliest.fn)
        if not ok then
            recordTimerError(err)
        end
    end
    _G.__framework.now = target
end

return Timer
