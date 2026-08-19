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

Catalogs.TRAITS = {
    stage_monster = { id = "stage_monster", label = "舞台怪物", rare = true },
    fragile = { id = "fragile", label = "弱不禁风", rare = false },
    everyman = { id = "everyman", label = "路人缘", rare = false },
    diehard = { id = "diehard", label = "死忠磁铁", rare = true },
}

-- 性格：每人固定一枚，档案特性标签首位展示。
-- 与风格（清纯/可爱/性感/帅气）和特质（舞台怪物等玩法钩子）互不重复。
Catalogs.PERSONALITIES = {
    { id = "airhead", label = "天然呆" },
    { id = "diligent", label = "刻苦" },
    { id = "gentle", label = "温柔" },
    { id = "confident", label = "自信" },
    { id = "steady", label = "稳重" },
    { id = "energetic", label = "元气" },
    { id = "reserved", label = "内敛" },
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
    single = { id = "single", label = "单曲专辑", prepFee = 28000, makeFee = 8000, makeHours = 2, bsideMin = 0, bsideMax = 1 },
    mini = { id = "mini", label = "迷你专辑", prepFee = 48000, makeFee = 18000, makeHours = 4, bsideMin = 2, bsideMax = 4 },
    full = { id = "full", label = "正规专辑", prepFee = 88000, makeFee = 32000, makeHours = 8, bsideMin = 5, bsideMax = 8 },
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

Catalogs.PRODUCTION_TIERS = {
    { tier = 1, name = "样带试制", fee = 18000, hours = 2, desc = "快速出样。周期短，质量上限偏低，适合试水概念。" },
    { tier = 2, name = "基础企划", fee = 30000, hours = 3, desc = "常规制作规格。完成度稳定，适合大多数新曲。" },
    { tier = 3, name = "标准制作", fee = 45000, hours = 4.5, desc = "完整企划制作。编曲与混音更完整，质量上限更高。" },
    { tier = 4, name = "精修混音", fee = 62000, hours = 6, desc = "加长精修周期。细节与记忆点更好，适合冲榜曲。" },
    { tier = 5, name = "豪华企划", fee = 88000, hours = 7.5, desc = "宣发向大制作。制作周期长，整体质量上限明显抬高。" },
    { tier = 6, name = "殿堂工程", fee = 120000, hours = 9, desc = "顶级工程档。周期最长，适合代表作与正规主打。" },
}

Catalogs.PERFORMANCE_PRESETS = {
    { id = "genre", label = "按曲风" },
    { id = "vocal", label = "主唱向" },
    { id = "dance", label = "编舞向" },
    { id = "rap", label = "说唱向" },
    { id = "balanced", label = "均衡" },
}

Catalogs.RECORDING = { fee = 15000, hours = 4 }

-- 拍摄 MV：主打曲必拍，B-side 可选。
Catalogs.MV = { fee = 22000, hours = 6 }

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

-- 工作室等级：初始工位 1 / 同时制作 1，最高升到 3。
Catalogs.STUDIO_LEVELS = {
    { level = 1, staffSlots = 1, produceSlots = 1, upgradeFee = 0 },
    { level = 2, staffSlots = 2, produceSlots = 2, upgradeFee = 28000 },
    { level = 3, staffSlots = 3, produceSlots = 3, upgradeFee = 68000 },
}

Catalogs.STAFF_TRAINING = {
    melody = { id = "melody", label = "乐理培训", attr = "melody", fee = 2000, hours = 5, gain = 4, expMul = 1.2 },
    lyric = { id = "lyric", label = "歌词培训", attr = "lyric", fee = 2000, hours = 5, gain = 4, expMul = 1.2 },
    arrange = { id = "arrange", label = "编曲培训", attr = "arrange", fee = 2000, hours = 5, gain = 4, expMul = 1.2 },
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
    normal = { id = "normal", label = "普通试镜", fee = 18000, boost = 0, rareChance = 0.12 },
    high = { id = "high", label = "高潜试镜", fee = 42000, boost = 10, rareChance = 0.38 },
}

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
    broadcast = { id = "broadcast", label = "放送" },
    sns = { id = "sns", label = "SNS" },
}

