--[[ DEPRECATED / ARCHIVED — DO NOT REQUIRE
  旧企划/部门升级/一键发行模型，已于 2026-08 作废。
  现行主路径：IdolCompany.Domain.SimulationFacade
  规格：docs/玩法规则.md + docs/design/system-spec.md
  拆分清单：docs/design/refactor-plan.md
]]

local Simulation = {}
Simulation.__index = Simulation

local ROLES = {
    { key = "leader", label = "队长", stat = "variety" },
    { key = "vocal", label = "主唱", stat = "vocal" },
    { key = "dance", label = "主舞", stat = "dance" },
    { key = "rap", label = "主Rap", stat = "rap" },
    { key = "center", label = "中心", stat = "stage" },
}

local STYLES = { "清爽流行", "复古舞曲", "梦幻抒情", "强烈嘻哈" }
local CONCEPTS = {
    { id = "campus", name = "青春校园", style = "清爽流行", label = "清新与群像感" },
    { id = "summer", name = "夏日活力", style = "清爽流行", label = "明亮节奏与传播" },
    { id = "dream", name = "梦幻浪漫", style = "梦幻抒情", label = "声乐与视觉氛围" },
    { id = "arena", name = "强势竞技", style = "强烈嘻哈", label = "舞台张力与 Rap" },
}
local PROMOTION_ROUTES = {
    { id = "digital", name = "数字传播", label = "提升独立听众" },
    { id = "fandom", name = "粉丝动员", label = "提升实体销量" },
    { id = "stage", name = "舞台曝光", label = "提升舞台与综合榜" },
}
local FIRST_NAMES = { "安然", "知夏", "若琳", "以晴", "星妍", "可颂", "芷晴", "悠真", "静仪", "澄心" }
local LAST_NAMES = { "林", "沈", "许", "苏", "顾", "陆", "程", "乔", "白", "夏" }
local TEAM_TYPES = { "女子团体", "男子团体" }
local TEAM_COLORS = { "薄荷绿", "珊瑚粉", "星空蓝", "柠檬黄" }
local TEAM_FANDOMS = { "LIT", "SPARK", "WAVE", "GLOW" }
local TEAM_SLOGANS = { "一起点亮每一刻", "让舞台回应热爱", "把心跳写成旋律", "今天也向光而行" }
local MUSIC_SHOWS = {
    { id = "soundwave", name = "声浪舞台", focus = "音源优先", digital = 0.55, sales = 0.10, stage = 0.15, quality = 0.10, fandom = 0.10 },
    { id = "spotlight", name = "聚光焦点", focus = "综合均衡", digital = 0.35, sales = 0.20, stage = 0.20, quality = 0.15, fandom = 0.10 },
    { id = "encore", name = "安可冠军", focus = "舞台与粉丝", digital = 0.25, sales = 0.15, stage = 0.30, quality = 0.10, fandom = 0.20 },
}

local DAY_SECONDS = 300
local PROJECT_DURATION_SECONDS = 900
local MAX_MEMBERS = 4
local CANDIDATE_COUNT = 5
local FAVORITE_LIMIT = 2
local AUDITION_COST = 1500
local REFRESH_BASE_COST = 5000
local REFRESH_COST_STEP = 3000
local PHYSICAL_UNIT_COST = 70
local PHYSICAL_UNIT_PRICE = 160
local REPRINT_BATCH_SIZE = 300
local PROMOTION_BOOST_COST = 12000
local STAGE_EXPOSURE_COST = 18000
local PROMOTION_BOOST_DURATION = DAY_SECONDS * 2
local STAGE_EXPOSURE_DURATION = DAY_SECONDS
local COMPANY_OVERHEAD = 6000
local CASH_SAFETY_DAYS = 3
local COMPANY_LEVELS = {
    { level = 1, name = "练习生工作室", reputationRequired = 0 },
    { level = 2, name = "独立经纪公司", reputationRequired = 500 },
    { level = 3, name = "成长型厂牌", reputationRequired = 1400 },
    { level = 4, name = "头部娱乐公司", reputationRequired = 3000 },
    { level = 5, name = "行业领军公司", reputationRequired = 5500 },
}
local DEPARTMENTS = {
    production = {
        name = "制作部", unlockCompanyLevel = 1,
        tiers = {
            { cost = 18000, reputationRequired = 0, effect = "制作任务耗时 -6%" },
            { cost = 36000, reputationRequired = 900, effect = "制作任务耗时 -12%" },
            { cost = 68000, reputationRequired = 2800, effect = "制作任务耗时 -18%" },
        },
    },
    promotion = {
        name = "宣传部", unlockCompanyLevel = 2,
        tiers = {
            { cost = 24000, reputationRequired = 500, effect = "数字宣传效果 +10%，费用 -8%" },
            { cost = 48000, reputationRequired = 1700, effect = "数字宣传效果 +20%，费用 -16%" },
            { cost = 82000, reputationRequired = 3800, effect = "数字宣传效果 +30%，费用 -24%" },
        },
    },
    distribution = {
        name = "发行部", unlockCompanyLevel = 3,
        tiers = {
            { cost = 30000, reputationRequired = 1400, effect = "首批与追加产量 +12%，单张成本 -6%" },
            { cost = 58000, reputationRequired = 3000, effect = "首批与追加产量 +24%，单张成本 -12%" },
            { cost = 98000, reputationRequired = 5500, effect = "首批与追加产量 +36%，单张成本 -18%" },
        },
    },
}

local function Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function Round(value)
    return math.floor(value + 0.5)
end

local function Average(members, stat)
    if #members == 0 then return 0 end
    local total = 0
    for _, member in ipairs(members) do total = total + member.stats[stat] end
    return total / #members
end

function Simulation.New()
    local self = setmetatable({}, Simulation)
    self:Init()
    return self
end

