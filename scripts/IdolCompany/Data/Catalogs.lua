local Catalogs = {}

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
        desc = "天生的舞台王者，舞台完成度 +8%，个人热搜热度 +6。",
        effects = { stageBonus = 0.08, trendScore = 6 },
    },
    diehard = {
        id = "diehard", label = "死忠磁铁", rare = true,
        desc = "更容易沉淀忠实粉丝，吸粉量 +5%，个人热搜热度 +3。",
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
        desc = "镜头感与生俱来，造型成长 +12%，SNS 热度 +8%。",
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
        desc = "走到哪聊到哪，SNS 热度产出 +10%。",
        effects = { snsMul = 0.10 },
    },
    meme_machine = {
        id = "meme_machine", label = "梗王", rare = false,
        desc = "梗和表情包从不缺席，综艺表现 +8%，个人热搜热度 +2。",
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
        desc = "不太敢互动，SNS 热度 -10%，但更专注练习，练习收益 +8%。",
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
        desc = "毛手毛脚，练习中常弄出小状况（练习收益 -10%），但笨拙的样子意外圈粉（个人热搜热度 +4）。",
        effects = { practiceGain = -0.10, trendScore = 4 },
    },
}

-- 性格：每人固定一枚，档案特性标签首位展示。
-- 与风格（清纯/可爱/性感/帅气）和特质（舞台怪物等玩法钩子）互不重复。
Catalogs.PERSONALITIES = {
    { id = "airhead", label = "天然呆", desc = "反应慢半拍，偶尔冒出让人意外的发言。" },
    { id = "diligent", label = "刻苦", desc = "练习从不偷懒，深夜练习室常客。" },
    { id = "gentle", label = "温柔", desc = "待人温和，是队里让人安心的存在。" },
    { id = "confident", label = "自信", desc = "镜头前从不怯场，天生适合舞台。" },
    { id = "steady", label = "稳重", desc = "情绪稳定，处理突发状况很可靠。" },
    { id = "energetic", label = "元气", desc = "活力满满，一出现就能带动气氛。" },
    { id = "reserved", label = "内敛", desc = "话不多，但行动力很强。" },
}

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
    single = { id = "single", label = "单曲专辑", prepFee = 28000, makeFee = 4000, makeHours = 1, bsideMin = 0, bsideMax = 1 },
    mini = { id = "mini", label = "迷你专辑", prepFee = 48000, makeFee = 9000, makeHours = 2, bsideMin = 2, bsideMax = 4 },
    full = { id = "full", label = "正规专辑", prepFee = 88000, makeFee = 16000, makeHours = 4, bsideMin = 5, bsideMax = 8 },
}

Catalogs.WINDOW_DAYS = { 1, 3, 5, 7 }

Catalogs.INTENSITY = {
    free = { id = "free", label = "自由", gain = 0.85, stamina = 0.55, risk = 0.04 },
    easy = { id = "easy", label = "轻松", gain = 0.55, stamina = 0.35, risk = 0.02 },
    normal = { id = "normal", label = "标准", gain = 1.0, stamina = 0.7, risk = 0.06 },
    hard = { id = "hard", label = "特训", gain = 1.55, stamina = 1.25, risk = 0.14 },
}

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
    { tier = 5, name = "豪华企划", fee = 35000, hours = 3, desc = "宣发向大制作。制作周期中等，质量上限明显抬高。" },
    { tier = 6, name = "殿堂工程", fee = 55000, hours = 4, desc = "顶级工程档。周期较长，适合代表作与正规主打。" },
}

Catalogs.PERFORMANCE_PRESETS = {
    { id = "genre", label = "按曲风" },
    { id = "vocal", label = "主唱向" },
    { id = "dance", label = "编舞向" },
    { id = "rap", label = "说唱向" },
    { id = "balanced", label = "均衡" },
}

Catalogs.RECORDING = { fee = 7500, hours = 2 }