Catalogs.PROGRAMS = {
    {
        id = "more_show", name = "更秀", category = "music_show", weekdays = { 2, 5 },
        fee = 10000, difficulty = 8, fans = 1.0, reputation = 0, art = "stage",
        desc = "周中热门打歌舞台。镜头更近、节奏更快，完成度高就能把热度顶上去。",
        scoring = {
            { id = "live", label = "现场完成", weight = 40, hint = "编舞精度、镜头完成度" },
            { id = "digital", label = "音源分数", weight = 30, hint = "数位下载与串流" },
            { id = "sns", label = "SNS 热度", weight = 20, hint = "短视频切片与话题" },
            { id = "broadcast", label = "放送点", weight = 10, hint = "台本镜头与重播" },
        },
    },
    {
        id = "music_bank", name = "音乐银行", category = "music_show", weekdays = { 3, 6 },
        fee = 14000, difficulty = 11, fans = 1.1, reputation = 1, art = "bank",
        desc = "经典银行式打歌。舞台完成度和记忆点会被放大检视，适合冲一波稳定曝光。",
        scoring = {
            { id = "digital", label = "音源分数", weight = 50, hint = "数位销量与实时榜" },
            { id = "live", label = "现场完成", weight = 25, hint = "舞台完成度与记忆点" },
            { id = "broadcast", label = "放送点", weight = 15, hint = "银行式镜头与重播" },
            { id = "sns", label = "SNS 热度", weight = 10, hint = "回归话题热度" },
        },
    },
    {
        id = "pop_chart", name = "人气歌谣", category = "music_show", weekdays = { 0 },
        fee = 16000, difficulty = 16, fans = 1.25, reputation = 2, art = "chart",
        desc = "周末高规格音乐现场。一位含金量最高，竞争也更激烈。",
        scoring = {
            { id = "digital", label = "音源分数", weight = 45, hint = "周间音源与实体销量" },
            { id = "vote", label = "粉丝投票", weight = 30, hint = "事前票 + 直播票" },
            { id = "live", label = "现场完成", weight = 15, hint = "周末大舞台完成度" },
            { id = "broadcast", label = "放送点", weight = 10, hint = "一位舞台镜头" },
        },
    },
    {
        id = "channel_live", name = "频道打歌", category = "music_show", weekdays = { 4 },
        fee = 14000, difficulty = 12, fans = 1.15, reputation = 0, art = "channel",
        desc = "频道自制打歌直播。传播快，临场完成度直接决定涨粉。",
        scoring = {
            { id = "live", label = "直播完成", weight = 35, hint = "临场发挥与镜头" },
            { id = "vote", label = "实时投票", weight = 30, hint = "直播间应援票" },
            { id = "sns", label = "SNS 热度", weight = 20, hint = "切片传播速度" },
            { id = "digital", label = "音源分数", weight = 15, hint = "实时音源拉动" },
        },
    },
    {
        id = "classic_challenge", name = "名曲挑战", category = "variety", weekdays = { 2, 6 },
        fee = 7000, difficulty = 8, fans = 0.75, reputation = 1, art = "variety",
        desc = "翻唱与名曲对战综艺。临场反应和舞台魅力比纯打歌更重要。",
        scoring = {
            { id = "live", label = "舞台魅力", weight = 45, hint = "翻唱完成度与反应" },
            { id = "broadcast", label = "综艺镜头", weight = 30, hint = "台本与名场面" },
            { id = "sns", label = "SNS 热度", weight = 15, hint = "挑战切片传播" },
            { id = "vote", label = "现场投票", weight = 10, hint = "观众即时票" },
        },
    },
    {
        id = "idol_week", name = "一周偶像秀", category = "variety", weekdays = { 4, 0 },
        fee = 6500, difficulty = 6, fans = 0.8, reputation = 1, art = "talk",
        desc = "访谈综艺。聊新曲、聊日常也能涨粉，门槛更低、更稳。",
        scoring = {
            { id = "broadcast", label = "综艺镜头", weight = 40, hint = "访谈名场面" },
            { id = "sns", label = "SNS 热度", weight = 30, hint = "名场面切片" },
            { id = "live", label = "临场魅力", weight = 20, hint = "说话与反应" },
            { id = "digital", label = "新曲预热", weight = 10, hint = "聊新曲带动音源" },
        },
    },
    {
        id = "idol_radio", name = "偶像电台", category = "radio", weekdays = { 1, 5 },
        fee = 5000, difficulty = 5, fans = 0.65, reputation = 0, art = "radio",
        desc = "声音向通告。点歌、聊天、预热新曲，不跟成员档期打架。",
        scoring = {
            { id = "broadcast", label = "声音完成", weight = 40, hint = "点歌与聊天完成度" },
            { id = "digital", label = "新曲预热", weight = 30, hint = "电台点歌拉动音源" },
            { id = "sns", label = "SNS 热度", weight = 20, hint = "电台名场面" },
            { id = "live", label = "临场反应", weight = 10, hint = "即兴聊天" },
        },
    },
    {
        id = "street_radio", name = "街头流行电台", category = "radio", weekdays = { 3 },
        fee = 4500, difficulty = 5, fans = 0.6, reputation = 0, art = "street",
        desc = "街头快闪电台。轻松露脸铺热度，适合回归期补一场低成本曝光。",
        scoring = {
            { id = "sns", label = "SNS 热度", weight = 40, hint = "街头切片传播" },
            { id = "live", label = "临场魅力", weight = 30, hint = "快闪完成度" },
            { id = "broadcast", label = "放送点", weight = 20, hint = "电台收录" },
            { id = "digital", label = "新曲预热", weight = 10, hint = "路过听众点歌" },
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
            reputation = program.reputation,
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
                reputation = program.reputation,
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
        { id = "live", label = "现场完成", weight = 40, hint = "舞台完成度" },
        { id = "digital", label = "音源分数", weight = 30, hint = "数位与串流" },
        { id = "sns", label = "SNS 热度", weight = 20, hint = "话题传播" },
        { id = "broadcast", label = "放送点", weight = 10, hint = "镜头与重播" },
    }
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
Catalogs.ACTIVITIES = {
    teaser = {
        id = "teaser",
        label = "预告片",
        scope = "group",
        phases = { "prep" },
        durationHours = 4,
        fee = 8000,
        stamina = 8,
        heat = 16,
        color = "lavender",
    },
    magazine = {
        id = "magazine",
        label = "杂志拍摄",
        scope = "member",
        phases = { "prep", "promo" },
        durationHours = 6,
        fee = 6000,
        stamina = 10,
        heat = 8,
        personalFans = 18,
        check = "looks",
        color = "coral",
    },
    social = {
        id = "social",
        label = "社交更新",
        scope = "both",
        phases = { "prep", "promo" },
        durationHours = 1,
        fee = 0,
        stamina = 3,
        heat = 4,
        cooldownHours = 12,
        color = "lemon",
    },
    fansign = {
        id = "fansign",
        label = "粉丝见面会",
        scope = "group",
        phases = { "prep", "promo" },
        durationHours = 6,
        fee = 12000,
        stamina = 14,
        heat = 6,
        minGroupFans = 200,
        cashBase = 18000,
        color = "primary",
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

-- 职位默认/允许产出的轴。情绪无品质档，解锁后不耗次数。
Catalogs.JOB_TAG_AXES = {
    composer = { "genre" },
    lyricist = { "theme", "mood", "texture" },
    producer = { "texture", "theme" },
}

-- 曲风 15：普通 8 + 稀有 7。
-- dims 是维向差异（总量约 6），不是强弱；稀有只在已有维向上微增。
Catalogs.GENRE_TAGS = {
    { id = "pop", name = "流行", rarity = "normal", styleBias = "pure", vocal = 55, dance = 30, rap = 15, dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 } },
    { id = "dance", name = "舞曲", rarity = "normal", styleBias = "cute", vocal = 30, dance = 55, rap = 15, dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 } },
    { id = "ballad", name = "抒情", rarity = "normal", styleBias = "pure", vocal = 75, dance = 15, rap = 10, dims = { melody = 2, lyric = 3, arrange = 0, hook = 1 } },
    { id = "rnb", name = "R&B", rarity = "normal", styleBias = "sexy", vocal = 60, dance = 25, rap = 15, dims = { melody = 2, lyric = 2, arrange = 1, hook = 1 } },
    { id = "rock", name = "摇滚", rarity = "normal", styleBias = "cool", vocal = 40, dance = 40, rap = 20, dims = { melody = 2, lyric = 0, arrange = 2, hook = 2 } },
    { id = "hiphop", name = "嘻哈", rarity = "normal", styleBias = "cool", vocal = 20, dance = 30, rap = 50, dims = { melody = 0, lyric = 2, arrange = 3, hook = 1 } },
    { id = "electronic", name = "电子", rarity = "normal", styleBias = "cool", vocal = 25, dance = 55, rap = 20, dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 } },
    { id = "disco", name = "迪斯科", rarity = "normal", styleBias = "cute", vocal = 35, dance = 50, rap = 15, dims = { melody = 1, lyric = 1, arrange = 2, hook = 2 } },
    { id = "folk", name = "民谣", rarity = "rare", styleBias = "pure", vocal = 65, dance = 20, rap = 15, dims = { melody = 3, lyric = 2, arrange = 1, hook = 0 } },
    { id = "jazz", name = "爵士", rarity = "rare", styleBias = "sexy", vocal = 60, dance = 20, rap = 20, dims = { melody = 2, lyric = 1, arrange = 3, hook = 0 } },
    { id = "latin", name = "拉丁", rarity = "rare", styleBias = "sexy", vocal = 35, dance = 50, rap = 15, dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 } },
    { id = "trap", name = "Trap", rarity = "rare", styleBias = "cool", vocal = 20, dance = 35, rap = 45, dims = { melody = 0, lyric = 1, arrange = 3, hook = 2 } },
    { id = "city_pop", name = "城市流行", rarity = "rare", styleBias = "cute", vocal = 50, dance = 35, rap = 15, dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 } },
    { id = "hyperpop", name = "超流行", rarity = "rare", styleBias = "cute", vocal = 30, dance = 50, rap = 20, dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 } },
    { id = "anthem", name = "国歌级大曲", rarity = "rare", styleBias = "cool", vocal = 50, dance = 35, rap = 15, dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 } },
}

