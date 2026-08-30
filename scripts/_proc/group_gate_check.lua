-- 验证参与门槛（minGroupFans，量尺 = 组合粉丝 groupFans）：
--  1) 未达标组合报名高门槛节目 → 拒绝，文案「组合粉丝不足」
--  2) 未达标组合安排高门槛日常活动 → 拒绝
--  3) 抬高团粉盘（dedicatedFans）后 → 节目与日常活动均放行
--  4) 0 门槛节目（如街头流行电台）不受门槛影响
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local ShowService = require("IdolCompany.Domain.ShowService")
        local Catalogs = require("IdolCompany.Data.Catalogs")
        local Time = require("IdolCompany.Core.Time")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local grouped = sim:DebugEnsureGroup({})
        assert(grouped, "debug group")
        local group = sim:GetGroups()[1]
        assert(group, "group")
        print("[V] 初始组合粉丝: " .. tostring(group.groupFans))

        -- ===== 1) 高门槛日常活动（fansign 门槛 10000）应被拒绝 =====
        local okA, msgA = sim:BookActivity({ groupId = group.id, activityId = "fansign", scope = "group" })
        assert(not okA, "未达标 fansign 应被拒绝")
        assert(string.find(tostring(msgA), "组合粉丝不足", 1, true) ~= nil,
            "文案应含「组合粉丝不足」: " .. tostring(msgA))
        print("[V] fansign 未达标拒绝: " .. tostring(msgA))

        -- ===== 2) 高门槛节目报名应被拒绝 =====
        -- 手动构造回归期 release（同 verify_show 口径，跳过完整制作链）
        local release = {
            id = "rel_gate_test",
            title = "门槛测试",
            groupId = group.id,
            state = "published",
            windowDays = 3,
            publishedAt = sim.state.now,
            windowEndsAt = sim.state.now + 3 * Time.DAY,
            prep = { vocal = 72, dance = 66 },
            parts = {},
        }
        for i, idolId in ipairs(group.memberIds) do
            release.parts[idolId] = math.floor(100 / #group.memberIds)
        end
        sim.state.releases[release.id] = release
        release.promo = {
            sales = { units = 0, revenue = 0 },
            comments = {},
            _commentAcc = 0,
            salesMul = 1,
            stage = { sessions = 0, heat = 0, fanGain = 0, numberOnes = 0 },
        }
        ShowService.BuildShowSchedule(sim, release)
        local shows = release.promo.shows
        assert(#shows > 0, "应生成节目日程")

        -- 选一档门槛高于当前组合粉丝的节目；同时记录一档 0 门槛节目
        local gatedShow, freeShow = nil, nil
        for _, s in ipairs(shows) do
            if s.status == "open" then
                local def = Catalogs.Program(s.defId or s.programId)
                local required = def and (tonumber(def.minGroupFans) or 0) or 0
                if required > (tonumber(group.groupFans) or 0) and not gatedShow then
                    gatedShow = s
                end
                if required == 0 and not freeShow then
                    freeShow = s
                end
            end
        end
        assert(gatedShow, "3 天窗口内应存在高门槛节目")
        local okB, msgB = sim:BookShow({ releaseId = release.id, showId = gatedShow.id })
        assert(not okB, "未达标节目报名应被拒绝: " .. gatedShow.name)
        assert(string.find(tostring(msgB), "组合粉丝不足", 1, true) ~= nil,
            "文案应含「组合粉丝不足」: " .. tostring(msgB))
        print("[V] 节目「" .. gatedShow.name .. "」未达标拒绝: " .. tostring(msgB))

        -- ===== 3) 0 门槛节目不受影响（若日程内存在）=====
        if freeShow then
            local okC, msgC = sim:BookShow({ releaseId = release.id, showId = freeShow.id })
            assert(okC, "0 门槛节目应可报名: " .. tostring(msgC))
            print("[V] 0 门槛节目「" .. freeShow.name .. "」直接放行")
            local okCancel = sim:CancelBooking({ releaseId = release.id, showId = freeShow.id })
            assert(okCancel, "取消报名应成功")
        else
            print("[V] 本窗口无 0 门槛节目，跳过该分支")
        end

        -- ===== 4) 抬高团粉盘后全部放行 =====
        group.dedicatedFans = 100000
        local okD, msgD = sim:BookShow({ releaseId = release.id, showId = gatedShow.id })
        assert(okD, "达标后节目报名应放行: " .. tostring(msgD))
        print("[V] 抬粉后节目「" .. gatedShow.name .. "」放行，groupFans=" .. tostring(group.groupFans))
        local okE, msgE = sim:BookActivity({ groupId = group.id, activityId = "fansign", scope = "group" })
        assert(okE, "达标后 fansign 应放行: " .. tostring(msgE))
        print("[V] 抬粉后 fansign 放行")

        print("[V] ALL PASSED")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
