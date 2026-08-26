-- 拆分自 Domain/WeiboService.lua：微博事件驱动组（Install 模式，挂载回 WeiboService 表）
local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Shared = require("IdolCompany.Domain.Shared")

-- 个人趋势对心情的影响（每 10 分钟结算一次，SettleTrendEffects 与 tips 展示共用）
-- 本轮文案统一为「趋势热度」，同步构建工作区 v2
local TREND_MOOD_PER_TICK = {
    good = 0.3,  -- 好趋势：心情 +0.3 / 10分钟（+1.8 / 小时）
    bad = -0.6,  -- 坏趋势：心情 -0.6 / 10分钟（-3.6 / 小时）
}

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
    local NetizenName = deps.NetizenName
    local Pick = deps.Pick
    local RollCommentLikes = deps.RollCommentLikes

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

-- 听感：营销号口吻，标签化、能截屏，不写制作人口径
local GENRE_LISTEN = {
    pop = {
        "副歌太上头了，一遍就洗脑",
        "副歌一进来人就跟着走了，听完脑子里全是那个调",
        "旋律一起青春DNA就动了，副歌那一下绝了",
    },
    dance = {
        "鼓点一进来人就想跟着晃，预告里那截编舞已经够炸",
        "节奏咬死了，听着就想看他们怎么排这支舞",
        "刀群舞感从预告里就能听出来，听着就想跟手势",
    },
    ballad = {
        "声线铺得很满，听到后半段会停一下再倒回去",
        "情绪是一点点叠上去的，耳机里听更狠",
        "高音没有硬冲，唱完会停一下",
    },
    rnb = {
        "夜里循环更对味，中低音甜而不腻",
        "律动不赶，一个人听会陷进去",
        "越听越顺，适合关灯单曲循环",
    },
    rock = {
        "吉他一进来气场就炸了，开口就有冲击",
        "失真和鼓点压得很满，这不是软流行",
        "听完会想把音量再推一格",
    },
    hiphop = {
        "说唱那段态度拉满，咬字利落到能逐句跟",
        "flow 踩得很稳，听完会倒回去听",
        "这不是软流行套壳，态度写在咬字上",
    },
    electronic = {
        "drop 那一下很会，耳机食用更狠",
        "灯光感都能听出来，空间铺得很开",
        "未来感压得很满，适合关灯听",
    },
    disco = {
        "放克底很清楚，循环位已经占上了",
        "听着就热，夏日神曲预定",
        "这鼓点是奔着循环去的，停不下来",
    },
    jazz = {
        "适合夜里慢慢听，越听越静",
        "克制得很，不往热闹里挤",
        "即兴感压在后面，不是填曲交差",
    },
    latin = {
        "拉丁节奏踩得很稳，身体会跟着动",
        "听完会在脑子里再响一遍，停不下来",
        "热度肉眼可见，听着就想上场",
    },
}

local GENRE_STAGE_GOOD = {
    pop = {
        "副歌现场完成度很高，钩子唱得很清楚",
        "副歌那段现场很好跟，记忆点立住了",
    },
    dance = {
        "队形齐，编舞层次一眼就能看明白",
        "刀群舞排得很干净，走位没有糊",
    },
    ballad = {
        "高音稳住了，情绪没有断",
        "live 很稳，情绪是一路托上去的",
    },
    rnb = {
        "现场律动顺，气场对得上",
        "中低音现场很清楚，没有虚",
    },
    rock = {
        "开口气势足，现场冲击力很明显",
        "吉他和鼓点现场压得很满",
    },
    hiphop = {
        "说唱发挥利落，节奏没有散",
        "现场 flow 很稳，词没有赶",
    },
    electronic = {
        "电音还原清楚，舞台视觉也跟得上",
        "drop 现场很清楚，灯光也咬在点上",
    },
    disco = {
        "复古鼓点把现场气氛带起来了",
        "现场热度一直往上走，鼓点没有断",
    },
    jazz = {
        "现场偏克制，听感干净",
        "live 不赶，高级感还在",
    },
    latin = {
        "拉丁节奏踩点准确，身体感很足",
        "现场踩点很稳，热度是肉眼可见的",
    },
}

