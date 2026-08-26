-- 拆分自 Data/Catalogs.lua：回归期加成 + 舞台节目表数据域（经 Catalogs 聚合导出）
local Catalogs = {}

-- 粉丝激情：筹备期攒，回归期兑成销量加成后清空
Catalogs.FAN_HEAT = {
    max = 100,
    salesBonusMax = 0.22,
    stageBonusMax = 0.10,
}

-- ===== 回归期节目池（打歌 / 电台 / 综艺）=====
-- 打歌按星期固定排期（Time.Weekday：0=周日 … 6=周六），黄金档 20:00；
-- 电台/综艺按宣传天数随机抽选时段，固定节目池不随机冒名。
-- 结算：分数 0~100。一位仅打歌（分数 >= SHOW.oneThreshold）。
Catalogs.SHOWS = {
    -- ===== 打歌（music_show）=====
    tue_show = {
        id = "tue_show", name = "更秀", category = "music_show", weekdays = { 2, 5 },
        difficulty = 1, fee = 5000, durationHours = 0.5, hourOfDay = 20,
        checks = { "stage", "vocal", "dance" },
        desc = "周二黄金档打歌。主打完成度 + 筹备决定舞台分，分数够高可拿一位。",
    },
    wed_show = {
        id = "wed_show", name = "冠军秀", category = "music_show", weekdays = { 3, 6 },
        difficulty = 1, fee = 5000, durationHours = 0.5, hourOfDay = 20,
        checks = { "stage", "vocal", "dance" },
        desc = "周三冠军秀。完成度 + 筹备决定舞台分，可一位。",
    },
    thu_show = {
        id = "thu_show", name = "频道打歌", category = "music_show", weekdays = { 4 },
        difficulty = 2, fee = 8000, durationHours = 0.5, hourOfDay = 20,
        checks = { "stage", "vocal", "dance" },
        desc = "周四频道打歌，略难。分数/奖金更高，可一位。",
    },
    fri_show = {
        id = "fri_show", name = "音乐银行", category = "music_show", weekdays = { 5 },
        difficulty = 1, fee = 6000, durationHours = 0.5, hourOfDay = 19,
        checks = { "stage", "vocal", "dance" },
        desc = "周五音乐银行。粉 + 口碑，可一位。",
    },
    sat_show = {
        id = "sat_show", name = "音乐中心", category = "music_show", weekdays = { 6 },
        difficulty = 2, fee = 7000, durationHours = 0.5, hourOfDay = 15,
        checks = { "stage", "vocal", "dance" },
        desc = "周六音乐中心。吸粉向打歌舞台，可一位。",
    },
    sun_show = {
        id = "sun_show", name = "人气歌谣", category = "music_show", weekdays = { 0 },
        difficulty = 3, fee = 10000, durationHours = 0.5, hourOfDay = 15,
        checks = { "stage", "vocal", "dance" },
        desc = "周日人气歌谣，最难。粉/口碑最高，一位含金量高。",
    },
    -- ===== 电台（radio）=====
    radio_afternoon = {
        id = "radio_afternoon", name = "午后脱口电台", category = "radio", weekdays = { 1, 4 },
        difficulty = 0, fee = 2000, durationHours = 0.5,
        checks = { "eq", "mood" },
        desc = "午后脱口节目。团均心情为主，轻难度，少量粉与话题。",
    },
    radio_street = {
        id = "radio_street", name = "街头流行电台", category = "radio", weekdays = { 3, 6 },
        difficulty = 0, fee = 2000, durationHours = 0.5,
        checks = { "eq", "mood" },
        desc = "街头流行电台。轻快氛围向，少量粉与话题。",
    },
    radio_idol = {
        id = "radio_idol", name = "偶像电台", category = "radio", weekdays = { 2, 5 },
        difficulty = 1, fee = 3000, durationHours = 0.5,
        checks = { "mood", "eq" },
        desc = "偶像专属电台。心情与情商双检定，少量粉与话题。",
    },
    -- ===== 综艺（variety）=====
    variety_weekly = {
        id = "variety_weekly", name = "一周偶像秀", category = "variety",
        difficulty = 1, fee = 4000, durationHours = 0.5,
        checks = { "looks", "mood" },
        desc = "一周偶像秀。外貌 + 心情，综艺吸路人为主。",
    },
    variety_cover = {
        id = "variety_cover", name = "名曲挑战", category = "variety",
        difficulty = 2, fee = 4000, durationHours = 0.5,
        checks = { "vocal" },
        desc = "名曲挑战综艺。吃唱功，主唱向综艺舞台。",
    },
    variety_fansign = {
        id = "variety_fansign", name = "粉丝见面会", category = "variety",
        difficulty = 1, fee = 6000, durationHours = 0.5,
        checks = { "looks" },
        desc = "线下粉丝见面会综艺。外貌 + 团粉基础，团粉盘越高人气越旺。",
    },
}

