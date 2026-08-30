local Catalogs = {}

-- ===== 拆分出的数据域（接口兼容：子模块合并回 Catalogs 表）=====
local Merge = function(target, source)
    for k, v in pairs(source) do
        if target[k] == nil then target[k] = v end
    end
end
Merge(Catalogs, require("IdolCompany.Data.CatalogShows"))
Merge(Catalogs, require("IdolCompany.Data.CatalogActivities"))
Merge(Catalogs, require("IdolCompany.Data.CatalogTags"))
Merge(Catalogs, require("IdolCompany.Data.CatalogNames"))
Merge(Catalogs, require("IdolCompany.Data.CatalogEconomy"))
Merge(Catalogs, require("IdolCompany.Data.CatalogWeibo"))
Merge(Catalogs, require("IdolCompany.Data.CatalogCompany"))
Merge(Catalogs, require("IdolCompany.Data.CatalogDecor"))
Merge(Catalogs, require("IdolCompany.Data.CatalogQuality"))

-- 历史活动页兼容接口：当前节目配置拆在 CatalogShows.lua，统一导出旧页面需要的访问方式。
Catalogs.PROGRAMS = Catalogs.PROGRAMS or {}
if #Catalogs.PROGRAMS == 0 then
    for _, def in ipairs(Catalogs.ShowsByCategory and Catalogs.ShowsByCategory() or {}) do
        table.insert(Catalogs.PROGRAMS, def)
    end
end
function Catalogs.Program(id)
    for _, program in ipairs(Catalogs.PROGRAMS or {}) do
        if program.id == id then return program end
    end
    return nil
end
function Catalogs.AllPrograms()
    local list = {}
    for _, program in ipairs(Catalogs.PROGRAMS or {}) do table.insert(list, program) end
    return list
end
function Catalogs.ProgramScoring(programOrId)
    local program = type(programOrId) == "string" and Catalogs.Program(programOrId) or programOrId
    if type(program) == "table" and type(program.scoring) == "table" and #program.scoring > 0 then return program.scoring end
    if type(program) == "table" and (program.category == "variety" or program.category == "radio") then
        -- 综艺/电台：表现 + 临场互动 + 观众反应为主轴，另抽一部分趋势热度权重；
        -- interaction/audience 轴取 live.axisTally 累计，sns 取组合趋势热度折算
        return {
            { id = "performance", label = "综艺表现", weight = 40, hint = "成员完成度、临场反应与节目节奏" },
            { id = "interaction", label = "临场互动", weight = 25, hint = "接梗、游戏、主持追问与队友配合" },
            { id = "audience", label = "观众反应", weight = 20, hint = "现场笑声、欢呼与话题扩散" },
            { id = "sns", label = "趋势热度", weight = 15, hint = "组合近期网络社区趋势热度折算" },
        }
    end
    return {
        { id = "live", label = "现场完成", weight = 40, hint = "成员技能、心情与筹备完成度" },
        { id = "digital", label = "音源分数", weight = 35, hint = "专辑当前音源榜名次折算" },
        { id = "sns", label = "趋势热度", weight = 25, hint = "组合与回归相关话题的趋势热度" },
    }
end
function Catalogs.ProgramNeedsSong(programOrId)
    -- 打歌 / 综艺 / 电台统一要求从回归专辑中选择上场曲目；program 为空时保守返回 false。
    local program = type(programOrId) == "string" and Catalogs.Program(programOrId) or programOrId
    return type(program) == "table"
end

Catalogs.STYLES = {
    { id = "pure", label = "清纯" },
    { id = "cute", label = "可爱" },
    { id = "sexy", label = "性感" },
    { id = "cool", label = "帅气" },
}

Catalogs.STYLE_LABEL = {
    pure = "清纯",
    cute = "可爱",
    sexy = "性感",
    cool = "帅气",
}

