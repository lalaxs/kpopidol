local CompanyServer = {}

local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")
local ServerCompanyRepository = require("IdolCompany.Persistence.ServerCompanyRepository")
local GlobalHotBoard = require("IdolCompany.Net.GlobalHotBoard")

local started_ = false
local lifecycle_ = "stopped"
local scene_ = nil
local repository_ = nil
local sessions_ = {}
local sessionsByUserId_ = {}
local pendingReplacementsByConnectionKey_ = {}
local pendingClientDisconnects_ = {}
local nextSessionId_ = 0
local serverEpoch_ = tostring(os.time()) .. "-" .. tostring({})
local AUTOSAVE_SECONDS = 300
-- 变更聚合窗口：dirty 后至少等 20 秒才落盘，窗口内多次变更合并为一次保存
-- （玩家命令路径仍然即时保存，autosave 仅兜底纯游戏推进的进度）
local AUTOSAVE_AGGREGATE_SECONDS = 20
-- 手动存档最小间隔：防玩家连点刷写云端
local MANUAL_SAVE_MIN_INTERVAL_SECONDS = 10
local SESSION_REPLACEMENT_ACK_TIMEOUT_SECONDS = 1.5
local REQUEST_CACHE_LIMIT = 64
local MAX_SESSIONS = 1024
local MAX_COMMANDS_PER_SECOND = 8
local MAX_REQUEST_BYTES = CompanyProtocol.LIMITS.maxRequestBytes
local DRAIN_DEADLINE_SECONDS = 15
local LOAD_TIMEOUT_SECONDS = 15
local SAVE_TIMEOUT_SECONDS = 30
local SAVE_RETRY_MAX = 5
local SAVE_RETRY_BASE_SECONDS = 1
-- 真实玩家竞争池同步：定期从 serverCloud 拉取全服赛季排行，注入各会话的 sim.state.rankings.realPool
-- （排行榜展示 / 周评级竞争池均使用真实玩家数据，无 NPC 假对手）
local RANKING_SYNC_SECONDS = 60
local RANKING_SYNC_TOP_N = 30
local drainElapsed_ = 0
local rankingSyncElapsed_ = 0

-- 全服共享热搜榜：跨常驻服实例共用同一份云端热搜（所有玩家的游戏事件都竞争这张榜）。
-- 客户端快照时把榜单注入 state.weibo.hot，所有玩家看到同一张热搜榜。
local hotBoard_ = nil
local eventNode_ = nil
local eventHost_ = nil
local serverGeneration_ = 0
local FinalizeStop
local DrainCompleted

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

--- 云存档保存状态通知（手动存档回执 / autosave 兜底失败），客户端据此展示结果
local function SendSaveStatus(connection, ok, message)
    SendJson(connection, CompanyProtocol.EVENTS.SAVE_STATUS, "Payload", {
        ok = ok == true,
        code = ok == true and "save_ok" or "save_failed",
        message = message or (ok == true and "经营进度已保存。" or "云存档保存失败，请稍后重试。"),
    })
end

