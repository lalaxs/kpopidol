--[[
  GenderMark — 纯线条男女标识（NanoVG 矢量，不用 emoji / 色块底）
]]

local Widget = require("urhox-libs/UI/Core/Widget")

---@class GenderMark : Widget
local GenderMark = Widget:Extend("GenderMark")

local MALE_COLOR = { 64, 148, 236, 255 }
local FEMALE_COLOR = { 255, 122, 168, 255 }

local function IsMale(gender)
    return gender == "M" or gender == "male"
end

---@param props table?
function GenderMark:Init(props)
    props = props or {}
    props.width = props.width or 18
    props.height = props.height or 18
    props.backgroundColor = { 0, 0, 0, 0 }
    props.borderWidth = 0
    self.male_ = IsMale(props.gender)
    self.color_ = props.color or (self.male_ and MALE_COLOR or FEMALE_COLOR)
    Widget.Init(self, props)
end

function GenderMark:SetGender(gender)
    self.male_ = IsMale(gender)
    self.color_ = self.props.color or (self.male_ and MALE_COLOR or FEMALE_COLOR)
    return self
end

function GenderMark:Render(nvg)
    local l = self:GetAbsoluteLayout()
    local color = self.color_ or FEMALE_COLOR
    local size = math.min(l.w, l.h)
    if size <= 0 then return end

    local cx = l.x + l.w * 0.5
    local cy = l.y + l.h * 0.5
    local stroke = math.max(1.6, size * 0.16)
    nvgSave(nvg)
    nvgLineCap(nvg, NVG_ROUND)
    nvgLineJoin(nvg, NVG_ROUND)
    nvgStrokeWidth(nvg, stroke)
    nvgStrokeColor(nvg, nvgRGBA(color[1], color[2], color[3], color[4] or 255))

    if self.male_ then
        -- ♂：左下圆圈 + 右上箭头
        local radius = size * 0.26
        local circleX = cx - size * 0.12
        local circleY = cy + size * 0.12
        nvgBeginPath(nvg)
        nvgCircle(nvg, circleX, circleY, radius)
        nvgStroke(nvg)

        local tipX = cx + size * 0.32
        local tipY = cy - size * 0.32
        local startX = circleX + radius * 0.68
        local startY = circleY - radius * 0.68
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, startX, startY)
        nvgLineTo(nvg, tipX, tipY)
        nvgStroke(nvg)

        local arrow = size * 0.18
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, tipX - arrow, tipY)
        nvgLineTo(nvg, tipX, tipY)
        nvgLineTo(nvg, tipX, tipY + arrow)
        nvgStroke(nvg)
    else
        -- ♀：上方圆圈 + 下方十字
        local radius = size * 0.26
        local circleY = cy - size * 0.14
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, circleY, radius)
        nvgStroke(nvg)

        local stemTop = circleY + radius
        local stemBottom = cy + size * 0.36
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx, stemTop)
        nvgLineTo(nvg, cx, stemBottom)
        nvgStroke(nvg)

        local crossY = stemTop + (stemBottom - stemTop) * 0.46
        local cross = size * 0.18
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - cross, crossY)
        nvgLineTo(nvg, cx + cross, crossY)
        nvgStroke(nvg)
    end

    nvgRestore(nvg)
end

return GenderMark
