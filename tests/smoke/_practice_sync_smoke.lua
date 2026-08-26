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
                personality = "diligent",
                style = "pure",
                personalFans = 560,
                casualFans = 430,
                loyalFans = 130,
                status = "training",
                condition = { stamina = 80, mood = 70, health = 90 },
            },
            {
                id = "idol_def456",
                name = "测试成员B",
                personality = "reserved",
                style = "cool",
                status = "resting",
                condition = { stamina = 20, mood = 50, health = 60 },
            },
        }
        sim:SyncMembers(members, nil)
        assert(#sim.actors == 2, "actor count")
        assert(sim.actors[1].memberId == "idol_abc123", "memberId 1")
        assert(type(sim.actors[1].x) == "number", "x numeric")
        assert(sim.actors[1].forcedState == "practice", "training state")
        assert(sim.actors[1].personality == "diligent", "personality synced")
        assert(sim.actors[1].style == "pure", "style synced")
        assert(sim.actors[1].personalFans == 560, "personal fans synced")
        assert(sim.actors[1].bubble == nil, "no immediate practice dialogue")
        assert(sim.actors[2].forcedState == "rest", "resting state")
        assert(sim.actors[2].personality == "reserved", "rest personality synced")
        assert(sim.actors[2].style == "cool", "rest style synced")
        assert(sim.actors[2].bubble == nil, "no immediate rest dialogue")
        for _ = 1, 9 do sim:Tick(0.5) end
        assert(sim.actors[1].bubble == nil and sim.actors[2].bubble == nil, "dialogue waits after room entry")
        for _ = 1, 8 do sim:Tick(0.5) end
        assert(sim.actors[1].bubble or sim.actors[2].bubble, "dialogue appears after delay")
        print("[PRACTICE SYNC] ALL PASSED")
    end)
    if not ok then
        print("[PRACTICE SYNC] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
