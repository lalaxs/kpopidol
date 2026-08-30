--[[
  WelfareService — 看广告福利
  入口：房间页左侧「福利」按钮 → 福利弹窗。
  每日福利：每日看广告计数（上限 7），档位 1/3/5/7 达标后可领取加速券奖励。
  永久福利：累计看广告数，节点 20/40/60/80/100 领取后永久生效：
    20 → 每日可领取 3 星光
    40 → 每日赠送加速券礼包
    60 → 资金获取 +10%
    80 → 粉丝获取 +10%
    100 → 每日福利默认解锁全部档位
  所有「每日」判定使用现实时间（Time.RealNow()，优先引擎权威时间源），与游戏内时间线解耦（同 StarLightService）。
]]

local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")

local WelfareService = {}

local function Config()
    return Catalogs.WELFARE or {}
end

local function Today()
    return Time.DayKey(Time.Now())
end

--- 归一化：旧档/快照缺 welfare 字段时补齐，保证任何入口读到的结构一致。
function WelfareService.NormalizeState(state)
    if type(state) ~= "table" then return state end
    local w = state.welfare
    if type(w) ~= "table" then
        w = {}
        state.welfare = w
    end
    w.dailyDay = w.dailyDay or nil
    w.dailyCount = math.max(0, math.floor(tonumber(w.dailyCount) or 0))
    if type(w.dailyClaimed) ~= "table" then w.dailyClaimed = {} end
    w.totalCount = math.max(0, math.floor(tonumber(w.totalCount) or 0))
    if type(w.totalClaimed) ~= "table" then w.totalClaimed = {} end
    w.starDay = w.starDay or nil
    w.ticketDay = w.ticketDay or nil
    return state
end

--- 每日计数是否跨天：是则重置（读取/记录时调用）。
local function RefreshDaily(state)
    local w = state.welfare
    local today = Today()
    if w.dailyDay ~= today then
        w.dailyDay = today
        w.dailyCount = 0
        w.dailyClaimed = {}
    end
    return w
end

--- 永久节点是否已激活（已领取节点奖励）。
function WelfareService.IsUnlocked(state, node)
    state = WelfareService.NormalizeState(state)
    local w = state.welfare
    return (w.totalClaimed and w.totalClaimed[node] == true) or false
end

--- 每日福利有效进度（节点100 解锁后直接视为满额）。
function WelfareService.EffectiveDailyCount(state)
    state = WelfareService.NormalizeState(state)
    local w = state.welfare
    local cfg = Config()
    if w.totalClaimed and w.totalClaimed[cfg.fullUnlockNode or 100] then
        return cfg.dailyMax or 7
    end
    return math.min(w.dailyCount or 0, cfg.dailyMax or 7)
end

--- 每日档位是否已达成（节点100 解锁后所有档位直接达成）。
function WelfareService.IsDailyTierReached(state, count)
    state = WelfareService.NormalizeState(state)
    local w = state.welfare
    local cfg = Config()
    if w.totalClaimed and w.totalClaimed[cfg.fullUnlockNode or 100] then
        return true
    end
    return (w.dailyCount or 0) >= (tonumber(count) or 0)
end

--- 资金获取系数（节点60 已领取 → +10%）。
function WelfareService.CashMul(state)
    local cfg = Config()
    if WelfareService.IsUnlocked(state, cfg.cashNode or 60) then
        return 1 + (tonumber(cfg.cashBonusMul) or 0.10)
    end
    return 1
end

--- 粉丝获取系数（节点80 已领取 → +10%）。
function WelfareService.FanMul(state)
    local cfg = Config()
    if WelfareService.IsUnlocked(state, cfg.fanNode or 80) then
        return 1 + (tonumber(cfg.fanBonusMul) or 0.10)
    end
    return 1
end

--- 应用资金加成：收入计算处调用（如回归销量收入）。
--- @return number 加成后的金额
function WelfareService.ApplyCashGain(sim, amount)
    return (tonumber(amount) or 0) * WelfareService.CashMul(sim.state)
end

--- 应用粉丝加成：涨粉计算处调用（如回归带粉/打歌涨粉）。
--- @return number 加成后的粉丝数
function WelfareService.ApplyFanGain(sim, amount)
    return (tonumber(amount) or 0) * WelfareService.FanMul(sim.state)
end

