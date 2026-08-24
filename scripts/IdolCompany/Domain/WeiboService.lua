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
local MAX_COMMENTS = 20      -- 单条微博评论区上限
local MAX_POSTS = 500        -- 微博流保护性上限（实际不限制：正常游玩不会触到，仅防御极端数据膨胀）

-- 个人趋势对心情的影响（每 10 分钟结算一次，SettleTrendEffects 与 tips 展示共用）
local TREND_MOOD_PER_TICK = {
    good = 0.3,  -- 好趋势：心情 +0.3 / 10分钟（+1.8 / 小时）
    bad = -0.6,  -- 坏趋势：心情 -0.6 / 10分钟（-3.6 / 小时）
}

local function EnsureDefaultHotTopics(board)
    if board.defaultHotInitialized then return end
    board.defaultHotInitialized = true
    local presets = {}
    for _, preset in ipairs(Catalogs.WEIBO_DEFAULT_HOT_TOPICS or {}) do
        table.insert(presets, preset)
    end
    local targetCount = math.min(3, #presets)
    for index = #presets, 2, -1 do
        local swap = math.random(1, index)
        presets[index], presets[swap] = presets[swap], presets[index]
    end
    for index = 1, targetCount do
        local preset = presets[index]
        WeiboService.ApplyHotEntry(board, {
            text = preset.text,
            heat = preset.heat,
            source = "default",
            at = 0,
            detail = preset.detail,
        })
    end
end

function WeiboService.InitializeDefaultHot(board)
    board = board or { entries = {}, _seq = 0 }
    board.entries = board.entries or board.hot or {}
    EnsureDefaultHotTopics(board)
    return board
end

local function EnsureState(sim)
    if not sim.state.weibo then
        sim.state.weibo = {
            hot = {},
            posts = {},
            _seq = 0,
        }
    end
    local wb = sim.state.weibo
    wb.hot = wb.hot or {}
    wb.posts = wb.posts or {}
    wb._seq = tonumber(wb._seq) or 0
    EnsureDefaultHotTopics(wb)
    return wb
end

function WeiboService.NormalizeState(sim)
    return Schema.NormalizeWeibo(sim.state)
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
    return Pick(Catalogs.WEIBO_NETIZENS)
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
        groupId = group.id,
        groupName = group.name,
        albumTitle = opts.albumTitle,
        releaseId = opts.releaseId,
        text = text .. " #" .. group.name .. "#",
        at = sim.state.now,
        likes = likes,
        reposts = MathUtil.Round(likes * (0.2 + math.random() * 0.3)),
        comments = {},
        _ambientAcc = 0,
    }
    local wb = EnsureState(sim)
    table.insert(wb.posts, 1, post)
    while #wb.posts > MAX_POSTS do
        table.remove(wb.posts)
    end
    return post
end

