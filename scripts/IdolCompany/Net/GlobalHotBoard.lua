-- 全服共享趋势：事件追加到时间桶，Top 30 由事件日志重建。
local WeiboService = require("IdolCompany.Domain.WeiboService")
local Time = require("IdolCompany.Core.Time")
local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")

local HOT_BOARD_OWNER = "0"
local HOT_BOARD_KEY_PREFIX = "idol_company_hot_board_"
local EVENT_BUCKET_SECONDS = 3600
local EVENT_LOOKBACK_BUCKETS = 24
local EVENT_LOG_KEY_PREFIX = "idol_company_hot_events_"
local SYNC_INTERVAL_SECONDS = 20

local GlobalHotBoard = {}
GlobalHotBoard.__index = GlobalHotBoard

--- 事件桶 key：环形复用（bucket % EVENT_LOOKBACK_BUCKETS）。
-- 只回溯最近 24 桶，旧桶数据永不读取，若 key 无限增长会造成云端存储爆炸；
-- 取模后每 24 小时覆盖一轮，旧事件被自然覆盖，存储有界。
local function EventBucketKey(timestamp)
    local bucket = math.floor((tonumber(timestamp) or 0) / EVENT_BUCKET_SECONDS)
    return EVENT_LOG_KEY_PREFIX .. tostring(CompanyProtocol.SEASON_ID) .. "_" .. tostring(bucket % EVENT_LOOKBACK_BUCKETS)
end

--- 事件时间是否在回溯窗口内（环形桶可能残留窗口外旧事件，读取时过滤）
local function InLookbackWindow(timestamp, now)
    local at = tonumber(timestamp) or 0
    if at <= 0 then return true end
    return at > (tonumber(now) or 0) - EVENT_LOOKBACK_BUCKETS * EVENT_BUCKET_SECONDS
end

local function EntryKey(entry)
    return tostring(entry.eventId or entry.eventKey or ((entry.source or "event") .. "|" .. tostring(entry.text or "")))
end

local function LifecycleKey(entry)
    return EntryKey(entry) .. "|" .. tostring(entry.activeSince or entry.enteredAt or entry.at or 0)
end

local function EventSnapshot(entry)
    return {
        eventId = entry.eventId or entry.eventKey,
        eventKey = entry.eventKey,
        ownerId = entry.ownerId,
        source = entry.source,
        kind = entry.kind,
        text = entry.text,
        heat = entry.peakHeat or entry.heat,
        at = entry.at,
        activeSince = entry.activeSince or entry.at,
        -- 热搜运营事件（加热/压热搜）专用：op 区分操作类型
        op = entry.op,
        groupId = entry.groupId,
        releaseId = entry.releaseId,
        songId = entry.songId,
        groupName = entry.groupName,
        groupStyle = entry.groupStyle,
        songTitle = entry.songTitle,
        albumTitle = entry.albumTitle,
        memberName = entry.memberName,
        detail = entry.detail,
        tone = entry.tone,
        targetType = entry.targetType,
        targetId = entry.targetId,
        feedback = entry.feedback,
    }
end

function GlobalHotBoard.New(cloud)
    local self = setmetatable({}, GlobalHotBoard)
    self.cloud = cloud
    self.key = HOT_BOARD_KEY_PREFIX .. tostring(CompanyProtocol.SEASON_ID)
    self.board = nil
    self.syncing = false
    self.pendingSync = false
    self.nextSyncAt = 0
    self.ready = false
    self.readyLoading = false
    self.readyCallbacks = {}
    self.historyLimit = 2000
    self.pendingEvents = {}
    self.eventLog = {}
    self.lifecycleHistory = {}
    return self
end

function GlobalHotBoard:EnsureBoard()
    if not self.board then
        self.board = WeiboService.InitializeDefaultHot({ hot = {}, _seq = 0, history = {} })
    end
    self.board.history = self.board.history or {}
    return self.board
end

function GlobalHotBoard:GetEntries()
    local board = self:EnsureBoard()
    return board.hot or {}
end

function GlobalHotBoard:GetHistory()
    return self:EnsureBoard().history
end