local GENRE_STAGE_BAD = {
    pop = {
        "副歌没有完全立住，记忆点有点散",
        "副歌现场有点虚，钩子没有唱清楚",
    },
    dance = {
        "队形出现松散，编舞整齐度不够",
        "走位有点乱，刀群舞没有排干净",
    },
    ballad = {
        "高音稳定性不足，情绪有点晃",
        "live 高音飘了，情绪没有托住",
    },
    rnb = {
        "现场律动偏软，气场没有跟上",
        "中低音现场发虚，律动没有立住",
    },
    rock = {
        "开口气势不够，现场冲击力偏弱",
        "吉他和鼓点现场都偏散，冲击没有出来",
    },
    hiphop = {
        "说唱节奏偏赶，态度感没有立住",
        "现场 flow 有点乱，词没有咬死",
    },
    electronic = {
        "电音还原一般，现场少了冲击",
        "drop 现场糊了，灯光也没有咬上",
    },
    disco = {
        "复古鼓点没能把现场带起来",
        "现场热度起不来，鼓点有点散",
    },
    jazz = {
        "现场氛围偏散，高级感没有立住",
        "live 有点赶，克制感没有了",
    },
    latin = {
        "拉丁节奏踩点不稳，身体感偏弱",
        "现场踩点飘了，热度没有起来",
    },
}

local THEME_HOOKS = {
    first_love = { "写的是初恋那种说不出口的心动", "青涩感压得很满，像把第一次心动又翻出来一遍" },
    summer = { "整首歌都带着夏天的热度和汗水", "盛夏那股热浪是写进鼓点里的" },
    youth = { "青春感写得很满，像把那段日子又翻出来一遍", "少年感很清楚，成长的那一截没有藏" },
    campus = { "校园感很重，校服和课间的味道都在", "教室和课间被写得很近" },
    friendship = { "写的是队友情，团体感听得很清楚", "羁绊写得很直，团体声部托得很满" },
    dream = { "追梦叙事铺得很直，适合出道概念", "逆袭感压在副歌里，听完会停一下" },
    city = { "夜行感很重，霓虹和高楼都写进编曲里了", "都市夜色铺得很开，像在路上走" },
    club = { "夜场灯光感很强，律动是往前推的", "夜店感压得很满，灯光是跟着鼓点走的" },
    breakup = { "告别写得很满，虐心的部分没有藏", "分手那一下写得很直，听完会沉默一会儿" },
    travel = { "路上风景的感觉很清楚，听着像在走", "远方感铺得很开，像把车窗摇下来了" },
    idol_daily = { "待机室和打歌日常被写得很近", "追光和待机室的距离被拉得很近" },
    festival = { "大场面感很足，烟花和万人场都在", "庆典感压在前奏里，场面是往上走的" },
    rainy_night = { "雨夜的情绪铺得很满，路灯感很重", "雨声和路灯被写进前奏里了" },
    cosmos = { "超现实的概念拉得很开，星空感清楚", "星空和光年都被写进编曲里了" },
    comeback_king = { "回归宣言写得很硬，冲击力压在前奏里", "王者感压得很满，开口就在宣战" },
}

local MOOD_HOOKS = {
    sweet = { "糖分给得很足", "甜而不腻，不往腻里堆" },
    fiery = { "热血是往前冲的", "斗志写在鼓点上，不藏" },
    heartbeat = { "心跳感压在副歌前那一拍", "脸红那一下写进节奏里了" },
    heal = { "听感偏暖，像被人按住了肩", "不扎人，听完会松一口气" },
    playful = { "俏皮感很清楚，不端着", "灵动感在，不往正经里演" },
    easy = { "整首歌不赶，听着很轻", "负担不大，适合随手放" },
    glam = { "一耳朵就知道砸了钱的编曲", "亮面很足，一出来就是主打规格" },
    sexy = { "成熟感写得很满，没有躲", "气场偏晚，不往清纯里靠" },
    melancholy = { "忧郁是慢慢渗出来的", "心事压在后半段，不喊" },
    nostalgic = { "怀旧感很重，像把旧磁带又翻出来", "旧日子的味道还在，不装新" },
    lonely = { "孤独感铺得很开，适合夜里听", "一个人听更对味，不热闹" },
    dark = { "暗色压得很满，禁欲感清楚", "不往亮处走，气场偏冷" },
    rebel = { "叛逆写得很直，规则是被推开的", "态度很硬，不顺着唱" },
    epic = { "场面感拉得很开，像把镜头往后拉", "不是小打小闹，是冲着万人场写的" },
}

