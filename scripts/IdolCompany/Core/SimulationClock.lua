local SimulationClock = {}

function SimulationClock.ConsumeWholeSeconds(state, rawDelta)
    local speed = tonumber(state.debugSpeed) or 1
    local stepIn = math.max(0, (tonumber(rawDelta) or 0) * speed)
    state._tickFrac = (tonumber(state._tickFrac) or 0) + stepIn
    local whole = math.floor(state._tickFrac)
    state._tickFrac = state._tickFrac - whole
    return whole
end

return SimulationClock
