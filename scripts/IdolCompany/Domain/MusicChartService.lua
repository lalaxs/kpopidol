--[[
  MusicChartService — 音源榜（多平台），参考韩国主流音源平台体系设计。

  平台体系（每个平台独立评分标准，榜单顺序各不相同）：
    · Mellow（stark）— 55% 份额，流媒体播放主导，副歌毒性(hook)加成最高
    · Genius（wave） — 30% 份额，播放 + 下载并重，旋律(melody)与销量加成最高
    · Buzz（echo）   — 15% 份额，粉丝向，团体粉丝基数权重最大

  播放量模型：日播放量 = 歌曲质量基数 × 粉丝乘数 × 回归周期曲线 × 舞台/销量联动，
  再乘平台份额与平台风格系数 → 同作品在不同平台得分不同，榜单顺序随之不同。

  回归周期曲线模拟现实：作品公开后爬坡冲榜 → 高位维持 → 缓慢下滑；回归结束后快速衰减。

  入榜/出榜逻辑（时间维度，各平台通用；全部从当前时刻起算，无滞后——发布当天即可上榜）：
    · 实时榜：当前日播放热度；回归期 12 天 + 结束后 48h 缓冲；公开 24h 内标记 NEW
    · 日榜：近 24 小时 / 最近一天热度（参考 Melon 24Hits 滚动口径）；回归期 12 天内
    · 周榜：近 7 日滚动累计（含当日）；最近 7 天内发行
    NPC 竞争作品按确定性"伪发行时间"生成覆盖各时间窗口的作品池（每榜可达 100+ 名）。

  音源分（供舞台结算）：按作品在综合音源榜（全平台加权）的名次折算——
  第 1 名 100 分、第 100 名 5 分，100 名以外或未入榜为 0（参考音乐银行"名次奖励制"）。
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")

local MusicChartService = {}

--- 平台正式名称与内部 ID；时间维度在 CHART_TIMES，各平台通用。
local PLATFORMS = {
    { id = "stark", label = "Mellow", share = 0.55 },
    { id = "wave", label = "Genius", share = 0.30 },
    { id = "echo", label = "Buzz", share = 0.15 },
}

--- 时间维度（各平台通用，参考现实平台实时/日/周榜；无滞后，发布当天即可上榜）：
---   realtime 实时榜 — 当前日播放热度，1 小时更新；回归期 12 天 + 结束后 48h 缓冲
---   daily 日榜      — 近 24 小时 / 最近一天热度，每日更新；回归期 12 天内
---   weekly 周榜     — 近 7 日滚动累计（含当日）；最近 7 天内发行
local CHART_TIMES = {
    realtime = { id = "realtime", label = "实时", prevDelta = Time.HOUR, onChart = "realtime", maxAgeDays = 13 },
    daily = { id = "daily", label = "日榜", prevDelta = Time.DAY, onChart = "daily", maxAgeDays = 12 },
    weekly = { id = "weekly", label = "周榜", prevDelta = 7 * Time.DAY, onChart = "weekly", maxAgeDays = 7 },
}

--- 实时榜出榜缓冲：回归结束后仍保留 48h
local REALTIME_GRACE = 48 * Time.HOUR

--- 回归结束时间（ended 状态优先用结算时间，兜底用窗口结束时间）
local function ReleaseEndedAt(release)
    return (release.summary and release.summary.endedAt)
        or release.windowEndsAt or 0
end

-- ===== 我方作品入榜 / 出榜判定 =====

local function OnRealtime(release, now)
    if release.state == "published" then return true end
    if release.state == "ended" then
        return (now - ReleaseEndedAt(release)) < REALTIME_GRACE
    end
    return false
end

-- 日榜（近 24 小时 / 最近一天）：回归中即在榜；结束后当天出榜
local function OnDaily(release, now)
    if release.state == "published" then return true end
    if release.state == "ended" then
        return Time.DayKey(now) == Time.DayKey(ReleaseEndedAt(release))
    end
    return false
end

-- 周榜反映近 7 日（滚动窗口，含当日）
local function OnWeekly(release, now)
    if not release or not release.publishedAt then return false end
    local windowStart = now - 7 * Time.DAY
    if release.publishedAt < windowStart then return false end
    if release.state == "published" then return true end
    if release.state == "ended" then
        return ReleaseEndedAt(release) >= windowStart
    end
    return false
end

local ON_CHART = {
    realtime = OnRealtime,
    daily = OnDaily,
    weekly = OnWeekly,
}

-- ===== 播放量模型 =====

--- 歌曲质量 → 基础日播放
local function BaseStreams(song)
    return 4000 + (song and song.quality or 60) * 450
end

--- 回归周期曲线：公开即冲榜（新曲保护加成，粉丝刷榜 + 平台新歌保护），
--- 玩家侧保护力度高于 NPC 池，保证新回归能稳定入榜；2 天内爬坡至峰值，第 3-9 天高位，第 9 天后缓降
local function ComebackMultiplier(release, at)
    local days = math.max(0, (at - (release.publishedAt or 0)) / Time.DAY)
    if release.state == "published" then
        local rise = math.max(0.9, math.min(days / 2, 1))
        local decay = math.max(0.55, 1 - math.max(0, days - 9) * 0.035)
        return rise * decay
    end
    local endedDays = math.max(0, (at - ReleaseEndedAt(release)) / Time.DAY)
    if endedDays < 1 then return 0.25 end
    if endedDays < 2 then return 0.08 end
    return 0
end

--- 某时刻的日播放量（综合口径，未乘平台份额与风格系数）
local function DailyStreams(sim, release, at)
    local state = sim.state
    local song = state.songs[release.titleSongId]
    local group = state.groups[release.groupId]
    if not song or not group then return 0 end

    local base = BaseStreams(song)
    -- 路人粉拉动音源：路人基数越大，播放越高（死忠不直接刷音源）
    local casual = 0
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then casual = casual + (idol.casualFans or 0) end
    end
    local fanMul = 1 + casual / (Catalogs.FAN_POWER.casualStreamCoef or 12000)
        + (state.resources.fans or 0) / 260000
    -- 回归周期曲线
    local curve = ComebackMultiplier(release, at)
    -- 舞台热度与销量联动（打歌/综艺带动音源）
    local promo = release.promo or {}
    local stage = promo.stage or {}
    local sales = promo.sales or {}
    local promoMul = 1 + (stage.heat or 0) / 280 + (sales.units or 0) / 40000
    return math.floor(base * fanMul * curve * promoMul)
end

--- 日榜口径（近 24 小时 / 最近一天）：与实时同源，取当前日播放热度（无滞后）
--- 周榜口径：近 7 日滚动累计（今日当前时刻 + 前 6 天各自全天）
local function RollingWeekStreams(sim, release, at)
    local total = DailyStreams(sim, release, at)
    local todayStart = Time.DayStart(at)
    for i = 1, 6 do
        total = total + DailyStreams(sim, release, todayStart - i * Time.DAY - 1)
    end
    return total
end

--- 平台风格系数：同作品在不同平台得分不同（各平台独立评审标准）
--- Mellow：副歌毒性(hook)加成最高；Genius：旋律(melody)+销量加成最高；Buzz：团体粉丝权重最大
local function PlatformStyle(dims, platform, salesUnits, groupFans)
    if platform.id == "stark" then
        return 0.9 + (dims.hook or 60) / 200
    elseif platform.id == "wave" then
        return (0.85 + (dims.melody or 60) / 200) * (1 + (salesUnits or 0) / 80000)
    end
    return 0.8 + (groupFans or 0) / 40000
end

--- 我方作品平台播放量（按时间维度口径 × 平台份额 × 平台风格系数）
local function PlatformStreams(sim, release, platform, at, timeId)
    local state = sim.state
    local song = state.songs[release.titleSongId]
    local group = state.groups[release.groupId]
    local dims = (song and song.dims) or {}
    local salesUnits = (release.promo and release.promo.sales and release.promo.sales.units) or 0
    local groupFans = (group and group.groupFans) or 0
    local style = PlatformStyle(dims, platform, salesUnits, groupFans)
    local base
    if timeId == "weekly" then
        base = RollingWeekStreams(sim, release, at)
    else
        -- 实时 / 日榜同源：当前日播放热度（无滞后，发布当天即可上榜）
        base = DailyStreams(sim, release, at)
    end
    return math.floor(base * platform.share * style)
end

-- ===== NPC 竞争作品池（确定性虚拟作品，覆盖各平台窗口） =====

local NPC_SONG_TITLES = {
    "夜航", "水晶雨", "心电感应", "月晕", "潮汐", "霓虹信号", "白昼流星", "逆光",
    "平行线", "蒲公英信", "雾中灯塔", "星尘", "初雪约定", "荒原玫瑰", "虚拟花园",
    "倒数计时", "银河流转", "薄暮", "黄昏庭院", "未接来电", "蓝雨伞", "第七感",
    "余温", "回眸", "幻影", "幽蓝", "心跳频率", "月光邮差", "冷焰", "玻璃温室",
}

--- 每 NPC 生成的作品数（覆盖 0.5~25.5 天，每 1 天一首）
local SONGS_PER_NPC = 26

--- 确定性生成一个 NPC 的全部作品（同一 NPC 每次计算一致）
local function NpcSongPool(npc)
    local id = tostring(npc.name or npc.company or "npc")
    local hash = 2166136261
    for i = 1, #id do
        hash = (hash * 16777619 + id:byte(i)) % 2147483647
    end
    local function roll(maximum)
        hash = (hash * 1103515245 + 12345) % 2147483647
        return hash % maximum
    end
    local songs = {}
    for i = 1, SONGS_PER_NPC do
        local dims = {
            melody = 40 + roll(60),
            hook = 40 + roll(60),
        }
        -- 实力基数随作品波动：竞争池回归表现 + 粉丝
        local base = (npc.promoScore or 200) * (50 + roll(35))
            + (npc.fans or 0) * 1.2 * (0.8 + roll(40) / 100)
        songs[i] = {
            ageDays = 0.5 + (i - 1), -- 0.5 ~ 25.5
            title = NPC_SONG_TITLES[roll(#NPC_SONG_TITLES) + 1],
            dims = dims,
            base = math.floor(base),
        }
    end
    return songs
end

--- NPC 作品是否在指定时间维窗口内（无滞后：实时/日榜/周榜当天新作都在榜）
local function NpcSongOnChart(song, timeId, maxAgeDays)
    return song.ageDays <= maxAgeDays
end

--- NPC 作品日播放量（应用回归曲线，公开即冲榜；与玩家侧新曲保护一致）
local function NpcSongDaily(song)
    local curve
    if song.ageDays <= 12 then
        local rise = math.max(0.8, math.min(song.ageDays / 2, 1))
        local decay = math.max(0.55, 1 - math.max(0, song.ageDays - 9) * 0.035)
        curve = rise * decay
    else
        curve = (song.ageDays - 12) < 1 and 0.25 or 0.08
    end
    return math.floor(song.base * curve)
end

--- NPC 作品平台播放量（份额 × 平台风格系数；周榜为周累计近似）
local function NpcSongPlatformStreams(song, platform, timeId)
    local daily = NpcSongDaily(song)
    local style = PlatformStyle(song.dims, platform, 0, 0)
    if timeId == "weekly" then
        -- 近似本周累计：窗口内天数 × 日播放
        return math.floor(daily * math.min(7, song.ageDays + 1) * platform.share * style)
    end
    return math.floor(daily * platform.share * style)
end

local function NpcSongKey(npc, index)
    return "npc_" .. tostring(npc.name or npc.company or "npc") .. "_" .. tostring(index)
end

-- ===== 榜单构建 =====

--- 构建单平台单时间维榜单
---@param platform table 平台定义
---@param timeId string 时间维度（realtime/daily/weekly）
---@param at number 统计时刻
local function BuildBoard(sim, platform, timeId, at)
    local state = sim.state
    local RankingService = require("IdolCompany.Domain.RankingService")
    RankingService.EnsureRankingNpcs(sim)

    local timeDef = CHART_TIMES[timeId] or CHART_TIMES.realtime
    local onChart = ON_CHART[timeDef.onChart or "realtime"]
    local maxAgeDays = timeDef.maxAgeDays or 13

    local entries = {}
    local prevEntries = {}

    -- 我方作品
    for _, release in pairs(state.releases or {}) do
        if onChart(release, at) then
            local group = state.groups[release.groupId]
            table.insert(entries, {
                key = "release_" .. tostring(release.id),
                title = release.title or "未命名曲目",
                artist = (group and group.name) or state.name,
                company = state.name,
                streams = PlatformStreams(sim, release, platform, at, timeId),
                isNew = release.state == "published"
                    and (at - (release.publishedAt or 0)) < Time.DAY,
                me = true,
                releaseId = release.id,
            })
        end
    end
    -- NPC 竞争作品池（覆盖平台窗口，保证榜单位次充足）
    for _, npc in ipairs(state.rankings.npc or {}) do
        local pool = NpcSongPool(npc)
        for index, song in ipairs(pool) do
            if NpcSongOnChart(song, timeId, maxAgeDays) then
                table.insert(entries, {
                    key = NpcSongKey(npc, index),
                    title = song.title,
                    artist = npc.name,
                    company = npc.company,
                    streams = NpcSongPlatformStreams(song, platform, timeId),
                    isNew = song.ageDays <= 2,
                    me = false,
                })
            end
        end
    end

    -- 上一统计时刻的榜单（用于名次变化）
    local prevAt = at - timeDef.prevDelta
    for _, release in pairs(state.releases or {}) do
        if onChart(release, prevAt) then
            table.insert(prevEntries, {
                key = "release_" .. tostring(release.id),
                streams = PlatformStreams(sim, release, platform, prevAt, timeId),
            })
        end
    end
    for _, npc in ipairs(state.rankings.npc or {}) do
        local pool = NpcSongPool(npc)
        for index, song in ipairs(pool) do
            if NpcSongOnChart(song, timeId, maxAgeDays) then
                table.insert(prevEntries, {
                    key = NpcSongKey(npc, index),
                    streams = NpcSongPlatformStreams(song, platform, timeId),
                })
            end
        end
    end
    table.sort(prevEntries, function(a, b)
        if a.streams == b.streams then return tostring(a.key) < tostring(b.key) end
        return a.streams > b.streams
    end)
    local prevRank = {}
    for i, e in ipairs(prevEntries) do prevRank[e.key] = i end

    -- 当前榜单排序 + 名次变化
    table.sort(entries, function(a, b)
        if a.streams == b.streams then return tostring(a.title) < tostring(b.title) end
        return a.streams > b.streams
    end)
    for i, e in ipairs(entries) do
        e.rank = i
        local p = prevRank[e.key]
        if p then
            e.delta = p - i -- 上升为正
        else
            e.delta = 0
            e.isNew = true  -- 上一时刻不在榜 → 新进榜
        end
    end
    return entries
end

--- 各平台 × 时间维榜汇总：{ [platformId] = { [timeId] = board }, updatedAt }
function MusicChartService.GetCharts(sim)
    local result = {}
    for _, platform in ipairs(PLATFORMS) do
        local byTime = {}
        for timeId, _ in pairs(CHART_TIMES) do
            byTime[timeId] = BuildBoard(sim, platform, timeId, sim.state.now)
        end
        result[platform.id] = byTime
    end
    result.updatedAt = sim.state.now
    return result
end

-- ===== 音源分（供舞台结算） =====

--- 音源分名次折算：第 1 名 100 分，第 100 名 5 分（参考音乐银行名次奖励制，线性衰减）
local function RankScore(rank)
    if not rank or rank < 1 or rank > 100 then return 0 end
    return 100 - (rank - 1) * 95 / 99
end

--- 作品在指定平台 × 时间维榜的名次（与榜单同口径排序）
local function ChartRankOf(sim, releaseId, platform, at, timeId)
    local state = sim.state
    local RankingService = require("IdolCompany.Domain.RankingService")
    RankingService.EnsureRankingNpcs(sim)

    local timeDef = CHART_TIMES[timeId or "realtime"]
    local onChart = ON_CHART[timeDef.onChart or "realtime"]
    local maxAgeDays = timeDef.maxAgeDays or 13
    local myKey = "release_" .. tostring(releaseId)
    local list = {}
    for _, release in pairs(state.releases or {}) do
        if onChart(release, at) then
            table.insert(list, {
                key = "release_" .. tostring(release.id),
                streams = PlatformStreams(sim, release, platform, at, timeId),
            })
        end
    end
    for _, npc in ipairs(state.rankings.npc or {}) do
        local pool = NpcSongPool(npc)
        for index, song in ipairs(pool) do
            if NpcSongOnChart(song, timeId, maxAgeDays) then
                table.insert(list, {
                    key = NpcSongKey(npc, index),
                    streams = NpcSongPlatformStreams(song, platform, timeId),
                })
            end
        end
    end
    table.sort(list, function(a, b) return a.streams > b.streams end)
    for i, item in ipairs(list) do
        if item.key == myKey then return i end
    end
    return nil
end

--- 作品音源分（0-100）：各平台在指定时间维的名次折算按平台份额加权平均
--- 参考现实：打歌台音源分取各音源平台（Melon/Genie/Bugs…）名次加权
function MusicChartService.ChartRankScore(sim, releaseId, timeId)
    local now = sim.state.now
    local total = 0
    local weightSum = 0
    for _, platform in ipairs(PLATFORMS) do
        local rank = ChartRankOf(sim, releaseId, platform, now, timeId or "realtime")
        total = total + RankScore(rank or 0) * platform.share
        weightSum = weightSum + platform.share
    end
    if weightSum <= 0 then return 0 end
    return total / weightSum
end

--- 作品在指定平台 × 时间维榜的名次折算分（第 1 名 100 / 第 100 名 5 / 未入榜 0）。
--- 各舞台主打不同的平台 + 时间榜时用此口径（Mellow/Genius/Buzz × 实时/日榜/周榜）。
function MusicChartService.PlatformRankScore(sim, releaseId, platformId, timeId)
    local now = sim.state.now
    for _, platform in ipairs(PLATFORMS) do
        if platform.id == platformId then
            local rank = ChartRankOf(sim, releaseId, platform, now, timeId)
            return RankScore(rank or 0)
        end
    end
    return 0
end

--- 公司概况报告用：指定时刻日榜我方作品最高名次摘要（每平台一条）。
--- 只统计该时刻「已公开」的作品（昨日未公开的新作不计入昨日榜），避免新作“穿越上榜”。
---@param at number 统计时刻（默认当前时刻）
function MusicChartService.GetDailySummary(sim, at)
    local result = {}
    local now = sim and sim.state and sim.state.now or Time.Now()
    at = at or now
    for _, platform in ipairs(PLATFORMS) do
        local board = BuildBoard(sim, platform, "daily", at)
        local best
        for _, entry in ipairs(board) do
            if entry.me == true and entry.rank and entry.rank <= 100 then
                if entry.releaseId then
                    local release = sim.state.releases[entry.releaseId]
                    -- 昨日尚未公开的作品不计入昨日榜
                    if release and (release.publishedAt or 0) > at then
                        -- skip
                    else
                        if not best or entry.rank < best.rank then best = entry end
                    end
                else
                    if not best or entry.rank < best.rank then best = entry end
                end
            end
        end
        result[platform.id] = best and {
            rank = best.rank,
            title = best.title,
            artist = best.artist,
            isNew = best.isNew == true,
        } or nil
    end
    return result
end

return MusicChartService
