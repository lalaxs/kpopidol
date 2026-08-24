--[[
  GlobalHotBoard — 全服共享热搜榜（跨常驻服实例）

  背景：
    常驻服模式下，平台可能启动多个服务器实例承载更多玩家。
    进程内 sharedHot_ 热搜榜每个实例独立，导致不同服的玩家看到不同的热搜。

  方案：
    以 serverCloud 为云端真相（挂在共享虚拟用户上），每个实例维护内存缓存做即时展示，
    周期执行「读云端 → 合并本地新提交 → 按游戏时间衰减 → 写回」：
    - 事件提交：先写本地缓存（即时可见、快照即时反映），标记待同步，尝试提前同步。
    - 衰减：在同步周期内按游戏时间记账推进，无论几个实例，热度只按时间推进一次。
    - 云端不可用：退化为纯内存榜（与原先单实例行为一致），不阻塞游戏。

  说明：
    board 结构统一为 { hot = <entries数组>, _seq = <id序号>, _decayedAt = <游戏时间衰减记账> }。
    序列化时不携带 thread（客户端按需生成讨论串）与 rank（排序时临时写入）。
]]

local WeiboService = require("IdolCompany.Domain.WeiboService")
local Time = require("IdolCompany.Core.Time")
local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")

-- 热搜榜归属的共享虚拟用户：所有常驻服实例读写同一份云端数据
local HOT_BOARD_OWNER = "0"
local HOT_BOARD_KEY_PREFIX = "idol_company_hot_board_"
-- 云同步最小间隔（现实秒）：读-合-衰-写一次，避免高频读写触发 serverCloud 限流
local SYNC_INTERVAL_SECONDS = 20

local GlobalHotBoard = {}
GlobalHotBoard.__index = GlobalHotBoard

function GlobalHotBoard.New(cloud)
    local self = setmetatable({}, GlobalHotBoard)
    self.cloud = cloud
    self.key = HOT_BOARD_KEY_PREFIX .. tostring(CompanyProtocol.SEASON_ID)
    self.board = nil
    self.syncing = false
    self.pendingSync = false
    self.nextSyncAt = 0
    return self
end

-- 惰性初始化本地缓存（含默认热搜）
function GlobalHotBoard:EnsureBoard()
    if not self.board then
        self.board = WeiboService.InitializeDefaultHot({ hot = {}, _seq = 0 })
    end
    return self.board
end

-- 当前热搜词条数组（供快照注入客户端）
function GlobalHotBoard:GetEntries()
    local board = self:EnsureBoard()
    return board.hot or board.entries or {}
end

--- 合并云端与本地：以云端为基准，补入/刷新本地新提交，_seq 取最大值。
-- 本地缓存始终保留全部本地提交，因此写回被覆盖后，下一次同步仍会合并回来（最终一致）。
local function MergeBoards(localBoard, cloudBoard)
    local cloudEntries = type(cloudBoard) == "table" and (cloudBoard.hot or cloudBoard.entries) or nil
    local localEntries = localBoard.hot or localBoard.entries or {}
    local merged = {}
    local byKey = {}
    local seq = tonumber(localBoard._seq or 0)
    local function EntryNum(entry)
        local num = tonumber(tostring(entry and entry.id or ""):match("hot_(%d+)$"))
        return num or 0
    end
    if type(cloudEntries) == "table" then
        for _, entry in ipairs(cloudEntries) do
            if type(entry) == "table" then
                table.insert(merged, entry)
                byKey[tostring(entry.source or "event") .. "|" .. tostring(entry.text or "")] = entry
                seq = math.max(seq, EntryNum(entry))
            end
        end
    end
    for _, entry in ipairs(localEntries) do
        if type(entry) == "table" then
            local key = tostring(entry.source or "event") .. "|" .. tostring(entry.text or "")
            local existing = byKey[key]
            if existing then
                -- 同一事件重复触发：刷新热度与最新信息，不新增词条
                existing.heat = math.max(tonumber(existing.heat or 0), tonumber(entry.heat or 0))
                if tonumber(entry.at or 0) >= tonumber(existing.at or 0) then
                    existing.at = entry.at
                    existing.groupId = entry.groupId or existing.groupId
                    existing.releaseId = entry.releaseId or existing.releaseId
                    existing.postId = entry.postId or existing.postId
                    existing.detail = entry.detail or existing.detail
                    existing.tone = entry.tone or existing.tone
                    existing.targetType = entry.targetType or existing.targetType
                    existing.targetId = entry.targetId or existing.targetId
                    existing.ownerId = entry.ownerId or existing.ownerId
                end
            else
                table.insert(merged, entry)
                byKey[key] = entry
                seq = math.max(seq, EntryNum(entry))
            end
        end
    end
    WeiboService.SortAndTrim(merged)
    -- 衰减记账基准取「本地 / 云端」较新者，避免多实例在合并时把衰减进度回退导致重复衰减
    local localDecayed = tonumber(localBoard._decayedAt or 0)
    local cloudDecayed = type(cloudBoard) == "table" and tonumber(cloudBoard._decayedAt or 0) or 0
    local decayedAt = math.max(localDecayed, cloudDecayed)
    return { hot = merged, _seq = seq, _decayedAt = decayedAt > 0 and decayedAt or nil }