-- 拍摄 MV：主打曲必拍，B-side 可选。费用随时长减半。
Catalogs.MV = { fee = 11000, hours = 3 }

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
    normal = { id = "normal", label = "普通招聘", fee = 2000, boost = 0 },
    advanced = { id = "advanced", label = "高级招聘", fee = 5000, boost = 2 },
    -- 旧档兼容
    internal = { id = "normal", label = "普通招聘", fee = 2000, boost = 0 },
    magazine = { id = "advanced", label = "高级招聘", fee = 5000, boost = 2 },
    headhunt = { id = "advanced", label = "高级招聘", fee = 5000, boost = 2 },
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
        -- 制作人工位默认 3 席，升级办公室逐步拓展至最多 10 席。
        defs = {
            { level = 1, companyLevel = 1,  fee = 0,        groupCap = 2, staffSlots = 3, idolCap = 6,  produceSlots = 1 },
            { level = 2, companyLevel = 3,  fee = 30000,    groupCap = 3, staffSlots = 4, idolCap = 10, produceSlots = 2 },
            { level = 3, companyLevel = 8,  fee = 80000,    groupCap = 4, staffSlots = 6, idolCap = 16, produceSlots = 3 },
            { level = 4, companyLevel = 15, fee = 200000,   groupCap = 5, staffSlots = 8, idolCap = 24, produceSlots = 4 },
            { level = 5, companyLevel = 22, fee = 500000,   groupCap = 6, staffSlots = 10, idolCap = 32, produceSlots = 5 },
        },
    },
    practice = {
        maxLevel = 5,
        -- 训练时长档位：10 分钟起步，升级解锁更长（1/6=10分、1/2=30分）。
        defs = {
            { level = 1, companyLevel = 1,  fee = 0,      gainMul = 1.00, hours = { 1/6, 1/2, 1 },       capacity = 6 },
            { level = 2, companyLevel = 4,  fee = 40000,  gainMul = 1.15, hours = { 1/6, 1/2, 1, 2 },    capacity = 6 },
            { level = 3, companyLevel = 9,  fee = 100000, gainMul = 1.30, hours = { 1/6, 1/2, 1, 2 },    capacity = 8 },
            { level = 4, companyLevel = 16, fee = 220000, gainMul = 1.45, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 8 },
            { level = 5, companyLevel = 23, fee = 480000, gainMul = 1.60, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 10 },
        },
    },
    studio = {
        maxLevel = 5,
        defs = {
            { level = 1, companyLevel = 1,  fee = 0,       recordMul = 1.00, recordQuality = 1.00, mvMul = 1.00, recordTracks = 1, mvSlots = 1 },
            { level = 2, companyLevel = 5,  fee = 60000,   recordMul = 0.90, recordQuality = 1.08, mvMul = 0.90, recordTracks = 1, mvSlots = 1 },
            { level = 3, companyLevel = 10, fee = 150000,  recordMul = 0.80, recordQuality = 1.16, mvMul = 0.80, recordTracks = 2, mvSlots = 1 },
            { level = 4, companyLevel = 17, fee = 320000,  recordMul = 0.70, recordQuality = 1.24, mvMul = 0.70, recordTracks = 2, mvSlots = 2 },
            { level = 5, companyLevel = 24, fee = 600000,  recordMul = 0.60, recordQuality = 1.32, mvMul = 0.60, recordTracks = 3, mvSlots = 2 },
        },
    },
    lounge = {
        maxLevel = 5,
        -- 休息时长档位：10 分钟起步，升级解锁更长（1/6=10分、1/2=30分）。
        defs = {
            { level = 1, companyLevel = 1,  fee = 0,      recoverMul = 1.00, hours = { 1/6, 1/2, 1 },       capacity = 6 },
            { level = 2, companyLevel = 2,  fee = 20000,  recoverMul = 1.20, hours = { 1/6, 1/2, 1, 2 },    capacity = 6 },
            { level = 3, companyLevel = 6,  fee = 60000,  recoverMul = 1.40, hours = { 1/6, 1/2, 1, 2 },    capacity = 8 },
            { level = 4, companyLevel = 12, fee = 150000, recoverMul = 1.60, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 8 },
            { level = 5, companyLevel = 20, fee = 360000, recoverMul = 1.80, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 10 },
        },
    },
    classroom = {
        maxLevel = 5,
        -- 上课时长档位：10 分钟起步，升级解锁更长（1/6=10分、1/2=30分）。
        defs = {
            { level = 1, companyLevel = 1,  fee = 0,      gainMul = 1.00, hours = { 1/6, 1/2, 1 },       capacity = 6 },
            { level = 2, companyLevel = 3,  fee = 35000,  gainMul = 1.15, hours = { 1/6, 1/2, 1, 2 },    capacity = 6 },
            { level = 3, companyLevel = 8,  fee = 90000,  gainMul = 1.30, hours = { 1/6, 1/2, 1, 2 },    capacity = 8 },
            { level = 4, companyLevel = 14, fee = 200000, gainMul = 1.45, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 8 },
            { level = 5, companyLevel = 21, fee = 450000, gainMul = 1.60, hours = { 1/6, 1/2, 1, 2, 4 }, capacity = 10 },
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
-- 经济平衡：普通试镜 1 星光，登录 1 + 兑换 2 = 3 星光/天，可支撑每日 3 次普通试镜或 2 天一次高潜试镜。
Catalogs.STARLIGHT = {
    loginDaily = 1,                                              -- 每日登录奖励
    exchange = { perUse = 1, cashCost = 10000, dailyLimit = 2 }, -- 资金兑换：每次 1 万资金 → 1 星光，每日 2 次
    weeklyRating = { gold = 6, silver = 4, bronze = 2 },         -- 周评级结算奖励（前 10 名获奖）
    showRank = {                                                 -- 打歌舞台上榜奖励（名次区间 → 星光）
        { from = 1, to = 1, amount = 3 },
        { from = 2, to = 3, amount = 2 },
        { from = 4, to = 10, amount = 1 },
    },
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

-- 固定世界时间：当天该节点开演前均可报名，到点自动出结果。
Catalogs.SHOW_JOIN = {
    untilStart = true,
    earlyMinutes = 20,
    lateMinutes = 40,
}

Catalogs.SHOW_SLOTS = {
    { id = "am", label = "上午场", hour = 11 },
    { id = "pm", label = "下午场", hour = 15 },
    { id = "night", label = "晚间场", hour = 19 },
}

-- weekdays: 0=周日 … 6=周六。一张卡片一个节目，可跨多天开放。
Catalogs.SCORE_AXES = {
    digital = { id = "digital", label = "音源" },
    vote = { id = "vote", label = "投票" },
    live = { id = "live", label = "现场" },
    sns = { id = "sns", label = "SNS 热度" },
}

-- 综艺/电台现场表现属性权重（无曲目时按「综艺向」属性计完成度；打歌按歌曲表现权重）。
-- 综艺/电台都要看外貌（上镜/颜值），权重已含 looks。
Catalogs.SHOW_PERFORMANCE = {
    variety = { vocal = 0.15, dance = 0.05, rap = 0.05, stage = 0.25, looks = 0.15, eq = 0.20, iq = 0.05, creative = 0.10 },
    radio = { vocal = 0.25, dance = 0.05, rap = 0.00, stage = 0.15, looks = 0.10, eq = 0.25, iq = 0.15, creative = 0.05 },
}

Catalogs.PROGRAMS = {
    {
        id = "more_show", name = "更秀", category = "music_show", weekdays = { 2, 5 },
        fee = 10000, difficulty = 8, fans = 1.0, minCompanyFans = 0, art = "stage", chart = "stark", chartTime = "realtime",
        desc = "周中热门打歌舞台。镜头更近、节奏更快，完成度高就能把热度顶上去。",
        scoring = {
            { id = "live", label = "现场完成", weight = 45, hint = "成员技能、心情与筹备完成度" },
            { id = "digital", label = "音源分数", weight = 35, hint = "专辑在 Mellow 实时榜的名次折算" },
            { id = "sns", label = "SNS 热度", weight = 20, hint = "组合与回归相关话题的微博热搜热度" },
        },
    },
    {
        id = "music_bank", name = "音乐银行", category = "music_show", weekdays = { 3, 6 },
        fee = 14000, difficulty = 11, fans = 1.1, minCompanyFans = 5000, art = "bank", chart = "wave", chartTime = "daily",
        desc = "经典银行式打歌。舞台完成度和记忆点会被放大检视，适合冲一波稳定曝光。",
        scoring = {
            { id = "digital", label = "音源分数", weight = 55, hint = "专辑在 Genius 日榜的名次折算" },
            { id = "live", label = "现场完成", weight = 30, hint = "成员技能、心情与筹备完成度" },
            { id = "sns", label = "SNS 热度", weight = 15, hint = "组合与回归相关话题的微博热搜热度" },
        },
    },
    {
        id = "pop_chart", name = "人气歌谣", category = "music_show", weekdays = { 0 },
        fee = 16000, difficulty = 16, fans = 1.25, minCompanyFans = 30000, art = "chart", chart = "echo", chartTime = "weekly",
        desc = "周末高规格音乐现场。一位含金量最高，竞争也更激烈。",
        scoring = {
            { id = "digital", label = "音源分数", weight = 50, hint = "专辑在 Buzz 周榜的名次折算" },
            { id = "vote", label = "粉丝投票", weight = 35, hint = "组合粉丝规模折算" },
            { id = "live", label = "现场完成", weight = 15, hint = "成员技能、心情与筹备完成度" },
        },
    },
    {
        id = "channel_live", name = "频道打歌", category = "music_show", weekdays = { 4 },
        fee = 14000, difficulty = 12, fans = 1.15, minCompanyFans = 500, art = "channel", chart = "stark", chartTime = "daily",
        desc = "频道自制打歌直播。传播快，临场完成度直接决定涨粉。",
        scoring = {
            { id = "live", label = "直播完成", weight = 35, hint = "成员技能、心情与临场完成度" },
            { id = "vote", label = "实时投票", weight = 30, hint = "组合粉丝规模折算" },
            { id = "sns", label = "SNS 热度", weight = 20, hint = "组合与回归相关话题的微博热搜热度" },
            { id = "digital", label = "音源分数", weight = 15, hint = "专辑在 Mellow 日榜的名次折算" },
        },
    },
    {
        id = "classic_challenge", name = "名曲挑战", category = "variety", weekdays = { 2, 6 },
        fee = 7000, difficulty = 8, fans = 0.75, minCompanyFans = 30000, art = "variety", solo = true, chart = "wave", chartTime = "realtime",
        desc = "翻唱与名曲对战综艺。临场反应和舞台魅力比纯打歌更重要，可整团出战或单人挑战。",
        scoring = {
            { id = "live", label = "舞台表现", weight = 60, hint = "成员技能与心情的临场完成度" },
            { id = "sns", label = "SNS 热度", weight = 25, hint = "组合与回归相关话题的微博热搜热度" },
            { id = "vote", label = "粉丝投票", weight = 15, hint = "组合粉丝规模折算" },
        },
    },
    {
        id = "idol_week", name = "一周偶像秀", category = "variety", weekdays = { 4, 0 },
        fee = 6500, difficulty = 6, fans = 0.8, minCompanyFans = 10000, art = "talk", solo = true, chart = "echo", chartTime = "daily",
        desc = "访谈综艺。聊新曲、聊日常也能涨粉，门槛更低、更稳，也可单人上通告。",
        scoring = {
            { id = "sns", label = "SNS 热度", weight = 50, hint = "组合与回归相关话题的微博热搜热度" },
            { id = "live", label = "临场表现", weight = 30, hint = "成员技能与心情的临场完成度" },
            { id = "digital", label = "音源分数", weight = 20, hint = "专辑在 Buzz 日榜的名次折算" },
        },
    },
    {
        id = "idol_radio", name = "偶像电台", category = "radio", weekdays = { 1, 5 },
        fee = 5000, difficulty = 5, fans = 0.65, minCompanyFans = 2000, art = "radio", solo = true, chart = "stark", chartTime = "weekly",
        desc = "声音向通告。点歌、聊天、预热新曲，单人主持或全员上阵都不跟成员档期打架。",
        scoring = {
            { id = "digital", label = "音源分数", weight = 50, hint = "专辑在 Mellow 周榜的名次折算" },
            { id = "sns", label = "SNS 热度", weight = 30, hint = "组合与回归相关话题的微博热搜热度" },
            { id = "live", label = "临场表现", weight = 20, hint = "成员技能与心情的临场完成度" },
        },
    },
    {
        id = "street_radio", name = "街头流行电台", category = "radio", weekdays = { 3 },
        fee = 4500, difficulty = 5, fans = 0.6, minCompanyFans = 100, art = "street", chart = "wave", chartTime = "weekly",
        desc = "街头快闪电台。轻松露脸铺热度，适合回归期补一场低成本曝光。",
        scoring = {
            { id = "sns", label = "SNS 热度", weight = 55, hint = "组合与回归相关话题的微博热搜热度" },
            { id = "live", label = "临场表现", weight = 30, hint = "成员技能与心情的临场完成度" },
            { id = "digital", label = "音源分数", weight = 15, hint = "专辑在 Genius 周榜的名次折算" },
        },
    },
}

-- 兼容旧生成器读取
Catalogs.MUSIC_SHOWS = {}
Catalogs.RADIO_SHOWS = {}
Catalogs.VARIETY_SHOWS = {}
Catalogs.DAILY_EVENTS = {}
for _, program in ipairs(Catalogs.PROGRAMS) do
    for _, weekday in ipairs(program.weekdays or {}) do
        table.insert(Catalogs.DAILY_EVENTS, {
            weekday = weekday,
            id = program.id,
            name = program.name,
            category = program.category,
            fee = program.fee,
            difficulty = program.difficulty,
            fans = program.fans,
            minCompanyFans = program.minCompanyFans,
            art = program.art,
            desc = program.desc,
            scoring = program.scoring,
        })
        for _, slot in ipairs(Catalogs.SHOW_SLOTS) do
            local row = {
                id = program.id .. "_" .. weekday .. "_" .. slot.id,
                catalogId = program.id,
                name = program.name,
                weekday = weekday,
                hour = slot.hour,
                slotId = slot.id,
                slotLabel = slot.label,
                fee = program.fee,
                difficulty = program.difficulty,
                fans = program.fans,
                minCompanyFans = program.minCompanyFans,
                art = program.art,
                desc = program.desc,
                scoring = program.scoring,
            }
            if program.category == "music_show" then
                table.insert(Catalogs.MUSIC_SHOWS, row)
            elseif program.category == "radio" then
                table.insert(Catalogs.RADIO_SHOWS, row)
            else
                table.insert(Catalogs.VARIETY_SHOWS, row)
            end
        end
    end
end

function Catalogs.DailyEvent(weekday)
    weekday = tonumber(weekday)
    for _, event in ipairs(Catalogs.DAILY_EVENTS) do
        if event.weekday == weekday and event.category == "music_show" then
            return event
        end
    end
    return nil
end

function Catalogs.Program(id)
    for _, program in ipairs(Catalogs.PROGRAMS) do
        if program.id == id then return program end
    end
    return nil
end

function Catalogs.AllPrograms()
    local list = {}
    for _, program in ipairs(Catalogs.PROGRAMS) do
        table.insert(list, program)
    end
    return list
end

function Catalogs.ProgramScoring(programOrId)
    local program = programOrId
    if type(programOrId) == "string" then
        program = Catalogs.Program(programOrId)
    end
    if type(program) == "table" and type(program.scoring) == "table" and #program.scoring > 0 then
        return program.scoring
    end
    return {
        { id = "live", label = "现场完成", weight = 40, hint = "成员技能、心情与筹备完成度" },
        { id = "digital", label = "音源分数", weight = 35, hint = "专辑当前音源榜名次折算" },
        { id = "sns", label = "SNS 热度", weight = 25, hint = "组合与回归相关话题的微博热搜热度" },
    }
end

--- 该节目报名是否需要指定曲目：只有打歌舞台需要，综艺/电台无需选曲。
function Catalogs.ProgramNeedsSong(programOrId)
    local program = programOrId
    if type(programOrId) == "string" then
        program = Catalogs.Program(programOrId)
    end
    return type(program) == "table" and program.category == "music_show"
end

function Catalogs.AllDailyEvents()
    local list = {}
    for _, event in ipairs(Catalogs.DAILY_EVENTS) do
        table.insert(list, event)
    end
    return list
end

-- 一周档期表：四行时段，从上到下从早到晚
Catalogs.SCHEDULE_SLOTS = {
    { id = "morning", label = "上午", startHour = 10, endHour = 13 },
    { id = "afternoon", label = "下午", startHour = 13, endHour = 17 },
    { id = "evening", label = "傍晚", startHour = 17, endHour = 21 },
    { id = "night", label = "夜晚", startHour = 21, endHour = 24 },
}

Catalogs.WEEKDAY_ORDER = { 1, 2, 3, 4, 5, 6, 0 }
Catalogs.WEEKDAY_SHORT = { [0] = "日", [1] = "一", [2] = "二", [3] = "三", [4] = "四", [5] = "五", [6] = "六" }

-- 粉丝激情：筹备期攒，回归期兑成销量/舞台加成后清空
Catalogs.FAN_HEAT = {
    max = 100,
    salesBonusMax = 0.22,
    stageBonusMax = 0.10,
}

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

function Catalogs.SlotDef(slotId)
    for _, slot in ipairs(Catalogs.SCHEDULE_SLOTS) do
        if slot.id == slotId then return slot end
    end
    return Catalogs.SCHEDULE_SLOTS[1]
end

function Catalogs.ActivityAllowedInPhase(def, phase)
    if not def then return false end
    for _, item in ipairs(def.phases or {}) do
        if item == phase then return true end
    end
    return false
end

-- 职位默认/允许产出的轴。情绪不走发现词条，改由公司等级 + 资金解锁。
Catalogs.JOB_TAG_AXES = {
    composer = { "genre" },
    lyricist = { "theme", "texture" },
    producer = { "texture", "theme" },
}

-- 曲风 10：普通 8 + 稀有 2。
-- dims 是维向差异（总量约 6），不是强弱；稀有只在已有维向上微增。
Catalogs.GENRE_TAGS = {
    { id = "pop", name = "流行", rarity = "normal", styleBias = "pure", vocal = 55, dance = 30, rap = 15, dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 }, tip = "K-pop 主流门面曲风，旋律记忆点优先，适合打开大众认知度。" },
    { id = "dance", name = "舞曲", rarity = "normal", styleBias = "cute", vocal = 30, dance = 55, rap = 15, dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 }, tip = "编舞驱动的强节奏曲风，副歌钩子和刀群舞是核心武器。" },
    { id = "ballad", name = "抒情", rarity = "normal", styleBias = "pure", vocal = 75, dance = 15, rap = 10, dims = { melody = 2, lyric = 3, arrange = 0, hook = 1 }, tip = "情感浓度高，声乐表现优先，适合打动人心的主打或收录曲。" },
    { id = "rnb", name = "R&B", rarity = "normal", styleBias = "sexy", vocal = 60, dance = 25, rap = 15, dims = { melody = 2, lyric = 2, arrange = 1, hook = 1 }, tip = "慵懒丝滑的律动感，中低音表现加分，适合氛围向概念。" },
    { id = "rock", name = "摇滚", rarity = "normal", styleBias = "cool", vocal = 40, dance = 40, rap = 20, dims = { melody = 2, lyric = 0, arrange = 2, hook = 2 }, tip = "乐队感与爆发力，吉他失真和热血鼓点撑起舞台气场。" },
    { id = "hiphop", name = "嘻哈", rarity = "normal", styleBias = "cool", vocal = 20, dance = 30, rap = 50, dims = { melody = 0, lyric = 2, arrange = 3, hook = 1 }, tip = "说唱与节拍为本，态度感拉满，黑泡路线的招牌曲风。" },
    { id = "electronic", name = "电子", rarity = "normal", styleBias = "cool", vocal = 25, dance = 55, rap = 20, dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 }, tip = "合成器与电子节拍主导，科技感强，适合酷炫概念。" },
    { id = "disco", name = "迪斯科", rarity = "normal", styleBias = "cute", vocal = 35, dance = 50, rap = 15, dims = { melody = 1, lyric = 1, arrange = 2, hook = 2 }, tip = "复古放克律动，复古概念和夏日回归的常客。" },
    { id = "jazz", name = "爵士", rarity = "rare", styleBias = "sexy", vocal = 60, dance = 20, rap = 20, dims = { melody = 2, lyric = 1, arrange = 3, hook = 0 }, tip = "即兴与慵懒音色，小众但高级，适合氛围慢歌。" },
    { id = "latin", name = "拉丁", rarity = "rare", styleBias = "sexy", vocal = 35, dance = 50, rap = 15, dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 }, tip = "拉丁节奏元素（桑巴/雷鬼），热情明快，夏日舞台必备。" },
}

