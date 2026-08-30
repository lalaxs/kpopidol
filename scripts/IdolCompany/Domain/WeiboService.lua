--[[
  WeiboService — 模拟微博社区领域服务
  职责：
    1. 公司微博动态：出道/回归公开时模拟发一条公司微博，随时间追加网友评论
    2. 网友反馈评论：把「谁人气高 / 谁发挥不好 / 哪首歌不好 / 哪个舞台不好」
       翻译成模拟网友评论，反馈给玩家
    3. 热搜榜（趋势）：完全由游戏事件驱动
       - 不同事件词条共存上榜（同一玩家多团、不同玩家的事件互不顶替）
       - 同一事件重复触发只刷新热度，不刷屏
       - 竞争体现在有限的榜容量（Top N）+ 热度衰减：
         热度弱者被挤出榜，旧热搜随时间让位给新事件
       - 多人模式下由服务端维护全局共享热搜榜，所有玩家看到同一张榜
  纯领域逻辑，无 UI / 无网络；由 ReleaseService / PromotionService 在事件点调用。
]]

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local Shared = require("IdolCompany.Domain.Shared")
local NetizenNames = require("IdolCompany.Domain.NetizenNames")

local WeiboService = {}

local MAX_HOT = 30           -- 热搜榜容量（竞争名额）
local HOT_MIN_HEAT = 8       -- 新候选热度低于该值不入榜（事件太弱不值得上榜）
local HOT_LIVE_HEAT = 4      -- 热度衰减到该值以下出榜
-- 热度生命周期衰减（模拟真实热搜「爆发→维持→冷却」）：
-- 衰减速率随在榜时长分段递增，同时热度越高衰减越慢（大事件持久）。
-- 整体节奏：中等热搜约 12 小时出榜，12 小时内完成一大轮换代。
-- 阶段阈值（游戏小时）：发酵期 <1h、活跃期 1~4h、冷却期 4~8h、尾声 >=8h
local HOT_AGE_STAGES = {
    { maxHours = 1,  rate = 0.03 },  -- 发酵期：刚上热搜，讨论短暂发酵
    { maxHours = 4,  rate = 0.08 },  -- 活跃期：快速降温
    { maxHours = 8,  rate = 0.18 },  -- 冷却期：加速下降
    { maxHours = nil, rate = 0.30 }, -- 尾声：快速过气
}
local MAX_COMMENTS = 10      -- 单条微博评论固定 10 条（发布时一次性生成；超出按最旧裁掉）
local MAX_POSTS = 500        -- 微博流保护性上限（实际不限制：正常游玩不会触到，仅防御极端数据膨胀）
-- 评论区持久化窗口见 Schema.TrimWeiboCommentsForSave（仅最近 30 帖保留评论，更旧的可确定性重建）

-- ===== 确定性随机源（讨论串生成专用） =====
-- 同一热搜的讨论串要求任何会话打开都一致：用基于条目稳定标识的 LCG 替代全局随机。
-- 接口与 math.random 完全兼容：rng() → [0,1)；rng(n) → [1,n]；rng(a,b) → [a,b]。
local DeterministicRng = {}
DeterministicRng.__index = DeterministicRng
function DeterministicRng.New(seedStr)
    local state = 0
    seedStr = tostring(seedStr or "")
    for i = 1, #seedStr do
        state = (state * 33 + string.byte(seedStr, i)) % 2147483647
    end
    if state == 0 then state = 123456789 end
    return setmetatable({ _state = state }, DeterministicRng)
end
function DeterministicRng:__call(a, b)
    self._state = (self._state * 1103515245 + 12345) % 2147483647
    local u = self._state / 2147483647
    if a == nil then return u end
    if b == nil then return math.floor(u * a) + 1 end
    return math.floor(u * (b - a + 1)) + a
end

-- 个人趋势对心情的影响（每 10 分钟结算一次，SettleTrendEffects 与 tips 展示共用）
local TREND_MOOD_PER_TICK = {
    good = 0.3,  -- 好趋势：心情 +0.3 / 10分钟（+1.8 / 小时）
    bad = -0.6,  -- 坏趋势：心情 -0.6 / 10分钟（-3.6 / 小时）
}

-- 清理旧档/缓存中残留的默认热搜假数据（source == "default"），
-- 热搜榜只保留真实玩家事件构成的条目。
local function PurgeDefaultHotTopics(wb)
    if wb.defaultHotPurged then return end
    wb.defaultHotPurged = true
    if type(wb.hot) ~= "table" then return end
    local list = {}
    local removed = 0
    for _, item in ipairs(wb.hot) do
        if tostring(item.source or "") == "default" then
            removed = removed + 1
        else
            table.insert(list, item)
        end
    end
    if removed > 0 then
        wb.hot = list
        print("[WEIBO] 已清理残留的默认热搜假数据 " .. tostring(removed) .. " 条。")
    end
end

function WeiboService.InitializeDefaultHot(board)
    board = board or { entries = {}, _seq = 0 }
    board.entries = board.entries or board.hot or {}
    PurgeDefaultHotTopics(board)
    return board
end

local function EnsureState(sim)
    if not sim.state.weibo then
        sim.state.weibo = {
            hot = {},
            posts = {},
            _seq = 0,
            _trendAcc = 0,
            _postAcc = 0,
            trendSettlementAt = tonumber(sim.state.now) or 0,
        }
    end
    local wb = sim.state.weibo
    wb.hot = wb.hot or {}
    wb.posts = wb.posts or {}
    wb._seq = tonumber(wb._seq) or 0
    -- 热搜运营共享冷却：玩家对任意热搜做加热/压热搜后，所有热搜在冷却期内均不可再运营
    wb.trendOpAt = tonumber(wb.trendOpAt) or 0
    wb._trendAcc = tonumber(wb._trendAcc) or 0
    wb._postAcc = tonumber(wb._postAcc) or 0
    wb.trendSettlementAt = tonumber(wb.trendSettlementAt) or tonumber(sim.state.now) or 0
    PurgeDefaultHotTopics(wb)
    return wb
