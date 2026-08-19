--[[
  PromotionService — 宣发窗口：节目表、打歌结算、被动销量、结束总结
]]

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")

local PromotionService = {}

function PromotionService.MemberCompletion(sim, idol, song, release)
    local perf = song.performance or { vocal = 50, dance = 30, rap = 20 }
    local wV, wD, wR = (perf.vocal or 0) / 100, (perf.dance or 0) / 100, (perf.rap or 0) / 100
    local skill = idol.stats.vocal * wV + idol.stats.dance * wD + idol.stats.rap * wR
    local prepFactor = 0.55 + 0.45 * ((wV + wR) * (release.prep.vocal or 0) / 100 + wD * (release.prep.dance or 0) / 100)
    local moodFactor = 0.82 + idol.condition.mood / 400 + idol.condition.health / 500
    local traitMul = Shared.HasTrait(idol.traits, "stage_monster") and 1.08 or 1
    local completion = MathUtil.Clamp(MathUtil.Round((skill * 0.55 + idol.stats.stage * 0.45) * prepFactor * moodFactor * traitMul), 1, 99)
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
                        reputation = program.reputation or (category == "variety" and 1 or 0),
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
    local songId = show.bookedSongId or release.titleSongId
    local song = state.songs[songId] or state.songs[release.titleSongId]
    local group = state.groups[release.groupId]
    if not song or not group then
        show.status = "done"
        return
    end

    local reports = {}
    local weightedComp = 0
    local totalPart = 0
    for _, idolId in ipairs(group.memberIds) do
        local idol = state.idols[idolId]
        if idol then
            local part = (release.parts and release.parts[idolId]) or 0
            local completion = PromotionService.MemberCompletion(sim, idol, song, release)
            local fanMul = Shared.TraitFanMul(idol.traits)
            local eco = Catalogs.ECONOMY or {}
            local personalGain = MathUtil.Round(completion * (part / 100) * Shared.LooksEfficiency(idol.stats.looks)
                * (eco.personalStageCoef or 0.85) * fanMul * (show.fans or 1))
            idol.personalFans = (idol.personalFans or 0) + personalGain
            weightedComp = weightedComp + completion * part
            totalPart = totalPart + part
            table.insert(reports, {
                idolId = idol.id,
                name = idol.name,
                part = part,
                completion = completion,
                fanGain = personalGain,
            })
        end
    end
    local avgComp = totalPart > 0 and (weightedComp / totalPart) or 50
    local prepAvg = Shared.PrepAverage(release)
    local genre = Shared.FindGenre(song.axes.genreId)
    local fit = Shared.StyleFit(group.groupStyle, genre.styleBias) * 100
    local rand = math.random(-4, 4)
    local classFx = Catalogs.ClassEffects(song.internalClass)
    local score = (avgComp * 0.55 + prepAvg * 0.2 + fit * 0.15 + 8 + rand - (show.difficulty or 10) * 0.12)
        * (classFx.stage or 1) * ((release.promo and release.promo.stageMul) or 1)
    score = MathUtil.Round(score)
    local isOne = score >= Catalogs.NUMBER_ONE_SCORE and show.category == "music_show"
    local eco = Catalogs.ECONOMY or {}
    local stageFans = MathUtil.Round(score * (eco.stageFansCoef or 2.8) * (show.fans or 1)
        * (1 + (isOne and (eco.numberOneBonus or 0.2) or 0)))
    state.resources.fans = state.resources.fans + stageFans
    group.groupFans = (group.groupFans or 0) + MathUtil.Round(stageFans * 0.4)
    if show.reputation and show.reputation > 0 then
        state.resources.reputation = state.resources.reputation + show.reputation + (isOne and 1 or 0)
    end
    release.promo.stage.sessions = (release.promo.stage.sessions or 0) + 1
    release.promo.stage.fanGain = (release.promo.stage.fanGain or 0) + stageFans
    release.promo.stage.heat = (release.promo.stage.heat or 0) + score * 0.4 + (isOne and 12 or 0)
    if isOne then
        release.promo.stage.numberOnes = (release.promo.stage.numberOnes or 0) + 1
    end
    state.rankings.weeklyStage = (state.rankings.weeklyStage or 0) + score + (isOne and 15 or 0)
    local ranking = PromotionService.BuildShowRanking(sim, show, {
        score = score,
        numberOne = isOne,
        groupName = group.name,
        companyName = state.name,
    })
    show.status = "done"
    show.settledAt = state.now
    show.result = {
        score = score,
        numberOne = isOne,
        stageFans = stageFans,
        members = reports,
        rank = ranking.myRank,
        ranking = ranking.board,
        total = ranking.total,
    }
    release.promo.memberReports = release.promo.memberReports or {}
    table.insert(release.promo.memberReports, show.result)
    -- 结算即时评论
    release.promo.comments = release.promo.comments or {}
    local lines = Catalogs.PickComments(song.internalClass, {
        count = isOne and 2 or 1,
        numberOne = isOne,
        sales = release.promo.sales.units,
    })
    for _, line in ipairs(lines) do
        table.insert(release.promo.comments, { text = line, at = state.now, fromShow = show.name })
    end
    local oneText = isOne and " · 一位！" or ""
    Shared.PushNotice(state, string.format("%s 结算：第 %d 名 · 分 %d，涨粉 %d%s",
        show.name, ranking.myRank or 0, score, stageFans, oneText))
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

