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
    simulation:BeginDrag(actor, x, y)
    print("[ROOM] 拎起角色：" .. actor.name)
    return true
end

function RoomInteraction:UpdateDrag(physicalX, physicalY)
    if not self.actor or not self.actorSimulation then return end
    local simulation, x, y = self:GetDragContext(physicalX, physicalY)
    if simulation ~= self.actorSimulation then return end
    self.actorSimulation:DragTo(self.actor, x, y)
end

function RoomInteraction:EndDrag()
    if not self.actor or not self.actorSimulation then return end
    print("[ROOM] 放下角色：" .. self.actor.name)
    self.actorSimulation:EndDrag(self.actor)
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
    self.touchId = nil
    self:EndDrag()
end

return RoomInteraction
