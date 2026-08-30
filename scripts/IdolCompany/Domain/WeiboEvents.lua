-- 拆分自 Domain/WeiboService.lua：微博事件驱动组（Install 模式，挂载回 WeiboService 表）
local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Shared = require("IdolCompany.Domain.Shared")

-- 个人趋势对心情的影响（每 10 分钟结算一次，SettleTrendEffects 与 tips 展示共用）
-- 常量定义在 WeiboService.lua，经 deps 注入，避免两份定义漂移

local WeiboEvents = {}

--- 把事件驱动函数挂载到 WeiboService（避免循环 require，由 WeiboService 在文件末尾调用）
function WeiboEvents.Install(WeiboService, deps)
    local AppendComments = deps.AppendComments
    local EnsureState = deps.EnsureState
    local Fill = deps.Fill
    local HotTopic = deps.HotTopic
    local InsertPost = deps.InsertPost
    local MakeComment = deps.MakeComment
    local MemberFeedbackScore = deps.MemberFeedbackScore
    local Pick = deps.Pick
    local TREND_MOOD_PER_TICK = deps.TREND_MOOD_PER_TICK
    -- 个人趋势热度输入：与出道/回归点评选人的 MemberFeedbackScore 共用同一份权重
    local AmbientAttention = deps.MemberAttentionBase

local function QualityBand(song)
    local quality = tonumber(song and song.quality) or 0
    return quality >= 78 and "hot" or (quality <= 56 and "weak" or "mid")
end

local function EmergenceBand(song)
    local bonus = tonumber(song and song.emergenceBonus) or 0
    return bonus >= 15 and "high" or (bonus >= 11 and "mid" or "miss")
end

--- 歌曲四维 → 微博维度组合反馈池键列表（无 song/dims 时返回空表，评论端降级）。
--- 与 QualityBand 分档并行，随热搜/微博持久化，跨服评论端无需本地歌曲也能生成。
local function DimsPoolKeys(song)
    if not song or not song.dims then return {} end
    return Catalogs.DimsFeedbackKeys(song.dims)
end

local function PerformanceBand(score)
    score = tonumber(score) or 0
    return score >= 78 and "excellent" or (score < 55 and "weak" or "steady")
end

-- 热搜资讯正文：营销号长文。开头抓人，中间写细节和评价，结尾留一句，曲风/主题嵌进句子。
local function SongGenreId(song)
    if not song then return nil end
    return song.axes and song.axes.genreId
        or (song.genre and song.genre.id)
        or nil
end

local function PickText(item, fallback)
    if type(item) == "table" and #item > 0 then
        return Pick(item)
    end
    if type(item) == "string" and item ~= "" then return item end
    return fallback
end

-- 营销号长文文案池：已迁移至 Data/CatalogWeibo.lua（Catalogs.WEIBO_ARTICLES），此处取本地别名
local ARTICLES = Catalogs.WEIBO_ARTICLES or {}
local GENRE_LISTEN = ARTICLES.GENRE_LISTEN or {}
local GENRE_STAGE_GOOD = ARTICLES.GENRE_STAGE_GOOD or {}
local GENRE_STAGE_BAD = ARTICLES.GENRE_STAGE_BAD or {}
local THEME_HOOKS = ARTICLES.THEME_HOOKS or {}
local MOOD_HOOKS = ARTICLES.MOOD_HOOKS or {}
local THEME_MOOD_ALLOW = ARTICLES.THEME_MOOD_ALLOW or {}
local TEXTURE_HOOKS = ARTICLES.TEXTURE_HOOKS or {}

local DEBUT_OPENS = ARTICLES.DEBUT_OPENS or {}
local COMEBACK_OPENS = ARTICLES.COMEBACK_OPENS or {}
local DEBUT_CLOSES = ARTICLES.DEBUT_CLOSES or {}
local COMEBACK_CLOSES = ARTICLES.COMEBACK_CLOSES or {}
local SONG_HOT_OPENS = ARTICLES.SONG_HOT_OPENS or {}
local SONG_HOT_CLOSES = ARTICLES.SONG_HOT_CLOSES or {}
local NUMBER_ONE_OPENS = ARTICLES.NUMBER_ONE_OPENS or {}
local STAGE_HIGH_OPENS = ARTICLES.STAGE_HIGH_OPENS or {}
local STAGE_LOW_OPENS = ARTICLES.STAGE_LOW_OPENS or {}
local STAGE_GOOD_CLOSES = ARTICLES.STAGE_GOOD_CLOSES or {}
local STAGE_BAD_CLOSES = ARTICLES.STAGE_BAD_CLOSES or {}
local MAGAZINE_OPENS = ARTICLES.MAGAZINE_OPENS or {}
local MAGAZINE_BODIES = ARTICLES.MAGAZINE_BODIES or {}
local MAGAZINE_CLOSES = ARTICLES.MAGAZINE_CLOSES or {}
local SALES_OPENS = ARTICLES.SALES_OPENS or {}
local SALES_BODIES = ARTICLES.SALES_BODIES or {}
local SALES_CLOSES = ARTICLES.SALES_CLOSES or {}
local GENRE_HEADS = ARTICLES.GENRE_HEADS or {}

local function GenreListen(song)
    return PickText(GENRE_LISTEN[SongGenreId(song)], "听完会不自觉地哼出来")
end

local function GenreStageGood(song)
    return PickText(GENRE_STAGE_GOOD[SongGenreId(song)], "现场完成度很高，直拍值得再看")
end

