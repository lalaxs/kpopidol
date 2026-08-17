--[[ Character face / hair / glasses ]]
local Common = require("IdolCompany.Drawing.Common")
local Color = Common.Color
local FillRect = Common.FillRect
local StrokeRect = Common.StrokeRect
local DarkenHair = Common.DarkenHair
local DarkenColor = Common.DarkenColor
local COLORS = Common.COLORS
local Face = {}

function Face.DrawBlockEyes(ctx, config, cx, eyeY, headWidth, eyeHeight, expression)
    -- 统一场合表情覆盖角色原始眼型，保证所有角色都能表现相同情绪。
    local forcedClosed = expression == "rest_closed" or expression == "happy_closed"
    local happyClosed = expression == "happy_closed"
    local laughing = expression == "laugh"
    if laughing then
        local laughEyeWidth = headWidth * 0.26
        local laughEyeHeight = eyeHeight * 0.70
        local laughGap = headWidth * 0.095
        -- 小尺寸角色不能使用固定粗线宽，否则连续折线的拐角会糊成实心三角形。
        -- 每只眼拆成两条独立斜线并共享内侧端点：视觉上相连，但不会产生粗大的折线尖角。
        local stroke = math.max(0.8, headWidth * 0.035)
        for _, side in ipairs({ -1, 1 }) do
            local x = cx + side * (laughGap + laughEyeWidth * 0.5)
            local outerX = x + side * laughEyeWidth * 0.30
            local innerX = x - side * laughEyeWidth * 0.22
            local outerOffsetY = stroke * 1.25 + laughEyeHeight * 0.16

            nvgBeginPath(ctx)
            nvgMoveTo(ctx, outerX, eyeY - outerOffsetY)
            nvgLineTo(ctx, innerX, eyeY)
            nvgStrokeColor(ctx, Color(COLORS.outline))
            nvgStrokeWidth(ctx, stroke)
            nvgStroke(ctx)

            nvgBeginPath(ctx)
            nvgMoveTo(ctx, innerX, eyeY)
            nvgLineTo(ctx, outerX, eyeY + outerOffsetY)
            nvgStrokeColor(ctx, Color(COLORS.outline))
            nvgStrokeWidth(ctx, stroke)
            nvgStroke(ctx)
        end
        return
    end
    -- 其他表情才继承角色原始眼型；统一挤眼不受这些参数影响。
    local eyeWidth = headWidth * 0.26
    local eyeHeightValue = eyeHeight * 0.70
    local gap = headWidth * 0.095
    local eyeStyle = config.eyes
    if eyeStyle == "wide" then
        eyeWidth = eyeWidth * 1.10
        eyeHeightValue = eyeHeightValue * 0.82
    elseif eyeStyle == "tall" then
        eyeWidth = eyeWidth * 0.82
        eyeHeightValue = eyeHeightValue * 1.08
    elseif eyeStyle == "sharp" or eyeStyle == "calm" then
        eyeWidth = eyeWidth * 1.16
        eyeHeightValue = eyeHeightValue * 0.58
    elseif eyeStyle == "sleepy" or eyeStyle == "soft" or eyeStyle == "cool" then
        eyeHeightValue = eyeHeightValue * 0.64
    elseif eyeStyle == "surprise" or eyeStyle == "doll" then
        eyeWidth = eyeWidth * 0.88
        eyeHeightValue = eyeHeightValue * (eyeStyle == "doll" and 1.16 or 0.98)
    end

    for _, side in ipairs({ -1, 1 }) do
        local x = cx + side * (gap + eyeWidth * 0.5)
        local closedEye = forcedClosed or eyeStyle == "smile" or eyeStyle == "warmSmile" or (eyeStyle == "wink" and side == -1)
        if closedEye then
            if happyClosed then
                FillRect(ctx, x - eyeWidth * 0.50, eyeY - eyeHeightValue * 0.02, eyeWidth * 0.36, eyeHeightValue * 0.14, COLORS.outline)
                FillRect(ctx, x + eyeWidth * 0.14, eyeY - eyeHeightValue * 0.02, eyeWidth * 0.36, eyeHeightValue * 0.14, COLORS.outline)
                FillRect(ctx, x - eyeWidth * 0.30, eyeY + eyeHeightValue * 0.08, eyeWidth * 0.60, eyeHeightValue * 0.15, COLORS.outline)
            else
                FillRect(ctx, x - eyeWidth * 0.50, eyeY, eyeWidth, math.max(1.5, eyeHeightValue * 0.14), COLORS.outline)
            end
        else
            local cellWidth = eyeWidth * 0.5
            local eyeX = x - eyeWidth * 0.5
            local eyeTop = eyeY - eyeHeightValue * 0.5
            local outerX = side == -1 and eyeX or (eyeX + cellWidth)
            local irisX = side == -1 and (eyeX + cellWidth) or eyeX
            local irisY = eyeTop
            local irisHeight = eyeHeightValue
            local lidHeight = 0
            local visibleEyeTop = eyeTop
            local visibleEyeHeight = eyeHeightValue

            if eyeStyle == "sleepy" or eyeStyle == "soft" or eyeStyle == "cool" or eyeStyle == "sharp" or eyeStyle == "calm" then
                lidHeight = eyeHeightValue * ((eyeStyle == "cool" or eyeStyle == "sharp") and 0.46 or 0.34)
                visibleEyeTop = eyeTop + lidHeight
                visibleEyeHeight = eyeHeightValue - lidHeight
                irisY = visibleEyeTop
                irisHeight = visibleEyeHeight
            end

            -- 半睁眼先裁定可见眼腔，再绘制眼白和瞳孔；不再依赖后绘眼皮遮盖。
            FillRect(ctx, outerX, visibleEyeTop, cellWidth, visibleEyeHeight, COLORS.white)
            local seamOverlap = 1
            local irisDrawX = side == -1 and irisX - seamOverlap or irisX
            FillRect(ctx, irisDrawX, irisY, cellWidth + seamOverlap, irisHeight, config.eyeColor)
            if lidHeight > 0 then
                FillRect(ctx, eyeX, eyeTop, eyeWidth, lidHeight, COLORS.outline)
            end
            if eyeStyle == "star" or eyeStyle == "spark" or eyeStyle == "surprise" or eyeStyle == "wink" or eyeStyle == "doll" then
                FillRect(ctx, irisX + cellWidth * 0.08, irisY + irisHeight * 0.08, cellWidth * 0.30, irisHeight * 0.20, COLORS.white)
            end
            if eyeStyle == "lash" then
                -- 舞台睫毛眼只强调外眼角，避免整条粗黑横块压住眼睛。
                local lashThickness = math.max(1, eyeHeightValue * 0.065)
                local upperLashWidth = eyeWidth * 0.62
                local upperLashX = side == -1
                    and eyeX
                    or eyeX + eyeWidth - upperLashWidth
                FillRect(ctx, upperLashX, eyeTop, upperLashWidth, lashThickness, COLORS.outline)

                local outerLashWidth = cellWidth * 0.16
                local outerLashX = side == -1
                    and eyeX - outerLashWidth * 0.72
                    or eyeX + eyeWidth - outerLashWidth * 0.28
                FillRect(ctx, outerLashX, eyeTop + eyeHeightValue * 0.12,
                    outerLashWidth, lashThickness, COLORS.outline)
                FillRect(ctx, outerLashX + side * outerLashWidth * 0.18,
                    eyeTop + eyeHeightValue * 0.25,
                    outerLashWidth * 0.72, lashThickness, COLORS.outline)

                FillRect(ctx, irisX + cellWidth * 0.14, irisY + irisHeight * 0.12,
                    cellWidth * 0.22, irisHeight * 0.16, COLORS.white)
            end
            if eyeStyle == "soft" then
                FillRect(ctx, eyeX, eyeTop, eyeWidth * 0.42, eyeHeightValue * 0.08, COLORS.outline)
            end
        end
    end
