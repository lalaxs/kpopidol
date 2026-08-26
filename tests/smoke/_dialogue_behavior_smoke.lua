function Start()
    local ok, err = pcall(function()
        local PracticeRoomSimulation = require("IdolCompany.PracticeRoomSimulation")
        local CatalogDialogue = require("IdolCompany.Data.CatalogDialogue")
        local CharacterRenderer = require("IdolCompany.CharacterRenderer")

        local actor = {
            personality = "energetic",
            style = "cute",
            personalFans = 560,
            dialogueTurn = 0,
            state = "practice",
        }
        local personalityLine = CatalogDialogue.GetLine(actor, actor.state)
        assert(type(personalityLine) == "string" and #personalityLine > 0, "personality dialogue")

        actor.dialogueTurn = 1
        local styleLine = CatalogDialogue.GetLine(actor, actor.state)
        assert(type(styleLine) == "string" and #styleLine > 0, "style dialogue")
        assert(styleLine ~= personalityLine, "style differs from personality")

        actor.dialogueTurn = 2
        local fanLine = CatalogDialogue.GetLine(actor, actor.state)
        assert(type(fanLine) == "string" and #fanLine > 0, "fan-tier dialogue")
        assert(CatalogDialogue.GetFanTier(50) == "newcomer", "newcomer fan tier")
        assert(CatalogDialogue.GetFanTier(560) == "rising", "rising fan tier")
        assert(CatalogDialogue.GetFanTier(5000) == "known", "known fan tier")
        assert(CatalogDialogue.GetFanTier(50000) == "star", "star fan tier")
        assert(not fanLine:find("560", 1, true), "fan dialogue omits exact count")
        local normalized = PracticeRoomSimulation.NormalizeBubbleText("哇，我来了！Really? {fans}")
        assert(normalized == "哇我来了Really", "bubble punctuation and placeholders removed")

        actor.bubble = { text = fanLine, duration = 4.2, elapsed = 0 }
        local item = {
            x = 12,
            baseY = 360,
            scale = 0.8,
            elapsed = 1,
            boundsX = 0,
            boundsY = 100,
            boundsWidth = 390,
        }
        local x1, _, tail1 = CharacterRenderer.ResolveDialogueBubbleLayout(actor, item)
        item.x = 24
        item.elapsed = 1.1
        local x2, _, tail2 = CharacterRenderer.ResolveDialogueBubbleLayout(actor, item)
        assert(x2 > x1, "edge bubble follows actor")
        assert(tail2 > tail1, "edge tail follows actor")

        print("[DIALOGUE BEHAVIOR] ALL PASSED")
    end)
    if not ok then
        print("[DIALOGUE BEHAVIOR] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
