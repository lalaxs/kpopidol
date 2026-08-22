--[[
  TrophyService — 奖项殿堂：组合在各大舞台 / 通告赢得的荣誉聚合（纯逻辑，无 UI）

  设计参考（现实韩娱 → 游戏内）：
  · 打歌节目一位  → 音乐银行 / 人气歌谣等打歌节目；榜单第 1 名金杯，第 2~3 名银杯
  · 综艺/电台     → 收视/收听里程碑（对标 YouTube 播放量认证）；各节目按生涯累计分档
  · 专辑认证      → Circle Chart 金 / 铂金 / 钻石唱片认证（按累计销量）
  · 杂志封面      → Vogue / Elle 等顶级时尚杂志资源（按拍摄通告完成次数）
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local PromotionService = require("IdolCompany.Domain.PromotionService")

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

--- 聚合组合的全部舞台荣誉（历史与进行中回归实时计算，不落盘）
--- 去重：已归档回归以 summary.shows 为唯一数据源，避免与 promo.shows 重复计数
function TrophyService.CollectGroupTrophies(sim, group)
    local counts = {}
    for _, program in ipairs(Catalogs.AllPrograms()) do
        counts[program.id] = { ones = 0, podiums = 0, shows = 0, exposure = 0 }
    end
    local totalOnes, totalPodiums, totalShows, totalSales, totalReleases = 0, 0, 0, 0, 0

    local function addShow(show)
        local pid = PromotionService.ProgramIdOf(show)
        local entry = pid and counts[pid]
        if not entry then return end
        entry.shows = entry.shows + 1
        totalShows = totalShows + 1
        local rank = tonumber(show.rank) or 0
        if show.category == "music_show" then
            -- 打歌：第 1 名金杯 / 第 2~3 名银杯（不依赖历史 numberOne 标记，旧档按 rank 兼容判定）
            if rank == 1 then
                entry.ones = entry.ones + 1
                totalOnes = totalOnes + 1
            elseif rank == 2 or rank == 3 then
                entry.podiums = entry.podiums + 1
                totalPodiums = totalPodiums + 1
            end
        elseif show.category == "variety" then
            -- 综艺：累计收视人次
            entry.exposure = entry.exposure + (tonumber(show.viewers) or 0)
        elseif show.category == "radio" then
            -- 电台：累计收听人次
            entry.exposure = entry.exposure + (tonumber(show.listeners) or 0)
        end
    end

    for _, release in pairs(sim.state.releases or {}) do
        if release.groupId == group.id then
            totalReleases = totalReleases + 1
            local summary = release.summary
            if summary and type(summary.shows) == "table" then
                -- 已归档回归：以 summary 为唯一数据源
                for _, show in ipairs(summary.shows) do addShow(show) end
                totalSales = totalSales + (tonumber(summary.sales) or 0)
            else
                -- 进行中回归：读每场结算结果
                local promo = release.promo
                if promo then
                    for _, show in ipairs(promo.shows or {}) do
                        if show.status == "done" and show.result then
                            addShow({
                                name = show.name,
                                category = show.category,
                                rank = show.result.rank,
                                viewers = show.result.viewers,
                                listeners = show.result.listeners,
                            })
                        end
                    end
                    totalSales = totalSales + (tonumber(promo.sales and promo.sales.units) or 0)
                end
            end
        end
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