-- 天赋特质 30 个：稀有 10 + 普通 20，效果用 effects 表声明（键见 Shared.TraitSum / TraitMul）。
-- 效果乘区统一为加法叠加（final = base × (1 + Σ effects[key])），防止多标签相乘爆炸。
Catalogs.TRAITS = {
    -- ===== 稀有（10）=====
    stage_monster = {
        id = "stage_monster", label = "舞台怪物", rare = true,
        desc = "天生的舞台王者，舞台完成度 +8%，个人趋势热度 +6。",
        effects = { stageBonus = 0.08, trendScore = 6 },
    },
    diehard = {
        id = "diehard", label = "死忠磁铁", rare = true,
        desc = "更容易沉淀忠实粉丝，吸粉量 +5%，个人趋势热度 +3。",
        effects = { fanMul = 0.05, trendScore = 3 },
    },
    born_singer = {
        id = "born_singer", label = "天生歌者", rare = true,
        desc = "声乐天赋异禀，声乐成长 +12%，舞台完成度 +3%。",
        effects = { vocalGain = 0.12, stageBonus = 0.03 },
    },
    dance_genius = {
        id = "dance_genius", label = "舞林天才", rare = true,
        desc = "身体就是节拍，舞蹈成长 +12%，舞台完成度 +3%。",
        effects = { danceGain = 0.12, stageBonus = 0.03 },
    },
    star_face = {
        id = "star_face", label = "天生上镜", rare = true,
        desc = "镜头感与生俱来，造型成长 +12%，趋势热度 +8%。",
        effects = { looksGain = 0.12, snsMul = 0.08 },
    },
    charisma = {
        id = "charisma", label = "万人迷", rare = true,
        desc = "人群中的焦点，吸粉量 +12%。",
        effects = { fanMul = 0.12 },
    },
    brainiac = {
        id = "brainiac", label = "智多星", rare = true,
        desc = "高材生体质，文化课成长 +15%，素养课收益 +5%。",
        effects = { iqGain = 0.15, lessonGain = 0.05 },
    },
    luck_star = {
        id = "luck_star", label = "幸运星", rare = true,
        desc = "关键时刻总有运气加成，舞台失误率 -30%。",
        effects = { showRisk = -0.30 },
    },
    iron_will = {
        id = "iron_will", label = "钢铁意志", rare = true,
        desc = "心理素质极强，练习心情损耗 -30%，健康流失减缓 10%。",
        effects = { moodCost = -0.30, healthDecay = -0.10 },
    },
    synergy = {
        id = "synergy", label = "团体催化剂", rare = true,
        desc = "能让队友更好，同队成员舞台完成度 +4%。",
        effects = { teamStage = 0.04 },
    },

    -- ===== 普通（20）=====
    fragile = {
        id = "fragile", label = "弱不禁风", rare = false,
        desc = "体能偏弱，练习体力/心情损耗 +30%，负面关注度也更高。",
        effects = { staminaCost = 0.30, moodCost = 0.30, trendScore = -4 },
    },
    everyman = {
        id = "everyman", label = "路人缘", rare = false,
        desc = "大众好感度高，吸粉量 +8%。",
        effects = { fanMul = 0.08 },
    },
    vocal_fan = {
        id = "vocal_fan", label = "声控", rare = false,
        desc = "天生一副好嗓子，声乐成长 +8%。",
        effects = { vocalGain = 0.08 },
    },
    hip_dancer = {
        id = "hip_dancer", label = "舞担体质", rare = false,
        desc = "肢体协调性出众，舞蹈成长 +8%。",
        effects = { danceGain = 0.08 },
    },
    lyric_soul = {
        id = "lyric_soul", label = "文艺气质", rare = false,
        desc = "内心戏很足，创作课成长 +12%。",
        effects = { creativeGain = 0.12 },
    },
    bookworm = {
        id = "bookworm", label = "书虫", rare = false,
        desc = "爱学习爱思考，文化课成长 +10%。",
        effects = { iqGain = 0.10 },
    },
    tough_skin = {
        id = "tough_skin", label = "皮实耐造", rare = false,
        desc = "怎么练都不喊累，练习体力损耗 -15%。",
        effects = { staminaCost = -0.15 },
    },
    cheerful = {
        id = "cheerful", label = "乐天派", rare = false,
        desc = "心态好不内耗，练习心情损耗 -15%。",
        effects = { moodCost = -0.15 },
    },
    perfectionist = {
        id = "perfectionist", label = "完美主义", rare = false,
        desc = "对细节执着，练习收益 +8%，但心情损耗 +10%。",
        effects = { practiceGain = 0.08, moodCost = 0.10 },
    },
    sleepyhead = {
        id = "sleepyhead", label = "睡神", rare = false,
        desc = "倒下就能睡，休息恢复 +15%，但练习收益 -5%。",
        effects = { recoverMul = 0.15, practiceGain = -0.05 },
    },
    morning_lark = {
        id = "morning_lark", label = "早起鸟", rare = false,
        desc = "上午状态最佳，白天（10-17点）练习收益 +10%。",
        effects = { dayGain = 0.10 },
    },
    night_owl = {
        id = "night_owl", label = "夜猫子", rare = false,
        desc = "越夜越精神，夜晚（17-24点）练习收益 +10%。",
        effects = { nightGain = 0.10 },
    },
    social_butterfly = {
        id = "social_butterfly", label = "社牛", rare = false,
        desc = "走到哪聊到哪，趋势热度产出 +10%。",
        effects = { snsMul = 0.10 },
    },
    meme_machine = {
        id = "meme_machine", label = "梗王", rare = false,
        desc = "梗和表情包从不缺席，综艺表现 +8%，个人趋势热度 +2。",
        effects = { varietyScore = 0.08, trendScore = 2 },
    },
    radio_voice = {
        id = "radio_voice", label = "电台之声", rare = false,
        desc = "声音有磁性，适合聊天，电台表现 +10%。",
        effects = { radioScore = 0.10 },
    },
    health_nut = {
        id = "health_nut", label = "养生达人", rare = false,
        desc = "保温杯不离手，每日健康流失减缓 20%。",
        effects = { healthDecay = -0.20 },
    },
    shy_girl = {
        id = "shy_girl", label = "社恐", rare = false,
        desc = "不太敢互动，趋势热度 -10%，但更专注练习，练习收益 +8%。",
        effects = { snsMul = -0.10, practiceGain = 0.08 },
    },
    cold_face = {
        id = "cold_face", label = "冷面", rare = false,
        desc = "综艺这类闲聊场合发挥一般（综艺表现 -8%），但一登正式舞台就状态拉满（舞台完成度 +5%）。",
        effects = { varietyScore = -0.08, stageBonus = 0.05 },
    },
    diva = {
        id = "diva", label = "大牌脾气", rare = false,
        desc = "要求多还爱闹情绪，练习心情损耗 +20%，但上台就是主角，舞台完成度 +5%。",
        effects = { moodCost = 0.20, stageBonus = 0.05 },
    },
    clumsy = {
        id = "clumsy", label = "冒失鬼", rare = false,
        desc = "毛手毛脚，练习中常弄出小状况（练习收益 -10%），但笨拙的样子意外圈粉（个人趋势热度 +4）。",
        effects = { practiceGain = -0.10, trendScore = 4 },
    },
}

