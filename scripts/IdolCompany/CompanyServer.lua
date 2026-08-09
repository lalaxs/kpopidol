local CompanyServer = {}

local Simulation = require("IdolCompany.Simulation")
local CompanyProtocol = require("IdolCompany.CompanyProtocol")
local ServerCompanyRepository = require("IdolCompany.ServerCompanyRepository")

local scene_ = nil
local repository_ = nil
local sessions_ = {}
local sessionsByUserId_ = {}
local autosaveElapsed_ = 0
local nextSessionId_ = 0
local serverEpoch_ = tostring(os.time()) .. "-" .. tostring({})
local AUTOSAVE_SECONDS = 15
local REQUEST_CACHE_LIMIT = 64

local function ConnectionKey(connection)
    return tostring(connection)
end

local function GetUserId(connection)
    if not connection then return nil end
    local identity = connection.identity
    local userIdValue = identity and identity["user_id"] or nil
    if not userIdValue then return nil end
    local userId = userIdValue:GetInt64()
    if not userId or userId == 0 then return nil end
    return userId
end

local function SendJson(connection, eventName, fieldName, payload)
    if not connection then return end
    local eventData = VariantMap()
    eventData[fieldName] = Variant(cjson.encode(payload))
    connection:SendRemoteEvent(eventName, true, eventData)
end

local function IsCurrentSession(session)
    return session and sessionsByUserId_[session.userId] == session and session.connection ~= nil
end

local function SeasonScore(simulation)
    local latest = simulation:GetLatestRelease()
    local listeners = latest and tonumber(latest.listeners) or 0
    return math.max(0, math.floor(listeners + (tonumber(simulation.fans) or 0) * 10))
end

local function SendSnapshot(session)
    if not IsCurrentSession(session) then return end
    session.reconnectSnapshotPending = false
    session.snapshotSequence = session.snapshotSequence + 1
    SendJson(session.connection, CompanyProtocol.EVENTS.STATE_SNAPSHOT, "Snapshot", {
        protocolVersion = CompanyProtocol.VERSION,
        seasonId = CompanyProtocol.SEASON_ID,
        userId = tostring(session.userId),
        revision = session.revision,
        sessionEpoch = session.sessionEpoch,
        snapshotSequence = session.snapshotSequence,
        serverTime = os.time(),
        competitionPoolId = session.competitionPoolId,
        state = session.simulation:ExportSaveData(),
        profile = session.profile,
    })
end

local function RememberResponse(session, requestId, response)
    session.responses[requestId] = response
    table.insert(session.responseOrder, requestId)
    while #session.responseOrder > REQUEST_CACHE_LIMIT do
        local expired = table.remove(session.responseOrder, 1)
        session.responses[expired] = nil
    end
end

local function SendCommandResponse(session, response)
    if not IsCurrentSession(session) then return end
    SendJson(session.connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", response)
end

local function PersistSession(session, description, callback)
    if session.saving then
        session.saveQueued = true
        if callback then
            table.insert(session.saveCallbacks, callback)
        end
        return
    end
    session.saving = true
    local state = {
        schemaVersion = CompanyProtocol.VERSION,
        profile = session.profile,
        competitionPoolId = session.competitionPoolId,
        lastServerTime = os.time(),
        simulation = session.simulation:ExportSaveData(),
    }
    repository_:Save(session.userId, state, session.revision, CompanyProtocol.SEASON_ID, SeasonScore(session.simulation), {
        managerName = session.profile.manager.name,
        companyName = session.simulation.companyName,
        competitionPoolId = session.competitionPoolId,
        appearance = session.profile.manager.appearance,
    }, {
        ok = function()
            session.saving = false
            if session.saveQueued then
                session.saveQueued = false
                session.dirty = true
            else
                session.dirty = false
            end
            if callback then callback(true, description) end
            local callbacks = session.saveCallbacks
            session.saveCallbacks = {}
            for _, queuedCallback in ipairs(callbacks) do queuedCallback(true, description) end
            if session.reconnectSnapshotPending and IsCurrentSession(session)
                and not session.commandBusy then
                session.reconnectSnapshotPending = false
                SendSnapshot(session)
            end
            if session.pendingDisconnect and session.connection == nil and sessionsByUserId_[session.userId] == session then
                sessionsByUserId_[session.userId] = nil
            end
        end,
        error = function(code, reason)
            session.saving = false
            session.dirty = true
            print("[COMPANY SERVER] 保存失败 userId=" .. tostring(session.userId) .. " code=" .. tostring(code) .. " reason=" .. tostring(reason))
            if callback then callback(false, tostring(reason)) end
            local callbacks = session.saveCallbacks
            session.saveCallbacks = {}
            for _, queuedCallback in ipairs(callbacks) do queuedCallback(false, tostring(reason)) end
            if session.reconnectSnapshotPending and IsCurrentSession(session) then
                session.reconnectSnapshotPending = false
                SendJson(session.connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
                    ok = false,
                    requestId = "bootstrap",
                    retryable = true,
                    message = "服务器保存暂时失败，正在重试同步。",
                })
            end
            if session.pendingDisconnect and session.connection == nil
                and sessionsByUserId_[session.userId] == session then
                sessionsByUserId_[session.userId] = nil
            end
        end,
    })
