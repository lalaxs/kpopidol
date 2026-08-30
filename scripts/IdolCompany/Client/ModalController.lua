local ModalController = {}
ModalController.__index = ModalController

function ModalController.New(deps)
    local self = setmetatable({}, ModalController)
    self.deps = deps
    self.modal = nil
    self.key = nil
    self.config = nil
    self.suppressDismiss = false
    return self
end

function ModalController:IsOpen()
    return self.modal ~= nil and self.key ~= nil
end

function ModalController:GetKey()
    return self.key
end

function ModalController:GetModal()
    return self.modal
end

function ModalController:Sync(onChanged)
    if not self:IsOpen() then
        if onChanged then onChanged(nil, nil, nil) end
        return
    end
    if onChanged then onChanged(self.modal, self.key, self.config) end
end

function ModalController:Close()
    if self.modal then
        self.suppressDismiss = true
        self.modal:Close()
        self.suppressDismiss = false
        self.modal = nil
    end
    self.key = nil
    self.config = nil
end

function ModalController:AddContent(config)
    if not config then return end
    if config.subtitle and config.subtitle ~= "" then
        self.modal:AddContent(self.deps.UI.Label {
            text = config.subtitle,
            fontSize = 11,
            fontColor = self.deps.COLORS.caption,
            whiteSpace = "normal",
        })
    end
    if config.body then self.modal:AddContent(config.body()) end
    if config.footer then self.modal:SetFooter(config.footer(function() self:Close() end)) end
end

-- 最小高度锚定：modalMinHeightRatio = 0.28 表示弹窗总高度至少为屏高的 28%。
-- 与 ApplyPortraitFit 完全同源的测量钩子机制（试镜选择/奖项殿堂弹窗已验证生效）：
-- 每帧渲染都经 self:CalculateContentHeight 取内容高，这里包一层下限。
-- 与 portrait fit 的区别：不改宽度、不接管 Render，内容自然高度超过锚定值时按自然高度展示。
function ModalController:ApplyMinHeight(config)
    local ratio = tonumber(config.modalMinHeightRatio)
    if not ratio or ratio <= 0 then return end
    local UI = self.deps.UI
    local screenH = (UI.GetHeight and UI.GetHeight()) or 800
    local minHeight = math.floor(screenH * ratio)
    local originalMeasure = self.modal.CalculateContentHeight
    self.modal.CalculateContentHeight = function(modal, availableWidth)
        local measured = originalMeasure(modal, availableWidth) or 0
        local headerHeight = modal.props.headerHeight or 56
        local cp = modal.props.contentPadding or 16
        local pad = type(cp) == "table" and ((cp[1] or 0) + (cp[3] or 0)) or (cp * 2)
        -- footer 框架估算 80（UI_Footer 按钮 44 + 上下 padding + Modal 页脚留底），与 ApplyPortraitFit 口径一致
        local footerPad = modal.footerWidget_ and 80 or 0
        local chrome = (modal.title_ and headerHeight or 0) + pad + footerPad
        return math.max(measured, minHeight - chrome)
    end
end

function ModalController:ApplyPortraitFit(config)
    if config.modalFit ~= "portrait" then return end
    local UI = self.deps.UI
    local screenW = (UI.GetWidth and UI.GetWidth()) or 390
    local screenH = (UI.GetHeight and UI.GetHeight()) or 800
    local heightRatio = tonumber(config.modalHeightRatio) or 0.86
    local fitSize = {
        width = math.min(420, math.max(300, math.floor(screenW * 0.92))),
        minHeight = math.floor(screenH * heightRatio),
        maxHeight = math.floor(screenH * heightRatio),
    }
    if config.modalFillHeight == true then fitSize.height = fitSize.maxHeight end

    local originalRenderModalContent = self.modal.RenderModalContent
    local originalMeasure = self.modal.CalculateContentHeight
    local function measureWithMinHeight(modal, availableWidth)
        local measured = originalMeasure(modal, availableWidth)
        local headerHeight = modal.props.headerHeight or 56
        local cp = modal.props.contentPadding or 16
        local pad = type(cp) == "table" and ((cp[1] or 0) + (cp[3] or 0)) or (cp * 2)
        local footerPad = modal.footerWidget_ and 80 or 0
        local chrome = (modal.title_ and headerHeight or 0) + pad + footerPad
        return math.max(measured or 0, fitSize.minHeight - chrome)
    end
    local function renderFittedContent(modal, nvg)
        rawset(modal, "size_", fitSize)
        originalRenderModalContent(modal, nvg)
    end
    self.modal.CalculateContentHeight = measureWithMinHeight
    self.modal.RenderModalContent = renderFittedContent
    self.modal.Render = function(modal)
        if (modal.animProgress_ or 0) <= 0 then return end
        UI.QueueOverlay(function(overlayNvg) renderFittedContent(modal, overlayNvg) end)
    end
end

function ModalController:Open(config)
    if not config then return end
    self:Close()
    self.config = config
    self.key = config.key or "prototype"
    local deps = self.deps
    self.modal = deps.UI.Modal {
        size = config.modalSize or "md",
        title = config.title or "",
        contentPadding = config.contentPadding or 14,
        contentGap = config.contentGap or 8,
        footerPadding = config.footerPadding,
        headerHeight = config.headerHeight,
        borderRadius = 22,
        borderWidth = 0,
        borderColor = deps.COLORS.line,
        backgroundColor = deps.COLORS.surface,
        headerBgColor = config.headerBgColor,
        titleTextColor = config.titleTextColor,
        closeIconColor = config.closeIconColor,
        headerBorderWidth = config.headerBorderWidth,
        headerStripeColor = config.headerStripeColor,
        headerStripeHeight = config.headerStripeHeight,
        contentBgColor = config.contentBgColor,
        footerBorderWidth = config.footerBorderWidth,
        titleFontSize = config.titleFontSize,
        contentFontSize = config.contentFontSize,
        boxShadow = deps.MODAL_SHADOW,
        -- 统一支持点击空白处（遮罩）关闭弹窗；个别弹窗需禁用可传 closeOnOverlay=false
        closeOnOverlay = config.closeOnOverlay ~= false,
        closeOnEscape = true,
        showCloseButton = config.showCloseButton ~= false,
        maxHeight = config.modalMaxHeight,
        onClose = function()
            local dismiss = self.config and self.config.onDismiss
            self.modal = nil
            self.key = nil
            self.config = nil
            if dismiss and not self.suppressDismiss then dismiss() end
        end,
    }
    self:AddContent(config)
    self:ApplyMinHeight(config)
    self:ApplyPortraitFit(config)
    self.modal:Open()
    self.modal.animProgress_ = 1
    self.modal.targetAnimProgress_ = 1
end

function ModalController:Refresh()
    if not self.modal or not self.config then return end
    self.modal:ClearContent()
    self:AddContent(self.config)
end

function ModalController:SuppressDismiss()
    if self.config then self.config.onDismiss = nil end
end

return ModalController
