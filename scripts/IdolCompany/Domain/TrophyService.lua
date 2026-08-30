--[[
  TrophyService — 奖项殿堂：组合在各舞台 / 通告赢得的荣誉聚合（纯逻辑，无 UI）

  设计参考（现实韩娱 → 游戏内）：
  · 打歌节目一位  → 新秀场 / 音源银行 / 国民歌谣等打歌舞台；分数达一位线记金杯，前三线记银杯
  · 综艺/电台     → 收视/收听里程碑（对标 YouTube 播放量认证）；各节目按生涯累计分档
  · 专辑认证      → Circle Chart 金 / 铂金 / 钻石唱片认证（按累计销量）
  · 杂志封面      → Vogue / Elle 等顶级时尚杂志资源（按拍摄通告完成次数）

  数据口径：舞台荣誉在结算时逐场累加进 group.trophyCounts.programs[programId]
  （见 ShowService 的 AccumulateGroupTrophy），聚合层只做求和展示；
  活动页 done 场次隔天被清理，因此不做"遍历回归实时计算"。
]]

local Catalogs = require("IdolCompany.Data.Catalogs")

local TrophyService = {}

--- 按生涯累计曝光量判定里程碑档位（金 / 铂金 / 钻石），未达返回 nil
function TrophyService.ExposureTier(exposure)
    local tiers = Catalogs.EXPOSURE and Catalogs.EXPOSURE.tiers or {}
    for i = #tiers, 1, -1 do
        local tier = tiers[i]
        if (tonumber(exposure) or 0) >= (tier.threshold or 0) then
            return tier
        end
    end
    return nil
end

--- 聚合组合的全部荣誉：节目奖杯自 trophyCounts.programs 求和，专辑销量仍按 releases 实时计算
function TrophyService.CollectGroupTrophies(sim, group)
    local totalSales, totalReleases = 0, 0
    for _, release in pairs(sim.state.releases or {}) do
        if release.groupId == group.id then
            totalReleases = totalReleases + 1
            local summary = release.summary
            if summary then
                totalSales = totalSales + (tonumber(summary.sales) or 0)
            else
                local promo = release.promo
                if promo then
                    totalSales = totalSales + (tonumber(promo.sales and promo.sales.units) or 0)
                end
            end
        end
    end

    -- 初始化全节目零值卡（未登台的节目显示灰杯）
    local counts = {}
    for _, program in ipairs(Catalogs.AllPrograms()) do
        counts[program.id] = { ones = 0, podiums = 0, shows = 0, exposure = 0 }
    end
    -- 汇总生涯累加器（旧存档无 programs 时为空表，全部从零起步）
    local tcPrograms = type(group.trophyCounts) == "table"
        and group.trophyCounts.programs or {}
    local totalOnes, totalPodiums, totalShows = 0, 0, 0
    for programId, c in pairs(tcPrograms) do
        local entry = counts[programId]
        if entry == nil then
            entry = { ones = 0, podiums = 0, shows = 0, exposure = 0 }
            counts[programId] = entry
        end
        entry.ones = entry.ones + (tonumber(c.ones) or 0)
        entry.podiums = entry.podiums + (tonumber(c.podiums) or 0)
        entry.shows = entry.shows + (tonumber(c.shows) or 0)
        entry.exposure = entry.exposure + (tonumber(c.exposure) or 0)
        totalOnes = totalOnes + (tonumber(c.ones) or 0)
        totalPodiums = totalPodiums + (tonumber(c.podiums) or 0)
        totalShows = totalShows + (tonumber(c.shows) or 0)
    end

    local trophyCounts = group.trophyCounts or {}
    return {
        counts = counts,
        totalOnes = totalOnes,
        totalPodiums = totalPodiums,
        totalShows = totalShows,
        totalSales = totalSales,
        totalReleases = totalReleases,
        magazine = tonumber(trophyCounts.magazine) or 0,
        magazineSales = tonumber(trophyCounts.magazineSales) or 0,
    }
end

return TrophyService
