-- 拆分自 Data/Schema.lua：状态创建数据域（经 Schema 聚合导出）
local Schema = {}
Schema.STATE_VERSION = 3

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")

-- 跨模块依赖：复制所需函数引用到本模块表，保持函数体内部 Schema.* 调用不变
local SchemaIdol = require("IdolCompany.Data.SchemaIdol")
local SchemaStaff = require("IdolCompany.Data.SchemaStaff")
local SchemaSong = require("IdolCompany.Data.SchemaSong")
local SchemaTags = require("IdolCompany.Data.SchemaTags")
Schema.CreateIdol = SchemaIdol.CreateIdol
Schema.CreateStaff = SchemaStaff.CreateStaff
Schema.CreateSong = SchemaSong.CreateSong
Schema.AddConsumableTag = SchemaTags.AddConsumableTag
Schema.EnsureMoodTag = SchemaTags.EnsureMoodTag
Schema.EmptyTagInventory = SchemaTags.EmptyTagInventory

function Schema.CreateEmptyState(options)
    options = options or {}
    local now = options.now or Time.Now()
    Id.Reset()
    return {
        version = Schema.STATE_VERSION,
        companyId = Id.Next("company"),
        name = options.name or "LUMEN 方块娱乐",
        createdAt = now,
        now = now,
        lastTickAt = now,
        dayKey = Time.DayKey(now),
        resources = {
            -- 正式开局：偏紧，避免开局躺赢
            cash = options.cash or 120000,
            fans = options.fans ~= nil and math.max(0, tonumber(options.fans) or 0) or 0,
            inspiration = options.inspiration or 2,
            -- 星光：招募专用货币（登录/榜单/兑换获取，试镜开场消耗）
            starlight = options.starlight or 0,
        },
        -- 星光领取状态：按现实日期判定每日登录奖励与每日兑换上限
        starlight = {
            lastLoginDay = nil, -- 最近一次领取登录奖励的现实日期 YYYY-MM-DD
            exchangeDay = nil,  -- 最近一次兑换的现实日期
            exchangeCount = 0,  -- 当日已兑换次数
        },
        -- 装修礼包：打歌舞台获得一位时累计，由办公室经纪人处领取（随机下发未拥有家具/资金兜底）
        decorGiftPacks = 0,
        -- 加速道具背包（加速券：挂机行为加速消耗）
        speedUp = {
            items = {
                speed_5m = options.speed5m or 0,
                speed_10m = options.speed10m or 0,
                speed_30m = options.speed30m or 0,
                speed_60m = options.speed60m or 0,
            },
        },
        -- 看广告直通奖励：加速弹窗「看广告立即完成」每日计数（按现实日期重置）
        adBonus = {
            speedDay = nil,   -- 最近一次使用的现实日期 YYYY-MM-DD（跨天重置计数）
            speedCount = 0,   -- 当日已使用「看广告立即完成」次数
            -- 整容解锁：看广告后可编辑肤色/刘海/后发/眼睛等固定外形（一次性，永久生效）
            cosmeticUnlocked = false,
            -- 广告券：奖励型广告播放前可消耗 1 张直接跳过广告获得奖励（福利中心每日/永久奖励获取）
            adTickets = 0,
        },
        -- 看广告福利：每日福利（档位领取加速券，按现实日期重置）+ 永久福利（累计节点）
        welfare = {
            dailyDay = nil,       -- 每日福利所在现实日期 YYYY-MM-DD（跨天重置计数/领取）
            dailyCount = 0,       -- 今日已看广告数（0~7）
            dailyClaimed = {},    -- 今日已领取档位 { [1]=true, [3]=true, ... }
            totalCount = 0,       -- 永久累计看广告数
            totalClaimed = {},    -- 已领取永久节点 { [20]=true, [40]=true, ... }
            starDay = nil,        -- 最近领取每日星光奖励的现实日期（节点20解锁）
            ticketDay = nil,      -- 最近领取每日加速券的现实日期（节点40解锁）
        },
        rooms = {
            office = { id = "office", level = 1 },
            practice = {
                level = 1,
                rooms = {
                    { id = "practice_1", capacity = 6, teacherId = nil },
                },
            },
            studio = { id = "studio", level = 1 },
            classroom = { id = "classroom", level = 1 },
            lounge = {
                id = "lounge",
                level = 1,
                rooms = {
                    { id = "lounge_1", capacity = 6, decor = {} },
                },
            },
        },
        -- 公司成长：等级(1~30)/经验/评级(金/银/铜)
        company = {
            level = 1,
            exp = 0,
            rating = "bronze",
            lastRating = "bronze",
            ratingWeekKey = Time.WeekKey(now),
            weeklyScore = 0,
            weeklyScoreParts = { fans = 0, promo = 0, stage = 0 },
            ratingAt = now,
            ratingHistory = {},
        },
        idols = {},
        staff = {},
        teachers = {},
        groups = {},
        songs = {},
        albums = {},
        tags = Schema.EmptyTagInventory(),
        releases = {},
        activityShows = {},
        schedules = {},
        -- 模拟微博社区：全服共享趋势榜 + 公司微博动态（含网友评论）
        weibo = {
            hot = {},
            posts = {},
            _seq = 0,
            _trendAcc = 0,
            _postAcc = 0,
            trendSettlementAt = now,
        },
        audition = nil,
        rankings = {
            weekKey = Time.WeekKey(now),
        },
        notices = {},
        -- 每日经营报告：dayStats 累积当天涨粉，日切时归档进 dailyReports（办公室「公司概况」展示昨日数据）
        dayStats = {
            fanGain = 0,
            fanGainBySource = {},
        },
        dailyReports = {},
        flags = {},
        debugSpeed = 1,
    }
