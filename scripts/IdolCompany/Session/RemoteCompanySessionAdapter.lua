local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")
local RemoteCompanySession = require("IdolCompany.Net.RemoteCompanySession")
local RemoteCommandGateway = require("IdolCompany.Net.RemoteCommandGateway")
local RemoteRankingProvider = require("IdolCompany.Net.RemoteRankingProvider")

local RemoteCompanySessionAdapter = {}
RemoteCompanySessionAdapter.__index = RemoteCompanySessionAdapter

function RemoteCompanySessionAdapter.New(localSession)
    local self = setmetatable({}, RemoteCompanySessionAdapter)
    self.transport = RemoteCompanySession.New()
    self.gateway = nil
    self.localSession = localSession
    self.rankingProvider = RemoteRankingProvider.New(self.transport)
    self.stateListener = nil
    self.rankingListener = nil
    self.statusListener = nil
    self.started = false
    return self
end

function RemoteCompanySessionAdapter:GetSource()
    return "remote"
end

function RemoteCompanySessionAdapter:IsOnline()
    return self.transport ~= nil and self.transport:IsReady() == true
end

function RemoteCompanySessionAdapter:CanExecute(command)
    return CompanyProtocol.IsRemoteCommandAllowed(command)
end

function RemoteCompanySessionAdapter:SetStateListener(listener)
    self.stateListener = listener
end

function RemoteCompanySessionAdapter:SetRankingListener(listener)
    self.rankingListener = listener
end

function RemoteCompanySessionAdapter:SetStatusListener(listener)
    self.statusListener = listener
end

function RemoteCompanySessionAdapter:Start(profile)
    if self.started then return self.transport:IsReady() end
    self.started = true
    self.transport:SetStateListener(function(snapshot)
        self.rankingProvider:Invalidate()
        if self.stateListener then self.stateListener(snapshot) end
    end)
    self.transport:SetLeaderboardListener(function(leaderboard)
        self.rankingProvider:SetEntries(leaderboard.entries)
        if self.rankingListener then self.rankingListener(leaderboard) end
    end)
    self.transport:SetStatusListener(function(status, message)
        if self.statusListener then self.statusListener(status, message) end
    end)
    self.gateway = RemoteCommandGateway.New(self.transport, function(ok, message, response)
        if self.statusListener then self.statusListener(ok and "command_applied" or "command_rejected", message, response) end
    end)
    return self.transport:Start(profile)
end

function RemoteCompanySessionAdapter:Execute(command, payload, onCompleted)
    if self.transport and self.transport:IsReady() and self.gateway then
        if not self:CanExecute(command) then
            local message = "该经营命令不可在线提交。"
            if onCompleted then onCompleted(false, message) end
            return false, message
        end
        return self.gateway:Execute(command, payload or {}, onCompleted)
    end
    -- 联机未就绪时先走本地档，避免点确认无反馈；服务端快照会覆盖权威状态
    if self.localSession then
        print("[NETWORK] 经营服务器未就绪，先本地执行 " .. tostring(command))
        return self.localSession:Execute(command, payload or {}, onCompleted)
    end
    local message = "经营服务器尚未就绪，请稍后再试。"
    if onCompleted then onCompleted(false, message) end
    return false, message
end

function RemoteCompanySessionAdapter:Update(rawDelta)
    if self.localSession and not (self.transport and self.transport:IsReady()) then
        return self.localSession:Update(rawDelta)
    end
    return math.max(0, tonumber(rawDelta) or 0), false, false
end

function RemoteCompanySessionAdapter:Save(manual)
    if self.localSession and self.localSession.Save then
        return self.localSession:Save(manual)
    end
    return false, manual and "联网模式由服务器自动保存经营进度。" or ""
end

function RemoteCompanySessionAdapter:LoadOrBootstrap()
    if self.localSession and self.localSession.LoadOrBootstrap then
        return self.localSession:LoadOrBootstrap()
    end
    return false, "本地经营会话不可用。"
end

function RemoteCompanySessionAdapter:PeekLocalSave()
    if self.localSession and self.localSession.PeekSave then
        return self.localSession:PeekSave()
    end
    return nil
end

function RemoteCompanySessionAdapter:GetRankingProvider()
    return self.rankingProvider
end

function RemoteCompanySessionAdapter:Stop()
    self.started = false
    self.transport:Stop()
end

return RemoteCompanySessionAdapter
