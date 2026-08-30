local RemoteCompanySession = {}
RemoteCompanySession.__index = RemoteCompanySession

local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")

-- 心跳保活：挂机时连接上没有任何应用层流量，WebSocket 空闲连接会被网关超时切断
-- （观测为连接 ready 约 3 分钟后必断）。客户端定期 PING、服务器回 PONG 保持双向活跃。
local HEARTBEAT_INTERVAL_SECONDS = 30
-- 连续 N 个周期未收到 PONG：连接已僵死（半开），主动断开交给大厅自动重连，
-- 避免玩家操作永远得不到响应。
local HEARTBEAT_MAX_PENDING = 3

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

-- 获取当前服务器连接。只信任 network:GetServerConnection() 返回的活跃连接；
-- 断线后缓存连接可能已被引擎释放（C++ 对象销毁），对其调用任何方法（如 IsConnected）
-- 都会访问已释放内存，触发 WASM 层 "function signature mismatch" 崩溃（挂机长跑断线后必现）。
-- 连接恢复后由 ServerReady 事件或轮询重试重新获取。
local function GetServerConnection()
    local connection = network:GetServerConnection()
    if connection then
        networkConnection_ = connection
        return connection
    end
    networkConnection_ = nil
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
    self.unknownRequests = {}
    self.stateListener = nil
    self.statusListener = nil
    self.resultQueries = {}
    self.lastRevision = -1
    self.serverUserId = nil
    self.sessionEpoch = nil
    self.lastKnownSessionEpoch = nil
    self.lastSnapshotSequence = 0
    self.snapshotChunks = nil
    self.retiredSessionEpochs = {}
    self.retryElapsed = 0
    self.elapsed = 0
    self.retryPending = false
    self.heartbeatElapsed = 0
    self.pendingPings = 0
    self.replaced = false
    self.transportState = "idle"
    self.transportGeneration = 0
    self.eventNode = nil
    self.eventHost = nil
    self.profile = nil
    self.started = false
    return self
end

function RemoteCompanySession:SetStateListener(listener)
    self.stateListener = listener
end

function RemoteCompanySession:SetStatusListener(listener)
    self.statusListener = listener
end

function RemoteCompanySession:NotifyStatus(status, message)
    if self.statusListener then self.statusListener(status, message) end
end

function RemoteCompanySession:SendReady()
    -- 注意：ServerDisconnected 后 transportState 为 "closed"，但不能在此挡掉——
    -- 否则断线后 retryPending 的轮询重试全部失效，客户端将永久停留在断线状态。
    if self.replaced or not self.started or self.transportState == "stopped" then return false end
    self.transportState = "connecting"
    local connection = GetServerConnection()
    self.connection = connection
    if not connection then
        self.retryPending = true
        self:NotifyStatus("unavailable", "尚未连接经营服务器，将自动重试。")
        return false
    end
    connection.scene = self.scene
    local eventData = VariantMap()
    eventData["ProtocolVersion"] = Variant(CompanyProtocol.VERSION)
    -- 重连凭据：带上本地最后记住的会话纪元。服务端据此识别"被顶号的旧设备重连"
    -- （凭据已过期）并拒绝，避免旧设备反过来顶掉当前权威设备。
    eventData["SessionEpoch"] = Variant(self.sessionEpoch or self.lastKnownSessionEpoch or "")
    eventData["Profile"] = Variant(cjson.encode(CompanyProtocol.SanitizeProfile(self.profile)))
    connection:SendRemoteEvent(CompanyProtocol.EVENTS.CLIENT_READY, true, eventData)
    self.retryPending = false
    self.transportState = "ready"
    self:NotifyStatus("connecting", "正在同步服务器权威经营状态。")
    return true
end

