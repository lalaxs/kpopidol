--[[
  ShowService — 回归期舞台节目表（打歌 / 电台 / 综艺）
  节目状态机：open（可报名）→ booked（已报名等待）
              → live（开演，滚动随机舞台事件）→ done（已结算）
  报名规则（玩法规则 §9.2）：同时已报名未上场最多 3 档；报名收费；
  取消退 50%；临近开演（1 小时内）不可取消。
]]

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")

local ShowService = {}

-- live 事件滚动间隔（秒）：live 时长的一半；live 内最多 3 个随机事件
local LIVE_EVENT_INTERVAL = math.max(60, (Catalogs.SHOW_LIVE_DURATION_HOURS or 0.5) * Time.HOUR / 2)
local MAX_LIVE_EVENTS = 3

--- 团均体力/心情（随机事件坏概率与综艺/电台检定的状态输入）
function ShowService.GroupMoodState(state, group)
    local staminaSum, moodSum, n = 0, 0, 0
    for _, idolId in ipairs(group and group.memberIds or {}) do
        local idol = state and state.idols and state.idols[idolId]
        if idol then
            local cond = idol.condition or {}
            staminaSum = staminaSum + (tonumber(cond.stamina) or 80)
            moodSum = moodSum + (tonumber(cond.mood) or 80)
            n = n + 1
        end
    end
    if n == 0 then return 80, 80 end
    return staminaSum / n, moodSum / n
end

