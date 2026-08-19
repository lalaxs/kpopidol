--[[
  AlbumCover — 正方形专辑封面。
  底色按组合风格切换；构图、色块和散落图标按专辑 id 稳定变化。
]]

local UI = require("urhox-libs/UI")
local Common = require("IdolCompany.Drawing.Common")

local WHITE = { 255, 255, 255, 255 }
local CREAM = { 255, 249, 243, 255 }

local TYPE_PALETTE = {
    single = {
        jacket = { 255, 186, 208, 255 },
        wash = { 255, 226, 236, 255 },
        accent = { 255, 122, 168, 255 },
        deco = { 255, 214, 107, 255 },
        ink = { 86, 42, 64, 255 },
    },
    mini = {
        jacket = { 186, 168, 246, 255 },
        wash = { 226, 218, 255, 255 },
        accent = { 255, 138, 180, 255 },
        deco = { 255, 226, 140, 255 },
        ink = { 52, 40, 84, 255 },
    },
    full = {
        jacket = { 255, 214, 122, 255 },
        wash = { 255, 236, 186, 255 },
        accent = { 255, 122, 168, 255 },
        deco = { 255, 255, 255, 255 },
        ink = { 84, 52, 28, 255 },
    },
}

local STYLE_PALETTE = {
    pure = {
        jacket = { 255, 214, 226, 255 },
        wash = { 255, 236, 242, 255 },
        accent = { 255, 138, 180, 255 },
        deco = { 255, 214, 107, 255 },
        ink = { 132, 72, 96, 255 },
    },
    cute = {
        jacket = { 255, 176, 198, 255 },
        wash = { 255, 226, 234, 255 },
        accent = { 255, 104, 148, 255 },
        deco = { 115, 224, 196, 255 },
        ink = { 148, 56, 88, 255 },
    },
    sexy = {
        jacket = { 176, 72, 118, 255 },
        wash = { 214, 118, 154, 255 },
        accent = { 255, 214, 107, 255 },
        deco = { 255, 236, 210, 255 },
        ink = { 255, 232, 236, 255 },
    },
    cool = {
        jacket = { 86, 126, 214, 255 },
        wash = { 150, 184, 246, 255 },
        accent = { 255, 138, 180, 255 },
        deco = { 255, 255, 255, 255 },
        ink = { 28, 40, 84, 255 },
    },
}

---@class AlbumCover : Widget
local AlbumCover = UI.Widget:Extend("AlbumCover")

---@param props table
function AlbumCover:Init(props)
    props = props or {}
    props.width = props.width or 84
    props.height = props.height or 84
    props.cornerRadius = props.cornerRadius or 14
    props.pointerEvents = props.pointerEvents or "none"
    props.backgroundColor = props.backgroundColor or { 0, 0, 0, 0 }
    props.borderWidth = props.borderWidth or 0
    UI.Widget.Init(self, props)
end

local function Seeded(key)
    key = tostring(key or "album")
    local n = 2166136261
    for i = 1, #key do
        n = (n * 16777619 + key:byte(i)) % 2147483647
    end
    return function(maximum)
        n = (n * 1103515245 + 12345) % 2147483647
        return n % math.max(1, maximum) + 1
    end
end

local function PaletteOf(albumType, styleId)
    return STYLE_PALETTE[styleId] or TYPE_PALETTE[albumType] or TYPE_PALETTE.single
end

local function WithAlpha(color, alpha)
    return { color[1], color[2], color[3], alpha or color[4] or 255 }
end

local function FillRound(nvg, x, y, w, h, radius, color)
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, x, y, w, h, radius)
    nvgFillColor(nvg, Common.Color(color))
    nvgFill(nvg)
end

local function Pixel(nvg, x, y, size, color)
    Common.FillRect(nvg, x, y, size, size, color)
end

local function Star(nvg, cx, cy, size, color)
    local unit = math.max(2, math.floor(size / 5))
    Pixel(nvg, cx - unit * 0.5, cy - unit * 2, unit, color)
    Pixel(nvg, cx - unit * 2, cy - unit * 0.5, unit * 5, color)
    Pixel(nvg, cx - unit * 0.5, cy + unit * 1.5, unit, color)
end

local function Heart(nvg, cx, cy, size, color)
    local unit = math.max(2, math.floor(size / 5))
    Pixel(nvg, cx - unit * 1.5, cy - unit, unit, color)
    Pixel(nvg, cx + unit * 0.5, cy - unit, unit, color)
    Pixel(nvg, cx - unit * 2.5, cy, unit * 5, color)
    Pixel(nvg, cx - unit * 1.5, cy + unit, unit * 3, color)
    Pixel(nvg, cx - unit * 0.5, cy + unit * 2, unit, color)
