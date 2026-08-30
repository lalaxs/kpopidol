--[[
  AdRewardService — 广告直通奖励（激励视频）
  与 WelfareService（福利中心进度型福利）相互独立：这里直接发放奖励/立即结算任务。

  入口与规则：
    - 加速弹窗「看广告立即完成」：不消耗加速券，直接结算当前挂机任务；
      每日限 AD_REWARDS.speedCompleteDailyLimit 次（按现实日期重置，同 StarLightService）。
    - 资源弹窗「看广告获得资金 / 星光」：每次固定发放 AD_REWARDS.cashGain / starlightGain。
    - 成员改名弹窗「看广告获取改名次数」：每次 +1 次改名机会（state.adBonus.renameCharges），
      改名一次消耗 1 次（RenameIdol 命令，服务器权威）。

  规则约束：
    - 仅在客户端 sdk:ShowRewardVideoAd 完整观看成功回调后才提交本命令；
      本服务不感知播放状态，也不做发奖兜底推断（未完整观看一律不发）。
    - 每日计数存 state.adBonus（随云存档持久化），多人模式下由服务器权威校验。

  广告券（TICKET_ITEM = "ad_ticket"）：
    - 道具：state.adBonus.adTickets 计数（随云存档持久化），来源为福利中心每日/永久节点奖励。
    - 用途：任何奖励型广告（加速完成/资金/星光/解锁整容）播放前，可消耗 1 张直接跳过广告获得奖励。
    - 与观看广告的差异：不占用「看广告立即完成」每日次数，也不计入福利进度（未真实观看）。
]]

local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")

local AdRewardService = {}

--- 广告券在福利奖励表（items）中的道具键。
AdRewardService.TICKET_ITEM = "ad_ticket"

local AD_TICKET_KINDS = {
    speed = true,      -- 立即完成挂机任务（目标格式同 WatchAdCompleteTask）
    cash = true,       -- 获得资金
    starlight = true,  -- 获得星光
    cosmetic = true,   -- 解锁整容
    rename = true,     -- 获得改名次数
}

--- 归一化：旧档/快照缺 adBonus 字段时补齐，保证任何入口读到的结构一致。
function AdRewardService.NormalizeState(state)
    if type(state) ~= "table" then return state end
    local a = state.adBonus
    if type(a) ~= "table" then
        a = {}
        state.adBonus = a
    end
    a.speedDay = a.speedDay or nil
    a.speedCount = math.max(0, math.floor(tonumber(a.speedCount) or 0))
    a.cosmeticUnlocked = a.cosmeticUnlocked == true
    a.adTickets = math.max(0, math.floor(tonumber(a.adTickets) or 0))
    a.renameCharges = math.max(0, math.floor(tonumber(a.renameCharges) or 0))
    return state
end

--- 「看广告立即完成」计数跨天重置（读取时惰性触发）。
local function RefreshSpeedCount(state)
    local a = state.adBonus
    local today = Time.DayKey(Time.Now())
    if a.speedDay ~= today then
        a.speedDay = today
        a.speedCount = 0
    end
    return a
end

--- 只读信息（弹窗按钮文案 / 剩余次数展示）。
function AdRewardService.GetInfo(sim)
    local state = AdRewardService.NormalizeState(sim.state)
    local cfg = Catalogs.AD_REWARDS or {}
    local dailyLimit = math.max(0, tonumber(cfg.speedCompleteDailyLimit) or 5)
    local a = RefreshSpeedCount(state)
    local used = math.min(a.speedCount, dailyLimit)
    return {
        speedDailyLimit = dailyLimit,
        speedUsedToday = used,
        speedRemaining = math.max(0, dailyLimit - used),
        cashGain = math.max(1, tonumber(cfg.cashGain) or 10000),
        starlightGain = math.max(1, tonumber(cfg.starlightGain) or 3),
        cosmeticUnlocked = state.adBonus.cosmeticUnlocked == true,
        adTickets = state.adBonus.adTickets or 0,
        renameCharges = state.adBonus.renameCharges or 0,
    }
end

--- 发放广告券（福利中心每日/永久奖励等）。reason 非空时记录经营日志。
function AdRewardService.GrantAdTickets(sim, count, reason)
    local state = AdRewardService.NormalizeState(sim.state)
    count = math.max(0, math.floor(tonumber(count) or 0))
    if count <= 0 then return true end
    state.adBonus.adTickets = (state.adBonus.adTickets or 0) + count
    if reason and reason ~= "" then
        Shared.PushNotice(state, string.format("广告券 ×%d%s（当前 %d）", count, reason, state.adBonus.adTickets))
    end
    return true
end

