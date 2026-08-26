--[[
  CompanyGrowthService — 公司等级(1~30) / 经验 / 解锁门槛 / 每周评级(金·银·铜)

  等级经验来源：活动结算、打歌舞台结算、回归结束、练习/上课/休息（按小时）、
  歌曲制作完成、录音完成、MV 拍摄完成、专辑制作完成（见 Catalogs.COMPANY_EXP_SOURCES）。
  等级解锁：
    · 员工工位     ：工作室工位 + floor(level/5)（每 5 级 +1）
    · 高级试镜     ：高潜试镜 Lv.3 / 星级试镜 Lv.8
    · 组合规模上限 ：Lv.5 开 6 人 / Lv.12 开 7 人
    · 练习室间数   ：Lv.2 开 2 间 / Lv.6 开 3 间 / Lv.14 开 4 间
  每周评级：跨自然周时按 粉丝 / 回归表现 / 舞台分 汇总周评分，
  与竞争池（玩家 + NPC）分位对比切分金/银/铜，支持升降级。
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local Shared = require("IdolCompany.Domain.Shared")

local CompanyGrowthService = {}

local DEFAULT_COMPANY = {
    level = 1,
    exp = 0,
    rating = "none",
    lastRating = "none",
    ratingWeekKey = nil,
    weeklyScore = 0,
    weeklyScoreParts = { fans = 0, promo = 0, stage = 0 },
    ratingAt = 0,
    ratingHistory = {},
}

function CompanyGrowthService.NormalizeState(sim)
    local state = sim and sim.state
    if not state then return end
    local c = state.company
    if type(c) ~= "table" then
        c = {}
        state.company = c
    end
    for key, value in pairs(DEFAULT_COMPANY) do
        if c[key] == nil then
            c[key] = type(value) == "table" and MathUtil.DeepCopy(value) or value
        end
    end
    c.level = MathUtil.Clamp(tonumber(c.level) or 1, 1, Catalogs.COMPANY_MAX_LEVEL)
    c.exp = math.max(0, tonumber(c.exp) or 0)
    if not Catalogs.COMPANY_RATINGS[c.rating] then c.rating = "none" end
    if not Catalogs.COMPANY_RATINGS[c.lastRating] then c.lastRating = c.rating end
    c.weeklyScoreParts = type(c.weeklyScoreParts) == "table" and c.weeklyScoreParts or { fans = 0, promo = 0, stage = 0 }
    c.ratingHistory = type(c.ratingHistory) == "table" and c.ratingHistory or {}
    return c
end

--- 当前等级完整信息（供 UI）
function CompanyGrowthService.GetInfo(sim)
    local c = CompanyGrowthService.NormalizeState(sim)
    local level = c.level
    local expToNext = Catalogs.CompanyExpToNext(level)
    return {
        level = level,
        exp = c.exp,
        expToNext = expToNext,
        pct = expToNext > 0 and MathUtil.Clamp(c.exp / expToNext, 0, 1) or 1,
        isMax = level >= Catalogs.COMPANY_MAX_LEVEL,
        rating = c.rating,
        ratingDef = Catalogs.RatingDef(c.rating),
        ratingHistory = c.ratingHistory,
        weeklyScore = c.weeklyScore,
        weeklyScoreParts = c.weeklyScoreParts,
        ratingWeekKey = c.ratingWeekKey,
        ratingAt = c.ratingAt,
    }
end

--- 房间行为按小时经验：练习/上课/休息（kind 取 "practice"/"lesson"/"rest"，hours 单位小时）。
--- 返回应发放的经验值（四舍五入）；未配置或时长为 0 时返回 0。
function CompanyGrowthService.RoomActionExp(kind, hours)
    local key = kind == "rest" and "rest_hour"
        or (kind == "lesson" and "lesson_hour" or "practice_hour")
    local perHour = Catalogs.COMPANY_EXP_SOURCES[key] or 0
    if perHour <= 0 then return 0 end
    return MathUtil.Round((tonumber(hours) or 0) * perHour)
end

--- 加公司经验。opts: { silent } 为 true 时不弹升级提示（批量结算场景）。
--- 返回 { gained, leveled, from, to }
function CompanyGrowthService.AddExp(sim, amount, source, opts)
    opts = opts or {}
    local c = CompanyGrowthService.NormalizeState(sim)
    local gained = math.max(0, MathUtil.Round(tonumber(amount) or 0))
    if gained <= 0 then return { gained = 0, leveled = false } end
    c.exp = (c.exp or 0) + gained
    local from = c.level
    local leveled = false
    local maxLevel = Catalogs.COMPANY_MAX_LEVEL
    while c.level < maxLevel do
        local need = Catalogs.CompanyExpToNext(c.level)
        if need <= 0 or c.exp < need then break end
        c.exp = c.exp - need
        c.level = c.level + 1
        leveled = true
    end
    if c.level >= maxLevel then
        c.level = maxLevel
        c.exp = math.min(c.exp, Catalogs.CompanyExpToNext(maxLevel) - 1)
    end
    if leveled and not opts.silent then
        local text = string.format("公司等级提升至 Lv.%d！", c.level)
        if source and source ~= "" then
            text = string.format("%s（%s）", text, tostring(source))
        end
        Shared.PushNotice(sim.state, text)
    end
    return { gained = gained, leveled = leveled, from = from, to = c.level }
end

-- ===== 等级门槛 =====

--- 员工额外工位：已并入办公室等级曲线（默认 3 席，升级最多拓展至 20 席），不再按公司等级加成。
function CompanyGrowthService.StaffSlotsBonus(level)
    return 0
end

--- 组合规模上限：Lv.5 开 6 人，Lv.12 开 7 人
function CompanyGrowthService.GroupSizeCap(level)
    level = tonumber(level) or 1
    if level >= 12 then return 7 end
    if level >= 5 then return 6 end
    return 5
end

--- 练习室间数上限：Lv.2 开 2 间，Lv.6 开 3 间，Lv.14 开 4 间
function CompanyGrowthService.PracticeRoomCap(level)
    level = tonumber(level) or 1
    if level >= 14 then return 4 end
    if level >= 6 then return 3 end
    if level >= 2 then return 2 end
    return 1
end

--- 休息室间数上限：Lv.2 开 2 间，Lv.6 开 3 间，Lv.14 开 4 间，Lv.22 开 5 间。
function CompanyGrowthService.LoungeRoomCap(level)
    level = tonumber(level) or 1
    if level >= 22 then return 5 end
    if level >= 14 then return 4 end
    if level >= 6 then return 3 end
    if level >= 2 then return 2 end
    return 1
end

--- 试镜解锁等级：普通 1 / 高潜 3 / 星级 8
function CompanyGrowthService.AuditionUnlockLevel(tierId)
    local def = Catalogs.AUDITION[tierId]
    return def and (def.unlockLevel or 1) or 1
end

--- 解锁清单（供 UI 展示）
function CompanyGrowthService.GetUnlocks(sim)
    local c = CompanyGrowthService.NormalizeState(sim)
    local level = c.level

    local staffBonus = CompanyGrowthService.StaffSlotsBonus(level)
    local staffBonusNext = nil

    local groupCap = CompanyGrowthService.GroupSizeCap(level)
    local groupCapNext = groupCap == 5 and 5 or (groupCap == 6 and 12 or nil)

    local roomCap = CompanyGrowthService.PracticeRoomCap(level)
    local roomCapNext = roomCap == 1 and 2 or (roomCap == 2 and 6 or (roomCap == 3 and 14 or nil))
    local loungeCap = CompanyGrowthService.LoungeRoomCap(level)
    local loungeCapNext = loungeCap == 1 and 2 or (loungeCap == 2 and 6 or (loungeCap == 3 and 14 or (loungeCap == 4 and 22 or nil)))

    local auditions = {}
    for tierId, def in pairs(Catalogs.AUDITION) do
        auditions[tierId] = {
            id = tierId,
            label = def.label,
            fee = def.fee,
            unlocked = level >= (def.unlockLevel or 1),
            requireLevel = def.unlockLevel or 1,
        }
    end

    -- 情绪解锁清单：公司等级 + 资金
    local moods = {}
    for _, def in ipairs(Catalogs.MOOD_TAGS) do
        moods[def.id] = {
            id = def.id,
            name = def.name,
            unlocked = Schema.FindTag(sim.state.tags, "mood", def.id) ~= nil,
            requireLevel = def.unlockLevel or 1,
            fee = def.unlockFee or 0,
        }
    end

    return {
        level = level,
        staffSlots = {
            bonus = staffBonus,
            nextBonusAt = staffBonusNext,
        },
        groupSize = {
            cap = groupCap,
            nextCapAt = groupCapNext,
        },
        practiceRooms = {
            cap = roomCap,
            nextCapAt = roomCapNext,
        },
        loungeRooms = {
            cap = loungeCap,
            nextCapAt = loungeCapNext,
        },
        audition = auditions,
        mood = moods,
    }
end

--- 单个情绪解锁信息（供词条页面弹窗展示：需要多少等级、花费多少资金）
function CompanyGrowthService.MoodUnlockInfo(sim, moodId)
    local c = CompanyGrowthService.NormalizeState(sim)
    local def = Catalogs.FindTagDef("mood", moodId)
    if not def then return nil end
    local unlocked = Schema.FindTag(sim.state.tags, "mood", moodId) ~= nil
    local fee = tonumber(def.unlockFee) or 0
    local needLevel = tonumber(def.unlockLevel) or 1
    local level = tonumber(c.level) or 1
    local cash = sim.state.resources.cash or 0
    return {
        id = def.id,
        name = def.name,
        tip = def.tip,
        unlocked = unlocked,
        requireLevel = needLevel,
        fee = fee,
        companyLevel = level,
        levelOk = level >= needLevel,
        canAfford = cash >= fee,
        canUnlock = not unlocked and level >= needLevel and cash >= fee,
    }
end

--- 花资金解锁情绪：公司等级达标 + 资金充足
function CompanyGrowthService.UnlockMood(sim, payload)
    payload = payload or {}
    CompanyGrowthService.NormalizeState(sim)
    local moodId = payload.moodId
    local def = Catalogs.FindTagDef("mood", moodId)
    if not def then return Shared.Fail("情绪不存在") end
    if Schema.FindTag(sim.state.tags, "mood", moodId) then
        return Shared.Fail("该情绪已解锁")
    end
    local info = CompanyGrowthService.MoodUnlockInfo(sim, moodId)
    if not info.levelOk then
        return Shared.Fail(string.format("公司等级不足：需 Lv.%d（当前 Lv.%d）", info.requireLevel, info.companyLevel))
    end
    if not info.canAfford then
        return Shared.Fail(string.format("资金不足：解锁需 %d", info.fee))
    end
    if info.fee > 0 then
        sim.state.resources.cash = sim.state.resources.cash - info.fee
    end
    Schema.EnsureMoodTag(sim.state.tags, def)
    Shared.PushNotice(sim.state, string.format("已解锁情绪【%s】", def.name))
    sim:_SyncLegacyViews()
    return Shared.Ok("情绪已解锁", {
        id = def.id,
        name = def.name,
        fee = info.fee,
        cash = sim.state.resources.cash,
    })
end

-- ===== 每周评级 =====

--- 汇总本周回归表现分（进行中 + 最近结束的发行）
local function CollectPromoScore(state)
    local score = 0
    local weekStart = Time.MondayStart(state.now)
    for _, release in pairs(state.releases or {}) do
        if release.state == "published" and release.promo then
            score = score + (release.promo.sales.units or 0) * 0.15
        elseif release.state == "ended" and release.summary
            and (release.summary.endedAt or 0) >= weekStart then
            score = score + (release.summary.sales or 0) * 0.1
        end
    end
    return score
end

--- 本周公司实力评分构成（粉丝 / 回归），供公司实力榜复用
function CompanyGrowthService.WeeklyScoreParts(sim)
    local state = sim.state
    return {
        fans = MathUtil.Round((state.resources.fans or 0) * 0.5),
        promo = MathUtil.Round(CollectPromoScore(state)),
    }
end

--- 每周评级结算：粉丝 / 回归表现 → 周评分 → 与竞争池分位对比 → 金/银/铜
function CompanyGrowthService.SettleWeekly(sim)
    local state = sim.state
    local c = CompanyGrowthService.NormalizeState(sim)
    local weekKey = Time.WeekKey(state.now)
    if c.ratingWeekKey == weekKey then
        return nil -- 本周已结算
    end
    c.ratingWeekKey = weekKey

    -- 周评分两构成
    local parts = {
        fans = MathUtil.Round((state.resources.fans or 0) * 0.5),
        promo = MathUtil.Round(CollectPromoScore(state)),
    }
    local myScore = parts.fans + parts.promo

    -- 竞争池：我的周评分 vs 全服真实玩家赛季分（无 NPC 假对手）
    local pool = { { name = state.name, score = myScore, me = true } }
    local realCount = 0
    for _, real in ipairs(state.rankings.realPool or {}) do
        if not (real.me == true) then
            table.insert(pool, { name = real.name or "经纪人", score = tonumber(real.score) or 0, me = false })
            realCount = realCount + 1
        end
    end
    -- 竞争池名次：无真实玩家竞争时仅自己，视为第 1/1
    local myRank, total = 1, 1
    local newRating = "none"
    if realCount >= 1 then
        -- 有真实玩家竞争：分位评级，前 10 名奖牌（金 1-3 / 银 4-6 / 铜 7-10），低于保底分强制无奖牌
        table.sort(pool, function(a, b)
            if a.score == b.score then return tostring(a.name) < tostring(b.name) end
            return a.score > b.score
        end)
        myRank = 1
        total = #pool
        for index, entry in ipairs(pool) do
            if entry.me then myRank = index break end
        end
        if myScore >= (Catalogs.COMPANY_RATING_MIN_SCORE or 900) then
            for _, badge in ipairs(Catalogs.COMPANY_RATING_BADGES or {}) do
                if myRank >= badge.rankFrom and myRank <= badge.rankTo then
                    newRating = badge.rating
                    break
                end
            end
        end
    else
        -- 无真实玩家竞争数据：按绝对分数评级（金/银/铜阈值，仍需达到保底分）
        local absoluteBadges = {
            { score = 1600, rating = "gold" },
            { score = 1300, rating = "silver" },
            { score = 1000, rating = "bronze" },
        }
        for _, badge in ipairs(absoluteBadges) do
            if myScore >= badge.score and myScore >= (Catalogs.COMPANY_RATING_MIN_SCORE or 900) then
                newRating = badge.rating
                break
            end
        end
    end

    -- 周评级奖励：金/银/铜发放星光（招募货币）
    local StarLightService = require("IdolCompany.Domain.StarLightService")
    StarLightService.RewardWeeklyRating(sim, newRating)

    local oldRating = c.rating
    local changed = newRating ~= oldRating
    c.lastRating = oldRating
    c.rating = newRating
    c.weeklyScore = myScore
    c.weeklyScoreParts = parts
    c.ratingAt = state.now

    -- 保留最近 12 条评级历史
    table.insert(c.ratingHistory, {
        weekKey = weekKey,
        rating = newRating,
        score = myScore,
        rank = myRank,
        total = total,
        at = state.now,
    })
    if #c.ratingHistory > 12 then
        table.remove(c.ratingHistory, 1)
    end

    local def = Catalogs.RatingDef(newRating)
    local hadBadge = oldRating ~= "none"
    local hasBadge = newRating ~= "none"
    if changed then
        if not hasBadge then
            Shared.PushNotice(state, string.format("本周未进入前 10，暂未获得奖牌 · 周评分 %d（竞争池第 %d/%d）",
                myScore, myRank, total))
        elseif hadBadge then
            Shared.PushNotice(state, string.format("公司评级变化为【%s】· 周评分 %d（竞争池第 %d/%d）",
                def.label, myScore, myRank, total))
        else
            Shared.PushNotice(state, string.format("公司评级提升为【%s】· 周评分 %d（竞争池第 %d/%d）",
                def.label, myScore, myRank, total))
        end
    elseif hasBadge then
        Shared.PushNotice(state, string.format("本周评级维持【%s】· 周评分 %d（竞争池第 %d/%d）",
            def.label, myScore, myRank, total))
    else
        Shared.PushNotice(state, string.format("本周未进入前 10，暂无奖牌 · 周评分 %d（竞争池第 %d/%d）",
            myScore, myRank, total))
    end

    return {
        oldRating = oldRating,
        newRating = newRating,
        changed = changed,
        score = myScore,
        parts = parts,
        rank = myRank,
        total = total,
    }
end

--- 评级只读信息（供 UI / 报告页）
function CompanyGrowthService.GetRating(sim)
    local info = CompanyGrowthService.GetInfo(sim)
    return {
        rating = info.rating,
        ratingDef = info.ratingDef,
        lastRating = info.ratingHistory[#info.ratingHistory] and info.ratingHistory[#info.ratingHistory].rating or info.rating,
        weeklyScore = info.weeklyScore,
        parts = info.weeklyScoreParts,
        weekKey = info.ratingWeekKey,
        ratingAt = info.ratingAt,
        history = info.ratingHistory,
    }
end

return CompanyGrowthService