end

function Face.DrawBackHair(ctx, config, headX, headY, headWidth, headHeight)
    -- 后发使用同色系更深的值，前景刘海保留原发色，层次清晰且不新增额外饰件。
    local hair = DarkenHair(config.hairColor)
    local style = config.backHair
    if style == "shortCrop" then
        FillRect(ctx, headX - headWidth * 0.14, headY - headHeight * 0.18, headWidth * 1.28, headHeight * 0.70, hair)
        FillRect(ctx, headX - headWidth * 0.22, headY + headHeight * 0.22, headWidth * 0.16, headHeight * 0.36, hair)
        FillRect(ctx, headX + headWidth * 1.06, headY + headHeight * 0.22, headWidth * 0.16, headHeight * 0.36, hair)
    elseif style == "mullet" then
        FillRect(ctx, headX - headWidth * 0.18, headY - headHeight * 0.18, headWidth * 1.36, headHeight * 0.82, hair)
        FillRect(ctx, headX - headWidth * 0.24, headY + headHeight * 0.45, headWidth * 0.22, headHeight * 0.50, hair)
        FillRect(ctx, headX + headWidth * 1.02, headY + headHeight * 0.45, headWidth * 0.22, headHeight * 0.50, hair)
    elseif style == "perm" then
        FillRect(ctx, headX - headWidth * 0.23, headY - headHeight * 0.24, headWidth * 1.46, headHeight * 0.78, hair)
        FillRect(ctx, headX - headWidth * 0.31, headY + headHeight * 0.20, headWidth * 0.20, headHeight * 0.42, hair)
        FillRect(ctx, headX + headWidth * 1.11, headY + headHeight * 0.20, headWidth * 0.20, headHeight * 0.42, hair)
    elseif style == "undercut" then
        FillRect(ctx, headX - headWidth * 0.08, headY - headHeight * 0.20, headWidth * 1.16, headHeight * 0.62, hair)
        FillRect(ctx, headX - headWidth * 0.14, headY + headHeight * 0.26, headWidth * 0.10, headHeight * 0.26, hair)
        FillRect(ctx, headX + headWidth * 1.04, headY + headHeight * 0.26, headWidth * 0.10, headHeight * 0.26, hair)
    elseif style == "shag" then
        FillRect(ctx, headX - headWidth * 0.21, headY - headHeight * 0.20, headWidth * 1.42, headHeight * 0.88, hair)
        FillRect(ctx, headX - headWidth * 0.28, headY + headHeight * 0.38, headWidth * 0.22, headHeight * 0.46, hair)
        FillRect(ctx, headX + headWidth * 1.06, headY + headHeight * 0.38, headWidth * 0.22, headHeight * 0.46, hair)
    elseif style == "sideCrop" then
        FillRect(ctx, headX - headWidth * 0.10, headY - headHeight * 0.18, headWidth * 1.20, headHeight * 0.62, hair)
        FillRect(ctx, headX - headWidth * 0.19, headY + headHeight * 0.18, headWidth * 0.14, headHeight * 0.27, hair)
        FillRect(ctx, headX + headWidth * 1.05, headY + headHeight * 0.28, headWidth * 0.13, headHeight * 0.19, hair)
    elseif style == "cascade" then
        FillRect(ctx, headX - headWidth * 0.20, headY - headHeight * 0.18, headWidth * 1.40, headHeight * 1.44, hair)
        FillRect(ctx, headX - headWidth * 0.31, headY + headHeight * 0.42, headWidth * 0.24, headHeight * 0.92, hair)
        FillRect(ctx, headX + headWidth * 1.07, headY + headHeight * 0.42, headWidth * 0.24, headHeight * 0.92, hair)
    elseif style == "spikeBack" then
        FillRect(ctx, headX - headWidth * 0.18, headY - headHeight * 0.22, headWidth * 1.36, headHeight * 0.72, hair)
        FillRect(ctx, headX - headWidth * 0.27, headY - headHeight * 0.38, headWidth * 0.28, headHeight * 0.30, hair)
        FillRect(ctx, headX + headWidth * 0.18, headY - headHeight * 0.48, headWidth * 0.26, headHeight * 0.40, hair)
        FillRect(ctx, headX + headWidth * 0.62, headY - headHeight * 0.45, headWidth * 0.27, headHeight * 0.37, hair)
        FillRect(ctx, headX + headWidth * 1.00, headY - headHeight * 0.30, headWidth * 0.26, headHeight * 0.28, hair)
    elseif style == "long" then
        -- 后发先整片铺满，再由脸和身体从前景盖住；这样头发连续衔接到躯干，
        -- 同时不会在脸部周围形成独立的空心发框。
        FillRect(ctx, headX - headWidth * 0.20, headY - headHeight * 0.18,
            headWidth * 1.40, headHeight * 1.55, hair)
    elseif style == "hime" then
        -- 公主切后发与脸部边缘重叠 1px，侧发从后发延伸，避免出现底色透缝。
        local seam = math.max(1, headWidth * 0.012)
        FillRect(ctx, headX - headWidth * 0.20, headY - headHeight * 0.18, headWidth * 1.40, headHeight * 1.18, hair)
        FillRect(ctx, headX - headWidth * 0.27, headY + headHeight * 0.30, headWidth * 0.29 + seam, headHeight * 0.68, hair)
        FillRect(ctx, headX + headWidth * 0.98 - seam, headY + headHeight * 0.30, headWidth * 0.29 + seam, headHeight * 0.68, hair)
    elseif style == "twinHigh" then
        FillRect(ctx, headX - headWidth * 0.16, headY - headHeight * 0.15, headWidth * 1.32, headHeight * 0.76, hair)
        FillRect(ctx, headX - headWidth * 0.48, headY - headHeight * 0.36, headWidth * 0.34, headHeight * 0.88, hair)
        FillRect(ctx, headX + headWidth * 1.14, headY - headHeight * 0.36, headWidth * 0.34, headHeight * 0.88, hair)
    elseif style == "twinBun" then
        FillRect(ctx, headX - headWidth * 0.14, headY - headHeight * 0.16, headWidth * 1.28, headHeight * 0.82, hair)
        FillRect(ctx, headX - headWidth * 0.20, headY - headHeight * 0.46, headWidth * 0.36, headHeight * 0.32, hair)
        FillRect(ctx, headX + headWidth * 0.84, headY - headHeight * 0.46, headWidth * 0.36, headHeight * 0.32, hair)
    elseif style == "braid" then
        FillRect(ctx, headX - headWidth * 0.16, headY - headHeight * 0.18, headWidth * 1.32, headHeight * 0.92, hair)
        FillRect(ctx, headX + headWidth * 1.04, headY + headHeight * 0.22, headWidth * 0.22, headHeight * 0.96, hair)
        FillRect(ctx, headX + headWidth * 0.98, headY + headHeight * 0.50, headWidth * 0.32, headHeight * 0.16, hair)
        FillRect(ctx, headX + headWidth * 0.98, headY + headHeight * 0.82, headWidth * 0.32, headHeight * 0.16, hair)
    elseif style == "wolf" then
        FillRect(ctx, headX - headWidth * 0.20, headY - headHeight * 0.18, headWidth * 1.40, headHeight * 0.98, hair)
        FillRect(ctx, headX - headWidth * 0.32, headY + headHeight * 0.36, headWidth * 0.30, headHeight * 0.52, hair)
        FillRect(ctx, headX + headWidth * 1.02, headY + headHeight * 0.36, headWidth * 0.30, headHeight * 0.52, hair)
        FillRect(ctx, headX - headWidth * 0.08, headY + headHeight * 0.77, headWidth * 0.26, headHeight * 0.20, hair)
        FillRect(ctx, headX + headWidth * 0.82, headY + headHeight * 0.77, headWidth * 0.26, headHeight * 0.20, hair)
    elseif style == "curl" then
        FillRect(ctx, headX - headWidth * 0.20, headY - headHeight * 0.12, headWidth * 1.40, headHeight * 0.74, hair)
        FillRect(ctx, headX - headWidth * 0.45, headY + headHeight * 0.06, headWidth * 0.34, headHeight * 0.74, hair)
        FillRect(ctx, headX + headWidth * 1.11, headY + headHeight * 0.06, headWidth * 0.34, headHeight * 0.74, hair)
    elseif style == "side" then
        FillRect(ctx, headX - headWidth * 0.14, headY - headHeight * 0.18, headWidth * 1.28, headHeight * 1.08, hair)
        FillRect(ctx, headX + headWidth * 0.95, headY + headHeight * 0.20, headWidth * 0.50, headHeight * 1.18, hair)
    elseif style == "bun" then
        FillRect(ctx, headX - headWidth * 0.12, headY - headHeight * 0.20, headWidth * 1.24, headHeight * 0.70, hair)
        FillRect(ctx, headX + headWidth * 0.26, headY - headHeight * 0.50, headWidth * 0.48, headHeight * 0.34, hair)
    elseif style == "wave" then
        FillRect(ctx, headX - headWidth * 0.24, headY - headHeight * 0.18, headWidth * 1.48, headHeight * 1.10, hair)
        FillRect(ctx, headX - headWidth * 0.35, headY + headHeight * 0.42, headWidth * 0.28, headHeight * 0.72, hair)
        FillRect(ctx, headX + headWidth * 1.07, headY + headHeight * 0.42, headWidth * 0.28, headHeight * 0.72, hair)
    else
        FillRect(ctx, headX - headWidth * 0.16, headY - headHeight * 0.18, headWidth * 1.32, headHeight * 1.06, hair)
        FillRect(ctx, headX - headWidth * 0.22, headY + headHeight * 0.32, headWidth * 0.18, headHeight * 0.58, hair)
        FillRect(ctx, headX + headWidth * 1.04, headY + headHeight * 0.32, headWidth * 0.18, headHeight * 0.58, hair)
    end
