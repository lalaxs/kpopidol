-- 7 天粉丝养成推演模拟：基于真实结算管线（AdvancePromotion 销量带粉 / SettleActivity
-- 活动涨粉 / DayRollover 日衰减 / FanScale 对数缩放），按玩家强度分三档跑时间流。
-- 简化项（均使结果偏保守，推演结论时需注明）：
--   · 不模拟节目（打歌/综艺/电台报名流程，新人阶段合计 <300 粉/周）
--   · 不模拟微博热搜（每条热搜 6~12 粉/10min，活跃玩家另计 100~500 粉/天）
--   · 不模拟解约/退圈等负向事件
function Start()
    local ok, err = pcall(function()
        local Schema = require("IdolCompany.Data.Schema")
        local CompanyService = require("IdolCompany.Domain.CompanyService")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local ActivityService = require("IdolCompany.Domain.ActivityService")
        local Shared = require("IdolCompany.Domain.Shared")
        local Time = require("IdolCompany.Core.Time")
        local MathUtil = require("IdolCompany.Core.MathUtil")

        --- 单次 7 天模拟
        --- @param opts table { label, dailyActivities, quality, hook, bsideCount, albumMul, publishDayHour }
        local function simulate(opts)
            local sim = SimulationFacade.New()
            CompanyService.BootstrapNewGame(sim, {})
            local state = sim.state
            -- D1 上午完成第 3 名练习生招募（直接注入，跳过试镜 UI 流程）
            local third = Schema.CreateIdol({ boost = 0, rareChance = 0.1, roomId = "practice_1" })
            state.idols[third.id] = third
            local memberIds = {}
            for id in pairs(state.idols) do table.insert(memberIds, id) end
            local groupId = "grp_sim"
            state.groups[groupId] = {
                id = groupId, name = "模拟团", memberIds = memberIds,
                groupFans = 0, dedicatedFans = 0, status = "idle", roomId = "practice_1",
            }
            Shared.SyncGroupFans(sim)
            Shared.SyncCompanyFans(sim)

            -- 主打歌 + bside（跳过制作耗时，直接成曲）
            local songIds = {}
            for i = 1, 1 + (opts.bsideCount or 0) do
                local sid = "song_sim" .. i
                state.songs[sid] = {
                    id = sid, title = "模拟曲" .. i,
                    quality = i == 1 and opts.quality or 55,
                    dims = { hook = i == 1 and opts.hook or 50 },
                    state = "ready", ownerGroupId = groupId,
                }
                table.insert(songIds, sid)
            end

            local release = nil
            local published = false
            local fansByDay = {}
            local bsideIds = {}
            for i = 2, #songIds do table.insert(bsideIds, songIds[i]) end

            for day = 1, 7 do
                -- 白天活动（每 10 分钟一次的真实节奏由 SettleActivity 直接结算近似）
                for i = 1, opts.dailyActivities do
                    local activityId = "teaser"
                    local idolIds = memberIds
                    local scope = "group"
                    if day >= 2 then
                        -- 回归期主流：杂志拍摄（个人粉 + 组合粉双收），轮换成员
                        activityId = "magazine"
                        idolIds = { memberIds[((i - 1) % #memberIds) + 1] }
                        scope = "member"
                    end
                    ActivityService.SettleActivity(sim, {
                        activityId = activityId, groupId = groupId,
                        idolIds = idolIds, scope = scope,
                    })
                end
                -- D1 傍晚发行（7 天回归窗），组合进入 promo 阶段
                if day == 1 and not published then
                    local rid = "rel_sim"
                    state.releases[rid] = {
                        id = rid, title = "模拟专辑", titleSongId = songIds[1],
                        groupId = groupId, state = "published",
                        publishedAt = state.now,
                        windowDays = 7,
                        windowEndsAt = state.now + 7 * Time.DAY,
                        albumId = nil,
                        makeTierMul = opts.albumMul or 1,
                        bsideSongIds = bsideIds,
                        promo = { sales = { units = 0, revenue = 0 },
                            stage = { sessions = 0, heat = 0, fanGain = 0, numberOnes = 0 } },
                    }
                    release = state.releases[rid]
                    state.groups[groupId].currentReleaseId = rid
                    published = true
                end
                -- 夜间：排休息日程恢复（模拟玩家把体力回满，避免健康流失）
                for _, idol in pairs(state.idols) do
                    idol.condition.stamina = 100
                    idol.condition.mood = 100
                end
                -- 推进到次日 0 点（300s 步长走完整 tick 管线：销量带粉/日切/衰减）
                local nextDayStart = Time.DayStart(state.now) + Time.DAY
                while state.now < nextDayStart do
                    sim:Tick(math.min(300, nextDayStart - state.now))
                end
                Shared.SyncCompanyFans(sim)
                fansByDay[day] = state.resources.fans
                -- 当日涨粉来源拆分（dailyReports 为日切归档的「昨日报告」）
                local report = nil
                for _, r in pairs(state.dailyReports or {}) do
                    if not report or (r.dayKey or "") > (report.dayKey or "") then report = r end
                end
                if report and report.fanGainBySource then
                    local src = {}
                    for k, v in pairs(report.fanGainBySource) do
                        table.insert(src, string.format("%s=%d", tostring(k), math.floor(v or 0)))
                    end
                    table.sort(src)
                    print(string.format("[fan_7day]   %s D%d sources: %s",
                        opts.label, day, table.concat(src, " ")))
                end
            end
            local parts = { opts.label .. ":" }
            for d = 1, 7 do
                table.insert(parts, string.format("D%d=%s", d, MathUtil.Round(fansByDay[d] or 0)))
            end
            print("[fan_7day] " .. table.concat(parts, " "))
            if release and release.promo then
                local sales = release.promo.sales or {}
                print(string.format("[fan_7day] %s 7天销量=%.0f张 收入=%.0f 销量带粉=%.0f",
                    opts.label, sales.units or 0, sales.revenue or 0, release.promo.fanGain or 0))
            end
        end

        -- 每档重复 3 次（微博热搜随机性大，单次样本不稳）
        for rep = 1, 3 do
            -- A 休闲：3 活动普通曲
            simulate({ label = "A休闲#" .. rep, dailyActivities = 3, quality = 55, hook = 50, bsideCount = 0, albumMul = 1 })
            -- B 中等：6 活动基础曲
            simulate({ label = "B中等#" .. rep, dailyActivities = 6, quality = 60, hook = 60, bsideCount = 0, albumMul = 1 })
            -- C 肝帝：8 活动豪华双主打精曲
            simulate({ label = "C肝帝#" .. rep, dailyActivities = 8, quality = 70, hook = 70, bsideCount = 2, albumMul = 1.2 })
        end

        print("[fan_7day] DONE")
    end)
    if not ok then
        print("[fan_7day] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