end

local function Spark(nvg, cx, cy, size, color)
    local unit = math.max(2, math.floor(size / 3))
    Pixel(nvg, cx - unit * 0.5, cy - unit * 1.5, unit, color)
    Pixel(nvg, cx - unit * 1.5, cy - unit * 0.5, unit * 3, color)
    Pixel(nvg, cx - unit * 0.5, cy + unit * 0.5, unit, color)
end

local function Diamond(nvg, cx, cy, size, color)
    local unit = math.max(2, math.floor(size / 7))
    Pixel(nvg, cx - unit * 0.5, cy - unit * 3, unit, color)
    Pixel(nvg, cx - unit * 1.5, cy - unit * 2, unit * 3, color)
    Pixel(nvg, cx - unit * 2.5, cy - unit, unit * 5, color)
    Pixel(nvg, cx - unit * 3.5, cy, unit * 7, color)
    Pixel(nvg, cx - unit * 2.5, cy + unit, unit * 5, color)
    Pixel(nvg, cx - unit * 1.5, cy + unit * 2, unit * 3, color)
    Pixel(nvg, cx - unit * 0.5, cy + unit * 3, unit, color)
end

local function Flower(nvg, cx, cy, size, color)
    local unit = math.max(2, math.floor(size / 7))
    Pixel(nvg, cx - unit * 0.5, cy - unit * 3, unit, color)
    Pixel(nvg, cx - unit * 3, cy - unit * 0.5, unit, color)
    Pixel(nvg, cx + unit * 2, cy - unit * 0.5, unit, color)
    Pixel(nvg, cx - unit * 0.5, cy + unit * 2, unit, color)
    Pixel(nvg, cx - unit * 1.5, cy - unit * 1.5, unit * 3, color)
    Pixel(nvg, cx - unit * 1.5, cy - unit * 0.5, unit * 3, color)
    Pixel(nvg, cx - unit * 0.5, cy - unit * 0.5, unit, WHITE)
end

local function Note(nvg, cx, cy, size, color)
    local unit = math.max(2, math.floor(size / 6))
    Pixel(nvg, cx - unit * 2, cy + unit, unit * 2, color)
    Pixel(nvg, cx - unit, cy - unit * 3, unit, color)
    Pixel(nvg, cx - unit, cy - unit * 2, unit, color)
    Pixel(nvg, cx - unit, cy - unit, unit, color)
    Pixel(nvg, cx, cy - unit * 3, unit * 2, color)
end

local function DrawMotif(nvg, motif, cx, cy, size, color)
    if motif == "heart" then
        Heart(nvg, cx, cy, size, color)
    elseif motif == "spark" then
        Spark(nvg, cx, cy, size, color)
    elseif motif == "diamond" then
        Diamond(nvg, cx, cy, size, color)
    elseif motif == "flower" then
        Flower(nvg, cx, cy, size, color)
    elseif motif == "note" then
        Note(nvg, cx, cy, size, color)
    else
        Star(nvg, cx, cy, size, color)
    end
end

local LAYOUTS = {
    diagonal = function(nvg, x, y, w, h, radius, palette)
        FillRound(nvg, x - w * 0.18, y + h * 0.08, w * 0.72, h * 0.28, radius, WithAlpha(palette.wash, 220))
        FillRound(nvg, x + w * 0.42, y + h * 0.58, w * 0.72, h * 0.34, radius, WithAlpha(palette.accent, 70))
        Common.FillRect(nvg, x + w * 0.08, y + h * 0.72, w * 0.28, h * 0.08, palette.deco)
    end,
    frame = function(nvg, x, y, w, h, radius, palette)
        FillRound(nvg, x + w * 0.10, y + h * 0.10, w * 0.80, h * 0.80, math.max(6, radius * 0.7), WithAlpha(WHITE, 48))
        FillRound(nvg, x + w * 0.18, y + h * 0.18, w * 0.64, h * 0.64, math.max(6, radius * 0.55), WithAlpha(palette.wash, 180))
        Common.FillRect(nvg, x + w * 0.18, y + h * 0.18, w * 0.18, h * 0.06, palette.accent)
    end,
    stripe = function(nvg, x, y, w, h, radius, palette)
        Common.FillRect(nvg, x, y + h * 0.18, w, h * 0.10, WithAlpha(palette.wash, 230))
        Common.FillRect(nvg, x, y + h * 0.46, w, h * 0.08, WithAlpha(palette.accent, 90))
        Common.FillRect(nvg, x, y + h * 0.72, w, h * 0.12, WithAlpha(palette.deco, 150))
        FillRound(nvg, x + w * 0.62, y + h * 0.08, w * 0.28, h * 0.28, radius, WithAlpha(WHITE, 70))
    end,
    mosaic = function(nvg, x, y, w, h, radius, palette)
        FillRound(nvg, x + w * 0.08, y + h * 0.10, w * 0.36, h * 0.28, radius, WithAlpha(palette.wash, 210))
        FillRound(nvg, x + w * 0.56, y + h * 0.18, w * 0.32, h * 0.22, radius, WithAlpha(WHITE, 80))
        FillRound(nvg, x + w * 0.14, y + h * 0.58, w * 0.28, h * 0.24, radius, WithAlpha(palette.accent, 80))
        FillRound(nvg, x + w * 0.52, y + h * 0.62, w * 0.36, h * 0.22, radius, WithAlpha(palette.deco, 120))
    end,
}

