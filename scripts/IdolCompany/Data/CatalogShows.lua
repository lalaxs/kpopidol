-- 拆分自 Data/Catalogs.lua：回归期加成 + 舞台节目表数据域（经 Catalogs 聚合导出）
--
-- ===== 术语约定（全项目统一口径）=====
-- 本模块围绕「节目 / 场次」有两组容易混淆的词，阅读代码时按以下约定理解：
--   1. 节目（program / show 定义）= Catalogs.SHOWS 的一项，category 三选一：
--      music_show（打歌舞台）/ variety（综艺）/ radio（电台）。
--      ⚠️ checks = { "stage", ... } 里的 "stage" 是**练习生属性名**（台风），
--      与节目类别 music_show 无关，只是恰好同词。
--   2. 场次容器有两套平行管线，互不相干：
--      - state.activityShows：**活动页节目表**（本文件的滚动调度，用户点击报名的入口），
--        舞台/综艺/电台三类都铺场；只读查询走 ShowService.GetActivitySchedule（纯读）。
--      - release.promo.shows：**回归期节目日程**（发行公开瞬间一次性生成），
--        挂在各发行计划下，随回归窗口存在。
--      两套容器的报名上限（SHOW_MAX_BOOKED）各自独立统计。
--      注意：activityShows 的 "activity" 指「活动页」这个 UI 位置，不是
--      CatalogActivities 的「日常活动」（训练/预告片那套，走 schedules 容器）。
--   3. weeklyScoreParts.stage = 公司周评分里的「舞台」评分项（CompanyGrowthService），
--      与上面两处只是共用 "stage" 这个词。
-- ===== 参与门槛：minGroupFans（组合粉丝，报名瞬间判定）=====
-- 全部节目默认开放可见，不设解锁隐藏；门槛只决定「能不能报名」，
-- 用组合粉丝量尺表达难度梯度：门槛过滤的是还没成长到的组合。
-- 阶梯（整体调高一档）：0 → 3000 → 8000 → 10000 → 30000 → 60000；
-- 每类节目保留一个 0 门槛入口（打歌=新秀场 / 综艺=一周偶像秀 / 电台=街头流行电台）。
-- 校验时机 = 报名瞬间；已报名场次不追溯（报名后掉粉演出照常）。
-- 回归期节目日程（BuildShowSchedule）与活动页场次（BuildActivitySchedule）共用同一字段。
local Catalogs = {}

-- 粉丝激情：筹备期攒，回归期兑成销量加成后清空
Catalogs.FAN_HEAT = {
    max = 100,
    salesBonusMax = 0.22,
    stageBonusMax = 0.10,
}

