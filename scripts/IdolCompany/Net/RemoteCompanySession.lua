local RemoteCompanySession = {}
RemoteCompanySession.__index = RemoteCompanySession

local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")

-- 网络同步媒介场景与连接：生命周期必须与底层连接一致，用模块级强引用保活。
-- connection.scene 是弱引用，Stop() 时 Dispose 场景会让引擎在后续帧更新中判定连接失效并断开，
-- 之后 network:GetServerConnection() 恒为 nil，而 ServerReady 事件只在后台匹配成功时触发一次，
-- 轮询重试也无法恢复连接（清除存档后重新创建游戏即会复现）。
local networkScene_ = nil
local networkConnection_ = nil

local function GetNetworkScene()
    if not networkScene_ then
        networkScene_ = Scene()
    end
    return networkScene_
end

-- 模块级强引用服务器连接：会话 Stop()/重建期间保活连接对象，
-- 即使 network:GetServerConnection() 短暂返回 nil，只要底层连接仍存活就能继续复用握手。
local function GetServerConnection()
    local connection = network:GetServerConnection()
    if connection then
        networkConnection_ = connection
        return connection
    end
    local cached = networkConnection_
    if cached and cached:IsConnected() then
        return cached
    end
    return nil
end

function RemoteCompanySession.New()
    local self = setmetatable({}, RemoteCompanySession)
    self.connection = nil
    self.scene = nil
    self.ready = false
    self.requestSequence = 0
    self.requestPrefix = tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999))
    self.pending = {}
    self.stateListener = nil
    self.leaderboardListener = nil
    self.statusListener = nil
    self.lastRevision = -1
    self.serverUserId = nil
    self.sessionEpoch = nil
    self.lastSnapshotSequence = 0
    self.retiredSessionEpochs = {}
    self.retryElapsed = 0
    self.elapsed = 0
    self.retryPending = false
    self.replaced = false
    self.profile = nil
    self.started = false
    return self
end

function RemoteCompanySession:SetStateListener(listener)
    self.stateListener = listener
end

function RemoteCompanySession:SetLeaderboardListener(listener)
    self.leaderboardListener = listener
end

function RemoteCompanySession:SetStatusListener(listener)
    self.statusListener = listener
end

function RemoteCompanySession:NotifyStatus(status, message)
    if self.statusListener then self.statusListener(status, message) end
end

function RemoteCompanySession:SendReady()
    if self.replaced then return false end
    self.connection = GetServerConnection()
    if not self.connection then
        self.retryPending = true
        self:NotifyStatus("unavailable", "尚未连接经营服务器，将自动重试。")
        return false
    end
    self.connection.scene = self.scene
    local eventData = VariantMap()
    eventData["ProtocolVersion"] = Variant(CompanyProtocol.VERSION)
    eventData["Profile"] = Variant(cjson.encode(CompanyProtocol.SanitizeProfile(self.profile)))
    self.connection:SendRemoteEvent(CompanyProtocol.EVENTS.CLIENT_READY, true, eventData)
    self.retryPending = false
    self:NotifyStatus("connecting", "正在同步服务器权威经营状态。")
    return true
end

function RemoteCompanySession:Start(profile)
    if self.started then return self:IsReady() end
    self.started = true
    self.profile = profile
    CompanyProtocol.RegisterClientEvents()
    SubscribeToEvent(CompanyProtocol.EVENTS.COMMAND_RESPONSE, function(_, eventData)
        if self.started then self:HandleCommandResponse(eventData) end
    end)
    SubscribeToEvent(CompanyProtocol.EVENTS.STATE_SNAPSHOT, function(_, eventData)
        if self.started then self:HandleStateSnapshot(eventData) end
    end)
    SubscribeToEvent(CompanyProtocol.EVENTS.LEADERBOARD_RESPONSE, function(_, eventData)
        if self.started then self:HandleLeaderboardResponse(eventData) end
    end)
    SubscribeToEvent(CompanyProtocol.EVENTS.SESSION_REPLACED, function(_, eventData)
        if self.started then self:HandleSessionReplaced(eventData) end
    end)
    SubscribeToEvent("ServerDisconnected", function()
        if not self.started then return end
        self.connection = nil
        self.ready = false
        if self.sessionEpoch then
            self.retiredSessionEpochs[self.sessionEpoch] = true
        end
        self.sessionEpoch = nil
        self.lastSnapshotSequence = 0
        self.lastRevision = -1
        if self.replaced then
            self:NotifyStatus("replaced", "该账号已在其他设备登录，当前会话已退出。")
            return
        end
        self.retryPending = true
        for requestId, callback in pairs(self.pending) do
            if callback then callback(false, "连接中断，命令结果未知，请等待状态恢复。", { requestId = requestId }) end
        end
        self.pending = {}
        self:NotifyStatus("disconnected", "与经营服务器的连接已断开，正在等待重连。")
    end)
    SubscribeToEvent("ServerReady", function()
        if self.started then self:SendReady() end
    end)
    SubscribeToEvent("Update", function(_, eventData)
        if not self.started then return end
        local delta = eventData:GetFloat("TimeStep")
        self.elapsed = self.elapsed + delta
        if not self.ready and (self.retryPending or not self.connection) then
            self.retryElapsed = self.retryElapsed + delta
            if self.retryElapsed >= 2 then
                self.retryElapsed = 0
                self:SendReady()
            end
        end
    end)

    self.scene = GetNetworkScene()
    return self:SendReady()
