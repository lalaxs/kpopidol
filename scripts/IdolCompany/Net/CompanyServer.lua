local CompanyServer = {}

local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")
local ServerCompanyRepository = require("IdolCompany.Persistence.ServerCompanyRepository")
local GlobalHotBoard = require("IdolCompany.Net.GlobalHotBoard")

local started_ = false
local scene_ = nil
local repository_ = nil
local sessions_ = {}
local sessionsByUserId_ = {}
local pendingReplacementsByConnectionKey_ = {}
local pendingClientDisconnects_ = {}
local autosaveElapsed_ = 0
local nextSessionId_ = 0
local serverEpoch_ = tostring(os.time()) .. "-" .. tostring({})
local AUTOSAVE_SECONDS = 15
local SESSION_REPLACEMENT_ACK_TIMEOUT_SECONDS = 1.5
local REQUEST_CACHE_LIMIT = 64

-- 全服共享热搜榜：跨常驻服实例共用同一份云端热搜（所有玩家的游戏事件都竞争这张榜）。
-- 客户端快照时把榜单注入 state.weibo.hot，所有玩家看到同一张热搜榜。
local hotBoard_ = nil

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

-- 事件热搜提交器：WeiboService 的事件提交到全服共享热搜榜（所有玩家竞争同一热搜词位）
local function SubmitGlobalHot(sim, candidate)
    if not hotBoard_ then return nil end
    return hotBoard_:Submit(sim, candidate)
end

-- 当前全服热搜榜快照（引用本地缓存，仅序列化读取）
local function SnapshotGlobalHot()
    if not hotBoard_ then return {} end
    return hotBoard_:GetEntries()
end

-- 用活跃会话的游戏时间驱动全服热搜同步（合并本地提交 + 衰减 + 写回云端）
local function AdvanceSharedHot(sim)
    if hotBoard_ then hotBoard_:TrySync(sim) end
end

local function IsCurrentSession(session)
    return started_ and session and sessionsByUserId_[session.userId] == session
        and session.connection ~= nil and not session.pendingDisconnect and not session.replacement
end

local function SeasonScore(sim)
    local resources = sim.GetResources and sim:GetResources() or nil
    local fans = (resources and resources.fans) or (sim.state and sim.state.resources and sim.state.resources.fans) or 0
    local stageFans = 0
    if sim.GetLatestRelease then
        local latest = sim:GetLatestRelease()
        if latest then
            if latest.summary and latest.summary.stageFans then
                stageFans = tonumber(latest.summary.stageFans) or 0
            elseif latest.promo and latest.promo.stage and latest.promo.stage.fanGain then
                stageFans = tonumber(latest.promo.stage.fanGain) or 0
            end
        end
    end
    return math.max(0, math.floor(stageFans + (tonumber(fans) or 0) * 10))
end