-- 主题 15：普通 11 + 稀有 4。比的是维向，不是高低。
Catalogs.THEME_TAGS = {
    { id = "first_love", name = "初恋", rarity = "normal", styleBias = "pure", dims = { melody = 1, lyric = 3, arrange = 0, hook = 2 }, tip = "青涩心动的纯爱概念，清纯风格的最佳载体。" },
    { id = "summer", name = "夏天", rarity = "normal", styleBias = "cute", dims = { melody = 2, lyric = 0, arrange = 1, hook = 3 }, tip = "盛夏热浪与青春汗水，夏日回归主题担当。" },
    { id = "youth", name = "青春", rarity = "normal", styleBias = "cute", dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 }, tip = "少年感与成长叙事，青春校园概念的底色。" },
    { id = "campus", name = "校园", rarity = "normal", styleBias = "cute", dims = { melody = 1, lyric = 3, arrange = 0, hook = 2 }, tip = "校服、教室与课间，清纯青春主题的核心意象。" },
    { id = "friendship", name = "友情", rarity = "normal", styleBias = "pure", dims = { melody = 1, lyric = 3, arrange = 1, hook = 1 }, tip = "队友情与羁绊叙事，团体感最足的主题。" },
    { id = "dream", name = "梦想", rarity = "normal", styleBias = "cool", dims = { melody = 2, lyric = 2, arrange = 0, hook = 2 }, tip = "追梦与逆袭叙事，新人出道概念常用。" },
    { id = "city", name = "都市", rarity = "normal", styleBias = "cool", dims = { melody = 1, lyric = 1, arrange = 3, hook = 1 }, tip = "霓虹、高楼与夜行感，都市夜行概念的核心。" },
    { id = "club", name = "夜店", rarity = "normal", styleBias = "sexy", dims = { melody = 0, lyric = 0, arrange = 3, hook = 3 }, tip = "夜场灯光与律动，性感成熟概念的标志性主题。" },
    { id = "breakup", name = "分手", rarity = "normal", styleBias = "sexy", dims = { melody = 1, lyric = 3, arrange = 2, hook = 0 }, tip = "失恋与告别叙事，抒情和虐心主打的温床。" },
    { id = "travel", name = "旅行", rarity = "normal", styleBias = "pure", dims = { melody = 3, lyric = 1, arrange = 1, hook = 1 }, tip = "路上风景与远方，治愈系与公路电影感。" },
    { id = "idol_daily", name = "偶像日常", rarity = "normal", styleBias = "cute", dims = { melody = 1, lyric = 2, arrange = 1, hook = 2 }, tip = "待机室、打歌与追光日常，粉丝最爱的亲民概念。" },
    { id = "festival", name = "庆典", rarity = "rare", styleBias = "cute", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 }, tip = "舞台、烟花与万人场，大场面回归的标配主题。" },
    { id = "rainy_night", name = "雨夜", rarity = "rare", styleBias = "sexy", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "雨声与路灯，忧郁氛围的经典意象。" },
    { id = "cosmos", name = "宇宙", rarity = "rare", styleBias = "cool", dims = { melody = 2, lyric = 1, arrange = 2, hook = 1 }, tip = "星空、黑洞与超现实，概念型组合的招牌主题。" },
    { id = "comeback_king", name = "王者归来", rarity = "rare", styleBias = "cool", dims = { melody = 1, lyric = 1, arrange = 2, hook = 2 }, tip = "强势回归宣言，冲击力与话题性拉满。" },
}

-- 情绪 14：无普通/稀有，不可养成，不耗次数。只定维向。
-- 解锁：公司等级达标后花资金解锁（unlockLevel / unlockFee；fee=0 开局自动解锁）
Catalogs.MOOD_TAGS = {
    { id = "sweet", name = "甜蜜", styleBias = "cute", dims = { melody = 1, lyric = 3, arrange = 0, hook = 2 }, tip = "糖分超标的情歌氛围，甜美风格的核心情绪。", unlockLevel = 1, unlockFee = 0 },
    { id = "fiery", name = "热血", styleBias = "cool", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 }, tip = "燃烧的斗志与冲劲，舞台爆发力情绪。", unlockLevel = 1, unlockFee = 0 },
    { id = "heartbeat", name = "心动", styleBias = "cute", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 }, tip = "青涩心跳与脸红瞬间，恋爱概念和甜蜜副歌的催化剂。", unlockLevel = 2, unlockFee = 6000 },
    { id = "heal", name = "治愈", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "温暖抚慰的氛围，慢歌和收录曲的情绪良药。", unlockLevel = 4, unlockFee = 9000 },
    { id = "playful", name = "俏皮", styleBias = "cute", dims = { melody = 1, lyric = 1, arrange = 1, hook = 3 }, tip = "俏皮搞怪的灵动感，可爱风格的活力情绪。", unlockLevel = 6, unlockFee = 12000 },
    { id = "easy", name = "轻松", styleBias = "cute", dims = { melody = 2, lyric = 1, arrange = 2, hook = 1 }, tip = "轻盈无负担的听感，夏日与清凉曲的标配情绪。", unlockLevel = 8, unlockFee = 15000 },
    { id = "glam", name = "华丽", styleBias = "sexy", dims = { melody = 1, lyric = 1, arrange = 2, hook = 2 }, tip = "星光熠熠的高调氛围，主打和概念曲的奢华底色。", unlockLevel = 10, unlockFee = 18000 },
    { id = "sexy", name = "性感", styleBias = "sexy", dims = { melody = 1, lyric = 1, arrange = 3, hook = 1 }, tip = "成熟魅惑的氛围，性感概念的绝对主角。", unlockLevel = 12, unlockFee = 22000 },
    { id = "melancholy", name = "忧郁", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "淡淡的悲伤与心事，抒情曲的情绪底色。", unlockLevel = 15, unlockFee = 26000 },
    { id = "nostalgic", name = "怀旧", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "回忆杀与复古感，情怀向概念的常驻情绪。", unlockLevel = 18, unlockFee = 30000 },
    { id = "lonely", name = "孤独", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "一个人的寂寞感，深夜氛围曲的情绪担当。", unlockLevel = 21, unlockFee = 34000 },
    { id = "dark", name = "黑暗", styleBias = "cool", dims = { melody = 1, lyric = 2, arrange = 3, hook = 0 }, tip = "暗黑禁欲系氛围，概念型组合的招牌情绪。", unlockLevel = 24, unlockFee = 38000 },
    { id = "rebel", name = "叛逆", styleBias = "cool", dims = { melody = 1, lyric = 1, arrange = 3, hook = 1 }, tip = "挣脱规则的态度感，黑泡和摇滚曲的情绪主力。", unlockLevel = 27, unlockFee = 44000 },
    { id = "epic", name = "史诗", styleBias = "cool", dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 }, tip = "宏大叙事的震撼感，正规主打和大合唱的标配。", unlockLevel = 30, unlockFee = 50000 },
}

-- 质感 6：全部普通档。偏编曲 / 音色完成度。
Catalogs.TEXTURE_TAGS = {
    { id = "synth", name = "合成器", rarity = "normal", styleBias = "cute", dims = { melody = 2, lyric = 0, arrange = 2, hook = 2 }, tip = "电子音色基底，编曲的科技感与流行度来源。" },
    { id = "guitar", name = "吉他", rarity = "normal", styleBias = "cool", dims = { melody = 3, lyric = 0, arrange = 2, hook = 1 }, tip = "木吉他与电吉他的实感，乐队感和清爽感的来源。" },
    { id = "heavy_drums", name = "重鼓点", rarity = "normal", styleBias = "sexy", dims = { melody = 0, lyric = 0, arrange = 4, hook = 2 }, tip = "强节奏骨架，舞曲和炸场曲的动力核心。" },
    { id = "piano", name = "钢琴", rarity = "normal", styleBias = "pure", dims = { melody = 3, lyric = 2, arrange = 1, hook = 0 }, tip = "钢琴主导的抒情底色，慢歌的情感骨架。" },
    { id = "strings", name = "弦乐", rarity = "normal", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "弦乐铺陈的宏大与细腻，抒情和史诗感的大杀器。" },
    { id = "vocal_stack", name = "人声堆叠", rarity = "normal", styleBias = "cute", dims = { melody = 1, lyric = 2, arrange = 1, hook = 2 }, tip = "多声部和声，团体感的听觉标志。" },
}