end

--- 开局粉丝：每个练习生独立随机 0~100（不均分固定值），并同步 resources.fans。
--- 同时按初始比例拆分路人/死忠（个人粉 = 路人粉 + 死忠粉）。
local function DistributeStartFans(state, _target)
    local total = 0
    local split = Catalogs.FAN_SPLIT.initial
    for _, idol in pairs(state.idols or {}) do
        local fans = math.random(0, 100)
        local loyal = MathUtil.Round(fans * split.loyal)
        idol.loyalFans = loyal
        idol.casualFans = fans - loyal
        idol.personalFans = fans
        idol.haters = 0
        total = total + fans
    end
    state.resources.fans = total
end

--- 正式开局：2 练习生 + 1 制作人，无赠曲，逼走主链路
function Schema.CreateOfficialStartState(options)
    options = options or {}
    options.cash = options.cash or 120000
    if options.fans == nil then options.fans = 0 end
    options.inspiration = options.inspiration or 2
    -- 初始星光：3，配合首日登录奖励共 4，可开 4 次普通试镜或攒高潜试镜
    options.starlight = options.starlight or 3
    local state = Schema.CreateEmptyState(options)

    -- 开局角色（练习生 + 制作人）也避让重名
    local usedNames = {}
    for i = 1, 2 do
        local idol = Schema.CreateIdol({
            boost = 0,
            rareChance = 0.1,
            gender = i == 1 and "F" or "M",
            roomId = "office",
            usedNames = usedNames,
        })
        state.idols[idol.id] = idol
        usedNames[idol.name] = true
    end
    -- 公司粉丝 = 全员个人粉之和：开局粉丝每人随机 0~100
    DistributeStartFans(state, options.fans)
    local producer = Schema.CreateStaff("producer", { boost = 0, usedNames = usedNames })
    state.staff[producer.id] = producer
    -- 少量普通词条起步；情绪只解锁，不养成
    for _, tag in ipairs({ Catalogs.GENRE_TAGS[1], Catalogs.GENRE_TAGS[2] }) do
        Schema.AddConsumableTag(state.tags, "genre", tag)
    end
    for _, tag in ipairs({ Catalogs.THEME_TAGS[1], Catalogs.THEME_TAGS[2] }) do
        Schema.AddConsumableTag(state.tags, "theme", tag)
    end
    for _, tag in ipairs({ Catalogs.TEXTURE_TAGS[1] }) do
        Schema.AddConsumableTag(state.tags, "texture", tag)
    end
    -- 情绪：免费（unlockFee=0）自动解锁，其余靠公司等级 + 资金解锁
    for _, def in ipairs(Catalogs.MOOD_TAGS) do
        if (def.unlockFee or 0) <= 0 then
            Schema.EnsureMoodTag(state.tags, def)
        end
    end
    return state
end

return Schema
