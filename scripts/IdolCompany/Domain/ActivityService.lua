--[[
  ActivityService — 筹备/回归活动、粉丝激情、一周档期占用
]]

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")

local ActivityService = {}

local SHOW_HOURS = 3
local MAX_STACK = 2

local function Overlaps(aStart, aEnd, bStart, bEnd)
    return (tonumber(aStart) or 0) < (tonumber(bEnd) or 0)
        and (tonumber(bStart) or 0) < (tonumber(aEnd) or 0)
end

function ActivityService.NormalizeState(sim)
    local state = sim.state
    if not state then return end
    for _, group in pairs(state.groups or {}) do
        group.fanHeat = MathUtil.Clamp(tonumber(group.fanHeat) or 0, 0, Catalogs.FAN_HEAT.max)
        group.activityCooldown = group.activityCooldown or {}
    end
end

function ActivityService.PhaseOf(state, group)
    if not group then return "prep" end
    local release = group.currentReleaseId and state.releases[group.currentReleaseId] or nil
    if release and release.state == "published" then return "promo" end
    return "prep"
end

function ActivityService.PhaseLabel(phase)
    return phase == "promo" and "回归期" or "筹备期"
end

function ActivityService.HeatOf(group)
    return MathUtil.Clamp(tonumber(group and group.fanHeat) or 0, 0, Catalogs.FAN_HEAT.max)
end

function ActivityService.HeatBonus(heat)
    local cfg = Catalogs.FAN_HEAT
    local t = MathUtil.Clamp((tonumber(heat) or 0) / cfg.max, 0, 1)
    return {
        salesMul = 1 + cfg.salesBonusMax * t,
        stageMul = 1 + cfg.stageBonusMax * t,
        salesPct = MathUtil.Round(cfg.salesBonusMax * t * 100),
        stagePct = MathUtil.Round(cfg.stageBonusMax * t * 100),
    }
end

function ActivityService.AddHeat(group, amount)
    if not group then return 0 end
    local before = ActivityService.HeatOf(group)
    group.fanHeat = MathUtil.Clamp(before + math.max(0, tonumber(amount) or 0), 0, Catalogs.FAN_HEAT.max)
    return group.fanHeat - before
end

function ActivityService.ConsumeHeat(group)
    local heat = ActivityService.HeatOf(group)
    local bonus = ActivityService.HeatBonus(heat)
    if group then group.fanHeat = 0 end
    bonus.heatSpent = heat
    return bonus
end

function ActivityService.SlotStartAt(now, weekOffset, weekday, slotId)
    local monday = Time.MondayStart(now) + (tonumber(weekOffset) or 0) * 7 * Time.DAY
    local wd = tonumber(weekday)
    if wd == nil then return nil end
    local dayIndex = (wd == 0) and 6 or (wd - 1)
    local dayStart = monday + dayIndex * Time.DAY
    local slot = Catalogs.SlotDef(slotId)
    return dayStart + (slot.startHour or 10) * Time.HOUR, dayStart + (slot.endHour or 13) * Time.HOUR, dayStart
end

function ActivityService.ResolveStartAt(now, payload)
    payload = payload or {}
    -- 杂志/综艺/见面会：点了就从现在开始做，不再预约到某个空格。
    return Time.AsUnix(now)
end

local function ShowRange(show)
    local startAt = tonumber(show.startAt) or 0
    return startAt, startAt + SHOW_HOURS * Time.HOUR
end

function ActivityService.CollectOccupancy(state, idolId)
    local items = {}
    local idol = state.idols[idolId]
    if not idol then return items end

    for _, schedule in ipairs(state.schedules or {}) do
        local hit = false
        for _, id in ipairs(schedule.idolIds or {}) do
            if id == idolId then hit = true break end
        end
        if hit then
            local def = schedule.activityId and Catalogs.Activity(schedule.activityId) or nil
            local label = def and def.label
                or (schedule.kind == "rest" and "休息"
                    or (schedule.kind == "practice" and (schedule.lesson and "上课" or "练习")
                        or "档期"))
            table.insert(items, {
                kind = schedule.kind or "activity",
                activityId = schedule.activityId,
                label = label,
                startAt = schedule.startedAt or schedule.startAt,
                endsAt = schedule.endsAt,
                groupWide = schedule.scope == "group",
                sourceId = schedule.id,
                groupId = schedule.groupId,
                cancelable = true,
            })
        end
    end

    if idol.busySongId then
        local song = state.songs[idol.busySongId]
        if song and song.state == "producing" and song.produceEndsAt then
            table.insert(items, {
                kind = "producing",
                label = "制作中",
                startAt = state.now,
                endsAt = song.produceEndsAt,
                groupWide = false,
                sourceId = song.id,
                cancelable = false,
            })
        end
    end

    return items