function RemoteCompanySession:Start(profile)
    if self.started then return self:IsReady() end
    self.started = true
    self.profile = profile
    self.eventNode = Node()
    self.eventHost = self.eventNode:CreateScriptObject("LuaScriptObject")
    CompanyProtocol.RegisterClientEvents()
    self.eventHost:SubscribeToEvent(CompanyProtocol.EVENTS.COMMAND_RESPONSE, function(_, _, eventData)
        if self.started then self:HandleCommandResponse(eventData) end
    end)
    self.eventHost:SubscribeToEvent(CompanyProtocol.EVENTS.STATE_SNAPSHOT, function(_, _, eventData)
        if self.started then self:HandleStateSnapshot(eventData) end
    end)
    self.eventHost:SubscribeToEvent(CompanyProtocol.EVENTS.STATE_SNAPSHOT_CHUNK, function(_, _, eventData)
        if self.started then self:HandleStateSnapshotChunk(eventData) end
    end)
    self.eventHost:SubscribeToEvent(CompanyProtocol.EVENTS.SESSION_REPLACED, function(_, _, eventData)
        if self.started then self:HandleSessionReplaced(eventData) end
    end)
    self.eventHost:SubscribeToEvent(CompanyProtocol.EVENTS.SAVE_STATUS, function(_, _, eventData)
        if not self.started then return end
        local encoded = eventData:GetString("Payload")
        local decoded, payload = pcall(cjson.decode, encoded)
        if decoded and type(payload) == "table" then
            if payload.ok == true then
                self:NotifyStatus("save_ok", payload.message or "经营进度已保存。")
            else
                self:NotifyStatus("save_failed", payload.message or "云存档暂时保存失败，将自动重试。")
            end
        end
    end)
    self.eventHost:SubscribeToEvent(CompanyProtocol.EVENTS.HEARTBEAT_PONG, function()
        if not self.started then return end
        self.pendingPings = 0
    end)
    self.eventHost:SubscribeToEvent("ServerDisconnected", function()
        if not self.started then return end
        local wasEstablished = self.ready or self.serverUserId ~= nil or self.sessionEpoch ~= nil
        self.transportGeneration = self.transportGeneration + 1
        self.transportState = "closed"
        self.connection = nil
        self.ready = false
        print("[NETWORK] ServerDisconnected replaced=" .. tostring(self.replaced)
            .. " established=" .. tostring(wasEstablished)
            .. " userId=" .. tostring(self.serverUserId))
        if self.sessionEpoch then
            self.lastKnownSessionEpoch = self.sessionEpoch
            self.retiredSessionEpochs[self.sessionEpoch] = true
        end
        self.sessionEpoch = nil
        self.lastSnapshotSequence = 0
        self.lastRevision = -1
        self.snapshotChunks = nil
        if self.replaced then
            self:NotifyStatus("replaced", "该账号已在其他设备登录，当前会话已退出。")
            return
        end
        self.retryPending = true
        for requestId, callback in pairs(self.pending) do
            self.unknownRequests[requestId] = { callback = callback }
            if callback then
                callback(false, "连接中断，命令结果未知，请重新同步结果。", {
                    requestId = requestId,
                    unknown = true,
                    resultKnown = false,
                })
            end
        end
        self.pending = {}
        self:NotifyStatus("disconnected", "与经营服务器的连接已断开，命令结果待重新确认。")
    end)
    self.eventHost:SubscribeToEvent("ServerReady", function()
        if self.started then self:SendReady() end
    end)
    self.eventHost:SubscribeToEvent("Update", function(_, _, eventData)
        if not self.started then return end
        local ok, err = pcall(function()
            local delta = eventData:GetFloat("TimeStep")
            self.elapsed = self.elapsed + delta
            if not self.ready and (self.retryPending or not self.connection) then
                self.retryElapsed = self.retryElapsed + delta
                if self.retryElapsed >= 2 then
                    self.retryElapsed = 0
                    self:SendReady()
                end
            end
            if self.ready then
                self.heartbeatElapsed = self.heartbeatElapsed + delta
                if self.heartbeatElapsed >= HEARTBEAT_INTERVAL_SECONDS then
                    self.heartbeatElapsed = 0
                    self:SendHeartbeat()
                end
            else
                -- 未就绪/断线期间重置心跳状态，避免重连后残留旧计数。
                self.heartbeatElapsed = 0
                self.pendingPings = 0
            end
        end)
        if not ok then
            print("[NETWORK] 连接维护回调异常：" .. tostring(err))
        end
    end)

    self.scene = GetNetworkScene()
    return self:SendReady()
end

--- 心跳保活：定期向服务器发送 PING（服务器立即回 PONG）。
-- 连续 HEARTBEAT_MAX_PENDING 个周期都未收到任何 PONG，则判定连接已僵死（半开），
-- 主动断开交给大厅自动重连，避免玩家操作永远得不到响应。
function RemoteCompanySession:SendHeartbeat()
    local connection = GetServerConnection()
    if not connection then return end
    self.pendingPings = self.pendingPings + 1
    if self.pendingPings > HEARTBEAT_MAX_PENDING then
        print("[NETWORK] 心跳连续 " .. tostring(self.pendingPings)
            .. " 个周期无响应，判定连接僵死，主动断开以触发自动重连。")
        self.pendingPings = 0
        connection:Disconnect(0)
        return
    end
    local eventData = VariantMap()
    eventData["ClientTime"] = Variant(os.time())
    connection:SendRemoteEvent(CompanyProtocol.EVENTS.HEARTBEAT_PING, true, eventData)
end