-- 主题 22：普通 11 + 稀有 11。比的是维向，不是高低。
Catalogs.THEME_TAGS = {
    { id = "first_love", name = "初恋", rarity = "normal", styleBias = "pure", dims = { melody = 1, lyric = 3, arrange = 0, hook = 2 } },
    { id = "summer", name = "夏天", rarity = "normal", styleBias = "cute", dims = { melody = 2, lyric = 0, arrange = 1, hook = 3 } },
    { id = "youth", name = "青春", rarity = "normal", styleBias = "cute", dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 } },
    { id = "campus", name = "校园", rarity = "normal", styleBias = "cute", dims = { melody = 1, lyric = 3, arrange = 0, hook = 2 } },
    { id = "friendship", name = "友情", rarity = "normal", styleBias = "pure", dims = { melody = 1, lyric = 3, arrange = 1, hook = 1 } },
    { id = "dream", name = "梦想", rarity = "normal", styleBias = "cool", dims = { melody = 2, lyric = 2, arrange = 0, hook = 2 } },
    { id = "city", name = "都市", rarity = "normal", styleBias = "cool", dims = { melody = 1, lyric = 1, arrange = 3, hook = 1 } },
    { id = "club", name = "夜店", rarity = "normal", styleBias = "sexy", dims = { melody = 0, lyric = 0, arrange = 3, hook = 3 } },
    { id = "breakup", name = "分手", rarity = "normal", styleBias = "sexy", dims = { melody = 1, lyric = 3, arrange = 2, hook = 0 } },
    { id = "travel", name = "旅行", rarity = "normal", styleBias = "pure", dims = { melody = 3, lyric = 1, arrange = 1, hook = 1 } },
    { id = "idol_daily", name = "偶像日常", rarity = "normal", styleBias = "cute", dims = { melody = 1, lyric = 2, arrange = 1, hook = 2 } },
    { id = "festival", name = "庆典", rarity = "rare", styleBias = "cute", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 } },
    { id = "rainy_night", name = "雨夜", rarity = "rare", styleBias = "sexy", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 } },
    { id = "game", name = "游戏", rarity = "rare", styleBias = "cool", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 } },
    { id = "cosmos", name = "宇宙", rarity = "rare", styleBias = "cool", dims = { melody = 2, lyric = 1, arrange = 2, hook = 1 } },
    { id = "revenge", name = "复仇", rarity = "rare", styleBias = "cool", dims = { melody = 0, lyric = 2, arrange = 3, hook = 1 } },
    { id = "comeback_king", name = "王者回归", rarity = "rare", styleBias = "cool", dims = { melody = 1, lyric = 1, arrange = 2, hook = 2 } },
    { id = "cheer_myth", name = "应援神话", rarity = "rare", styleBias = "cute", dims = { melody = 1, lyric = 2, arrange = 0, hook = 3 } },
    { id = "mirror_self", name = "镜中分身", rarity = "rare", styleBias = "sexy", dims = { melody = 1, lyric = 2, arrange = 2, hook = 1 } },
    { id = "world_tour", name = "世界巡演", rarity = "rare", styleBias = "sexy", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 } },
    { id = "national_encore", name = "国民安可", rarity = "rare", styleBias = "cool", dims = { melody = 2, lyric = 2, arrange = 0, hook = 2 } },
    { id = "time_capsule", name = "时光胶囊", rarity = "rare", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 } },
}