function GlobalHotBoard:RecordHistory(entry, enteredAt, exitedAt, reason)
    if not entry or not entry.eventKey then return end
    local history = self:GetHistory()
    local entered = tonumber(enteredAt) or tonumber(entry.activeSince) or tonumber(entry.at) or 0
    local exited = tonumber(exitedAt) or 0
    for _, old in ipairs(history) do
        if old.eventKey == entry.eventKey
            and tonumber(old.enteredAt) == entered
            and tonumber(old.exitedAt) == exited then
            return
        end
    end
    -- 瘦身：history 只服务「离线趋势结算」与「上榜历史查询」，
    -- 保留趋势结算必需字段（ownerId/时间/heat/tone/target*），
    -- 丢弃 detail/feedback/songTitle 等长文本，控制快照体积（上限 2000 条）。
    local record = {
        eventKey = entry.eventKey,
        eventId = entry.eventId,
        ownerId = entry.ownerId,
        source = entry.source,
        kind = entry.kind,
        text = entry.text,
        tone = entry.tone,
        heat = entry.peakHeat or entry.heat,
        targetType = entry.targetType,
        targetId = entry.targetId,
        groupId = entry.groupId,
        releaseId = entry.releaseId,
        enteredAt = entered,
        activeSince = entered,
        exitedAt = exited,
        removedAt = exited,
        removeReason = reason,
    }
    table.insert(history, record)
    while #history > self.historyLimit do table.remove(history, 1) end
end

function GlobalHotBoard:GetEntriesForInterval(ownerId, fromTime, toTime)
    local from = tonumber(fromTime) or 0
    local to = tonumber(toTime) or from
    local result = {}
    local seen = {}
    local function Add(entry, enteredAt, exitedAt)
        if tostring(entry.ownerId or "") ~= tostring(ownerId or "") then return end
        local entered = tonumber(enteredAt) or tonumber(entry.activeSince) or tonumber(entry.at) or 0
        local exited = tonumber(exitedAt) or tonumber(entry.removedAt) or math.huge
        if entered >= to or exited <= from then return end
        local key = EntryKey(entry) .. "|" .. tostring(entered)
        if seen[key] then return end
        seen[key] = true
        table.insert(result, entry)
    end
    for _, entry in ipairs(self:GetEntries()) do
        Add(entry, entry.activeSince, entry.removedAt)
    end
    for _, record in ipairs(self:GetHistory()) do
        Add(record, record.enteredAt or record.activeSince, record.exitedAt or record.removedAt)
    end
    return result
end

function GlobalHotBoard:PublishEvent(event)
    if not self.cloud or not event then return false end
    if self.pendingEvents[EntryKey(event)] then return true end
    self.pendingEvents[EntryKey(event)] = EventSnapshot(event)
    local commit = self.cloud:BatchCommit("记录全服趋势事件")
    commit:ListAdd(HOT_BOARD_OWNER, EventBucketKey(event.at), EventSnapshot(event))
    commit:ScoreAddInt(HOT_BOARD_OWNER, EventBucketKey(event.at) .. "_version", 1)
    commit:Commit({
        ok = function()
            self.eventLog[EntryKey(event)] = EventSnapshot(event)
            self.pendingEvents[EntryKey(event)] = nil
        end,
        error = function(code, reason)
            print("[HOT BOARD] 趋势事件写入失败：code=" .. tostring(code) .. " reason=" .. tostring(reason))
        end,
    })
    return true
end

function GlobalHotBoard:Submit(sim, candidate)
    local board = self:EnsureBoard()
    if not candidate or not candidate.eventId then return nil end
    local eventKey = EntryKey(candidate)
    if self.pendingEvents[eventKey] then return WeiboService.ApplyHotEntry(board, candidate) end
    self:PublishEvent(candidate)
    local before = {}
    for _, entry in ipairs(board.hot or {}) do before[LifecycleKey(entry)] = entry end
    local item = WeiboService.ApplyHotEntry(board, candidate)
    local after = {}
    for _, entry in ipairs(board.hot or {}) do after[LifecycleKey(entry)] = entry end
    local now = tonumber(candidate and candidate.at) or tonumber(sim and sim.state and sim.state.now) or 0
    for key, entry in pairs(before) do
        if not after[key] then
            self:RecordHistory(entry, entry.activeSince or entry.at, now, "displaced")
        end
    end
    self:TrySync(sim)
    return item