end

function RemoteCompanySession:Stop()
    self.started = false
    self.ready = false
    self.retryPending = false
    self.connection = nil
    for requestId, callback in pairs(self.pending) do
        if callback then callback(false, "经营会话已停止。", { requestId = requestId }) end
    end
    self.pending = {}
    self.stateListener = nil
    self.leaderboardListener = nil
    self.statusListener = nil
    -- 网络同步场景由模块共享、与连接同生命周期，不能 Dispose，否则会断开底层连接。
    self.scene = nil
end

function RemoteCompanySession:GetElapsed()
    return self.elapsed
end

function RemoteCompanySession:IsReady()
    return not self.replaced and self.ready and self.connection ~= nil
end

function RemoteCompanySession:Execute(command, callback, ...)
    if self.replaced then return false, "该账号已在其他设备登录，当前会话已退出。" end
    if not self:IsReady() then return false, "经营服务器尚未就绪。" end
    if not CompanyProtocol.IsRemoteCommandAllowed(command) then return false, "该经营命令不可在线提交。" end
    local args = { ... }
    if #args > 1 or (#args == 1 and type(args[1]) ~= "table") then
        return false, "在线经营命令必须使用表驱动参数。"
    end
    local payload, message = CompanyProtocol.PackCommand(command, args[1] or {})
    if not payload then return false, message end
    self.requestSequence = self.requestSequence + 1
    local requestId = self.requestPrefix .. "-" .. tostring(self.requestSequence)
    self.pending[requestId] = callback
    payload.requestId = requestId
    local eventData = VariantMap()
    eventData["Request"] = Variant(cjson.encode(payload))
    self.connection:SendRemoteEvent(CompanyProtocol.EVENTS.COMMAND_REQUEST, true, eventData)
    return true, "命令已提交。"
end

function RemoteCompanySession:RequestLeaderboard()
    if not self:IsReady() then return false end
    local eventData = VariantMap()
    eventData["SeasonId"] = Variant(CompanyProtocol.SEASON_ID)
    self.connection:SendRemoteEvent(CompanyProtocol.EVENTS.LEADERBOARD_REQUEST, true, eventData)
    return true
end

function RemoteCompanySession:HandleCommandResponse(eventData)
    local encoded = eventData:GetString("Response")
    local ok, response = pcall(cjson.decode, encoded)
    if not ok or type(response) ~= "table" then return end
    if response.requestId == "bootstrap" and response.retryable == true then
        self.retryPending = true
        return
    end
    local requestId = tostring(response.requestId or "")
    local callback = self.pending[requestId]
    self.pending[requestId] = nil
    if callback then callback(response.ok == true, response.message or "", response) end
end

function RemoteCompanySession:HandleStateSnapshot(eventData)
    local encoded = eventData:GetString("Snapshot")
    local ok, snapshot = pcall(cjson.decode, encoded)
    if not ok or type(snapshot) ~= "table" or type(snapshot.state) ~= "table" then return end
    if snapshot.protocolVersion ~= CompanyProtocol.VERSION or snapshot.seasonId ~= CompanyProtocol.SEASON_ID then return end
    local revision = tonumber(snapshot.revision)
    local sessionEpoch = tostring(snapshot.sessionEpoch or "")
    local snapshotSequence = tonumber(snapshot.snapshotSequence)
    if not revision or sessionEpoch == "" or not snapshotSequence then return end
    if self.retiredSessionEpochs[sessionEpoch] then return end
    if self.serverUserId and tostring(snapshot.userId) ~= self.serverUserId then return end
    if self.sessionEpoch ~= sessionEpoch then
        if self.sessionEpoch then self.retiredSessionEpochs[self.sessionEpoch] = true end
        self.sessionEpoch = sessionEpoch
        self.lastSnapshotSequence = 0
        self.lastRevision = -1
    end
    if snapshotSequence <= self.lastSnapshotSequence or revision < self.lastRevision then return end
    self.serverUserId = tostring(snapshot.userId)
    self.lastRevision = revision
    self.lastSnapshotSequence = snapshotSequence
    self.ready = true
    self.retryPending = false
    self:NotifyStatus("ready", "服务器权威经营状态已同步。")
    if self.stateListener then self.stateListener(snapshot) end
end

function RemoteCompanySession:HandleSessionReplaced(eventData)
    local message = "该账号已在其他设备登录，当前会话已退出。"
    local encoded = eventData:GetString("Notice")
    local ok, notice = pcall(cjson.decode, encoded)
    if ok and type(notice) == "table" and type(notice.message) == "string" and notice.message ~= "" then
        message = notice.message
    end
    self.replaced = true
    self.connection = nil
    self.ready = false
    self.retryPending = false
    if self.sessionEpoch then
        self.retiredSessionEpochs[self.sessionEpoch] = true
    end
    self.sessionEpoch = nil
    self.lastSnapshotSequence = 0
    self.lastRevision = -1
    for requestId, callback in pairs(self.pending) do
        if callback then callback(false, message, { requestId = requestId, replaced = true }) end
    end
    self.pending = {}
    self:NotifyStatus("replaced", message)
end

function RemoteCompanySession:HandleLeaderboardResponse(eventData)
    local encoded = eventData:GetString("Leaderboard")
    local ok, leaderboard = pcall(cjson.decode, encoded)
    if ok and type(leaderboard) == "table" and self.leaderboardListener then
        self.leaderboardListener(leaderboard)
    end
end

return RemoteCompanySession