function Simulation:Init()
    self.companyName = "LUMEN 方块娱乐"
    self.day, self.dayElapsed = 1, 0
    self.cash, self.fans = 180000, 120
    self.reputation = 0
    self.companyLevel = 1
    self.departments = { production = 0, promotion = 0, distribution = 0 }
    self.candidates, self.favoriteCandidates, self.members = {}, {}, {}
    self.freeRefreshUsed = false
    self.paidRefreshCount = 0
    self.nextCandidateId = 1
    self.team = nil
    self.project = nil
    self.releaseHistory, self.inventory = {}, {}
    self.notice = "先在招募页签签约至少两名练习生，然后前往大厅的练习室组建团体。"
    for index = 1, CANDIDATE_COUNT do
        self.candidates[index] = self:RandomCandidate()
    end
end

function Simulation:SetPlayerProfile(profile)
    self.playerProfile = profile
    if profile and profile.company and profile.company.name then
        self.companyName = profile.company.name
    end
end

function Simulation:GetManagerName()
    return self.playerProfile and self.playerProfile.manager and self.playerProfile.manager.name or "经纪人"
end

function Simulation:GetDayProgress()
    return self.dayElapsed / DAY_SECONDS
end

function Simulation:GetTimeText()
    local remainSeconds = math.max(0, math.ceil(DAY_SECONDS - self.dayElapsed))
    local remainMinutes = math.ceil(remainSeconds / 60)
    return "第 " .. self.day .. " 天 · 距日结 " .. remainMinutes .. " 分钟"
end

function Simulation:GetConcepts()
    return CONCEPTS
end

function Simulation:GetPromotionRoutes()
    return PROMOTION_ROUTES
end

function Simulation:GetMusicShows()
    return MUSIC_SHOWS
end

function Simulation:CalculateMusicShowScores(release)
    local scores = {}
    local stageValue = release.quality + (release.stageExposureRemaining > 0 and 25 or 0) + release.stageExposureCount * 8
    local fandomValue = self.fans + release.sales * 0.25
    for _, show in ipairs(MUSIC_SHOWS) do
        local digitalScore = Clamp(release.listeners / 5000, 0, 100) * show.digital
        local salesScore = Clamp(release.sales / 1500, 0, 100) * show.sales
        local stageScore = Clamp(stageValue, 0, 100) * show.stage
        local qualityScore = Clamp(release.quality, 0, 100) * show.quality
        local fandomScore = Clamp(fandomValue / 2000, 0, 100) * show.fandom
        local total = Round((digitalScore + salesScore + stageScore + qualityScore + fandomScore) * 10)
        table.insert(scores, {
            id = show.id,
            name = show.name,
            focus = show.focus,
            total = total,
            digital = Round(digitalScore * 10),
            sales = Round(salesScore * 10),
            stage = Round(stageScore * 10),
            quality = Round(qualityScore * 10),
            fandom = Round(fandomScore * 10),
        })
    end
    return scores
end

function Simulation:UpdateReleaseMusicShowScores(release)
    release.musicShowScores = self:CalculateMusicShowScores(release)
    local bestRank = 100
    for _, score in ipairs(release.musicShowScores) do
        score.rank = Clamp(21 - math.floor(score.total / 50), 1, 20)
        bestRank = math.min(bestRank, score.rank)
    end
    release.bestShowRank = bestRank
end

function Simulation:GetCompanyGrowthSummary()
    local current = COMPANY_LEVELS[self.companyLevel]
    local nextLevel = COMPANY_LEVELS[self.companyLevel + 1]
    return {
        level = self.companyLevel,
        name = current.name,
        reputation = self.reputation,
        currentRequired = current.reputationRequired,
        nextRequired = nextLevel and nextLevel.reputationRequired or current.reputationRequired,
        isMaxLevel = nextLevel == nil,
    }
end

function Simulation:GetDepartmentUpgradeOptions()
    local options = {}
    for _, departmentId in ipairs({ "production", "promotion", "distribution" }) do
        local definition = DEPARTMENTS[departmentId]
        local level = self.departments[departmentId]
        local nextTier = definition.tiers[level + 1]
        local unlocked = self.companyLevel >= definition.unlockCompanyLevel
        table.insert(options, {
            id = departmentId,
            name = definition.name,
            level = level,
            maxLevel = #definition.tiers,
            unlocked = unlocked,
            unlockCompanyLevel = definition.unlockCompanyLevel,
            currentEffect = level > 0 and definition.tiers[level].effect or "尚未投资",
            nextCost = nextTier and nextTier.cost or 0,
            nextReputationRequired = nextTier and nextTier.reputationRequired or 0,
            nextEffect = nextTier and nextTier.effect or "已满级",
            isMaxLevel = nextTier == nil,
        })
    end
    return options
end

function Simulation:AddReputation(amount, reason)
    local gained = math.max(0, Round(amount))
    if gained <= 0 then return false end
    self.reputation = self.reputation + gained
    local oldLevel = self.companyLevel
    while self.companyLevel < #COMPANY_LEVELS and self.reputation >= COMPANY_LEVELS[self.companyLevel + 1].reputationRequired do
        self.companyLevel = self.companyLevel + 1
    end
    if self.companyLevel > oldLevel then
        self.notice = "公司声望 +" .. gained .. "（" .. reason .. "），晋升为「" .. COMPANY_LEVELS[self.companyLevel].name .. "」。"
    else
        self.notice = "公司声望 +" .. gained .. "（" .. reason .. "）。"
    end
    return self.companyLevel > oldLevel
end

function Simulation:UpgradeDepartment(departmentId)
    local definition = DEPARTMENTS[departmentId]
    if not definition then return false, "未找到该部门。" end
    if self.companyLevel < definition.unlockCompanyLevel then
        return false, definition.name .. " 需要公司达到 Lv." .. definition.unlockCompanyLevel .. " 后解锁。"
    end
    local level = self.departments[departmentId]
    local nextTier = definition.tiers[level + 1]
    if not nextTier then return false, definition.name .. " 已满级。" end
    if self.reputation < nextTier.reputationRequired then
        return false, "声望不足，需要 " .. nextTier.reputationRequired .. " 点。"
    end
    if self.cash < nextTier.cost then return false, "现金不足，无法完成部门升级。" end
    self.cash = self.cash - nextTier.cost
    self.departments[departmentId] = level + 1
    self.notice = definition.name .. " 升至 Lv." .. self.departments[departmentId] .. "：" .. nextTier.effect .. "。"
    return true, self.notice