--- 使用 1 张广告券：跳过广告直接获得奖励（消耗型直通，不占用「看广告立即完成」每日次数，
--- 也不计入福利进度——未真实观看广告）。
--- payload: { kind = "speed"|"cash"|"starlight"|"cosmetic", targetType?, targetId? }
---   speed 类目标格式同 WatchAdCompleteTask（SpeedUpService.ResolveTarget 支持范围）。
--- 流程：kind/库存/幂等校验 → speed 目标校验（避免无效目标白扣券）→ 扣 1 张 → 执行奖励。
function AdRewardService.UseAdTicket(sim, payload)
    payload = payload or {}
    local kind = tostring(payload.kind or "")
    if not AD_TICKET_KINDS[kind] then return Shared.Fail("广告券奖励类型无效") end
    local state = AdRewardService.NormalizeState(sim.state)

    if (state.adBonus.adTickets or 0) <= 0 then
        return Shared.Fail("广告券数量不足")
    end

    -- 幂等保护：整容已解锁时直接成功，不消耗券
    if kind == "cosmetic" and state.adBonus.cosmeticUnlocked then
        return Shared.Ok("已解锁整容", AdRewardService.GetInfo(sim))
    end

    -- 各奖励类型的执行体（校验通过后才扣券），返回奖励文案
    ---@type fun(): string
    local execute
    if kind == "speed" then
        local SpeedUpService = require("IdolCompany.Domain.SpeedUpService")
        local target, targetErr = SpeedUpService.ResolveTarget(sim, payload.targetType, payload.targetId)
        if not target then return Shared.Fail(targetErr or "加速目标无效") end
        if target.remaining <= 0 then
            return Shared.Fail(target.label .. "即将完成，无需加速")
        end
        -- 广告券直通不占每日次数；complete() 内部按任务类型调用对应 Advance*/SkipSchedule
        execute = function()
            target.complete()
            return string.format("立即完成 %s", target.label)
        end
    elseif kind == "cash" then
        execute = function()
            local amount = AdRewardService.GetInfo(sim).cashGain
            state.resources = state.resources or {}
            state.resources.cash = (tonumber(state.resources.cash) or 0) + amount
            return string.format("资金 +%d", amount)
        end
    elseif kind == "starlight" then
        execute = function()
            local amount = AdRewardService.GetInfo(sim).starlightGain
            local StarLightService = require("IdolCompany.Domain.StarLightService")
            StarLightService.Grant(sim, amount, "")
            return string.format("星光 +%d", amount)
        end
    elseif kind == "rename" then
        execute = function()
            state.adBonus.renameCharges = (state.adBonus.renameCharges or 0) + 1
            return "改名次数 +1"
        end
    else -- cosmetic
        execute = function()
            state.adBonus.cosmeticUnlocked = true
            return "解锁整容，肤色 / 刘海 / 后发 / 眼睛等部位可自由调整"
        end
    end

    state.adBonus.adTickets = state.adBonus.adTickets - 1
    Shared.PushNotice(state, string.format("使用广告券 ×1：%s（剩余 %d 张）", execute(), state.adBonus.adTickets))
    sim:_SyncLegacyViews()
    return Shared.Ok("广告券已使用", AdRewardService.GetInfo(sim))
end

--- 看广告立即完成挂机任务（不消耗加速券，每日限量）。
--- payload: { targetType, targetId } —— 目标格式同 UseSpeedUpItems。
function AdRewardService.CompleteTask(sim, payload)
    payload = payload or {}
    local SpeedUpService = require("IdolCompany.Domain.SpeedUpService")
    local state = AdRewardService.NormalizeState(sim.state)
    local target, err = SpeedUpService.ResolveTarget(sim, payload.targetType, payload.targetId)
    if not target then return Shared.Fail(err or "加速目标无效") end
    if target.remaining <= 0 then
        return Shared.Fail(target.label .. "即将完成，无需加速")
    end

    local info = AdRewardService.GetInfo(sim)
    if info.speedRemaining <= 0 then
        return Shared.Fail(string.format("今日「看广告立即完成」已用完（%d/%d），明天再来吧",
            info.speedUsedToday, info.speedDailyLimit))
    end

    -- 计数 +1 后再结算：complete() 内部按任务类型调用对应 Advance*/SkipSchedule
    local a = RefreshSpeedCount(state)
    a.speedCount = a.speedCount + 1

    target.complete()
    Shared.PushNotice(state, string.format("看广告加速完成：%s（今日 %d/%d · 不消耗加速券）",
        target.label, a.speedCount, info.speedDailyLimit))
    sim:_SyncLegacyViews()
    return Shared.Ok("广告加速完成", {
        completed = true,
        speedRemaining = info.speedRemaining - 1,
    })
end