end

local function CreateSession(connection, userId, profile)
    local simulation = Simulation.New()
    simulation:SetPlayerProfile(profile)
    local poolNumber = math.abs(tonumber(userId) or 0) % CompanyProtocol.COMPETITION_POOL_COUNT + 1
    nextSessionId_ = nextSessionId_ + 1
    return {
        connection = connection,
        userId = userId,
        sessionEpoch = serverEpoch_
            .. "-" .. tostring(nextSessionId_),
        snapshotSequence = 0,
        profile = profile,
        simulation = simulation,
        revision = 0,
        competitionPoolId = string.format("pool_%02d", poolNumber),
        lastServerTime = os.time(),
        ready = false,
        loading = true,
        commandBusy = false,
        saving = false,
        saveQueued = false,
        saveCallbacks = {},
        pendingDisconnect = false,
        dirty = false,
        responses = {},
        responseOrder = {},
        leaderboardPending = false,
        leaderboardPendingAt = -100,
        leaderboardRequestSequence = 0,
        lastLeaderboardRequestAt = -100,
        reconnectSnapshotPending = false,
    }
end

local function LoadSession(session)
    repository_:Load(session.userId, {
        ok = function(state, revision)
            if type(state) == "table" then
                local simulationState = type(state.simulation) == "table" and state.simulation or state
                if type(state.profile) == "table" then
                    session.profile = CompanyProtocol.SanitizeProfile(state.profile)
                    session.simulation:SetPlayerProfile(session.profile)
                end
                if type(state.competitionPoolId) == "string" then session.competitionPoolId = state.competitionPoolId end
                session.lastServerTime = tonumber(state.lastServerTime) or os.time()
                local offlineSeconds = math.max(0, math.min(os.time() - session.lastServerTime, 86400))
                local imported, message = session.simulation:ImportSaveData(simulationState)
                if imported and offlineSeconds > 0 then session.simulation:Tick(offlineSeconds) end
                if not imported then
                    print("[COMPANY SERVER] 存档导入失败，创建新公司：" .. tostring(message))
                end
            end
            session.revision = tonumber(revision) or 0
            session.loading = false
            session.ready = true
            if not IsCurrentSession(session) then
                if sessionsByUserId_[session.userId] == session then
                    sessionsByUserId_[session.userId] = nil
                end
                return
            end
            session.connection.scene = scene_
            session.reconnectSnapshotPending = false
            SendSnapshot(session)
            print("[COMPANY SERVER] 权威会话就绪 userId=" .. tostring(session.userId) .. " revision=" .. session.revision)
            if type(state) ~= "table" then
                session.dirty = true
                PersistSession(session, "创建初始公司状态")
            end
        end,
        error = function(code, reason)
            session.loading = false
            if not IsCurrentSession(session) then
                if sessionsByUserId_[session.userId] == session then
                    sessionsByUserId_[session.userId] = nil
                end
                return
            end
            SendJson(session.connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
                ok = false,
                requestId = "bootstrap",
                retryable = true,
                message = "无法加载服务器经营档案，将自动重试。",
                code = code,
            })
            local connection = session.connection
            if connection then sessions_[ConnectionKey(connection)] = nil end
            if sessionsByUserId_[session.userId] == session then
                sessionsByUserId_[session.userId] = nil
            end
            session.connection = nil
            print("[COMPANY SERVER] 加载失败 userId=" .. tostring(session.userId) .. " reason=" .. tostring(reason))
        end,
    })
end

