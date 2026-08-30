--[[
  ShowService — 回归期舞台节目表（打歌 / 电台 / 综艺）
  节目状态机：open（可报名）→ booked（已报名等待）
              → live（开演，ShowEventService 分钟级滚动随机舞台事件）→ done（已结算）
  回归期节目（release.promo.shows）与活动页节目（state.activityShows）统一走
  ShowEventService：开演即建 show.live 表，事件流可在「活动进行中」弹窗观看，
  结算时把成员完成度变化 / 现场反应折算为分数修正。
  报名规则（玩法规则 §9.2）：同时已报名未上场最多 3 档；报名收费；
  取消退 50%；临近开演（1 小时内）不可取消。
]]

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Rng = require("IdolCompany.Core.Rng")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local Shared = require("IdolCompany.Domain.Shared")

local ShowService = {}

--- 奖项殿堂：按节目累加组合生涯荣誉（结算即落盘；活动页 done 场次隔天清理，事后无法追溯）
--- 打歌：score 达一位线记金杯，达前三线记银杯；综艺/电台：按曝光公式累计收视/收听。
--- @return number|nil 曝光人次（仅综艺/电台返回）
local function AccumulateGroupTrophy(sim, group, programKey, category, score, difficulty, exposureOverride)
    if not group or not programKey then return nil end
    local tc = group.trophyCounts
    if type(tc) ~= "table" then tc = {} group.trophyCounts = tc end
    if type(tc.programs) ~= "table" then tc.programs = {} end
    local entry = type(tc.programs[programKey]) == "table" and tc.programs[programKey]
        or { shows = 0, ones = 0, podiums = 0, exposure = 0 }
    entry.shows = (entry.shows or 0) + 1
    local exposure = nil
    if category == "music_show" then
        if score >= Catalogs.SHOW_ONE_THRESHOLD then
            entry.ones = (entry.ones or 0) + 1
        elseif score >= Catalogs.SHOW_TOP3_THRESHOLD then
            entry.podiums = (entry.podiums or 0) + 1
        end
    else
        -- 曝光人次：结算处已统一计算（同口径供综艺出场费复用），传入则直接采用
        exposure = exposureOverride
        if not exposure then
            local EXPOSURE = Catalogs.EXPOSURE or {}
            local coef = category == "variety" and (EXPOSURE.viewerCoef or 600)
                or (EXPOSURE.listenerCoef or 600)
            -- 单场曝光 ≈ (分数 + 难度×3) × 系数 × 粉丝乘区（人气越旺收视/收听越高）
            exposure = MathUtil.Round((score + difficulty * 3)
                * coef * (1 + math.log(1 + (Shared.SyncCompanyFans(sim) or 0) / 20000)))
        end
        entry.exposure = (entry.exposure or 0) + exposure
    end
    tc.programs[programKey] = entry
    return exposure
