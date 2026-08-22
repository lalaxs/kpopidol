local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")
local CompanyCommandGateway = require("IdolCompany.Net.CompanyCommandGateway")
local LocalClock = require("IdolCompany.Persistence.LocalClock")
local LocalCompanyRepository = require("IdolCompany.Persistence.LocalCompanyRepository")
local LocalRankingProvider = require("IdolCompany.Persistence.LocalRankingProvider")

local LocalCompanySession = {}
LocalCompanySession.__index = LocalCompanySession

function LocalCompanySession.New(simulation, profileStore, rankingOptions)
    local self = setmetatable({}, LocalCompanySession)
    self.simulation = simulation
    self.clock = LocalClock.New()
    self.repository = LocalCompanyRepository.New(profileStore)
    self.gateway = CompanyCommandGateway.New(simulation)
    self.rankingProvider = LocalRankingProvider.New(rankingOptions or {})
    self.saveDirty = false
    self.saveElapsed = 0
    self.saveInterval = 15
    self.saveFailStreak = 0
    return self
end

function LocalCompanySession:Start(profile)
    if profile then self:SetPlayerProfile(profile) end
    return true
end

function LocalCompanySession:GetSource()
    return "local"
end

function LocalCompanySession:IsOnline()
    return false
end

function LocalCompanySession:CanExecute(command)
    return CompanyProtocol.IsLocalCommandAllowed(command)
end

function LocalCompanySession:SetPlayerProfile(profile)
    self.simulation:SetPlayerProfile(profile)
end

function LocalCompanySession:PeekSave()
    return self.repository:Load()
end

function LocalCompanySession:LoadOrBootstrap()
    local data, errorCode = self.repository:Load()
    if not data then
        self.simulation:BootstrapNewGame({ debugSeed = false })
        self.simulation:MaybeDailyLogin()
        self.saveDirty = true
        return false, "未恢复经营存档：" .. tostring(errorCode) .. "，已创建正式新档。"
    end
    local ok, message = self.simulation:ImportSaveData(data)
    if ok then
        self.simulation:MaybeDailyLogin()
        local groups = self.simulation.GetGroups and self.simulation:GetGroups() or {}
        print(string.format("[SAVE] 本地经营档已恢复 groups=%d", #groups))
        return true, message
    end
    self.simulation:BootstrapNewGame({ debugSeed = false })
    self.simulation:MaybeDailyLogin()
    self.saveDirty = true
    return false, "经营存档恢复失败：" .. tostring(message) .. "，已重建正式新档。"
end

local IMMEDIATE_SAVE_COMMANDS = {
    CreateGroup = true,
    RenameGroup = true,
    SetGroupRoles = true,
    AddGroupMember = true,
    RemoveGroupMember = true,
    DisbandGroup = true,
}

function LocalCompanySession:Execute(command, payload, onCompleted)
    local ok, message, result = self.gateway:Execute(command, payload or {})
    if ok then
        self.saveDirty = true
        if IMMEDIATE_SAVE_COMMANDS[command] then
            self:Save(false)
        end
    end
    if onCompleted then onCompleted(ok, message, result) end
    return ok, message, result
end

function LocalCompanySession:Update(rawDelta)
    local delta = self.clock:Advance(rawDelta)
    local changed = self.simulation:Tick(delta)
    if changed then self.saveDirty = true end
    self.saveElapsed = self.saveElapsed + delta
    local saved = false
    if self.saveDirty and self.saveElapsed >= self.saveInterval then
        -- 无论成败都重置计时器：失败时若继续累加，saveDirty 保持 true，下一帧就会再次保存，
        -- 形成每帧重试热循环（存档文件被清除/损坏时每帧打开失败，刷爆引擎错误日志）。
        self.saveElapsed = 0
        saved = self:Save(false)
        if saved then
            self.saveFailStreak = 0
            self.saveInterval = 15
        else
            -- 连续失败按 15s→30s→60s…最长 10 分钟退避，避免反复打开存档文件刷错误
            self.saveFailStreak = (self.saveFailStreak or 0) + 1
            self.saveInterval = math.min(600, 15 * (2 ^ self.saveFailStreak))
        end
    end
    return delta, changed, saved
end

function LocalCompanySession:Save(manual)
    if not self.simulation:HasActiveSaveData() then
        return false, manual and "尚未产生可保存的经营进度。" or ""
    end
    local ok = self.repository:Save(self.simulation)
    if ok then
        self.saveDirty = false
        self.saveElapsed = 0
        local groups = self.simulation.GetGroups and self.simulation:GetGroups() or {}
        print(string.format("[SAVE] 本地经营档已写入 groups=%d", #groups))
        return true, manual and "经营进度已保存。" or ""
    end
    return false, manual and "经营进度保存失败。" or ""
end

function LocalCompanySession:GetRankingProvider()
    return self.rankingProvider
end

function LocalCompanySession:Stop()
    if self.saveDirty then
        self:Save(false)
    end
end

return LocalCompanySession