end

function Simulation:GetProductionDurationMultiplier()
    return 1 - self.departments.production * 0.06
end

function Simulation:GetPromotionCostMultiplier()
    return 1 - self.departments.promotion * 0.08
end

function Simulation:GetPromotionEffectMultiplier()
    return 1 + self.departments.promotion * 0.10
end

function Simulation:GetDistributionBatchMultiplier()
    return 1 + self.departments.distribution * 0.12
end

function Simulation:GetPhysicalUnitCost()
    return Round(PHYSICAL_UNIT_COST * (1 - self.departments.distribution * 0.06))
end

function Simulation:GetDailyFixedCosts()
    local payroll = 0
    for _, member in ipairs(self.members) do payroll = payroll + member.salary end
    return payroll + COMPANY_OVERHEAD, payroll, COMPANY_OVERHEAD
end

function Simulation:GetFinancialSummary()
    local dailyFixedCost, payroll, overhead = self:GetDailyFixedCosts()
    local safetyLine = dailyFixedCost * CASH_SAFETY_DAYS
    local projectedDays = dailyFixedCost > 0 and math.floor(self.cash / dailyFixedCost) or 0
    return {
        cash = self.cash,
        dailyFixedCost = dailyFixedCost,
        payroll = payroll,
        overhead = overhead,
        safetyLine = safetyLine,
        projectedDays = projectedDays,
        isBelowSafetyLine = self.cash < safetyLine,
    }
end

function Simulation:GetCompanyAlerts()
    local alerts = {}
    local finance = self:GetFinancialSummary()
    if finance.isBelowSafetyLine then
        table.insert(alerts, { level = "danger", text = "现金低于 " .. CASH_SAFETY_DAYS .. " 日安全线，建议暂停高风险投入。" })
    elseif finance.projectedDays <= 5 then
        table.insert(alerts, { level = "warning", text = "现金仅可覆盖约 " .. finance.projectedDays .. " 日固定支出。" })
    end
    if self.project and self.project.status == "待发行" then
        table.insert(alerts, { level = "info", text = "回归制作已完成，等待你决定发行时机。" })
    end
    for _, item in ipairs(self.inventory) do
        if item.stock <= 80 and item.stock > 0 then
            table.insert(alerts, { level = "warning", text = item.title .. " 库存偏低，可考虑追加生产。" })
            break
        end
    end
    for _, member in ipairs(self.members) do
        if (member.fatigue or 0) >= 75 then
            table.insert(alerts, { level = "warning", text = member.name .. " 处于高疲劳状态，可能影响下一次回归表现。" })
            break
        end
    end
    return alerts
end

function Simulation:GetRefreshCost()
    if not self.freeRefreshUsed then return 0 end
    return REFRESH_BASE_COST + self.paidRefreshCount * REFRESH_COST_STEP
end

function Simulation:GetRecruitmentStatus()
    return {
        freeRefreshAvailable = not self.freeRefreshUsed,
        refreshCost = self:GetRefreshCost(),
        favorites = #self.favoriteCandidates,
        favoriteLimit = FAVORITE_LIMIT,
        auditionCost = AUDITION_COST,
    }
end

