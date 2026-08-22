-- 微博社区 UI smoke：构建社区页 + 打开微博详情弹窗 body，截图验证渲染。
-- 用途：确认新增的 WeiboPage 组件树可构建、可渲染、不报错。
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local WeiboService = require("IdolCompany.Domain.WeiboService")
        local M2Pages = require("IdolCompany.UI.M2Pages")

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

        -- 迷你配色（与 main.lua 一致，仅用于截图渲染）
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

        -- 用领域服务造一条出道微博 + 一次舞台结算 + 氛围评论
        local song = sim.state.songs[next(sim.state.songs)] or nil
        assert(song, "song")
        local parts = {}
        for i, idolId in ipairs(group.memberIds) do
            parts[idolId] = i == 1 and 40 or (100 - 40) / (#group.memberIds - 1)
        end
        local release = {
            id = "rel_ui",
            groupId = group.id,
            type = "single",
            title = "初舞台",
            titleSongId = song.id,
            bsideSongIds = {},
            parts = parts,
            state = "published",
            kind = "debut",
            createdAt = sim.state.now,
            publishedAt = sim.state.now,
            windowEndsAt = sim.state.now + 3 * 86400,
            promo = { sales = { units = 0 }, stage = {} },
        }
        sim.state.releases[release.id] = release
        WeiboService.OnReleasePublished(sim, release)
        WeiboService.OnShowSettled(sim, release, {
            name = "音乐银行",
            category = "music_show",
            result = {
                score = 88,
                numberOne = true,
                members = {
                    { idolId = group.memberIds[1], name = sim.state.idols[group.memberIds[1]].name, part = 40, completion = 91 },
                    { idolId = group.memberIds[2], name = sim.state.idols[group.memberIds[2]].name, part = 20, completion = 44 },
                },
            },
        })
        WeiboService.AdvancePromotion(sim, release, 12)
        WeiboService.DecayHot(sim, 1) -- 模拟时间推进（热搜轻度衰减）

        local modalConfig
        local ctx = {
            UI = UI,
            COLORS = COLORS,
            PANEL_SHADOW = PANEL_SHADOW,
            simulation = sim,
            RunCommand = function() return true end,
            SetNotice = function() end,
            OpenModal = function(config) modalConfig = config end,
            CloseModal = function() end,
            RefreshModal = function() end,
            Rebuild = function() end,
        }

        -- 1) 趋势页签（默认）：构建社区页主体
        local kids = M2Pages.BuildWeibo(ctx)
        assert(type(kids) == "table" and #kids > 0, "BuildWeibo(trend) should return children")

        -- 2) 热搜点击路径：事件热搜应能解析到微博并打开详情弹窗
        local hot = sim:GetWeiboHot()
        local linked = false
        for _, item in ipairs(hot) do
            if item.postId or item.releaseId then
                M2Pages.OpenWeiboPost(ctx, item.postId or (function()
                    -- 无 postId 时按 releaseId 回退：通过 OpenWeiboPostByRelease 验证
                    return sim:GetWeiboPostByRelease(item.releaseId).id
                end)(), item.text)
                assert(modalConfig and modalConfig.body, "hot click should open modal")
                local hotBody = modalConfig.body()
                assert(type(hotBody) == "table", "hot modal body should build")
                linked = true
                break
            end
        end
        assert(linked, "at least one event hot item should be linkable")

        -- 2b) 他人热搜点击（无本地微博关联）：应打开话题页展示事件信息 + 讨论
        local otherHot = {
            id = "hot_other",
            text = "路人团打歌一位",
            heat = 1500,
            source = "numberOne",
            postId = nil, -- 其他玩家的热搜，本地无法解析到微博
            detail = "「路人团」在音乐银行获得打歌一位，舞台热度爆棚。",
        }
        table.insert(sim.state.weibo.hot, otherHot)
        M2Pages.OpenHotTopic(ctx, otherHot)
        assert(modalConfig and modalConfig.body, "hot topic should open modal")
        local topicBody = modalConfig.body()
        assert(type(topicBody) == "table", "hot topic body should build")
        local thread = sim:EnsureWeiboTopicThread(otherHot)
        assert(#thread >= 10, "topic thread should fall back to general pool with >=10, got " .. #thread)

        -- 3) 公司微博页签：构建 + 微博详情 modal body
        local Shared = require("IdolCompany.UI.Shared")
        Shared.ui.weiboSeg = "posts"
        local postsKids = M2Pages.BuildWeibo(ctx)
        assert(type(postsKids) == "table" and #postsKids > 0, "BuildWeibo(posts) should return children")
        local post = sim:GetWeiboPosts()[1]
        assert(post, "post exists")
        M2Pages.OpenWeiboPost(ctx, post.id)
        assert(modalConfig and modalConfig.body, "OpenWeiboPost should configure modal")
        local body = modalConfig.body()
        assert(type(body) == "table", "modal body should build")
        -- 打开微博弹窗时评论区补足到至少 10 条
        assert(#(post.comments or {}) >= 10, "weibo comments should be topped up to 10, got " .. #(post.comments or {}))
        assert(modalConfig.modalMaxHeight ~= nil, "weibo modal should be raised (modalMaxHeight)")
        assert(modalConfig.footer == nil, "weibo modal should have no footer")

        -- 3b) 偶像档案弹窗：有在榜个人趋势时 body 可构建（心情感叹号 tips）
        local idolId = group.memberIds[1]
        local idol = sim.state.idols[idolId]
        table.insert(sim.state.weibo.hot, {
            id = "hot_idol_good", text = idol.name .. "直拍爆火", heat = 60,
            source = "idol_good", at = sim.state.now,
            tone = "good", targetType = "idol", targetId = idolId,
        })
        M2Pages.OpenIdolProfile(ctx, idolId)
        assert(modalConfig and modalConfig.body, "idol profile should open modal")
        local profileBody = modalConfig.body()
        assert(type(profileBody) == "table", "idol profile body should build")
        local trends = sim:GetIdolTrends(idolId)
        assert(#trends >= 1, "idol should have on-board trend, got " .. #trends)
        assert(trends[1].moodPerTick == 0.3, "good trend moodPerTick should be 0.3")

        -- 4) 整页渲染（趋势页签：页签栏 + 热搜榜）
        local root = UI.Panel {
            width = "100%",
            height = "100%",
            backgroundColor = COLORS.canvas,
            padding = 8,
            children = {
                UI.ScrollView {
                    flexGrow = 1,
                    scrollY = true,
                    gap = 10,
                    children = kids,
                },
            },
        }
        UI.SetRoot(root, true)
        print("[WEIBO_UI] 构建完成：热搜 " .. #hot .. " 条 · 微博 " .. #sim:GetWeiboPosts() .. " 条 · 评论 " .. #post.comments .. " 条")
    end)
    if not ok then
        print("[WEIBO_UI] smoke 失败：" .. tostring(err))
        error(err)
    end
end
