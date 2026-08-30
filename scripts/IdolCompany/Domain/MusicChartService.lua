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
  榜单仅由真实数据构成（我方在榜作品），无 NPC 假作品。

  音源分（供舞台结算）：按作品在综合音源榜（全平台加权）的名次折算——
  第 1 名 100 分、第 100 名 5 分，100 名以外或未入榜为 0（参考音源银行"名次奖励制"）。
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

--- 平台 id 归一：容错调用方（如节目配置）误用显示名 Mellow/Genius/Buzz，
--- 映射回内部 id。否则查不到平台会让音源分静默恒 0（历史 bug 防线）。
local PLATFORM_ALIASES = {
    mellow = "stark", genius = "wave", buzz = "echo",
    stark = "stark", wave = "wave", echo = "echo",
}

--- 按 id（含显示名别名）取平台定义；未知返回 nil
---@param platformId string?
local function PlatformDef(platformId)
    local id = PLATFORM_ALIASES[platformId] or platformId
    for _, platform in ipairs(PLATFORMS) do
        if platform.id == id then return platform end
    end
    return nil
end

--- 时间维度（各平台通用，参考现实平台实时/日/周榜；无滞后，发布当天即可上榜）：
---   realtime 实时榜 — 当前日播放热度，1 小时更新；回归期 12 天 + 结束后 48h 缓冲
---   daily 日榜      — 近 24 小时 / 最近一天热度，每日更新；回归期 12 天内
---   weekly 周榜     — 近 7 日滚动累计（含当日）；最近 7 天内发行
local CHART_TIMES = {
    realtime = { id = "realtime", label = "实时", prevDelta = Time.HOUR, onChart = "realtime" },
    daily = { id = "daily", label = "日榜", prevDelta = Time.DAY, onChart = "daily" },
    weekly = { id = "weekly", label = "周榜", prevDelta = 7 * Time.DAY, onChart = "weekly" },
}

--- 实时榜出榜缓冲：回归结束后仍保留 48h
local REALTIME_GRACE = 48 * Time.HOUR

--- 回归结束时间（ended 状态优先用结算时间，兜底用窗口结束时间）
local function ReleaseEndedAt(release)
    return (release.summary and release.summary.endedAt)
        or release.windowEndsAt or 0
end

--- 某作品在「指定时刻 at」的有效状态（用于历史榜/prev 榜回溯，避免用当前 state 穿越判定）：
---   nil        — at 时刻尚未公开（不计入该时刻榜单）
---   "published"— at 时刻处于回归期
---   "ended"    — at 时刻已结束（仅当作品最终 ended 且 at >= 结束时刻）
--- 依据：公开/结束时间单调，可从最终状态 + 时间戳还原任一历史时刻的在榜身份。
---@return string? state "published" | "ended" | nil
local function EffectiveState(release, at)
    if not release then return nil end
    local publishedAt = release.publishedAt
    if not publishedAt or at < publishedAt then return nil end
    if release.state == "ended" and at >= ReleaseEndedAt(release) then
        return "ended"
    end
    return "published"
end

-- ===== 我方作品入榜 / 出榜判定（均按统计时刻 at 的有效状态，支持 prev 榜回溯） =====

local function OnRealtime(release, at)
    local state = EffectiveState(release, at)
    if state == "published" then return true end
    if state == "ended" then
        return (at - ReleaseEndedAt(release)) < REALTIME_GRACE
    end
    return false
end

-- 日榜（近 24 小时 / 最近一天）：回归中即在榜；结束后当天出榜
local function OnDaily(release, at)
    local state = EffectiveState(release, at)
    if state == "published" then return true end
    if state == "ended" then
        return Time.DayKey(at) == Time.DayKey(ReleaseEndedAt(release))
    end
    return false
end

-- 周榜反映近 7 日（滚动窗口，含当日）：公开与结束都须在窗口内
local function OnWeekly(release, at)
    local state = EffectiveState(release, at)
    if not state then return false end
    local windowStart = at - 7 * Time.DAY
    if not (release.publishedAt and release.publishedAt >= windowStart) then
        return false
    end
    if state == "published" then return true end
    -- ended：结束时间在近 7 日内才有累计留在周榜
    return ReleaseEndedAt(release) >= windowStart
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

--- 回归周期曲线：公开即冲榜（新曲保护加成，粉丝刷榜 + 平台新歌保护）；
--- 2 天内爬坡至峰值，第 3-9 天高位，第 9 天后缓降。
--- 曲线按「统计时刻 at 的有效状态」取分支：回溯周榜/prev 榜的历史日时，
--- ended 作品在结束前仍走爬坡/高位分支，结束后才走衰减分支。
local function ComebackMultiplier(release, at)
    local days = math.max(0, (at - (release.publishedAt or 0)) / Time.DAY)
    if EffectiveState(release, at) == "published" then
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
    -- 回归期销量联动音源（销量热度带动播放）
    local promo = release.promo or {}
    local sales = promo.sales or {}
    local promoMul = 1 + (sales.units or 0) / 40000
    return math.floor(base * fanMul * curve * promoMul)
end