-- 四轴搭配涌现：命中给专名 + bonus；未命中仍可成曲。
Catalogs.EMERGENCE_RECIPES = {
    { name = "课桌情书", bonus = 14, genres = { "pop", "disco" }, themes = { "first_love", "campus", "youth" }, moods = { "sweet", "playful", "heal" } },
    { name = "应援色恋曲", bonus = 15, genres = { "pop", "disco" }, themes = { "first_love", "youth" }, moods = { "sweet", "playful" }, textures = { "vocal_stack", "synth" } },
    { name = "毕业季慢歌", bonus = 13, genres = { "ballad", "rnb", "pop" }, themes = { "first_love", "campus" }, moods = { "melancholy", "sweet" } },
    { name = "未接来电", bonus = 13, genres = { "rnb", "pop" }, themes = { "breakup", "first_love", "city" }, moods = { "lonely", "sexy", "melancholy", "sweet" } },
    { name = "黑胶情书", bonus = 14, genres = { "jazz" }, themes = { "breakup" }, moods = { "nostalgic", "melancholy" }, textures = { "piano" } },
    { name = "海岸律动", bonus = 13, genres = { "latin", "dance" }, themes = { "summer", "festival", "club" }, moods = { "sexy", "fiery", "playful" } },
    { name = "汽水气泡", bonus = 12, genres = { "pop", "dance" }, themes = { "summer", "festival", "travel" }, moods = { "playful", "heartbeat", "easy" } },
    { name = "热浪桑巴", bonus = 15, genres = { "latin" }, themes = { "summer", "festival" }, moods = { "sexy", "fiery" }, textures = { "heavy_drums", "synth" } },
    { name = "海岸电台", bonus = 13, genres = { "pop" }, themes = { "city", "summer", "club" }, moods = { "easy", "sexy", "nostalgic" } },
    { name = "帐篷吉他夜", bonus = 11, genres = { "ballad" }, themes = { "friendship", "youth", "travel" }, moods = { "easy", "heal", "playful" } },
    { name = "公路蓝调", bonus = 11, genres = { "ballad", "pop" }, themes = { "travel", "summer", "friendship" }, moods = { "heal", "easy", "nostalgic" } },
    { name = "站台吉他", bonus = 13, genres = { "ballad" }, themes = { "travel", "summer" }, moods = { "heal", "easy" }, textures = { "guitar", "piano" } },
    { name = "放学后节拍", bonus = 12, genres = { "dance", "pop" }, themes = { "youth", "campus", "summer" }, moods = { "playful", "fiery", "easy" } },
    { name = "练习室夜灯", bonus = 12, genres = { "ballad", "pop" }, themes = { "dream", "youth", "friendship" }, moods = { "heal", "sweet", "nostalgic" } },
    { name = "练习生说唱课", bonus = 11, genres = { "hiphop", "pop" }, themes = { "idol_daily", "youth", "city" }, moods = { "playful", "rebel", "easy" } },
    { name = "燃舞节拍", bonus = 13, genres = { "dance" }, themes = { "youth" }, moods = { "fiery", "playful", "heartbeat" }, textures = { "heavy_drums", "synth" } },
    { name = "化妆间独白", bonus = 12, genres = { "rnb" }, themes = { "idol_daily", "city" }, moods = { "glam", "lonely" } },
    { name = "镜头前的我们", bonus = 10, genres = { "pop" }, themes = { "idol_daily", "festival", "dream" }, moods = { "glam", "fiery", "sweet", "heartbeat" } },
    { name = "粉丝来信", bonus = 13, genres = { "pop" }, themes = { "idol_daily" }, moods = { "sweet", "playful", "glam" }, textures = { "vocal_stack", "synth" } },
    { name = "午夜打点", bonus = 16, genres = { "dance", "electronic", "disco" }, themes = { "club", "festival" }, moods = { "fiery", "sexy", "glam", "heartbeat", "playful" } },
    { name = "主舞台脉冲", bonus = 17, genres = { "dance", "electronic" }, themes = { "festival", "club" }, moods = { "heartbeat", "fiery" }, textures = { "heavy_drums", "synth" } },
    { name = "霓虹调酒", bonus = 14, genres = { "jazz" }, themes = { "city", "club" }, moods = { "easy", "sexy" }, textures = { "synth" } },
    { name = "楼顶夜台", bonus = 12, genres = { "jazz", "rnb" }, themes = { "city", "club", "rainy_night" }, moods = { "sexy", "glam", "easy", "lonely" } },
    { name = "丝绒夜色", bonus = 14, genres = { "rnb" }, themes = { "club", "city" }, moods = { "sexy", "glam" }, textures = { "synth" } },
    { name = "地下街区", bonus = 14, genres = { "hiphop" }, themes = { "city" }, moods = { "sexy", "dark", "rebel" } },
    { name = "巷口宣言", bonus = 13, genres = { "hiphop" }, themes = { "city", "idol_daily" }, moods = { "rebel", "dark", "sexy" } },
    { name = "低频回击", bonus = 15, genres = { "hiphop" }, themes = { "city" }, moods = { "rebel", "dark" }, textures = { "heavy_drums", "synth" } },
    { name = "车库回声", bonus = 13, genres = { "rock" }, themes = { "youth", "city" }, moods = { "rebel", "fiery", "dark" } },
    { name = "雨窗慢镜头", bonus = 16, genres = { "ballad" }, themes = { "rainy_night", "breakup" }, moods = { "melancholy", "lonely" }, textures = { "piano", "strings" } },
    { name = "伞下独白", bonus = 15, genres = { "ballad", "rnb" }, themes = { "breakup", "rainy_night", "first_love" }, moods = { "melancholy", "heal", "nostalgic", "lonely" } },
    { name = "失恋扩音器", bonus = 14, genres = { "rock" }, themes = { "breakup", "rainy_night" }, moods = { "melancholy", "rebel", "lonely" }, textures = { "guitar" } },
    { name = "旧票根", bonus = 12, genres = { "ballad", "rnb" }, themes = { "rainy_night", "travel" }, moods = { "nostalgic", "lonely", "heal" } },
    { name = "卡带黄昏", bonus = 14, genres = { "rnb" }, themes = { "rainy_night" }, moods = { "nostalgic", "lonely" }, textures = { "synth" } },
    { name = "电梯里的歌", bonus = 12, genres = { "rnb", "ballad" }, themes = { "city", "rainy_night" }, moods = { "lonely", "sexy", "melancholy" } },
    { name = "复古夜航", bonus = 14, genres = { "jazz" }, themes = { "city", "rainy_night" }, moods = { "nostalgic", "easy", "lonely" } },
    { name = "霓虹裂隙", bonus = 12, genres = { "electronic" }, themes = { "cosmos" }, moods = { "dark", "epic", "glam", "heartbeat" } },
    { name = "星轨失焦", bonus = 15, genres = { "electronic" }, themes = { "cosmos" }, moods = { "heartbeat", "dark" }, textures = { "synth" } },
    { name = "数码倒影", bonus = 16, genres = { "electronic" }, themes = { "cosmos" }, moods = { "glam", "dark" }, textures = { "synth" } },
    { name = "镜中倒影", bonus = 15, genres = { "electronic" }, themes = { "cosmos" }, moods = { "dark", "rebel", "heartbeat" } },
    { name = "星尘坠落", bonus = 13, genres = { "electronic" }, themes = { "cosmos" }, moods = { "dark", "epic", "heartbeat" } },
    { name = "追光配乐", bonus = 12, genres = { "electronic", "dance" }, themes = { "cosmos" }, moods = { "heartbeat", "fiery", "easy" } },
    { name = "滤镜之下", bonus = 14, genres = { "electronic" }, themes = { "cosmos", "idol_daily" }, moods = { "heartbeat", "rebel", "playful" } },
    { name = "主舞台降临", bonus = 15, genres = { "electronic" }, themes = { "festival" }, moods = { "heartbeat", "epic", "fiery" }, textures = { "heavy_drums", "synth" } },
    { name = "回归首秀", bonus = 16, genres = { "dance", "electronic", "pop" }, themes = { "comeback_king", "festival" }, moods = { "glam", "fiery", "epic" } },
    { name = "安可冲刺", bonus = 14, genres = { "rock", "pop" }, themes = { "comeback_king", "dream", "youth" }, moods = { "fiery", "rebel", "epic" } },
    { name = "荣光时刻", bonus = 17, genres = { "rock", "pop" }, themes = { "comeback_king", "dream" }, moods = { "epic", "fiery" }, textures = { "guitar", "strings" } },
    { name = "王座回响", bonus = 18, genres = { "pop", "dance" }, themes = { "comeback_king", "festival" }, moods = { "fiery", "glam", "epic", "heartbeat" } },
    { name = "万人合唱", bonus = 17, genres = { "pop", "rock" }, themes = { "comeback_king", "festival" }, moods = { "epic", "glam", "fiery" } },
    { name = "安可烟火", bonus = 19, genres = { "rock" }, themes = { "festival", "travel" }, moods = { "epic", "heartbeat" }, textures = { "strings", "vocal_stack" } },
    { name = "回归倒计时", bonus = 15, genres = { "rock", "pop" }, themes = { "comeback_king", "dream" }, moods = { "epic", "rebel", "fiery" } },
    { name = "国民慢歌", bonus = 16, genres = { "ballad", "pop" }, themes = { "comeback_king", "friendship" }, moods = { "nostalgic", "heal", "epic" } },
    { name = "巡回派对", bonus = 16, genres = { "latin", "disco", "dance" }, themes = { "festival", "summer" }, moods = { "sexy", "glam", "fiery" } },
    { name = "时差派对", bonus = 14, genres = { "disco", "latin" }, themes = { "travel", "club" }, moods = { "glam", "sexy", "fiery" } },
    { name = "十年之约", bonus = 17, genres = { "ballad", "rnb" }, themes = { "friendship", "idol_daily" }, moods = { "heal", "nostalgic" } },
    { name = "应援灯海", bonus = 15, genres = { "ballad" }, themes = { "friendship", "dream" }, moods = { "heal", "sweet" } },
    { name = "闪光舞厅", bonus = 13, genres = { "disco", "pop", "dance" }, themes = { "festival", "club", "summer" }, moods = { "playful", "heartbeat", "glam" } },
    { name = "镜球心跳", bonus = 14, genres = { "disco" }, themes = { "club", "festival" }, moods = { "heartbeat", "glam" }, textures = { "synth", "heavy_drums" } },
    { name = "末班钢琴", bonus = 12, genres = { "jazz" }, themes = { "club", "city", "rainy_night" }, moods = { "lonely", "sexy", "easy" } },
    { name = "午夜桑巴", bonus = 13, genres = { "latin", "disco" }, themes = { "club", "city" }, moods = { "sexy", "glam", "heartbeat" } },
    -- ===== 嘻哈路线补全（街头/夏天/梦想/雨夜）=====
    { name = "巷口涂鸦", bonus = 12, genres = { "hiphop" }, themes = { "youth", "campus", "friendship" }, moods = { "playful", "rebel", "fiery" } },
    { name = "夏日街拍", bonus = 13, genres = { "hiphop" }, themes = { "summer", "city" }, moods = { "easy", "rebel" } },
    { name = "雨夜 Free", bonus = 14, genres = { "hiphop" }, themes = { "rainy_night", "breakup" }, moods = { "dark", "lonely" } },
    { name = "地下王座", bonus = 17, genres = { "hiphop" }, themes = { "dream", "comeback_king" }, moods = { "fiery", "rebel" }, textures = { "heavy_drums" } },
    -- ===== 爵士路线补全（校园/旅行/偶像日常/回归）=====
    { name = "蓝调课堂", bonus = 12, genres = { "jazz" }, themes = { "campus", "youth" }, moods = { "playful", "heartbeat" } },
    { name = "初恋即兴", bonus = 13, genres = { "jazz" }, themes = { "first_love" }, moods = { "sweet", "heartbeat" }, textures = { "piano" } },
    { name = "后台慢板", bonus = 13, genres = { "jazz" }, themes = { "idol_daily" }, moods = { "glam", "easy" }, textures = { "piano" } },
    { name = "公路爵士", bonus = 14, genres = { "jazz" }, themes = { "travel" }, moods = { "easy", "nostalgic" }, textures = { "guitar" } },
    { name = "爵士巨星", bonus = 17, genres = { "jazz" }, themes = { "comeback_king", "festival" }, moods = { "glam", "epic" }, textures = { "strings" } },
    -- ===== 摇滚路线补全（校园/音乐节/夜店/宇宙）=====
    { name = "毕业演出", bonus = 13, genres = { "rock" }, themes = { "campus", "youth" }, moods = { "fiery", "playful" }, textures = { "guitar" } },
    { name = "音乐节后台", bonus = 15, genres = { "rock" }, themes = { "festival", "summer" }, moods = { "fiery", "glam" }, textures = { "guitar" } },
    { name = "夜店现场", bonus = 15, genres = { "rock" }, themes = { "club" }, moods = { "sexy", "fiery" }, textures = { "heavy_drums" } },
    { name = "霓虹吉他", bonus = 16, genres = { "rock" }, themes = { "cosmos", "city" }, moods = { "dark", "rebel" }, textures = { "guitar" } },
    -- ===== 电子路线补全（夏天/都市/失恋/梦想）=====
    { name = "夏日合成器", bonus = 13, genres = { "electronic" }, themes = { "summer" }, moods = { "easy", "playful" }, textures = { "synth" } },
    { name = "赛博恋爱", bonus = 14, genres = { "electronic" }, themes = { "city", "first_love" }, moods = { "sweet", "heartbeat" }, textures = { "synth" } },
    { name = "电子信", bonus = 15, genres = { "electronic" }, themes = { "breakup", "rainy_night" }, moods = { "lonely", "melancholy" }, textures = { "synth" } },
    { name = "追光电子", bonus = 15, genres = { "electronic" }, themes = { "dream", "youth" }, moods = { "fiery", "dark" }, textures = { "synth" } },
    -- ===== 质感均衡（人声堆叠/弦乐）+ 后期情绪回报 =====
    { name = "毕业合唱", bonus = 14, genres = { "pop", "ballad" }, themes = { "campus", "friendship" }, moods = { "heal", "sweet" }, textures = { "vocal_stack" } },
    { name = "星海弦诗", bonus = 17, genres = { "rnb", "ballad" }, themes = { "cosmos", "rainy_night" }, moods = { "epic", "lonely" }, textures = { "strings" } },
    -- ===== 第二批：无质感限定，填补剩余主题缺口 =====
    { name = "咖啡馆日记", bonus = 12, genres = { "jazz" }, themes = { "summer", "travel" }, moods = { "easy", "heartbeat" } },
    { name = "午夜蓝调", bonus = 14, genres = { "jazz" }, themes = { "cosmos", "dream" }, moods = { "lonely", "epic" } },
    { name = "初恋摇滚", bonus = 13, genres = { "rock" }, themes = { "first_love" }, moods = { "sweet", "rebel" } },
    { name = "后台反拍", bonus = 12, genres = { "rock" }, themes = { "idol_daily" }, moods = { "playful", "fiery" } },
    { name = "和弦友谊赛", bonus = 14, genres = { "rock" }, themes = { "friendship" }, moods = { "fiery", "dark" } },
    { name = "初恋押韵", bonus = 13, genres = { "hiphop" }, themes = { "first_love" }, moods = { "sweet", "playful" } },
    { name = "夜店 Freestyle", bonus = 13, genres = { "hiphop" }, themes = { "club" }, moods = { "sexy", "rebel" } },
    { name = "拉丁毕业舞会", bonus = 13, genres = { "latin" }, themes = { "campus", "youth" }, moods = { "playful", "heartbeat" } },
    { name = "星空拉丁", bonus = 15, genres = { "latin" }, themes = { "cosmos" }, moods = { "lonely", "epic" } },
    { name = "刀群舞", bonus = 13, genres = { "dance" }, themes = { "friendship" }, moods = { "fiery", "heartbeat" } },
    { name = "应援和声", bonus = 13, genres = { "pop", "dance" }, themes = { "idol_daily" }, moods = { "glam", "playful" }, textures = { "vocal_stack" } },
    -- ===== 第三批：收尾，覆盖拉丁/钢琴/迪斯科/舞曲剩余缺口 =====
    { name = "拉丁情书", bonus = 13, genres = { "latin" }, themes = { "first_love" }, moods = { "sweet", "heartbeat" } },
    { name = "拉丁逆袭", bonus = 15, genres = { "latin" }, themes = { "dream", "comeback_king" }, moods = { "fiery", "glam" } },
    { name = "琴房夜话", bonus = 13, genres = { "ballad", "rnb" }, themes = { "rainy_night" }, moods = { "heal", "lonely" }, textures = { "piano" } },
    { name = "迪斯科信使", bonus = 13, genres = { "disco" }, themes = { "dream", "idol_daily" }, moods = { "glam", "playful" } },
    { name = "霓虹舞池", bonus = 14, genres = { "dance" }, themes = { "city" }, moods = { "lonely", "dark" }, textures = { "synth" } },
}


Catalogs.FIRST_NAMES = {
    "安然", "知夏", "若琳", "以晴", "星妍", "可颂", "芷晴", "悠真", "静仪", "澄心",
    "予安", "景澄", "南星", "映雪", "时雨", "望舒", "朝颜", "清和", "乐言", "安歌",
}

-- 偶像单字名池：试镜/招募角色按 45% 概率取单字名（两字姓名），与双字艺名混抽（见 Schema.CreateIdol）
Catalogs.IDOL_FEMALE_SINGLE_NAMES = {
    "安", "夏", "琳", "妍", "雪", "晴", "星", "雨", "澄", "岚",
    "溪", "宁", "然", "薇", "茵", "桐", "茉", "琪", "露", "蕾",
    "霜", "月", "珊", "铃",
}

Catalogs.IDOL_MALE_SINGLE_NAMES = {
    "辰", "宇", "泽", "然", "翰", "霖", "晨", "川", "恒", "毅",
    "朗", "岳", "风", "洲", "明", "凯", "瑞", "诚", "谦", "卓",
}

-- 常见中文姓氏（含双字复姓），员工与偶像共用
Catalogs.LAST_NAMES = {
    "王", "李", "张", "刘", "陈", "杨", "赵", "黄", "周", "吴",
    "徐", "孙", "胡", "朱", "高", "林", "何", "郭", "马", "罗",
    "梁", "宋", "郑", "谢", "韩", "唐", "冯", "于", "董", "萧",
    "程", "曹", "袁", "邓", "许", "傅", "沈", "曾", "彭", "吕",
    "苏", "卢", "蒋", "蔡", "贾", "丁", "魏", "薛", "叶", "阎",
    "余", "潘", "杜", "戴", "夏", "钟", "汪", "田", "任", "姜",
    "范", "方", "石", "姚", "谭", "廖", "邹", "熊", "金", "陆",
    "郝", "孔", "白", "崔", "康", "毛", "邱", "秦", "江", "史",
    "顾", "侯", "邵", "孟", "龙", "万", "段", "雷", "钱", "汤",
    "尹", "黎", "易", "常", "武", "乔", "贺", "赖", "龚", "文",
    "欧阳", "司马", "上官", "诸葛", "夏侯",
}