local function GenreStageBad(song)
    return PickText(GENRE_STAGE_BAD[SongGenreId(song)], "现场那一下没接住，完成度一般")
end

local function ThemeHook(song)
    local axes = song and song.axes or {}
    return PickText(THEME_HOOKS[axes.themeId], "")
end

local function MoodAllowed(themeId, moodId)
    if not moodId then return false end
    if not themeId then return true end
    local allow = THEME_MOOD_ALLOW[themeId]
    if not allow then return true end
    return allow[moodId] == true
end

local function MoodHook(song)
    local axes = song and song.axes or {}
    if not MoodAllowed(axes.themeId, axes.moodId) then return "" end
    return PickText(MOOD_HOOKS[axes.moodId], "")
end

local function TextureHook(song)
    local axes = song and song.axes or {}
    return TEXTURE_HOOKS[axes.textureId]
end

local function JoinSentences(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local s = select(i, ...)
        if s and s ~= "" then table.insert(parts, s) end
    end
    return table.concat(parts, "")
end

--- 钩子文案 → 完整句：去尾部标点/空白后补句号。
--- 文案池条目不带句读，句读统一由拼装层控制，保证正文是一句句完整的话。
local function FullSentence(text)
    local s = string.gsub(tostring(text or ""), "[%s。！？~～]+$", "")
    if s == "" then return "" end
    return s .. "。"
end

--- 收尾与正文共用同一传播意象时跳过收尾：
--- 旧版出现过「翻车片段已经在转。片段还在转。」式复读（字面不同、语义相同）。
local TREND_ECHO_WORDS = { "在转", "逐帧", "切片", "被截", "传开", "停不下来" }
local function EchoesBody(detail, close)
    for _, word in ipairs(TREND_ECHO_WORDS) do
        if string.find(detail or "", word, 1, true)
            and string.find(close or "", word, 1, true) then
            return true
        end
    end
    return false
end

--- 追加收尾短句：与正文重复或意象撞车则跳过；正文没有以句尾标点收束时先补句号
-- （个人趋势与社交更新热搜的收尾拼接共用）
local function AppendCloseSentence(detail, close)
    if close == nil or close == "" then return detail end
    if string.find(detail or "", close, 1, true) then return detail end
    -- 正文已用问句收尾时不再接问句收尾（旧版出现过连续两个「…？这波你们怎么看？」）
    if string.find(detail or "", "？%s*$") and string.find(close, "？", 1, true) then
        return detail
    end
    if EchoesBody(detail, close) then
        if not string.find(detail or "", "[。！？]%s*$") then
            detail = (detail or "") .. "。"
        end
        return detail
    end
    if not string.find(detail or "", "[。！？]%s*$") then
        detail = (detail or "") .. "。"
    end
    return detail .. close
end

local function VoiceOf(song)
    local quality = tonumber(song and song.quality) or 50
    if quality >= 78 then return "hype" end
    if quality <= 56 then return "review" end
    return math.random() < 0.55 and "hype" or "review"
end

local function Hashtag(groupName, songTitle)
    local g = tostring(groupName or "")
    local s = tostring(songTitle or "")
    if g ~= "" and s ~= "" then
        return string.format(" #%s%s#", g, s)
    end
    if g ~= "" then
        return string.format(" #%s#", g)
    end
    return ""
end

local function GenreHead(song)
    local gid = SongGenreId(song)
    return PickText(GENRE_HEADS[gid], "编曲不花哨，但每一轨都摆得正")
end

--- 概念句：主题句在前、情绪短评以逗号并入同一句（白名单校验沿用，避免初恋+热血这类撞车）。
--- 主题/情绪只配其一时单写；都缺（无 axes 的曲目）时返回空串。
local function ConceptLine(song)
    local theme = ThemeHook(song)
    local mood = MoodHook(song)
    if theme ~= "" and mood ~= "" then
        return FullSentence(string.gsub(theme, "。$", "") .. "，" .. mood)
    end
    if theme ~= "" then return FullSentence(theme) end
    if mood ~= "" then return FullSentence(mood) end
    return ""
end

--- 营销号正文骨架：定性句 + 概念句 +（半数概率）编制句 + 传播句。
--- 每条钩子独立成句（句号分隔），总量 2~4 句。
--- 旧版把 5 个碎片用逗号连成一句，读起来像功能清单，是「尬文」的主要来源。
local function SongBody(song)
    local parts = {}
    local head = FullSentence(GenreHead(song))
    if head ~= "" then table.insert(parts, head) end
    local concept = ConceptLine(song)
    if concept ~= "" then table.insert(parts, concept) end
    if math.random() < 0.5 then
        local texture = TextureHook(song)
        if texture and texture ~= "" then
            table.insert(parts, FullSentence(texture))
        end
    end
    table.insert(parts, FullSentence(GenreListen(song)))
    return table.concat(parts)
end

-- 出道/回归长文：正式上线只用预告/试听/造型图，不用「路透」
local function ComposeReleaseArticle(kind, groupName, albumTitle, song)
    local voice = VoiceOf(song)
    local title = albumTitle
    if kind == "debut" then
        local open = string.format(PickText(DEBUT_OPENS[voice], DEBUT_OPENS.hype[1]), groupName, title)
        return JoinSentences(open, SongBody(song), PickText(DEBUT_CLOSES[voice]), Hashtag(groupName, title))
    end
    local open = string.format(PickText(COMEBACK_OPENS[voice], COMEBACK_OPENS.hype[1]), groupName, title)
    return JoinSentences(open, SongBody(song), PickText(COMEBACK_CLOSES[voice]), Hashtag(groupName, title))
end

local function ComposeSongHotArticle(title, song, groupName)
    local open = string.format(Pick(SONG_HOT_OPENS), title)
    return JoinSentences(open, SongBody(song), Pick(SONG_HOT_CLOSES), Hashtag(groupName, title))
end

local function ComposeNumberOneArticle(groupName, showName, song)
    local open = string.format(Pick(NUMBER_ONE_OPENS), groupName, showName)
    local body = string.format("%s。", GenreStageGood(song))
    return JoinSentences(open, body, Pick(STAGE_GOOD_CLOSES), Hashtag(groupName))
end

local function ComposeStageHighArticle(groupName, showName, song)
    local open = string.format(Pick(STAGE_HIGH_OPENS), groupName, showName)
    local body = string.format("%s。", GenreStageGood(song))
    return JoinSentences(open, body, Pick(STAGE_GOOD_CLOSES), Hashtag(groupName))
end

local function ComposeStageLowArticle(groupName, showName, song)
    local open = string.format(Pick(STAGE_LOW_OPENS), groupName, showName)
    local body = string.format("%s。", GenreStageBad(song))
    return JoinSentences(open, body, Pick(STAGE_BAD_CLOSES), Hashtag(groupName))
end

local function ComposeMagazineArticle(groupName, magazine)
    local open = string.format(Pick(MAGAZINE_OPENS), groupName, magazine)
    return JoinSentences(open, Pick(MAGAZINE_BODIES), Pick(MAGAZINE_CLOSES), Hashtag(groupName))
end

local function ComposeSalesArticle(albumTitle, groupName)
    local open = string.format(Pick(SALES_OPENS), albumTitle)
    return JoinSentences(open, Pick(SALES_BODIES), Pick(SALES_CLOSES), Hashtag(groupName, albumTitle))
end

local function EventKey(candidate)
    return table.concat({
        tostring(candidate.ownerId or "local"),
        tostring(candidate.source or "event"),
        tostring(candidate.groupId or ""),
        tostring(candidate.releaseId or ""),
        tostring(candidate.songId or ""),
        tostring(candidate.targetType or ""),
        tostring(candidate.targetId or ""),
    }, "|")
end

--- 事件热搜提交分发：
--- 服务端（多人模式）挂 _hotSubmitter 后提交到全局共享榜；
--- 未挂载时（单机模式）提交到本地榜。
function SubmitEvent(sim, candidate)
    candidate = candidate or {}
    candidate.at = candidate.at or sim.state.now
    candidate.ownerId = candidate.ownerId or sim.ownerId or "local"
    candidate.eventKey = candidate.eventKey or EventKey(candidate)
    candidate.eventId = candidate.eventId or candidate.eventKey
    candidate.activeSince = candidate.activeSince or candidate.at
    candidate.feedback = candidate.feedback or {}
    -- 路人粉拉动趋势热度（热搜话题涨得快）；同时补充团名/风格随条目持久化
    -- （跨服热搜与默认热搜不依赖客户端本地 state 也能生成带名字的生态位评论）
    if candidate.groupId and sim.state.groups[candidate.groupId] then
        local group = sim.state.groups[candidate.groupId]
        local casual = Shared.GroupCasual(sim.state, group)
        candidate.heat = (candidate.heat or 0) * (1 + casual / (Catalogs.FAN_POWER.trendCasualCoef or 15000))
        if not candidate.groupName then candidate.groupName = group.name or "" end
        if not candidate.groupStyle then candidate.groupStyle = group.groupStyle or "pure" end
    end
    if candidate.songId and sim.state.songs[candidate.songId] then
        local song = sim.state.songs[candidate.songId]
        if not candidate.songTitle then candidate.songTitle = song.title or "" end
        candidate.feedback.qualityBand = candidate.feedback.qualityBand or QualityBand(song)
        candidate.feedback.emergenceBand = candidate.feedback.emergenceBand or EmergenceBand(song)
        candidate.feedback.dimsPoolKeys = candidate.feedback.dimsPoolKeys or DimsPoolKeys(song)
    end
    if candidate.releaseId and sim.state.releases[candidate.releaseId] then
        local release = sim.state.releases[candidate.releaseId]
        if not candidate.albumTitle then candidate.albumTitle = release.title or "" end
    end
    if candidate.targetType == "idol" and candidate.targetId and sim.state.idols[candidate.targetId] then
        local idol = sim.state.idols[candidate.targetId]
        if not candidate.feedback.focusKey and type(idol.traits) == "table" then
            candidate.feedback.focusKey = idol.traits[1]
        end
    end
    local submitter = sim._hotSubmitter
    if submitter then
        local result = submitter(sim, candidate)
        if sim.state and sim.state.weibo then
            sim.state.weibo.hot = {}
        end
        return result
    end
    local wb = EnsureState(sim)
    return WeiboService.ApplyHotEntry(wb, candidate)
end

function WeiboService.SubmitEvent(sim, candidate)
    return SubmitEvent(sim, candidate)
end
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

--- 性格+特质合并的趋势修正（个人热搜共同读这份）：
-- snsMul       热度倍率（特质社牛/天生上镜 + 性格温柔/元气）
-- trendScore   热度点数（特质舞台怪物/冒失鬼 + 性格天然呆/自信/内敛）
-- badTrendProb 坏热搜概率修正（仅性格提供，直接叠加到坏趋势判定概率）
local function IdolTrendMods(idol)
    if not idol then return { snsMul = 1, trendScore = 0, badTrendProb = 0 } end
    local traits = idol.traits or {}
    return {
        snsMul = 1 + Shared.TraitSum(traits, "snsMul")
            + Shared.PersonalitySum(idol.personality, "snsMul"),
        trendScore = Shared.TraitSum(traits, "trendScore")
            + Shared.PersonalitySum(idol.personality, "trendScore"),
        badTrendProb = Shared.PersonalitySum(idol.personality, "badTrendProb"),
    }
end

--- 提交一条个人趋势（单人热搜）：好趋势吸粉+心情，坏趋势掉粉+心情
-- heat 由调用方按讨论度计算（见 PersonTrendHeat）
local function SubmitPersonTrend(sim, idol, tone, releaseId, heat)
    if not idol then return nil end
    -- 性格+天赋：趋势热度产出（社牛 +10%、天生上镜 +8%、天然呆话题度 +3、内敛 -2 等）
    local mods = IdolTrendMods(idol)
    heat = MathUtil.Round((heat or 0) * mods.snsMul + mods.trendScore)
    local source = tone == "good" and "idol_good" or "idol_bad"
    local pool = Catalogs.WEIBO_PERSON_TRENDS or {}
    local defs = pool[source]
    if not defs or #defs == 0 then return nil end
    local def = defs[math.random(1, #defs)]
    local body = def.detail
    if type(def.details) == "table" and #def.details > 0 then
        body = Pick(def.details)
    end
    -- 收尾优先用该类趋势的专属池（采访配「被哪句话圈了」、舞台配「反复看哪一秒」），
    -- 未配置时回退共享 goodCloses/badCloses
    local closePool = def.closes
    if type(closePool) ~= "table" or #closePool == 0 then
        closePool = tone == "good" and pool.goodCloses or pool.badCloses
    end
    local close = ""
    if type(closePool) == "table" and #closePool > 0 then
        close = Pick(closePool)
    end
    local detail = AppendCloseSentence(Fill(tostring(body or ""), { name = idol.name }), close)
    return SubmitEvent(sim, {
        text = Fill(def.text, { name = idol.name }),
        heat = heat,
        source = source,
        groupId = idol.groupId,
        releaseId = releaseId,
        tone = tone,
        targetType = "idol",
        targetId = idol.id,
        memberName = idol.name,
        detail = detail,
    })
end

--- 趋势效果结算：每 10 分钟运行一次，作用于所有在榜趋势。
-- 个人趋势（idol_good/idol_bad）→ 偶像个人粉丝 + 心情；
-- 组合趋势（出道/回归/一位/封神/销量=好，舞台争议=坏）→ 团体粉丝。
-- 影响幅度随热度缩放：热度越高，在榜期间影响越大。
function WeiboService.SettleTrendEffects(sim, entriesOverride, fromTime, toTime)
    local wb = EnsureState(sim)
    local entries = entriesOverride
    if type(entries) ~= "table" then
        if sim._hotBoardProvider then
            entries = sim._hotBoardProvider() or {}
        else
            entries = wb.hot or {}
        end
    end

    local ownerId = tostring(sim.ownerId or "local")
    local now = tonumber(toTime) or tonumber(sim.state.now) or 0
    local hasInterval = fromTime ~= nil or toTime ~= nil
    local startTime = tonumber(fromTime) or (now - 600)

    for _, item in ipairs(entries) do
        local itemOwnerId = tostring(item.ownerId or "local")
        local activeSince = tonumber(item.activeSince) or tonumber(item.at) or 0
        local removedAt = tonumber(item.removedAt)
        local effectiveStart
        local effectiveEnd
        if hasInterval then
            effectiveStart = math.max(startTime, activeSince)
            effectiveEnd = math.min(now, removedAt or math.huge)
        else
            effectiveStart = startTime
            effectiveEnd = math.min(now, removedAt or math.huge)
        end

        local activeInWindow = hasInterval
            and effectiveEnd > effectiveStart
            or (activeSince <= now and effectiveEnd > effectiveStart)
        if itemOwnerId == ownerId and activeInWindow then
            -- 非区间调用代表一次在线 10 分钟结算；区间调用用于离线逐段补算。
            -- 只有在榜期间与结算窗口相交时，趋势才产生收益。
            local heat = tonumber(item.heat) or 0
            local factor = 1 + heat / 100

            if item.targetType == "idol" and item.targetId then
                local idol = sim.state.idols[item.targetId]
                if idol and idol.status ~= "retired" then
                    idol.condition = idol.condition or {}
                    local mood = tonumber(idol.condition.mood) or 80
                    local moodDelta = TREND_MOOD_PER_TICK[item.tone] or 0
                    local haterFactor = Shared.HaterGrowthFactor(idol.haters or 0)
                    if item.tone == "good" then
                        local gain = math.max(1, MathUtil.Round(6 * factor * haterFactor))
                        Shared.AddIdolFans(idol, gain, "trend")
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
                    local haterFactor = Shared.HaterGrowthFactor(
                        Shared.GroupHaters(sim.state, group)
                    )
                    if tone == "good" then
                        local gain = math.max(1, MathUtil.Round(12 * factor * haterFactor))
                        group.dedicatedFans = (group.dedicatedFans or 0) + gain
                        Shared.TrackDayFanGain(sim.state, gain, "trend")
                    elseif tone == "bad" then
                        group.dedicatedFans = math.max(0,
                            (group.dedicatedFans or 0) - MathUtil.Round(16 * factor))
                        for _, idolId in ipairs(group.memberIds or {}) do
                            local idol = sim.state.idols[idolId]
                            if idol then
                                idol.haters = math.max(0,
                                    (idol.haters or 0) + Catalogs.HATER.gainBadGroupTrend)
                            end
                        end
                    end
                end
            end
        end
    end

    -- 个人粉和专属团粉盘都会影响派生的公司粉/组合粉，结算后统一刷新。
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
            source = kind,
            tone = "good",
            feedback = {
                qualityBand = QualityBand(song),
                emergenceBand = EmergenceBand(song),
                dimsPoolKeys = DimsPoolKeys(song),
                styleKey = group.groupStyle or "pure",
            },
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
    -- 公开当下只写上线，不抢跑尚未发生的舞台。
    local detail = ComposeReleaseArticle(kind, group.name, albumTitle, song)
    SubmitEvent(sim, {
        text = HotTopic(kind, { group = group.name, album = albumTitle }),
        heat = heat,
        source = kind,
        groupId = group.id,
        releaseId = release.id,
        songId = song and song.id,
        tone = "good",
        targetType = "group",
        targetId = group.id,
        detail = detail,
    })
    -- 主打质量高 → 曲目话题
    if titleSong and titleSong.quality >= 78 then
        local songDetail = ComposeSongHotArticle(titleSong.title, titleSong, group.name)
        SubmitEvent(sim, {
            text = HotTopic("song_hot", { song = titleSong.title }),
            heat = math.max(heat * 0.8, 38),
            source = "song_hot",
            groupId = group.id,
            releaseId = release.id,
            songId = titleSong.id,
            tone = "good",
            targetType = "group",
            targetId = group.id,
            detail = songDetail,
        })
    end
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
            songId = release.titleSongId,
            tone = "good",
            targetType = "group",
            targetId = release.groupId,
            detail = ComposeSalesArticle(release.title, group.name),
        })
    end
    -- 收尾评论已移除：微博评论固定 10 条、发博时一次性生成，结算时不再追加
end

-- ===== 活动热搜：预告片/杂志/见面会/社交 在活动结算时按概率+冷却提交 =====

-- 活动热搜冷却（小时）：活动本身 10 分钟一次，热搜用冷却节流，避免刷屏
local ACTIVITY_TREND_COOLDOWN_HOURS = {
    teaser = 6,
    magazine = 4,
    fansign = 6,
    social = 6,
}
-- 活动热搜触发概率（每次结算掷骰；同事件重复触发只刷新热度不新增词条）
local ACTIVITY_TREND_CHANCE = {
    teaser = 0.40,
    magazine = 0.55,
    fansign = 0.45,
    social = 0.30,
}

--- 活动参与成员平均质量分（多个检查属性取均值；无成员时回退 50）
local function MemberActivityQuality(sim, schedule, checks)
    local state = sim.state
    local sum, count = 0, 0
    for _, idolId in ipairs((schedule and schedule.idolIds) or {}) do
        local idol = state.idols and state.idols[idolId]
        if idol then
            local s = 0
            for _, key in ipairs(checks or {}) do
                s = s + (tonumber((idol.stats or {})[key]) or 50)
            end
            sum = sum + s / math.max(1, #checks)
            count = count + 1
        end
    end
    if count == 0 then return 50 end
    return sum / count
end

--- 活动热搜冷却检查 + 概率判定：
-- 首次触发保证（玩家第一次做该类活动必有热搜反馈），后续按概率；冷却在真正提交后记录
local function ActivityTrendAllowed(sim, activityId)
    local wb = EnsureState(sim)
    wb._trendCd = wb._trendCd or {}
    local readyAt = wb._trendCd["act_" .. activityId]
    if readyAt and sim.state.now < readyAt then return false end
    if readyAt ~= nil and math.random() > (ACTIVITY_TREND_CHANCE[activityId] or 0.4) then
        return false
    end
    return true
end

--- 记录活动热搜冷却（提交成功后调用）
local function ActivityTrendRecord(sim, activityId)
    local wb = EnsureState(sim)
    wb._trendCd = wb._trendCd or {}
    wb._trendCd["act_" .. activityId] = sim.state.now
        + (ACTIVITY_TREND_COOLDOWN_HOURS[activityId] or 6) * Time.HOUR
end

--- 活动热搜正文（好坏两套，营销号口吻，不暴露内部数值）
local ACTIVITY_ARTICLE = {
    teaser_good = {
        "预告片一出来讨论就起来了，质感比预想里更足。",
        "预告把概念先立住了，评论区已经在逐帧找细节。",
        "这版预告的完成度比预期高，路人盘已经开始蹲。",
    },
    teaser_bad = {
        "预告片被截出来讨论了，有几段镜头被吐槽得很直接。",
        "预告一出争议就来了，期待值被泼了盆冷水。",
        "这版预告没接住之前的期待，评论区已经开吵。",
    },
    magazine_bad = {
        "这组造型被截出来吐槽了，色调和妆造都有人不满意。",
        "杂志照一放出争议就起来了，造型师被点名。",
        "成片出来后讨论的方向不太对，评论区没留多少面子。",
    },
    fansign_good = {
        "见面会现场气氛很好，互动环节被剪出来反复转。",
        "这轮见面会名场面不少，粉丝和路人都吃得很开心。",
        "线下见面会的反应是真实的，这段互动已经传开了。",
    },
    fansign_bad = {
        "见面会现场的片段被截出来了，有段互动不太好看。",
        "见面会翻车片段在转，评论区已经逐帧分析。",
        "这场见面会的一段互动被放大讨论，舆论两边都在吵。",
    },
}

local function PickArticle(key)
    return Pick(ACTIVITY_ARTICLE[key] or {})
end

local function GroupHeatBase(group)
    return math.min(15, (group and group.groupFans or 0) / 300)
end

--- 预告片热搜：筹备期拍摄，质量高「期待拉满」/ 质量低「预告被嘲」
local function SubmitTeaserTrend(sim, schedule, group)
    local state = sim.state
    local release = group.currentReleaseId and state.releases[group.currentReleaseId] or nil
    if not release then return end  -- 无筹备专辑不上热搜
    local albumTitle = release.title or "未命名专辑"
    local quality = MemberActivityQuality(sim, schedule, { "stage", "looks" })
    local good = quality >= 62
    local heat = MathUtil.Round((good and 20 or 14) + quality * 0.18 + GroupHeatBase(group))
    local songTitle = release.titleSongId and state.songs[release.titleSongId]
        and state.songs[release.titleSongId].title or nil
    local detail = string.format("「%s」新专《%s》预告片上线。%s",
        group.name, albumTitle, PickArticle(good and "teaser_good" or "teaser_bad"))
    if songTitle then detail = detail .. string.format(" #%s%s#", group.name, songTitle) end
    return SubmitEvent(sim, {
        text = string.format("《%s》预告%s", albumTitle, good and "公开" or "被嘲"),
        heat = heat,
        source = good and "teaser" or "teaser_bad",
        kind = good and "teaser" or "teaser_bad",
        groupId = group.id,
        releaseId = release.id,
        songId = release.titleSongId,
        tone = good and "good" or "bad",
        targetType = "group",
        targetId = group.id,
        detail = detail,
    })
end

--- 杂志热搜：发公司微博 + 造型质量决定好/坏热搜（原 PublishMagazinePost 逻辑迁移至此）
local function SubmitMagazineTrend(sim, schedule, group)
    local magazineName = Pick(Catalogs.MAGAZINE_NAMES or { "星光周刊" })
    -- 公司微博（与出道/回归微博同一套插入）
    InsertPost(sim, "magazine",
        Fill(Pick(Catalogs.WEIBO_POST_TEMPLATES.magazine or {}), { group = group.name, magazine = magazineName }),
        group, { likesBase = 4000, source = "magazine" })
    local quality = MemberActivityQuality(sim, schedule, { "looks" })
    local good = quality >= 60
    local heat = MathUtil.Round((good and 18 or 13) + quality * 0.18 + GroupHeatBase(group))
    local body = good and "这组造型完成度很高，封面一公开讨论就跟上了。" or PickArticle("magazine_bad")
    local detail = string.format("「%s」登上《%s》封面。%s #%s#",
        group.name, magazineName, body, group.name)
    return SubmitEvent(sim, {
        text = good and string.format("%s杂志大片", group.name)
            or string.format("%s杂志造型被嘲", group.name),
        heat = heat,
        source = good and "magazine" or "magazine_bad",
        kind = good and "magazine" or "magazine_bad",
        groupId = group.id,
        groupName = group.name,
        groupStyle = group.groupStyle or "pure",
        tone = good and "good" or "bad",
        targetType = "group",
        targetId = group.id,
        detail = detail,
    })
end

--- 见面会热搜：舞台表现决定名场面/翻车，表现好附带高关注成员个人趋势
local function SubmitFansignTrend(sim, schedule, group)
    local state = sim.state
    local release = group.currentReleaseId and state.releases[group.currentReleaseId] or nil
    local quality = MemberActivityQuality(sim, schedule, { "stage", "looks" })
    local good = quality >= 60
    local heat = MathUtil.Round((good and 24 or 16) + quality * 0.2 + GroupHeatBase(group))
    local detail = string.format("「%s」粉丝见面会。%s",
        group.name, PickArticle(good and "fansign_good" or "fansign_bad"))
    if good then detail = detail .. string.format(" #%s#", group.name) end
    local item = SubmitEvent(sim, {
        text = good and string.format("%s见面会名场面", group.name)
            or string.format("%s见面会翻车现场", group.name),
        heat = heat,
        source = good and "fansign" or "fansign_bad",
        kind = good and "fansign" or "fansign_bad",
        groupId = group.id,
        releaseId = release and release.id or nil,
        songId = release and release.titleSongId or nil,
        tone = good and "good" or "bad",
        targetType = "group",
        targetId = group.id,
        detail = detail,
    })
    -- 见面会表现好：高关注成员顺势收获个人好趋势
    if good and release then
        local scored = {}
        for _, idolId in ipairs(group.memberIds or {}) do
            local idol = state.idols[idolId]
            if idol then
                table.insert(scored, { idol = idol, score = MemberFeedbackScore(sim, idol, release) })
            end
        end
        table.sort(scored, function(a, b) return a.score > b.score end)
        local top = scored[1]
        if top and top.score >= 60 then
            SubmitPersonTrend(sim, top.idol, "good", release.id, PersonTrendHeat(top.score, 70, "good"))
        end
    end
    return item
end

--- 社交更新热搜：按性格抽话题池（天然呆→呆萌名场面，自信→舞台宣言/发言争议…）
local function SubmitSocialTrend(sim, schedule, group)
    local state = sim.state
    local idolIds = (schedule and schedule.idolIds) or group.memberIds or {}
    if #idolIds == 0 then return end
    local idol = state.idols[idolIds[math.random(1, #idolIds)]]
    if not idol or idol.status == "retired" then return end
    local pool = (Catalogs.WEIBO_PERSONALITY_TRENDS or {})[idol.personality] or {}
    if #pool == 0 then return end
    local def = pool[math.random(1, #pool)]
    local tone = def.tone or "good"
    local release = group.currentReleaseId and state.releases[group.currentReleaseId] or nil
    local mods = IdolTrendMods(idol)
    local detail = Fill(tostring(Pick(def.details) or ""), { name = idol.name })
    -- 收尾优先用该条趋势的专属池，未配置时回退共享池（性格趋势多为通用场景）
    local close = ""
    if type(def.closes) == "table" and #def.closes > 0 then
        close = Pick(def.closes)
    else
        local sharedPool = (Catalogs.WEIBO_PERSON_TRENDS or {})[tone == "good" and "goodCloses" or "badCloses"]
        close = Pick(sharedPool or {})
    end
    detail = AppendCloseSentence(detail, close)
    local heat = MathUtil.Round(((tone == "good" and 16 or 13) + mods.trendScore) * mods.snsMul)
    return SubmitEvent(sim, {
        text = Fill(def.text, { name = idol.name }),
        heat = heat,
        source = tone == "good" and "idol_good" or "idol_bad",
        kind = tone == "good" and "idol_good" or "idol_bad",
        groupId = idol.groupId,
        releaseId = release and release.id or nil,
        tone = tone,
        targetType = "idol",
        targetId = idol.id,
        memberName = idol.name,
        detail = detail,
    })
end

--- 活动结算热搜入口：由 ActivityService.SettleActivity 调用（4 类活动统一）
-- 冷却在真正提交成功后记录（如预告片无筹备专辑、社交无成员时不浪费冷却）
function WeiboService.OnActivitySettled(sim, schedule, def, group)
    if not sim or not schedule or not def or not group then return end
    if not ActivityTrendAllowed(sim, def.id) then return end
    local submitted
    if def.id == "teaser" then
        submitted = SubmitTeaserTrend(sim, schedule, group)
    elseif def.id == "magazine" then
        submitted = SubmitMagazineTrend(sim, schedule, group)
    elseif def.id == "fansign" then
        submitted = SubmitFansignTrend(sim, schedule, group)
    elseif def.id == "social" then
        submitted = SubmitSocialTrend(sim, schedule, group)
    end
    if submitted then
        ActivityTrendRecord(sim, def.id)
    end
end

-- ===== 环境热搜：回归期随机个人趋势 + 低状态成员热搜（SimulationFacade._Advance 驱动） =====

local AMBIENT_INTERVAL_HOURS = 8      -- 回归期趋势骰间隔
local AMBIENT_TRIGGER_CHANCE = 0.55   -- 每次掷骰触发概率
local STATE_TREND_INTERVAL_HOURS = 12 -- 低状态热搜的最小间隔
local PERSON_TREND_CD_HOURS = 24      -- 每人热搜冷却（避免同人刷屏）

--- 按回归分趴加权选一个成员（曝光越多越容易被讨论）
local function WeightedMemberPick(sim, group, release)
    local state = sim.state
    local parts = release and release.parts or {}
    local list, total = {}, 0
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then
            local w = (tonumber(parts[idolId]) or 0) + 10  -- 保底权重
            total = total + w
            table.insert(list, { idol = idol, w = w })
        end
    end
    if #list == 0 or total <= 0 then return nil end
    local roll = math.random() * total
    for _, item in ipairs(list) do
        roll = roll - item.w
        if roll <= 0 then return item.idol end
    end
    return list[#list].idol
end

--- 舞台/综艺结算的个人热搜（设计 §9.5）：从 live 事件流里筛「极端主角」提交单人词条。
--- 触发阈值：
---   坏词条 —— 本场负面事件 ≥ 2 次，或单次表现骤降 ≤ -7（走位失误级以上）；
---   好词条 —— 单次表现提升 ≥ 6（高音高光级），且整体收在正区间。
--- 同一人不重复出镜；若好/坏撞上同一人，坏（黑红）优先。每场合计最多 2 条，
--- 词条文案池按 tone 自动抽取（WEIBO_PERSON_TRENDS），热度走 PersonTrendHeat 同一口径。
local function SubmitStagePersonalTrends(sim, show, group, release)
    local live = type(show) == "table" and show.live or nil
    if not live or type(live.events) ~= "table" or #live.events == 0 then return end
    local state = sim.state

    -- 按 actorId 聚合本场的表现轨迹
    local statsById = {}
    for _, event in ipairs(live.events) do
        local actorKey = tostring(event.actorId or "")
        if actorKey ~= "" then
            local stat = statsById[actorKey]
            if not stat then
                stat = { sumDelta = 0, negativeCount = 0, bestDelta = 0, worstDelta = 0 }
                statsById[actorKey] = stat
            end
            local delta = tonumber(event.completionDelta) or 0
            stat.sumDelta = stat.sumDelta + delta
            if delta > stat.bestDelta then stat.bestDelta = delta end
            if delta < stat.worstDelta then stat.worstDelta = delta end
            if event.category == "negative" then
                stat.negativeCount = stat.negativeCount + 1
            end
        end
    end

    local goodPick, badPick
    for actorKey, stat in pairs(statsById) do
        local idol = state.idols[actorKey]
        if idol then
            local member = live.members and live.members[idol.id] or nil
            local completion = (member and tonumber(member.completion)) or 60
            local negatives = math.max(member and (member.negativeCount or 0) or 0, stat.negativeCount)
            -- 好候选：高光级表现 → 取完成度最高者
            if stat.bestDelta >= 6 and stat.sumDelta > 0
                and (not goodPick or completion > goodPick.completion) then
                goodPick = { idol = idol, completion = completion }
            end
            -- 坏候选：连击翻车或重大失误 → 取完成度最低者
            if (negatives >= 2 or stat.worstDelta <= -7)
                and (not badPick or completion < badPick.completion) then
                badPick = { idol = idol, completion = completion }
            end
        end
    end

    local releaseId = release and release.id or nil
    if badPick then
        local attention = AmbientAttention(sim, badPick.idol, release)
        SubmitPersonTrend(sim, badPick.idol, "bad", releaseId,
            PersonTrendHeat(attention, badPick.completion, "bad"))
    end
    if goodPick and badPick and goodPick.idol.id == badPick.idol.id then
        return -- 同一主角不出双词条（坏已占用）
    end
    if goodPick then
        local attention = AmbientAttention(sim, goodPick.idol, release)
        SubmitPersonTrend(sim, goodPick.idol, "good", releaseId,
            PersonTrendHeat(attention, goodPick.completion, "good"))
    end
end

-- 舞台/综艺结算钩子（ShowService.SettleShow 调用）：提交本场的个人热搜词条
function WeiboService.OnStagePersonalTrends(sim, show, group, release)
    return SubmitStagePersonalTrends(sim, show, group, release)
end

--- 提交一条环境个人趋势（带 24h 个人冷却；坏概率受表现/状态/性格修正）
local function TrySubmitAmbientTrend(sim, idol, release, forceBad)
    if not idol or idol.status == "retired" then return end
    local state = sim.state
    local wb = EnsureState(sim)
    wb._trendCd = wb._trendCd or {}
    local cdKey = "trend_" .. idol.id
    local readyAt = wb._trendCd[cdKey]
    if readyAt and state.now < readyAt then return end
    wb._trendCd[cdKey] = state.now + PERSON_TREND_CD_HOURS * Time.HOUR

    local stats = idol.stats or {}
    local avg = ((stats.vocal or 50) + (stats.dance or 50) + (stats.stage or 50)
        + (stats.rap or 50) + (stats.looks or 50)) / 5
    local cond = idol.condition or {}
    local stamina = tonumber(cond.stamina) or 80
    local mood = tonumber(cond.mood) or 80
    local mods = IdolTrendMods(idol)
    -- 坏趋势概率：基准 0.22，表现越好越低、状态越差越高，性格修正（稳重 -0.3 / 自信 +0.15 …）
    local badProb = 0.22
        - (avg - 50) / 150
        + (stamina < 40 and 0.12 or 0)
        + (mood < 40 and 0.12 or 0)
        + mods.badTrendProb
    badProb = MathUtil.Clamp(badProb, 0.05, 0.7)
    local tone = forceBad and "bad" or (math.random() < badProb and "bad" or "good")
    local releaseId = release and release.id or nil
    return SubmitPersonTrend(sim, idol, tone, releaseId,
        PersonTrendHeat(AmbientAttention(sim, idol, release), avg, tone))
end

--- 环境热搜推进（SimulationFacade 每 tick 调用，内部按间隔累计）：
-- 1. 回归期随机个人趋势：每 8h 掷骰，为回归中的组合按分趴加权选成员
-- 2. 低状态热搜：体力/心情 <25 的成员每 12h 触发一次「状态不佳」（坏趋势）
function WeiboService.AdvanceAmbientTrends(sim, hours)
    local state = sim.state
    local wb = EnsureState(sim)
    -- 注意：累计器名不用 _ambientAcc（SchemaNormalize 会清除旧版同名字段），避免读档重置
    wb._ambientTrendAcc = (tonumber(wb._ambientTrendAcc) or 0) + math.max(0, tonumber(hours) or 0)
    if wb._ambientTrendAcc < AMBIENT_INTERVAL_HOURS then return end
    wb._ambientTrendAcc = wb._ambientTrendAcc - AMBIENT_INTERVAL_HOURS
    wb._trendCd = wb._trendCd or {}

    -- 1. 回归期随机个人趋势
    for _, release in pairs(state.releases or {}) do
        if release.state == "published" and release.promo then
            local group = state.groups[release.groupId]
            if group and math.random() < AMBIENT_TRIGGER_CHANCE then
                local idol = WeightedMemberPick(sim, group, release)
                if idol then
                    TrySubmitAmbientTrend(sim, idol, release, false)
                end
            end
        end
    end

    -- 2. 低状态成员热搜（体力/心情过低 → 状态不佳被讨论）
    for _, idol in pairs(state.idols or {}) do
        if idol.status ~= "retired" then
            local cond = idol.condition or {}
            local stamina = tonumber(cond.stamina) or 80
            local mood = tonumber(cond.mood) or 80
            if stamina < 25 or mood < 25 then
                local cdKey = "state_" .. idol.id
                local readyAt = wb._trendCd[cdKey]
                if not readyAt or state.now >= readyAt then
                    wb._trendCd[cdKey] = state.now + STATE_TREND_INTERVAL_HOURS * Time.HOUR
                    TrySubmitAmbientTrend(sim, idol, nil, true)
                end
            end
        end
    end
end

return WeiboService

end
return WeiboEvents
