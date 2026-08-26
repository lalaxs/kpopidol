local ClientDisplayMetrics = {}
ClientDisplayMetrics.__index = ClientDisplayMetrics

function ClientDisplayMetrics.New(deps)
    local self = setmetatable({}, ClientDisplayMetrics)
    self.deps = deps or {}
    return self
end

function ClientDisplayMetrics:GetGraphics()
    if type(self.deps.GetGraphics) == "function" then
        return self.deps.GetGraphics()
    end
    return self.deps.graphics or graphics
end

function ClientDisplayMetrics:GetDPR()
    local currentGraphics = self:GetGraphics()
    local dpr = currentGraphics and currentGraphics:GetDPR() or 1
    return dpr > 0 and dpr or 1
end

function ClientDisplayMetrics:ToLogical(x, y)
    local dpr = self:GetDPR()
    return x / dpr, y / dpr
end

function ClientDisplayMetrics:GetLogicalScreenSize()
    local currentGraphics = self:GetGraphics()
    local dpr = self:GetDPR()
    return currentGraphics:GetWidth() / dpr, currentGraphics:GetHeight() / dpr
end

function ClientDisplayMetrics:GetRoomViewport()
    local base = self.deps.GetBaseRoomViewport()
    local viewport = {
        x = base.x,
        y = base.y,
        w = base.w,
        h = base.h,
    }
    local taskLiftPx = self.deps.GetTaskLiftPx()
    if (taskLiftPx or 0) > 0 then
        local _, logicalHeight = self:GetLogicalScreenSize()
        if logicalHeight and logicalHeight > 0 then
            viewport.y = math.max(0.02, viewport.y - taskLiftPx / logicalHeight)
        end
    end
    return viewport
end

return ClientDisplayMetrics