-- 员工（制作人/作曲/作词）名字池：自然平实风格，按性别分开
-- 避开两类俗名：传统老气名（秀英/志强）与网红爆款名（子轩/梓萱/一诺）
-- 末段为单字名（如 刘洋 / 陈雪），与双字名混抽，形成两字/三字姓名共存的效果
Catalogs.STAFF_MALE_NAMES = {
    "晨宇", "晨凯", "凯翔", "凯文", "宇哲", "恒毅", "哲源", "瑞铭", "铭川", "铭远",
    "川泽", "昭然", "禹铭", "睿哲", "楷瑞", "岳霖", "煜晨", "景辰", "砚铭", "衡远",
    "远航", "博文", "博远", "宏毅", "俊楠", "俊哲", "朗然", "旭铭", "奕帆", "澄宇",
    "云帆", "观澜", "临川", "思远", "思源", "明远", "启航", "承志", "正则", "东哲",
    "知远", "承安", "川岳", "曜辰", "凌云", "嘉荣", "承宇", "崇文", "守正", "明哲",
    "立诚", "书衡", "砚川", "闻川", "瑞泽", "望岳", "星宇", "泊帆", "慎远", "致远",
    "晨阳", "晨辉", "凯峰", "凯铭", "凯帆", "宇帆", "恒宇", "哲安", "哲言", "瑞文",
    "瑞峰", "瑞霖", "铭宇", "铭恩", "川林", "岳峰", "林川", "远哲", "俊宇", "俊晖",
    "旭东", "旭阳", "云泽", "云舟", "观海", "临江", "思成", "思睿", "启铭", "明智",
    "承恩", "嘉诚", "嘉航", "崇远", "立新", "立恒", "书航", "砚安", "闻达", "瑞安",
    "泊言", "慎之", "致和", "行舟", "星航", "润泽", "敬言", "谦和", "知言", "信远",
    "峻峰", "俊驰", "楷文", "毅诚", "宏达", "鸿远", "旭辉", "海川", "涛宁", "航宇",
}

-- 中式单字名池（男）：按 45% 概率与双字名混合抽取（见 Schema.CreateStaff）
Catalogs.STAFF_MALE_SINGLE_NAMES = {
    "晨", "凯", "磊", "洋", "峰", "涛", "宇", "杰", "鹏", "川",
    "然", "博", "远", "铭", "瑞", "哲", "恒", "毅", "旭", "朗",
    "航", "帆", "林", "泽", "霖", "阳", "辉", "俊", "卓", "谦",
    "诚", "岳", "东", "森", "岩", "越", "杭", "硕",
    "峻", "泰", "楷", "廷", "皓", "洲", "江", "奕", "弘", "风",
}

Catalogs.STAFF_FEMALE_NAMES = {
    "晓静", "晓琳", "晓妍", "雪琳", "雪婷", "雪晴", "露妍", "晨琳", "晨静", "晨妍",
    "倩婷", "倩雪", "宁雪", "宁静", "韵婷", "岚晴", "冰妍", "如雪", "如霜", "晓蕾",
    "晓雨", "雨晨", "雨婷", "晴岚", "晴雪", "蕾静", "欢妍", "薇婷", "雪珂", "妍晨",
    "静岚", "云岚", "婉婷", "婉宁", "雅宁", "静秋", "佳宁", "佳音", "书宁", "曼宁",
    "曼青", "若云", "云舒", "晴川", "晚晴", "露白", "青岚", "晓棠", "晓珊", "雪珊",
    "雨珊", "晨露", "秋露", "书雅", "宁雅", "岚宁", "韵雅", "晨蕾", "如月", "静雪",
    "晓雪", "晓露", "晓晴", "晓岚", "雪蕾", "雪露", "雪岚", "琳珊", "晴蕾", "蕾婷",
    "欢晨", "倩岚", "晨雪", "薇岚", "然岚", "韵雪", "珂宁", "冰岚", "舒岚", "婉雪",
    "雅岚", "佳岚", "曼岚", "若雪", "若晴", "云雪", "云晴", "雨岚", "书岚", "秋岚",
    "棠雪", "珊岚", "霜岚", "虹雪", "菡宁", "茗岚", "蓉雪", "芸宁", "溪岚", "雪茵",
    "茵宁", "晓芸", "晓菡", "晓蓉", "晓茵", "晓茗", "晓溪", "雨茵", "雨芸", "雨菡",
    "雨蓉", "雨茗", "若茵", "若芸", "若菡", "若茗", "静茵", "静芸", "静菡", "静茗",
}

-- 中式单字名池（女）：按 45% 概率与双字名混合抽取（见 Schema.CreateStaff）
Catalogs.STAFF_FEMALE_SINGLE_NAMES = {
    "静", "雪", "琳", "婷", "妍", "露", "晴", "蕾", "欢", "倩",
    "晨", "薇", "宁", "然", "韵", "岚", "珂", "冰", "如", "青",
    "茵", "芸", "菡", "茗", "蓉", "溪", "虹", "霜", "棠", "月",
    "佳", "曼", "舒", "秋", "杉",
    "婉", "枫", "茜", "璐", "颖", "慧", "珊",
}

-- 韩式名字池：约 15% 的员工会使用韩式姓名（金智秀 / 朴敏浩），其余走上面的中式自然名
Catalogs.STAFF_KOREAN_LAST_NAMES = {
    "金", "朴", "崔", "姜", "尹", "韩", "郑", "全", "裴", "辛", "权", "申",
}

Catalogs.STAFF_KOREAN_MALE_NAMES = {
    "敏浩", "俊昊", "志勋", "正勋", "东勋", "泰贤", "成俊", "世贤", "亨俊", "民宇",
    "贤宇", "俊浩", "东健", "载勋", "承勋", "善宇", "基范", "钟勋", "相勋", "振宇",
    "世勋", "振浩", "尚宇", "镇宇", "在贤", "东民", "成民", "荣浩", "泰宇", "承俊",
}

Catalogs.STAFF_KOREAN_FEMALE_NAMES = {
    "秀妍", "智秀", "恩珠", "秀晶", "智妍", "恩惠", "美妍", "智恩", "娜恩", "秀雅",
    "允珍", "恩静", "智贤", "世妍", "多英", "敏京", "慧娜", "智敏", "瑞妍", "智友",
    "恩智", "秀彬", "贤珠", "允真", "恩英", "智英", "美娜", "昭妍", "秀仁", "慧珍",
}

Catalogs.SONG_TITLES = {
    "晨光练习曲", "方块心跳", "霓虹回信", "柠檬汽水", "银河通告", "舞台回声",
    "粉红日程", "夜班星光", "热搜预备", "应援色卡", "首周热度", "安可余温",
}

-- 一位不再由固定分数线判定：打歌节目榜单第一即一位（见 PromotionService.SettleShow）

-- 综艺/电台曝光量里程碑：每场结算按「(分数+难度×3)×系数×节目粉丝系数」得出收视/收听人次，
-- 各节目按生涯累计分档（对应 YouTube 播放量认证/综艺收视率/电台收听量）
Catalogs.EXPOSURE = {
    viewerCoef = 600,   -- 综艺每场收视系数
    listenerCoef = 600, -- 电台每场收听系数
    tiers = {
        { id = "gold", label = "金色", threshold = 100000 },
        { id = "platinum", label = "铂金", threshold = 500000 },
        { id = "diamond", label = "钻石", threshold = 1000000 },
    },
}

-- 经济克制（M6）：避免一公开暴富
Catalogs.ECONOMY = {
    salesBase = 6.5,           -- 原 18
    salesQualityCoef = 0.08,   -- 原 0.15
    priceUnit = 7,             -- 原 12
    salesFanCoef = 0.18,       -- 原 0.35
    stageFansCoef = 2.8,       -- 原 6
    stageFansPct = 0.005,      -- 打歌按当前公司粉丝的 0.5% 加粉（高体量阶段保持体量感）
    personalStageCoef = 0.85,  -- 原 1.8
    numberOneBonus = 0.2,
}

-- 个人粉构成：个人粉 = 路人粉 + 死忠粉。
-- 路人粉：拉动音源与趋势增长；死忠粉：拉动专辑销量。
-- 各加粉来源的 路人/死忠 拆分比例（路人是大基数，死忠是购买力）。
Catalogs.FAN_SPLIT = {
    stage = { casual = 0.60, loyal = 0.40 },    -- 舞台吸路人也吸粉圈
    sales = { casual = 0.40, loyal = 0.60 },    -- 买专辑的偏死忠
    activity = { casual = 0.70, loyal = 0.30 }, -- 日常活动带路人
    trend = { casual = 0.80, loyal = 0.20 },    -- 热搜带路人为主
    initial = { casual = 0.70, loyal = 0.30 },  -- 开局新粉默认构成
}

-- 路人/死忠的加成强度：
--   casualStreamCoef：每 X 路人粉让音源日播放 +100%
--   loyalSalesCoef ：每 X 死忠粉让专辑销量 +100%
--   trendCasualCoef：每 X 路人粉让热搜热度 +100%
Catalogs.FAN_POWER = {
    casualStreamCoef = 12000,
    loyalSalesCoef = 8000,
    trendCasualCoef = 15000,
}

-- 粉丝增长：对数缩放 —— 体量越大单次吸粉越多（巨星感），但增长率递减，不会指数膨胀。
--   比例加粉绝对值 = 系数 × scaleBase × ln(1 + 当前粉丝 / scaleBase)
--   粉丝 << base：≈ 系数 × 粉丝（近似百分比，早期涨得快）；
--   粉丝 >> base：随 ln 缓慢增长（如 base=50万 时，100万→250万→1000万 的加粉为 1→1.7→2.9 倍），
--   配合每日衰减形成自然平衡点（高活跃玩家约稳定在数百万体量）。
--   decayPerDay —— 粉丝每日自然衰减（热度消退）：0.5%/天 ≈ 138 天减半；
--                 长期不运营的玩家粉丝会缓慢流失，逼活跃。
Catalogs.FAN_GROWTH = {
    scaleBase = 500000,
    decayPerDay = 0.005,
}

-- 黑粉：不喜欢该偶像的人数。做出不适行为 / 触发不利事件 / 上坏趋势会累积。
-- 黑粉越多 → 组合粉丝增长率越低（1/(1+h/200)，200 黑粉减半）；销量略降（最多 -20%）。
Catalogs.HATER = {
    gainBadTrend = 15,       -- 坏个人趋势（翻车）累积黑粉
    gainBadGroupTrend = 10,  -- 组合坏趋势每位成员累积
    gainFlop = 6,            -- 舞台翻车（低分）每位参与者累积
    growthFactorAt = 200,    -- 黑粉 200 → 粉丝增长 ×0.5
    salesPenaltyMax = 0.2,   -- 销量最多降 20%
    salesPenaltyAt = 4000,   -- 黑粉 4000 → 销量 -20%
    decayPerDay = 0.98,      -- 每日自然衰减系数（×0.98/天，约 34 天减半）
}

-- 粉丝评论池（按内部曲类/结果，公开后可见；禁止展示曲类名）
Catalogs.COMMENTS = {
    earworm = {
        "副歌一出来就循环了！",
        "记忆点太强，通勤单曲循环。",
        "这旋律黏人，舞室都在放。",
    },
    slowburn = {
        "越听越有味道，后劲很足。",
        "旋律慢慢铺开，越听越上头。",
        "适合夜听，细节很多。",
    },
    lyricLead = {
        "词写得太准了，评论区都在对号入座。",
        "这歌词 interlude 都能当文案发。",
        "故事线比编曲先抓住人。",
    },
    arrangeLead = {
        "编曲层次慢慢铺开，很高级。",
        "混音和音色选择太会了。",
        "听的是制作，不是只听副歌。",
    },
    danceHook = {
        "这段编舞位记忆点太狠。",
        "鼓点和卡点一出来就想跟。",
        "舞台一响，副歌钩子就钉死了。",
    },
    tearjerker = {
        "词曲一起砸过来，直播间都在哭。",
        "高音收得漂亮，安可必哭场。",
        "这感情线太准，夜听杀伤力很大。",
    },
    summerBop = {
        "夏天单曲预定，旋律和钩子都亮。",
        "副歌一出就想去海边循环。",
        "又甜又上头，通勤必放。",
    },
    nicheArt = {
        "词和编曲都偏实验，小众但真的好。",
        "不是爆款路径，是品味路径。",
        "记忆点不抢，细节党会爱。",
    },
    balanced = {
        "完成度很高，四维都站得住。",
        "概念统一，造型也搭。",
        "首周表现值得期待。",
    },
    polar = {
        "完成度有点两极，有人狂爱有人过门。",
        "听感很分裂，圈里吵起来了。",
        "概念大胆，但整体还没收住。",
    },
    filler = {
        "还在发酵，多通告会更好。",
        "概念喜欢，希望下一首再冲。",
        "先当专辑厚度，主打再等下一发。",
    },
    solid = {
        "完成度稳，团体感很强。",
        "中上水准，听完会回味一点。",
        "不爆但耐听，专辑位很合适。",
    },
    number_one = {
        "一位实至名归！",
        "舞台分爆了，当之无愧。",
        "打歌一位！全员高光。",
    },
    sales_hot = {
        "销量爬得好快，实体也在补。",
        "预售就卷起来了。",
        "粉丝应援很猛，销量稳。",
    },
    soft = {
        "还在发酵，多通告会更好。",
        "概念喜欢，希望多露脸。",
        "下一周再冲一把。",
    },
}

