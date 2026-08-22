-- 发售专辑（尚未出道）UI smoke：
-- 组合页状态「尚未出道」→ 点击「发售专辑」→ 弹窗点选要发售的库存专辑
-- → 不在此处手动选择回归时长（窗口天数保持默认 3 天）→ 确认发售筹备 → 进入发行筹备。
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local M2Pages = require("IdolCompany.UI.M2Pages")
        local Shared = require("IdolCompany.UI.Shared")
        local gatewayMod = require("IdolCompany.Net.CompanyCommandGateway")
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

        -- 迷你配色（与 main.lua 一致，仅用于构建组件树）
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

        -- ===== 准备数据：组合（尚未出道）+ 库存专辑 =====
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")
        assert(not group.debuted, "组合应为尚未出道状态，实际 debut=" .. tostring(group.debuted))

        -- 用一首空闲已录曲组一张单曲专辑并完成制作入库
        local song
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" then song = s break end
        end
        assert(song, "空闲已录曲")
        local albumOk, albumMsg, album = sim:CreateAlbum({
            groupId = group.id, type = "single",
            titleSongId = song.id, bsideSongIds = {},
        })
        assert(albumOk, "create album: " .. tostring(albumMsg))
        local finOk, finMsg = sim:DebugFinishAlbum({})
        assert(finOk, "finish album: " .. tostring(finMsg))
        assert(album.state == "library", "专辑应已入库，实际 " .. tostring(album.state))
        local libraryAlbums = sim:GetGroupAlbums(group.id, "library")
        assert(#libraryAlbums == 1, "库存应有 1 张专辑，实际 " .. tostring(#libraryAlbums))

        -- ===== 上下文：真实命令网关，跑真链路 =====
        local gw = gatewayMod.New(sim)
        local modalConfig
        local ctx = {
            UI = UI,
            COLORS = COLORS,
            PANEL_SHADOW = PANEL_SHADOW,
            simulation = sim,
            RunCommand = function(cmd, payload)
                local cmdOk, msg, result = gw:Execute(cmd, payload or {})
                if not cmdOk then print("[RELEASE_WIZARD] 命令失败 " .. tostring(cmd) .. ": " .. tostring(msg)) end
                return cmdOk, msg, result
            end,
            SetNotice = function() end,
            OpenModal = function(config) modalConfig = config end,
            CloseModal = function() end,
            RefreshModal = function() end,
            Rebuild = function() end,
            SelectPage = function() end,
        }

        -- ===== 组件树工具 =====
        local function Walk(node, fn)
            if not node then return end
            fn(node)
            local children = node.children
            if children then
                for i = 1, #children do Walk(children[i], fn) end
            end
        end

        local function CollectTexts(node)
            local out = {}
            Walk(node, function(w)
                local t = w.props and w.props.text
                if type(t) == "string" and t ~= "" then table.insert(out, t) end
            end)
            return out
        end

        local function ContainsText(node, keyword)
            for _, t in ipairs(CollectTexts(node)) do
                if string.find(t, keyword, 1, true) then return true end
            end
            return false
        end

        local function FindButton(node, text)
            local found
            Walk(node, function(w)
                if found then return end
                if w._className == "Button" and w.props and w.props.text == text
                        and type(w.props.onClick) == "function" then
                    found = w
                end
            end)
            return found
        end

        -- ===== 1. 组合页详情：当前状态「尚未出道」+ 「发售专辑」按钮 =====
        ui.groupsView = "detail"
        ui.selectedGroupId = group.id
        local detailKids = M2Pages.BuildGroups(ctx)
        assert(type(detailKids) == "table" and #detailKids > 0, "组合详情应可构建")
        local detailRoot = UI.Panel { children = detailKids }
        assert(ContainsText(detailRoot, "尚未出道"), "组合详情应显示「尚未出道」状态")
        local releaseBtn = FindButton(detailRoot, "发售专辑")
        assert(releaseBtn, "尚未出道时应有「发售专辑」按钮")
        print("[RELEASE_WIZARD] 组合页状态「尚未出道」，已找到「发售专辑」按钮")

        -- ===== 2. 点击「发售专辑」→ 打开发售弹窗 =====
        releaseBtn.props.onClick(releaseBtn)
        assert(modalConfig, "点击发售专辑应打开弹窗")
        assert(modalConfig.title == "发售专辑", "弹窗标题应为「发售专辑」，实际 " .. tostring(modalConfig.title))
        assert(ui.releaseGroupId == group.id, "弹窗应绑定当前组合")
        assert(ui.releaseStep == 1, "发售弹窗应从选择专辑开始")
        print("[RELEASE_WIZARD] 已打开「发售专辑」弹窗")

        -- ===== 3. 弹窗第一步：列出库存专辑 =====
        local body1 = modalConfig.body()
        assert(type(body1) == "table", "弹窗第一步应可构建")
        local bodyRoot1 = UI.Panel { children = { body1 } }
        assert(ContainsText(bodyRoot1, "选择要发售的专辑"), "第一步应提示选择专辑")
        assert(ContainsText(bodyRoot1, album.title), "应列出库存专辑《" .. album.title .. "》")
        print("[RELEASE_WIZARD] 第一步列出库存专辑《" .. album.title .. "》")

        -- ===== 4. 点击需要发售的专辑 =====
        local albumCard
        Walk(bodyRoot1, function(w)
            if albumCard then return end
            if w._className ~= "ScrollView" and w.props and type(w.props.onClick) == "function"
                    and ContainsText(w, album.title) then
                albumCard = w
            end
        end)
        assert(albumCard, "应找到可点击的专辑卡片")
        albumCard.props.onClick(albumCard)
        assert(ui.releaseAlbumId == album.id, "已选中要发售的专辑")
        assert(ui.releaseStep == 2, "点击专辑后进入第二步，实际 step=" .. tostring(ui.releaseStep))
        print("[RELEASE_WIZARD] 已点击专辑《" .. album.title .. "》")

        -- ===== 5. 不在此处选择回归时长：窗口天数保持默认 3 天 =====
        assert(ui.releaseWindowDays == 3, "未手动选回归时长应保持默认 3 天，实际 " .. tostring(ui.releaseWindowDays))
        local body2 = modalConfig.body()
        local bodyRoot2 = UI.Panel { children = { body2 } }
        assert(ContainsText(bodyRoot2, "周期"), "第二步应展示出道/回归周期选择")
        -- 周期按钮存在但不改动：确认默认 3 天未被手动覆盖
        assert(FindButton(bodyRoot2, "3 天"), "应提供 3 天周期选项")
        assert(ui.releaseWindowDays == 3, "确认仍未手动选择回归时长（默认 3 天）")
        print("[RELEASE_WIZARD] 未手动选择回归时长，窗口保持默认 3 天")

        -- ===== 6. 确认发售筹备 → 真实命令链路创建发行计划 =====
        local footer = modalConfig.footer(function() end)
        local confirmBtn = FindButton(footer, "确认发售筹备")
        assert(confirmBtn, "应有「确认发售筹备」按钮")
        confirmBtn.props.onClick(confirmBtn)

        local release
        for _, r in pairs(sim.state.releases or {}) do
            if r.groupId == group.id and r.state == "preparing" then release = r break end
        end
        assert(release, "应创建发行计划并进入筹备")
        assert(release.albumId == album.id, "发行计划应绑定所选专辑")
        assert(release.windowDays == 3, "发行计划回归时长应使用默认 3 天，实际 " .. tostring(release.windowDays))
        assert(group.currentReleaseId == release.id, "组合应进入发行筹备（currentReleaseId 绑定）")
        assert(album.state == "releasing", "专辑应进入发行中，实际 " .. tostring(album.state))
        assert(release.prep and release.prep.vocal == 0 and release.prep.dance == 0, "筹备进度从 0 开始")
        print("[RELEASE_WIZARD] 确认发售筹备成功：发行计划《" .. release.title .. "》进入筹备，回归时长 " .. release.windowDays .. " 天")

        -- ===== 7. 回归后组合页状态切为「筹备中」 =====
        local detailKids2 = M2Pages.BuildGroups(ctx)
        local detailRoot2 = UI.Panel { children = detailKids2 }
        assert(ContainsText(detailRoot2, "筹备中"), "发售完成后组合页状态应变为「筹备中」")
        print("[RELEASE_WIZARD] 组合页状态已切为「筹备中」")

        print("[RELEASE_WIZARD SMOKE] ALL PASSED：尚未出道 → 发售专辑 → 点选专辑（不选回归时长，默认3天）→ 确认发售筹备")
    end)
    if not ok then
        print("[RELEASE_WIZARD SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