end

local function Pick(list)
    list = list or {}
    if #list <= 0 then return "" end
    return list[math.random(1, #list)]
end

--- 占位符填充：{key} → value
local function Fill(template, vars)
    local text = tostring(template or "")
    for key, value in pairs(vars or {}) do
        text = text:gsub("{" .. key .. "}", tostring(value or ""))
    end
    return text
end

local function NetizenName()
    return NetizenNames.Generate()
end

local function HotEntryKey(entry)
    if entry.eventKey and entry.eventKey ~= "" then return tostring(entry.eventKey) end
    return table.concat({
        tostring(entry.ownerId or "local"),
        tostring(entry.source or "event"),
        tostring(entry.groupId or ""),
        tostring(entry.releaseId or ""),
        tostring(entry.songId or ""),
        tostring(entry.targetType or ""),
        tostring(entry.targetId or ""),
        tostring(entry.text or ""),
    }, "|")
end

--- 热搜排序比较器：热度降序，同热度按 id 稳定排序（GetHotSearch / SortAndTrim 共用一份）
local function HotSortComparator(a, b)
    local ha, hb = tonumber(a.heat) or 0, tonumber(b.heat) or 0
    if ha == hb then return tostring(a.id or "") < tostring(b.id or "") end
    return ha > hb
end

local function NextHotId(board)
    board._seq = (tonumber(board._seq) or 0) + 1
    return "hot_" .. tostring(board._seq)
end

local function HotTopic(kind, vars)
    local template = (Catalogs.WEIBO_HOT_TOPICS or {})[kind] or "{group}"
    return Fill(template, vars)
end

--- 公司微博统一发布：创建微博并插入流（正文自动拼接「#组合名#」话题标签）。
-- kind：debut/comeback/show/magazine
-- opts：{ albumTitle, releaseId, likesBase }
local function InsertPost(sim, kind, text, group, opts)
    opts = opts or {}
    local fanFactor = 1 + math.min(2, (group.groupFans or 0) / 20000)
    local likes = MathUtil.Round((opts.likesBase or 6000) * fanFactor)
    local post = {
        id = Id.Next("wbpost"),
        kind = kind,
        source = opts.source or kind,
        ownerId = sim.ownerId or "local",
        groupId = group.id,
        groupName = group.name,
        albumTitle = opts.albumTitle,
        releaseId = opts.releaseId,
        songId = opts.songId,
        songTitle = opts.songTitle,
        showName = opts.showName,
        magazineName = opts.magazineName,
        groupStyle = opts.groupStyle or group.groupStyle,
        tone = opts.tone,
        feedback = opts.feedback,
        text = text .. " #" .. group.name .. "#",
        at = sim.state.now,
        likes = likes,
        reposts = MathUtil.Round(likes * (0.2 + math.random() * 0.3)),
        comments = {},
    }
    local wb = EnsureState(sim)
    table.insert(wb.posts, 1, post)
    while #wb.posts > MAX_POSTS do
        table.remove(wb.posts)
    end
    -- 评论固定 10 条：发布时一次性刷出（不随时间追加，也不等打开弹窗懒加载）；
    -- 后续事件追加的定向评论（如出道成员点评）会按最旧裁掉补位，总数保持 10
    WeiboService.EnsurePostComments(sim, post, MAX_COMMENTS)
    -- 存档瘦身：仅最近 POST_COMMENTS_PERSIST 条微博保留评论区，更旧的清空
    -- （玩家打开旧帖时 EnsurePostComments 会按需重新补齐，数据可确定性重建）
    Schema.TrimWeiboCommentsForSave(wb)
    return post
end

--- 成员基础关注度：人气（主导）+ Part 曝光 + 属性辅助，不含特质加成。
-- MemberFeedbackScore（含特质，出道/回归点评选人）与个人趋势热度输入
-- （WeiboEvents 的 AmbientAttention，经 deps 注入）共用同一份权重，避免两处调参漂移。
local function MemberAttentionBase(idol, release)
    local stats = idol.stats or {}
    local avg = ((stats.vocal or 50) + (stats.dance or 50) + (stats.stage or 50)
        + (stats.rap or 50) + (stats.looks or 50)) / 5
    -- 粉丝人气：讨论基数的主导（0~38 分，600 粉封顶）
    local fansScore = math.min(1, (idol.personalFans or 0) / 600) * 38
    -- Part 曝光：镜头越多越容易被讨论（0~18 分）
    local partScore = math.max(0, math.min(100, (release and release.parts and release.parts[idol.id]) or 0)) * 0.18
    -- 实力辅助：表现好有一点加成，但不是主导（约 5~12 分）
    local skillScore = avg * 0.12
    return fansScore + partScore + skillScore
end

--- 成员关注度：被讨论的潜力（话题性）= 基础关注度 + 天赋趋势加成。
-- 现实逻辑：人气（粉丝量）是讨论度的主导——实力差但人气高的明星照样被大量讨论；
-- 实力只是微量辅助（实力强有一点加成），Part 曝光带来镜头关注。
-- 范围约 5~74 分，门槛见各调用处 attentionMin。
local function MemberFeedbackScore(sim, idol, release)
    -- 天赋：个人趋势热度加减（舞台怪物/死忠磁铁 +，弱不禁风/冒失鬼 +，冷面等见各自 effects）
    return MemberAttentionBase(idol, release) + Shared.TraitSum(idol.traits, "trendScore")
end

--- 按「评论基调 × 热搜舆论方向」计算赞/踩，模拟真实舆论反差：
-- 好评（praise）：
--   坏趋势下（逆风力挺）：赞也较多（粉丝抱团）、被踩很多（路人反感）
--   好趋势下（顺风）：赞多；其中 ~30% 为「无脑夸」→ 赞多 + 被踩很多（路人觉得水军）
--   中性：赞中等、踩少
-- 差评（critic）：
--   坏趋势下（顺势）：赞多、踩少 —— 大众共识
--   好趋势下（逆风黑）：赞少、被踩很多（粉丝团建）
--   中性：赞中等、踩少量
-- 中性评论：不参与舆论反差，赞踩温和
---@param rndFn function? math.random 兼容随机源（nil 用全局 math.random；讨论串生成传确定性 RNG）
local function RollCommentLikes(base, tone, trendTone, rndFn)
    local rnd = rndFn or math.random
    local u = rnd()
    local likes, dislikes
    if tone == "praise" then
        if trendTone == "bad" then
            likes = base * (0.8 + u * 0.6)          -- 逆风力挺：粉丝点赞也多
            dislikes = base * (0.8 + rnd() * 1.2) -- 被踩很多
        elseif trendTone == "good" then
            likes = base * (1.1 + u * 0.7)
            if rnd() < 0.3 then
                dislikes = base * (0.8 + rnd() * 0.8) -- 无脑夸被踩
            else
                dislikes = base * rnd() * 0.2
            end
        else
            likes = base * (0.8 + u * 0.6)
            dislikes = base * rnd() * 0.2
        end
    elseif tone == "critic" then
        if trendTone == "bad" then
            likes = base * (1.2 + u * 0.8)          -- 顺势差评：赞多
            dislikes = base * rnd() * 0.3      -- 踩少
        elseif trendTone == "good" then
            likes = base * (0.4 + u * 0.4)          -- 逆风黑：赞少
            dislikes = base * (0.6 + rnd() * 1.0) -- 被踩很多
        else
            likes = base * (0.8 + u * 0.6)
            dislikes = base * (0.3 + rnd() * 0.4)
        end
    else
        likes = base * (0.6 + u * 0.6)
        dislikes = base * rnd() * 0.25
    end
    return MathUtil.Round(math.max(10, likes)), MathUtil.Round(math.max(0, dislikes))
end

--- 单条模拟评论
--- likeBase：微博总点赞，评论基准赞按其 5%~50% 生成
--- trendTone：当前热搜/事件的舆论方向（"good"/"bad"/nil），决定赞踩反差
local function MakeComment(poolKey, vars, tone, topic, idolId, songId, likeBase, trendTone)
    local pool = (Catalogs.WEIBO_COMMENTS or {})[poolKey]
    local text = Fill(Pick(pool), vars)
    local base
    if likeBase and likeBase > 0 then
        base = likeBase * (0.05 + math.random() * 0.45)
    else
        base = math.random(20, 8000)
    end
    local likes, dislikes = RollCommentLikes(base, tone or "neutral", trendTone)
    return {
        id = Id.Next("wbcmt"),
        author = NetizenName(),
        text = text,
        likes = likes,
        dislikes = dislikes,
        at = 0,
        tone = tone or "neutral",
        topic = topic or "general",
        idolId = idolId,
        songId = songId,
        feedback = vars and vars.feedback,
    }
end

local function AppendComments(post, comments, now)
    for _, comment in ipairs(comments or {}) do
        if comment then
            comment.at = comment.at or now or 0
            table.insert(post.comments, comment)
        end
    end
    while #post.comments > MAX_COMMENTS do
        table.remove(post.comments, 1)
    end
end

--- 按热度降序返回热搜榜，附带 rank 序号。
-- 返回条目为浅拷贝（rank 只写在副本上），避免展示层字段污染持久化 state。
function WeiboService.GetHotSearch(sim)
    local wb = EnsureState(sim)
    local list = {}
    for _, item in ipairs(wb.hot or {}) do
        local copy = {}
        for key, value in pairs(item) do copy[key] = value end
        table.insert(list, copy)
    end
    table.sort(list, HotSortComparator)
    for index, item in ipairs(list) do
        item.rank = index
    end
    return list
end

--- 公司微博流：新的在前
function WeiboService.GetPosts(sim)
    local wb = EnsureState(sim)
    return wb.posts or {}
end

--- 某组合/某回归相关的趋势热度合计（趋势热度评分轴数据源）。
--- 匹配组合维（出道/回归/舞台热搜、成员趋势等）与回归维（专辑/主打话题）。
function WeiboService.GroupHotHeat(sim, groupId, releaseId)
    local wb = EnsureState(sim)
    local total = 0
    for _, item in ipairs(wb.hot or {}) do
        if (groupId and item.groupId and item.groupId == groupId)
            or (releaseId and item.releaseId and item.releaseId == releaseId) then
            total = total + (tonumber(item.heat) or 0)
        end
    end
    return total
end

--- 按发行计划定位对应微博
function WeiboService.FindPostByRelease(sim, releaseId)
    local wb = EnsureState(sim)
    local fallback
    for _, post in ipairs(wb.posts or {}) do
        if post.releaseId == releaseId then
            if post.kind == "debut" or post.kind == "comeback" then
                return post
            end
            fallback = fallback or post
        end
    end
    return fallback
end

--- 查询某偶像当前在榜的个人趋势（心情变化来源，供档案弹窗感叹号 tips 使用）
function WeiboService.GetIdolTrends(sim, idolId)
    local wb = EnsureState(sim)
    local source = wb.hot or {}
    if sim._hotBoardProvider then
        source = sim._hotBoardProvider() or {}
    end
    local trends = {}
    for _, item in ipairs(source) do
        if item.targetType == "idol" and item.targetId == idolId
            and (item.tone == "good" or item.tone == "bad") then
            table.insert(trends, {
                id = item.id,
                text = item.text,
                tone = item.tone,
                heat = tonumber(item.heat) or 0,
                detail = item.detail,
                moodPerTick = TREND_MOOD_PER_TICK[item.tone] or 0,
            })
        end
    end
    return trends
end

--- 热搜话题讨论串参数：约 20 条，60% 主角向 / 40% 团体歌曲向。
local TOPIC_THREAD_COUNT = 20
local TOPIC_LEAD_RATIO = 0.6
-- 讨论串缓存版本号：生成逻辑升级后（如评论池/计划调整），旧缓存自动失效重建
local TOPIC_THREAD_VERSION = 4

-- 角色 → 赞踩基调（配合 RollCommentLikes 与热搜 tone 形成真实舆论反差）
local TOPIC_ROLE_TONE = {
    fan_control = "praise",
    fan_praise = "praise",
    fan_defend = "praise",
    fan_staff = "praise",
    fan_mom = "praise",
    passerby = "praise",
    passerby_curious = "neutral",
    passerby_roast = "critic",
    hater = "critic",
    fan_doubter = "critic",
    pundit = "neutral",
    fun = "neutral",
    anti_hot = "neutral",
    marketing = "neutral",
    song_review = "neutral",
    song_dims = "neutral",
    emergence = "neutral",
    group_style = "neutral",
    trait_focus = "neutral",
}

-- 角色 → 昵称风格（名字与身份匹配，但每次随机抽取，不绑定固定账号）
local TOPIC_NAME_STYLE = {
    fan_control = "fan", fan_praise = "fan", fan_defend = "fan", fan_doubter = "fan",
    fan_staff = "fan", fan_mom = "fan",
    passerby = "passerby", passerby_curious = "passerby", passerby_roast = "passerby",
    hater = "hater", pundit = "pundit", fun = "fun", anti_hot = "anti", marketing = "marketing",
    song_review = "passerby", song_dims = "passerby", emergence = "passerby", group_style = "passerby", trait_focus = "passerby",
}

-- 会话级昵称近期去重已由 NetizenNames 模块统一维护（见 NetizenNames.lua）

--- 按角色风格抽昵称（名字与身份匹配，但每次随机，不绑定固定账号）
---@param rnd function math.random 兼容随机源（nil 用全局）
local function TopicNetizenName(role, rnd)
    local style = TOPIC_NAME_STYLE[role] or "passerby"
    return NetizenNames.GenerateForStyle(style, rnd)
end

--- 按权重抽取一个角色
---@param rnd function math.random 兼容随机源（nil 用全局）
local function WeightedRolePick(roles, rnd)
    local total = 0
    for _, r in ipairs(roles or {}) do
        total = total + (tonumber(r.weight) or 1)
    end
    if total <= 0 then return nil end
    local rndFn = rnd or math.random
    local roll = rndFn() * total
    for _, r in ipairs(roles or {}) do
        roll = roll - (tonumber(r.weight) or 1)
        if roll <= 0 then return r.role end
    end
    return roles[#roles].role
end

--- 模板占位符是否都有可用值（对象缺失的模板直接跳过，避免出现空书名号）
local function TemplateReady(text, ctx)
    for key in tostring(text):gmatch("%{(%w+)%}") do
        local value = ctx[key]
        if value == nil or value == "" then return false end
    end
    return true
end

--- 特殊角色动态池：song_review/emergence 按歌曲数值分档（需本地 song 数据，无则降级）；
--- song_dims 按四维组合分档（优先用热搜持久化的 dimsPoolKeys）；
--- group_style/trait_focus 已由 TopicContext 直接给出文本。
---@param rnd function math.random 兼容随机源（nil 用全局；讨论串生成传确定性 RNG）
local function RolePool(role, ctx, rnd)
    if role == "song_review" then
        if ctx.song == "" or ctx.qualityBand == "" then return nil end
        return (Catalogs.WEIBO_SONG_REVIEW or {})[ctx.qualityBand]
    end
    if role == "song_dims" then
        local keys = ctx.dimsPoolKeys
        if ctx.song == "" or type(keys) ~= "table" or #keys == 0 then return nil end
        return (Catalogs.WEIBO_SONG_DIMS_REVIEW or {})[keys[(rnd or math.random)(1, #keys)]]
    end
    if role == "emergence" then
        if ctx.song == "" or ctx.emergenceBand == "" then return nil end
        return (Catalogs.WEIBO_EMERGENCE_FEEDBACK or {})[ctx.emergenceBand]
    end
    return (Catalogs.WEIBO_TOPIC_ROLES or {})[role]
end

--- 热搜评论对象上下文：解析热搜条目的团体/主角成员/歌曲/专辑及数值反馈来源。
--- 团名/歌名/专辑名/风格优先用条目持久化字段（默认热搜、跨服热搜不依赖本地 state）；
--- 涌现与质量反馈需要本地 song（song.emergenceBonus / song.quality），无本地数据时置 -1 哨兵降级。
---@param rnd function math.random 兼容随机源（nil 用全局；讨论串生成传确定性 RNG）
local function TopicContext(sim, item, rnd)
    local rndFn = rnd or math.random
    local ctx = {
        group = "", member = "", song = "", album = "",
        style = "", focus = "",
        qualityBand = "", emergenceBand = "",
        dimsPoolKeys = {},
    }
    local state = sim and sim.state or {}
    local group
    if item.groupId then group = state.groups and state.groups[item.groupId] end
    if not group and item.targetType == "group" and item.targetId then
        group = state.groups and state.groups[item.targetId]
    end
    ctx.group = item.groupName or (group and group.name) or ""
    local styleKey = item.groupStyle or (group and group.groupStyle) or "pure"
    local stylePool = (Catalogs.WEIBO_GROUP_STYLE or {})[styleKey]
    if stylePool and #stylePool > 0 then
        ctx.style = stylePool[rndFn(1, #stylePool)]
    end
    local idol
    if item.targetType == "idol" and item.targetId then
        idol = state.idols and state.idols[item.targetId]
    end
    if idol then
        ctx.member = idol.name or ""
        local focusPool
        if type(idol.traits) == "table" then
            for _, traitId in ipairs(idol.traits) do
                local pool = (Catalogs.WEIBO_TRAIT_FOCUS or {})[traitId]
                if pool then focusPool = pool break end
            end
        end
        if not focusPool then focusPool = { "状态是真的好" } end
        ctx.focus = focusPool[rndFn(1, #focusPool)] or ""
    elseif item.memberName then
        ctx.member = item.memberName
    end
    local song
    if item.songId then
        song = state.songs and state.songs[item.songId]
    elseif item.releaseId then
        local release = state.releases and state.releases[item.releaseId]
        if release and release.titleSongId then
            song = state.songs and state.songs[release.titleSongId]
        end
    end
    ctx.song = item.songTitle or (song and song.title) or ""
    local feedback = item.feedback or {}
    ctx.qualityBand = feedback.qualityBand or ""
    ctx.emergenceBand = feedback.emergenceBand or ""
    ctx.dimsPoolKeys = (type(feedback.dimsPoolKeys) == "table") and feedback.dimsPoolKeys or {}
    if song then
        ctx.qualityBand = ctx.qualityBand ~= "" and ctx.qualityBand or (tonumber(song.quality) or 0) >= 78 and "hot" or ((tonumber(song.quality) or 0) <= 56 and "weak" or "mid")
        ctx.emergenceBand = ctx.emergenceBand ~= "" and ctx.emergenceBand or (tonumber(song.emergenceBonus) or 0) >= 15 and "high" or ((tonumber(song.emergenceBonus) or 0) >= 11 and "mid" or "miss")
        if #ctx.dimsPoolKeys == 0 then
            ctx.dimsPoolKeys = Catalogs.DimsFeedbackKeys(song.dims)
        end
    end
    ctx.album = item.albumTitle or ""
    if ctx.album == "" and item.releaseId then
        local release = state.releases and state.releases[item.releaseId]
        if release then ctx.album = release.title or "" end
    end
    return ctx
end

--- 热搜话题讨论：点击热搜后展示的网友讨论串。
--- 按热搜类型评论构成计划生成约 20 条：60% 主角向（针对成员/团体），40% 团体/歌曲向
--- 讨论串缓存 key：优先事件 key/id，伪条目（EnsurePostComments）按对象维度拼接
local function ThreadCacheKey(item)
    if item.eventKey and item.eventKey ~= "" then return "evt_" .. tostring(item.eventKey) end
    if item.eventId and item.eventId ~= "" then return "evt_" .. tostring(item.eventId) end
    if item.id then return "id_" .. tostring(item.id) end
    return "obj_" .. table.concat({
        tostring(item.kind or ""), tostring(item.source or ""),
        tostring(item.groupId or ""), tostring(item.releaseId or ""),
        tostring(item.songId or ""), tostring(item.targetType or ""),
        tostring(item.targetId or ""),
    }, "|")
end

--- （歌曲质量、涌现配方、团体风格、整体评价）；歌曲相关热搜注入涌现与质量反馈。
function WeiboService.EnsureTopicThread(sim, item)
    if not item then return {} end
    -- 讨论串缓存本地化：存 state.weibo._threadCache（不入存档/共享快照，按需重建）。
    -- 带版本号：生成逻辑升级时旧缓存自动失效重建。
    local wb = EnsureState(sim)
    wb._threadCache = wb._threadCache or {}
    local cacheKey = ThreadCacheKey(item)
    local cached = wb._threadCache[cacheKey]
    if type(cached) == "table" and #cached > 0
        and cached._version == TOPIC_THREAD_VERSION then
        return cached
    end
    -- 确定性随机源：同一热搜（同 cacheKey）任何会话生成的讨论串完全一致
    local rng = DeterministicRng.New(cacheKey)

    -- 兼容：热搜自带纯文本讨论池（旧字段）时直接从中抽取
    if type(item.topicComments) == "table" and #item.topicComments > 0 then
        local thread = {}
        local used = {}
        local heatBase = math.max(1, tonumber(item.heat) or 50) * 100
        local guard = 0
        while #thread < TOPIC_THREAD_COUNT and guard < TOPIC_THREAD_COUNT * 8 do
            guard = guard + 1
            local line = item.topicComments[rng(1, #item.topicComments)]
            if line and not used[line] then
                used[line] = true
                local base = heatBase * (0.5 + rng() * 1.5)
                local likes, dislikes = RollCommentLikes(base, "neutral", item.tone, rng)
                table.insert(thread, {
                    author = TopicNetizenName(nil, rng),
                    text = line,
                    likes = likes,
                    dislikes = dislikes,
                    tone = "neutral",
                    topic = "general",
                })
            end
        end
        thread._version = TOPIC_THREAD_VERSION
        wb._threadCache[cacheKey] = thread
        return thread
    end

    -- 事件类型选计划：kind 优先（默认热搜等显式指定），回退 source（提交时的事件来源）
    local planKey = item.kind or item.source
    local planName = (Catalogs.WEIBO_TOPIC_KIND_PLANS or {})[planKey] or "default"
    local plan = (Catalogs.WEIBO_TOPIC_PLANS or {})[planName] or {}
    local ctx = TopicContext(sim, item, rng)
    local feedback = item.feedback or {}
    ctx.style = ""
    local styleKey = feedback.styleKey or item.groupStyle
    local stylePool = (Catalogs.WEIBO_GROUP_STYLE or {})[styleKey]
    if stylePool and #stylePool > 0 then
        ctx.style = stylePool[rng(1, #stylePool)]
    end
    local thread = {}
    local used = {}
    local heatBase = math.max(1, tonumber(item.heat) or 50) * 100
    local guard = 0
    local made = 0
    while made < TOPIC_THREAD_COUNT and guard < TOPIC_THREAD_COUNT * 8 do
        guard = guard + 1
        local side = rng() < TOPIC_LEAD_RATIO and plan.lead or plan.support
        local role = WeightedRolePick(side, rng)
        if not role then break end
        local text
        if role == "group_style" then
            text = ctx.style
        elseif role == "trait_focus" then
            text = ctx.focus
        else
            local pool = RolePool(role, ctx, rng)
            if not pool or #pool == 0 then
                pool = (Catalogs.WEIBO_TOPIC_ROLES or {}).fun or {}
            end
            text = pool[rng(1, #pool)]
        end
        if text == nil or text == "" then
            local fallback = (Catalogs.WEIBO_TOPIC_ROLES or {}).fun or {}
            text = fallback[rng(1, #fallback)]
        end
        if text and not used[text] and TemplateReady(text, ctx) then
            used[text] = true
            text = Fill(text, {
                group = ctx.group,
                member = ctx.member,
                song = ctx.song,
                album = ctx.album,
            })
            local base = math.max(1, tonumber(item.heat) or 50) * 100
            local tone = TOPIC_ROLE_TONE[role] or "neutral"
            local likes, dislikes = RollCommentLikes(base, tone, item.tone, rng)
            table.insert(thread, {
                author = TopicNetizenName(role, rng),
                text = text,
                likes = likes,
                dislikes = dislikes,
                tone = tone,
                topic = role,
            })
            made = made + 1
        end
    end
    thread._version = TOPIC_THREAD_VERSION
    wb._threadCache[cacheKey] = thread
    return thread
end

--- 微博评论区补足：确保至少 minCount 条评论（打开微博弹窗时调用）。
--- 不足时复用热搜生态位引擎补齐（角色话术 + 涌现/歌曲反馈），不再用通用吃瓜池。
function WeiboService.EnsurePostComments(sim, post, minCount)
    if not post then return end
    minCount = math.max(1, tonumber(minCount) or 10)
    local comments = post.comments
    if type(comments) ~= "table" then
        comments = {}
        post.comments = comments
    end
    if #comments >= minCount then return end
    -- 构造伪热搜条目，复用生态位讨论串引擎（60% 主角向 / 40% 团体歌曲向）
    local pseudoItem = {
        kind = (post.kind == "show" and (post.source == "stage_low" and "stage_low" or "stage_high"))
            or (post.kind == "magazine" and "magazine")
            or (post.kind == "debut" and "debut")
            or (post.kind == "comeback" and "comeback")
            or "default",
        source = post.source,
        groupId = post.groupId,
        releaseId = post.releaseId,
        songId = post.songId,
        groupName = post.groupName,
        songTitle = post.songTitle,
        albumTitle = post.albumTitle,
        groupStyle = post.groupStyle,
        memberName = post.memberName,
        tone = post.tone or "good",
        feedback = post.feedback,
        heat = math.max(1, MathUtil.Round((post.likes or 6000) / 100)),
    }
    local thread = WeiboService.EnsureTopicThread(sim, pseudoItem)
    -- 补足赞踩也用确定性随机源（基于帖子 id），同一帖子任何会话补齐结果一致
    local rng = DeterministicRng.New("post_" .. tostring(post.id or post.kind or ""))
    local used = {}
    for _, c in ipairs(comments) do
        used[c.text] = true
    end
    local guard = 0
    for _, c in ipairs(thread) do
        if #comments >= minCount then break end
        guard = guard + 1
        if guard > 80 then break end
        if c.text and not used[c.text] then
            used[c.text] = true
            local likes, dislikes = RollCommentLikes(
                math.max(1, tonumber(post.likes) or 6000) * (0.05 + rng() * 0.45),
                c.tone, post.tone, rng)
            local postLikes = math.max(1, tonumber(post.likes) or 6000)
            likes = math.min(postLikes * 0.65, math.max(postLikes * 0.02, likes))
            table.insert(comments, {
                id = Id.Next("wbcmt"),
                author = c.author,
                text = c.text,
                likes = likes,
                dislikes = dislikes,
                tone = c.tone,
                topic = c.topic,
                at = sim.state.now,
            })
        end
    end
    while #comments > MAX_COMMENTS do
        table.remove(comments, 1)
    end
end

--- 向热搜榜提交一个事件候选（核心规则）。
-- board：热搜容器，读取 board.hot（数组）
-- candidate：{ text, heat, source, at, groupId, releaseId, ownerId?, detail? }
-- 规则：
--   1. 同一事件重复触发（同 source 且同 text）→ 刷新热度与时间，不新增词条
--   2. 不同词条（同一玩家的其他团体 / 其他玩家的事件）→ 共存上榜，互不顶替
--   3. 热度低于 HOT_MIN_HEAT 的新词条不入榜（事件太弱）
--   4. 竞争体现在有限的榜容量：按热度排序取前 MAX_HOT，弱者被自然挤出
function WeiboService.ApplyHotEntry(board, candidate)
    board = board or {}
    local entries = board.hot or board.entries
    if type(entries) ~= "table" then
        entries = {}
        board.hot = entries
    end
    if not candidate then return nil end
    local heat = tonumber(candidate.heat) or 0
    local source = tostring(candidate.source or "event")
    local text = tostring(candidate.text or "")

    -- 同一事件重复触发：刷新热度与时间，不新增词条
    for _, item in ipairs(entries) do
        if HotEntryKey(item) == HotEntryKey(candidate) then
            item.heat = math.max(item.heat or 0, heat)
            item.peakHeat = math.max(tonumber(item.peakHeat) or 0, heat)
            item.at = candidate.at
            item.groupId = candidate.groupId or item.groupId
            item.releaseId = candidate.releaseId or item.releaseId
            item.songId = candidate.songId or item.songId
            item.kind = candidate.kind or item.kind
            item.groupName = candidate.groupName or item.groupName
            item.groupStyle = candidate.groupStyle or item.groupStyle
            item.songTitle = candidate.songTitle or item.songTitle
            item.albumTitle = candidate.albumTitle or item.albumTitle
            item.memberName = candidate.memberName or item.memberName
            item.detail = candidate.detail or item.detail
            item.tone = candidate.tone or item.tone
            item.targetType = candidate.targetType or item.targetType
            item.targetId = candidate.targetId or item.targetId
            item.ownerId = candidate.ownerId or item.ownerId
            item.feedback = candidate.feedback or item.feedback
            item.eventKey = candidate.eventKey or item.eventKey
            item.eventId = candidate.eventId or item.eventId
            item.activeSince = math.min(tonumber(item.activeSince) or tonumber(item.at) or candidate.at or 0,
                tonumber(candidate.activeSince) or tonumber(candidate.at) or 0)
            WeiboService.SortAndTrim(entries)
            return item
        end
    end

    -- 新词条：事件太弱不值得上榜
    if heat < HOT_MIN_HEAT then return nil end
    local item = {
        id = NextHotId(board),
        eventId = candidate.eventId or candidate.eventKey,
        -- rank 为展示字段，仅由 GetHotSearch 写在返回副本上，不落 state/存档
        text = text,
        heat = heat,
        source = source,
        at = candidate.at,
        groupId = candidate.groupId,
        releaseId = candidate.releaseId,
        songId = candidate.songId,
        kind = candidate.kind,
        groupName = candidate.groupName,
        groupStyle = candidate.groupStyle,
        songTitle = candidate.songTitle,
        albumTitle = candidate.albumTitle,
        memberName = candidate.memberName,
        ownerId = candidate.ownerId,
        eventKey = candidate.eventKey,
        activeSince = candidate.activeSince or candidate.at,
        detail = candidate.detail,
        tone = candidate.tone,
        targetType = candidate.targetType,
        targetId = candidate.targetId,
        feedback = candidate.feedback,
    }
    table.insert(entries, item)
    WeiboService.SortAndTrim(entries)
    return item
end

--- 排序 + 容量截断（原地操作）
function WeiboService.SortAndTrim(entries)
    if type(entries) ~= "table" then return end
    table.sort(entries, HotSortComparator)
    while #entries > MAX_HOT do
        table.remove(entries, #entries)
    end
end

--- ===== 热搜运营（花钱干预热度：加热 / 压热搜）=====

--- 运营花费/效果计划（UI 展示与 OperateHotTopic 共用一份口径，避免两处调参漂移）。
-- heat：当前热度（万）；action："boost"（加热）| "suppress"（压热搜）
-- 返回 effect（热度变化量，正数）与 cost（资金）；无效 action 返回 0, 0。
function WeiboService.TrendOpPlan(heat, action)
    local opConfig = (Catalogs.WEIBO_TREND_OP or {})[action]
    if type(opConfig) ~= "table" then return 0, 0 end
    local effect = MathUtil.Round(math.max(0, tonumber(heat) or 0) * (tonumber(opConfig.ratio) or 0.25))
    effect = math.max(tonumber(opConfig.minEffect) or 15, effect)
    effect = math.min(tonumber(opConfig.maxEffect) or 80, effect)
    local cost = MathUtil.Round(effect * (tonumber(opConfig.costPer) or 200))
    return effect, cost
end

--- 运营事件构造：复制目标词条的身份字段，op 区分加热/压制。
-- eventId 加后缀保持唯一，避免与原事件在 PublishEvent 去重表/事件日志里冲突；
-- eventKey 与各维度字段沿用目标词条，事件重放时按 HotEntryKey 合并回同一条目。
-- value：boost = 加热后的新绝对热度（max 合并）；suppress = 压后热度锚点（min 合并，幂等）。
function WeiboService.MakeTrendOpEvent(target, action, value, at)
    return {
        op = action,
        eventId = tostring(target.eventId or target.eventKey or target.text or "hot")
            .. ((action == "suppress") and "+s" or "+b") .. tostring(math.floor(tonumber(at) or 0)),
        eventKey = target.eventKey,
        ownerId = target.ownerId,
        source = target.source,
        kind = target.kind,
        text = target.text,
        heat = value,
        at = at,
        groupId = target.groupId,
        releaseId = target.releaseId,
        songId = target.songId,
        groupName = target.groupName,
        groupStyle = target.groupStyle,
        songTitle = target.songTitle,
        albumTitle = target.albumTitle,
        memberName = target.memberName,
        detail = target.detail,
        tone = target.tone,
        targetType = target.targetType,
        targetId = target.targetId,
        feedback = target.feedback,
    }
end

--- 压热搜事件应用：把目标词条热度压到 event.heat（压后热度锚点，绝对值）。
-- 用 min(当前热度, 锚点) 而非减法：事件日志可能对同一事件重放多次（eventLog 内存与
-- 云端桶收集并存），减法不幂等会重复扣减；min 语义天然幂等，且不会把词条"反向加热"。
-- 热度压到出榜线（HOT_LIVE_HEAT）以下时词条直接移出榜单；目标不在榜时为 no-op。
function WeiboService.ApplySuppressEntry(board, event)
    board = board or {}
    local entries = board.hot or board.entries
    if type(entries) ~= "table" or not event then return nil end
    local targetHeat = math.max(0, tonumber(event.heat) or 0)
    for index, item in ipairs(entries) do
        if HotEntryKey(item) == HotEntryKey(event) then
            item.heat = math.min(tonumber(item.heat) or 0, targetHeat)
            item.at = tonumber(event.at) or item.at
            if item.heat < HOT_LIVE_HEAT then
                table.remove(entries, index)
                return nil
            end
            WeiboService.SortAndTrim(entries)
            return item
        end
    end
    return nil
end

--- 热搜运营主入口：花钱对某条热搜「加热」（提升热度）或「压热搜」（压低热度）。
-- 生效范围：榜单内所有热搜（自己的与其他玩家的趋势均可运营）。
-- 多人：目标取全局权威榜（_hotBoardProvider），应用走 _hotBoardOperator（运营事件进入
--       全局事件日志，重建可重放——直接改词条热度会在 TrySync 重建时被覆盖）；
-- 单机：目标与应用都落在本地榜（state.weibo.hot），随存档持久化。
-- 返回 Shared.Ok/Fail，result 携带 { action, entryId, heat, effect, cost }。
function WeiboService.OperateHotTopic(sim, entryId, action)
    local wb = EnsureState(sim)
    if action ~= "boost" and action ~= "suppress" then
        return Shared.Fail("未知的热搜运营操作")
    end
    local actionName = (action == "suppress") and "压热搜" or "加热"
    -- 目标词条：多人取全局权威榜，单机取本地榜
    local source = wb.hot or {}
    if sim._hotBoardProvider then
        source = sim:_hotBoardProvider() or {}
    end
    local target
    for _, item in ipairs(source) do
        if tostring(item.id or "") == tostring(entryId or "") then
            target = item
            break
        end
    end
    if not target then
        return Shared.Fail("这条热搜已不在榜上，无法继续运营")
    end
    local now = tonumber(sim.state.now) or 0
    -- 冷却：玩家级共享冷却——运营任一条热搜后，所有热搜在冷却期内均不可再运营
    local cooldown = math.max(0, tonumber((Catalogs.WEIBO_TREND_OP or {}).cooldown) or 0)
    local lastOp = tonumber(wb.trendOpAt) or 0
    if cooldown > 0 and now - lastOp < cooldown then
        local remainMinutes = math.ceil((cooldown - (now - lastOp)) / 60)
        return Shared.Fail(string.format("热搜运营冷却中，%d 分钟后才能再次运营", remainMinutes))
    end
    local heat = math.max(0, tonumber(target.heat) or 0)
    local effect, cost = WeiboService.TrendOpPlan(heat, action)
    if effect <= 0 or cost <= 0 then
        return Shared.Fail("当前热度无需此操作")
    end
    local resources = sim.state.resources
    local cash = tonumber(resources and resources.cash) or 0
    if cash < cost then
        return Shared.Fail(string.format("资金不足：%s需 %d 资金（当前 %d）", actionName, cost, cash))
    end
    resources.cash = cash - cost
    -- 记录运营时间：启动所有热搜的共享冷却
    wb.trendOpAt = now

    -- 构造运营事件并应用：boost 携带新绝对热度（ApplyHotEntry max 合并），
    -- suppress 携带压后热度锚点（ApplySuppressEntry min 合并，可把词条压出榜）。
    local opValue = (action == "suppress") and (heat - effect) or (heat + effect)
    local event = WeiboService.MakeTrendOpEvent(target, action, opValue, now)
    local applied
    if sim._hotBoardOperator then
        -- 冒号调用：隐式传 sim，注入函数签名 (sim, target, action, value, at)，与 SetHotSubmitter 同约定
        applied = sim:_hotBoardOperator(target, action, opValue, now)
    elseif action == "suppress" then
        applied = WeiboService.ApplySuppressEntry(wb, event)
    else
        applied = WeiboService.ApplyHotEntry(wb, event)
    end
    local fallbackHeat = (action == "suppress") and math.max(0, heat - effect) or (heat + effect)
    local finalHeat = math.max(0, tonumber(applied and applied.heat) or fallbackHeat)
    Shared.PushNotice(sim.state, string.format("%s成功：%s 热度%s%d万（-%d 资金）",
        actionName, tostring(target.text or ""), (action == "suppress") and "压低" or "提升", effect, cost))
    if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
    return Shared.Ok(string.format("%s成功，热度%s%d万", actionName,
        (action == "suppress") and "压低" or "提升", effect), {
        action = action,
        entryId = tostring(entryId or ""),
        heat = finalHeat,
        effect = effect,
        cost = cost,
    })
end

--- 趋势热度衰减：模拟真实热搜「爆发→维持→冷却」生命周期。
-- 衰减速率随在榜时长分段递增（发酵期几乎不降，尾声快速过气），
-- 同时热度越高衰减越慢（大事件持久），低热度出榜让位给新事件。
function WeiboService.DecayBoard(board, now, hours)
    board = board or {}
    local entries = board.hot or board.entries
    if type(entries) ~= "table" then return end
    hours = math.max(0, tonumber(hours) or 0)
    if hours <= 0 then return end
    now = tonumber(now) or 0
    for _, item in ipairs(entries) do
        local heat = tonumber(item.heat) or 0
        if heat > 0 then
            local age = math.max(0, (now - (tonumber(item.at) or now)) / Time.HOUR)
            local rate = 0.07
            for _, stage in ipairs(HOT_AGE_STAGES) do
                if age < (stage.maxHours or math.huge) then
                    rate = stage.rate
                    break
                end
            end
            -- 大事件衰减更慢：热度每 +2000，衰减率线性降至 25% 下限
            rate = rate * math.max(0.25, 1 - heat / 2000)
            item.heat = math.max(0, heat * math.max(0, 1 - rate) ^ hours)
        end
    end
    local kept = {}
    for _, item in ipairs(entries) do
        if (tonumber(item.heat) or 0) >= HOT_LIVE_HEAT then
            table.insert(kept, item)
        end
    end
    WeiboService.SortAndTrim(kept)
    -- 原地写回（保持 board.hot 引用不变）
    for i = #entries, 1, -1 do entries[i] = nil end
    for _, item in ipairs(kept) do table.insert(entries, item) end
end

--- 本地热搜衰减（单机模式每 Tick 驱动）
function WeiboService.DecayHot(sim, hours)
    local wb = EnsureState(sim)
    WeiboService.DecayBoard(wb, sim.state.now, hours)
end

--- 微博互动推进：所有在流微博的点赞/转发随时间持续增长（评论保持固定，不随时间追加）

-- 微博事件驱动组（拆分自本文件，见 IdolCompany/Domain/WeiboEvents.lua）
require("IdolCompany.Domain.WeiboEvents").Install(WeiboService, {
    AppendComments = AppendComments,
    EnsureState = EnsureState,
    Fill = Fill,
    HotTopic = HotTopic,
    InsertPost = InsertPost,
    MakeComment = MakeComment,
    MemberFeedbackScore = MemberFeedbackScore,
    MemberAttentionBase = MemberAttentionBase,
    Pick = Pick,
    TREND_MOOD_PER_TICK = TREND_MOOD_PER_TICK,
})

return WeiboService