-- 性格：每人固定一枚，档案特性标签首位展示。
-- 与风格（清纯/可爱/性感/帅气）和特质（舞台怪物等玩法钩子）互不重复。
-- effects 键与特质共用（Shared.TraitSum / TraitMul 语义）：
--   trendScore   个人趋势基础热度点数（+ 话题度 / - 低调）
--   snsMul       个人趋势热度倍率（社交活跃度）
--   badTrendProb 坏热搜概率修正（+ 容易招黑 / - 几乎不翻车，减法叠加）
Catalogs.PERSONALITIES = {
    { id = "airhead", label = "天然呆", desc = "反应慢半拍，偶尔冒出让人意外的发言。",
      effects = { trendScore = 3, badTrendProb = -0.15 } },
    { id = "diligent", label = "刻苦", desc = "练习从不偷懒，深夜练习室常客。",
      effects = { trendScore = 2 } },
    { id = "gentle", label = "温柔", desc = "待人温和，是队里让人安心的存在。",
      effects = { snsMul = 0.08, badTrendProb = -0.20 } },
    { id = "confident", label = "自信", desc = "镜头前从不怯场，天生适合舞台。",
      effects = { trendScore = 4, snsMul = 0.05, badTrendProb = 0.15 } },
    { id = "steady", label = "稳重", desc = "情绪稳定，处理突发状况很可靠。",
      effects = { badTrendProb = -0.30 } },
    { id = "energetic", label = "元气", desc = "活力满满，一出现就能带动气氛。",
      effects = { snsMul = 0.12, badTrendProb = 0.05 } },
    { id = "reserved", label = "内敛", desc = "话不多，但行动力很强。",
      effects = { trendScore = -2, badTrendProb = -0.25 } },
}

--- 按 id 查性格定义（PERSONALITIES 是数组，提供映射查询）
function Catalogs.Personality(id)
    for _, def in ipairs(Catalogs.PERSONALITIES or {}) do
        if def.id == id then return def end
    end
    return nil
end

Catalogs.PERSONALITY_LABEL = {
    airhead = "天然呆",
    diligent = "刻苦",
    gentle = "温柔",
    confident = "自信",
    steady = "稳重",
    energetic = "元气",
    reserved = "内敛",
}

Catalogs.ROLES = {
    { id = "leader", label = "队长", unique = true },
    { id = "main_vocal", label = "主唱", unique = true },
    { id = "sub_vocal", label = "副主唱", unique = false },
    { id = "visual", label = "门面", unique = true },
    { id = "center", label = "C位", unique = true },
    { id = "rap", label = "说唱", unique = true },
    { id = "main_dance", label = "主舞", unique = true },
    { id = "sub_dance", label = "副主舞", unique = false },
    { id = "ace", label = "ACE", unique = true },
}

Catalogs.RELEASE_TYPES = {
    single = { id = "single", label = "单曲专辑", prepFee = 15000, makeFee = 2000, makeHours = 1, bsideMin = 0, bsideMax = 1 },
    mini = { id = "mini", label = "迷你专辑", prepFee = 28000, makeFee = 5000, makeHours = 2, bsideMin = 2, bsideMax = 4 },
    full = { id = "full", label = "正规专辑", prepFee = 52000, makeFee = 10000, makeHours = 4, bsideMin = 5, bsideMax = 8 },
}

-- 专辑制作档位：组盘时选择，高档位费用与耗时更高，但给专辑销量加成（回归期销量 ×(1+salesBonus)）
-- 档位费用按专辑规模区分（单曲/迷你/正规）；选择规模本身不收费。
Catalogs.ALBUM_TIERS = {
    standard = { id = "standard", label = "标准制作", hours = 0, salesBonus = 0, fee = { single = 0, mini = 0, full = 0 }, desc = "常规流程，性价比之选。" },
    deluxe = { id = "deluxe", label = "精良制作", hours = 0.5, salesBonus = 0.10, fee = { single = 12000, mini = 24000, full = 40000 }, desc = "更完整的企划与精美包装，专辑销量 +10%。" },
    premium = { id = "premium", label = "豪华制作", hours = 1, salesBonus = 0.20, fee = { single = 30000, mini = 60000, full = 100000 }, desc = "豪华企划与顶级包装，专辑销量 +20%。" },
}

function Catalogs.AlbumTier(id)
    return Catalogs.ALBUM_TIERS[id or "standard"] or Catalogs.ALBUM_TIERS.standard
end

--- 档位费用按专辑规模区分（single / mini / full）
function Catalogs.AlbumTierFee(tierId, albumType)
    local tier = Catalogs.AlbumTier(tierId)
    local fee = tier and tier.fee or {}
    if type(fee) == "table" then
        return fee[albumType or "single"] or 0
    end
    return tonumber(fee) or 0
end

Catalogs.WINDOW_DAYS = { 1, 3, 5, 7 }

-- 训练强度档位（轻松/标准/特训）已取消：训练/上课统一按原"标准"档数值结算，
-- 见 PracticeService.PRACTICE_GAIN / PRACTICE_COST。

-- 训练目标分层：
-- 1) 基础技能（练习室常驻）：只加个人属性，不推进专辑
-- 2) 专辑筹备（练习室，仅组合处于筹备期时可选）：推进 release.prep
-- 3) 素养课程（教学室）：造型/情商/文化/创作
Catalogs.PRACTICE_TARGETS = {
    vocal = { id = "vocal", label = "练唱", stat = "vocal", prep = nil, kind = "basic", room = "practice" },
    dance = { id = "dance", label = "练舞", stat = "dance", prep = nil, kind = "basic", room = "practice" },
    stage = { id = "stage", label = "台风", stat = "stage", prep = nil, kind = "basic", room = "practice" },
    rap = { id = "rap", label = "说唱", stat = "rap", prep = nil, kind = "basic", room = "practice" },
    prep_vocal = { id = "prep_vocal", label = "声乐筹备", stat = "vocal", prep = "vocal", kind = "prep", room = "practice" },
    prep_dance = { id = "prep_dance", label = "编舞筹备", stat = "dance", prep = "dance", kind = "prep", room = "practice" },
    looks = { id = "looks", label = "造型课", stat = "looks", prep = nil, kind = "lesson", room = "classroom" },
    eq = { id = "eq", label = "情商课", stat = "eq", prep = nil, kind = "lesson", room = "classroom" },
    iq = { id = "iq", label = "文化课", stat = "iq", prep = nil, kind = "lesson", room = "classroom" },
    creative = { id = "creative", label = "创作课", stat = "creative", prep = nil, kind = "lesson", room = "classroom" },
}