-- 主题/情绪语义白名单：不在表里的搭配不写进正文（例如初恋不写热血）。
-- 无主题时情绪可以单独出现；无情绪时只写主题。
local THEME_MOOD_ALLOW = {
    -- 覆盖涌现配方合法搭配，并拦语义硬撞（初恋不写热血/黑暗/史诗）
    first_love = { sweet = true, heartbeat = true, playful = true, heal = true, melancholy = true, nostalgic = true, lonely = true, easy = true, sexy = true, rebel = true },
    summer = { fiery = true, easy = true, playful = true, heartbeat = true, sweet = true, glam = true, sexy = true, heal = true, nostalgic = true, rebel = true },
    youth = { fiery = true, playful = true, heartbeat = true, sweet = true, heal = true, easy = true, rebel = true, nostalgic = true, epic = true, dark = true },
    campus = { sweet = true, playful = true, heartbeat = true, heal = true, melancholy = true, fiery = true, easy = true, nostalgic = true, rebel = true },
    friendship = { heal = true, sweet = true, fiery = true, heartbeat = true, playful = true, easy = true, nostalgic = true, epic = true, rebel = true, dark = true },
    dream = { fiery = true, epic = true, glam = true, rebel = true, dark = true, heartbeat = true, heal = true, sweet = true, lonely = true },
    city = { lonely = true, dark = true, sexy = true, glam = true, heartbeat = true, easy = true, rebel = true, melancholy = true, nostalgic = true, sweet = true, fiery = true },
    club = { sexy = true, glam = true, heartbeat = true, fiery = true, easy = true, rebel = true, dark = true, playful = true, lonely = true },
    breakup = { melancholy = true, lonely = true, nostalgic = true, sexy = true, heal = true, dark = true, easy = true, rebel = true },
    travel = { easy = true, heal = true, nostalgic = true, heartbeat = true, lonely = true, sweet = true, playful = true, epic = true, glam = true, sexy = true, fiery = true },
    idol_daily = { playful = true, glam = true, easy = true, heartbeat = true, sweet = true, heal = true, fiery = true, lonely = true, rebel = true, dark = true, sexy = true },
    festival = { fiery = true, glam = true, epic = true, playful = true, heartbeat = true, sweet = true, easy = true, sexy = true },
    rainy_night = { melancholy = true, lonely = true, dark = true, sexy = true, heal = true, easy = true, nostalgic = true, rebel = true },
    cosmos = { lonely = true, epic = true, dark = true, glam = true, melancholy = true, heartbeat = true, sexy = true, fiery = true, easy = true, rebel = true, playful = true },
    comeback_king = { fiery = true, rebel = true, epic = true, glam = true, dark = true, sexy = true, heartbeat = true, nostalgic = true, heal = true },
}

local TEXTURE_HOOKS = {
    synth = "合成器把空间感拉得很开",
    guitar = "吉他的实感很清楚",
    heavy_drums = "鼓点压得很满",
    piano = "钢琴把情绪托在下面",
    strings = "弦乐铺得很满",
    vocal_stack = "人声堆叠把团体感听得很清楚",
}

