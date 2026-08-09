local CharacterEditor = require("IdolCompany.CharacterEditor")
local CharacterRenderer = require("IdolCompany.CharacterRenderer")

local RoomRenderer = {}

local COLORS = {
    backdrop = { 255, 235, 244, 255 },
    backdropPatchA = { 250, 222, 235, 255 },
    backdropPatchB = { 255, 244, 249, 255 },
    backdropPatchC = { 239, 219, 235, 255 },
    room = { 255, 250, 253, 255 },
    roomShade = { 245, 226, 238, 255 },
    floor = { 235, 211, 227, 255 },
    outline = { 61, 57, 52, 255 },
    shadow = { 105, 96, 81, 255 },
    selected = { 255, 225, 117, 255 },
    text = { 49, 46, 42, 255 },
    muted = { 92, 85, 73, 255 },
    white = { 255, 255, 255, 255 },
    wallLight = { 255, 253, 245, 255 },
    office = { 255, 202, 93, 255 },
    practice = { 117, 205, 151, 255 },
    screen = { 133, 158, 229, 255 },
    coral = { 237, 137, 137, 255 },
}

local ROOM_DATA = {
    { id = "office", x = 0.02, y = 0.13, w = 0.96, h = 0.35, color = COLORS.office },
    { id = "practice", x = 0.02, y = 0.51, w = 0.96, h = 0.35, color = COLORS.practice },
}

local function Color(color)
    return nvgRGBA(color[1], color[2], color[3], color[4] or 255)
end

local function FillRect(ctx, x, y, width, height, color)
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, width, height)
    nvgFillColor(ctx, Color(color))
    nvgFill(ctx)
end

local function StrokeRect(ctx, x, y, width, height, color, strokeWidth)
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, width, height)
    nvgStrokeColor(ctx, Color(color))
    nvgStrokeWidth(ctx, strokeWidth)
    nvgStroke(ctx)
end

local function Text(ctx, fontId, x, y, size, align, color, value)
    nvgFontFaceId(ctx, fontId)
    nvgFontSize(ctx, size)
    nvgTextAlign(ctx, align)
    nvgFillColor(ctx, Color(color))
    nvgText(ctx, x, y, value, nil)
end

local function DrawAbstractPatchwork(ctx, x, y, width, height, unit)
    FillRect(ctx, x, y, width, height, COLORS.backdrop)

    local patchWidth = math.max(16, unit * 1.55)
    local patchHeight = math.max(10, unit * 0.72)
    local rows = math.ceil(height / patchHeight)
    local columns = math.ceil(width / patchWidth)
    local patches = { COLORS.backdropPatchA, COLORS.backdropPatchB, COLORS.backdropPatchC }

    for row = 0, rows - 1 do
        local offset = row % 2 == 0 and 0 or patchWidth * 0.46
        for column = -1, columns do
            local patchIndex = (row * 2 + column) % #patches + 1
            FillRect(ctx, x + column * patchWidth + offset, y + row * patchHeight, patchWidth + 1, patchHeight + 1, patches[patchIndex])
        end
    end
end

local function DrawRoomShell(ctx, fontId, room, width, height, activeRoom)
    local x, y = room.x * width, room.y * height
    local roomWidth, roomHeight = room.w * width, room.h * height
    local selected = room.id == activeRoom

    FillRect(ctx, x + 5, y + 6, roomWidth, roomHeight, COLORS.shadow)
    FillRect(ctx, x, y, roomWidth, roomHeight, COLORS.room)
    FillRect(ctx, x + 4, y + 4, roomWidth - 8, roomHeight - 8, COLORS.roomShade)
    FillRect(ctx, x + 4, y + 4, roomWidth - 8, roomHeight * 0.22, room.color)
    FillRect(ctx, x + 4, y + roomHeight * 0.76, roomWidth - 8, roomHeight * 0.20, COLORS.floor)
    StrokeRect(ctx, x, y, roomWidth, roomHeight, COLORS.outline, selected and 4 or 3)

    return x, y, roomWidth, roomHeight
end

local function DrawPerson(ctx, x, y, size, color)
    FillRect(ctx, x - size * 0.14, y - size * 0.46, size * 0.28, size * 0.25, COLORS.outline)
    FillRect(ctx, x - size * 0.20, y - size * 0.18, size * 0.40, size * 0.44, color)
    FillRect(ctx, x - size * 0.25, y + size * 0.22, size * 0.16, size * 0.26, COLORS.outline)
    FillRect(ctx, x + size * 0.09, y + size * 0.22, size * 0.16, size * 0.26, COLORS.outline)
end

