--[[
  IDOL LAB SimulationFacade — 编排入口
  领域命令已下沉 Domain/*Service；本文件保留编排 / 只读 API / Legacy shim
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
local RankingService = require("IdolCompany.Domain.RankingService")
local ActivityService = require("IdolCompany.Domain.ActivityService")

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
local HasTrait = Shared.HasTrait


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
    self.companyName = state.name
    self.notice = state.notice
    local res = state.resources or {}
    self.cash = res.cash
    self.fans = res.fans
    self.reputation = res.reputation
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
    if data.version ~= Schema.STATE_VERSION then
        return false, "旧存档已作废，请开新档（需要 version=2）"
    end
    self.state = data
    if not self.state.lastTickAt then
        self.state.lastTickAt = self.state.now or Time.Now()
    end
    self.state.albums = self.state.albums or {}
    if Schema.NormalizeKeyedCollections then
        Schema.NormalizeKeyedCollections(self.state)
    elseif Schema.NormalizeGroups then
        Schema.NormalizeGroups(self.state)
    end
    if Schema.NormalizeTagInventory then
        self.state.tags = Schema.NormalizeTagInventory(self.state.tags)
    end
    for _, song in pairs(self.state.songs or {}) do
        Schema.NormalizeSongRecord(song)
    end
    if StaffService.NormalizeState then
        StaffService.NormalizeState(self)
    end
    if ActivityService.NormalizeState then
        ActivityService.NormalizeState(self)
    end
    if PracticeService.NormalizeRoomOccupancy then
        PracticeService.NormalizeRoomOccupancy(self.state)
    end
    self:_SyncLegacyViews()
    return true, "已加载新规则存档"
end

function SimulationFacade:GetState()
    return self.state
end

function SimulationFacade:GetResources()
    return self.state.resources
end

function SimulationFacade:GetNotice()
    return self.state.notice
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

function SimulationFacade:GetIdleSongs()
    return GetSongList(self.state, "library_idle")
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
    end

    -- 自然恢复 / 伤病
    CompanyService.AdvanceIdleRecovery(self, hours)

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


function SimulationFacade:StartPractice(payload)
    return PracticeService.StartPractice(self, payload)
end

function SimulationFacade:PlaceMembersInRoom(payload)
    return PracticeService.PlaceMembersInRoom(self, payload)
end

function SimulationFacade:GetActiveRoomSchedule(roomId)
    return PracticeService.GetActiveRoomSchedule(self.state, roomId)
end

function SimulationFacade:GetRoomOccupants(roomId)
    return PracticeService.GetRoomOccupants(self.state, roomId)
end

function SimulationFacade:GetRoomOccupantIds(roomId)
    return PracticeService.GetRoomOccupantIds(self.state, roomId)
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


function SimulationFacade:HireTeacher(payload)
    return PracticeService.HireTeacher(self, payload)
end


function SimulationFacade:AssignTeacher(payload)
    return PracticeService.AssignTeacher(self, payload)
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
        reputation = self.state.resources.reputation,
        isMaxLevel = (cap.level or 1) >= (cap.maxLevel or 3),
        nextRequired = cap.nextFee or 0,
        staffSlots = cap.staffSlots,
        produceSlots = cap.produceSlots,
        staffCount = cap.staffCount,
    }
end

function SimulationFacade:GetDepartmentUpgradeOptions()
    return {}
end

function SimulationFacade:GetMemberStatus(member)
    if not member then return "未知", "" end
    if (member.fatigue or 0) >= 75 then return "疲劳", "建议休息" end
    if (member.mood or 100) < 40 then return "情绪低落", "建议休息" end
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
