--[[
  ArchiveMark — 方块像素档案夹，风格对齐奖杯入口
]]

local UI = require("urhox-libs/UI")
local Common = require("IdolCompany.Drawing.Common")

---@class ArchiveMark : Widget
local ArchiveMark = UI.Widget:Extend("ArchiveMark")

local FOLDER = { 236, 176, 72, 255 }
local FOLDER_DARK = { 188, 122, 36, 255 }
local FOLDER_LIGHT = { 255, 214, 122, 255 }
local TAB = { 255, 228, 156, 255 }
local PAGE = { 250, 244, 228, 255 }
local LINE = { 196, 154, 92, 255 }

-- 10x12 像素档案夹：页签、封面、纸页、横纹
local PIXELS = {
    { 0, 0, 4, 4, 4, 0, 0, 0, 0, 0 },
    { 0, 1, 3, 3, 3, 1, 1, 1, 1, 0 },
    { 1, 3, 3, 3, 3, 3, 3, 3, 3, 1 },
    { 1, 5, 5, 5, 5, 5, 5, 5, 5, 1 },
    { 1, 5, 6, 6, 6, 6, 6, 6, 5, 2 },
    { 1, 5, 5, 5, 5, 5, 5, 5, 5, 2 },
    { 1, 5, 6, 6, 6, 6, 6, 6, 5, 2 },
    { 1, 5, 5, 5, 5, 5, 5, 5, 5, 2 },
    { 1, 5, 6, 6, 6, 6, 6, 6, 5, 2 },
    { 1, 5, 5, 5, 5, 5, 5, 5, 5, 2 },
    { 1, 3, 3, 3, 3, 3, 3, 3, 3, 2 },
    { 0, 2, 2, 2, 2, 2, 2, 2, 2, 0 },
}

local PALETTE = {
    [1] = FOLDER,
    [2] = FOLDER_DARK,
    [3] = FOLDER_LIGHT,
    [4] = TAB,
    [5] = PAGE,
    [6] = LINE,
}

---@param props table?
function ArchiveMark:Init(props)
    props = props or {}
    props.width = props.width or 36
    props.height = props.height or 42
    props.backgroundColor = props.backgroundColor or { 0, 0, 0, 0 }
    props.borderWidth = 0
    props.pointerEvents = props.pointerEvents or "none"
    UI.Widget.Init(self, props)
end

---@param nvg NVGContextWrapper
function ArchiveMark:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if l.w <= 0 or l.h <= 0 then return end
    local cols, rows = 10, 12
    local cell = math.floor(math.min(l.w / cols, l.h / rows))
    if cell < 1 then return end
    local ox = math.floor(l.x + (l.w - cell * cols) * 0.5)
    local oy = math.floor(l.y + (l.h - cell * rows) * 0.5)
    for row = 1, rows do
        local line = PIXELS[row]
        for col = 1, cols do
            local color = PALETTE[line[col]]
            if color then
                Common.FillRect(nvg, ox + (col - 1) * cell, oy + (row - 1) * cell, cell, cell, color)
            end
        end
    end
end

return ArchiveMark