--- 记录一次完整观看的广告（客户端广告成功回调后调用）。
function WelfareService.RecordAd(sim)
    local state = WelfareService.NormalizeState(sim.state)
    local cfg = Config()
    local w = RefreshDaily(state)
    local dailyMax = math.max(1, cfg.dailyMax or 7)
    w.dailyCount = math.min(w.dailyCount + 1, dailyMax)
    w.totalCount = w.totalCount + 1
    Shared.PushNotice(state, string.format("福利进度：今日广告 %d/%d · 累计 %d",
        w.dailyCount, dailyMax, w.totalCount))
    if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
    return Shared.Ok("广告观看已记录", WelfareService.GetInfo(sim))
end

--- 发放条目奖励表（items: { [itemId] = count }），返回文案列表。
--- 支持：加速券（SPEED_UP_ITEMS）/ 广告券（AdRewardService.TICKET_ITEM = "ad_ticket"）。
local function GrantWelfareItems(sim, items)
    local AdRewardService = require("IdolCompany.Domain.AdRewardService")
    local SpeedUpService = require("IdolCompany.Domain.SpeedUpService")
    local texts = {}
    for itemId, count in pairs(items or {}) do
        if itemId == AdRewardService.TICKET_ITEM then
            AdRewardService.GrantAdTickets(sim, count, "")
            table.insert(texts, string.format("广告券×%d", count))
        else
            SpeedUpService.Grant(sim, itemId, count, "")
            local itemDef = Catalogs.SPEED_UP_ITEMS[itemId]
            table.insert(texts, string.format("%s×%d", (itemDef and itemDef.label) or tostring(itemId), count))
        end
    end
    return texts
end

--- 领取福利奖励。
--- payload: { scope = "daily" | "permanent" | "daily_bonus", key = 档位|节点|"star"|"ticket" }
function WelfareService.Claim(sim, payload)
    payload = payload or {}
    local state = WelfareService.NormalizeState(sim.state)
    local cfg = Config()
    local w = RefreshDaily(state)
    local scope = payload.scope

    -- 每日福利：档位达标领取加速券
    if scope == "daily" then
        local tier = tonumber(payload.key)
        local def
        for _, t in ipairs(cfg.dailyTiers or {}) do
            if t.count == tier then def = t break end
        end
        if not def then return Shared.Fail("未知福利档位") end
        if w.dailyClaimed[tier] then return Shared.Fail("该档位奖励已领取") end
        if not WelfareService.IsDailyTierReached(state, tier) then
            local dailyMax = cfg.dailyMax or 7
            return Shared.Fail(string.format("今日广告 %d/%d，还差 %d 次解锁该档位",
                w.dailyCount, dailyMax, math.max(0, tier - w.dailyCount)))
        end
        w.dailyClaimed[tier] = true
        local texts = GrantWelfareItems(sim, def.items or {})
        Shared.PushNotice(state, "每日福利已领取：" .. table.concat(texts, "、"))
        if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
        -- 成功 message 携带奖励明细（会话层/客户端飘字直接展示）
        return Shared.Ok("已领取：" .. table.concat(texts, "、"), WelfareService.GetInfo(sim))
    end

    -- 永久福利：达成节点领取，领取后永久生效
    if scope == "permanent" then
        local node = tonumber(payload.key)
        local def
        for _, n in ipairs(cfg.permanentNodes or {}) do
            if n.node == node then def = n break end
        end
        if not def then return Shared.Fail("未知永久节点") end
        if w.totalClaimed[node] then return Shared.Fail("该节点奖励已领取") end
        if w.totalCount < node then
            return Shared.Fail(string.format("累计广告 %d/%d，还差 %d 次解锁该节点",
                w.totalCount, node, node - w.totalCount))
        end
        w.totalClaimed[node] = true
        -- 节点附带的一次性道具奖励（如节点 100 的广告券×99）
        local itemTexts = GrantWelfareItems(sim, def.items or {})
        if #itemTexts > 0 then
            Shared.PushNotice(state, "节点奖励：" .. table.concat(itemTexts, "、"))
        end
        Shared.PushNotice(state, "永久福利已解锁：" .. tostring(def.label))
        if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
        -- 成功 message 携带奖励明细（会话层/客户端飘字直接展示）
        local message
        if #itemTexts > 0 then
            message = "已领取节点奖励：" .. tostring(def.label) .. "（" .. table.concat(itemTexts, "、") .. "）"
        else
            message = "永久福利已解锁：" .. tostring(def.label)
        end
        return Shared.Ok(message, WelfareService.GetInfo(sim))
    end

    -- 永久节点带来的每日领取（20 星光 / 40 加速券）
    if scope == "daily_bonus" then
        local kind = payload.key
        local today = Today()
        if kind == "star" then
            if not WelfareService.IsUnlocked(state, cfg.starNode or 20) then
                return Shared.Fail("需先领取永久节点「每日可领取 3 星光」")
            end
            if w.starDay == today then return Shared.Fail("今日星光奖励已领取") end
            w.starDay = today
            local StarLightService = require("IdolCompany.Domain.StarLightService")
            local amount = math.max(1, math.floor(tonumber(cfg.starDaily) or 3))
            local balance = StarLightService.Grant(sim, amount, "（福利·每日星光）")
            Shared.PushNotice(state, string.format("福利·每日星光：星光 +%d（当前 %d）", amount, balance))
            if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
            return Shared.Ok(string.format("已领取每日星光 ×%d", amount), WelfareService.GetInfo(sim))
        elseif kind == "ticket" then
            if not WelfareService.IsUnlocked(state, cfg.ticketNode or 40) then
                return Shared.Fail("需先领取永久节点「每日赠送加速券 + 广告券」")
            end
            if w.ticketDay == today then return Shared.Fail("今日加速券 + 广告券礼包已领取") end
            w.ticketDay = today
            -- 每日礼包：加速券 + 广告券（ticketDaily，按现实日期刷新）
            local texts = GrantWelfareItems(sim, cfg.ticketDaily or {})
            Shared.PushNotice(state, "福利·每日礼包已发放：" .. table.concat(texts, "、"))
            if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
            return Shared.Ok("已领取每日礼包：" .. table.concat(texts, "、"), WelfareService.GetInfo(sim))
        else
            return Shared.Fail("未知每日奖励")
        end
    end

    return Shared.Fail("未知福利类型")
