--[[
  RankingService — 三轨榜与竞争池（全部由真实玩家构成，无 NPC 假数据）
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")

local RankingService = {}

-- 保留函数名以兼容既有调用方；不再创建任何假 NPC，竞争数据由服务器注入的真实玩家排行提供。
function RankingService.EnsureRankingNpcs(sim)
    local state = sim.state
    state.rankings = state.rankings or { weeklyStage = 0, weekKey = Time.WeekKey(state.now) }
end

--- 团体本周回归热度分：进行中回归（销量）+ 本周内结束的回归（销量）
local function GroupPromoHeat(release, weekStart)
    if not release then return 0 end
    if release.state == "published" and release.promo then
        return (release.promo.sales.units or 0) * 0.15
    end
    if release.state == "ended" and release.summary
        and (release.summary.endedAt or 0) >= weekStart then
        return (release.summary.sales or 0) * 0.1
    end
    return 0
end

function RankingService.GetRankings(sim)
    RankingService.EnsureRankingNpcs(sim)
    local state = sim.state
    local weekKey = Time.WeekKey(state.now)
    if state.rankings.weekKey ~= weekKey then
        state.rankings.weekKey = weekKey
        state.rankings.weeklyStage = 0
    end

    local myFans = state.resources.fans or 0
    local fansBoard, promoBoard, companyBoard, groupBoard = {}, {}, {}, {}
    -- 服务器注入的真实玩家竞争池（赛季分数），无 NPC
    local realPool = {}
    for _, real in ipairs(state.rankings.realPool or {}) do
        table.insert(realPool, {
            name = real.name or "经纪人",
            company = real.company or "娱乐公司",
            score = tonumber(real.score) or 0,
            me = real.me == true,
            userId = tostring(real.userId or ""),
        })
    end

    -- 粉丝总榜：单个角色粉丝数（我方偶像，无 NPC 假角色）
    for _, idol in pairs(state.idols) do
        table.insert(fansBoard, {
            rank = 0,
            name = idol.name,
            company = (idol.groupId and state.groups[idol.groupId] and state.groups[idol.groupId].name) or state.name,
            score = idol.personalFans or 0,
            me = true,
            kind = "idol",
            idolId = idol.id,
        })
    end

    -- 公司实力榜（周更新）：粉丝*0.5 + 本周回归表现 + 全服真实玩家赛季分
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    local parts = CompanyGrowthService.WeeklyScoreParts(sim)
    local myCompanyScore = parts.fans + parts.promo
    table.insert(companyBoard, {
        rank = 0, name = state.name, company = "", score = myCompanyScore, me = true, kind = "company",
        fans = state.resources.fans or 0,
        parts = parts,
    })
    for _, real in ipairs(realPool) do
        if not real.me then
            table.insert(companyBoard, {
                rank = 0, name = real.name, company = real.company, score = real.score,
                fans = 0, me = false, kind = "real",
                userId = real.userId,
            })
        end
    end

    -- 团体热度榜（周更新）：我方组合（组合粉丝 + 本周回归热度），无 NPC 代表团体
    local weekStart = Time.MondayStart(state.now)
    for _, group in ipairs(Shared.GetGroupList(state)) do
        local promoHeat = 0
        local latestTitle = nil
        local latestAt = 0
        for _, release in pairs(state.releases or {}) do
            if release.groupId == group.id then
                promoHeat = promoHeat + GroupPromoHeat(release, weekStart)
                local at = 0
                if release.state == "published" and release.promo then
                    at = release.publishedAt or 0
                elseif release.state == "ended" and release.summary then
                    at = release.summary.endedAt or 0
                end
                if at >= latestAt then
                    latestAt = at
                    latestTitle = release.title
                end
            end
        end
        promoHeat = MathUtil.Round(promoHeat)
        table.insert(groupBoard, {
            rank = 0,
            name = group.name,
            company = state.name,
            groupId = group.id,
            latestTitle = latestTitle,
            score = MathUtil.Round((group.groupFans or 0) + promoHeat),
            fans = group.groupFans or 0,
            promoHeat = promoHeat,
            me = true,
            kind = "group",
        })
    end

    -- 排行榜必须有数据才能上：分数为 0（初始/无经营数据）的条目不上榜
    local function KeepScored(board)
        local list = {}
        for _, entry in ipairs(board) do
            if tonumber(entry.score or 0) > 0 then table.insert(list, entry) end
        end
        return list
    end
    fansBoard = KeepScored(fansBoard)
    companyBoard = KeepScored(companyBoard)
    groupBoard = KeepScored(groupBoard)

    local function sortBoard(board)
        table.sort(board, function(a, b)
            if a.score == b.score then return tostring(a.name) < tostring(b.name) end
            return (a.score or 0) > (b.score or 0)
        end)
        for i, entry in ipairs(board) do entry.rank = i end
        return board
    end
    sortBoard(fansBoard)
    sortBoard(companyBoard)
    sortBoard(groupBoard)

    -- 公司实力榜奖牌：前 10 名 金(1-3)/银(4-6)/铜(7-10)，与每周评级结算一致
    for _, entry in ipairs(companyBoard) do
        entry.medal = nil
        for _, badge in ipairs(Catalogs.COMPANY_RATING_BADGES or {}) do
            if entry.rank >= badge.rankFrom and entry.rank <= badge.rankTo then
                entry.medal = badge.rating
                break
            end
        end
    end

    -- 宣发窗：本公司发行物（真实作品，无 NPC 假成绩）
    for _, release in pairs(state.releases) do
        if release.state == "published" and release.promo then
            local group = state.groups[release.groupId]
            local score = MathUtil.Round((release.promo.sales.units or 0) * 0.4)
            table.insert(promoBoard, {
                rank = 0,
                name = "《" .. release.title .. "》",
                company = group and group.name or state.name,
                score = score,
                sales = release.promo.sales.units,
                me = true,
                kind = "release",
                releaseId = release.id,
            })
        elseif release.state == "ended" and release.summary then
            local group = state.groups[release.groupId]
            local score = MathUtil.Round((release.summary.sales or 0) * 0.4)
            table.insert(promoBoard, {
                rank = 0,
                name = "《" .. release.title .. "》",
                company = group and group.name or state.name,
                score = score,
                sales = release.summary.sales,
                me = true,
                kind = "release",
                releaseId = release.id,
                ended = true,
            })
        end
    end
    promoBoard = KeepScored(promoBoard)
    sortBoard(promoBoard)

    return {
        weekKey = weekKey,
        fans = fansBoard,
        promo = promoBoard,
        company = companyBoard,
        groupHeat = groupBoard,
        real = realPool,
        my = {
            fans = myFans,
            fansRank = (function()
                for _, e in ipairs(fansBoard) do if e.me then return e.rank end end
                return nil
            end)(),
            companyRank = (function()
                for _, e in ipairs(companyBoard) do if e.me then return e.rank end end
                return nil
            end)(),
            companyScore = myCompanyScore,
        },
    }
end

function RankingService.GetContentionStatus(sim)
    local groups = Shared.GetGroupList(sim.state)
    local practiceRooms = sim.state.rooms and sim.state.rooms.practice and sim.state.rooms.practice.rooms or {}
    local training = 0
    local resting = 0
    for _, idol in pairs(sim.state.idols) do
        if idol.status == "training" then training = training + 1 end
        if idol.status == "resting" then resting = resting + 1 end
    end
    local activeReleases = 0
    for _, r in pairs(sim.state.releases) do
        if r.state == "preparing" or r.state == "published" then activeReleases = activeReleases + 1 end
    end
    local finance = sim:GetFinancialSummary()
    local pressure = 0
    if #groups >= 2 then pressure = pressure + 1 end
    if activeReleases >= 2 then pressure = pressure + 1 end
    if training > (#practiceRooms * 6) then pressure = pressure + 1 end
    if finance.cash < finance.dailyPayroll * 3 then pressure = pressure + 1 end
    return {
        groupCount = #groups,
        practiceRooms = #practiceRooms,
        training = training,
        resting = resting,
        activeReleases = activeReleases,
        dailyPayroll = finance.dailyPayroll,
        cash = finance.cash,
        pressure = pressure, -- 0~4
        message = pressure >= 3 and "多团争用压力高：注意资金与练习室档期"
            or (pressure >= 1 and "多团并行中，留意日薪与通告撞车" or "运营压力平稳"),
    }
end

return RankingService