-- hype = 吹爆安利；review = 真实测评。营销号要有立场，不写官方公告。
local DEBUT_OPENS = {
    hype = {
        "来了来了！「%s」出道曲《%s》终于正式上线了。",
        "全网等的就是今天，「%s」出道曲《%s》上线。",
        "预告那截副歌刷了好几天，「%s」出道曲《%s》完整版终于来了。",
    },
    review = {
        "认真听完了「%s」的出道曲《%s》，说点真实感受。",
        "「%s」出道曲《%s》完整版出来了，先把期待值放一放再听。",
        "预告吊了几天胃口，「%s」出道曲《%s》全曲听完，说两句人话。",
    },
}

local COMEBACK_OPENS = {
    hype = {
        "来了！「%s」新作《%s》今日上线，预告片前几天就在刷。",
        "「%s」回归主打《%s》上线，概念短片吊了好几天，完整版终于到。",
        "等回归等到今天，「%s」《%s》正式上线，预告那一截没白吊。",
    },
    review = {
        "听完「%s」回归主打《%s》，说点真实感受。",
        "「%s」《%s》完整版出来了，预告好听不代表全曲能撑住，先听再说。",
        "「%s」这轮回归《%s》上线，听完再决定吹不吹。",
    },
}

local DEBUT_CLOSES = {
    hype = {
        "音源试听前几天就在刷，完整版没让人白等。单曲循环中，你们被哪一段击中了？",
        "MV也一起释出了，建议耳机食用。单曲循环了几遍，报个数。",
        "出道作品就在这儿，听完再说值不值得循环。",
    },
    review = {
        "作为出道作品及格以上，惊喜还没满。后续舞台再看。你们觉得值不值得继续追？",
        "完整版比预告稳，但没到神曲。观望一下打歌。你们听感怎么样？",
        "能听，但别吹太满。新人常犯的坑他们避开了一些，没避开另一些。你们怎么看？",
    },
}

local COMEBACK_CLOSES = {
    hype = {
        "造型图和概念短片前几天就在转，完整版对得上。今晚循环起来，最上头的一句评论区见。",
        "回归没藏着，预告片吊足了，全曲也接得住。单曲循环中。",
        "这轮回归把想说的话写进歌里了，先听。你们被哪一段击中了？",
    },
    review = {
        "回归完成度在线，但别急着封神。舞台拿出来再算。你们觉得这轮够不够硬？",
        "比预告稳，全曲没有明显拉胯。后续打歌再看能不能打住。你们怎么看？",
        "能听，野心有，缺口也有。这轮是突破还是熟路？",
    },
}

local SONG_HOT_OPENS = {
    "《%s》这几天循环的人明显多了。",
    "最近走到哪都能听到《%s》。",
    "《%s》被安利到反复出现，循环量肉眼可见地在涨。",
}

local SONG_HOT_CLOSES = {
    "半夜听完会停不下来，你们单曲循环了几遍？",
    "单曲循环停不下来，最上头的一句扣在评论区。",
    "听完会倒回去再听一遍，这波安利我先站了。你们呢？",
}

local NUMBER_ONE_OPENS = {
    "「%s」在%s拿下一位，直拍已经开始炸了。",
    "「%s」今晚在%s把一位拿走了，成绩单一出来直拍就在转。",
    "成绩出来了，「%s」在%s拿下一位，这场值得反复看。",
}

local STAGE_HIGH_OPENS = {
    "「%s」今晚在%s把舞台打满了，直拍已经开始转。",
    "「%s」这场%s交得很稳，现场那一下很清楚。",
    "「%s」今晚在%s的舞台完成度拉满，直拍值得存。",
}

local STAGE_LOW_OPENS = {
    "「%s」今晚在%s的舞台被截出来了，评论区已经没停过。",
    "「%s」这场%s出来以后逐帧对的人比听歌的人还多。",
    "「%s」今晚在%s翻车片段在转，先把话说在前面。",
}

local STAGE_GOOD_CLOSES = {
    "直拍还在转，这场值得再看一遍。你们反复看的是哪一秒？",
    "成绩单就在这儿，今晚先把这场看完。你们给几分？",
    "这场能打，回头还会再看。",
}

