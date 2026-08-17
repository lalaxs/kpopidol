--[[ Character body / outfit ]]
local Common = require("IdolCompany.Drawing.Common")
local Face = require("IdolCompany.Drawing.Face")
local Color = Common.Color
local FillRect = Common.FillRect
local StrokeRect = Common.StrokeRect
local DarkenColor = Common.DarkenColor
local COLORS = Common.COLORS
local DrawBlockFace = Face.DrawBlockFace
local DrawBackHair = Face.DrawBackHair
local DrawFrontHair = Face.DrawFrontHair
local DrawGlasses = Face.DrawGlasses
local DrawBlockEyes = Face.DrawBlockEyes
local Body = {}

function Body.DrawOutfitUpper(ctx, config, cx, torsoY, torsoWidth, torsoHeight, scale)
    local color = config.outfitColor
    local dark = DarkenColor(color, 0.52)
    local bodyX = cx - torsoWidth * 0.5
    local beltY = torsoY + torsoHeight * 0.58

    -- 套装上衣必须延伸进裤腰；下装在前面已从腰部开始绘制，二者重叠以避免出现背景断层。
    FillRect(ctx, bodyX, torsoY, torsoWidth, torsoHeight + 7 * scale, color)
    if config.outfit == "school" then
        FillRect(ctx, bodyX, torsoY, torsoWidth, 12 * scale, COLORS.white)
        FillRect(ctx, cx - 18 * scale, torsoY + 18 * scale, 36 * scale, 9 * scale, { 224, 91, 110, 255 })
        FillRect(ctx, cx - 5 * scale, torsoY + 27 * scale, 10 * scale, 12 * scale, { 224, 91, 110, 255 })
    elseif config.outfit == "pop" then
        FillRect(ctx, bodyX - 7 * scale, torsoY + 6 * scale, torsoWidth + 14 * scale, 9 * scale, dark)
        FillRect(ctx, bodyX + 8 * scale, torsoY + 16 * scale, torsoWidth - 16 * scale, 7 * scale, { 255, 255, 255, 150 })
    elseif config.outfit == "practice" then
        FillRect(ctx, cx - 4 * scale, torsoY + 10 * scale, 8 * scale, torsoHeight * 0.52, COLORS.white)
        FillRect(ctx, bodyX + 8 * scale, torsoY + 17 * scale, torsoWidth - 16 * scale, 5 * scale, { 255, 255, 255, 150 })
    elseif config.outfit == "sailor" then
        FillRect(ctx, bodyX - 5 * scale, torsoY + 5 * scale, torsoWidth + 10 * scale, 10 * scale, COLORS.white)
        FillRect(ctx, cx - 22 * scale, torsoY + 19 * scale, 44 * scale, 7 * scale, dark)
        FillRect(ctx, cx - 5 * scale, torsoY + 26 * scale, 10 * scale, 15 * scale, { 246, 219, 159, 255 })
    elseif config.outfit == "stageTuxedo" then
        FillRect(ctx, bodyX + 5 * scale, torsoY + 14 * scale, torsoWidth * 0.38, 18 * scale, dark)
        FillRect(ctx, cx + 4 * scale, torsoY + 14 * scale, torsoWidth * 0.38, 18 * scale, dark)
        FillRect(ctx, cx - 16 * scale, torsoY + 23 * scale, 32 * scale, 7 * scale, { 246, 219, 159, 255 })
    elseif config.outfit == "cyberIdol" then
        FillRect(ctx, bodyX, torsoY + 14 * scale, 13 * scale, torsoHeight * 0.45, dark)
        FillRect(ctx, bodyX + torsoWidth - 13 * scale, torsoY + 14 * scale, 13 * scale, torsoHeight * 0.45, dark)
        FillRect(ctx, cx - 10 * scale, torsoY + 14 * scale, 20 * scale, 14 * scale, { 101, 220, 214, 255 })
    elseif config.outfit == "cheerPop" then
        FillRect(ctx, cx - 19 * scale, torsoY + 12 * scale, 38 * scale, 22 * scale, COLORS.white)
        FillRect(ctx, cx - 9 * scale, torsoY + 17 * scale, 18 * scale, 12 * scale, color)
    elseif config.outfit == "princeStage" then
        FillRect(ctx, bodyX - 5 * scale, torsoY + 4 * scale, torsoWidth + 10 * scale, 10 * scale, dark)
        FillRect(ctx, cx - 4 * scale, torsoY + 14 * scale, 8 * scale, torsoHeight * 0.50, { 246, 219, 159, 255 })
    elseif config.outfit == "streetIdol" then
        FillRect(ctx, bodyX - 7 * scale, torsoY + 5 * scale, torsoWidth + 14 * scale, 12 * scale, dark)
        FillRect(ctx, bodyX + 7 * scale, torsoY + 18 * scale, torsoWidth - 14 * scale, 7 * scale, { 101, 220, 214, 255 })
    elseif config.outfit == "concertSuit" then
        FillRect(ctx, bodyX, torsoY + 15 * scale, 14 * scale, torsoHeight * 0.62, dark)
        FillRect(ctx, bodyX + torsoWidth - 14 * scale, torsoY + 15 * scale, 14 * scale, torsoHeight * 0.62, dark)
        FillRect(ctx, cx - 4 * scale, torsoY + 17 * scale, 8 * scale, torsoHeight * 0.55, color)
    elseif config.outfit == "academyIdol" then
        FillRect(ctx, bodyX, torsoY, torsoWidth, 16 * scale, COLORS.white)
        FillRect(ctx, cx - 5 * scale, torsoY + 20 * scale, 10 * scale, 24 * scale, dark)
    end
    FillRect(ctx, bodyX, beltY, torsoWidth, 7 * scale, dark)
end

