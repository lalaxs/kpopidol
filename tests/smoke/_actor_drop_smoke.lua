function Start()
    local ok, err = pcall(function()
        local PracticeRoomSimulation = require("IdolCompany.PracticeRoomSimulation")
        local sim = PracticeRoomSimulation.New(function(name)
            return { name = name }
        end, 2)
        local first, second = sim.actors[1], sim.actors[2]

        assert(first.dropPhase == nil and second.dropPhase == nil, "actors start grounded")
        assert(first.visualHeight == 0 and second.visualHeight == 0, "actors have no room-entry fall")
        assert(first.x > 0.2 and first.x < 0.8, "first actor is not fixed on left")
        assert(second.x ~= first.x, "ground positions are distributed")
        assert(first.squashX == 1 and first.squashY == 1, "grounded actor has normal scale")

        assert(sim:BeginDrag(first, first.x, first.y - 0.6), "drag starts from body")
        local grabbedHeight = first.visualHeight
        sim:DragTo(first, first.x, first.y - 0.6)
        assert(first.visualHeight == grabbedHeight, "drag does not jump at grab point")
        sim:DragTo(first, first.x, first.y - 1.2)
        assert(first.visualHeight > 0.5, "actor can be lifted high")
        sim:EndDrag(first, true)
        assert(first.dropPhase == "release", "release drop starts")
        local releasedHeight = first.visualHeight
        sim:Tick(0.2)
        assert(first.visualHeight < releasedHeight, "released actor falls")
        for _ = 1, 15 do sim:Tick(0.1) end
        assert(first.dropPhase == nil and first.visualHeight == 0, "release landing settles")
        assert(first.bubble and first.bubble.kind == "landing", "landing gag dialogue appears")
        assert(first.bubble.text == PracticeRoomSimulation.NormalizeBubbleText(first.bubble.text),
            "landing dialogue has no punctuation")

        print("[ACTOR DROP] ALL PASSED")
    end)
    if not ok then
        print("[ACTOR DROP] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
