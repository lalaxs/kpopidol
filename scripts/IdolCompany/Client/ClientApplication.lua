local ClientApplication = {}
ClientApplication.__index = ClientApplication

function ClientApplication.New(deps)
    local self = setmetatable({}, ClientApplication)
    self.deps = deps or {}
    self.started = false
    return self
end

function ClientApplication:Start()
    if self.started then return false end
    if self.deps.initialize then
        local ok = self.deps.initialize()
        if ok == false then return false end
    end
    self.started = true
    return true
end

function ClientApplication:Stop()
    if not self.started then return false end
    if self.deps.shutdown then
        self.deps.shutdown()
    end
    self.started = false
    return true
end

return ClientApplication
