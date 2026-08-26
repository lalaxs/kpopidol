--[[
  TrophyService — 奖项殿堂：组合的荣誉聚合（纯逻辑，无 UI）

  设计参考（现实韩娱 → 游戏内）：
  · 专辑认证      → Circle Chart 金 / 铂金 / 钻石唱片认证（按累计销量）
  · 杂志封面      → Vogue / Elle 等顶级时尚杂志资源（按拍摄通告完成次数）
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

--- 聚合组合的全部荣誉（历史与进行中回归实时计算，不落盘）
--- 专辑累计销量 = 已结算回归 summary.sales + 进行中回归 promo.sales 之和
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
    local trophyCounts = group.trophyCounts or {}
    return {
        totalSales = totalSales,
        totalReleases = totalReleases,
        magazine = tonumber(trophyCounts.magazine) or 0,
        magazineSales = tonumber(trophyCounts.magazineSales) or 0,
    }
end

return TrophyService
