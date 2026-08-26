local RoomInteraction = {}
RoomInteraction.__index = RoomInteraction

function RoomInteraction.New(deps)
    local self = setmetatable({}, RoomInteraction)
    self.deps = deps
    self.actor = nil
    self.actorSimulation = nil
    self.touchId = nil
    return self
end

function RoomInteraction:CanDrag()
    local page = self.deps.GetActivePage()
    local room = self.deps.GetActiveRoom()
    return (page == "rooms" or page == "lobby")
        and (room == "office" or room == "classroom" or room == "studio"
            or (type(room) == "string" and (room:find("^practice_") or room:find("^lounge_"))))
end

function RoomInteraction:GetDragContext(physicalX, physicalY)
    if not self:CanDrag() then return nil end
    local logicalX, logicalY = self.deps.ToLogical(physicalX, physicalY)
    local width, height = self.deps.GetLogicalScreenSize()
    local viewport = self.deps.GetRoomViewport()
    local roomY = height * viewport.y
    local roomHeight = height * viewport.h
    local floorY = roomY + roomHeight * self.deps.floorRatio
    local floorHeight = math.max(1, height * 0.78 - floorY)
    local room = self.deps.GetActiveRoom()
    local simulation = room == "office" and self.deps.GetOfficeSimulation() or self.deps.GetPracticeSimulation()

    return simulation, logicalX / width, (logicalY - floorY) / floorHeight
end

function RoomInteraction:BeginDrag(physicalX, physicalY)
    local simulation, x, y = self:GetDragContext(physicalX, physicalY)
    if not simulation then return false end
    local actor = simulation:FindActorAt(x, y)
    if not actor then return false end

    self.actor = actor
    self.actorSimulation = simulation
    self.moved = false
    self.startX, self.startY = physicalX, physicalY
    simulation:BeginDrag(actor, x, y)
    print("[ROOM] 拎起角色：" .. actor.name)
    return true
end

function RoomInteraction:UpdateDrag(physicalX, physicalY)
    if not self.actor or not self.actorSimulation then return end
    if not self.moved and (math.abs(physicalX - self.startX) + math.abs(physicalY - self.startY)) > 14 then
        self.moved = true
    end
    local simulation, x, y = self:GetDragContext(physicalX, physicalY)
    if simulation ~= self.actorSimulation then return end
    self.actorSimulation:DragTo(self.actor, x, y)
end

function RoomInteraction:EndDrag(released)
    if not self.actor or not self.actorSimulation then return end
    -- 轻点（未拖动）办公室经纪人且存在待领取的装修礼包 → 触发领取（不播放落地 gag）
    if not self.moved and self.deps.GetActiveRoom() == "office"
        and self.deps.IsGiftAvailable and self.deps.IsGiftAvailable()
        and self.deps.OnOfficeManagerTap then
        print("[ROOM] 点击经纪人领取装修礼包")
        self.actorSimulation:EndDrag(self.actor, false)
        self.actor = nil
        self.actorSimulation = nil
        self.deps.OnOfficeManagerTap()
        return
    end
    print("[ROOM] 放下角色：" .. self.actor.name)
    self.actorSimulation:EndDrag(self.actor, released ~= false)
    self.actor = nil
    self.actorSimulation = nil
end

function RoomInteraction:BeginTouch(touchId, x, y)
    if self.touchId ~= nil then return end
    if self:BeginDrag(x, y) then self.touchId = touchId end
end

function RoomInteraction:MoveTouch(touchId, x, y)
    if touchId == self.touchId then self:UpdateDrag(x, y) end
end

function RoomInteraction:EndTouch(touchId)
    if touchId ~= self.touchId then return end
    self.touchId = nil
    self:EndDrag()
end

function RoomInteraction:Cancel()
    local actor = self.actor
    local simulation = self.actorSimulation
    self.touchId = nil
    self.actor = nil
    self.actorSimulation = nil
    self.moved = false
    if actor and simulation then
        -- 安静取消：原地恢复，不触发下落/落地动画（弹窗、切页、异地登录等打断场景）
        if simulation.CancelDrag then
            simulation:CancelDrag(actor)
        else
            simulation:EndDrag(actor, false)
        end
    end
end

return RoomInteraction