--- 看广告获得资金。
function AdRewardService.GainCash(sim)
    local state = AdRewardService.NormalizeState(sim.state)
    local amount = AdRewardService.GetInfo(sim).cashGain
    state.resources = state.resources or {}
    state.resources.cash = (tonumber(state.resources.cash) or 0) + amount
    Shared.PushNotice(state, string.format("看广告奖励：资金 +%d（当前 %d）", amount, state.resources.cash))
    sim:_SyncLegacyViews()
    return Shared.Ok("领取成功", { gained = amount })
end

--- 看广告获得星光。
function AdRewardService.GainStarlight(sim)
    local amount = AdRewardService.GetInfo(sim).starlightGain
    local StarLightService = require("IdolCompany.Domain.StarLightService")
    local balance = StarLightService.Grant(sim, amount, "")
    Shared.PushNotice(sim.state, string.format("看广告奖励：星光 +%d（当前 %d）", amount, balance))
    sim:_SyncLegacyViews()
    return Shared.Ok("领取成功", { gained = amount, balance = balance })
end

--- 看广告解锁整容：解锁肤色/刘海/后发/眼睛等固定外形的编辑权。
--- 一次性解锁，永久生效（存 state.adBonus.cosmeticUnlocked，随云存档持久化）。
function AdRewardService.UnlockCosmetic(sim)
    local state = AdRewardService.NormalizeState(sim.state)
    if state.adBonus.cosmeticUnlocked then
        -- 幂等保护：重复回调 / 重复提交不会产生副作用
        return Shared.Ok("已解锁整容", AdRewardService.GetInfo(sim))
    end
    state.adBonus.cosmeticUnlocked = true
    Shared.PushNotice(state, "解锁整容成功：肤色 / 刘海 / 后发 / 眼睛等部位可自由调整")
    sim:_SyncLegacyViews()
    return Shared.Ok("解锁成功", AdRewardService.GetInfo(sim))
end

--- 看广告获取改名次数（+1 次，存 state.adBonus.renameCharges，随云存档持久化）。
function AdRewardService.GainRenameCharge(sim)
    local state = AdRewardService.NormalizeState(sim.state)
    state.adBonus.renameCharges = (state.adBonus.renameCharges or 0) + 1
    Shared.PushNotice(state, string.format("看广告奖励：改名次数 +1（当前 %d 次）", state.adBonus.renameCharges))
    sim:_SyncLegacyViews()
    return Shared.Ok("领取成功", AdRewardService.GetInfo(sim))
end

--- 成员改名：消耗 1 次改名机会（RenameIdol 命令，服务器权威）。
--- payload: { idolId, name }
--- 校验：成员存在且未退圈 / 名字非空且与当前不同 / 长度 ≤ 24 字符（与协议层一致，
--- 本地模式不走协议归一化，这里兜底保证两端行为一致）/ 不与其他成员重名 / 改名次数充足；
--- 同名校验同时保证按名匹配的存档恢复逻辑（GroupService.BuildRestorePayloads）不受重名干扰。
local IDOL_NAME_MAX_CHARS = 24

function AdRewardService.RenameIdol(sim, payload)
    payload = payload or {}
    local state = AdRewardService.NormalizeState(sim.state)
    local idol = state.idols and state.idols[payload.idolId]
    if not idol then return Shared.Fail("成员不存在") end
    if idol.status == "retired" then return Shared.Fail("该成员已退圈，无需改名") end
    local name = tostring(payload.name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return Shared.Fail("请填写新名字") end
    local nameLen = utf8.len(name)
    if not nameLen or nameLen > IDOL_NAME_MAX_CHARS then
        return Shared.Fail(string.format("名字最多 %d 个字符", IDOL_NAME_MAX_CHARS))
    end
    if name == idol.name then return Shared.Fail("新名字与当前名字相同") end
    for _, other in pairs(state.idols or {}) do
        if other and other.id ~= idol.id and other.name == name then
            return Shared.Fail("已有同名成员：" .. name)
        end
    end
    if (state.adBonus.renameCharges or 0) <= 0 then
        return Shared.Fail("改名次数不足，可看广告获取")
    end
    local oldName = idol.name
    state.adBonus.renameCharges = state.adBonus.renameCharges - 1
    idol.name = name
    if type(idol.appearance) == "table" then
        idol.appearance.name = name
    end
    print(string.format("[ADREWARD] 成员改名 id=%s %s -> %s remain=%d",
        tostring(idol.id), tostring(oldName), name, state.adBonus.renameCharges))
    Shared.PushNotice(state, string.format("%s 改名为 %s（剩余 %d 次）", oldName, name, state.adBonus.renameCharges))
    sim:_SyncLegacyViews()
    return Shared.Ok("已改名", { idolId = idol.id, name = name, renameCharges = state.adBonus.renameCharges })
end

return AdRewardService
