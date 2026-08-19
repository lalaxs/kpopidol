--[[
  CompanyService — 开局、日切、调试倍速、资金摘要
]]

local Schema = require("IdolCompany.Data.Schema")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")

local CompanyService = {}

function CompanyService.BootstrapNewGame(sim, payload)
    payload = payload or {}
    local debugSeed = payload.debugSeed
    if debugSeed == nil then debugSeed = true end
    local name = sim.state and sim.state.name or "LUMEN 方块娱乐"
    if sim.playerProfile and sim.playerProfile.company and sim.playerProfile.company.name then
        name = sim.playerProfile.company.name
    end
    if debugSeed then
        sim.state = Schema.CreateDebugSeedState({ name = name })
    else
        -- 正式开局：2 练习生 + 1 制作人，无赠曲
        if Schema.CreateOfficialStartState then
            sim.state = Schema.CreateOfficialStartState({ name = name })
        else
            sim.state = Schema.CreateEmptyState({ name = name, debugSeed = false })
        end
        Shared.PushNotice(sim.state, "正式开局：资金偏紧。招募 → 建团 → 制作 → 准备发行 → 手动公开。")
    end
    sim:_SyncLegacyViews()
    return Shared.Ok(debugSeed and "已创建调试种子新档" or "已创建正式新档", sim.state)
end

function CompanyService.SwitchStartMode(sim, payload)
    payload = payload or {}
    local debugSeed = payload.debugSeed == true
    return CompanyService.BootstrapNewGame(sim, { debugSeed = debugSeed })
end

function CompanyService.SetDebugSpeed(sim, payload)
    payload = payload or {}
    local mul = tonumber(payload.mul) or 1
    mul = MathUtil.Clamp(mul, 1, 3600)
    sim.state.debugSpeed = mul
    return Shared.Ok("调试倍速 ×" .. tostring(mul))
end

