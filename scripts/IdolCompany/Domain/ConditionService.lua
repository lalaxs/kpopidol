--[[
  ConditionService — 成员状态(体力/心情/健康)统一规则

  1. 心情 → 效率：心情越高，训练 / 录音 / 舞台效率越高（MoodEfficiency）
  2. 健康流失：体力低、心情低会持续掉健康（HealthLossPerHour / AdvanceCondition）
  3. 退圈：健康归零 → 退出所有团体、清空进行中日程、标记 retired，玩家无法再控制
  4. 恢复途径：体力/心情仅休息日程；健康仅道具（后期扩展）
  5. 不强制中断：状态低不拒绝工作、不中断日程，仅弹窗提示 + 收益惩罚
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Shared = require("IdolCompany.Domain.Shared")

local ConditionService = {}

--- 统一心情效率因子（0.7 ~ 1.2）。心情越高效率越高。
--- 用于训练收益 / 录音品质 / 舞台完成度。
function ConditionService.MoodEfficiency(mood)
    mood = math.max(0, tonumber(mood) or 80)
    return 0.7 + mood / 200
end

--- 每小时健康流失量（体力低 / 心情低都会掉健康，可叠加）
function ConditionService.HealthLossPerHour(idol)
    local cond = idol and idol.condition or {}
    local stamina = tonumber(cond.stamina) or 100
    local mood = tonumber(cond.mood) or 80
    local loss = 0.0
    if stamina <= 0 then
        loss = loss + 1.5 -- 体力见底仍强撑工作
    elseif stamina <= 20 then
        loss = loss + 0.5 -- 低体力硬撑
    end
    if mood <= 10 then
        loss = loss + 1.0 -- 情绪崩溃
    elseif mood <= 30 then
        loss = loss + 0.5 -- 长期情绪低落
    end
    -- 天赋：健康流失减缓（养生达人 -20%、钢铁意志 -10% 等）
    loss = loss * (1 + Shared.TraitSum(idol and idol.traits, "healthDecay"))
    return math.max(0, loss)
end

--- 每 tick 推进所有偶像的健康流失与退圈检查
---@param sim any
---@param hours number 经过的模拟小时
function ConditionService.AdvanceCondition(sim, hours)
    local state = sim.state
    hours = tonumber(hours) or 0
    if hours <= 0 then return end
    for _, idol in pairs(state.idols or {}) do
        if idol and idol.status ~= "retired" then
            idol.condition = idol.condition or {}
            local loss = ConditionService.HealthLossPerHour(idol) * hours
            if loss > 0 then
                idol.condition.health = MathUtil.Clamp((idol.condition.health or 100) - loss, 0, 100)
            end
            local health = idol.condition.health or 100
            -- 退圈预警（健康 ≤30 提醒一次，恢复 30 以上后重新可提醒）
            if health <= 30 and health > 0 and not idol.retireWarned then
                idol.retireWarned = true
                Shared.PushNotice(state, string.format("⚠️ %s 健康告急(%d)，须尽快安排休息或用道具恢复，否则将被迫退圈！",
                    idol.name, math.floor(health)))
            elseif health > 30 then
                idol.retireWarned = false
            end
            if health <= 0 then
                ConditionService.RetireIdol(sim, idol)
            end
        end
    end
end

--- 退圈：从所有团体移除、清空进行中日程、标记 retired
function ConditionService.RetireIdol(sim, idol)
    local state = sim.state
    idol.status = "retired"
    idol.retiredAt = state.now
    -- 退出所有团体
    for _, group in pairs(state.groups or {}) do
        if group.memberIds then
            for i = #group.memberIds, 1, -1 do
                if group.memberIds[i] == idol.id then table.remove(group.memberIds, i) end
            end
        end
        if group.roles then group.roles[idol.id] = nil end
    end
    -- 从进行中日程移除；空日程（无人参与）直接丢弃
    local remain = {}
    for _, schedule in ipairs(state.schedules or {}) do
        local ids = schedule.idolIds or {}
        for i = #ids, 1, -1 do
            if ids[i] == idol.id then table.remove(ids, i) end
        end
        if #ids > 0 then
            table.insert(remain, schedule)
        end
    end
    state.schedules = remain
    idol.roomId = "retired"
    idol.studioZone = nil
    Shared.PushNotice(state, string.format("🔴 %s 因健康崩溃宣布退圈，已退出所属团体，不再参与任何工作！", idol.name))
    if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
end

--- 供 UI 弹窗：返回状态不佳（体力 ≤30 或心情 ≤40）的成员警告列表
---@return table 警告列表 [{ name, reasons = {string}, stamina, mood }]
function ConditionService.CollectWarnings(state, idolIds)
    local warnings = {}
    if not idolIds then return warnings end
    for _, idolId in ipairs(idolIds) do
        local idol = state and state.idols and state.idols[idolId]
        if idol and idol.status ~= "retired" then
            local cond = idol.condition or {}
            local stamina = tonumber(cond.stamina) or 100
            local mood = tonumber(cond.mood) or 80
            local reasons = {}
            if stamina <= 30 then table.insert(reasons, string.format("体力 %d", math.floor(stamina))) end
            if mood <= 40 then table.insert(reasons, string.format("心情 %d", math.floor(mood))) end
            if #reasons > 0 then
                table.insert(warnings, { name = idol.name, reasons = reasons, stamina = stamina, mood = mood })
            end
        end
    end
    return warnings
end

return ConditionService
