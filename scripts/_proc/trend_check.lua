-- _proc/trend_check.lua — 验证趋势热搜扩展：
--   1. 性格 effects 数据与 PersonalitySum
--   2. 活动热搜（teaser/magazine/social）触发与冷却节流
--   3. 杂志活动补发公司微博（原 PublishMagazinePost 悬空调用已修复）
--   4. 环境热搜：回归期随机个人趋势 + 低状态坏趋势
--   5. 社交热搜按性格抽话题池
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/trend_check.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local WeiboService = require("IdolCompany.Domain.WeiboService")
        local Shared = require("IdolCompany.Domain.Shared")
        local Catalogs = require("IdolCompany.Data.Catalogs")

        -- 1. 性格效果数据
        assert(Shared.PersonalitySum("steady", "badTrendProb") == -0.30, "steady badTrendProb")
        assert(Shared.PersonalitySum("airhead", "trendScore") == 3, "airhead trendScore")
        assert(Shared.PersonalitySum("energetic", "snsMul") == 0.12, "energetic snsMul")
        assert(Shared.PersonalitySum("confident", "trendScore") == 4, "confident trendScore")
        assert(Catalogs.Personality("missing") == nil, "missing personality nil")
        assert(Catalogs.Personality("gentle").effects.badTrendProb == -0.20, "gentle effects")
        -- 特质效果不受影响
        assert(Shared.TraitSum({ "social_butterfly" }, "snsMul") == 0.10, "trait snsMul intact")
        print("[trend_check] 1. personality effects OK")

        -- 2. 建 sim + 团 + 筹备专辑
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local okGroup, gmsg = sim:DebugEnsureGroup({})
        assert(okGroup, "DebugEnsureGroup: " .. tostring(gmsg))
        local group = sim:GetGroups()[1]
        assert(group, "group exists")
        local idols = sim:GetIdols()
        assert(#idols >= 1, "has idols")
        idols[1].personality = "airhead"

        -- 正式开局无赠曲（CreateOfficialStartState 设计如此）：注入一首已录音空闲曲作为组盘素材
        local Schema = require("IdolCompany.Data.Schema")
        local probeSong = Schema.CreateSong({ title = "Trend Probe Song" })
        sim.state.songs[probeSong.id] = probeSong
        local idle = sim:GetIdleSongs()
        assert(#idle >= 1, "idle songs after injection")
        local okPlan, pmsg = sim:CreateReleasePlan({
            groupId = group.id, type = "single", title = "Trend Check",
            windowDays = 7, titleSongId = idle[1].id, bsideSongIds = {},
        })
        assert(okPlan, "CreateReleasePlan: " .. tostring(pmsg))
        local release = sim:GetActiveRelease(group.id)
        assert(release, "active release")
        sim:DebugAddPrep({ amount = 100 })

        -- 3. 活动热搜：teaser（首次触发应产生条目，冷却内再次应被节流）
        local def = Catalogs.Activity("teaser")
        local schedule = {
            id = "s1", kind = "activity", activityId = "teaser",
            scope = "group", groupId = group.id, idolIds = group.memberIds,
            startedAt = sim.state.now, endsAt = sim.state.now + 600,
        }
        WeiboService.OnActivitySettled(sim, schedule, def, group)
        WeiboService.OnActivitySettled(sim, schedule, def, group)  -- 冷却内，不应新增
        local hot = WeiboService.GetHotSearch(sim)
        local teaserCount = 0
        for _, item in ipairs(hot) do
            if item.source == "teaser" or item.source == "teaser_bad" then teaserCount = teaserCount + 1 end
        end
        assert(teaserCount >= 1, "teaser should produce a hot entry, got " .. teaserCount)
        assert(teaserCount <= 1, "teaser cooldown should cap at 1 entry, got " .. teaserCount)
        print("[trend_check] 3. teaser hot count=" .. teaserCount .. " OK")

        -- 4. magazine：补发公司微博 + 热搜（触发概率 55%，循环重试）
        local defM = Catalogs.Activity("magazine")
        local scheduleM = {
            id = "s2", kind = "activity", activityId = "magazine",
            scope = "group", groupId = group.id, idolIds = group.memberIds,
            startedAt = sim.state.now, endsAt = sim.state.now + 600,
        }
        local magazinePost, magazineCount = false, 0
        for _ = 1, 10 do
            sim.state.weibo._trendCd["act_magazine"] = 0
            WeiboService.OnActivitySettled(sim, scheduleM, defM, group)
            local posts = WeiboService.GetPosts(sim)
            for _, p in ipairs(posts) do
                if p.kind == "magazine" then magazinePost = true break end
            end
            magazineCount = 0
            for _, item in ipairs(WeiboService.GetHotSearch(sim)) do
                if item.source == "magazine" or item.source == "magazine_bad" then magazineCount = magazineCount + 1 end
            end
            if magazinePost and magazineCount >= 1 then break end
        end
        assert(magazinePost, "magazine should publish company post")
        assert(magazineCount >= 1, "magazine hot entry, got " .. magazineCount)
        print("[trend_check] 4. magazine post+hot OK (" .. magazineCount .. ")")

        -- 5. social：多次触发应出现性格话题池热搜（随机选成员，任一成员名话题即通过）
        local defS = Catalogs.Activity("social")
        local scheduleS = {
            id = "s3", kind = "activity", activityId = "social",
            scope = "group", groupId = group.id, idolIds = group.memberIds,
            startedAt = sim.state.now, endsAt = sim.state.now + 600,
        }
        local socialSeen = false
        for _ = 1, 12 do
            sim.state.weibo._trendCd["act_social"] = 0
            WeiboService.OnActivitySettled(sim, scheduleS, defS, group)
            for _, item in ipairs(WeiboService.GetHotSearch(sim)) do
                if (item.source == "idol_good" or item.source == "idol_bad")
                    and item.targetType == "idol" then
                    for _, idol in ipairs(idols) do
                        if idol.name ~= "" and item.text:find(idol.name, 1, true) then
                            socialSeen = true
                        end
                    end
                end
            end
        end
        assert(socialSeen, "social should produce personality-sourced trend")
        print("[trend_check] 5. social personality trend OK")

        -- 6. 环境热搜：发布回归后推进应触发个人趋势
        local okPub, pubMsg = sim:PublishRelease({ releaseId = release.id })
        assert(okPub, "PublishRelease: " .. tostring(pubMsg))
        assert(release.promo, "promo exists after publish")
        WeiboService.AdvanceAmbientTrends(sim, 8)
        WeiboService.AdvanceAmbientTrends(sim, 8)
        WeiboService.AdvanceAmbientTrends(sim, 8)
        local ambientSeen = 0
        for _, item in ipairs(WeiboService.GetHotSearch(sim)) do
            if item.source == "idol_good" or item.source == "idol_bad" then ambientSeen = ambientSeen + 1 end
        end
        assert(ambientSeen >= 1, "ambient trends should fire during promo, got " .. ambientSeen)
        print("[trend_check] 6. ambient promo trends OK (" .. ambientSeen .. ")")

        -- 7. 低状态坏趋势（体力 <25 强制坏热搜）
        -- 低状态提交同样受 trend_<id> 24h 个人冷却约束（第 6 步的趋势已消耗冷却）：
        -- 推进世界时间 24h 使冷却过期，再验证强制坏趋势
        sim.state.now = sim.state.now + 24 * 3600
        for _, idol in ipairs(idols) do
            idol.condition = idol.condition or {}
            idol.condition.stamina = 10
            idol.condition.mood = 80
        end
        WeiboService.AdvanceAmbientTrends(sim, 8)
        local badSeen = false
        for _, item in ipairs(WeiboService.GetHotSearch(sim)) do
            if item.source == "idol_bad" then badSeen = true end
        end
        assert(badSeen, "low stamina should trigger idol_bad trend")
        print("[trend_check] 7. low-state bad trend OK")

        -- 打印当前热搜榜（供人工核对）
        print("[trend_check] final hot board:")
        for _, item in ipairs(WeiboService.GetHotSearch(sim)) do
            print(string.format("  #%d [%s] %s (heat=%s, tone=%s)", item.rank, item.source, item.text, item.heat, item.tone))
        end

        print("[trend_check] ALL PASS")
    end)
    if not ok then
        print("[trend_check] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