end

function ActivityService.BusyItem(state, idolId, startAt, endsAt)
    for _, item in ipairs(ActivityService.CollectOccupancy(state, idolId)) do
        if Overlaps(startAt, endsAt, item.startAt, item.endsAt) then
            return item
        end
    end
    return nil
end

function ActivityService.BusyReason(state, idolId, startAt, endsAt)
    local item = ActivityService.BusyItem(state, idolId, startAt, endsAt)
    if not item then return nil end
    local idol = state.idols[idolId]
    return string.format("%s 已有档期：%s", idol and idol.name or "成员", item.label)
end

function ActivityService.CurrentItem(state, idolId)
    local now = state.now
    local current, upcoming
    for _, item in ipairs(ActivityService.CollectOccupancy(state, idolId)) do
        if now >= (item.startAt or 0) and now < (item.endsAt or 0) then
            current = item
            break
        elseif (item.startAt or 0) > now then
            if not upcoming or item.startAt < upcoming.startAt then
                upcoming = item
            end
        end
    end
    return current, upcoming
end

function ActivityService.StatusText(state, idol)
    if not idol then return "空闲" end
    local current, upcoming = ActivityService.CurrentItem(state, idol.id)
    if current then
        if current.kind == "practice" then
            return "练习中 · 还剩 " .. Time.FormatDuration((current.endsAt or state.now) - state.now)
        end
        if current.kind == "rest" then return "休息中" end
        if current.kind == "producing" then return "制作中" end
        return current.label .. " · " .. Time.FormatHm(current.endsAt) .. " 结束"
    end
    if upcoming then
        return "已接 " .. upcoming.label
    end
    if idol.status == "training" then return "练习中" end
    if idol.status == "resting" then return "休息中" end
    if idol.status == "producing" then return "制作中" end
    if idol.roomId == "classroom" then return "在教学室" end
    if type(idol.roomId) == "string" and idol.roomId:find("^practice_") then return "在练习室" end
    if type(idol.roomId) == "string" and idol.roomId:find("^lounge_") then return "在休息室" end
    if idol.roomId == "lounge" then return "在休息室" end
    return "空闲"
end

local function CollectGroupEvents(state, group, rangeStart, rangeEnd)
    local events = {}
    local memberSet = {}
    for _, idolId in ipairs(group.memberIds or {}) do memberSet[idolId] = true end

    local function add(event)
        if Overlaps(rangeStart, rangeEnd, event.startAt, event.endsAt) then
            table.insert(events, event)
        end
    end

    for _, schedule in ipairs(state.schedules or {}) do
        local names, ids = {}, {}
        for _, idolId in ipairs(schedule.idolIds or {}) do
            if memberSet[idolId] and state.idols[idolId] then
                table.insert(ids, idolId)
                table.insert(names, state.idols[idolId].name)
            end
        end
        if #ids > 0 then
            local def = schedule.activityId and Catalogs.Activity(schedule.activityId) or nil
            local label = def and def.label or (schedule.kind == "rest" and "休息" or (schedule.kind == "practice" and "练习" or "档期"))
            add({
                kind = schedule.kind or "activity",
                activityId = schedule.activityId,
                label = label,
                startAt = schedule.startedAt or schedule.startAt,
                endsAt = schedule.endsAt,
                groupWide = schedule.scope == "group" or #ids == #(group.memberIds or {}),
                sourceId = schedule.id,
                idolIds = ids,
                names = names,
                color = def and def.color or "muted",
                cancelable = true,
            })
        end
    end

    local PromotionService = require("IdolCompany.Domain.PromotionService")
    local release = group.currentReleaseId and state.releases[group.currentReleaseId] or nil
    if release and release.promo then
        for _, show in ipairs(release.promo.shows or {}) do
            if show.status == "open" or show.status == "booked" or show.status == "live" or show.status == "done" then
                local startAt, endsAt = ShowRange(show)
                if show.status == "live" and show.live then
                    startAt = show.live.startedAt or startAt
                    endsAt = show.live.endsAt or endsAt
                end
                add({
                    kind = "show",
                    label = show.name,
                    startAt = startAt,
                    endsAt = endsAt,
                    groupWide = true,
                    sourceId = show.id,
                    releaseId = release.id,
                    showStatus = PromotionService.JoinState(state.now, show),
                    idolIds = MathUtil.DeepCopy(group.memberIds or {}),
                    names = {
                        show.status == "live" and "进行中"
                            or (show.status == "booked" and "已报名"
                                or (show.status == "done" and "已出结果" or "可报名")),
                    },
                    color = "show",
                    cancelable = false,
                })
            end
        end
    end
    return events