-- 情绪 15：无普通/稀有，不可养成，不耗次数。只定维向。
Catalogs.MOOD_TAGS = {
    { id = "sweet", name = "甜蜜", styleBias = "cute", dims = { melody = 1, lyric = 3, arrange = 0, hook = 2 } },
    { id = "fiery", name = "热血", styleBias = "cool", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 } },
    { id = "melancholy", name = "忧郁", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 } },
    { id = "rebel", name = "叛逆", styleBias = "cool", dims = { melody = 1, lyric = 1, arrange = 3, hook = 1 } },
    { id = "heal", name = "治愈", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 } },
    { id = "glam", name = "华丽", styleBias = "sexy", dims = { melody = 1, lyric = 1, arrange = 2, hook = 2 } },
    { id = "easy", name = "轻松", styleBias = "cute", dims = { melody = 2, lyric = 1, arrange = 2, hook = 1 } },
    { id = "dark", name = "黑暗", styleBias = "cool", dims = { melody = 1, lyric = 2, arrange = 3, hook = 0 } },
    { id = "playful", name = "俏皮", styleBias = "cute", dims = { melody = 1, lyric = 1, arrange = 1, hook = 3 } },
    { id = "sexy", name = "性感", styleBias = "sexy", dims = { melody = 1, lyric = 1, arrange = 3, hook = 1 } },
    { id = "epic", name = "史诗", styleBias = "cool", dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 } },
    { id = "nostalgic", name = "怀旧", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 } },
    { id = "bittersweet", name = "苦甜", styleBias = "sexy", dims = { melody = 1, lyric = 3, arrange = 1, hook = 1 } },
    { id = "ecstasy", name = "狂喜", styleBias = "cute", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 } },
    { id = "lonely", name = "孤独", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 } },
}

