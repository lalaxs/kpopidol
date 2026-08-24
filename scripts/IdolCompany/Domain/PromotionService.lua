--[[
  PromotionService — 宣发窗口：节目表、打歌结算、被动销量、结束总结
]]

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")
local ConditionService = require("IdolCompany.Domain.ConditionService")
local ShowEventService = require("IdolCompany.Domain.ShowEventService")

local PromotionService = {}

-- SNS 热度轴折算上限：组合/回归相关微博热搜热度合计达到该值即满分。
-- 热度量级参考：出道/回归话题约 30-70，舞台封神热搜约 50-90，一位约 90-150。
local SNS_HEAT_CAP = 150

function PromotionService.MemberCompletion(sim, idol, song, release, category, teamMul)
    local prep = release.prep or {}
    local skill, prepFactor
    if category and category ~= "music_show" then
        -- 综艺/电台：按「综艺向」属性权重（外貌/情商/台风/口才/创作等），筹备影响轻
        local w = Catalogs.SHOW_PERFORMANCE[category] or Catalogs.SHOW_PERFORMANCE.variety
        skill = (idol.stats.vocal or 0) * w.vocal
            + (idol.stats.dance or 0) * w.dance
            + (idol.stats.rap or 0) * w.rap
            + (idol.stats.stage or 0) * w.stage
            + (idol.stats.looks or 0) * w.looks
            + (idol.stats.eq or 0) * w.eq
            + (idol.stats.iq or 0) * w.iq
            + (idol.stats.creative or 0) * w.creative
        local prepAvg = ((prep.vocal or 0) + (prep.dance or 0)) / 2
        prepFactor = 0.8 + 0.2 * prepAvg / 100
    else
        -- 打歌：按歌曲表现权重（声乐/舞蹈/说唱），台风占 45%
        local perf = (song and song.performance) or { vocal = 50, dance = 30, rap = 20 }
        local wV, wD, wR = (perf.vocal or 0) / 100, (perf.dance or 0) / 100, (perf.rap or 0) / 100
        skill = (idol.stats.vocal or 0) * wV + (idol.stats.dance or 0) * wD + (idol.stats.rap or 0) * wR
        skill = skill * 0.55 + (idol.stats.stage or 0) * 0.45
        prepFactor = 0.55 + 0.45 * ((wV + wR) * (prep.vocal or 0) / 100 + wD * (prep.dance or 0) / 100)
    end
    -- 心情越高完成度越高；健康不参与效率（只作为退圈风险）
    local moodFactor = ConditionService.MoodEfficiency(idol.condition and idol.condition.mood)
    -- 天赋：舞台完成度倍率（舞台怪物/天生歌者/舞林天才等）+ 综艺/电台向天赋
    local traitMul = Shared.TraitMul(idol.traits, "stageBonus")
    if category == "variety" then
        traitMul = traitMul * Shared.TraitMul(idol.traits, "varietyScore")
    elseif category == "radio" then
        traitMul = traitMul * Shared.TraitMul(idol.traits, "radioScore")
    end
    -- teamMul：同队 synergy（团体催化剂）的团队加成，由调用方按全队天赋计算
    traitMul = traitMul * (teamMul or 1)
    local completion = MathUtil.Clamp(MathUtil.Round(skill * prepFactor * moodFactor * traitMul), 1, 99)
    return completion
end

function PromotionService.JoinWindow(show)
    local startAt = tonumber(show and show.startAt) or 0
    -- 当天该节点开演前均可报名；开演后只出结果，不再补报。
    return 0, startAt
end

function PromotionService.JoinState(now, show)
    if not show then return "missing" end
    if show.status == "done" then return "done" end
    if show.status == "missed" then return "missed" end
    if show.status == "live" then return "live" end
    now = tonumber(now) or 0
    local startAt = tonumber(show.startAt) or 0
    if now <= startAt then
        return show.status == "booked" and "booked" or "open"
    end
    if show.status == "booked" then return "live" end
    return "closed"
end

local function AddFixedShows(shows, release, programs, category, rangeStart, rangeEnd)
    local cursor = Time.DayStart(rangeStart)
    while cursor < rangeEnd do
        local wd = Time.Weekday(cursor)
        for _, program in ipairs(programs or {}) do
            if program.weekday == wd then
                local showStart = Time.AtHour(cursor, program.hour or 19)
                if showStart >= rangeStart and showStart < rangeEnd then
                    table.insert(shows, {
                        id = Id.Next("show"),
                        releaseId = release.id,
                        category = category,
                        programId = program.catalogId or program.id,
                        name = program.name,
                        startAt = showStart,
                        slotId = program.slotId,
                        slotLabel = program.slotLabel,
                        weekday = program.weekday,
                        difficulty = program.difficulty or 5,
                        fee = program.fee,
                        fans = program.fans or (category == "radio" and 0.55 or 0.75),
                        minCompanyFans = program.minCompanyFans,
                        desc = program.desc,
                        status = "open",
                    })
                end
            end
        end
        cursor = cursor + Time.DAY
    end
end

function PromotionService.GenerateShowSchedule(sim, release)
    local state = sim.state
    local shows = {}
    local startAt = state.now
    local endAt = startAt + release.windowDays * Time.DAY
    release.windowEndsAt = endAt
    AddFixedShows(shows, release, Catalogs.MUSIC_SHOWS, "music_show", startAt, endAt)
    AddFixedShows(shows, release, Catalogs.RADIO_SHOWS, "radio", startAt, endAt)
    AddFixedShows(shows, release, Catalogs.VARIETY_SHOWS, "variety", startAt, endAt)
    table.sort(shows, function(a, b) return a.startAt < b.startAt end)
    return shows
