-- 拆分自 Data/Catalogs.lua：公司等级/评级数据域（经 Catalogs 聚合导出）
local Catalogs = {}

-- ===== 公司等级（1~30）与评级（金/银/铜）=====

Catalogs.COMPANY_MAX_LEVEL = 30

--- 公司 Lv.N → N+1 所需经验。前期快、后期慢（累计到 30 级约 2 万经验）。
function Catalogs.CompanyExpToNext(level)
    level = math.max(1, math.min(tonumber(level) or 1, Catalogs.COMPANY_MAX_LEVEL))
    if level >= Catalogs.COMPANY_MAX_LEVEL then return 0 end
    local k = level - 1
    return math.floor(49 + 27 * k + k * k)
end

-- 公司经验来源：
--   · 活动结算（activity_*，见 ActivityCompanyExp）
--   · 回归结束（release_ended）
--   · 房间行为按小时计（practice_hour/lesson_hour/rest_hour，日程完成/加速结算时发放）
--   · 制作链单次完成（song_produced/recording_done/mv_done/album_made）
Catalogs.COMPANY_EXP_SOURCES = {
    activity_teaser = 60,
    activity_magazine = 50,
    activity_social = 25,
    activity_fansign = 70,
    show_settle = 25,
    release_ended = 150,
    practice_hour = 20,   -- 练习室训练 1 小时
    lesson_hour = 15,     -- 教学室上课 1 小时
    rest_hour = 6,        -- 休息室休息 1 小时
    song_produced = 40,   -- 制作完成一首歌（demo 就绪）
    recording_done = 30,  -- 录音完成一首
    mv_done = 35,         -- MV 拍摄完成一首
    album_made = 80,      -- 专辑制作完成入库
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

return Catalogs