-- 内部曲类对销量/舞台的倍率（玩家不可见）
Catalogs.SONG_CLASS_EFFECTS = {
    earworm = { sales = 1.16, stage = 1.04 },
    slowburn = { sales = 0.94, stage = 1.06 },
    lyricLead = { sales = 1.02, stage = 1.08 },
    arrangeLead = { sales = 1.04, stage = 1.02 },
    danceHook = { sales = 1.08, stage = 1.14 },
    tearjerker = { sales = 1.05, stage = 1.10 },
    summerBop = { sales = 1.14, stage = 1.06 },
    nicheArt = { sales = 0.88, stage = 1.00 },
    balanced = { sales = 1.08, stage = 1.06 },
    polar = { sales = 0.82, stage = 0.92 },
    filler = { sales = 0.78, stage = 0.90 },
    solid = { sales = 1.00, stage = 1.00 },
}

local function TagListByAxis(axis)
    if axis == "genre" then return Catalogs.GENRE_TAGS end
    if axis == "theme" then return Catalogs.THEME_TAGS end
    if axis == "texture" then return Catalogs.TEXTURE_TAGS end
    if axis == "mood" then return Catalogs.MOOD_TAGS end
    return nil
end

function Catalogs.TagPool(axis)
    return TagListByAxis(axis)
end

function Catalogs.FindTagDef(axis, id)
    local list = TagListByAxis(axis)
    if not list or not id then return nil end
    for _, tag in ipairs(list) do
        if tag.id == id then return tag end
    end
    return nil
end

local function ListHas(list, id)
    if not list or not id then return false end
    for _, item in ipairs(list) do
        if item == id then return true end
    end
    return false
end

Catalogs.DIM_KEYS = { "melody", "lyric", "arrange", "hook" }

-- 做曲四层，无固定底数。中档班底 + 成方曲大约：
-- 班底 40% / 词条形状 15% / 涌现 30% / 制作档位 15%。
Catalogs.SONG_SCORE = {
    tagMul = 1.5,
    recipeMul = 4.0,
    recipeLead = 0.90,
    recipeSecond = 0.25,
    staffMul = 0.40,
    tierPerLevel = 4.5,
}

local function EmptyDims()
    return { melody = 0, lyric = 0, arrange = 0, hook = 0 }
end

local function AddDims(dst, src, mul)
    mul = mul or 1
    if type(src) ~= "table" then return dst end
    for _, key in ipairs(Catalogs.DIM_KEYS) do
        dst[key] = (dst[key] or 0) + (tonumber(src[key]) or 0) * mul
    end
    return dst
end

local function ClampRound(value)
    value = math.floor((tonumber(value) or 0) + 0.5)
    if value < 1 then return 1 end
    if value > 99 then return 99 end
    return value
end

local function RankedDimKeys(weights)
    local keys = { "melody", "lyric", "arrange", "hook" }
    table.sort(keys, function(a, b)
        local wa, wb = tonumber(weights[a]) or 0, tonumber(weights[b]) or 0
        if wa == wb then return a < b end
        return wa > wb
    end)
    return keys
end

--- 单条词条的维向。稀有只在已有正维向上微增，不另开一条更强路线。
function Catalogs.TagDimBias(tag)
    local out = EmptyDims()
    if type(tag) ~= "table" then return out end
    AddDims(out, tag.dims)
    if tag.rarity == "rare" then
        local ranked = RankedDimKeys(out)
        local added = 0
        for _, key in ipairs(ranked) do
            if (out[key] or 0) > 0 then
                out[key] = out[key] + 1
                added = added + 1
                if added >= 2 then break end
            end
        end
    end
    return out
end

function Catalogs.AxesDimBias(genreId, themeId, moodId, textureId)
    local out = EmptyDims()
    AddDims(out, Catalogs.TagDimBias(Catalogs.FindTagDef("genre", genreId)))
    AddDims(out, Catalogs.TagDimBias(Catalogs.FindTagDef("theme", themeId)))
    AddDims(out, Catalogs.TagDimBias(Catalogs.FindTagDef("mood", moodId)))
    AddDims(out, Catalogs.TagDimBias(Catalogs.FindTagDef("texture", textureId)))
    return out
end

--- 配方按当前四轴维向放大，而不是给每条词条排高低。
function Catalogs.RecipeDimBonus(recipe, tagBias)
    local out = EmptyDims()
    if type(recipe) ~= "table" then return out end
    local bonus = tonumber(recipe.bonus) or 0
    if bonus <= 0 then return out end
    local cfg = Catalogs.SONG_SCORE
    local weights = tagBias or EmptyDims()
    local sum = 0
    for _, key in ipairs(Catalogs.DIM_KEYS) do
        sum = sum + math.max(0, tonumber(weights[key]) or 0)
    end
    if sum <= 0 then
        out.hook = bonus * (cfg.recipeMul or 1.75)
        return out
    end
    for _, key in ipairs(Catalogs.DIM_KEYS) do
        out[key] = bonus * (cfg.recipeMul or 1.75) * (math.max(0, tonumber(weights[key]) or 0) / sum)
    end
    local ranked = RankedDimKeys(weights)
    out[ranked[1]] = (out[ranked[1]] or 0) + bonus * (cfg.recipeLead or 0.40)
    if ranked[2] then
        out[ranked[2]] = (out[ranked[2]] or 0) + bonus * (cfg.recipeSecond or 0.15)
    end
    return out
end

--- 匹配四轴涌现。多条命中时取 bonus 最高；同 bonus 取先声明的。
function Catalogs.MatchEmergence(genreId, themeId, moodId, textureId)
    local best = nil
    for _, recipe in ipairs(Catalogs.EMERGENCE_RECIPES or {}) do
        if ListHas(recipe.genres, genreId)
            and ListHas(recipe.themes, themeId)
            and ListHas(recipe.moods, moodId)
            and (not recipe.textures or ListHas(recipe.textures, textureId))
        then
            if not best or (recipe.bonus or 0) > (best.bonus or 0) then
                best = recipe
            end
        end
    end
    if not best then return nil end
    local tagBias = Catalogs.AxesDimBias(genreId, themeId, moodId, textureId)
    return {
        name = best.name,
        bonus = best.bonus or 0,
        dims = Catalogs.RecipeDimBonus(best, tagBias),
    }
end

--- 成曲四维：班底 + 词条形状 + 涌现 + 档位，无固定底数。
function Catalogs.ScoreSongDims(opts)
    opts = opts or {}
    local cfg = Catalogs.SONG_SCORE
    local tagBias = Catalogs.AxesDimBias(opts.genreId, opts.themeId, opts.moodId, opts.textureId)
    local emergence = Catalogs.MatchEmergence(opts.genreId, opts.themeId, opts.moodId, opts.textureId)
    local recipeDims = (emergence and emergence.dims) or EmptyDims()
    local staff = opts.staff or {}
    local tierPoints = (tonumber(opts.tier) or 2) * (cfg.tierPerLevel or 2.5)
    local randomFn = opts.random
    local dims = EmptyDims()
    local parts = {
        staff = EmptyDims(),
        tags = EmptyDims(),
        recipe = EmptyDims(),
        tier = EmptyDims(),
    }
    for _, key in ipairs(Catalogs.DIM_KEYS) do
        local roll = 0
        if randomFn then
            roll = tonumber(randomFn(key)) or 0
        else
            roll = math.random(-2, 2)
        end
        local staffPart = (tonumber(staff[key]) or 0) * (cfg.staffMul or 0.40)
        local tagPart = (tagBias[key] or 0) * (cfg.tagMul or 1.5)
        local recipePart = recipeDims[key] or 0
        parts.staff[key] = staffPart
        parts.tags[key] = tagPart
        parts.recipe[key] = recipePart
        parts.tier[key] = tierPoints
        dims[key] = ClampRound(staffPart + tagPart + recipePart + tierPoints + roll)
    end
    return {
        dims = dims,
        tagBias = tagBias,
        recipeDims = recipeDims,
        emergence = emergence,
        parts = parts,
    }
end

function Catalogs.ClassEffects(internalClass)
    return Catalogs.SONG_CLASS_EFFECTS[internalClass] or Catalogs.SONG_CLASS_EFFECTS.solid
end

