-- _proc/long_probe.lua — 长期运行存档测量：模拟 30 个游戏日（10 轮回归 + 每日活动），
-- 统计存档大小、序列化耗时、dailyReports/release 累积，评估长期增长是否健康。
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/long_probe.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = xpcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local cjson = require("cjson")
        local Time = require("IdolCompany.Core.Time")

        local function SaveBytes(sim)
            local t0 = os.clock()
            local json = cjson.encode(sim:ExportSaveData())
            return #json, (os.clock() - t0) * 1000
        end

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        sim:DebugEnsureGroup({})
        local group = sim:GetGroups()[1]

        local function Stats(label)
            local bytes, ms = SaveBytes(sim)
            local reports = 0
            for _ in pairs(sim.state.dailyReports or {}) do reports = reports + 1 end
            local releases = 0
            for _ in pairs(sim.state.releases or {}) do releases = releases + 1 end
            local posts = #(sim.state.weibo.posts or {})
            print(string.format("[long] %-14s save=%d B (encode %.1f ms)  dailyReports=%d releases=%d posts=%d",
                label, bytes, ms, reports, releases, posts))
        end

        Stats("day 0")

        -- 模拟 30 个游戏日：每 3 天一轮回归，每天 1 次社交更新
        for day = 1, 30 do
            if day % 3 == 1 then
                local idle = sim:GetIdleSongs()
                if #idle > 0 then
                    local okPlan, pmsg = sim:CreateReleasePlan({
                        groupId = group.id, type = "single", title = "D" .. day,
                        windowDays = 3, titleSongId = idle[1].id, bsideSongIds = {},
                    })
                    if okPlan then
                        sim:DebugAddPrep({ amount = 100 })
                        local release = sim:GetActiveRelease(group.id)
                        local okPub, pubMsg = sim:PublishRelease({ releaseId = release.id })
                        if not okPub then print("[long] publish fail: " .. tostring(pubMsg)) end
                    else
                        print("[long] plan fail: " .. tostring(pmsg))
                    end
                end
            end
            if day % 3 == 0 then
                local release = sim:GetActiveRelease(group.id)
                if release and release.state == "published" then
                    sim:EndPromoWindow({ releaseId = release.id })
                    sim:CloseRelease({ releaseId = release.id })
                end
            end
            -- 每天 1 次社交（12h 冷却，间隔 24h 满足）
            local okS, sMsg = sim:BookActivity({ groupId = group.id, activityId = "social", scope = "group" })
            if okS then sim:Tick(0.5 * Time.HOUR) end
            sim:Tick(23.5 * Time.HOUR)
            if day % 10 == 0 then Stats("day " .. day) end
        end
        Stats("day 30")
        print("[long] DONE")
    end, function(e)
        return debug.traceback(tostring(e), 2)
    end)
    if not ok then
        print("[long] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
