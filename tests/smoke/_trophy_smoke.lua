-- 奖项殿堂 smoke：
-- 1) TrophyService 聚合：一位按"榜单第一(rank==1)"、综艺/电台按累计收视/收听里程碑
-- 2) SettleShow 端到端：打歌 numberOne == (rank==1)；综艺/电台产出 viewers/listeners 并累计
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local TrophyService = require("IdolCompany.Domain.TrophyService")
        local PromotionService = require("IdolCompany.Domain.PromotionService")
        local Catalogs = require("IdolCompany.Data.Catalogs")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        -- ===== 部分 1：聚合判定 =====
        -- 回归 A：已归档（summary 存在），含旧档"更秀 numberOne=true 但 rank=5"不应算金杯；
        -- 综艺/电台带 viewers/listeners 累计曝光
        sim.state.releases["rel_a"] = {
            id = "rel_a",
            groupId = group.id,
            title = "回归A",
            state = "ended",
            summary = {
                sales = 3000,
                shows = {
                    { name = "音乐银行", category = "music_show", startAt = 1000, score = 82, rank = 1, total = 8, numberOne = true },
                    { name = "音乐银行", category = "music_show", startAt = 1500, score = 70, rank = 2, total = 8, numberOne = false }, -- 银杯
                    { name = "音乐银行", category = "music_show", startAt = 2000, score = 78, rank = 1, total = 8, numberOne = true },
                    { name = "人气歌谣", category = "music_show", startAt = 3000, score = 80, rank = 1, total = 8, numberOne = true },
                    { name = "名曲挑战", category = "variety", startAt = 4000, score = 66, rank = 2, total = 8, viewers = 120000 },  -- 金里程碑
                    { name = "偶像电台", category = "radio", startAt = 5000, score = 60, rank = 5, total = 8, listeners = 60000 },  -- 未达标
                    { name = "更秀", category = "music_show", startAt = 6000, score = 76, rank = 5, total = 8, numberOne = true }, -- 旧档误标：rank≠1 不应算金杯
                },
            },
            promo = {
                -- 已归档后 promo 仍在：不应重复计数
                shows = {
                    { name = "音乐银行", category = "music_show", status = "done", result = { rank = 1, numberOne = true } },
                },
            },
        }

        -- 回归 B：进行中（无 summary，走 promo.shows）
        sim.state.releases["rel_b"] = {
            id = "rel_b",
            groupId = group.id,
            title = "回归B",
            state = "published",
            promo = {
                sales = { units = 2500 },
                shows = {
                    { name = "更秀", category = "music_show", status = "done", result = { rank = 1, numberOne = true } },
                    { name = "一周偶像秀", category = "variety", status = "done", result = { rank = 3, numberOne = false, viewers = 150000 } }, -- 金里程碑
                    { name = "更秀", category = "music_show", status = "open" }, -- 未结算不计
                },
            },
        }

        -- 杂志荣誉：销量里程碑（人气越旺越好卖）
        group.trophyCounts = group.trophyCounts or {}
        group.trophyCounts.magazine = 2
        group.trophyCounts.magazineSales = 30000

        local t = TrophyService.CollectGroupTrophies(sim, group)
        assert(t.totalOnes == 4, "totalOnes should be 4, got " .. t.totalOnes)
        assert(t.totalPodiums == 1, "totalPodiums should be 1, got " .. t.totalPodiums)
        assert(t.totalShows == 9, "totalShows should be 9, got " .. t.totalShows)
        assert(t.totalSales == 5500, "totalSales should be 5500, got " .. t.totalSales)
        assert(t.magazine == 2, "magazine should be 2, got " .. t.magazine)
        assert(t.magazineSales == 30000, "magazineSales should be 30000, got " .. t.magazineSales)
        assert(TrophyService.ExposureTier(30000) == nil, "30k magazine sales should be below gold")
        assert(t.counts.music_bank.ones == 2, "music_bank ones should be 2")
        assert(t.counts.music_bank.podiums == 1, "music_bank podiums should be 1")
        assert(t.counts.pop_chart.ones == 1, "pop_chart ones should be 1")
        assert(t.counts.more_show.ones == 1, "more_show ones should be 1 (rank=5 误标不计)")
        assert(t.counts.classic_challenge.exposure == 120000, "classic_challenge exposure should be 120000")
        assert(t.counts.idol_radio.exposure == 60000, "idol_radio exposure should be 60000")
        assert(t.counts.idol_week.exposure == 150000, "idol_week exposure should be 150000")
        -- 里程碑档位
        assert(TrophyService.ExposureTier(120000) and TrophyService.ExposureTier(120000).id == "gold", "120k should be gold")
        assert(TrophyService.ExposureTier(60000) == nil, "60k should be below gold")
        assert(TrophyService.ExposureTier(500000).id == "platinum", "500k should be platinum")
        assert(TrophyService.ExposureTier(1000000).id == "diamond", "1M should be diamond")
        print("[TROPHY-SMOKE] aggregate OK: ones=" .. t.totalOnes .. " podiums=" .. t.totalPodiums
            .. " shows=" .. t.totalShows .. " sales=" .. t.totalSales .. " magazine=" .. t.magazine)

        -- ===== 部分 2：SettleShow 端到端 =====
        local song
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" then song = s break end
        end
        assert(song, "idle song")
        local memberIds = group.memberIds
        assert(#memberIds >= 2, "members >= 2")

        local release2 = {
            id = "rel_c",
            groupId = group.id,
            type = "single",
            title = "回归C",
            windowDays = 3,
            prepFee = 500,
            titleSongId = song.id,
            bsideSongIds = {},
            parts = { [memberIds[1]] = 60, [memberIds[2]] = 40 },
            prep = { vocal = 100, dance = 90 },
            state = "published",
            kind = "comeback",
            publishedAt = 1000000,
            windowEndsAt = 1000000 + 3 * 3600,
            promo = {
                sales = { units = 0, revenue = 0 },
                stage = { sessions = 0, fanGain = 0, heat = 0, numberOnes = 0 },
                memberReports = {},
                comments = {},
                shows = {},
            },
        }
        sim.state.releases["rel_c"] = release2
        local varietyCount, radioCount = 0, 0
        for _, program in ipairs(Catalogs.AllPrograms()) do
            local show = {
                id = "show_c_" .. program.id,
                releaseId = release2.id,
                category = program.category,
                programId = program.id,
                name = program.name,
                startAt = 1000000,
                weekday = 0,
                difficulty = program.difficulty,
                fee = program.fee,
                fans = program.fans,
                reputation = program.reputation,
                status = "booked",
                bookedSongId = song.id,
            }
            table.insert(release2.promo.shows, show)
            PromotionService.SettleShow(sim, release2, show)
            local r = show.result
            if program.category == "music_show" then
                assert(r.numberOne == (r.rank == 1),
                    program.name .. " numberOne(" .. tostring(r.numberOne)
                    .. ") != rank==1(" .. tostring(r.rank == 1) .. ") rank=" .. r.rank .. " score=" .. r.score)
            elseif program.category == "variety" then
                assert(r.viewers and r.viewers > 0, program.name .. " viewers missing")
                varietyCount = varietyCount + 1
            elseif program.category == "radio" then
                assert(r.listeners and r.listeners > 0, program.name .. " listeners missing")
                radioCount = radioCount + 1
            end
        end
        -- 端到端结算后重新聚合：综艺/电台 exposure 必须增长
        local t2 = TrophyService.CollectGroupTrophies(sim, group)
        assert(t2.counts.classic_challenge.exposure > 120000, "classic_challenge exposure should grow after settle")
        assert(t2.counts.idol_radio.exposure > 60000, "idol_radio exposure should grow after settle")
        print("[TROPHY-SMOKE] settle OK: music=" .. 4 .. " variety=" .. varietyCount
            .. " radio=" .. radioCount .. " exposure after=" .. t2.counts.classic_challenge.exposure)

        -- ===== 部分 3：杂志拍摄结算产出杂志销量（按粉丝规模）=====
        local ActivityService = require("IdolCompany.Domain.ActivityService")
        local magBefore = group.trophyCounts.magazineSales or 0
        local magSchedule = {
            id = "mag_sched_1",
            kind = "activity",
            activityId = "magazine",
            scope = "member",
            groupId = group.id,
            idolIds = { memberIds[1] },
            startedAt = 0,
            endsAt = 0,
            settled = false,
        }
        ActivityService.SettleActivity(sim, magSchedule)
        assert((group.trophyCounts.magazineSales or 0) > magBefore, "magazine sales should grow after settle")
        assert((group.trophyCounts.magazine or 0) == 3, "magazine count should be 3")
        print("[TROPHY-SMOKE] magazine OK: sales " .. magBefore .. " -> " .. (group.trophyCounts.magazineSales or 0))
    end)
    if not ok then
        print("[TROPHY-SMOKE] FAILED: " .. tostring(err))
        error(err)
    end
    engine:Exit()
end
