--[[
  _training_estimate_smoke.lua — 训练预估数值核查
  验证：预估与结算公式一致（心情效率参与）、收益带 ±10% 波动区间、
  实际结算落在预估区间内。
]]

function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local gatewayMod = require("IdolCompany.Net.CompanyCommandGateway")
        local PracticeService = require("IdolCompany.Domain.PracticeService")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local gw = gatewayMod.New(sim)
        local function exec(cmd, payload)
            local okCmd, msg, result = gw:Execute(cmd, payload or {})
            assert(okCmd, cmd .. " failed: " .. tostring(msg))
            return result
        end

        -- 3 名成员统一心情 80 进入练习室
        local idolIds = {}
        for _, idol in pairs(sim.state.idols) do
            idol.condition = idol.condition or {}
            idol.condition.mood = 80
            idol.condition.stamina = 80
            table.insert(idolIds, idol.id)
            if #idolIds >= 3 then break end
        end
        exec("PlaceMembersInRoom", { roomId = "practice_1", idolIds = idolIds })

        -- 1) 预估：区间有效，心情效率存在且等于 0.7 + 80/200 = 1.1
        local est = sim:EstimatePracticeSession({ roomId = "practice_1", target = "vocal", intensity = "normal", hours = 1 })
        assert(est and est.gainMin and est.gainMax, "estimate exists")
        assert(est.gainMax >= est.gainMin, "gain interval valid")
        assert(math.abs(est.moodEfficiency - 1.1) < 0.001, "mood efficiency = 1.1 @ mood 80, got " .. tostring(est.moodEfficiency))
        -- 波动 ±10%；多成员时区间因属性差异更宽，验证区间宽度至少覆盖 20%
        assert((est.gainMax - est.gainMin) / est.gainMin >= 0.19, "interval width covers ±10%")
        print(string.format("[EST] 预估 唱功 +%.2f ~ +%.2f · 心情效率 ×%.2f",
            est.gainMin, est.gainMax, est.moodEfficiency))

        -- 2) 心情影响效率：心情 (100,40,80) 平均效率 < 全 80
        sim.state.idols[idolIds[1]].condition.mood = 100
        sim.state.idols[idolIds[2]].condition.mood = 40
        local est2 = sim:EstimatePracticeSession({ roomId = "practice_1", target = "vocal", intensity = "normal", hours = 1 })
        assert(est2.moodEfficiency < est.moodEfficiency, "lower avg mood -> lower efficiency")
        print("[EST] 心情影响效率验证: OK")

        -- 3) 实际训练 1 小时：成员增益应落在预估区间（±10% 波动）内
        --    恢复心情为 80，保证预估与结算基准一致
        for _, iid in ipairs(idolIds) do sim.state.idols[iid].condition.mood = 80 end
        exec("StartPractice", { roomId = "practice_1", target = "vocal", intensity = "normal", hours = 1 })
        local before = {}
        for _, iid in ipairs(idolIds) do before[iid] = sim.state.idols[iid].stats.vocal end
        PracticeService.AdvanceSchedules(sim, 3600)
        local est3 = sim:EstimatePracticeSession({ roomId = "practice_1", target = "vocal", intensity = "normal", hours = 1 })
        local lo, hi = est3.gainMin * 0.99, est3.gainMax * 1.01
        for _, iid in ipairs(idolIds) do
            local gained = sim.state.idols[iid].stats.vocal - before[iid]
            assert(gained >= lo - 0.001, string.format("gain %.2f >= lo %.2f", gained, lo))
            assert(gained <= hi + 0.001, string.format("gain %.2f <= hi %.2f", gained, hi))
            print(string.format("[EST] 成员 %s 实际唱功 +%.2f（区间 %.2f ~ %.2f）",
                sim.state.idols[iid].name, gained, lo, hi))
        end

        print("[TRAINING_ESTIMATE_SMOKE] all assertions passed")
    end)
    if not ok then
        print("[TRAINING_ESTIMATE_SMOKE] FAILED: " .. tostring(err))
        error(err)
    end
end
