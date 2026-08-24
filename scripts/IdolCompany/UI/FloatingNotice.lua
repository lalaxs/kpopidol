-- 通用禁止操作飘字：独立于页面树渲染，不占布局，不阻塞输入。
local UI = require("urhox-libs/UI")
local Theme = UI.Theme

local FloatingNotice = {}
FloatingNotice.__index = FloatingNotice

local VARIANT_COLORS = {
    info = { 133, 158, 229, 255 },
    success = { 64, 196, 168, 255 },
    warning = { 255, 202, 93, 255 },
    error = { 255, 90, 122, 255 },
}

local function Clamp(value, minValue, maxValue)
    return math.max(minValue, math.min(maxValue, value))
end

local function Lerp(from, to, t)
    return from + (to - from) * t
end

local function EaseOut(t)
    return 1 - (1 - t) * (1 - t)
end

function FloatingNotice.New()
    local self = setmetatable({}, FloatingNotice)
    self.active_ = nil
    self.registered_ = false
    return self
end

function FloatingNotice:Show(message, variant)
    if not message or message == "" then return end

    if not self.registered_ then
        UI.RegisterGlobalComponent("IdolCompanyFloatingNotice", self)
        self.registered_ = true
    end

    self.active_ = {
        message = tostring(message),
        variant = variant or "warning",
        elapsed = 0,
        duration = 1.0,
    }
    print("[NOTICE] 飘字：" .. tostring(message))
end

function FloatingNotice:Clear()
    self.active_ = nil
end

function FloatingNotice:Update(dt)
    if not self.active_ then return end
    self.active_.elapsed = self.active_.elapsed + dt
    if self.active_.elapsed >= self.active_.duration then
        self.active_ = nil
    end
end

function FloatingNotice:Render(nvg)
    local notice = self.active_
    if not notice then return end

    local screenW = UI.GetWidth() or 390
    local screenH = UI.GetHeight() or 800
    local fontSize = Theme.FontSizeOf("bodyLarge")
    local fontFace = Theme.FontFace("sans", "bold")
    local textWidth = UI.MeasureTextWidth(notice.message, fontSize, fontFace) or 0
    local panelWidth = Clamp(textWidth + 54, 180, screenW * 0.82)
    local panelHeight = 42
    local panelX = (screenW - panelWidth) / 2
    local centerY = screenH * 0.46
    local progress = Clamp(notice.elapsed / notice.duration, 0, 1)
    local y
    local alpha

    if progress < 0.18 then
        local t = EaseOut(progress / 0.18)
        y = centerY + Lerp(18, 0, t)
        alpha = t
    elseif progress < 0.70 then
        local t = (progress - 0.18) / 0.52
        y = centerY - Lerp(0, 10, t)
        alpha = 1
    else
        local t = EaseOut((progress - 0.70) / 0.30)
        y = centerY - Lerp(10, 30, t)
        alpha = 1 - t
    end

    local accent = VARIANT_COLORS[notice.variant] or VARIANT_COLORS.warning
    local background = { 36, 28, 48, 238 }
    local radius = panelHeight / 2

    nvgSave(nvg)
    nvgGlobalAlpha(nvg, alpha)

    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, panelX, y + 3, panelWidth, panelHeight, radius)
    nvgFillColor(nvg, nvgRGBA(40, 20, 40, 38))
    nvgFill(nvg)

    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, panelX, y, panelWidth, panelHeight, radius)
    nvgFillColor(nvg, nvgRGBA(background[1], background[2], background[3], background[4]))
    nvgFill(nvg)

    nvgBeginPath(nvg)
    nvgCircle(nvg, panelX + 20, y + panelHeight / 2, 5)
    nvgFillColor(nvg, nvgRGBA(accent[1], accent[2], accent[3], accent[4]))
    nvgFill(nvg)

    nvgFontFace(nvg, fontFace)
    nvgFontSize(nvg, fontSize)
    nvgFillColor(nvg, nvgRGBA(255, 255, 255, 255))
    nvgTextAlign(nvg, NVG_ALIGN_LEFT + NVG_ALIGN_MIDDLE)
    nvgSave(nvg)
    nvgIntersectScissor(nvg, panelX + 34, y, panelWidth - 46, panelHeight)
    nvgText(nvg, panelX + 34, y + panelHeight / 2, notice.message, nil)
    nvgRestore(nvg)

    nvgRestore(nvg)
end

return FloatingNotice