Catalogs.PRACTICE_BASIC_ORDER = { "vocal", "dance", "stage", "rap" }
Catalogs.PRACTICE_PREP_ORDER = { "prep_vocal", "prep_dance" }
Catalogs.CLASSROOM_ORDER = { "iq", "looks", "eq", "creative" }

function Catalogs.PracticeTargetList(ids)
    local list = {}
    for _, id in ipairs(ids or {}) do
        local def = Catalogs.PRACTICE_TARGETS[id]
        if def then table.insert(list, { id = def.id, label = def.label }) end
    end
    return list
end

-- 制作歌曲六档：低档以分钟计（30 分钟起），高档 1~4 小时。
-- 费用与时长等比例缩放（保持每小时成本密度不变）。
Catalogs.PRODUCTION_TIERS = {
    { tier = 1, name = "样带试制", fee = 4500, hours = 0.5, desc = "快速出样。周期短，质量上限偏低，适合试水概念。" },
    { tier = 2, name = "基础企划", fee = 10000, hours = 1, desc = "常规制作规格。完成度稳定，适合大多数新曲。" },
    { tier = 3, name = "标准制作", fee = 15000, hours = 1.5, desc = "完整企划制作。编曲与混音更完整，质量上限更高。" },
    { tier = 4, name = "精修混音", fee = 20000, hours = 2, desc = "加长精修周期。细节与记忆点更好，适合冲榜曲。" },
    { tier = 5, name = "豪华企划", fee = 35000, hours = 3, unlockLevel = 6, desc = "宣发向大制作。制作周期中等，质量上限明显抬高。" },
    { tier = 6, name = "殿堂工程", fee = 55000, hours = 4, unlockLevel = 12, desc = "顶级工程档。周期较长，适合代表作与正规主打。" },
}

Catalogs.PERFORMANCE_PRESETS = {
    { id = "genre", label = "按曲风" },
    { id = "vocal", label = "主唱向" },
    { id = "dance", label = "编舞向" },
    { id = "rap", label = "说唱向" },
    { id = "balanced", label = "均衡" },
}

-- 录音 / 拍摄 MV：配合首张专辑回本平衡（原 12000 / 18000）。
-- 实际收费随「歌曲造价 + 专辑造价」波动，见 Catalogs.RecordingFee / Catalogs.MvFee 与 PRICE_COEF。
Catalogs.RECORDING = { fee = 8000, hours = 2 }

-- 拍摄 MV：主打曲必拍，B-side 可选。费用随时长减半。
Catalogs.MV = { fee = 12000, hours = 3 }

-- 录音 / MV 定价波动系数：
--   费用 = 基础价 × 歌曲造价系数 × 专辑造价系数
--   歌曲造价系数 = 按歌曲制作投入档位（PRODUCTION_TIERS.fee）评定，基准 = 基础企划档（10000，系数 1.0）
--   专辑造价系数 = 按所属专辑组盘费（makeFee）评定，基准 = 单曲专辑（4000，系数 1.0）；未组盘为 1
Catalogs.PRICE_COEF = {
    songBaseFee = 10000,   -- 歌曲造价基准：基础企划档制作费
    songStep = 10000,      -- 每多投入 1 万元
    songWeight = 0.3,      -- 歌曲系数 +0.3
    albumBaseFee = 4000,   -- 专辑造价基准：单曲专辑组盘费
    albumStep = 4000,      -- 每多投入 4 千元
    albumWeight = 0.2,     -- 专辑系数 +0.2
}

-- 休息方式：三种方式共享休息室等级与装修恢复加成，但分别侧重体力、心情、健康。
Catalogs.REST_METHODS = {
    stamina = { id = "stamina", label = "体能恢复", stamina = 1.8, mood = 0.7, health = 0.6 },
    mood = { id = "mood", label = "心情放松", stamina = 0.7, mood = 1.8, health = 0.6 },
    health = { id = "health", label = "健康调理", stamina = 0.6, mood = 0.7, health = 1.8 },
}
Catalogs.REST_METHOD_ORDER = { "stamina", "mood", "health" }

-- 所有制作员工都有编曲 / 旋律 / 歌词三项；职位只决定主属性与做歌加权。
Catalogs.STAFF_JOBS = {
    producer = { id = "producer", label = "制作人", baseSalary = 14000, primaryAttr = "arrange", bonus = 0.18 },
    composer = { id = "composer", label = "作曲家", baseSalary = 11000, primaryAttr = "melody", bonus = 0.18 },
    lyricist = { id = "lyricist", label = "作词家", baseSalary = 10000, primaryAttr = "lyric", bonus = 0.18 },
}

Catalogs.STAFF_ATTRS = {
    arrange = { id = "arrange", label = "编曲" },
    melody = { id = "melody", label = "旋律" },
    lyric = { id = "lyric", label = "歌词" },
}

Catalogs.HIRE_CHANNELS = {
    normal = { id = "normal", label = "普通招聘", fee = 5000, boost = 0 },
    advanced = { id = "advanced", label = "高级招聘", fee = 10000, boost = 2 },
    -- 旧档兼容
    internal = { id = "normal", label = "普通招聘", fee = 5000, boost = 0 },
    magazine = { id = "advanced", label = "高级招聘", fee = 10000, boost = 2 },
    headhunt = { id = "advanced", label = "高级招聘", fee = 10000, boost = 2 },
}

-- 工作室等级（旧版 3 级，已被 ROOM_LEVELS.office 取代，仅作旧档迁移对照）。
Catalogs.STUDIO_LEVELS = {
    { level = 1, staffSlots = 1, produceSlots = 1, upgradeFee = 0 },
    { level = 2, staffSlots = 2, produceSlots = 2, upgradeFee = 28000 },
    { level = 3, staffSlots = 3, produceSlots = 3, upgradeFee = 68000 },
}

