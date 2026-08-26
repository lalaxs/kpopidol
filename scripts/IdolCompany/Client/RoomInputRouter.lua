local RoomInputRouter = {}
RoomInputRouter.__index = RoomInputRouter

function RoomInputRouter.New(deps)
    local self = setmetatable({}, RoomInputRouter)
    self.deps = deps or {}
    return self
end

function RoomInputRouter:IsBlocked()
    return self.deps.IsSessionReplaced and self.deps.IsSessionReplaced() == true
end

function RoomInputRouter:IsDecorActive()
    return self.deps.DecorMode and self.deps.DecorMode.IsActive() == true
end

function RoomInputRouter:IsModalOpen()
    return self.deps.IsModalOpen and self.deps.IsModalOpen() == true
end

-- 指针悬停在 UI（按钮/弹窗/面板）上时，房间层不应响应输入，避免误拎起角色
function RoomInputRouter:IsPointerOverUI()
    return self.deps.IsPointerOverUI and self.deps.IsPointerOverUI() == true
end

function RoomInputRouter:ToLogical(x, y)
    return self.deps.ToLogical(x, y)
end

function RoomInputRouter:BeginDecorDrag(x, y)
    if self:IsModalOpen() then return end
    local lx, ly = self:ToLogical(x, y)
    local width, height = self.deps.GetLogicalScreenSize()
    self.deps.DecorMode.BeginDrag(lx, ly, width, height)
end

function RoomInputRouter:UpdateDecorDrag(x, y)
    if self:IsModalOpen() then return end
    local lx, ly = self:ToLogical(x, y)
    self.deps.DecorMode.UpdateDrag(lx, ly)
end

function RoomInputRouter:EndDecorDrag(x, y)
    if self:IsModalOpen() then return end
    local lx, ly = self:ToLogical(x, y)
    local width, height = self.deps.GetLogicalScreenSize()
    self.deps.DecorMode.EndDrag(lx, ly, width, height)
end

function RoomInputRouter:GetRoomInteraction()
    if type(self.deps.RoomInteraction) == "function" then
        return self.deps.RoomInteraction()
    end
    return self.deps.RoomInteraction
end

function RoomInputRouter:OnMouseDown(eventData)
    if self:IsBlocked() or eventData:GetInt("Button") ~= MOUSEB_LEFT then return end
    -- 装修模式的 UI 由 NanoVG 绘制（非 urhox-libs/UI），必须先于 IsPointerOverUI 处理，
    -- 否则残留的 UI hover 状态会拦截装修输入，导致无法点击页签/完成。
    if self:IsDecorActive() then
        return self:BeginDecorDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
    end
    if self:IsModalOpen() or self:IsPointerOverUI() then return end
    local roomInteraction = self:GetRoomInteraction()
    if roomInteraction then
        roomInteraction:BeginDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
    end
end

function RoomInputRouter:OnMouseMove(eventData)
    if self:IsBlocked() or self:IsModalOpen() then return end
    if self:IsDecorActive() then
        return self:UpdateDecorDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
    end
    local roomInteraction = self:GetRoomInteraction()
    if roomInteraction then
        roomInteraction:UpdateDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
    end
end

function RoomInputRouter:OnMouseUp(eventData)
    if self:IsBlocked() or eventData:GetInt("Button") ~= MOUSEB_LEFT then return end
    if self:IsDecorActive() then
        return self:EndDecorDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
    end
    local roomInteraction = self:GetRoomInteraction()
    if roomInteraction then
        -- 弹窗打开期间的收尾：安静取消拖拽，避免角色在弹窗关闭时触发下落
        if self:IsModalOpen() then
            roomInteraction:Cancel()
        else
            roomInteraction:EndDrag()
        end
    end
end

function RoomInputRouter:OnTouchBegin(eventData)
    if self:IsBlocked() then return end
    -- 同鼠标：装修模式优先于 IsPointerOverUI，避免残留 hover 拦截装修输入
    if self:IsDecorActive() then
        return self:BeginDecorDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
    end
    if self:IsModalOpen() or self:IsPointerOverUI() then return end
    local roomInteraction = self:GetRoomInteraction()
    if roomInteraction then
        roomInteraction:BeginTouch(
            eventData:GetInt("TouchID"), eventData:GetInt("X"), eventData:GetInt("Y"))
    end
end

function RoomInputRouter:OnTouchMove(eventData)
    if self:IsBlocked() or self:IsModalOpen() then return end
    if self:IsDecorActive() then
        return self:UpdateDecorDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
    end
    local roomInteraction = self:GetRoomInteraction()
    if roomInteraction then
        roomInteraction:MoveTouch(
            eventData:GetInt("TouchID"), eventData:GetInt("X"), eventData:GetInt("Y"))
    end
end

function RoomInputRouter:OnTouchEnd(eventData)
    if self:IsBlocked() then return end
    if self:IsDecorActive() then
        return self:EndDecorDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
    end
    local roomInteraction = self:GetRoomInteraction()
    if roomInteraction then
        -- 弹窗打开期间的收尾：安静取消拖拽，避免角色在弹窗关闭时触发下落
        if self:IsModalOpen() then
            roomInteraction:Cancel()
        else
            roomInteraction:EndTouch(eventData:GetInt("TouchID"))
        end
    end
end

return RoomInputRouter