local STAGE_BAD_CLOSES = {
    "这波是突破没站稳，还是状态没跟上？你们怎么看？",
    "片段还在转，这下不好看。翻车还是发挥失常？",
    "现场那一下被截得很清楚，已经有人在逐帧了。",
}

local MAGAZINE_OPENS = {
    "「%s」登上《%s》封面，这组造型一出来就被盯上了。",
    "「%s」这组《%s》封面先出来了。",
    "「%s」登上《%s》，造型一公开就被截了不少。",
    "「%s」《%s》封面一放，路人盘已经开始问是谁拍的。",
}

local MAGAZINE_BODIES = {
    "妆造没有走熟路，封面一公开讨论就起来了。",
    "片场图一放讨论就跟上，封面和内页都值得把图存下来。",
    "妆造细节压得很满，这波曝光来得很干脆。",
    "色调和造型都没有走熟路，内页比封面还敢拍。",
}

local MAGAZINE_CLOSES = {
    "这套你们更吃哪一组？",
    "这组造型值得存。",
    "这套能出圈吗？你们站哪套？",
    "路人盘也在问，这波你们站哪套？",
}

local SALES_OPENS = {
    "《%s》这轮销量确实不错，粉丝买单很干脆。",
    "《%s》销量榜又往上走了一截。",
    "《%s》这轮卖得很稳，榜单一出来讨论就跟上了。",
    "《%s》数字先说话，这张专没有白等。",
}

local SALES_BODIES = {
    "专辑销量榜上又添一笔，粉丝下单不拖。",
    "这轮成绩单比预想里更硬，牌面在这儿。",
    "粉丝把数字砸实了，音源和销量都在线。",
    "预售那一波就把底打住了，后续还在涨。",
}

local SALES_CLOSES = {
    "这轮销量你们贡献了多少？",
    "后面舞台跟上没有？这波够不够硬？",
    "这波销量够不够硬，你们说。",
    "数字会说话，先把成绩单放下。",
}

-- 曲风开头骨架：不再锁死「把X拉得很满」
local GENRE_HEADS = {
    pop = {
        "这支流行曲不靠堆砌，靠副歌那一下",
        "流行写得很直，钩子不藏",
        "副歌才是这支流行曲的杀招",
    },
    dance = {
        "这支舞曲是奔着刷屏去的",
        "舞曲味道很正，鼓点不给人喘气",
        "整首歌都在为那支刀群舞铺路",
    },
    ballad = {
        "抒情铺得很满，不靠吼",
        "这支抒情曲把情绪慢慢托上去",
        "慢歌写成这样，听完会沉默一会儿",
    },
    rnb = {
        "R&B 写得很夜，不赶",
        "这支 R&B 把中低音托住了",
        "R&B 的劲在后面，不往副歌硬冲",
    },
    rock = {
        "摇滚开口就炸，不装软",
        "这支摇滚把气场压在第一拍",
        "乐队感拉满，不是电子底冒充摇滚",
    },
    hiphop = {
        "嘻哈态度拉满，不是蹭热度",
        "这支嘻哈把 flow 踩死了",
        "说唱才是主菜，词密但不乱",
    },
    electronic = {
        "电子底铺得很开，drop 才是杀招",
        "这支电子曲科技感压满",
        "合成器抓耳，未来感不藏",
    },
    disco = {
        "迪斯科鼓点一直往前推",
        "这支迪斯科夏天感直接拉满",
        "复古律动很正，放克底不藏",
    },
    jazz = {
        "爵士写得很克制，高级感慢慢出来",
        "高级感是慢慢渗出来的，不是喊出来的",
        "音色偏懒，不是流水线填曲",
    },
    latin = {
        "拉丁热度是往上走的",
        "这支拉丁把身体感写进节奏里了",
        "桑巴感很清楚，踩点不散",
    },
}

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
    return PickText(THEME_HOOKS[axes.themeId])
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
    if not MoodAllowed(axes.themeId, axes.moodId) then return nil end
    return PickText(MOOD_HOOKS[axes.moodId])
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

