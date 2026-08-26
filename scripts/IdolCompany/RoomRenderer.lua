local CharacterEditor = require("IdolCompany.CharacterEditor")
local CharacterRenderer = require("IdolCompany.CharacterRenderer")
local Common = require("IdolCompany.Drawing.Common")
local Catalogs = require("IdolCompany.Data.Catalogs")
local DecorService = require("IdolCompany.Domain.DecorService")
local DecorDrawing = require("IdolCompany.Drawing.Decor")

local RoomRenderer = {}
-- 房间 = 壁纸区 + 地板区。地板以上是墙，暂不放装饰。
local ROOM_VIEWPORT = { x = 0, y = 0.228, w = 1, h = 0.485 }
RoomRenderer.ROOM_VIEWPORT = ROOM_VIEWPORT
RoomRenderer.FLOOR_RATIO = 0.70

local FillRect = Common.FillRect

-- 装修模式：视觉地板向下延伸覆盖信息条区域（避免露黑底）；角色行走区仍限原地板带
local decorMode = false

-- 五个房间各自一面淡墙色和一块淡地板。
local ROOM_PALETTE = {
    -- 背景统一用冷色调：偶像肤色为暖色（瓷白/暖杏/蜜桃等），
    -- 若背景同为暖色会与肤色融合导致看不清，因此办公室取冷灰蓝、练习室取薄荷青。
    office = {
        wall = { 233, 236, 241, 255 },
        floor = { 211, 217, 226, 255 },
    },
    practice = {
        wall = { 231, 241, 235, 255 },
        floor = { 209, 225, 216, 255 },
    },
    studio = {
        wall = { 220, 228, 244, 255 },
        floor = { 210, 214, 228, 255 },
    },
    classroom = {
        wall = { 226, 240, 240, 255 },
        floor = { 205, 222, 223, 255 },
    },
    lounge = {
        wall = { 232, 224, 242, 255 },
        floor = { 220, 208, 226, 255 },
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
    local visualLiftPixels = activityHeight * (actor.visualHeight or 0)
    characterRenderer:Submit(actor, personX, groundY, scale, actorSimulation:GetAnimationTime(actor),
        roomX, roomY, roomWidth, roomHeight, roomHeight, nil,
        visualLiftPixels, actor.squashX or 1, actor.squashY or 1)
end

local function RoomKind(roomId)
    if type(roomId) == "string" and roomId:find("^practice_") then return "practice" end
    if type(roomId) == "string" and roomId:find("^lounge_") then return "lounge" end
    return roomId
end

local function DrawRoomShell(ctx, width, height, activeRoom, simulation)
    local x, y, w, h, floorY, floorH = RoomRenderer.GetRoomMetrics(width, height)
    local palette = ROOM_PALETTE[RoomKind(activeRoom)] or ROOM_PALETTE.office
    -- 装修模式下把视觉地板延伸到屏幕底部（原信息条区域不再露黑底），
    -- 角色行走区仍用 floorY/floorH 原值，不会走进延伸区。
    local visualFloorH = floorH
    if decorMode then
        visualFloorH = math.max(visualFloorH, height - floorY)
    end
    -- 房间壳：墙铺到地板顶边，地板铺到操作卡上方（装修模式下延伸到屏幕底部）。
    FillRect(ctx, 0, 0, width, floorY, palette.wall)
    FillRect(ctx, 0, floorY, width, visualFloorH, palette.floor)
    -- 墙纸 / 地面：整面铺贴（替换式），铺在基础底色之上、摆设之下
    if simulation and simulation.state then
        local wallpaperId = DecorService.GetWallpaperId(simulation.state, activeRoom)
        if wallpaperId then
            DecorDrawing.Draw(ctx, nil, wallpaperId, 0, 0, width, floorY)
        end
        local floorId = DecorService.GetFloorId(simulation.state, activeRoom)
        if floorId then
            DecorDrawing.Draw(ctx, nil, floorId, 0, floorY, width, visualFloorH)
        end
    end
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
-- 绘制顺序：墙纸/地面整面铺贴 → 墙面摆设 → 地面摆设（地面件压在墙地交界上）。
-- 装饰为程序化方块绘制（Drawing/Decor），与角色扁平风格统一。

--- 可布局区域像素几何（渲染与装修模式交互共用）：
--- 墙面区 = WALL_TOP（屏高比例，向上扩张可摆范围）到地板顶边；
--- 地板区 = 地板顶边到操作卡上方。
function RoomRenderer.GetZoneMetrics(width, height)
    local x, y, w, h, floorY, floorH = RoomRenderer.GetRoomMetrics(width, height)
    local wallTop = math.max(0.02, height * DecorService.WALL_TOP)
    return { x = x, y = wallTop, w = w, h = floorY - wallTop }, { x = x, y = floorY, w = w, h = floorH }
end

-- 装修模式拖动移动时，隐藏被拖动物品在原位置的渲染（只保留跟随拖动的那个）
local hiddenItemId = nil

function RoomRenderer.SetHiddenItem(itemId)
    hiddenItemId = itemId
end

-- 装修模式：视觉地板向下延伸覆盖信息条区域（避免露黑底）；角色行走区仍限原地板带
function RoomRenderer.SetDecorMode(enabled)
    decorMode = enabled
end

function RoomRenderer.GetHiddenItem()
    return hiddenItemId
end

--- 自由摆放物品的屏幕矩形：返回 rx, ry, boxW, boxH
--- wall：x/y 为墙面区归一化中心；floor_item：x 为地板区归一化中心，y 为落地位置（矩形底边）。
function RoomRenderer.ItemRect(zone, item, nx, ny, width, height)
    local wall, floor = RoomRenderer.GetZoneMetrics(width, height)
    local boxW = (item.size or 0.12) * width
    local boxH = boxW / (item.aspect or 1)
    if zone == "wall" then
        local cx = wall.x + nx * wall.w
        local cy = wall.y + ny * wall.h
        return cx - boxW * 0.5, cy - boxH * 0.5, boxW, boxH
    end
    local cx = floor.x + nx * floor.w
    local bottom = floor.y + ny * floor.h
    return cx - boxW * 0.5, bottom - boxH, boxW, boxH
end

--- 已摆墙面/地面摆设的绘制（墙面件 → 地面件，地面件压在墙地交界上）
local function DrawPlacedItems(ctx, fontId, simulation, activeRoom, width, height)
    if not simulation or not simulation.state then return end
    local list = DecorService.GetRoomDecorList(simulation.state, activeRoom)
    for _, entry in ipairs(list) do
        local zone = entry.zone
        if zone == "wall" or zone == "floor_item" then
            if entry.item.id ~= hiddenItemId then
                local rx, ry, boxW, boxH = RoomRenderer.ItemRect(zone, entry.item, entry.x, entry.y, width, height)
                DecorDrawing.Draw(ctx, fontId, entry.item.id, rx, ry, boxW, boxH)
            end
        end
    end
end

RoomRenderer.DrawPlacedItems = DrawPlacedItems

function RoomRenderer.Draw(ctx, fontId, width, height, simulation, activeRoom, elapsed, showLobby, practiceSimulation, officeManagerSimulation,
        showActors)
    characterRenderer:BeginFrame()
    if not showLobby then
        return
    end

    local x, y, w, h, floorY, floorH = DrawRoomShell(ctx, width, height, activeRoom, simulation)

    DrawPlacedItems(ctx, fontId, simulation, activeRoom, width, height)

    local roomKind = RoomKind(activeRoom)
    if showActors ~= false then
        if roomKind == "office" then
            DrawActors(officeManagerSimulation, x, y, w, h, floorY, floorH)
        elseif roomKind == "practice" or roomKind == "lounge" or roomKind == "classroom" or roomKind == "studio" then
            DrawActors(practiceSimulation, x, y, w, h, floorY, floorH)
        end
    end

    characterRenderer:Flush(ctx, fontId)
end

function RoomRenderer.GetCharacterRenderStats()
    return characterRenderer:GetStats()
end

return RoomRenderer