function RemoteCompanySession:Stop()
    self.transportGeneration = self.transportGeneration + 1
    self.transportState = "stopped"
    self.started = false
    self.ready = false
    self.retryPending = false
    self.connection = nil
    self.snapshotChunks = nil
    for requestId, callback in pairs(self.pending) do
        if callback then callback(false, "经营会话已停止。", { requestId = requestId }) end
    end
    self.pending = {}
    self.unknownRequests = {}
    if self.eventHost then
        self.eventHost:UnsubscribeFromAllEvents()
    end
    if self.eventNode then
        self.eventNode:Dispose()
    end
    self.eventHost = nil
    self.eventNode = nil
    self.resultQueries = {}
    self.stateListener = nil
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
    local connection = GetServerConnection()
    if not connection or not self.ready then return false, "经营服务器尚未就绪。" end
    self.connection = connection
    if not CompanyProtocol.IsRemoteCommandAllowed(command) then return false, "该经营命令不可在线提交。" end
    local args = { ... }
    if #args > 1 or (#args == 1 and type(args[1]) ~= "table") then
        return false, "在线经营命令必须使用表驱动参数。"
    end
    local payload, message = CompanyProtocol.PackCommand(command, args[1] or {})
    if not payload then return false, message end
    self.requestSequence = self.requestSequence + 1
    local requestId = self.requestPrefix .. "-" .. tostring(self.requestSequence)
    if not CompanyProtocol.IsValidRequestId(requestId) then
        return false, "命令请求编号无效。"
    end
    self.pending[requestId] = callback
    payload.requestId = requestId
    local eventData = VariantMap()
    eventData["Request"] = Variant(cjson.encode(payload))
    connection:SendRemoteEvent(CompanyProtocol.EVENTS.COMMAND_REQUEST, true, eventData)
    return true, "命令已提交。"
end

--- 手动存档：请求服务器立即持久化当前经营进度（结果通过 SAVE_STATUS 回执）
function RemoteCompanySession:RequestManualSave()
    local connection = GetServerConnection()
    if self.replaced or not connection or not self.ready then
        return false, "经营服务器尚未就绪，无法手动保存。"
    end
    self.connection = connection
    local eventData = VariantMap()
    eventData["RequestedAt"] = Variant(os.time())
    connection:SendRemoteEvent(CompanyProtocol.EVENTS.SAVE_REQUEST, true, eventData)
    return true, nil
end

function RemoteCompanySession:QueryCommandResult(requestId, callback)
    if not CompanyProtocol.IsValidRequestId(requestId) then return false end
    local connection = GetServerConnection()
    if self.replaced or not connection or not self.ready then return false end
    self.connection = connection
    if callback then
        self.resultQueries[requestId] = callback
    end
    local eventData = VariantMap()
    eventData["RequestId"] = Variant(requestId)
    connection:SendRemoteEvent(CompanyProtocol.EVENTS.COMMAND_RESULT_QUERY, true, eventData)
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
    local queryCallback = self.resultQueries[requestId]
    if queryCallback then
        self.resultQueries[requestId] = nil
        queryCallback(response)
        return
    end
    local unknown = self.unknownRequests[requestId]
    if unknown and response.query == true and response.resultKnown == false then
        if unknown.callback then
            unknown.callback(false, response.message or "命令结果未知。", {
                requestId = requestId,
                unknown = true,
                resultKnown = false,
            })
        end
        return
    end
    local callback = self.pending[requestId]
    self.pending[requestId] = nil
    self.unknownRequests[requestId] = nil
    if callback then
        callback(response.ok == true, response.message or "", response)
    elseif response.ok == false then
        -- 命令响应已提前返回（成功），但服务器后续持久化失败并回滚：
        -- 通知会话层纠正 UI（飘字提示 + 重建页面），随后到达的回滚快照会恢复权威状态。
        self:NotifyStatus("command_rejected", response.message or "命令执行失败。")
    end
end

function RemoteCompanySession:QueryUnknownCommands(callback)
    if not callback or not self:IsReady() then return false end
    local sent = false
    for requestId, entry in pairs(self.unknownRequests) do
        if self:QueryCommandResult(requestId, function(response)
            if response.resultKnown == true then
                self.unknownRequests[requestId] = nil
                if entry.callback then
                    entry.callback(response.ok == true, response.message or "", response)
                end
            else
                if entry.callback then
                    entry.callback(false, response.message or "命令结果未知。", {
                        requestId = requestId,
                        unknown = true,
                        resultKnown = false,
                    })
                end
            end
            callback(requestId, response)
        end) then
            sent = true
        end
    end
    return sent
end

function RemoteCompanySession:HandleStateSnapshot(eventData)
    local encoded = eventData:GetString("Snapshot")
    local ok, snapshot = pcall(cjson.decode, encoded)
    if not ok or type(snapshot) ~= "table" then return end
    self:HandleStateSnapshotDecoded(snapshot)
