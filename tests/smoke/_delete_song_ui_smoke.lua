-- 删除歌曲 UI smoke：
-- 1. 曲库 tab 不展示已入专辑的歌曲（需求：入专辑歌曲不在曲库显示）；
-- 2. 空闲曲库歌曲卡片显示「删除」按钮，点击弹出确认；
-- 3. 确认后 DeleteSong 命令执行成功，歌曲从曲库移除并触发 Rebuild。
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
            teal = { 60, 170, 150, 255 },
        }
        local PANEL_SHADOW = { { x = 0, y = 6, blur = 16, color = { 40, 20, 40, 35 } } }

        -- ===== 准备数据：开局歌曲 + 一张专辑（主打入专辑）=====
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })

        -- 取一首空闲曲作专辑主打（入专辑后不应再出现在曲库）
        local albumSong
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" and not s.ownerAlbumId then albumSong = s break end
        end
        assert(albumSong, "seed song")

        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")
        local albumOk, albumMsg = sim:CreateAlbum({
            groupId = group.id, type = "single",
            titleSongId = albumSong.id, bsideSongIds = {},
        })
        assert(albumOk, "create album: " .. tostring(albumMsg))
        assert(albumSong.state == "locked_in_album", "组盘后主打应锁定入专辑")

        -- 再留一首空闲曲（可删除）
        local idleSong
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" and not s.ownerAlbumId then idleSong = s break end
        end
        assert(idleSong, "应至少剩一首空闲曲库歌曲")

        -- ===== 上下文：真实执行 DeleteSong，捕获弹窗与 Rebuild =====
        local modalConfig
        local rebuilt = 0
        local ctx = {
            UI = UI,
            COLORS = COLORS,
            PANEL_SHADOW = PANEL_SHADOW,
            simulation = sim,
            RunCommand = function(command, payload, cb)
                local method = sim[command]
                local okCmd, msgCmd, result = method(sim, payload)
                if cb then cb(okCmd, msgCmd, result) end
                return okCmd
            end,
            SetNotice = function() end,
            OpenModal = function(config) modalConfig = config end,
            CloseModal = function() end,
            RefreshModal = function() end,
            Rebuild = function() rebuilt = rebuilt + 1 end,
            SelectPage = function() end,
            SelectRoom = function() end,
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

        -- ===== 1. 曲库 tab：已入专辑歌曲不显示 =====
        ui.produceSeg = "library"
        local children = M2Pages.BuildProduce(ctx)
        assert(type(children) == "table", "BuildProduce 应返回组件列表")
        local root = UI.Panel { children = children }

        assert(not ContainsText(root, albumSong.title), "入专辑歌曲不应出现在曲库：" .. tostring(albumSong.title))
        assert(ContainsText(root, idleSong.title), "空闲歌曲应显示在曲库：" .. tostring(idleSong.title))
        print("[DELETE_SONG_UI] 曲库 tab 已过滤入专辑歌曲《" .. tostring(albumSong.title) .. "》")

        -- ===== 2. 曲库卡片上没有删除按钮（删除入口在详情弹窗中）=====
        assert(FindButton(root, "删除") == nil, "曲库卡片不应直接放「删除」按钮")
        print("[DELETE_SONG_UI] 曲库卡片无删除按钮（入口在详情弹窗）")

        -- ===== 3. 打开歌曲详情弹窗 → 有「删除歌曲」按钮 =====
        modalConfig = nil
        M2Pages.OpenSongDetail(ctx, idleSong.id)
        assert(modalConfig, "应打开歌曲详情弹窗")
        local bodyRoot = modalConfig.body()
        assert(type(bodyRoot) == "table", "歌曲详情 body 应可构建")
        local delBtn = FindButton(bodyRoot, "删除歌曲")
        assert(delBtn, "详情弹窗中应显示「删除歌曲」按钮")
        print("[DELETE_SONG_UI] 歌曲详情弹窗中有「删除歌曲」按钮")

        -- ===== 4. 点击删除 → 确认弹窗 =====
        modalConfig = nil
        delBtn.props.onClick(delBtn)
        assert(modalConfig, "点击删除应弹出确认弹窗")
        assert(modalConfig.title == "删除歌曲", "确认弹窗标题应为「删除歌曲」，实际 " .. tostring(modalConfig.title))
        local confirmRoot = modalConfig.footer(function() end)
        local confirmBtn = FindButton(confirmRoot, "确认删除")
        assert(confirmBtn, "确认弹窗应有「确认删除」按钮")
        print("[DELETE_SONG_UI] 点击删除弹出确认弹窗（标题：删除歌曲）")

        -- ===== 5. 确认删除 → 命令执行 + CloseModal + Rebuild =====
        local targetTitle = (modalConfig.subtitle or ""):match("《(.-)》")
        assert(targetTitle, "确认弹窗应包含歌曲名：" .. tostring(modalConfig.subtitle))
        local deletedId
        for id, s in pairs(sim.state.songs) do
            if s.title == targetTitle and not s.ownerAlbumId then deletedId = id break end
        end
        assert(deletedId, "应在曲库中找到要删除的歌曲：" .. tostring(targetTitle))
        local closed = false
        ctx.CloseModal = function() closed = true end
        confirmBtn.props.onClick(confirmBtn)
        assert(sim.state.songs[deletedId] == nil, "确认删除后歌曲应从曲库移除：" .. tostring(targetTitle))
        assert(closed, "删除成功后应关闭详情弹窗")
        assert(rebuilt > 0, "删除成功后应触发 Rebuild 刷新列表")
        print("[DELETE_SONG_UI] 确认删除《" .. tostring(targetTitle) .. "》成功，关闭弹窗 + Rebuild")

        -- ===== 6. 已入专辑歌曲：保留在 state，详情弹窗中也没有删除按钮 =====
        assert(sim.state.songs[albumSong.id] ~= nil, "入专辑歌曲应保留在 state 中")
        modalConfig = nil
        M2Pages.OpenSongDetail(ctx, albumSong.id)
        assert(modalConfig, "入专辑歌曲应可打开详情")
        local albumBodyRoot = modalConfig.body()
        assert(FindButton(albumBodyRoot, "删除歌曲") == nil, "已入专辑歌曲详情不应显示「删除歌曲」按钮")
        print("[DELETE_SONG_UI] 入专辑歌曲保留在 state，详情弹窗中无删除按钮")

        print("[DELETE SONG UI SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[DELETE SONG UI SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