--- 成员关注度：被讨论的潜力（话题性）。
-- 现实逻辑：人气（粉丝量）是讨论度的主导——实力差但人气高的明星照样被大量讨论；
-- 实力只是微量辅助（实力强有一点加成），Part 曝光带来镜头关注。
-- 范围约 5~74 分，门槛见各调用处 attentionMin。
local function MemberFeedbackScore(sim, idol, release)
    local stats = idol.stats or {}
    local avg = ((stats.vocal or 50) + (stats.dance or 50) + (stats.stage or 50)
        + (stats.rap or 50) + (stats.looks or 50)) / 5
    -- 粉丝人气：讨论基数的主导（0~38 分，600 粉封顶）
    local fansScore = math.min(1, (idol.personalFans or 0) / 600) * 38
    -- Part 曝光：镜头越多越容易被讨论（0~18 分）
    local partScore = math.max(0, math.min(100, (release.parts and release.parts[idol.id]) or 0)) * 0.18
    -- 实力辅助：表现好有一点加成，但不是主导（约 5~12 分）
    local skillScore = avg * 0.12
    -- 天赋：个人趋势热度加减（舞台怪物/死忠磁铁 +，弱不禁风/冒失鬼 +，冷面等见各自 effects）
    local traitBonus = Shared.TraitSum(idol.traits, "trendScore")
    return fansScore + partScore + skillScore + traitBonus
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
local function RollCommentLikes(base, tone, trendTone)
    local rnd = math.random()
    local likes, dislikes
    if tone == "praise" then
        if trendTone == "bad" then
            likes = base * (0.8 + rnd * 0.6)          -- 逆风力挺：粉丝点赞也多
            dislikes = base * (0.8 + math.random() * 1.2) -- 被踩很多
        elseif trendTone == "good" then
            likes = base * (1.1 + rnd * 0.7)
            if math.random() < 0.3 then
                dislikes = base * (0.8 + math.random() * 0.8) -- 无脑夸被踩
            else
                dislikes = base * math.random() * 0.2
            end
        else
            likes = base * (0.8 + rnd * 0.6)
            dislikes = base * math.random() * 0.2
        end
    elseif tone == "critic" then
        if trendTone == "bad" then
            likes = base * (1.2 + rnd * 0.8)          -- 顺势差评：赞多
            dislikes = base * math.random() * 0.3      -- 踩少
        elseif trendTone == "good" then
            likes = base * (0.4 + rnd * 0.4)          -- 逆风黑：赞少
            dislikes = base * (0.6 + math.random() * 1.0) -- 被踩很多
        else
            likes = base * (0.8 + rnd * 0.6)
            dislikes = base * (0.3 + math.random() * 0.4)
        end
    else
        likes = base * (0.6 + rnd * 0.6)
        dislikes = base * math.random() * 0.25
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

--- 按热度降序返回热搜榜，附带 rank 序号
function WeiboService.GetHotSearch(sim)
    local wb = EnsureState(sim)
    local list = {}
    for _, item in ipairs(wb.hot or {}) do
        table.insert(list, item)
    end
    table.sort(list, function(a, b)
        local ha, hb = tonumber(a.heat) or 0, tonumber(b.heat) or 0
        if ha == hb then return tostring(a.id) < tostring(b.id) end
        return ha > hb
    end)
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

--- 某组合/某回归相关的微博热搜热度合计（SNS 热度评分轴数据源）。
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
    for _, post in ipairs(wb.posts or {}) do
        if post.releaseId == releaseId then return post end
    end
    return nil
end

--- 查询某偶像当前在榜的个人趋势（心情变化来源，供档案弹窗感叹号 tips 使用）
function WeiboService.GetIdolTrends(sim, idolId)
    local wb = EnsureState(sim)
    local trends = {}
    for _, item in ipairs(wb.hot or {}) do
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