end

--- 分片快照重组：服务端把超大快照拆成多条 Chunk 事件（同一条 TCP 连接内按序到达），
-- 收齐后拼回完整 JSON 再走统一的快照处理流程。
function RemoteCompanySession:HandleStateSnapshotChunk(eventData)
    local index = tonumber(eventData:GetInt("ChunkIndex")) or 0
    local total = tonumber(eventData:GetInt("ChunkTotal")) or 0
    local data = eventData:GetString("ChunkData")
    if index <= 0 or total <= 0 or not data or index > total then return end
    if index == 1 then
        self.snapshotChunks = { parts = {}, received = 0, total = total }
    end
    local buffer = self.snapshotChunks
    if not buffer or buffer.total ~= total then
        buffer = { parts = {}, received = 0, total = total }
        self.snapshotChunks = buffer
    end
    if not buffer.parts[index] then
        buffer.parts[index] = data
        buffer.received = buffer.received + 1
    end
    if buffer.received >= buffer.total and buffer.parts[buffer.total] then
        local encoded = table.concat(buffer.parts)
        self.snapshotChunks = nil
        local ok, snapshot = pcall(cjson.decode, encoded)
        if not ok or type(snapshot) ~= "table" then
            print("[NETWORK] 状态快照分片解析失败")
            return
        end
        self:HandleStateSnapshotDecoded(snapshot)
    end
end

function RemoteCompanySession:HandleStateSnapshotDecoded(snapshot)
    if type(snapshot.state) ~= "table" then return end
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
        self.snapshotChunks = nil
    end
    if snapshotSequence <= self.lastSnapshotSequence or revision < self.lastRevision then return end
    self.serverUserId = tostring(snapshot.userId)
    self.lastRevision = revision
    self.lastSnapshotSequence = snapshotSequence
    self.ready = true
    self.retryPending = false
    self:NotifyStatus("ready", "服务器权威经营状态已同步。")
    if self.stateListener then
        local okL, errL = pcall(self.stateListener, snapshot)
        if not okL then
            print("[NETWORK] 状态快照处理失败：" .. tostring(errL))
        end
    end
    self:QueryUnknownCommands(function() end)
end

function RemoteCompanySession:HandleTransportDisconnected(eventData)
    print("[NETWORK] transport disconnected")
end

--- 平台层顶号通知（引擎 DuplicateLogin 等）触发的 replaced 终态：
--- 与应用层 Notice 路径不同，此路径下没有服务端 replacementToken 可 Ack，
--- 只需停止一切重试与心跳，避免 Lua 层与引擎层自动重连机制互相竞争底层连接。
function RemoteCompanySession:MarkReplacedByPlatform(message)
    if self.replaced then return end
    print("[NETWORK] 平台顶号通知：进入 replaced 终态，停止重试与心跳。")
    self.replaced = true
    self.retryPending = false
    self.connection = nil
    self.ready = false
    if self.sessionEpoch then
        self.retiredSessionEpochs[self.sessionEpoch] = true
    end
    self.sessionEpoch = nil
    for requestId, callback in pairs(self.pending) do
        if callback then callback(false, message, { requestId = requestId, replaced = true }) end
    end
    self.pending = {}
    self:NotifyStatus("replaced", message)
end

function RemoteCompanySession:EnterReplacedState(message)
    if self.replaced then return end
    print("[NETWORK] EnterReplacedState：" .. tostring(message))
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
    self.snapshotChunks = nil
    for requestId, callback in pairs(self.pending) do
        if callback then callback(false, message, { requestId = requestId, replaced = true }) end
    end
    self.pending = {}
    self:NotifyStatus("replaced", message)
end

function RemoteCompanySession:SendReplacementAck(token)
    if type(token) ~= "string" or token == "" then return false end
    local connection = GetServerConnection()
    if not connection then return false end
    local eventData = VariantMap()
    eventData["ReplacementToken"] = Variant(token)
    connection:SendRemoteEvent(CompanyProtocol.EVENTS.SESSION_REPLACED_ACK, true, eventData)
    return true
end

function RemoteCompanySession:HandleSessionReplaced(eventData)
    local message = "该账号已在其他设备登录，当前会话已退出。"
    local replacementToken = ""
    local encoded = eventData:GetString("Notice")
    local ok, notice = pcall(cjson.decode, encoded)
    if ok and type(notice) == "table" then
        if type(notice.message) == "string" and notice.message ~= "" then
            message = notice.message
        end
        if type(notice.replacementToken) == "string" then
            replacementToken = notice.replacementToken
        end
    end
    if replacementToken ~= "" then
        self:SendReplacementAck(replacementToken)
    end
    self:EnterReplacedState(message)
end

return RemoteCompanySession
