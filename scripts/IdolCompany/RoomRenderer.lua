local CharacterEditor = require("IdolCompany.CharacterEditor")
local CharacterRenderer = require("IdolCompany.CharacterRenderer")
local Common = require("IdolCompany.Drawing.Common")
local Catalogs = require("IdolCompany.Data.Catalogs")
local DecorService = require("IdolCompany.Domain.DecorService")

local RoomRenderer = {}
-- 房间 = 壁纸区 + 地板区。地板以上是墙，暂不放装饰。
local ROOM_VIEWPORT = { x = 0, y = 0.228, w = 1, h = 0.485 }
RoomRenderer.ROOM_VIEWPORT = ROOM_VIEWPORT
RoomRenderer.FLOOR_RATIO = 0.70

local FillRect = Common.FillRect

-- 五个房间各自一面淡墙色和一块淡地板。
local ROOM_PALETTE = {
    -- 背景统一用冷色调：偶像肤色为暖色（瓷白/暖杏/蜜桃等），
    -- 若背景同为暖色会与肤色融合导致看不清，因此办公室取冷灰蓝、练习室取薄荷青。
    office = {
        wall = { 233, 236, 241, 255 },
        floor = { 211, 217, 226, 255 },
        edge = { 187, 195, 207, 255 },
    },
    practice = {
        wall = { 231, 241, 235, 255 },
        floor = { 209, 225, 216, 255 },
        edge = { 184, 204, 192, 255 },
    },
    studio = {
        wall = { 220, 228, 244, 255 },
        floor = { 210, 214, 228, 255 },
        edge = { 188, 194, 210, 255 },
    },
    classroom = {
        wall = { 226, 240, 240, 255 },
        floor = { 205, 222, 223, 255 },
        edge = { 180, 201, 202, 255 },
    },
    lounge = {
        wall = { 232, 224, 242, 255 },
        floor = { 220, 208, 226, 255 },
        edge = { 200, 188, 210, 255 },
    },
}

local function RoomBox(width, height)
    -- 读取导出表：main 层可动态替换视口（如练习/休息挂机时底图上抬）
    local vp = RoomRenderer.ROOM_VIEWPORT or ROOM_VIEWPORT
    return width * vp.x, height * vp.y, width * vp.w, height * vp.h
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
    local x, y, w, h, floorY, floorH = RoomRenderer.GetRoomMetrics(width, height)
    local palette = ROOM_PALETTE[activeRoom] or ROOM_PALETTE.office
    -- 房间壳：墙铺到地板顶边，地板铺到操作卡上方。
    FillRect(ctx, 0, 0, width, floorY, palette.wall)
    FillRect(ctx, 0, floorY, width, floorH, palette.floor)
    FillRect(ctx, 0, floorY, width, math.max(6, h * 0.018), palette.edge)
    return x, y, w, h, floorY, floorH
end

--- 房间几何（墙/地板分界）：渲染与装修模式交互共用
function RoomRenderer.GetRoomMetrics(width, height)
    local x, y, w, h = RoomBox(width, height)
    local floorY = y + h * RoomRenderer.FLOOR_RATIO
    local floorH = math.max(1, height * 0.78 - floorY)
    return x, y, w, h, floorY, floorH
end

local function DrawActors(simulation, x, y, w, h, floorY, floorH)
    if not simulation then return end
    for _, actor in ipairs(simulation:GetActors()) do
        SubmitRoomActor(actor, simulation,
            x, floorY, w, floorH, x, y, w, h)
    end
end

-- ===== 房间装饰渲染 =====
-- 三类装饰层按「背景 → 墙面 → 落地」顺序绘制，落地件最后画（压在墙地交界上）。
-- 装饰为程序化方块绘制（Drawing/Decor），与角色扁平风格统一。

local DecorDrawing = require("IdolCompany.Drawing.Decor")

local LAYER_ORDER = { "backdrop", "wall", "floor" }

--- 槽位屏幕矩形：返回 rx, ry, boxW, boxH（与 DrawDecor 同一套坐标算法，供交互命中复用）
function RoomRenderer.SlotRect(slot, item, width, floorY, floorH)
    local boxW = slot.w * width
    local boxH = boxW / (item.aspect or 1)
    local cx = slot.x * width
    local rx = cx - boxW * 0.5
    if slot.layer == "floor" then
        local gy = floorY + slot.y * floorH
        return rx, gy - boxH, boxW, boxH
    end
    local cy = slot.y * floorY
    return rx, cy - boxH * 0.5, boxW, boxH
end

local function DrawDecor(ctx, fontId, simulation, activeRoom, width, floorY, floorH)
    if not simulation or not simulation.state then return end
    local list = DecorService.GetRoomDecorList(simulation.state, activeRoom)
    for _, layer in ipairs(LAYER_ORDER) do
        for _, entry in ipairs(list) do
            if entry.slot.layer == layer then
                local item, slot = entry.item, entry.slot
                local rx, ry, boxW, boxH = RoomRenderer.SlotRect(slot, item, width, floorY, floorH)
                DecorDrawing.Draw(ctx, fontId, item.id, rx, ry, boxW, boxH)
            end
        end
    end
end

RoomRenderer.DrawDecor = DrawDecor

function RoomRenderer.Draw(ctx, fontId, width, height, simulation, activeRoom, elapsed, showLobby, practiceSimulation, officeManagerSimulation)
    characterRenderer:BeginFrame()
    if not showLobby then
        return
    end

    local x, y, w, h, floorY, floorH = DrawRoomShell(ctx, width, height, activeRoom)

    DrawDecor(ctx, fontId, simulation, activeRoom, width, floorY, floorH)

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
