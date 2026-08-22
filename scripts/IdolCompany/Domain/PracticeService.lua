--[[
  PracticeService — 练习/休息/老师/扩建/日程推进
]]

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")
local ConditionService = require("IdolCompany.Domain.ConditionService")

local PracticeService = {}

-- 训练收益随机波动：±10%，每次训练结算在区间内浮动（预估显示对应区间）
local GAIN_VARIANCE = 0.10

local function GainRoll()
    return 1 + (math.random() * 2 - 1) * GAIN_VARIANCE
end

local CLASSROOM_TARGETS = {
    looks = true,
    eq = true,
    iq = true,
    creative = true,
}

local PRACTICE_SKILL_TARGETS = {
    vocal = true,
    dance = true,
    stage = true,
    rap = true,
    prep_vocal = true,
    prep_dance = true,
}

local function CollectPreparingReleases(state, idolIds)
    local seen, list = {}, {}
    local function considerGroup(group)
        if not group then return end
        local rid = group.currentReleaseId
        local release = rid and state.releases[rid] or nil
        if release and release.state == "preparing" and not seen[release.id] then
            seen[release.id] = true
            table.insert(list, { group = group, release = release })
        end
    end
    for _, idolId in ipairs(idolIds or {}) do
        local idol = state.idols[idolId]
        if idol and idol.groupId then
            considerGroup(state.groups[idol.groupId])
        end
    end
    return list
end

function PracticeService.GetPreparingReleasesForIdols(state, idolIds)
    return CollectPreparingReleases(state, idolIds)
end

function PracticeService.NormalizeRoomOccupancy(state)
    if not state then return end
    state.flags = state.flags or {}
    if state.flags.roomOccupancyNormalized then return end
    state.flags.roomOccupancyNormalized = true
    local occupied = {}
    for _, schedule in ipairs(state.schedules or {}) do
        if schedule.kind == "practice" or schedule.kind == "rest" then
            local roomId = schedule.roomId
            if roomId then
                for _, idolId in ipairs(schedule.idolIds or {}) do
                    occupied[idolId] = roomId
                end
            end
        end
    end
    for _, idol in pairs(state.idols or {}) do
        if occupied[idol.id] then
            idol.roomId = occupied[idol.id]
        elseif idol.status ~= "training" and (idol.roomId == "classroom" or (type(idol.roomId) == "string" and idol.roomId:find("^practice_"))) then
            idol.roomId = "office"
        end
    end
end

local function ResolveTrainingRoom(state, roomId)
    roomId = roomId or "practice_1"
    local RoomService = require("IdolCompany.Domain.RoomService")
    local capacity = RoomService.GetRoomCapacity(state, roomId)
    if roomId == "classroom" then
        return { id = "classroom", capacity = capacity, kind = "classroom" }
    end
    if roomId == "studio" then
        return { id = "studio", capacity = capacity, kind = "studio" }
    end
    if roomId == "lounge" then
        return { id = "lounge", capacity = capacity, kind = "lounge" }
    end
    local rooms = state.rooms and state.rooms.practice and state.rooms.practice.rooms or {}
    for _, room in ipairs(rooms) do
        if room.id == roomId then
            return {
                id = room.id,
                capacity = capacity,
                kind = "practice",
                teacherId = room.teacherId,
            }
        end
    end
    return nil
end

function PracticeService.GetActiveRoomSchedule(state, roomId)
    if not state or not roomId then return nil end
    local now = state.now or 0
    local best = nil
    for _, schedule in ipairs(state.schedules or {}) do
        if schedule.roomId == roomId
            and schedule.kind == "practice"
            and (tonumber(schedule.endsAt) or 0) > now then
            if not best or (tonumber(schedule.startedAt) or 0) > (tonumber(best.startedAt) or 0) then
                best = schedule
            end
        end
    end
    return best
end

local function StudioZoneOf(idol)
    if type(idol) ~= "table" then return "record" end
    if idol.studioZone == "mv" then return "mv" end
    return "record"
