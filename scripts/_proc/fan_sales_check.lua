-- 验证死忠粉对数缩放：40 万死忠粉下 7 天销量应收敛在 ~5万张（线性会是 32万）
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Time = require("IdolCompany.Core.Time")
        local Shared = require("IdolCompany.Domain.Shared")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        -- 灌入后期粉丝：每名成员 10 万个人粉（其中死忠 4 万，合计 40 万死忠）
        for _, idolId in ipairs(group.memberIds or {}) do
            local idol = sim.state.idols[idolId]
            if idol then
                idol.casualFans = 60000
                idol.loyalFans = 40000
                idol.personalFans = 100000
            end
        end
        Shared.SyncCompanyFans(sim)
        local loyal = Shared.GroupLoyal(sim.state, group)
        local loyalMul = 1 + math.log(1 + loyal / 8000)
        print(string.format("[V] 组合死忠=%d · 对数loyalMul=%.2f（线性会是 %.1f）",
            loyal, loyalMul, 1 + loyal / 8000))

        local idle = sim:GetIdleSongs()
        local okPlan, planMsg = sim:CreateReleasePlan({
            groupId = group.id,
            type = "single",
            title = "Fan Check",
            windowDays = 7,
            titleSongId = idle[1].id,
            bsideSongIds = {},
        })
        assert(okPlan, "CreateReleasePlan: " .. tostring(planMsg))
        sim:DebugAddPrep({ amount = 100 })
        local release = sim:GetActiveRelease(group.id)
        sim:PublishRelease({ releaseId = release.id })
        for _ = 1, 168 do
            sim:Tick(Time.HOUR)
            if release.state ~= "published" then break end
        end
        local s = release.summary or {}
        print(string.format("[V] 40万死忠 · 7天销量 = %d · 收入 = %d", s.sales or 0, s.revenue or 0))
        assert((s.sales or 0) < 150000, "对数缩放下 40 万死忠 7 天销量应远低于 15 万张（线性会约 32 万）")
        print("[V] ALL PASSED")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