-- 房间等级体系：五个房间统一双门槛升级（公司等级 + 资金）。
--   office    ：组合数量上限 / 员工工位 / 偶像在册上限 / 同时制作队列
--   practice  ：训练收益 / 可训练时长 / 单间容量（全部练习间共享）
--   studio    ：录音时长 / 录音品质 / MV 时长 / 同时录音 / 同时拍 MV（录音棚+摄影棚共享）
--   lounge    ：恢复效率 / 可休息时长 / 容量
--   classroom ：教学收益 / 可上课时长 / 班级容量
-- 注：hoursMul 为 1.0 表示时长按原档位，0.9 表示缩至 90%（等级越高耗时越短）。
Catalogs.ROOM_LEVELS = {
    office = {
        maxLevel = 5,
        -- 制作人工位默认 3 席，升级办公室逐步拓展至最多 20 席。
        defs = {
            { level = 1, companyLevel = 1,  fee = 0,        groupCap = 2, staffSlots = 3, idolCap = 6,  produceSlots = 1 },
            { level = 2, companyLevel = 3,  fee = 30000,    groupCap = 3, staffSlots = 5, idolCap = 10, produceSlots = 2, upgradeHours = 2 },
            { level = 3, companyLevel = 8,  fee = 80000,    groupCap = 4, staffSlots = 8, idolCap = 16, produceSlots = 3, upgradeHours = 4 },
            { level = 4, companyLevel = 15, fee = 200000,   groupCap = 5, staffSlots = 13, idolCap = 24, produceSlots = 4, upgradeHours = 8 },
            { level = 5, companyLevel = 22, fee = 500000,   groupCap = 6, staffSlots = 20, idolCap = 32, produceSlots = 5, upgradeHours = 12 },
        },
    },
    practice = {
        maxLevel = 5,
        -- 训练时长档位：10 分钟起步，升级解锁更长（1/6=10分、1/2=30分）。
        defs = {
            { level = 1, companyLevel = 1,  fee = 0,      gainMul = 1.00, hours = { 1/6, 1/2, 1 },       capacity = 6 },
            { level = 2, companyLevel = 4,  fee = 40000,  gainMul = 1.15, hours = { 1/6, 1/2, 1, 2 },    capacity = 6, upgradeHours = 2 },
            { level = 3, companyLevel = 9,  fee = 100000, gainMul = 1.30, hours = { 1/6, 1/2, 1, 2 },    capacity = 8, upgradeHours = 4 },
            { level = 4, companyLevel = 16, fee = 220000, gainMul = 1.45, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 8, upgradeHours = 8 },
            { level = 5, companyLevel = 23, fee = 480000, gainMul = 1.60, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 10, upgradeHours = 12 },
        },
    },
    studio = {
        maxLevel = 5,
        defs = {
            { level = 1, companyLevel = 1,  fee = 0,       recordMul = 1.00, recordQuality = 1.00, mvMul = 1.00, recordTracks = 1, mvSlots = 1 },
            { level = 2, companyLevel = 5,  fee = 60000,   recordMul = 0.90, recordQuality = 1.08, mvMul = 0.90, recordTracks = 1, mvSlots = 1, upgradeHours = 2 },
            { level = 3, companyLevel = 10, fee = 150000,  recordMul = 0.80, recordQuality = 1.16, mvMul = 0.80, recordTracks = 2, mvSlots = 1, upgradeHours = 4 },
            { level = 4, companyLevel = 17, fee = 320000,  recordMul = 0.70, recordQuality = 1.24, mvMul = 0.70, recordTracks = 2, mvSlots = 2, upgradeHours = 8 },
            { level = 5, companyLevel = 24, fee = 600000,  recordMul = 0.60, recordQuality = 1.32, mvMul = 0.60, recordTracks = 3, mvSlots = 2, upgradeHours = 12 },
        },
    },
    lounge = {
        maxLevel = 5,
        -- 休息时长档位：10 分钟起步，升级解锁更长（1/6=10分、1/2=30分）。
        defs = {
            { level = 1, companyLevel = 1,  fee = 0,      recoverMul = 1.00, hours = { 1/6, 1/2, 1 },       capacity = 6 },
            { level = 2, companyLevel = 2,  fee = 20000,  recoverMul = 1.20, hours = { 1/6, 1/2, 1, 2 },    capacity = 6, upgradeHours = 2 },
            { level = 3, companyLevel = 6,  fee = 60000,  recoverMul = 1.40, hours = { 1/6, 1/2, 1, 2 },    capacity = 8, upgradeHours = 4 },
            { level = 4, companyLevel = 12, fee = 150000, recoverMul = 1.60, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 8, upgradeHours = 8 },
            { level = 5, companyLevel = 20, fee = 360000, recoverMul = 1.80, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 10, upgradeHours = 12 },
        },
    },
    classroom = {
        maxLevel = 5,
        -- 上课时长档位：10 分钟起步，升级解锁更长（1/6=10分、1/2=30分）。
        defs = {
            { level = 1, companyLevel = 1,  fee = 0,      gainMul = 1.00, hours = { 1/6, 1/2, 1 },       capacity = 6 },
            { level = 2, companyLevel = 3,  fee = 35000,  gainMul = 1.15, hours = { 1/6, 1/2, 1, 2 },    capacity = 6, upgradeHours = 2 },
            { level = 3, companyLevel = 8,  fee = 90000,  gainMul = 1.30, hours = { 1/6, 1/2, 1, 2 },    capacity = 8, upgradeHours = 4 },
            { level = 4, companyLevel = 14, fee = 200000, gainMul = 1.45, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 8, upgradeHours = 8 },
            { level = 5, companyLevel = 21, fee = 450000, gainMul = 1.60, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 10, upgradeHours = 12 },
        },
    },
}