end

function PromotionService.ProgramIdOf(show)
    if not show then return nil end
    if show.programId and Catalogs.Program(show.programId) then
        return show.programId
    end
    for _, program in ipairs(Catalogs.AllPrograms()) do
        if program.name == show.name then
            return program.id
        end
    end
    return show.programId
end

function PromotionService.FindGroupShow(sim, groupId, programId, now)
    if not sim or not groupId or not programId then return nil, nil, nil end
    local group = sim.state.groups[groupId]
    if not group then return nil, nil, nil end
    local release = group.currentReleaseId and sim.state.releases[group.currentReleaseId] or nil
    if not release or release.state ~= "published" or not release.promo then
        return nil, nil, nil
    end
    now = tonumber(now) or sim.state.now or 0
    local best, bestState
    for _, show in ipairs(release.promo.shows or {}) do
        if PromotionService.ProgramIdOf(show) == programId then
            local joinState = PromotionService.JoinState(now, show)
            if joinState == "live" then
                return show, release, "live"
            end
            if joinState == "open" or joinState == "booked" then
                if bestState ~= "open" and bestState ~= "booked" then
                    best, bestState = show, joinState
                elseif not best or (show.startAt or 0) < (best.startAt or 0) then
                    best, bestState = show, joinState
                end
            elseif joinState == "done" and bestState ~= "open" and bestState ~= "booked" then
                if not best or (show.startAt or 0) > (best.startAt or 0) then
                    best, bestState = show, joinState
                end
            end
        end
    end
    return best, release, bestState
end

function PromotionService.CollectEligibleAlbums(sim, groupId)
    local albums = {}
    if not sim or not groupId then return albums end
    for _, album in ipairs(Shared.GetAlbumList(sim.state)) do
        if album.groupId == groupId then
            if album.state == "releasing" then
                table.insert(albums, album)
            elseif album.state == "library" then
                table.insert(albums, album)
            elseif album.state == "released" then
                table.insert(albums, album)
            end
        end
    end
    table.sort(albums, function(a, b)
        local rank = { releasing = 1, library = 2, released = 3 }
        local ra, rb = rank[a.state] or 9, rank[b.state] or 9
        if ra ~= rb then return ra < rb end
        return (tonumber(a.createdAt) or 0) > (tonumber(b.createdAt) or 0)
    end)
    return albums
end

function PromotionService.NextOccurrence(program, now)
    if not program then return nil end
    now = Time.AsUnix(now)
    local dayStart = Time.DayStart(now)
    for offset = 0, 13 do
        local cursor = dayStart + offset * Time.DAY
        local wd = Time.Weekday(cursor)
        local openToday = false
        for _, weekday in ipairs(program.weekdays or {}) do
            if weekday == wd then
                openToday = true
                break
            end
        end
        if openToday then
            for _, slot in ipairs(Catalogs.SHOW_SLOTS or {}) do
                local startAt = Time.AtHour(cursor, slot.hour or 19)
                if startAt > now then
                    return {
                        startAt = startAt,
                        slotId = slot.id,
                        slotLabel = slot.label,
                        weekday = wd,
                    }
                end
            end
        end
    end
    return nil
end

function PromotionService.TodayOccurrence(program, now)
    if not program then return nil end
    now = Time.AsUnix(now)
    local dayStart = Time.DayStart(now)
    local wd = Time.Weekday(now)
    local openToday = false
    for _, weekday in ipairs(program.weekdays or {}) do
        if weekday == wd then
            openToday = true
            break
        end
    end
    if not openToday then return nil end
    local current, nextSlot, lastSlot
    for _, slot in ipairs(Catalogs.SHOW_SLOTS or {}) do
        local startAt = Time.AtHour(dayStart, slot.hour or 19)
        lastSlot = {
            startAt = startAt,
            slotId = slot.id,
            slotLabel = slot.label,
            weekday = wd,
        }
        if now < startAt then
            if not nextSlot then
                nextSlot = lastSlot
            end
        else
            current = lastSlot
        end
    end
    return {
        weekday = wd,
        current = current,
        nextSlot = nextSlot,
        lastSlot = lastSlot,
        remain = nextSlot and math.max(0, nextSlot.startAt - now) or 0,
    }
end

function PromotionService.FindNextShow(release, now)
    if not release or not release.promo then return nil end
    now = tonumber(now) or 0
    local best
    local bestState
    for _, show in ipairs(release.promo.shows or {}) do
        local joinState = PromotionService.JoinState(now, show)
        if joinState == "live" then return show, "live" end
        if joinState == "open" or joinState == "booked" then
            if not best or (show.startAt or 0) < (best.startAt or 0) then
                best = show
                bestState = joinState
            end
        end
    end
    if best then return best, bestState end
    return nil, nil
end

function PromotionService.LatestResult(sim, programName)
    if not sim or not sim.state or not programName then return nil end
    local best, bestRelease
    for _, release in pairs(sim.state.releases or {}) do
        for _, show in ipairs((release.promo and release.promo.shows) or {}) do
            if show.name == programName and show.status == "done" and show.result then
                local stamp = tonumber(show.settledAt or show.startAt) or 0
                local bestStamp = best and (tonumber(best.settledAt or best.startAt) or 0) or -1
                if stamp >= bestStamp then
                    best = show
                    bestRelease = release
                end
            end
        end
    end
    if not best then return nil end
    return { show = best, release = bestRelease, result = best.result }
end

