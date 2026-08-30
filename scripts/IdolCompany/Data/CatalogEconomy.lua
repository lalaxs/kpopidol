-- 拆分自 Data/Catalogs.lua：经济配置数据域（经 Catalogs 聚合导出）
local Catalogs = {}

-- 综艺/电台曝光量里程碑：每场结算按「(分数+难度×3)×系数×节目粉丝系数」得出收视/收听人次，
-- 各节目按生涯累计分档（对应 YouTube 播放量认证/综艺收视率/电台收听量）。
-- 节目表已移除，曝光里程碑现仅用于「杂志封面」销量里程碑（见 TrophyRoom）。
-- feePerThousandViewers —— 综艺出场费：收视人次变现单价（元/千人次）。
--   报名费是固定成本，低粉丝组合上综艺净亏（花钱买曝光涨粉），
--   粉丝量级上来后收视走高、出场费超过报名费开始赚钱（巨星靠通告费变现人气）。
--   参考值：公司粉 3000（新人）收视约 4.3 万 → 出场费约 4300 < 报名费 3000~5000（亏）；
--           公司粉 10 万收视约 10.6 万 → 约 1.06 万（赚）；500 万粉收视约 24.7 万 → 约 2.47 万/场。
Catalogs.EXPOSURE = {
    viewerCoef = 600,   -- 综艺每场收视系数
    listenerCoef = 600, -- 电台每场收听系数
    feePerThousandViewers = 100, -- 综艺出场费单价（元/千收视人次）
    tiers = {
        { id = "gold", label = "金色", threshold = 100000 },
        { id = "platinum", label = "铂金", threshold = 500000 },
        { id = "diamond", label = "钻石", threshold = 1000000 },
    },
}

-- 经济框架（M6+）：专辑是玩家主要收入引擎，日薪是轻量运营成本。
-- 目标：开局第一张专辑回归期（7天）收入数十万，摊到每天净入账几万到十几万。
Catalogs.ECONOMY = {
    salesBase = 75,            -- 销量基数，保证前期专辑每天都有可观流水
    salesQualityCoef = 0.10,   -- 质量对销量的区分度
    priceUnit = 20,            -- 专辑单价
    salesFanCoef = 0.30,       -- 销量带粉
}

-- 个人粉构成：个人粉 = 路人粉 + 死忠粉。
-- 路人粉：拉动音源与趋势增长；死忠粉：拉动专辑销量。
-- 各加粉来源的 路人/死忠 拆分比例（路人是大基数，死忠是购买力）。
Catalogs.FAN_SPLIT = {
    stage = { casual = 0.60, loyal = 0.40 },    -- 舞台吸路人也吸粉圈
    variety = { casual = 0.75, loyal = 0.25 },  -- 综艺以路人扩散为主
    radio = { casual = 0.65, loyal = 0.35 },    -- 电台兼顾路人和听众粉
    sales = { casual = 0.40, loyal = 0.60 },    -- 买专辑的偏死忠
    activity = { casual = 0.70, loyal = 0.30 }, -- 日常活动带路人
    trend = { casual = 0.80, loyal = 0.20 },    -- 热搜带路人为主
    initial = { casual = 0.70, loyal = 0.30 },  -- 开局新粉默认构成
}

-- 路人/死忠的加成强度：
--   casualStreamCoef：每 X 路人粉让音源日播放 +100%
--   loyalSalesCoef ：死忠粉销量加成基准（配合对数缩放：ln(1+死忠/X)，前 X 死忠约 +100%，之后收益递减）
--   trendCasualCoef：每 X 路人粉让趋势热度 +100%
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

-- 音源收入：每日按播放量变现（千次播放 X 元）。
-- 播放量模型见 MusicChartService.DailyStreams：路人粉拉动播放（fanMul），
-- 粉丝越多播放越高 → 音源收入越高，与专辑销量（死忠粉拉动）构成双收入引擎。
-- 量级参考（pricePerThousand=10）：新人回归期日播放约 3 万 → 收入 300（可忽略，不破坏开局）；
-- 500 万粉巨星回归期日播放可达数百万 → 收入数万，成为巨星团的主要现金流。
Catalogs.STREAM_REVENUE = {
    pricePerThousand = 10, -- 千次播放 10 元
}

-- 日薪随粉丝上涨：巨星身价机制。
--   当前日薪 = baseSalary（签约基础，由属性/天赋决定）+ fanBonus（粉丝加成）
--   fanBonus = coef × ln(1 + 个人粉 / base)，对数缩放与 FAN_GROWTH 同风格：
--   早期几乎无加成，粉丝量级上来后显著涨薪但收益递减，不会失控。
--   参考值（coef=8000, base=100000）：10万粉 +5550 / 100万粉 +19200 / 500万粉 +31450，
--   顶流偶像（500万粉）日薪约 3.5 万，巨星感明显且不影响「专辑是主收入引擎」的经济结构。
Catalogs.SALARY_FAN = {
    coef = 8000,       -- 加成系数
    base = 100000,     -- 对数缩放基数
    notifyDelta = 100, -- 日切时单偶像日薪变化达到该值才推送通知（防刷屏）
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

return Catalogs