function PromotionService.AdvancePromotion(sim, release, dt)
    local state = sim.state
    local hours = dt / Time.HOUR
    local song = state.songs[release.titleSongId]
    local group = state.groups[release.groupId]
    if not song or not group then return end

    -- 已报名：到点结算。未报名：开演后记为错过。
    for _, show in ipairs(release.promo.shows or {}) do
        local startAt = tonumber(show.startAt) or 0
        if show.status == "booked" and state.now >= startAt then
            PromotionService.SettleShow(sim, release, show)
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
    local salesDelta = ((eco.salesBase or 6.5) + (song.quality or 50) * (eco.salesQualityCoef or 0.08))
        * thickness * heat * classMul * decay * hours * ((release.promo and release.promo.salesMul) or 1)
    local revenueDelta = salesDelta * (eco.priceUnit or 7)
    release.promo.sales.units = (release.promo.sales.units or 0) + salesDelta
    release.promo.sales.revenue = (release.promo.sales.revenue or 0) + revenueDelta
    state.resources.cash = state.resources.cash + revenueDelta
    local fanGain = salesDelta * (eco.salesFanCoef or 0.18)
    state.resources.fans = state.resources.fans + fanGain * 0.7
    group.groupFans = (group.groupFans or 0) + fanGain * 0.3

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
    -- 粗略净利：收入 - 窗口天数×日薪占比（克制观感）
    local days = release.windowDays or 1
    local costEst = MathUtil.Round((payroll or 0) * days * 0.35 + (release.prepFee or 0) * 0.2)
    local net = revenue - costEst

    release.summary = {
        reason = reason or "结束",
        windowDays = days,
        sessions = sessions,
        numberOnes = numberOnes,
        stageFans = stageFans,
        sales = sales,
        revenue = revenue,
        costEst = costEst,
        net = net,
        heat = release.promo and release.promo.stage.heat or 0,
        titleSongId = release.titleSongId,
        titleSongName = song and song.title or "",
        grade = song and song.grade or "",
        kind = release.kind,
        groupId = release.groupId,
        groupName = group and group.name or "",
        members = memberLines,
        comments = comments,
        endedAt = state.now,
        publishedAt = release.publishedAt,
    }
    if group and group.currentReleaseId == release.id then
        group.currentReleaseId = nil
    end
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
    local bookedSongId = payload.songId or release.titleSongId
    if bookedSongId then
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
    if sim.state.resources.cash < show.fee then return Shared.Fail("资金不足，报名费 " .. show.fee) end

    sim.state.resources.cash = sim.state.resources.cash - show.fee
    show.status = "booked"
    show.bookedAt = sim.state.now
    show.feePaid = show.fee
    show.bookedGroupId = release.groupId
    show.bookedAlbumId = release.albumId
    show.bookedSongId = bookedSongId or release.titleSongId
    release.promo.booked = release.promo.booked or {}
    table.insert(release.promo.booked, show.id)
    Shared.PushNotice(sim.state, string.format("已报名 %s · 扣费 %s · %s 开演后出结果",
        show.name, tostring(show.fee or 0), Time.FormatHm(show.startAt)))
    print(string.format("[SHOW] booked %s fee=%s start=%s group=%s album=%s song=%s",
        tostring(show.name), tostring(show.fee), tostring(show.startAt),
        tostring(release.groupId), tostring(release.albumId), tostring(show.bookedSongId)))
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