-- 质感 12：普通 6 + 稀有 6。偏编曲 / 音色完成度。
Catalogs.TEXTURE_TAGS = {
    { id = "synth", name = "合成器", rarity = "normal", styleBias = "cute", dims = { melody = 2, lyric = 0, arrange = 2, hook = 2 } },
    { id = "guitar", name = "吉他", rarity = "normal", styleBias = "cool", dims = { melody = 3, lyric = 0, arrange = 2, hook = 1 } },
    { id = "heavy_drums", name = "重鼓点", rarity = "normal", styleBias = "sexy", dims = { melody = 0, lyric = 0, arrange = 4, hook = 2 } },
    { id = "piano", name = "钢琴", rarity = "normal", styleBias = "pure", dims = { melody = 3, lyric = 2, arrange = 1, hook = 0 } },
    { id = "strings", name = "弦乐", rarity = "normal", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 } },
    { id = "vocal_stack", name = "人声堆叠", rarity = "normal", styleBias = "cute", dims = { melody = 1, lyric = 2, arrange = 1, hook = 2 } },
    { id = "bass_808", name = "808贝斯", rarity = "rare", styleBias = "cool", dims = { melody = 0, lyric = 0, arrange = 4, hook = 2 } },
    { id = "brass", name = "铜管", rarity = "rare", styleBias = "sexy", dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 } },
    { id = "acoustic", name = "原声", rarity = "rare", styleBias = "pure", dims = { melody = 3, lyric = 2, arrange = 1, hook = 0 } },
    { id = "vocoder", name = "声码器", rarity = "rare", styleBias = "cool", dims = { melody = 2, lyric = 0, arrange = 2, hook = 2 } },
    { id = "glitch", name = "故障音", rarity = "rare", styleBias = "cool", dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 } },
    { id = "orchestra", name = "管弦", rarity = "rare", styleBias = "sexy", dims = { melody = 2, lyric = 1, arrange = 3, hook = 0 } },
}

