--[[
  TrophyMark — 方块像素奖杯，风格对齐角色立绘
]]

local UI = require("urhox-libs/UI")
local Common = require("IdolCompany.Drawing.Common")

---@class TrophyMark : Widget
local TrophyMark = UI.Widget:Extend("TrophyMark")

local GOLD = { 239, 194, 76, 255 }
local GOLD_DARK = { 196, 138, 36, 255 }
local GOLD_LIGHT = { 255, 228, 140, 255 }
local STEM = { 176, 122, 48, 255 }
local BASE = { 92, 70, 48, 255 }
local BASE_TOP = { 132, 98, 58, 255 }

-- 10x12 像素奖杯：杯口、杯身、双耳、杯柱、底座
local PIXELS = {
    { 0, 0, 0, 1, 1, 1, 1, 0, 0, 0 },
    { 0, 2, 1, 3, 3, 3, 3, 1, 2, 0 },
    { 2, 0, 1, 3, 3, 3, 1, 1, 0, 2 },
    { 2, 0, 1, 1, 1, 1, 1, 1, 0, 2 },
    { 0, 2, 1, 1, 1, 1, 1, 1, 2, 0 },
    { 0, 0, 0, 1, 1, 1, 1, 0, 0, 0 },
    { 0, 0, 0, 0, 4, 4, 0, 0, 0, 0 },
    { 0, 0, 0, 0, 4, 4, 0, 0, 0, 0 },
    { 0, 0, 0, 5, 5, 5, 5, 0, 0, 0 },
    { 0, 0, 6, 6, 6, 6, 6, 6, 0, 0 },
    { 0, 0, 5, 5, 5, 5, 5, 5, 0, 0 },
    { 0, 0, 6, 6, 6, 6, 6, 6, 0, 0 },
}

-- 多色变体：gold 金（最高含金量）/ silver 银 / bronze 铜 / jade 青瓷（综艺电台） / dim 灰（未获得）
local PALETTES = {
    gold = {
        [1] = GOLD,
        [2] = GOLD_DARK,
        [3] = GOLD_LIGHT,
        [4] = STEM,
        [5] = BASE_TOP,
        [6] = BASE,
    },
    silver = {
        [1] = { 216, 222, 232, 255 },
        [2] = { 148, 158, 174, 255 },
        [3] = { 244, 248, 254, 255 },
        [4] = { 116, 126, 144, 255 },
        [5] = { 78, 86, 102, 255 },
        [6] = { 96, 104, 122, 255 },
    },
    bronze = {
        [1] = { 214, 148, 92, 255 },
        [2] = { 168, 102, 58, 255 },
        [3] = { 244, 188, 128, 255 },
        [4] = { 132, 84, 50, 255 },
        [5] = { 92, 60, 38, 255 },
        [6] = { 116, 78, 48, 255 },
    },
    jade = {
        [1] = { 96, 186, 176, 255 },
        [2] = { 58, 132, 128, 255 },
        [3] = { 150, 222, 210, 255 },
        [4] = { 56, 112, 112, 255 },
        [5] = { 40, 78, 80, 255 },
        [6] = { 50, 96, 98, 255 },
    },
    dim = {
        [1] = { 198, 192, 202, 255 },
        [2] = { 150, 144, 156, 255 },
        [3] = { 224, 218, 228, 255 },
        [4] = { 128, 122, 134, 255 },
        [5] = { 96, 92, 102, 255 },
        [6] = { 110, 104, 116, 255 },
    },
}

---@param props table?
function TrophyMark:Init(props)
    props = props or {}
    props.width = props.width or 36
    props.height = props.height or 42
    props.backgroundColor = props.backgroundColor or { 0, 0, 0, 0 }
    props.borderWidth = 0
    props.pointerEvents = props.pointerEvents or "none"
    self.variant = PALETTES[props.variant] and props.variant or "gold"
    UI.Widget.Init(self, props)
end

---@param nvg NVGContextWrapper
function TrophyMark:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if l.w <= 0 or l.h <= 0 then return end
    local palette = PALETTES[self.variant] or PALETTES.gold
    local cols, rows = 10, 12
    local cell = math.floor(math.min(l.w / cols, l.h / rows))
    if cell < 1 then return end
    local ox = math.floor(l.x + (l.w - cell * cols) * 0.5)
    local oy = math.floor(l.y + (l.h - cell * rows) * 0.5)
    for row = 1, rows do
        local line = PIXELS[row]
        for col = 1, cols do
            local color = palette[line[col]]
            if color then
                Common.FillRect(nvg, ox + (col - 1) * cell, oy + (row - 1) * cell, cell, cell, color)
            end
        end
    end
end

return TrophyMark
