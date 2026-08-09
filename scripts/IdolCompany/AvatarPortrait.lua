local UI = require("urhox-libs/UI")
local CharacterEditor = require("IdolCompany.CharacterEditor")

---@class AvatarPortraitProps : WidgetProps
---@field appearance table
---@field maskColor table|nil

---@class AvatarPortrait : Widget
local AvatarPortrait = UI.Widget:Extend("AvatarPortrait")

---@param props AvatarPortraitProps
function AvatarPortrait:Init(props)
    props = props or {}
    props.width = props.width or 64
    props.height = props.height or props.width
    props.pointerEvents = props.pointerEvents or "none"
    UI.Widget.Init(self, props)
end

---@param nvg NVGContextWrapper
function AvatarPortrait:Render(nvg)
    local layout = self:GetAbsoluteLayout()
    local diameter = math.min(layout.w, layout.h)
    local uiScale = math.max(UI.GetScale(), 0.01)
    local maskPadding = math.max(2, 2 / uiScale)
    CharacterEditor.DrawAvatar(nvg, self.props.appearance, layout.x + layout.w * 0.5,
        layout.y + layout.h * 0.5, diameter, self.props.maskColor, maskPadding)
end

return AvatarPortrait
