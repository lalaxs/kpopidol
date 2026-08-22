-- 专辑详情曲目行操作 smoke：
-- 未录音/未拍MV → 默认显示「录音」「拍MV」两个按钮，点击跳转制作室对应房间（录音棚/摄影棚）+ 飘字；
-- 已录音/已拍MV → 不显示按钮，只显示「已录音」「MV 已拍」状态标签。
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
            lavender = { 168, 148, 255, 255 },
            lavenderText = { 96, 72, 200, 255 },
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

        -- ===== 准备数据：组合 + 一张单曲专辑（主打未录音、未拍 MV）=====
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        -- 复制一首已录曲为「未录音」demo 曲（未拍 MV），用于组盘
        local seedSong
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" then seedSong = s break end
        end
        assert(seedSong, "seed song")
        local demo = {}
        for k, v in pairs(seedSong) do demo[k] = v end
        demo.id = "song_album_ui_demo"
        demo.title = "未录主打曲"
        demo.state = "demo_ready"      -- 未录音
        demo.recordedAt = nil
        demo.hasMv = false              -- 未拍 MV
        demo.mvState = nil
        sim.state.songs[demo.id] = demo

        local albumOk, albumMsg, album = sim:CreateAlbum({
            groupId = group.id, type = "single",
            titleSongId = demo.id, bsideSongIds = {},
        })
        assert(albumOk, "create album: " .. tostring(albumMsg))
        local finOk, finMsg = sim:DebugFinishAlbum({})
        assert(finOk, "finish album: " .. tostring(finMsg))
        assert(album.state == "library", "专辑入库")

        -- ===== 上下文：记录跳转/飘字 =====
        local modalConfig
        local selectedRoom, lastNotice
        local ctx = {
            UI = UI,
            COLORS = COLORS,
            PANEL_SHADOW = PANEL_SHADOW,
            simulation = sim,
            RunCommand = function() return true end,
            SetNotice = function(text) lastNotice = text end,
            OpenModal = function(config) modalConfig = config end,
            CloseModal = function() end,
            RefreshModal = function() end,
            Rebuild = function() end,
            SelectPage = function() end,
            SelectRoom = function(room) selectedRoom = room end,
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

        -- ===== 1. 未录音 + 未拍 MV：默认显示「录音」「拍MV」两个按钮 =====
        M2Pages.OpenAlbumDetail(ctx, album.id)
        assert(modalConfig and modalConfig.title == "专辑详情", "应打开专辑详情弹窗")
        local body = modalConfig.body()
        assert(type(body) == "table", "专辑详情 body 应可构建")
        local bodyRoot = UI.Panel { children = { body } }
        assert(ContainsText(bodyRoot, "曲目表"), "应有曲目表")
        local recBtn = FindButton(bodyRoot, "录音")
        local mvBtn = FindButton(bodyRoot, "拍MV")
        assert(recBtn, "未录音应显示「录音」按钮")
        assert(mvBtn, "未拍MV应显示「拍MV」按钮")
        assert(not ContainsText(bodyRoot, "已录音"), "未录音时不应显示「已录音」状态")
        assert(not ContainsText(bodyRoot, "MV 已拍"), "未拍MV时不应显示「MV 已拍」状态")
        print("[ALBUM_TRACK] 未录音/未拍MV：默认显示「录音」「拍MV」两个按钮")

        -- ===== 2. 点击「录音」→ 跳转制作室录音棚 + 飘字 =====
        recBtn.props.onClick(recBtn)
        assert(selectedRoom == "studio", "点「录音」应跳转制作室，实际 " .. tostring(selectedRoom))
        assert(ui.studioSubTab == "record", "应切到录音棚子页签，实际 " .. tostring(ui.studioSubTab))
        assert(lastNotice and string.find(lastNotice, "录音棚", 1, true), "应飘字提示前往录音棚")
        print("[ALBUM_TRACK] 点「录音」→ 跳转制作室·录音棚：" .. tostring(lastNotice))

        -- ===== 3. 点击「拍MV」→ 跳转制作室摄影棚 + 飘字 =====
        M2Pages.OpenAlbumDetail(ctx, album.id)
        body = modalConfig.body()
        bodyRoot = UI.Panel { children = { body } }
        mvBtn = FindButton(bodyRoot, "拍MV")
        assert(mvBtn, "重新打开详情仍应有「拍MV」按钮")
        mvBtn.props.onClick(mvBtn)
        assert(selectedRoom == "studio", "点「拍MV」应跳转制作室，实际 " .. tostring(selectedRoom))
        assert(ui.studioSubTab == "mv", "应切到摄影棚子页签，实际 " .. tostring(ui.studioSubTab))
        assert(lastNotice and string.find(lastNotice, "摄影棚", 1, true), "应飘字提示前往摄影棚")
        print("[ALBUM_TRACK] 点「拍MV」→ 跳转制作室·摄影棚：" .. tostring(lastNotice))

        -- ===== 4. 已录音 + 已拍 MV：不显示按钮，只显示状态标签 =====
        demo.recordedAt = sim.state.now
        demo.state = "library_idle"   -- 模拟录音完成
        demo.hasMv = true             -- 模拟 MV 拍完
        demo.mvState = "ready"
        M2Pages.OpenAlbumDetail(ctx, album.id)
        body = modalConfig.body()
        bodyRoot = UI.Panel { children = { body } }
        assert(ContainsText(bodyRoot, "已录音"), "已录音应显示「已录音」状态")
        assert(ContainsText(bodyRoot, "MV 已拍"), "已拍MV应显示「MV 已拍」状态")
        assert(not FindButton(bodyRoot, "录音"), "已录音后不应再显示「录音」按钮")
        assert(not FindButton(bodyRoot, "拍MV"), "已拍MV后不应再显示「拍MV」按钮")
        print("[ALBUM_TRACK] 已录音/已拍MV：只显示「已录音」「MV 已拍」状态标签，无按钮")

        print("[ALBUM TRACK ACTIONS SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[ALBUM TRACK ACTIONS SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
