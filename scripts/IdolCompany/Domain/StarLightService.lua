--[[
  StarLightService — 星光货币
  用途：试镜开场费（招募专用）
  获取：每日登录奖励 / 榜单奖励（公司周评级 + 打歌舞台上榜）/ 资金兑换（每日限量）
  所有"每日"判定均使用现实时间（os.time()），与游戏内时间线解耦。
]]

local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")

local StarLightService = {}

--- 归一化：旧档/快照缺 starlight 字段时补齐，保证任何入口读到的结构一致。
function StarLightService.NormalizeState(state)
    if type(state) ~= "table" then return state end
    state.resources = state.resources or {}
    state.resources.starlight = math.max(0, tonumber(state.resources.starlight) or 0)
    state.starlight = state.starlight or {}
    state.starlight.lastLoginDay = state.starlight.lastLoginDay or nil
    state.starlight.exchangeDay = state.starlight.exchangeDay or nil
    state.starlight.exchangeCount = tonumber(state.starlight.exchangeCount) or 0
    return state
end

local function Config()
    return Catalogs.STARLIGHT or {}
end

--- 当前星光余额
function StarLightService.GetBalance(state)
    state = StarLightService.NormalizeState(state)
    return state.resources.starlight
end

--- 发放星光（内部）。reason 非空时记录经营日志。
function StarLightService.Grant(sim, amount, reason)
    local state = StarLightService.NormalizeState(sim.state)
    local add = math.max(0, math.floor(tonumber(amount) or 0))
    if add <= 0 then return state.resources.starlight end
    state.resources.starlight = state.resources.starlight + add
    if reason and reason ~= "" then
        Shared.PushNotice(state, string.format("星光 +%d%s（当前 %d）", add, reason, state.resources.starlight))
    end
    return state.resources.starlight
end

--- 扣减星光（试镜开场等）。余额不足返回 nil。
function StarLightService.Spend(state, amount)
    state = StarLightService.NormalizeState(state)
    local need = math.max(0, math.floor(tonumber(amount) or 0))
    if state.resources.starlight < need then return nil end
    state.resources.starlight = state.resources.starlight - need
    return state.resources.starlight
end

--- 每日登录奖励：按现实日期判定，同一天只发一次；新档/新一天首次进入自动发放。
function StarLightService.MaybeDailyLogin(sim)
    local state = StarLightService.NormalizeState(sim.state)
    local today = Time.DayKey(os.time())
    if state.starlight.lastLoginDay == today then
        return { granted = false, balance = state.resources.starlight }
    end
    state.starlight.lastLoginDay = today
    local amount = tonumber(Config().loginDaily) or 10
    local balance = StarLightService.Grant(sim, amount, "（每日登录奖励）")
    Shared.PushNotice(state, string.format("每日登录奖励：星光 +%d（当前 %d）", amount, balance))
    return { granted = true, amount = amount, balance = balance }
end

--- 资金兑换星光：每日限量（按现实日期重置）。count 支持一次兑换多份。
function StarLightService.Exchange(sim, count)
    local state = StarLightService.NormalizeState(sim.state)
    local ex = Config().exchange or {}
    local perUse = math.max(1, tonumber(ex.perUse) or 10)
    local cashCost = math.max(1, tonumber(ex.cashCost) or 10000)
    local dailyLimit = math.max(1, tonumber(ex.dailyLimit) or 5)
    count = math.max(1, math.floor(tonumber(count) or 1))
    local today = Time.DayKey(os.time())
    if state.starlight.exchangeDay ~= today then
        state.starlight.exchangeDay = today
        state.starlight.exchangeCount = 0
    end
    local remaining = math.max(0, dailyLimit - state.starlight.exchangeCount)
    if count > remaining then
        return Shared.Fail(string.format("今日兑换已达上限（%d/%d），还可兑换 %d 次", state.starlight.exchangeCount, dailyLimit, remaining))
    end
    local totalCost = cashCost * count
    if state.resources.cash < totalCost then
        return Shared.Fail(string.format("资金不足：兑换 %d 份星光需 %d 资金（当前 %d）", count, totalCost, state.resources.cash))
    end
    state.resources.cash = state.resources.cash - totalCost
    state.starlight.exchangeCount = state.starlight.exchangeCount + count
    local gained = perUse * count
    local balance = StarLightService.Grant(sim, gained, "（资金兑换）")
    Shared.PushNotice(state, string.format("兑换成功：资金 -%d → 星光 +%d（今日 %d/%d，当前星光 %d）",
        totalCost, gained, state.starlight.exchangeCount, dailyLimit, balance))
    if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
    return Shared.Ok("兑换成功", {
        gained = gained,
        cash = state.resources.cash,
        balance = balance,
        exchangeCount = state.starlight.exchangeCount,
        dailyLimit = dailyLimit,
    })
end

--- 打歌舞台上榜奖励：music_show 结算按名次发放（前 10 名有奖，一位最多）。
function StarLightService.RewardShowRank(sim, rank, showName)
    rank = tonumber(rank) or 0
    local amount = tonumber(0)
    for _, band in ipairs(Config().showRank or {}) do
        if rank >= (band.from or 0) and rank <= (band.to or 0) then
            amount = tonumber(band.amount) or 0
            break
        end
    end
    if amount <= 0 then return 0 end
    StarLightService.Grant(sim, amount, string.format("（%s 上榜奖励）", showName or "打歌舞台"))
    return amount
end

--- 周评级结算奖励：金/银/铜 → 星光。
function StarLightService.RewardWeeklyRating(sim, rating)
    rating = tostring(rating or "")
    local amount = tonumber((Config().weeklyRating or {})[rating]) or 0
    if amount <= 0 then return 0 end
    local def = Catalogs.RatingDef and Catalogs.RatingDef(rating) or nil
    local label = (def and def.label) or rating
    local balance = StarLightService.Grant(sim, amount, string.format("（本周评级 %s）", label))
    Shared.PushNotice(sim.state, string.format("本周评级【%s】：星光 +%d（当前 %d）", label, amount, balance))
    return amount
end

--- 只读信息（资源弹窗/页面）：余额 + 每日兑换状态 + 获取配置。
function StarLightService.GetInfo(sim)
    local state = StarLightService.NormalizeState(sim.state)
    local ex = Config().exchange or {}
    local dailyLimit = math.max(1, tonumber(ex.dailyLimit) or 5)
    local today = Time.DayKey(os.time())
    if state.starlight.exchangeDay ~= today then
        state.starlight.exchangeDay = today
        state.starlight.exchangeCount = 0
    end
    local rating = "none"
    if sim.state and sim.state.company then
        rating = sim.state.company.rating or "none"
    end
    return {
        balance = state.resources.starlight,
        exchange = {
            perUse = math.max(1, tonumber(ex.perUse) or 10),
            cashCost = math.max(1, tonumber(ex.cashCost) or 10000),
            dailyLimit = dailyLimit,
            count = state.starlight.exchangeCount,
            remaining = math.max(0, dailyLimit - state.starlight.exchangeCount),
        },
        loginDaily = tonumber(Config().loginDaily) or 10,
        weeklyRating = Config().weeklyRating or {},
        showRank = Config().showRank or {},
        currentRating = rating,
    }
end

return StarLightService
