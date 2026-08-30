-- 奖项殿堂 smoke：
-- 1. 回归期节目结算（打歌/综艺/电台）当场累加组合生涯荣誉 trophyCounts.programs；
-- 2. 一位/前三与分数阈值一致，综艺/电台曝光 > 0 且写回 show.result；
-- 3. 幂等护栏：result 已存在时重复调用不重复计数；
-- 4. 活动页节目（done 隔天清理）同样当场累计；
-- 5. TrophyService 聚合总数与逐节目明细一致；
-- 6. 旧档归一化：trophyCounts 缺 programs 时补空表。
function Start()
    local ok, err = pcall(function()
        local Time = require("IdolCompany.Core.Time")
        local Catalogs = require("IdolCompany.Data.Catalogs")
        local SchemaNormalize = require("IdolCompany.Data.SchemaNormalize")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local ShowService = require("IdolCompany.Domain.ShowService")
        local TrophyService = require("IdolCompany.Domain.TrophyService")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        -- ===== 构造一个进行中回归（不走完整公开链路，聚焦结算荣誉链）=====
        local release = {
            id = "release_trophy_smoke",
            groupId = group.id,
            type = "single",
            title = "奖项殿堂测试专辑",
            windowDays = 3,
            prepFee = 0,
            titleSongId = nil,
            bsideSongIds = {},
            parts = {},
            prep = {},
            state = "published",
            kind = "debut",
            publishedAt = sim.state.now,
            windowEndsAt = sim.state.now + 3 * Time.DAY,
            promo = {
                sales = { units = 0, revenue = 0 },
                comments = {},
                _commentAcc = 0,
                salesMul = 1,
                stage = { sessions = 0, heat = 0, fanGain = 0, numberOnes = 0 },
                shows = {},
            },
        }
        sim.state.releases[release.id] = release

        -- ===== 1. 打歌结算：场次计入，一位/前三与分数阈值一致 =====
        local showMusic = {
            id = "show_smoke_music", defId = "tue_show", name = "更秀", category = "music_show",
            difficulty = 1, fee = 0, durationHours = 0.5, startAt = sim.state.now, events = {},
        }
        ShowService.SettleShow(sim, release, showMusic)
        assert(showMusic.result, "打歌应有结算结果")
        local musicEntry = group.trophyCounts.programs["tue_show"]
        assert(musicEntry and musicEntry.shows == 1, "打歌一场应计一次登台")
        assert(showMusic.trophyCounted == true, "应写入幂等标记")
        local score = tonumber(showMusic.result.score) or 0
        if score >= Catalogs.SHOW_ONE_THRESHOLD then
            assert(musicEntry.ones == 1, "达一位线应记金杯: score=" .. tostring(score))
            assert(showMusic.result.one == true)
        elseif score >= Catalogs.SHOW_TOP3_THRESHOLD then
            assert(musicEntry.podiums == 1, "达前三线应记银杯: score=" .. tostring(score))
        else
            assert((musicEntry.ones or 0) == 0 and (musicEntry.podiums or 0) == 0,
                "未进线不应记奖: score=" .. tostring(score))
        end
        print("[TROPHY] 打歌结算：score=" .. tostring(score) .. " · shows="
            .. tostring(musicEntry.shows) .. " · ones=" .. tostring(musicEntry.ones or 0)
            .. " · podiums=" .. tostring(musicEntry.podiums or 0))

        -- ===== 2. 幂等护栏：重复结算不重复计数 =====
        local showsBefore = musicEntry.shows
        local onesBefore = musicEntry.ones or 0
        local podiumsBefore = musicEntry.podiums or 0
        ShowService.SettleShow(sim, release, showMusic)
        assert(musicEntry.shows == showsBefore
            and (musicEntry.ones or 0) == onesBefore
            and (musicEntry.podiums or 0) == podiumsBefore, "重复结算不应重复计数")
        print("[TROPHY] 幂等护栏通过：重复结算荣誉不变")

        -- ===== 3. 综艺 / 电台结算：曝光累计并写回 result =====
        local showVariety = {
            id = "show_smoke_variety", defId = "variety_weekly", name = "一周偶像秀", category = "variety",
            difficulty = 1, fee = 0, durationHours = 0.5, startAt = sim.state.now, events = {},
        }
        ShowService.SettleShow(sim, release, showVariety)
        local varietyEntry = group.trophyCounts.programs["variety_weekly"]
        assert(varietyEntry and varietyEntry.shows == 1, "综艺应计一次登台")
        assert((varietyEntry.exposure or 0) > 0, "综艺应产生收视曝光")
        assert((tonumber(showVariety.result.viewers) or 0) == varietyEntry.exposure, "收视应写回 show.result.viewers")

        local showRadio = {
            id = "show_smoke_radio", defId = "radio_street", name = "街头流行电台", category = "radio",
            difficulty = 0, fee = 0, durationHours = 0.5, startAt = sim.state.now, events = {},
        }
        ShowService.SettleShow(sim, release, showRadio)
        local radioEntry = group.trophyCounts.programs["radio_street"]
        assert(radioEntry and radioEntry.shows == 1, "电台应计一次登台")
        assert((radioEntry.exposure or 0) > 0, "电台应产生收听曝光")
        assert((tonumber(showRadio.result.listeners) or 0) == radioEntry.exposure, "收听应写回 show.result.listeners")
        print("[TROPHY] 综艺收视=" .. tostring(varietyEntry.exposure) .. " · 电台收听=" .. tostring(radioEntry.exposure))

        -- ===== 4. 活动页节目结算（done 隔天清理，必须当场落盘）=====
        local activityShow = {
            id = "activity_show_smoke", programId = "variety_cover", name = "名曲挑战", category = "variety",
            difficulty = 1, fee = 0, durationHours = 0.5,
            startAt = sim.state.now - 10, slotLabel = "测试场",
            status = "booked", groupId = group.id, memberIds = group.memberIds, events = {},
        }
        sim.state.activityShows = sim.state.activityShows or {}
        table.insert(sim.state.activityShows, activityShow)
        ShowService.AdvanceActivityShows(sim, 1)
        assert(activityShow.status == "live", "已到开演时刻的活动节目应变 live")
        sim.state.now = sim.state.now + math.ceil(activityShow.liveEndsAt - sim.state.now) + 1
        ShowService.AdvanceActivityShows(sim, 1)
        assert(activityShow.status == "done" and activityShow.result, "活动节目应结算为 done")
        local coverEntry = group.trophyCounts.programs["variety_cover"]
        assert(coverEntry and coverEntry.shows == 1, "活动节目应计一次登台")
        assert((coverEntry.exposure or 0) > 0, "活动节目综艺应产生曝光")
        assert((tonumber(activityShow.result.viewers) or 0) == coverEntry.exposure, "活动节目收视应写回 result")
        print("[TROPHY] 活动页节目计入：variety_cover 曝光=" .. tostring(coverEntry.exposure))

        -- ===== 5. 聚合层：总数与明细一致 =====
        local collected = TrophyService.CollectGroupTrophies(sim, group)
        local expOnes, expPodiums, expShows = 0, 0, 0
        for _, c in pairs(group.trophyCounts.programs) do
            expOnes = expOnes + (tonumber(c.ones) or 0)
            expPodiums = expPodiums + (tonumber(c.podiums) or 0)
            expShows = expShows + (tonumber(c.shows) or 0)
        end
        assert(collected.totalOnes == expOnes
            and collected.totalPodiums == expPodiums
            and collected.totalShows == expShows, "聚合总数应等于累加器求和")
        assert(collected.totalSales >= 0 and collected.totalReleases >= 1, "销量/发行统计仍可用")
        assert((collected.magazine or 0) == 0, "本档无杂志拍摄，杂志数应为 0")
        assert(collected.counts["tue_show"].shows == musicEntry.shows, "节目卡明细应来自同一数据源")
        print("[TROPHY] 聚合校验通过：一位=" .. tostring(collected.totalOnes)
            .. " · 前三=" .. tostring(collected.totalPodiums)
            .. " · 场次=" .. tostring(collected.totalShows))

        -- ===== 6. 旧档归一化：trophyCounts 缺 programs 时补空表 =====
        group.trophyCounts = { magazine = 2, magazineSales = 30000 }
        SchemaNormalize.NormalizeGroups(sim.state)
        assert(type(group.trophyCounts.programs) == "table", "旧档归一化应补 programs 空表")
        assert((group.trophyCounts.magazine or 0) == 2, "杂志字段不应丢失")
        print("[TROPHY] 旧档归一化兜底通过")
    end)
    if not ok then
        print("[TROPHY SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
