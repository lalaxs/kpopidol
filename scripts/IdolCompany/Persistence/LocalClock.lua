local LocalClock = {}
LocalClock.__index = LocalClock

function LocalClock.New()
    local self = setmetatable({}, LocalClock)
    self.elapsed = 0
    self.lastDelta = 0
    self.source = "local"
    return self
end

function LocalClock:Advance(delta)
    self.lastDelta = math.max(0, tonumber(delta) or 0)
    self.elapsed = self.elapsed + self.lastDelta
    return self.lastDelta
end

function LocalClock:GetDelta()
    return self.lastDelta
end

function LocalClock:GetElapsed()
    return self.elapsed
end

function LocalClock:GetSource()
    return self.source
end

return LocalClock
