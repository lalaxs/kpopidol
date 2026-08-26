local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")
local RemoteCompanySession = require("IdolCompany.Net.RemoteCompanySession")
local RemoteCommandGateway = require("IdolCompany.Net.RemoteCommandGateway")
local RemoteRankingProvider = require("IdolCompany.Net.RemoteRankingProvider")

local RemoteCompanySessionAdapter = {}
RemoteCompanySessionAdapter.__index = RemoteCompanySessionAdapter

function RemoteCompanySessionAdapter.New()
    local self = setmetatable({}, RemoteCompanySessionAdapter)
    self.transport = RemoteCompanySession.New()
    self.gateway = nil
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
    local message = "经营服务器尚未就绪，请等待连接恢复。"
    if onCompleted then onCompleted(false, message) end
    return false, message
end

function RemoteCompanySessionAdapter:QueryUnknownCommands(callback)
    if not self.transport then return false end
    return self.transport:QueryUnknownCommands(callback)
end

function RemoteCompanySessionAdapter:Update(rawDelta)
    return math.max(0, tonumber(rawDelta) or 0), false, false
end

--- 手动存档：请求服务器立即持久化当前经营进度。
--- 结果通过 SAVE_STATUS 异步回执（save_ok / save_failed），由 statusListener 提示玩家。
function RemoteCompanySessionAdapter:Save(manual)
    if not self.transport then return false, "经营会话尚未初始化。" end
    if not self.transport:IsReady() then
        return false, "经营服务器尚未就绪，无法手动保存。"
    end
    local ok, message = self.transport:RequestManualSave()
    if not ok then
        return false, message or "经营服务器尚未就绪，无法手动保存。"
    end
    return true, nil
end

function RemoteCompanySessionAdapter:LoadOrBootstrap()
    return true, "等待服务器权威经营状态同步。"
end

function RemoteCompanySessionAdapter:PeekLocalSave()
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
