local MathUtil = require("IdolCompany.Core.MathUtil")
local Schema = require("IdolCompany.Data.Schema")

local SimulationStateSerializer = {}

local LIST_COLLECTIONS = {
    "idols",
    "groups",
    "staff",
    "teachers",
    "songs",
    "albums",
    "releases",
    "schedules",
}

function SimulationStateSerializer.Export(state)
    local data = MathUtil.DeepCopy(state)
    for _, field in ipairs(LIST_COLLECTIONS) do
        data[field] = Schema.KeyedRecordsToList(data[field])
    end
    return data
end

function SimulationStateSerializer.Import(rawState, fallbackNow)
    if type(rawState) ~= "table" then
        return nil, "存档无效"
    end
    if rawState.version ~= Schema.STATE_VERSION then
        return nil, "存档版本不匹配，请开新档"
    end

    local state = MathUtil.DeepCopy(rawState)
    state.resources = state.resources or {}
    state.resources.reputation = nil
    if not state.lastTickAt then
        state.lastTickAt = state.now or fallbackNow
    end
    return state
end

return SimulationStateSerializer
