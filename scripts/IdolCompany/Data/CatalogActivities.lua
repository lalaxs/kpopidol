-- 拆分自 Data/Catalogs.lua：活动数据域（经 Catalogs 聚合导出）
local Catalogs = {}

-- 全年/分期活动。scope: group 全员 / member 个人 / both 可选
-- 时长统一固定为 10 分钟（1/6 小时），收益按次结算。
-- 加粉 = 固定基础 + fansPct × 对数缩放（Shared.FanScale）：
--   体量越大单次吸粉越多（巨星感），但增长率递减，配合每日衰减形成自然平衡点。
-- 10 分钟的高频率由「体力消耗」闸门控制（12~24 体力/次，体力与训练共用）。
-- 参与门槛 minGroupFans：按组合粉丝（groupFans = 成员个人粉之和 + 团粉盘）判定，
-- 与节目池（CatalogShows）同一量尺；报名瞬间校验，已安排的活动不追溯。
-- 制作档位 tiers：预告片/杂志/见面会分三档制作规格，费用与收益逐档提升；
--   顶层字段 = 第一档（普通）数值，未带 tierId 的旧存档/脚本按普通档结算。
Catalogs.ACTIVITIES = {
    teaser = {
        id = "teaser",
        label = "预告片",
        scope = "group",
        phases = { "prep" },
        minGroupFans = 0,
        durationHours = 1/6,
        checks = { "stage", "looks" },
        color = "lavender",
        desc = "全员出镜拍回归预告片，为下一次回归攒话题与粉丝激情。制作规格分三档，规格越高话题与吸粉越猛。",
        tiers = {
            { id = "basic",  label = "普通制作", fee = 1000, stamina = 12, heat = 8,  fans = 8,  fansPct = 0.0015 },
            { id = "fine",   label = "精良制作", fee = 3000, stamina = 16, heat = 14, fans = 15, fansPct = 0.0022 },
            { id = "luxury", label = "豪华制作", fee = 8000, stamina = 22, heat = 24, fans = 28, fansPct = 0.0035 },
        },
        -- 以下为普通档默认值（兼容无 tierId 的旧存档与脚本）
        fee = 1000,
        stamina = 12,
        heat = 8,
        fans = 8,
        fansPct = 0.0015,
    },
    magazine = {
        id = "magazine",
        label = "杂志拍摄",
        scope = "member",
        phases = { "prep", "promo" },
        minGroupFans = 2000, -- 个人曝光第一档：组合要有基本盘才接得到杂志通告
        durationHours = 1/6,
        checks = { "looks" },
        color = "coral",
        desc = "时尚杂志内页拍摄。造型与镜头感决定成片质量，个人粉与组合荣誉双收。页版规格分三档，规格越高曝光越大。",
        tiers = {
            { id = "basic", label = "普通页版", fee = 1000, stamina = 14, heat = 6,  fans = 10, fansPct = 0.002,  personalFans = 15, personalFansPct = 0.002 },
            { id = "fine",  label = "精修内页", fee = 3000, stamina = 18, heat = 10, fans = 18, fansPct = 0.0028, personalFans = 28, personalFansPct = 0.0028 },
            { id = "cover", label = "封面大片", fee = 8000, stamina = 24, heat = 16, fans = 32, fansPct = 0.004,  personalFans = 50, personalFansPct = 0.0045 },
        },
        -- 以下为普通档默认值（兼容无 tierId 的旧存档与脚本）
        fee = 1000,
        stamina = 14,
        heat = 6,
        fans = 10,
        fansPct = 0.002,
        personalFans = 15,
        personalFansPct = 0.002,
    },
    social = {
        id = "social",
        label = "社交更新",
        scope = "both",
        phases = { "prep", "promo" },
        minGroupFans = 0,
        durationHours = 1/6,
        fee = 0,
        stamina = 3,
        heat = 2,
        checks = { "eq", "looks" },
        fans = 3,
        fansPct = 0.001,
        cooldownHours = 4,
        color = "lemon",
        desc = "成员日常社交动态。免费、快、有冷却，适合穿插在忙碌日程里的低成本曝光。",
    },
    fansign = {
        id = "fansign",
        label = "粉丝见面会",
        scope = "group",
        phases = { "prep", "promo" },
        minGroupFans = 10000, -- 线下活动档：与名曲挑战/音源银行同档，门票收入对应人气
        durationHours = 1/6,
        -- 门票收入 = cashBase × ln(1 + 组合粉 / cashFanScale) × 检定分（对数缩放）：
        --   小型场馆门槛 1 万粉收入约 600 < 报名费 2000（前期亏钱办活动换涨粉），
        --   5 万粉打平，100 万粉约 1.5 万，500 万粉巨星约 2.5 万（后期靠见面会赚钱）
        cashFanScale = 100000,
        checks = { "stage", "looks" },
        color = "primary",
        desc = "线下粉丝见面会。前期人气不足会亏本举办，粉丝量级上来后门票收入越来越可观。场馆规格分三档，规格越高门票收入越可观。",
        tiers = {
            { id = "small", label = "小型场馆", fee = 2000,  stamina = 24, heat = 8,  fans = 22, fansPct = 0.004,  cashBase = 8000 },
            { id = "std",   label = "标准场馆", fee = 5000,  stamina = 30, heat = 13, fans = 38, fansPct = 0.0055, cashBase = 16000 },
            { id = "large", label = "大型场馆", fee = 12000, stamina = 38, heat = 20, fans = 60, fansPct = 0.008,  cashBase = 32000 },
        },
        -- 以下为小型场馆默认值（兼容无 tierId 的旧存档与脚本）
        fee = 2000,
        stamina = 24,
        heat = 8,
        fans = 22,
        fansPct = 0.004,
        cashBase = 8000,
    },
}

Catalogs.ACTIVITY_COLORS = {
    lavender = { 232, 226, 255, 255 },
    coral = { 255, 228, 232, 255 },
    mint = { 214, 244, 236, 255 },
    lemon = { 255, 242, 210, 255 },
    primary = { 255, 228, 234, 255 },
    muted = { 236, 230, 236, 255 },
    show = { 48, 36, 62, 255 },
}

function Catalogs.Activity(id)
    return Catalogs.ACTIVITIES[id]
end

--- 解析活动制作档位，返回（合并视图, 档位表）。
--- 合并视图 = 活动 def 为底 + 档位字段覆盖（label 保留活动名，档位名放 tierLabel）；
--- 无 tiers 的活动（社交更新）返回原 def 与 nil；tierId 缺省/未知时取第一档。
function Catalogs.ActivityTierView(def, tierId)
    if not def then return nil, nil end
    local tiers = def.tiers
    if not tiers or #tiers == 0 then return def, nil end
    local tier = tiers[1]
    if tierId then
        for _, item in ipairs(tiers) do
            if item.id == tierId then tier = item break end
        end
    end
    local view = {}
    for k, v in pairs(def) do
        if k ~= "tiers" then view[k] = v end
    end
    for k, v in pairs(tier) do
        if k ~= "id" and k ~= "label" then view[k] = v end
    end
    view.tierId = tier.id
    view.tierLabel = tier.label
    return view, tier
end

function Catalogs.ActivityAllowedInPhase(def, phase)
    if not def then return false end
    for _, item in ipairs(def.phases or {}) do
        if item == phase then return true end
    end
    return false
end

return Catalogs
