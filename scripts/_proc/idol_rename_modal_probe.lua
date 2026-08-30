-- _proc/idol_rename_modal_probe.lua — 验证成员改名弹窗（OpenRenameIdolModal）：
--   1. 弹窗配置（key/标题/无 × 关闭按钮）
--   2. body：输入框 placeholder、随机按钮、次数显示（0 次）、看广告按钮
--   3. footer：再想想 / 确认改名（无 × 并存，关闭手段不叠加）
--   4. 点击「随机」→ RefreshModal 触发，TextField 载入新草稿
--   5. 广告失败路径：sdk 不可用 → 弹窗重开恢复入口（onFailure → ReopenAfterAd）
--   6. 点击「确认改名」→ RunCommand 提交 RenameIdol → 成功后 close + 重开档案弹窗
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/idol_rename_modal_probe.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local LumenTheme = require("IdolCompany.UI.LumenTheme")
        local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Schema = require("IdolCompany.Data.Schema")

        local themeDef = LumenTheme.Create(UI)
        UI.Init({ theme = themeDef.theme, scale = UI.Scale.DEFAULT })

        local sim = SimulationFacade.New()
        sim:SetOwnerId(27102)
        sim:SetPlayerProfile({
            profileId = "probe-idol-rename-modal",
            manager = { name = "探针", appearance = { gender = "female" } },
            company = { name = "探针娱乐" },
        })
        sim:BootstrapNewGame({})
        for _ = 1, 2 do
            local idol = Schema.CreateIdol({ roomId = "office" })
            sim.state.idols[idol.id] = idol
        end
        local idol
        for _, v in pairs(sim.state.idols) do
            if type(v) == "table" and v.id then idol = v break end
        end
        assert(idol and idol.id, "应至少有一名练习生")

        -- 弹窗桩：捕获最近一次 OpenModal 配置；记录 close 调用
        local modalConfigs = {}
        local closeCalls = 0
        local refreshCount = 0
        local notices = {}
        local ctx = {
            UI = UI,
            COLORS = themeDef.colors,
            PANEL_SHADOW = themeDef.panelShadow,
            simulation = sim,
            OpenModal = function(config)
                table.insert(modalConfigs, config)
                return config
            end,
            CloseModal = function() end,
            RefreshModal = function() refreshCount = refreshCount + 1 end,
            SetNotice = function(text) table.insert(notices, tostring(text)) end,
            RunCommand = function(command, payload, cb)
                -- 本地模拟会话层：直接执行 facade 方法并回调结果
                local method = sim[command]
                assert(type(method) == "function", "命令应已注册: " .. tostring(command))
                local okRun, msg = method(sim, payload)
                if cb then cb(okRun == true, msg) end
                return true
            end,
        }

        local function collectWidgets(widget, out)
            out = out or {}
            if not widget then return out end
            table.insert(out, widget)
            for _, child in ipairs(widget.children or {}) do collectWidgets(child, out) end
            return out
        end

        local function findByText(widgets, text)
            for _, w in ipairs(widgets) do
                if w.props and w.props.text == text then return w end
            end
            return nil
        end

        -- 组合按钮（如 AdRewards.CtaButton）的 text 在子 Label 上、onClick 在容器上：
        -- 找「自身有 onClick 且子树含目标文本」的最近可点击 widget
        local function findClickableByText(widgets, text)
            local function subtreeHas(w, target)
                if not w then return false end
                if w.props and w.props.text == target then return true end
                for _, child in ipairs(w.children or {}) do
                    if subtreeHas(child, target) then return true end
                end
                return false
            end
            for _, w in ipairs(widgets) do
                if w.props and w.props.onClick and subtreeHas(w, text) then return w end
            end
            return nil
        end

        local function findByPlaceholder(widgets, placeholder)
            for _, w in ipairs(widgets) do
                if w.props and w.props.placeholder == placeholder then return w end
            end
            return nil
        end

        -- 1. 打开改名弹窗：配置与标题
        IdolWidgets.OpenRenameIdolModal(ctx, idol.id)
        local cfg = modalConfigs[#modalConfigs]
        assert(cfg, "OpenModal 应被调用")
        assert(cfg.key == "idol_rename", "弹窗 key 应为 idol_rename，实际 " .. tostring(cfg.key))
        assert(cfg.title == "成员改名", "弹窗标题应为 成员改名")
        assert(cfg.showCloseButton == false, "footer 有功能按钮时不应显示 ×")
        print("[probe] 1. modal config OK")

        -- 2. body：输入框 / 随机 / 温馨提示（次数与看广告按钮已移至 footer）
        local bodyWidgets = collectWidgets(cfg.body())
        assert(findByPlaceholder(bodyWidgets, "输入新名字"), "应有新名字输入框")
        assert(findByText(bodyWidgets, "随机"), "应有随机按钮")
        assert(findByText(bodyWidgets, IdolWidgets.RENAME_TIP), "应显示虚拟世界温馨提示")
        assert(not findByText(bodyWidgets, "剩余改名次数：0"), "次数应不在 body（移至 footer）")
        assert(cfg.modalMinHeightRatio and cfg.modalMinHeightRatio > 0, "应锚定弹窗最小高度")
        assert(type(cfg.contentPadding) == "table" and cfg.contentPadding[1] > 14
            and cfg.contentPadding[3] > 14, "上下内边距应加大")
        print("[probe] 2. body widgets OK")

        -- 3. footer 三段式：剩余次数（居中，在按钮上方）→ 看广告按钮 → 再想想/确认改名
        local footerWidgets = collectWidgets(cfg.footer(function() closeCalls = closeCalls + 1 end))
        local chargesLabel = findByText(footerWidgets, "剩余改名次数：0")
        assert(chargesLabel, "footer 应显示剩余次数")
        assert(chargesLabel.props.textAlign == "center", "次数应居中显示")
        local adBtnFooter = findClickableByText(footerWidgets, "看广告获取改名次数")
        assert(adBtnFooter and adBtnFooter.props.onClick, "footer 应有看广告获取次数按钮")
        local adLabel = findByText(footerWidgets, "看广告获取改名次数")
        local chargesIdx, adIdx, thinkIdx, confirmIdx
        for i, w in ipairs(footerWidgets) do
            if w == chargesLabel then chargesIdx = i end
            if w == adLabel then adIdx = i end
            if w.props and w.props.text == "再想想" then thinkIdx = i end
            if w.props and w.props.text == "确认改名" then confirmIdx = i end
        end
        assert(chargesIdx and adIdx and chargesIdx < adIdx, "次数应在看广告按钮上方")
        assert(thinkIdx and confirmIdx and thinkIdx < confirmIdx, "再想想/确认改名应在同一行")
        print("[probe] 3. footer three-section OK")

        -- 4. 点击随机：RefreshModal 触发，TextField 载入新草稿
        local randomBtn = findByText(bodyWidgets, "随机")
        assert(randomBtn and randomBtn.props.onClick, "随机按钮应有 onClick")
        randomBtn.props.onClick(randomBtn)
        assert(refreshCount == 1, "随机应触发 RefreshModal，实际 " .. refreshCount)
        local refreshed = collectWidgets(cfg.body())
        local field = findByPlaceholder(refreshed, "输入新名字")
        assert(field and type(field.props.value) == "string" and #field.props.value > 0,
            "随机后输入框应载入草稿")
        assert(field.props.value ~= idol.name, "随机名不应与当前名相同")
        print("[probe] 4. random fill OK (" .. tostring(field.props.value) .. ")")

        -- 5. 广告失败路径：sdk 不可用（headless 无 sdk 桥）→ 重开弹窗恢复入口
        --    （RefreshModal 后 footer 一并重建，从重建的 footer 中找看广告按钮）
        local before = #modalConfigs
        local refreshedFooter = collectWidgets(cfg.footer(function() end))
        local adBtn = findClickableByText(refreshedFooter, "看广告获取改名次数")
        assert(adBtn and adBtn.props.onClick, "看广告按钮（容器）应有 onClick")
        adBtn.props.onClick(adBtn)
        assert(#modalConfigs == before + 1, "广告结束后应重开改名弹窗")
        assert(modalConfigs[#modalConfigs].key == "idol_rename", "重开的应是改名弹窗")
        assert(modalConfigs[#modalConfigs].body, "重开弹窗应带 body")
        print("[probe] 5. ad failure reopen OK")

        -- 6. 确认改名：给 1 次机会 → 点击确认 → RenameIdol 执行 → close + 重开档案
        local nameBeforeConfirm = idol.name
        sim:WatchAdGainRenameCharge()
        local cfgRename = modalConfigs[#modalConfigs]
        local renameClosed = false
        local fw = collectWidgets(cfgRename.footer(function() renameClosed = true end))
        local confirmBtn = findByText(fw, "确认改名")
        assert(confirmBtn and confirmBtn.props.onClick, "确认改名应有 onClick")
        confirmBtn.props.onClick(confirmBtn)
        assert(renameClosed, "改名成功后应关闭改名弹窗")
        assert(modalConfigs[#modalConfigs].key == "idol_profile", "应重开档案弹窗展示新名字")
        assert(idol.name ~= nameBeforeConfirm, "名字应已更新")
        assert(sim:GetAdRewardInfo().renameCharges == 0, "改名应扣掉次数")
        print("[probe] 6. confirm rename OK (new name: " .. tostring(idol.name) .. ")")

        -- 7. 次数为 0 时确认：领域层拒绝，弹窗不关闭（错误由会话层提示）
        IdolWidgets.OpenRenameIdolModal(ctx, idol.id)
        local cfg2 = modalConfigs[#modalConfigs]
        local closed2 = false
        local fw2 = collectWidgets(cfg2.footer(function() closed2 = true end))
        local confirm2 = findByText(fw2, "确认改名")
        confirm2.props.onClick(confirm2)
        assert(not closed2, "改名失败时弹窗应保持打开")
        print("[probe] 7. reject without charge OK")

        print("[idol_rename_modal_probe] ALL PASS")
    end)
    if not ok then
        print("[idol_rename_modal_probe] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
