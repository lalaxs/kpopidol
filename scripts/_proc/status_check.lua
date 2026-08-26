function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Time = require("IdolCompany.Core.Time")
        local Catalogs = require("IdolCompany.Data.Catalogs")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        local idle = sim:GetIdleSongs()
        assert(#idle >= 1, "idle song")
        local okPlan, planMsg = sim:CreateReleasePlan({
            groupId = group.id,
            type = "single",
            title = "Status Check",
            windowDays = 7,
            titleSongId = idle[1].id,
            bsideSongIds = {},
        })
        assert(okPlan, "CreateReleasePlan: " .. tostring(planMsg))
        sim:DebugAddPrep({ amount = 100 })
        local release = sim:GetActiveRelease(group.id)
        assert(release, "active release")
        local okPub, pubMsg = sim:PublishRelease({ releaseId = release.id })
        assert(okPub, "PublishRelease: " .. tostring(pubMsg))
        assert(release.windowEndsAt and release.windowEndsAt > sim.state.now, "windowEndsAt")

        local fansBefore = sim.state.resources.fans or 0
        -- 推进完整 7 天回归期（每次 1 小时，低于离线增量上限 8 小时）
        for _ = 1, 168 do
            sim:Tick(Time.HOUR)
            if release.state ~= "published" then break end
        end
        assert(release.state == "ended", "回归期应自然结束")

        local s = release.summary or {}
        local sales = s.sales or 0
        local revenue = s.revenue or 0
        local net = s.net or 0
        print(string.format("[V] 7 天回归期销量 %d · 收入 %d · 净利 %d", sales, revenue, net))
        assert(sales >= 3000, "7 天回归期销量应达到几千张（实际 " .. tostring(sales) .. "）")
        assert(revenue > 0, "收入应大于 0")

        -- 专辑前置成本（玩家实际投入）：做曲(基础企划档) + 录音 + 主打MV（组盘标准档免费）
        local eco = Catalogs.ECONOMY
        local prepFee = release.prepFee or 0
        local upstream = 10000 + (Catalogs.RECORDING.fee or 8000) + (Catalogs.MV.fee or 12000)
        local totalInvest = upstream + prepFee
        print(string.format("[V] 专辑投入 前置%d(做曲1万+录音8千+MV1.2万) + 筹备费%d = %d",
            upstream, prepFee, totalInvest))
        print(string.format("[V] 回归期收入 %d vs 专辑投入 %d：%s",
            revenue, totalInvest, revenue >= totalInvest and "回本" or "未回本"))

        local fansAfter = sim.state.resources.fans or 0
        print(string.format("[V] 回归期粉丝增长 = %d", fansAfter - fansBefore))
        assert(fansAfter > fansBefore, "回归期粉丝应增长")

        print("[V] ALL PASSED")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
