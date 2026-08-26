local ClientEventHost = {}
ClientEventHost.__index = ClientEventHost

function ClientEventHost.New(handlers)
    local self = setmetatable({}, ClientEventHost)
    self.handlers = handlers or {}
    self.node = nil
    self.host = nil
    self.started = false
    return self
end

function ClientEventHost:Start(nvgContext)
    if self.started then return false end
    self.node = Node()
    self.host = self.node:CreateScriptObject("LuaScriptObject")
    if nvgContext and self.handlers.onNanoVGRender then
        self.host:SubscribeToEvent(nvgContext, "NanoVGRender", function(_, _, eventData)
            self.handlers.onNanoVGRender("NanoVGRender", eventData)
        end)
    end
    local subscriptions = {
        { "BeginFrame", "onBeginFrame" },
        { "MouseButtonDown", "onMouseButtonDown" },
        { "MouseMove", "onMouseMove" },
        { "MouseButtonUp", "onMouseButtonUp" },
        { "TouchBegin", "onTouchBegin" },
        { "TouchMove", "onTouchMove" },
        { "TouchEnd", "onTouchEnd" },
    }
    for _, subscription in ipairs(subscriptions) do
        local eventName, handlerName = subscription[1], subscription[2]
        local handler = self.handlers[handlerName]
        if handler then
            self.host:SubscribeToEvent(eventName, function(_, _, eventData)
                handler(eventName, eventData)
            end)
        end
    end
    self.started = true
    return true
end

function ClientEventHost:Stop()
    if not self.started and not self.node then return false end
    if self.host then
        self.host:UnsubscribeFromAllEvents()
    end
    if self.node then
        self.node:Dispose()
    end
    self.host = nil
    self.node = nil
    self.started = false
    return true
end

return ClientEventHost