local function DrawActorDecoration(ctx, fontId, actor, personX, groundY, roomHeight)
    local bubbleWidth = math.max(38, roomHeight * 0.22)
    local bubbleHeight = math.max(15, roomHeight * 0.075)
    local bubbleY = groundY - roomHeight * (0.23 + actor.y * 0.035)
    if actor.dragged then bubbleY = groundY - roomHeight * 0.42 end
    FillRect(ctx, personX - bubbleWidth * 0.5 + 2, bubbleY + 2, bubbleWidth, bubbleHeight, COLORS.shadow)
    FillRect(ctx, personX - bubbleWidth * 0.5, bubbleY, bubbleWidth, bubbleHeight, COLORS.white)
    StrokeRect(ctx, personX - bubbleWidth * 0.5, bubbleY, bubbleWidth, bubbleHeight, COLORS.outline, 1)
    Text(ctx, fontId, personX, bubbleY + bubbleHeight * 0.52, math.max(7, roomHeight * 0.035),
        NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, COLORS.text, actor.stateLabel)
end

local characterRenderer = CharacterRenderer.New(
    CharacterEditor.DrawCharacter,
    DrawActorDecoration)

local function SubmitRoomActor(actor, actorSimulation, activityX, activityY, activityWidth, activityHeight,
        roomX, roomY, roomWidth, roomHeight, showLabel)
    local personX = activityX + activityWidth * actor.x
    local groundY = activityY + activityHeight * actor.y
    local scale = roomHeight / 760 * (0.46 + actor.y * 0.12)
    characterRenderer:Submit(actor, personX, groundY, scale, actorSimulation:GetAnimationTime(actor),
        roomX, roomY, roomWidth, roomHeight, roomHeight, showLabel)
end

local function DrawOffice(ctx, fontId, room, width, height, simulation, activeRoom, officeManagerSimulation)
    local x, y, roomWidth, roomHeight = DrawRoomShell(ctx, fontId, room, width, height, activeRoom)
    local contentY = y + roomHeight * 0.31
    local contentHeight = roomHeight * 0.40

    -- 左侧：档案柜与签约资料。
    FillRect(ctx, x + roomWidth * 0.06, contentY, roomWidth * 0.17, contentHeight, COLORS.outline)
    FillRect(ctx, x + roomWidth * 0.07, contentY + 3, roomWidth * 0.15, contentHeight - 6, COLORS.wallLight)
    for row = 1, 3 do
        local shelfY = contentY + contentHeight * row / 4
        FillRect(ctx, x + roomWidth * 0.075, shelfY, roomWidth * 0.14, 2, COLORS.outline)
        FillRect(ctx, x + roomWidth * 0.09, shelfY - contentHeight * 0.13, roomWidth * 0.018, contentHeight * 0.11, row == 2 and COLORS.coral or COLORS.office)
        FillRect(ctx, x + roomWidth * 0.12, shelfY - contentHeight * 0.13, roomWidth * 0.018, contentHeight * 0.11, COLORS.screen)
    end
    -- 中部：经营桌、终端和财务台账。
    local deskX, deskY = x + roomWidth * 0.38, contentY + contentHeight * 0.42
    FillRect(ctx, deskX, deskY, roomWidth * 0.25, roomHeight * 0.12, COLORS.outline)
    FillRect(ctx, deskX + 3, deskY + 3, roomWidth * 0.25 - 6, roomHeight * 0.08, COLORS.office)
    FillRect(ctx, deskX + roomWidth * 0.04, deskY - roomHeight * 0.13, roomWidth * 0.13, roomHeight * 0.14, COLORS.outline)
    FillRect(ctx, deskX + roomWidth * 0.045, deskY - roomHeight * 0.125, roomWidth * 0.12, roomHeight * 0.11, COLORS.screen)
    FillRect(ctx, deskX + roomWidth * 0.07, deskY + roomHeight * 0.11, roomWidth * 0.035, roomHeight * 0.14, COLORS.outline)
    FillRect(ctx, deskX + roomWidth * 0.19, deskY + roomHeight * 0.11, roomWidth * 0.035, roomHeight * 0.14, COLORS.outline)

    -- 右侧：实时经营看板。
    local boardX, boardY = x + roomWidth * 0.72, contentY
    local boardWidth = roomWidth * 0.21
    FillRect(ctx, boardX, boardY, boardWidth, contentHeight, COLORS.outline)
    FillRect(ctx, boardX + 3, boardY + 3, roomWidth * 0.21 - 6, contentHeight - 6, COLORS.white)

    -- 经纪人的脚底始终落在办公室下方地板带，并避开两侧柜体。
    if officeManagerSimulation then
        local actor = officeManagerSimulation:GetActors()[1]
        if actor then
            local activityX = x + roomWidth * 0.26
            local activityY = y + roomHeight * 0.79
            local activityWidth = roomWidth * 0.42
            local activityHeight = roomHeight * 0.14
            SubmitRoomActor(actor, officeManagerSimulation,
                activityX, activityY, activityWidth, activityHeight,
                x, y, roomWidth, roomHeight, true)
        end
    end
