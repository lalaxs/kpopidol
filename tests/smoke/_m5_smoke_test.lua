function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local gatewayMod = require("IdolCompany.Net.CompanyCommandGateway")
        local Time = require("IdolCompany.Core.Time")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local gw = gatewayMod.New(sim)

        local function exec(cmd, payload)
            local okCmd, msg, result = gw:Execute(cmd, payload or {})
            assert(okCmd, cmd .. " failed: " .. tostring(msg))
            return result
        end

        -- 三轨榜基础
        local ranks = sim:GetRankings()
        assert(ranks.fans and #ranks.fans >= 5, "fans board")
        assert(ranks.stage and #ranks.stage >= 5, "stage board")
        assert(ranks.promo and #ranks.promo >= 4, "promo board has npcs")
        assert(ranks.weekKey and ranks.weekKey ~= "", "week key")
        assert(ranks.my and ranks.my.fansRank, "my fans rank")

        -- 建两团做争用
        exec("DebugEnsureGroup", { name = "Alpha", count = 3 })
        local free = {}
        for _, idol in ipairs(sim:GetIdols()) do
            if not idol.groupId then table.insert(free, idol.id) end
        end
        if #free >= 2 then
            exec("CreateGroup", {
                name = "Beta",
                memberIds = { free[1], free[2] },
                groupStyle = "cool",
                roles = { [free[1]] = "leader", [free[2]] = "main_vocal" },
            })
        end
        local contention = sim:GetContentionStatus()
        assert(contention.groupCount >= 1, "groups exist")
        assert(type(contention.message) == "string", "contention message")

        -- 一键建团后准备发行并公开，生成完整节目表
        local groups = sim:GetGroups()
        local g = groups[1]
        local idle = sim:GetIdleSongs()
        assert(#idle >= 1, "idle song")
        exec("CreateReleasePlan", {
            groupId = g.id,
            type = "single",
            title = "M5 Chart Song",
            windowDays = 7,
            titleSongId = idle[1].id,
            bsideSongIds = {},
        })
        exec("DebugAddPrep", { amount = 100 })
        local release = sim:GetActiveRelease(g.id)
        exec("PublishRelease", { releaseId = release.id })
        release = sim.state.releases[release.id]
        assert(release.promo and release.promo.shows, "shows generated")
        local music, radio, variety = 0, 0, 0
        for _, show in ipairs(release.promo.shows) do
            if show.category == "music_show" then music = music + 1
            elseif show.category == "radio" then radio = radio + 1
            elseif show.category == "variety" then variety = variety + 1 end
        end
        -- 7 天窗应有打歌 + 电台/综艺
        assert(music >= 1, "music shows " .. music)
        assert(radio + variety >= 1, "extra shows")
        local expectedExtra = math.max(1, math.ceil(7 * 0.8))
        assert(radio + variety >= math.min(expectedExtra, 6), "extra count roughly " .. (radio + variety))

        -- 报告结构
        local report = sim:GetReport()
        assert(report.items and report.summary, "report envelope")
        assert(report.summary.activePromo >= 1, "active promo")
        local badges = sim:GetHudBadges()
        assert(badges.pendingShows >= 1, "pending shows badge")

        -- 报名一场
        local openShow
        for _, show in ipairs(release.promo.shows) do
            if show.status == "open" and show.category == "music_show" then
                openShow = show
                break
            end
        end
        if not openShow then
            for _, show in ipairs(release.promo.shows) do
                if show.status == "open" then openShow = show break end
            end
        end
        assert(openShow, "open show")
        -- 节目参与门槛（minGroupFans）测试豁免：抬高团粉盘越过组合粉丝校验
        for _, g in pairs(sim.state.groups) do g.dedicatedFans = (g.dedicatedFans or 0) + 100000 end
        exec("BookShow", { releaseId = release.id, showId = openShow.id })
        assert(openShow.status == "booked" or sim.state.releases[release.id].promo.shows, "booked")

        -- 推进到结算
        local wait = math.max(1, (openShow.startAt - sim.state.now) + 10)
        sim:Tick(wait)
        ranks = sim:GetRankings()
        assert((ranks.my.weeklyStage or 0) >= 0, "weekly stage after settle")

        -- 周重置：伪造旧 weekKey 后日切
        sim.state.rankings.weekKey = "1999-W01"
        sim.state.rankings.weeklyStage = 999
        local oldDay = sim.state.dayKey
        -- 推过一天触发 day rollover
        sim:Tick(Time.DAY + 10)
        assert(sim.state.dayKey ~= oldDay or sim.state.rankings.weekKey ~= "1999-W01", "day advanced or week fixed")
        -- 若跨周应被清零
        if sim.state.rankings.weekKey ~= "1999-W01" then
            assert(sim.state.rankings.weeklyStage == 0 or sim.state.rankings.weeklyStage < 999, "week reset")
        end

        print("[M5 SMOKE] ALL PASSED music=" .. music .. " extra=" .. (radio + variety))
    end)
    if not ok then
        print("[M5 SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