-- 四轴搭配涌现：命中给专名 + bonus；未命中仍可成曲。
Catalogs.EMERGENCE_RECIPES = {
    { name = "课桌情书", bonus = 14, genres = { "pop", "disco", "city_pop" }, themes = { "first_love", "campus", "youth", "idol_daily" }, moods = { "sweet", "playful", "bittersweet", "heal" } },
    { name = "应援色恋曲", bonus = 15, genres = { "pop", "disco" }, themes = { "first_love", "youth" }, moods = { "sweet", "playful" }, textures = { "vocal_stack", "synth" } },
    { name = "午夜打点", bonus = 16, genres = { "dance", "electronic", "disco", "hyperpop" }, themes = { "club", "festival", "game" }, moods = { "fiery", "sexy", "glam", "ecstasy", "playful" } },
    { name = "主舞台脉冲", bonus = 17, genres = { "dance", "electronic" }, themes = { "festival", "club" }, moods = { "ecstasy", "fiery" }, textures = { "heavy_drums", "bass_808" } },
    { name = "伞下独白", bonus = 15, genres = { "ballad", "rnb" }, themes = { "breakup", "rainy_night", "time_capsule", "first_love" }, moods = { "melancholy", "heal", "nostalgic", "lonely" } },
    { name = "雨窗慢镜头", bonus = 16, genres = { "ballad" }, themes = { "rainy_night", "breakup" }, moods = { "melancholy", "lonely" }, textures = { "piano", "strings" } },
    { name = "巷口宣言", bonus = 13, genres = { "hiphop", "trap" }, themes = { "city", "revenge", "idol_daily" }, moods = { "rebel", "dark", "sexy" } },
    { name = "低频回击", bonus = 15, genres = { "hiphop", "trap" }, themes = { "city", "revenge" }, moods = { "rebel", "dark" }, textures = { "bass_808", "glitch" } },
    { name = "安可冲刺", bonus = 14, genres = { "rock", "anthem" }, themes = { "dream", "youth", "revenge", "comeback_king" }, moods = { "fiery", "rebel", "epic" } },
    { name = "旗帜落点", bonus = 17, genres = { "rock", "anthem" }, themes = { "comeback_king", "dream" }, moods = { "epic", "fiery" }, textures = { "guitar", "orchestra" } },
    { name = "霓虹裂隙", bonus = 12, genres = { "electronic", "trap", "hyperpop" }, themes = { "cosmos", "game", "mirror_self" }, moods = { "dark", "epic", "glam", "ecstasy" } },
    { name = "失真星图", bonus = 15, genres = { "electronic", "hyperpop" }, themes = { "cosmos", "mirror_self" }, moods = { "ecstasy", "dark" }, textures = { "vocoder", "glitch" } },
    { name = "公路蓝调", bonus = 11, genres = { "folk", "ballad" }, themes = { "travel", "summer", "friendship" }, moods = { "heal", "easy", "nostalgic" } },
    { name = "站台原声", bonus = 13, genres = { "folk" }, themes = { "travel", "summer" }, moods = { "heal", "easy" }, textures = { "acoustic", "guitar" } },
    { name = "海岸律动", bonus = 13, genres = { "latin", "dance" }, themes = { "summer", "festival", "club" }, moods = { "sexy", "fiery", "playful" } },
    { name = "铜管热浪", bonus = 15, genres = { "latin" }, themes = { "summer", "festival" }, moods = { "sexy", "fiery" }, textures = { "brass", "heavy_drums" } },
    { name = "楼顶夜台", bonus = 12, genres = { "jazz", "rnb", "city_pop" }, themes = { "city", "club", "rainy_night" }, moods = { "sexy", "glam", "easy", "lonely" } },
    { name = "霓虹调酒", bonus = 14, genres = { "jazz", "city_pop" }, themes = { "city", "club" }, moods = { "easy", "sexy" }, textures = { "brass", "synth" } },
    { name = "镜头前的我们", bonus = 10, genres = { "pop", "anthem", "city_pop" }, themes = { "idol_daily", "festival", "dream", "cheer_myth" }, moods = { "glam", "fiery", "sweet", "ecstasy" } },
    { name = "王座回响", bonus = 18, genres = { "pop", "dance", "anthem" }, themes = { "comeback_king", "national_encore", "world_tour" }, moods = { "fiery", "glam", "epic", "ecstasy" } },
    { name = "十年留言板", bonus = 17, genres = { "ballad", "rnb", "folk" }, themes = { "cheer_myth", "time_capsule", "friendship" }, moods = { "heal", "nostalgic", "bittersweet" } },
    { name = "镜像实验体", bonus = 15, genres = { "hyperpop", "electronic", "trap" }, themes = { "mirror_self", "cosmos", "game" }, moods = { "dark", "rebel", "ecstasy" } },
    { name = "巡演派对线", bonus = 16, genres = { "latin", "disco", "dance" }, themes = { "world_tour", "festival", "summer" }, moods = { "sexy", "glam", "fiery" } },
    { name = "复古夜航", bonus = 14, genres = { "jazz", "city_pop" }, themes = { "time_capsule", "city", "rainy_night" }, moods = { "nostalgic", "easy", "lonely" } },
    { name = "未接来电", bonus = 13, genres = { "rnb", "pop" }, themes = { "breakup", "first_love", "city" }, moods = { "bittersweet", "sexy", "lonely", "sweet", "melancholy" } },
    { name = "丝绒夜色", bonus = 14, genres = { "rnb" }, themes = { "club", "city" }, moods = { "sexy", "glam" }, textures = { "bass_808", "synth" } },
    { name = "闪光舞厅", bonus = 13, genres = { "disco", "pop", "dance" }, themes = { "festival", "club", "summer" }, moods = { "playful", "ecstasy", "glam" } },
    { name = "镜球心跳", bonus = 14, genres = { "disco" }, themes = { "club", "festival" }, moods = { "ecstasy", "glam" }, textures = { "synth", "heavy_drums" } },
    { name = "练习室夜灯", bonus = 12, genres = { "ballad", "pop" }, themes = { "dream", "youth", "friendship" }, moods = { "heal", "sweet", "nostalgic" } },
    { name = "粉丝信箱", bonus = 13, genres = { "pop" }, themes = { "idol_daily", "cheer_myth" }, moods = { "sweet", "playful", "glam" }, textures = { "vocal_stack", "synth" } },
    { name = "放学后节拍", bonus = 12, genres = { "dance", "pop" }, themes = { "youth", "campus", "summer" }, moods = { "playful", "fiery", "easy" } },
    { name = "闯关配乐", bonus = 12, genres = { "electronic", "dance" }, themes = { "game", "cosmos" }, moods = { "ecstasy", "fiery", "easy" } },
    { name = "地下通关码", bonus = 14, genres = { "trap", "hiphop" }, themes = { "club", "revenge", "mirror_self" }, moods = { "sexy", "dark", "rebel" } },
    { name = "旧票根", bonus = 12, genres = { "folk", "rnb" }, themes = { "rainy_night", "travel", "time_capsule" }, moods = { "nostalgic", "lonely", "heal" } },
    { name = "车库回声", bonus = 13, genres = { "rock" }, themes = { "youth", "revenge", "city" }, moods = { "rebel", "fiery", "dark" } },
    { name = "失恋扩音器", bonus = 14, genres = { "rock" }, themes = { "breakup", "rainy_night" }, moods = { "melancholy", "rebel", "lonely" }, textures = { "guitar" } },
    { name = "万人合唱位", bonus = 17, genres = { "anthem", "pop" }, themes = { "national_encore", "cheer_myth", "comeback_king" }, moods = { "epic", "glam", "fiery" } },
    { name = "终章烟火", bonus = 19, genres = { "anthem" }, themes = { "world_tour", "national_encore" }, moods = { "epic", "ecstasy" }, textures = { "orchestra", "vocal_stack" } },
    { name = "海岸线电台", bonus = 13, genres = { "city_pop" }, themes = { "city", "summer", "club" }, moods = { "easy", "sexy", "nostalgic" } },
    { name = "卡带黄昏", bonus = 14, genres = { "city_pop" }, themes = { "time_capsule", "rainy_night" }, moods = { "nostalgic", "lonely", "bittersweet" }, textures = { "synth", "vocoder" } },
    { name = "滤镜过载", bonus = 14, genres = { "hyperpop" }, themes = { "mirror_self", "game", "idol_daily" }, moods = { "ecstasy", "rebel", "playful" } },
    { name = "像素易容", bonus = 16, genres = { "hyperpop" }, themes = { "mirror_self", "cosmos" }, moods = { "glam", "dark" }, textures = { "vocoder", "glitch" } },
    { name = "末班钢琴", bonus = 12, genres = { "jazz" }, themes = { "club", "city", "rainy_night" }, moods = { "lonely", "sexy", "easy" } },
    { name = "黑胶情书", bonus = 14, genres = { "jazz" }, themes = { "time_capsule", "breakup" }, moods = { "nostalgic", "bittersweet", "melancholy" }, textures = { "piano", "brass" } },
    { name = "午夜桑巴", bonus = 13, genres = { "latin", "disco" }, themes = { "club", "city" }, moods = { "sexy", "glam", "ecstasy" } },
    { name = "应援灯海", bonus = 15, genres = { "ballad" }, themes = { "cheer_myth", "friendship", "dream" }, moods = { "heal", "sweet", "bittersweet" } },
    { name = "毕业季慢歌", bonus = 13, genres = { "ballad", "rnb", "pop" }, themes = { "first_love", "campus" }, moods = { "bittersweet", "melancholy", "sweet" } },
    { name = "回归首秀", bonus = 16, genres = { "dance", "electronic", "pop" }, themes = { "comeback_king", "festival" }, moods = { "glam", "fiery", "epic" } },
    { name = "练习生说唱课", bonus = 11, genres = { "hiphop", "pop" }, themes = { "idol_daily", "youth", "city" }, moods = { "playful", "rebel", "easy" } },
    { name = "主舞台降落", bonus = 15, genres = { "electronic" }, themes = { "festival", "world_tour" }, moods = { "ecstasy", "epic", "fiery" }, textures = { "heavy_drums", "synth" } },
    { name = "帐篷吉他夜", bonus = 11, genres = { "folk" }, themes = { "friendship", "youth", "travel" }, moods = { "easy", "heal", "playful" } },
    { name = "虚空掉落物", bonus = 13, genres = { "trap" }, themes = { "cosmos", "game", "mirror_self" }, moods = { "dark", "epic", "ecstasy" } },
    { name = "电梯里的歌", bonus = 12, genres = { "rnb", "ballad" }, themes = { "city", "rainy_night" }, moods = { "lonely", "sexy", "melancholy" } },
    { name = "汽水气泡", bonus = 12, genres = { "pop", "dance" }, themes = { "summer", "festival", "travel" }, moods = { "playful", "ecstasy", "easy" } },
    { name = "时差派对", bonus = 14, genres = { "disco", "latin" }, themes = { "world_tour", "club" }, moods = { "glam", "sexy", "fiery" } },
    { name = "反击倒计时", bonus = 15, genres = { "anthem", "rock" }, themes = { "revenge", "comeback_king", "dream" }, moods = { "epic", "rebel", "fiery" } },
    { name = "化妆间独白", bonus = 12, genres = { "pop", "rnb" }, themes = { "mirror_self", "idol_daily" }, moods = { "glam", "bittersweet", "lonely" } },
    { name = "闯关编舞", bonus = 13, genres = { "dance" }, themes = { "game", "youth" }, moods = { "fiery", "playful", "ecstasy" }, textures = { "heavy_drums", "synth" } },
    { name = "全民慢板", bonus = 16, genres = { "ballad", "folk" }, themes = { "national_encore", "time_capsule" }, moods = { "nostalgic", "heal", "epic" } },
}

