local Time = require("IdolCompany.Core.Time")

local AdvanceCoordinator = {}
AdvanceCoordinator.MAX_STEP = 60

function AdvanceCoordinator.Advance(state, wholeSeconds, advance)
    if wholeSeconds <= 0 then
        return false
    end

    local base = Time.AsUnix(state.now or Time.Now())
    local last = Time.AsUnix(state.lastTickAt or base)
    local now = base + wholeSeconds
    local dt = Time.ClampOfflineDelta(now - last)
    if dt <= 0 then
        state.now = now
        state.lastTickAt = now
        return false
    end

    local remain = dt
    local cursor = last
    while remain > 0 do
        local step = math.min(remain, AdvanceCoordinator.MAX_STEP)
        cursor = cursor + step
        state.now = cursor
        advance(step)
        remain = remain - step
    end

    state.now = now
    state.lastTickAt = now
    return true
end

return AdvanceCoordinator