end

-- 占用查询：studioZone 仅在 roomId == "studio" 时生效；不传表示不过滤（整间制作室）
function PracticeService.GetRoomOccupants(state, roomId, studioZone)
    local list = {}
    if not state or not roomId then return list end
    for _, idol in pairs(state.idols or {}) do
        if idol.roomId == roomId then
            if roomId ~= "studio" or studioZone == nil or StudioZoneOf(idol) == studioZone then
                table.insert(list, idol)
            end
        end
    end
    table.sort(list, function(a, b)
        return tostring(a.name or a.id) < tostring(b.name or b.id)
    end)
    return list
end

function PracticeService.GetRoomOccupantIds(state, roomId, studioZone)
    local ids = {}
    for _, idol in ipairs(PracticeService.GetRoomOccupants(state, roomId, studioZone)) do
        table.insert(ids, idol.id)
    end
    return ids
end

-- 安排进入房间是玩家显式派遣：打断该成员的休息（从休息日程移除并清状态）
local function InterruptRest(state, idolId)
    local idol = state.idols and state.idols[idolId]
    if not idol or idol.status ~= "resting" then return end
    idol.status = "idle"
    local schedules = state.schedules or {}
    for i = #schedules, 1, -1 do
        local schedule = schedules[i]
        if schedule.kind == "rest" then
            local ids = schedule.idolIds or {}
            for j = #ids, 1, -1 do
                if ids[j] == idolId then table.remove(ids, j) end
            end
            if #ids == 0 then
                table.remove(schedules, i)
            end
        end
    end
end

