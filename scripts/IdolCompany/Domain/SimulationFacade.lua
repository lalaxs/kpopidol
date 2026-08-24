--[[
  IDOL LAB SimulationFacade — 编排入口
  领域命令已下沉 Domain/*Service；本文件保留编排与只读 API。
]]

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local Shared = require("IdolCompany.Domain.Shared")
local ReleaseService = require("IdolCompany.Domain.ReleaseService")
local AlbumService = require("IdolCompany.Domain.AlbumService")
local PromotionService = require("IdolCompany.Domain.PromotionService")
local StaffService = require("IdolCompany.Domain.StaffService")
local ProductionService = require("IdolCompany.Domain.ProductionService")
local SongLibraryService = require("IdolCompany.Domain.SongLibraryService")
local RecruitService = require("IdolCompany.Domain.RecruitService")
local GroupService = require("IdolCompany.Domain.GroupService")
local PracticeService = require("IdolCompany.Domain.PracticeService")
local CompanyService = require("IdolCompany.Domain.CompanyService")
local ConditionService = require("IdolCompany.Domain.ConditionService")
local RankingService = require("IdolCompany.Domain.RankingService")
local ActivityService = require("IdolCompany.Domain.ActivityService")
local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
local StarLightService = require("IdolCompany.Domain.StarLightService")
local SpeedUpService = require("IdolCompany.Domain.SpeedUpService")
local DecorService = require("IdolCompany.Domain.DecorService")

local SimulationFacade = {}
SimulationFacade.__index = SimulationFacade

local Ok = Shared.Ok
local Fail = Shared.Fail
local PushNotice = Shared.PushNotice
local SortedList = Shared.SortedList
local GetIdolList = Shared.GetIdolList
local GetGroupList = Shared.GetGroupList
local GetSongList = Shared.GetSongList
local GetReleaseList = Shared.GetReleaseList
local FindGenre = Shared.FindGenre
local PartsSum = Shared.PartsSum
local EqualParts = Shared.EqualParts
local PrepAverage = Shared.PrepAverage
local StyleFit = Shared.StyleFit
local LooksEfficiency = Shared.LooksEfficiency
local TraitFanMul = Shared.TraitFanMul

function SimulationFacade.New()
    local self = setmetatable({}, SimulationFacade)
    self:Init()
    return self
end

function SimulationFacade:Init()
    self.state = Schema.CreateDebugSeedState()
    self.playerProfile = nil
    -- 兼容旧 UI 字段读取（逐步淘汰）
    self:_SyncLegacyViews()
end

function SimulationFacade:_SyncLegacyViews()
    -- 仅保留仍被入口/榜单兼容读取的轻量字段；场景小人请用 GetIdols()
    local state = self.state
    if not state then return end
    -- 公司粉丝 = 全员个人粉之和；组合粉 = 成员个人粉之和 + 专属团粉盘（派生值）
    Shared.SyncCompanyFans(self)
    Shared.SyncGroupFans(self)
    self.companyName = state.name
    local res = state.resources or {}
    self.cash = res.cash
    self.fans = res.fans
    self.inspiration = res.inspiration
end

function SimulationFacade:SetPlayerProfile(profile)
    self.playerProfile = profile
    if profile and profile.company and profile.company.name then
        self.state.name = profile.company.name
        self.companyName = profile.company.name
    end
end

function SimulationFacade:GetManagerName()
    return self.playerProfile and self.playerProfile.manager and self.playerProfile.manager.name or "经纪人"
end

function SimulationFacade:GetCompanyName()
    return (self.state and self.state.name) or self.companyName or "LUMEN 娱乐"
end

function SimulationFacade:GetTimeText()
    return Time.FormatClock(self.state.now)
end

function SimulationFacade:GetClockText()
    return Time.FormatHm(self.state.now)
end

function SimulationFacade:GetDayProgress()
    return 0
end

function SimulationFacade:HasActiveSaveData()
    return self.state ~= nil and self.state.version == Schema.STATE_VERSION
end

function SimulationFacade:ExportSaveData()
    local data = MathUtil.DeepCopy(self.state)
    if Schema.KeyedRecordsToList then
        data.idols = Schema.KeyedRecordsToList(data.idols)
        data.groups = Schema.KeyedRecordsToList(data.groups)
        data.staff = Schema.KeyedRecordsToList(data.staff)
        data.teachers = Schema.KeyedRecordsToList(data.teachers)
        data.songs = Schema.KeyedRecordsToList(data.songs)
        data.albums = Schema.KeyedRecordsToList(data.albums)
        data.releases = Schema.KeyedRecordsToList(data.releases)
        data.schedules = Schema.KeyedRecordsToList(data.schedules)
    end
    return data
end

function SimulationFacade:ImportSaveData(data)
    if type(data) ~= "table" then
        return false, "存档无效"
    end
    -- 版本检查：不匹配即清除重建（上线前不做存档迁移，保持逻辑简单）
    if data.version ~= Schema.STATE_VERSION then
        return false, "存档版本不匹配，请开新档"
    end
    self.state = data
    self.state.resources = self.state.resources or {}
    self.state.resources.reputation = nil
    for _, release in pairs(self.state.releases or {}) do
        for _, show in ipairs((release.promo and release.promo.shows) or {}) do
            show.reputation = nil
        end
    end
    if not self.state.lastTickAt then
        self.state.lastTickAt = self.state.now or Time.Now()
    end
    StarLightService.NormalizeState(self.state)
    SpeedUpService.NormalizeState(self.state)
    DecorService.NormalizeState(self.state)
    if Schema.NormalizeKeyedCollections then
        Schema.NormalizeKeyedCollections(self.state)
    end
    self:_SyncLegacyViews()
    return true, "已加载经营存档"
end

function SimulationFacade:GetState()
    return self.state
end

function SimulationFacade:GetResources()
    return self.state.resources
end

--- 星光只读信息（余额/兑换状态/获取配置）
function SimulationFacade:GetStarLightInfo()
    return StarLightService.GetInfo(self)
end

--- 每日登录奖励（现实日期）：加载/引导时调用，跨天自动发放
function SimulationFacade:MaybeDailyLogin()
    return StarLightService.MaybeDailyLogin(self)
end

--- 资金兑换星光（每日限量）
function SimulationFacade:ExchangeStarlight(payload)
    return StarLightService.Exchange(self)
end

--- 加速道具库存（各券数量）
function SimulationFacade:GetSpeedUpInventory()
    return SpeedUpService.GetInventory(self)
end

--- 使用加速券加速挂机任务（制作歌曲/制作专辑/训练/录音/拍摄MV）
function SimulationFacade:UseSpeedUpItems(payload)
    return SpeedUpService.UseSpeedUpItems(self, payload)
end

--- 调试：发放全种类加速券
function SimulationFacade:DebugAddSpeedUpItems(payload)
    return SpeedUpService.DebugAddSpeedUpItems(self, payload)
end

function SimulationFacade:GetIdols()
    return GetIdolList(self.state)
end

function SimulationFacade:GetGroups()
    return GetGroupList(self.state)
end

function SimulationFacade:GetSongs(filterState)
    return GetSongList(self.state, filterState)
end

function SimulationFacade:GetReleases()
    return GetReleaseList(self.state)
end

-- 可组盘的空闲歌曲：已录音空闲曲 + 制作完待录音的 demo 曲（录音在组盘后于制作室进行）
function SimulationFacade:GetIdleSongs()
    local list = {}
    for _, song in pairs(self.state.songs or {}) do
        if song.state == "library_idle" or song.state == "demo_ready" then
            table.insert(list, song)
        end
    end
    table.sort(list, function(a, b) return tostring(a.title) < tostring(b.title) end)
    return list
end

function SimulationFacade:GetAlbums(filterState)
    return AlbumService.GetAlbums(self, filterState)
end

function SimulationFacade:GetGroupAlbums(groupId, filterState)
    return AlbumService.GetGroupAlbums(self, groupId, filterState)
end

function SimulationFacade:CreateAlbum(payload)
    return AlbumService.CreateAlbum(self, payload)
end

function SimulationFacade:ScrapAlbum(payload)
    return AlbumService.ScrapAlbum(self, payload)
end

function SimulationFacade:CanScrapAlbum(album)
    return AlbumService.CanScrapAlbum(self, album)
end

function SimulationFacade:GetUnrecordedAlbumSongs(groupId)
    return SongLibraryService.GetUnrecordedAlbumSongs(self, groupId)
end

function SimulationFacade:GetMvCandidateSongs(groupId)
    return SongLibraryService.GetMvCandidateSongs(self, groupId)
end

function SimulationFacade:ResolveReleaseAlbum(payload)
    local release = payload
    if type(payload) == "table" and payload.releaseId and not payload.titleSongId then
        release = self.state.releases[payload.releaseId]
    end
    local album = AlbumService.ResolveReleaseAlbum(self, release)
    if not album then return Shared.Fail("找不到这张专辑") end
    self:_SyncLegacyViews()
    return Shared.Ok("ok", album)
end

function SimulationFacade:StartAlbumRelease(payload)
    return AlbumService.StartAlbumRelease(self, payload)
end

function SimulationFacade:GetActiveRelease(groupId)
    for _, release in pairs(self.state.releases) do
        if release.groupId == groupId and (release.state == "preparing" or release.state == "published") then
            return release
        end
    end
    return nil
end

function SimulationFacade:GetReport()
    local items = {}
    local totalPending = 0
    local totalBooked = 0
    local activePromo = 0
    local activePrep = 0
    for _, release in pairs(self.state.releases) do
        if release.state == "published" and release.promo then
            activePromo = activePromo + 1
            local pending, booked = 0, 0
            local nextShowAt, nextShowName
            for _, show in ipairs(release.promo.shows or {}) do
                if show.status == "open" then
                    pending = pending + 1
                    if not nextShowAt or show.startAt < nextShowAt then
                        nextShowAt = show.startAt
                        nextShowName = show.name
                    end
                elseif show.status == "booked" then
                    booked = booked + 1
                    pending = pending + 1
                    if not nextShowAt or show.startAt < nextShowAt then
                        nextShowAt = show.startAt
                        nextShowName = show.name .. "（已报名）"
                    end
                end
            end
            totalPending = totalPending + pending
            totalBooked = totalBooked + booked
            local group = self.state.groups[release.groupId]
            local remain = math.max(0, (release.windowEndsAt or self.state.now) - self.state.now)
            table.insert(items, {
                releaseId = release.id,
                title = release.title,
                groupId = release.groupId,
                groupName = group and group.name or "",
                sales = release.promo.sales.units,
                revenue = release.promo.sales.revenue,
                heat = release.promo.stage.heat or 0,
                sessions = release.promo.stage.sessions,
                numberOnes = release.promo.stage.numberOnes,
                pendingShows = pending,
                bookedShows = booked,
                nextShowAt = nextShowAt,
                nextShowName = nextShowName,
                endsAt = release.windowEndsAt,
                remainSeconds = remain,
                endingSoon = remain <= 24 * Time.HOUR,
            })
        elseif release.state == "preparing" then
            activePrep = activePrep + 1
            local group = self.state.groups[release.groupId]
            table.insert(items, {
                releaseId = release.id,
                title = release.title,
                groupId = release.groupId,
                groupName = group and group.name or "",
                preparing = true,
                prepAvg = PrepAverage(release),
                prepVocal = release.prep and release.prep.vocal or 0,
                prepDance = release.prep and release.prep.dance or 0,
            })
        end
    end
    table.sort(items, function(a, b)
        if a.preparing ~= b.preparing then return not a.preparing end
        return (a.endsAt or a.prepAvg or 0) < (b.endsAt or b.prepAvg or 0)
    end)
    return {
        items = items,
        summary = {
            activePromo = activePromo,
            activePrep = activePrep,
            pendingShows = totalPending,
            bookedShows = totalBooked,
            groupCount = #GetGroupList(self.state),
            dailyPayroll = (self:GetFinancialSummary()).dailyPayroll,
            cash = self.state.resources.cash,
        },
    }
end

--- 昨日经营报告：日切时归档进 state.dailyReports。
--- 开局当天尚未跨日时，回退为「当前日薪估算」，保证弹窗始终有数据展示。
function SimulationFacade:GetYesterdayReport()
    local state = self.state
    ---@type table<string, any>
    local reports = state.dailyReports or {}
    local yesterdayKey = Time.DayKey(state.now - Time.DAY)
    local report = reports[yesterdayKey]
    if not report then
        -- 倍速快进等异常推进可能跳过日切：回退到最近一次归档（排除今天），保证展示「最近一个完整经营日」
        local todayKey = state.dayKey or Time.DayKey(state.now)
        local bestKey, best = nil, nil
        for key, item in pairs(reports) do
            if key ~= todayKey and (not bestKey or key > bestKey) then
                bestKey = key
                best = item
            end
        end
        report = best
    end
    if report then
        return report
    end
    return {
        dayKey = yesterdayKey,
        payrollPaid = (self:GetFinancialSummary()).dailyPayroll,
        fanGain = 0,
        fanGainBySource = {},
    }
end

--- 昨日音源榜摘要：各平台日榜我方作品最高名次（供公司概况报告）
function SimulationFacade:GetYesterdayChartSummary()
    local MusicChartService = require("IdolCompany.Domain.MusicChartService")
    return MusicChartService.GetDailySummary(self, self.state.now - Time.DAY)
end

--- 排行榜上榜情况（本周榜单）：公司实力 / 团体热度 / 粉丝总榜我方名次
function SimulationFacade:GetRankingStatus()
    local rankings = RankingService.GetRankings(self)
    local my = rankings.my or {}
    local bestGroupRank, bestGroupName = nil, nil
    for _, entry in ipairs(rankings.groupHeat or {}) do
        if entry.me == true then
            if not bestGroupRank or entry.rank < bestGroupRank then
                bestGroupRank = entry.rank
                bestGroupName = entry.name
            end
        end
    end
    local bestIdolRank, bestIdolName = nil, nil
    for _, entry in ipairs(rankings.fans or {}) do
        if entry.me == true then
            if not bestIdolRank or entry.rank < bestIdolRank then
                bestIdolRank = entry.rank
                bestIdolName = entry.name
            end
        end
    end
    return {
        companyRank = my.companyRank,
        companyScore = my.companyScore,
        stageRank = my.stageRank,
        bestGroupRank = bestGroupRank,
        bestGroupName = bestGroupName,
        bestIdolRank = bestIdolRank,
        bestIdolName = bestIdolName,
    }
end

--- 顶栏角标：待办通告 / 待录 demo / 宣发将结束
function SimulationFacade:GetHudBadges()
    local pendingShows, demoReady, endingSoon, producing = 0, 0, 0, 0
    for _, release in pairs(self.state.releases) do
        if release.state == "published" and release.promo then
            for _, show in ipairs(release.promo.shows or {}) do
                if show.status == "open" or show.status == "booked" then
                    pendingShows = pendingShows + 1
                end
            end
            local remain = math.max(0, (release.windowEndsAt or self.state.now) - self.state.now)
            if remain <= 24 * Time.HOUR then endingSoon = endingSoon + 1 end
        end
    end
    for _, song in pairs(self.state.songs) do
        if song.state == "demo_ready" then demoReady = demoReady + 1 end
        if song.state == "producing" then producing = producing + 1 end
    end
    return {
        pendingShows = pendingShows,
        demoReady = demoReady,
        endingSoon = endingSoon,
        producing = producing,
        groups = #GetGroupList(self.state),
    }
end

function SimulationFacade:GetRankings()
    return RankingService.GetRankings(self)
end

--- 音源榜（实时/日/周）
function SimulationFacade:GetMusicCharts()
    local MusicChartService = require("IdolCompany.Domain.MusicChartService")
    return MusicChartService.GetCharts(self)
end

--- 回归档案：已结算（ended）的历次发行，按结束时间倒序。
function SimulationFacade:GetReleaseArchive()
    local items = {}
    for _, release in pairs(self.state.releases or {}) do
        if release.state == "ended" and release.summary then
            table.insert(items, release)
        end
    end
    table.sort(items, function(a, b)
        return (a.summary.endedAt or a.summary.publishedAt or 0) > (b.summary.endedAt or b.summary.publishedAt or 0)
    end)
    return items
end

--- 模拟微博社区：热搜榜（按热度降序，带 rank）
function SimulationFacade:GetWeiboHot()
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.GetHotSearch(self)
end

--- 模拟微博社区：公司微博流（新的在前）
function SimulationFacade:GetWeiboPosts()
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.GetPosts(self)
end

--- 模拟微博社区：按发行计划定位微博
function SimulationFacade:GetWeiboPostByRelease(releaseId)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.FindPostByRelease(self, releaseId)
end

--- 模拟微博社区：热搜话题讨论（无关联微博的热搜点击后展示）
function SimulationFacade:EnsureWeiboTopicThread(item)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.EnsureTopicThread(self, item)
end

--- 模拟微博社区：微博评论区补足到至少 minCount 条（打开弹窗时调用）
function SimulationFacade:EnsureWeiboPostComments(post, minCount)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.EnsurePostComments(self, post, minCount)
end

--- 模拟微博社区：查询某偶像当前在榜的个人趋势（心情变化来源，供档案弹窗 tips）
function SimulationFacade:GetIdolTrends(idolId)
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    return WeiboService.GetIdolTrends(self, idolId)
end

--- 挂载事件热搜提交器：多人服务端用它把事件热搜提交到全局共享榜；
--- 未挂载时（单机）事件热搜落到本地榜。
function SimulationFacade:SetHotSubmitter(submitFn)
    self._hotSubmitter = submitFn
end

function SimulationFacade:GetHotSubmitter()
    return self._hotSubmitter
end


function SimulationFacade:_EnsureRankingNpcs()
    return RankingService.EnsureRankingNpcs(self)
end


--- 多团争用压力：房间占用 / 发行窗 / 日薪
function SimulationFacade:GetContentionStatus()
    return RankingService.GetContentionStatus(self)
end


function SimulationFacade:GetCatalogs()
    return Catalogs
end

-- ========== Tick ==========

function SimulationFacade:Tick(timeStep)
    local state = self.state
    local speed = tonumber(state.debugSpeed) or 1
    local stepIn = math.max(0, (tonumber(timeStep) or 0) * speed)
    -- 累计亚秒，整秒再推进：避免 float now 喂给 os.date / 整点比较
    state._tickFrac = (tonumber(state._tickFrac) or 0) + stepIn
    local whole = math.floor(state._tickFrac)
    state._tickFrac = state._tickFrac - whole
    if whole <= 0 then
        self:_SyncLegacyViews()
        return false
    end
    local base = Time.AsUnix(state.now or Time.Now())
    local last = Time.AsUnix(state.lastTickAt or base)
    local now = base + whole
    local rawDelta = now - last
    local dt = Time.ClampOfflineDelta(rawDelta)
    if dt <= 0 then
        state.now = now
        state.lastTickAt = now
        self:_SyncLegacyViews()
        return false
    end
    -- 分段推进，避免一次大步跳过结算点
    local remain = dt
    local cursor = last
    local changed = false
    while remain > 0 do
        local step = math.min(remain, 60)
        cursor = cursor + step
        state.now = cursor
        self:_Advance(step)
        remain = remain - step
        changed = true
    end
    state.now = now
    state.lastTickAt = now
    self:_SyncLegacyViews()
    return changed
end

function SimulationFacade:_Advance(dt)
    local state = self.state
    local hours = dt / Time.HOUR

    -- 日切
    local dayKey = Time.DayKey(state.now)
    if dayKey ~= state.dayKey then
        CompanyService.DayRollover(self, dayKey)
        -- 连续在线跨天：按现实日期补发每日登录星光
        StarLightService.MaybeDailyLogin(self)
    end

    -- 状态推进：空闲无自动恢复；体力/心情低 → 健康流失 → 退圈
    CompanyService.AdvanceIdleRecovery(self, hours)
    ConditionService.AdvanceCondition(self, hours)

    -- 练习日程
    PracticeService.AdvanceSchedules(self, dt)
    ActivityService.AdvanceActivities(self)

    -- 员工灵感 / 培训到期
    if StaffService.NormalizeState then
        StaffService.NormalizeState(self)
    end
    StaffService.AdvanceResearch(self, hours)
    if StaffService.AdvanceTraining then
        StaffService.AdvanceTraining(self)
    end

    -- 做曲 / 录音到期
    ProductionService.AdvanceProducing(self)
    SongLibraryService.AdvanceRecording(self)
    if SongLibraryService.AdvanceMusicVideo then
        SongLibraryService.AdvanceMusicVideo(self)
    end
    AlbumService.AdvanceAssembling(self)

    -- 宣发双轨
    for _, release in pairs(state.releases) do
        if release.state == "published" and release.promo then
            PromotionService.AdvancePromotion(self, release, dt)
            if release.windowEndsAt and state.now >= release.windowEndsAt then
                PromotionService.EndRelease(self, release, "回归期结束")
            end
        end
    end

    -- 模拟微博社区：趋势效果结算（每 10 分钟）+ 热搜热度衰减 + 微博互动推进（评论/点赞/转发持续增长）
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    state.weibo = state.weibo or {}
    state.weibo._trendAcc = (state.weibo._trendAcc or 0) + dt
    if state.weibo._trendAcc >= 600 then
        state.weibo._trendAcc = state.weibo._trendAcc - 600
        WeiboService.SettleTrendEffects(self)
    end
    WeiboService.AdvancePosts(self, hours)
    WeiboService.DecayHot(self, hours)

    -- 公司粉丝 = 全员个人粉之和；组合粉 = 成员个人粉之和 + 专属团粉盘（派生值，变动后同步）
    Shared.SyncCompanyFans(self)
    Shared.SyncGroupFans(self)
end


function SimulationFacade:_DayRollover(dayKey)
    return CompanyService.DayRollover(self, dayKey)
end


function SimulationFacade:_AdvanceSchedules(dt)
    return PracticeService.AdvanceSchedules(self, dt)
end


function SimulationFacade:_MemberCompletion(idol, song, release)
    return PromotionService.MemberCompletion(self, idol, song, release)
end


function SimulationFacade:_AdvancePromotion(release, dt)
    return PromotionService.AdvancePromotion(self, release, dt)
end


function SimulationFacade:_SettleShow(release, show)
    return PromotionService.SettleShow(self, release, show)
end


function SimulationFacade:_EndRelease(release, reason)
    return PromotionService.EndRelease(self, release, reason)
end


function SimulationFacade:_GenerateShowSchedule(release)
    return PromotionService.GenerateShowSchedule(self, release)
end


-- ========== Commands ==========

function SimulationFacade:BootstrapNewGame(payload)
    return CompanyService.BootstrapNewGame(self, payload)
end


--- 运行中切换开局模式（会重置进度）
function SimulationFacade:SwitchStartMode(payload)
    return CompanyService.SwitchStartMode(self, payload)
end


function SimulationFacade:SetDebugSpeed(payload)
    return CompanyService.SetDebugSpeed(self, payload)
end


function SimulationFacade:DebugEnsureGroup(payload)
    return CompanyService.DebugEnsureGroup(self, payload)
end


function SimulationFacade:DebugAddPrep(payload)
    return CompanyService.DebugAddPrep(self, payload)
end


function SimulationFacade:DebugSetCompanyLevel(payload)
    return CompanyService.DebugSetCompanyLevel(self, payload)
end


function SimulationFacade:DebugMaxEverything(payload)
    return CompanyService.DebugMaxEverything(self, payload)
end


function SimulationFacade:DebugFinishAlbum(payload)
    return CompanyService.DebugFinishAlbum(self, payload)
end


function SimulationFacade:DebugSkipTraining(payload)
    payload = payload or {}
    local count = PracticeService.SkipActiveSchedules(self)
    Shared.PushNotice(self.state, count > 0
        and ("调试：已完成 " .. count .. " 项练习/休息日程。")
        or "调试：没有进行中的练习/休息日程。")
    self:_SyncLegacyViews()
    return Shared.Ok("训练已跳过", { count = count })
end


function SimulationFacade:DebugAddCash(payload)
    return CompanyService.DebugAddCash(self, payload)
end


function SimulationFacade:DebugFinishMusicVideo(payload)
    return CompanyService.DebugFinishMusicVideo(self, payload)
end


function SimulationFacade:DebugFinishSongProduction(payload)
    return CompanyService.DebugFinishSongProduction(self, payload)
end


--- 调试：立即结算已报名或进行中的舞台（跳过等待），按 programId 或 showId 定位最早一场。
function SimulationFacade:DebugSettleShow(payload)
    payload = payload or {}
    local programId = payload.programId
    local showId = payload.showId
    local target
    for _, release in pairs(self.state.releases or {}) do
        for _, show in ipairs((release.promo and release.promo.shows) or {}) do
            if (show.status == "booked" or show.status == "live")
                and (showId == nil or show.id == showId)
                and (programId == nil or PromotionService.ProgramIdOf(show) == programId) then
                if not target or (show.startAt or 0) < (target.show.startAt or 0) then
                    target = { release = release, show = show }
                end
            end
        end
    end
    if not target then
        return Shared.Fail("没有找到已报名或进行中的舞台")
    end
    if target.show.status == "booked" then
        PromotionService.StartShow(self, target.release, target.show)
    end
    local ShowEventService = require("IdolCompany.Domain.ShowEventService")
    ShowEventService.Finish(self, target.show)
    PromotionService.SettleShow(self, target.release, target.show)
    self:_SyncLegacyViews()
    return Shared.Ok("舞台已结算：" .. (target.show.name or "节目"), target.show.result)
end


function SimulationFacade:GetAudition()
    return RecruitService.GetAudition(self)
end


function SimulationFacade:StartAudition(payload)
    return RecruitService.StartAudition(self, payload)
end


function SimulationFacade:SignTrainee(payload)
    return RecruitService.SignTrainee(self, payload)
end


function SimulationFacade:EndAudition(payload)
    return RecruitService.EndAudition(self, payload)
end


function SimulationFacade:UpdateIdolAppearance(payload)
    return RecruitService.UpdateIdolAppearance(self, payload)
end


function SimulationFacade:FireTrainee(payload)
    return RecruitService.FireTrainee(self, payload)
end


function SimulationFacade:CreateGroup(payload)
    return GroupService.CreateGroup(self, payload)
end

function SimulationFacade:RestoreMissingGroups(sourceState)
    return GroupService.RestoreMissingGroups(self, sourceState)
end

function SimulationFacade:BuildRestoreGroupPayloads(sourceState)
    return GroupService.BuildRestorePayloads(self, sourceState)
end


function SimulationFacade:RenameGroup(payload)
    return GroupService.RenameGroup(self, payload)
end


function SimulationFacade:SetGroupRoles(payload)
    return GroupService.SetGroupRoles(self, payload)
end


function SimulationFacade:AddGroupMember(payload)
    return GroupService.AddGroupMember(self, payload)
end


function SimulationFacade:RemoveGroupMember(payload)
    return GroupService.RemoveGroupMember(self, payload)
end


function SimulationFacade:DisbandGroup(payload)
    return GroupService.DisbandGroup(self, payload)
end


function SimulationFacade:CreateReleasePlan(payload)
    return ReleaseService.CreateReleasePlan(self, payload)
end


function SimulationFacade:CancelReleasePlan(payload)
    return ReleaseService.CancelReleasePlan(self, payload)
end


function SimulationFacade:PublishRelease(payload)
    return ReleaseService.PublishRelease(self, payload)
end


function SimulationFacade:BookShow(payload)
    return PromotionService.BookShow(self, payload)
end


function SimulationFacade:CancelBooking(payload)
    return PromotionService.CancelBooking(self, payload)
end


function SimulationFacade:EndPromoWindow(payload)
    return PromotionService.EndPromoWindow(self, payload)
end


function SimulationFacade:CloseRelease(payload)
    return PromotionService.CloseRelease(self, payload)
end


function SimulationFacade:BookActivity(payload)
    return ActivityService.BookActivity(self, payload)
end


function SimulationFacade:CancelActivity(payload)
    return ActivityService.CancelActivity(self, payload)
end


function SimulationFacade:GetWeekGrid(groupId, weekOffset)
    return ActivityService.BuildWeekGrid(self, groupId, weekOffset)
end


function SimulationFacade:GetGroupPhase(groupId)
    local group = self.state.groups[groupId]
    return ActivityService.PhaseOf(self.state, group)
end


function SimulationFacade:GetIdolScheduleText(idol)
    return ActivityService.StatusText(self.state, idol)
end


function SimulationFacade:GetWeeklyShowClock()
    local list = {}
    for _, event in ipairs(Catalogs.AllDailyEvents()) do
        for _, slot in ipairs(Catalogs.SHOW_SLOTS or {}) do
            table.insert(list, {
                id = event.id .. "_" .. tostring(event.weekday) .. "_" .. slot.id,
                name = event.name,
                weekday = event.weekday,
                hour = slot.hour,
                slotId = slot.id,
                slotLabel = slot.label,
                category = event.category,
                fee = event.fee,
            })
        end
    end
    return list
end


function SimulationFacade:GetNextShow(groupId)
    local group = self.state.groups[groupId]
    if not group then return nil end
    local release = self:GetActiveRelease(group.id)
    if not release or release.state ~= "published" then return nil end
    local show, joinState = PromotionService.FindNextShow(release, self.state.now)
    if not show then return nil end
    return {
        show = show,
        release = release,
        joinState = joinState,
        remain = math.max(0, (show.startAt or self.state.now) - self.state.now),
    }
end

function SimulationFacade:GetTodayProgramView(programId)
    local program = Catalogs.Program(programId)
    if not program then return nil end
    local now = self.state.now
    local today = PromotionService.TodayOccurrence(program, now)
    local nextOcc = PromotionService.NextOccurrence(program, now)
    local bookings = {}
    for _, group in ipairs(self:GetGroups()) do
        local show, release, joinState = PromotionService.FindGroupShow(self, group.id, program.id, now)
        if show then
            table.insert(bookings, {
                group = group,
                show = show,
                release = release,
                joinState = joinState,
            })
        end
    end
    return {
        program = program,
        today = today,
        nextOcc = nextOcc,
        bookings = bookings,
        isToday = today ~= nil,
        remain = (today and today.nextSlot and today.remain)
            or (nextOcc and math.max(0, nextOcc.startAt - now) or 0),
        nextStartAt = (today and today.nextSlot and today.nextSlot.startAt)
            or (nextOcc and nextOcc.startAt)
            or nil,
    }
end

function SimulationFacade:GetEligibleShowAlbums(groupId)
    return PromotionService.CollectEligibleAlbums(self, groupId)
end


--- 某节目（打歌/综艺/电台）下玩家已报名或进行中的场次，按开演时间升序。
function SimulationFacade:GetProgramBookings(programId)
    local items = {}
    if not programId then return items end
    for _, release in pairs(self.state.releases or {}) do
        for _, show in ipairs((release.promo and release.promo.shows) or {}) do
            if (show.status == "booked" or show.status == "live") and PromotionService.ProgramIdOf(show) == programId then
                local group = (show.bookedGroupId and self.state.groups[show.bookedGroupId])
                    or self.state.groups[release.groupId]
                -- 单人参与：报名行展示成员名
                local memberName = nil
                if show.bookedMemberId then
                    local idol = self.state.idols[show.bookedMemberId]
                    memberName = idol and idol.name
                end
                table.insert(items, {
                    showId = show.id,
                    releaseId = release.id,
                    startAt = show.startAt,
                    slotLabel = show.slotLabel,
                    weekday = show.weekday,
                    groupName = group and group.name or "",
                    memberName = memberName,
                    fee = show.feePaid or show.fee,
                    status = show.status,
                })
            end
        end
    end
    table.sort(items, function(a, b) return (a.startAt or 0) < (b.startAt or 0) end)
    return items
end


function SimulationFacade:StartPractice(payload)
    return PracticeService.StartPractice(self, payload)
end

function SimulationFacade:PlaceMembersInRoom(payload)
    return PracticeService.PlaceMembersInRoom(self, payload)
end

function SimulationFacade:GetActiveRoomSchedule(roomId)
    return PracticeService.GetActiveRoomSchedule(self.state, roomId)
end

function SimulationFacade:GetRoomOccupants(roomId, studioZone)
    return PracticeService.GetRoomOccupants(self.state, roomId, studioZone)
end

function SimulationFacade:GetRoomOccupantIds(roomId, studioZone)
    return PracticeService.GetRoomOccupantIds(self.state, roomId, studioZone)
end

function SimulationFacade:GetPreparingReleasesForIdols(idolIds)
    return PracticeService.GetPreparingReleasesForIdols(self.state, idolIds)
end

function SimulationFacade:EstimatePracticeSession(payload)
    return PracticeService.EstimateSession(self.state, payload)
end

function SimulationFacade:NormalizeRoomOccupancy()
    return PracticeService.NormalizeRoomOccupancy(self.state)
end


function SimulationFacade:StartRest(payload)
    return PracticeService.StartRest(self, payload)
end


function SimulationFacade:CancelSchedule(payload)
    return PracticeService.CancelSchedule(self, payload)
end


function SimulationFacade:ExpandPracticeRoom(payload)
    return PracticeService.ExpandPracticeRoom(self, payload)
end


function SimulationFacade:ExpandLoungeRoom(payload)
    return PracticeService.ExpandLoungeRoom(self, payload)
end


function SimulationFacade:HireTeacher(payload)
    return PracticeService.HireTeacher(self, payload)
end


function SimulationFacade:AssignTeacher(payload)
    return PracticeService.AssignTeacher(self, payload)
end







function SimulationFacade:StartStaffRecruit(payload)
    return StaffService.StartStaffRecruit(self, payload)
end

function SimulationFacade:HireStaff(payload)
    return StaffService.HireStaff(self, payload)
end


function SimulationFacade:FireStaff(payload)
    return StaffService.FireStaff(self, payload)
end


function SimulationFacade:UpgradeStudio(payload)
    return StaffService.UpgradeStudio(self, payload)
end


-- ===== 房间升级体系 =====

--- 升级房间（办公室/练习室/制作室/休息室/教学室）
function SimulationFacade:UpgradeRoom(payload)
    local RoomService = require("IdolCompany.Domain.RoomService")
    return RoomService.UpgradeRoom(self, payload)
end

-- ===== 房间装修系统 =====

--- 摆放装饰（首次摆放自动购买，扣资金）
function SimulationFacade:PlaceDecor(payload)
    local DecorService = require("IdolCompany.Domain.DecorService")
    return DecorService.PlaceDecor(self, payload)
end

--- 收起装饰（物品保留在仓库）
function SimulationFacade:RemoveDecor(payload)
    local DecorService = require("IdolCompany.Domain.DecorService")
    return DecorService.RemoveDecor(self, payload)
end

--- 装修面板数据（槽位/仓库/商店/增益汇总）
function SimulationFacade:GetDecorOverview(roomId)
    local DecorService = require("IdolCompany.Domain.DecorService")
    return DecorService.GetDecorOverview(self, roomId)
end

--- 房间等级概要（升级行展示）
function SimulationFacade:GetRoomInfo(roomId)
    local RoomService = require("IdolCompany.Domain.RoomService")
    return RoomService.GetRoomInfo(self, roomId)
end

--- 房间升级信息（升级弹窗：条件 + 效果对比）
function SimulationFacade:GetRoomUpgradeInfo(roomId)
    local RoomService = require("IdolCompany.Domain.RoomService")
    return RoomService.GetUpgradeInfo(self, roomId)
end


function SimulationFacade:SetStaffAssignment(payload)
    return StaffService.SetStaffAssignment(self, payload)
end


function SimulationFacade:TrainStaff(payload)
    return StaffService.TrainStaff(self, payload)
end


function SimulationFacade:TrainStaffAttr(payload)
    return StaffService.TrainStaffAttr(self, payload)
end


function SimulationFacade:ProduceDailyTag(payload)
    return StaffService.ProduceDailyTag(self, payload)
end


function SimulationFacade:StartSongProduction(payload)
    return ProductionService.StartSongProduction(self, payload)
end


function SimulationFacade:StartRecording(payload)
    return SongLibraryService.StartRecording(self, payload)
end

function SimulationFacade:StartMusicVideo(payload)
    return SongLibraryService.StartMusicVideo(self, payload)
end

function SimulationFacade:GetReleaseChecklist(releaseId)
    local release = releaseId and self.state.releases[releaseId] or nil
    return Shared.ReleaseChecklist(self.state, release)
end


-- 兼容旧 gateway 未注册时的安全空实现
function SimulationFacade:GetFinancialSummary()
    return CompanyService.GetFinancialSummary(self)
end


function SimulationFacade:GetCompanyAlerts()
    return CompanyService.GetCompanyAlerts(self)
end


function SimulationFacade:GetRecruitmentStatus()
    local audition = self.state.audition
    local free, inGroup = 0, 0
    for _, idol in pairs(self.state.idols) do
        if idol.groupId then inGroup = inGroup + 1 else free = free + 1 end
    end
    return {
        audition = audition,
        freeCount = free,
        inGroupCount = inGroup,
        message = (audition and audition.active) and "试镜进行中" or "可开启普通/高潜试镜",
    }
end

function SimulationFacade:GetLatestRelease()
    local latest
    for _, release in pairs(self.state.releases) do
        if not latest or (release.createdAt or 0) > (latest.createdAt or 0) then
            latest = release
        end
    end
    return latest
end

function SimulationFacade:GetReleaseOperationInfo()
    local report = self:GetReport()
    local items = report.items or {}
    return {
        items = items,
        summary = report.summary,
        message = #items == 0 and "暂无进行中的回归期" or "报告已更新",
        promotionCost = 0,
        stageCost = 0,
    }
end

function SimulationFacade:GetReprintInfo()
    return { cost = 0, batchSize = 0 }
end

function SimulationFacade:GetCompanyGrowthSummary()
    local cap = StaffService.GetCapacity(self)
    return {
        level = cap.level or 1,
        name = "工作室",
        isMaxLevel = (cap.level or 1) >= (cap.maxLevel or 3),
        nextRequired = cap.nextFee or 0,
        staffSlots = cap.staffSlots,
        baseStaffSlots = cap.baseStaffSlots,
        staffSlotsFromLevel = cap.staffSlotsFromLevel,
        produceSlots = cap.produceSlots,
        staffCount = cap.staffCount,
        companyLevel = cap.companyLevel,
    }
end

--- 公司等级/经验/评级完整信息（供 UI）
function SimulationFacade:GetCompanyGrowth()
    return CompanyGrowthService.GetInfo(self)
end

--- 公司等级解锁清单（供 UI）
function SimulationFacade:GetCompanyUnlocks()
    return CompanyGrowthService.GetUnlocks(self)
end

--- 单个情绪解锁信息（供词条页面弹窗展示）
function SimulationFacade:GetMoodUnlockInfo(payload)
    local moodId = payload and payload.moodId
    return CompanyGrowthService.MoodUnlockInfo(self, moodId)
end

--- 花资金解锁情绪（公司等级达标 + 资金充足）
function SimulationFacade:UnlockMood(payload)
    return CompanyGrowthService.UnlockMood(self, payload)
end

--- 公司评级信息（供 UI）
function SimulationFacade:GetCompanyRating()
    return CompanyGrowthService.GetRating(self)
end

function SimulationFacade:GetDepartmentUpgradeOptions()
    return {}
end

function SimulationFacade:GetMemberStatus(member)
    if not member then return "未知", "" end
    if member.status == "retired" then return "已退圈", "健康崩溃退出团体" end
    local cond = member.condition or {}
    local health = tonumber(cond.health) or 100
    local stamina = tonumber(cond.stamina) or 100
    local mood = tonumber(cond.mood) or 100
    if health <= 30 then return "健康告急", "尽快休息或用道具恢复，否则将退圈" end
    if stamina <= 20 then return "透支", "建议安排休息" end
    if mood < 40 then return "情绪低落", "建议安排休息" end
    return "状态良好", "可安排练习"
end

function SimulationFacade:GetRoleLabel(member)
    return "成员"
end

function SimulationFacade:GetBrandConsistency()
    return 70
end

function SimulationFacade:GetConcepts()
    return {}
end

function SimulationFacade:GetPromotionRoutes()
    return {}
end

function SimulationFacade:GetMusicShows()
    return Catalogs.MUSIC_SHOWS
end

function SimulationFacade:GetReleaseReturnOnInvestment()
    return 0
end

function SimulationFacade:GetTeamBrandOptions()
    return {
        types = { "女子团体", "男子团体" },
        colors = { "薄荷绿" },
        fandoms = { "LIT" },
        slogans = { "一起点亮每一刻" },
    }
end

function SimulationFacade:GetProjectRoomActivity()
    return nil
end

function SimulationFacade:GetTeamReadiness()
    local members = self:GetIdols()
    if #members == 0 then return 0, 0, 0 end
    local ability = 0
    for _, member in ipairs(members) do
        local stats = member.stats or {}
        ability = ability + ((stats.vocal or 50) + (stats.dance or 50) + (stats.stage or 50) + (stats.rap or 50)) / 4
    end
    ability = ability / #members
    return ability, #members, 70
end

function SimulationFacade:GetMemberById(memberId)
    if not memberId or not self.state or not self.state.idols then return nil end
    return self.state.idols[memberId]
end

return SimulationFacade
