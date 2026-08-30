-- 拆分自 Data/Schema.lua：偶像/角色数据域（经 Schema 聚合导出）
local Schema = {}

local Id = require("IdolCompany.Core.Id")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local CharacterEditor = require("IdolCompany.CharacterEditor")

local function Pick(list)
    return list[math.random(1, #list)]
end

local function RandomStyle()
    return Pick(Catalogs.STYLES).id
end

local function RandomPersonality()
    return Pick(Catalogs.PERSONALITIES).id
end

-- 天赋池：从 Catalogs.TRAITS 动态构建（稀有/普通分开），后续加标签无需改动此处
local function BuildTraitPools()
    local normal, rare = {}, {}
    for id, def in pairs(Catalogs.TRAITS) do
        if def.rare then
            table.insert(rare, id)
        else
            table.insert(normal, id)
        end
    end
    return normal, rare
end

local NORMAL_TRAIT_POOL, RARE_TRAIT_POOL = BuildTraitPools()

-- 稀有率：基础 25%，随试镜档位 rareChance 提升（普通 0.31 / 高潜 0.44 / 星级 0.55）
local function RollTraitId(rareChance)
    local rareOdds = 0.25 + (tonumber(rareChance) or 0.12) * 0.5
    if math.random() < rareOdds and #RARE_TRAIT_POOL > 0 then
        return RARE_TRAIT_POOL[math.random(1, #RARE_TRAIT_POOL)]
    end
    return NORMAL_TRAIT_POOL[math.random(1, #NORMAL_TRAIT_POOL)]
end

local function RollTraits(rareChance)
    local traits = {}
    table.insert(traits, RollTraitId(rareChance))
    if math.random() < 0.35 then
        local second
        repeat
            second = RollTraitId(rareChance)
        until second ~= traits[1]
        table.insert(traits, second)
    end
    return traits
end

local function HasRareTrait(traits)
    for _, traitId in ipairs(traits or {}) do
        local def = Catalogs.TRAITS[traitId]
        if def and def.rare then return true end
    end
    return false
end


function Schema.CalcIdolSalary(stats, traits)
    local sum = 0
    local count = 0
    for _, value in pairs(stats) do
        sum = sum + value
        count = count + 1
    end
    local avg = count > 0 and (sum / count) or 50
    local rareMulSign = HasRareTrait(traits) and 1.35 or 1.0
    local rareMulSalary = HasRareTrait(traits) and 1.2 or 1.0
    local signingFee = MathUtil.Round((7000 + avg * 160) * rareMulSign / 100) * 100
    local dailySalary = MathUtil.Round((900 + avg * 28) * rareMulSalary / 50) * 50
    return signingFee, dailySalary, avg
end

--- 解雇补偿按七天日薪结算，统一向上取整到百位，避免 UI 与服务端计算不一致。
function Schema.CalcFireFee(person)
    local dailySalary = math.max(0, tonumber(person and person.dailySalary) or 0)
    return math.ceil(dailySalary * 7 / 100) * 100
end

--- 偶像当前日薪 = 签约基础日薪 + 粉丝加成（巨星身价：粉丝越多日薪越高）。
--- 加成对数缩放：coef × ln(1 + 个人粉 / base)，早期无感、巨星级显著但收益递减。
function Schema.CalcFanSalaryBonus(personalFans)
    local cfg = Catalogs.SALARY_FAN or {}
    local coef = tonumber(cfg.coef) or 0
    if coef <= 0 then return 0 end
    local base = math.max(1, tonumber(cfg.base) or 100000)
    local fans = math.max(0, tonumber(personalFans) or 0)
    return coef * math.log(1 + fans / base)
end

--- 重算偶像日薪并写回（dailySalary = baseSalary + 粉丝加成，取整到 50）。
--- 老存档惰性迁移：无 baseSalary 时把现有 dailySalary 视为签约基础值。
--- @return number oldSalary 刷新前的日薪
--- @return number newSalary 刷新后的日薪
function Schema.ApplyIdolFanSalary(idol)
    if not idol or idol.status == "retired" then
        local frozen = MathUtil.Round(math.max(0, tonumber(idol and idol.dailySalary) or 0))
        return frozen, frozen
    end
    local oldSalary = math.max(0, tonumber(idol.dailySalary) or 0)
    idol.baseSalary = math.max(0, tonumber(idol.baseSalary) or oldSalary)
    local bonus = Schema.CalcFanSalaryBonus(idol.personalFans)
    local newSalary = MathUtil.Round((idol.baseSalary + bonus) / 50) * 50
    idol.dailySalary = newSalary
    return oldSalary, newSalary
end

function Schema.StatGrade(value)
    value = tonumber(value) or 0
    if value >= 90 then return "S"
    elseif value >= 80 then return "A"
    elseif value >= 70 then return "B"
    elseif value >= 60 then return "C"
    elseif value >= 50 then return "D"
    end
    return "F"
end

--- 练习生某属性的成长上限（由资质品质决定）；无品质数据按 99 兜底
function Schema.StatCap(idol, statId)
    local caps = idol and idol.quality and idol.quality.caps
    local cap = caps and caps[statId]
    return (tonumber(cap) and cap) or 99
end

function Schema.CreateIdol(options)
    options = options or {}
    local boost = options.boost or 0
    local stats = {
        looks = MathUtil.Clamp(math.random(40, 70) + boost, 1, 99),
        vocal = MathUtil.Clamp(math.random(40, 70) + boost, 1, 99),
        dance = MathUtil.Clamp(math.random(40, 70) + boost, 1, 99),
        stage = MathUtil.Clamp(math.random(35, 65) + boost, 1, 99),
        rap = MathUtil.Clamp(math.random(30, 60) + boost, 1, 99),
        eq = MathUtil.Clamp(math.random(40, 70) + boost, 1, 99),
        iq = MathUtil.Clamp(math.random(40, 70) + boost, 1, 99),
        creative = MathUtil.Clamp(math.random(30, 60) + boost, 1, 99),
    }
    -- 资质品质：决定每属性成长上限（品质 = 上限，天赋 = 速度，两维度正交）
    local qualityLevel = options.quality or Catalogs.RollQuality(options.rareChance)
    local quality = { level = qualityLevel, caps = options.caps or Catalogs.RollCaps(qualityLevel) }
    -- 初始属性不允许超过品质上限（招募高 boost 时可能触发）
    for k, v in pairs(stats) do
        if quality.caps[k] then
            stats[k] = MathUtil.Clamp(v, 1, quality.caps[k])
        end
    end
    local traits = options.traits or RollTraits(options.rareChance or 0.12)
    local signingFee, dailySalary = Schema.CalcIdolSalary(stats, traits)
    local gender = options.gender or (math.random() < 0.55 and "F" or "M")
    -- 试镜/招募角色名字：45% 取单字名（两字姓名），55% 取双字艺名（三字姓名）
    -- 传入 usedNames（名字集合）时自动避让重名；尝试上限防止名字空间耗尽时死循环
    local name = options.name
    if not name then
        local used = options.usedNames
        local attempts = 0
        repeat
            if math.random() < 0.45 then
                local singlePool = (gender == "M" or gender == "male") and Catalogs.IDOL_MALE_SINGLE_NAMES or Catalogs.IDOL_FEMALE_SINGLE_NAMES
                name = Pick(Catalogs.LAST_NAMES) .. Pick(singlePool)
            else
                name = Pick(Catalogs.LAST_NAMES) .. Pick(Catalogs.FIRST_NAMES)
            end
            attempts = attempts + 1
        until (not used) or (not used[name]) or attempts >= 30
    end
    local appearanceGender = (gender == "M" or gender == "male") and "male" or "female"
    local appearance = options.appearance
        or CharacterEditor.CreateRandomAppearance(name, appearanceGender)
    if appearance then
        appearance = CharacterEditor.NormalizeAppearance(appearance)
        appearance.name = name
    end
    return {
        id = options.id or Id.Next("idol"),
        name = name,
        gender = gender,
        appearance = appearance,
        stats = stats,
        quality = quality,
        style = options.style or RandomStyle(),
        personality = options.personality or RandomPersonality(),
        traits = traits,
        condition = {
            -- 健康/心情/体力初始均为满值：心情与体力仅休息日程恢复，健康只降不升（后期道具恢复），健康归零 = 退圈
            health = options.health or 100,
            mood = options.mood or 100,
            stamina = options.stamina or 100,
            injuryUntil = nil,
        },
        personalFans = math.max(0, tonumber(options.personalFans) or math.random(0, 100)),
        casualFans = options.casualFans,
        loyalFans = options.loyalFans,
        haters = 0,
        dailySalary = dailySalary,
        baseSalary = dailySalary,
        signingFeePaid = signingFee,
        groupId = nil,
        roomId = options.roomId or "office",
        debuted = false,
        status = "idle",
    }
end


function Schema.DetectForm(memberGenders)
    if #memberGenders <= 0 then return "solo" end
    if #memberGenders == 1 then return "solo" end
    local hasF, hasM = false, false
    for _, gender in ipairs(memberGenders) do
        if gender == "F" then hasF = true end
        if gender == "M" then hasM = true end
    end
    if hasF and hasM then return "mixed" end
    if hasF then return "girl" end
    return "boy"
end

return Schema