function PracticeService.PlaceMembersInRoom(sim, payload)
    payload = payload or {}
    local room = ResolveTrainingRoom(sim.state, payload.roomId or "practice_1")
    if not room then return Shared.Fail("房间不存在") end
    if PracticeService.GetActiveRoomSchedule(sim.state, room.id) then
        return Shared.Fail("该房间正在训练，请结束后再调整人员")
    end

    local idolIds = payload.idolIds
    local groupId = payload.groupId
    -- 制作室（录音棚/摄影棚）仅支持整团进入，不允许散挑成员
    if room.kind == "studio" and not groupId then
        return Shared.Fail("制作室仅支持整团进入，请先选择组合")
    end
    if groupId and sim.state.groups[groupId] then
        idolIds = MathUtil.DeepCopy(sim.state.groups[groupId].memberIds)
    end
    if type(idolIds) ~= "table" then return Shared.Fail("请选择成员") end
    if #idolIds > (room.capacity or 6) then
        return Shared.Fail(string.format("该房间最多 %d 人", room.capacity or 6))
    end

    -- 忙碌占用互斥：成员正在进行录音/MV（已安排事情）时，不可跨棚或移出制作室。
    -- 仅放置（未安排事情）不算占用，可自由调整所在棚。
    local zone = room.kind == "studio" and (payload.studioZone == "mv" and "mv" or "record") or nil
    for _, idolId in ipairs(idolIds) do
        local idol = sim.state.idols[idolId]
        if idol and idol.studioBusyUntil and idol.studioBusyUntil > (sim.state.now or 0) then
            local sameSpot = idol.roomId == room.id
                and (room.kind ~= "studio" or (idol.studioZone or "record") == zone)
            if not sameSpot then
                return Shared.Fail((idol.name or "成员") .. "正在" .. (idol.studioBusyLabel or "制作室工作")
                    .. "，请等待完成后再安排")
            end
        end
    end

    local wanted = {}
    for _, idolId in ipairs(idolIds) do
        local idol = sim.state.idols[idolId]
        if not idol then return Shared.Fail("成员不存在") end
        if idol.status == "training" and idol.roomId ~= room.id then
            return Shared.Fail((idol.name or "成员") .. " 正在其他房间训练")
        end
        -- 显式派遣可打断休息；仍在训练中（同房间外）才拦截
        InterruptRest(sim.state, idolId)
        wanted[idolId] = true
    end

    for _, idol in pairs(sim.state.idols or {}) do
        if idol.roomId == room.id and not wanted[idol.id] then
            idol.roomId = "office"
            idol.studioZone = nil
            if idol.status == "training" then idol.status = "idle" end
        end
    end
    for _, idolId in ipairs(idolIds) do
        local idol = sim.state.idols[idolId]
        if idol then
            idol.roomId = room.id
            idol.studioZone = zone
            if idol.status == "training" then idol.status = "idle" end
        end
    end

    local verb = room.kind == "classroom" and "教学室" or "练习室"
    Shared.PushNotice(sim.state, string.format("已安排 %d 人进入%s", #idolIds, verb))
    print(string.format("[ROOM] 放入成员 room=%s people=%d", room.id, #idolIds))
    sim:_SyncLegacyViews()
    return Shared.Ok("成员已放入", { roomId = room.id, idolIds = idolIds })
end

local function MatchingTeacherMul(state, room, target)
    local best = 1
    local function consider(teacher)
        if not teacher then return end
        if teacher.subject == target.stat or teacher.subject == target.id then
            local mul = 1 + (tonumber(teacher.level) or 1) * 0.15
            if mul > best then best = mul end
        end
    end
    if room.kind == "classroom" then
        for _, teacher in pairs(state.teachers or {}) do
            consider(teacher)
        end
        return best
    end
    if room.teacherId then
        consider(state.teachers and state.teachers[room.teacherId])
    end
    return best
end

local function EstimateIdolGain(idol, intensity, teacherMul)
    intensity = intensity or Catalogs.INTENSITY.normal
    teacherMul = tonumber(teacherMul) or 1
    local mood = idol and idol.condition and tonumber(idol.condition.mood) or 80
    local iq = idol and idol.stats and tonumber(idol.stats.iq) or 50
    -- 心情越高效率越高（统一心情因子）
    return intensity.gain * (ConditionService.MoodEfficiency(mood) + iq / 500) * 1.1 * teacherMul
end

local function EstimateCostMul(idol)
    return Shared.HasTrait(idol and idol.traits, "fragile") and 1.3 or 1
end

function PracticeService.EstimateSession(state, payload)
    payload = payload or {}
    local hours = tonumber(payload.hours) or 2
    local intensity = Catalogs.INTENSITY[payload.intensity or "normal"] or Catalogs.INTENSITY.normal
    local target = Catalogs.PRACTICE_TARGETS[payload.target or "vocal"] or Catalogs.PRACTICE_TARGETS.vocal
    local room = ResolveTrainingRoom(state, payload.roomId or "practice_1")
    local teacherMul = room and MatchingTeacherMul(state, room, target) or 1
    -- 房间等级收益倍率：练习室/教学室共享 gainMul，其他房间为 1
    local RoomService = require("IdolCompany.Domain.RoomService")
    local roomMul = room and RoomService.GetRoomGainMul(state, room.id) or 1
    local idolIds = payload.idolIds
    if (not idolIds or #idolIds == 0) and room then
        idolIds = PracticeService.GetRoomOccupantIds(state, room.id)
    end
    local minGain, maxGain
    local minStamina, maxStamina
    local minMood, maxMood
    local moodEffSum, moodEffCount = 0, 0
    for _, idolId in ipairs(idolIds or {}) do
        local idol = state and state.idols and state.idols[idolId]
        -- 心情效率：预估与结算一致，按成员当前心情计算
        local moodEff = ConditionService.MoodEfficiency(idol and idol.condition and idol.condition.mood or 80)
        moodEffSum = moodEffSum + moodEff
        moodEffCount = moodEffCount + 1
        -- 属性收益按当前心情 + IQ 计算，并带 ±10% 随机波动区间
        local gainBase = EstimateIdolGain(idol, intensity, teacherMul) * hours * roomMul
        local gainLo = gainBase * (1 - GAIN_VARIANCE)
        local gainHi = gainBase * (1 + GAIN_VARIANCE)
        local costMul = EstimateCostMul(idol)
        local stamina = intensity.stamina * 5 * hours * costMul
        local mood = intensity.stamina * 2 * hours * costMul
        minGain = minGain and math.min(minGain, gainLo) or gainLo
        maxGain = maxGain and math.max(maxGain, gainHi) or gainHi
        minStamina = minStamina and math.min(minStamina, stamina) or stamina
        maxStamina = maxStamina and math.max(maxStamina, stamina) or stamina
        minMood = minMood and math.min(minMood, mood) or mood
        maxMood = maxMood and math.max(maxMood, mood) or mood
    end
    if not minGain then
        local gainBase = EstimateIdolGain(nil, intensity, teacherMul) * hours * roomMul
        local stamina = intensity.stamina * 5 * hours
        local mood = intensity.stamina * 2 * hours
        minGain, maxGain = gainBase * (1 - GAIN_VARIANCE), gainBase * (1 + GAIN_VARIANCE)
        minStamina, maxStamina = stamina, stamina
        minMood, maxMood = mood, mood
    end
    local prepMin, prepMax
    if target.kind == "prep" then
        prepMin = minGain * 1.8
        prepMax = maxGain * 1.8
    end
    return {
        hours = hours,
        intensity = intensity,
        target = target,
        teacherMul = teacherMul,
        roomMul = roomMul,
        gainMin = minGain,
        gainMax = maxGain,
        staminaMin = minStamina,
        staminaMax = maxStamina,
        moodMin = minMood,
        moodMax = maxMood,
        prepMin = prepMin,
        prepMax = prepMax,
        moodEfficiency = moodEffCount > 0 and (moodEffSum / moodEffCount) or 1,
    }
end

function PracticeService.StartPractice(sim, payload)
    payload = payload or {}
    local hours = tonumber(payload.hours) or 2
    local room = ResolveTrainingRoom(sim.state, payload.roomId or "practice_1")
    if not room then return Shared.Fail("房间不存在") end
    -- 可训练时长随房间等级提升（练习室/教学室按各自等级解锁更长时长）
    local RoomService = require("IdolCompany.Domain.RoomService")
    if not RoomService.IsHourAllowed(sim.state, room.id, hours) then
        return Shared.Fail(string.format("该房间暂不支持 %d 小时训练，升级房间可解锁更长时长", hours))
    end
    local intensity = Catalogs.INTENSITY[payload.intensity or "normal"]
    if not intensity then return Shared.Fail("未知强度") end
    local target = Catalogs.PRACTICE_TARGETS[payload.target or "vocal"]
    if not target then return Shared.Fail("未知练习目标") end

    if room.kind == "classroom" and not CLASSROOM_TARGETS[target.id] then
        return Shared.Fail("教学室只支持文化/造型/情商/创作课")
    end
    if room.kind == "practice" and not PRACTICE_SKILL_TARGETS[target.id] then
        return Shared.Fail("练习室只支持唱/舞/台/说唱")
    end

    local idolIds = PracticeService.GetRoomOccupantIds(sim.state, room.id)
    local groupId = payload.groupId
    if type(idolIds) ~= "table" or #idolIds == 0 then
        return Shared.Fail("请先安排成员进入房间")
    end
    if PracticeService.GetActiveRoomSchedule(sim.state, room.id) then
        return Shared.Fail("该房间正在训练，请结束后再安排")
    end
    do
        local ActivityService = require("IdolCompany.Domain.ActivityService")
        local startAt = sim.state.now
        local endsAt = startAt + hours * Time.HOUR
        for _, idolId in ipairs(idolIds) do
            local reason = ActivityService.BusyReason(sim.state, idolId, startAt, endsAt)
            if reason then return Shared.Fail(reason) end
        end
    end

    local releaseId = nil
    if target.kind == "prep" then
        local preparing = CollectPreparingReleases(sim.state, idolIds)
        if #preparing == 0 then
            return Shared.Fail("当前成员没有进行中的专辑筹备")
        end
        if payload.releaseId then
            for _, item in ipairs(preparing) do
                if item.release.id == payload.releaseId then
                    releaseId = item.release.id
                    groupId = item.group.id
                    break
                end
            end
            if not releaseId then return Shared.Fail("该专辑不在筹备中") end
        else
            releaseId = preparing[1].release.id
            groupId = preparing[1].group.id
        end
    end

    local teacherMul = MatchingTeacherMul(sim.state, room, target)
    local roomId = room.id
    local isLesson = room.kind == "classroom"

    local schedule = {
        id = Id.Next("schedule"),
        kind = "practice",
        idolIds = idolIds,
        roomId = roomId,
        target = target.id,
        intensity = intensity.id,
        startedAt = sim.state.now,
        endsAt = sim.state.now + hours * Time.HOUR,
        releaseId = releaseId,
        teacherMul = teacherMul,
        groupId = groupId,
        lesson = isLesson,
        prep = target.kind == "prep",
    }
    table.insert(sim.state.schedules, schedule)
    for _, idolId in ipairs(idolIds) do
        local idol = sim.state.idols[idolId]
        if idol then
            idol.status = "training"
            idol.roomId = schedule.roomId
        end
    end
    local verb = isLesson and "上课" or "练习"
    Shared.PushNotice(sim.state, string.format("已安排%s：%s · %s · %d 小时 · %d 人%s",
        verb, target.label, intensity.label, hours, #idolIds, teacherMul > 1 and " · 有老师加成" or ""))
    print(string.format("[ROOM] 开始%s room=%s target=%s hours=%d people=%d teacherMul=%.2f",
        verb, roomId, target.id, hours, #idolIds, teacherMul))
    sim:_SyncLegacyViews()
    return Shared.Ok(verb .. "已开始", schedule)
end

function PracticeService.StartRest(sim, payload)
    payload = payload or {}
    local hours = tonumber(payload.hours) or 2
    -- 可休息时长随休息室等级提升
    local RoomService = require("IdolCompany.Domain.RoomService")
    if not RoomService.IsHourAllowed(sim.state, "lounge", hours) then
        return Shared.Fail(string.format("休息室暂不支持 %d 小时休息，升级休息室可解锁更长时长", hours))
    end
    local idolIds = payload.idolIds
    if payload.groupId and sim.state.groups[payload.groupId] then
        idolIds = MathUtil.DeepCopy(sim.state.groups[payload.groupId].memberIds)
    end
    if type(idolIds) ~= "table" or #idolIds == 0 then
        -- 默认全体
        idolIds = {}
        for _, idol in pairs(sim.state.idols) do table.insert(idolIds, idol.id) end
    end
    if #idolIds == 0 then return Shared.Fail("没有可休息的成员") end
    do
        local ActivityService = require("IdolCompany.Domain.ActivityService")
        local startAt = sim.state.now
        local endsAt = startAt + hours * Time.HOUR
        for _, idolId in ipairs(idolIds) do
            local reason = ActivityService.BusyReason(sim.state, idolId, startAt, endsAt)
            if reason then return Shared.Fail(reason) end
        end
    end

    local schedule = {
        id = Id.Next("schedule"),
        kind = "rest",
        idolIds = idolIds,
        roomId = payload.roomId or "lounge",
        startedAt = sim.state.now,
        endsAt = sim.state.now + hours * Time.HOUR,
    }
    table.insert(sim.state.schedules, schedule)
    for _, idolId in ipairs(idolIds) do
        local idol = sim.state.idols[idolId]
        if idol then
            idol.status = "resting"
            idol.roomId = "lounge"
        end
    end
    Shared.PushNotice(sim.state, string.format("已安排休息 %d 小时 · %d 人", hours, #idolIds))
    sim:_SyncLegacyViews()
    return Shared.Ok("休息已开始", schedule)
end

local function ReleaseIdolFromSchedule(idol, _schedule)
    if not idol then return end
    if idol.status == "training" or idol.status == "resting" or idol.status == "promoting" then
        idol.status = "idle"
    end
    -- 训练/上课结束后人留在当前房间，等待下一次设定目标
end

function PracticeService.CancelSchedule(sim, payload)
    payload = payload or {}
    local scheduleId = payload.scheduleId
    local remain = {}
    local cancelled = false
    for _, schedule in ipairs(sim.state.schedules or {}) do
        if schedule.id == scheduleId then
            cancelled = true
            for _, idolId in ipairs(schedule.idolIds or {}) do
                ReleaseIdolFromSchedule(sim.state.idols[idolId], schedule)
            end
        else
            table.insert(remain, schedule)
        end
    end
    if not cancelled then return Shared.Fail("日程不存在") end
    sim.state.schedules = remain
    Shared.PushNotice(sim.state, "已取消日程")
    sim:_SyncLegacyViews()
    return Shared.Ok("已取消日程")
end

function PracticeService.ExpandPracticeRoom(sim, payload)
    local rooms = sim.state.rooms and sim.state.rooms.practice and sim.state.rooms.practice.rooms
    if type(rooms) ~= "table" then
        sim.state.rooms = sim.state.rooms or {}
        sim.state.rooms.practice = { rooms = { { id = "practice_1", capacity = 6, teacherId = nil } } }
        rooms = sim.state.rooms.practice.rooms
    end
    -- 练习室间数上限随公司等级提升
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    local roomCap = CompanyGrowthService.PracticeRoomCap(CompanyGrowthService.NormalizeState(sim).level)
    if #rooms >= roomCap then
        if roomCap == 1 then
            return Shared.Fail("练习室最多 1 间，公司 Lv.2 解锁第 2 间")
        elseif roomCap == 2 then
            return Shared.Fail("练习室最多 2 间，公司 Lv.6 解锁第 3 间")
        elseif roomCap == 3 then
            return Shared.Fail("练习室最多 3 间，公司 Lv.14 解锁第 4 间")
        end
        return Shared.Fail("练习室最多 4 间，已达上限")
    end
    local fee = 50000 + 25000 * (#rooms)
    if sim.state.resources.cash < fee then return Shared.Fail("资金不足，扩建费 " .. tostring(fee)) end
    sim.state.resources.cash = sim.state.resources.cash - fee
    local RoomService = require("IdolCompany.Domain.RoomService")
    local room = {
        id = "practice_" .. tostring(#rooms + 1),
        capacity = RoomService.GetRoomCapacity(sim.state, "practice"),
        teacherId = nil,
    }
    table.insert(rooms, room)
    Shared.PushNotice(sim.state, "扩建练习室成功：" .. room.id .. " · -" .. tostring(fee))
    sim:_SyncLegacyViews()
    return Shared.Ok("已扩建", room)
end

function PracticeService.HireTeacher(sim, payload)
    payload = payload or {}
    local subject = payload.subject or "vocal"
    local def = Catalogs.TEACHERS[subject]
    if not def then return Shared.Fail("未知科目") end
    if sim.state.resources.cash < def.signingFee then
        return Shared.Fail("资金不足，签约费 " .. tostring(def.signingFee))
    end
    sim.state.resources.cash = sim.state.resources.cash - def.signingFee
    local teacher = {
        id = Id.Next("teacher"),
        name = (Catalogs.LAST_NAMES[math.random(1, #Catalogs.LAST_NAMES)] or "林") .. def.label,
        subject = subject,
        level = payload.level or 1,
        dailySalary = def.dailySalary,
        signingFee = def.signingFee,
        practiceRoomId = nil,
    }
    sim.state.teachers[teacher.id] = teacher
    Shared.PushNotice(sim.state, "雇佣老师：" .. teacher.name .. " · " .. def.label)
    sim:_SyncLegacyViews()
    return Shared.Ok("已雇佣", teacher)
end

function PracticeService.AssignTeacher(sim, payload)
    payload = payload or {}
    local teacher = sim.state.teachers[payload.teacherId]
    if not teacher then return Shared.Fail("老师不存在") end
    local roomId = payload.practiceRoomId or payload.roomId
    if not roomId then return Shared.Fail("请指定练习室") end
    local rooms = sim.state.rooms and sim.state.rooms.practice and sim.state.rooms.practice.rooms or {}
    local room
    for _, r in ipairs(rooms) do
        if r.id == roomId then room = r break end
    end
    if not room then return Shared.Fail("练习室不存在") end
    -- 每室 1 名老师
    if room.teacherId and room.teacherId ~= teacher.id then
        local old = sim.state.teachers[room.teacherId]
        if old then old.practiceRoomId = nil end
    end
    -- 清掉该老师原房间
    if teacher.practiceRoomId then
        for _, r in ipairs(rooms) do
            if r.id == teacher.practiceRoomId then r.teacherId = nil end
        end
    end
    room.teacherId = teacher.id
    teacher.practiceRoomId = room.id
    Shared.PushNotice(sim.state, teacher.name .. " 已分配到 " .. room.id)
    sim:_SyncLegacyViews()
    return Shared.Ok("已分配", teacher)
end

function PracticeService.AdvanceSchedules(sim, dt)
    local state = sim.state
    local hours = dt / Time.HOUR
    local RoomService = require("IdolCompany.Domain.RoomService")
    local loungeMul = RoomService.GetLoungeRecoverMul(state)
    local remain = {}
    for _, schedule in ipairs(state.schedules) do
        if schedule.kind == "activity" then
            table.insert(remain, schedule)
        elseif schedule.kind == "practice" and schedule.endsAt > state.now - dt then
            local intensity = Catalogs.INTENSITY[schedule.intensity] or Catalogs.INTENSITY.normal
            local target = Catalogs.PRACTICE_TARGETS[schedule.target] or Catalogs.PRACTICE_TARGETS.vocal
            local release = schedule.releaseId and state.releases[schedule.releaseId] or nil
            local teacherMul = tonumber(schedule.teacherMul) or 1
            local roomMul = RoomService.GetRoomGainMul(state, schedule.roomId)
            for _, idolId in ipairs(schedule.idolIds or {}) do
                local idol = state.idols[idolId]
                if idol and not (idol.condition.injuryUntil and state.now < idol.condition.injuryUntil) then
                    local gain = intensity.gain * (ConditionService.MoodEfficiency(idol.condition.mood) + idol.stats.iq / 500) * 1.1 * teacherMul * roomMul * GainRoll()
                    idol.stats[target.stat] = MathUtil.Clamp((idol.stats[target.stat] or 50) + gain * hours, 1, 99)
                    if schedule.prep and release and release.state == "preparing" and target.prep then
                        release.prep[target.prep] = MathUtil.Clamp((release.prep[target.prep] or 0) + gain * 1.8 * hours, 0, 100)
                    end
                    local fragileMul = Shared.HasTrait(idol.traits, "fragile") and 1.3 or 1
                    idol.condition.stamina = MathUtil.Clamp(idol.condition.stamina - intensity.stamina * 5 * hours * fragileMul, 0, 100)
                    idol.condition.mood = MathUtil.Clamp(idol.condition.mood - intensity.stamina * 2 * hours * fragileMul, 0, 100)
                    idol.status = "training"
                    idol.roomId = schedule.roomId or "practice_1"
                    -- 设计规则：体力耗尽不强制中断（健康流失由 ConditionService 结算惩罚）
                end
            end
        elseif schedule.kind == "rest" then
            for _, idolId in ipairs(schedule.idolIds or {}) do
                local idol = state.idols[idolId]
                if idol then
                    idol.condition.stamina = MathUtil.Clamp(idol.condition.stamina + 10 * hours * loungeMul, 0, 100)
                    idol.condition.mood = MathUtil.Clamp(idol.condition.mood + 6 * hours * loungeMul, 0, 100)
                    idol.condition.health = MathUtil.Clamp(idol.condition.health + 2 * hours * loungeMul, 0, 100)
                    idol.status = "resting"
                    idol.roomId = "lounge"
                end
            end
        end
        if schedule.endsAt > state.now then
            table.insert(remain, schedule)
        else
            for _, idolId in ipairs(schedule.idolIds or {}) do
                ReleaseIdolFromSchedule(state.idols[idolId], schedule)
            end
        end
    end
    state.schedules = remain
end

--- 调试：立即完成所有进行中的练习/休息日程（按剩余时长一次性结算收益并释放成员）。
function PracticeService.SkipActiveSchedules(sim)
    local state = sim.state
    local now = state.now
    local completed = 0
    local remain = {}
    local RoomService = require("IdolCompany.Domain.RoomService")
    local loungeMul = RoomService.GetLoungeRecoverMul(state)
    for _, schedule in ipairs(state.schedules or {}) do
        local endsAt = tonumber(schedule.endsAt) or now
        if (schedule.kind == "practice" or schedule.kind == "rest") and endsAt > now then
            local hours = math.max(0, (endsAt - now) / Time.HOUR)
            if schedule.kind == "practice" then
                local intensity = Catalogs.INTENSITY[schedule.intensity] or Catalogs.INTENSITY.normal
                local target = Catalogs.PRACTICE_TARGETS[schedule.target] or Catalogs.PRACTICE_TARGETS.vocal
                local release = schedule.releaseId and state.releases[schedule.releaseId] or nil
                local teacherMul = tonumber(schedule.teacherMul) or 1
                local roomMul = RoomService.GetRoomGainMul(state, schedule.roomId)
                for _, idolId in ipairs(schedule.idolIds or {}) do
                    local idol = state.idols[idolId]
                    if idol then
                        local gain = intensity.gain * (ConditionService.MoodEfficiency(idol.condition.mood) + idol.stats.iq / 500) * 1.1 * teacherMul * roomMul * GainRoll()
                        idol.stats[target.stat] = MathUtil.Clamp((idol.stats[target.stat] or 50) + gain * hours, 1, 99)
                        if schedule.prep and release and release.state == "preparing" and target.prep then
                            release.prep[target.prep] = MathUtil.Clamp((release.prep[target.prep] or 0) + gain * 1.8 * hours, 0, 100)
                        end
                        local fragileMul = Shared.HasTrait(idol.traits, "fragile") and 1.3 or 1
                        idol.condition.stamina = MathUtil.Clamp(idol.condition.stamina - intensity.stamina * 5 * hours * fragileMul, 0, 100)
                        idol.condition.mood = MathUtil.Clamp(idol.condition.mood - intensity.stamina * 2 * hours * fragileMul, 0, 100)
                    end
                end
            elseif schedule.kind == "rest" then
                for _, idolId in ipairs(schedule.idolIds or {}) do
                    local idol = state.idols[idolId]
                    if idol then
                        idol.condition.stamina = MathUtil.Clamp(idol.condition.stamina + 10 * hours * loungeMul, 0, 100)
                        idol.condition.mood = MathUtil.Clamp(idol.condition.mood + 6 * hours * loungeMul, 0, 100)
                        idol.condition.health = MathUtil.Clamp(idol.condition.health + 2 * hours * loungeMul, 0, 100)
                    end
                end
            end
            completed = completed + 1
            for _, idolId in ipairs(schedule.idolIds or {}) do
                ReleaseIdolFromSchedule(state.idols[idolId], schedule)
            end
        else
            table.insert(remain, schedule)
        end
    end
    state.schedules = remain
    return completed
end

return PracticeService
