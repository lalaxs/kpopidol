-- 拆分自 Data/Catalogs.lua：活动数据域（经 Catalogs 聚合导出）
local Catalogs = {}

-- 全年/分期活动。scope: group 全员 / member 个人 / both 可选
-- 时长统一固定为 10 分钟（1/6 小时），收益按次结算。
-- 加粉 = 固定基础 + fansPct × 对数缩放（Shared.FanScale）：
--   体量越大单次吸粉越多（巨星感），但增长率递减，配合每日衰减形成自然平衡点。
-- 10 分钟的高频率由「体力消耗」闸门控制（12~24 体力/次，体力与训练共用）。
Catalogs.ACTIVITIES = {
    teaser = {
        id = "teaser",
        label = "预告片",
        scope = "group",
        phases = { "prep" },
        minCompanyFans = 0,
        durationHours = 1/6,
        fee = 1000,
        stamina = 12,
        heat = 8,
        checks = { "stage", "looks" },
        fans = 8,
        fansPct = 0.0015,
        color = "lavender",
        desc = "全员出镜拍回归预告片，为下一次回归攒话题与粉丝激情。",
    },
    magazine = {
        id = "magazine",
        label = "杂志拍摄",
        scope = "member",
        phases = { "prep", "promo" },
        minCompanyFans = 500,
        durationHours = 1/6,
        fee = 1000,
        stamina = 14,
        heat = 6,
        personalFans = 15,
        personalFansPct = 0.002,
        fans = 10,
        fansPct = 0.002,
        checks = { "looks" },
        color = "coral",
        desc = "时尚杂志内页拍摄。造型与镜头感决定成片质量，个人粉与组合荣誉双收。",
    },
    social = {
        id = "social",
        label = "社交更新",
        scope = "both",
        phases = { "prep", "promo" },
        minCompanyFans = 0,
        durationHours = 1/6,
        fee = 0,
        stamina = 3,
        heat = 2,
        checks = { "eq", "looks" },
        fans = 3,
        fansPct = 0.001,
        cooldownHours = 12,
        color = "lemon",
        desc = "成员日常社交动态。免费、快、有冷却，适合穿插在忙碌日程里的低成本曝光。",
    },
    fansign = {
        id = "fansign",
        label = "粉丝见面会",
        scope = "group",
        phases = { "prep", "promo" },
        minCompanyFans = 2000,
        durationHours = 1/6,
        fee = 2000,
        stamina = 24,
        heat = 8,
        cashBase = 8000,
        checks = { "stage", "looks" },
        fans = 22,
        fansPct = 0.004,
        color = "primary",
        desc = "线下粉丝见面会。公司粉丝达到门槛即可举办，人气越旺门票收入越高。",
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

function Catalogs.ActivityAllowedInPhase(def, phase)
    if not def then return false end
    for _, item in ipairs(def.phases or {}) do
        if item == phase then return true end
    end
    return false
end

return Catalogs
