local UI = require("urhox-libs/UI")
local CharacterEditor = require("IdolCompany.CharacterEditor")

---@class CharacterFigureProps : WidgetProps
---@field appearance table
---@field actionId string|nil
---@field backgroundColor table|nil  -- nil / false 表示透明无底板

--- 全身角色立绘（默认透明背景，无方框）
---@class CharacterFigure : Widget
local CharacterFigure = UI.Widget:Extend("CharacterFigure")

---@param props CharacterFigureProps
function CharacterFigure:Init(props)
    props = props or {}
    props.width = props.width or 120
    props.height = props.height or 160
    props.pointerEvents = props.pointerEvents or "none"
    props.actionId = props.actionId or "idle"
    UI.Widget.Init(self, props)
end

---@param nvg NVGContextWrapper
function CharacterFigure:Render(nvg)
    local layout = self:GetAbsoluteLayout()
    local w = layout.w
    local h = layout.h
    if w <= 0 or h <= 0 then return end

    -- 仅当明确传入 backgroundColor 时才画底板；默认完全透明
    local bg = self.props.backgroundColor
    if type(bg) == "table" then
        local r = bg[1] or 255
        local g = bg[2] or 240
        local b = bg[3] or 244
        local a = bg[4] or 255
        if a > 0 then
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, layout.x, layout.y, w, h, 16)
            nvgFillColor(nvg, nvgRGBA(r, g, b, a))
            nvgFill(nvg)
        end
    end

    -- 角色参考包围：宽约 184*scale，高约 260*scale；baseY 为脚底
    local scale = math.min(w / 220, h / 300)
    local centerX = layout.x + w * 0.5
    local baseY = layout.y + h - math.max(4, 8 * scale)

    nvgSave(nvg)
    nvgIntersectScissor(nvg, layout.x, layout.y, w, h)
    CharacterEditor.DrawCharacter(
        nvg,
        self.props.appearance,
        centerX,
        baseY,
        scale,
        self.props.actionId or "idle",
        0,
        0,
        nil
    )
    nvgRestore(nvg)
end

return CharacterFigure