-- ===== 回归期节目池（打歌 / 电台 / 综艺）=====
-- 打歌按星期固定排期（Time.Weekday：0=周日 … 6=周六），黄金档；
-- 国民歌谣为周末档（周六/周日），其余铺满周一~周五
-- （新秀场周一/周二、频道之夜周三、音源银行周四/周五），部分节目一周开放两天；
-- 电台/综艺为每日活动。开放日覆盖周一~周日，无空窗日。
-- 回归期宣传窗内的电台/综艺场次仍按天数随机抽选时段，固定节目池不随机冒名。
-- 结算：分数 0~100。一位仅打歌（分数 >= SHOW.oneThreshold）。
Catalogs.SHOWS = {
    -- ===== 打歌（music_show）=====
    -- 只保留奖项殿堂（TrophyRoom.TROPHY_PROGRAM_IDS）占奖位的节目，无奖位的不再开放。
    -- chartPlatform/chartTime：本节目主打哪张音源榜的哪个时间维
    -- （digital 评分轴取 MusicChartService.PlatformRankScore(releaseId, chartPlatform, chartTime)；
    --   "all" = ChartRankScore 全平台按份额加权，用于国民度向节目）。
    --   ⚠️ chartPlatform 必须用 MusicChartService.PLATFORMS 的平台 id
    --   （stark=Mellow / wave=Genius / echo=Buzz），写成显示名会查不到平台导致音源分恒 0。
    -- scoring：本节目的评分轴权重覆盖 Catalogs.ProgramScoring 的默认值——
    -- 各节目侧重不同、占比两两不同；未列出的轴不参与评分。
    -- weekdays 即节目开放日（可配多天，活动页场次与回归期日程共用）；
    -- 活动页场次随各节目开放日铺开，同一星期最多挂一个打歌节目
    -- （避免 MusicShowDefs 周键互相覆盖）。
    tue_show = {
        id = "tue_show", name = "新秀场", category = "music_show", art = "stage", weekdays = { 1, 2 },
        difficulty = 1, fee = 5000, durationHours = 0.5, hourOfDay = 20,
        minGroupFans = 0, -- 打歌入口：无组合粉丝门槛
        checks = { "stage", "vocal", "dance" },
        chartPlatform = "stark", chartTime = "realtime",
        scoring = {
            { id = "live", label = "现场完成", weight = 50, hint = "成员技能、心情与筹备完成度" },
            { id = "digital", label = "音源分数", weight = 30, hint = "Mellow 实时榜名次折算" },
            { id = "sns", label = "趋势热度", weight = 20, hint = "组合与回归相关话题的趋势热度" },
        },
        desc = "周一/周二黄金档打歌。主打完成度 + 筹备决定舞台分，分数够高可拿一位。",
    },
    thu_show = {
        id = "thu_show", name = "频道之夜", category = "music_show", art = "channel", weekdays = { 3 },
        difficulty = 2, fee = 8000, durationHours = 0.5, hourOfDay = 20,
        minGroupFans = 30000,
        checks = { "stage", "vocal", "dance" },
        chartPlatform = "wave", chartTime = "realtime",
        scoring = {
            { id = "live", label = "现场完成", weight = 45, hint = "成员技能、心情与筹备完成度" },
            { id = "digital", label = "音源分数", weight = 35, hint = "Genius 实时榜名次折算" },
            { id = "sns", label = "趋势热度", weight = 20, hint = "组合与回归相关话题的趋势热度" },
        },
        desc = "周三频道之夜，略难。分数/奖金更高，可一位。",
    },
    fri_show = {
        id = "fri_show", name = "音源银行", category = "music_show", art = "bank", weekdays = { 4, 5 },
        difficulty = 1, fee = 6000, durationHours = 0.5, hourOfDay = 19,
        minGroupFans = 8000,
        checks = { "stage", "vocal", "dance" },
        chartPlatform = "wave", chartTime = "daily",
        scoring = {
            { id = "live", label = "现场完成", weight = 30, hint = "成员技能、心情与筹备完成度" },
            { id = "digital", label = "音源分数", weight = 55, hint = "Genius 日榜名次折算——音源为纲" },
            { id = "sns", label = "趋势热度", weight = 15, hint = "组合与回归相关话题的趋势热度" },
        },
        desc = "周四/周五音源银行。按 Genius 日榜定音源分（权重过半），粉 + 口碑，可一位。",
    },
    sun_show = {
        id = "sun_show", name = "国民歌谣", category = "music_show", art = "chart", weekdays = { 6, 0 },
        difficulty = 3, fee = 10000, durationHours = 0.5, hourOfDay = 15,
        minGroupFans = 60000, -- 期末大考：与热搜加成饱和（2万）/榜单风格系数（4万）刻度衔接之后
        checks = { "stage", "vocal", "dance" },
        chartPlatform = "all", chartTime = "daily",
        scoring = {
            { id = "live", label = "现场完成", weight = 35, hint = "成员技能、心情与筹备完成度" },
            { id = "digital", label = "音源分数", weight = 35, hint = "三大平台日榜综合名次折算" },
            { id = "sns", label = "趋势热度", weight = 30, hint = "组合与回归相关话题的趋势热度" },
        },
        desc = "周六/周日国民歌谣，最难。全平台综合榜定分，粉/口碑最高，一位含金量高。",
    },
    -- ===== 电台（radio）=====
    -- 综艺/电台均为每日活动：不配置 weekdays（每天可参加一场，不限时段）
    -- 综艺/电台不设音源轴；interaction/audience 轴取 live.axisTally 累计，
    -- sns 轴取组合趋势热度折算——四个节目的侧重与占比两两不同。
    radio_midnight = {
        id = "radio_midnight", name = "午夜电台", category = "radio", art = "radio",
        difficulty = 1, fee = 3000, durationHours = 0.5,
        minGroupFans = 3000, -- 深夜档需要基本听众盘
        checks = { "mood", "eq" },
        scoring = {
            { id = "performance", label = "综艺表现", weight = 35, hint = "成员完成度、临场反应与节目节奏" },
            { id = "interaction", label = "临场互动", weight = 20, hint = "接梗、游戏、主持追问与队友配合" },
            { id = "audience", label = "观众反应", weight = 10, hint = "现场笑声、欢呼与话题扩散" },
            { id = "sns", label = "趋势热度", weight = 35, hint = "深夜档吃话题度——组合趋势热度折算" },
        },
        desc = "深夜档电台。成员状态与情商双检定，深夜话题度权重最高。",
    },
    radio_street = {
        id = "radio_street", name = "街头流行电台", category = "radio", art = "street",
        difficulty = 0, fee = 2000, durationHours = 0.5,
        minGroupFans = 0, -- 电台入口：全游戏最低门槛节目
        checks = { "eq", "mood" },
        scoring = {
            { id = "performance", label = "综艺表现", weight = 30, hint = "成员完成度、临场反应与节目节奏" },
            { id = "interaction", label = "临场互动", weight = 20, hint = "接梗、游戏、主持追问与队友配合" },
            { id = "audience", label = "观众反应", weight = 35, hint = "街头直播的现场氛围为主轴" },
            { id = "sns", label = "趋势热度", weight = 15, hint = "组合趋势热度折算" },
        },
        desc = "街头流行电台。轻快氛围向，现场氛围权重最高。",
    },
    -- ===== 综艺（variety）=====
    variety_weekly = {
        id = "variety_weekly", name = "一周偶像秀", category = "variety", art = "talk",
        difficulty = 1, fee = 4000, durationHours = 0.5, hourOfDay = 15,
        minGroupFans = 0, -- 综艺入口：新团吸路人主通道
        checks = { "looks", "mood" },
        scoring = {
            { id = "performance", label = "综艺表现", weight = 30, hint = "成员完成度、临场反应与节目节奏" },
            { id = "interaction", label = "临场互动", weight = 40, hint = "接梗、游戏、主持追问——本节目主轴" },
            { id = "audience", label = "观众反应", weight = 15, hint = "现场笑声、欢呼与话题扩散" },
            { id = "sns", label = "趋势热度", weight = 15, hint = "组合趋势热度折算" },
        },
        desc = "一周偶像秀。接梗互动权重过四成，综艺吸路人为主。",
    },
    variety_cover = {
        id = "variety_cover", name = "名曲挑战", category = "variety", art = "variety",
        difficulty = 2, fee = 4000, durationHours = 0.5, hourOfDay = 17,
        minGroupFans = 10000, -- 主唱向展示位：留给成型组合
        checks = { "vocal" },
        scoring = {
            { id = "performance", label = "综艺表现", weight = 45, hint = "翻唱完成度——本节目主轴" },
            { id = "interaction", label = "临场互动", weight = 15, hint = "接梗、游戏、主持追问与队友配合" },
            { id = "audience", label = "观众反应", weight = 15, hint = "现场笑声、欢呼与话题扩散" },
            { id = "sns", label = "趋势热度", weight = 25, hint = "挑战曲目易出圈——组合趋势热度折算" },
        },
        desc = "名曲挑战综艺。吃唱功表现（主轴），主唱向综艺舞台。",
    },
}