Catalogs.FIRST_NAMES = {
    "安然", "知夏", "若琳", "以晴", "星妍", "可颂", "芷晴", "悠真", "静仪", "澄心",
    "予安", "景澄", "南星", "映雪", "时雨", "望舒", "朝颜", "清和", "乐言", "安歌",
}

Catalogs.LAST_NAMES = { "林", "沈", "许", "苏", "顾", "陆", "程", "乔", "白", "夏", "叶", "周" }

Catalogs.SONG_TITLES = {
    "晨光练习曲", "方块心跳", "霓虹回信", "柠檬汽水", "银河通告", "舞台回声",
    "粉红日程", "夜班星光", "热搜预备", "应援色卡", "首周热度", "安可余温",
}

Catalogs.NUMBER_ONE_SCORE = 72

-- 经济克制（M6）：避免一公开暴富
Catalogs.ECONOMY = {
    salesBase = 6.5,           -- 原 18
    salesQualityCoef = 0.08,   -- 原 0.15
    priceUnit = 7,             -- 原 12
    salesFanCoef = 0.18,       -- 原 0.35
    stageFansCoef = 2.8,       -- 原 6
    personalStageCoef = 0.85,  -- 原 1.8
    numberOneBonus = 0.2,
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

--- Lv N → N+1 所需经验。前期快，后期贴近原型 521/6220 的体感。
function Catalogs.StaffExpToNext(level)
    level = math.max(1, tonumber(level) or 1)
    return math.floor(180 + 90 * level + 12 * level * level)
end

--- 灵感/小时只跟等级走。
function Catalogs.StaffInspirationPerHour(level)
    level = math.max(1, tonumber(level) or 1)
    return math.floor((4.8 + level * 2.6) * 10 + 0.5) / 10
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

function Catalogs.PersonalityLabel(id)
    return Catalogs.PERSONALITY_LABEL[id] or tostring(id or "-")
end

function Catalogs.ReleaseType(id)
    return Catalogs.RELEASE_TYPES[id]
end

return Catalogs
