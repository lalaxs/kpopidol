--[[
  ProfileReviews — 档案页「评价」页签：模拟微博评论流（死忠/路人/黑粉）。
  评论由偶像的性格 + 七维属性 + 粉丝结构确定性生成：
    - 同一签名（性格/属性/粉丝量档）永远生成同一组评论（跨会话一致、刷新不跳变）；
    - 签名随养成变化：属性涨上去，夸的属性会跟着换；黑粉变多，评论里黑粉占比上升。
  网名与口吻复用微博评论区的 NetizenNames / WEIBO_PROFILE_REVIEWS 体系。
  纯展示附属：不进存档、不参与模拟结算。
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local NetizenNames = require("IdolCompany.Domain.NetizenNames")
local Rng = require("IdolCompany.Core.Rng")
local Shared = require("IdolCompany.UI.Shared")

local ProfileReviews = {}
local FormatNumber = Shared.FormatNumber

--- math.random 兼容的确定性随机源（与 WeiboService.DeterministicRng 同接口）
local function MakeRng(seedText)
    local next = Rng.Generator(Rng.Seed(seedText))
    return function(a, b)
        local u = next()
        if a == nil then return u end
        if b == nil then return math.floor(u * a) + 1 end
        return math.floor(u * (b - a + 1)) + a
    end
end

--- 参与评论的属性 → 展示名（口径与档案属性页一致，含情商）
local REVIEW_STATS = {
    { id = "vocal", label = "演唱" },
    { id = "dance", label = "舞蹈" },
    { id = "stage", label = "台风" },
    { id = "rap", label = "说唱" },
    { id = "looks", label = "外貌" },
    { id = "eq", label = "情商" },
    { id = "iq", label = "智商" },
    { id = "creative", label = "创作" },
}

--- 评价数量：粉丝未到 1000 → 0 条（显示「暂无粉丝留言」）；
--- 1000 粉起 1 条，此后每多 2000 粉 +1 条；上限 6 条。
local function ReviewCount(person)
    local fans = math.max(0, tonumber(person.personalFans) or 0)
    if fans < 1000 then return 0 end
    return math.min(6, 1 + math.floor((fans - 1000) / 2000))
end

--- 是否走创作路线（决定「创作」维度是否参与评点）：
---   拥有「文艺气质」特质（lyric_soul，创作成长 +12%），或创作属性练到 80+（明确投入创作课）。
---   两者都不满足的偶像不走创作路线，夸/嘲都不会落在创作上（歌词/自作曲等文案不出现）。
local function HasCreativeIdentity(person)
    if not person then return false end
    for _, traitId in ipairs(person.traits or {}) do
        if traitId == "lyric_soul" then return true end
    end
    local stats = person.stats or {}
    return (tonumber(stats.creative) or 0) >= 80
end

--- 生成签名：日期 + 性格 + 属性 + 创作路线 + 黑粉量档。
---   日期：评价按现实日期每日更新（同一天内内容稳定，跨天换一批）；
---   粉丝按「评价数量档」分桶：同档内粉丝小幅波动不重建（防刷新跳变），跨档才换数量与内容。
local function Signature(person)
    local stats = person.stats or {}
    local parts = { os.date("%Y%m%d"), tostring(person.personality or "") }
    for _, def in ipairs(REVIEW_STATS) do
        parts[#parts + 1] = tostring(math.floor(tonumber(stats[def.id]) or 0))
    end
    parts[#parts + 1] = tostring(ReviewCount(person))
    parts[#parts + 1] = tostring(HasCreativeIdentity(person) and 1 or 0)
    parts[#parts + 1] = tostring(math.floor(math.max(0, tonumber(person.haters) or 0) / 20))
    return table.concat(parts, "|")
end

local function PickFrom(pool, rnd)
    pool = pool or {}
    if type(pool) == "table" and #pool > 0 then
        return pool[rnd(1, #pool)]
    end
    return nil
end

--- 角色 → 评论池键（数据池按「死忠 loyal / 路人 passerby / 黑粉 hater」命名）
local ROLE_POOL_KEYS = { fan = "loyal", passerby = "passerby", hater = "hater" }

--- 取名字最后一个字（UTF-8 安全；非法序列回退最后一个字节）
local function LastChar(name)
    name = tostring(name or "")
    if name == "" then return "" end
    local ok, last = pcall(function()
        local char = nil
        for _, code in utf8.codes(name) do char = utf8.char(code) end
        return char
    end)
    if ok and last then return last end
    return string.sub(name, -1)
end

--- 名字昵称：小x / xx（x=名字末字），如 姜予安 → 小安 / 安安
local function NameNicknames(person)
    local name = tostring(person and person.name or "")
    local last = LastChar(name)
    if last == "" then return {} end
    return { "小" .. last, last .. last }
end

--- 对偶像的称呼池：按角色区分——
---   死忠：爱称（女→欧尼/姐姐，男→欧巴/哥哥）+ 小x/xx + 直呼本名；
---   路人：本名 + 小x/xx；
---   黑粉：不用任何爱称，只用本名或「你」。
local function ChengweiPool(person, role)
    local name = tostring(person and person.name or "")
    if role == "hater" then
        return { name, "你" }
    end
    local nicknames = NameNicknames(person)
    if role == "passerby" then
        return { name, nicknames[1], nicknames[2] }
    end
    local gender = tostring(person and person.gender or "")
    local affectionate
    if gender == "F" or gender == "female" then
        affectionate = { "欧尼", "姐姐" }
    elseif gender == "M" or gender == "male" then
        affectionate = { "欧巴", "哥哥" }
    end
    if affectionate then
        return { affectionate[1], affectionate[2], nicknames[1], nicknames[2], name }
    end
    return { name, nicknames[1], nicknames[2] }
end

local function Chengwei(person, role, rnd)
    local pool = ChengweiPool(person, role)
    if rnd then return pool[rnd(1, #pool)] or pool[1] end
    return pool[1]
end

local function FillName(text, person, role, rnd)
    local term = Chengwei(person, role, rnd) or tostring(person and person.name or "")
    return tostring(text or "")
        :gsub("{chengwei}", term)
        :gsub("{name}", tostring(person and person.name or ""))
end

--- 评论文本槽：role + 触发池优先级，全部缺失时回退该角色 generic；
--- used 为本批次已用文案（填充后），优先挑未用过的，避免同屏重复。
local function BuildComment(pools, role, chains, person, rnd, used)
    local rolePool = pools[ROLE_POOL_KEYS[role] or role] or {}
    local function poolTexts(node)
        local list = {}
        if type(node) == "table" then
            for _, text in ipairs(node) do list[#list + 1] = text end
        end
        return list
    end
    -- 候选分组：先触发链（statStrong/statWeak/personality），generic 永远兜底
    local groups = {}
    for _, chain in ipairs(chains) do
        local node = rolePool
        for _, key in ipairs(chain) do
            node = type(node) == "table" and node[key] or nil
            if node == nil then break end
        end
        local texts = poolTexts(node)
        if #texts > 0 then groups[#groups + 1] = texts end
    end
    groups[#groups + 1] = poolTexts(rolePool.generic)
    -- 依次尝试每组：组内随机起点 + 线性探测，优先选本批次未出现过的文案
    local fallback
    for _, texts in ipairs(groups) do
        if #texts > 0 then
            local start = rnd(1, #texts)
            for offset = 0, #texts - 1 do
                local raw = texts[(start - 1 + offset) % #texts + 1]
                local filled = FillName(raw, person, role, rnd)
                if not (used and used[filled]) then return filled end
                fallback = fallback or filled
            end
        end
    end
    return fallback or ""
end

local cache_ = {} -- idolId -> { sig = string, comments = table }
local CACHE_LIMIT = 32

local function CachePut(idolId, sig, comments)
    cache_[idolId] = { sig = sig, comments = comments }
    -- 简易容量控制：超限清最早写入的一半（评论可随时重建，丢失无副作用）
    local count = 0
    for _ in pairs(cache_) do count = count + 1 end
    if count > CACHE_LIMIT then
        for key in pairs(cache_) do
            cache_[key] = nil
            count = count - 1
            if count <= CACHE_LIMIT / 2 then break end
        end
    end
end

--- 生成某偶像的评价评论（确定性 + 签名缓存）。
--- 返回 { { role="fan"/"passerby"/"hater", author, text, likes, dislikes }, ... }（按赞降序）
function ProfileReviews.Generate(person)
    if not person or not person.id then return {} end
    local totalFans = math.max(0, tonumber(person.personalFans) or 0)
    if totalFans < 1 then return {} end -- 还没形成讨论度：空状态

    local sig = Signature(person)
    local cached = cache_[person.id]
    if cached and cached.sig == sig then return cached.comments end

    local pools = Catalogs.WEIBO_PROFILE_REVIEWS or {}
    local rng = MakeRng("profile_reviews|" .. tostring(person.id) .. "|" .. sig)

    -- 最强 / 最弱属性（无值时视为 50 中位）。
    -- 非创作路线（无文艺气质特质且创作 <80）的偶像不评「创作」维度：
    -- 夸/嘲都不会落在写词、自作曲上（走创作路线的人才会被聊这个）。
    local stats = person.stats or {}
    local creativeIdentity = HasCreativeIdentity(person)
    local eligible = {}
    for _, def in ipairs(REVIEW_STATS) do
        if creativeIdentity or def.id ~= "creative" then
            table.insert(eligible, def)
        end
    end
    local best, worst
    for _, def in ipairs(eligible) do
        local v = tonumber(stats[def.id]) or 50
        if not best or v > best.v then best = { id = def.id, v = v } end
        if not worst or v < worst.v then worst = { id = def.id, v = v } end
    end

    local haters = math.max(0, tonumber(person.haters) or 0)
    local fansFactor = 1 + math.min(3, totalFans / 1000)

    local function roll(lo, hi)
        return math.max(1, math.floor(rng(lo, hi) * fansFactor))
    end

    local function attach(role, text)
        local likes, dislikes
        if role == "fan" then
            likes, dislikes = roll(60, 240), rng(0, 15)
        elseif role == "hater" then
            likes, dislikes = roll(5, 60), roll(30, 160)
        else
            likes, dislikes = roll(10, 80), rng(0, 10)
        end
        return {
            role = role,
            author = NetizenNames.GenerateForStyle(
                role == "fan" and "fan" or (role == "hater" and "hater" or "passerby"), rng),
            text = text,
            likes = likes,
            dislikes = dislikes,
        }
    end

    local comments = {}
    local used = {}

    -- 第二强属性（≥65 才被路人点名）
    local second
    for _, def in ipairs(eligible) do
        local v = tonumber(stats[def.id]) or 50
        if def.id ~= best.id and (not second or v > second.v) then
            second = { id = def.id, v = v }
        end
    end

    -- 槽位按优先级排列，按粉丝量取前 N 个：
    --   1 死忠夸最强属性 → 2 路人好奇 → 3 死忠夸性格 → 4 黑粉嘲最弱属性
    --   → 5 路人提次强属性 → 6 黑粉补位（零黑粉时换路人，口碑干净的体现）
    local slots = {
        { role = "fan", chains = best.v >= 70 and { { "statStrong", best.id } } or {} },
        { role = "passerby", chains = {} },
        { role = "fan", chains = person.personality
            and { { "personality", tostring(person.personality) } } or {} },
        { role = "hater", needsHater = true,
            chains = (haters > 0 and worst.v <= 58) and { { "statWeak", worst.id } } or {} },
        { role = "passerby", chains = (second and second.v >= 65)
            and { { "statStrong", second.id } } or {} },
        { role = "hater", needsHater = true, chains = {} },
    }

    local count = ReviewCount(person)
    for index, slot in ipairs(slots) do
        if index > count then break end
        local role = slot.role
        if slot.needsHater and haters <= 0 then role = "passerby" end
        local text = BuildComment(pools, role, slot.chains, person, rng, used)
        if text ~= "" then
            used[text] = true
            table.insert(comments, attach(role, text))
        end
    end

    table.sort(comments, function(a, b) return (a.likes or 0) > (b.likes or 0) end)
    CachePut(person.id, sig, comments)
    return comments
end

-- ===== 渲染 =====

local AVATAR_COLORS = {
    { 255, 214, 226, 255 },
    { 214, 236, 226, 255 },
    { 224, 214, 246, 255 },
    { 255, 234, 196, 255 },
    { 210, 228, 246, 255 },
    { 250, 214, 214, 255 },
}

local function AvatarColorFor(name)
    local hash = 0
    for i = 1, #tostring(name or "网") do
        hash = (hash * 31 + string.byte(tostring(name), i)) % 2147483647
    end
    return AVATAR_COLORS[(hash % #AVATAR_COLORS) + 1]
end

--- 粉丝构成行：路人 X · 死忠 Y · 黑粉 Z（口径与粉丝数 tips 一致）
local function FanSummaryRow(UI, COLORS, person)
    local casual, loyal = tonumber(person.casualFans), tonumber(person.loyalFans)
    if casual == nil and loyal == nil then
        local total = math.max(0, tonumber(person.personalFans) or 0)
        loyal = math.floor(total * 0.3 + 0.5)
        casual = total - loyal
    end
    casual, loyal = casual or 0, loyal or 0
    local haters = math.max(0, tonumber(person.haters) or 0)
    local total = math.max(0, tonumber(person.personalFans) or 0)
    local function chip(label, value, color)
        return UI.Panel {
            flexDirection = "row", alignItems = "baseline", gap = 4,
            padding = { 4, 8 }, borderRadius = 10,
            backgroundColor = COLORS.chip,
            children = {
                UI.Label { text = label, fontSize = 10, fontColor = COLORS.caption, maxLines = 1 },
                UI.Label { text = FormatNumber(value), fontSize = 12, fontWeight = "bold", fontColor = color, maxLines = 1 },
            },
        }
    end
    return UI.Panel {
        flexDirection = "row", gap = 6,
        children = {
            chip("粉丝", total, COLORS.text),
            chip("路人", casual, COLORS.text),
            chip("死忠", loyal, COLORS.mintText),
            chip("黑粉", haters, COLORS.coral),
        },
    }
end

--- 单条评论行：头像 + 昵称 + 内容（对齐微博评论区视觉；不标角色、不显示赞踩）
local function ReviewRow(UI, COLORS, comment)
    return UI.Panel {
        flexDirection = "row",
        gap = 10,
        padding = { 9, 10 },
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line,
        borderWidth = 1,
        borderRadius = 14,
        children = {
            UI.Panel {
                width = 30, height = 30, borderRadius = 15, flexShrink = 0,
                backgroundColor = AvatarColorFor(comment.author),
                alignItems = "center", justifyContent = "center",
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = string.sub(tostring(comment.author or "网"), 1, 1),
                        fontSize = 13, fontWeight = "bold",
                        fontColor = COLORS.text, maxLines = 1,
                    },
                },
            },
            UI.Panel {
                flexGrow = 1, flexShrink = 1, gap = 4,
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = tostring(comment.author or "网友"),
                        fontSize = 12, fontWeight = "bold",
                        fontColor = COLORS.primaryPressed or COLORS.coral or COLORS.primary,
                        maxLines = 1,
                    },
                    UI.Label {
                        text = tostring(comment.text or ""),
                        fontSize = 12, fontColor = COLORS.text, whiteSpace = "normal",
                    },
                },
            },
        },
    }
end

--- 「评价」页签主体：粉丝构成 + 评论流；无留言时空状态在内容区水平垂直居中
function ProfileReviews.BuildPanel(UI, COLORS, person)
    local kids = { FanSummaryRow(UI, COLORS, person) }
    local comments = ProfileReviews.Generate(person)
    if #comments == 0 then
        -- 空状态容器高度对齐档案内容区（去掉页签/摘要行的占用），把提示顶到页面中央
        local physicalHeight = graphics:GetHeight()
        local dpr = graphics:GetDPR()
        local logicalHeight = physicalHeight / dpr
        local profileContentHeight = math.max(420, math.floor(logicalHeight * 0.85 - 132))
        table.insert(kids, UI.Panel {
            width = "100%",
            height = math.max(200, profileContentHeight - 130),
            alignItems = "center",
            justifyContent = "center",
            children = {
                UI.Label {
                    text = "暂无粉丝留言",
                    fontSize = 12, fontColor = COLORS.caption, maxLines = 1,
                },
            },
        })
    else
        for _, comment in ipairs(comments) do
            table.insert(kids, ReviewRow(UI, COLORS, comment))
        end
    end
    return UI.Panel {
        flexDirection = "column",
        gap = 8,
        width = "100%",
        children = kids,
    }
end

return ProfileReviews
