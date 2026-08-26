function Start()
    local ok, err = pcall(function()
        local MathUtil = require("IdolCompany.Core.MathUtil")
        local Schema = require("IdolCompany.Data.Schema")
        local Serializer = require("IdolCompany.Persistence.SimulationStateSerializer")

        local state = {
            version = Schema.STATE_VERSION,
            now = 100,
            resources = { cash = 12, reputation = 9 },
            idols = {
                idol_b = { id = "idol_b", name = "B" },
                idol_a = { id = "idol_a", name = "A" },
            },
            groups = { group_1 = { id = "group_1", memberIds = {} } },
            staff = {},
            teachers = {},
            songs = {},
            albums = {},
            releases = {},
            schedules = {
                schedule_2 = { id = "schedule_2", startedAt = 200 },
                schedule_1 = { id = "schedule_1", startedAt = 100 },
            },
            extraField = { preserved = true },
        }

        local exported = Serializer.Export(state)
        assert(type(exported.idols) == "table" and exported.idols[1].id == "idol_a", "idols export sorted")
        assert(type(exported.schedules) == "table" and exported.schedules[1].id == "schedule_1", "schedules export sorted")
        assert(state.idols.idol_a ~= nil, "export does not mutate keyed state")
        exported.idols[1].name = "changed"
        assert(state.idols.idol_a.name == "A", "export is deep copied")

        local imported, importMessage = Serializer.Import(exported, 999)
        assert(imported, "round trip import: " .. tostring(importMessage))
        assert(type(imported.idols) == "table" and imported.idols[1].id == "idol_a", "serializer keeps persisted lists")
        Schema.NormalizeKeyedCollections(imported)
        assert(imported.idols.idol_a ~= nil, "schema restores keyed map")
        assert(type(imported.schedules) == "table" and imported.schedules[1].id == "schedule_1", "schedules restored as array")
        assert(imported.extraField.preserved == true, "unknown fields preserved")
        assert(imported.resources.reputation == nil, "deprecated reputation cleared")
        assert(imported.lastTickAt == 100, "lastTickAt uses now")
        exported.resources.cash = 999
        assert(imported.resources.cash == 12, "import is isolated from raw input")

        local missingTick = MathUtil.DeepCopy(state)
        missingTick.lastTickAt = nil
        missingTick.now = nil
        local fallbackState = Serializer.Import(missingTick, 777)
        assert(fallbackState.lastTickAt == 777, "lastTickAt uses fallback")

        local invalid, invalidMessage = Serializer.Import(nil, 0)
        assert(not invalid and invalidMessage == "存档无效", "invalid save rejected")
        local wrongVersion, versionMessage = Serializer.Import({ version = Schema.STATE_VERSION - 1 }, 0)
        assert(not wrongVersion and versionMessage == "存档版本不匹配，请开新档", "wrong version rejected")

        print("[STATE SERIALIZER SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[STATE SERIALIZER SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
