function Start()
    local ok, err = pcall(function()
        local PracticeRoomSimulation = require("IdolCompany.PracticeRoomSimulation")
        local sim = PracticeRoomSimulation.New(function(name)
            return { name = name, seed = 1 }
        end, 1)

        local members = {
            {
                id = "idol_abc123",
                name = "测试成员A",
                status = "training",
                condition = { stamina = 80, mood = 70, health = 90 },
            },
            {
                id = "idol_def456",
                name = "测试成员B",
                status = "idle",
                condition = { stamina = 20, mood = 50, health = 60 },
            },
        }
        sim:SyncMembers(members, nil)
        assert(#sim.actors == 2, "actor count")
        assert(sim.actors[1].memberId == "idol_abc123", "memberId 1")
        assert(type(sim.actors[1].x) == "number", "x numeric")
        assert(sim.actors[1].forcedState == "practice", "training state")
        assert(sim.actors[2].forcedState == "tired", "low stamina tired")
        print("[PRACTICE SYNC] ALL PASSED")
    end)
    if not ok then
        print("[PRACTICE SYNC] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
