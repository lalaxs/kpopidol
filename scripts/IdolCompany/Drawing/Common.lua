--[[ Character drawing primitives ]]
local Common = {}

Common.COLORS = {
    accent = { 110, 181, 236, 255 },
    outline = { 58, 56, 53, 255 },
    white = { 255, 255, 255, 255 },
}

local DARKENED_COLORS = setmetatable({}, { __mode = "k" })

function Common.DarkenColor(color, factor)
    local variants = DARKENED_COLORS[color]
    if not variants then
        variants = {}
        DARKENED_COLORS[color] = variants
    end
    local cached = variants[factor]
    if cached then return cached end

    cached = {
        math.floor(color[1] * factor),
        math.floor(color[2] * factor),
        math.floor(color[3] * factor),
        color[4] or 255,
    }
    variants[factor] = cached
    return cached
end

function Common.DarkenHair(color)
    return Common.DarkenColor(color, 0.82)
end

function Common.Color(color)
    return nvgRGBA(color[1], color[2], color[3], color[4] or 255)
end

function Common.FillRect(ctx, x, y, width, height, color)
    -- 方块角色一律吸附物理逻辑像素网格，并让填充覆盖右下边缘。
    -- 这样相邻部件不会因小数坐标或抗锯齿产生 1px 透缝。
    local left = math.floor(x)
    local top = math.floor(y)
    local right = math.ceil(x + width)
    local bottom = math.ceil(y + height)
    nvgBeginPath(ctx)
    nvgRect(ctx, left, top, math.max(1, right - left), math.max(1, bottom - top))
    nvgFillColor(ctx, Common.Color(color))
    nvgFill(ctx)
end

function Common.StrokeRect(ctx, x, y, width, height, color, widthValue)
    nvgBeginPath(ctx)
    nvgRect(ctx, x, y, width, height)
    nvgStrokeColor(ctx, Common.Color(color))
    nvgStrokeWidth(ctx, widthValue)
    nvgStroke(ctx)
end

function Common.Text(ctx, fontId, x, y, size, align, color, value)
    nvgFontFaceId(ctx, fontId)
    nvgFontSize(ctx, size)
    nvgTextAlign(ctx, align)
    nvgFillColor(ctx, Common.Color(color))
    nvgText(ctx, x, y, value, nil)
end


return Common
