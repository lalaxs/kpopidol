local CharacterEditor = require("IdolCompany.CharacterEditor")
local CharacterRenderer = require("IdolCompany.CharacterRenderer")
local Common = require("IdolCompany.Drawing.Common")

local RoomRenderer = {}
-- 房间 = 壁纸区 + 地板区。地板以上是墙，暂不放装饰。
local ROOM_VIEWPORT = { x = 0, y = 0.228, w = 1, h = 0.485 }
RoomRenderer.ROOM_VIEWPORT = ROOM_VIEWPORT
RoomRenderer.FLOOR_RATIO = 0.70

local FillRect = Common.FillRect

-- 五个房间各自一面淡墙色和一块淡地板。
local ROOM_PALETTE = {
    office = {
        wall = { 255, 232, 210, 255 },
        floor = { 236, 210, 186, 255 },
        edge = { 220, 188, 162, 255 },
    },
    practice = {
        wall = { 255, 228, 234, 255 },
        floor = { 236, 206, 196, 255 },
        edge = { 220, 184, 174, 255 },
    },
    studio = {
        wall = { 220, 228, 244, 255 },
        floor = { 210, 214, 228, 255 },
        edge = { 188, 194, 210, 255 },
    },
    classroom = {
        wall = { 255, 236, 214, 255 },
        floor = { 236, 214, 186, 255 },
        edge = { 220, 192, 162, 255 },
    },
    lounge = {
        wall = { 232, 224, 242, 255 },
        floor = { 220, 208, 226, 255 },
        edge = { 200, 188, 210, 255 },
    },
}

local function RoomBox(width, height)
    return width * ROOM_VIEWPORT.x, height * ROOM_VIEWPORT.y, width * ROOM_VIEWPORT.w, height * ROOM_VIEWPORT.h
end

local characterRenderer = CharacterRenderer.New(CharacterEditor.DrawCharacter)

local function SubmitRoomActor(actor, actorSimulation, activityX, activityY, activityWidth, activityHeight,
        roomX, roomY, roomWidth, roomHeight)
    local personX = activityX + activityWidth * actor.x
    local groundY = activityY + activityHeight * actor.y
    local scale = roomHeight / 620 * (0.52 + actor.y * 0.14) * 0.8
    characterRenderer:Submit(actor, personX, groundY, scale, actorSimulation:GetAnimationTime(actor),
        roomX, roomY, roomWidth, roomHeight, roomHeight)
end

local function DrawRoomShell(ctx, width, height, activeRoom)
    local x, y, w, h = RoomBox(width, height)
    local floorY = y + h * RoomRenderer.FLOOR_RATIO
    local floorH = math.max(1, height * 0.78 - floorY)
    local palette = ROOM_PALETTE[activeRoom] or ROOM_PALETTE.office
    -- 房间壳：墙铺到地板顶边，地板铺到操作卡上方。
    FillRect(ctx, 0, 0, width, floorY, palette.wall)
    FillRect(ctx, 0, floorY, width, floorH, palette.floor)
    FillRect(ctx, 0, floorY, width, math.max(6, h * 0.018), palette.edge)
    return x, y, w, h, floorY, floorH
end

local function DrawActors(simulation, x, y, w, h, floorY, floorH)
    if not simulation then return end
    for _, actor in ipairs(simulation:GetActors()) do
        SubmitRoomActor(actor, simulation,
            x, floorY, w, floorH, x, y, w, h)
    end
end

function RoomRenderer.Draw(ctx, fontId, width, height, simulation, activeRoom, elapsed, showLobby, practiceSimulation, officeManagerSimulation)
    characterRenderer:BeginFrame()
    if not showLobby then
        return
    end

    local x, y, w, h, floorY, floorH = DrawRoomShell(ctx, width, height, activeRoom)

    if activeRoom == "office" then
        DrawActors(officeManagerSimulation, x, y, w, h, floorY, floorH)
    elseif activeRoom == "practice" or activeRoom == "lounge" or activeRoom == "classroom" or activeRoom == "studio" then
        DrawActors(practiceSimulation, x, y, w, h, floorY, floorH)
    end

    characterRenderer:Flush(ctx, fontId)
end

function RoomRenderer.GetCharacterRenderStats()
    return characterRenderer:GetStats()
end

return RoomRenderer
