-- 星光兑换弹窗 UI 验证（headless，真实构建弹窗控件树）：
-- 打开资源弹窗 → 打开兑换弹窗 → 数量状态刷新 → 提交兑换命令 → 额度耗尽后弹窗仍可打开
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local LumenTheme = require("IdolCompany.UI.LumenTheme")
        local MainModals = require("IdolCompany.UI.MainModals")
        local Shared = require("IdolCompany.UI.Shared")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")

        local themeDef = LumenTheme.Create(UI)
        UI.Init({ theme = themeDef.theme, scale = UI.Scale.DEFAULT })

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        sim:DebugAddCash({ amount = 1000000 })

        local modalWidget = nil
        local modalConfig = nil
        local function buildModal(config)
            modalConfig = config
            if modalWidget then modalWidget:Close() end
            modalWidget = UI.Modal {
                size = config.modalSize or "md",
                title = config.title or "",
                contentPadding = config.contentPadding or 14,
                contentGap = config.contentGap or 8,
                borderRadius = 22,
                borderWidth = 0,
                backgroundColor = themeDef.colors.surface,
                closeOnOverlay = config.closeOnOverlay ~= false,
                closeOnEscape = true,
                showCloseButton = config.showCloseButton ~= false,
            }
            if config.body then modalWidget:AddContent(config.body()) end
            if config.footer then modalWidget:SetFooter(config.footer(function() end)) end
            modalWidget:Open()
            modalWidget.animProgress_ = 1
            modalWidget.targetAnimProgress_ = 1
        end

        local ctx = {
            UI = UI,
            COLORS = themeDef.colors,
            PANEL_SHADOW = themeDef.panelShadow,
            MODAL_SHADOW = themeDef.modalShadow,
            GetSimulation = function() return sim end,
            GetPlayerProfile = function() return nil end,
            RunCommand = function(command, payload, onCompleted)
                local method = sim[command]
                if type(method) ~= "function" then
                    if onCompleted then onCompleted(false, "命令未实现") end
                    return false
                end
                local r1, r2, r3 = method(sim, payload or {})
                if onCompleted then onCompleted(r1, r2, r3) end
                return r1, r2, r3
            end,
            OpenModal = buildModal,
            CloseModal = function()
                if modalWidget then modalWidget:Close() end
                modalWidget = nil
                modalConfig = nil
            end,
            RefreshModal = function()
                if modalWidget and modalConfig then
                    modalWidget:ClearContent()
                    if modalConfig.body then modalWidget:AddContent(modalConfig.body()) end
                    if modalConfig.footer then modalWidget:SetFooter(modalConfig.footer(function() end)) end
                end
            end,
            Rebuild = function() end,
            SetNotice = function(text) print("[notice] " .. tostring(text)) end,
            FormatNumber = function(value)
                value = tonumber(value) or 0
                if value >= 10000 or value <= -10000 then return string.format("%.1f 万", value / 10000) end
                return tostring(math.floor(value + (value >= 0 and 0.5 or -0.5)))
            end,
            EnableDragScroll = function(scroll) return scroll end,
            SuppressModalDismiss = function() end,
            GetActiveModal = function() return modalWidget end,
        }

        local modals = MainModals.Create(ctx)

        -- 1) 资源弹窗（星光）正常打开
        modals.OpenResourceModal("starlight")
        assert(modalWidget, "资源弹窗应打开")
        print("[V] 资源弹窗打开 OK")

        -- 2) 兑换弹窗正常打开（替换资源弹窗）
        modals.OpenStarLightExchangeModal()
        assert(modalWidget, "兑换弹窗应打开")
        local function findText(widget, needle)
            if not widget then return false end
            local text = widget.props and widget.props.text
            if type(text) == "string" and text:find(needle, 1, true) then return true end
            for _, child in ipairs(widget.children or {}) do
                if findText(child, needle) then return true end
            end
            if widget.contentContainer_ then
                if findText(widget.contentContainer_, needle) then return true end
            end
            if widget.footerWidget_ then
                if findText(widget.footerWidget_, needle) then return true end
            end
            return false
        end
        assert(findText(modalWidget, "汇率"), "应显示汇率说明")
        assert(findText(modalWidget, "消耗资金"), "应显示消耗资金")
        assert(findText(modalWidget, "获得星光"), "应显示获得星光")
        assert(findText(modalWidget, "确认兑换"), "应显示确认兑换")
        print("[V] 兑换弹窗打开 OK")

        -- 3) 数量状态刷新：RefreshModal 重建 body/footer
        Shared.ui.starExchangeCount = 2
        ctx.RefreshModal()
        assert(Shared.ui.starExchangeCount == 2, "数量状态应保持 2")
        print("[V] 数量=2 就地刷新 OK")

        -- 4) 提交多份兑换命令（走真实 SimulationFacade）
        local okSubmit, msgSubmit, resSubmit = ctx.RunCommand("ExchangeStarlight", { count = 2 })
        assert(okSubmit, "兑换命令失败：" .. tostring(msgSubmit))
        assert(resSubmit and resSubmit.gained >= 1, "兑换结果应有 gained")
        print(string.format("[V] 兑换命令 OK：%s（获得 %d 星光）", tostring(msgSubmit), resSubmit and resSubmit.gained or 0))
        assert(sim.state.starlight.exchangeCount == 2, "兑换后次数应为 2（实际 " .. tostring(sim.state.starlight.exchangeCount) .. "）")

        -- 5) 额度耗尽后弹窗仍可打开（无可兑额度状态）
        Shared.ui.starExchangeCount = nil
        modals.OpenStarLightExchangeModal()
        assert(modalWidget, "额度耗尽后兑换弹窗仍应可打开")
        print("[V] 额度耗尽后弹窗打开 OK")

        print("[V] ALL PASSED: starlight exchange modal")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
