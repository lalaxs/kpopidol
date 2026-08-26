local ClientDisplayClock = {}
ClientDisplayClock.__index = ClientDisplayClock

function ClientDisplayClock.New(deps)
    local self = setmetatable({}, ClientDisplayClock)
    self.deps = deps or {}
    self.serverNowBase = nil
    self.stateNowBase = nil
    return self
end

function ClientDisplayClock:SetServerTimeBase(serverTime, stateNow)
    self.serverNowBase = tonumber(serverTime)
    self.stateNowBase = tonumber(stateNow)
end

function ClientDisplayClock:Reset()
    self.serverNowBase = nil
    self.stateNowBase = nil
end

function ClientDisplayClock:GetNow()
    local simulation = self.deps.GetSimulation()
    if self.serverNowBase and self.stateNowBase then
        local elapsed = os.time() - self.serverNowBase
        if elapsed >= 0 and elapsed <= self.deps.OfflineCap then
            local speed = tonumber(simulation.state.debugSpeed) or 1
            return self.stateNowBase + elapsed * speed
        end
    end
    return simulation.state.now or 0
end

return ClientDisplayClock