--- 热搜话题讨论：热搜点击后展示的网友讨论（至少 10 条）。
--- 事件热搜带 topicComments 时用其专属讨论；否则用通用评论池生成。
function WeiboService.EnsureTopicThread(sim, item)
    if not item then return {} end
    if type(item.thread) == "table" and #item.thread > 0 then return item.thread end
    local pool = item.topicComments
    if type(pool) ~= "table" or #pool == 0 then
        pool = (Catalogs.WEIBO_COMMENTS or {}).general or {}
    end
    local thread = {}
    local want = math.min(10, #pool)
    if want <= 0 then
        item.thread = thread
        return thread
    end
    local used = {}
    local guard = 0
    -- 话题讨论点赞随热搜热度缩放：热度(万)×100 为基准，0.5~2 倍浮动
    local heatBase = math.max(1, tonumber(item and item.heat) or 50) * 100
    while #thread < want and guard < 60 do
        guard = guard + 1
        local line = pool[math.random(1, #pool)]
        if line and not used[line] then
            used[line] = true
            local base = heatBase * (0.5 + math.random() * 1.5)
            local likes, dislikes = RollCommentLikes(base, "neutral", nil)
            table.insert(thread, {
                author = NetizenName(),
                text = line,
                likes = likes,
                dislikes = dislikes,
                tone = "neutral",
                topic = "general",
            })
        end
    end
    item.thread = thread
    return thread
end

--- 微博评论区补足：确保至少 minCount 条评论（打开微博弹窗时调用）。
--- 不足时从通用评论池补生成，让弹窗评论数达到要求。
function WeiboService.EnsurePostComments(sim, post, minCount)
    if not post then return end
    minCount = math.max(1, tonumber(minCount) or 10)
    local comments = post.comments
    if type(comments) ~= "table" then
        comments = {}
        post.comments = comments
    end
    if #comments >= minCount then return end
    local used = {}
    for _, c in ipairs(comments) do
        used[c.text] = true
    end
    local guard = 0
    while #comments < minCount and guard < 60 do
        guard = guard + 1
        local line = Pick((Catalogs.WEIBO_COMMENTS or {}).general or {})
        if line and not used[line] then
            used[line] = true
            local comment = MakeComment("general", {}, "neutral", "general", nil, nil, post.likes)
            comment.at = sim.state.now
            table.insert(comments, comment)
        end
    end
    while #comments > MAX_COMMENTS do
        table.remove(comments, 1)
    end
end

--- 向热搜榜提交一个事件候选（核心规则）。
-- board：热搜容器，读取 board.hot（数组）
-- candidate：{ text, heat, source, at, groupId, releaseId, postId, ownerId?, detail? }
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
        if item.source == source and item.text == text then
            item.heat = math.max(item.heat or 0, heat)
            item.at = candidate.at
            item.groupId = candidate.groupId or item.groupId
            item.releaseId = candidate.releaseId or item.releaseId
            item.postId = candidate.postId or item.postId
            item.detail = candidate.detail or item.detail
            item.tone = candidate.tone or item.tone
            item.targetType = candidate.targetType or item.targetType
            item.targetId = candidate.targetId or item.targetId
            WeiboService.SortAndTrim(entries)
            return item
        end
    end

    -- 新词条：事件太弱不值得上榜
    if heat < HOT_MIN_HEAT then return nil end
    local item = {
        id = NextHotId(board),
        rank = 0,
        text = text,
        heat = heat,
        source = source,
        at = candidate.at,
        groupId = candidate.groupId,
        releaseId = candidate.releaseId,
        postId = candidate.postId,
        ownerId = candidate.ownerId,
        detail = candidate.detail,
        tone = candidate.tone,
        targetType = candidate.targetType,
        targetId = candidate.targetId,
    }
    table.insert(entries, item)
    WeiboService.SortAndTrim(entries)
    return item
end

--- 排序 + 容量截断（原地操作）
function WeiboService.SortAndTrim(entries)
    if type(entries) ~= "table" then return end
    table.sort(entries, function(a, b)
        local ha, hb = tonumber(a.heat) or 0, tonumber(b.heat) or 0
        if ha == hb then return tostring(a.id or "") < tostring(b.id or "") end
        return ha > hb
    end)
    while #entries > MAX_HOT do
        table.remove(entries, #entries)
    end
end

--- 热搜热度衰减：模拟真实热搜「爆发→维持→冷却」生命周期。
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
function WeiboService.AdvancePosts(sim, hours)
    local wb = EnsureState(sim)
    wb._postAcc = (tonumber(wb._postAcc) or 0) + math.max(0, tonumber(hours) or 0)
    if wb._postAcc < 8 then return end
    wb._postAcc = 0
    for _, post in ipairs(wb.posts or {}) do
        -- 互动量增长：点赞 +1%~5%，转发约为新增点赞的 30%
        local growth = MathUtil.Round((post.likes or 0) * (0.01 + math.random() * 0.04))
        post.likes = (post.likes or 0) + growth
        post.reposts = (post.reposts or 0) + math.max(1, MathUtil.Round(growth * 0.3))
    end
end

--- 事件热搜提交分发：
--- 服务端（多人模式）挂 _hotSubmitter 后提交到全局共享榜；
--- 未挂载时（单机模式）提交到本地榜。
local function SubmitEvent(sim, candidate)
    candidate = candidate or {}
    candidate.at = candidate.at or sim.state.now
    -- 路人粉拉动趋势热度（热搜话题涨得快）
    if candidate.groupId and sim.state.groups[candidate.groupId] then
        local group = sim.state.groups[candidate.groupId]
        local casual = Shared.GroupCasual(sim.state, group)
        candidate.heat = (candidate.heat or 0) * (1 + casual / (Catalogs.FAN_POWER.trendCasualCoef or 15000))
    end
    local submitter = sim._hotSubmitter
    if submitter then
        return submitter(sim, candidate)
    end
    local wb = EnsureState(sim)
    return WeiboService.ApplyHotEntry(wb, candidate)
end

-- 组合级热搜的好/坏来源映射（个人趋势 source 自带 idol_good/idol_bad）
local GOOD_GROUP_SOURCES = {
    debut = true,
    comeback = true,
    numberOne = true,
    stage_high = true,
    song_hot = true,
    sales = true,
}

--- 热搜来源 → 好坏基调（用于组合趋势的粉丝增减；旧数据无 tone 时回退）
local function SourceTone(source)
    if source == "idol_good" then return "good" end
    if source == "idol_bad" then return "bad" end
    if GOOD_GROUP_SOURCES[source] then return "good" end
    if source == "stage_low" then return "bad" end
    return nil
end

-- 个人趋势的「讨论热度」：
-- 热度代表全网讨论量（单位：万），只与「被多少人关注」和「事件有多夸张」有关。
-- 好趋势：越亮眼越被夸 → 热度随关注度 / 完成度走高
-- 坏趋势：越翻车传播越快 → 热度随关注度走高 + 表现越差加成越高（黑红也是红）
local function PersonTrendHeat(attention, performance, tone)
    if tone == "good" then
        return MathUtil.Round(38 + attention * 0.4 + math.max(0, (performance or 0) - 70) * 0.2)
    end
    -- 坏趋势：表演越差（performance 越低）翻车加成越高，传播越快（黑红也是红）
    return MathUtil.Round(38 + attention * 0.3 + math.max(0, 45 - (performance or 45)) * 1.2)
end

--- 提交一条个人趋势（单人热搜）：好趋势吸粉+心情，坏趋势掉粉+心情
-- heat 由调用方按讨论度计算（见 PersonTrendHeat）
local function SubmitPersonTrend(sim, idol, tone, releaseId, heat)
    if not idol then return nil end
    -- 天赋：SNS 热度产出（社牛 +10%、社恐 -10%、天生上镜 +8% 等）
    heat = MathUtil.Round(heat * Shared.TraitMul(idol.traits, "snsMul"))
    local source = tone == "good" and "idol_good" or "idol_bad"
    local defs = (Catalogs.WEIBO_PERSON_TRENDS or {})[source]
    if not defs or #defs == 0 then return nil end
    local def = defs[math.random(1, #defs)]
    return SubmitEvent(sim, {
        text = Fill(def.text, { name = idol.name }),
        heat = heat,
        source = source,
        groupId = idol.groupId,
        releaseId = releaseId,
        tone = tone,
        targetType = "idol",
        targetId = idol.id,
        detail = Fill(def.detail, { name = idol.name }),
    })
end

--- 趋势效果结算：每 10 分钟运行一次，作用于所有在榜趋势。
-- 个人趋势（idol_good/idol_bad）→ 偶像个人粉丝 + 心情；
-- 组合趋势（出道/回归/一位/封神/销量=好，舞台争议=坏）→ 团体粉丝。
-- 影响幅度随热度缩放：热度越高，在榜期间影响越大。
function WeiboService.SettleTrendEffects(sim)
    local wb = EnsureState(sim)
    for _, item in ipairs(wb.hot or {}) do
        local heat = tonumber(item.heat) or 0
        local factor = 1 + heat / 100
        if item.targetType == "idol" and item.targetId then
            local idol = sim.state.idols[item.targetId]
            if idol and idol.status ~= "retired" then
                idol.condition = idol.condition or {}
                local mood = tonumber(idol.condition.mood) or 80
                local moodDelta = TREND_MOOD_PER_TICK[item.tone] or 0
                -- 黑粉压制个人吸粉；坏趋势掉粉并累积黑粉
                local haterFactor = Shared.HaterGrowthFactor(idol.haters or 0)
                if item.tone == "good" then
                    local gain = MathUtil.Round(6 * factor * haterFactor)
                    Shared.AddIdolFans(idol, gain, "trend")
                    -- 当日涨粉累计：热搜趋势（办公室「公司概况」昨日经营报告）
                    Shared.TrackDayFanGain(sim.state, gain, "trend")
                    idol.condition.mood = MathUtil.Clamp(mood + moodDelta, 0, 100)
                elseif item.tone == "bad" then
                    Shared.RemoveIdolFans(idol, MathUtil.Round(9 * factor))
                    idol.condition.mood = MathUtil.Clamp(mood + moodDelta, 0, 100)
                    idol.haters = math.max(0, (idol.haters or 0) + Catalogs.HATER.gainBadTrend)
                end
            end
        elseif item.targetType == "group" and item.targetId then
            local group = sim.state.groups[item.targetId]
            if group then
                local tone = item.tone or SourceTone(item.source)
                -- 专属团粉盘：组合粉 = 成员个人粉之和 + 团粉盘；黑粉压制吸粉
                local haterFactor = Shared.HaterGrowthFactor(Shared.GroupHaters(sim.state, group))
                if tone == "good" then
                    local gain = MathUtil.Round(12 * factor * haterFactor)
                    group.dedicatedFans = (group.dedicatedFans or 0) + gain
                    -- 当日涨粉累计：热搜趋势（办公室「公司概况」昨日经营报告）
                    Shared.TrackDayFanGain(sim.state, gain, "trend")
                elseif tone == "bad" then
                    group.dedicatedFans = math.max(0, (group.dedicatedFans or 0) - MathUtil.Round(16 * factor))
                    -- 组合坏趋势：每位成员累积黑粉
                    for _, idolId in ipairs(group.memberIds or {}) do
                        local idol = sim.state.idols[idolId]
                        if idol then
                            idol.haters = math.max(0, (idol.haters or 0) + Catalogs.HATER.gainBadGroupTrend)
                        end
                    end
                end
            end
        end
    end
    -- 趋势直接改个人粉/团粉盘：同步派生缓存（公司粉丝/组合粉）
    local Shared = require("IdolCompany.Domain.Shared")
    Shared.SyncCompanyFans(sim)
    Shared.SyncGroupFans(sim)
end

--- 出道/回归公开：发公司微博 + 初始评论区反馈 + 热搜
function WeiboService.OnReleasePublished(sim, release)
    local wb = EnsureState(sim)
    local group = sim.state.groups[release.groupId]
    if not group then return nil end

    local kind = release.kind == "debut" and "debut" or "comeback"
    local albumTitle = release.title or "未命名专辑"
    local song = sim.state.songs[release.titleSongId]
    local songQuality = song and (song.quality or 50) or 50

    -- 基础互动量：出道 > 回归；曲目质量加成（团体粉丝加成由 InsertPost 统一处理）
    local qualityFactor = 0.7 + songQuality / 150
    local likesBase = MathUtil.Round((kind == "debut" and 18000 or 9000) * qualityFactor)
    local post = InsertPost(sim, kind,
        Fill(Pick(Catalogs.WEIBO_POST_TEMPLATES[kind]),
            { group = group.name, album = albumTitle }),
        group, {
            albumTitle = albumTitle,
            releaseId = release.id,
            likesBase = likesBase,
        })

    -- 初始评论：谁人气高（前两名成员）＋ 谁不受喜欢（垫底且分低）＋ 歌曲评价
    local comments = {}
    local scored = {}
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = sim.state.idols[idolId]
        if idol then
            table.insert(scored, {
                idol = idol,
                score = MemberFeedbackScore(sim, idol, release),
            })
        end
    end
    table.sort(scored, function(a, b) return a.score > b.score end)
    local praiseCount = 0
    for _, entry in ipairs(scored) do
        if praiseCount >= 2 then break end
        if entry.score >= 64 then
            table.insert(comments, MakeComment("idol_praise", { member = entry.idol.name },
                "praise", "idol", entry.idol.id, nil, post.likes, "good"))
            praiseCount = praiseCount + 1
        end
    end
    local weakest = scored[#scored]
    if weakest and weakest.score <= 52 then
        table.insert(comments, MakeComment("idol_critique", { member = weakest.idol.name },
            "critic", "idol", weakest.idol.id, nil, post.likes, "good"))
    end

    -- 歌曲反馈：主打质量决定好评/中性/差评（始终给出反馈）
    local titleSong = sim.state.songs[release.titleSongId]
    if titleSong then
        if titleSong.quality >= 78 then
            table.insert(comments, MakeComment("song_praise", { song = titleSong.title },
                "praise", "song", nil, titleSong.id, post.likes, "good"))
        elseif titleSong.quality <= 56 then
            table.insert(comments, MakeComment("song_critique", { song = titleSong.title },
                "critic", "song", nil, titleSong.id, post.likes, "good"))
        else
            table.insert(comments, MakeComment("song_neutral", { song = titleSong.title },
                "neutral", "song", nil, titleSong.id, post.likes, "good"))
        end
    end
    -- B-side 里最差的一首也会被点出来
    local worstBside
    for _, songId in ipairs(release.bsideSongIds or {}) do
        local bside = sim.state.songs[songId]
        if bside and bside.quality < 56 then
            if not worstBside or bside.quality < worstBside.quality then
                worstBside = bside
            end
        end
    end
    if worstBside then
        table.insert(comments, MakeComment("song_critique", { song = worstBside.title },
            "critic", "song", nil, worstBside.id, post.likes, "good"))
    end
    if #comments < 3 then
        table.insert(comments, MakeComment("general", {}, "neutral", "general", nil, nil, post.likes, "good"))
    end
    AppendComments(post, comments, sim.state.now)

    -- 个人趋势（单人热搜）：出道/回归公开时，只有关注度最高的成员被讨论（好趋势）。
    -- 此时还没有舞台表现，不产生坏趋势（无人翻车）；无人关注的成员不会产生任何趋势。
    local attentionMin = 45 -- 关注度门槛：低于此值无人讨论，不产生趋势
    local top = scored[1]
    if top and top.score >= 60 and top.score >= attentionMin then
        SubmitPersonTrend(sim, top.idol, "good", release.id,
            PersonTrendHeat(top.score, 70, "good"))
    end

    -- 热搜：出道/回归话题（跨玩家共享榜，词条共存；热度单位：万）
    local heat = MathUtil.Round((kind == "debut" and 42 or 30) + songQuality * 0.25
        + math.min(30, (group.groupFans or 0) / 100))
    SubmitEvent(sim, {
        text = HotTopic(kind, { group = group.name, album = albumTitle }),
        heat = heat,
        source = kind,
        groupId = group.id,
        releaseId = release.id,
        postId = post.id,
        tone = "good",
        targetType = "group",
        targetId = group.id,
        detail = string.format("「%s」%s，《%s》正式公开，粉丝讨论热度持续走高。",
            group.name, kind == "debut" and "出道" or "回归", albumTitle),
    })
    -- 主打质量高 → 曲目话题
    if titleSong and titleSong.quality >= 78 then
        SubmitEvent(sim, {
            text = HotTopic("song_hot", { song = titleSong.title }),
            heat = math.max(heat * 0.8, 38),
            source = "song_hot",
            groupId = group.id,
            releaseId = release.id,
            postId = post.id,
            tone = "good",
            targetType = "group",
            targetId = group.id,
            detail = string.format("《%s》成为热门安利曲，乐评人给出了高度评价。", titleSong.title),
        })
    end
    return post
end

--- 舞台结算：追加舞台/成员反馈评论 + 事件热搜（一位 / 封神 / 争议）
function WeiboService.OnShowSettled(sim, release, show)
    local wb = EnsureState(sim)
    local post = WeiboService.FindPostByRelease(sim, release.id)
    local group = sim.state.groups[release.groupId]
    local result = show and show.result or {}
    local score = tonumber(result.score) or 0
    local comments = {}
    local groupName = group and group.name or ""
    local likeBase = post and post.likes
    -- 舞台舆论方向：高分/一位=好趋势，低分=坏趋势，中性分无方向
    local trendTone = score >= 72 and "good" or (score < 55 and "bad" or nil)

    -- 舞台反馈
    if score >= 72 then
        table.insert(comments, MakeComment("stage_praise", { show = show.name },
            "praise", "stage", nil, nil, likeBase, trendTone))
    elseif score < 55 then
        table.insert(comments, MakeComment("stage_critique", { show = show.name },
            "critic", "stage", nil, nil, likeBase, trendTone))
    end

    -- 成员反馈：本场完成度最高 → 夸；最低且偏低 → 点出拖后腿
    local members = {}
    for _, m in ipairs(result.members or {}) do
        table.insert(members, m)
    end
    table.sort(members, function(a, b)
        return (tonumber(a.completion) or 0) > (tonumber(b.completion) or 0)
    end)
    local best, worst = members[1], members[#members]
    if best and (tonumber(best.completion) or 0) >= 70 then
        table.insert(comments, MakeComment("idol_praise", { member = best.name },
            "praise", "idol", best.idolId, nil, likeBase, trendTone))
    end
    if worst and worst ~= best and (tonumber(worst.completion) or 0) <= 55 then
        table.insert(comments, MakeComment("idol_critique", { member = worst.name },
            "critic", "idol", worst.idolId, nil, likeBase, trendTone))
    end

    -- 非主打的登台曲目反馈
    local songId = show.bookedSongId or release.titleSongId
    if songId and songId ~= release.titleSongId then
        local song = sim.state.songs[songId]
        if song then
            if (song.quality or 50) >= 76 then
                table.insert(comments, MakeComment("song_praise", { song = song.title },
                    "praise", "song", song.id, nil, likeBase, trendTone))
            elseif (song.quality or 50) < 56 then
                table.insert(comments, MakeComment("song_critique", { song = song.title },
                    "critic", "song", song.id, nil, likeBase, trendTone))
            end
        end
    end

    -- 发布本次节目的新微博（正文带「#组合名#」话题），本场反馈评论挂在节目微博上
    local showPost = nil
    if group and group.name and group.name ~= "" then
        local showSong = sim.state.songs[show.bookedSongId or release.titleSongId]
        showPost = InsertPost(sim, "show",
            Fill(Pick(Catalogs.WEIBO_POST_TEMPLATES.show), {
                group = group.name,
                show = show and show.name or "舞台",
                song = showSong and showSong.title or "",
            }),
            group, { likesBase = 6000 })
        if #comments > 0 then
            AppendComments(showPost, comments, sim.state.now)
        end
    end

    -- 个人趋势（单人热搜）：只有关注度达标的成员会被讨论。
    -- 表现好 → 好趋势；表现差（翻车）→ 坏趋势，且表演越差讨论热度越高。
    local attentionMin = 45 -- 关注度门槛：低于此值无人讨论，不产生趋势
    for _, m in ipairs(members) do
        local idol = sim.state.idols[m.idolId]
        if idol then
            local attention = MemberFeedbackScore(sim, idol, release)
            local completion = tonumber(m.completion) or 50
            if attention >= attentionMin then
                if completion >= 78 then
                    SubmitPersonTrend(sim, idol, "good", release.id,
                        PersonTrendHeat(attention, completion, "good"))
                elseif completion <= 45 then
                    SubmitPersonTrend(sim, idol, "bad", release.id,
                        PersonTrendHeat(attention, completion, "bad"))
                end
            end
        end
    end

    -- 事件热搜：同类事件（一位/封神/争议）跨玩家共享榜
    local vars = {
        groupId = release.groupId,
        releaseId = release.id,
        postId = showPost and showPost.id or nil,
    }
    if show.category == "music_show" and result.numberOne then
        local heat = MathUtil.Round(88 + (score or 0) * 0.4 + math.min(40, (group and group.groupFans or 0) / 80))
        SubmitEvent(sim, {
            text = HotTopic("numberOne", { group = groupName }),
            heat = heat,
            source = "numberOne",
            groupId = vars.groupId,
            releaseId = vars.releaseId,
            postId = vars.postId,
            tone = "good",
            targetType = "group",
            targetId = release.groupId,
            detail = string.format("「%s」在%s获得打歌一位，舞台热度爆棚。",
                groupName, show.name or "打歌舞台"),
        })
    elseif score >= 72 then
        local heat = MathUtil.Round(52 + score * 0.3)
        SubmitEvent(sim, {
            text = HotTopic("stage_high", { group = groupName }),
            heat = heat,
            source = "stage_high",
            groupId = vars.groupId,
            releaseId = vars.releaseId,
            postId = vars.postId,
            tone = "good",
            targetType = "group",
            targetId = release.groupId,
            detail = string.format("「%s」在%s的舞台完成度极高，网友评价「封神」。",
                groupName, show.name or "舞台"),
        })
    elseif score < 55 then
        local heat = MathUtil.Round(38 + (55 - score) * 0.4)
        SubmitEvent(sim, {
            text = HotTopic("stage_low", { group = groupName }),
            heat = heat,
            source = "stage_low",
            groupId = vars.groupId,
            releaseId = vars.releaseId,
            postId = vars.postId,
            tone = "bad",
            targetType = "group",
            targetId = release.groupId,
            detail = string.format("「%s」在%s的舞台表现引发争议，网友吐槽居多。",
                groupName, show.name or "舞台"),
        })
    end
end

--- 杂志拍摄结算：发布杂志新微博（#组合名# 话题）+ 杂志热搜
function WeiboService.PublishMagazinePost(sim, group, schedule)
    if not group or not group.name or group.name == "" then return nil end
    local magazine = Pick(Catalogs.MAGAZINE_NAMES)
    local post = InsertPost(sim, "magazine",
        Fill(Pick(Catalogs.WEIBO_POST_TEMPLATES.magazine), {
            group = group.name,
            magazine = magazine,
        }),
        group, { likesBase = 6000 })
    local comment = MakeComment("general", {}, "neutral", "general", nil, nil, post.likes, "good")
    comment.at = sim.state.now
    AppendComments(post, { comment }, sim.state.now)
    -- 杂志话题热搜
    SubmitEvent(sim, {
        text = HotTopic("magazine", { group = group.name }),
        heat = MathUtil.Round(40 + math.min(60, (group.groupFans or 0) / 150)),
        source = "magazine",
        groupId = group.id,
        postId = post.id,
        tone = "good",
        targetType = "group",
        targetId = group.id,
        detail = string.format("「%s」登上《%s》杂志，新造型引发讨论。", group.name, magazine),
    })
    return post
end

--- 回归结算：销量达标 → 销量热搜 + 一条收尾评论
function WeiboService.OnReleaseEnded(sim, release)
    local wb = EnsureState(sim)
    local promo = release.promo
    local sales = promo and promo.sales and promo.sales.units or 0
    local group = sim.state.groups[release.groupId]
    if not group then return end

    if sales >= 400 then
        local heat = MathUtil.Round(42 + math.min(60, sales * 0.05))
        SubmitEvent(sim, {
            text = HotTopic("sales", { album = release.title }),
            heat = heat,
            source = "sales",
            groupId = release.groupId,
            releaseId = release.id,
            tone = "good",
            targetType = "group",
            targetId = release.groupId,
            detail = string.format("《%s》本轮回归销量达到 %.0f 张，粉丝购买力强劲。",
                release.title, sales),
        })
    end
    local post = WeiboService.FindPostByRelease(sim, release.id)
    if post then
        local summary = release.summary or {}
        local tones = (summary.numberOnes or 0) > 0
            and "这次回归的成绩单很漂亮，评论区一起庆祝吧！"
            or "这次回归告一段落，谢谢大家的支持与建议。"
        -- 收尾评论：按回归成绩的舆论方向计算赞踩
        local tone = (summary.numberOnes or 0) > 0 and "praise" or "neutral"
        local trendTone = (summary.numberOnes or 0) > 0 and "good" or nil
        local base = math.max(200, (post.likes or 0) * (0.05 + math.random() * 0.45))
        local likes, dislikes = RollCommentLikes(base, tone, trendTone)
        local comment = {
            id = Id.Next("wbcmt"),
            author = NetizenName(),
            text = tones,
            likes = likes,
            dislikes = dislikes,
            at = sim.state.now,
            tone = tone,
            topic = "general",
        }
        AppendComments(post, { comment }, sim.state.now)
    end
end

--- 回归期推进：微博点赞随回归期推进小幅增长（评论保持固定，不随时间追加）
function WeiboService.AdvancePromotion(sim, release, hours)
    local post = WeiboService.FindPostByRelease(sim, release.id)
    if not post then return end
    post._ambientAcc = (post._ambientAcc or 0) + (hours or 0)
    if post._ambientAcc < 6 then return end
    post._ambientAcc = 0
    -- 互动量随热度增长
    post.likes = post.likes + math.random(800, 6000)
end

return WeiboService