Catalogs.PROGRAMS = {}
for _, def in pairs(Catalogs.SHOWS) do table.insert(Catalogs.PROGRAMS, def) end

Catalogs.SHOW_MAX_BOOKED = 3
-- 打歌一位分数线（分数 >= 该值即一位）
Catalogs.SHOW_ONE_THRESHOLD = 88
-- 打歌前三分数线（一位之外，分数 >= 该值记进前三 → 奖项殿堂银杯；无真实榜单排名时的近似口径）
Catalogs.SHOW_TOP3_THRESHOLD = 80

-- ===== 完成度阈值（单一来源：领域结算与 UI 配色共用，改这里即可全局生效）=====
Catalogs.COMPLETION = {
    -- 开演时成员的基础完成度，同时也是无作品上下文兜底结算的分数口径
    BASE = 60,
    -- UI 中性色阈值：完成度 >= MID 正常展示，< MID 走危险色（红）
    MID = 60,
    -- UI 高亮阈值：完成度 >= GOOD 走高亮色（绿）
    GOOD = 80,
}

-- 打歌舞台分对周舞台的贡献：每位 ×1.5，场次分按分数
Catalogs.SHOW_STAGE_WEEK_MUL = 1
-- 节目 live 时长（小时，与 durationHours 共用）
Catalogs.SHOW_LIVE_DURATION_HOURS = 0.5
Catalogs.SHOW_SLOTS = {
    { id = "am", label = "上午场", hour = 11 },
    { id = "pm", label = "下午场", hour = 15 },
    { id = "night", label = "晚间场", hour = 19 },
}

