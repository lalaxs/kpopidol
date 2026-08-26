-- 验证回归期舞台节目表系统：
--  1) PublishRelease 生成节目日程（打歌固定排期 + 电台/综艺抽选）
--  2) BookShow 报名（最多 3 档）/ CancelBooking 退款
--  3) booked → live：开场随机事件 + live 期间事件滚动
--  4) live → done：结算（舞台轨累计 / 周舞台分 / 热搜联动）
--  5) ShowSchedule 弹窗 body 构建 + 组合详情回归期板构建
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local LumenTheme = require("IdolCompany.UI.LumenTheme")
        local themeDef = LumenTheme.Create(UI)
        local COLORS = themeDef.colors
        local PANEL_SHADOW = themeDef.panelShadow

        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local ShowService = require("IdolCompany.Domain.ShowService")
        local Time = require("IdolCompany.Core.Time")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        -- ===== 手动构造回归期 release（跳过完整制作链，直接测节目表）=====
        local release = {
            id = "rel_show_test",
            title = "测试主打",
            groupId = group.id,
            state = "published",
            windowDays = 3,
            publishedAt = sim.state.now,
            windowEndsAt = sim.state.now + 3 * Time.DAY,
            prep = { vocal = 72, dance = 66 },
            parts = {},
        }
        for i, idolId in ipairs(group.memberIds) do
            release.parts[idolId] = math.floor(100 / #group.memberIds)
        end
        sim.state.releases[release.id] = release
        release.promo = {
            sales = { units = 0, revenue = 0 },
            comments = {},
            _commentAcc = 0,
            salesMul = 1,
            stage = { sessions = 0, heat = 0, fanGain = 0, numberOnes = 0 },
        }
        ShowService.BuildShowSchedule(sim, release)
        local shows = release.promo.shows
        assert(#shows > 0, "应生成节目日程")
        print("[V] 生成节目 " .. #shows .. " 档: " .. shows[1].name .. " @ " .. Time.FormatClock(shows[1].startAt))
        local hasMusic, hasExtra = false, false
        for _, s in ipairs(shows) do
            if s.category == "music_show" then hasMusic = true end
            if s.category == "radio" or s.category == "variety" then hasExtra = true end
        end
        assert(hasMusic and hasExtra, "日程应同时包含打歌与电台/综艺")
        print("[V] 打歌 + 电台/综艺 排期齐全")

        -- ===== 报名 / 上限 / 取消 =====
        assert(#shows >= 4, "3 天窗口应生成至少 4 档节目，实际 " .. #shows)
        local ok1, msg1 = sim:BookShow({ releaseId = release.id, showId = shows[1].id })
        assert(ok1, "报名失败: " .. tostring(msg1))
        assert(shows[1].status == "booked", "报名后应为 booked")
        print("[V] 报名成功: " .. shows[1].name)
        local ok2, msg2 = sim:BookShow({ releaseId = release.id, showId = shows[2].id })
        assert(ok2, "第 2 档报名失败: " .. tostring(msg2))
        local ok3, msg3 = sim:BookShow({ releaseId = release.id, showId = shows[3].id })
        assert(ok3, "第 3 档报名失败: " .. tostring(msg3))
        local ok4, msg4 = sim:BookShow({ releaseId = release.id, showId = shows[4].id })
        assert(not ok4, "第 4 档应被上限拦截: " .. tostring(msg4))
        print("[V] 同时最多 3 档报名生效: " .. tostring(msg4))
        local cashBefore = sim.state.resources.cash
        local okc, msgc = sim:CancelBooking({ releaseId = release.id, showId = shows[2].id })
        assert(okc, "取消失败: " .. tostring(msgc))
        assert(shows[2].status == "open", "取消后应回到 open")
        assert(sim.state.resources.cash > cashBefore, "取消应退款 50%")
        print("[V] 取消报名退款生效: +" .. tostring(sim.state.resources.cash - cashBefore))

        -- ===== booked → live：开场随机事件 =====
        sim.state.now = shows[1].startAt + 1
        ShowService.AdvanceShows(sim, 1)
        assert(shows[1].status == "live", "到点应切 live，实际 " .. tostring(shows[1].status))
        assert(#(shows[1].events or {}) >= 1, "live 开场应有随机事件")
        print("[V] booked → live：开场事件「" .. shows[1].events[1].text .. "」(" .. shows[1].events[1].tone .. ")")

        -- ===== live 期间事件滚动（间隔 = live 时长一半）=====
        sim.state.now = shows[1].startAt + 16 * 60
        ShowService.AdvanceShows(sim, 16 * 60)
        assert(#(shows[1].events or {}) >= 2, "live 期间应滚动第 2 个事件")
        print("[V] live 事件滚动生效：共 " .. #shows[1].events .. " 个事件")

        -- ===== live → done：结算 =====
        local liveEndsAt = shows[1].liveEndsAt
        sim.state.now = liveEndsAt + 1
        ShowService.AdvanceShows(sim, 1)
        assert(shows[1].status == "done", "到期应结算完成")
        assert((release.promo.stage.sessions or 0) >= 1, "应累计舞台场次")
        assert((release.promo.stage.heat or 0) > 0, "应累计热度")
        local r = shows[1].result
        assert(r and r.score and r.score >= 0 and r.score <= 100, "结算分数应在 0~100")
        print(string.format("[V] live → done 结算：完成度 %.0f · 一位=%s · 涨粉 %s · 热度 %s",
            r.score, tostring(r.one), tostring(r.fanGain or 0), tostring(r.heat or 0)))
        -- 打歌场次周舞台分累计
        if shows[1].category == "music_show" then
            assert((sim.state.rankings.weeklyStage or 0) > 0, "打歌应累计周舞台分")
            print("[V] 周舞台分累计: " .. tostring(sim.state.rankings.weeklyStage))
        end
        -- 通知中应有结算文案
        local noticeFound = false
        for _, n in ipairs(sim.state.notices or {}) do
            if type(n) == "table" and type(n.text) == "string"
                and n.text:find(shows[1].name, 1, true) and n.text:find("完成度", 1, true) then
                noticeFound = true break
            end
        end
        assert(noticeFound, "结算应有通知文案")
        print("[V] 结算通知已推送")

        -- ===== 读档兜底：NormalizeState 补齐 =====
        local release2 = {
            id = "rel_norm_test", title = "旧档回归", groupId = group.id,
            state = "published", windowDays = 5,
            windowEndsAt = sim.state.now + 5 * Time.DAY,
            promo = { sales = { units = 0, revenue = 0 }, comments = {}, _commentAcc = 0, salesMul = 1 },
        }
        sim.state.releases[release2.id] = release2
        ShowService.NormalizeState(sim)
        assert(release2.promo.stage, "读档应补齐 promo.stage")
        assert(release2.promo.shows and #release2.promo.shows > 0, "读档应补生成节目日程")
        print("[V] NormalizeState 读档兜底生效: " .. #release2.promo.shows .. " 档")

        -- ===== UI 构建：节目日程弹窗 body + 组合详情回归期板 =====
        local Shared = require("IdolCompany.UI.Shared")
        local M2Pages = require("IdolCompany.UI.M2Pages")
        local ctx = {
            UI = UI,
            COLORS = COLORS,
            PANEL_SHADOW = PANEL_SHADOW,
            simulation = sim,
            RunCommand = function() return true end,
            Rebuild = function() end,
            OpenModal = function() end,
            CloseModal = function() end,
            RefreshModal = function() end,
            SetNotice = function() end,
            SelectPage = function() end,
        }
        local captured
        ctx.OpenModal = function(config) captured = config end
        M2Pages.OpenShowSchedule(ctx, release.id)
        assert(captured and captured.key == "show_schedule", "应打开节目日程弹窗")
        local body = captured.body()
        assert(type(body) == "table", "节目日程弹窗 body 应可构建")
        print("[V] 节目日程弹窗构建成功")

        -- 组合详情回归期状态板（含舞台轨 + 接节目按钮 + live 横幅）
        local GroupsPageRelease = M2Pages.GroupsPageRelease
        local kids = GroupsPageRelease.BuildStatusBoard(ctx, group)
        assert(type(kids) == "table", "BuildStatusBoard 应可构建")
        print("[V] 组合详情回归期板构建成功（舞台轨 + 接节目入口）")

        print("[V] ALL PASSED")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
