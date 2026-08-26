local Shared = require("IdolCompany.UI.Shared")

local RoomCoordinator = {}
RoomCoordinator.__index = RoomCoordinator

function RoomCoordinator.New(deps)
    local self = setmetatable({}, RoomCoordinator)
    self.deps = deps or {}
    return self
end

function RoomCoordinator:GetPracticeRooms()
    local simulation = self.deps.GetSimulation and self.deps.GetSimulation() or nil
    local rooms = simulation and simulation.state
        and simulation.state.rooms
        and simulation.state.rooms.practice
        and simulation.state.rooms.practice.rooms
    if type(rooms) ~= "table" or #rooms == 0 then
        return { { id = "practice_1", capacity = 6, teacherId = nil } }
    end
    return rooms
end

function RoomCoordinator:GetLoungeRooms()
    local simulation = self.deps.GetSimulation and self.deps.GetSimulation() or nil
    local rooms = simulation and simulation.state
        and simulation.state.rooms
        and simulation.state.rooms.lounge
        and simulation.state.rooms.lounge.rooms
    if type(rooms) ~= "table" or #rooms == 0 then
        return { { id = "lounge_1", capacity = 6 } }
    end
    return rooms
end

function RoomCoordinator:EnsureSelectedPracticeRoom()
    local rooms = self:GetPracticeRooms()
    local current = Shared.ui.selectedPracticeRoomId
    for _, room in ipairs(rooms) do
        if room.id == current then return current end
    end
    Shared.ui.selectedPracticeRoomId = rooms[1].id
    return rooms[1].id
end

function RoomCoordinator:EnsureSelectedLoungeRoom()
    local rooms = self:GetLoungeRooms()
    local current = Shared.ui.selectedLoungeRoomId
    for _, room in ipairs(rooms) do
        if room.id == current then return current end
    end
    Shared.ui.selectedLoungeRoomId = rooms[1].id
    return rooms[1].id
end

function RoomCoordinator:SelectPracticeRoom(roomId)
    Shared.ui.selectedPracticeRoomId = roomId or "practice_1"
end

function RoomCoordinator:SelectLoungeRoom(roomId)
    Shared.ui.selectedLoungeRoomId = roomId or "lounge_1"
end

function RoomCoordinator:SelectStudioSubTab(subTab)
    Shared.ui.studioSubTab = subTab or "record"
end

function RoomCoordinator:GetEffectiveRoom(room)
    if room == "practice" then return self:EnsureSelectedPracticeRoom() end
    if room == "lounge" then return self:EnsureSelectedLoungeRoom() end
    return room
end

return RoomCoordinator