Catalogs.STAFF_TRAINING = {
    melody = { id = "melody", label = "乐理培训", attr = "melody", fee = 2000, hours = 2, gain = 4, expMul = 1.2 },
    lyric = { id = "lyric", label = "歌词培训", attr = "lyric", fee = 2000, hours = 2, gain = 4, expMul = 1.2 },
    arrange = { id = "arrange", label = "编曲培训", attr = "arrange", fee = 2000, hours = 2, gain = 4, expMul = 1.2 },
    restyle = { id = "restyle", label = "改变风格", fee = 2000, hours = 0 },
    exp = { id = "exp", label = "提升经验", fee = 2000, hours = 0, expMul = 1.0 },
}

Catalogs.STAFF_TAG_COST = 5
Catalogs.STAFF_STYLE_BONUS = 0.12
Catalogs.STAFF_SONG_EXP = 80
Catalogs.STAFF_MAX_LEVEL = 20

Catalogs.TEACHERS = {
    vocal = { subject = "vocal", label = "声乐老师", dailySalary = 4500, signingFee = 30000 },
    dance = { subject = "dance", label = "编舞老师", dailySalary = 4800, signingFee = 33000 },
    stage = { subject = "stage", label = "舞台老师", dailySalary = 5000, signingFee = 36000 },
    rap = { subject = "rap", label = "说唱老师", dailySalary = 4600, signingFee = 32000 },
}

Catalogs.AUDITION = {
    normal = { id = "normal", label = "普通试镜", fee = 18000, starFee = 1, boost = 0, rareChance = 0.12, unlockLevel = 1 },
    high = { id = "high", label = "高潜试镜", fee = 42000, starFee = 5, boost = 10, rareChance = 0.38, unlockLevel = 3 },
    star = { id = "star", label = "星级试镜", fee = 88000, starFee = 10, boost = 22, rareChance = 0.6, unlockLevel = 8 },
}

-- 星光：招募专用货币，只用于试镜开场费。
-- 获取：每日登录奖励 / 榜单奖励（公司周评级 + 打歌舞台上榜）/ 资金兑换（每日限量）。
-- 经济平衡：普通试镜 1 星光，登录 1 + 兑换 5 = 6 星光/天，可支撑每日 5 次普通试镜。
Catalogs.STARLIGHT = {
    loginDaily = 1,                                              -- 每日登录奖励
    exchange = { perUse = 1, cashCost = 10000, dailyLimit = 5 }, -- 资金兑换：每次 1 万资金 → 1 星光，每日 5 次
    weeklyRating = { gold = 6, silver = 4, bronze = 2 },         -- 周评级结算奖励（前 10 名获奖）
    showRank = {                                                 -- 打歌舞台上榜奖励（名次区间 → 星光）
        { from = 1, to = 1, amount = 3 },
        { from = 2, to = 3, amount = 2 },
        { from = 4, to = 10, amount = 1 },
    },
}

-- 看广告福利：房间页左侧「福利」入口打开福利弹窗。
-- 每日福利：每日看广告满 7 次，档位 1/3/5/7 达标后可领取加速券奖励（按现实日期重置）。
-- 永久福利：累计看广告数，节点 20/40/60/80/100 领取后永久生效。
-- 广告券（ad_ticket）：奖励型广告播放前可消耗 1 张直接跳过广告获得奖励，
--   每日档位少量分布；节点 40 解锁后进入每日礼包（每日刷新），节点 100 一次性发放 99 张，
--   见 AdRewardService（TICKET_ITEM）。
Catalogs.WELFARE = {
    dailyMax = 7,                                  -- 每日福利进度条上限（看满 7 个广告）
    dailyTiers = {                                 -- 每日档位：达标后可领取加速券/广告券
        { count = 1, items = { speed_5m = 1 }, label = "5分钟加速券 ×1" },
        { count = 3, items = { speed_10m = 2, ad_ticket = 1 }, label = "10分钟加速券 ×2 + 广告券 ×1" },
        { count = 5, items = { speed_30m = 1 }, label = "30分钟加速券 ×1" },
        { count = 7, items = { speed_60m = 2, ad_ticket = 1 }, label = "60分钟加速券 ×2 + 广告券 ×1" },
    },
    permanentNodes = {                             -- 永久节点（达成节点后可领取；items 为领取时的一次性道具）
        { node = 20, label = "每日可领取 3 星光" },
        { node = 40, label = "每日赠送加速券 + 广告券" },
        { node = 60, label = "资金获取 +10%" },
        { node = 80, label = "粉丝获取 +10%" },
        { node = 100, label = "每日默认解锁全部档位", items = { ad_ticket = 99 } },
    },
    starNode = 20,                                 -- 节点 20：解锁「每日可领取 3 星光」
    starDaily = 3,                                 -- 每日可领取的星光数
    ticketNode = 40,                               -- 节点 40：解锁「每日赠送加速券 + 广告券」
    ticketDaily = { speed_10m = 2, ad_ticket = 2 },-- 每日赠送的加速券 + 广告券礼包（按现实日期刷新）
    cashNode = 60,                                 -- 节点 60：资金获取加成
    cashBonusMul = 0.10,                           -- 资金获取 +10%
    fanNode = 80,                                  -- 节点 80：粉丝获取加成
    fanBonusMul = 0.10,                            -- 粉丝获取 +10%
    fullUnlockNode = 100,                          -- 节点 100：每日福利全档位解锁
}

-- 加速道具（加速券）：挂机行为（制作歌曲/制作专辑/房间训练/录音/拍摄MV）加速消耗。
-- seconds 为加速秒数，icon 为道具格子显示的 emoji 图标。
Catalogs.SPEED_UP_ITEMS = {
    speed_5m = { id = "speed_5m", label = "5分钟加速券", minutes = 5, seconds = 300, icon = "🎟️" },
    speed_10m = { id = "speed_10m", label = "10分钟加速券", minutes = 10, seconds = 600, icon = "🎟️" },
    speed_30m = { id = "speed_30m", label = "30分钟加速券", minutes = 30, seconds = 1800, icon = "🎟️" },
    speed_60m = { id = "speed_60m", label = "60分钟加速券", minutes = 60, seconds = 3600, icon = "🎟️" },
}
Catalogs.SPEED_UP_ORDER = { "speed_5m", "speed_10m", "speed_30m", "speed_60m" }