function Body.DrawBoundLowerBody(ctx, config, cx, baseY, torsoWidth, legHeight, scale, skinColor, pose, isOutfit)
    -- 每条腿从裤腰内部开始，裤子覆盖同一条腿的顶端；没有独立的“腿起点”或中间留白。
    -- 抬脚时整条腿连同对应裤管一起偏移，另一条腿保持落地。
    local lowerColor = isOutfit and config.outfitColor or config.bottomColor
    -- 裤腰上探进躯干、两条裤腿上探进裤腰：三个块面至少重叠 6px，绝不留出背景。
    local waistTop = baseY - legHeight - 14 * scale
    local waistHeight = 22 * scale
    local legWidth = torsoWidth * 0.42
    local legGap = torsoWidth - legWidth * 2
    local leftBaseX = cx - torsoWidth * 0.5
    local rightBaseX = leftBaseX + legWidth + legGap
    local legTop = waistTop + waistHeight - 8 * scale

    FillRect(ctx, leftBaseX, waistTop, torsoWidth, waistHeight, lowerColor)

    local outfitLowerStyle = "basic"
    if isOutfit then
        if config.outfit == "dress" or config.outfit == "school" or config.outfit == "sailor" or config.outfit == "cheerPop" then
            outfitLowerStyle = "skirt"
        elseif config.outfit == "pop" or config.outfit == "practice" or config.outfit == "stageTuxedo" then
            outfitLowerStyle = "shorts"
        else
            outfitLowerStyle = "pants"
        end
    end

    local function DrawLeg(legX, footLift)
        local footY = baseY - math.max(0, footLift)
        local legHeightValue = math.max(12 * scale, footY - legTop)
        local fullPants = outfitLowerStyle == "pants" or (not isOutfit and (
            config.bottom == "pants"
            or config.bottom == "slimPants"
            or config.bottom == "cargoPants"
            or config.bottom == "widePants"
            or config.bottom == "denimPants"
            or config.bottom == "stripePants"
            or config.bottom == "taperedPants"
        ))

        -- 腿部到末端保持连续：不绘制鞋底、脚掌或裤脚横条。
        -- 短裤仅覆盖上段，露出的部分仍是同一条连续腿；长裤则覆盖整条腿。
        FillRect(ctx, legX, legTop, legWidth, legHeightValue, skinColor)
        local pantsHeight = fullPants and legHeightValue or math.min(18 * scale, legHeightValue)
        if isOutfit and outfitLowerStyle == "shorts" then
            pantsHeight = legHeightValue * 0.52
        end
        FillRect(ctx, legX, legTop, legWidth, pantsHeight, lowerColor)
        if fullPants then
            FillRect(ctx, legX + legWidth * 0.12, legTop + legHeightValue * 0.46, legWidth * 0.76, 5 * scale, { 255, 255, 255, 72 })
        end
    end

    DrawLeg(leftBaseX + pose.leftLegX, pose.leftLegY)
    DrawLeg(rightBaseX + pose.rightLegX, pose.rightLegY)

    if not isOutfit and config.bottom == "overallShorts" then
        -- 背带短裤：分离的双裤管、中央围兜与两条背带，和普通短裤形成明确区别。
        local shortsTop = legTop - 4 * scale
        local shortsHeight = legHeight * 0.48
        local dark = DarkenColor(lowerColor, 0.48)
        local buckle = { 246, 219, 159, 255 }
        FillRect(ctx, leftBaseX - 2 * scale + pose.leftLegX, shortsTop, legWidth + 2 * scale, shortsHeight, lowerColor)
        FillRect(ctx, rightBaseX + pose.rightLegX, shortsTop, legWidth + 2 * scale, shortsHeight, lowerColor)
        FillRect(ctx, cx - torsoWidth * 0.28, shortsTop - 18 * scale, torsoWidth * 0.56, 21 * scale, lowerColor)
        FillRect(ctx, cx - torsoWidth * 0.39, shortsTop - 33 * scale, 8 * scale, 29 * scale, dark)
        FillRect(ctx, cx + torsoWidth * 0.39 - 8 * scale, shortsTop - 33 * scale, 8 * scale, 29 * scale, dark)
        FillRect(ctx, cx - torsoWidth * 0.39, shortsTop - 7 * scale, 10 * scale, 10 * scale, buckle)
        FillRect(ctx, cx + torsoWidth * 0.39 - 10 * scale, shortsTop - 7 * scale, 10 * scale, 10 * scale, buckle)
        FillRect(ctx, cx - 12 * scale, shortsTop - 8 * scale, 24 * scale, 5 * scale, dark)
        FillRect(ctx, leftBaseX - 2 * scale + pose.leftLegX, shortsTop + shortsHeight - 4 * scale, legWidth + 2 * scale, 4 * scale, dark)
        FillRect(ctx, rightBaseX + pose.rightLegX, shortsTop + shortsHeight - 4 * scale, legWidth + 2 * scale, 4 * scale, dark)
    elseif not isOutfit and config.bottom == "balloonBloomers" then
        -- 蓬蓬灯笼裤：两侧鼓出的圆润裤腿、横向褶皱和内收裤口。
        local bloomTop = legTop - 4 * scale
        local bloomHeight = legHeight * 0.62
        local dark = DarkenColor(lowerColor, 0.46)
        FillRect(ctx, leftBaseX - 8 * scale + pose.leftLegX, bloomTop, legWidth + 16 * scale, bloomHeight, lowerColor)
        FillRect(ctx, rightBaseX - 8 * scale + pose.rightLegX, bloomTop, legWidth + 16 * scale, bloomHeight, lowerColor)
        FillRect(ctx, leftBaseX - 4 * scale + pose.leftLegX, bloomTop + bloomHeight * 0.28, legWidth + 8 * scale, 4 * scale, { 255, 255, 255, 135 })
        FillRect(ctx, rightBaseX - 4 * scale + pose.rightLegX, bloomTop + bloomHeight * 0.28, legWidth + 8 * scale, 4 * scale, { 255, 255, 255, 135 })
        FillRect(ctx, leftBaseX + 2 * scale + pose.leftLegX, bloomTop + bloomHeight - 6 * scale, legWidth - 4 * scale, 6 * scale, dark)
        FillRect(ctx, rightBaseX + 2 * scale + pose.rightLegX, bloomTop + bloomHeight - 6 * scale, legWidth - 4 * scale, 6 * scale, dark)
    elseif not isOutfit and (config.bottom == "skirt" or config.bottom == "tieredSkirt") then
        -- 基础短裙必须覆盖两腿上段并向两侧外扩，显式形成裙摆轮廓而非两条裤管。
        local skirtWidth = config.bottom == "tieredSkirt" and torsoWidth * 1.18 or torsoWidth * 1.10
        local skirtX = cx - skirtWidth * 0.5
        local skirtTop = legTop - 5 * scale
        local skirtHeight = config.bottom == "tieredSkirt" and legHeight * 0.72 or legHeight * 0.60
        local dark = DarkenColor(lowerColor, 0.50)
        FillRect(ctx, skirtX, skirtTop, skirtWidth, skirtHeight, lowerColor)
        if config.bottom == "skirt" then
            for stripe = -2, 2 do
                FillRect(ctx, cx + stripe * 16 * scale - 2 * scale, skirtTop + 5 * scale, 4 * scale, skirtHeight - 9 * scale, { 255, 255, 255, 120 })
            end
        else
            FillRect(ctx, skirtX + 5 * scale, skirtTop + skirtHeight * 0.42, skirtWidth - 10 * scale, 5 * scale, { 255, 255, 255, 135 })
        end
        FillRect(ctx, skirtX, skirtTop + skirtHeight - 5 * scale, skirtWidth, 5 * scale, dark)
    elseif not isOutfit and config.bottom == "ribbonSkirt" then
        -- 丝带短裙：高腰褶裙为主体，蝴蝶结固定在腰线，垂带只落到裙摆内而非悬在腿部。
        local skirtWidth = torsoWidth * 1.16
        local skirtX = cx - skirtWidth * 0.5
        local skirtTop = legTop - 6 * scale
        local skirtHeight = legHeight * 0.66
        local dark = DarkenColor(lowerColor, 0.48)
        local ribbon = { 246, 219, 159, 255 }
        FillRect(ctx, skirtX, skirtTop, skirtWidth, skirtHeight, lowerColor)
        for stripe = -2, 2 do
            FillRect(ctx, cx + stripe * 16 * scale - 2 * scale, skirtTop + 7 * scale, 4 * scale, skirtHeight - 12 * scale, { 255, 255, 255, 105 })
        end
        FillRect(ctx, cx - 20 * scale, skirtTop + 5 * scale, 16 * scale, 10 * scale, ribbon)
        FillRect(ctx, cx + 4 * scale, skirtTop + 5 * scale, 16 * scale, 10 * scale, ribbon)
        FillRect(ctx, cx - 4 * scale, skirtTop + 4 * scale, 8 * scale, 13 * scale, dark)
        FillRect(ctx, cx - 10 * scale, skirtTop + 15 * scale, 5 * scale, 12 * scale, ribbon)
        FillRect(ctx, cx + 5 * scale, skirtTop + 15 * scale, 5 * scale, 12 * scale, ribbon)
        FillRect(ctx, skirtX, skirtTop + skirtHeight - 5 * scale, skirtWidth, 5 * scale, dark)
    elseif not isOutfit and config.bottom == "stageShorts" then
        local shortsHeight = legHeight * 0.52
        local dark = DarkenColor(lowerColor, 0.46)
        local shine = { 255, 255, 255, 155 }
        FillRect(ctx, leftBaseX + pose.leftLegX, legTop, legWidth, shortsHeight, lowerColor)
        FillRect(ctx, rightBaseX + pose.rightLegX, legTop, legWidth, shortsHeight, lowerColor)
        FillRect(ctx, leftBaseX + 4 * scale + pose.leftLegX, legTop + 5 * scale, 6 * scale, 7 * scale, shine)
        FillRect(ctx, rightBaseX + legWidth - 10 * scale + pose.rightLegX, legTop + 5 * scale, 6 * scale, 7 * scale, shine)
        FillRect(ctx, leftBaseX + pose.leftLegX, legTop + shortsHeight - 4 * scale, legWidth, 4 * scale, dark)
        FillRect(ctx, rightBaseX + pose.rightLegX, legTop + shortsHeight - 4 * scale, legWidth, 4 * scale, dark)
    elseif not isOutfit and config.bottom == "stripePants" then
        local stripe = { 246, 219, 159, 255 }
        FillRect(ctx, leftBaseX + legWidth * 0.46 + pose.leftLegX, legTop + 4 * scale, 4 * scale, legHeight - 8 * scale, stripe)
        FillRect(ctx, rightBaseX + legWidth * 0.46 + pose.rightLegX, legTop + 4 * scale, 4 * scale, legHeight - 8 * scale, stripe)
    elseif not isOutfit and config.bottom == "taperedPants" then
        local dark = DarkenColor(lowerColor, 0.42)
        local upperHeight = legHeight * 0.58
        local lowerWidth = legWidth * 0.78
        FillRect(ctx, leftBaseX - 3 * scale + pose.leftLegX, legTop, legWidth + 6 * scale, upperHeight, lowerColor)
        FillRect(ctx, rightBaseX - 3 * scale + pose.rightLegX, legTop, legWidth + 6 * scale, upperHeight, lowerColor)
        FillRect(ctx, leftBaseX + (legWidth - lowerWidth) * 0.5 + pose.leftLegX, legTop + upperHeight, lowerWidth, legHeight - upperHeight, lowerColor)
        FillRect(ctx, rightBaseX + (legWidth - lowerWidth) * 0.5 + pose.rightLegX, legTop + upperHeight, lowerWidth, legHeight - upperHeight, lowerColor)
        FillRect(ctx, leftBaseX + (legWidth - lowerWidth) * 0.5 + pose.leftLegX, legTop + legHeight - 5 * scale, lowerWidth, 5 * scale, dark)
        FillRect(ctx, rightBaseX + (legWidth - lowerWidth) * 0.5 + pose.rightLegX, legTop + legHeight - 5 * scale, lowerWidth, 5 * scale, dark)
    elseif not isOutfit and config.bottom == "denimPants" then
        local seam = DarkenColor(lowerColor, 0.50)
        FillRect(ctx, leftBaseX + 3 * scale + pose.leftLegX, legTop, 3 * scale, legHeight, seam)
        FillRect(ctx, rightBaseX + legWidth - 6 * scale + pose.rightLegX, legTop, 3 * scale, legHeight, seam)
    end

    if isOutfit and outfitLowerStyle == "skirt" then
        -- 裙装套装以独立裙摆覆盖双腿上段；仍保留两条腿的连续结构与动作位移。
        local skirtWidth = torsoWidth + 16 * scale
        local skirtX = cx - skirtWidth * 0.5
        local skirtTop = legTop - 3 * scale
        local skirtHeight = config.outfit == "dress" and legHeight * 0.74 or legHeight * 0.60
        local skirtDark = DarkenColor(lowerColor, 0.52)
        FillRect(ctx, skirtX, skirtTop, skirtWidth, skirtHeight, lowerColor)
        if config.outfit == "school" or config.outfit == "cheerPop" then
            for stripe = -2, 2 do
                FillRect(ctx, cx + stripe * 17 * scale - 2 * scale, skirtTop + 5 * scale, 4 * scale, skirtHeight - 9 * scale, { 255, 255, 255, 135 })
            end
        elseif config.outfit == "sailor" then
            FillRect(ctx, skirtX + 5 * scale, skirtTop + 6 * scale, skirtWidth - 10 * scale, 4 * scale, COLORS.white)
        elseif config.outfit == "dress" then
            FillRect(ctx, cx - 4 * scale, skirtTop + 5 * scale, 8 * scale, skirtHeight - 9 * scale, { 255, 255, 255, 115 })
        end
        FillRect(ctx, skirtX, skirtTop + skirtHeight - 5 * scale, skirtWidth, 5 * scale, skirtDark)
    elseif isOutfit and config.outfit == "streetIdol" then
        local pocket = DarkenColor(lowerColor, 0.44)
        FillRect(ctx, leftBaseX - 5 * scale + pose.leftLegX, legTop + legHeight * 0.38, 12 * scale, 14 * scale, pocket)
        FillRect(ctx, rightBaseX + legWidth - 7 * scale + pose.rightLegX, legTop + legHeight * 0.38, 12 * scale, 14 * scale, pocket)
    elseif isOutfit and config.outfit == "cyberIdol" then
        local tech = DarkenColor(lowerColor, 0.40)
        local glow = { 101, 220, 214, 255 }
        FillRect(ctx, leftBaseX + 4 * scale + pose.leftLegX, legTop + legHeight * 0.30, legWidth - 8 * scale, 4 * scale, glow)
        FillRect(ctx, rightBaseX + 4 * scale + pose.rightLegX, legTop + legHeight * 0.30, legWidth - 8 * scale, 4 * scale, glow)
        FillRect(ctx, leftBaseX + pose.leftLegX, legTop + legHeight * 0.54, 6 * scale, legHeight * 0.30, tech)
        FillRect(ctx, rightBaseX + legWidth - 6 * scale + pose.rightLegX, legTop + legHeight * 0.54, 6 * scale, legHeight * 0.30, tech)
    end