-- WebSocket 单条远程事件消息上限 65535 字节，完整经营状态快照会远超此值。
-- 超过单块安全大小时拆分为多条 Chunk 事件，客户端按序重组后再解析。
local SNAPSHOT_CHUNK_BYTES = 48000
local function SendJsonChunked(connection, eventName, fieldName, payload)
    if not connection then return end
    local encoded = cjson.encode(payload)
    if #encoded <= SNAPSHOT_CHUNK_BYTES then
        SendJson(connection, eventName, fieldName, payload)
        return
    end
    local total = math.ceil(#encoded / SNAPSHOT_CHUNK_BYTES)
    for index = 1, total do
        local from = (index - 1) * SNAPSHOT_CHUNK_BYTES + 1
        local chunkData = encoded:sub(from, from + SNAPSHOT_CHUNK_BYTES - 1)
        local eventData = VariantMap()
        eventData["ChunkIndex"] = Variant(index)
        eventData["ChunkTotal"] = Variant(total)
        eventData["ChunkData"] = Variant(chunkData)
        connection:SendRemoteEvent(CompanyProtocol.EVENTS.STATE_SNAPSHOT_CHUNK, true, eventData)
    end
    print(string.format("[COMPANY SERVER] snapshot chunked bytes=%d chunks=%d", #encoded, total))
end

--- 防御性截断：注入快照的共享榜单即使云端数据异常也只发送 Top N
local function LimitEntries(list, maximum)
    if type(list) ~= "table" then return {} end
    local result = {}
    for i = 1, math.min(#list, maximum or 30) do
        table.insert(result, list[i])
    end
    return result
end

--- 快照膨胀诊断：打印顶层字段体积与微博细节（仅在快照超阈值时调用）
local function DumpSnapshotSizes(payload, state)
    local function SizeOf(value)
        if value == nil then return 0 end
        return #cjson.encode(value)
    end
    local top = {}
    for key, value in pairs(state) do
        table.insert(top, { key = tostring(key), size = SizeOf(value) })
    end
    table.sort(top, function(a, b) return a.size > b.size end)
    print("[COMPANY SERVER] snapshot oversized, field sizes:")
    for i = 1, math.min(15, #top) do
        print(string.format("  %-24s %9d B", top[i].key, top[i].size))
    end
    if type(state.weibo) == "table" then
        print(string.format("  weibo.hot=%d entries (%d B)  posts=%d (%d B)  weibo total=%d B",
            #(state.weibo.hot or {}), SizeOf(state.weibo.hot),
            #(state.weibo.posts or {}), SizeOf(state.weibo.posts),
            SizeOf(state.weibo)))
    end
    if type(state.rankings) == "table" then
        print(string.format("  rankings.realPool=%d entries (%d B)",
            #(state.rankings.realPool or {}), SizeOf(state.rankings.realPool)))
    end
    print(string.format("  profile=%d B  total=%d B", SizeOf(payload and payload.profile), SizeOf(state)))
end

-- 快照数据卫生：仅在快照异常膨胀时启用（正常数据不受影响）。
-- 对展示性文本做长度截断、帖子/评论条数做防御性截断，防止异常脏数据撑爆快照。
local SNAPSHOT_SANITIZE_BYTES = 256 * 1024
local SNAPSHOT_TEXT_LIMIT = 4000

local function TruncateText(value, maximum)
    if type(value) ~= "string" or #value <= maximum then return value end
    return value:sub(1, maximum)
end

local function SanitizeSnapshotState(state)
    local wb = state and state.weibo
    if type(wb) ~= "table" then return state end
    local posts = wb.posts
    if type(posts) == "table" then
        -- 帖子防御性截断：正常最多 500 条（Normalize 已有），此处兜底异常数据
        if #posts > 500 then
            local kept = {}
            for i = #posts - 499, #posts do kept[#kept + 1] = posts[i] end
            wb.posts = kept
            posts = kept
        end
        for _, post in ipairs(posts) do
            if type(post) == "table" then
                post.text = TruncateText(post.text, SNAPSHOT_TEXT_LIMIT)
                local comments = post.comments
                if type(comments) == "table" then
                    for _, comment in ipairs(comments) do
                        if type(comment) == "table" then
                            comment.text = TruncateText(comment.text, 800)
                        end
                    end
                end
            end
        end
    end
    -- 热搜条目长文本截断：发送副本（浅拷贝条目）避免污染共享榜内存数据
    local hot = wb.hot
    if type(hot) == "table" then
        for i, item in ipairs(hot) do
            if type(item) == "table" then
                local copy = {}
                for key, value in pairs(item) do copy[key] = value end
                copy.text = TruncateText(copy.text, SNAPSHOT_TEXT_LIMIT)
                copy.detail = TruncateText(copy.detail, SNAPSHOT_TEXT_LIMIT)
                hot[i] = copy
            end
        end
    end
    return state
end

local function Audit(eventName, fields)
    local safe = {}
    for key, value in pairs(fields or {}) do
        local kind = type(value)
        if kind == "string" then
            safe[key] = value:gsub("[\r\n]", " "):sub(1, 256)
        elseif kind == "number" or kind == "boolean" then
            safe[key] = value
        end
    end
    safe.event = eventName
    safe.at = os.time()
    safe.serverGeneration = serverGeneration_
    safe.lifecycle = lifecycle_
    local encoded = cjson.encode(safe)
    if encoded then print("[COMPANY AUDIT] " .. encoded) end
end

local function CountSessions()
    local count = 0
    for _ in pairs(sessionsByUserId_) do count = count + 1 end
    return count
end

local function IsRequestAllowed(session)
    local now = os.clock()
    local elapsed = math.max(0, now - (session.commandWindowAt or now))
    if elapsed >= 1 then
        session.commandWindowAt = now
        session.commandCount = 0
    end
    if session.commandCount >= MAX_COMMANDS_PER_SECOND then
        return false
    end
    session.commandCount = session.commandCount + 1
    session.lastActivityAt = now
    return true
end

local function SendServerDraining(connection, requestId)
    SendJson(connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
        ok = false,
        requestId = requestId or "bootstrap",
        code = "server_draining",
        retryable = true,
        retryAfterMs = 5000,
        message = "服务器正在维护，请稍后重试。",
    })
end

local function SafeCommandFingerprint(command, normalizedParams)
    local encoded = cjson.encode({ command = command, params = normalizedParams })
    return encoded or ""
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

local function SettleOfflineTrendEffects(session, fromTime, toTime)
    if not hotBoard_ or not session or not session.simulation then return end
    local entries = hotBoard_:GetEntriesForInterval(session.userId, fromTime, toTime)
    if #entries == 0 then return end
    local cursor = tonumber(fromTime) or 0
    local finish = tonumber(toTime) or cursor
    local originalNow = tonumber(session.simulation.state.now) or cursor
    local originalLastTickAt = session.simulation.state.lastTickAt
    local originalTrendAcc = tonumber(session.simulation.state.weibo._trendAcc) or 0
    local offlineTicks = 0
    while cursor + 600 <= finish do
        local tickAt = cursor + 600
        session.simulation.state.now = tickAt
        session.simulation.state.weibo._trendAcc = 0
        offlineTicks = offlineTicks + 1
        session.simulation:SetOwnerId(session.userId)
        require("IdolCompany.Domain.WeiboService").SettleTrendEffects(session.simulation, entries, cursor, tickAt)
        cursor = tickAt
    end
    session.simulation.state.now = originalNow
    session.simulation.state.lastTickAt = originalLastTickAt
    session.simulation.state.weibo._trendAcc = originalTrendAcc
    session.simulation.state.weibo.trendSettlementAt = originalNow
end

local function IsSessionOwner(session, connection, allowDraining)
    if not session or session.serverGeneration ~= serverGeneration_ then return false end
    if not allowDraining and lifecycle_ ~= "running" then return false end
    if sessionsByUserId_[session.userId] ~= session then return false end
    if connection and session.connection ~= connection then return false end
    return true
end

local function IsCurrentSession(session)
    return started_ and IsSessionOwner(session, session and session.connection, false)
        and not session.pendingDisconnect and not session.replacement
end

--- 标记会话有未保存变更，并记录最早 dirty 时刻（变更聚合窗口起点）
local function MarkDirty(session)
    if not session then return end
    session.dirty = true
    if not session.dirtyAt then
        session.dirtyAt = os.clock()
    end
end

--- 竞争池分配规则：userId 决定。池数量调整后，旧档由 LoadSession 按此规则自动迁移。
local function ComputeCompetitionPool(userId)
    local poolNumber = math.abs(tonumber(userId) or 0) % CompanyProtocol.COMPETITION_POOL_COUNT + 1
    return string.format("pool_%02d", poolNumber)
end

-- 前向声明：LoadSession 完成后立即拉取竞争池（不等定时 tick），定义见竞争池区块
local FetchRealPool

local function SeasonScore(sim)
    -- 赛季分与「公司实力」评分公式同量纲（粉丝×0.5 + 回归表现），
    -- 保证竞争池内所有玩家的分数口径一致、名次可直接比较。
    -- （旧口径为粉丝×10，配合赛季换代 preseason_2 作废）
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    local parts = CompanyGrowthService.WeeklyScoreParts(sim)
    return math.max(0, math.floor((tonumber(parts.fans) or 0) + (tonumber(parts.promo) or 0)))
end

local function SendSnapshot(session)
    if not IsCurrentSession(session) then return end
    session.reconnectSnapshotPending = false
    session.snapshotSequence = session.snapshotSequence + 1
    local state = session.simulation:ExportSaveData()
    -- 注入全局共享趋势榜：所有玩家看到同一张 Top 30 榜，客户端不把它写回个人存档
    state.weibo = state.weibo or {}
    state.weibo.hot = LimitEntries(SnapshotGlobalHot(), 30)
    -- 注入真实玩家竞争池（全服赛季排行快照）：排行榜展示与周评级竞争池均用真实玩家数据
    state.rankings = state.rankings or {}
    state.rankings.realPool = LimitEntries(session.realPool or {}, 30)
    local payload = {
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
    }
    -- 诊断：快照异常膨胀时定位字段级体积（正常游玩存档 30 天仅 ~35KB）
    local encoded = cjson.encode(payload)
    if #encoded > SNAPSHOT_SANITIZE_BYTES then
        -- 异常膨胀：对发送副本做数据卫生（长文本截断/条数防御）后重新编码
        SanitizeSnapshotState(state)
        encoded = cjson.encode(payload)
    end
    if #encoded > 512 * 1024 then
        DumpSnapshotSizes(payload, state)
    end
    SendJsonChunked(session.connection, CompanyProtocol.EVENTS.STATE_SNAPSHOT, "Snapshot", payload)
end

local function RememberResponse(session, requestId, response)
    session.responses[requestId] = response
    table.insert(session.responseOrder, requestId)
    while #session.responseOrder > REQUEST_CACHE_LIMIT do
        local expired = table.remove(session.responseOrder, 1)
        session.responses[expired] = nil
    end
end

local function RememberCommandResult(session, response)
    if response.ok ~= true or type(response.requestId) ~= "string" then return end
    session.commandResults[response.requestId] = response
    table.insert(session.commandResultOrder, response.requestId)
    while #session.commandResultOrder > REQUEST_CACHE_LIMIT do
        local expired = table.remove(session.commandResultOrder, 1)
        session.commandResults[expired] = nil
    end
end

local function RemoveCommandResult(session, requestId)
    session.commandResults[requestId] = nil
    for index, cachedRequestId in ipairs(session.commandResultOrder) do
        if cachedRequestId == requestId then
            table.remove(session.commandResultOrder, index)
            break
        end
    end
end

local function ForgetResponse(session, requestId)
    session.responses[requestId] = nil
end

local function ExportCommandResults(session)
    local results = {}
    local pending = session.pendingCommandResult
    if pending then table.insert(results, pending) end
    for _, requestId in ipairs(session.commandResultOrder) do
        local response = session.commandResults[requestId]
        if response and (not pending or response.requestId ~= pending.requestId) then
            table.insert(results, response)
        end
    end
    return results
end

local function RestoreCommandResults(session, results)
    session.commandResults = {}
    session.commandResultOrder = {}
    if type(results) ~= "table" then return end
    for _, response in ipairs(results) do
        if type(response) == "table" and response.ok == true
            and type(response.requestId) == "string" then
            RememberCommandResult(session, response)
            RememberResponse(session, response.requestId, response)
        end
    end
end

local function SendCommandResponse(session, response)
    if not IsCurrentSession(session) then return end
    SendJson(session.connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", response)
end

local function PersistSession(session, description, callback)
    if session.saving then
        Audit("persistence.save_queued", { userId = session.userId, revision = session.revision, description = description })
        session.saveQueued = true
        session.saveState = session.simulation:ExportSaveData()
        session.saveRevision = session.revision
        session.saveDescription = description
        if callback then
            table.insert(session.saveCallbacks, callback)
        end
        return
    end
    session.saving = true
    session.saveStartedAt = os.clock()
    session.saveRequestId = (session.saveRequestId or 0) + 1
    local saveRequestId = session.saveRequestId
    session.saveAttempt = (session.saveAttempt or 0) + 1
    session.saveNextRetryAt = 0
    session.saveState = session.saveState or session.simulation:ExportSaveData()
    session.saveRevision = session.saveRevision or session.revision
    session.saveDescription = session.saveDescription or description
    session.saveCallback = callback or session.saveCallback
    local saveGeneration = session.generation
    local saveServerGeneration = serverGeneration_
    local saveSessionEpoch = session.sessionEpoch
    local saveRevision = session.saveRevision
    session.persistenceOwner = {
        instanceId = serverEpoch_,
        sessionEpoch = session.sessionEpoch,
        revision = saveRevision,
    }
    Audit("persistence.save_started", {
        userId = session.userId,
        sessionEpoch = session.sessionEpoch,
        saveRequestId = saveRequestId,
        revision = saveRevision,
        description = description,
        attempt = session.saveAttempt,
    })
    local companyName = (session.simulation.state and session.simulation.state.name) or session.simulation.companyName
        or (session.simulation.state and session.simulation.state.name)
        or "娱乐公司"
    local state = {
        schemaVersion = CompanyProtocol.VERSION,
        profile = session.profile,
        competitionPoolId = session.competitionPoolId,
        lastServerTime = os.time(),
        simulation = session.saveState,
        commandResults = ExportCommandResults(session),
        persistence = {
            revision = saveRevision,
            expectedPreviousRevision = math.max(0, saveRevision - 1),
            instanceId = serverEpoch_,
            sessionEpoch = saveSessionEpoch,
            savedAt = os.time(),
        },
    }
    repository_:Save(session.userId, state, saveRevision, CompanyProtocol.SEASON_ID, SeasonScore(session.simulation), {
        managerName = session.profile.manager.name,
        companyName = companyName,
        competitionPoolId = session.competitionPoolId,
        appearance = session.profile.manager.appearance,
    }, {
        ok = function()
            if not started_ or saveServerGeneration ~= serverGeneration_
                or session.generation ~= saveGeneration
                or session.sessionEpoch ~= saveSessionEpoch
                or session.saveRequestId ~= saveRequestId then
                return
            end
            print("[COMPANY SERVER] save ok userId=" .. tostring(session.userId)
                .. " revision=" .. tostring(saveRevision)
                .. " description=" .. tostring(description))
            Audit("persistence.save_succeeded", {
                userId = session.userId,
                sessionEpoch = session.sessionEpoch,
                saveRequestId = saveRequestId,
                revision = saveRevision,
                description = description,
                attempt = session.saveAttempt,
            })
            local queued = session.saveQueued
            local queuedDescription = session.saveDescription or description
            local queuedCallbacks = session.saveCallbacks
            session.saveCallbacks = {}
            session.saving = false
            session.saveStartedAt = nil
            session.saveRetrying = false
            session.saveAttempt = 0
            session.saveState = nil
            session.saveRevision = nil
            session.saveDescription = nil
            session.saveFailureNotifiedAt = 0
            if callback then callback(true, description) end
            if queued then
                session.saveQueued = false
                MarkDirty(session)
                for _, queuedCallback in ipairs(queuedCallbacks) do
                    table.insert(session.saveCallbacks, queuedCallback)
                end
                PersistSession(session, queuedDescription)
                return
            else
                session.dirty = false
                session.dirtyAt = nil
            end
            for _, queuedCallback in ipairs(queuedCallbacks) do queuedCallback(true, description) end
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
            if not started_ or saveServerGeneration ~= serverGeneration_
                or session.generation ~= saveGeneration
                or session.sessionEpoch ~= saveSessionEpoch
                or session.saveRequestId ~= saveRequestId then
                return
            end
            session.saving = false
            session.saveStartedAt = nil
            session.saveRequestId = session.saveRequestId + 1
            MarkDirty(session)
            session.saveRetrying = true
            session.saveAttempt = session.saveAttempt or 1
            if session.saveAttempt < SAVE_RETRY_MAX then
                local backoff = math.min(30, SAVE_RETRY_BASE_SECONDS * (2 ^ (session.saveAttempt - 1)))
                session.saveNextRetryAt = os.clock() + backoff
                if callback then table.insert(session.saveCallbacks, callback) end
                Audit("persistence.save_retry_scheduled", {
                    userId = session.userId,
                    sessionEpoch = session.sessionEpoch,
                    saveRequestId = saveRequestId,
                    revision = saveRevision,
                    attempt = session.saveAttempt,
                    retryIn = backoff,
                    code = code,
                })
                return
            end
            session.saveRetrying = false
            if callback then callback(false, tostring(reason)) end
            local callbacks = session.saveCallbacks
            session.saveCallbacks = {}
            for _, queuedCallback in ipairs(callbacks) do queuedCallback(false, tostring(reason)) end
            -- autosave 兜底多次重试仍失败且玩家在线：通知玩家进度暂未落盘，避免无感丢失。
            -- 节流 10 分钟防刷屏；命令路径已有回滚响应，offline save 玩家已断线，均不重复通知。
            if session.saveDescription == "autosave" and IsCurrentSession(session) then
                local nowClock = os.clock()
                if session.saveFailureNotifiedAt == 0
                    or nowClock - session.saveFailureNotifiedAt >= 600 then
                    session.saveFailureNotifiedAt = nowClock
                    SendSaveStatus(session.connection, false, "云存档暂时保存失败，进度仍在游戏中，将自动重试。")
                end
            end
            session.saveState = nil
            session.saveRevision = nil
            session.saveDescription = nil
            Audit("persistence.save_failed_permanently", {
                userId = session.userId,
                sessionEpoch = session.sessionEpoch,
                saveRequestId = saveRequestId,
                revision = saveRevision,
                attempt = session.saveAttempt,
                code = code,
                reason = tostring(reason),
            })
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
    sim:SetOwnerId(userId)
    sim:SetPlayerProfile(profile)
    sim:SetHotBoardProvider(function()
        return hotBoard_ and hotBoard_:GetEntries() or {}
    end)
    -- 事件热搜提交到全局共享榜（所有玩家竞争同一热搜词位）
    sim:SetHotSubmitter(SubmitGlobalHot)
    -- 热搜运营（加热/压热搜）以运营事件写入全局榜，重建时可重放
    sim:SetHotBoardOperator(function(operatedSim, target, action, value, at)
        return hotBoard_ and hotBoard_:Operate(operatedSim, target, action, value, at) or nil
    end)
    -- 新会话统一正式开局：2 练习生 + 1 制作人、无赠曲，情绪按公司等级解锁
    sim:BootstrapNewGame({})
    nextSessionId_ = nextSessionId_ + 1
    return {
        serverGeneration = serverGeneration_,
        generation = 1,
        loadRequestId = 0,
        saveRequestId = 0,
        connection = connection,
        userId = userId,
        sessionEpoch = serverEpoch_
            .. "-" .. tostring(nextSessionId_),
        snapshotSequence = 0,
        profile = profile,
        simulation = sim,
        revision = 0,
        competitionPoolId = ComputeCompetitionPool(userId),
        lastServerTime = os.time(),
        ready = false,
        loading = true,
        commandBusy = false,
        saving = false,
        saveQueued = false,
        saveCallbacks = {},
        saveFailureNotifiedAt = 0,
        lastManualSaveAt = 0,
        pendingDisconnect = false,
        dirty = false,
        dirtyAt = nil,
        lastAutosaveAt = 0,
        responses = {},
        responseOrder = {},
        commandResults = {},
        commandResultOrder = {},
        commandWindowAt = os.clock(),
        commandCount = 0,
        lastActivityAt = os.clock(),
        inflightCommand = nil,
        saveAttempt = 0,
        saveNextRetryAt = 0,
        saveState = nil,
        saveRevision = nil,
        saveDescription = nil,
        saveCallback = nil,
        saveStartedAt = nil,
        loadStartedAt = os.clock(),
        saveRetrying = false,
        reconnectSnapshotPending = false,
        requestFingerprints = {},
        persistenceOwner = nil,
        pendingCommandResult = nil,
        replacement = nil,
    }
end

local function ResetSession(session, profile)
    session.profile = CompanyProtocol.SanitizeProfile(profile)
    session.simulation:SetPlayerProfile(session.profile)
    session.simulation:SetOwnerId(session.userId)
    session.simulation:SetHotBoardProvider(function()
        return hotBoard_ and hotBoard_:GetEntries() or {}
    end)
    -- 重置后保持事件热搜提交到全局共享榜
    session.simulation:SetHotSubmitter(SubmitGlobalHot)
    -- 重置后保持热搜运营（加热/压热搜）写入全局榜
    session.simulation:SetHotBoardOperator(function(operatedSim, target, action, value, at)
        return hotBoard_ and hotBoard_:Operate(operatedSim, target, action, value, at) or nil
    end)
    session.simulation:BootstrapNewGame({})
    session.simulation:MaybeDailyLogin()
    session.revision = 0
    session.snapshotSequence = 0
    session.responses = {}
    session.responseOrder = {}
    session.commandResults = {}
    session.commandResultOrder = {}
    session.requestFingerprints = {}
    session.persistenceOwner = nil
    session.pendingCommandResult = nil
    session.inflightCommand = nil
    session.lastServerTime = os.time()
    session.ready = true
    session.loading = false
    MarkDirty(session)
    session.reconnectSnapshotPending = false
    print("[COMPANY SERVER] 检测到新档，重置权威经营状态 userId=" .. tostring(session.userId))
    PersistSession(session, "reset save", function(saved)
        if IsCurrentSession(session) and not session.commandBusy then
            SendSnapshot(session)
        end
    end)
end

local function LoadSession(session, clientProfile)
    session.loadStartedAt = os.clock()
    session.loadRequestId = session.loadRequestId + 1
    Audit("persistence.load_started", { userId = session.userId, loadRequestId = session.loadRequestId, revision = session.revision })
    local loadRequestId = session.loadRequestId
    local loadGeneration = session.generation
    local loadServerGeneration = serverGeneration_
    local loadSessionEpoch = session.sessionEpoch
    -- 加载云档后是否以客户端档案回写（旧形象同步标志）
    local profileSyncedFromClient = false
    -- 是否发生竞争池迁移（需要回写新池号）
    local poolMigrated = false
    repository_:Load(session.userId, {
        ok = function(state, revision)
            if not started_ or loadServerGeneration ~= serverGeneration_
                or session.generation ~= loadGeneration
                or session.sessionEpoch ~= loadSessionEpoch
                or session.loadRequestId ~= loadRequestId then
                return
            end
            if type(state) == "table" then
                local validPersistence, persistenceMessage = repository_:ValidateLoadedState(state, revision)
                if not validPersistence then
                    Audit("persistence.revision_mismatch", { userId = session.userId, reason = persistenceMessage, revision = revision })
                end
            end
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
                    -- 经纪人名/公司名/形象只在客户端编辑：同一存档回连时以客户端携带的
                    -- 最新档案为准并回写云端。否则旧存档形象会经快照回传，
                    -- 把房间里的经纪人刷成另一个外形（进入游戏后外形跳变的根因）。
                    -- 云端档缺 profileId（旧版本存档）同样视为可合并：玩家账号一致，
                    -- 客户端编辑态必然是最新的名/公司名/形象。
                    local clientProfileId = type(clientProfile) == "table"
                        and (clientProfile.profileId or "") or ""
                    local serverProfileId = session.profile.profileId or ""
                    if clientProfileId ~= ""
                        and (serverProfileId == "" or serverProfileId == clientProfileId)
                        and CompanyProtocol.ProfilesDiffer(session.profile, clientProfile) then
                        print("[COMPANY SERVER] 云端为旧形象，以客户端档案更新 userId=" .. tostring(session.userId)
                            .. (serverProfileId == "" and "（旧档缺 profileId）" or ""))
                        session.profile = CompanyProtocol.SanitizeProfile(clientProfile)
                        profileSyncedFromClient = true
                    end
                    session.simulation:SetPlayerProfile(session.profile)
                end
                if type(state.competitionPoolId) == "string" then session.competitionPoolId = state.competitionPoolId end
                -- 竞争池规则变更（池数量调整）后旧档自动迁移：赛季分 key 随之切换，
                -- 旧池分数不再参与新榜（ preseason 数据可弃）
                local assignedPool = ComputeCompetitionPool(session.userId)
                if (session.competitionPoolId or "") ~= assignedPool then
                    print("[COMPANY SERVER] 竞争池迁移 " .. tostring(session.competitionPoolId)
                        .. " -> " .. assignedPool .. " userId=" .. tostring(session.userId))
                    session.competitionPoolId = assignedPool
                    poolMigrated = true
                    MarkDirty(session)
                end
                if type(state.persistence) == "table" then
                    local persistedRevision = tonumber(state.persistence.revision)
                    if persistedRevision and persistedRevision ~= tonumber(revision) then
                        Audit("persistence.revision_mismatch", {
                            userId = session.userId,
                            scoreRevision = revision,
                            stateRevision = persistedRevision,
                        })
                    end
                end
                session.lastServerTime = tonumber(state.lastServerTime) or os.time()
                local offlineSeconds = math.max(0, math.min(os.time() - session.lastServerTime, 8 * 3600))
                local imported, message = session.simulation:ImportSaveData(simulationState)
                if imported then
                    if offlineSeconds > 0 then
                        local offlineFrom = tonumber(session.simulation.state.now) or 0
                        local offlineTo = offlineFrom + offlineSeconds
                        SettleOfflineTrendEffects(session, offlineFrom, offlineTo)
                        session.simulation.state.weibo._suppressTrendEffects = true
                        session.simulation:Tick(offlineSeconds)
                        session.simulation.state.weibo._suppressTrendEffects = false
                        MarkDirty(session)
                    end
                    -- 世界时间与离线收益解耦：离线收益最多按 8 小时补算（offlineSeconds 已封顶），
                    -- 但世界时间必须对齐现实时间。否则离线超过 8 小时后，每次载入世界时间只推进
                    -- 封顶的 8 小时，落后量永久累积（离 48h 只推 8h），客户端顶栏时钟会先显示
                    -- 本地真实时间、快照到达后跳到「过去」且再也追不回来。
                    local realNow = os.time()
                    if math.floor(tonumber(session.simulation.state.now) or 0) ~= realNow then
                        session.simulation.state.now = realNow
                        session.simulation.state.lastTickAt = realNow
                        MarkDirty(session)
                    end
                    -- 每日登录星光奖励：按现实日期判定，服务器权威发放
                    session.simulation:MaybeDailyLogin()
                else
                    print("[COMPANY SERVER] import failed, rebuild save: " .. tostring(message))
                    session.simulation:BootstrapNewGame({})
                    session.simulation:MaybeDailyLogin()
                    session.simulation:SetPlayerProfile(session.profile)
                    needsBootstrapSave = true
                end
            else
                needsBootstrapSave = true
            end
            session.revision = tonumber(revision) or 0
            if type(state) == "table" then
                RestoreCommandResults(session, state.commandResults)
            end
            session.loading = false
            session.loadStartedAt = nil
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
            Audit("persistence.load_succeeded", { userId = session.userId, loadRequestId = loadRequestId, revision = session.revision })
            if needsBootstrapSave or profileSyncedFromClient or poolMigrated then
                MarkDirty(session)
                PersistSession(session, profileSyncedFromClient and "sync client profile" or "bootstrap company state")
            end
            -- 会话就绪后立即同步竞争池（不等 60s 定时 tick）：
            -- 拉取完成会主动推送快照，玩家进游戏后几秒内榜单即可出现真实对手。
            FetchRealPool(session.competitionPoolId)
        end,
        error = function(code, reason)
            if not started_ or loadServerGeneration ~= serverGeneration_
                or session.generation ~= loadGeneration
                or session.sessionEpoch ~= loadSessionEpoch
                or session.loadRequestId ~= loadRequestId then
                return
            end
            session.loading = false
            session.loadStartedAt = nil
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
            Audit("persistence.load_failed", { userId = session.userId, loadRequestId = loadRequestId, code = code, reason = tostring(reason) })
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
    Audit("session.replacement_pending", { userId = session.userId, candidateKey = candidateKey })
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
    Audit("session.reconnect_rejected", { connectionKey = connectionKey })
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
    Audit("session.replacement_finalized", { userId = session.userId, reason = reason, sessionEpoch = session.sessionEpoch })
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
    if lifecycle_ ~= "running" then
        local connection = eventData:GetPtr("Connection", "Connection")
        SendServerDraining(connection, "bootstrap")
        Audit("session.ready_rejected_draining", {})
        return
    end
    local connection = eventData:GetPtr("Connection", "Connection")
    local userId = GetUserId(connection)
    if not connection then return end
    if not userId then
        Audit("session.ready_rejected_auth", {})
        SendJson(connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
            ok = false,
            requestId = "bootstrap",
            retryable = true,
            message = "服务器身份认证尚未完成，请重试同步。",
        })
        return
    end
    if eventData:GetInt("ProtocolVersion") ~= CompanyProtocol.VERSION then
        Audit("session.ready_rejected_protocol", {
            protocolVersion = eventData:GetInt("ProtocolVersion"),
            expectedProtocolVersion = CompanyProtocol.VERSION,
        })
        SendJson(connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
            ok = false,
            requestId = "bootstrap",
            message = "客户端经营协议版本不兼容。",
        })
        return
    end
    local profileEncoded = eventData:GetString("Profile")
    if type(profileEncoded) ~= "string" or #profileEncoded > CompanyProtocol.LIMITS.maxProfileBytes then
        Audit("session.ready_rejected_profile", { profileBytes = type(profileEncoded) == "string" and #profileEncoded or -1 })
        SendJson(connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
            ok = false, requestId = "bootstrap", code = "profile_too_large", retryable = false,
            message = "玩家档案数据过大。",
        })
        return
    end
    local decoded, profile = pcall(cjson.decode, profileEncoded)
    profile = CompanyProtocol.SanitizeProfile(decoded and profile or {})
    local key = ConnectionKey(connection)
    local active = sessionsByUserId_[userId]
    -- 客户端重连凭据：CLIENT_READY 携带的本地会话纪元（首次登录为空串）
    local clientEpoch = eventData:GetString("SessionEpoch")
    if not active and CountSessions() >= MAX_SESSIONS then
        Audit("session.ready_rejected_capacity", { sessionCount = CountSessions(), maxSessions = MAX_SESSIONS })
        SendJson(connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
            ok = false, requestId = "bootstrap", code = "server_busy", retryable = true,
            retryAfterMs = 5000, message = "当前在线人数已满，请稍后重试。",
        })
        return
    end
    if active and active.connection and active.connection ~= connection then
        -- 会话纪元过期：旧设备的会话已被当前连接接管（引擎层顶号直接断开旧连接，
        -- 应用层 replacement 流程可能未及建立）。此时旧设备重连应拒绝并下发 Notice
        -- 让其进入黑屏锁定，绝不能让它反过来顶掉当前权威设备。
        if clientEpoch ~= "" and active.sessionEpoch and clientEpoch ~= active.sessionEpoch then
            Audit("session.ready_rejected_stale_epoch", { userId = userId })
            BeginRejectedReconnect(connection, key)
            return
        end
        if IsReconnectConnection(connection) then
            BeginRejectedReconnect(connection, key)
            return
        end
        if not active.replacement then
            BeginSessionReplacement(active, connection, key, profile)
        end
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
        -- 重连/顶号：客户端档案可能比会话内的更新（上一段会话中的形象编辑），
        -- 以客户端为准刷新会话形象并回写云端，避免快照把房间里的经纪人刷回旧外形。
        -- 云端档缺 profileId（旧版本存档）同样视为可合并。
        if newProfileId ~= ""
            and (oldProfileId == "" or newProfileId == oldProfileId)
            and CompanyProtocol.ProfilesDiffer(active.profile, profile) then
            print("[COMPANY SERVER] 重连同步玩家档案 userId=" .. tostring(active.userId)
                .. (oldProfileId == "" and "（旧档缺 profileId）" or ""))
            active.profile = CompanyProtocol.SanitizeProfile(profile)
            active.simulation:SetPlayerProfile(active.profile)
            MarkDirty(active)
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
    Audit("session.created", { userId = userId, sessionCount = CountSessions() + 1, profileId = profile.profileId })
    sessions_[key] = session
    sessionsByUserId_[userId] = session
    local function BeginLoad()
        LoadSession(session, profile)
    end
    if hotBoard_ then
        hotBoard_:EnsureReady(session.simulation.state.now, BeginLoad)
    else
        BeginLoad()
    end
end

local function HandleCommandResultQuery(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    local session = connection and sessions_[ConnectionKey(connection)] or nil
    if not session or not session.ready then return end
    local requestId = eventData:GetString("RequestId")
    if not CompanyProtocol.IsValidRequestId(requestId) then return end
    if lifecycle_ ~= "running" then
        SendServerDraining(connection, requestId)
        Audit("command.rejected_draining", { userId = session.userId, requestId = requestId })
        return
    end
    session.lastActivityAt = os.clock()
    if not IsRequestAllowed(session) then
        Audit("command.rate_limited", { userId = session.userId, requestId = requestId })
        SendCommandResponse(session, {
            ok = false, requestId = requestId, code = "rate_limited", retryable = true,
            retryAfterMs = 250, message = "操作过于频繁，请稍后重试。",
        })
        return
    end
    local cached = session.commandResults[requestId] or session.responses[requestId]
    if cached then
        local response = {}
        for key, value in pairs(cached) do response[key] = value end
        response.query = true
        response.resultKnown = true
        SendCommandResponse(session, response)
        return
    end
    if session.inflightCommand and session.inflightCommand.requestId == requestId then
        SendCommandResponse(session, {
            ok = false, requestId = requestId, query = true, resultKnown = true,
            status = session.inflightCommand.status or "pending", retryable = true,
            message = "命令正在持久化，请稍候查询。",
        })
        return
    end
    SendCommandResponse(session, {
        ok = false,
        requestId = requestId,
        query = true,
        resultKnown = false,
        status = "unknown",
        message = "服务器暂未找到该命令结果，请勿重复提交。",
    })
end

local function HandleCommandRequest(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    local session = connection and sessions_[ConnectionKey(connection)] or nil
    if not session or not session.ready then return end
    if lifecycle_ ~= "running" then
        SendServerDraining(connection, "unknown")
        Audit("command.rejected_draining", {})
        return
    end
    local requestEncoded = eventData:GetString("Request")
    if type(requestEncoded) ~= "string" or #requestEncoded > MAX_REQUEST_BYTES then
        SendCommandResponse(session, {
            ok = false, requestId = "unknown", code = "request_too_large", retryable = false,
            message = "命令请求数据过大。",
        })
        return
    end
    local decoded, payload = pcall(cjson.decode, requestEncoded)
    if not decoded or type(payload) ~= "table" then return end
    local requestId = tostring(payload.requestId or "")
    if not CompanyProtocol.IsValidRequestId(requestId) then return end
    session.lastActivityAt = os.clock()
    if not IsRequestAllowed(session) then
        SendCommandResponse(session, {
            ok = false, requestId = requestId, code = "rate_limited", retryable = true,
            retryAfterMs = 250, message = "操作过于频繁，请稍后重试。",
        })
        return
    end
    if session.replacement then
        SendCommandResponse(session, {
            ok = false,
            requestId = requestId,
            message = "账号正在切换到其他设备，当前操作已取消。",
        })
        return
    end
    local cached = session.commandResults[requestId] or session.responses[requestId]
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

    local command = commandOrMessage
    local normalizedParams = arguments[1]
    local fingerprint = SafeCommandFingerprint(command, normalizedParams)
    local previousFingerprint = session.requestFingerprints[requestId]
    if previousFingerprint and previousFingerprint ~= fingerprint then
        local response = {
            ok = false, requestId = requestId, code = "request_id_reused", retryable = false,
            message = "命令请求编号已用于其他参数，不能重复使用。",
        }
        RememberResponse(session, requestId, response)
        SendCommandResponse(session, response)
        return
    end
    session.requestFingerprints[requestId] = fingerprint
    session.commandBusy = true
    session.inflightCommand = { requestId = requestId, command = command, fingerprint = fingerprint, status = "executing" }
    local beforeState = session.simulation:ExportSaveData()
    local method = session.simulation[command]
    if type(method) ~= "function" then
        session.commandBusy = false
        session.inflightCommand = nil
        local response = { ok = false, requestId = requestId, message = "经营命令未实现：" .. tostring(command) }
        RememberResponse(session, requestId, response)
        SendCommandResponse(session, response)
        return
    end
    -- New protocol: arguments = { payloadTable }
    local callOk, commandOk, message, result = pcall(function()
        return method(session.simulation, table.unpack(arguments))
    end)
    if not callOk then
        session.commandBusy = false
        session.inflightCommand = nil
        local response = { ok = false, requestId = requestId, code = "command_exception", retryable = false,
            message = "服务器执行经营命令时发生异常。" }
        RememberResponse(session, requestId, response)
        Audit("command.exception", { userId = session.userId, requestId = requestId, command = command, error = tostring(commandOk) })
        print("[COMPANY SERVER] command exception userId=" .. tostring(session.userId)
            .. " requestId=" .. requestId .. " command=" .. command .. " error=" .. tostring(commandOk))
        SendCommandResponse(session, response)
        return
    end
    if not commandOk then
        session.commandBusy = false
        session.inflightCommand = nil
        local response = { ok = false, requestId = requestId, message = message }
        RememberResponse(session, requestId, response)
        SendCommandResponse(session, response)
        return
    end
    if not message then message = "操作完成" end
    session.revision = session.revision + 1
    MarkDirty(session)
    session.inflightCommand.status = "saving"
    local pendingResponse = {
        ok = true,
        requestId = requestId,
        message = message,
        revision = session.revision,
        result = result,
    }
    Audit("command.executed", {
        userId = session.userId,
        sessionEpoch = session.sessionEpoch,
        requestId = requestId,
        command = command,
        revision = session.revision,
        fingerprint = fingerprint,
    })
    session.pendingCommandResult = pendingResponse
    -- 命令已在服务器本地生效：先广播权威快照、再回命令响应，玩家无需等待云端持久化即可看到结果；
    -- 云端保存异步进行，若保存失败会回滚并补发失败响应与纠正快照。
    RememberResponse(session, requestId, pendingResponse)
    SendSnapshot(session)
    SendCommandResponse(session, pendingResponse)
    PersistSession(session, "run command " .. command, function(saved, reason)
        session.commandBusy = false
        session.inflightCommand = nil
        if not saved then
            session.pendingCommandResult = nil
            session.saveRetrying = false
            RemoveCommandResult(session, requestId)
            ForgetResponse(session, requestId)
            session.simulation:ImportSaveData(beforeState)
            session.revision = math.max(0, session.revision - 1)
            local response = { ok = false, requestId = requestId, message = "服务器保存失败，操作已回滚：" .. tostring(reason) }
            RememberResponse(session, requestId, response)
            Audit("command.rolled_back", { userId = session.userId, requestId = requestId, command = command, reason = tostring(reason) })
            SendCommandResponse(session, response)
            SendSnapshot(session)
            return
        end
        RememberCommandResult(session, pendingResponse)
        session.pendingCommandResult = nil
        Audit("command.committed", { userId = session.userId, requestId = requestId, command = command, revision = pendingResponse.revision })
        -- 响应与权威快照已提前广播，这里只需完成持久化提交
    end)
end

-- ===== 手动存档（玩家主动上传经营进度到云端） =====
local function HandleSaveRequest(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    local session = connection and sessions_[ConnectionKey(connection)] or nil
    if not session or not session.ready or session.replacement then return end
    if lifecycle_ ~= "running" then
        SendSaveStatus(connection, false, "服务器正在维护，请稍后重试。")
        return
    end
    -- 节流：防止连点刷写云端
    local nowClock = os.clock()
    if session.lastManualSaveAt
        and nowClock - session.lastManualSaveAt < MANUAL_SAVE_MIN_INTERVAL_SECONDS then
        SendSaveStatus(connection, false, "保存过于频繁，请稍后再试。")
        return
    end
    session.lastManualSaveAt = nowClock
    -- PersistSession 内部会合并正在进行的保存（排队），保存完成后回调回执结果
    PersistSession(session, "manual save", function(saved, reason)
        if not saved then
            SendSaveStatus(connection, false, "云存档保存失败，请稍后重试：" .. tostring(reason))
            return
        end
        SendSaveStatus(connection, true, "经营进度已保存。")
    end)
end

-- ===== 真实玩家竞争池（全服赛季排行，无 NPC 假对手） =====
local realPoolCache_ = {}
local realPoolPending_ = {}

--- 竞争池指纹：条目数 + 每条 (userId, score)。人数不变但分数/名次变化也能检出。
local function RealPoolFingerprint(entries)
    local parts = { tostring(#entries) }
    for i, entry in ipairs(entries) do
        parts[#parts + 1] = tostring(entry.userId) .. ":" .. tostring(entry.score)
    end
    return table.concat(parts, "|")
end

local function ApplyRealPoolToSessions(poolId, entries)
    local fingerprint = RealPoolFingerprint(entries)
    for _, session in pairs(sessionsByUserId_) do
        if (session.competitionPoolId or "default") == poolId and session.ready then
            session.realPool = entries
            if session.simulation and session.simulation.state then
                session.simulation.state.rankings = session.simulation.state.rankings or {}
                session.simulation.state.rankings.realPool = entries
            end
            -- 竞争池数据变化（新入池、出池、分数变动）都要尽快到达客户端：标记脏 + 择机主动推快照。
            -- 否则要等最长一个 autosave 周期（数分钟），玩家榜上的对手分数长期是旧值。
            if #entries > 0 and fingerprint ~= (session.realPoolFingerprint or "") then
                session.realPoolFingerprint = fingerprint
                MarkDirty(session)
                if not session.commandBusy and not session.saving and not session.replacement then
                    SendSnapshot(session)
                end
            end
        end
    end
end

--- 从 serverCloud 拉取某竞争池的全服赛季排行（真实玩家），写缓存并应用到同池全部活跃会话
--- （赋值给文件顶部的前向声明：LoadSession 完成后会立即调用本函数）
FetchRealPool = function(poolId)
    if realPoolPending_[poolId] then return end
    local leaderboardKey = repository_:GetLeaderboardKey(CompanyProtocol.SEASON_ID, poolId)
    realPoolPending_[poolId] = true
    serverCloud:GetRankList(leaderboardKey, 1, RANKING_SYNC_TOP_N, {
        ok = function(rankList)
            realPoolPending_[poolId] = nil
            local entries, userIds = {}, {}
            for _, item in ipairs(rankList or {}) do
                local score = item.iscore and item.iscore[leaderboardKey] or 0
                -- 分数为 0（初始玩家/无经营数据）不入竞争池：排行榜必须有数据才能上
                if tonumber(score) > 0 then
                    local uid = item.userId or item.player
                    table.insert(userIds, uid)
                    table.insert(entries, {
                        name = "经纪人",
                        company = "娱乐公司",
                        score = score,
                        me = false, -- 由下方 MarkMe 按同池会话 userId 统一标记
                        userId = tostring(uid),
                    })
                end
            end
            -- me 标记：同池会话中 userId 匹配的条目标记为自己
            local function MarkMe(entries)
                local myIds = {}
                for _, session in pairs(sessionsByUserId_) do
                    if (session.competitionPoolId or "default") == poolId then
                        myIds[tostring(session.userId)] = true
                    end
                end
                for _, entry in ipairs(entries) do
                    entry.me = myIds[entry.userId] == true
                end
            end
            local function Apply()
                MarkMe(entries)
                realPoolCache_[poolId] = { at = os.time(), entries = entries }
                ApplyRealPoolToSessions(poolId, entries)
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
                            end
                        end
                        Apply()
                    end,
                    error = function() Apply() end,
                })
            else
                Apply()
            end
        end,
        error = function(code, reason)
            realPoolPending_[poolId] = nil
            print("[COMPANY SERVER] 竞争池排行拉取失败 pool=" .. tostring(poolId) .. " code=" .. tostring(code) .. " reason=" .. tostring(reason))
        end,
    })
end

--- 定期同步各活跃竞争池的真实玩家排行（排行榜展示 / 周评级竞争池）
local function SyncRealRankingPools()
    local poolIds = {}
    for _, session in pairs(sessionsByUserId_) do
        if session.ready then
            poolIds[session.competitionPoolId or "default"] = true
        end
    end
    for poolId in pairs(poolIds) do
        local cache = realPoolCache_[poolId]
        if cache and os.time() - cache.at < RANKING_SYNC_SECONDS then
            ApplyRealPoolToSessions(poolId, cache.entries)
        else
            FetchRealPool(poolId)
        end
    end
end

-- 心跳保活：客户端每 30 秒 PING 一次，立即回 PONG 保持连接双向活跃；
-- 挂机（无操作/无状态推进）时连接上因此仍有流量，WebSocket 空闲连接不会被网关超时切断。
local function HandleHeartbeatPing(_, eventData)
    local connection = eventData:GetPtr("Connection", "Connection")
    if not connection then return end
    local data = VariantMap()
    data["ServerTime"] = Variant(os.time())
    connection:SendRemoteEvent(CompanyProtocol.EVENTS.HEARTBEAT_PONG, true, data)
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
            Audit("session.replacement_candidate_disconnected", { userId = pendingSession.userId })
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
        Audit("session.disconnected", { userId = session.userId, dirty = session.dirty, saving = session.saving })
        PersistSession(session, "offline save", function(saved)
            if saved and sessionsByUserId_[session.userId] == session and session.connection == nil then
                sessionsByUserId_[session.userId] = nil
            end
        end)
    elseif not session.saving then
        sessionsByUserId_[session.userId] = nil
    end
end

local function HandleUpdate(_, eventData)
    local delta = eventData:GetFloat("TimeStep")
    if lifecycle_ == "draining" then
        drainElapsed_ = drainElapsed_ + delta
        for _, session in pairs(sessionsByUserId_) do
        if session.loading and session.loadStartedAt
            and os.clock() - session.loadStartedAt >= LOAD_TIMEOUT_SECONDS then
                session.loadRequestId = session.loadRequestId + 1
                session.loading = false
                session.loadStartedAt = nil
                Audit("persistence.load_timeout", { userId = session.userId, loadRequestId = session.loadRequestId })
                print("[COMPANY SERVER] load timeout userId=" .. tostring(session.userId))
                if session.connection then
                    SendJson(session.connection, CompanyProtocol.EVENTS.COMMAND_RESPONSE, "Response", {
                        ok = false, requestId = "bootstrap", code = "load_timeout", retryable = true,
                        message = "服务器加载超时，请重新连接。",
                    })
                    sessions_[ConnectionKey(session.connection)] = nil
                    session.connection = nil
                end
                if sessionsByUserId_[session.userId] == session then
                    sessionsByUserId_[session.userId] = nil
                end
            end
            if session.saving and session.saveStartedAt
                and os.clock() - session.saveStartedAt >= SAVE_TIMEOUT_SECONDS then
                session.saving = false
                session.saveStartedAt = nil
                session.saveRequestId = session.saveRequestId + 1
                MarkDirty(session)
                session.saveRetrying = true
                session.saveNextRetryAt = os.clock() + SAVE_RETRY_BASE_SECONDS
                Audit("persistence.save_timeout", { userId = session.userId, saveRequestId = session.saveRequestId })
                print("[COMPANY SERVER] save timeout userId=" .. tostring(session.userId))
            end
            if session.saveRetrying and not session.saving
                and os.clock() >= (session.saveNextRetryAt or 0) then
                PersistSession(session, session.saveDescription or "shutdown retry")
            elseif session.ready and session.dirty and not session.commandBusy and not session.saving
                and not session.saveRetrying then
                session.revision = session.revision + 1
                PersistSession(session, "shutdown drain")
            end
        end
        if DrainCompleted() then
            Audit("company_server.drain_completed", { elapsedSeconds = drainElapsed_, sessionCount = CountSessions() })
            print("[COMPANY SERVER] drain completed")
            FinalizeStop()
        elseif drainElapsed_ >= DRAIN_DEADLINE_SECONDS then
            Audit("company_server.drain_timeout", { elapsedSeconds = drainElapsed_, sessionCount = CountSessions() })
            print("[COMPANY SERVER] drain timeout; forcing shutdown")
            FinalizeStop()
        end
        return
    end
    for connectionKey, pending in pairs(pendingClientDisconnects_) do
        pending.elapsed = pending.elapsed + delta
        if pending.elapsed >= SESSION_REPLACEMENT_ACK_TIMEOUT_SECONDS then
            pendingClientDisconnects_[connectionKey] = nil
            print("[COMPANY SERVER] rejected reconnect expired connection=" .. tostring(connectionKey))
        end
    end
    local firstReady = nil
    for _, session in pairs(sessionsByUserId_) do
        if session.saveRetrying and not session.saving
            and os.clock() >= (session.saveNextRetryAt or 0) then
            PersistSession(session, session.saveDescription or "save retry")
        end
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
            if changed then MarkDirty(session) end
            if not firstReady then firstReady = session end
        end
    end
    -- 用任一活跃会话的游戏时间驱动全局热搜衰减（所有会话共用同一张榜）
    if firstReady then
        AdvanceSharedHot(firstReady.simulation)
    end
    -- 定期同步全服真实玩家竞争池（排行榜展示 / 周评级竞争池）
    rankingSyncElapsed_ = rankingSyncElapsed_ + delta
    if rankingSyncElapsed_ >= RANKING_SYNC_SECONDS then
        rankingSyncElapsed_ = 0
        SyncRealRankingPools()
    end
    -- autosave 变更聚合 + 节流：
    --  1) dirty 已持续超过聚合窗口（窗口内多次变更合并为一次保存）
    --  2) 距上次 autosave 超过兜底周期（防止游戏持续推进导致每帧落盘）
    --  玩家命令路径仍即时保存，autosave 仅兜底纯游戏推进的进度。
    for _, session in pairs(sessionsByUserId_) do
        if session.ready and session.dirty and not session.replacement
            and not session.commandBusy and not session.saving then
            local now = os.clock()
            local dirtyAge = now - (session.dirtyAt or now)
            if dirtyAge >= AUTOSAVE_AGGREGATE_SECONDS
                and now - session.lastAutosaveAt >= AUTOSAVE_SECONDS then
                session.lastAutosaveAt = now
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
    local persistentWorldKey = tostring(rawget(_G, "PERSISTENT_WORLD_KEY") or "")
    if persistentWorldKey == "" then
        print("[COMPANY SERVER] warning: PERSISTENT_WORLD_KEY 为空，当前实例未按常驻服启动。")
    else
        print("[COMPANY SERVER] initializing persistent authority service world=" .. persistentWorldKey)
    end
    serverGeneration_ = serverGeneration_ + 1
    scene_ = Scene()
    repository_ = ServerCompanyRepository.New(serverCloud)
    hotBoard_ = GlobalHotBoard.New(serverCloud)
    CompanyProtocol.RegisterServerEvents()
    eventNode_ = Node()
    eventHost_ = eventNode_:CreateScriptObject("LuaScriptObject")
    eventHost_:SubscribeToEvent(CompanyProtocol.EVENTS.CLIENT_READY, function(_, _, eventData) HandleClientReady("ClientReady", eventData) end)
    eventHost_:SubscribeToEvent(CompanyProtocol.EVENTS.COMMAND_REQUEST, function(_, _, eventData) HandleCommandRequest("CommandRequest", eventData) end)
    eventHost_:SubscribeToEvent(CompanyProtocol.EVENTS.COMMAND_RESULT_QUERY, function(_, _, eventData) HandleCommandResultQuery("CommandResultQuery", eventData) end)
    eventHost_:SubscribeToEvent(CompanyProtocol.EVENTS.SESSION_REPLACED_ACK, function(_, _, eventData) HandleSessionReplacedAck("SessionReplacedAck", eventData) end)
    eventHost_:SubscribeToEvent(CompanyProtocol.EVENTS.SAVE_REQUEST, function(_, _, eventData) HandleSaveRequest("SaveRequest", eventData) end)
    eventHost_:SubscribeToEvent(CompanyProtocol.EVENTS.HEARTBEAT_PING, function(_, _, eventData) HandleHeartbeatPing("HeartbeatPing", eventData) end)
    eventHost_:SubscribeToEvent("ClientDisconnected", function(_, _, eventData) HandleClientDisconnected("ClientDisconnected", eventData) end)
    eventHost_:SubscribeToEvent("Update", function(_, _, eventData) HandleUpdate("Update", eventData) end)
    started_ = true
    lifecycle_ = "running"
    drainElapsed_ = 0
    print("[COMPANY SERVER] authority service started season=" .. CompanyProtocol.SEASON_ID)
    return true
end

FinalizeStop = function()
    lifecycle_ = "stopped"
    started_ = false
    serverGeneration_ = serverGeneration_ + 1
    if eventHost_ then eventHost_:UnsubscribeFromAllEvents() end
    if eventNode_ then eventNode_:Dispose() end
    eventHost_ = nil
    eventNode_ = nil
    pendingReplacementsByConnectionKey_ = {}
    pendingClientDisconnects_ = {}
    for _, session in pairs(sessionsByUserId_) do
        session.generation = session.generation + 1
        session.saveRequestId = session.saveRequestId + 1
        session.pendingDisconnect = true
        session.replacement = nil
        session.connection = nil
    end
    sessions_ = {}
    sessionsByUserId_ = {}
    drainElapsed_ = 0
    if hotBoard_ then
        hotBoard_:WriteSnapshot()
        hotBoard_ = nil
    end
    Audit("company_server.stopped", {})
    if scene_ then
        print("[COMPANY SERVER] authority service stopped; scene release deferred")
    end
    repository_ = nil
    scene_ = nil
end

DrainCompleted = function()
    for _, session in pairs(sessionsByUserId_) do
        if session.commandBusy or session.saving or session.dirty or session.saveRetrying then
            return false
        end
    end
    return true
end

function CompanyServer.Stop()
    if not started_ or lifecycle_ == "stopped" then return end
    if lifecycle_ == "draining" then return end
    lifecycle_ = "draining"
    drainElapsed_ = 0
    Audit("company_server.drain_started", { sessionCount = CountSessions(), deadlineSeconds = DRAIN_DEADLINE_SECONDS })
    print("[COMPANY SERVER] drain started sessions=" .. tostring(CountSessions()))
    for _, session in pairs(sessionsByUserId_) do
        session.replacement = nil
        if session.ready and session.dirty and not session.saving and not session.commandBusy then
            session.revision = session.revision + 1
            PersistSession(session, "shutdown drain")
        end
    end
    if DrainCompleted() then
        FinalizeStop()
    end
end

return CompanyServer