function Catalogs.PickComments(internalClass, opts)
    opts = opts or {}
    local pool = {}
    local classPool = Catalogs.COMMENTS[internalClass] or Catalogs.COMMENTS.balanced
    for _, line in ipairs(classPool) do table.insert(pool, line) end
    if opts.numberOne then
        for _, line in ipairs(Catalogs.COMMENTS.number_one) do table.insert(pool, line) end
    end
    if (opts.sales or 0) >= 800 then
        for _, line in ipairs(Catalogs.COMMENTS.sales_hot) do table.insert(pool, line) end
    elseif (opts.sales or 0) < 200 then
        for _, line in ipairs(Catalogs.COMMENTS.soft) do table.insert(pool, line) end
    end
    local result = {}
    local used = {}
    local want = math.min(opts.count or 3, #pool)
    local guard = 0
    while #result < want and guard < 40 do
        guard = guard + 1
        local line = pool[math.random(1, #pool)]
        if not used[line] then
            used[line] = true
            table.insert(result, line)
        end
    end
    return result
end

-- ===== 模拟微博社区（社区页：热搜 + 公司微博 + 网友评论）=====

-- 公司微博发帖模板（{group}/{album} 占位符替换为组合名/专辑名）
Catalogs.WEIBO_POST_TEMPLATES = {
    debut = {
        "「{group}」正式出道！首张专辑《{album}》今日全网上线，感谢每一位等待的粉丝，从今天起一起发光吧。",
        "我们出道啦！「{group}」首张专辑《{album}》正式公开，欢迎来到我们的世界。",
    },
    comeback = {
        "「{group}」携新专辑《{album}》正式回归！这次准备了全新的舞台与曲目，敬请期待。",
        "久等了！「{group}」回归企划公开，《{album}》今日上线，新歌新舞台即刻开启。",
    },
    -- 舞台/综艺/电台节目动态（{show} 节目名 {song} 曲目名）
    show = {
        "「{group}」登上{show}舞台，带来新曲《{song}》的精彩表演，现场气氛火热！",
        "「{group}」今日{show}舞台圆满结束，感谢每一位现场与屏幕前的观众！",
        "「{group}」{show}舞台高清直拍来了，舞台表现力拉满！",
    },
    -- 杂志拍摄动态（{magazine} 杂志名）
    magazine = {
        "「{group}」全新杂志写真公开！登上《{magazine}》，展现不一样的魅力。",
        "「{group}」杂志专访上线《{magazine}》，聊聊舞台背后的故事。",
        "《{magazine}》x「{group}」大片释出，这组造型也太好看了！",
    },
}

-- 虚拟杂志名池（拍杂志后发布微博使用）
Catalogs.MAGAZINE_NAMES = {
    "星光周刊", "偶像志", "潮流画报", "音乐前线", "星尚月刊",
    "新青年娱乐", "元气星球", "大银幕内刊",
}

-- 微博热搜话题模板
Catalogs.WEIBO_HOT_TOPICS = {
    debut = "{group}出道",
    comeback = "{group}回归",
    numberOne = "{group}打歌一位",
    stage_high = "{group}舞台封神",
    stage_low = "{group}舞台争议",
    song_hot = "{song}全网安利",
    sales = "《{album}》销量",
    debut_song = "{song}出道曲",
    magazine = "{group}杂志大片",
}

-- 新世界默认热搜：不关联具体玩家，只用于填充开局热搜榜。
Catalogs.WEIBO_DEFAULT_HOT_TOPICS = {
    {
        text = "霓虹心跳回归舞台",
        heat = 86,
        detail = "虚拟女团「霓虹心跳」携新单曲《夜色心动》回归，首个打歌舞台的编舞片段引发热议。",
    },
    {
        text = "霓虹心跳主打编舞出圈",
        heat = 74,
        detail = "「霓虹心跳」回归舞台中的副歌手势舞被网友争相模仿，相关片段正在快速扩散。",
    },
    {
        text = "蓝调少年新歌首舞台",
        heat = 63,
        detail = "虚拟男团「蓝调少年」带着新歌《凌晨四点》登上晚间舞台，现场氛围成为讨论焦点。",
    },
    {
        text = "霓虹心跳回归造型讨论",
        heat = 57,
        detail = "「霓虹心跳」本次回归采用复古霓虹造型，成员妆造和舞台视觉引发粉丝讨论。",
    },
}


-- 个人趋势（单人热搜）：与偶像个人相关的好/坏热搜。
-- 好趋势在榜期间持续吸粉 + 提振心情；坏趋势持续掉粉 + 打击心情。
Catalogs.WEIBO_PERSON_TRENDS = {
    idol_good = {
        { text = "{name}直拍爆火", detail = "「{name}」的直拍播放量暴涨，全网都在刷。在榜期间持续为 TA 吸粉、提振心情。" },
        { text = "{name}舞台圈粉", detail = "「{name}」凭借舞台表现圈粉无数。在榜期间持续为 TA 吸粉、提振心情。" },
        { text = "{name}唱功获赞", detail = "「{name}」的唱功被乐评人点名表扬。在榜期间持续为 TA 吸粉、提振心情。" },
        { text = "{name}颜值出圈", detail = "「{name}」的饭拍图出圈了，路人都在问是谁。在榜期间持续为 TA 吸粉、提振心情。" },
        { text = "{name}表情管理教科书", detail = "「{name}」的表情管理被粉丝做成教程。在榜期间持续为 TA 吸粉、提振心情。" },
    },
    idol_bad = {
        { text = "{name}舞台失误", detail = "「{name}」的舞台失误被反复讨论。在榜期间持续让 TA 掉粉、影响心情。" },
        { text = "{name}划水争议", detail = "「{name}」被指划水，粉丝和路人都看不下去了。在榜期间持续让 TA 掉粉、影响心情。" },
        { text = "{name}状态不佳", detail = "「{name}」的状态引发粉丝担忧。在榜期间持续让 TA 掉粉、影响心情。" },
        { text = "{name}音准翻车", detail = "「{name}」的高音翻车现场被全网转发。在榜期间持续让 TA 掉粉、影响心情。" },
        { text = "{name}消极怠工", detail = "「{name}」的消极表现被镜头拍到，舆论哗然。在榜期间持续让 TA 掉粉、影响心情。" },
    },
}

-- 网友昵称池（评论区模拟网友身份，真实微博风格：平实日常、简短好记）
Catalogs.WEIBO_NETIZENS = {
    -- 简单小名
    "阿茶", "小七", "糖糖", "柚子", "小满", "七月", "星星", "阿远",
    "小鹿", "团团", "苏苏", "小北", "阿黎", "安安", "粒粒", "绵绵",
    "泡泡", "浅浅", "默默", "叶子", "小宇", "阿泽", "漫漫", "桃桃",
    -- 名字+状态
    "柚子要开心", "小七不熬夜", "阿茶爱喝粥", "星星睡不醒", "团团在追星",
    "小满要暴富", "阿黎在听歌", "小北不下班", "粒粒不吃辣", "绵绵在发呆",
    "苏苏要睡觉", "叶子在看舞台", "小鹿跑得慢", "漫漫在攒钱", "安安睡个好觉",
    -- 英文名
    "Lin", "Momo", "Coco", "Xiaoyu", "Cici", "Ivy", "Mia", "Lemon", "Sugar", "Mochi",
    -- 简短状态/吐槽
    "今天不上班", "明天也要早起", "有点困了", "在睡觉勿扰", "干饭人干饭魂",
    "划水选手", "咸鱼翻身中", "蹲舞台", "在追星勿扰", "路过打call",
}

-- 微博评论区模拟网友反馈池（口语化、真实感强）。
-- 占位符：{member}=成员名 {song}=曲目名 {show}=节目名 {group}=组合名 {album}=专辑名
Catalogs.WEIBO_COMMENTS = {
    -- 粉丝喜欢谁 / 谁人气高
    idol_praise = {
        "{member} 今天也太绝了吧！！",
        "啊啊啊啊 {member} 好帅/好好看",
        "{member} 这波真的圈粉",
        "{member} 状态也太好了",
        "被 {member} 圈粉了 谁懂",
        "{member} 的直拍我看了三遍",
        "{member} 表现力是真的强",
        "路人表示 {member} 确实不错",
        "{member} 唱歌好好听啊",
        "{member} 一出来我直接尖叫",
        "镜头切到 {member} 我就走不动了",
        "{member} 今晚表现满分",
        "{member} 也太亮眼了",
        "{member} 人气是真的高 弹幕全是 TA",
    },
    -- 谁发挥不好 / 不受人喜欢
    idol_critique = {
        "{member} 这场是不是状态不太行",
        "{member} 有点拉胯了",
        "{member} 表现力还是要练练",
        "这波 {member} 确实没接住",
        "{member} 走位是不是慢半拍",
        "{member} 高音有点飘啊",
        "不是黑 但 {member} 这场真的不行",
        "{member} 镜头一多就有点尴尬",
        "{member} 这场有点划水",
        "{member} 表情管理是不是崩了",
        "{member} 这 part 给得太浪费了",
        "{member} 节奏有点跟不上",
        "{member} 这场存在感好低",
    },
    -- 歌曲做得好
    song_praise = {
        "《{song}》循环一整天了",
        "《{song}》好好听！！",
        "《{song}》副歌太上头了",
        "《{song}》是这张专的惊喜",
        "《{song}》真的可以",
        "《{song}》听一遍就记住了",
        "《{song}》编曲也太顶了",
        "《{song}》越听越上头",
        "《{song}》单曲循环中 戒不掉",
        "《{song}》一出来我就知道稳了",
        "《{song}》太好哭了吧",
        "《{song}》的词写得好",
    },
    -- 歌曲中规中矩
    song_neutral = {
        "《{song}》还行吧",
        "《{song}》一般般",
        "《{song}》没太大感觉",
        "《{song}》不难听 但没记忆点",
        "《{song}》就那样",
        "《{song}》可以但没必要",
        "《{song}》听一遍就忘了",
    },
    -- 哪些歌曲做得不好
    song_critique = {
        "《{song}》不行 跳过",
        "《{song}》太普通了",
        "《{song}》这首不太行",
        "《{song}》听完就忘了",
        "《{song}》放专辑里有点凑数",
        "《{song}》副歌一点记忆点都没有",
        "《{song}》这编曲是认真的吗",
        "《{song}》词太空了",
        "《{song}》浪费了这概念",
        "《{song}》我听完直接快进",
    },
    -- 舞台表现好
    stage_praise = {
        "{show} 这场真的炸",
        "{show} 舞台可以反复看",
        "{show} 全场最佳预定",
        "{show} 完成度好高",
        "{show} 舞台也太顶了",
        "{show} 看直播都这么燃",
        "{show} 这场没白等",
        "{show} 舞台运镜都在线",
        "{show} 直接封神",
    },
    -- 在哪个舞台表现不好
    stage_critique = {
        "{show} 这场有点乱",
        "{show} 状态不太对",
        "{show} 这场表现一般",
        "{show} 舞台有点失望",
        "{show} 这场不太行",
        "{show} 走位都乱了",
        "{show} 音准问题有点明显",
        "{show} 这场划水痕迹重",
        "{show} 看完有点沉默",
    },
    -- 一般性评价
    general = {
        "来了来了",
        "蹲到了",
        "好耶",
        "不错不错",
        "支持支持",
        "期待舞台",
        "呜呜呜好好看",
        "这也太好看了吧",
        "前排",
        "占个位置",
        "视频呢 我要看",
        "看完点个赞再走",
        "这波可以",
        "真的假的",
        "火钳刘明",
        "啊啊啊终于等到",
        "存图了",
        "等了好久",
        "来了来了来了",
        "先赞再看",
    },
}

-- ===== 公司等级（1~30）与评级（金/银/铜）=====

Catalogs.COMPANY_MAX_LEVEL = 30

--- 公司 Lv.N → N+1 所需经验。前期快、后期慢（累计到 30 级约 3.2 万经验）。
function Catalogs.CompanyExpToNext(level)
    level = math.max(1, math.min(tonumber(level) or 1, Catalogs.COMPANY_MAX_LEVEL))
    if level >= Catalogs.COMPANY_MAX_LEVEL then return 0 end
    local k = level - 1
    return math.floor(80 + 45 * k + 1.5 * k * k)
end

-- 公司经验来源：做活动（结算时获得）
Catalogs.COMPANY_EXP_SOURCES = {
    activity_teaser = 60,
    activity_magazine = 50,
    activity_social = 25,
    activity_fansign = 70,
    show_settle = 25,
    release_ended = 150,
}

function Catalogs.ActivityCompanyExp(activityId)
    return Catalogs.COMPANY_EXP_SOURCES["activity_" .. tostring(activityId)] or 30
end

-- 评级定义：每周按 16 家竞争池排名，前 10 名获奖牌（金 1-3 / 银 4-6 / 铜 7-10），其余无奖牌
Catalogs.COMPANY_RATINGS = {
    gold = {
        id = "gold", label = "金牌公司", short = "金",
        desc = "本周表现领跑竞争池，解锁专属企划（开发中）",
        color = { 255, 204, 92, 255 }, colorDark = { 196, 138, 36, 255 },
    },
    silver = {
        id = "silver", label = "银牌公司", short = "银",
        desc = "本周表现稳健，接近头部",
        color = { 198, 212, 228, 255 }, colorDark = { 132, 148, 168, 255 },
    },
    bronze = {
        id = "bronze", label = "铜牌公司", short = "铜",
        desc = "本周表现进入前 10，仍需加油",
        color = { 216, 156, 114, 255 }, colorDark = { 162, 108, 74, 255 },
    },
    none = {
        id = "none", label = "未上榜", short = "-",
        desc = "本周未进入前 10，暂无奖牌",
        color = { 190, 180, 190, 255 }, colorDark = { 150, 140, 155, 255 },
    },
}

function Catalogs.RatingDef(id)
    return Catalogs.COMPANY_RATINGS[id] or Catalogs.COMPANY_RATINGS.none
end

function Catalogs.RatingLabel(id)
    return Catalogs.RatingDef(id).label
end

-- 评级结算的最低评分保底：低于它即使排名前 10 也按无奖牌计
Catalogs.COMPANY_RATING_MIN_SCORE = 900

-- 每周获奖牌名额：金 3 / 银 3 / 铜 4，其余无奖牌
Catalogs.COMPANY_RATING_BADGES = {
    { rankFrom = 1, rankTo = 3, rating = "gold" },
    { rankFrom = 4, rankTo = 6, rating = "silver" },
    { rankFrom = 7, rankTo = 10, rating = "bronze" },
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
    return math.min(10, 2 + math.floor((level - 1) / 2))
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

-- ===== 房间装修系统 =====
-- 三类装饰层：backdrop=背景上的物品 / wall=墙面上的物品 / floor=贴墙落地的物品
-- 房间装修四大可布局区域：
--   1. wallpaper  墙纸（铺满墙面，替换式，一次一种）
--   2. floor      地面（铺满地板，替换式，一次一种）
--   3. wall       墙面摆设（墙上自由摆放，互相不重叠）
--   4. floor_item 地面摆设（地板靠墙带内自由摆放，互相不重叠）
-- 墙与地面区域之间互不检测重叠。
Catalogs.DECOR_ZONES = {
    { id = "wallpaper", label = "墙纸" },
    { id = "floor", label = "地面" },
    { id = "wall", label = "墙面摆设" },
    { id = "floor_item", label = "地面摆设" },
}

Catalogs.DECOR_ZONE_LABEL = {
    wallpaper = "墙纸",
    floor = "地面",
    wall = "墙面摆设",
    floor_item = "地面摆设",
}

-- 自由摆放物品的默认尺寸（相对屏幕宽的比例），墙纸/地面为整面铺贴不参与。
function Catalogs.DecorZone(id)
    for _, zone in ipairs(Catalogs.DECOR_ZONES) do
        if zone.id == id then return zone end
    end
    return nil
end

function Catalogs.DecorZones()
    return Catalogs.DECOR_ZONES
end

-- 装饰物品目录：asset 对应 assets/image/decor/<id>.png；aspect=宽/高。
-- zone 决定物品归属区域（见上方四类）；wall/floor_item 用 size（相对屏宽）自由摆放。
-- bonus.kind：train=练习室训练 / teach=教学室教学 / recover=休息室恢复 /
-- quality=制作室录音品质 / inspiration=办公室灵感；每件装饰仅可在 roomFit 对应房间购买和布置。
Catalogs.DECOR_ITEMS = {
    -- 墙纸：铺满墙面，替换式
    { id = "wallpaper_night", label = "星夜墙纸", zone = "wallpaper", roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 700 },
    { id = "wallpaper_pink", label = "樱花墙纸", zone = "wallpaper", roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 700 },
    { id = "wallpaper_wood", label = "木纹墙纸", zone = "wallpaper", roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 800 },
    { id = "wallpaper_neon", label = "霓虹墙纸", zone = "wallpaper", roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 800 },
    { id = "wallpaper_chalk", label = "粉笔课堂墙纸", zone = "wallpaper", roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 700 },
    { id = "wallpaper_office_grid", label = "企划网格墙纸", zone = "wallpaper", roomFit = "office", bonus = { kind = "inspiration", rate = 0.7 }, price = 900 },
    { id = "wallpaper_practice_stripe", label = "节拍条纹墙纸", zone = "wallpaper", roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 900 },
    { id = "wallpaper_studio_wave", label = "声波暗纹墙纸", zone = "wallpaper", roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 950 },
    { id = "wallpaper_classroom_note", label = "课程便签墙纸", zone = "wallpaper", roomFit = "classroom", bonus = { kind = "teach", pct = 0.06 }, price = 850 },
    { id = "wallpaper_lounge_cloud", label = "云朵午后墙纸", zone = "wallpaper", roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 900 },
    -- 地面：铺满地板，替换式
    { id = "floor_wood", label = "木地板", zone = "floor", roomFit = "office", bonus = { kind = "inspiration", rate = 0.5 }, price = 800 },
    { id = "floor_stage", label = "舞台地胶", zone = "floor", roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 800 },
    { id = "floor_marble", label = "大理石地砖", zone = "floor", roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 900 },
    { id = "floor_carpet", label = "粉灰地毯", zone = "floor", roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 800 },
    { id = "floor_checker", label = "方格地砖", zone = "floor", roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 750 },
    { id = "floor_office_tile", label = "企划拼色地砖", zone = "floor", roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 900 },
    { id = "floor_practice_marks", label = "走位标记地胶", zone = "floor", roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 900 },
    { id = "floor_studio_cable", label = "线路导轨地面", zone = "floor", roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 950 },
    { id = "floor_classroom_blocks", label = "课程色块地砖", zone = "floor", roomFit = "classroom", bonus = { kind = "teach", pct = 0.06 }, price = 850 },
    { id = "floor_lounge_rug", label = "午后拼布地毯", zone = "floor", roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 900 },
    -- 墙面摆设：墙上自由摆放
    { id = "poster_lumen", label = "LUMEN 海报", zone = "wall", size = 0.24, aspect = 0.80, roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 800 },
    { id = "board_cork", label = "公告软木板", zone = "wall", size = 0.21, aspect = 1.36, roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 500 },
    { id = "cube_headphones", label = "监听耳机格", zone = "wall", size = 0.12, aspect = 0.92, roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 600 },
    { id = "cube_keyboard", label = "合成器格", zone = "wall", size = 0.14, aspect = 1.39, roomFit = "studio", bonus = { kind = "quality", pct = 0.04 }, price = 500 },
    { id = "cube_music", label = "音符格", zone = "wall", size = 0.12, aspect = 0.98, roomFit = "practice", bonus = { kind = "train", pct = 0.04 }, price = 500 },
    { id = "cube_trophy", label = "奖杯格", zone = "wall", size = 0.12, aspect = 1.26, roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 550 },
    { id = "cube_score", label = "乐谱格", zone = "wall", size = 0.12, aspect = 0.97, roomFit = "classroom", bonus = { kind = "teach", pct = 0.04 }, price = 450 },
    { id = "cube_camera", label = "相机格", zone = "wall", size = 0.11, aspect = 0.95, roomFit = "studio", bonus = { kind = "quality", pct = 0.04 }, price = 500 },
    { id = "cube_micstand", label = "麦克风架格", zone = "wall", size = 0.11, aspect = 1.12, roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 500 },
    { id = "cube_camcorder", label = "摄像机格", zone = "wall", size = 0.13, aspect = 1.31, roomFit = "studio", bonus = { kind = "quality", pct = 0.04 }, price = 500 },
    { id = "cube_lightstick", label = "应援灯展示格", zone = "wall", size = 0.12, aspect = 0.95, roomFit = "practice", bonus = { kind = "train", pct = 0.04 }, price = 550 },
    { id = "cube_album", label = "签名专辑陈列格", zone = "wall", size = 0.12, aspect = 1.00, roomFit = "studio", bonus = { kind = "quality", pct = 0.04 }, price = 600 },
    { id = "board_comeback", label = "回归行程板", zone = "wall", size = 0.24, aspect = 1.42, roomFit = "office", bonus = { kind = "inspiration", rate = 0.7 }, price = 700 },
    { id = "gold_record", label = "金唱片荣誉墙饰", zone = "wall", size = 0.15, aspect = 1.00, roomFit = "office", bonus = { kind = "inspiration", rate = 0.7 }, price = 850 },
    { id = "mirror_practice", label = "舞蹈练习镜", zone = "wall", size = 0.29, aspect = 0.68, roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 900 },
    { id = "poster_campaign_grid", label = "回归视觉海报墙", zone = "wall", size = 0.28, aspect = 1.38, roomFit = "office", bonus = { kind = "inspiration", rate = 0.7 }, price = 750 },
    { id = "wall_award_ribbons", label = "奖项缎带墙饰", zone = "wall", size = 0.25, aspect = 1.55, roomFit = "office", bonus = { kind = "inspiration", rate = 0.6 }, price = 680 },
    { id = "poster_choreo_blocks", label = "编舞分镜海报", zone = "wall", size = 0.24, aspect = 0.78, roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 880 },
    { id = "wall_stage_countdown", label = "舞台倒计时牌", zone = "wall", size = 0.18, aspect = 1.95, roomFit = "practice", bonus = { kind = "train", pct = 0.04 }, price = 580 },
    { id = "art_waveform_triptych", label = "波形三联画", zone = "wall", size = 0.23, aspect = 2.35, roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 720 },
    { id = "wall_acoustic_tiles", label = "吸音模块拼贴墙饰", zone = "wall", size = 0.24, aspect = 1.72, roomFit = "studio", bonus = { kind = "quality", pct = 0.06 }, price = 900 },
    { id = "poster_skill_constellation", label = "能力徽章组", zone = "wall", size = 0.20, aspect = 1.32, roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 620 },
    { id = "art_sunroom_window", label = "晨光窗景插画", zone = "wall", size = 0.23, aspect = 0.86, roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 850 },
    { id = "wall_release_timeline", label = "回归节点时间轴", zone = "wall", size = 0.31, aspect = 2.10, roomFit = "office", bonus = { kind = "inspiration", rate = 0.8 }, price = 820 },
    { id = "wall_move_arrow_grid", label = "走位箭头贴纸", zone = "wall", size = 0.24, aspect = 1.65, roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 720 },
    { id = "wall_patch_cable_routes", label = "模块跳线贴图", zone = "wall", size = 0.23, aspect = 1.70, roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 780 },
    { id = "wall_curriculum_tiles", label = "课程模块磁贴", zone = "wall", size = 0.22, aspect = 1.48, roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 690 },
    { id = "wall_mood_photo_strip", label = "心情照片贴条", zone = "wall", size = 0.23, aspect = 1.82, roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 740 },
    { id = "wall_org_flow", label = "团队协作流程贴", zone = "wall", size = 0.25, aspect = 2.05, roomFit = "office", bonus = { kind = "inspiration", rate = 0.8 }, price = 840 },
    { id = "wall_gesture_sequence", label = "手势编舞序列贴", zone = "wall", size = 0.23, aspect = 1.72, roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 720 },
    { id = "wall_eq_knob_stickers", label = "均衡旋钮贴纸组", zone = "wall", size = 0.24, aspect = 1.80, roomFit = "studio", bonus = { kind = "quality", pct = 0.05 }, price = 760 },
    { id = "wall_story_arc", label = "歌词故事弧线贴", zone = "wall", size = 0.24, aspect = 1.95, roomFit = "classroom", bonus = { kind = "teach", pct = 0.05 }, price = 730 },
    { id = "wall_cloud_mobile", label = "窗边枝叶墙饰", zone = "wall", size = 0.22, aspect = 1.42, roomFit = "lounge", bonus = { kind = "recover", pct = 0.05 }, price = 690 },
    { id = "mic_hand", label = "手持麦克风", zone = "wall", size = 0.07, aspect = 0.45, roomFit = "practice", bonus = { kind = "train", pct = 0.03 }, price = 300 },
    -- 地面摆设：地板靠墙带内自由摆放
    { id = "floor_set", label = "音响控制台", zone = "floor_item", size = 0.20, aspect = 1.07, roomFit = "office", bonus = { kind = "inspiration", rate = 0.8 }, price = 900 },
    { id = "floor_plant", label = "观叶绿植", zone = "floor_item", size = 0.16, aspect = 0.81, roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 700 },
    { id = "floor_speakers", label = "双层监听音箱柜", zone = "floor_item", size = 0.19, aspect = 1.20, roomFit = "studio", bonus = { kind = "quality", pct = 0.07 }, price = 1050 },
    { id = "floor_refresh", label = "练习室水吧推车", zone = "floor_item", size = 0.16, aspect = 1.15, roomFit = "practice", bonus = { kind = "train", pct = 0.05 }, price = 750 },
    { id = "floor_sofa", label = "粉色懒人沙发", zone = "floor_item", size = 0.25, aspect = 1.35, roomFit = "lounge", bonus = { kind = "recover", pct = 0.08 }, price = 1100 },
    { id = "floor_songcart", label = "创作灵感推车", zone = "floor_item", size = 0.18, aspect = 1.10, roomFit = "office", bonus = { kind = "inspiration", rate = 0.9 }, price = 950 },
    { id = "floor_scorestand", label = "课堂和声谱架", zone = "floor_item", size = 0.13, aspect = 0.65, roomFit = "classroom", bonus = { kind = "teach", pct = 0.06 }, price = 800 },
    { id = "floor_planning_desk", label = "企划作战桌", zone = "floor_item", size = 0.24, aspect = 1.48, roomFit = "office", bonus = { kind = "inspiration", rate = 0.9 }, price = 1080 },
    { id = "floor_ballet_barre", label = "双杆把杆", zone = "floor_item", size = 0.29, aspect = 2.45, roomFit = "practice", bonus = { kind = "train", pct = 0.06 }, price = 950 },
    { id = "floor_mix_console", label = "多轨混音台", zone = "floor_item", size = 0.27, aspect = 1.62, roomFit = "studio", bonus = { kind = "quality", pct = 0.08 }, price = 1220 },
    { id = "floor_vocal_booth", label = "人声隔音舱", zone = "floor_item", size = 0.21, aspect = 0.82, roomFit = "studio", bonus = { kind = "quality", pct = 0.07 }, price = 1100 },
    { id = "floor_workshop_table", label = "小组教学工作台", zone = "floor_item", size = 0.26, aspect = 1.36, roomFit = "classroom", bonus = { kind = "teach", pct = 0.07 }, price = 1020 },
    { id = "floor_reading_nook", label = "软垫阅读角", zone = "floor_item", size = 0.25, aspect = 1.18, roomFit = "lounge", bonus = { kind = "recover", pct = 0.08 }, price = 1160 },
    { id = "floor_snack_shelf", label = "茶点零食架", zone = "floor_item", size = 0.19, aspect = 0.94, roomFit = "lounge", bonus = { kind = "recover", pct = 0.06 }, price = 880 },
    { id = "floor_briefing_stand", label = "立式简报屏", zone = "floor_item", size = 0.18, aspect = 0.92, roomFit = "office", bonus = { kind = "inspiration", rate = 1.0 }, price = 1050 },
    { id = "floor_rhythm_step_mat", label = "节拍脚位垫", zone = "floor_item", size = 0.28, aspect = 1.55, roomFit = "practice", bonus = { kind = "train", pct = 0.07 }, price = 1080 },
    { id = "floor_synth_rack", label = "模块合成器机架", zone = "floor_item", size = 0.25, aspect = 1.28, roomFit = "studio", bonus = { kind = "quality", pct = 0.08 }, price = 1240 },
    { id = "floor_demo_podium", label = "示范讲台", zone = "floor_item", size = 0.21, aspect = 1.08, roomFit = "classroom", bonus = { kind = "teach", pct = 0.07 }, price = 1020 },
    { id = "floor_tea_corner", label = "暖饮茶几角", zone = "floor_item", size = 0.24, aspect = 1.20, roomFit = "lounge", bonus = { kind = "recover", pct = 0.08 }, price = 1150 },
    { id = "floor_call_station", label = "电话会议工作站", zone = "floor_item", size = 0.24, aspect = 1.34, roomFit = "office", bonus = { kind = "inspiration", rate = 1.0 }, price = 1120 },
    { id = "floor_tumble_mat_stack", label = "翻滚垫收纳组", zone = "floor_item", size = 0.27, aspect = 1.72, roomFit = "practice", bonus = { kind = "train", pct = 0.07 }, price = 1080 },
    { id = "floor_turntable_desk", label = "黑胶监听桌", zone = "floor_item", size = 0.23, aspect = 1.30, roomFit = "studio", bonus = { kind = "quality", pct = 0.07 }, price = 1100 },
    { id = "floor_tablet_tower", label = "平板充电塔", zone = "floor_item", size = 0.19, aspect = 0.74, roomFit = "classroom", bonus = { kind = "teach", pct = 0.07 }, price = 960 },
    { id = "floor_game_console_corner", label = "双人游戏机角", zone = "floor_item", size = 0.24, aspect = 1.38, roomFit = "lounge", bonus = { kind = "recover", pct = 0.08 }, price = 1160 },
}

function Catalogs.DecorItem(id)
    for _, item in ipairs(Catalogs.DECOR_ITEMS) do
        if item.id == id then return item end
    end
    return nil
end

function Catalogs.DecorItemsByZone(zone, roomId)
    local roomFit = roomId
    if type(roomId) == "string" and roomId:find("^practice_") then roomFit = "practice" end
    if type(roomId) == "string" and roomId:find("^lounge_") then roomFit = "lounge" end
    local list = {}
    for _, item in ipairs(Catalogs.DECOR_ITEMS) do
        if item.zone == zone and (not roomFit or item.roomFit == roomFit) then
            table.insert(list, item)
        end
    end
    return list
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
