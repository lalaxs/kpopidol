--[[
  ShowEventService — 舞台/综艺进行中事件：按真实服务器时间生成成员表现，
  并把事件影响沉淀到本场完成度、舞台稳定度与应援热度，同时累计评分轴数据
  （axisTally.performance / interaction / audience，供结算按节目评分轴折算）。
  随机性走 Core/Rng 确定性随机（种子落 live.rngState，随 live 表一起存档）：
  同一场次的事件流可回放、离线补演与在线推进一致、探针脚本跑分可回归。
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Rng = require("IdolCompany.Core.Rng")
local Shared = require("IdolCompany.Domain.Shared")

local ShowEventService = {}

ShowEventService.DURATION_SECONDS = 10 * 60
ShowEventService.INTERVAL_SECONDS = 60

-- ===== 舞台（music_show）事件池 =====
-- 事件定义共用字段：completion 成员表现度变化 / teamCompletion 队友均摊 /
-- audienceHeat 现场反应 / stability 稳定度；interaction 仅综艺向事件使用
-- （计入 axisTally.interaction 临场互动轴）。
local STAGE_EVENTS = {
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

-- ===== 综艺/电台（variety · radio）事件池 =====
-- 综艺事件的 completion 同样落成员表现度，interaction 落临场互动轴，
-- audienceHeat 兼作「观众反应」轴数据（冷场为负、黑红传播也可为正）。
local VARIETY_EVENTS = {
    {
        id = "gag_hit",
        category = "positive",
        baseWeight = 17,
        ability = "stage",
        completion = 4,
        interaction = 6,
        audienceHeat = 10,
        stability = 2,
        texts = {
            default = "{idol}的一句接梗让主持人和全场嘉宾都笑出了声。",
            energetic = "{idol}反应飞快，随口一句接梗就把气氛推向高潮。",
            airhead = "{idol}用标志性的天然发言意外造出一个爆笑名场面。",
        },
    },
    {
        id = "game_win",
        category = "positive",
        baseWeight = 15,
        ability = "dance",
        completion = 3,
        interaction = 4,
        audienceHeat = 8,
        stability = 3,
        texts = {
            default = "{idol}在游戏环节表现出色，帮队伍干净利落地拿下胜利。",
            confident = "{idol}主动请战并在游戏里碾压对手，全场欢呼不断。",
            diligent = "{idol}把练习时的默契带到了游戏环节，配合滴水不漏。",
        },
    },
    {
        id = "talent_show",
        category = "positive",
        baseWeight = 13,
        ability = "vocal",
        completion = 5,
        audienceHeat = 12,
        stability = 1,
        texts = {
            default = "{idol}即兴展示了一段才艺，现场掌声和欢呼声连成一片。",
            reserved = "{idol}安静地亮出一段隐藏才艺，反差感直接引爆弹幕。",
            confident = "{idol}大大方方献上才艺秀，台风稳得不像临场发挥。",
        },
    },
    {
        id = "hosting_save",
        category = "positive",
        baseWeight = 11,
        ability = "eq",
        completion = 2,
        interaction = 5,
        audienceHeat = 4,
        stability = 10,
        requiresUnsteady = true,
        texts = {
            default = "节目流程卡壳时，{idol}妙语圆场，录制重新顺畅起来。",
            gentle = "{idol}笑着替队友化解了一个尴尬提问，现场其乐融融。",
            steady = "{idol}不动声色地接住话头，把突然的冷场拉了回来。",
        },
    },
    {
        id = "crowd_warm",
        category = "positive",
        baseWeight = 12,
        ability = "looks",
        completion = 2,
        audienceHeat = 14,
        stability = 1,
        texts = {
            default = "{idol}起身和观众席互动，现场的应援声一浪高过一浪。",
            energetic = "{idol}跑下台和粉丝击掌，观众区瞬间沸腾。",
            confident = "{idol}对镜头抛了个眼神，现场尖叫声几乎没有停过。",
        },
    },
    {
        id = "react_slow",
        category = "negative",
        baseWeight = 10,
        ability = "mood",
        completion = -6,
        interaction = -5,
        audienceHeat = -4,
        stability = -6,
        texts = {
            default = "{idol}在快问快答里慢了半拍，错过了一个绝佳的梗点。",
            reserved = "{idol}一时没跟上游戏规则，镜头里的表情有些僵住。",
            airhead = "{idol}把问题听岔了，回答的内容让全场愣了三秒。",
        },
    },
    {
        id = "joke_flop",
        category = "negative",
        baseWeight = 9,
        ability = "stage",
        completion = -7,
        interaction = -3,
        audienceHeat = -6,
        stability = -8,
        texts = {
            default = "{idol}抛出的玩笑没人接住，现场短暂地冷了下来。",
            energetic = "{idol}的即兴模仿用力过猛，笑声变成了礼貌性的干笑。",
            airhead = "{idol}自曝的糗事没有产生预期效果，场面一度尴尬。",
        },
    },
    {
        id = "tired_gag",
        category = "negative",
        baseWeight = 8,
        ability = "stage",
        completion = -5,
        audienceHeat = -2,
        stability = -4,
        lateOnly = true,
        texts = {
            default = "录制进入后段，{idol}的综艺感明显被疲惫拖慢了。",
            diligent = "{idol}硬撑着保持笑容，但眼神里的疲惫藏不住。",
            steady = "{idol}放缓了节奏保存体力，效果不如前半段出彩。",
        },
    },
}

-- 按节目类别选择事件池：舞台走舞台池，综艺/电台走综艺池（缺省回退综艺池）
local EVENT_POOLS = {
    music_show = STAGE_EVENTS,
}
function ShowEventService.EventPoolFor(category)
    return EVENT_POOLS[category] or VARIETY_EVENTS
end

--- 各性格对事件的概率修正（正数放大、小于 1 抑制），覆盖两套事件池
local PERSONALITY_WEIGHT = {
    confident = { vocal_highlight = 1.35, audience_interaction = 1.4, recover = 1.5, minor_mistake = 0.75,
        gag_hit = 1.4, crowd_warm = 1.3, joke_flop = 0.8 },
    diligent = { dance_sync = 1.45, support_teammate = 1.25, fatigue = 0.85,
        game_win = 1.25, hosting_save = 1.2 },
    gentle = { support_teammate = 1.6, audience_interaction = 0.9,
        hosting_save = 1.6, crowd_warm = 1.15 },
    steady = { support_teammate = 1.5, recover = 1.55, minor_mistake = 0.65, fatigue = 0.75,
        hosting_save = 1.45, joke_flop = 0.7, react_slow = 0.8 },
    energetic = { audience_interaction = 1.6, dance_sync = 1.2, fatigue = 1.15,
        talent_show = 1.35, game_win = 1.25, react_slow = 0.85 },
    reserved = { vocal_highlight = 1.2, audience_interaction = 0.75, minor_mistake = 1.15,
        talent_show = 1.15, gag_hit = 0.75, react_slow = 1.3 },
    airhead = { audience_interaction = 1.1, minor_mistake = 1.45, recover = 0.85,
        joke_flop = 1.5, talent_show = 1.2, gag_hit = 1.15 },
}

local function ClampCompletion(value)
    return MathUtil.Clamp(MathUtil.Round(tonumber(value) or 0), 1, 99)
end

local function ReplaceIdol(text, idolName)
    return (tostring(text or ""):gsub("{idol}", idolName or "成员"))
end

--- 加权随机（事件与出演者选择共用）：从 live.rngState 取确定性随机数并推进状态。
--- live 表随存档序列化，rngState 是数字——读档后继续推演得到同一事件流。
local function WeightedPick(candidates, live)
    local total = 0
    for _, candidate in ipairs(candidates) do
        total = total + math.max(0, candidate.weight or 0)
    end
    if total <= 0 then return nil end
    live.rngState = Rng.Step(live.rngState or 1)
    local roll = Rng.Value(live.rngState) * total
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

    -- live 起点不早于当前时刻：打歌按排期准点开演；综艺/电台「报名即开演」
    -- （startAt=当天零点）与离线补演都从当前时刻起跑满时长，事件不会一次性爆出。
    local startedAt = math.max(tonumber(show.startAt) or sim.state.now, sim.state.now)
    show.status = "live"
    show.live = {
        startedAt = startedAt,
        endsAt = startedAt + ShowEventService.DURATION_SECONDS,
        intervalSeconds = ShowEventService.INTERVAL_SECONDS,
        generatedCount = 0,
        -- 确定性随机状态：种子 = 节目 id + 开演时刻，同场次事件流可回放
        rngState = Rng.Seed(tostring(show.id or "") .. "@" .. tostring(startedAt)),
        events = {},
        members = members,
        audienceHeat = 0,
        stability = 75,
        -- 评分轴累计（结算按节目评分轴折算）：
        -- interaction 临场互动轴增量、audience 现场反应轴增量
        -- （live/performance 轴不走累计，结算由 LiveFluctuation 从成员
        --   完成度变化独立折算，见 ShowService.ComposeShowScore）
        axisTally = { interaction = 0, audience = 0 },
        lastActorId = nil,
        lastEventId = nil,
        negativeStreak = 0,
    }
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
    local selected = WeightedPick(candidates, live)
    return selected and selected.member or nil
end

local function EventWeight(def, idol, member, live)
    local stat = tonumber(idol.stats and idol.stats[def.ability]) or 50
    -- 体力/心情缺省 80：与 condition 初始值、Shared.CheckScore 的 mood 缺省口径一致
    local stamina = tonumber(idol.condition and idol.condition.stamina) or 80
    local mood = tonumber(idol.condition and idol.condition.mood) or 80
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

local function SelectEvent(state, live, member, pool)
    local idol = MemberById(state, member.idolId)
    if not idol then return nil end
    local candidates = {}
    for _, def in ipairs(pool) do
        local weight = EventWeight(def, idol, member, live)
        if weight > 0 then table.insert(candidates, { def = def, weight = weight }) end
    end
    local selected = WeightedPick(candidates, live)
    if selected then return selected.def end

    for _, def in ipairs(pool) do
        if def.category == "positive" then return def end
    end
    return nil
end

local function ApplyEvent(live, eventDef, actor)
    local actorBefore = actor.completion
    actor.completion = ClampCompletion(actor.completion + (eventDef.completion or 0))
    local appliedDelta = actor.completion - actorBefore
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
    -- 评分轴累计：interaction/audience 按事件定义累计（live 轴结算时由
    -- ShowService.LiveFluctuation 从成员完成度变化独立折算，不在此重复维护）
    local tally = live.axisTally
    if tally then
        if eventDef.interaction then
            tally.interaction = MathUtil.Clamp((tally.interaction or 0) + eventDef.interaction, -50, 70)
        end
        tally.audience = MathUtil.Clamp((tally.audience or 0) + (eventDef.audienceHeat or 0), -80, 140)
    end
    return appliedDelta
end

function ShowEventService.GenerateNext(sim, show)
    local live = show and show.live
    if not live then return nil end
    -- 旧档兜底：读档的 live 表没有 rngState 时按同规则补种子（续演事件流保持确定）
    live.rngState = live.rngState
        or Rng.Seed(tostring(show.id or "") .. "@" .. tostring(live.startedAt or 0))
    local actor = SelectActor(live)
    if not actor then return nil end
    local eventDef = SelectEvent(sim.state, live, actor, ShowEventService.EventPoolFor(show.category))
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
        axisTally = {
            interaction = (live.axisTally and live.axisTally.interaction) or 0,
            audience = (live.axisTally and live.axisTally.audience) or 0,
        },
    }
end

return ShowEventService