--- 舞台节目场次槽位：测试用——已解除 9:00–21:00 限制，全天每半小时开演一场（开演时刻 [00:00, 24:00) 共 48 场）。
--- 结果缓存：表结构不可变，反复调用零成本。
local stageSlotsCache = nil
function Catalogs.StageSlots()
    if stageSlotsCache then return stageSlotsCache end
    stageSlotsCache = {}
    local startHour = 0
    local endHour = 24
    local stepMinutes = 30
    for minuteOf = startHour * 60, endHour * 60 - stepMinutes, stepMinutes do
        local h = math.floor(minuteOf / 60)
        local m = minuteOf % 60
        table.insert(stageSlotsCache, {
            id = string.format("stage_%02d%02d", h, m),
            hour = h,
            minute = m,
            label = string.format("%02d:%02d 场", h, m),
        })
    end
    return stageSlotsCache
end

--- 节目对应的场次槽位表：
--- 舞台(music_show) → 半小时制；配置了固定时段的电台/综艺 → 单场/天；其余回退 SHOW_SLOTS。
function Catalogs.ProgramSlots(program)
    if type(program) == "table" then
        if program.category == "music_show" then return Catalogs.StageSlots() end
        if program.hourOfDay ~= nil then
            local hour = tonumber(program.hourOfDay) or 15
            return { { id = "fixed_" .. tostring(hour), label = string.format("%02d:00 场", hour), hour = hour, minute = 0 } }
        end
        program = nil
    end
    return Catalogs.SHOW_SLOTS
end

--- 节目池（music_show / radio / variety）
function Catalogs.ShowsByCategory(category)
    local list = {}
    for _, def in pairs(Catalogs.SHOWS) do
        if not category or def.category == category then
            table.insert(list, def)
        end
    end
    table.sort(list, function(a, b)
        if a.category ~= b.category then
            local order = { music_show = 0, variety = 1, radio = 2 }
            return (order[a.category] or 3) < (order[b.category] or 3)
        end
        return tostring(a.id) < tostring(b.id)
    end)
    return list
end

--- 打歌节目池（按星期 0~6 索引，可一位）
function Catalogs.MusicShowDefs()
    local byWeekday = {}
    for _, def in pairs(Catalogs.SHOWS) do
        if def.category == "music_show" then
            local days = def.weekdays or (def.weekday and { def.weekday } or {})
            for _, weekday in ipairs(days) do
                byWeekday[weekday] = def
            end
        end
    end
    return byWeekday
end

--- 电台 + 综艺池（随机抽选，非固定星期）
function Catalogs.ExtraShowDefs()
    local list = {}
    for _, def in pairs(Catalogs.SHOWS) do
        if def.category == "radio" or def.category == "variety" then
            table.insert(list, def)
        end
    end
    return list
end

-- 舞台随机事件已统一迁移至 Domain/ShowEventService.lua（成员表现/性格分支/多维数值），
-- 数据域不再维护旧的事件池与 RollShowEvent。

return Catalogs
