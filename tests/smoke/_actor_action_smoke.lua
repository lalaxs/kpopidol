--[[
  _actor_action_smoke.lua — 练习室角色动作状态机冒烟测试
  验证：训练中成员应进入练习动作（dance/sing），空闲成员为闲逛，疲劳高为休息。
]]

function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local PracticeRoomSimulation = require("IdolCompany.PracticeRoomSimulation")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local sim2 = PracticeRoomSimulation.New(function(name) return { name = name } end, 1)

        local function collect()
            local out = {}
            for _, actor in ipairs(sim2:GetActors()) do
                table.insert(out, { id = actor.memberId, action = actor.action, label = actor.stateLabel, forced = actor.forcedState })
            end
            return out
        end

        -- 1) 训练中成员 → 练习动作
        local trainingMembers = {}
        for _, idol in pairs(sim.state.idols) do
            idol.status = "training"
            idol.roomId = "practice_1"
            table.insert(trainingMembers, idol)
            if #trainingMembers >= 2 then break end
        end
        sim2:SyncMembers(trainingMembers, nil)
        local states = collect()
        print("[ACTOR] training sync: " .. table.concat(
            (function() local t = {}; for _, s in ipairs(states) do table.insert(t, s.action .. "/" .. (s.label or "")) end return t end)(), ", "))
        for _, s in ipairs(states) do
            assert(s.action == "dance" or s.action == "sing", "training member should dance/sing, got: " .. s.action)
        end

        -- 2) Tick 几秒后仍保持练习（forcedState 不自动切换）
        sim2:Tick(8)
        local statesAfter = collect()
        for _, s in ipairs(statesAfter) do
            assert(s.action == "dance" or s.action == "sing", "training member keeps practicing, got: " .. s.action)
        end
        print("[ACTOR] after tick 8s, still practicing: OK")

        -- 3) 空闲成员（status=idle）→ 自由练习（练习动作，练习室常驻练习氛围）
        local idleMembers = {}
        for _, idol in pairs(sim.state.idols) do
            idol.status = "idle"
            idol.roomId = "practice_1"
            table.insert(idleMembers, idol)
            if #idleMembers >= 2 then break end
        end
        sim2:SyncMembers(idleMembers, nil)
        local idleStates = collect()
        print("[ACTOR] idle sync: " .. table.concat(
            (function() local t = {}; for _, s in ipairs(idleStates) do table.insert(t, s.action .. "/" .. (s.label or "")) end return t end)(), ", "))
        for _, s in ipairs(idleStates) do
            assert(s.action == "dance" or s.action == "sing", "idle member should free-practice, got: " .. s.action)
        end

        -- 4) 高疲劳成员 → 休息（疲劳 >= 75）
        local tiredMembers = {}
        for _, idol in pairs(sim.state.idols) do
            idol.status = "idle"
            idol.roomId = "practice_1"
            idol.condition = idol.condition or {}
            idol.condition.stamina = 10 -- 体力低 → 疲劳 90
            table.insert(tiredMembers, idol)
            if #tiredMembers >= 2 then break end
        end
        sim2:SyncMembers(tiredMembers, nil)
        local tiredStates = collect()
        print("[ACTOR] tired sync: " .. table.concat(
            (function() local t = {}; for _, s in ipairs(tiredStates) do table.insert(t, s.action .. "/" .. (s.label or "")) end return t end)(), ", "))
        for _, s in ipairs(tiredStates) do
            assert(s.action == "tired" or s.action == "walk", "high fatigue member should rest(tired/walk cycle), got: " .. s.action)
        end

        -- 5) 走两步 → 休息 循环：tired 状态动作在 walk 与 tired 之间按周期切换
        local function firstAction()
            local actors = sim2:GetActors()
            return actors[1] and actors[1].action or "?"
        end
        sim2:Tick(0.5)  -- 周期 0.5s：走两步阶段
        assert(firstAction() == "walk", "cycle phase 1 should walk, got: " .. firstAction())
        sim2:Tick(1.0)  -- 累计 1.5s：进入休息阶段
        assert(firstAction() == "tired", "cycle phase 2 should tired, got: " .. firstAction())
        sim2:Tick(3.0)  -- 累计 4.5s：回到走两步阶段（4s 周期）
        assert(firstAction() == "walk", "cycle phase 3 should walk again, got: " .. firstAction())
        print("[ACTOR] rest cycle walk->tired->walk: OK")

        print("[ACTOR_ACTION_SMOKE] all assertions passed")
    end)
    if not ok then
        print("[ACTOR_ACTION_SMOKE] FAILED: " .. tostring(err))
        error(err)
    end
end
