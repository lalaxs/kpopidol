local ClientFrameLoop = {}
ClientFrameLoop.__index = ClientFrameLoop

function ClientFrameLoop.New(onFrame)
    local self = setmetatable({}, ClientFrameLoop)
    self.onFrame = onFrame
    self.started = false
    return self
end

function ClientFrameLoop:Start()
    if self.started then return false end
    self.started = true
    return true
end

function ClientFrameLoop:HandleFrame(eventType, eventData)
    if not self.started or type(self.onFrame) ~= "function" then return end
    local ok, err = pcall(self.onFrame, eventType, eventData)
    if not ok then
        print("[LUMEN] 主循环异常：" .. tostring(err))
    end
end

function ClientFrameLoop:Stop()
    if not self.started then return false end
    self.started = false
    self.onFrame = nil
    return true
end

return ClientFrameLoop