end

function Face.DrawFrontHair(ctx, config, headX, headY, headWidth, headHeight)
    local hair = config.hairColor
    local style = config.bangs
    -- 所有刘海共享连续顶发轮廓，允许与任意后发组合且不会露出头部。
    local frontOverhang = math.max(4, headWidth * 0.07)
    local crownY = headY - headHeight * 0.18
    local crownHeight = headHeight * 0.34
    -- 大背头单独绘制阶梯式发顶与发际线，不使用通用的整块刘海底板。
    if style ~= "slick" then
        FillRect(ctx, headX - frontOverhang, crownY, headWidth + frontOverhang * 2, crownHeight, hair)
    end

    if style == "crop" then
        FillRect(ctx, headX - frontOverhang, headY + headHeight * 0.08, headWidth + frontOverhang * 2, headHeight * 0.18, hair)
        FillRect(ctx, headX + headWidth * 0.06, headY + headHeight * 0.19, headWidth * 0.22, headHeight * 0.13, hair)
        FillRect(ctx, headX + headWidth * 0.39, headY + headHeight * 0.18, headWidth * 0.22, headHeight * 0.11, hair)
        FillRect(ctx, headX + headWidth * 0.72, headY + headHeight * 0.19, headWidth * 0.22, headHeight * 0.13, hair)
    elseif style == "comma" then
        FillRect(ctx, headX + headWidth * 0.10, headY + headHeight * 0.12, headWidth * 0.34, headHeight * 0.15, hair)
        FillRect(ctx, headX + headWidth * 0.50, headY + headHeight * 0.12, headWidth * 0.32, headHeight * 0.28, hair)
    elseif style == "textured" then
        FillRect(ctx, headX + headWidth * 0.03, headY + headHeight * 0.12, headWidth * 0.21, headHeight * 0.19, hair)
        FillRect(ctx, headX + headWidth * 0.24, headY + headHeight * 0.12, headWidth * 0.20, headHeight * 0.13, hair)
        FillRect(ctx, headX + headWidth * 0.45, headY + headHeight * 0.12, headWidth * 0.22, headHeight * 0.23, hair)
        FillRect(ctx, headX + headWidth * 0.68, headY + headHeight * 0.12, headWidth * 0.23, headHeight * 0.15, hair)
    elseif style == "slick" then
        -- 阶梯式后梳发量：两侧发际线略低、中央发峰上扬，明确保留额头而不形成平直“帽檐”。
        local dark = DarkenHair(hair)
        FillRect(ctx, headX - frontOverhang, headY - headHeight * 0.12, headWidth + frontOverhang * 2, headHeight * 0.20, hair)
        FillRect(ctx, headX + headWidth * 0.08, headY - headHeight * 0.24, headWidth * 0.84, headHeight * 0.14, hair)
        FillRect(ctx, headX + headWidth * 0.26, headY - headHeight * 0.36, headWidth * 0.48, headHeight * 0.16, hair)
        FillRect(ctx, headX - frontOverhang, headY + headHeight * 0.04, headWidth * 0.18 + frontOverhang, headHeight * 0.24, hair)
        FillRect(ctx, headX + headWidth * 0.82, headY + headHeight * 0.04, headWidth * 0.18 + frontOverhang, headHeight * 0.24, hair)
        FillRect(ctx, headX + headWidth * 0.16, headY + headHeight * 0.08, headWidth * 0.68, headHeight * 0.06, dark)
        FillRect(ctx, headX + headWidth * 0.28, headY - headHeight * 0.08, headWidth * 0.44, headHeight * 0.05, dark)
    elseif style == "fringe" then
        FillRect(ctx, headX + headWidth * 0.04, headY + headHeight * 0.12, headWidth * 0.23, headHeight * 0.24, hair)
        FillRect(ctx, headX + headWidth * 0.27, headY + headHeight * 0.12, headWidth * 0.22, headHeight * 0.16, hair)
        FillRect(ctx, headX + headWidth * 0.49, headY + headHeight * 0.12, headWidth * 0.22, headHeight * 0.28, hair)
        FillRect(ctx, headX + headWidth * 0.71, headY + headHeight * 0.12, headWidth * 0.22, headHeight * 0.19, hair)
    elseif style == "ribbon" then
        FillRect(ctx, headX - frontOverhang, headY + headHeight * 0.14, headWidth + frontOverhang * 2, headHeight * 0.19, hair)
        FillRect(ctx, headX + headWidth * 0.16, headY + headHeight * 0.25, headWidth * 0.20, headHeight * 0.16, hair)
        FillRect(ctx, headX + headWidth * 0.64, headY + headHeight * 0.25, headWidth * 0.20, headHeight * 0.16, hair)
    elseif style == "spike" then
        FillRect(ctx, headX + headWidth * 0.03, headY + headHeight * 0.10, headWidth * 0.22, headHeight * 0.18, hair)
        FillRect(ctx, headX + headWidth * 0.22, headY + headHeight * 0.02, headWidth * 0.20, headHeight * 0.26, hair)
        FillRect(ctx, headX + headWidth * 0.42, headY - headHeight * 0.06, headWidth * 0.20, headHeight * 0.34, hair)
        FillRect(ctx, headX + headWidth * 0.62, headY + headHeight * 0.02, headWidth * 0.20, headHeight * 0.26, hair)
        FillRect(ctx, headX + headWidth * 0.79, headY + headHeight * 0.10, headWidth * 0.18, headHeight * 0.18, hair)
    elseif style == "center" then
        FillRect(ctx, headX + headWidth * 0.18, headY + headHeight * 0.14, headWidth * 0.25, headHeight * 0.18, hair)
        FillRect(ctx, headX + headWidth * 0.57, headY + headHeight * 0.14, headWidth * 0.25, headHeight * 0.18, hair)
    elseif style == "straight" then
        FillRect(ctx, headX - frontOverhang, headY + headHeight * 0.14, headWidth + frontOverhang * 2, headHeight * 0.22, hair)
    elseif style == "hime" then
        local seam = math.max(2, headWidth * 0.020)
        FillRect(ctx, headX - frontOverhang, crownY, headWidth + frontOverhang * 2, headHeight * 0.54, hair)
        FillRect(ctx, headX - frontOverhang, headY + headHeight * 0.30, headWidth * 0.23 + frontOverhang + seam, headHeight * 0.38, hair)
        FillRect(ctx, headX + headWidth * 0.77 - seam, headY + headHeight * 0.30, headWidth * 0.23 + frontOverhang + seam, headHeight * 0.38, hair)
    elseif style == "side" then
        FillRect(ctx, headX + headWidth * 0.02, headY + headHeight * 0.14, headWidth * 0.50, headHeight * 0.16, hair)
        FillRect(ctx, headX + headWidth * 0.46, headY + headHeight * 0.14, headWidth * 0.35, headHeight * 0.31, hair)
    elseif style == "wave" then
        FillRect(ctx, headX + headWidth * 0.03, headY + headHeight * 0.14, headWidth * 0.29, headHeight * 0.20, hair)
        FillRect(ctx, headX + headWidth * 0.30, headY + headHeight * 0.14, headWidth * 0.25, headHeight * 0.14, hair)
        FillRect(ctx, headX + headWidth * 0.54, headY + headHeight * 0.14, headWidth * 0.29, headHeight * 0.23, hair)
    elseif style == "layered" then
        FillRect(ctx, headX + headWidth * 0.02, headY + headHeight * 0.14, headWidth * 0.29, headHeight * 0.18, hair)
        FillRect(ctx, headX + headWidth * 0.30, headY + headHeight * 0.14, headWidth * 0.25, headHeight * 0.13, hair)
        FillRect(ctx, headX + headWidth * 0.54, headY + headHeight * 0.14, headWidth * 0.25, headHeight * 0.22, hair)
        FillRect(ctx, headX + headWidth * 0.78, headY + headHeight * 0.14, headWidth * 0.18, headHeight * 0.14, hair)
    else
        FillRect(ctx, headX + headWidth * 0.03, headY + headHeight * 0.14, headWidth * 0.26, headHeight * 0.19, hair)
        FillRect(ctx, headX + headWidth * 0.28, headY + headHeight * 0.14, headWidth * 0.25, headHeight * 0.14, hair)
        FillRect(ctx, headX + headWidth * 0.52, headY + headHeight * 0.14, headWidth * 0.25, headHeight * 0.19, hair)
        FillRect(ctx, headX + headWidth * 0.76, headY + headHeight * 0.14, headWidth * 0.20, headHeight * 0.14, hair)
    end