end

--- 热搜运营：对榜内词条花钱干预（action："boost" 加热 / "suppress" 压热搜）。
-- value：boost = 干预后的新绝对热度（max 合并）；suppress = 压后热度锚点（min 合并，幂等）。
-- 运营以独立事件进入事件日志（TrySync 重建时可重放），eventId 带后缀避免与原事件
-- 在 pendingEvents/eventLog 去重表中冲突；应用与 Submit 同款：先落事件再改 live 榜。
function GlobalHotBoard:Operate(sim, target, action, value, at)
    local board = self:EnsureBoard()
    if not target or (action ~= "boost" and action ~= "suppress") then return nil end
    local event = WeiboService.MakeTrendOpEvent(target, action, value, at)
    self:PublishEvent(event)
    local before = {}
    for _, entry in ipairs(board.hot or {}) do before[LifecycleKey(entry)] = entry end
    local item
    if action == "suppress" then
        item = WeiboService.ApplySuppressEntry(board, event)
    else
        item = WeiboService.ApplyHotEntry(board, event)
    end
    local after = {}
    for _, entry in ipairs(board.hot or {}) do after[LifecycleKey(entry)] = entry end
    local now = tonumber(at) or tonumber(sim and sim.state and sim.state.now) or 0
    for key, entry in pairs(before) do
        if not after[key] then
            self:RecordHistory(entry, entry.activeSince or entry.at, now,
                action == "suppress" and "suppressed" or "displaced")
        end
    end
    self:TrySync(sim)
    return item
end

function GlobalHotBoard:LoadEventBuckets(now, callback)
    if not self.cloud then
        if callback then callback({}) end
        return
    end
    local values = {}
    local seen = {}
    for _, event in pairs(self.eventLog or {}) do
        seen[EntryKey(event)] = true
        table.insert(values, event)
    end
    for _, event in pairs(self.pendingEvents or {}) do
        if not seen[EntryKey(event)] then
            seen[EntryKey(event)] = true
            table.insert(values, event)
        end
    end
    local currentBucket = math.floor((tonumber(now) or 0) / EVENT_BUCKET_SECONDS)
    local index = 0
    local function Next()
        index = index + 1
        if index > EVENT_LOOKBACK_BUCKETS then
            if callback then callback(values) end
            return
        end
        -- 环形 key：与 EventBucketKey 取模规则一致
        local key = EVENT_LOG_KEY_PREFIX .. tostring(CompanyProtocol.SEASON_ID) .. "_"
            .. tostring((currentBucket - index + 1) % EVENT_LOOKBACK_BUCKETS)
        self.cloud.list:Get(HOT_BOARD_OWNER, key, {
            ok = function(list)
                for _, item in ipairs(list or {}) do
                    local event = item.value or item
                    if type(event) == "table" and InLookbackWindow(event.at, now) then
                        table.insert(values, event)
                    end
                end
                Next()
            end,
            error = function(code, reason)
                print("[HOT BOARD] 事件桶读取失败 key=" .. key .. " reason=" .. tostring(reason))
                Next()
            end,
        })
    end
    Next()
end

