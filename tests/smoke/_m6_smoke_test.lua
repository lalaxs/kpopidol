function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local gatewayMod = require("IdolCompany.Net.CompanyCommandGateway")
        local Catalogs = require("IdolCompany.Data.Catalogs")
        local Schema = require("IdolCompany.Data.Schema")
        local Time = require("IdolCompany.Core.Time")

        local sim = SimulationFacade.New()
        local gw = gatewayMod.New(sim)

        local function exec(cmd, payload)
            local okCmd, msg, result = gw:Execute(cmd, payload or {})
            assert(okCmd, cmd .. " failed: " .. tostring(msg))
            return result
        end

        local function countIdols(state)
            local n = 0
            for _ in pairs(state.idols or {}) do n = n + 1 end
            return n
        end

        local function countSongs(state)
            local n = 0
            for _ in pairs(state.songs or {}) do n = n + 1 end
            return n
        end

        local function countStaff(state)
            local n = 0
            for _ in pairs(state.staff or {}) do n = n + 1 end
            return n
        end

        -- 1) 正式开局：偏紧，无赠曲
        assert(Catalogs.ECONOMY and Catalogs.ECONOMY.salesBase < 18, "economy tuned down")
        assert(type(Catalogs.PickComments) == "function", "PickComments")
        assert(type(Schema.CreateOfficialStartState) == "function", "CreateOfficialStartState")

        exec("SwitchStartMode", { debugSeed = false })
        assert(sim.state.flags.debugSeed == false, "official flag")
        assert(countIdols(sim.state) == 2, "official idols=" .. countIdols(sim.state))
        assert(countSongs(sim.state) == 0, "official no gift songs")
        assert(countStaff(sim.state) == 1, "official one producer")
        assert((sim.state.resources.cash or 0) <= 150000, "official cash tight")

        local comments = Catalogs.PickComments("earworm", { count = 3, sales = 900, numberOne = true })
        assert(#comments >= 2, "comment pool picks")

        -- 2) 切调试种子
        exec("SwitchStartMode", { debugSeed = true })
        assert(sim.state.flags.debugSeed == true, "seed flag")
        assert(countIdols(sim.state) >= 6, "seed idols")
        assert(countSongs(sim.state) >= 8, "seed songs")
        assert(countStaff(sim.state) >= 3, "seed staff")

        -- 3) 最短公开 → 评论 → 结算 summary
        exec("DebugEnsureGroup", { name = "M6 Crew", count = 3 })
        local groups = sim:GetGroups()
        assert(#groups >= 1, "group")
        local g = groups[1]
        local idle = sim:GetIdleSongs()
        assert(#idle >= 1, "idle song")

        local cashBefore = sim.state.resources.cash
        exec("CreateReleasePlan", {
            groupId = g.id,
            type = "single",
            title = "M6 Soft Economy",
            windowDays = 1,
            titleSongId = idle[1].id,
            bsideSongIds = {},
        })
        exec("DebugAddPrep", { amount = 100 })
        local release = sim:GetActiveRelease(g.id)
        assert(release and release.state == "preparing", "preparing")
        exec("PublishRelease", { releaseId = release.id })
        release = sim.state.releases[release.id]
        assert(release.state == "published", "published")
        assert(release.promo and release.promo.comments and #release.promo.comments >= 1, "publish comments")

        -- 跑完 1 天窗口（Tick 有 8h 离线上限，需分段推进）
        local endsAt = release.windowEndsAt or (sim.state.now + Time.DAY)
        local guard = 0
        while sim.state.now < endsAt + 5 and guard < 20 do
            guard = guard + 1
            sim:Tick(Time.HOUR * 6)
        end
        release = sim.state.releases[release.id]
        if release.state ~= "ended" then
            exec("EndPromoWindow", { releaseId = release.id })
            release = sim.state.releases[release.id]
        end
        assert(release.state == "ended", "ended after window, now=" .. tostring(sim.state.now) .. " endsAt=" .. tostring(endsAt))
        local s = release.summary
        assert(s, "summary exists")
        assert(s.sales ~= nil and s.revenue ~= nil and s.net ~= nil, "summary money fields")
        assert(s.sessions ~= nil and s.numberOnes ~= nil and s.stageFans ~= nil, "summary stage fields")
        assert(type(s.members) == "table" and #s.members >= 1, "summary members")
        assert(type(s.comments) == "table" and #s.comments >= 1, "summary comments")
        assert(s.costEst ~= nil, "costEst")
        assert(s.groupName and s.groupName ~= "", "groupName")

        -- 经济克制：1 天窗收入不应暴富（相对筹备费）
        local prepFee = Catalogs.RELEASE_TYPES.single.prepFee
        assert((s.revenue or 0) < prepFee * 8, "revenue not exploding: " .. tostring(s.revenue))
        assert(sim.state.resources.cash < cashBefore + 500000, "cash not exploding")

        -- 4) 报告仍可用
        local report = sim:GetReport()
        assert(report.items and report.summary, "report envelope")

        print(string.format(
            "[M6 SMOKE] ALL PASSED sales=%s revenue=%s net=%s comments=%d members=%d",
            tostring(s.sales), tostring(s.revenue), tostring(s.net), #s.comments, #s.members
        ))
    end)
    if not ok then
        print("[M6 SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
