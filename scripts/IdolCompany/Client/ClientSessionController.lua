local ClientSessionController = {}
ClientSessionController.__index = ClientSessionController

function ClientSessionController.New(deps)
    local self = setmetatable({}, ClientSessionController)
    self.deps = deps
    self.session = nil
    self.rankingProvider = nil
    return self
end

function ClientSessionController:GetSession()
    return self.session
end

function ClientSessionController:GetRankingProvider()
    return self.rankingProvider
end

function ClientSessionController:IsOnline()
    return self.session and self.session:IsOnline() == true
end

function ClientSessionController:CanExecute(command)
    return self.session and self.session:CanExecute(command) or false
end

function ClientSessionController:Start(profile)
    if self.session then return end
    local deps = self.deps
    if deps.IsOnlineMode() and not profile then return end

    if not deps.IsOnlineMode() then
        self.session = deps.CreateLocalSession(deps.GetSimulation())
        self.rankingProvider = self.session:GetRankingProvider()
        self.session:Start(profile)
        return
    end

    self.session = deps.CreateRemoteSession()
    self.rankingProvider = self.session:GetRankingProvider()
    self.session:SetStateListener(function(snapshot)
        local simulation = deps.GetSimulation()
        local ok, message = simulation:ImportSaveData(snapshot.state)
        if not ok then
            print("[NETWORK] 权威状态导入失败：" .. tostring(message))
            deps.SetNotice("服务器经营状态不可用，请重新开始游戏。")
            return
        end
        deps.SetServerTimeBase(snapshot.serverTime, simulation.state and simulation.state.now or nil)
        if type(snapshot.profile) == "table" then
            deps.SetPlayerProfile(snapshot.profile)
            simulation:SetPlayerProfile(snapshot.profile)
            deps.SyncOfficeManager(snapshot.profile)
        end
        deps.MarkSaveClean()
        print("[NETWORK] 服务器经营状态已同步，版本 " .. tostring(snapshot.revision or 0)
            .. "，竞争池 " .. tostring(snapshot.competitionPoolId or "未分配") .. "。")
        if deps.ShouldRebuildPage() then deps.BuildUI() else deps.RefreshLiveTexts() end
    end)
    self.session:SetRankingListener(function()
        -- 活动页不因排行榜心跳整页刷新。
    end)
    self.session:SetStatusListener(function(status, message)
        print("[NETWORK] " .. status .. "：" .. message)
        if status == "disconnected" or status == "unavailable" or status == "replaced" then
            deps.SetNotice(message)
        elseif status == "command_rejected" then
            deps.SetNotice(message)
            deps.BuildUI()
        end
    end)
    self.session:Start(profile)
end

function ClientSessionController:Save(manual)
    if not self.session then return false end
    local ok, message = self.session:Save(manual)
    if message and message ~= "" and manual then self.deps.SetNotice(message) end
    if ok then
        self.deps.MarkSaveClean()
        print("[SAVE] 经营进度已保存（" .. self.session:GetSource() .. "）。")
    end
    return ok
end

function ClientSessionController:LoadOrBootstrap()
    if not self.session then return false end
    if self.session:IsOnline() then return true end
    local ok, message = self.session:LoadOrBootstrap()
    print("[SAVE] " .. tostring(message))
    if not ok then self.deps.MarkSaveDirty() end
    return ok
end

function ClientSessionController:Execute(command, payload, onCompleted)
    local deps = self.deps
    if not self.session then
        local message = "经营会话尚未初始化。"
        if onCompleted then onCompleted(false, message) end
        return false, message
    end
    local ok, message, result = self.session:Execute(command, payload or {}, onCompleted)
    if ok and command == "ExpandPracticeRoom" and result and result.id then
        deps.SetSelectedPracticeRoom(result.id)
    end
    if command ~= "ResolveReleaseAlbum" or not ok then deps.SetNotice(message) end
    if not self.session:IsOnline() then
        deps.MarkSaveDirty()
        if command ~= "ResolveReleaseAlbum" and not deps.HasActiveModal() then
            deps.BuildUI()
        elseif not ok then
            print("[CMD] " .. tostring(command) .. " 失败：" .. tostring(message))
        end
    end
    return ok, message, result
end

function ClientSessionController:IsSaveDirty()
    return self.session and self.session.saveDirty == true or false
end

function ClientSessionController:Update(rawDelta)
    if not self.session then return math.max(0, tonumber(rawDelta) or 0), false, false end
    return self.session:Update(rawDelta)
end

function ClientSessionController:Stop()
    if not self.session then return end
    if self.session.Save then self.session:Save(false) end
    self.session:Stop()
    self.session = nil
    self.rankingProvider = nil
end

return ClientSessionController
