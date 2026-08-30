--[[
  ArchiveMark — 方块像素档案夹，渲染方式对齐 TrophyMark（组合详情页"回归档案"入口图标）
]]

local UI = require("urhox-libs/UI")
local Common = require("IdolCompany.Drawing.Common")

---@class ArchiveMark : Widget
local ArchiveMark = UI.Widget:Extend("ArchiveMark")

-- 米白纸色文件夹 + 主题粉标签条，在深色横幅上清晰可读
local PAPER = { 232, 226, 236, 255 }
local PAPER_DARK = { 182, 172, 194, 255 }
local PAPER_LIGHT = { 248, 244, 250, 255 }
local PINK = { 255, 150, 172, 255 }
local INNER = { 206, 198, 214, 255 }

-- 10x12 像素档案夹：左上标签耳、纸色夹身、粉色标签条、内页线、底部投影
local PIXELS = {
    { 0, 0, 2, 2, 0, 0, 0, 0, 0, 0 },
    { 0, 0, 2, 2, 1, 1, 1, 1, 1, 1 },
    { 3, 3, 3, 3, 3, 3, 3, 3, 3, 3 },
    { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 },
    { 1, 4, 4, 4, 4, 4, 4, 4, 4, 1 },
    { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 },
    { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 },
    { 1, 5, 5, 5, 5, 5, 5, 5, 5, 1 },
    { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 },
    { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 },
    { 2, 2, 2, 2, 2, 2, 2, 2, 2, 2 },
    { 2, 2, 2, 2, 2, 2, 2, 2, 2, 2 },
}

local PALETTE = {
    [1] = PAPER,
    [2] = PAPER_DARK,
    [3] = PAPER_LIGHT,
    [4] = PINK,
    [5] = INNER,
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