-- 广告直通奖励（激励视频）：加速弹窗 / 资源弹窗的「看广告」即时福利。
-- 与 WelfareService 进度型福利相互独立：这里直接发放奖励或立即结算任务；
-- 每日判定使用现实时间（os.time()），见 AdRewardService。
Catalogs.AD_REWARDS = {
    speedCompleteDailyLimit = 5, -- 加速弹窗「看广告立即完成」每日上限（按现实日期重置）
    cashGain = 10000,            -- 资源弹窗「看广告获得资金」单次金额
    starlightGain = 3,           -- 资源弹窗「看广告获得星光」单次数量
}

function Catalogs.StyleLabel(id)
    return Catalogs.STYLE_LABEL[id] or tostring(id)
end

function Catalogs.RoleDef(id)
    for _, def in ipairs(Catalogs.ROLES) do
        if def.id == id then return def end
    end
    return nil
end

function Catalogs.RoleLabel(id)
    local def = Catalogs.RoleDef(id)
    return def and def.label or tostring(id or "")
end

function Catalogs.StaffJob(job)
    return Catalogs.STAFF_JOBS[job]
end

function Catalogs.StaffAttrLabel(attr)
    local def = Catalogs.STAFF_ATTRS[attr]
    return def and def.label or tostring(attr)
end

function Catalogs.HireChannel(channelId)
    local channel = Catalogs.HIRE_CHANNELS[channelId]
    if not channel then return nil end
    if channel.id and channel.id ~= channelId then
        return Catalogs.HIRE_CHANNELS[channel.id] or channel
    end
    return channel
end

function Catalogs.StudioLevelDef(level)
    level = tonumber(level) or 1
    local picked = Catalogs.STUDIO_LEVELS[1]
    for _, def in ipairs(Catalogs.STUDIO_LEVELS) do
        if def.level == level then return def end
        if def.level <= level then picked = def end
    end
    return picked
end