local STYLE_LAYOUTS = {
    pure = { "frame", "diagonal", "stripe" },
    cute = { "mosaic", "diagonal", "stripe" },
    sexy = { "diagonal", "stripe", "mosaic" },
    cool = { "stripe", "frame", "mosaic" },
}

local STYLE_MOTIFS = {
    pure = { "heart", "star", "spark" },
    cute = { "heart", "heart", "star" },
    sexy = { "heart", "spark", "star" },
    cool = { "star", "spark", "star" },
}

local STYLE_HERO = {
    pure = { "heart", "flower", "star" },
    cute = { "heart", "star", "flower" },
    sexy = { "diamond", "heart", "spark" },
    cool = { "star", "note", "diamond" },
}

local DECO_SLOTS = {
    { x = 0.14, y = 0.14, size = 0.10 },
    { x = 0.86, y = 0.12, size = 0.09 },
    { x = 0.16, y = 0.84, size = 0.10 },
    { x = 0.86, y = 0.82, size = 0.11 },
    { x = 0.50, y = 0.10, size = 0.07 },
    { x = 0.10, y = 0.48, size = 0.08 },
    { x = 0.90, y = 0.50, size = 0.08 },
}

---@param nvg NVGContextWrapper
function AlbumCover:Render(nvg)
    local layout = self:GetAbsoluteLayout()
    local x, y, w, h = layout.x, layout.y, layout.w, layout.h
    if w <= 2 or h <= 2 then return end

    local radius = math.min(self.props.cornerRadius or 14, w * 0.18, h * 0.18)
    local palette = PaletteOf(self.props.albumType, self.props.styleId)
    local roll = Seeded(self.props.seed)
    local styleId = self.props.styleId or "pure"
    local deco = math.min(w, h)

    nvgSave(nvg)
    nvgIntersectScissor(nvg, x, y, w, h)

    FillRound(nvg, x, y, w, h, radius, palette.jacket)

    local layouts = STYLE_LAYOUTS[styleId] or STYLE_LAYOUTS.pure
    local layoutId = layouts[roll(#layouts)]
    local paint = LAYOUTS[layoutId] or LAYOUTS.diagonal
    paint(nvg, x, y, w, h, radius, palette)

    local motifs = STYLE_MOTIFS[styleId] or STYLE_MOTIFS.pure
    local decoCount = 5 + roll(2)
    local start = roll(#DECO_SLOTS)
    for index = 1, decoCount do
        local slot = DECO_SLOTS[((start + index * 2 - 2) % #DECO_SLOTS) + 1]
        local motif = motifs[((index + roll(2) - 1) % #motifs) + 1]
        local color = (index % 2 == 0) and palette.deco or palette.accent
        if index == 3 then color = palette.ink or color end
        local size = deco * (slot.size + (roll(3) - 2) * 0.012)
        local px = x + w * (slot.x + (roll(5) - 3) * 0.012)
        local py = y + h * (slot.y + (roll(5) - 3) * 0.012)
        DrawMotif(nvg, motif, px, py, size, color)
    end

    local heroes = STYLE_HERO[styleId] or STYLE_HERO.pure
    local hero = heroes[roll(#heroes)]
    local heroColor = (roll(2) == 1) and (palette.ink or palette.accent) or palette.accent
    DrawMotif(nvg, hero, x + w * 0.50, y + h * 0.52, deco * 0.42, heroColor)

    nvgRestore(nvg)
end

return AlbumCover