function PromotionService.SettleShow(sim, release, show)
    local state = sim.state
    local group = state.groups[release.groupId]
    if not group then
        show.status = "done"
        return
    end
    -- 综艺/电台无指定曲目（bookedSongId=nil），不依赖回归专辑歌曲；
    -- 打歌舞台取报名曲目，缺省回落到回归主打。
    local song
    if show.category == "music_show" then
        song = state.songs[show.bookedSongId or release.titleSongId] or state.songs[release.titleSongId]
    end

    -- 单人参与：只结算被指名的成员（part 按 100 计）；整团则按回归分趴。
    local participants = {}
    if show.bookedMemberId then
        local idol = state.idols[show.bookedMemberId]
        if idol then table.insert(participants, idol) end
    else
        for _, idolId in ipairs(group.memberIds or {}) do
            local idol = state.idols[idolId]
            if idol then table.insert(participants, idol) end
        end
    end
    if #participants == 0 then
        show.status = "done"
        return
    end

    local reports = {}
    local weightedComp = 0
    local totalPart = 0
    -- synergy 团体催化剂：同队成员的天赋团队加成累乘
    local teamMul = 1
    for _, p in ipairs(participants) do
        teamMul = teamMul * Shared.TraitMul(p.traits, "teamStage")
    end
    for _, idol in ipairs(participants) do
        -- 演出消耗体力/心情（健康流失由 ConditionService 按状态持续结算）
        idol.condition = idol.condition or {}
        idol.condition.stamina = MathUtil.Clamp((idol.condition.stamina or 100) - 15, 0, 100)
        idol.condition.mood = MathUtil.Clamp((idol.condition.mood or 80) - 8, 0, 100)
        local part
        if show.bookedMemberId then
            part = 100
        else
            part = (release.parts and release.parts[idol.id]) or 0
        end
        local baseCompletion = PromotionService.MemberCompletion(sim, idol, song, release, show.category, teamMul)
        local completion = ShowEventService.MemberCompletion(show, idol.id) or baseCompletion
        weightedComp = weightedComp + completion * part
        totalPart = totalPart + part
        table.insert(reports, {
            idolId = idol.id,
            name = idol.name,
            part = part,
            completion = completion,
            baseCompletion = baseCompletion,
        })
    end
    local avgComp = totalPart > 0 and (weightedComp / totalPart) or 50
    local prepAvg = Shared.PrepAverage(release)
    -- 综艺/电台不按曲风适配计分：风格契合度取中性值 75
    local fit = 75.0
    if song then
        local genre = Shared.FindGenre(song.axes.genreId)
        fit = Shared.StyleFit(group.groupStyle, genre.styleBias) * 100
    end

    -- ===== 打歌评分公式：音源/现场/投票/SNS 热度 按节目权重加权 =====
    local MusicChartService = require("IdolCompany.Domain.MusicChartService")
    local program = show.programId and Catalogs.Program(show.programId) or nil
    -- 音源分：该节目主打的平台 × 时间榜名次折算（第 1 名 100 / 未入榜 0），各台侧重不同
    local digital = 0
    if program and program.chart then
        digital = MusicChartService.PlatformRankScore(sim, release.id, program.chart, program.chartTime)
    else
        digital = MusicChartService.ChartRankScore(sim, release.id, program and program.chartTime)
    end
    -- 现场完成分：成员完成度为主；打歌筹备/契合为辅，综艺/电台筹备影响轻
    local live
    if show.category == "music_show" then
        live = MathUtil.Clamp(avgComp * 0.85 + prepAvg * 0.15 + fit * 0.05, 0, 100)
    else
        live = MathUtil.Clamp(avgComp * 0.90 + prepAvg * 0.05 + fit * 0.05, 0, 100)
    end
    -- 粉丝投票分：团体粉丝 + 公司粉丝基数
    local voteScore = MathUtil.Clamp(
        ((group.groupFans or 0) + (state.resources.fans or 0) * 0.4) / 30000 * 100, 0, 100)
    -- SNS 热度分：组合/回归相关微博热搜热度合计折算（约 150 热度 = 满分）
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    local snsScore = MathUtil.Clamp(
        WeiboService.GroupHotHeat(sim, group.id, release.id) / SNS_HEAT_CAP * 100, 0, 100)

    -- 按节目评分权重加权（digital/vote/live/sns，各台配置不同）
    local scoring = Catalogs.ProgramScoring(program or show)
    local axisScores = {}
    local weighted = 0
    local weightSum = 0
    for _, axis in ipairs(scoring) do
        local value = 0
        if axis.id == "digital" then value = digital
        elseif axis.id == "live" then value = live
        elseif axis.id == "vote" then value = voteScore
        elseif axis.id == "sns" then value = snsScore
        end
        axisScores[axis.id] = MathUtil.Round(value)
        weighted = weighted + value * (axis.weight or 0)
        weightSum = weightSum + (axis.weight or 0)
    end
    if weightSum > 0 then weighted = weighted / weightSum end

    local rand = math.random(-2, 2)
    -- 综艺/电台无曲目：歌曲类加成置中性（solid 1.0）
    local classFx = { stage = 1, sales = 1 }
    if song then
        classFx = Catalogs.ClassEffects(song.internalClass)
    end
    -- 难度不直接扣分：高难度节目的竞争压力由 NPC 竞争池（难度加成）体现
    local score = (weighted + rand)
        * (classFx.stage or 1) * ((release.promo and release.promo.stageMul) or 1)
    score = MathUtil.Clamp(MathUtil.Round(score), 1, 99)
    -- 一位 = 该场打歌节目榜单第一：先与 16 家竞争池同场竞技，再取真实名次判定
    local ranking = PromotionService.BuildShowRanking(sim, show, {
        score = score,
        numberOne = false,
        groupName = group.name,
        companyName = state.name,
    })
    local isOne = show.category == "music_show" and ranking.myRank == 1
    if isOne then
        for _, entry in ipairs(ranking.board or {}) do
            if entry.me then entry.numberOne = true end
        end
    end
    -- 打歌舞台上榜奖励：前 10 名按名次发放星光（一位最多）
    if show.category == "music_show" and ranking.myRank and ranking.myRank <= 10 then
        local StarLightService = require("IdolCompany.Domain.StarLightService")
        StarLightService.RewardShowRank(sim, ranking.myRank, show.name)
    end
    local eco = Catalogs.ECONOMY or {}
    -- 对数缩放加粉：公司粉丝越多单次吸粉越多，但增长率递减（不指数膨胀）
    local companyFans = Shared.SyncCompanyFans(sim)
    local stageFans = MathUtil.Round(score * (eco.stageFansCoef or 2.8) * (show.fans or 1)
        * (1 + (isOne and (eco.numberOneBonus or 0.2) or 0))
        + (eco.stageFansPct or 0.005) * Shared.FanScale(companyFans))
    -- 黑粉压制组合粉丝增长率
    local haterFactor = Shared.HaterGrowthFactor(Shared.GroupHaters(state, group))
    stageFans = MathUtil.Round(stageFans * haterFactor)
    -- 当日涨粉累计：打歌舞台（办公室「公司概况」昨日经营报告）
    Shared.TrackDayFanGain(state, stageFans, "stage")
    -- 专属团粉盘：只关注团队、不追个人的粉丝；组合粉 = 成员个人粉之和 + 团粉盘
    group.dedicatedFans = (group.dedicatedFans or 0) + MathUtil.Round(stageFans * 0.4)
    -- 舞台涨粉 = 公司粉丝增长（公司粉丝即全员个人粉之和）：
    -- 按 完成度 × 造型 × 特质 × part 加权分摊，表现好的成员吸粉更多；路人/死忠按舞台比例拆分
    local fanWeightTotal = 0
    for _, m in ipairs(reports) do
        local idol = state.idols[m.idolId]
        if idol then
            m.fanWeight = (m.completion or 0) * Shared.LooksEfficiency(idol.stats.looks)
                * Shared.TraitFanMul(idol.traits) * (m.part or 0)
            fanWeightTotal = fanWeightTotal + m.fanWeight
        end
    end
    if fanWeightTotal > 0 then
        for _, m in ipairs(reports) do
            local idol = state.idols[m.idolId]
            if idol and m.fanWeight then
                local gain = MathUtil.Round(stageFans * m.fanWeight / fanWeightTotal)
                Shared.AddIdolFans(idol, gain, "stage")
                m.fanGain = gain
            end
        end
    end
    -- 舞台翻车（低分）累积黑粉：每位参与者
    if score < 55 then
        for _, m in ipairs(reports) do
            local idol = state.idols[m.idolId]
            if idol then
                idol.haters = math.max(0, (idol.haters or 0) + Catalogs.HATER.gainFlop)
            end
        end
    end
    release.promo.stage.sessions = (release.promo.stage.sessions or 0) + 1
    release.promo.stage.fanGain = (release.promo.stage.fanGain or 0) + stageFans
    release.promo.stage.heat = (release.promo.stage.heat or 0) + score * 0.4 + (isOne and 12 or 0)
    if isOne then
        release.promo.stage.numberOnes = (release.promo.stage.numberOnes or 0) + 1
    end
    state.rankings.weeklyStage = (state.rankings.weeklyStage or 0) + score + (isOne and 15 or 0)
    show.status = "done"
    show.settledAt = state.now
    show.result = {
        score = score,
        axisScores = axisScores,
        numberOne = isOne,
        stageFans = stageFans,
        members = reports,
        rank = ranking.myRank,
        ranking = ranking.board,
        total = ranking.total,
        eventSummary = ShowEventService.ResultSummary(show),
    }
    show.live = nil
    -- 综艺/电台曝光量里程碑：收视（viewers）/ 收听（listeners）人次
    local expo = Catalogs.EXPOSURE or {}
    if show.category == "variety" then
        show.result.viewers = MathUtil.Round((score + (show.difficulty or 6) * 3)
            * (expo.viewerCoef or 600) * (show.fans or 1))
    elseif show.category == "radio" then
        show.result.listeners = MathUtil.Round((score + (show.difficulty or 5) * 3)
            * (expo.listenerCoef or 600) * (show.fans or 1))
    end
    release.promo.memberReports = release.promo.memberReports or {}
    table.insert(release.promo.memberReports, show.result)
    -- 结算即时评论
    release.promo.comments = release.promo.comments or {}
    local lines = Catalogs.PickComments((song and song.internalClass) or "balanced", {
        count = isOne and 2 or 1,
        numberOne = isOne,
        sales = release.promo.sales.units,
    })
    for _, line in ipairs(lines) do
        table.insert(release.promo.comments, { text = line, at = state.now, fromShow = show.name })
    end
    -- 模拟微博社区：舞台结算 → 追加网友舞台/成员反馈评论 + 事件热搜
    WeiboService.OnShowSettled(sim, release, show)
    local oneText = isOne and " · 一位！" or ""
    Shared.PushNotice(state, string.format("%s 结算：第 %d 名 · 分 %d，涨粉 %d%s",
        show.name, ranking.myRank or 0, score, stageFans, oneText))
    -- 公司经验：打歌舞台结算获得
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    CompanyGrowthService.AddExp(sim, Catalogs.COMPANY_EXP_SOURCES.show_settle or 25, show.name)
    -- 结算改了成员个人粉/团粉盘：同步派生缓存（公司粉丝/组合粉）
    Shared.SyncCompanyFans(sim)
    Shared.SyncGroupFans(sim)