end

--- 只读信息（福利弹窗/入口角标构建）。
function WelfareService.GetInfo(sim)
    local state = WelfareService.NormalizeState(sim.state)
    local cfg = Config()
    local w = RefreshDaily(state)
    local dailyMax = math.max(1, cfg.dailyMax or 7)

    -- 每日档位列表
    local tiers = {}
    for _, t in ipairs(cfg.dailyTiers or {}) do
        table.insert(tiers, {
            count = t.count,
            label = t.label,
            items = t.items,
            claimed = w.dailyClaimed[t.count] == true,
            reached = WelfareService.IsDailyTierReached(state, t.count),
        })
    end

    -- 永久节点列表
    local nodes = {}
    for _, n in ipairs(cfg.permanentNodes or {}) do
        table.insert(nodes, {
            node = n.node,
            label = n.label,
            items = n.items,
            claimed = w.totalClaimed[n.node] == true,
            reached = w.totalCount >= n.node,
        })
    end

    -- 永久节点带来的每日领取状态
    local today = Today()
    local dailyBonus = {
        star = {
            unlocked = WelfareService.IsUnlocked(state, cfg.starNode or 20),
            claimedToday = w.starDay == today,
        },
        ticket = {
            unlocked = WelfareService.IsUnlocked(state, cfg.ticketNode or 40),
            claimedToday = w.ticketDay == today,
        },
    }

    -- 可领取数量（入口角标）：每日未领档位 + 永久未领节点 + 每日奖励未领
    local claimable = 0
    for _, t in ipairs(tiers) do
        if not t.claimed and t.reached then claimable = claimable + 1 end
    end
    for _, n in ipairs(nodes) do
        if not n.claimed and n.reached then claimable = claimable + 1 end
    end
    if dailyBonus.star.unlocked and not dailyBonus.star.claimedToday then claimable = claimable + 1 end
    if dailyBonus.ticket.unlocked and not dailyBonus.ticket.claimedToday then claimable = claimable + 1 end

    return {
        daily = {
            max = dailyMax,
            count = WelfareService.EffectiveDailyCount(state),
            rawCount = w.dailyCount,
            fullUnlocked = w.totalClaimed[cfg.fullUnlockNode or 100] == true,
            tiers = tiers,
        },
        permanent = {
            total = w.totalCount,
            nodes = nodes,
        },
        dailyBonus = dailyBonus,
        cashMul = WelfareService.CashMul(state),
        fanMul = WelfareService.FanMul(state),
        claimable = claimable,
    }
end

return WelfareService