end

-- 提交热搜候选：先写本地缓存（即时可见），再尝试云同步
function GlobalHotBoard:Submit(sim, candidate)
    local board = self:EnsureBoard()
    local item = WeiboService.ApplyHotEntry(board, candidate)
    self.pendingSync = true
    self:TrySync(sim)
    return item
end

-- 周期云同步入口：读云端 → 合并 → 按游戏时间衰减 → 写回
-- sim 提供权威游戏时间（now）用于热搜衰减记账
function GlobalHotBoard:TrySync(sim)
    local now = sim and sim.state and tonumber(sim.state.now) or 0
    if not self.cloud then return end
    if os.time() < self.nextSyncAt then return end
    if self.syncing then
        self.pendingSync = true
        return
    end
    self.syncing = true
    self.pendingSync = false
    local cloud, key = self.cloud, self.key
    cloud:Get(HOT_BOARD_OWNER, key, {
        ok = function(scores)
            local cloudBoard = type(scores) == "table" and scores[key] or nil
            local localBoard = self:EnsureBoard()
            local merged = MergeBoards(localBoard, cloudBoard)
            -- 衰减记账：以游戏时间为基准推进；多个实例共用同一进度，避免重复衰减
            if now > 0 then
                local last = tonumber(merged._decayedAt)
                if not last or last <= 0 then
                    merged._decayedAt = now
                else
                    local hours = (now - last) / Time.HOUR
                    if hours > 0.01 then
                        WeiboService.DecayBoard(merged, now, hours)
                    end
                    merged._decayedAt = now
                end
            end
            self.board = merged
            self.nextSyncAt = os.time() + SYNC_INTERVAL_SECONDS
            self.syncing = false
            self:WriteBack()
        end,
        error = function(code, reason)
            print("[HOT BOARD] 云同步读取失败，保留本地热搜：code=" .. tostring(code) .. " reason=" .. tostring(reason))
            self.nextSyncAt = os.time() + SYNC_INTERVAL_SECONDS
            self.syncing = false
            if self.pendingSync then
                self.pendingSync = false
                self:TrySync(sim)
            end
        end,
    })
end

-- 把当前缓存（合并后的完整榜单）写回云端
function GlobalHotBoard:WriteBack()
    if not self.cloud then return end
    local board = self:EnsureBoard()
    local payload = {
        hot = board.hot or board.entries or {},
        _seq = tonumber(board._seq or 0),
        _decayedAt = tonumber(board._decayedAt or 0),
    }
    self.cloud:Set(HOT_BOARD_OWNER, self.key, payload, {
        ok = function() end,
        error = function(code, reason)
            print("[HOT BOARD] 云同步写回失败：code=" .. tostring(code) .. " reason=" .. tostring(reason))
        end,
    })
end

return GlobalHotBoard
