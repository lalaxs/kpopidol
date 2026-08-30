--[[
  IDOL LAB SimulationFacade — 编排入口
  领域命令已下沉 Domain/*Service；本文件保留编排与只读 API。
]]

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local SimulationClock = require("IdolCompany.Core.SimulationClock")
local AdvanceCoordinator = require("IdolCompany.Core.AdvanceCoordinator")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local StateSerializer = require("IdolCompany.Persistence.SimulationStateSerializer")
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
local RewardMailService = require("IdolCompany.Domain.RewardMailService")
local SpeedUpService = require("IdolCompany.Domain.SpeedUpService")
local WelfareService = require("IdolCompany.Domain.WelfareService")
local AdRewardService = require("IdolCompany.Domain.AdRewardService")
local DecorService = require("IdolCompany.Domain.DecorService")
local ShowService = require("IdolCompany.Domain.ShowService")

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
    self.state = Schema.CreateOfficialStartState()
    self.playerProfile = nil
    self.ownerId = "local"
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

function SimulationFacade:SetOwnerId(ownerId)
    self.ownerId = ownerId and tostring(ownerId) or "local"
end

function SimulationFacade:SetHotBoardProvider(provider)
    self._hotBoardProvider = provider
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
    local data = StateSerializer.Export(self.state)
    if data.weibo then
        -- 热搜讨论串缓存可随时重建，不入存档（瘦身）；多人下 hot 由共享榜云端维护
        data.weibo._threadCache = nil
        if self._hotBoardProvider then
            data.weibo.hot = {}
        end
        -- 兜底：会话内打开旧帖补齐的评论区只保留最近窗口，更旧的清空（可确定性重建，不入存档）
        Schema.TrimWeiboCommentsForSave(data.weibo)
    end
    if data.rankings then
        -- 真实玩家竞争池是全服实时排行快照，由服务器动态注入，不持久化到个人存档
        data.rankings.realPool = nil
    end
    return data
end

function SimulationFacade:ImportSaveData(data)
    local state, message = StateSerializer.Import(data, Time.Now())
    if not state then
        return false, message
    end
    self.state = state
    self.state.activityShows = self.state.activityShows or {}
    if data and data.ownerId then self.ownerId = tostring(data.ownerId) end
    StarLightService.NormalizeState(self.state)
    RewardMailService.NormalizeState(self.state)
    SpeedUpService.NormalizeState(self.state)
    WelfareService.NormalizeState(self.state)
    AdRewardService.NormalizeState(self.state)
    DecorService.NormalizeState(self.state)
    ShowService.NormalizeState(self)
    ShowService.NormalizeActivityState(self)
    -- 读档兜底：dailyReports 滚动窗口（旧档可能已累积大量经营报告）
    CompanyService.TrimDailyReports(self.state)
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

--- 资金兑换星光（每日限量，支持一次兑换多份）
function SimulationFacade:ExchangeStarlight(payload)
    local count = (payload and payload.count) or 1
    return StarLightService.Exchange(self, count)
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

--- 福利只读信息（每日/永久进度 + 领取状态）
function SimulationFacade:GetWelfareInfo()
    return WelfareService.GetInfo(self)
end

--- 记录一次完整观看的广告（客户端广告回调成功后调用）
function SimulationFacade:RecordWelfareAd()
    return WelfareService.RecordAd(self)
end

--- 领取福利奖励（每日档位 / 永久节点 / 每日星光或加速券）
function SimulationFacade:ClaimWelfareReward(payload)
    return WelfareService.Claim(self, payload)
end

-- ===== 奖励信箱（每日登录 / 周评级 / 打歌上榜 → 邮件领取）=====

--- 信箱列表只读信息（弹窗展示用）
function SimulationFacade:GetRewardMailInfo()
    return RewardMailService.GetInfo(self)
end

--- 入口角标用：未领取邮件数量与星光合计
function SimulationFacade:GetRewardMailPending()
    return RewardMailService.GetPending(self.state)
end

--- 领取一封奖励邮件（星光到账并移除）
function SimulationFacade:ClaimRewardMail(payload)
    local mailId = type(payload) == "table" and payload.mailId or nil
    return RewardMailService.Claim(self, mailId)
end

--- 一键领取全部奖励邮件
function SimulationFacade:ClaimAllRewardMails()
    return RewardMailService.ClaimAll(self)
end

--- 广告直通奖励只读信息（「看广告立即完成」每日剩余次数 / 资金星光单次收益）
function SimulationFacade:GetAdRewardInfo()
    return AdRewardService.GetInfo(self)
end

--- 看广告立即完成挂机任务（不消耗加速券，每日限量）
function SimulationFacade:WatchAdCompleteTask(payload)
    return AdRewardService.CompleteTask(self, payload)
end

--- 看广告获得资金
function SimulationFacade:WatchAdGainCash()
    return AdRewardService.GainCash(self)
end

--- 看广告获得星光
function SimulationFacade:WatchAdGainStarlight()
    return AdRewardService.GainStarlight(self)
end

--- 看广告解锁整容（肤色/刘海/后发/眼睛等固定外形编辑权，一次性永久生效）
function SimulationFacade:WatchAdUnlockCosmetic()
    return AdRewardService.UnlockCosmetic(self)
end

--- 使用 1 张广告券：跳过广告直接获得奖励（kind = speed/cash/starlight/cosmetic/rename）
function SimulationFacade:UseAdTicket(payload)
    return AdRewardService.UseAdTicket(self, payload)
end

--- 看广告获取改名次数（+1 次，存 adBonus.renameCharges）
function SimulationFacade:WatchAdGainRenameCharge()
    return AdRewardService.GainRenameCharge(self)
end

--- 成员改名（消耗 1 次改名机会）
function SimulationFacade:RenameIdol(payload)
    return AdRewardService.RenameIdol(self, payload)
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

-- 删除曲库歌曲（制作/录音投入不退还）
function SimulationFacade:DeleteSong(payload)
    return SongLibraryService.DeleteSong(self, payload)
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

function SimulationFacade:GetEligibleShowAlbums(groupId)
    return PromotionService.CollectEligibleAlbums(self, groupId)
end

function SimulationFacade:GetTodayProgramView(programId)
    local program = Catalogs.Program(programId)
    if not program then return nil end
    local weekdays = program.weekdays or (program.weekday ~= nil and { program.weekday } or {})
    local viewProgram = {
        id = program.id,
        name = program.name,
        category = program.category,
        weekdays = weekdays,
        weekday = program.weekday,
        hourOfDay = program.hourOfDay,
    }
    local today = PromotionService.TodayOccurrence(viewProgram, self.state.now)
    local nextOcc = PromotionService.NextOccurrence(viewProgram, self.state.now)
    return {
        program = program,
        today = today,
        nextOcc = nextOcc,
        isToday = today ~= nil,
        remain = (today and today.nextSlot and today.remain)
            or (nextOcc and math.max(0, nextOcc.startAt - self.state.now) or 0),
    }
end

function SimulationFacade:GetProgramBookings(programId)
    return PromotionService.GetProgramBookings(self, programId)
end

--- 活动页节目场次（舞台半小时制 / 综艺电台每日单场，滚动预铺）
function SimulationFacade:GetActivitySchedule()
    return ShowService.GetActivitySchedule(self)
end

--- 今天是否已参加过综艺/电台（每日限 1 次）
function SimulationFacade:HasVarietyParticipationToday(programId)
    return ShowService.HasVarietyParticipationToday(self, programId)
end

-- 报告/榜单查询组（拆分自本文件，见 IdolCompany/Domain/SimulationReports.lua）
require("IdolCompany.Domain.SimulationReports").Install(SimulationFacade)

-- 微博/榜单查询组（拆分自本文件，见 IdolCompany/Domain/SimulationWeiboViews.lua）
require("IdolCompany.Domain.SimulationWeiboViews").Install(SimulationFacade)
function SimulationFacade:Tick(timeStep)
    local whole = SimulationClock.ConsumeWholeSeconds(self.state, timeStep)
    if whole <= 0 then
        self:_SyncLegacyViews()
        return false
    end
    local changed = AdvanceCoordinator.Advance(self.state, whole, function(step)
        self:_Advance(step)
    end)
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
    -- 回归期舞台节目表：开演 / live 事件滚动 / 结算
    ShowService.AdvanceShows(self, dt)

    -- 房间升级任务（扣款后耗时至 endsAt 完成）
    local RoomService = require("IdolCompany.Domain.RoomService")
    RoomService.AdvanceRoomUpgrades(self)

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

    -- 模拟微博社区：趋势效果结算（每 10 分钟）+ 趋势热度衰减
    -- （微博点赞/转发等互动数据发布时即确定，不再随时间增长）
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    state.weibo = state.weibo or {}
    state.weibo._trendAcc = (state.weibo._trendAcc or 0) + dt
    if state.weibo._trendAcc >= 600 and not state.weibo._suppressTrendEffects then
        local ticks = math.floor(state.weibo._trendAcc / 600)
        state.weibo._trendAcc = state.weibo._trendAcc - ticks * 600
        for _ = 1, ticks do
            WeiboService.SettleTrendEffects(self)
        end
        state.weibo.trendSettlementAt = state.now
    elseif state.weibo._trendAcc >= 600 and state.weibo._suppressTrendEffects then
        state.weibo._trendAcc = state.weibo._trendAcc % 600
    end
    -- 微博互动数据（点赞/转发/评论数）发布时即确定，不再随时间推进（旧 AdvancePosts 已随重构移除）
    -- 环境热搜：回归期随机个人趋势 + 低状态成员热搜（提交走 SubmitEvent，单机/多人通用）
    WeiboService.AdvanceAmbientTrends(self, hours)
    if not self._hotBoardProvider then
        WeiboService.DecayHot(self, hours)
    end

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


function SimulationFacade:_AdvancePromotion(release, dt)
    return PromotionService.AdvancePromotion(self, release, dt)
end


function SimulationFacade:_EndRelease(release, reason)
    return PromotionService.EndRelease(self, release, reason)
end


-- ========== Commands ==========

function SimulationFacade:BootstrapNewGame(payload)
    return CompanyService.BootstrapNewGame(self, payload)
end

function SimulationFacade:SetDebugSpeed(payload)
    return CompanyService.SetDebugSpeed(self, payload)
end



-- 调试命令组（拆分自本文件，见 IdolCompany/Domain/SimulationDebug.lua）
require("IdolCompany.Domain.SimulationDebug").Install(SimulationFacade)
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


function SimulationFacade:EndPromoWindow(payload)
    return PromotionService.EndPromoWindow(self, payload)
end


function SimulationFacade:CloseRelease(payload)
    return PromotionService.CloseRelease(self, payload)
end


function SimulationFacade:BookActivity(payload)
    return ActivityService.BookActivity(self, payload)
end


function SimulationFacade:BookShow(payload)
    return ShowService.BookShow(self, payload)
end


function SimulationFacade:CancelBooking(payload)
    return ShowService.CancelBooking(self, payload)
end


--- 回归期节目日程只读查询（节目日程弹窗用）
function SimulationFacade:GetShowSchedule(releaseId)
    return ShowService.GetSchedule(self, releaseId)
end


function SimulationFacade:GetGroupPhase(groupId)
    local group = self.state.groups[groupId]
    return ActivityService.PhaseOf(self.state, group)
end


function SimulationFacade:GetIdolScheduleText(idol)
    return ActivityService.StatusText(self.state, idol)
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

--- 领取装修礼包（打歌舞台一位奖励）：随机下发未拥有家具/资金兜底
function SimulationFacade:ClaimDecorGift(payload)
    local DecorService = require("IdolCompany.Domain.DecorService")
    return DecorService.ClaimDecorGift(self, payload)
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
