local ClientSessionController = {}
ClientSessionController.__index = ClientSessionController

function ClientSessionController.New(deps)
    local self = setmetatable({}, ClientSessionController)
    self.deps = deps
    self.session = nil
    self.rankingProvider = nil
    self.accessBlocked = false
    self.blockedMessage = nil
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
    if self.accessBlocked then return false end
    return self.session and self.session:CanExecute(command) or false
end

function ClientSessionController:Start(profile)
    if self.session then return end
    local deps = self.deps
    -- 纯服务器模式：经营会话只能基于服务器权威状态，等待玩家档案就绪后启动
    if not profile then return end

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
        print("[NETWORK] 服务器经营状态已同步，版本 " .. tostring(snapshot.revision or 0)
            .. "，竞争池 " .. tostring(snapshot.competitionPoolId or "未分配") .. "。")
        local okBuild, errBuild = pcall(function()
            if deps.ShouldRebuildPage() then deps.BuildUI() else deps.RefreshLiveTexts() end
        end)
        if not okBuild then
            print("[NETWORK] 快照后刷新界面失败：" .. tostring(errBuild))
        end
    end)
    self.session:SetRankingListener(function()
        -- 活动页不因排行榜心跳整页刷新。
    end)
    self.session:SetStatusListener(function(status, message)
        print("[NETWORK] " .. status .. "：" .. message)
        if status == "replaced" then
            self.accessBlocked = true
            self.blockedMessage = message
            if deps.ClearNotice then deps.ClearNotice() end
            deps.ShowSessionReplaced(message)
        elseif status == "disconnected" and not self.accessBlocked then
            deps.SetNotice(message)
        elseif status == "command_rejected" then
            deps.SetNotice(message)
            deps.BuildUI()
        elseif status == "save_ok" then
            -- 手动存档成功回执
            deps.SetNotice(message, "success")
        elseif status == "save_failed" then
            -- 云存档保存失败（手动存档回执 / autosave 兜底失败）：仅提示，不打断当前操作
            deps.SetNotice(message)
        end
    end)
    self.session:Start(profile)
end

function ClientSessionController:Save(manual)
    if not self.session then return false end
    local ok, message = self.session:Save(manual)
    if message and message ~= "" and manual then self.deps.SetNotice(message) end
    return ok
end

function ClientSessionController:LoadOrBootstrap()
    if not self.session then return false end
    local ok, message = self.session:LoadOrBootstrap()
    if message and message ~= "" then print("[SAVE] " .. tostring(message)) end
    return ok
end

function ClientSessionController:Execute(command, payload, onCompleted)
    local deps = self.deps
    if self.accessBlocked then
        local message = self.blockedMessage or "该账号已在其他设备登录，当前会话已退出。"
        if onCompleted then onCompleted(false, message) end
        return false, message
    end
    if not self.session then
        local message = "经营会话尚未初始化。"
        if onCompleted then onCompleted(false, message) end
        return false, message
    end
    local ok, message, result = self.session:Execute(command, payload or {}, onCompleted)
    if ok and command == "ExpandPracticeRoom" and result and result.id then
        deps.SetSelectedPracticeRoom(result.id)
    elseif ok and command == "ExpandLoungeRoom" and result and result.id then
        deps.SetSelectedLoungeRoom(result.id)
    end
    -- 装饰/招聘命令成功时不弹全局提示（装修模式内已即时反馈、招聘由弹窗回调统一提示）；
    -- 发现词条同样由弹窗回调统一弹出具体获得的词条，避免再叠一条笼统的「已产出」。
    -- 失败仍照常提示。
    local silentSuccess = ok and (command == "PlaceDecor" or command == "RemoveDecor" or command == "HireStaff" or command == "ProduceDailyTag")
    -- 联网模式下命令提交成功的同步消息只是占位（「命令已提交。」），
    -- 真实结果由服务端快照/异步回调反馈，避免每个操作都飘一次冗余提示。
    local onlineSubmit = ok and self.session:IsOnline() == true
    if command ~= "ResolveReleaseAlbum" or not ok then
        if not silentSuccess and not onlineSubmit then deps.SetNotice(message) end
    end
    if not ok then
        print("[CMD] " .. tostring(command) .. " 失败：" .. tostring(message))
    end
    return ok, message, result
end

function ClientSessionController:Update(rawDelta)
    if not self.session then return math.max(0, tonumber(rawDelta) or 0), false, false end
    return self.session:Update(rawDelta)
end

function ClientSessionController:Stop()
    if not self.session then return end
    self.session:Stop()
    self.session = nil
    self.rankingProvider = nil
end

return ClientSessionController
