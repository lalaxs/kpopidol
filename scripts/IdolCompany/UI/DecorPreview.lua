--[[
  UI/DecorPreview.lua — 装修物品预览组件（自定义 UI Widget）

  在 urhox-libs/UI 组件树中内嵌程序化家具绘制：
  渲染时复用 Drawing/Decor.Draw，与装修模式底部列表卡片、房间内展示的
  家具图片完全一致（同一套绘制函数、同一视觉语言）。
  用法（声明式 children）：
      local DecorPreview = require("IdolCompany.UI.DecorPreview")
      UI.Panel { children = {
          DecorPreview({ itemId = "floor_plant", width = 96, height = 96, padding = 8 }),
      } }
]]

local Widget = require("urhox-libs/UI/Core/Widget")
local DecorDrawing = require("IdolCompany.Drawing.Decor")

---@class DecorPreviewProps : WidgetProps
---@field itemId? string 家具目录 id（Catalogs.DECOR_ITEMS[].id）
---@field padding? number 内容内边距（像素，默认 4）

---@class DecorPreview : Widget
---@overload fun(props?: DecorPreviewProps): DecorPreview
local DecorPreview = Widget:Extend("DecorPreview")

function DecorPreview:Init(props)
    props = props or {}
    Widget.Init(self, props)
    self.itemId = props.itemId
    self.padding = tonumber(props.padding) or 4
end

function DecorPreview:Render(nvg)
    -- 背景（圆角白卡 + 边框由 props 声明，见调用处）
    self:RenderFullBackground(nvg)
    local l = self:GetAbsoluteLayout()
    if not self.itemId or l.w <= 0 or l.h <= 0 then return end
    local p = math.max(0, self.padding)
    nvgSave(nvg)
    nvgIntersectScissor(nvg, l.x, l.y, l.w, l.h)
    DecorDrawing.Draw(nvg, nil, self.itemId, l.x + p, l.y + p, l.w - p * 2, l.h - p * 2)
    nvgRestore(nvg)
end

return DecorPreview