function GlobalHotBoard:RebuildFromEvents(events, now)
    local oldHistory = self:GetHistory()
    local board = WeiboService.InitializeDefaultHot({ hot = {}, _seq = 0, history = oldHistory })
    local ordered = {}
    for _, event in ipairs(events or {}) do
        if type(event) == "table" then
            table.insert(ordered, event)
        end
    end
    table.sort(ordered, function(a, b)
        local at = tonumber(a.at) or 0
        local bt = tonumber(b.at) or 0
        if at == bt then
            return EntryKey(a) < EntryKey(b)
        end
        return at < bt
    end)

    local replayAt = nil
    for _, event in ipairs(ordered) do
        local eventAt = tonumber(event.at) or tonumber(now) or 0
        if replayAt and eventAt > replayAt then
            WeiboService.DecayBoard(board, eventAt, (eventAt - replayAt) / Time.HOUR)
        end
        replayAt = math.max(replayAt or eventAt, eventAt)

        local before = {}
        for _, entry in ipairs(board.hot or {}) do
            before[LifecycleKey(entry)] = entry
        end
        if not event.eventId then event.eventId = event.eventKey end
        if event.op == "suppress" then
            -- 压热搜运营事件：扣减目标词条热度（可能压出榜），历史原因记为 suppressed
            WeiboService.ApplySuppressEntry(board, event)
        else
            -- 普通事件与加热运营事件（op=="boost"，携带新绝对热度）统一走 max 合并
            WeiboService.ApplyHotEntry(board, event)
        end
        local after = {}
        for _, entry in ipairs(board.hot or {}) do
            after[LifecycleKey(entry)] = entry
        end
        for key, entry in pairs(before) do
            if not after[key] then
                self:RecordHistory(entry, entry.activeSince or entry.at, eventAt,
                    event.op == "suppress" and "suppressed" or "displaced")
            end
        end
    end

    local current = tonumber(now) or 0
    if replayAt and current > replayAt then
        WeiboService.DecayBoard(board, current, (current - replayAt) / Time.HOUR)
    end
    board._decayedAt = current
    self.board = board
end

function GlobalHotBoard:WriteSnapshot()
    if not self.cloud then return end
    local board = self:EnsureBoard()
    self.cloud:Set(HOT_BOARD_OWNER, self.key, {
        hot = board.hot or {},
        history = board.history or {},
        _seq = tonumber(board._seq or 0),
        _decayedAt = tonumber(board._decayedAt or 0),
    }, {
        ok = function() end,
        error = function(code, reason)
            print("[HOT BOARD] 趋势快照写回失败：code=" .. tostring(code) .. " reason=" .. tostring(reason))
        end,
    })
end

function GlobalHotBoard:LoadSnapshot(callback)
    if not self.cloud then
        if callback then callback(false) end
        return
    end
    self.cloud:Get(HOT_BOARD_OWNER, self.key, {
        ok = function(scores)
            local snapshot = scores and scores[self.key]
            if type(snapshot) == "table" then
                self.board = snapshot
                self.board.hot = self.board.hot or {}
                self.board.history = self.board.history or {}
            end
            if callback then callback(type(snapshot) == "table") end
        end,
        error = function(code, reason)
            print("[HOT BOARD] 趋势快照读取失败：code=" .. tostring(code) .. " reason=" .. tostring(reason))
            if callback then callback(false) end
        end,
    })
end

function GlobalHotBoard:EnsureReady(now, callback)
    if self.ready then
        if callback then callback() end
        return
    end
    if callback then table.insert(self.readyCallbacks, callback) end
    if self.readyLoading then return end
    self.readyLoading = true
    self:LoadSnapshot(function()
        self:LoadEventBuckets(now, function(events)
            self:RebuildFromEvents(events, now)
            self.ready = true
            self.readyLoading = false
            local callbacks = self.readyCallbacks
            self.readyCallbacks = {}
            for _, readyCallback in ipairs(callbacks) do readyCallback() end
        end)
    end)
end

function GlobalHotBoard:TrySync(sim)
    local now = sim and sim.state and tonumber(sim.state.now) or 0
    if not self.cloud then return end
    if not self.ready then
        if self.syncing then self.pendingSync = true return end
        self.syncing = true
        self:EnsureReady(now, function()
            self.syncing = false
            self.nextSyncAt = os.time() + SYNC_INTERVAL_SECONDS
        end)
        return
    end
    if os.time() < self.nextSyncAt then return end
    if self.syncing then self.pendingSync = true return end
    self.syncing = true
    self.pendingSync = false
    self:LoadEventBuckets(now, function(events)
        self:RebuildFromEvents(events, now)
        self:WriteSnapshot()
        self.nextSyncAt = os.time() + SYNC_INTERVAL_SECONDS
        self.syncing = false
        if self.pendingSync then
            self.pendingSync = false
            self:TrySync(sim)
        end
    end)
end

return GlobalHotBoard