end

local function DrawPractice(ctx, fontId, room, width, height, simulation, activeRoom, practiceSimulation)
    local x, y, roomWidth, roomHeight = DrawRoomShell(ctx, fontId, room, width, height, activeRoom)
    local contentY = y + roomHeight * 0.31
    local contentHeight = roomHeight * 0.40

    -- 左侧：镜墙与把杆。
    FillRect(ctx, x + roomWidth * 0.06, contentY, roomWidth * 0.28, contentHeight, COLORS.outline)
    FillRect(ctx, x + roomWidth * 0.07, contentY + 3, roomWidth * 0.26, contentHeight - 6, COLORS.screen)
    FillRect(ctx, x + roomWidth * 0.195, contentY + 3, 2, contentHeight - 6, COLORS.white)
    FillRect(ctx, x + roomWidth * 0.075, contentY + contentHeight * 0.72, roomWidth * 0.25, 3, COLORS.office)

    -- 房间底部原有阴影带是唯一行走面。这里存的是脚底落点范围，
    -- 因此角色身体可以向上延伸，但任何状态下脚底都不会离开地板。
    local activityX = x + roomWidth * 0.08
    local activityY = y + roomHeight * 0.79
    local activityWidth = roomWidth * 0.78
    local activityHeight = roomHeight * 0.14
    FillRect(ctx, x + roomWidth * 0.38, contentY + contentHeight * 0.58, roomWidth * 0.40, roomHeight * 0.018, COLORS.practice)
    if practiceSimulation then
        local actors = practiceSimulation:GetActors()
        local showLabels = #actors <= 8
        for _, actor in ipairs(actors) do
            SubmitRoomActor(actor, practiceSimulation,
                activityX, activityY, activityWidth, activityHeight,
                x, y, roomWidth, roomHeight, showLabels)
        end
    end

    -- 右侧：音响与训练状态。
    local speakerX = x + roomWidth * 0.80
    for index = 0, 1 do
        local unitY = contentY + index * contentHeight * 0.48
        FillRect(ctx, speakerX, unitY, roomWidth * 0.10, contentHeight * 0.38, COLORS.outline)
        FillRect(ctx, speakerX + roomWidth * 0.018, unitY + contentHeight * 0.08, roomWidth * 0.064, contentHeight * 0.11, COLORS.coral)
        FillRect(ctx, speakerX + roomWidth * 0.028, unitY + contentHeight * 0.23, roomWidth * 0.044, contentHeight * 0.09, COLORS.office)
    end
end

function RoomRenderer.Draw(ctx, fontId, width, height, simulation, activeRoom, elapsed, showLobby, practiceSimulation, officeManagerSimulation)
    characterRenderer:BeginFrame()
    DrawAbstractPatchwork(ctx, 0, 0, width, height, math.max(18, width * 0.075))

    if not showLobby then
        FillRect(ctx, width * 0.18, height * 0.31, width * 0.64, height * 0.22, COLORS.outline)
        DrawAbstractPatchwork(ctx, width * 0.18 + 4, height * 0.31 + 4, width * 0.64 - 8, height * 0.22 - 8, math.max(14, width * 0.06))
        Text(ctx, fontId, width * 0.5, height * 0.40, math.min(width * 0.06, 24), NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, COLORS.text, "方块功能站")
        Text(ctx, fontId, width * 0.5, height * 0.46, math.min(width * 0.034, 13), NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, COLORS.muted, "选择下方功能继续经营")
        return
    end

    for _, room in ipairs(ROOM_DATA) do
        if room.id == activeRoom then
            local visibleRoom = {
                id = room.id,
                x = room.x,
                y = 0.16,
                w = room.w,
                h = 0.50,
                color = room.color,
            }
            if room.id == "office" then
                DrawOffice(ctx, fontId, visibleRoom, width, height, simulation, activeRoom, officeManagerSimulation)
            else
                DrawPractice(ctx, fontId, visibleRoom, width, height, simulation, activeRoom, practiceSimulation)
            end
        end
    end
    characterRenderer:Flush(ctx, fontId)
end

function RoomRenderer.GetCharacterRenderStats()
    return characterRenderer:GetStats()
end

return RoomRenderer
