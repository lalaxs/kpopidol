--[[
  RankingService — 三轨榜与竞争池（本地假对手）
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")

local RankingService = {}

function RankingService.EnsureRankingNpcs(sim)
    local state = sim.state
    state.rankings = state.rankings or { weeklyStage = 0, weekKey = Time.WeekKey(state.now), npc = {} }
    -- 竞争池 16 家：本机玩家 + 15 家 NPC（周评级只发前 10 名奖牌）
    if type(state.rankings.npc) == "table" and #state.rankings.npc >= 15 then return end
    local templates = {
        { name = "星野澪", company = "STARLIGHT", fans = 980, weeklyStage = 42, promoScore = 160, latestTitle = "《星轨》" },
        { name = "沈知夏", company = "MUSE LAB", fans = 860, weeklyStage = 55, promoScore = 210, latestTitle = "《夏至》" },
        { name = "韩智", company = "NEON WAVE", fans = 1240, weeklyStage = 38, promoScore = 190, latestTitle = "《潮汐》" },
        { name = "裴娜准", company = "LILAC", fans = 720, weeklyStage = 61, promoScore = 240, latestTitle = "《准星》" },
        { name = "周澄", company = "ECHO PARK", fans = 1500, weeklyStage = 28, promoScore = 130, latestTitle = "《回声》" },
        { name = "苏晚晴", company = "MOONLIGHT", fans = 1050, weeklyStage = 50, promoScore = 220, latestTitle = "《晚晴》" },
        { name = "陆思遥", company = "AURORA", fans = 920, weeklyStage = 58, promoScore = 200, latestTitle = "《极光》" },
        { name = "乔以安", company = "CANDY BOX", fans = 680, weeklyStage = 66, promoScore = 250, latestTitle = "《糖盒》" },
        { name = "白沐晴", company = "SUNRISE", fans = 1180, weeklyStage = 45, promoScore = 175, latestTitle = "《晨光》" },
        { name = "叶星澜", company = "GALAXY", fans = 1320, weeklyStage = 35, promoScore = 185, latestTitle = "《星河》" },
        { name = "夏知遥", company = "BREEZE", fans = 760, weeklyStage = 62, promoScore = 230, latestTitle = "《微风》" },
        { name = "程亦宁", company = "NOVA", fans = 890, weeklyStage = 52, promoScore = 195, latestTitle = "《新星》" },
        { name = "顾清欢", company = "LUMIN", fans = 640, weeklyStage = 68, promoScore = 260, latestTitle = "《清欢》" },
        { name = "许念之", company = "TIDAL", fans = 1100, weeklyStage = 48, promoScore = 205, latestTitle = "《潮念》" },
        { name = "林悦然", company = "BLOOM", fans = 970, weeklyStage = 56, promoScore = 215, latestTitle = "《绽放》" },
    }
    state.rankings.npc = {}
    -- NPC 固定竞争梯度（不随玩家缩放）：前 10 名奖牌需要真实发展才能拿到
    for i, t in ipairs(templates) do
        table.insert(state.rankings.npc, {
            name = t.name,
            company = t.company,
            fans = MathUtil.Round(1500 + (i - 1) * 2200 + (t.fans or 0)),
            weeklyStage = t.weeklyStage + math.random(-5, 8),
            promoScore = t.promoScore + math.random(-20, 40),
            latestTitle = t.latestTitle,
        })
    end
end

--- 团体本周回归热度分：进行中回归（销量/涨粉/一位/舞台热度）+ 本周内结束的回归
local function GroupPromoHeat(release, weekStart)
    if not release then return 0 end
    if release.state == "published" and release.promo then
        return (release.promo.sales.units or 0) * 0.15
            + (release.promo.stage.fanGain or 0) * 0.03
            + (release.promo.stage.numberOnes or 0) * 40
            + (release.promo.stage.heat or 0) * 0.5
    end
    if release.state == "ended" and release.summary
        and (release.summary.endedAt or 0) >= weekStart then
        return (release.summary.sales or 0) * 0.1
            + (release.summary.stageFans or 0) * 0.05
            + (release.summary.numberOnes or 0) * 30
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
        -- NPC 周舞台也重置为基线抖动
        for _, npc in ipairs(state.rankings.npc or {}) do
            npc.weeklyStage = math.random(20, 80)
        end
    end

    local myFans = state.resources.fans or 0
    local myStage = state.rankings.weeklyStage or 0
    local fansBoard, stageBoard, promoBoard, companyBoard, groupBoard = {}, {}, {}, {}, {}

    table.insert(stageBoard, {
        rank = 0, name = state.name, company = state.name, score = myStage, me = true, kind = "company",
    })

    for _, npc in ipairs(state.rankings.npc or {}) do
        table.insert(stageBoard, {
            rank = 0, name = npc.name, company = npc.company, score = npc.weeklyStage or 0, me = false, kind = "npc",
        })
    end

    -- 粉丝总榜：单个角色粉丝数（我方偶像 + NPC 角色）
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
    for _, npc in ipairs(state.rankings.npc or {}) do
        table.insert(fansBoard, {
            rank = 0, name = npc.name, company = npc.company, score = npc.fans or 0, me = false, kind = "npc_idol",
        })
    end

    -- 公司实力榜（周更新）：粉丝*0.5 + 本周回归表现 + 周舞台分（与每周评级同口径）
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    local parts = CompanyGrowthService.WeeklyScoreParts(sim)
    local myCompanyScore = parts.fans + parts.promo + parts.stage
    table.insert(companyBoard, {
        rank = 0, name = state.name, company = "", score = myCompanyScore, me = true, kind = "company",
        fans = state.resources.fans or 0,
        parts = parts,
    })
    for _, npc in ipairs(state.rankings.npc or {}) do
        table.insert(companyBoard, {
            rank = 0, name = npc.company, company = "",
            score = MathUtil.Round(CompanyGrowthService.NpcCompanyScore(npc)),
            fans = npc.fans or 0,
            me = false, kind = "npc",
        })
    end

    -- 团体热度榜（周更新）：我方组合（组合粉丝 + 本周回归热度） vs NPC 代表团体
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
    for _, npc in ipairs(state.rankings.npc or {}) do
        table.insert(groupBoard, {
            rank = 0,
            name = npc.company,
            company = "",
            latestTitle = npc.latestTitle or nil,
            score = MathUtil.Round((npc.fans or 0) * 0.3 + (npc.promoScore or 0)),
            me = false,
            kind = "npc_group",
        })
    end

    local function sortBoard(board)
        table.sort(board, function(a, b)
            if a.score == b.score then return tostring(a.name) < tostring(b.name) end
            return (a.score or 0) > (b.score or 0)
        end)
        for i, entry in ipairs(board) do entry.rank = i end
        return board
    end
    sortBoard(fansBoard)
    sortBoard(stageBoard)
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

    -- 宣发窗：本公司发行物 + NPC 假成绩（兼容保留）
    for _, release in pairs(state.releases) do
        if release.state == "published" and release.promo then
            local group = state.groups[release.groupId]
            local score = MathUtil.Round((release.promo.sales.units or 0) * 0.4 + (release.promo.stage.heat or 0) * 2 + (release.promo.stage.numberOnes or 0) * 50)
            table.insert(promoBoard, {
                rank = 0,
                name = "《" .. release.title .. "》",
                company = group and group.name or state.name,
                score = score,
                sales = release.promo.sales.units,
                heat = release.promo.stage.heat,
                numberOnes = release.promo.stage.numberOnes,
                me = true,
                kind = "release",
                releaseId = release.id,
            })
        elseif release.state == "ended" and release.summary then
            local group = state.groups[release.groupId]
            local score = MathUtil.Round((release.summary.sales or 0) * 0.4 + (release.summary.numberOnes or 0) * 50 + (release.summary.sessions or 0) * 5)
            table.insert(promoBoard, {
                rank = 0,
                name = "《" .. release.title .. "》",
                company = group and group.name or state.name,
                score = score,
                sales = release.summary.sales,
                numberOnes = release.summary.numberOnes,
                me = true,
                kind = "release",
                releaseId = release.id,
                ended = true,
            })
        end
    end
    for _, npc in ipairs(state.rankings.npc or {}) do
        table.insert(promoBoard, {
            rank = 0,
            name = npc.latestTitle or ("《" .. npc.name .. " 新曲》"),
            company = npc.company,
            score = npc.promoScore or math.random(80, 400),
            me = false,
            kind = "npc",
        })
    end
    sortBoard(promoBoard)

    return {
        weekKey = weekKey,
        fans = fansBoard,
        stage = stageBoard,
        promo = promoBoard,
        company = companyBoard,
        groupHeat = groupBoard,
        my = {
            fans = myFans,
            weeklyStage = myStage,
            fansRank = (function()
                for _, e in ipairs(fansBoard) do if e.me then return e.rank end end
                return nil
            end)(),
            stageRank = (function()
                for _, e in ipairs(stageBoard) do if e.me then return e.rank end end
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