Catalogs.PROGRAMS = {}
for _, def in pairs(Catalogs.SHOWS) do table.insert(Catalogs.PROGRAMS, def) end

Catalogs.SHOW_MAX_BOOKED = 3
-- 打歌一位分数线（分数 >= 该值即一位）
Catalogs.SHOW_ONE_THRESHOLD = 88
-- 打歌舞台分对周舞台的贡献：每位 ×1.5，场次分按分数
Catalogs.SHOW_STAGE_WEEK_MUL = 1
-- 节目 live 时长（小时，与 durationHours 共用）
Catalogs.SHOW_LIVE_DURATION_HOURS = 0.5
Catalogs.SHOW_SLOTS = {
    { id = "am", label = "上午场", hour = 11 },
    { id = "pm", label = "下午场", hour = 15 },
    { id = "night", label = "晚间场", hour = 19 },
}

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

-- ===== 舞台随机事件池（live 期间滚动刷新）=====
-- tone: good / bad / neutral；delta 为舞台完成度修正（结算时累加）
Catalogs.SHOW_EVENTS = {
    good = {
        { id = "fan_wave",   text = "应援海啸：粉丝应援棒整片翻涌，成员越唱越稳", delta = 6 },
        { id = "perfect_high", text = "完美高音：副歌高音一次过，全场起立", delta = 8 },
        { id = "improv_hit", text = "即兴封神：临时改调意外出圈，直拍疯转", delta = 9 },
        { id = "great_vibe", text = "现场气氛拉满：观众互动热烈，成员状态被点燃", delta = 5 },
        { id = "mv_stage",   text = "运镜高光：导播全程追脸，镜头语言封神", delta = 4 },
    },
    bad = {
        { id = "mic_fault",  text = "麦故障：耳返突然失灵，后半段靠直觉硬撑", delta = -9 },
        { id = "lyric_blank", text = "忘词：副歌口型慢半拍，被直拍放大", delta = -8 },
        { id = "drop_beat",  text = "掉拍：编舞节拍错位，队形出现破绽", delta = -10 },
        { id = "outfit_issue", text = "服装事故：饰带脱线，舞台中断了几秒", delta = -12 },
        { id = "voice_crack", text = "高音破音：安可段嗓子不稳，被热议", delta = -11 },
    },
    neutral = {
        { id = "live_banter", text = "直播互动：成员即兴卖萌，弹幕刷屏", delta = 1 },
        { id = "fancam_gold", text = "站姐直拍角度封神，小范围出圈", delta = 2 },
        { id = "quick_fix",  text = "突发小状况被即兴化解，观众没察觉", delta = -1 },
        { id = "sign_cheer", text = "手幅墙应援：粉丝手写应援被镜头拍到", delta = 2 },
    },
}

--- 本地 clamp 小工具（数据域避免顶层额外 require MathUtil 的循环引用）
local function Clamp01(value, lo, hi)
    value = tonumber(value)
    if not value then return lo end
    if value < lo then return lo end
    if value > hi then return hi end
    return value
end

--- 随机抽一个舞台事件：bad 概率受成员平均状态影响（状态差 → 翻车概率高）
---@return table 事件表（含 id/text/tone/delta）
function Catalogs.RollShowEvent(avgStamina, avgMood)
    local goodPool = Catalogs.SHOW_EVENTS.good or {}
    local badPool = Catalogs.SHOW_EVENTS.bad or {}
    local neutralPool = Catalogs.SHOW_EVENTS.neutral or {}
    local stamina = tonumber(avgStamina) or 80
    local mood = tonumber(avgMood) or 80
    local badProb = 0.32
        + (stamina < 40 and 0.15 or 0)
        + (mood < 40 and 0.15 or 0)
    badProb = Clamp01(badProb, 0.15, 0.55)
    local roll = math.random()
    local pool
    if roll < badProb then
        pool = badPool
    elseif roll < badProb + 0.30 then
        pool = neutralPool
    else
        pool = goodPool
    end
    local def = pool[math.random(1, #pool)]
    return {
        id = def.id,
        text = def.text,
        tone = def.tone or (pool == badPool and "bad" or (pool == goodPool and "good" or "neutral")),
        delta = def.delta or 0,
    }
end

return Catalogs