end

local IDLE_POSE = {
    id = "idle",
    offsetX = 0, offsetY = 0, floatY = 0,
    leftArmX = 0, leftArmY = 0, rightArmX = 0, rightArmY = 0,
    leftLegX = 0, leftLegY = 0, rightLegX = 0, rightLegY = 0,
    expression = "normal",
}

function Body.DrawBlockBody(ctx, config, cx, baseY, scale, skinColor, pose)
    pose = pose or IDLE_POSE
    nvgSave(ctx)
    nvgTranslate(ctx, 0, pose.floatY)
    local isMale = config.gender == "male"
    -- 男女形象使用不同的固定舞台比例：男偶像肩宽腿长，女偶像比例更轻巧。
    -- 头部与 DrawBlockFace 完全共用，确保切换时脸部不变。
    -- 缩小并缩短身体，保持头部尺寸不变，形成更可爱的头身比例。
    local legHeight = (isMale and 34 or 28) * scale
    local torsoHeight = (isMale and 70 or 66) * scale
    local torsoWidth = (isMale and 88 or 80) * scale
    local armSize = (isMale and 36 or 34) * scale
    cx = cx + pose.offsetX
    baseY = baseY + pose.offsetY
    local torsoY = baseY - legHeight - torsoHeight
    local headWidth = 132 * scale
    local headHeight = 124 * scale
    local headY = torsoY - headHeight

    -- 后发必须位于身体之后：完整发片从头部连续延伸至躯干背后，
    -- 前景身体会盖住中间区域，只留下自然的长发轮廓。
    DrawBackHair(ctx, config, cx - headWidth * 0.5, headY, headWidth, headHeight)

    local armOverlap = math.max(1, scale)
    local armY = torsoY + (torsoHeight - armSize) * 0.5
    FillRect(ctx, cx - torsoWidth * 0.5 - armSize + armOverlap + pose.leftArmX, armY + pose.leftArmY, armSize, armSize, skinColor)
    FillRect(ctx, cx + torsoWidth * 0.5 - armOverlap + pose.rightArmX, armY + pose.rightArmY, armSize, armSize, skinColor)
    if config.accessory == "glowBracelet" then
        -- 手环锚定在两条手臂下半段，使用与手臂相同的动作偏移，避免被错误绘制到身体外侧。
        local braceletHeight = math.max(4 * scale, armSize * 0.16)
        local braceletY = armY + armSize * 0.67
        FillRect(ctx, cx - torsoWidth * 0.5 - armSize + armOverlap + pose.leftArmX, braceletY + pose.leftArmY, armSize, braceletHeight, config.accessoryColor)
        FillRect(ctx, cx + torsoWidth * 0.5 - armOverlap + pose.rightArmX, braceletY + pose.rightArmY, armSize, braceletHeight, config.accessoryColor)
    end

    local isOutfit = config.outfit ~= "none"
    local legTop = baseY - legHeight
    local legWidth = torsoWidth * 0.42
    local legGap = torsoWidth - legWidth * 2
    local leftLegX = cx - torsoWidth * 0.5 + pose.leftLegX
    local rightLegX = cx - torsoWidth * 0.5 + legWidth + legGap + pose.rightLegX
    local leftLegTop = legTop + pose.leftLegY
    local rightLegTop = legTop + pose.rightLegY

    if not isOutfit then
        Body.DrawBoundLowerBody(ctx, config, cx, baseY, torsoWidth, legHeight, scale, skinColor, pose, false)
    end

    -- 旧分支禁用：基础搭配仅使用 DrawBoundLowerBody，避免重复绘制。
    if not isOutfit and false then
        if config.bottom == "skirt" then
            -- 百褶短裙：高腰、裙摆和褶线三层组成，腿部只从裙摆下露出。
            local skirtY = legTop - 12 * scale
            local skirtH = 28 * scale
            FillRect(ctx, leftLegX, leftLegTop + 16 * scale, legWidth, legHeight - 16 * scale, skinColor)
            FillRect(ctx, rightLegX, rightLegTop + 16 * scale, legWidth, legHeight - 16 * scale, skinColor)
            FillRect(ctx, cx - torsoWidth * 0.5, skirtY, torsoWidth, 7 * scale, DarkenColor(config.bottomColor, 0.72))
            FillRect(ctx, cx - torsoWidth * 0.5, skirtY + 7 * scale, torsoWidth, skirtH - 7 * scale, config.bottomColor)
            for stripe = -2, 2 do
                FillRect(ctx, cx + stripe * 17 * scale - 2 * scale, skirtY + 9 * scale, 4 * scale, skirtH - 11 * scale, { 255, 255, 255, 92 })
            end
            FillRect(ctx, cx - torsoWidth * 0.5, skirtY + skirtH - 4 * scale, torsoWidth, 4 * scale, DarkenColor(config.bottomColor, 0.82))
        elseif config.bottom == "shorts" then
            -- 夏装短裤：完整腰头和两个独立裤管，中央仅保留底色间距，不再绘制深色填块。
            local shortsY = legTop - 10 * scale
            local shortsH = 22 * scale
            local hemY = shortsY + shortsH - 4 * scale
            FillRect(ctx, cx - torsoWidth * 0.5, shortsY, torsoWidth, 6 * scale, DarkenColor(config.bottomColor, 0.72))
            FillRect(ctx, leftLegX, shortsY + 6 * scale, legWidth, shortsH - 6 * scale, config.bottomColor)
            FillRect(ctx, rightLegX, shortsY + 6 * scale, legWidth, shortsH - 6 * scale, config.bottomColor)
            FillRect(ctx, leftLegX, hemY, legWidth, 4 * scale, DarkenColor(config.bottomColor, 0.82))
            FillRect(ctx, rightLegX, hemY, legWidth, 4 * scale, DarkenColor(config.bottomColor, 0.82))
            FillRect(ctx, leftLegX, leftLegTop + 12 * scale, legWidth, legHeight - 12 * scale, skinColor)
            FillRect(ctx, rightLegX, rightLegTop + 12 * scale, legWidth, legHeight - 12 * scale, skinColor)
        elseif config.bottom == "cargoShorts" then
            -- 工装短裤：外扩侧袋、袋盖、对比色挂带与双层裤脚，形成强烈工装轮廓。
            local shortsY = legTop - 11 * scale
            local shortsH = 25 * scale
            local pocketColor = DarkenColor(config.bottomColor, 0.48)
            local strapColor = { 246, 219, 159, 255 }
            FillRect(ctx, cx - torsoWidth * 0.5, shortsY, torsoWidth, 7 * scale, pocketColor)
            FillRect(ctx, leftLegX, shortsY + 7 * scale, legWidth, shortsH - 7 * scale, config.bottomColor)
            FillRect(ctx, rightLegX, shortsY + 7 * scale, legWidth, shortsH - 7 * scale, config.bottomColor)
            FillRect(ctx, leftLegX - 8 * scale, shortsY + 10 * scale, 14 * scale, 12 * scale, pocketColor)
            FillRect(ctx, rightLegX + legWidth - 6 * scale, shortsY + 10 * scale, 14 * scale, 12 * scale, pocketColor)
            FillRect(ctx, leftLegX - 8 * scale, shortsY + 9 * scale, 14 * scale, 4 * scale, strapColor)
            FillRect(ctx, rightLegX + legWidth - 6 * scale, shortsY + 9 * scale, 14 * scale, 4 * scale, strapColor)
            FillRect(ctx, leftLegX + legWidth - 6 * scale, shortsY + 11 * scale, 4 * scale, 15 * scale, strapColor)
            FillRect(ctx, rightLegX + 2 * scale, shortsY + 11 * scale, 4 * scale, 15 * scale, strapColor)
            FillRect(ctx, leftLegX, shortsY + shortsH - 5 * scale, legWidth, 5 * scale, pocketColor)
            FillRect(ctx, rightLegX, shortsY + shortsH - 5 * scale, legWidth, 5 * scale, pocketColor)
            FillRect(ctx, leftLegX, leftLegTop + 14 * scale, legWidth, legHeight - 14 * scale, skinColor)
            FillRect(ctx, rightLegX, rightLegTop + 14 * scale, legWidth, legHeight - 14 * scale, skinColor)
        elseif config.bottom == "overallShorts" then
            -- 背带短裤：大围兜、贯穿上衣的粗背带、亮扣与外扩裤管。
            local shortsY = legTop - 10 * scale
            local shortsH = 23 * scale
            local darkBottom = DarkenColor(config.bottomColor, 0.48)
            local buckle = { 246, 219, 159, 255 }
            FillRect(ctx, leftLegX - 3 * scale, shortsY, legWidth + 3 * scale, shortsH, config.bottomColor)
            FillRect(ctx, rightLegX, shortsY, legWidth + 3 * scale, shortsH, config.bottomColor)
            FillRect(ctx, cx - torsoWidth * 0.33, shortsY - 31 * scale, torsoWidth * 0.66, 31 * scale, config.bottomColor)
            FillRect(ctx, cx - torsoWidth * 0.41, torsoY + 5 * scale, 9 * scale, shortsY - torsoY + 7 * scale, darkBottom)
            FillRect(ctx, cx + torsoWidth * 0.41 - 9 * scale, torsoY + 5 * scale, 9 * scale, shortsY - torsoY + 7 * scale, darkBottom)
            FillRect(ctx, cx - torsoWidth * 0.37, shortsY - 7 * scale, 10 * scale, 10 * scale, buckle)
            FillRect(ctx, cx + torsoWidth * 0.37 - 10 * scale, shortsY - 7 * scale, 10 * scale, 10 * scale, buckle)
            FillRect(ctx, cx - 11 * scale, shortsY - 21 * scale, 22 * scale, 6 * scale, darkBottom)
            FillRect(ctx, leftLegX - 3 * scale, shortsY + shortsH - 5 * scale, legWidth + 3 * scale, 5 * scale, darkBottom)
            FillRect(ctx, rightLegX, shortsY + shortsH - 5 * scale, legWidth + 3 * scale, 5 * scale, darkBottom)
            FillRect(ctx, leftLegX, leftLegTop + 13 * scale, legWidth, legHeight - 13 * scale, skinColor)
            FillRect(ctx, rightLegX, rightLegTop + 13 * scale, legWidth, legHeight - 13 * scale, skinColor)
        elseif config.bottom == "balloonBloomers" then
            -- 蓬蓬灯笼裤：明显外扩的鼓包、双褶皱、内收束脚与腰部荷叶边。
            local bloomY = legTop - 10 * scale
            local bloomH = 27 * scale
            local cuffColor = DarkenColor(config.bottomColor, 0.46)
            FillRect(ctx, cx - torsoWidth * 0.5, bloomY, torsoWidth, 7 * scale, cuffColor)
            FillRect(ctx, leftLegX - 8 * scale, bloomY + 7 * scale, legWidth + 16 * scale, bloomH - 7 * scale, config.bottomColor)
            FillRect(ctx, rightLegX - 8 * scale, bloomY + 7 * scale, legWidth + 16 * scale, bloomH - 7 * scale, config.bottomColor)
            FillRect(ctx, leftLegX - 4 * scale, bloomY + 12 * scale, legWidth + 8 * scale, 4 * scale, { 255, 255, 255, 140 })
            FillRect(ctx, rightLegX - 4 * scale, bloomY + 12 * scale, legWidth + 8 * scale, 4 * scale, { 255, 255, 255, 140 })
            FillRect(ctx, leftLegX - 4 * scale, bloomY + 20 * scale, legWidth + 8 * scale, 4 * scale, cuffColor)
            FillRect(ctx, rightLegX - 4 * scale, bloomY + 20 * scale, legWidth + 8 * scale, 4 * scale, cuffColor)
            FillRect(ctx, leftLegX + 2 * scale, bloomY + bloomH - 6 * scale, legWidth - 4 * scale, 6 * scale, cuffColor)
            FillRect(ctx, rightLegX + 2 * scale, bloomY + bloomH - 6 * scale, legWidth - 4 * scale, 6 * scale, cuffColor)
            FillRect(ctx, leftLegX, leftLegTop + 17 * scale, legWidth, legHeight - 17 * scale, skinColor)
            FillRect(ctx, rightLegX, rightLegTop + 17 * scale, legWidth, legHeight - 17 * scale, skinColor)
        elseif config.bottom == "tieredSkirt" then
            -- 双层蛋糕短裙：上窄下宽的两级裙摆、荷叶边与高对比横向装饰。
            local skirtY = legTop - 14 * scale
            local upperH = 14 * scale
            local lowerY = skirtY + upperH - 3 * scale
            local lowerH = 21 * scale
            local darkBottom = DarkenColor(config.bottomColor, 0.48)
            FillRect(ctx, leftLegX, leftLegTop + 19 * scale, legWidth, legHeight - 19 * scale, skinColor)
            FillRect(ctx, rightLegX, rightLegTop + 19 * scale, legWidth, legHeight - 19 * scale, skinColor)
            FillRect(ctx, cx - torsoWidth * 0.5, skirtY, torsoWidth, 7 * scale, darkBottom)
            FillRect(ctx, cx - torsoWidth * 0.34, skirtY + 7 * scale, torsoWidth * 0.68, upperH - 7 * scale, config.bottomColor)
            FillRect(ctx, cx - torsoWidth * 0.43, lowerY, torsoWidth * 0.86, 6 * scale, { 255, 255, 255, 155 })
            FillRect(ctx, cx - torsoWidth * 0.58, lowerY + 5 * scale, torsoWidth * 1.16, lowerH - 5 * scale, config.bottomColor)
            FillRect(ctx, cx - torsoWidth * 0.51, lowerY + 9 * scale, torsoWidth * 1.02, 4 * scale, { 255, 255, 255, 135 })
            FillRect(ctx, cx - torsoWidth * 0.58, lowerY + lowerH - 5 * scale, torsoWidth * 1.16, 5 * scale, darkBottom)
        elseif config.bottom == "slimPants" then
            -- 男偶像修身长裤：细腿型、纵向压线与高腰裤头，配合更长的腿部比例。
            local slimWidth = legWidth * 0.84
            local leftSlimX = leftLegX + (legWidth - slimWidth) * 0.5
            local rightSlimX = rightLegX + (legWidth - slimWidth) * 0.5
            local darkBottom = DarkenColor(config.bottomColor, 0.58)
            FillRect(ctx, cx - torsoWidth * 0.5, legTop - 7 * scale, torsoWidth, 9 * scale, darkBottom)
            FillRect(ctx, leftSlimX, leftLegTop, slimWidth, legHeight, config.bottomColor)
            FillRect(ctx, rightSlimX, rightLegTop, slimWidth, legHeight, config.bottomColor)
            FillRect(ctx, leftSlimX + slimWidth * 0.45, leftLegTop + 6 * scale, 3 * scale, legHeight - 10 * scale, { 255, 255, 255, 88 })
            FillRect(ctx, rightSlimX + slimWidth * 0.45, rightLegTop + 6 * scale, 3 * scale, legHeight - 10 * scale, { 255, 255, 255, 88 })
            FillRect(ctx, leftSlimX, leftLegTop + legHeight - 5 * scale, slimWidth, 5 * scale, darkBottom)
            FillRect(ctx, rightSlimX, rightLegTop + legHeight - 5 * scale, slimWidth, 5 * scale, darkBottom)
        elseif config.bottom == "cargoPants" then
            -- 舞台工装长裤：外扩裤型、侧袋、荧光挂带和加固裤脚。
            local darkBottom = DarkenColor(config.bottomColor, 0.46)
            local strap = { 246, 219, 159, 255 }
            FillRect(ctx, cx - torsoWidth * 0.5, legTop - 7 * scale, torsoWidth, 9 * scale, darkBottom)
            FillRect(ctx, leftLegX - 4 * scale, leftLegTop, legWidth + 8 * scale, legHeight, config.bottomColor)
            FillRect(ctx, rightLegX - 4 * scale, rightLegTop, legWidth + 8 * scale, legHeight, config.bottomColor)
            FillRect(ctx, leftLegX - 9 * scale, leftLegTop + legHeight * 0.34, 14 * scale, 15 * scale, darkBottom)
            FillRect(ctx, rightLegX + legWidth - 5 * scale, rightLegTop + legHeight * 0.34, 14 * scale, 15 * scale, darkBottom)
            FillRect(ctx, leftLegX - 7 * scale, leftLegTop + legHeight * 0.32, 10 * scale, 4 * scale, strap)
            FillRect(ctx, rightLegX + legWidth - 3 * scale, rightLegTop + legHeight * 0.32, 10 * scale, 4 * scale, strap)
            FillRect(ctx, leftLegX - 4 * scale, leftLegTop + legHeight - 5 * scale, legWidth + 8 * scale, 5 * scale, darkBottom)
            FillRect(ctx, rightLegX - 4 * scale, rightLegTop + legHeight - 5 * scale, legWidth + 8 * scale, 5 * scale, darkBottom)
        elseif config.bottom == "widePants" then
            -- 宽松阔腿裤：上窄下宽的分段轮廓与高对比裤脚。
            local darkBottom = DarkenColor(config.bottomColor, 0.48)
            FillRect(ctx, cx - torsoWidth * 0.5, legTop - 7 * scale, torsoWidth, 9 * scale, darkBottom)
            FillRect(ctx, leftLegX - 2 * scale, leftLegTop, legWidth + 4 * scale, legHeight * 0.44, config.bottomColor)
            FillRect(ctx, rightLegX - 2 * scale, rightLegTop, legWidth + 4 * scale, legHeight * 0.44, config.bottomColor)
            FillRect(ctx, leftLegX - 7 * scale, leftLegTop + legHeight * 0.44, legWidth + 14 * scale, legHeight * 0.56, config.bottomColor)
            FillRect(ctx, rightLegX - 7 * scale, rightLegTop + legHeight * 0.44, legWidth + 14 * scale, legHeight * 0.56, config.bottomColor)
            FillRect(ctx, leftLegX - 7 * scale, leftLegTop + legHeight - 5 * scale, legWidth + 14 * scale, 5 * scale, darkBottom)
            FillRect(ctx, rightLegX - 7 * scale, rightLegTop + legHeight - 5 * scale, legWidth + 14 * scale, 5 * scale, darkBottom)
        elseif config.bottom == "ribbonSkirt" then
            -- 女偶像丝带短裙：外扩裙摆、中央蝴蝶结与垂落丝带。
            local skirtY = legTop - 13 * scale
            local skirtH = 29 * scale
            local darkBottom = DarkenColor(config.bottomColor, 0.48)
            local ribbon = { 246, 219, 159, 255 }
            FillRect(ctx, leftLegX, leftLegTop + 18 * scale, legWidth, legHeight - 18 * scale, skinColor)
            FillRect(ctx, rightLegX, rightLegTop + 18 * scale, legWidth, legHeight - 18 * scale, skinColor)
            FillRect(ctx, cx - torsoWidth * 0.57, skirtY, torsoWidth * 1.14, 7 * scale, darkBottom)
            FillRect(ctx, cx - torsoWidth * 0.60, skirtY + 6 * scale, torsoWidth * 1.20, skirtH - 6 * scale, config.bottomColor)
            FillRect(ctx, cx - 18 * scale, skirtY + 8 * scale, 15 * scale, 10 * scale, ribbon)
            FillRect(ctx, cx + 3 * scale, skirtY + 8 * scale, 15 * scale, 10 * scale, ribbon)
            FillRect(ctx, cx - 4 * scale, skirtY + 7 * scale, 8 * scale, 16 * scale, darkBottom)
            FillRect(ctx, cx - 13 * scale, skirtY + 18 * scale, 5 * scale, 12 * scale, ribbon)
            FillRect(ctx, cx + 8 * scale, skirtY + 18 * scale, 5 * scale, 12 * scale, ribbon)
        elseif config.bottom == "stageShorts" then
            -- 女偶像亮片短裤：高腰短裤、双侧亮片与对比裤脚。
            local shortsY = legTop - 10 * scale
            local shortsH = 24 * scale
            local darkBottom = DarkenColor(config.bottomColor, 0.46)
            local shine = { 255, 255, 255, 155 }
            FillRect(ctx, cx - torsoWidth * 0.5, shortsY, torsoWidth, 7 * scale, darkBottom)
            FillRect(ctx, leftLegX, shortsY + 7 * scale, legWidth, shortsH - 7 * scale, config.bottomColor)
            FillRect(ctx, rightLegX, shortsY + 7 * scale, legWidth, shortsH - 7 * scale, config.bottomColor)
            FillRect(ctx, leftLegX + 4 * scale, shortsY + 10 * scale, 6 * scale, 7 * scale, shine)
            FillRect(ctx, rightLegX + legWidth - 10 * scale, shortsY + 10 * scale, 6 * scale, 7 * scale, shine)
            FillRect(ctx, leftLegX, shortsY + shortsH - 4 * scale, legWidth, 4 * scale, darkBottom)
            FillRect(ctx, rightLegX, shortsY + shortsH - 4 * scale, legWidth, 4 * scale, darkBottom)
            FillRect(ctx, leftLegX, leftLegTop + 14 * scale, legWidth, legHeight - 14 * scale, skinColor)
            FillRect(ctx, rightLegX, rightLegTop + 14 * scale, legWidth, legHeight - 14 * scale, skinColor)
        elseif config.bottom == "stripePants" then
            -- 男偶像条纹西裤：直筒裤型、纵向礼服条纹与高腰裤头。
            local darkBottom = DarkenColor(config.bottomColor, 0.48)
            local stripe = { 246, 219, 159, 255 }
            FillRect(ctx, cx - torsoWidth * 0.5, legTop - 7 * scale, torsoWidth, 9 * scale, darkBottom)
            FillRect(ctx, leftLegX, leftLegTop, legWidth, legHeight, config.bottomColor)
            FillRect(ctx, rightLegX, rightLegTop, legWidth, legHeight, config.bottomColor)
            FillRect(ctx, leftLegX + legWidth * 0.46, leftLegTop + 4 * scale, 4 * scale, legHeight - 8 * scale, stripe)
            FillRect(ctx, rightLegX + legWidth * 0.46, rightLegTop + 4 * scale, 4 * scale, legHeight - 8 * scale, stripe)
        elseif config.bottom == "taperedPants" then
            -- 男偶像束脚裤：上段略宽、下段收束，配合深色收口。
            local darkBottom = DarkenColor(config.bottomColor, 0.42)
            local upperHeight = legHeight * 0.58
            local lowerWidth = legWidth * 0.78
            FillRect(ctx, cx - torsoWidth * 0.5, legTop - 7 * scale, torsoWidth, 9 * scale, darkBottom)
            FillRect(ctx, leftLegX - 3 * scale, leftLegTop, legWidth + 6 * scale, upperHeight, config.bottomColor)
            FillRect(ctx, rightLegX - 3 * scale, rightLegTop, legWidth + 6 * scale, upperHeight, config.bottomColor)
            FillRect(ctx, leftLegX + (legWidth - lowerWidth) * 0.5, leftLegTop + upperHeight, lowerWidth, legHeight - upperHeight, config.bottomColor)
            FillRect(ctx, rightLegX + (legWidth - lowerWidth) * 0.5, rightLegTop + upperHeight, lowerWidth, legHeight - upperHeight, config.bottomColor)
            FillRect(ctx, leftLegX + (legWidth - lowerWidth) * 0.5, leftLegTop + legHeight - 5 * scale, lowerWidth, 5 * scale, darkBottom)
            FillRect(ctx, rightLegX + (legWidth - lowerWidth) * 0.5, rightLegTop + legHeight - 5 * scale, lowerWidth, 5 * scale, darkBottom)
        elseif config.bottom == "denimPants" then
            -- 通用牛仔裤：加固裤腰、膝部磨白与侧边缝线。
            local darkBottom = DarkenColor(config.bottomColor, 0.50)
            FillRect(ctx, cx - torsoWidth * 0.5, legTop - 7 * scale, torsoWidth, 9 * scale, darkBottom)
            FillRect(ctx, leftLegX, leftLegTop, legWidth, legHeight, config.bottomColor)
            FillRect(ctx, rightLegX, rightLegTop, legWidth, legHeight, config.bottomColor)
            FillRect(ctx, leftLegX + legWidth * 0.12, leftLegTop + legHeight * 0.45, legWidth * 0.76, 5 * scale, { 255, 255, 255, 105 })
            FillRect(ctx, rightLegX + legWidth * 0.12, rightLegTop + legHeight * 0.45, legWidth * 0.76, 5 * scale, { 255, 255, 255, 105 })
            FillRect(ctx, leftLegX + 3 * scale, leftLegTop, 3 * scale, legHeight, darkBottom)
            FillRect(ctx, rightLegX + legWidth - 6 * scale, rightLegTop, 3 * scale, legHeight, darkBottom)
        else
            FillRect(ctx, leftLegX, leftLegTop, legWidth, legHeight, config.bottomColor)
            FillRect(ctx, rightLegX, rightLegTop, legWidth, legHeight, config.bottomColor)
            local kneeInset = legWidth * 0.10
            local kneeWidth = legWidth - kneeInset * 2
            FillRect(ctx, leftLegX + kneeInset, leftLegTop + legHeight * 0.40, kneeWidth, 7 * scale, { 255, 255, 255, 72 })
            FillRect(ctx, rightLegX + kneeInset, rightLegTop + legHeight * 0.40, kneeWidth, 7 * scale, { 255, 255, 255, 72 })
            FillRect(ctx, leftLegX, leftLegTop, legWidth, 5 * scale, DarkenColor(config.bottomColor, 0.76))
            FillRect(ctx, rightLegX, rightLegTop, legWidth, 5 * scale, DarkenColor(config.bottomColor, 0.76))
        end
    else
        -- 套装覆盖基础上下装，只露出与躯干同外缘的短腿。
        local exposedLegHeight = legHeight * 0.34
        local exposedLegY = baseY - exposedLegHeight
        FillRect(ctx, leftLegX, exposedLegY + pose.leftLegY, legWidth, exposedLegHeight, skinColor)
        FillRect(ctx, rightLegX, exposedLegY + pose.rightLegY, legWidth, exposedLegHeight, skinColor)
    end

    if isOutfit then
        Body.DrawBoundLowerBody(ctx, config, cx, baseY, torsoWidth, legHeight, scale, skinColor, pose, true)
        Body.DrawOutfitUpper(ctx, config, cx, torsoY, torsoWidth, torsoHeight, scale)
    end

    if isOutfit and false then
        -- 旧套装裤腿分支禁用：所有套装改由 DrawBoundLowerBody 统一绘制腿裤。
        local outfitColor = config.outfitColor
        local darkOutfit = DarkenColor(outfitColor, 0.72)
        local bodyX = cx - torsoWidth * 0.5
        local bodyY = torsoY
        local waistY = torsoY + torsoHeight * 0.58
        local upperH = waistY - bodyY
        local lowerY = waistY + 6 * scale

        FillRect(ctx, bodyX, bodyY, torsoWidth, upperH, outfitColor)
        FillRect(ctx, bodyX, waistY, torsoWidth, 6 * scale, darkOutfit)

        if config.outfit == "princeStage" then
            -- 王子舞台礼服：立领、双排扣、肩章和修身长裤，突出男偶像正式舞台轮廓。
            local suitDark = DarkenColor(outfitColor, 0.42)
            local trim = { 246, 219, 159, 255 }
            FillRect(ctx, bodyX - 5 * scale, bodyY + 4 * scale, torsoWidth + 10 * scale, 10 * scale, suitDark)
            FillRect(ctx, cx - 17 * scale, bodyY + 5 * scale, 34 * scale, 12 * scale, trim)
            FillRect(ctx, cx - 4 * scale, bodyY + 14 * scale, 8 * scale, upperH - 12 * scale, trim)
            FillRect(ctx, cx - 25 * scale, bodyY + 30 * scale, 7 * scale, 7 * scale, trim)
            FillRect(ctx, cx + 18 * scale, bodyY + 30 * scale, 7 * scale, 7 * scale, trim)
            FillRect(ctx, bodyX, waistY - 3 * scale, torsoWidth, 8 * scale, suitDark)
            FillRect(ctx, leftLegX + legWidth * 0.10, lowerY, legWidth * 0.80, legHeight * 1.04, outfitColor)
            FillRect(ctx, rightLegX + legWidth * 0.10, lowerY, legWidth * 0.80, legHeight * 1.04, outfitColor)
            FillRect(ctx, leftLegX + legWidth * 0.10, lowerY + legHeight * 0.92, legWidth * 0.80, 5 * scale, suitDark)
            FillRect(ctx, rightLegX + legWidth * 0.10, lowerY + legHeight * 0.92, legWidth * 0.80, 5 * scale, suitDark)
        elseif config.outfit == "streetIdol" then
            -- 街头男团打歌服：撞色短外套、斜肩带、工装长裤和侧袋。
            local techDark = DarkenColor(outfitColor, 0.42)
            local accent = { 101, 220, 214, 255 }
            FillRect(ctx, bodyX - 7 * scale, bodyY + 5 * scale, torsoWidth + 14 * scale, 12 * scale, techDark)
            FillRect(ctx, bodyX + 7 * scale, bodyY + 18 * scale, torsoWidth - 14 * scale, 7 * scale, accent)
            FillRect(ctx, bodyX + 11 * scale, bodyY + 25 * scale, 8 * scale, upperH - 20 * scale, techDark)
            FillRect(ctx, bodyX, waistY - 4 * scale, torsoWidth, 9 * scale, techDark)
            FillRect(ctx, leftLegX - 3 * scale, lowerY, legWidth + 6 * scale, legHeight * 1.04, outfitColor)
            FillRect(ctx, rightLegX - 3 * scale, lowerY, legWidth + 6 * scale, legHeight * 1.04, outfitColor)
            FillRect(ctx, leftLegX - 8 * scale, lowerY + legHeight * 0.38, 13 * scale, 15 * scale, techDark)
            FillRect(ctx, rightLegX + legWidth - 5 * scale, lowerY + legHeight * 0.38, 13 * scale, 15 * scale, techDark)
            FillRect(ctx, leftLegX - 3 * scale, lowerY + legHeight * 0.92, legWidth + 6 * scale, 5 * scale, techDark)
            FillRect(ctx, rightLegX - 3 * scale, lowerY + legHeight * 0.92, legWidth + 6 * scale, 5 * scale, techDark)
        elseif config.outfit == "concertSuit" then
            -- 演唱会长外套：高领内搭、对比翻领、长燕尾和窄腿裤。
            local coatDark = DarkenColor(outfitColor, 0.48)
            local inner = { 255, 255, 255, 205 }
            FillRect(ctx, cx - 19 * scale, bodyY + 4 * scale, 38 * scale, 13 * scale, coatDark)
            FillRect(ctx, bodyX + 10 * scale, bodyY + 15 * scale, torsoWidth - 20 * scale, upperH - 8 * scale, inner)
            FillRect(ctx, bodyX, bodyY + 15 * scale, 14 * scale, upperH + 25 * scale, coatDark)
            FillRect(ctx, bodyX + torsoWidth - 14 * scale, bodyY + 15 * scale, 14 * scale, upperH + 25 * scale, coatDark)
            FillRect(ctx, cx - 4 * scale, bodyY + 17 * scale, 8 * scale, upperH + 24 * scale, outfitColor)
            FillRect(ctx, bodyX, waistY - 3 * scale, torsoWidth, 8 * scale, coatDark)
            FillRect(ctx, leftLegX + legWidth * 0.12, lowerY, legWidth * 0.76, legHeight * 1.04, outfitColor)
            FillRect(ctx, rightLegX + legWidth * 0.12, lowerY, legWidth * 0.76, legHeight * 1.04, outfitColor)
            FillRect(ctx, leftLegX + legWidth * 0.12, lowerY + legHeight * 0.92, legWidth * 0.76, 5 * scale, coatDark)
            FillRect(ctx, rightLegX + legWidth * 0.12, lowerY + legHeight * 0.92, legWidth * 0.76, 5 * scale, coatDark)
        elseif config.outfit == "academyIdol" then
            -- 学院风偶像制服：衬衫领、领带、徽章、针织腰封与直筒裤。
            local navy = DarkenColor(outfitColor, 0.44)
            local shirt = { 255, 255, 255, 220 }
            FillRect(ctx, bodyX, bodyY, torsoWidth, 16 * scale, shirt)
            FillRect(ctx, cx - 16 * scale, bodyY + 14 * scale, 32 * scale, 8 * scale, shirt)
            FillRect(ctx, cx - 5 * scale, bodyY + 21 * scale, 10 * scale, 25 * scale, navy)
            FillRect(ctx, bodyX + torsoWidth - 23 * scale, bodyY + 29 * scale, 9 * scale, 9 * scale, { 246, 219, 159, 255 })
            FillRect(ctx, bodyX, waistY - 4 * scale, torsoWidth, 10 * scale, navy)
            FillRect(ctx, leftLegX + legWidth * 0.06, lowerY, legWidth * 0.88, legHeight * 1.04, outfitColor)
            FillRect(ctx, rightLegX + legWidth * 0.06, lowerY, legWidth * 0.88, legHeight * 1.04, outfitColor)
            FillRect(ctx, leftLegX + legWidth * 0.06, lowerY + legHeight * 0.92, legWidth * 0.88, 5 * scale, navy)
            FillRect(ctx, rightLegX + legWidth * 0.06, lowerY + legHeight * 0.92, legWidth * 0.88, 5 * scale, navy)
        elseif config.outfit == "school" then
            -- 校园舞台装：白衬衫、宽领结、制服腰封与外扩百褶裙，形成明显校服轮廓。
            local skirtH = legHeight + 15 * scale
            local skirtX = bodyX - 8 * scale
            local skirtW = torsoWidth + 16 * scale
            local ribbonColor = { 224, 91, 110, 255 }
            FillRect(ctx, bodyX, bodyY, torsoWidth, 12 * scale, COLORS.white)
            FillRect(ctx, cx - 26 * scale, bodyY + 12 * scale, 52 * scale, 8 * scale, COLORS.white)
            FillRect(ctx, cx - 14 * scale, bodyY + 20 * scale, 28 * scale, 10 * scale, ribbonColor)
            FillRect(ctx, cx - 5 * scale, bodyY + 29 * scale, 10 * scale, 11 * scale, ribbonColor)
            FillRect(ctx, bodyX, waistY - 3 * scale, torsoWidth, 8 * scale, darkOutfit)
            FillRect(ctx, skirtX, lowerY, skirtW, skirtH, outfitColor)
            for stripe = -2, 2 do
                FillRect(ctx, cx + stripe * 18 * scale - 3 * scale, lowerY + 5 * scale, 6 * scale, skirtH - 9 * scale, { 255, 255, 255, 145 })
            end
            FillRect(ctx, skirtX, lowerY + skirtH - 5 * scale, skirtW, 5 * scale, darkOutfit)
        elseif config.outfit == "pop" then
            -- 甜酷打歌服：短夹克外扩肩线、亮色胸带、粗腰带与双侧短裤。
            local jacketDark = DarkenColor(outfitColor, 0.54)
            local metal = { 246, 219, 159, 255 }
            FillRect(ctx, bodyX - 7 * scale, bodyY + 6 * scale, torsoWidth + 14 * scale, 9 * scale, jacketDark)
            FillRect(ctx, bodyX + 7 * scale, bodyY + 15 * scale, torsoWidth - 14 * scale, 10 * scale, { 255, 255, 255, 170 })
            FillRect(ctx, cx - 5 * scale, bodyY + 6 * scale, 10 * scale, upperH - 8 * scale, jacketDark)
            FillRect(ctx, bodyX, waistY - 4 * scale, torsoWidth, 9 * scale, metal)
            FillRect(ctx, cx - 7 * scale, waistY - 3 * scale, 14 * scale, 7 * scale, jacketDark)
            FillRect(ctx, leftLegX - 3 * scale, lowerY + 5 * scale, legWidth + 3 * scale, legHeight * 0.72, outfitColor)
            FillRect(ctx, rightLegX, lowerY + 5 * scale, legWidth + 3 * scale, legHeight * 0.72, outfitColor)
            FillRect(ctx, leftLegX - 3 * scale, lowerY + 5 * scale, legWidth + 3 * scale, 5 * scale, jacketDark)
            FillRect(ctx, rightLegX, lowerY + 5 * scale, legWidth + 3 * scale, 5 * scale, jacketDark)
            FillRect(ctx, leftLegX - 3 * scale, lowerY + legHeight * 0.72, legWidth + 3 * scale, 5 * scale, jacketDark)
            FillRect(ctx, rightLegX, lowerY + legHeight * 0.72, legWidth + 3 * scale, 5 * scale, jacketDark)
        elseif config.outfit == "practice" then
            -- 偶像练习服：立领运动外套、拉链、双肩条纹与松紧短运动裤。
            local sportDark = DarkenColor(outfitColor, 0.48)
            local stripe = { 255, 255, 255, 190 }
            FillRect(ctx, cx - 20 * scale, bodyY + 4 * scale, 40 * scale, 9 * scale, sportDark)
            FillRect(ctx, bodyX, bodyY + 13 * scale, 12 * scale, upperH - 13 * scale, sportDark)
            FillRect(ctx, bodyX + torsoWidth - 12 * scale, bodyY + 13 * scale, 12 * scale, upperH - 13 * scale, sportDark)
            FillRect(ctx, bodyX + 8 * scale, bodyY + 17 * scale, torsoWidth - 16 * scale, 5 * scale, stripe)
            FillRect(ctx, cx - 4 * scale, bodyY + 13 * scale, 8 * scale, upperH - 10 * scale, stripe)
            FillRect(ctx, bodyX, waistY - 3 * scale, torsoWidth, 9 * scale, sportDark)
            FillRect(ctx, leftLegX - 2 * scale, lowerY + 6 * scale, legWidth + 2 * scale, legHeight * 0.70, outfitColor)
            FillRect(ctx, rightLegX, lowerY + 6 * scale, legWidth + 2 * scale, legHeight * 0.70, outfitColor)
            FillRect(ctx, leftLegX - 2 * scale, lowerY + 10 * scale, legWidth + 2 * scale, 4 * scale, stripe)
            FillRect(ctx, rightLegX, lowerY + 10 * scale, legWidth + 2 * scale, 4 * scale, stripe)
            FillRect(ctx, leftLegX - 2 * scale, lowerY + legHeight * 0.70, legWidth + 2 * scale, 5 * scale, sportDark)
            FillRect(ctx, rightLegX, lowerY + legHeight * 0.70, legWidth + 2 * scale, 5 * scale, sportDark)
        elseif config.outfit == "sailor" then
            -- 海盐水手演出服：横向大水手领、下垂领巾、袖口条纹与外扩裙摆。
            local skirtH = legHeight + 14 * scale
            local skirtX = bodyX - 9 * scale
            local skirtW = torsoWidth + 18 * scale
            local navy = DarkenColor(outfitColor, 0.48)
            local ribbon = { 246, 219, 159, 255 }
            FillRect(ctx, bodyX - 5 * scale, bodyY + 5 * scale, torsoWidth + 10 * scale, 10 * scale, COLORS.white)
            FillRect(ctx, bodyX + 6 * scale, bodyY + 15 * scale, torsoWidth - 12 * scale, 9 * scale, navy)
            FillRect(ctx, cx - 26 * scale, bodyY + 20 * scale, 52 * scale, 7 * scale, navy)
            FillRect(ctx, cx - 12 * scale, bodyY + 27 * scale, 24 * scale, 10 * scale, navy)
            FillRect(ctx, cx - 5 * scale, bodyY + 35 * scale, 10 * scale, 14 * scale, ribbon)
            FillRect(ctx, bodyX, waistY - 3 * scale, torsoWidth, 8 * scale, navy)
            FillRect(ctx, skirtX, lowerY, skirtW, skirtH, outfitColor)
            FillRect(ctx, skirtX + 5 * scale, lowerY + 5 * scale, skirtW - 10 * scale, 4 * scale, COLORS.white)
            FillRect(ctx, skirtX, lowerY + skirtH - 5 * scale, skirtW, 5 * scale, navy)
        elseif config.outfit == "stageTuxedo" then
            -- 舞台礼服短套装：外扩肩线、双层翻领、蝴蝶结、腰封与礼服短裤。
            local tuxedo = DarkenColor(outfitColor, 0.46)
            local beltColor = { 246, 219, 159, 255 }
            FillRect(ctx, bodyX - 6 * scale, bodyY + 5 * scale, torsoWidth + 12 * scale, 9 * scale, tuxedo)
            FillRect(ctx, bodyX + 5 * scale, bodyY + 14 * scale, torsoWidth * 0.38, 18 * scale, tuxedo)
            FillRect(ctx, cx + 4 * scale, bodyY + 14 * scale, torsoWidth * 0.38, 18 * scale, tuxedo)
            FillRect(ctx, cx - 18 * scale, bodyY + 22 * scale, 36 * scale, 8 * scale, beltColor)
            FillRect(ctx, cx - 5 * scale, bodyY + 30 * scale, 10 * scale, 9 * scale, tuxedo)
            FillRect(ctx, bodyX, waistY - 4 * scale, torsoWidth, 10 * scale, beltColor)
            FillRect(ctx, cx - 6 * scale, waistY - 2 * scale, 12 * scale, 6 * scale, tuxedo)
            FillRect(ctx, leftLegX - 3 * scale, lowerY + 6 * scale, legWidth + 3 * scale, legHeight * 0.66, outfitColor)
            FillRect(ctx, rightLegX, lowerY + 6 * scale, legWidth + 3 * scale, legHeight * 0.66, outfitColor)
            FillRect(ctx, leftLegX - 3 * scale, lowerY + legHeight * 0.66, legWidth + 3 * scale, 5 * scale, tuxedo)
            FillRect(ctx, rightLegX, lowerY + legHeight * 0.66, legWidth + 3 * scale, 5 * scale, tuxedo)
        elseif config.outfit == "cyberIdol" then
            -- 像素机能偶像装：不对称肩甲、荧光胸核、分段腰带、腿侧挂带。
            local techDark = DarkenColor(outfitColor, 0.40)
            local glow = { 101, 220, 214, 255 }
            FillRect(ctx, bodyX - 6 * scale, bodyY + 5 * scale, 24 * scale, 13 * scale, techDark)
            FillRect(ctx, bodyX + torsoWidth - 18 * scale, bodyY + 5 * scale, 24 * scale, 13 * scale, techDark)
            FillRect(ctx, bodyX, bodyY + 18 * scale, 13 * scale, upperH - 18 * scale, techDark)
            FillRect(ctx, bodyX + torsoWidth - 13 * scale, bodyY + 18 * scale, 13 * scale, upperH - 18 * scale, techDark)
            FillRect(ctx, cx - 14 * scale, bodyY + 14 * scale, 28 * scale, 20 * scale, glow)
            FillRect(ctx, cx - 6 * scale, bodyY + 20 * scale, 12 * scale, 8 * scale, COLORS.white)
            FillRect(ctx, bodyX, waistY - 3 * scale, torsoWidth, 9 * scale, techDark)
            FillRect(ctx, bodyX + 8 * scale, waistY, 14 * scale, 3 * scale, glow)
            FillRect(ctx, bodyX + torsoWidth - 22 * scale, waistY, 14 * scale, 3 * scale, glow)
            FillRect(ctx, leftLegX - 3 * scale, lowerY + 6 * scale, legWidth + 3 * scale, legHeight * 0.72, outfitColor)
            FillRect(ctx, rightLegX, lowerY + 6 * scale, legWidth + 3 * scale, legHeight * 0.72, outfitColor)
            FillRect(ctx, leftLegX - 3 * scale, lowerY + 16 * scale, 7 * scale, legHeight * 0.46, techDark)
            FillRect(ctx, rightLegX + legWidth - 4 * scale, lowerY + 16 * scale, 7 * scale, legHeight * 0.46, techDark)
            FillRect(ctx, leftLegX + 4 * scale, lowerY + 13 * scale, legWidth - 8 * scale, 4 * scale, glow)
            FillRect(ctx, rightLegX + 4 * scale, lowerY + 13 * scale, legWidth - 8 * scale, 4 * scale, glow)
        elseif config.outfit == "cheerPop" then
            -- 元气应援短裙装：大号码牌、撞色肩带、双层腰封与宽流苏裙摆。
            local accent = { 246, 219, 159, 255 }
            local darkOutfit = DarkenColor(outfitColor, 0.50)
            local skirtH = legHeight + 15 * scale
            local skirtX = bodyX - 10 * scale
            local skirtW = torsoWidth + 20 * scale
            FillRect(ctx, bodyX - 5 * scale, bodyY + 6 * scale, torsoWidth + 10 * scale, 8 * scale, accent)
            FillRect(ctx, cx - 21 * scale, bodyY + 12 * scale, 42 * scale, 25 * scale, COLORS.white)
            FillRect(ctx, cx - 12 * scale, bodyY + 17 * scale, 24 * scale, 15 * scale, outfitColor)
            FillRect(ctx, bodyX, waistY - 5 * scale, torsoWidth, 5 * scale, accent)
            FillRect(ctx, bodyX, waistY, torsoWidth, 6 * scale, darkOutfit)
            FillRect(ctx, skirtX, lowerY, skirtW, skirtH, outfitColor)
            for stripe = -3, 3 do
                FillRect(ctx, cx + stripe * 15 * scale - 2 * scale, lowerY + 6 * scale, 5 * scale, skirtH - 10 * scale, { 255, 255, 255, 150 })
            end
            FillRect(ctx, skirtX, lowerY + skirtH - 5 * scale, skirtW, 5 * scale, darkOutfit)
        else
            -- 贴身连衣裙：胸前装饰、收腰带与连贯裙身，避免简单方块拼接。
            local dressH = legHeight + 16 * scale
            FillRect(ctx, cx - 10 * scale, bodyY + 8 * scale, 20 * scale, upperH * 0.46, { 255, 255, 255, 115 })
            FillRect(ctx, bodyX + 10 * scale, waistY - 3 * scale, torsoWidth - 20 * scale, 6 * scale, { 246, 219, 159, 255 })
            FillRect(ctx, bodyX, lowerY, torsoWidth, dressH, outfitColor)
            FillRect(ctx, bodyX, lowerY + dressH - 4 * scale, torsoWidth, 4 * scale, darkOutfit)
        end
    elseif not isOutfit then
        -- 短裙自身向上覆盖腰部；基础上衣在短裙时提前收束，避免遮掉绝大部分裙摆。
        local isSkirtBottom = config.bottom == "skirt" or config.bottom == "tieredSkirt" or config.bottom == "ribbonSkirt"
        local topOverlap = isSkirtBottom and -6 * scale or 7 * scale
        FillRect(ctx, cx - torsoWidth * 0.5, torsoY, torsoWidth, torsoHeight + topOverlap, config.topColor)
        FillRect(ctx, cx - torsoWidth * 0.5, torsoY, torsoWidth, 7 * scale, { 255, 255, 255, 110 })
        if config.top == "hoodie" then
            FillRect(ctx, cx - 27 * scale, torsoY + 8 * scale, 54 * scale, 28 * scale, { 214, 230, 243, 255 })
            FillRect(ctx, cx - 10 * scale, torsoY + 42 * scale, 20 * scale, 25 * scale, COLORS.accent)
        elseif config.top == "idolJacket" then
            local jacketDark = DarkenColor(config.topColor, 0.44)
            FillRect(ctx, cx - torsoWidth * 0.5 - 6 * scale, torsoY + 6 * scale, torsoWidth + 12 * scale, 10 * scale, jacketDark)
            FillRect(ctx, cx - 4 * scale, torsoY + 8 * scale, 8 * scale, torsoHeight - 9 * scale, jacketDark)
            FillRect(ctx, cx - 20 * scale, torsoY + 23 * scale, 40 * scale, 5 * scale, { 246, 219, 159, 255 })
        elseif config.top == "stageShirt" then
            local collar = DarkenColor(config.topColor, 0.48)
            FillRect(ctx, cx - 19 * scale, torsoY + 4 * scale, 38 * scale, 12 * scale, collar)
            FillRect(ctx, cx - 4 * scale, torsoY + 15 * scale, 8 * scale, torsoHeight - 17 * scale, collar)
            FillRect(ctx, cx - 20 * scale, torsoY + 31 * scale, 40 * scale, 4 * scale, { 255, 255, 255, 140 })
        elseif config.top == "varsity" then
            local stripe = { 246, 219, 159, 255 }
            local darkTop = DarkenColor(config.topColor, 0.46)
            FillRect(ctx, cx - torsoWidth * 0.5 - 5 * scale, torsoY + 5 * scale, torsoWidth + 10 * scale, 10 * scale, darkTop)
            FillRect(ctx, cx - 4 * scale, torsoY + 5 * scale, 8 * scale, torsoHeight - 5 * scale, stripe)
            FillRect(ctx, cx - torsoWidth * 0.5, torsoY + torsoHeight - 8 * scale, torsoWidth, 5 * scale, stripe)
        elseif config.top == "stripedTee" then
            -- 针织条纹：柔和横向组织纹理，不改变贴身基础轮廓。
            local stripe = DarkenColor(config.topColor, 0.58)
            for row = 1, 4 do
                FillRect(ctx, cx - torsoWidth * 0.5 + 5 * scale, torsoY + row * 14 * scale, torsoWidth - 10 * scale, 5 * scale, stripe)
            end
            FillRect(ctx, cx - torsoWidth * 0.22, torsoY + 5 * scale, torsoWidth * 0.44, 6 * scale, { 255, 255, 255, 130 })
        elseif config.top == "graphicTee" then
            -- 印花短袖：胸前图案和下摆缝线在贴身短袖轮廓内呈现。
            local ink = DarkenColor(config.topColor, 0.42)
            FillRect(ctx, cx - 18 * scale, torsoY + 22 * scale, 36 * scale, 24 * scale, { 255, 255, 255, 185 })
            FillRect(ctx, cx - 10 * scale, torsoY + 27 * scale, 20 * scale, 14 * scale, ink)
            FillRect(ctx, cx - torsoWidth * 0.5, torsoY + torsoHeight - 9 * scale, torsoWidth, 4 * scale, ink)
        elseif config.top == "shirt" then
            -- 翻领衬衫：领片、门襟、纽扣与袖口共同表达轻薄梭织面料。
            local seam = DarkenColor(config.topColor, 0.56)
            local collar = { 255, 255, 255, 215 }
            FillRect(ctx, cx - torsoWidth * 0.28, torsoY + 5 * scale, torsoWidth * 0.22, 13 * scale, collar)
            FillRect(ctx, cx + torsoWidth * 0.06, torsoY + 5 * scale, torsoWidth * 0.22, 13 * scale, collar)
            FillRect(ctx, cx - 3 * scale, torsoY + 15 * scale, 6 * scale, torsoHeight - 19 * scale, seam)
            for button = 0, 2 do
                FillRect(ctx, cx - 2 * scale, torsoY + (29 + button * 16) * scale, 4 * scale, 4 * scale, { 246, 219, 159, 255 })
            end
            FillRect(ctx, cx - torsoWidth * 0.5, torsoY + torsoHeight - 8 * scale, torsoWidth, 4 * scale, seam)
        elseif config.top == "suit" then
            -- 修身西装：翻驳领、双片前襟、口袋与扣点，版型保持贴合躯干。
            local lapel = DarkenColor(config.topColor, 0.38)
            local shirt = { 255, 255, 255, 220 }
            FillRect(ctx, cx - torsoWidth * 0.25, torsoY + 6 * scale, torsoWidth * 0.50, torsoHeight - 10 * scale, shirt)
            FillRect(ctx, cx - torsoWidth * 0.5, torsoY + 10 * scale, torsoWidth * 0.30, torsoHeight - 13 * scale, lapel)
            FillRect(ctx, cx + torsoWidth * 0.20, torsoY + 10 * scale, torsoWidth * 0.30, torsoHeight - 13 * scale, lapel)
            FillRect(ctx, cx - 4 * scale, torsoY + 14 * scale, 8 * scale, torsoHeight - 18 * scale, config.topColor)
            FillRect(ctx, cx - torsoWidth * 0.36, torsoY + 35 * scale, 17 * scale, 5 * scale, { 246, 219, 159, 255 })
            FillRect(ctx, cx + torsoWidth * 0.19, torsoY + 35 * scale, 17 * scale, 5 * scale, { 246, 219, 159, 255 })
        elseif config.top == "satinTop" then
            -- 缎面：使用连续高光带和斜向亮面表现舞台缎面反射。
            local shine = { 255, 255, 255, 125 }
            FillRect(ctx, cx - torsoWidth * 0.31, torsoY + 9 * scale, torsoWidth * 0.18, torsoHeight - 17 * scale, shine)
            FillRect(ctx, cx + torsoWidth * 0.13, torsoY + 17 * scale, torsoWidth * 0.12, torsoHeight - 30 * scale, { 255, 255, 255, 88 })
            FillRect(ctx, cx - torsoWidth * 0.5, torsoY + torsoHeight - 8 * scale, torsoWidth, 4 * scale, DarkenColor(config.topColor, 0.50))
        elseif config.top == "camisole" then
            -- 吊带背心：细肩带、露出两侧肩部并以胸口滚边表达轻薄弹力面料。
            local trim = DarkenColor(config.topColor, 0.52)
            FillRect(ctx, cx - torsoWidth * 0.30, torsoY, 8 * scale, 19 * scale, trim)
            FillRect(ctx, cx + torsoWidth * 0.30 - 8 * scale, torsoY, 8 * scale, 19 * scale, trim)
            FillRect(ctx, cx - torsoWidth * 0.34, torsoY + 15 * scale, torsoWidth * 0.68, torsoHeight - 17 * scale, config.topColor)
            FillRect(ctx, cx - torsoWidth * 0.30, torsoY + 16 * scale, torsoWidth * 0.60, 5 * scale, trim)
        elseif config.top == "puffBlouse" then
            -- 泡袖衬衫：肩部短泡袖、白色领口与前襟褶皱。
            local trim = DarkenColor(config.topColor, 0.50)
            FillRect(ctx, cx - torsoWidth * 0.5 - 9 * scale, torsoY + 12 * scale, 18 * scale, 28 * scale, config.topColor)
            FillRect(ctx, cx + torsoWidth * 0.5 - 9 * scale, torsoY + 12 * scale, 18 * scale, 28 * scale, config.topColor)
            FillRect(ctx, cx - torsoWidth * 0.25, torsoY + 5 * scale, torsoWidth * 0.50, 12 * scale, COLORS.white)
            FillRect(ctx, cx - 3 * scale, torsoY + 17 * scale, 6 * scale, torsoHeight - 21 * scale, trim)
            FillRect(ctx, cx - 16 * scale, torsoY + 30 * scale, 5 * scale, 24 * scale, { 255, 255, 255, 105 })
            FillRect(ctx, cx + 11 * scale, torsoY + 30 * scale, 5 * scale, 24 * scale, { 255, 255, 255, 105 })
        elseif config.top == "laceTop" then
            -- 蕾丝：领口和袖口的半透明点状花边，贴在基础上衣轮廓中。
            local lace = { 255, 255, 255, 155 }
            FillRect(ctx, cx - torsoWidth * 0.27, torsoY + 5 * scale, torsoWidth * 0.54, 6 * scale, lace)
            for row = 0, 2 do
                for column = -2, 2 do
                    FillRect(ctx, cx + column * 15 * scale - 2 * scale, torsoY + (24 + row * 15) * scale, 5 * scale, 5 * scale, lace)
                end
            end
            FillRect(ctx, cx - torsoWidth * 0.5, torsoY + torsoHeight - 9 * scale, torsoWidth, 5 * scale, lace)
        elseif config.top == "denim" then
            local seam = DarkenColor(config.topColor, 0.46)
            FillRect(ctx, cx - torsoWidth * 0.5 - 5 * scale, torsoY + 5 * scale, torsoWidth + 10 * scale, 10 * scale, seam)
            FillRect(ctx, cx - 4 * scale, torsoY + 7 * scale, 8 * scale, torsoHeight - 8 * scale, seam)
            FillRect(ctx, cx - torsoWidth * 0.36, torsoY + 26 * scale, 18 * scale, 5 * scale, { 246, 219, 159, 255 })
            FillRect(ctx, cx + torsoWidth * 0.16, torsoY + 26 * scale, 18 * scale, 5 * scale, { 246, 219, 159, 255 })
        elseif config.top == "idolBlouse" then
            local ribbon = { 224, 91, 110, 255 }
            FillRect(ctx, cx - torsoWidth * 0.5, torsoY, torsoWidth, 14 * scale, COLORS.white)
            FillRect(ctx, cx - 18 * scale, torsoY + 17 * scale, 15 * scale, 10 * scale, ribbon)
            FillRect(ctx, cx + 3 * scale, torsoY + 17 * scale, 15 * scale, 10 * scale, ribbon)
            FillRect(ctx, cx - 4 * scale, torsoY + 17 * scale, 8 * scale, 17 * scale, DarkenColor(ribbon, 0.52))
        elseif config.top == "cardigan" then
            local trim = DarkenColor(config.topColor, 0.52)
            FillRect(ctx, cx - torsoWidth * 0.5 - 5 * scale, torsoY + 7 * scale, torsoWidth + 10 * scale, 8 * scale, trim)
            FillRect(ctx, cx - 5 * scale, torsoY + 8 * scale, 10 * scale, torsoHeight - 10 * scale, trim)
            FillRect(ctx, cx - torsoWidth * 0.5, torsoY + torsoHeight - 10 * scale, torsoWidth, 5 * scale, trim)
        elseif config.top == "sailorTop" then
            local navy = DarkenColor(config.topColor, 0.46)
            FillRect(ctx, cx - torsoWidth * 0.5 - 4 * scale, torsoY + 5 * scale, torsoWidth + 8 * scale, 9 * scale, COLORS.white)
            FillRect(ctx, cx - 20 * scale, torsoY + 16 * scale, 40 * scale, 8 * scale, navy)
            FillRect(ctx, cx - 11 * scale, torsoY + 24 * scale, 22 * scale, 10 * scale, navy)
            FillRect(ctx, cx - 4 * scale, torsoY + 32 * scale, 8 * scale, 14 * scale, { 246, 219, 159, 255 })
        elseif config.top == "stageCorset" then
            local darkTop = DarkenColor(config.topColor, 0.42)
            FillRect(ctx, cx - torsoWidth * 0.38, torsoY + 8 * scale, torsoWidth * 0.76, torsoHeight - 14 * scale, darkTop)
            FillRect(ctx, cx - 4 * scale, torsoY + 10 * scale, 8 * scale, torsoHeight - 18 * scale, { 246, 219, 159, 255 })
            FillRect(ctx, cx - torsoWidth * 0.28, torsoY + torsoHeight - 15 * scale, torsoWidth * 0.56, 5 * scale, { 255, 255, 255, 120 })
        elseif config.top == "bomber" then
            local darkTop = DarkenColor(config.topColor, 0.42)
            FillRect(ctx, cx - torsoWidth * 0.5 - 7 * scale, torsoY + 6 * scale, torsoWidth + 14 * scale, 12 * scale, darkTop)
            FillRect(ctx, cx - 4 * scale, torsoY + 9 * scale, 8 * scale, torsoHeight - 12 * scale, darkTop)
            FillRect(ctx, cx - torsoWidth * 0.5, torsoY + torsoHeight - 9 * scale, torsoWidth, 6 * scale, darkTop)
            FillRect(ctx, cx - torsoWidth * 0.32, torsoY + 25 * scale, 12 * scale, 8 * scale, { 101, 220, 214, 255 })
        elseif config.top == "vestShirt" then
            local vest = DarkenColor(config.topColor, 0.40)
            FillRect(ctx, cx - torsoWidth * 0.32, torsoY + 8 * scale, torsoWidth * 0.64, torsoHeight - 10 * scale, vest)
            FillRect(ctx, cx - 4 * scale, torsoY + 9 * scale, 8 * scale, torsoHeight - 12 * scale, COLORS.white)
            FillRect(ctx, cx - 16 * scale, torsoY + 15 * scale, 32 * scale, 5 * scale, { 246, 219, 159, 255 })
        elseif config.top == "longCoat" then
            local coat = DarkenColor(config.topColor, 0.44)
            FillRect(ctx, cx - torsoWidth * 0.5 - 3 * scale, torsoY + 12 * scale, 14 * scale, torsoHeight + 20 * scale, coat)
            FillRect(ctx, cx + torsoWidth * 0.5 - 11 * scale, torsoY + 12 * scale, 14 * scale, torsoHeight + 20 * scale, coat)
            FillRect(ctx, cx - 4 * scale, torsoY + 13 * scale, 8 * scale, torsoHeight + 18 * scale, config.topColor)
        elseif config.top == "jacket" then
            FillRect(ctx, cx - 3 * scale, torsoY, 6 * scale, torsoHeight, COLORS.outline)
        end
    end

    if pose.id == "sing" then
        local micX = cx + torsoWidth * 0.5 + pose.rightArmX + armSize * 0.18
        local micY = armY + pose.rightArmY - 10 * scale
        FillRect(ctx, micX, micY, 7 * scale, 30 * scale, COLORS.outline)
        FillRect(ctx, micX - 4 * scale, micY - 10 * scale, 15 * scale, 13 * scale, { 246, 219, 159, 255 })
    end

    DrawBlockFace(ctx, config, cx, headY, headWidth, headHeight, skinColor, pose)
    nvgRestore(ctx)
end


return Body
