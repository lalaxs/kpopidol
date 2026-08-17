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

function PromotionService.GenerateShowSchedule(sim, release)
    local state = sim.state
    local shows = {}
    local startAt = state.now
    local endAt = startAt + release.windowDays * Time.DAY
    release.windowEndsAt = endAt

    -- 打歌：窗内每个匹配真实星期 1 次
    local cursor = Time.DayStart(startAt)
    while cursor < endAt do
        local wd = Time.Weekday(cursor)
        for _, program in ipairs(Catalogs.MUSIC_SHOWS) do
            if program.weekday == wd then
                local hour = 14 + math.random(0, 3)
                local minute = math.random(0, 1) * 30
                local showStart = cursor + hour * Time.HOUR + minute * 60
                if showStart >= startAt and showStart < endAt then
                    table.insert(shows, {
                        id = Id.Next("show"),
                        releaseId = release.id,
                        category = "music_show",
                        programId = program.id,
                        name = program.name,
                        startAt = showStart,
                        difficulty = program.difficulty,
                        fee = program.fee,
                        fans = program.fans,
                        reputation = program.reputation,
                        status = "open",
                    })
                end
            end
        end
        cursor = cursor + Time.DAY
    end

    -- 电台/综艺：按窗口天数 ceil(days*0.8)，至少 1，不超池
    local radioPool, varietyPool = Catalogs.RADIO_SHOWS, Catalogs.VARIETY_SHOWS
    local extraCount = math.max(1, math.min(#radioPool + #varietyPool, math.ceil(release.windowDays * 0.8)))
    local usedRadio, usedVariety = {}, {}
    for i = 1, extraCount do
        local useRadio = (i % 2 == 1 and #usedRadio < #radioPool) or #usedVariety >= #varietyPool
        local pool = useRadio and radioPool or varietyPool
        local used = useRadio and usedRadio or usedVariety
        local program
        for _, p in ipairs(pool) do
            if not used[p.id] then program = p break end
        end
        if not program then program = pool[((i - 1) % #pool) + 1] end
        used[program.id] = true
        local offset = math.floor((endAt - startAt) * (i / (extraCount + 1)))
        local showStart = startAt + offset + math.random(30, 90) * 60
        if showStart >= endAt then showStart = endAt - 3600 end
        table.insert(shows, {
            id = Id.Next("show"),
            releaseId = release.id,
            category = useRadio and "radio" or "variety",
            programId = program.id,
            name = program.name,
            startAt = showStart,
            difficulty = program.difficulty or 5,
            fee = program.fee,
            fans = useRadio and 0.55 or 0.75,
            reputation = useRadio and 0 or 1,
            status = "open",
        })
    end

    table.sort(shows, function(a, b) return a.startAt < b.startAt end)
    return shows
end

function PromotionService.SettleShow(sim, release, show)
    local state = sim.state
    local song = state.songs[release.titleSongId]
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
    local score = (avgComp * 0.55 + prepAvg * 0.2 + fit * 0.15 + 8 + rand - (show.difficulty or 10) * 0.12) * (classFx.stage or 1)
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
    show.status = "done"
    show.result = {
        score = score,
        numberOne = isOne,
        stageFans = stageFans,
        members = reports,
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
    Shared.PushNotice(state, string.format("%s 结算：分 %d，涨粉 %d%s", show.name, score, stageFans, oneText))
end

function PromotionService.AdvancePromotion(sim, release, dt)
    local state = sim.state
    local hours = dt / Time.HOUR
    local song = state.songs[release.titleSongId]
    local group = state.groups[release.groupId]
    if not song or not group then return end

    -- 到点结算通告
    for _, show in ipairs(release.promo.shows or {}) do
        if show.status == "booked" and state.now >= show.startAt then
            PromotionService.SettleShow(sim, release, show)
        elseif show.status == "open" and state.now >= show.startAt then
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
        * thickness * heat * classMul * decay * hours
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
    -- 曲目保持占用
    Shared.PushNotice(state, string.format("宣发窗口结束《%s》：销量 %s · 收入 %s · 净利 %s · 打歌 %d · 一位 %d",
        release.title,
        tostring(sales),
        tostring(revenue),
        tostring(net),
        sessions,
        numberOnes))
end

function PromotionService.BookShow(sim, payload)
    payload = payload or {}
    local release = sim.state.releases[payload.releaseId]
    if not release or release.state ~= "published" or not release.promo then
        return Shared.Fail("没有进行中的已公开发行物")
    end
    local show
    for _, item in ipairs(release.promo.shows) do
        if item.id == payload.showId then show = item break end
    end
    if not show then return Shared.Fail("节目不存在") end
    if show.status ~= "open" then return Shared.Fail("该节目不可报名") end
    if sim.state.now >= show.startAt then return Shared.Fail("已过上场时间") end

    local bookedCount = 0
    for _, item in ipairs(release.promo.shows) do
        if item.status == "booked" then bookedCount = bookedCount + 1 end
    end
    if bookedCount >= 3 then return Shared.Fail("同时已报名未上场最多 3 条") end
    if sim.state.resources.cash < show.fee then return Shared.Fail("资金不足，报名费 " .. show.fee) end

    sim.state.resources.cash = sim.state.resources.cash - show.fee
    show.status = "booked"
    show.bookedAt = sim.state.now
    show.feePaid = show.fee
    show.cancelableUntil = show.startAt - Time.HOUR
    table.insert(release.promo.booked, show.id)
    Shared.PushNotice(sim.state, "已报名：" .. show.name .. "（" .. Time.FormatClock(show.startAt) .. "）")
    sim:_SyncLegacyViews()
    return Shared.Ok("报名成功", show)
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
    if sim.state.now >= (show.cancelableUntil or show.startAt) then
        return Shared.Fail("临近上场（开场前 1 小时）不可取消")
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
    if release.state ~= "published" then return Shared.Fail("不在宣发窗口中") end
    PromotionService.EndRelease(sim, release, "提前结束")
    sim:_SyncLegacyViews()
    return Shared.Ok("宣发窗口已结束", release.summary)
end

return PromotionService
