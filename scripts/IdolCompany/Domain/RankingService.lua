--[[
  RankingService — 三轨榜与竞争池（本地假对手）
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")

local RankingService = {}

function RankingService.EnsureRankingNpcs(sim)
    local state = sim.state
    state.rankings = state.rankings or { weeklyStage = 0, weekKey = Time.WeekKey(state.now), npc = {} }
    if type(state.rankings.npc) == "table" and #state.rankings.npc >= 4 then return end
    local templates = {
        { name = "星野澪", company = "STARLIGHT", fans = 980, weeklyStage = 42, promoScore = 160, latestTitle = "《星轨》" },
        { name = "沈知夏", company = "MUSE LAB", fans = 860, weeklyStage = 55, promoScore = 210, latestTitle = "《夏至》" },
        { name = "韩智", company = "NEON WAVE", fans = 1240, weeklyStage = 38, promoScore = 190, latestTitle = "《潮汐》" },
        { name = "裴娜准", company = "LILAC", fans = 720, weeklyStage = 61, promoScore = 240, latestTitle = "《准星》" },
        { name = "周澄", company = "ECHO PARK", fans = 1500, weeklyStage = 28, promoScore = 130, latestTitle = "《回声》" },
    }
    state.rankings.npc = {}
    local myFans = state.resources.fans or 1000
    for i, t in ipairs(templates) do
        table.insert(state.rankings.npc, {
            name = t.name,
            company = t.company,
            fans = MathUtil.Round(myFans * (0.7 + i * 0.08) + t.fans * 0.2),
            weeklyStage = t.weeklyStage + math.random(-5, 8),
            promoScore = t.promoScore + math.random(-20, 40),
            latestTitle = t.latestTitle,
        })
    end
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
    local fansBoard, stageBoard, promoBoard = {}, {}, {}

    table.insert(fansBoard, {
        rank = 0, name = state.name, company = state.name, score = myFans, me = true, kind = "company",
    })
    table.insert(stageBoard, {
        rank = 0, name = state.name, company = state.name, score = myStage, me = true, kind = "company",
    })

    for _, npc in ipairs(state.rankings.npc or {}) do
        table.insert(fansBoard, {
            rank = 0, name = npc.name, company = npc.company, score = npc.fans or 0, me = false, kind = "npc",
        })
        table.insert(stageBoard, {
            rank = 0, name = npc.name, company = npc.company, score = npc.weeklyStage or 0, me = false, kind = "npc",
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

    -- 宣发窗：本公司发行物 + NPC 假成绩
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
