-- 制作室分区 UI smoke：
-- 录音棚/摄影棚页签下打开「安排成员」，弹窗标题与 PlaceMembersInRoom payload 按棚区分；
-- 点击「确认放入」后 studioZone 正确下发。
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local M2Pages = require("IdolCompany.UI.M2Pages")
        local Shared = require("IdolCompany.UI.Shared")
        local ui = Shared.ui

        UI.Init({
            theme = UI.Theme.ExtendTheme(UI.Theme.defaultTheme, {
                fonts = {
                    { family = "sans", weights = {
                        normal = "Fonts/AlimamaFangYuanTi-Regular.ttf",
                        bold = "Fonts/AlimamaFangYuanTi-Regular.ttf",
                    } },
                },
            }),
            scale = UI.Scale.DEFAULT,
        })

        local COLORS = {
            primary = { 255, 90, 122, 255 },
            primaryPressed = { 230, 70, 105, 255 },
            dark = { 55, 48, 58, 255 },
            canvas = { 248, 244, 248, 255 },
            surface = { 255, 255, 255, 255 },
            surfacePink = { 255, 236, 240, 255 },
            mintText = { 24, 120, 100, 255 },
            lemonText = { 117, 81, 29, 255 },
            coral = { 255, 90, 122, 255 },
            text = { 48, 42, 52, 255 },
            muted = { 120, 112, 125, 255 },
            caption = { 140, 130, 145, 255 },
            line = { 230, 220, 228, 255 },
            disabled = { 236, 230, 236, 255 },
            white = { 255, 255, 255, 255 },
            hero = { 36, 28, 48, 255 },
            heroSub = { 190, 180, 200, 255 },
            chip = { 255, 240, 244, 255 },
            topbar = { 32, 24, 42, 255 },
            tabSelected = { 36, 30, 40, 255 },
        }
        local PANEL_SHADOW = { { x = 0, y = 6, blur = 16, color = { 40, 20, 40, 35 } } }

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        local modalConfig
        local lastPayload
        -- 需要真实执行（验证领域行为）的命令注册表
        local realCommands = {}
        local ctx = {
            UI = UI,
            COLORS = COLORS,
            PANEL_SHADOW = PANEL_SHADOW,
            simulation = sim,
            RunCommand = function(cmd, payload)
                lastPayload = payload or {}
                if realCommands[cmd] then
                    return sim[cmd](sim, payload or {})
                end
                return true
            end,
            SetNotice = function() end,
            OpenModal = function(config) modalConfig = config end,
            CloseModal = function() end,
            RefreshModal = function() end,
            Rebuild = function() end,
            SelectPage = function() end,
            SelectRoom = function() end,
        }

        local function FindButton(node, text)
            local found
            local function Walk(n)
                if not n then return end
                if not found and n._className == "Button" and n.props and n.props.text == text
                        and type(n.props.onClick) == "function" then
                    found = n
                    return
                end
                local children = n.children
                if children then
                    for i = 1, #children do Walk(children[i]) end
                end
            end
            Walk(node)
            return found
        end

        local function ContainsText(node, keyword)
            local foundText = false
            local function Walk(n)
                if not n or foundText then return end
                local t = n.props and n.props.text
                if type(t) == "string" and string.find(t, keyword, 1, true) then
                    foundText = true
                    return
                end
                local children = n.children
                if children then
                    for i = 1, #children do Walk(children[i]) end
                end
            end
            Walk(node)
            return foundText
        end

        -- ===== 1. 录音棚页签：弹窗标题区分 + payload.studioZone = record =====
        ui.studioSubTab = "record"
        ui.selectedGroupId = group.id
        M2Pages.OpenRoomMemberPicker(ctx, "studio")
        assert(modalConfig, "应打开安排成员弹窗")
        assert(modalConfig.title == "安排录音棚成员", "录音棚页签标题应为「安排录音棚成员」，实际 " .. tostring(modalConfig.title))
        assert(ui.assignStudioZone == "record", "assignStudioZone 应为 record")
        local footer = modalConfig.footer(function() end)
        local confirmBtn = FindButton(footer, "确认放入")
        assert(confirmBtn, "应有「确认放入」按钮")
        confirmBtn.props.onClick(confirmBtn)
        assert(lastPayload and lastPayload.roomId == "studio", "payload roomId 应为 studio")
        assert(lastPayload and lastPayload.studioZone == "record", "payload studioZone 应为 record, got " .. tostring(lastPayload and lastPayload.studioZone))
        print("[STUDIO_UI] 录音棚：标题「安排录音棚成员」· 确认放入 studioZone=record OK")

        -- ===== 2. 摄影棚页签：标题区分 + payload.studioZone = mv =====
        ui.studioSubTab = "mv"
        lastPayload = nil
        M2Pages.OpenRoomMemberPicker(ctx, "studio")
        assert(modalConfig.title == "安排摄影棚成员", "摄影棚页签标题应为「安排摄影棚成员」，实际 " .. tostring(modalConfig.title))
        assert(ui.assignStudioZone == "mv", "assignStudioZone 应为 mv")
        footer = modalConfig.footer(function() end)
        confirmBtn = FindButton(footer, "确认放入")
        assert(confirmBtn, "应有「确认放入」按钮")
        confirmBtn.props.onClick(confirmBtn)
        assert(lastPayload and lastPayload.roomId == "studio", "payload roomId 应为 studio")
        assert(lastPayload and lastPayload.studioZone == "mv", "payload studioZone 应为 mv, got " .. tostring(lastPayload and lastPayload.studioZone))
        print("[STUDIO_UI] 摄影棚：标题「安排摄影棚成员」· 确认放入 studioZone=mv OK")

        -- ===== 3. 动作格 hint 按棚区分 =====
        ui.studioSubTab = "record"
        local actionsRec = M2Pages.GetRoomActions(ctx, "studio")
        assert(actionsRec and actionsRec[1] and actionsRec[1].hint == "放入录音棚", "录音棚动作格 hint 应为「放入录音棚」")
        ui.studioSubTab = "mv"
        local actionsMv = M2Pages.GetRoomActions(ctx, "studio")
        assert(actionsMv and actionsMv[1] and actionsMv[1].hint == "放入摄影棚", "摄影棚动作格 hint 应为「放入摄影棚」")
        print("[STUDIO_UI] 动作格 hint：录音棚「放入录音棚」/ 摄影棚「放入摄影棚」OK")

        -- ===== 4. 仅放置不算占用：团在录音棚（未安排事情）→ 摄影棚弹窗可正常安排 =====
        local placed, placeMsg = sim:PlaceMembersInRoom({ roomId = "studio", groupId = group.id, studioZone = "record" })
        assert(placed, "先把团放入录音棚: " .. tostring(placeMsg))
        ui.studioSubTab = "mv"
        ui.selectedGroupId = group.id
        M2Pages.OpenRoomMemberPicker(ctx, "studio")
        assert(modalConfig, "摄影棚弹窗应打开")
        assert(modalConfig.title == "安排摄影棚成员", "标题应为「安排摄影棚成员」")
        assert(ui.assignGroupId == group.id, "仅放置（未安排事情）时组合应可被预选")
        local idleBody = modalConfig.body()
        assert(type(idleBody) == "table", "弹窗 body 应可构建")
        local idleRoot = UI.Panel { children = { idleBody } }
        assert(not ContainsText(idleRoot, "该团正在录音"), "仅放置时摄影棚弹窗不应显示忙碌")
        -- 确认放入：把团改放到摄影棚（放置调整，允许；走真实命令验证领域行为）
        realCommands.PlaceMembersInRoom = true
        footer = modalConfig.footer(function() end)
        confirmBtn = FindButton(footer, "确认放入")
        assert(confirmBtn, "应有「确认放入」按钮")
        confirmBtn.props.onClick(confirmBtn)
        realCommands.PlaceMembersInRoom = nil
        local recIds = sim:GetRoomOccupantIds("studio", "record")
        local mvIds = sim:GetRoomOccupantIds("studio", "mv")
        assert(#recIds == 0 and #mvIds == #(group.memberIds or {}), "仅放置时确认放入应把团改放到摄影棚")
        print("[STUDIO_UI] 仅放置不算占用：摄影棚弹窗可正常安排该团 OK")

        -- ===== 5. 安排了事情（正在录音 → 忙碌占用）→ 摄影棚弹窗显示忙碌不可选 =====
        for _, idolId in ipairs(group.memberIds or {}) do
            sim.state.idols[idolId].studioBusyUntil = sim.state.now + 3600
            sim.state.idols[idolId].studioBusyLabel = "录音"
        end
        ui.assignGroupId = group.id
        M2Pages.OpenRoomMemberPicker(ctx, "studio")
        assert(ui.assignGroupId == nil, "忙碌中的组合不应被预选")
        local busyBody = modalConfig.body()
        assert(type(busyBody) == "table", "弹窗 body 应可构建")
        local busyRoot = UI.Panel { children = { busyBody } }
        assert(ContainsText(busyRoot, "该团正在录音"), "摄影棚弹窗应显示「该团正在录音」不可选")
        print("[STUDIO_UI] 忙碌占用：正在录音的团在摄影棚弹窗显示「该团正在录音」不可选 OK")
        -- 清理模拟忙碌
        for _, idolId in ipairs(group.memberIds or {}) do
            sim.state.idols[idolId].studioBusyUntil = nil
            sim.state.idols[idolId].studioBusyLabel = nil
            sim.state.idols[idolId].studioBusySongId = nil
        end

        print("[STUDIO ZONE UI SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[STUDIO ZONE UI SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