--- 生成回归期节目日程（公开瞬间调用一次，写入 release.promo.shows）
--- 打歌按窗口内匹配的星期固定排期（黄金档）；电台/综艺按天数随机抽选固定池。
function ShowService.BuildShowSchedule(sim, release)
    local state = sim.state
    local now = state.now
    local windowEndsAt = release.windowEndsAt or (now + (release.windowDays or 3) * Time.DAY)
    local shows = {}
    local seq = 0
    local function Push(show)
        seq = seq + 1
        show.id = "show_" .. release.id .. "_" .. seq
        show.status = "open"
        show.events = {}
        show._eventAcc = 0
        show.settled = false
        show.result = nil
        table.insert(shows, show)
    end

    -- 1) 打歌：窗口内每个匹配星期各一次（固定黄金档）
    local musicShows = Catalogs.MusicShowDefs() or {}
    local dayStart = Time.DayStart(now)
    local days = math.max(0, math.ceil((windowEndsAt - now) / Time.DAY))
    for d = 0, days do
        local dayTime = dayStart + d * Time.DAY
        local def = musicShows[Time.Weekday(dayTime)]
        if def then
            local startAt = Time.AtHour(dayTime, def.hourOfDay or 20)
            if startAt > now and startAt < windowEndsAt then
                Push({
                    name = def.name,
                    category = def.category,
                    weekday = def.weekday,
                    difficulty = def.difficulty,
                    fee = def.fee,
                    durationHours = def.durationHours or (Catalogs.SHOW_LIVE_DURATION_HOURS or 0.5),
                    startAt = startAt,
                    defId = def.id,
                    checks = def.checks,
                    desc = def.desc,
                    art = def.art,
                })
            end
        end
    end

    -- 2) 电台/综艺：数量 ≈ 宣传天数（最多 6 个），随机时段，固定节目池不冒名
    local extraPool = Catalogs.ExtraShowDefs() or {}
    if #extraPool > 0 and days > 0 then
        local extraCount = math.min(6, math.max(1, days))
        for _ = 1, extraCount do
            local def = extraPool[math.random(1, #extraPool)]
            local dayTime = dayStart + math.random(0, days - 1) * Time.DAY
            local startAt = Time.AtHour(dayTime, math.random(11, 19))
            -- 与打歌档冲突时顺延 3 小时
            for _, s in ipairs(shows) do
                if math.abs(s.startAt - startAt) < Time.HOUR then
                    startAt = startAt + 3 * Time.HOUR
                    break
                end
            end
            if startAt > now and startAt < windowEndsAt then
                Push({
                    name = def.name,
                    category = def.category,
                    difficulty = def.difficulty,
                    fee = def.fee,
                    durationHours = def.durationHours or (Catalogs.SHOW_LIVE_DURATION_HOURS or 0.5),
                    startAt = startAt,
                    defId = def.id,
                    checks = def.checks,
                    desc = def.desc,
                    art = def.art,
                })
            end
        end
    end

    table.sort(shows, function(a, b) return (a.startAt or 0) < (b.startAt or 0) end)
    release.promo.shows = shows
    return shows
end

local function EnsureActivityShows(state)
    state.activityShows = state.activityShows or {}
    return state.activityShows
end

local function ActivityShowId(def, now)
    return Id.Next("activity_show")
end

function ShowService.BuildActivitySchedule(sim)
    local state = sim.state
    local shows = EnsureActivityShows(state)
    local now = state.now
    if #shows > 0 then
        for _, show in ipairs(shows) do
            if not show.programId and show.defId then show.programId = show.defId end
            if not show.weekdays then
                local def = Catalogs.Program(show.programId)
                show.weekdays = def and (def.weekdays or (def.weekday and { def.weekday } or {})) or {}
            end
        end
        return shows
    end
    local dayStart = Time.DayStart(now)
    local defs = Catalogs.ShowsByCategory()
    local created = 0
    for _, def in ipairs(defs) do
        if created >= 12 then break end
        local weekdays = def.weekdays or (def.weekday and { def.weekday } or {})
        local startAt
        for offset = 0, 6 do
            local candidateDay = dayStart + offset * Time.DAY
            local weekday = Time.Weekday(candidateDay)
            for _, openWeekday in ipairs(weekdays) do
                if weekday == openWeekday then
                    local candidate = Time.AtHour(candidateDay, def.hourOfDay or (def.category == "music_show" and 20 or 15))
                    if candidate > now then
                        startAt = candidate
                        break
                    end
                end
            end
            if startAt then break end
        end
        if startAt then
            table.insert(shows, {
                id = ActivityShowId(def, now),
                programId = def.id,
                name = def.name,
                category = def.category,
                weekdays = weekdays,
                difficulty = def.difficulty,
                fee = def.fee,
                durationHours = def.durationHours or (Catalogs.SHOW_LIVE_DURATION_HOURS or 0.5),
                startAt = startAt,
                status = "open",
                checks = def.checks,
                desc = def.desc,
                art = def.art,
                events = {},
                result = nil,
            })
            created = created + 1
        end
    end
    table.sort(shows, function(a, b) return (a.startAt or 0) < (b.startAt or 0) end)
    return shows
end

function ShowService.GetActivitySchedule(sim)
    return ShowService.BuildActivitySchedule(sim)
end

function ShowService.BookShow(sim, payload)
    payload = payload or {}
    if payload.activityShowId then
        return ShowService.BookActivityShow(sim, payload)
    end
    local state = sim.state
    local release = state.releases[payload.releaseId]
    if not release then return Shared.Fail("发行计划不存在") end
    if release.state ~= "published" then return Shared.Fail("仅回归期可报名节目") end
    local shows = release.promo and release.promo.shows or {}
    local target
    for _, show in ipairs(shows) do
        if show.id == payload.showId then target = show break end
    end
    if not target then return Shared.Fail("节目不存在") end
    if target.status ~= "open" then return Shared.Fail("该节目当前不可报名") end
    local booked = 0
    for _, show in ipairs(shows) do
        if show.status == "booked" then booked = booked + 1 end
    end
    if booked >= (Catalogs.SHOW_MAX_BOOKED or 3) then return Shared.Fail("已报名未上场节目已达上限") end
    local fee = target.fee or 0
    if state.resources.cash < fee then return Shared.Fail("资金不足") end
    state.resources.cash = state.resources.cash - fee
    target.status = "booked"
    target.feePaid = fee
    Shared.PushNotice(state, string.format("已报名《%s》%s · %s 开演", release.title, target.name, Time.FormatClock(target.startAt)))
    sim:_SyncLegacyViews()
    return Shared.Ok("已报名节目", { showId = target.id, fee = fee })
end

function ShowService.BookActivityShow(sim, payload)
    payload = payload or {}
    local state = sim.state
    local shows = ShowService.BuildActivitySchedule(sim)
    local target
    for _, show in ipairs(shows) do
        if show.id == payload.activityShowId then target = show break end
    end
    if not target then return Shared.Fail("节目不存在") end
    if target.status ~= "open" then return Shared.Fail("该节目当前不可报名") end
    local group = state.groups[payload.groupId]
    if not group then return Shared.Fail("请选择参与组合") end
    local memberIds = payload.memberIds
    if type(memberIds) ~= "table" or #memberIds == 0 then memberIds = group.memberIds or {} end
    local valid = {}
    for _, idolId in ipairs(memberIds) do
        local idol = state.idols[idolId]
        if idol and idol.groupId == group.id then table.insert(valid, idolId) end
    end
    if #valid == 0 then return Shared.Fail("请选择参与成员") end
    local booked = 0
    for _, show in ipairs(shows) do
        if show.status == "booked" then booked = booked + 1 end
    end
    if booked >= (Catalogs.SHOW_MAX_BOOKED or 3) then return Shared.Fail("已报名未上场节目已达上限") end
    local fee = target.fee or 0
    if state.resources.cash < fee then return Shared.Fail("资金不足") end
    state.resources.cash = state.resources.cash - fee
    target.groupId = group.id
    target.memberIds = valid
    target.status = "booked"
    target.feePaid = fee
    Shared.PushNotice(state, target.name .. " 已报名")
    sim:_SyncLegacyViews()
    return Shared.Ok("节目已报名", target)
end

function ShowService.AdvanceActivityShows(sim, dt)
    local state = sim.state
    for _, show in ipairs(ShowService.BuildActivitySchedule(sim)) do
        if show.status == "booked" and state.now >= show.startAt then
            show.status = "live"
            show.liveEndsAt = show.startAt + show.durationHours * Time.HOUR
            show.events = show.events or {}
            local participantCompletions = {}
            for _, idolId in ipairs(show.memberIds or {}) do
                local idol = state.idols[idolId]
                if idol then
                    table.insert(participantCompletions, {
                        idolId = idolId,
                        completion = 60,
                    })
                end
            end
            local eventService = require("IdolCompany.Domain.ShowEventService")
            local live = eventService.Start(sim, show, participantCompletions)
            if live then
                eventService.GenerateNext(sim, show)
            end
        elseif show.status == "live" then
            local eventService = require("IdolCompany.Domain.ShowEventService")
            eventService.Advance(sim, show)
            if state.now >= (show.liveEndsAt or state.now) then
                eventService.Finish(sim, show)
                show.status = "done"
                local summary = eventService.ResultSummary(show)
                show.result = {
                    score = 60,
                    fanGain = 0,
                    events = #(summary and summary.events or {}),
                    eventSummary = summary,
                }
            end
        end
    end
end

function ShowService.NormalizeActivityState(sim)
    EnsureActivityShows(sim.state)
    ShowService.BuildActivitySchedule(sim)
end

--- 节目日程只读查询（回归期节目日程弹窗用）
function ShowService.GetSchedule(sim, releaseId)
    local release = sim.state and sim.state.releases and sim.state.releases[releaseId]
    if not release or not release.promo then return {} end
    return release.promo.shows or {}
end

--- 取消报名（退 50%；临近开演 1 小时内不可取消）
function ShowService.CancelBooking(sim, payload)
    payload = payload or {}
    if payload.activityShowId then
        local state = sim.state
        local target
        for _, show in ipairs(ShowService.BuildActivitySchedule(sim)) do
            if show.id == payload.activityShowId then target = show break end
        end
        if not target or target.status ~= "booked" then return Shared.Fail("当前状态不可取消报名") end
        if state.now >= (target.startAt or 0) - Time.HOUR then return Shared.Fail("临近开演不可取消") end
        state.resources.cash = state.resources.cash + MathUtil.Round((target.fee or 0) * 0.5)
        target.status = "open"
        target.groupId = nil
        target.memberIds = nil
        sim:_SyncLegacyViews()
        return Shared.Ok("已取消报名")
    end
    local state = sim.state
    local release = state.releases[payload.releaseId]
    if not release then return Shared.Fail("发行计划不存在") end
    local shows = release.promo and release.promo.shows or {}
    local target
    for _, show in ipairs(shows) do
        if show.id == payload.showId then target = show break end
    end
    if not target or target.status ~= "booked" then return Shared.Fail("当前状态不可取消报名") end
    if state.now >= (target.startAt or 0) - Time.HOUR then return Shared.Fail("临近开演不可取消") end
    state.resources.cash = state.resources.cash + MathUtil.Round((target.fee or 0) * 0.5)
    target.status = "open"
    sim:_SyncLegacyViews()
    return Shared.Ok("已取消报名")
end

--- 推进所有回归期的节目状态机（SimulationFacade._Advance 每 tick 调用）
function ShowService.AdvanceShows(sim, dt)
    ShowService.AdvanceActivityShows(sim, dt)
    local state = sim.state
    local now = state.now
    for _, release in pairs(state.releases or {}) do
        if release.state == "published" and release.promo then
            for _, show in ipairs(release.promo.shows or {}) do
                if show.status == "booked" and now >= (show.startAt or 0) then
                    -- booked → live：开演，滚动第一个随机事件
                    show.status = "live"
                    show.liveEndsAt = (show.startAt or now)
                        + (show.durationHours or (Catalogs.SHOW_LIVE_DURATION_HOURS or 0.5)) * Time.HOUR
                    show._eventAcc = 0
                    local group = release.groupId and state.groups[release.groupId] or nil
                    local avgS, avgM = ShowService.GroupMoodState(state, group)
                    table.insert(show.events, Catalogs.RollShowEvent(avgS, avgM))
                elseif show.status == "live" then
                    -- live 期间按间隔滚动随机舞台事件
                    show._eventAcc = (show._eventAcc or 0) + math.max(0, tonumber(dt) or 0)
                    if #(show.events or {}) < MAX_LIVE_EVENTS and show._eventAcc >= LIVE_EVENT_INTERVAL then
                        show._eventAcc = show._eventAcc - LIVE_EVENT_INTERVAL
                        local group = release.groupId and state.groups[release.groupId] or nil
                        local avgS, avgM = ShowService.GroupMoodState(state, group)
                        local ev = Catalogs.RollShowEvent(avgS, avgM)
                        ev.at = now
                        table.insert(show.events, ev)
                    end
                    if now >= (show.liveEndsAt or now) then
                        -- live → done：结算（只执行一次）
                        ShowService.SettleShow(sim, release, show)
                        show.status = "done"
                    end
                end
            end
        end
    end
end

-- ===== 评分公式 =====

--- 成员属性检定均值（0~100）：属性 50 → 1.0 基准，100 → 1.25，0 → 0.75
local function CheckScore(idol, checks)
    if not idol then return 1 end
    local stats = idol.stats or {}
    local cond = idol.condition or {}
    local list = checks
    if type(checks) == "string" then list = { checks } end
    if not list or #list == 0 then return 1 end
    local sum = 0
    for _, key in ipairs(list) do
        if key == "mood" then
            sum = sum + 0.75 + (tonumber(cond.mood) or 80) / 200
        else
            sum = sum + 0.75 + (tonumber(stats[key]) or 50) / 200
        end
    end
    return sum / #list
end

--- 打歌舞台完成度：成员属性（按曲风占比）+ 专辑筹备 + 歌曲品质 + 难度修正 + 状态 + 特质
local function MusicShowScore(state, release, group, show)
    local song = release.titleSongId and state.songs[release.titleSongId] or nil
    local p = song and song.performance or { vocal = 40, dance = 40, rap = 20 }
    local weight = (p.vocal or 40) + (p.dance or 40) + (p.rap or 20) + 25 -- 25 = 台风底盘
    local memberSum, memberCount = 0, 0
    for _, idolId in ipairs(group and group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then
            local s = idol.stats or {}
            local statScore = ((s.vocal or 50) * (p.vocal or 40)
                + (s.dance or 50) * (p.dance or 40)
                + (s.stage or 50) * 25
                + (s.rap or 50) * (p.rap or 20)) / weight
            memberSum = memberSum + statScore
            memberCount = memberCount + 1
        end
    end
    if memberCount == 0 then return 40 end
    local memberAvg = memberSum / memberCount
    local prep = (release.prep and release.prep.vocal and release.prep.dance)
        and ((release.prep.vocal + release.prep.dance) / 2) or 0
    local quality = song and song.quality or 50
    local score = memberAvg * 0.55 + prep * 0.25 + quality * 0.20
    score = score - (show.difficulty or 0) * 3
    local avgS, avgM = ShowService.GroupMoodState(state, group)
    if avgS < 40 then score = score - 6 end
    if avgM < 40 then score = score - 4 end
    -- 特质：舞台完成度乘区（舞台怪物等）
    local traitMul = 1
    for _, idolId in ipairs(group and group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then
            traitMul = traitMul + Shared.TraitSum(idol.traits or {}, "stageBonus")
        end
    end
    return score * traitMul
end

--- 综艺/电台分数：按 checks 检定（综艺吃外貌/心情/唱功，电台吃心情）
local function VarietyScore(state, group, show)
    local checks = show.checks or { "looks", "mood" }
    local sum, n = 0, 0
    for _, idolId in ipairs(group and group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then
            sum = sum + CheckScore(idol, checks) * 100
            n = n + 1
        end
    end
    if n == 0 then return 40 end
    local score = sum / n
    -- 难度修正
    score = score - (show.difficulty or 0) * 3
    return score
end

-- ===== 结算 =====

--- 节目结算：舞台分 / 涨粉 / 热度 / 一位 / 周舞台分 / 黑粉 / 热搜 / 经验 / 通知
--- 由 AdvanceShows 在 live 到期时调用（状态置 done 后不再重复进入）
function ShowService.SettleShow(sim, release, show)
    if not release or not show then return end
    local state = sim.state
    local group = release.groupId and state.groups[release.groupId] or nil
    local category = show.category or "music_show"

    -- 基础分数 + 随机事件修正
    local base
    if category == "music_show" then
        base = MusicShowScore(state, release, group, show)
    elseif category == "radio" then
        base = VarietyScore(state, group, show) * 0.9
    else
        base = VarietyScore(state, group, show)
    end
    local eventDelta = 0
    for _, ev in ipairs(show.events or {}) do
        eventDelta = eventDelta + (ev.delta or 0)
    end
    local score = MathUtil.Clamp(base + eventDelta, 0, 100)

    -- 一位（仅打歌）
    local one = category == "music_show" and score >= (Catalogs.SHOW_ONE_THRESHOLD or 88)

    -- 舞台轨累计
    local promo = release.promo
    promo.stage = promo.stage or { sessions = 0, heat = 0, fanGain = 0, numberOnes = 0 }
    promo.stage.sessions = (promo.stage.sessions or 0) + 1
    local heat = MathUtil.Round(score * (one and 1.8 or 1) * (category == "music_show" and 1.5 or 1))
    promo.stage.heat = (promo.stage.heat or 0) + heat
    if one then promo.stage.numberOnes = (promo.stage.numberOnes or 0) + 1 end

    -- 涨粉：对数缩放 + 分数加成 + 一位加成 + 黑粉压制
    local companyFans = Shared.SyncCompanyFans(sim)
    local fanBase = category == "music_show" and 12 or (category == "radio" and 5 or 8)
    local fans = MathUtil.Round((fanBase + MathUtil.Round(0.0012 * Shared.FanScale(companyFans)))
        * (0.5 + score / 100) * (one and 1.8 or 1))
    local haterFactor = Shared.HaterGrowthFactor(Shared.GroupHaters(state, group))
    fans = MathUtil.Round(fans * haterFactor)
    -- 福利·永久节点80：粉丝获取 +10%（演出/打歌涨粉同步加成）
    local WelfareService = require("IdolCompany.Domain.WelfareService")
    fans = MathUtil.Round(WelfareService.ApplyFanGain(sim, fans))
    promo.stage.fanGain = (promo.stage.fanGain or 0) + fans
    if fans > 0 then
        -- 按回归分趴分摊到成员（无 parts 时均分），按节目类别拆分路人/死忠
        local partTotal = 0
        local partsById = {}
        for _, idolId in ipairs(group and group.memberIds or {}) do
            local part = (release.parts and release.parts[idolId]) or 0
            partsById[idolId] = part
            partTotal = partTotal + part
        end
        local splitKey = category == "variety" and "variety"
            or (category == "radio" and "radio" or "stage")
        for _, idolId in ipairs(group and group.memberIds or {}) do
            local idol = state.idols[idolId]
            if idol then
                local share = 1
                if partTotal > 0 then share = (partsById[idolId] or 0) / partTotal end
                Shared.AddIdolFans(idol, MathUtil.Round(fans * share), splitKey)
            end
        end
        Shared.TrackDayFanGain(state, fans, splitKey)
    end

    -- 周舞台分（打歌）：分数 + 一位加成，供周舞台排名
    if category == "music_show" then
        state.rankings = state.rankings or { weeklyStage = 0, weekKey = Time.WeekKey(state.now) }
        state.rankings.weeklyStage = (state.rankings.weeklyStage or 0)
            + MathUtil.Round(score * (one and 1.5 or 1))
    end

    -- 翻车（低分）：参与者累积黑粉
    if score < 50 and group then
        local gain = Catalogs.HATER.gainFlop or 6
        for _, idolId in ipairs(group.memberIds or {}) do
            local idol = state.idols[idolId]
            if idol then idol.haters = (idol.haters or 0) + gain end
        end
    end

    -- 热搜联动：高分/一位 → 舞台封神（好）；低分 → 舞台争议（坏）
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    local groupName = group and group.name or "组合"
    if one or score >= 78 then
        WeiboService.SubmitEvent(sim, {
            text = "「" .. groupName .. "」舞台封神",
            heat = math.max(30, MathUtil.Round(heat * (one and 1.2 or 0.8))),
            source = "stage_high",
            kind = "stage_high",
            groupId = release.groupId,
            releaseId = release.id,
            tone = "good",
            targetType = "group",
            targetId = group and group.id,
            detail = string.format("《%s》%s 完成度 %.0f%s", release.title, show.name, score,
                one and "，斩获一位！" or ""),
        })
    elseif score < 45 then
        WeiboService.SubmitEvent(sim, {
            text = "「" .. groupName .. "」舞台争议",
            heat = math.max(22, MathUtil.Round((55 - score) * 1.2)),
            source = "stage_low",
            kind = "stage_low",
            groupId = release.groupId,
            releaseId = release.id,
            tone = "bad",
            targetType = "group",
            targetId = group and group.id,
            detail = string.format("《%s》%s 完成度仅 %.0f，舞台表现引发讨论", release.title, show.name, score),
        })
    end

    -- 公司经验：完成节目
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    CompanyGrowthService.AddExp(sim, category == "music_show" and 60 or 30, show.name)

    -- 结果与通知
    show.result = {
        score = MathUtil.Round(score),
        one = one,
        fanGain = fans,
        heat = heat,
        events = #(show.events or {}),
    }
    local oneText = one and " · 一位！" or ""
    Shared.PushNotice(state, string.format("《%s》%s 完成度 %.0f%s · 涨粉 %s",
        release.title, show.name, score, oneText, tostring(fans)))
    Shared.SyncGroupFans(sim)
end

--- 读档兜底：published 回归期补齐 promo.stage / shows / live 字段
function ShowService.NormalizeState(sim)
    local state = sim and sim.state
    if not state then return end
    for _, release in pairs(state.releases or {}) do
        if release.state == "published" and release.promo then
            release.promo.stage = release.promo.stage
                or { sessions = 0, heat = 0, fanGain = 0, numberOnes = 0 }
            local shows = release.promo.shows
            if type(shows) ~= "table" or #shows == 0 then
                -- 旧档可能保存了空节目数组：重新生成未来窗口内的节目。
                ShowService.BuildShowSchedule(sim, release)
            else
                for _, show in ipairs(shows) do
                    show.events = show.events or {}
                    show._eventAcc = show._eventAcc or 0
                    show.settled = show.settled or false
                    if show.status == "live" and not show.liveEndsAt then
                        show.liveEndsAt = (show.startAt or state.now)
                            + (show.durationHours or (Catalogs.SHOW_LIVE_DURATION_HOURS or 0.5)) * Time.HOUR
                    end
                end
            end
        end
    end
end

return ShowService
