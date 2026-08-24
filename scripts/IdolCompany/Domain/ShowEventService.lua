--[[
  ShowEventService — 打歌舞台进行中事件：按真实服务器时间生成成员表现，
  并把事件影响沉淀到本场完成度、舞台稳定度与应援热度。
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Shared = require("IdolCompany.Domain.Shared")

local ShowEventService = {}

ShowEventService.DURATION_SECONDS = 10 * 60
ShowEventService.INTERVAL_SECONDS = 60

local EVENT_DEFS = {
    {
        id = "vocal_highlight",
        category = "positive",
        baseWeight = 18,
        ability = "vocal",
        completion = 6,
        audienceHeat = 8,
        stability = 2,
        texts = {
            default = "{idol}的歌声极具感染力，台下的应援声越来越大。",
            confident = "{idol}稳稳接住高音，强烈的舞台气场瞬间点燃全场。",
            reserved = "{idol}把全部情绪收进歌声里，安静却有力量的段落抓住了观众。",
        },
    },
    {
        id = "dance_sync",
        category = "positive",
        baseWeight = 16,
        ability = "dance",
        completion = 4,
        teamCompletion = 1,
        audienceHeat = 5,
        stability = 5,
        texts = {
            default = "{idol}带动队形切换干净利落，整段编舞显得格外整齐。",
            diligent = "{idol}把练习室里反复打磨的细节带上舞台，队形切换毫无停顿。",
            energetic = "{idol}的动作充满力量，整支队伍的节奏都被带得更有冲劲。",
        },
    },
    {
        id = "audience_interaction",
        category = "positive",
        baseWeight = 14,
        ability = "stage",
        completion = 3,
        audienceHeat = 12,
        stability = 1,
        texts = {
            default = "{idol}准确捕捉到镜头，台下的应援声一浪高过一浪。",
            energetic = "{idol}主动和观众互动，整片应援灯海都跟着节奏摇动起来。",
            confident = "{idol}面对镜头毫不怯场，一个眼神就把全场气氛推向高潮。",
        },
    },
    {
        id = "support_teammate",
        category = "positive",
        baseWeight = 10,
        ability = "stage",
        completion = 2,
        teamCompletion = 2,
        audienceHeat = 4,
        stability = 8,
        requiresUnsteady = true,
        texts = {
            default = "{idol}及时补上队友的空位，舞台节奏重新稳定下来。",
            gentle = "{idol}自然地接住队友的节拍，默契的补位让失误几乎没有留下痕迹。",
            steady = "{idol}冷静调整走位，迅速把略有波动的舞台拉回正轨。",
        },
    },
    {
        id = "minor_mistake",
        category = "negative",
        baseWeight = 11,
        ability = "dance",
        completion = -7,
        audienceHeat = -3,
        stability = -7,
        texts = {
            default = "{idol}在走位切换时慢了半拍，队形出现了短暂的凌乱。",
            reserved = "{idol}察觉到走位偏差后略显紧张，后续动作变得有些拘谨。",
            airhead = "{idol}一瞬间忘记了下一拍动作，幸好很快重新跟上队伍。",
        },
    },
    {
        id = "fatigue",
        category = "negative",
        baseWeight = 9,
        ability = "stage",
        completion = -5,
        audienceHeat = -1,
        stability = -3,
        lateOnly = true,
        texts = {
            default = "连续高强度表演让{idol}的呼吸有些急促，动作力度略微下降。",
            diligent = "{idol}咬牙撑过高强度段落，虽然体力下滑，动作依然没有完全松掉。",
            steady = "{idol}调整呼吸节奏，将体力波动控制在最低限度。",
        },
    },
    {
        id = "recover",
        category = "positive",
        baseWeight = 12,
        ability = "stage",
        completion = 5,
        audienceHeat = 4,
        stability = 5,
        requiresLowCompletion = true,
        texts = {
            default = "{idol}迅速调整状态，后半段的表现重新找回了节奏。",
            confident = "{idol}没有被刚才的小插曲影响，反而用更有力的表演抢回了焦点。",
            steady = "{idol}沉住气重新校准节奏，舞台表现逐渐恢复稳定。",
        },
    },
}

local PERSONALITY_WEIGHT = {
    confident = { vocal_highlight = 1.35, audience_interaction = 1.4, recover = 1.5, minor_mistake = 0.75 },
    diligent = { dance_sync = 1.45, support_teammate = 1.25, fatigue = 0.85 },
    gentle = { support_teammate = 1.6, audience_interaction = 0.9 },
    steady = { support_teammate = 1.5, recover = 1.55, minor_mistake = 0.65, fatigue = 0.75 },
    energetic = { audience_interaction = 1.6, dance_sync = 1.2, fatigue = 1.15 },
    reserved = { vocal_highlight = 1.2, audience_interaction = 0.75, minor_mistake = 1.15 },
    airhead = { audience_interaction = 1.1, minor_mistake = 1.45, recover = 0.85 },
}

local function ClampCompletion(value)
    return MathUtil.Clamp(MathUtil.Round(tonumber(value) or 0), 1, 99)
end

local function ReplaceIdol(text, idolName)
    return (tostring(text or ""):gsub("{idol}", idolName or "成员"))
end

local function WeightedPick(candidates)
    local total = 0
    for _, candidate in ipairs(candidates) do
        total = total + math.max(0, candidate.weight or 0)
    end
    if total <= 0 then return nil end
    local roll = math.random() * total
    local cursor = 0
    for _, candidate in ipairs(candidates) do
        cursor = cursor + math.max(0, candidate.weight or 0)
        if roll <= cursor then return candidate end
    end
    return candidates[#candidates]
end

local function MemberById(state, idolId)
    return state and state.idols and state.idols[idolId] or nil
end

local function CopyMemberState(idol, completion)
    return {
        idolId = idol.id,
        name = idol.name,
        personality = idol.personality,
        completion = ClampCompletion(completion),
        baseCompletion = ClampCompletion(completion),
        eventCount = 0,
        negativeCount = 0,
    }
end

function ShowEventService.IsLive(show)
    return type(show) == "table" and show.status == "live" and type(show.live) == "table"
end

function ShowEventService.RemainingSeconds(now, show)
    if not show or not show.live then return 0 end
    return math.max(0, (tonumber(show.live.endsAt) or 0) - (tonumber(now) or 0))
end

function ShowEventService.Start(sim, show, participantCompletions)
    if not sim or not show then return nil end
    local members = {}
    for _, item in ipairs(participantCompletions or {}) do
        local idol = MemberById(sim.state, item.idolId)
        if idol then
            members[idol.id] = CopyMemberState(idol, item.completion)
        end
    end
    if next(members) == nil then return nil end

    local startedAt = tonumber(show.startAt) or sim.state.now
    show.status = "live"
    show.live = {
        startedAt = startedAt,
        endsAt = startedAt + ShowEventService.DURATION_SECONDS,
        intervalSeconds = ShowEventService.INTERVAL_SECONDS,
        generatedCount = 0,
        events = {},
        members = members,
        audienceHeat = 0,
        stability = 75,
        momentum = 0,
        lastActorId = nil,
        lastEventId = nil,
        negativeStreak = 0,
    }
    print(string.format("[SHOW_EVENT] started show=%s members=%d endsAt=%d",
        tostring(show.id), #participantCompletions, show.live.endsAt))
    return show.live
end

local function ActorWeight(live, member)
    local weight = 100
    if member.eventCount == 0 then weight = weight * 2 end
    if member.idolId == live.lastActorId then weight = weight * 0.15 end
    if member.completion < 55 then weight = weight * 1.25 end
    if member.negativeCount >= 2 then weight = weight * 1.15 end
    return weight
end

local function SelectActor(live)
    local candidates = {}
    for _, member in pairs(live.members or {}) do
        table.insert(candidates, { member = member, weight = ActorWeight(live, member) })
    end
    local selected = WeightedPick(candidates)
    return selected and selected.member or nil
end

local function EventWeight(def, idol, member, live)
    local stat = tonumber(idol.stats and idol.stats[def.ability]) or 50
    local stamina = tonumber(idol.condition and idol.condition.stamina) or 100
    local mood = tonumber(idol.condition and idol.condition.mood) or 100
    local isNegative = def.category == "negative"
    local abilityFactor
    if isNegative then
        abilityFactor = 0.45 + (100 - stat) / 100 * 0.8 + (100 - stamina) / 100 * 0.25 + (100 - mood) / 100 * 0.2
    else
        abilityFactor = 0.35 + stat / 100 * 0.9 + stamina / 100 * 0.12 + mood / 100 * 0.1
    end
    local weight = (def.baseWeight or 1) * abilityFactor
    local traitWeights = PERSONALITY_WEIGHT[idol.personality] or {}
    weight = weight * (traitWeights[def.id] or 1)
    -- 天赋：舞台失误率（幸运星 -30% 等），仅负面事件生效
    if isNegative then
        weight = weight * Shared.TraitMul(idol.traits, "showRisk")
    end

    if def.requiresUnsteady and (live.stability or 0) >= 72 then return 0 end
    if def.requiresLowCompletion and (member.completion or 0) >= 72 then return 0 end
    if def.lateOnly and (live.generatedCount or 0) < 5 then return 0 end
    if def.id == live.lastEventId then return 0 end
    if isNegative and (live.negativeStreak or 0) >= 2 then return 0 end
    if def.id == "minor_mistake" and member.negativeCount >= 1 then weight = weight * 0.3 end
    if member.completion < 35 and isNegative then weight = weight * 0.35 end
    return weight
end

local function SelectEvent(state, live, member)
    local idol = MemberById(state, member.idolId)
    if not idol then return nil end
    local candidates = {}
    for _, def in ipairs(EVENT_DEFS) do
        local weight = EventWeight(def, idol, member, live)
        if weight > 0 then table.insert(candidates, { def = def, weight = weight }) end
    end
    local selected = WeightedPick(candidates)
    if selected then return selected.def end

    for _, def in ipairs(EVENT_DEFS) do
        if def.id == "vocal_highlight" then return def end
    end
    return nil
end

local function ApplyEvent(live, eventDef, actor)
    local actorBefore = actor.completion
    actor.completion = ClampCompletion(actor.completion + (eventDef.completion or 0))
    if eventDef.category == "negative" then
        actor.negativeCount = (actor.negativeCount or 0) + 1
        live.negativeStreak = (live.negativeStreak or 0) + 1
    else
        live.negativeStreak = 0
    end
    if eventDef.teamCompletion then
        for idolId, member in pairs(live.members) do
            if idolId ~= actor.idolId then
                member.completion = ClampCompletion(member.completion + eventDef.teamCompletion)
            end
        end
    end
    live.audienceHeat = MathUtil.Clamp((live.audienceHeat or 0) + (eventDef.audienceHeat or 0), -40, 100)
    live.stability = MathUtil.Clamp((live.stability or 75) + (eventDef.stability or 0), 0, 100)
    live.momentum = MathUtil.Clamp((live.momentum or 0) + (eventDef.completion or 0), -30, 40)
    return actor.completion - actorBefore
end

function ShowEventService.GenerateNext(sim, show)
    local live = show and show.live
    if not live then return nil end
    local actor = SelectActor(live)
    if not actor then return nil end
    local eventDef = SelectEvent(sim.state, live, actor)
    if not eventDef then return nil end
    local idol = MemberById(sim.state, actor.idolId)
    local completionDelta = ApplyEvent(live, eventDef, actor)
    live.generatedCount = (live.generatedCount or 0) + 1
    actor.eventCount = (actor.eventCount or 0) + 1
    live.lastActorId = actor.idolId
    live.lastEventId = eventDef.id
    local text = (eventDef.texts and (eventDef.texts[idol.personality] or eventDef.texts.default)) or "{idol}完成了本段表演。"
    local event = {
        minute = live.generatedCount,
        id = eventDef.id,
        category = eventDef.category,
        actorId = actor.idolId,
        actorName = actor.name,
        completionDelta = completionDelta,
        audienceHeatDelta = eventDef.audienceHeat or 0,
        stabilityDelta = eventDef.stability or 0,
        text = ReplaceIdol(text, actor.name),
        at = (live.startedAt or sim.state.now) + live.generatedCount * (live.intervalSeconds or ShowEventService.INTERVAL_SECONDS),
    }
    table.insert(live.events, event)
    print(string.format("[SHOW_EVENT] show=%s minute=%d event=%s actor=%s completion=%d",
        tostring(show.id), event.minute, event.id, tostring(actor.name), actor.completion))
    return event
end

function ShowEventService.Advance(sim, show)
    if not ShowEventService.IsLive(show) then return false end
    local live = show.live
    local interval = tonumber(live.intervalSeconds) or ShowEventService.INTERVAL_SECONDS
    local elapsed = math.max(0, (tonumber(sim.state.now) or 0) - (tonumber(live.startedAt) or 0))
    local targetCount = math.min(ShowEventService.DURATION_SECONDS / interval, math.floor(elapsed / interval))
    local changed = false
    while (live.generatedCount or 0) < targetCount do
        if not ShowEventService.GenerateNext(sim, show) then break end
        changed = true
    end
    return changed
end

function ShowEventService.Finish(sim, show)
    if not ShowEventService.IsLive(show) then return end
    local live = show.live
    while (live.generatedCount or 0) < ShowEventService.DURATION_SECONDS / ShowEventService.INTERVAL_SECONDS do
        if not ShowEventService.GenerateNext(sim, show) then break end
    end
end

function ShowEventService.MemberCompletion(show, idolId)
    local member = show and show.live and show.live.members and show.live.members[idolId]
    return member and member.completion or nil
end

function ShowEventService.ResultSummary(show)
    local live = show and show.live
    if not live then return nil end
    return {
        events = live.events or {},
        audienceHeat = live.audienceHeat or 0,
        stability = live.stability or 75,
        momentum = live.momentum or 0,
    }
end

return ShowEventService