end

local function BuildBlocks(events)
    local groupBlocks, personal = {}, {}
    for _, event in ipairs(events) do
        if event.kind == "show" then
            local statusText = event.names and event.names[1] or "舞台"
            if event.showStatus == "live" then statusText = "进行中"
            elseif event.showStatus == "done" then statusText = "已出结果"
            elseif event.showStatus == "booked" then statusText = "已报名"
            elseif event.showStatus == "open" then statusText = "可报名"
            end
            table.insert(groupBlocks, {
                kind = event.kind,
                label = event.label,
                names = { statusText },
                count = 1,
                more = 0,
                color = event.showStatus == "done" and "show" or ((event.showStatus == "booked" or event.showStatus == "open") and "show" or "muted"),
                sourceId = event.sourceId,
                releaseId = event.releaseId,
                groupWide = true,
                showStatus = event.showStatus,
                startAt = event.startAt,
                endsAt = event.endsAt,
            })
        elseif event.groupWide then
            table.insert(groupBlocks, {
                kind = event.kind,
                label = event.label,
                names = { "全员" },
                count = #(event.idolIds or {}),
                more = 0,
                color = event.color,
                sourceId = event.sourceId,
                releaseId = event.releaseId,
                groupWide = true,
                showStatus = event.showStatus,
                startAt = event.startAt,
                endsAt = event.endsAt,
            })
        else
            for i, name in ipairs(event.names or {}) do
                table.insert(personal, {
                    kind = event.kind,
                    label = event.label,
                    names = { name },
                    idolId = event.idolIds and event.idolIds[i] or nil,
                    count = 1,
                    more = 0,
                    color = event.color,
                    sourceId = event.sourceId,
                    groupWide = false,
                    startAt = event.startAt,
                    endsAt = event.endsAt,
                })
            end
        end
    end

    local blocks = {}
    for _, block in ipairs(groupBlocks) do table.insert(blocks, block) end
    table.sort(personal, function(a, b) return tostring(a.names[1]) < tostring(b.names[1]) end)
    local shown = 0
    for _, block in ipairs(personal) do
        if shown < MAX_STACK then
            table.insert(blocks, block)
            shown = shown + 1
        end
    end
    local extra = #personal - shown
    if extra > 0 and #blocks > 0 then
        blocks[#blocks].more = extra
    elseif extra > 0 then
        table.insert(blocks, {
            kind = "more",
            label = "+" .. extra,
            names = {},
            count = extra,
            more = extra,
            color = "muted",
            groupWide = false,
        })
    end
    return blocks, events
end

function ActivityService.BuildWeekGrid(sim, groupId, weekOffset)
    local state = sim.state
    local group = state.groups[groupId]
    if not group then return nil end
    weekOffset = tonumber(weekOffset) or 0
    local now = state.now
    local monday = Time.MondayStart(now) + weekOffset * 7 * Time.DAY
    local days = {}
    for _, weekday in ipairs(Catalogs.WEEKDAY_ORDER) do
        local dayIndex = (weekday == 0) and 6 or (weekday - 1)
        local dayStart = monday + dayIndex * Time.DAY
        local slots = {}
        for _, slot in ipairs(Catalogs.SCHEDULE_SLOTS) do
            local startAt = dayStart + slot.startHour * Time.HOUR
            local endsAt = dayStart + slot.endHour * Time.HOUR
            local events = CollectGroupEvents(state, group, startAt, endsAt)
            local blocks = BuildBlocks(events)
            table.insert(slots, {
                slotId = slot.id,
                label = slot.label,
                startAt = startAt,
                endsAt = endsAt,
                past = now >= endsAt,
                current = now >= startAt and now < endsAt,
                empty = #blocks == 0,
                blocks = blocks,
                events = events,
            })
        end
        table.insert(days, {
            weekday = weekday,
            label = Catalogs.WEEKDAY_SHORT[weekday] or "?",
            dateText = Time.FormatMd(dayStart),
            dayStart = dayStart,
            isToday = Time.DayKey(dayStart) == Time.DayKey(now),
            slots = slots,
        })
    end
    return {
        weekOffset = weekOffset,
        mondayStart = monday,
        phase = ActivityService.PhaseOf(state, group),
        days = days,
    }
end

local function ResolveMembers(state, group, def, payload)
    local scope = payload.scope or def.scope
    if def.scope == "group" then scope = "group" end
    if def.scope == "member" then scope = "member" end
    if scope ~= "group" and scope ~= "member" then
        return nil, "请选择整团或个人"
    end
    local idolIds
    if scope == "group" then
        idolIds = MathUtil.DeepCopy(group.memberIds or {})
    else
        idolIds = payload.idolIds or {}
    end
    if type(idolIds) ~= "table" or #idolIds == 0 then
        return nil, "请选择参加成员"
    end
    local unique = {}
    for _, idolId in ipairs(idolIds) do
        local idol = state.idols[idolId]
        if not idol then return nil, "成员不存在" end
        if idol.groupId ~= group.id then return nil, idol.name .. " 不在本团" end
        unique[idolId] = true
    end
    local list = {}
    for _, idolId in ipairs(group.memberIds or {}) do
        if unique[idolId] then table.insert(list, idolId) end
    end
    if #list == 0 then return nil, "请选择参加成员" end
    return list, scope
end

function ActivityService.BookActivity(sim, payload)
    payload = payload or {}
    ActivityService.NormalizeState(sim)
    local state = sim.state
    local group = state.groups[payload.groupId]
    if not group then return Shared.Fail("组合不存在") end
    local def = Catalogs.Activity(payload.activityId)
    if not def then return Shared.Fail("未知活动") end
    local fanOk, _, fanErr = Shared.CheckCompanyFanRequirement(sim, def)
    if not fanOk then return Shared.Fail(fanErr) end
    local phase = ActivityService.PhaseOf(state, group)
    if not Catalogs.ActivityAllowedInPhase(def, phase) then
        if def.id == "teaser" then
            return Shared.Fail("回归期不可拍预告片")
        end
        return Shared.Fail(ActivityService.PhaseLabel(phase) .. "不可进行该活动")
    end
    if def.cooldownHours then
        local readyAt = group.activityCooldown and group.activityCooldown[def.id]
        if readyAt and state.now < readyAt then
            return Shared.Fail("社交更新冷却中，还需 " .. Time.FormatDuration(readyAt - state.now))
        end
    end
    local startAt, startErr = ActivityService.ResolveStartAt(state.now, payload)
    if not startAt then return Shared.Fail(startErr) end
    local endsAt = startAt + (def.durationHours or 4) * Time.HOUR
    local idolIds, scopeOrErr = ResolveMembers(state, group, def, payload)
    if not idolIds then return Shared.Fail(scopeOrErr) end
    local scope = scopeOrErr
    if scope == "group" then
        for _, idolId in ipairs(group.memberIds or {}) do
            local reason = ActivityService.BusyReason(state, idolId, startAt, endsAt)
            if reason then return Shared.Fail(reason) end
        end
    else
        for _, idolId in ipairs(idolIds) do
            local reason = ActivityService.BusyReason(state, idolId, startAt, endsAt)
            if reason then return Shared.Fail(reason) end
        end
    end
    local fee = def.fee or 0
    if state.resources.cash < fee then
        return Shared.Fail("资金不足，活动费 " .. tostring(fee))
    end
    state.resources.cash = state.resources.cash - fee
    local schedule = {
        id = Id.Next("schedule"),
        kind = "activity",
        activityId = def.id,
        scope = scope,
        groupId = group.id,
        idolIds = idolIds,
        startedAt = startAt,
        endsAt = endsAt,
        feePaid = fee,
        settled = false,
    }
    table.insert(state.schedules, schedule)
    if startAt <= state.now then
        for _, idolId in ipairs(idolIds) do
            local idol = state.idols[idolId]
            if idol then
                idol.status = "promoting"
                idol.roomId = "office"
                idol.studioZone = nil
            end
        end
    end
    Shared.PushNotice(state, string.format("开始%s：%s · 预计 %s 结束",
        def.label, scope == "group" and "整团" or (tostring(#idolIds) .. " 人"), Time.FormatHm(endsAt)))
    sim:_SyncLegacyViews()
    return Shared.Ok("活动已安排", schedule)
end

function ActivityService.CancelActivity(sim, payload)
    payload = payload or {}
    local state = sim.state
    local remain, target = {}, nil
    for _, schedule in ipairs(state.schedules or {}) do
        if schedule.id == payload.scheduleId then
            target = schedule
        else
            table.insert(remain, schedule)
        end
    end
    if not target or target.kind ~= "activity" then
        return Shared.Fail("活动档期不存在")
    end
    if state.now >= (target.endsAt or 0) then
        return Shared.Fail("活动已结束")
    end
    local started = state.now >= (target.startedAt or 0)
    if started and (target.endsAt - state.now) < Time.HOUR then
        return Shared.Fail("临近结束不可取消")
    end
    local refund = 0
    if (target.feePaid or 0) > 0 then
        refund = MathUtil.Round((target.feePaid or 0) * (started and 0.5 or 1))
        state.resources.cash = state.resources.cash + refund
    end
    for _, idolId in ipairs(target.idolIds or {}) do
        local idol = state.idols[idolId]
        if idol and idol.status == "promoting" then
            idol.status = "idle"
        end
    end
    state.schedules = remain
    Shared.PushNotice(state, refund > 0 and ("已取消活动，退回 " .. refund) or "已取消活动")
    sim:_SyncLegacyViews()
    return Shared.Ok("已取消活动", { refund = refund })
end

--- 活动属性检定：单个属性或属性列表（取平均）。属性 50 → 1.0，100 → 1.25，0 → 0.75
local function CheckScore(idol, checks)
    if not idol then return 1 end
    local stats = idol.stats or {}
    local list = checks
    if type(checks) == "string" then list = { checks } end
    if not list or #list == 0 then return 1 end
    local sum = 0
    for _, key in ipairs(list) do
        sum = sum + 0.75 + ((tonumber(stats[key]) or 50)) / 200
    end
    return sum / #list
end

function ActivityService.SettleActivity(sim, schedule)
    local state = sim.state
    if not schedule or schedule.settled then return end
    schedule.settled = true
    -- 旧档里的「通告综艺」已下线，结算时按未知活动处理，不报错。
    local def = Catalogs.Activity(schedule.activityId)
    local group = schedule.groupId and state.groups[schedule.groupId] or nil
    if not def or not group then
        for _, idolId in ipairs(schedule.idolIds or {}) do
            local idol = state.idols[idolId]
            if idol and idol.status == "promoting" then idol.status = "idle" end
        end
        return
    end
    local phase = ActivityService.PhaseOf(state, group)
    local promoMul = phase == "promo" and 1.4 or 1.0
    local memberCount = math.max(1, #(schedule.idolIds or {}))
    -- 百分比加粉基数：公司粉丝 = 全员个人粉之和（先同步派生缓存）
    local companyFans = Shared.SyncCompanyFans(sim)
    local checkAvg = 1
    for _, idolId in ipairs(schedule.idolIds or {}) do
        local idol = state.idols[idolId]
        if idol then
            checkAvg = checkAvg + CheckScore(idol, def.checks)
            idol.condition = idol.condition or {}
            idol.condition.stamina = MathUtil.Clamp((idol.condition.stamina or 80) - (def.stamina or 0), 0, 100)
            if def.personalFans then
                -- 对数缩放：个人粉越多单次吸粉越多，但增长率递减
                local personalBase = (def.personalFans or 0) + MathUtil.Round((def.personalFansPct or 0) * Shared.FanScale(idol.personalFans or 0))
                local gain = MathUtil.Round(personalBase * promoMul * CheckScore(idol, def.checks) * Shared.TraitFanMul(idol.traits))
                Shared.AddIdolFans(idol, gain, "activity")
                -- 当日涨粉累计：日常活动（办公室「公司概况」昨日经营报告）
                Shared.TrackDayFanGain(state, gain, "activity")
            end
            if idol.status == "promoting" then idol.status = "idle" end
        end
    end
    checkAvg = checkAvg / (memberCount + 1)

    local heatGain = ActivityService.AddHeat(group, (def.heat or 0) * (schedule.scope == "group" and 1 or 0.7))
    -- 杂志拍摄计入组合荣誉：杂志销量里程碑（人气越旺，杂志越好卖）
    if def.id == "magazine" then
        group.trophyCounts = group.trophyCounts or {}
        group.trophyCounts.magazine = (group.trophyCounts.magazine or 0) + 1
        local magazineSales = MathUtil.Round((group.groupFans or 0) * 6 + 8000)
        group.trophyCounts.magazineSales = (group.trophyCounts.magazineSales or 0) + magazineSales
        -- 模拟微博：杂志拍摄结束后发布一条公司微博（#组合名# 话题）
        local WeiboService = require("IdolCompany.Domain.WeiboService")
        WeiboService.PublishMagazinePost(sim, group, schedule)
    end
    if def.fans then
        -- 固定基础 + 对数缩放加粉：体量越大单次吸粉越多，但增长率递减（不指数膨胀）
        local fanBase = (def.fans or 0) + MathUtil.Round((def.fansPct or 0) * Shared.FanScale(companyFans))
        local fans = MathUtil.Round(fanBase * promoMul * checkAvg * memberCount)
        -- 黑粉压制组合粉丝增长率
        fans = MathUtil.Round(fans * Shared.HaterGrowthFactor(Shared.GroupHaters(state, group)))
        -- 当日涨粉累计：日常活动（办公室「公司概况」昨日经营报告）
        Shared.TrackDayFanGain(state, fans, "activity")
        -- 活动涨粉 = 公司粉丝增长（公司粉丝即全员个人粉之和）：参与成员均分；路人/死忠按活动比例拆分
        for _, idolId in ipairs(schedule.idolIds or {}) do
            local idol = state.idols[idolId]
            if idol then
                Shared.AddIdolFans(idol, MathUtil.Round(fans / memberCount), "activity")
            end
        end
        -- 专属团粉盘：组合粉 = 成员个人粉之和 + 团粉盘
        group.dedicatedFans = (group.dedicatedFans or 0) + MathUtil.Round(fans * 0.4)
    end
    if def.cashBase then
        local cash = MathUtil.Round(def.cashBase * (0.7 + (group.groupFans or 0) / 4000) * checkAvg)
        state.resources.cash = state.resources.cash + cash
    end
    if def.cooldownHours then
        group.activityCooldown = group.activityCooldown or {}
        group.activityCooldown[def.id] = state.now + def.cooldownHours * Time.HOUR
    end
    Shared.PushNotice(state, string.format("%s 结束：粉丝激情 +%d（当前 %d）",
        def.label, MathUtil.Round(heatGain), MathUtil.Round(ActivityService.HeatOf(group))))
    -- 公司经验：完成活动获得
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    CompanyGrowthService.AddExp(sim, Catalogs.ActivityCompanyExp(def.id), def.label)
    -- 活动改了成员个人粉/团粉盘：同步派生缓存（公司粉丝/组合粉）
    Shared.SyncCompanyFans(sim)
    Shared.SyncGroupFans(sim)
end

function ActivityService.AdvanceActivities(sim)
    local state = sim.state
    ActivityService.NormalizeState(sim)
    local remain = {}
    for _, schedule in ipairs(state.schedules or {}) do
        if schedule.kind == "activity" then
            if state.now >= (schedule.startedAt or 0) and state.now < (schedule.endsAt or 0) then
                for _, idolId in ipairs(schedule.idolIds or {}) do
                    local idol = state.idols[idolId]
                    if idol then
                        idol.status = "promoting"
                        idol.roomId = "office"
                    end
                end
            end
            if state.now >= (schedule.endsAt or 0) then
                ActivityService.SettleActivity(sim, schedule)
            else
                table.insert(remain, schedule)
            end
        else
            table.insert(remain, schedule)
        end
    end
    state.schedules = remain
end

return ActivityService