end

function Face.DrawGlasses(ctx, style, cx, headY, headWidth, headHeight, color, isMale)
    local unit = headWidth / 132
    local frameWidth = (isMale and 3 or 4) * unit
    local visualGap = (isMale and 2 or 4) * unit
    -- 镜框、间距和补偿量必须与角色缩放同步，否则练习室小比例角色会出现巨型眼镜。
    local eyeTop = headY + headHeight * (isMale and 0.445 or 0.405)
    local eyeBottom = headY + headHeight * (isMale and 0.690 or 0.725)
    local lensWidth = headWidth * (isMale and 0.238 or 0.302) + 2 * (frameWidth + visualGap)
    local lensY = eyeTop - visualGap - frameWidth * 0.5
    local lensBottom = eyeBottom + visualGap + frameWidth
    local lensHeight = lensBottom - lensY
    local centerGap = (isMale and 4 or 6) * unit
    local lensCenterOffset = (lensWidth + frameWidth + centerGap) * 0.5

    for _, side in ipairs({ -1, 1 }) do
        local lensX = cx + side * lensCenterOffset - lensWidth * 0.5
        if style == "halfGlasses" then
            local lowerFrameY = lensBottom - frameWidth
            FillRect(ctx, lensX, lowerFrameY, lensWidth, frameWidth, color)
            FillRect(ctx, lensX, lensY + lensHeight * 0.28, frameWidth, lensHeight * 0.72, color)
            FillRect(ctx, lensX + lensWidth - frameWidth, lensY + lensHeight * 0.28, frameWidth, lensHeight * 0.72, color)
        else
            StrokeRect(ctx, lensX, lensY, lensWidth, lensHeight, color, frameWidth)
        end
    end
