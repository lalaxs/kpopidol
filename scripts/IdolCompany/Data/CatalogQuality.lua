--[[
  CatalogQuality — 练习生「资质品质」配置

  设计定位：品质 = 成长上限（cap），天赋 TRAITS = 成长速度，两者正交。
  - 品质档位 S/A/B/C/D 决定每个属性最终能练到的最高值
  - 每属性上限在档位基准上 ±3 浮动（looks 天生脸，基准 +3）
  - 招募档位 rareChance 越高，S/A 概率越高、D 越低
]]

local MathUtil = require("IdolCompany.Core.MathUtil")

local CatalogQuality = {}

local STAT_IDS = { "looks", "vocal", "dance", "stage", "rap", "eq", "iq", "creative" }

-- 品质档位：base = 该档属性基准上限；odds = 基础概率（随 rareChance 浮动）
CatalogQuality.QUALITIES = {
    S = {
        label = "S级资质", base = 100, odds = 0.05, rank = 5,
        color = { 255, 200, 87, 255 }, -- 金
        desc = "万中无一的天才胚子，绝大部分属性都能练到顶尖（上限约 97~100），是未来之星。",
    },
    A = {
        label = "A级资质", base = 93, odds = 0.15, rank = 4,
        color = { 168, 130, 255, 255 }, -- 紫
        desc = "资质出众，各属性上限约 90~96，足以撑起顶级偶像的核心技能。",
    },
    B = {
        label = "B级资质", base = 86, odds = 0.30, rank = 3,
        color = { 96, 165, 250, 255 }, -- 蓝
        desc = "资质中上，各属性上限约 83~89，是组合里的中坚力量。",
    },
    C = {
        label = "C级资质", base = 80, odds = 0.35, rank = 2,
        color = { 94, 196, 160, 255 }, -- 绿
        desc = "资质平平，各属性上限约 77~83，勤能补拙但天花板有限。",
    },
    D = {
        label = "D级资质", base = 74, odds = 0.15, rank = 1,
        color = { 138, 132, 148, 255 }, -- 灰
        desc = "资质有限，各属性上限约 71~77，适合作为过渡成员培养。",
    },
}

local QUALITY_ORDER = { "S", "A", "B", "C", "D" }

--- 按权重抽取品质档位。rareChance（试镜档位）越高 S/A 概率越高、D 越低。
---@param rareChance number|nil 试镜档位稀有率（普通 0.31 / 高潜 0.44 / 星级 0.55）
---@return string 品质档位 id（S/A/B/C/D）
function CatalogQuality.RollQuality(rareChance)
    rareChance = math.max(0, tonumber(rareChance) or 0.12)
    local shift = math.min(rareChance, 0.35)
    local weights = {
        S = CatalogQuality.QUALITIES.S.odds + shift * 0.30,
        A = CatalogQuality.QUALITIES.A.odds + shift * 0.25,
        B = CatalogQuality.QUALITIES.B.odds,
        C = CatalogQuality.QUALITIES.C.odds,
        D = math.max(0.02, CatalogQuality.QUALITIES.D.odds - shift * 0.20),
    }
    local total = 0
    for _, w in pairs(weights) do total = total + w end
    local roll = math.random() * total
    local acc = 0
    for _, id in ipairs(QUALITY_ORDER) do
        acc = acc + weights[id]
        if roll <= acc then return id end
    end
    return "C"
end

--- 生成某档位的每属性上限：基准 ±3（looks 天生脸，基准 +3），整体夹在 [60, 100]。
---@param qualityLevel string 品质档位 id
---@return table statId -> cap
function CatalogQuality.RollCaps(qualityLevel)
    local def = CatalogQuality.QUALITIES[qualityLevel] or CatalogQuality.QUALITIES.B
    local caps = {}
    for _, statId in ipairs(STAT_IDS) do
        local base = def.base
        if statId == "looks" then base = base + 3 end
        caps[statId] = MathUtil.Clamp(base + (math.random(1, 7) - 4), 60, 100)
    end
    return caps
end

--- 品质档位定义
function CatalogQuality.Quality(level)
    return CatalogQuality.QUALITIES[level]
end

--- 品质标签文本
function CatalogQuality.QualityLabel(level)
    local def = CatalogQuality.QUALITIES[level]
    return def and def.label or tostring(level or "-")
end

return CatalogQuality
