--[[
  NetizenNames — 模拟网友网名生成器
  设计原则：真实网名不是「被设计出来的可爱名」，而是用户随手起的——
  自带个人信息锚点（姓氏/地域/职业/数字/生活状态），风格粗糙且多样。

  按真实微博用户画像分配风格权重（数据见 Catalogs.WEIBO_NICKNAME_DATA）：
    ~14% 平台默认名    用户88432159（偶尔出现，不宜太多）
    ~39% 真名式        王雨桐 / 李思远
    ~28% 个人特征      爱喝奶茶的喵 / 想退休的社畜
    ~19% 文艺/英文     一叶知秋 / Ivy

  热搜评论按角色微调权重，并混合角色风格化昵称池，
  保持「粉丝是粉丝、路人是路人」的匹配感。
  纯领域逻辑，无 UI / 无网络。
]]

local Catalogs = require("IdolCompany.Data.Catalogs")

local NetizenNames = {}

-- 会话级近期去重：同一昵称短时间内不重复出现在玩家眼前
local recentNames = {}
local MAX_RECENT_NAMES = 48

-- 角色风格化昵称池的混合比例（热搜评论时）
local STYLE_NAME_MIX = 0.4

local function Pick(list, rnd)
    list = list or {}
    if #list <= 0 then return nil end
    return list[rnd(1, #list)]
end

local function RandDigits(n, rnd)
    local parts = {}
    for i = 1, n do
        parts[i] = tostring(rnd(0, 9))
    end
    return table.concat(parts)
end

--- 按概率追加数字后缀（年份/小数字/随机位），真实网名常带数字
local function MaybeAppendDigits(name, rate, rnd)
    if rnd() >= (rate or 0.3) then return name end
    local roll = rnd()
    if roll < 0.45 then
        return name .. rnd(1980, 2008)    -- 出生年份
    elseif roll < 0.75 then
        return name .. rnd(1, 999)         -- 小数字
    else
        return name .. RandDigits(2, rnd)  -- 随机位
    end
end

-- 各风格的生成函数
local generators = {
    -- 平台默认名：用户 + 8 位数字
    default = function(data, rnd)
        return "用户" .. RandDigits(8, rnd)
    end,
    -- 真名式：姓氏 × 名字（可带数字）
    real = function(data, rnd)
        return MaybeAppendDigits(Pick(data.lastNames, rnd) .. Pick(data.givenNames, rnd), 0.3, rnd)
    end,
    -- 个人特征短语（前缀 × 后缀）
    feature = function(data, rnd)
        return Pick(data.featurePrefix, rnd) .. Pick(data.featureSuffix, rnd)
    end,
    -- 文艺四字 / 英文名
    literary = function(data, rnd)
        if rnd() < 0.65 then
            return MaybeAppendDigits(Pick(data.literary, rnd), 0.15, rnd)
        end
        return Pick(data.englishNames, rnd)
    end,
}

--- 按权重抽一个风格（支持角色系数微调）
---@param baseWeights table<string, number>
---@param tweaks table<string, number>|nil
---@param rnd function math.random 兼容随机源（可注入确定性 RNG）
local function WeightedStyle(baseWeights, tweaks, rnd)
    local items = {}
    local total = 0
    for style, weight in pairs(baseWeights) do
        local mult = (tweaks and tweaks[style]) or 1
        local w = weight * mult
        if w > 0 then
            table.insert(items, { style = style, weight = w })
            total = total + w
        end
    end
    if total <= 0 then return "real" end
    local roll = rnd() * total
    for _, item in ipairs(items) do
        roll = roll - item.weight
        if roll <= 0 then return item.style end
    end
    return items[#items].style
end

local function IsRecent(name)
    for _, recent in ipairs(recentNames) do
        if recent == name then return true end
    end
    return false
end

local function Remember(name)
    table.insert(recentNames, name)
    if #recentNames > MAX_RECENT_NAMES then
        table.remove(recentNames, 1)
    end
end

--- 核心生成：权重生成 + 可选风格池混合，全部过近期去重
---@param rnd function math.random 兼容随机源
---@param useGlobalRecent boolean true=模块级会话去重（普通评论）；false=批次内去重（确定性讨论串，跨会话一致）
local function GenerateCore(weights, tweaks, stylePool, rnd, useGlobalRecent)
    -- 确定性模式：去重表也是确定性的（由同一 rng 流驱动），跨会话结果一致
    local localUsed = useGlobalRecent and nil or {}
    local function IsRecentLocal(name)
        if useGlobalRecent then return IsRecent(name) end
        return localUsed[name] == true
    end
    local function RememberLocal(name)
        if useGlobalRecent then return Remember(name) end
        localUsed[name] = true
    end
    local data = Catalogs.WEIBO_NICKNAME_DATA
    for _ = 1, 14 do
        local name
        if stylePool and #stylePool > 0 and rnd() < STYLE_NAME_MIX then
            name = Pick(stylePool, rnd)
        else
            local style = WeightedStyle(weights, tweaks, rnd)
            name = generators[style](data, rnd)
        end
        if name and not IsRecentLocal(name) then
            RememberLocal(name)
            return name
        end
    end
    -- 兜底：绕过近期去重（生成空间巨大，几乎不会走到）
    local style = WeightedStyle(weights, tweaks, rnd)
    local name = generators[style](data, rnd)
    RememberLocal(name)
    return name
end

--- 普通评论网名：按真实人口画像权重生成（模块级会话去重）
function NetizenNames.Generate()
    local data = Catalogs.WEIBO_NICKNAME_DATA
    return GenerateCore(data.weights, nil, nil, math.random, true)
end

--- 热搜评论网名：按角色微调权重，并混合角色风格化昵称池
---@param style string 社区风格：fan/passerby/hater/pundit/fun/anti/marketing
---@param rnd function math.random 兼容随机源（nil 用全局 math.random + 会话去重；
---  传入确定性 RNG 时改用批次内去重，保证同种子昵称序列完全一致）
function NetizenNames.GenerateForStyle(style, rnd)
    local data = Catalogs.WEIBO_NICKNAME_DATA
    local tweaks = data.styleWeightTweaks[style]
    local pool = data.styleNames[style]
    if rnd then
        return GenerateCore(data.weights, tweaks, pool, rnd, false)
    end
    return GenerateCore(data.weights, tweaks, pool, math.random, true)
end

return NetizenNames