end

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
                    -- 多天节目（weekdays 数组）没有 def.weekday，按实际开演日取星期
                    weekday = Time.Weekday(startAt),
                    weekdays = def.weekdays or (def.weekday and { def.weekday } or {}),
                    difficulty = def.difficulty,
                    fee = def.fee,
                    durationHours = def.durationHours or Catalogs.SHOW_LIVE_DURATION_HOURS,
                    startAt = startAt,
                    defId = def.id,
                    checks = def.checks,
                    desc = def.desc,
                    art = def.art,
                })
            end
        end
    end

    -- 2) 电台/综艺：数量 ≈ 宣传天数（最多 6 个），随机时段，固定节目池不冒名。
    --    随机走 Core/Rng 确定性种子(= release.id):同档重生成、旧档 Normalize
    --    与跨端补齐排出同一份日程,与对手榜/live 事件流的确定性口径一致。
    local extraPool = Catalogs.ExtraShowDefs() or {}
    if #extraPool > 0 and days > 0 then
        local rand = Rng.Generator(Rng.Seed(tostring(release.id)))
        local extraCount = math.min(6, math.max(1, days))
        for _ = 1, extraCount do
            local def = extraPool[math.floor(rand() * #extraPool) + 1]
            local dayTime = dayStart + math.floor(rand() * days) * Time.DAY
            local startAt = Time.AtHour(dayTime, 11 + math.floor(rand() * 9))
            -- 与已排档冲突时顺延 3 小时,最多顺延 3 轮;顺延后仍冲突或越出
            -- 宣传窗则该场放弃(旧实现只检查一轮,可能落在新的冲突档上)
            for _ = 1, 3 do
                local clash = false
                for _, s in ipairs(shows) do
                    if math.abs(s.startAt - startAt) < Time.HOUR then
                        clash = true
                        break
                    end
                end
                if not clash then break end
                startAt = startAt + 3 * Time.HOUR
            end
            if startAt > now and startAt < windowEndsAt then
                Push({
                    name = def.name,
                    category = def.category,
                    difficulty = def.difficulty,
                    fee = def.fee,
                    durationHours = def.durationHours or Catalogs.SHOW_LIVE_DURATION_HOURS,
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

--- 过期场次收尾(每 tick 轻量调用):
---   舞台(music_show):超过开演时刻即过期收尾;
---   电台/综艺:全场当天任意时刻有效,跨天后视为作废。
--- 只改状态不改列表结构,done 场次的隔天移除留待跨天重建时处理。
local function ExpireStaleShows(state)
    local now = state.now
    local todayKey = Time.DayKey(now)
    for _, show in ipairs(state.activityShows or {}) do
        if show.status == "open" then
            local isVarietyLike = show.category ~= nil and show.category ~= "music_show"
            if isVarietyLike then
                if Time.DayKey(show.startAt or now) ~= todayKey then
                    show.status = "done"
                end
            elseif now >= (show.startAt or now)
                + (show.durationHours or Catalogs.SHOW_LIVE_DURATION_HOURS) * Time.HOUR then
                show.status = "done"
            end
        end
    end
end

--- 舞台/综艺场次滚动预铺天数：为未来 N 天生成场次（舞台半小时场较多，窗口不宜过长）
local SCHEDULE_ROLL_DAYS = 3

local function DefWeekdays(def)
    return def.weekdays or (def.weekday and { def.weekday } or {})
end

--- 场次归属类型（旧档可能缺 category）
local function ResolveProgramCategory(showOrDef)
    if showOrDef.category then return showOrDef.category end
    local def = Catalogs.Program(showOrDef.programId or showOrDef.defId)
    return def and def.category or nil
end

--- 场次去重键：舞台按「节目 | 30 分钟时间桶」；电台/综艺按「节目 | 日」（全天唯一，
--- 报名即开演也不改动场次 startAt，滚动调度不会误判缺失而重建）
local function SeenKey(programId, category, startAt)
    if category ~= nil and category ~= "music_show" then
        return string.format("%s|%s|allday", tostring(programId), tostring(Time.DayKey(startAt)))
    end
    return string.format("%s|%d", tostring(programId), math.floor(startAt / 1800))
end

function ShowService.BuildActivitySchedule(sim)
    local state = sim.state
    local now = state.now
    local todayKey = Time.DayKey(now)
    local shows = EnsureActivityShows(state)

    -- 脏标记:场次预铺未来 SCHEDULE_ROLL_DAYS 天后,同一天内半小时桶推进
    -- 不会产生新场次(startAt > now 的场已全部生成),只有跨天才有新的一天
    -- 进入滚动窗口。同一天内反复调用直接复用列表,消除每 tick 全量扫描 +
    -- 排序的开销;过期 open→done 收尾由 ExpireStaleShows 每 tick 轻量负责。
    if sim._activityShowsBuildKey == todayKey then
        return shows
    end
    sim._activityShowsBuildKey = todayKey

    -- 清理:done 场次隔天移除,保持列表滚动不膨胀(先跑一次过期收尾,
    -- 保证跨天时综艺 open→done→移除一气呵成)。
    ExpireStaleShows(state)
    for i = #shows, 1, -1 do
        local show = shows[i]
        if show.status == "done" and Time.DayKey(show.startAt or now) ~= todayKey then
            table.remove(shows, i)
        end
    end

    -- 已有场次去重标记
    local seen = {}
    for _, show in ipairs(shows) do
        seen[SeenKey(show.programId, ResolveProgramCategory(show), show.startAt or now)] = true
    end

    local function Push(def, slot, startAt)
        table.insert(shows, {
            id = Id.Next("activity_show"),
            programId = def.id,
            name = def.name,
            category = def.category,
            weekdays = DefWeekdays(def),
            difficulty = def.difficulty,
            fee = def.fee,
            durationHours = def.durationHours or Catalogs.SHOW_LIVE_DURATION_HOURS,
            startAt = startAt,
            slotLabel = slot.label,
            status = "open",
            checks = def.checks,
            desc = def.desc,
            art = def.art,
            events = {},
            result = nil,
        })
    end

    -- 滚动生成：
    --   舞台(music_show)：测试用已解除 9:00–21:00 限制，全天每半小时一场（共 48 场）；
    --   电台/综艺(每日活动)：每天一场，不限时间——当天任意时刻可报名，
    --     报名即开演（startAt=当天零点，Advance 下一次推进立即进入 live）。
    --     未配置星期则默认每天开放。
    for _, def in ipairs(Catalogs.ShowsByCategory()) do
        local weekdays = DefWeekdays(def)
        local isVarietyLike = def.category ~= nil and def.category ~= "music_show"
        local everyDay = #weekdays == 0
        for offset = 0, SCHEDULE_ROLL_DAYS do
            local day = Time.DayStart(now) + offset * Time.DAY
            local wd = Time.Weekday(day)
            local openToday = everyDay
            if not openToday then
                for _, w in ipairs(weekdays) do
                    if w == wd then openToday = true break end
                end
            end
            if openToday then
                if not isVarietyLike then
                    for _, slot in ipairs(Catalogs.StageSlots()) do
                        local startAt = Time.AtHour(day, slot.hour or 19) + (tonumber(slot.minute) or 0) * 60
                        local key = SeenKey(def.id, def.category, startAt)
                        if startAt > now and not seen[key] then
                            seen[key] = true
                            Push(def, slot, startAt)
                        end
                    end
                else
                    -- 综艺/电台：当天零点起全场次有效，无固定开播时刻
                    local startAt = day
                    local key = SeenKey(def.id, def.category, startAt)
                    if not seen[key] then
                        seen[key] = true
                        Push(def, { label = "随时参加" }, startAt)
                    end
                end
            end
        end
    end

    table.sort(shows, function(a, b) return (a.startAt or 0) < (b.startAt or 0) end)
    return shows
end

--- 活动页节目表只读查询（UI 与远程会话共用）：不滚动、不重建、不补字段。
--- 场次滚动预铺只在写路径执行（读档归一化 NormalizeActivityState /
--- 推进 AdvanceActivityShows / 报名 BookActivityShow / 取消 CancelBooking），
--- 存档里的 activityShows 是唯一真源——读接口带写副作用会导致导入存档的
--- 时刻决定生成结果。旧档字段补齐见 Schema.NormalizeActivityShows。
function ShowService.GetActivitySchedule(sim)
    return EnsureActivityShows(sim.state)
end

--- 今天是否已经参加过指定综艺/电台节目（booked / live / done 均计入，取消报名释放名额）。
--- 每个综艺/电台节目每日独立限参加 1 次：同一节目参加后当天不能再报该节目，
--- 不同节目互不影响；舞台(music_show)不限次数。
--- programId 缺省时退回旧口径（任一综艺/电台命中即 true，兼容旧调用方）。
function ShowService.HasVarietyParticipationToday(sim, programId)
    local state = sim.state
    if not state then return false end
    local todayKey = Time.DayKey(state.now)
    local function occupied(show)
        if not show or show.status == "open" then return false end
        local category = show.category
        if not category then
            local def = Catalogs.Program(show.programId or show.defId)
            category = def and def.category or nil
        end
        if category == nil or category == "music_show" then return false end
        if Time.DayKey(show.startAt or state.now) ~= todayKey then return false end
        if programId then
            return (show.programId or show.defId) == programId
        end
        return true
    end
    for _, show in ipairs(state.activityShows or {}) do
        if occupied(show) then return true end
    end
    for _, release in pairs(state.releases or {}) do
        for _, show in ipairs((release.promo and release.promo.shows) or {}) do
            if occupied(show) then return true end
        end
    end
    return false
end

--- 综艺/电台每节目每日 1 次的报名校验（领域层硬校验，本地与远程命令共用）
local function AssertVarietyDailyLimit(sim, target)
    local category = target.category
    if not category then
        local def = Catalogs.Program(target.programId or target.defId)
        category = def and def.category or "variety"
    end
    if category == "music_show" then return nil end
    if ShowService.HasVarietyParticipationToday(sim, target.programId or target.defId) then
        return Shared.Fail("这个节目今天已经参加过，明天再来吧")
    end
    return nil
end

--- 报名公共校验与扣费（回归期节目与活动页节目共用）：
--- 已报名未上场名额上限检查 + 资金检查并预扣报名费。
--- @return boolean 是否通过,string|nil 失败原因
local function ChargeBooking(state, shows, fee)
    local booked = 0
    for _, show in ipairs(shows) do
        if show.status == "booked" then booked = booked + 1 end
    end
    if booked >= Catalogs.SHOW_MAX_BOOKED then return false, "已报名未上场节目已达上限" end
    fee = fee or 0
    if state.resources.cash < fee then return false, "资金不足" end
    state.resources.cash = state.resources.cash - fee
    return true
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
    local dailyLimitFail = AssertVarietyDailyLimit(sim, target)
    if dailyLimitFail then return dailyLimitFail end
    -- 参与门槛：回归组合的组合粉丝达标才可报名（与活动页节目同一量尺）
    local programDef = Catalogs.Program(target.defId or target.programId)
    local releaseGroup = release.groupId and state.groups[release.groupId] or nil
    local fanOk, _, fanErr = Shared.CheckGroupFanRequirement(sim, releaseGroup, programDef or target)
    if not fanOk then return Shared.Fail(fanErr) end
    local ok, err = ChargeBooking(state, shows, target.fee)
    if not ok then return Shared.Fail(err) end
    local fee = target.fee or 0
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
    local dailyLimitFail = AssertVarietyDailyLimit(sim, target)
    if dailyLimitFail then return dailyLimitFail end
    local group = state.groups[payload.groupId]
    if not group then return Shared.Fail("请选择参与组合") end
    -- 参与门槛：组合粉丝达标才可报名（def 经 programId 反查；查不到定义时按场次快照兜底）
    local programDef = Catalogs.Program(target.programId or target.defId)
    local fanOk, _, fanErr = Shared.CheckGroupFanRequirement(sim, group, programDef or target)
    if not fanOk then return Shared.Fail(fanErr) end
    local memberIds = payload.memberIds
    if type(memberIds) ~= "table" or #memberIds == 0 then memberIds = group.memberIds or {} end
    local valid = {}
    for _, idolId in ipairs(memberIds) do
        local idol = state.idols[idolId]
        if idol and idol.groupId == group.id then table.insert(valid, idolId) end
    end
    if #valid == 0 then return Shared.Fail("请选择参与成员") end
    -- 选曲（统一要求）：从回归专辑中选择上场曲目，digital 音源轴与表演检定都依赖它；
    -- 曲目必须属于本组合已发布的回归作品——这同时保证「组合处于回归状态」才可报名。
    local song = payload.songId and state.songs[payload.songId] or nil
    if not song then return Shared.Fail("请先选择上场曲目") end
    -- 歌曲绑定发行计划的字段是 ownerReleaseId（发行时写入），不是 releaseId
    local releaseState = song.ownerReleaseId and state.releases[song.ownerReleaseId] or nil
    if not releaseState or releaseState.state ~= "published" then
        return Shared.Fail("上场曲目必须来自已发布的回归作品")
    end
    if releaseState.groupId ~= group.id then
        return Shared.Fail("上场曲目必须属于本组合的回归作品")
    end
    -- 测试用：打歌节目原报名窗口 9:00–21:00 已解除，全天任意时刻可报名（原校验见 git 历史）；综艺/电台当天随时参加
    local bookedOk, bookedErr = ChargeBooking(state, shows, target.fee)
    if not bookedOk then return Shared.Fail(bookedErr) end
    local fee = target.fee or 0
    target.groupId = group.id
    target.memberIds = valid
    -- 落盘上场曲目与所属回归计划：结算时据此定位音源轴的作品上下文
    target.bookedSongId = song.id
    target.releaseId = releaseState.id
    target.status = "booked"
    target.feePaid = fee
    Shared.PushNotice(state, target.name .. " 已报名")
    sim:_SyncLegacyViews()
    return Shared.Ok("节目已报名", target)
end

--- 活动页节目 → 上场作品的回归上下文：优先 bookedSongId 反查所属回归计划，
--- 其次 show.releaseId 直查；找不到或不处于回归期返回 nil（调用方走兜底结算）。
function ShowService.ResolveShowRelease(state, show)
    if not state or not show then return nil end
    local song = show.bookedSongId and state.songs[show.bookedSongId] or nil
    local release = (song and song.ownerReleaseId and state.releases[song.ownerReleaseId])
        or (show.releaseId and state.releases[show.releaseId]) or nil
    if release and release.state == "published" then return release end
    return nil
end

function ShowService.AdvanceActivityShows(sim, dt)
    local state = sim.state
    -- 每 tick 轻量收尾过期场次(脏标记命中时 Build 内不再重复这段逻辑)
    ExpireStaleShows(state)
    local eventService = require("IdolCompany.Domain.ShowEventService")
    for _, show in ipairs(ShowService.BuildActivitySchedule(sim)) do
        if show.status == "booked" and state.now >= show.startAt then
            show.status = "live"
            -- live 起点 = max(场次开演时刻, 当前时刻)：打歌按排期开演；
            -- 综艺/电台「报名即开演」（startAt=当天零点）与离线补演都从当前时刻起
            -- 跑满演出时长——不再回写场次 startAt，全页共享行的时间保持稳定。
            show.liveEndsAt = math.max(show.startAt or state.now, state.now) + eventService.DURATION_SECONDS
            show.events = show.events or {}
            local participantCompletions = {}
            for _, idolId in ipairs(show.memberIds or {}) do
                local idol = state.idols[idolId]
                if idol then
                    table.insert(participantCompletions, {
                        idolId = idolId,
                        completion = Catalogs.COMPLETION.BASE,
                    })
                end
            end
            local live = eventService.Start(sim, show, participantCompletions)
            if live then
                eventService.GenerateNext(sim, show)
            end
        elseif show.status == "live" then
            eventService.Advance(sim, show)
            if state.now >= (show.liveEndsAt or state.now) then
                eventService.Finish(sim, show)
                show.status = "done"
                -- 统一结算：有作品上下文时走与回归期节目同一条评分链
                -- （三维轴合成 + 场次榜 + 涨粉 + 热搜联动，奖项殿堂在结算内落盘）
                local releaseView = ShowService.ResolveShowRelease(state, show)
                if releaseView then
                    ShowService.SettleShow(sim, releaseView, show)
                else
                    -- 兜底：无作品上下文的旧场次按最小口径收尾（隔天清理前保住殿堂数据）
                    local summary = eventService.ResultSummary(show)
                    show.result = {
                        score = Catalogs.COMPLETION.BASE,
                        fanGain = 0,
                        events = #(summary and summary.events or {}),
                        eventSummary = summary,
                    }
                    local trophyGroup = show.groupId and state.groups[show.groupId] or nil
                    if trophyGroup and not show.trophyCounted then
                        show.trophyCounted = true
                        local exposure = AccumulateGroupTrophy(sim, trophyGroup,
                            show.programId, show.category, Catalogs.COMPLETION.BASE, (show.difficulty or 0))
                        if show.category == "variety" then
                            show.result.viewers = exposure
                        elseif show.category == "radio" then
                            show.result.listeners = exposure
                        end
                    end
                end
            end
        end
    end
end

function ShowService.NormalizeActivityState(sim)
    -- 旧档字段补齐（programId/category/weekdays）归数据域 Schema 负责，再滚动铺场
    Schema.NormalizeActivityShows(sim.state)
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
        -- 综艺/电台「报名即开演」(startAt=当天零点,任何时刻都过 1 小时窗):
        -- 该场景本就无可取消窗口,给出贴合玩法的文案而非误导性的「临近开演」
        if (target.category or "music_show") ~= "music_show" then
            return Shared.Fail("综艺/电台报名后立即开演，不可取消")
        end
        if state.now >= (target.startAt or 0) - Time.HOUR then return Shared.Fail("临近开演不可取消") end
        state.resources.cash = state.resources.cash + MathUtil.Round((target.fee or 0) * 0.5)
        target.status = "open"
        target.groupId = nil
        target.memberIds = nil
        -- 报名时落盘的作品上下文一并清空,避免半取消状态的脏数据
        -- (ResolveShowRelease 会经 bookedSongId 反查回归,残留会让场次数据悬空)
        target.bookedSongId = nil
        target.releaseId = nil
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

--- 回归期节目建立 live 表：参与成员 = 组合在册成员，基础完成度与活动页口径一致
--- （Catalogs.COMPLETION.BASE）。无组合/无可参演成员时返回 false，
--- 该场演出按零事件修正直接走到期结算。
local function StartReleaseLive(sim, eventService, release, show)
    local state = sim.state
    local group = release.groupId and state.groups[release.groupId] or nil
    local participants = {}
    for _, idolId in ipairs(group and group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then
            table.insert(participants, { idolId = idolId, completion = Catalogs.COMPLETION.BASE })
        end
    end
    return eventService.Start(sim, show, participants) ~= nil
end

--- 推进所有回归期的节目状态机（SimulationFacade._Advance 每 tick 调用）
function ShowService.AdvanceShows(sim, _dt)
    ShowService.AdvanceActivityShows(sim, _dt)
    local eventService = require("IdolCompany.Domain.ShowEventService")
    local state = sim.state
    local now = state.now
    for _, release in pairs(state.releases or {}) do
        if release.state == "published" and release.promo then
            for _, show in ipairs(release.promo.shows or {}) do
                if show.status == "booked" and now >= (show.startAt or 0) then
                    -- booked → live：统一建 show.live 表，事件流可在「活动进行中」弹窗观看；
                    -- live 起点取 max(开演时刻, 当前时刻)，离线补演同样跑满时长（口径同活动页）
                    show.status = "live"
                    show.liveEndsAt = math.max(show.startAt or now, now) + eventService.DURATION_SECONDS
                    if StartReleaseLive(sim, eventService, release, show) then
                        eventService.GenerateNext(sim, show)
                    end
                elseif show.status == "live" then
                    -- 旧档兼容：存档停在 live 但没有 live 表 → 懒启动迁移；
                    -- 有成员则从当前时刻续演 10 分钟（历史事件立即补齐），无成员则到期收尾防卡死。
                    if type(show.live) ~= "table" then
                        if StartReleaseLive(sim, eventService, release, show) then
                            show.liveEndsAt = math.max((show.liveEndsAt or 0), now + eventService.DURATION_SECONDS)
                        else
                            show.liveEndsAt = now
                        end
                    end
                    eventService.Advance(sim, show)
                    if now >= (show.liveEndsAt or now) then
                        -- live → done：补齐剩余事件并结算（只执行一次）
                        eventService.Finish(sim, show)
                        ShowService.SettleShow(sim, release, show)
                        show.status = "done"
                    end
                end
            end
        end
    end
end

-- ===== 评分公式 =====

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
            sum = sum + Shared.CheckScore(idol, checks) * 100
            n = n + 1
        end
    end
    if n == 0 then return 40 end
    local score = sum / n
    -- 难度修正
    score = score - (show.difficulty or 0) * 3
    return score
end

-- ===== 场次竞争榜 =====

-- 对手阵容名池：组合名 = 前缀 + 后缀；同一场次以确定性种子生成，跨端展示一致
local STAGE_RIVAL_PREFIXES = {
    "星轨", "月潮", "蜜桃", "云端", "银河", "夏日",
    "幻影", "霓虹", "清风", "暮色", "火花", "棱镜",
}
local STAGE_RIVAL_SUFFIXES = {
    "Bloom", "Beat", "Nova", "Wave", "Stars", "Tone",
    "Squad", "Club", "Shine", "Dream",
}
local STAGE_RIVAL_COMPANIES = {
    "彩虹桥娱乐", "声浪文化", "巅峰传媒", "极夜星娱",
    "青澜艺能", "白昼星空", "光环传媒", "拾光娱乐",
}

--- 字符串 → 稳定整数种子（djb2）与线性同余伪随机统一收敛到 Core/Rng：
--- 同一场次每次生成的对手一致（可回放），实现见 Core/Rng.lua。

--- 对手基准分：随节目类别与难度浮动——难度越高、打歌场次竞争越激烈，
--- 一位线（SHOW_ONE_THRESHOLD=88）只有完成度足够高的舞台才能压住对手。
local function OpponentScoreBase(show)
    local base = (show.category or "music_show") == "music_show" and 64 or 60
    return base + (tonumber(show.difficulty or 0) or 0) * 2
end

--- 组装单场次的完整榜单（我方 + 对手），按分数降序赋名次。
--- opts.myScore   我方当场得分；缺省按基准中位插入（已报名未开演的预估位次）。
--- opts.groupName / opts.companyName 我方行显示名。
function ShowService.BuildStageBoard(sim, show, opts)
    opts = opts or {}
    local rand = Rng.Generator(Rng.Seed(tostring(show and show.id or "")
        .. "@" .. tostring(show and show.startAt or 0)))
    local opponentCount = 4 + math.floor(rand() * 3) -- 4~6 个对手
    local board = {}
    for _ = 1, opponentCount do
        local name = STAGE_RIVAL_PREFIXES[math.floor(rand() * #STAGE_RIVAL_PREFIXES) + 1]
            .. " " .. STAGE_RIVAL_SUFFIXES[math.floor(rand() * #STAGE_RIVAL_SUFFIXES) + 1]
        table.insert(board, {
            rank = 0,
            name = name,
            company = STAGE_RIVAL_COMPANIES[math.floor(rand() * #STAGE_RIVAL_COMPANIES) + 1],
            score = MathUtil.Clamp(MathUtil.Round(OpponentScoreBase(show) + rand() * 28 - 12), 20, 100),
            me = false,
        })
    end
    table.insert(board, {
        rank = 0,
        name = opts.groupName or "我方组合",
        company = opts.companyName or "",
        score = MathUtil.Clamp(MathUtil.Round(tonumber(opts.myScore) or OpponentScoreBase(show) + 2), 0, 100),
        me = true,
    })
    table.sort(board, function(a, b)
        if a.score == b.score then return tostring(a.name) < tostring(b.name) end
        return a.score > b.score
    end)
    for i, entry in ipairs(board) do entry.rank = i end
    return board
end

--- 当日节目榜（设计 §9.6「本场 vs 当日所有参赛者」）：
--- 我方今天在该节目的每一场已结算成绩各占一行（真实分），对手阵容沿用每场的
--- 确定性种子（BuildStageBoard，跨查看可复现）；NPC 组合跨场次按名字去重取当日最好成绩。
--- 行结构：{rank,name,company,score,me,showId,timeLabel,current}；
--- current = true 的行即 contextShow 本场（供 result.rank 读取）。
function ShowService.BuildDailyProgramBoard(sim, contextShow, ownerRelease)
    local state = sim.state
    if not contextShow or not contextShow.programId then return nil end
    local todayKey = Time.DayKey(state.now)

    -- 收集今天该节目所有「我方参加且已结算」的场次（活动页 + 回归期日程）
    local myShows = {}
    for _, item in ipairs(state.activityShows or {}) do
        if item.programId == contextShow.programId
            and item.groupId ~= nil
            and Time.DayKey(item.startAt or state.now) == todayKey
            and type(item.result) == "table" then
            table.insert(myShows, item)
        end
    end
    for _, release in pairs(state.releases or {}) do
        if release.promo and (ownerRelease == nil or release.id == ownerRelease.id) then
            for _, item in ipairs(release.promo.shows or {}) do
                if (item.programId or item.defId) == contextShow.programId
                    and Time.DayKey(item.startAt or state.now) == todayKey
                    and type(item.result) == "table" then
                    table.insert(myShows, item)
                end
            end
        end
    end

    local orderedRows = {}
    --- 我方行按场次独立成行（不去重）；NPC 同名组合合并为一行、保留当日最好成绩
    local function AddMyRow(entry) table.insert(orderedRows, entry) end
    local function AddNpcRow(entry)
        local key = tostring(entry.name or "")
        local existing = nil
        for _, row in ipairs(orderedRows) do
            if not row.me and row.name == key then existing = row break end
        end
        if existing then
            if (entry.score or 0) > (existing.score or 0) then
                existing.score = entry.score
                existing.company = entry.company or existing.company
            end
            return
        end
        table.insert(orderedRows, { rank = 0, name = entry.name, company = entry.company, score = entry.score })
    end

    for _, show in ipairs(myShows) do
        -- 我方组合归属：活动页场次直读 groupId；回归期场次经作品反查
        local group = nil
        local releaseView = ShowService.ResolveShowRelease(state, show)
        group = (releaseView and releaseView.groupId and state.groups[releaseView.groupId]) or nil
        if not group and show.groupId then group = state.groups[show.groupId] end
        local timeLabel = string.format("%02d:%02d 场",
            math.floor(((show.startAt or 0) % Time.DAY) / Time.HOUR),
            math.floor((((show.startAt or 0) % Time.DAY) % Time.HOUR) / 60))
        local board = ShowService.BuildStageBoard(sim, show, {
            myScore = (show.result and show.result.score) or 40,
            groupName = (group and group.name or "我方组合") .. " · " .. timeLabel,
            companyName = state.name,
        })
        for _, entry in ipairs(board) do
            if entry.me then
                AddMyRow({
                    rank = 0, score = (show.result and show.result.score) or 40,
                    name = (group and group.name or "我方组合"),
                    company = state.name, me = true,
                    showId = show.id, timeLabel = timeLabel,
                    current = show.id == contextShow.id,
                })
            else
                AddNpcRow({ name = entry.name, company = entry.company, score = entry.score })
            end
        end
    end

    table.sort(orderedRows, function(a, b)
        if a.score == b.score then return tostring(a.name) < tostring(b.name) end
        return a.score > b.score
    end)
    for i, row in ipairs(orderedRows) do row.rank = i end
    return orderedRows
end

-- ===== 结算 =====

--- live 进程折算成「现场波动分」：成员表现度平均变化为主，现场反应小幅加权。
local function LiveFluctuation(show)
    local fluctuation = 0
    if type(show.live) == "table" and type(show.live.members) == "table" then
        local memberCount, diffSum = 0, 0
        for _, member in pairs(show.live.members) do
            diffSum = diffSum
                + ((tonumber(member.completion) or 60) - (tonumber(member.baseCompletion) or 60))
            memberCount = memberCount + 1
        end
        if memberCount > 0 then
            fluctuation = fluctuation + MathUtil.Clamp((diffSum / memberCount) * 2, -14, 18)
        end
        fluctuation = fluctuation + MathUtil.Clamp((tonumber(show.live.audienceHeat) or 0) / 25, -3, 5)
    end
    return fluctuation
end

--- 组合趋势热度（在榜词条 heat 合计）→ sns 轴 0~100：
--- 对数缩放（词条越多越热收益越高但递减），完全没有词条时取中性基线 40。
local function SnsAxisScore(totalHeat)
    totalHeat = math.max(0, tonumber(totalHeat) or 0)
    if totalHeat <= 0 then return 40 end
    return MathUtil.Clamp(MathUtil.Round(38 + 18 * math.log(1 + totalHeat / 50)), 8, 100)
end

--- 三维评分合成（设计 §9.4）：按节目评分轴（ProgramScoring）加权——
---   live/performance 轴 = 成员属性检定基准 attrBase + live 事件波动（随机波动的来源）
---   digital          轴 = 上场作品在本节目主打音源榜的名次折算（PlatformRankScore）
---   sns              轴 = 组合趋势热度折算；interaction/audience 轴 = live.axisTally 累计
--- @return table axisScores 各轴得分（0~100）；number 合成总分（0~100）
function ShowService.ComposeShowScore(sim, state, release, group, show, category, attrBase)
    local program = Catalogs.Program(show.programId or show.defId)
    local scoring = Catalogs.ProgramScoring(program or { category = category })
    local liveData = type(show.live) == "table" and show.live or nil
    local axisScores = {}
    local totalWeight, weightedSum = 0, 0
    for _, axis in ipairs(scoring) do
        local axisId = tostring(axis.id or "")
        local value
        if axisId == "digital" then
            -- 音源轴：作品在本节目主打榜的名次折算；无作品上下文计 0。
            -- chartPlatform="all" → ChartRankScore 全平台按份额加权的综合口径（国民度节目）
            value = 0
            if release then
                local ChartService = require("IdolCompany.Domain.MusicChartService")
                -- chartPlatform 必须是 MusicChartService 的平台 id（stark/wave/echo）或 "all"
                local platform = (program and program.chartPlatform) or "stark"
                local timeId = (program and program.chartTime) or "realtime"
                if platform == "all" then
                    value = ChartService.ChartRankScore(sim, release.id, timeId)
                else
                    value = ChartService.PlatformRankScore(sim, release.id, platform, timeId)
                end
            end
        elseif axisId == "sns" then
            -- 趋势热度轴：组合近期在榜话题热度合计折算
            local WeiboService = require("IdolCompany.Domain.WeiboService")
            local heat = group
                and WeiboService.GroupHotHeat(sim, group.id, release and release.id or nil) or 0
            value = SnsAxisScore(heat)
        elseif axisId == "interaction" then
            local interaction = (liveData and liveData.axisTally and liveData.axisTally.interaction) or 0
            value = MathUtil.Clamp(MathUtil.Round(50 + interaction * 3.2), 0, 100)
        elseif axisId == "audience" then
            local audience = (liveData and liveData.axisTally and liveData.axisTally.audience) or 0
            value = MathUtil.Clamp(MathUtil.Round(55 + audience * 0.45), 0, 100)
        else
            -- live / performance（缺省轴）：属性检定 + live 波动即「随机波动」来源
            value = MathUtil.Clamp(MathUtil.Round(attrBase + LiveFluctuation(show)), 0, 100)
        end
        value = MathUtil.Clamp(math.floor(tonumber(value) or 0), 0, 100)
        axisScores[axisId] = value
        local weight = math.max(0, tonumber(axis.weight) or 0)
        totalWeight = totalWeight + weight
        weightedSum = weightedSum + value * weight
    end
    if totalWeight <= 0 then totalWeight = 1 end
    return axisScores, MathUtil.Clamp(MathUtil.Round(weightedSum / totalWeight), 0, 100)
end

--- 节目结算：舞台分 / 涨粉 / 热度 / 一位 / 场次名次榜 / 成员表现 / 黑粉 / 热搜 / 经验 / 通知
--- 由 AdvanceShows 在 live 到期时调用（状态置 done 后不再重复进入）
function ShowService.SettleShow(sim, release, show)
    if not release or not show then return end
    local state = sim.state
    -- 旧档兜底:published 回归理论上必有 promo,极端缺失时补齐避免结算 nil 崩
    release.promo = release.promo or {}
    local group = release.groupId and state.groups[release.groupId] or nil
    local category = show.category or "music_show"

    -- (a) 综合属性基准：成员属性×曲风占比 / checks 检定（含难度与状态惩罚、特质乘区）
    local attrBase
    if category == "music_show" then
        attrBase = MusicShowScore(state, release, group, show)
    elseif category == "radio" then
        attrBase = VarietyScore(state, group, show) * 0.9
    else
        attrBase = VarietyScore(state, group, show)
    end
    -- 三维评分合成：live/performance 属性轴（含 live 随机波动）+ digital 音源榜轴 +
    -- sns 趋势热度轴；综艺/电台另有 interaction/audience 轴，全部按节目权重加权出总分
    local axisScores, score = ShowService.ComposeShowScore(sim, state, release, group, show, category, attrBase)
    -- live 汇总快照（供结算页事件回顾渲染）
    local liveSummary = nil
    if type(show.live) == "table" then
        liveSummary = {
            events = show.live.events or {},
            audienceHeat = tonumber(show.live.audienceHeat) or 0,
            stability = tonumber(show.live.stability) or 75,
        }
    end

    -- 一位（仅打歌）
    local one = category == "music_show" and score >= Catalogs.SHOW_ONE_THRESHOLD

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
    -- 回归期涨粉累计：舞台涨粉（与 PromotionService 的销量带粉合并为 promo.fanGain）
    promo.fanGain = (promo.fanGain or 0) + fans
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

    -- 曝光人次：综艺/电台统一在此计算（同口径供奖项殿堂与综艺出场费复用）
    local reachExposure = nil
    if category ~= "music_show" then
        local EXPOSURE = Catalogs.EXPOSURE or {}
        local coef = category == "variety" and (EXPOSURE.viewerCoef or 600)
            or (EXPOSURE.listenerCoef or 600)
        reachExposure = MathUtil.Round((score + (show.difficulty or 0) * 3) * coef
            * (1 + math.log(1 + (Shared.SyncCompanyFans(sim) or 0) / 20000)))
    end
    -- 综艺出场费：收视人次变现（人气越旺出场费越高）。
    -- 报名费是固定成本：低粉丝组合上综艺净亏（花钱买曝光涨粉），高粉丝组合靠通告费赚钱
    local appearanceFee = nil
    if category == "variety" and (reachExposure or 0) > 0 then
        local feePerK = (Catalogs.EXPOSURE and Catalogs.EXPOSURE.feePerThousandViewers) or 0
        if feePerK > 0 then
            -- 福利·永久节点60：资金获取 +10%（出场费与专辑收入同口径加成）
            appearanceFee = MathUtil.Round(WelfareService.ApplyCashGain(sim, reachExposure / 1000 * feePerK))
            if appearanceFee > 0 then
                state.resources.cash = state.resources.cash + appearanceFee
            end
        end
    end

    -- 奖项殿堂：结算即累加组合生涯荣誉（幂等护栏：trophyCounted 先置位再累加，
    -- 与 AdvanceActivityShows 兜底分支同口径，重复结算不会重复计荣誉）
    local trophyViewers, trophyListeners = nil, nil
    if group and not show.trophyCounted then
        show.trophyCounted = true
        local exposure = AccumulateGroupTrophy(sim, group,
            show.defId or show.programId, category, score, (show.difficulty or 0), reachExposure)
        if category == "variety" then
            trophyViewers = exposure
        else
            trophyListeners = exposure
        end
    end

    -- 结果与通知
    -- 字段兼容说明：结算报告 UI（RankPage.OpenShowResult / OpenTodayRankings）读取
    -- numberOne/stageFans/ranking/rank/total/members；one/fanGain 为既有字段继续保留。
    show.result = {
        score = MathUtil.Round(score),
        one = one,
        numberOne = one,
        fanGain = fans,
        stageFans = fans,
        heat = heat,
        events = liveSummary and #liveSummary.events or #(show.events or {}),
        -- 三维评分轴明细（结算页「评分构成」卡片按 ProgramScoring 权重渲染）
        axisScores = axisScores,
    }
    -- 事件回顾：与活动页节目同构，RankPage「舞台事件回顾」直接渲染
    if liveSummary then show.result.eventSummary = liveSummary end
    -- 成员表现：开演期 ShowEventService 维护的成员完成度快照（结算后仍可回看）
    if type(show.live) == "table" and type(show.live.members) == "table" then
        local memberResults = {}
        for idolId, member in pairs(show.live.members) do
            table.insert(memberResults, {
                idolId = idolId,
                completion = tonumber(member.completion) or 0,
            })
        end
        show.result.members = memberResults
    end
    -- 当日节目榜（设计 §9.6）：本场 vs 今日所有参赛者——我方各场真实分各占一行，
    -- 对手按确定性种子生成、跨场次同名去重取最好成绩；榜单随每场结算全量重建。
    -- result.rank 取「本场行」的名次。
    local board = ShowService.BuildDailyProgramBoard(sim, show, release)
    if not board or #board == 0 then
        -- 兜底：缺 programId 的旧档场次退回单场对手榜
        board = ShowService.BuildStageBoard(sim, show, {
            myScore = MathUtil.Round(score),
            groupName = group and group.name or "我方组合",
            companyName = state.name,
        })
    end
    show.result.ranking = board
    show.result.total = #board
    show.result.rank = nil
    for _, entry in ipairs(board) do
        if entry.current then
            show.result.rank = entry.rank
            break
        end
    end
    if not show.result.rank then
        for _, entry in ipairs(board) do
            if entry.me then
                show.result.rank = entry.rank
                break
            end
        end
    end
    if trophyViewers then show.result.viewers = trophyViewers end
    if trophyListeners then show.result.listeners = trophyListeners end
    if appearanceFee then show.result.appearanceFee = appearanceFee end
    -- 打歌上榜奖励：music_show 按本场名次发放星光，投递到奖励信箱（前 10 名有奖）
    if category == "music_show" then
        local StarLightService = require("IdolCompany.Domain.StarLightService")
        StarLightService.RewardShowRank(sim, show.result.rank, show.name, show.id)
    end
    local oneText = one and " · 一位！" or ""
    local feeText = appearanceFee and string.format(" · 出场费 +%d", appearanceFee) or ""
    Shared.PushNotice(state, string.format("《%s》%s 完成度 %.0f%s · 涨粉 %s%s",
        release.title, show.name, score, oneText, tostring(fans), feeText))
    -- 个人热搜：本场 live 事件流的极端主角（高光/翻车）经性格热度口径投进 top30 竞争
    WeiboService.OnStagePersonalTrends(sim, show, group, release)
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
                local eventService = require("IdolCompany.Domain.ShowEventService")
                for _, show in ipairs(shows) do
                    show.events = show.events or {}
                    show.settled = show.settled or false
                    if show.status == "live" and not show.liveEndsAt then
                        -- live 表在 Advance 时懒启动迁移；这里只对齐结算终点
                        show.liveEndsAt = (show.startAt or state.now) + eventService.DURATION_SECONDS
                    end
                end
            end
        end
    end
end

return ShowService