local function JoinClauses(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local s = select(i, ...)
        if s and s ~= "" then table.insert(parts, s) end
    end
    if #parts == 0 then return "" end
    return table.concat(parts, "，") .. "。"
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

local function SongBody(song)
    local listen = GenreListen(song)
    local themeHook = ThemeHook(song)
    local moodHook = MoodHook(song)
    local textureHook = TextureHook(song)
    -- 主题讲故事；情绪只在白名单内才并入，避免初恋+热血这类撞车
    return JoinClauses(GenreHead(song), themeHook, moodHook, textureHook, listen)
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
    -- 路人粉拉动趋势热度（热搜话题涨得快）
    if candidate.groupId and sim.state.groups[candidate.groupId] then
        local group = sim.state.groups[candidate.groupId]
        local casual = Shared.GroupCasual(sim.state, group)
        candidate.heat = (candidate.heat or 0) * (1 + casual / (Catalogs.FAN_POWER.trendCasualCoef or 15000))
    end
    -- 补充名称字段：团名/风格/歌名/专辑名随热搜条目持久化，
    -- 跨服热搜与默认热搜不依赖客户端本地 state 也能生成带名字的生态位评论
    if candidate.groupId and sim.state.groups[candidate.groupId] then
        local group = sim.state.groups[candidate.groupId]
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
    local closePool = tone == "good" and pool.goodCloses or pool.badCloses
    local close = ""
    if type(closePool) == "table" and #closePool > 0 then
        close = Pick(closePool)
    end
    local detail = Fill(tostring(body or ""), { name = idol.name })
    if close ~= "" and not string.find(detail, close, 1, true) then
        if not string.find(detail, "。%s*$") then
            detail = detail .. "。"
        end
        detail = detail .. close
    end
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
    local post = WeiboService.FindPostByRelease(sim, release.id)
    if post then
        local summary = release.summary or {}
        local strong = (tonumber(summary.sales) or 0) >= 400
        local tones = strong
            and "这次回归的成绩单很漂亮，评论区一起庆祝吧！"
            or "这次回归告一段落，谢谢大家的支持与建议。"
        -- 收尾评论：按回归成绩的舆论方向计算赞踩
        local tone = strong and "praise" or "neutral"
        local trendTone = strong and "good" or nil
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
    local closePool = (Catalogs.WEIBO_PERSON_TRENDS or {})[tone == "good" and "goodCloses" or "badCloses"]
    local close = Pick(closePool or {})
    if close ~= "" and not string.find(detail, close, 1, true) then
        detail = detail .. "。"
        detail = detail .. close
    end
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

--- 成员讨论度（个人趋势的热度输入）：人气主导 + part 曝光 + 属性辅助
local function AmbientAttention(sim, idol, release)
    local stats = idol.stats or {}
    local avg = ((stats.vocal or 50) + (stats.dance or 50) + (stats.stage or 50)
        + (stats.rap or 50) + (stats.looks or 50)) / 5
    local fansScore = math.min(1, (idol.personalFans or 0) / 600) * 38
    local partScore = release and release.parts
        and math.max(0, math.min(100, (release.parts[idol.id]) or 0)) * 0.18 or 0
    return fansScore + partScore + avg * 0.12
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

--- 回归期推进：微博点赞随回归期推进小幅增长（评论保持固定，不随时间追加）
function WeiboService.AdvancePromotion(sim, release, hours)
    local post
    for _, candidate in ipairs(EnsureState(sim).posts or {}) do
        if candidate.releaseId == release.id
            and (candidate.kind == "debut" or candidate.kind == "comeback") then
            post = candidate
            break
        end
    end
    if not post then return end
    local elapsed = math.max(0, tonumber(hours) or 0)
    post._ambientAcc = (post._ambientAcc or 0) + elapsed
    local cycles = math.floor(post._ambientAcc / 6)
    if cycles <= 0 then return end
    post._ambientAcc = post._ambientAcc - cycles * 6
    -- 互动量随热度增长，每个完整 6 小时周期都推进一次
    for _ = 1, cycles do
        post.likes = post.likes + math.random(800, 6000)
    end
end

return WeiboService

end
return WeiboEvents