local function SendSnapshot(session)
    if not IsCurrentSession(session) then return end
    session.reconnectSnapshotPending = false
    session.snapshotSequence = session.snapshotSequence + 1
    local state = session.simulation:ExportSaveData()
    -- 注入全局共享热搜榜：所有玩家看到同一张热搜榜（竞争结果）
    state.weibo = state.weibo or {}
    state.weibo.hot = SnapshotGlobalHot()
    SendJson(session.connection, CompanyProtocol.EVENTS.STATE_SNAPSHOT, "Snapshot", {
        protocolVersion = CompanyProtocol.VERSION,
        seasonId = CompanyProtocol.SEASON_ID,
        userId = tostring(session.userId),
        revision = session.revision,
        sessionEpoch = session.sessionEpoch,
        snapshotSequence = session.snapshotSequence,
        serverTime = os.time(),
        competitionPoolId = session.competitionPoolId,
        state = state,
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
    local companyName = (session.simulation.state and session.simulation.state.name) or session.simulation.companyName
        or (session.simulation.state and session.simulation.state.name)
        or "娱乐公司"
    local state = {
        schemaVersion = CompanyProtocol.VERSION,
        profile = session.profile,
        competitionPoolId = session.competitionPoolId,
        lastServerTime = os.time(),
        simulation = session.simulation:ExportSaveData(),
    }
    repository_:Save(session.userId, state, session.revision, CompanyProtocol.SEASON_ID, SeasonScore(session.simulation), {
        managerName = session.profile.manager.name,
        companyName = companyName,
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
            print("[COMPANY SERVER] save failed userId=" .. tostring(session.userId) .. " code=" .. tostring(code) .. " reason=" .. tostring(reason))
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
    local sim = SimulationFacade.New()
    sim:SetPlayerProfile(profile)
    -- 事件热搜提交到全局共享榜（所有玩家竞争同一热搜词位）
    sim:SetHotSubmitter(SubmitGlobalHot)
    -- 新会话默认正式开局（情绪按等级解锁）；调试种子由客户端显式切换
    sim:BootstrapNewGame({ debugSeed = false })
    local poolNumber = math.abs(tonumber(userId) or 0) % CompanyProtocol.COMPETITION_POOL_COUNT + 1
    nextSessionId_ = nextSessionId_ + 1
    return {
        connection = connection,
        userId = userId,
        sessionEpoch = serverEpoch_
            .. "-" .. tostring(nextSessionId_),
        snapshotSequence = 0,
        profile = profile,
        simulation = sim,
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
        replacement = nil,
    }
end

local function ResetSession(session, profile)
    session.profile = CompanyProtocol.SanitizeProfile(profile)
    session.simulation:SetPlayerProfile(session.profile)
    -- 重置后保持事件热搜提交到全局共享榜
    session.simulation:SetHotSubmitter(SubmitGlobalHot)
    session.simulation:BootstrapNewGame({ debugSeed = false })
    session.simulation:MaybeDailyLogin()
    session.revision = 0
    session.snapshotSequence = 0
    session.responses = {}
    session.responseOrder = {}
    session.lastServerTime = os.time()
    session.ready = true
    session.loading = false
    session.dirty = true
    session.reconnectSnapshotPending = false
    print("[COMPANY SERVER] 检测到新档，重置权威经营状态 userId=" .. tostring(session.userId))
    PersistSession(session, "reset save", function(saved)
        if IsCurrentSession(session) and not session.commandBusy then
            SendSnapshot(session)
        end
    end)
end

local function LoadSession(session, clientProfile)
    repository_:Load(session.userId, {
        ok = function(state, revision)
            -- 客户端携带了新档标识且云端档案属于旧档：作废旧档，直接开新档
            if clientProfile and clientProfile.profileId and clientProfile.profileId ~= "" then
                local loadedProfileId = ""
                if type(state) == "table" and type(state.profile) == "table" then
                    loadedProfileId = state.profile.profileId or ""
                end
                if loadedProfileId ~= "" and loadedProfileId ~= clientProfile.profileId then
                    print("[COMPANY SERVER] 云端为旧档，切换到新档 userId=" .. tostring(session.userId))
                    ResetSession(session, clientProfile)
                    return
                end
            end
            local needsBootstrapSave = false
            if type(state) == "table" then
                local simulationState = type(state.simulation) == "table" and state.simulation or state
                if type(state.profile) == "table" then
                    session.profile = CompanyProtocol.SanitizeProfile(state.profile)
                    session.simulation:SetPlayerProfile(session.profile)
                end
                if type(state.competitionPoolId) == "string" then session.competitionPoolId = state.competitionPoolId end
                session.lastServerTime = tonumber(state.lastServerTime) or os.time()
                local offlineSeconds = math.max(0, math.min(os.time() - session.lastServerTime, 8 * 3600))
                local imported, message = session.simulation:ImportSaveData(simulationState)
                if imported then
                    if offlineSeconds > 0 then session.simulation:Tick(offlineSeconds) end
                    -- 每日登录星光奖励：按现实日期判定，服务器权威发放
                    session.simulation:MaybeDailyLogin()
                else
                    print("[COMPANY SERVER] import failed, rebuild save: " .. tostring(message))
                    session.simulation:BootstrapNewGame({ debugSeed = false })
                    session.simulation:MaybeDailyLogin()
                    session.simulation:SetPlayerProfile(session.profile)
                    needsBootstrapSave = true
                end
            else
                needsBootstrapSave = true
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
            print("[COMPANY SERVER] session ready userId=" .. tostring(session.userId) .. " revision=" .. session.revision)
            if needsBootstrapSave then
                session.dirty = true
                PersistSession(session, "bootstrap company state")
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
            print("[COMPANY SERVER] load failed userId=" .. tostring(session.userId) .. " reason=" .. tostring(reason))
        end,
    })
end

local function IsReconnectConnection(connection)
    if not connection then return false end
    local identity = connection:GetIdentity()
    return identity and identity:GetBool("is_reconnect") == true or false
end

local function BeginSessionReplacement(session, candidateConnection, candidateKey, profile)
    local oldConnection = session.connection
    local replacement = {
        oldConnection = oldConnection,
        oldKey = ConnectionKey(oldConnection),
        candidateConnection = candidateConnection,
        candidateKey = candidateKey,
        profile = profile,
        token = serverEpoch_ .. "-replace-" .. tostring({}),
        noticeSent = false,
        elapsed = 0,
    }
    session.replacement = replacement
    pendingReplacementsByConnectionKey_[candidateKey] = session
    print("[COMPANY SERVER] replacement pending userId=" .. tostring(session.userId))
end

local function BeginRejectedReconnect(connection, connectionKey)
    if pendingClientDisconnects_[connectionKey] then return end
    local pending = {
        token = serverEpoch_ .. "-reject-" .. tostring({}),
        elapsed = 0,
    }
    pendingClientDisconnects_[connectionKey] = pending
    SendJson(connection, CompanyProtocol.EVENTS.SESSION_REPLACED, "Notice", {
        message = "该账号已在其他设备登录，当前会话已退出。",
        replacementToken = pending.token,
    })
    print("[COMPANY SERVER] rejected reconnect user connection=" .. tostring(connectionKey))
end

local function TrySendReplacementNotice(session)
    local replacement = session and session.replacement or nil
    if not replacement or replacement.noticeSent or session.commandBusy or session.saving then return end
    replacement.noticeSent = true
    SendJson(replacement.oldConnection, CompanyProtocol.EVENTS.SESSION_REPLACED, "Notice", {
        message = "该账号已在其他设备登录，当前会话已退出。",
        replacementToken = replacement.token,
    })
    print("[COMPANY SERVER] replacement notice sent userId=" .. tostring(session.userId))
end

local function FinalizeSessionReplacement(session, reason)
    local replacement = session and session.replacement or nil
    if not replacement
        or sessionsByUserId_[session.userId] ~= session
        or pendingReplacementsByConnectionKey_[replacement.candidateKey] ~= session then
        return false
    end

    if replacement.oldKey and sessions_[replacement.oldKey] == session then
        sessions_[replacement.oldKey] = nil
    end
    pendingReplacementsByConnectionKey_[replacement.candidateKey] = nil
    session.replacement = nil
    replacement.oldConnection = nil
    session.connection = replacement.candidateConnection
    session.pendingDisconnect = false
    sessions_[replacement.candidateKey] = session
    nextSessionId_ = nextSessionId_ + 1
    session.sessionEpoch = serverEpoch_ .. "-" .. tostring(nextSessionId_)
    session.snapshotSequence = 0
    replacement.candidateConnection.scene = scene_

    local newProfileId = replacement.profile.profileId
    local oldProfileId = session.profile and session.profile.profileId or ""
    if newProfileId ~= "" and oldProfileId ~= "" and newProfileId ~= oldProfileId then
        ResetSession(session, replacement.profile)
    elseif session.ready and not session.saving and not session.commandBusy then
        session.reconnectSnapshotPending = false
        SendSnapshot(session)
    else
        session.reconnectSnapshotPending = true
    end

    if reason ~= "old_disconnected" then
        print("[COMPANY SERVER] replacement old connection will close naturally userId=" .. tostring(session.userId))
    end
    print("[COMPANY SERVER] replacement finalized userId=" .. tostring(session.userId)
        .. " reason=" .. tostring(reason))
    return true
end

local function HandleSessionReplacedAck(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    local connectionKey = connection and ConnectionKey(connection) or nil
    local rejected = connectionKey and pendingClientDisconnects_[connectionKey] or nil
    if rejected then
        if eventData:GetString("ReplacementToken") ~= rejected.token then return end
        pendingClientDisconnects_[connectionKey] = nil
        return
    end
    local session = connection and sessions_[connectionKey] or nil
    local replacement = session and session.replacement or nil
    if not replacement or replacement.oldConnection ~= connection or not replacement.noticeSent then return end
    if eventData:GetString("ReplacementToken") ~= replacement.token then return end
    FinalizeSessionReplacement(session, "ack")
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
        if IsReconnectConnection(connection) then
            BeginRejectedReconnect(connection, key)
            return
        end
        if not active.replacement then
            BeginSessionReplacement(active, connection, key, profile)
        end
        local replacement = active.replacement
        replacement.noticeSent = true
        FinalizeSessionReplacement(active, "immediate")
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
        -- 客户端创建了新档（清除存档后重新开始）：重置服务器权威经营状态，避免旧档回灌覆盖新档。
        local newProfileId = profile.profileId
        local oldProfileId = active.profile and active.profile.profileId or ""
        if newProfileId ~= "" and oldProfileId ~= "" and newProfileId ~= oldProfileId then
            ResetSession(active, profile)
            return
        end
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
    LoadSession(session, profile)
end

local function HandleCommandRequest(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    local session = connection and sessions_[ConnectionKey(connection)] or nil
    if not session or not session.ready then return end
    local decoded, payload = pcall(cjson.decode, eventData:GetString("Request"))
    if not decoded or type(payload) ~= "table" then return end
    local requestId = tostring(payload.requestId or "")
    if requestId == "" or #requestId > 64 then return end
    if session.replacement then
        SendCommandResponse(session, {
            ok = false,
            requestId = requestId,
            message = "账号正在切换到其他设备，当前操作已取消。",
        })
        return
    end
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
    local method = session.simulation[command]
    if type(method) ~= "function" then
        session.commandBusy = false
        local response = { ok = false, requestId = requestId, message = "经营命令未实现：" .. tostring(command) }
        RememberResponse(session, requestId, response)
        SendCommandResponse(session, response)
        return
    end
    -- New protocol: arguments = { payloadTable }
    local ok, message, result = method(session.simulation, table.unpack(arguments))
    if not ok then
        session.commandBusy = false
        local response = { ok = false, requestId = requestId, message = message }
        RememberResponse(session, requestId, response)
        SendCommandResponse(session, response)
        return
    end

    session.revision = session.revision + 1
    session.dirty = true
    PersistSession(session, "run command " .. command, function(saved, reason)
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
        local response = {
            ok = true,
            requestId = requestId,
            message = message,
            revision = session.revision,
            result = result,
        }
        RememberResponse(session, requestId, response)
        SendCommandResponse(session, response)
        SendSnapshot(session)
    end)
end

local function HandleLeaderboardRequest(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    local session = connection and sessions_[ConnectionKey(connection)] or nil
    if not session or not session.ready or session.replacement then return end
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
    local pendingSession = key and pendingReplacementsByConnectionKey_[key] or nil
    if pendingSession then
        pendingReplacementsByConnectionKey_[key] = nil
        local replacement = pendingSession.replacement
        if replacement and replacement.candidateConnection == connection then
            pendingSession.replacement = nil
            print("[COMPANY SERVER] replacement candidate disconnected userId=" .. tostring(pendingSession.userId))
        end
        return
    end

    local rejectedReconnect = key and pendingClientDisconnects_[key] or nil
    if rejectedReconnect then
        pendingClientDisconnects_[key] = nil
        return
    end

    local session = key and sessions_[key] or nil
    if key then sessions_[key] = nil end
    if not session or session.connection ~= connection then return end
    if session.replacement and session.replacement.oldConnection == connection then
        FinalizeSessionReplacement(session, "old_disconnected")
        return
    end
    session.connection = nil
    session.pendingDisconnect = true
    if session.dirty and not session.saving then
        PersistSession(session, "offline save", function()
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
    for connectionKey, pending in pairs(pendingClientDisconnects_) do
        pending.elapsed = pending.elapsed + delta
        if pending.elapsed >= SESSION_REPLACEMENT_ACK_TIMEOUT_SECONDS then
            pendingClientDisconnects_[connectionKey] = nil
            print("[COMPANY SERVER] rejected reconnect expired connection=" .. tostring(connectionKey))
        end
    end
    local firstReady = nil
    for _, session in pairs(sessionsByUserId_) do
        if session.replacement then
            TrySendReplacementNotice(session)
            local replacement = session.replacement
            if replacement and replacement.noticeSent then
                replacement.elapsed = replacement.elapsed + delta
                if replacement.elapsed >= SESSION_REPLACEMENT_ACK_TIMEOUT_SECONDS then
                    FinalizeSessionReplacement(session, "timeout")
                end
            end
        elseif session.ready and not session.commandBusy and not session.saving then
            -- Tick 返回 true 才表示有实质推进/结算；勿每帧标脏（HasActiveSaveData 对新档恒 true）
            local changed = session.simulation:Tick(delta)
            if changed then session.dirty = true end
            if not firstReady then firstReady = session end
        end
    end
    -- 用任一活跃会话的游戏时间驱动全局热搜衰减（所有会话共用同一张榜）
    if firstReady then
        AdvanceSharedHot(firstReady.simulation)
    end
    if autosaveElapsed_ >= AUTOSAVE_SECONDS then
        autosaveElapsed_ = autosaveElapsed_ - AUTOSAVE_SECONDS
        for _, session in pairs(sessionsByUserId_) do
            if session.ready and session.dirty and not session.replacement
                and not session.commandBusy and not session.saving then
                session.revision = session.revision + 1
                PersistSession(session, "autosave", function(saved)
                    if saved then SendSnapshot(session) end
                end)
            end
        end
    end
end

function CompanyServer.Start()
    if started_ then return true end
    if not IsServerMode() then return false end
    if not serverCloud then
        print("[COMPANY SERVER] serverCloud unavailable")
        return false
    end
    if not network then
        print("[COMPANY SERVER] network unavailable")
        return false
    end
    print("[COMPANY SERVER] initializing authority service")
    scene_ = Scene()
    repository_ = ServerCompanyRepository.New(serverCloud)
    hotBoard_ = GlobalHotBoard.New(serverCloud)
    CompanyProtocol.RegisterServerEvents()
    SubscribeToEvent(CompanyProtocol.EVENTS.CLIENT_READY, HandleClientReady)
    SubscribeToEvent(CompanyProtocol.EVENTS.COMMAND_REQUEST, HandleCommandRequest)
    SubscribeToEvent(CompanyProtocol.EVENTS.LEADERBOARD_REQUEST, HandleLeaderboardRequest)
    SubscribeToEvent(CompanyProtocol.EVENTS.SESSION_REPLACED_ACK, HandleSessionReplacedAck)
    SubscribeToEvent("ClientDisconnected", HandleClientDisconnected)
    SubscribeToEvent("Update", HandleUpdate)
    started_ = true
    print("[COMPANY SERVER] authority service started season=" .. CompanyProtocol.SEASON_ID)
    return true
end

function CompanyServer.Stop()
    if not started_ then return end
    started_ = false
    pendingReplacementsByConnectionKey_ = {}
    pendingClientDisconnects_ = {}
    for _, session in pairs(sessionsByUserId_) do
        session.pendingDisconnect = true
        session.replacement = nil
        session.connection = nil
    end
    if hotBoard_ then
        hotBoard_:WriteBack()  -- 服务停止前把热搜榜尽量写回云端
        hotBoard_ = nil
    end
    if scene_ then
        print("[COMPANY SERVER] authority service stopped; scene release deferred")
    end
    repository_ = nil
    scene_ = nil
end

return CompanyServer