end

function PromotionService.BuildShowRanking(sim, show, mine)
    local RankingService = require("IdolCompany.Domain.RankingService")
    RankingService.EnsureRankingNpcs(sim)
    local board = {}
    table.insert(board, {
        rank = 0,
        name = mine.groupName or "我方",
        company = mine.companyName or (sim.state and sim.state.name) or "",
        score = mine.score or 0,
        me = true,
        numberOne = mine.numberOne == true,
    })
    local seed = tostring(show and (show.id or show.name) or "show")
    local n = 2166136261
    for i = 1, #seed do
        n = (n * 16777619 + seed:byte(i)) % 2147483647
    end
    local function roll(maximum)
        n = (n * 1103515245 + 12345) % 2147483647
        return n % maximum
    end
    local difficulty = tonumber(show and show.difficulty) or 8
    for _, npc in ipairs((sim.state.rankings and sim.state.rankings.npc) or {}) do
        local jitter = roll(21) - 8
        local npcScore = MathUtil.Clamp(MathUtil.Round((npc.weeklyStage or 40) + difficulty * 1.4 + jitter), 18, 99)
        table.insert(board, {
            rank = 0,
            name = npc.name,
            company = npc.company,
            score = npcScore,
            me = false,
        })
    end
    table.sort(board, function(a, b)
        if a.score == b.score then
            if a.me ~= b.me then return a.me end
            return tostring(a.name) < tostring(b.name)
        end
        return (a.score or 0) > (b.score or 0)
    end)
    local myRank = 1
    for i, entry in ipairs(board) do
        entry.rank = i
        if entry.me then myRank = i end
    end
    return { board = board, myRank = myRank, total = #board }
end

function PromotionService.StartShow(sim, release, show)
    if not sim or not release or not show or show.status ~= "booked" then return false end
    if show.category ~= "music_show" then
        PromotionService.SettleShow(sim, release, show)
        return true
    end
    local state = sim.state
    local group = state.groups[release.groupId]
    local song = state.songs[show.bookedSongId or release.titleSongId] or state.songs[release.titleSongId]
    if not group or not song then
        PromotionService.SettleShow(sim, release, show)
        return true
    end
    -- synergy 团体催化剂：同队成员的天赋团队加成累乘
    local teamMul = 1
    for _, idolId in ipairs(group.memberIds or {}) do
        local p = state.idols[idolId]
        if p then teamMul = teamMul * Shared.TraitMul(p.traits, "teamStage") end
    end
    local initial = {}
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then
            table.insert(initial, {
                idolId = idol.id,
                completion = PromotionService.MemberCompletion(sim, idol, song, release, show.category, teamMul),
            })
        end
    end
    if not ShowEventService.Start(sim, show, initial) then
        PromotionService.SettleShow(sim, release, show)
        return true
    end
    Shared.PushNotice(state, string.format("%s 已开演，舞台进行中。", show.name or "打歌舞台"))
    return true
end

function PromotionService.AdvancePromotion(sim, release, dt)
    local state = sim.state
    local hours = dt / Time.HOUR
    local song = state.songs[release.titleSongId]
    local group = state.groups[release.groupId]
    if not song or not group then return end

    -- 已报名打歌舞台：开演后进入 10 分钟过程事件；综艺/电台维持开演即结算。
    for _, show in ipairs(release.promo.shows or {}) do
        local startAt = tonumber(show.startAt) or 0
        if show.status == "booked" and state.now >= startAt then
            PromotionService.StartShow(sim, release, show)
        elseif show.status == "live" then
            ShowEventService.Advance(sim, show)
            if state.now >= (show.live and show.live.endsAt or state.now) then
                ShowEventService.Finish(sim, show)
                PromotionService.SettleShow(sim, release, show)
            end
        elseif show.status == "open" and state.now > startAt then
            show.status = "missed"
        end
    end

    -- 被动销量
    local bsideCount = #(release.bsideSongIds or {})
    local bsideQuality = 55
    if bsideCount > 0 then
        local sum = 0
        for _, songId in ipairs(release.bsideSongIds) do
            local s = state.songs[songId]
            sum = sum + (s and s.quality or 50)
        end
        bsideQuality = sum / bsideCount
    end
    local thickness = 0.65 + bsideCount * 0.12 + bsideQuality / 200
    local heat = 0.7 + (song.quality or 50) / 120 + (release.promo.stage.heat or 0) / 200 + (song.dims.hook or 50) / 250
    local classMul = Catalogs.ClassEffects(song.internalClass).sales or 1
    local decay = 1
    if release.windowEndsAt then
        local total = math.max(1, release.windowEndsAt - (release.publishedAt or state.now))
        local left = math.max(0, release.windowEndsAt - state.now)
        decay = 0.55 + 0.45 * (left / total)
    end
    local eco = Catalogs.ECONOMY or {}
    -- 死忠粉拉动专辑销量；黑粉小幅压制销量
    local loyalMul = 1 + Shared.GroupLoyal(state, group) / (Catalogs.FAN_POWER.loyalSalesCoef or 8000)
    local haterSales = Shared.HaterSalesFactor(Shared.GroupHaters(state, group))
    local salesDelta = ((eco.salesBase or 6.5) + (song.quality or 50) * (eco.salesQualityCoef or 0.08))
        * thickness * heat * classMul * decay * loyalMul * haterSales * hours * ((release.promo and release.promo.salesMul) or 1)
    local revenueDelta = salesDelta * (eco.priceUnit or 7)
    release.promo.sales.units = (release.promo.sales.units or 0) + salesDelta
    release.promo.sales.revenue = (release.promo.sales.revenue or 0) + revenueDelta
    state.resources.cash = state.resources.cash + revenueDelta
    local fanGain = salesDelta * (eco.salesFanCoef or 0.18)
    -- 当日涨粉累计：专辑销量（办公室「公司概况」昨日经营报告）
    Shared.TrackDayFanGain(state, fanGain, "sales")
    -- 黑粉压制组合粉丝增长率
    local haterFactor = Shared.HaterGrowthFactor(Shared.GroupHaters(state, group))
    group.dedicatedFans = (group.dedicatedFans or 0) + fanGain * 0.3 * haterFactor
    -- 销量带来的公司粉 = 成员个人粉之和：按回归分趴分摊（无分趴时均分）；路人/死忠按销量比例拆分
    local salesMembers = {}
    local salesPartTotal = 0
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then
            local part = (release.parts and release.parts[idolId]) or 0
            table.insert(salesMembers, { idol = idol, part = part })
            salesPartTotal = salesPartTotal + part
        end
    end
    local salesShare = fanGain * 0.7 * haterFactor
    for _, m in ipairs(salesMembers) do
        local share = 1
        if salesPartTotal > 0 then share = m.part / salesPartTotal end
        Shared.AddIdolFans(m.idol, MathUtil.Round(salesShare * share), "sales")
    end

    -- 公开后热评（节流：约每 2 小时补 1 条，最多 8 条）
    release.promo.comments = release.promo.comments or {}
    release.promo._commentAcc = (release.promo._commentAcc or 0) + hours
    if release.promo._commentAcc >= 2 and #release.promo.comments < 8 then
        release.promo._commentAcc = 0
        local lines = Catalogs.PickComments(song.internalClass, {
            count = 1,
            numberOne = (release.promo.stage.numberOnes or 0) > 0,
            sales = release.promo.sales.units,
        })
        for _, line in ipairs(lines) do
            table.insert(release.promo.comments, {
                text = line,
                at = state.now,
            })
        end
    end

    -- 模拟微博社区：回归期氛围评论（环境热搜在 SimulationFacade._Advance 统一维护）
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    WeiboService.AdvancePromotion(sim, release, hours)
end

function PromotionService.EndRelease(sim, release, reason)
    local state = sim.state
    if release.state ~= "published" then return end
    release.state = "ended"
    local song = state.songs[release.titleSongId]
    local group = state.groups[release.groupId]
    local memberLines = {}
    if group then
        for _, idolId in ipairs(group.memberIds or {}) do
            local idol = state.idols[idolId]
            if idol then
                table.insert(memberLines, {
                    idolId = idol.id,
                    name = idol.name,
                    part = (release.parts and release.parts[idolId]) or 0,
                    personalFans = idol.personalFans or 0,
                })
            end
        end
    end
    -- 每位成员的回归期表现：平均完成度 + 个人涨粉（从每场结算聚合）
    local memberStats = {}
    local memberIndex = {}
    for _, line in ipairs(memberLines) do
        local stat = {
            idolId = line.idolId,
            name = line.name,
            part = line.part or 0,
            completionSum = 0,
            shows = 0,
            fanGain = 0,
        }
        table.insert(memberStats, stat)
        memberIndex[line.idolId] = stat
    end
    for _, result in ipairs((release.promo and release.promo.memberReports) or {}) do
        for _, m in ipairs(result.members or {}) do
            local stat = memberIndex[m.idolId]
            if stat then
                stat.completionSum = stat.completionSum + (m.completion or 0)
                stat.shows = stat.shows + 1
                stat.fanGain = stat.fanGain + (m.fanGain or 0)
            end
        end
    end
    for _, stat in ipairs(memberStats) do
        stat.completionAvg = stat.shows > 0 and MathUtil.Round(stat.completionSum / stat.shows) or nil
        stat.completionSum = nil
        stat.fanGain = MathUtil.Round(stat.fanGain)
    end
    local comments = {}
    for _, c in ipairs((release.promo and release.promo.comments) or {}) do
        table.insert(comments, c.text or c)
    end
    if #comments < 3 and song then
        local extra = Catalogs.PickComments(song.internalClass, {
            count = 3 - #comments,
            numberOne = (release.promo and release.promo.stage.numberOnes or 0) > 0,
            sales = release.promo and release.promo.sales.units or 0,
        })
        for _, line in ipairs(extra) do table.insert(comments, line) end
    end
    local payroll = 0
    for _, idol in pairs(state.idols) do payroll = payroll + (idol.dailySalary or 0) end
    for _, staff in pairs(state.staff) do payroll = payroll + (staff.dailySalary or 0) end
    local revenue = release.promo and MathUtil.Round(release.promo.sales.revenue) or 0
    local sales = release.promo and MathUtil.Round(release.promo.sales.units) or 0
    local stageFans = release.promo and release.promo.stage.fanGain or 0
    local sessions = release.promo and release.promo.stage.sessions or 0
    local numberOnes = release.promo and release.promo.stage.numberOnes or 0
    -- 舞台明细：每场结算结果 + 报名费合计（从 promo.shows 聚合）
    local shows = {}
    local stageFee = 0
    for _, show in ipairs((release.promo and release.promo.shows) or {}) do
        if show.status == "done" and show.result then
            local fee = show.feePaid or show.fee or 0
            stageFee = stageFee + fee
            table.insert(shows, {
                name = show.name,
                category = show.category,
                startAt = show.startAt,
                score = show.result.score or 0,
                rank = show.result.rank or 0,
                total = show.result.total or 0,
                numberOne = show.result.numberOne == true,
                stageFans = show.result.stageFans or 0,
                viewers = show.result.viewers,
                listeners = show.result.listeners,
                fee = fee,
            })
        end
    end
    table.sort(shows, function(a, b) return (a.startAt or 0) < (b.startAt or 0) end)
    -- 成本构成：筹备费 + 报名费 + 回归期薪酬占比
    local days = release.windowDays or 1
    local payrollCost = MathUtil.Round((payroll or 0) * days * 0.35)
    local prepFee = release.prepFee or 0
    local totalCost = prepFee + stageFee + payrollCost
    local net = revenue - totalCost

    release.summary = {
        reason = reason or "结束",
        windowDays = days,
        sessions = sessions,
        numberOnes = numberOnes,
        stageFans = stageFans,
        sales = sales,
        revenue = revenue,
        costEst = totalCost,
        net = net,
        heat = release.promo and release.promo.stage.heat or 0,
        titleSongId = release.titleSongId,
        titleSongName = song and song.title or "",
        grade = song and song.grade or "",
        kind = release.kind,
        groupId = release.groupId,
        groupName = group and group.name or "",
        members = memberLines,
        memberStats = memberStats,
        shows = shows,
        stageFee = stageFee,
        breakdown = {
            income = { sales = revenue },
            cost = {
                prepFee = prepFee,
                stageFee = stageFee,
                payroll = payrollCost,
            },
        },
        comments = comments,
        endedAt = state.now,
        publishedAt = release.publishedAt,
    }
    -- 保留 currentReleaseId：组合停留在「回归结算」状态，玩家查看报告后手动归档
    if release.albumId then
        local AlbumService = require("IdolCompany.Domain.AlbumService")
        AlbumService.OnReleaseEnded(sim, release)
    end
    -- 曲目保持占用
    Shared.PushNotice(state, string.format("回归期结束《%s》：销量 %s · 收入 %s · 净利 %s · 打歌 %d · 一位 %d",
        release.title,
        tostring(sales),
        tostring(revenue),
        tostring(net),
        sessions,
        numberOnes))
    -- 公司经验：完成一次回归获得
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    CompanyGrowthService.AddExp(sim, Catalogs.COMPANY_EXP_SOURCES.release_ended or 150, "《" .. release.title .. "》回归")
    -- 模拟微博社区：回归结算 → 销量热搜 + 收尾评论
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    WeiboService.OnReleaseEnded(sim, release)
end

--- 归档回归结算：清空组合 currentReleaseId，允许开始下一轮发行。
function PromotionService.CloseRelease(sim, payload)
    payload = payload or {}
    local release = sim.state.releases[payload.releaseId]
    if not release then return Shared.Fail("发行计划不存在") end
    if release.state ~= "ended" then return Shared.Fail("仅回归结算状态可结束") end
    local group = sim.state.groups[release.groupId]
    if not group then return Shared.Fail("组合不存在") end
    if group.currentReleaseId ~= release.id then
        return Shared.Fail("本轮回归已归档")
    end
    group.currentReleaseId = nil
    Shared.PushNotice(sim.state, string.format("《%s》回归已结束，可开始下一轮发行。", release.title or "未命名"))
    sim:_SyncLegacyViews()
    return Shared.Ok("回归已结束", release.summary)
end

local function ResolveBookRelease(sim, payload)
    if payload.releaseId then
        local release = sim.state.releases[payload.releaseId]
        if not release then return nil, "没有进行中的回归期" end
        return release
    end
    local groupId = payload.groupId
    local albumId = payload.albumId
    if albumId then
        local album = sim.state.albums and sim.state.albums[albumId]
        if not album then return nil, "专辑不存在" end
        if groupId and album.groupId ~= groupId then
            return nil, "这张专辑不属于所选组合"
        end
        groupId = album.groupId
        if album.releaseId then
            local linked = sim.state.releases[album.releaseId]
            if linked and linked.state == "published" and linked.promo then
                return linked
            end
        end
    end
    if groupId then
        local group = sim.state.groups[groupId]
        if not group then return nil, "组合不存在" end
        local release = group.currentReleaseId and sim.state.releases[group.currentReleaseId] or nil
        if release and release.state == "published" and release.promo then
            if albumId and release.albumId and release.albumId ~= albumId then
                return nil, "这张专辑不是当前回归专辑"
            end
            return release
        end
        if not albumId then
            return nil, "该组合当前没有回归专辑，请先选择正确的专辑"
        end
        return nil, "所选组合与专辑当前不在回归期，无法报名"
    end
    return nil, "请选择组合和专辑"
end

local function FindShowByPayload(release, payload, now)
    if payload.showId then
        for _, item in ipairs(release.promo.shows or {}) do
            if item.id == payload.showId then
                return item
            end
        end
        return nil
    end
    local programId = payload.programId
    if not programId then return nil end
    local bestOpen, bestAny
    for _, item in ipairs(release.promo.shows or {}) do
        if PromotionService.ProgramIdOf(item) == programId then
            local joinState = PromotionService.JoinState(now, item)
            if joinState == "open" then
                if not bestOpen or (item.startAt or 0) < (bestOpen.startAt or 0) then
                    bestOpen = item
                end
            elseif not bestAny or (item.startAt or 0) < (bestAny.startAt or 0) then
                if joinState == "booked" or joinState == "live" or joinState == "done" then
                    bestAny = item
                end
            end
        end
    end
    return bestOpen or bestAny
end

function PromotionService.BookShow(sim, payload)
    payload = payload or {}
    local release, releaseErr = ResolveBookRelease(sim, payload)
    if not release or release.state ~= "published" or not release.promo then
        return Shared.Fail(releaseErr or "没有进行中的回归期")
    end
    if payload.groupId and release.groupId ~= payload.groupId then
        return Shared.Fail("所选组合与回归专辑不匹配")
    end
    if payload.albumId and release.albumId and release.albumId ~= payload.albumId then
        return Shared.Fail("所选专辑与当前回归专辑不匹配")
    end
    local show = FindShowByPayload(release, payload, sim.state.now)
    if not show then
        if payload.programId then
            return Shared.Fail("该组合本轮回归没有排到这场舞台")
        end
        return Shared.Fail("节目不存在")
    end
    if show.status == "booked" then return Shared.Fail("已经报名这场") end
    if show.status == "done" then return Shared.Fail("这场已经出结果") end
    if show.status ~= "open" then return Shared.Fail("该节目不可报名") end
    local joinState = PromotionService.JoinState(sim.state.now, show)
    if joinState ~= "open" then
        return Shared.Fail("已过报名时间")
    end
    local program = Catalogs.Program(PromotionService.ProgramIdOf(show))
    local fanOk, _, fanErr = Shared.CheckCompanyFanRequirement(sim, program or show)
    if not fanOk then return Shared.Fail(fanErr) end
    -- 打歌舞台必须指定回归专辑内的曲目；综艺/电台免选曲目
    local isStage = show.category == "music_show"
    local bookedSongId
    if isStage then
        bookedSongId = payload.songId or release.titleSongId
        local song = sim.state.songs[bookedSongId]
        if not song then
            return Shared.Fail("曲目不存在")
        end
        local album = (release.albumId and sim.state.albums and sim.state.albums[release.albumId]) or nil
        local belongs = bookedSongId == release.titleSongId
        if album then
            if album.titleSongId == bookedSongId then belongs = true end
            for _, sid in ipairs(album.bsideSongIds or {}) do
                if sid == bookedSongId then belongs = true break end
            end
        end
        if not belongs then
            return Shared.Fail("请选择这张回归专辑里的曲目")
        end
    end
    -- 单人参与：仅综艺/电台可选，成员必须属于该组合
    if payload.memberId then
        if isStage then
            return Shared.Fail("打歌舞台不支持单人报名")
        end
        local idol = sim.state.idols[payload.memberId]
        if not idol then return Shared.Fail("成员不存在") end
        if idol.groupId ~= release.groupId then return Shared.Fail("所选成员不在该组合") end
    end
    if sim.state.resources.cash < show.fee then return Shared.Fail("资金不足，报名费 " .. show.fee) end

    sim.state.resources.cash = sim.state.resources.cash - show.fee
    show.status = "booked"
    show.bookedAt = sim.state.now
    show.feePaid = show.fee
    show.bookedGroupId = release.groupId
    show.bookedAlbumId = release.albumId
    show.bookedSongId = bookedSongId
    show.bookedMemberId = payload.memberId
    release.promo.booked = release.promo.booked or {}
    table.insert(release.promo.booked, show.id)
    Shared.PushNotice(sim.state, string.format("已报名 %s · 扣费 %s · %s 开演后出结果",
        show.name, tostring(show.fee or 0), Time.FormatHm(show.startAt)))
    print(string.format("[SHOW] booked %s fee=%s start=%s group=%s album=%s song=%s member=%s",
        tostring(show.name), tostring(show.fee), tostring(show.startAt),
        tostring(release.groupId), tostring(release.albumId), tostring(show.bookedSongId),
        tostring(show.bookedMemberId)))
    sim:_SyncLegacyViews()
    return Shared.Ok("已报名：" .. show.name, show)
end

function PromotionService.CancelBooking(sim, payload)
    payload = payload or {}
    local release = sim.state.releases[payload.releaseId]
    if not release or not release.promo then return Shared.Fail("发行物不存在") end
    local show
    for _, item in ipairs(release.promo.shows) do
        if item.id == payload.showId or item.id == payload.bookingId then
            show = item
            break
        end
    end
    if not show or show.status ~= "booked" then return Shared.Fail("没有可取消的报名") end
    if sim.state.now >= (show.startAt or 0) then
        return Shared.Fail("已经开演，不能取消")
    end
    local refund = MathUtil.Round((show.feePaid or show.fee) * 0.5)
    sim.state.resources.cash = sim.state.resources.cash + refund
    show.status = "open"
    show.bookedAt = nil
    show.feePaid = nil
    Shared.PushNotice(sim.state, "已取消报名，退回 " .. refund)
    sim:_SyncLegacyViews()
    return Shared.Ok("已取消报名", { refund = refund })
end

function PromotionService.EndPromoWindow(sim, payload)
    payload = payload or {}
    local release = sim.state.releases[payload.releaseId]
    if not release then return Shared.Fail("发行计划不存在") end
    if release.state ~= "published" then return Shared.Fail("不在回归期") end
    PromotionService.EndRelease(sim, release, "提前结束")
    sim:_SyncLegacyViews()
    return Shared.Ok("回归期已结束", release.summary)
end

return PromotionService
