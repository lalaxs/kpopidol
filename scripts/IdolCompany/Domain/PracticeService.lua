--[[
  PracticeService — 练习/休息/老师/扩建/日程推进
]]

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")

local PracticeService = {}

function PracticeService.StartPractice(sim, payload)
    payload = payload or {}
    local hours = tonumber(payload.hours) or 2
    if hours ~= 1 and hours ~= 2 and hours ~= 4 then return Shared.Fail("练习时长仅支持 1/2/4 小时") end
    local intensity = Catalogs.INTENSITY[payload.intensity or "normal"]
    if not intensity then return Shared.Fail("未知强度") end
    local target = Catalogs.PRACTICE_TARGETS[payload.target or "vocal"]
    if not target then return Shared.Fail("未知练习目标") end

    local idolIds = payload.idolIds
    local groupId = payload.groupId
    if groupId and sim.state.groups[groupId] then
        idolIds = MathUtil.DeepCopy(sim.state.groups[groupId].memberIds)
    end
    if type(idolIds) ~= "table" or #idolIds == 0 then return Shared.Fail("请选择练习成员") end

    -- 若未指定团，从成员反查其团的进行中发行，用于推筹备
    local releaseId = nil
    if groupId and sim.state.groups[groupId] then
        releaseId = sim.state.groups[groupId].currentReleaseId
    else
        for _, idolId in ipairs(idolIds) do
            local idol = sim.state.idols[idolId]
            if idol and idol.groupId and sim.state.groups[idol.groupId] then
                local rid = sim.state.groups[idol.groupId].currentReleaseId
                if rid and sim.state.releases[rid] and sim.state.releases[rid].state == "preparing" then
                    releaseId = rid
                    groupId = idol.groupId
                    break
                end
            end
        end
    end

    -- 老师加成：匹配科目时写在 schedule 上，Advance 时读取
    local teacherMul = 1
    local practiceRooms = sim.state.rooms and sim.state.rooms.practice and sim.state.rooms.practice.rooms or {}
    local roomId = payload.roomId or "practice_1"
    for _, room in ipairs(practiceRooms) do
        if room.id == roomId and room.teacherId and sim.state.teachers[room.teacherId] then
            local teacher = sim.state.teachers[room.teacherId]
            local subjectMap = { vocal = "vocal", dance = "dance", stage = "stage", rap = "rap" }
            if subjectMap[target.stat] == teacher.subject or subjectMap[target.id] == teacher.subject then
                teacherMul = 1 + (teacher.level or 1) * 0.15
            end
        end
    end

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
    }
    table.insert(sim.state.schedules, schedule)
    for _, idolId in ipairs(idolIds) do
        local idol = sim.state.idols[idolId]
        if idol then
            idol.status = "training"
            idol.roomId = schedule.roomId
        end
    end
    Shared.PushNotice(sim.state, string.format("已安排练习：%s · %s · %d 小时%s",
        target.label, intensity.label, hours, teacherMul > 1 and " · 有老师加成" or ""))
    sim:_SyncLegacyViews()
    return Shared.Ok("练习已开始", schedule)
end

function PracticeService.StartRest(sim, payload)
    payload = payload or {}
    local hours = tonumber(payload.hours) or 2
    if hours ~= 1 and hours ~= 2 and hours ~= 4 then hours = 2 end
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

function PracticeService.CancelSchedule(sim, payload)
    payload = payload or {}
    local scheduleId = payload.scheduleId
    local remain = {}
    local cancelled = false
    for _, schedule in ipairs(sim.state.schedules or {}) do
        if schedule.id == scheduleId then
            cancelled = true
            for _, idolId in ipairs(schedule.idolIds or {}) do
                local idol = sim.state.idols[idolId]
                if idol then idol.status = "idle" end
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
    if #rooms >= 4 then return Shared.Fail("练习室最多 4 间") end
    local fee = 60000
    if sim.state.resources.cash < fee then return Shared.Fail("资金不足，扩建费 " .. tostring(fee)) end
    sim.state.resources.cash = sim.state.resources.cash - fee
    local room = {
        id = "practice_" .. tostring(#rooms + 1),
        capacity = 6,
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
    local remain = {}
    for _, schedule in ipairs(state.schedules) do
        if schedule.kind == "practice" and schedule.endsAt > state.now - dt then
            local intensity = Catalogs.INTENSITY[schedule.intensity] or Catalogs.INTENSITY.normal
            local target = Catalogs.PRACTICE_TARGETS[schedule.target] or Catalogs.PRACTICE_TARGETS.vocal
            local release = schedule.releaseId and state.releases[schedule.releaseId] or nil
            local teacherMul = tonumber(schedule.teacherMul) or 1
            for _, idolId in ipairs(schedule.idolIds or {}) do
                local idol = state.idols[idolId]
                if idol and not (idol.condition.injuryUntil and state.now < idol.condition.injuryUntil) then
                    local gain = intensity.gain * (0.7 + idol.condition.mood / 200 + idol.stats.iq / 500) * 1.1 * teacherMul
                    idol.stats[target.stat] = MathUtil.Clamp((idol.stats[target.stat] or 50) + gain * hours, 1, 99)
                    if release and release.state == "preparing" and target.prep then
                        release.prep[target.prep] = MathUtil.Clamp((release.prep[target.prep] or 0) + gain * 1.8 * hours, 0, 100)
                    end
                    local fragileMul = Shared.HasTrait(idol.traits, "fragile") and 1.3 or 1
                    idol.condition.stamina = MathUtil.Clamp(idol.condition.stamina - intensity.stamina * 5 * hours * fragileMul, 0, 100)
                    idol.condition.mood = MathUtil.Clamp(idol.condition.mood - intensity.stamina * 2 * hours * fragileMul, 0, 100)
                    idol.condition.health = MathUtil.Clamp(idol.condition.health - intensity.stamina * 0.6 * hours * fragileMul, 0, 100)
                    idol.status = "training"
                    idol.roomId = schedule.roomId or "practice_1"
                    if idol.condition.stamina <= 5 then
                        schedule.endsAt = state.now
                        Shared.PushNotice(state, idol.name .. " 体力耗尽，练习中断。")
                    end
                end
            end
        elseif schedule.kind == "rest" then
            for _, idolId in ipairs(schedule.idolIds or {}) do
                local idol = state.idols[idolId]
                if idol then
                    idol.condition.stamina = MathUtil.Clamp(idol.condition.stamina + 10 * hours, 0, 100)
                    idol.condition.mood = MathUtil.Clamp(idol.condition.mood + 6 * hours, 0, 100)
                    idol.condition.health = MathUtil.Clamp(idol.condition.health + 2 * hours, 0, 100)
                    idol.status = "resting"
                    idol.roomId = "lounge"
                end
            end
        end
        if schedule.endsAt > state.now then
            table.insert(remain, schedule)
        else
            for _, idolId in ipairs(schedule.idolIds or {}) do
                local idol = state.idols[idolId]
                if idol and (idol.status == "training" or idol.status == "resting") then
                    idol.status = "idle"
                end
            end
        end
    end
    state.schedules = remain
end

return PracticeService