end

function Face.DrawBlockFace(ctx, config, cx, headY, headWidth, headHeight, skinColor, pose)
    local headX = cx - headWidth * 0.5
    -- 后发已在身体之前绘制，脸部仅负责覆盖后发并补上前发/刘海。
    FillRect(ctx, headX, headY, headWidth, headHeight, skinColor)
    Face.DrawFrontHair(ctx, config, headX, headY, headWidth, headHeight)

    local expression = pose and pose.expression or "normal"
    -- 眼睛下移少许，保持刘海与下半脸留白的平衡。
    Face.DrawBlockEyes(ctx, config, cx, headY + headHeight * 0.565, headWidth, headHeight * 0.36, expression)

    -- 笑眼与腮红负责表达开怀情绪，嘴部保持闭合的小嘴造型。
    local blushColor = { 238, 151, 150, 88 }
    FillRect(ctx, headX + headWidth * 0.08, headY + headHeight * 0.715, headWidth * 0.12, headHeight * 0.050, blushColor)
    FillRect(ctx, headX + headWidth * 0.80, headY + headHeight * 0.715, headWidth * 0.12, headHeight * 0.050, blushColor)
    FillRect(ctx, cx - headWidth * 0.050, headY + headHeight * 0.825,
        headWidth * 0.10, headHeight * 0.045, { 198, 126, 118, 255 })

    if config.hat == "cap" then
        FillRect(ctx, headX - headWidth * 0.10, headY - headHeight * 0.38, headWidth * 1.20, headHeight * 0.24, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.66, headY - headHeight * 0.15, headWidth * 0.52, headHeight * 0.10, config.hatColor)
    elseif config.hat == "beanie" then
        FillRect(ctx, headX, headY - headHeight * 0.30, headWidth, headHeight * 0.30, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.12, headY - headHeight * 0.46, headWidth * 0.76, headHeight * 0.18, config.hatColor)
    elseif config.hat == "beret" then
        local darkHat = DarkenColor(config.hatColor, 0.55)
        FillRect(ctx, headX - headWidth * 0.06, headY - headHeight * 0.30, headWidth * 0.90, headHeight * 0.18, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.12, headY - headHeight * 0.40, headWidth * 0.46, headHeight * 0.16, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.48, headY - headHeight * 0.45, headWidth * 0.08, headHeight * 0.08, darkHat)
    elseif config.hat == "ribbonBow" then
        local darkHat = DarkenColor(config.hatColor, 0.52)
        FillRect(ctx, headX + headWidth * 0.34, headY - headHeight * 0.36, headWidth * 0.32, headHeight * 0.13, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.18, headY - headHeight * 0.32, headWidth * 0.18, headHeight * 0.19, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.64, headY - headHeight * 0.32, headWidth * 0.18, headHeight * 0.19, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.45, headY - headHeight * 0.27, headWidth * 0.10, headHeight * 0.10, darkHat)
    elseif config.hat == "miniCrown" then
        local gold = { 246, 219, 159, 255 }
        FillRect(ctx, headX + headWidth * 0.34, headY - headHeight * 0.30, headWidth * 0.32, headHeight * 0.07, gold)
        FillRect(ctx, headX + headWidth * 0.34, headY - headHeight * 0.43, headWidth * 0.07, headHeight * 0.16, gold)
        FillRect(ctx, headX + headWidth * 0.47, headY - headHeight * 0.51, headWidth * 0.07, headHeight * 0.24, gold)
        FillRect(ctx, headX + headWidth * 0.59, headY - headHeight * 0.43, headWidth * 0.07, headHeight * 0.16, gold)
    elseif config.hat == "catEars" then
        FillRect(ctx, headX - headWidth * 0.04, headY - headHeight * 0.35, headWidth * 0.28, headHeight * 0.27, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.76, headY - headHeight * 0.35, headWidth * 0.28, headHeight * 0.27, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.10, headY - headHeight * 0.31, headWidth * 0.08, headHeight * 0.12, { 255, 219, 231, 255 })
        FillRect(ctx, headX + headWidth * 0.82, headY - headHeight * 0.31, headWidth * 0.08, headHeight * 0.12, { 255, 219, 231, 255 })
    elseif config.hat == "sailorCap" then
        local darkHat = DarkenColor(config.hatColor, 0.44)
        FillRect(ctx, headX - headWidth * 0.08, headY - headHeight * 0.30, headWidth * 1.16, headHeight * 0.13, COLORS.white)
        FillRect(ctx, headX + headWidth * 0.12, headY - headHeight * 0.41, headWidth * 0.76, headHeight * 0.15, config.hatColor)
        FillRect(ctx, headX - headWidth * 0.08, headY - headHeight * 0.20, headWidth * 1.16, headHeight * 0.06, darkHat)
    elseif config.hat == "flowerCrown" then
        local leaf = DarkenColor(config.hatColor, 0.62)
        FillRect(ctx, headX - headWidth * 0.06, headY - headHeight * 0.24, headWidth * 1.12, headHeight * 0.07, leaf)
        for flower = 0, 3 do
            local x = headX + headWidth * (0.12 + flower * 0.22)
            FillRect(ctx, x, headY - headHeight * 0.34, headWidth * 0.13, headHeight * 0.16, config.hatColor)
            FillRect(ctx, x + headWidth * 0.04, headY - headHeight * 0.39, headWidth * 0.05, headHeight * 0.26, config.hatColor)
            FillRect(ctx, x + headWidth * 0.04, headY - headHeight * 0.29, headWidth * 0.05, headHeight * 0.06, { 246, 219, 159, 255 })
        end
    elseif config.hat == "topHat" then
        local darkHat = DarkenColor(config.hatColor, 0.40)
        FillRect(ctx, headX + headWidth * 0.18, headY - headHeight * 0.62, headWidth * 0.64, headHeight * 0.43, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.10, headY - headHeight * 0.24, headWidth * 0.80, headHeight * 0.10, darkHat)
        FillRect(ctx, headX + headWidth * 0.16, headY - headHeight * 0.33, headWidth * 0.68, headHeight * 0.06, { 246, 219, 159, 255 })
    elseif config.hat == "newsboy" then
        local darkHat = DarkenColor(config.hatColor, 0.48)
        FillRect(ctx, headX - headWidth * 0.08, headY - headHeight * 0.36, headWidth * 1.16, headHeight * 0.22, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.06, headY - headHeight * 0.46, headWidth * 0.72, headHeight * 0.15, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.48, headY - headHeight * 0.15, headWidth * 0.47, headHeight * 0.07, darkHat)
    elseif config.hat == "fedora" then
        local darkHat = DarkenColor(config.hatColor, 0.42)
        FillRect(ctx, headX + headWidth * 0.22, headY - headHeight * 0.53, headWidth * 0.56, headHeight * 0.34, config.hatColor)
        FillRect(ctx, headX - headWidth * 0.12, headY - headHeight * 0.25, headWidth * 1.24, headHeight * 0.10, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.19, headY - headHeight * 0.31, headWidth * 0.62, headHeight * 0.07, darkHat)
    elseif config.hat == "crownBand" then
        local gold = { 246, 219, 159, 255 }
        FillRect(ctx, headX - headWidth * 0.04, headY - headHeight * 0.25, headWidth * 1.08, headHeight * 0.08, gold)
        for point = 0, 4 do
            FillRect(ctx, headX + headWidth * (0.04 + point * 0.22), headY - headHeight * 0.37, headWidth * 0.07, headHeight * 0.16, gold)
        end
    elseif config.hat == "headset" then
        local darkHat = DarkenColor(config.hatColor, 0.42)
        FillRect(ctx, headX - headWidth * 0.12, headY + headHeight * 0.26, headWidth * 0.11, headHeight * 0.31, config.hatColor)
        FillRect(ctx, headX + headWidth * 1.01, headY + headHeight * 0.26, headWidth * 0.11, headHeight * 0.31, config.hatColor)
        FillRect(ctx, headX - headWidth * 0.05, headY - headHeight * 0.18, headWidth * 0.10, headHeight * 0.46, darkHat)
        FillRect(ctx, headX - headWidth * 0.20, headY + headHeight * 0.61, headWidth * 0.26, headHeight * 0.05, config.hatColor)
    elseif config.hat == "bandana" then
        local darkHat = DarkenColor(config.hatColor, 0.44)
        FillRect(ctx, headX - headWidth * 0.08, headY - headHeight * 0.24, headWidth * 1.16, headHeight * 0.13, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.08, headY - headHeight * 0.37, headWidth * 0.84, headHeight * 0.16, config.hatColor)
        FillRect(ctx, headX + headWidth * 0.16, headY - headHeight * 0.21, headWidth * 0.08, headHeight * 0.05, darkHat)
        FillRect(ctx, headX + headWidth * 0.49, headY - headHeight * 0.21, headWidth * 0.08, headHeight * 0.05, darkHat)
        FillRect(ctx, headX + headWidth * 0.76, headY - headHeight * 0.21, headWidth * 0.08, headHeight * 0.05, darkHat)
    end

    if config.accessory == "glasses" or config.accessory == "halfGlasses" then
        Face.DrawGlasses(ctx, config.accessory, cx, headY, headWidth, headHeight, config.accessoryColor, config.gender == "male")
    elseif config.accessory == "star" then
        FillRect(ctx, headX - 8, headY + headHeight * 0.735, 8, 8, config.accessoryColor)
        FillRect(ctx, headX + headWidth, headY + headHeight * 0.735, 8, 8, config.accessoryColor)
    elseif config.accessory == "heartEarrings" then
        local y = headY + headHeight * 0.72
        FillRect(ctx, headX - 8, y, 9, 9, config.accessoryColor)
        FillRect(ctx, headX - 4, y + 7, 5, 6, config.accessoryColor)
        FillRect(ctx, headX + headWidth - 1, y, 9, 9, config.accessoryColor)
        FillRect(ctx, headX + headWidth + 3, y + 7, 5, 6, config.accessoryColor)
    elseif config.accessory == "pearlChoker" then
        for bead = 0, 4 do
            FillRect(ctx, headX + headWidth * (0.18 + bead * 0.13), headY + headHeight * 1.01, headWidth * 0.07, headHeight * 0.06, COLORS.white)
        end
    elseif config.accessory == "ribbonChoker" then
        local y = headY + headHeight * 1.01
        FillRect(ctx, headX + headWidth * 0.27, y, headWidth * 0.46, headHeight * 0.07, config.accessoryColor)
        FillRect(ctx, cx - headWidth * 0.12, y - headHeight * 0.03, headWidth * 0.10, headHeight * 0.12, config.accessoryColor)
        FillRect(ctx, cx + headWidth * 0.02, y - headHeight * 0.03, headWidth * 0.10, headHeight * 0.12, config.accessoryColor)
        FillRect(ctx, cx - headWidth * 0.04, y, headWidth * 0.08, headHeight * 0.08, { 246, 219, 159, 255 })
    elseif config.accessory == "flowerClip" then
        local x = headX + headWidth * 0.78
        local y = headY + headHeight * 0.16
        FillRect(ctx, x, y, headWidth * 0.15, headHeight * 0.12, config.accessoryColor)
        FillRect(ctx, x + headWidth * 0.04, y - headHeight * 0.06, headWidth * 0.07, headHeight * 0.24, config.accessoryColor)
        FillRect(ctx, x + headWidth * 0.05, y + headHeight * 0.03, headWidth * 0.05, headHeight * 0.06, { 246, 219, 159, 255 })
    elseif config.accessory == "earCuff" then
        FillRect(ctx, headX + headWidth * 1.01, headY + headHeight * 0.50, headWidth * 0.08, headHeight * 0.18, config.accessoryColor)
        FillRect(ctx, headX + headWidth * 0.98, headY + headHeight * 0.55, headWidth * 0.08, headHeight * 0.05, { 246, 219, 159, 255 })
    elseif config.accessory == "chainNecklace" then
        local y = headY + headHeight * 1.02
        for link = 0, 4 do
            FillRect(ctx, headX + headWidth * (0.20 + link * 0.12), y + (link % 2) * 3, headWidth * 0.08, headHeight * 0.05, config.accessoryColor)
        end
        FillRect(ctx, cx - headWidth * 0.03, y + headHeight * 0.08, headWidth * 0.06, headHeight * 0.09, config.accessoryColor)
    elseif config.accessory == "tiePin" then
        FillRect(ctx, cx - headWidth * 0.025, headY + headHeight * 1.08, headWidth * 0.05, headHeight * 0.25, config.accessoryColor)
        FillRect(ctx, cx - headWidth * 0.10, headY + headHeight * 1.18, headWidth * 0.20, headHeight * 0.05, { 246, 219, 159, 255 })
    elseif config.accessory == "visor" then
        local visor = { 101, 220, 214, 220 }
        FillRect(ctx, headX - headWidth * 0.06, headY + headHeight * 0.40, headWidth * 1.12, headHeight * 0.16, visor)
        FillRect(ctx, headX + headWidth * 0.45, headY + headHeight * 0.40, headWidth * 0.05, headHeight * 0.16, config.accessoryColor)
    elseif config.accessory == "crossEarring" then
        local x = headX + headWidth * 1.02
        local y = headY + headHeight * 0.67
        FillRect(ctx, x, y, headWidth * 0.07, headHeight * 0.20, config.accessoryColor)
        FillRect(ctx, x - headWidth * 0.04, y + headHeight * 0.06, headWidth * 0.15, headHeight * 0.06, config.accessoryColor)
    end
end

return Face
