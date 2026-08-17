local RemoteRankingProvider = {}
RemoteRankingProvider.__index = RemoteRankingProvider

function RemoteRankingProvider.New(session)
    local self = setmetatable({}, RemoteRankingProvider)
    self.session = session
    self.entries = {}
    self.source = "remote"
    self.loading = false
    self.loadingAt = -100
    self.requestTimeout = 10
    self.lastRequestAt = -100
    self.refreshInterval = 15
    return self
end

function RemoteRankingProvider:SetEntries(entries)
    self.entries = type(entries) == "table" and entries or {}
    self.loading = false
    self.loadingAt = -100
end

function RemoteRankingProvider:Invalidate()
    self.loading = false
    self.loadingAt = -100
    self.lastRequestAt = -100
end

function RemoteRankingProvider:GetEntries(simulation, profile, characterEditor)
    local now = self.session:GetElapsed()
    if self.loading and now - self.loadingAt >= self.requestTimeout then
        self.loading = false
    end
    if not self.loading and now - self.lastRequestAt >= self.refreshInterval then
        self.loading = self.session:RequestLeaderboard()
        if self.loading then
            self.lastRequestAt = now
            self.loadingAt = now
        end
    end
    local fallbackAppearance = profile and profile.manager and profile.manager.appearance
        or characterEditor:GetAvatar()
    local result = {}
    for _, entry in ipairs(self.entries) do
        table.insert(result, {
            rank = tonumber(entry.rank) or (#result + 1),
            name = tostring(entry.name or "经纪人"),
            company = tostring(entry.company or "娱乐公司"),
            score = tonumber(entry.score) or 0,
            appearance = type(entry.appearance) == "table" and entry.appearance or fallbackAppearance,
            me = entry.me == true,
        })
    end
    if #result == 0 then
        table.insert(result, {
            rank = 1,
            name = "等待服务器排行",
            company = (simulation.state and simulation.state.name) or simulation.companyName or "娱乐公司",
            score = 0,
            appearance = fallbackAppearance,
            me = true,
        })
    end
    return result
end

function RemoteRankingProvider:GetDescription()
    return self.loading and "正在读取服务器赛季排行" or "服务器赛季竞争池排行"
end

function RemoteRankingProvider:GetSource()
    return self.source
end

return RemoteRankingProvider