local function HandleClientReady(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    local userId = GetUserId(connection)
    if not connection then return end
    if not userId then
        SendJson(connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
            ok = false,
            requestId = "bootstrap",
            retryable = true,
            message = "服务器身份认证尚未完成，请重试同步。",
        })
        return
    end
    if eventData:GetInt("ProtocolVersion") ~= CompanyProtocol.VERSION then
        SendJson(connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
            ok = false,
            requestId = "bootstrap",
            message = "客户端经营协议版本不兼容。",
        })
        return
    end
    local profileEncoded = eventData:GetString("Profile")
    local decoded, profile = pcall(cjson.decode, profileEncoded)
    profile = CompanyProtocol.SanitizeProfile(decoded and profile or {})
    local key = ConnectionKey(connection)
    local active = sessionsByUserId_[userId]
    if active and active.connection and active.connection ~= connection then
        SendJson(connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
            ok = false,
            requestId = "bootstrap",
            retryable = true,
            message = "该账号已在另一处运行，请先关闭旧会话后重试。",
        })
        return
    end
    if active then
        sessions_[key] = active
        active.connection = connection
        active.pendingDisconnect = false
        nextSessionId_ = nextSessionId_ + 1
        active.sessionEpoch = serverEpoch_ .. "-" .. tostring(nextSessionId_)
        active.snapshotSequence = 0
        connection.scene = scene_
        if active.ready and not active.saving and not active.commandBusy then
            active.reconnectSnapshotPending = false
            SendSnapshot(active)
        else
            active.reconnectSnapshotPending = true
        end
        return
    end
    local session = CreateSession(connection, userId, profile)
    sessions_[key] = session
    sessionsByUserId_[userId] = session
    LoadSession(session)
end

