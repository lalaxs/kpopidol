--[[
  EditMark — 矢量铅笔编辑图标（改名入口），风格对齐 TrophyMark / ArchiveMark。
  纯 NanoVG 路径绘制，随控件尺寸等比缩放，pointerEvents 关闭以透传点击给父容器。
]]

local UI = require("urhox-libs/UI")

---@class EditMark : Widget
local EditMark = UI.Widget:Extend("EditMark")

local BODY = { 236, 240, 246, 255 }   -- 笔杆
local TIP = { 244, 208, 148, 255 }    -- 笔尖削木
local LEAD = { 66, 62, 58, 255 }      -- 笔芯
local ERASER = { 246, 158, 134, 255 } -- 橡皮

-- 浅色背景下的铅笔配色（深色笔杆，白底上同样可辨；与默认版同构同比例）
local BODY_DARK = { 92, 84, 98, 255 }
local LEAD_DARK = { 30, 26, 32, 255 }

---@param nvg NVGContextWrapper
---@param pts number[][]
---@param color number[]
local function FillPoly(nvg, pts, color)
    nvgBeginPath(nvg)
    nvgMoveTo(nvg, pts[1][1], pts[1][2])
    for i = 2, #pts do
        nvgLineTo(nvg, pts[i][1], pts[i][2])
    end
    nvgClosePath(nvg)
    nvgFillColor(nvg, nvgRGBA(color[1], color[2], color[3], color[4] or 255))
    nvgFill(nvg)
end

---@param props table?
function EditMark:Init(props)
    props = props or {}
    props.width = props.width or 18
    props.height = props.height or 18
    props.backgroundColor = props.backgroundColor or { 0, 0, 0, 0 }
    props.borderWidth = 0
    props.pointerEvents = props.pointerEvents or "none"
    -- dark=true：浅色背景配色（深色笔杆/笔芯），默认深色背景配色（浅色笔杆）
    self.dark_ = props.dark == true
    props.dark = nil
    UI.Widget.Init(self, props)
end

---@param nvg NVGContextWrapper
function EditMark:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if l.w <= 0 or l.h <= 0 then return end
    local s = math.min(l.w, l.h)
    if s < 8 then return end

    -- 铅笔沿右上→左下对角线放置：
    --   A = 笔尖顶点（左下），B = 笔身与笔尖交界中心，C = 笔杆末端（橡皮）中心
    --   u = 沿轴单位向量（指向右上），p = 垂直轴向单位向量
    local k = 0.7071 -- √2 / 2
    local bodyColor = self.dark_ and BODY_DARK or BODY
    local leadColor = self.dark_ and LEAD_DARK or LEAD
    local ux, uy = k, -k
    local px, py = k, k
    local halfW = s * 0.15
    local tipLen = s * 0.26
    local bodyLen = s * 0.46

    local ax, ay = l.x + s * 0.16, l.y + s * 0.84
    local bx, by = ax + ux * tipLen, ay + uy * tipLen
    local cx, cy = bx + ux * bodyLen, by + uy * bodyLen

    local function offset(x, y, d)
        return x + px * d, y + py * d
    end

    -- 笔杆：从笔尖根到橡皮端的四边形
    local b1x, b1y = offset(bx, by, halfW)
    local b2x, b2y = offset(cx, cy, halfW)
    local b3x, b3y = offset(cx, cy, -halfW)
    local b4x, b4y = offset(bx, by, -halfW)
    FillPoly(nvg, { { b1x, b1y }, { b2x, b2y }, { b3x, b3y }, { b4x, b4y } }, bodyColor)

    -- 橡皮：笔杆末端一小段
    local ex, ey = cx - ux * (s * 0.13), cy - uy * (s * 0.13)
    local e1x, e1y = offset(ex, ey, halfW)
    local e2x, e2y = offset(ex, ey, -halfW)
    FillPoly(nvg, { { b2x, b2y }, { e1x, e1y }, { e2x, e2y }, { b3x, b3y } }, ERASER)

    -- 笔尖削木：A 与笔身交界构成的三角形
    FillPoly(nvg, { { ax, ay }, { b1x, b1y }, { b4x, b4y } }, TIP)

    -- 笔芯：笔尖内的小三角
    local leadLen = s * 0.11
    local mx, my = ax + ux * leadLen, ay + uy * leadLen
    local leadHalf = halfW * 0.42
    local l1x, l1y = offset(mx, my, leadHalf)
    local l2x, l2y = offset(mx, my, -leadHalf)
    FillPoly(nvg, { { ax, ay }, { l1x, l1y }, { l2x, l2y } }, leadColor)
end

return EditMark