function Simulation:RandomCandidate()
    local index = self.nextCandidateId
    self.nextCandidateId = self.nextCandidateId + 1
    local specialty = ((self.day + index - 2) % #ROLES) + 1
    local stats = {}
    for _, stat in ipairs({ "vocal", "dance", "rap", "stage", "variety", "creation" }) do
        stats[stat] = math.random(42, 76)
    end
    local specialtyRole = ROLES[specialty]
    stats[specialtyRole.stat] = Clamp(stats[specialtyRole.stat] + math.random(12, 23), 0, 99)
    local potential = math.random(58, 95)
    local signingFee = Round((stats.vocal + stats.dance + stats.rap + stats.stage) * 210 + potential * 110)
    return {
        id = index,
        name = LAST_NAMES[math.random(#LAST_NAMES)] .. FIRST_NAMES[math.random(#FIRST_NAMES)],
        style = STYLES[math.random(#STYLES)],
        specialty = specialtyRole.label,
        potential = potential,
        signingFee = signingFee,
        salary = Round(signingFee * 0.055),
        stats = stats,
        roles = {},
        fatigue = 12,
        mood = 78,
        auditioned = false,
        favorite = false,
    }
end

function Simulation:RefreshCandidates()
    local refreshCost = self:GetRefreshCost()
    if self.freeRefreshUsed and self.cash < refreshCost then
        return false, "现金不足，无法支付本次刷新费用。"
    end
    if self.freeRefreshUsed then
        self.cash = self.cash - refreshCost
        self.paidRefreshCount = self.paidRefreshCount + 1
    else
        self.freeRefreshUsed = true
    end

    self.candidates = {}
    for _, favorite in ipairs(self.favoriteCandidates) do
        table.insert(self.candidates, favorite)
    end
    while #self.candidates < CANDIDATE_COUNT do
        table.insert(self.candidates, self:RandomCandidate())
    end
    self.notice = refreshCost == 0 and "已使用今日免费刷新，保留收藏候选并补充新候选人。" or ("已支付 " .. refreshCost .. " 刷新候选人，收藏候选已保留。")
    return true, self.notice
end

function Simulation:FindCandidate(index)
    return self.candidates[index], self.candidates, index
end

function Simulation:AuditionCandidate(index)
    local candidate = self:FindCandidate(index)
    if not candidate then return false, "候选人已离开。" end
    if candidate.auditioned then return false, "该候选人已完成试镜。" end
    if self.cash < AUDITION_COST then return false, "现金不足，无法支付试镜费用。" end
    self.cash = self.cash - AUDITION_COST
    candidate.auditioned = true
    self.notice = candidate.name .. " 的试镜完成：潜力 " .. candidate.potential .. "，特长 " .. candidate.specialty .. "。"
    return true, self.notice
end

function Simulation:ToggleFavoriteCandidate(index)
    local candidate = self:FindCandidate(index)
    if not candidate then return false, "候选人已离开。" end
    if candidate.favorite then
        candidate.favorite = false
        for favoriteIndex, favorite in ipairs(self.favoriteCandidates) do
            if favorite.id == candidate.id then
                table.remove(self.favoriteCandidates, favoriteIndex)
                break
            end
        end
        self.notice = candidate.name .. " 已取消收藏。"
        return true, self.notice
    end
    if #self.favoriteCandidates >= FAVORITE_LIMIT then
        return false, "收藏位已满，请先取消一名候选人的收藏。"
    end
    candidate.favorite = true
    table.insert(self.favoriteCandidates, candidate)
    self.notice = candidate.name .. " 已加入收藏。"
    return true, self.notice
end

function Simulation:SignCandidate(index)
    local candidate = self.candidates[index]
    if not candidate then return false, "候选人已离开。" end
    if #self.members >= MAX_MEMBERS then return false, "原型阶段仅支持 " .. MAX_MEMBERS .. " 名团体成员。" end
    if self.cash < candidate.signingFee then return false, "现金不足，无法支付签约费。" end
    self.cash = self.cash - candidate.signingFee
    if candidate.favorite then
        for favoriteIndex, favorite in ipairs(self.favoriteCandidates) do
            if favorite.id == candidate.id then
                table.remove(self.favoriteCandidates, favoriteIndex)
                break
            end
        end
    end
    table.insert(self.members, candidate)
    table.remove(self.candidates, index)
    self.notice = candidate.name .. " 已签约。"
    return true, self.notice
end

function Simulation:GetTeamBrandOptions()
    return {
        types = TEAM_TYPES,
        colors = TEAM_COLORS,
        fandoms = TEAM_FANDOMS,
        slogans = TEAM_SLOGANS,
    }
end

function Simulation:SetTeamBrand(name, teamType, color, fandom, slogan)
    if not self.team then return false, "请先成立团体。" end
    local trimmedName = tostring(name or ""):match("^%s*(.-)%s*$")
    if trimmedName == "" then return false, "团体名称不能为空。" end
    if #trimmedName > 20 then return false, "团体名称不能超过 20 个字符。" end
    self.team.name = trimmedName
    self.team.type = teamType or self.team.type
    self.team.color = color or self.team.color
    self.team.fandom = fandom or self.team.fandom
    self.team.slogan = slogan or self.team.slogan
    self.notice = "团体品牌已更新：" .. self.team.name .. " · " .. self.team.color .. " · " .. self.team.fandom .. "。"
    return true, self.notice
end

function Simulation:GetBrandConsistency(concept)
    if not self.team then return 0 end
    local selectedConcept = concept or self.team.concept
    local conceptBonus = self.team.concept.id == selectedConcept.id and 55 or 25
    local identityBonus = self.team.name ~= "" and self.team.fandom ~= "" and self.team.slogan ~= "" and 45 or 0
    return conceptBonus + identityBonus
end

function Simulation:CreateTeam()
    if self.team then return false, "团体已成立。可在练习室调整职能与品牌。" end
    if #self.members < 2 then return false, "至少签约 2 名成员才能组团。" end
    self.team = {
        name = "LUMEN FIRST",
        type = "女子团体",
        color = "薄荷绿",
        fandom = "LIT",
        slogan = "一起点亮每一刻",
        concept = CONCEPTS[1],
        roles = {},
    }
    for index, role in ipairs(ROLES) do
        local memberIndex = ((index - 1) % #self.members) + 1
        self.team.roles[role.key] = self.members[memberIndex].id
    end
    self:SyncMemberRoles()
    self.notice = "团体「" .. self.team.name .. "」正式成立。"
    return true, self.notice
end

function Simulation:SyncMemberRoles()
    for _, member in ipairs(self.members) do member.roles = {} end
    if not self.team then return end
    for roleKey, memberId in pairs(self.team.roles) do
        for _, member in ipairs(self.members) do
            if member.id == memberId then table.insert(member.roles, roleKey) end
        end
    end
end

function Simulation:GetMemberById(memberId)
    for _, member in ipairs(self.members) do
        if member.id == memberId then return member end
    end
    return nil
end

function Simulation:GetRoleLabel(member)
    local labels = {}
    for _, role in ipairs(ROLES) do
        for _, assigned in ipairs(member.roles) do
            if assigned == role.key then table.insert(labels, role.label) end
        end
    end
    return #labels > 0 and table.concat(labels, " / ") or "未分配"
end

function Simulation:CycleRole(roleKey)
    if not self.team then return false, "请先成立团体。" end
    local currentId = self.team.roles[roleKey]
    local currentIndex = 0
    for index, member in ipairs(self.members) do
        if member.id == currentId then currentIndex = index break end
    end
    local nextMember = self.members[currentIndex % #self.members + 1]
    self.team.roles[roleKey] = nextMember.id
    self:SyncMemberRoles()
    self.notice = "已调整 " .. roleKey .. " 担当为 " .. nextMember.name .. "。"
    return true, self.notice
end

function Simulation:SetTeamConcept(conceptId)
    if not self.team then return false, "请先成立团体。" end
    for _, concept in ipairs(CONCEPTS) do
        if concept.id == conceptId then
            self.team.concept = concept
            self.notice = "团体定位调整为「" .. concept.name .. "」。"
            return true, self.notice
        end
    end
    return false, "未找到该概念。"
end

function Simulation:GetMemberStatus(member)
    local fatigue = member.fatigue or 0
    local mood = member.mood or 50
    if fatigue >= 75 then return "高疲劳", "需要休息" end
    if self.project and self.project.status == "制作中" then return "回归练习", "参与当前企划" end
    if mood < 40 then return "情绪低落", "建议安排休息" end
    return "状态良好", "准备下一次安排"
end

function Simulation:UpdateMemberCondition(timeStep)
    local isProducing = self.project and self.project.status == "制作中"
    for _, member in ipairs(self.members) do
        local fatigueDelta = isProducing and 2.2 or -3.4
        local moodDelta = isProducing and -0.25 or 0.45
        member.fatigue = Clamp((member.fatigue or 0) + fatigueDelta * timeStep, 0, 100)
        member.mood = Clamp((member.mood or 50) + moodDelta * timeStep, 0, 100)
    end
end

function Simulation:GetTeamReadiness(concept)
    if #self.members == 0 then return 0, 0, 0 end
    local ability = (Average(self.members, "vocal") + Average(self.members, "dance") + Average(self.members, "rap") + Average(self.members, "stage")) / 4
    local coverage = 0
    if self.team then
        for _, role in ipairs(ROLES) do
            local member = self:GetMemberById(self.team.roles[role.key])
            if member and member.stats[role.stat] >= 60 then coverage = coverage + 1 end
        end
    end
    coverage = coverage / #ROLES * 100
    local selectedConcept = concept or (self.team and self.team.concept) or CONCEPTS[1]
    local affinity = 0
    for _, member in ipairs(self.members) do
        if member.style == selectedConcept.style then affinity = affinity + 1 end
    end
    affinity = affinity / #self.members * 100
    local fatiguePenalty = 0
    for _, member in ipairs(self.members) do
        fatiguePenalty = fatiguePenalty + math.max(0, (member.fatigue or 0) - 50) * 0.35
    end
    fatiguePenalty = fatiguePenalty / #self.members
    return Round(ability - fatiguePenalty), Round(coverage), Round(affinity)
end

function Simulation:CreateProductionTasks()
    local durationMultiplier = self:GetProductionDurationMultiplier()
    local function Duration(baseDuration)
        return Round(baseDuration * durationMultiplier)
    end
    return {
        { id = "song", name = "歌曲制作", room = "studio", duration = Duration(270), requires = {}, status = "制作中", elapsed = 0, qualityWeight = 0.24 },
        { id = "recording", name = "歌曲录音", room = "studio", duration = Duration(210), requires = { "song" }, status = "待开始", elapsed = 0, qualityWeight = 0.18 },
        { id = "choreography", name = "编舞排练", room = "practice", duration = Duration(330), requires = {}, status = "制作中", elapsed = 0, qualityWeight = 0.18 },
        { id = "visual", name = "概念视觉", room = "studio", duration = Duration(240), requires = {}, status = "制作中", elapsed = 0, qualityWeight = 0.16 },
        { id = "mv", name = "MV 制作", room = "studio", duration = Duration(420), requires = { "recording", "choreography", "visual" }, status = "待开始", elapsed = 0, qualityWeight = 0.16 },
        { id = "promotion", name = "宣传素材", room = "office", duration = Duration(240), requires = { "visual" }, status = "待开始", elapsed = 0, qualityWeight = 0.08 },
    }
end

function Simulation:FindProjectTask(project, taskId)
    for _, task in ipairs(project.tasks) do
        if task.id == taskId then return task end
    end
    return nil
end

function Simulation:AreTaskRequirementsComplete(project, task)
    for _, requiredId in ipairs(task.requires) do
        local requiredTask = self:FindProjectTask(project, requiredId)
        if not requiredTask or requiredTask.status ~= "已完成" then return false end
    end
    return true
end

function Simulation:UpdateProjectTasks(timeStep)
    local project = self.project
    if not project or project.status ~= "制作中" then return false end

    local changed = false
    for _, task in ipairs(project.tasks) do
        if task.status == "待开始" and self:AreTaskRequirementsComplete(project, task) then
            task.status = "制作中"
            changed = true
        end
        if task.status == "制作中" then
            task.elapsed = math.min(task.duration, task.elapsed + timeStep)
            if task.elapsed >= task.duration then
                task.status = "已完成"
                changed = true
            end
        end
    end

    local completedTasks = 0
    local weightedProgress = 0
    for _, task in ipairs(project.tasks) do
        local progress = task.elapsed / task.duration
        weightedProgress = weightedProgress + progress * task.qualityWeight
        if task.status == "已完成" then completedTasks = completedTasks + 1 end
    end
    project.elapsed = math.min(project.duration, project.elapsed + timeStep)
    project.completion = Round(weightedProgress * 100)
    project.completedTasks = completedTasks
    if completedTasks == #project.tasks then
        project.status = "待发行"
        self.notice = "回归制作全部完成。前往制作页签安排发行。"
        return true
    end
    return changed
end

function Simulation:GetProjectRoomActivity()
    if not self.project or self.project.status ~= "制作中" then return "休息恢复" end
    for _, task in ipairs(self.project.tasks) do
        if task.status == "制作中" and task.room == "practice" then return "编舞排练" end
    end
    return "回归练习"
end

function Simulation:CanStartProject()
    if not self.team then return false, "请先在大厅的练习室成立团体。" end
    if self.project then return false, "当前已有进行中的单曲企划。" end
    return true, ""
end

function Simulation:StartProject(productionBudget, promotionBudget, conceptId, centerId, routeId)
    local ok, reason = self:CanStartProject()
    if not ok then return false, reason end
    local totalBudget = productionBudget + promotionBudget
    if self.cash < totalBudget then return false, "现金不足，无法批准该预算。" end

    local concept = self.team.concept
    for _, item in ipairs(CONCEPTS) do if item.id == conceptId then concept = item end end
    local center = self:GetMemberById(centerId) or self:GetMemberById(self.team.roles.center)
    local route = PROMOTION_ROUTES[1]
    for _, item in ipairs(PROMOTION_ROUTES) do if item.id == routeId then route = item end end

    self.cash = self.cash - totalBudget
    self.project = {
        title = self.team.name .. " · 第 " .. self.day .. " 天单曲",
        productionBudget = productionBudget,
        promotionBudget = promotionBudget,
        concept = concept,
        center = center,
        route = route,
        elapsed = 0,
        duration = Round(PROJECT_DURATION_SECONDS * self:GetProductionDurationMultiplier()),
        completion = 0,
        completedTasks = 0,
        tasks = self:CreateProductionTasks(),
        status = "制作中",
    }
    self.notice = "已批准「" .. concept.name .. "」回归：中心 " .. center.name .. "，路线 " .. route.name .. "。"
    return true, self.notice
end

function Simulation:ReleaseProject()
    if not self.project then return false, "没有可发行的项目。" end
    if self.project.status ~= "待发行" then return false, "项目尚未完成，暂不能发行。" end

    local project = self.project
    local ability, coverage, affinity = self:GetTeamReadiness(project.concept)
    local centerBonus = project.center and project.center.stats.stage * 0.14 or 0
    local brandConsistency = self:GetBrandConsistency(project.concept)
    local taskQuality = 0
    for _, task in ipairs(project.tasks) do
        taskQuality = taskQuality + task.qualityWeight * (task.elapsed / task.duration)
    end
    taskQuality = taskQuality * 100
    local quality = ability * 0.34 + coverage * 0.14 + affinity * 0.14 + brandConsistency * 0.10 + taskQuality * 0.20 + centerBonus + Clamp(project.productionBudget / 1800, 0, 100) * 0.08
    local promotion = Clamp(project.promotionBudget / 1100, 0, 100)
    local routeDigital = project.route.id == "digital" and 1.24 or 1
    local routeFandom = project.route.id == "fandom" and 1.28 or 1
    local routeStage = project.route.id == "stage" and 1.14 or 1
    local listeners = Round((self.fans * 2.8 + quality * 32 + promotion * 23) * routeDigital * (0.86 + math.random() * 0.22))
    local sales = Round((self.fans * 0.34 + quality * 8 + promotion * 4) * routeFandom * (0.82 + math.random() * 0.25))
    local chartIndex = Round((listeners * 0.45 + sales * 1.35 + quality * 19) * routeStage)
    local rank = Clamp(101 - math.floor(chartIndex / 95), 1, 100)
    local revenue = listeners * 32 + sales * PHYSICAL_UNIT_PRICE
    local fanGain = Round(listeners * 0.055 + sales * 0.5)

    local physicalUnitCost = self:GetPhysicalUnitCost()
    local initialProduction = math.max(200, Round(sales * 1.35 * self:GetDistributionBatchMultiplier()))
    local initialSold = math.min(initialProduction, sales)
    local initialProductionCost = initialProduction * physicalUnitCost
    local profit = revenue - project.productionBudget - project.promotionBudget - initialProductionCost
    local inventoryItem = {
        title = project.title,
        stock = initialProduction - initialSold,
        produced = initialProduction,
        sold = initialSold,
        sellThrough = Round(initialSold / initialProduction * 100),
        unitRevenue = PHYSICAL_UNIT_PRICE,
        unitCost = physicalUnitCost,
        productionCost = initialProductionCost,
        revenue = initialSold * PHYSICAL_UNIT_PRICE,
    }
    for _, release in ipairs(self.releaseHistory) do
        release.inventoryIndex = release.inventoryIndex + 1
    end
    self.cash, self.fans = self.cash + revenue - initialProductionCost, self.fans + fanGain
    table.insert(self.inventory, 1, inventoryItem)
    table.insert(self.releaseHistory, 1, {
        title = project.title, listeners = listeners, sales = sales, rank = rank, revenue = revenue, profit = profit, fanGain = fanGain,
        quality = Round(quality), concept = project.concept.name, route = project.route.name, center = project.center.name,
        productionBudget = project.productionBudget, promotionBudget = project.promotionBudget, productionCost = initialProductionCost,
        brandConsistency = brandConsistency, taskQuality = Round(taskQuality), teamName = self.team.name, slogan = self.team.slogan,
        active = true, stopped = false, age = 0, longTailListeners = 0, longTailSales = 0,
        promotionBoostRemaining = 0, stageExposureRemaining = 0, promotionSpend = 0, stageSpend = 0, stageExposureCount = 0,
        baseDailyListeners = Round(listeners * 0.42), baseDailySales = Round(sales * 0.28), inventoryIndex = 1,
    })
    self:UpdateReleaseMusicShowScores(self.releaseHistory[1])
    local reputationGain = math.max(20, Round(quality * 1.4 + fanGain / 18 + math.max(0, 35 - rank) * 4 + math.max(0, profit) / 2500))
    self:AddReputation(reputationGain, "发行成绩")
    self.project = nil
    self.notice = "发行结算完成：数字综合周榜第 " .. rank .. " 名，新增粉丝 " .. fanGain .. "，公司声望 +" .. reputationGain .. "。"
    return true, self.notice
end

function Simulation:GetReleaseByIndex(index)
    return self.releaseHistory[index]
end

function Simulation:BoostReleasePromotion(index)
    local release = self:GetReleaseByIndex(index)
    if not release or not release.active then return false, "该作品当前不能追加宣传。" end
    local cost = Round(PROMOTION_BOOST_COST * self:GetPromotionCostMultiplier())
    if self.cash < cost then return false, "现金不足，无法追加宣传。" end
    self.cash = self.cash - cost
    release.promotionBoostRemaining = math.max(release.promotionBoostRemaining, PROMOTION_BOOST_DURATION)
    release.promotionSpend = release.promotionSpend + cost
    release.profit = release.profit - cost
    self.notice = release.title .. " 已追加数字宣传，未来 2 个游戏日提升听众与粉丝增长。"
    return true, self.notice
end

function Simulation:BookStageExposure(index)
    local release = self:GetReleaseByIndex(index)
    if not release or not release.active then return false, "该作品当前不能安排舞台曝光。" end
    if self.cash < STAGE_EXPOSURE_COST then return false, "现金不足，无法安排舞台曝光。" end
    self.cash = self.cash - STAGE_EXPOSURE_COST
    release.stageExposureRemaining = math.max(release.stageExposureRemaining, STAGE_EXPOSURE_DURATION)
    release.stageExposureCount = release.stageExposureCount + 1
    release.stageSpend = release.stageSpend + STAGE_EXPOSURE_COST
    release.profit = release.profit - STAGE_EXPOSURE_COST
    self:UpdateReleaseMusicShowScores(release)
    self.notice = release.title .. " 已安排舞台曝光，未来 1 个游戏日提升听众、实体需求与榜单表现。"
    return true, self.notice
end

function Simulation:StopReleaseOperations(index)
    local release = self:GetReleaseByIndex(index)
    if not release or not release.active then return false, "该作品当前没有可停止的运营。" end
    release.active = false
    release.stopped = true
    release.promotionBoostRemaining = 0
    release.stageExposureRemaining = 0
    self.notice = release.title .. " 已停止运营，作品不再产生长尾收入与排名变化。"
    return true, self.notice
end

function Simulation:GetReleaseReturnOnInvestment(release)
    local cost = release.productionBudget + release.promotionBudget + release.productionCost + release.promotionSpend + release.stageSpend
    if cost <= 0 then return 0 end
    return Round(release.profit / cost * 100)
end

function Simulation:GetReleaseOperationInfo()
    return {
        promotionCost = Round(PROMOTION_BOOST_COST * self:GetPromotionCostMultiplier()),
        promotionDuration = PROMOTION_BOOST_DURATION / DAY_SECONDS,
        promotionEffectPercent = Round((self:GetPromotionEffectMultiplier() - 1) * 100),
        stageCost = STAGE_EXPOSURE_COST,
        stageDuration = STAGE_EXPOSURE_DURATION / DAY_SECONDS,
    }
end

function Simulation:UpdateReleasedWorks(timeStep)
    for _, release in ipairs(self.releaseHistory) do
        if release.active then
            release.age = release.age + timeStep
            release.promotionBoostRemaining = math.max(0, release.promotionBoostRemaining - timeStep)
            release.stageExposureRemaining = math.max(0, release.stageExposureRemaining - timeStep)
            local promotionMultiplier = release.promotionBoostRemaining > 0 and 1.45 * self:GetPromotionEffectMultiplier() or 1
            local stageMultiplier = release.stageExposureRemaining > 0 and 1.35 or 1
            local decay = math.max(0.15, 1 - release.age / (DAY_SECONDS * 6))
            local dailyListeners = Round((release.baseDailyListeners * decay * promotionMultiplier * stageMultiplier) * timeStep / DAY_SECONDS)
            local dailyFanGain = Round(dailyListeners * 0.015 * promotionMultiplier)
            local streamingRevenue = dailyListeners * 10
            release.listeners = release.listeners + dailyListeners
            release.longTailListeners = release.longTailListeners + dailyListeners
            release.revenue = release.revenue + streamingRevenue
            release.profit = release.profit + streamingRevenue
            release.fanGain = release.fanGain + dailyFanGain
            self.cash = self.cash + streamingRevenue
            self.fans = self.fans + dailyFanGain

            local inventoryItem = self.inventory[release.inventoryIndex]
            if inventoryItem and inventoryItem.stock > 0 then
                local demand = Round((release.baseDailySales * decay * stageMultiplier) * timeStep / DAY_SECONDS)
                local sold = math.min(inventoryItem.stock, demand)
                if sold > 0 then
                    local physicalRevenue = sold * inventoryItem.unitRevenue
                    inventoryItem.stock = inventoryItem.stock - sold
                    inventoryItem.sold = inventoryItem.sold + sold
                    inventoryItem.revenue = inventoryItem.revenue + physicalRevenue
                    inventoryItem.sellThrough = Round(inventoryItem.sold / inventoryItem.produced * 100)
                    release.sales = release.sales + sold
                    release.longTailSales = release.longTailSales + sold
                    release.revenue = release.revenue + physicalRevenue
                    release.profit = release.profit + physicalRevenue
                    self.cash = self.cash + physicalRevenue
                end
            end

            local chartIndex = Round(release.listeners * 0.45 + release.sales * 1.35 + release.quality * 19)
            release.rank = Clamp(101 - math.floor(chartIndex / 95), 1, 100)
            self:UpdateReleaseMusicShowScores(release)
            if release.age >= DAY_SECONDS * 7 then release.active = false end
        end
    end
end

function Simulation:ReprintInventory(index)
    local item = self.inventory[index]
    if not item then return false, "未找到该库存记录。" end
    local batchSize = Round(REPRINT_BATCH_SIZE * self:GetDistributionBatchMultiplier())
    local cost = batchSize * self:GetPhysicalUnitCost()
    if self.cash < cost then return false, "现金不足，无法追加生产。" end
    self.cash = self.cash - cost
    item.stock = item.stock + batchSize
    item.produced = item.produced + batchSize
    item.productionCost = item.productionCost + cost
    item.unitCost = self:GetPhysicalUnitCost()
    item.sellThrough = Round(item.sold / item.produced * 100)
    for _, release in ipairs(self.releaseHistory) do
        if release.inventoryIndex == index then
            release.profit = release.profit - cost
            break
        end
    end
    self.notice = item.title .. " 已追加生产 " .. batchSize .. " 张。"
    return true, self.notice
end

function Simulation:GetReprintInfo()
    local batchSize = Round(REPRINT_BATCH_SIZE * self:GetDistributionBatchMultiplier())
    return { batchSize = batchSize, cost = batchSize * self:GetPhysicalUnitCost() }
end

function Simulation:CompleteDay()
    self.day = self.day + 1
    self.freeRefreshUsed = false
    self.paidRefreshCount = 0
    for _, member in ipairs(self.members) do
        member.fatigue = Clamp((member.fatigue or 0) - 10, 0, 100)
        member.mood = Clamp((member.mood or 50) + 4, 0, 100)
    end
    local dailyFixedCost, payroll = self:GetDailyFixedCosts()
    self.cash = self.cash - dailyFixedCost
    self.notice = dailyFixedCost > 0 and ("第 " .. self.day .. " 天开始，已结算工资 " .. payroll .. " 与公司固定支出 " .. COMPANY_OVERHEAD .. "。") or ("第 " .. self.day .. " 天开始。")
end

function Simulation:Tick(timeStep)
    self:UpdateMemberCondition(timeStep)
    self:UpdateReleasedWorks(timeStep)
    self.dayElapsed = self.dayElapsed + timeStep
    while self.dayElapsed >= DAY_SECONDS do
        self.dayElapsed = self.dayElapsed - DAY_SECONDS
        self:CompleteDay()
    end
    if self.project and self.project.status == "制作中" then
        return self:UpdateProjectTasks(timeStep)
    end
    return false
end

function Simulation:ExportSaveData()
    local favoriteIds = {}
    for _, candidate in ipairs(self.favoriteCandidates) do
        table.insert(favoriteIds, candidate.id)
    end
    local teamData = nil
    if self.team then
        teamData = {
            name = self.team.name,
            type = self.team.type,
            color = self.team.color,
            fandom = self.team.fandom,
            slogan = self.team.slogan,
            conceptId = self.team.concept.id,
            roles = self.team.roles,
        }
    end
    local projectData = nil
    if self.project then
        projectData = {
            title = self.project.title,
            productionBudget = self.project.productionBudget,
            promotionBudget = self.project.promotionBudget,
            conceptId = self.project.concept.id,
            centerId = self.project.center and self.project.center.id or nil,
            routeId = self.project.route.id,
            elapsed = self.project.elapsed,
            duration = self.project.duration,
            completion = self.project.completion,
            completedTasks = self.project.completedTasks,
            tasks = self.project.tasks,
            status = self.project.status,
        }
    end
    return {
        schemaVersion = 2,
        day = self.day,
        dayElapsed = self.dayElapsed,
        cash = self.cash,
        fans = self.fans,
        reputation = self.reputation,
        companyLevel = self.companyLevel,
        departments = self.departments,
        candidates = self.candidates,
        favoriteIds = favoriteIds,
        members = self.members,
        freeRefreshUsed = self.freeRefreshUsed,
        paidRefreshCount = self.paidRefreshCount,
        nextCandidateId = self.nextCandidateId,
        team = teamData,
        project = projectData,
        releaseHistory = self.releaseHistory,
        inventory = self.inventory,
        notice = self.notice,
    }
end

function Simulation:FindConcept(conceptId)
    for _, concept in ipairs(CONCEPTS) do
        if concept.id == conceptId then return concept end
    end
    return CONCEPTS[1]
end

function Simulation:FindRoute(routeId)
    for _, route in ipairs(PROMOTION_ROUTES) do
        if route.id == routeId then return route end
    end
    return PROMOTION_ROUTES[1]
end

function Simulation:ImportSaveData(data)
    if type(data) ~= "table" then return false, "存档数据无效。" end
    self.day = tonumber(data.day) or 1
    self.dayElapsed = tonumber(data.dayElapsed) or 0
    self.cash = tonumber(data.cash) or 180000
    self.fans = tonumber(data.fans) or 120
    self.reputation = tonumber(data.reputation) or 0
    self.companyLevel = Clamp(tonumber(data.companyLevel) or 1, 1, #COMPANY_LEVELS)
    self.departments = type(data.departments) == "table" and data.departments or { production = 0, promotion = 0, distribution = 0 }
    self.candidates = type(data.candidates) == "table" and data.candidates or {}
    self.members = type(data.members) == "table" and data.members or {}
    self.favoriteCandidates = {}
    local favoriteIds = type(data.favoriteIds) == "table" and data.favoriteIds or {}
    for _, candidate in ipairs(self.candidates) do
        for _, favoriteId in ipairs(favoriteIds) do
            if candidate.id == favoriteId then
                candidate.favorite = true
                table.insert(self.favoriteCandidates, candidate)
                break
            end
        end
    end
    self.freeRefreshUsed = data.freeRefreshUsed == true
    self.paidRefreshCount = tonumber(data.paidRefreshCount) or 0
    self.nextCandidateId = tonumber(data.nextCandidateId) or 1
    self.team = nil
    if type(data.team) == "table" then
        self.team = {
            name = data.team.name,
            type = data.team.type,
            color = data.team.color,
            fandom = data.team.fandom,
            slogan = data.team.slogan,
            concept = self:FindConcept(data.team.conceptId),
            roles = data.team.roles or {},
        }
        self:SyncMemberRoles()
    end
    self.project = nil
    if type(data.project) == "table" then
        local center = self:GetMemberById(data.project.centerId) or self.members[1]
        self.project = {
            title = data.project.title,
            productionBudget = data.project.productionBudget,
            promotionBudget = data.project.promotionBudget,
            concept = self:FindConcept(data.project.conceptId),
            center = center,
            route = self:FindRoute(data.project.routeId),
            elapsed = data.project.elapsed or 0,
            duration = data.project.duration or PROJECT_DURATION_SECONDS,
            completion = data.project.completion or 0,
            completedTasks = data.project.completedTasks or 0,
            tasks = data.project.tasks or self:CreateProductionTasks(),
            status = data.project.status or "制作中",
        }
    end
    self.releaseHistory = type(data.releaseHistory) == "table" and data.releaseHistory or {}
    self.inventory = type(data.inventory) == "table" and data.inventory or {}
    self.notice = data.notice or "已恢复上次经营进度。"
    for _, release in ipairs(self.releaseHistory) do
        if release.musicShowScores == nil then self:UpdateReleaseMusicShowScores(release) end
    end
    return true, self.notice
end

function Simulation:HasActiveSaveData()
    return self.day > 1 or #self.members > 0 or self.team ~= nil or #self.releaseHistory > 0 or self.reputation > 0
end

function Simulation:GetLatestRelease()
    return self.releaseHistory[1]
end

return Simulation