local function HandleCommandRequest(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    local session = connection and sessions_[ConnectionKey(connection)] or nil
    if not session or not session.ready then return end
    local decoded, payload = pcall(cjson.decode, eventData:GetString("Request"))
    if not decoded or type(payload) ~= "table" then return end
    local requestId = tostring(payload.requestId or "")
    if requestId == "" or #requestId > 64 then return end
    local cached = session.responses[requestId]
    if cached then
        SendCommandResponse(session, cached)
        return
    end
    if session.commandBusy or session.saving then
        SendCommandResponse(session, { ok = false, requestId = requestId, message = "服务器正在保存上一版本，请稍后重试。" })
        return
    end
    local valid, commandOrMessage, arguments = CompanyProtocol.ValidateCommand(payload)
    if not valid then
        local response = { ok = false, requestId = requestId, message = commandOrMessage }
        RememberResponse(session, requestId, response)
        SendCommandResponse(session, response)
        return
    end

    session.commandBusy = true
    local beforeState = session.simulation:ExportSaveData()
    local command = commandOrMessage
    local ok, message = session.simulation[command](session.simulation, table.unpack(arguments))
    if not ok then
        session.commandBusy = false
        local response = { ok = false, requestId = requestId, message = message }
        RememberResponse(session, requestId, response)
        SendCommandResponse(session, response)
        return
    end

    session.revision = session.revision + 1
    session.dirty = true
    PersistSession(session, "执行经营命令 " .. command, function(saved, reason)
        session.commandBusy = false
        if not saved then
            session.simulation:ImportSaveData(beforeState)
            session.revision = math.max(0, session.revision - 1)
            local response = { ok = false, requestId = requestId, message = "服务器保存失败，操作已回滚：" .. tostring(reason) }
            RememberResponse(session, requestId, response)
            SendCommandResponse(session, response)
            SendSnapshot(session)
            return
        end
        local response = { ok = true, requestId = requestId, message = message, revision = session.revision }
        RememberResponse(session, requestId, response)
        SendCommandResponse(session, response)
        SendSnapshot(session)
    end)
end

local function HandleLeaderboardRequest(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    local session = connection and sessions_[ConnectionKey(connection)] or nil
    if not session or not session.ready then return end
    local now = os.time()
    if session.leaderboardPending and now - session.leaderboardPendingAt < 10 then return end
    if now - session.lastLeaderboardRequestAt < 2 then return end
    session.leaderboardPending = true
    session.leaderboardPendingAt = now
    session.lastLeaderboardRequestAt = now
    session.leaderboardRequestSequence = session.leaderboardRequestSequence + 1
    local requestSequence = session.leaderboardRequestSequence
    local requestedSeason = eventData:GetString("SeasonId")
    local seasonId = requestedSeason == CompanyProtocol.SEASON_ID and requestedSeason or CompanyProtocol.SEASON_ID
    local leaderboardKey = repository_:GetLeaderboardKey(seasonId, session.competitionPoolId)
    serverCloud:GetRankList(leaderboardKey, 1, 50, {
        ok = function(rankList)
            local entries, userIds = {}, {}
            for index, item in ipairs(rankList or {}) do
                local uid = item.userId or item.player
                table.insert(userIds, uid)
                table.insert(entries, {
                    rank = index,
                    userId = tostring(uid),
                    name = "经纪人",
                    company = "娱乐公司",
                    score = item.iscore and item.iscore[leaderboardKey] or 0,
                    me = tostring(uid) == tostring(session.userId),
                })
            end
            local function SendLeaderboard()
                if requestSequence ~= session.leaderboardRequestSequence then return end
                session.leaderboardPending = false
                if not IsCurrentSession(session) or session.connection ~= connection then return end
                SendJson(connection, CompanyProtocol.EVENTS.LEADERBOARD_RESPONSE, "Leaderboard", {
                    seasonId = seasonId,
                    competitionPoolId = session.competitionPoolId,
                    entries = entries,
                })
            end
            if #userIds > 0 then
                local request = serverCloud:BatchGet()
                for _, uid in ipairs(userIds) do request:Player(uid) end
                request:Key(ServerCompanyRepository.PUBLIC_PROFILE_KEY):Fetch({
                    ok = function(results)
                        local profiles = {}
                        for _, result in ipairs(results or {}) do
                            profiles[tostring(result.userId)] = result.score and result.score[ServerCompanyRepository.PUBLIC_PROFILE_KEY] or nil
                        end
                        for _, entry in ipairs(entries) do
                            local publicProfile = profiles[entry.userId]
                            if type(publicProfile) == "table" then
                                entry.name = publicProfile.managerName or entry.name
                                entry.company = publicProfile.companyName or entry.company
                                entry.appearance = publicProfile.appearance
                            end
                        end
                        SendLeaderboard()
                    end,
                    error = function()
                        SendLeaderboard()
                    end,
                })
            else
                SendLeaderboard()
            end
        end,
        error = function(code, reason)
            if requestSequence ~= session.leaderboardRequestSequence then return end
            session.leaderboardPending = false
            if not IsCurrentSession(session) or session.connection ~= connection then return end
            SendJson(connection, CompanyProtocol.EVENTS.LEADERBOARD_RESPONSE, "Leaderboard", {
                seasonId = seasonId,
                entries = {},
                error = tostring(reason),
                code = code,
            })
        end,
    })
end

local function HandleClientDisconnected(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    local key = connection and ConnectionKey(connection) or nil
    local session = key and sessions_[key] or nil
    if key then sessions_[key] = nil end
    if not session or session.connection ~= connection then return end
    session.connection = nil
    session.pendingDisconnect = true
    if session.dirty and not session.saving then
        PersistSession(session, "玩家离线保存", function()
            if sessionsByUserId_[session.userId] == session and session.connection == nil then
                sessionsByUserId_[session.userId] = nil
            end
        end)
    elseif not session.saving then
        sessionsByUserId_[session.userId] = nil
    end
end

local function HandleUpdate(_, eventData)
    local delta = eventData:GetFloat("TimeStep")
    autosaveElapsed_ = autosaveElapsed_ + delta
    for _, session in pairs(sessionsByUserId_) do
        if session.ready and not session.commandBusy and not session.saving then
            session.simulation:Tick(delta)
            if session.simulation:HasActiveSaveData() then session.dirty = true end
        end
    end
    if autosaveElapsed_ >= AUTOSAVE_SECONDS then
        autosaveElapsed_ = autosaveElapsed_ - AUTOSAVE_SECONDS
        for _, session in pairs(sessionsByUserId_) do
            if session.ready and session.dirty and not session.commandBusy and not session.saving then
                session.revision = session.revision + 1
                PersistSession(session, "服务器定时保存", function(saved)
                    if saved then SendSnapshot(session) end
                end)
            end
        end
    end
end

function CompanyServer.Start()
    if not IsServerMode() then return false end
    if not serverCloud then
        print("[COMPANY SERVER] serverCloud 不可用，拒绝启动权威经营服务。")
        return false
    end
    scene_ = Scene()
    repository_ = ServerCompanyRepository.New(serverCloud)
    CompanyProtocol.RegisterServerEvents()
    SubscribeToEvent(CompanyProtocol.EVENTS.CLIENT_READY, HandleClientReady)
    SubscribeToEvent(CompanyProtocol.EVENTS.COMMAND_REQUEST, HandleCommandRequest)
    SubscribeToEvent(CompanyProtocol.EVENTS.LEADERBOARD_REQUEST, HandleLeaderboardRequest)
    SubscribeToEvent("ClientDisconnected", HandleClientDisconnected)
    SubscribeToEvent("Update", HandleUpdate)
    print("[COMPANY SERVER] 异步经营权威服务已启动，赛季 " .. CompanyProtocol.SEASON_ID)
    return true
end

function CompanyServer.Stop()
    for _, session in pairs(sessionsByUserId_) do
        if session.dirty and not session.saving then PersistSession(session, "服务器停止保存") end
    end
    sessions_ = {}
    sessionsByUserId_ = {}
    if scene_ then scene_:Dispose() scene_ = nil end
end

return CompanyServer