function CompanyService.DebugEnsureGroup(sim, payload)
    payload = payload or {}
    if not sim.state.flags.debugSeed and not payload.force then
        return Shared.Fail("仅调试种子可用 DebugEnsureGroup")
    end
    local existing = Shared.GetGroupList(sim.state)
    if #existing > 0 then
        return Shared.Ok("已有组合：" .. existing[1].name, existing[1])
    end
    local idols = Shared.GetIdolList(sim.state)
    if #idols < 1 then return Shared.Fail("没有可入团的练习生") end
    local count = math.min(5, math.max(1, tonumber(payload.count) or math.min(4, #idols)))
    local memberIds = {}
    local roles = {}
    local fallbackRoles = { "leader", "main_vocal", "main_dance", "center", "visual" }
    for i = 1, count do
        table.insert(memberIds, idols[i].id)
        roles[idols[i].id] = fallbackRoles[i] or "sub_vocal"
    end
    return sim:CreateGroup({
        name = payload.name or "LUMEN ONE",
        memberIds = memberIds,
        groupStyle = payload.groupStyle or "pure",
        roles = roles,
    })
end

function CompanyService.DebugAddPrep(sim, payload)
    payload = payload or {}
    if not sim.state.flags.debugSeed and not payload.force then
        return Shared.Fail("仅调试种子可用 DebugAddPrep")
    end
    local release = payload.releaseId and sim.state.releases[payload.releaseId] or nil
    if not release then
        for _, item in pairs(sim.state.releases) do
            if item.state == "preparing" then release = item break end
        end
    end
    if not release or release.state ~= "preparing" then
        return Shared.Fail("没有筹备中的发行计划")
    end
    local add = tonumber(payload.amount) or 40
    release.prep.vocal = MathUtil.Clamp((release.prep.vocal or 0) + add, 0, 100)
    release.prep.dance = MathUtil.Clamp((release.prep.dance or 0) + add, 0, 100)
    local titleSong = release.titleSongId and sim.state.songs[release.titleSongId]
    if titleSong then
        titleSong.hasMv = true
        titleSong.mvState = "ready"
        titleSong.mvEndsAt = nil
        titleSong.mvShotAt = titleSong.mvShotAt or sim.state.now
    end
    Shared.PushNotice(sim.state, string.format("调试：演唱训练筹备 %.0f / 舞蹈筹备 %.0f（均值 %.0f）",
        release.prep.vocal, release.prep.dance, Shared.PrepAverage(release)))
    sim:_SyncLegacyViews()
    return Shared.Ok("筹备已增加", release)
end

function CompanyService.DayRollover(sim, dayKey)
    local state = sim.state
    local payroll = 0
    for _, idol in pairs(state.idols) do payroll = payroll + (idol.dailySalary or 0) end
    for _, staff in pairs(state.staff) do payroll = payroll + (staff.dailySalary or 0) end
    for _, teacher in pairs(state.teachers) do payroll = payroll + (teacher.dailySalary or 0) end
    state.resources.cash = state.resources.cash - payroll
    for _, staff in pairs(state.staff) do
        staff.dailyTagUsed = 0
    end
    state.dayKey = dayKey
    -- 跨自然周时重置周舞台
    local weekKey = Time.WeekKey(state.now)
    state.rankings = state.rankings or { weeklyStage = 0, weekKey = weekKey, npc = {} }
    if state.rankings.weekKey ~= weekKey then
        state.rankings.weekKey = weekKey
        state.rankings.weeklyStage = 0
        for _, npc in ipairs(state.rankings.npc or {}) do
            npc.weeklyStage = math.random(20, 80)
            npc.fans = MathUtil.Round((npc.fans or 1000) * (1 + math.random(-2, 4) / 100))
            npc.promoScore = math.random(80, 320)
        end
        Shared.PushNotice(state, "新的一周：周舞台分已重置")
    end
    Shared.PushNotice(state, string.format("日切：已扣日薪 %s，资金 %s", MathUtil.Round(payroll), MathUtil.Round(state.resources.cash)))
end

function CompanyService.GetFinancialSummary(sim)
    local payroll = 0
    for _, idol in pairs(sim.state.idols) do payroll = payroll + (idol.dailySalary or 0) end
    for _, staff in pairs(sim.state.staff) do payroll = payroll + (staff.dailySalary or 0) end
    for _, teacher in pairs(sim.state.teachers) do payroll = payroll + (teacher.dailySalary or 0) end
    local cash = sim.state.resources.cash
    local safetyLine = payroll * 3
    return {
        cash = cash,
        fans = sim.state.resources.fans,
        reputation = sim.state.resources.reputation,
        inspiration = sim.state.resources.inspiration,
        dailyPayroll = payroll,
        payroll = payroll,
        overhead = 0,
        dailyFixedCost = payroll,
        safetyLine = safetyLine,
        projectedDays = payroll > 0 and MathUtil.Round(math.max(0, cash) / payroll) or 99,
        isBelowSafetyLine = cash < safetyLine,
    }
end

function CompanyService.GetCompanyAlerts(sim)
    local alerts = {}
    if sim.state.resources.cash < 0 then
        table.insert(alerts, "资金为负：不停工，但请尽快通过宣发回血")
    end
    for _, release in pairs(sim.state.releases) do
        if release.state == "preparing" and Shared.PrepAverage(release) < 40 then
            table.insert(alerts, "《" .. release.title .. "》筹备中，均值未达 40%")
        end
    end
    return alerts
end


function CompanyService.AdvanceIdleRecovery(sim, hours)
    local state = sim.state
    for _, idol in pairs(state.idols) do
        if idol.condition.injuryUntil and state.now >= idol.condition.injuryUntil then
            idol.condition.injuryUntil = nil
            idol.status = "idle"
        end
        local busy = false
        for _, schedule in ipairs(state.schedules) do
            if schedule.endsAt > state.now then
                for _, idolId in ipairs(schedule.idolIds or {}) do
                    if idolId == idol.id then busy = true end
                end
            end
        end
        if not busy and not idol.condition.injuryUntil then
            idol.condition.stamina = MathUtil.Clamp(idol.condition.stamina + 6 * hours, 0, 100)
            idol.condition.mood = MathUtil.Clamp(idol.condition.mood + 4 * hours, 0, 100)
            idol.condition.health = MathUtil.Clamp(idol.condition.health + 1.5 * hours, 0, 100)
            idol.status = "idle"
        end
    end
end

return CompanyService