function Catalogs.MaxStudioLevel()
    return Catalogs.STUDIO_LEVELS[#Catalogs.STUDIO_LEVELS].level
end

--- 房间等级配置（ROOM_LEVELS[roomId]）
function Catalogs.RoomLevelConfig(roomId)
    return Catalogs.ROOM_LEVELS[roomId]
end

--- 房间某级定义：超过最高级时取最后一级（只升不降，满级后沿用）
function Catalogs.RoomLevelDef(roomId, level)
    local config = Catalogs.ROOM_LEVELS[roomId]
    if not config then return nil end
    level = tonumber(level) or 1
    local picked = config.defs[1]
    for _, def in ipairs(config.defs) do
        if def.level == level then return def end
        if def.level <= level then picked = def end
    end
    return picked
end

--- 房间最高等级
function Catalogs.MaxRoomLevel(roomId)
    local config = Catalogs.ROOM_LEVELS[roomId]
    return config and config.maxLevel or 1
end

--- Lv N → N+1 所需经验。前期快，后期贴近原型 521/6220 的体感。
function Catalogs.StaffExpToNext(level)
    level = math.max(1, tonumber(level) or 1)
    return math.floor(180 + 90 * level + 12 * level * level)
end

--- 灵感/小时：基础值跟等级走，叠加职业系数与主属性加成。
--- 职业系数：制作人最重灵感（×1.15）、作曲居中（×1.0）、作词略低（×0.95）；
--- 主属性加成：(主属性-40)×0.03，属性越好产出越高，避免同等级员工产出完全相同。
function Catalogs.StaffInspirationPerHour(staff)
    local level = math.max(1, tonumber(staff and staff.level) or 1)
    -- 基础值：Lv.1 ≈ 2.5，每级 +1.5（避免新员工产出过高）
    local base = math.floor((1.0 + level * 1.5) * 10 + 0.5) / 10
    local jobMul = 1.0
    local job = staff and staff.job
    if job == "producer" then
        jobMul = 1.15
    elseif job == "lyricist" then
        jobMul = 0.95
    end
    local attrBonus = 0
    if staff and staff.attrs then
        local def = Catalogs.STAFF_JOBS[job]
        local primary = def and def.primaryAttr or "arrange"
        local attr = tonumber(staff.attrs[primary]) or 0
        attrBonus = (attr - 40) * 0.03
    end
    local total = base * jobMul + attrBonus
    return math.max(0.1, math.floor(total * 10 + 0.5) / 10)
end

function Catalogs.StaffDailyTagLimit(level)
    level = math.max(1, tonumber(level) or 1)
    return math.min(15, 3 + math.floor((level - 1) / 2))
end

--- 即时「提升经验」随当前等级变化。
function Catalogs.StaffBoostExp(level)
    level = math.max(1, tonumber(level) or 1)
    return 40 + level * 18
end

function Catalogs.StaffTrainExp(level, mul)
    return math.floor(Catalogs.StaffBoostExp(level) * (tonumber(mul) or 1.2))
end

function Catalogs.TraitLabel(id)
    local trait = Catalogs.TRAITS[id]
    return trait and trait.label or tostring(id)
end

function Catalogs.Trait(id)
    return Catalogs.TRAITS[id]
end

function Catalogs.PersonalityLabel(id)
    return Catalogs.PERSONALITY_LABEL[id] or tostring(id or "-")
end

function Catalogs.Personality(id)
    for _, def in ipairs(Catalogs.PERSONALITIES) do
        if def.id == id then return def end
    end
    return nil
end

function Catalogs.ReleaseType(id)
    return Catalogs.RELEASE_TYPES[id]
end

-- ===== 录音 / MV 定价（随歌曲 + 专辑造价波动）=====

-- 歌曲造价系数：按歌曲制作投入档位（PRODUCTION_TIERS.fee）评定。
-- 基准 = 基础企划档（制作费 10000，系数 1.0）；每多投入 songStep 元，系数 +songWeight。
function Catalogs.SongCostMul(song)
    if not song then return 1 end
    local tier = tonumber(song.tier) or 2
    local fee = 10000
    for _, def in ipairs(Catalogs.PRODUCTION_TIERS) do
        if def.tier == tier then
            fee = def.fee or 10000
            break
        end
    end
    local c = Catalogs.PRICE_COEF or {}
    local base = c.songBaseFee or 10000
    local step = c.songStep or 10000
    return 1 + (fee - base) / step * (c.songWeight or 0.3)
end

-- 专辑造价系数：按所属专辑组盘费（makeFee）评定。
-- 基准 = 单曲专辑（4000，系数 1.0）；未组盘曲目按 1.0。
function Catalogs.AlbumCostMul(song, state)
    if not (song and song.ownerAlbumId and state and state.albums) then return 1 end
    local album = state.albums[song.ownerAlbumId]
    if not album then return 1 end
    local fee = tonumber(album.makeFee) or 4000
    local c = Catalogs.PRICE_COEF or {}
    local base = c.albumBaseFee or 4000
    local step = c.albumStep or 4000
    return 1 + (fee - base) / step * (c.albumWeight or 0.2)
end

-- 费用取整到百位，保证展示整洁
local function RoundHundred(x)
    return math.floor((x or 0) / 100 + 0.5) * 100
end

-- 录音费 = 基础价 × 歌曲造价系数 × 专辑造价系数
function Catalogs.RecordingFee(song, state)
    local base = (Catalogs.RECORDING and Catalogs.RECORDING.fee) or 0
    return RoundHundred(base * Catalogs.SongCostMul(song) * Catalogs.AlbumCostMul(song, state))
end

-- MV 拍摄费 = 基础价 × 歌曲造价系数 × 专辑造价系数
function Catalogs.MvFee(song, state)
    local base = (Catalogs.MV and Catalogs.MV.fee) or 0
    return RoundHundred(base * Catalogs.SongCostMul(song) * Catalogs.AlbumCostMul(song, state))
end

-- ===== 组合名随机生成 =====
-- 建团向导默认填名 / 「随机生成」按钮用的词库。
-- 词库分英文与中文两套，随机拼接时可能产出纯英文、纯中文或中英混合名，减少玩家偷懒用默认名造成的重名。
Catalogs.GROUP_NAME_EN_PREFIXES = {
    "LUMEN", "NOVA", "PRISM", "VEGA", "AURORA", "ORBIT", "ECHO", "NEON",
    "VELVET", "CANDY", "MOON", "STAR", "CROWN", "DREAM", "ROSE", "PIXEL",
    "HELIX", "GLOW", "RUBY", "PEACH", "MARBLE", "OASIS", "VIOLET", "QUARTZ",
    "WILD", "UMBRA", "ICE", "SUNNY", "JELLY", "LEMON",
}

Catalogs.GROUP_NAME_EN_SUFFIXES = {
    "ONE", "X", "NINE", "POP", "BEAT", "SOUL", "LINE", "ZONE", "VIBE",
    "FLOW", "LIGHT", "HEART", "STORM", "GIRLS", "WAVE", "LAB", "CLUB",
    "SEVEN", "99", "77",
}

-- 中文双字词（可两两叠成四字名，也可接后缀 / 英文后缀）
Catalogs.GROUP_NAME_CN_WORDS = {
    "星梦", "月光", "晨曦", "盛夏", "心动", "银河", "海盐", "桃桃",
    "奶泡", "薄荷", "荔枝", "白桃", "青柠", "蜜糖", "奶油", "云朵",
    "雪绒", "樱花", "紫藤", "晚风", "极光", "糖果", "汽水", "草莓",
    "蓝莓", "波波", "泡泡", "珍珠", "樱桃", "香草",
}

-- 中文词尾（接在双字词后，如「星梦少女」「月光物语」）
Catalogs.GROUP_NAME_CN_SUFFIXES = {
    "少女", "少年", "女孩", "物语", "恋歌", "花园", "列车", "序曲",
    "梦境", "心跳", "电波", "星光", "甜心", "密语", "幻象",
}

--- 从词库随机取一个词
local function PickWord(pool)
    return pool[math.random(#pool)]
end

--- 取一个与 other 不同的词（避免「月光月光」这类叠同词）
local function PickDistinctWord(pool, other)
    local picked = PickWord(pool)
    local guard = 0
    while picked == other and guard < 10 do
        picked = PickWord(pool)
        guard = guard + 1
    end
    return picked
end

--- 生成一个随机组合名：随机选拼接模板，产出纯英文 / 纯中文 / 中英混合。
--- taken 为已占用名集合（名字 → true），会尽量避开重名
function Catalogs.RandomGroupName(taken)
    local takenSet = taken or {}
    local enPre, enSuf = Catalogs.GROUP_NAME_EN_PREFIXES, Catalogs.GROUP_NAME_EN_SUFFIXES
    local cnWord, cnSuf = Catalogs.GROUP_NAME_CN_WORDS, Catalogs.GROUP_NAME_CN_SUFFIXES
    local templates = {
        -- 英文 + 英文：NOVA BEAT
        function()
            return PickWord(enPre) .. " " .. PickWord(enSuf)
        end,
        -- 中文四字叠词：蜜糖汽水
        function()
            local a = PickWord(cnWord)
            return a .. PickDistinctWord(cnWord, a)
        end,
        -- 中文双字 + 词尾：星梦少女
        function()
            return PickWord(cnWord) .. PickWord(cnSuf)
        end,
        -- 中文 + 英文后缀：银河 ONE
        function()
            return PickWord(cnWord) .. " " .. PickWord(enSuf)
        end,
    }
    for _ = 1, 40 do
        local name = templates[math.random(#templates)]()
        if not takenSet[name] then return name end
    end
    -- 兜底：词库组合耗尽时直接再生成一个
    return templates[math.random(#templates)]()
end

return Catalogs
