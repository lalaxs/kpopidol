-- 拆分自 Domain/SimulationFacade.lua：报告/榜单查询组（Install 模式，挂载回门面表）
local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")
local RankingService = require("IdolCompany.Domain.RankingService")
local MusicChartService = require("IdolCompany.Domain.MusicChartService")

local SimulationReports = {}

--- 把报告/榜单查询挂载到门面表（由 SimulationFacade 在文件末尾调用）
function SimulationReports.Install(Facade)
    local SimulationFacade = Facade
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

function SimulationFacade:GetReport()
    local items = {}
    local activePromo = 0
    local activePrep = 0
    for _, release in pairs(self.state.releases) do
        if release.state == "published" and release.promo then
            activePromo = activePromo + 1
            local group = self.state.groups[release.groupId]
            local remain = math.max(0, (release.windowEndsAt or self.state.now) - self.state.now)
            -- 回归期节目表（打歌/综艺/电台）：可报名数 / 已报名数 / 下一档
            local pendingShows, bookedShows = 0, 0
            local nextShowName, nextShowAt = nil, nil
            local stage = release.promo.stage or {}
            for _, show in ipairs(release.promo.shows or {}) do
                if show.status == "open" and (show.startAt or 0) > self.state.now then
                    pendingShows = pendingShows + 1
                elseif show.status == "booked" then
                    bookedShows = bookedShows + 1
                end
                if (show.status == "open" or show.status == "booked")
                    and (not nextShowAt or (show.startAt or 0) < nextShowAt) then
                    nextShowAt = show.startAt or 0
                    nextShowName = show.name
                end
            end
            table.insert(items, {
                releaseId = release.id,
                title = release.title,
                groupId = release.groupId,
                groupName = group and group.name or "",
                sales = release.promo.sales.units,
                revenue = release.promo.sales.revenue,
                endsAt = release.windowEndsAt,
                remainSeconds = remain,
                endingSoon = remain <= 24 * Time.HOUR,
                -- 节目表字段
                pendingShows = pendingShows,
                bookedShows = bookedShows,
                nextShowName = nextShowName,
                nextShowAt = nextShowAt,
                sessions = stage.sessions or 0,
                numberOnes = stage.numberOnes or 0,
                heat = stage.heat or 0,
                stageFanGain = stage.fanGain or 0,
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
        bestGroupRank = bestGroupRank,
        bestGroupName = bestGroupName,
        bestIdolRank = bestIdolRank,
        bestIdolName = bestIdolName,
    }
end

--- 顶栏角标：待办通告 / 待录 demo / 宣发将结束
function SimulationFacade:GetHudBadges()
    local demoReady, endingSoon, producing, pendingShows = 0, 0, 0, 0
    for _, release in pairs(self.state.releases) do
        if release.state == "published" and release.promo then
            local remain = math.max(0, (release.windowEndsAt or self.state.now) - self.state.now)
            if remain <= 24 * Time.HOUR then endingSoon = endingSoon + 1 end
            -- 可报名的节目场次（打歌/综艺/电台）
            for _, show in ipairs(release.promo.shows or {}) do
                if show.status == "open" and (show.startAt or 0) > self.state.now then
                    pendingShows = pendingShows + 1
                end
            end
        end
    end
    for _, song in pairs(self.state.songs) do
        if song.state == "demo_ready" then demoReady = demoReady + 1 end
        if song.state == "producing" then producing = producing + 1 end
    end
    return {
        demoReady = demoReady,
        endingSoon = endingSoon,
        producing = producing,
        pendingShows = pendingShows,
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

--- 模拟微博社区：热搜榜（按热度降序，带 rank）

end
return SimulationReports
