local LocalRankingProvider = {}
LocalRankingProvider.__index = LocalRankingProvider

local function EnsureNumber(value, fallback)
    local number = tonumber(value)
    return number or fallback
end

function LocalRankingProvider.New(options)
    local self = setmetatable({}, LocalRankingProvider)
    self.source = "local"
    self.rivalRankAvatars = options and options.rivalRankAvatars or {}
    self.defaultScore = options and options.defaultScore or 48260
    return self
end

function LocalRankingProvider:GetEntries(simulation, profile, characterEditor)
    local profileAppearance = profile and profile.manager and profile.manager.appearance
        or characterEditor:GetAvatar()
    local profileName = profile and profile.manager and profile.manager.name
        or profileAppearance.name
    local resources = simulation.GetResources and simulation:GetResources() or nil
    local playerScore = EnsureNumber(
        resources and resources.fans or (simulation.state and simulation.state.resources and simulation.state.resources.fans) or 0,
        self.defaultScore
    )
    local entries = {
        {
            rank = 1,
            name = profileName or (simulation.state and simulation.state.name) or simulation.companyName or "经纪人",
            company = (simulation.state and simulation.state.name) or simulation.companyName or "娱乐公司",
            score = playerScore,
            appearance = profileAppearance,
            me = true,
        },
    }
    local rivalNames = { "STARLIGHT", "MUSE LAB" }
    local scoreOffsets = { 4280, 7960 }
    for index, appearance in ipairs(self.rivalRankAvatars) do
        local offset = scoreOffsets[index] or scoreOffsets[#scoreOffsets]
        table.insert(entries, {
            rank = #entries + 1,
            name = appearance.name,
            company = rivalNames[index] or "RIVAL STUDIO",
            score = math.max(800, playerScore - offset),
            appearance = appearance,
            me = false,
        })
    end
    return entries
end

function LocalRankingProvider:GetDescription()
    return "本地原型排行"
end

function LocalRankingProvider:GetSource()
    return self.source
end

return LocalRankingProvider
