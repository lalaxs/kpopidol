-- _proc/storage_probe.lua — 存档增长测量：模拟多轮回归 + 活动 + 环境热搜，
-- 统计 posts/comments/releases/热搜 数量与存档 JSON 字节数，评估膨胀趋势。
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/storage_probe.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = xpcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local cjson = require("cjson")
        local Time = require("IdolCompany.Core.Time")

        local function SaveBytes(sim)
            return #cjson.encode(sim:ExportSaveData())
        end

        local function Stats(sim, label)
            local wb = sim.state.weibo or {}
            local posts, postComments = 0, 0
            for _, p in ipairs(wb.posts or {}) do
                posts = posts + 1
                postComments = postComments + #(p.comments or {})
            end
            local releases, promoComments, summaryComments = 0, 0, 0
            for _, r in pairs(sim.state.releases or {}) do
                releases = releases + 1
                promoComments = promoComments + #((r.promo and r.promo.comments) or {})
                summaryComments = summaryComments + #((r.summary and r.summary.comments) or {})
            end
            local idolCount, songCount = 0, 0
            for _ in pairs(sim.state.idols or {}) do idolCount = idolCount + 1 end
            for _ in pairs(sim.state.songs or {}) do songCount = songCount + 1 end
            print(string.format("[storage] %-16s save=%d B  posts=%d(%dcmt)  releases=%d(promo%d+sum%d)  idols=%d songs=%d hot=%d",
                label, SaveBytes(sim), posts, postComments, releases, promoComments, summaryComments,
                idolCount, songCount, #(wb.hot or {})))
        end

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        sim:DebugEnsureGroup({})
        local group = sim:GetGroups()[1]
        Stats(sim, "initial")

        -- 6 轮单曲回归（每轮穿插活动 + 环境热搜）
        for i = 1, 6 do
            local idle = sim:GetIdleSongs()
            if #idle == 0 then print("[storage] no idle song at cycle " .. i) break end
            local okPlan, pmsg = sim:CreateReleasePlan({
                groupId = group.id, type = "single", title = "Cycle " .. i,
                windowDays = 3, titleSongId = idle[1].id, bsideSongIds = {},
            })
            if not okPlan then print("[storage] plan fail: " .. pmsg) break end
            sim:DebugAddPrep({ amount = 100 })
            local release = sim:GetActiveRelease(group.id)
            local okPub, pubMsg = sim:PublishRelease({ releaseId = release.id })
            if not okPub then print("[storage] publish fail: " .. pubMsg) break end
            sim:Tick(3 * 24 * Time.HOUR)          -- 回归期 3 天（触发环境热搜/衰减/涨粉）
            sim:EndPromoWindow({ releaseId = release.id })
            sim:CloseRelease({ releaseId = release.id })
            -- 穿插活动（杂志 scope=member 需指定成员）
            local memberId = group.memberIds[1]
            local okM, mMsg = sim:BookActivity({ groupId = group.id, activityId = "magazine", scope = "member", idolIds = { memberId } })
            if not okM then print("[storage] magazine book fail: " .. tostring(mMsg)) end
            sim:Tick(0.5 * Time.HOUR)
            local okF, fMsg = sim:BookActivity({ groupId = group.id, activityId = "fansign", scope = "group" })
            if not okF then print("[storage] fansign book fail: " .. tostring(fMsg)) end
            sim:Tick(0.5 * Time.HOUR)
            Stats(sim, "cycle " .. i)
        end

        -- 社交更新（12h 冷却，跳过时间到冷却结束）
        for _ = 1, 6 do
            local okS, sMsg = sim:BookActivity({ groupId = group.id, activityId = "social", scope = "group" })
            if not okS then print("[storage] social book fail: " .. tostring(sMsg)) break end
            sim:Tick(13 * Time.HOUR)
        end
        Stats(sim, "after socials")

        print("[storage] DONE")
    end, function(e)
        return debug.traceback(tostring(e), 2)
    end)
    if not ok then
        print("[storage] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