--- 日榜口径（近 24 小时 / 最近一天）：与实时同源，取当前日播放热度（无滞后）
--- 周榜口径：近 7 日滚动累计（今日当前时刻 + 前 6 天各自全天）
--- 注：历史日的粉丝基数/销量乘区取当前值（曲线分支已按时刻还原）；
--- 销量随回归推进单调增长，该近似只会轻微高估 ended 前老作品的周榜历史日。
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

-- ===== 榜单构建 =====

--- 收集指定平台 × 时间维 × 时刻的全量在榜条目（仅真实数据：我方作品，无 NPC 假作品）
local function CollectEntries(sim, platform, timeId, at)
    local state = sim.state
    local timeDef = CHART_TIMES[timeId] or CHART_TIMES.realtime
    local onChart = ON_CHART[timeDef.onChart or "realtime"]

    local entries = {}
    for _, release in pairs(state.releases or {}) do
        if onChart(release, at) then
            local group = state.groups[release.groupId]
            table.insert(entries, {
                key = "release_" .. tostring(release.id),
                title = release.title or "未命名曲目",
                artist = (group and group.name) or state.name,
                company = state.name,
                streams = PlatformStreams(sim, release, platform, at, timeId),
                -- NEW：公开 24h 内（按统计时刻的有效状态，prev 榜回溯同样成立）
                isNew = EffectiveState(release, at) == "published"
                    and (at - (release.publishedAt or 0)) < Time.DAY,
                me = true,
                releaseId = release.id,
            })
        end
    end
    return entries
end

--- 榜单排序：播放量降序，同量按作品名/键稳定排序（榜单名次与音源分名次同口径）
local function CompareEntries(a, b)
    if a.streams == b.streams then
        if a.title == b.title then return tostring(a.key) < tostring(b.key) end
        return tostring(a.title) < tostring(b.title)
    end
    return a.streams > b.streams
end

--- 构建单平台单时间维榜单
---@param platform table 平台定义
---@param timeId string 时间维度（realtime/daily/weekly）
---@param at number 统计时刻
local function BuildBoard(sim, platform, timeId, at)
    local timeDef = CHART_TIMES[timeId] or CHART_TIMES.realtime

    -- 当前榜单 + 上一统计时刻榜单（用于名次变化 ▲▼ / NEW）
    local entries = CollectEntries(sim, platform, timeId, at)
    local prevEntries = CollectEntries(sim, platform, timeId, at - timeDef.prevDelta)
    table.sort(prevEntries, CompareEntries)
    local prevRank = {}
    for i, e in ipairs(prevEntries) do prevRank[e.key] = i end

    table.sort(entries, CompareEntries)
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

--- 音源分名次折算：第 1 名 100 分，第 100 名 5 分（参考音源银行名次奖励制，线性衰减）
local function RankScore(rank)
    if not rank or rank < 1 or rank > 100 then return 0 end
    return 100 - (rank - 1) * 95 / 99
end

--- 作品在指定平台 × 时间维榜的名次（与榜单同口径排序）
local function ChartRankOf(sim, releaseId, platform, at, timeId)
    local myKey = "release_" .. tostring(releaseId)
    -- 与榜单同口径：全量在榜条目（我方 + NPC）排序后取名次
    local entries = CollectEntries(sim, platform, timeId or "realtime", at)
    table.sort(entries, CompareEntries)
    for i, item in ipairs(entries) do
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
    local platform = PlatformDef(platformId)
    if not platform then return 0 end
    local rank = ChartRankOf(sim, releaseId, platform, now, timeId)
    return RankScore(rank or 0)
end

--- 公司概况报告用：指定时刻日榜我方作品最高名次摘要（每平台一条）。
--- 未公开作品由入榜判定（EffectiveState）自动排除，不会「穿越上榜」。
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
                if not best or entry.rank < best.rank then best = entry end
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

--- 音源收入日结算：按各作品当前日播放量变现（千次播放 pricePerThousand 元）。
--- 播放量模型 DailyStreams 已吃路人粉乘数（fanMul）——粉丝越多播放越高，音源收入越高；
--- 老歌下榜后播放归零，音源收入随之自然停止，无需按发行状态过滤。
--- 累计音源收入记在 release.promo.sales.streamRevenue（回归档案可追溯）。
---@return number total 今日音源总收入（已含福利资金加成，取整入账）
function MusicChartService.SettleDailyRevenue(sim)
    local state = sim.state
    local cfg = Catalogs.STREAM_REVENUE or {}
    local pricePerK = tonumber(cfg.pricePerThousand) or 0
    if pricePerK <= 0 then return 0 end
    local now = state.now
    local WelfareService = require("IdolCompany.Domain.WelfareService")
    local total = 0
    for _, release in pairs(state.releases or {}) do
        if release.publishedAt then
            local streams = DailyStreams(sim, release, now)
            if streams > 0 then
                -- 单作品先取整再累积：总量与 release 记录严格一致，避免存档浮点漂移
                local revenue = MathUtil.Round(WelfareService.ApplyCashGain(sim, streams / 1000 * pricePerK))
                release.promo = release.promo or {}
                release.promo.sales = release.promo.sales or { units = 0, revenue = 0 }
                release.promo.sales.streamRevenue = (release.promo.sales.streamRevenue or 0) + revenue
                total = total + revenue
            end
        end
    end
    if total > 0 then
        state.resources.cash = state.resources.cash + total
    end
    return total
end

return MusicChartService
