-- 拆分自 Data/Catalogs.lua：标签/曲类数据域（经 Catalogs 聚合导出）
local Catalogs = {}

-- 职位默认/允许产出的轴。情绪不走发现词条，改由公司等级 + 资金解锁。
Catalogs.JOB_TAG_AXES = {
    composer = { "genre" },
    lyricist = { "theme", "texture" },
    producer = { "texture", "theme" },
}

-- 曲风 10：普通 8 + 稀有 2。
-- dims 是维向差异（总量约 6），不是强弱；稀有只在已有维向上微增。
Catalogs.GENRE_TAGS = {
    { id = "pop", name = "流行", rarity = "normal", styleBias = "pure", vocal = 55, dance = 30, rap = 15, dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 }, tip = "K-pop 主流门面曲风，旋律记忆点优先，适合打开大众认知度。" },
    { id = "dance", name = "舞曲", rarity = "normal", styleBias = "cute", vocal = 30, dance = 55, rap = 15, dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 }, tip = "编舞驱动的强节奏曲风，副歌钩子和刀群舞是核心武器。" },
    { id = "ballad", name = "抒情", rarity = "normal", styleBias = "pure", vocal = 75, dance = 15, rap = 10, dims = { melody = 2, lyric = 3, arrange = 0, hook = 1 }, tip = "情感浓度高，声乐表现优先，适合打动人心的主打或收录曲。" },
    { id = "rnb", name = "R&B", rarity = "normal", styleBias = "sexy", vocal = 60, dance = 25, rap = 15, dims = { melody = 2, lyric = 2, arrange = 1, hook = 1 }, tip = "慵懒丝滑的律动感，中低音表现加分，适合氛围向概念。" },
    { id = "rock", name = "摇滚", rarity = "normal", styleBias = "cool", vocal = 40, dance = 40, rap = 20, dims = { melody = 2, lyric = 0, arrange = 2, hook = 2 }, tip = "乐队感与爆发力，吉他失真和热血鼓点撑起舞台气场。" },
    { id = "hiphop", name = "嘻哈", rarity = "normal", styleBias = "cool", vocal = 20, dance = 30, rap = 50, dims = { melody = 0, lyric = 2, arrange = 3, hook = 1 }, tip = "说唱与节拍为本，态度感拉满，黑泡路线的招牌曲风。" },
    { id = "electronic", name = "电子", rarity = "normal", styleBias = "cool", vocal = 25, dance = 55, rap = 20, dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 }, tip = "合成器与电子节拍主导，科技感强，适合酷炫概念。" },
    { id = "disco", name = "迪斯科", rarity = "normal", styleBias = "cute", vocal = 35, dance = 50, rap = 15, dims = { melody = 1, lyric = 1, arrange = 2, hook = 2 }, tip = "复古放克律动，复古概念和夏日回归的常客。" },
    { id = "jazz", name = "爵士", rarity = "rare", styleBias = "sexy", vocal = 60, dance = 20, rap = 20, dims = { melody = 2, lyric = 1, arrange = 3, hook = 0 }, tip = "即兴与慵懒音色，小众但高级，适合氛围慢歌。" },
    { id = "latin", name = "拉丁", rarity = "rare", styleBias = "sexy", vocal = 35, dance = 50, rap = 15, dims = { melody = 1, lyric = 0, arrange = 3, hook = 2 }, tip = "拉丁节奏元素（桑巴/雷鬼），热情明快，夏日舞台必备。" },
}

-- 主题 15：普通 11 + 稀有 4。比的是维向，不是高低。
Catalogs.THEME_TAGS = {
    { id = "first_love", name = "初恋", rarity = "normal", styleBias = "pure", dims = { melody = 1, lyric = 3, arrange = 0, hook = 2 }, tip = "青涩心动的纯爱概念，清纯风格的最佳载体。" },
    { id = "summer", name = "夏天", rarity = "normal", styleBias = "cute", dims = { melody = 2, lyric = 0, arrange = 1, hook = 3 }, tip = "盛夏热浪与青春汗水，夏日回归主题担当。" },
    { id = "youth", name = "青春", rarity = "normal", styleBias = "cute", dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 }, tip = "少年感与成长叙事，青春校园概念的底色。" },
    { id = "campus", name = "校园", rarity = "normal", styleBias = "cute", dims = { melody = 1, lyric = 3, arrange = 0, hook = 2 }, tip = "校服、教室与课间，清纯青春主题的核心意象。" },
    { id = "friendship", name = "友情", rarity = "normal", styleBias = "pure", dims = { melody = 1, lyric = 3, arrange = 1, hook = 1 }, tip = "队友情与羁绊叙事，团体感最足的主题。" },
    { id = "dream", name = "梦想", rarity = "normal", styleBias = "cool", dims = { melody = 2, lyric = 2, arrange = 0, hook = 2 }, tip = "追梦与逆袭叙事，新人出道概念常用。" },
    { id = "city", name = "都市", rarity = "normal", styleBias = "cool", dims = { melody = 1, lyric = 1, arrange = 3, hook = 1 }, tip = "霓虹、高楼与夜行感，都市夜行概念的核心。" },
    { id = "club", name = "夜店", rarity = "normal", styleBias = "sexy", dims = { melody = 0, lyric = 0, arrange = 3, hook = 3 }, tip = "夜场灯光与律动，性感成熟概念的标志性主题。" },
    { id = "breakup", name = "分手", rarity = "normal", styleBias = "sexy", dims = { melody = 1, lyric = 3, arrange = 2, hook = 0 }, tip = "失恋与告别叙事，抒情和虐心主打的温床。" },
    { id = "travel", name = "旅行", rarity = "normal", styleBias = "pure", dims = { melody = 3, lyric = 1, arrange = 1, hook = 1 }, tip = "路上风景与远方，治愈系与公路电影感。" },
    { id = "idol_daily", name = "偶像日常", rarity = "normal", styleBias = "cute", dims = { melody = 1, lyric = 2, arrange = 1, hook = 2 }, tip = "待机室、打歌与追光日常，粉丝最爱的亲民概念。" },
    { id = "festival", name = "庆典", rarity = "rare", styleBias = "cute", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 }, tip = "舞台、烟花与万人场，大场面回归的标配主题。" },
    { id = "rainy_night", name = "雨夜", rarity = "rare", styleBias = "sexy", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "雨声与路灯，忧郁氛围的经典意象。" },
    { id = "cosmos", name = "宇宙", rarity = "rare", styleBias = "cool", dims = { melody = 2, lyric = 1, arrange = 2, hook = 1 }, tip = "星空、黑洞与超现实，概念型组合的招牌主题。" },
    { id = "comeback_king", name = "王者归来", rarity = "rare", styleBias = "cool", dims = { melody = 1, lyric = 1, arrange = 2, hook = 2 }, tip = "强势回归宣言，冲击力与话题性拉满。" },
}

-- 情绪 14：无普通/稀有，不可养成，不耗次数。只定维向。
-- 解锁：公司等级达标后花资金解锁（unlockLevel / unlockFee；fee=0 开局自动解锁）
Catalogs.MOOD_TAGS = {
    { id = "sweet", name = "甜蜜", styleBias = "cute", dims = { melody = 1, lyric = 3, arrange = 0, hook = 2 }, tip = "糖分超标的情歌氛围，甜美风格的核心情绪。", unlockLevel = 1, unlockFee = 0 },
    { id = "fiery", name = "热血", styleBias = "cool", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 }, tip = "燃烧的斗志与冲劲，舞台爆发力情绪。", unlockLevel = 1, unlockFee = 0 },
    { id = "heartbeat", name = "心动", styleBias = "cute", dims = { melody = 1, lyric = 0, arrange = 2, hook = 3 }, tip = "青涩心跳与脸红瞬间，恋爱概念和甜蜜副歌的催化剂。", unlockLevel = 2, unlockFee = 6000 },
    { id = "heal", name = "治愈", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "温暖抚慰的氛围，慢歌和收录曲的情绪良药。", unlockLevel = 4, unlockFee = 9000 },
    { id = "playful", name = "俏皮", styleBias = "cute", dims = { melody = 1, lyric = 1, arrange = 1, hook = 3 }, tip = "俏皮搞怪的灵动感，可爱风格的活力情绪。", unlockLevel = 6, unlockFee = 12000 },
    { id = "easy", name = "轻松", styleBias = "cute", dims = { melody = 2, lyric = 1, arrange = 2, hook = 1 }, tip = "轻盈无负担的听感，夏日与清凉曲的标配情绪。", unlockLevel = 8, unlockFee = 15000 },
    { id = "glam", name = "华丽", styleBias = "sexy", dims = { melody = 1, lyric = 1, arrange = 2, hook = 2 }, tip = "星光熠熠的高调氛围，主打和概念曲的奢华底色。", unlockLevel = 10, unlockFee = 18000 },
    { id = "sexy", name = "性感", styleBias = "sexy", dims = { melody = 1, lyric = 1, arrange = 3, hook = 1 }, tip = "成熟魅惑的氛围，性感概念的绝对主角。", unlockLevel = 12, unlockFee = 22000 },
    { id = "melancholy", name = "忧郁", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "淡淡的悲伤与心事，抒情曲的情绪底色。", unlockLevel = 15, unlockFee = 26000 },
    { id = "nostalgic", name = "怀旧", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "回忆杀与复古感，情怀向概念的常驻情绪。", unlockLevel = 18, unlockFee = 30000 },
    { id = "lonely", name = "孤独", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "一个人的寂寞感，深夜氛围曲的情绪担当。", unlockLevel = 21, unlockFee = 34000 },
    { id = "dark", name = "黑暗", styleBias = "cool", dims = { melody = 1, lyric = 2, arrange = 3, hook = 0 }, tip = "暗黑禁欲系氛围，概念型组合的招牌情绪。", unlockLevel = 24, unlockFee = 38000 },
    { id = "rebel", name = "叛逆", styleBias = "cool", dims = { melody = 1, lyric = 1, arrange = 3, hook = 1 }, tip = "挣脱规则的态度感，黑泡和摇滚曲的情绪主力。", unlockLevel = 27, unlockFee = 44000 },
    { id = "epic", name = "史诗", styleBias = "cool", dims = { melody = 2, lyric = 1, arrange = 1, hook = 2 }, tip = "宏大叙事的震撼感，正规主打和大合唱的标配。", unlockLevel = 30, unlockFee = 50000 },
}

-- 质感 6：全部普通档。偏编曲 / 音色完成度。
Catalogs.TEXTURE_TAGS = {
    { id = "synth", name = "合成器", rarity = "normal", styleBias = "cute", dims = { melody = 2, lyric = 0, arrange = 2, hook = 2 }, tip = "电子音色基底，编曲的科技感与流行度来源。" },
    { id = "guitar", name = "吉他", rarity = "normal", styleBias = "cool", dims = { melody = 3, lyric = 0, arrange = 2, hook = 1 }, tip = "木吉他与电吉他的实感，乐队感和清爽感的来源。" },
    { id = "heavy_drums", name = "重鼓点", rarity = "normal", styleBias = "sexy", dims = { melody = 0, lyric = 0, arrange = 4, hook = 2 }, tip = "强节奏骨架，舞曲和炸场曲的动力核心。" },
    { id = "piano", name = "钢琴", rarity = "normal", styleBias = "pure", dims = { melody = 3, lyric = 2, arrange = 1, hook = 0 }, tip = "钢琴主导的抒情底色，慢歌的情感骨架。" },
    { id = "strings", name = "弦乐", rarity = "normal", styleBias = "pure", dims = { melody = 2, lyric = 3, arrange = 1, hook = 0 }, tip = "弦乐铺陈的宏大与细腻，抒情和史诗感的大杀器。" },
    { id = "vocal_stack", name = "人声堆叠", rarity = "normal", styleBias = "cute", dims = { melody = 1, lyric = 2, arrange = 1, hook = 2 }, tip = "多声部和声，团体感的听觉标志。" },
}

-- 四轴搭配涌现：命中给专名 + bonus；未命中仍可成曲。
Catalogs.EMERGENCE_RECIPES = {
    { name = "课桌情书", bonus = 14, genres = { "pop", "disco" }, themes = { "first_love", "campus", "youth" }, moods = { "sweet", "playful", "heal" } },
    { name = "应援色恋曲", bonus = 15, genres = { "pop", "disco" }, themes = { "first_love", "youth" }, moods = { "sweet", "playful" }, textures = { "vocal_stack", "synth" } },
    { name = "毕业季慢歌", bonus = 13, genres = { "ballad", "rnb", "pop" }, themes = { "first_love", "campus" }, moods = { "melancholy", "sweet" } },
    { name = "未接来电", bonus = 13, genres = { "rnb", "pop" }, themes = { "breakup", "first_love", "city" }, moods = { "lonely", "sexy", "melancholy", "sweet" } },
    { name = "黑胶情书", bonus = 14, genres = { "jazz" }, themes = { "breakup" }, moods = { "nostalgic", "melancholy" }, textures = { "piano" } },
    { name = "海岸律动", bonus = 13, genres = { "latin", "dance" }, themes = { "summer", "festival", "club" }, moods = { "sexy", "fiery", "playful" } },
    { name = "汽水气泡", bonus = 12, genres = { "pop", "dance" }, themes = { "summer", "festival", "travel" }, moods = { "playful", "heartbeat", "easy" } },
    { name = "热浪桑巴", bonus = 15, genres = { "latin" }, themes = { "summer", "festival" }, moods = { "sexy", "fiery" }, textures = { "heavy_drums", "synth" } },
    { name = "海岸电台", bonus = 13, genres = { "pop" }, themes = { "city", "summer", "club" }, moods = { "easy", "sexy", "nostalgic" } },
    { name = "帐篷吉他夜", bonus = 11, genres = { "ballad" }, themes = { "friendship", "youth", "travel" }, moods = { "easy", "heal", "playful" } },
    { name = "公路蓝调", bonus = 11, genres = { "ballad", "pop" }, themes = { "travel", "summer", "friendship" }, moods = { "heal", "easy", "nostalgic" } },
    { name = "站台吉他", bonus = 13, genres = { "ballad" }, themes = { "travel", "summer" }, moods = { "heal", "easy" }, textures = { "guitar", "piano" } },
    { name = "放学后节拍", bonus = 12, genres = { "dance", "pop" }, themes = { "youth", "campus", "summer" }, moods = { "playful", "fiery", "easy" } },
    { name = "练习室夜灯", bonus = 12, genres = { "ballad", "pop" }, themes = { "dream", "youth", "friendship" }, moods = { "heal", "sweet", "nostalgic" } },
    { name = "练习生说唱课", bonus = 11, genres = { "hiphop", "pop" }, themes = { "idol_daily", "youth", "city" }, moods = { "playful", "rebel", "easy" } },
    { name = "燃舞节拍", bonus = 13, genres = { "dance" }, themes = { "youth" }, moods = { "fiery", "playful", "heartbeat" }, textures = { "heavy_drums", "synth" } },
    { name = "化妆间独白", bonus = 12, genres = { "rnb" }, themes = { "idol_daily", "city" }, moods = { "glam", "lonely" } },
    { name = "镜头前的我们", bonus = 10, genres = { "pop" }, themes = { "idol_daily", "festival", "dream" }, moods = { "glam", "fiery", "sweet", "heartbeat" } },
    { name = "粉丝来信", bonus = 13, genres = { "pop" }, themes = { "idol_daily" }, moods = { "sweet", "playful", "glam" }, textures = { "vocal_stack", "synth" } },
    { name = "午夜打点", bonus = 16, genres = { "dance", "electronic", "disco" }, themes = { "club", "festival" }, moods = { "fiery", "sexy", "glam", "heartbeat", "playful" } },
    { name = "主舞台脉冲", bonus = 17, genres = { "dance", "electronic" }, themes = { "festival", "club" }, moods = { "heartbeat", "fiery" }, textures = { "heavy_drums", "synth" } },
    { name = "霓虹调酒", bonus = 14, genres = { "jazz" }, themes = { "city", "club" }, moods = { "easy", "sexy" }, textures = { "synth" } },
    { name = "楼顶夜台", bonus = 12, genres = { "jazz", "rnb" }, themes = { "city", "club", "rainy_night" }, moods = { "sexy", "glam", "easy", "lonely" } },
    { name = "丝绒夜色", bonus = 14, genres = { "rnb" }, themes = { "club", "city" }, moods = { "sexy", "glam" }, textures = { "synth" } },
    { name = "地下街区", bonus = 14, genres = { "hiphop" }, themes = { "city" }, moods = { "sexy", "dark", "rebel" } },
    { name = "巷口宣言", bonus = 13, genres = { "hiphop" }, themes = { "city", "idol_daily" }, moods = { "rebel", "dark", "sexy" } },
    { name = "低频回击", bonus = 15, genres = { "hiphop" }, themes = { "city" }, moods = { "rebel", "dark" }, textures = { "heavy_drums", "synth" } },
    { name = "车库回声", bonus = 13, genres = { "rock" }, themes = { "youth", "city" }, moods = { "rebel", "fiery", "dark" } },
    { name = "雨窗慢镜头", bonus = 16, genres = { "ballad" }, themes = { "rainy_night", "breakup" }, moods = { "melancholy", "lonely" }, textures = { "piano", "strings" } },
    { name = "伞下独白", bonus = 15, genres = { "ballad", "rnb" }, themes = { "breakup", "rainy_night", "first_love" }, moods = { "melancholy", "heal", "nostalgic", "lonely" } },
    { name = "失恋扩音器", bonus = 14, genres = { "rock" }, themes = { "breakup", "rainy_night" }, moods = { "melancholy", "rebel", "lonely" }, textures = { "guitar" } },
    { name = "旧票根", bonus = 12, genres = { "ballad", "rnb" }, themes = { "rainy_night", "travel" }, moods = { "nostalgic", "lonely", "heal" } },
    { name = "卡带黄昏", bonus = 14, genres = { "rnb" }, themes = { "rainy_night" }, moods = { "nostalgic", "lonely" }, textures = { "synth" } },
    { name = "电梯里的歌", bonus = 12, genres = { "rnb", "ballad" }, themes = { "city", "rainy_night" }, moods = { "lonely", "sexy", "melancholy" } },
    { name = "复古夜航", bonus = 14, genres = { "jazz" }, themes = { "city", "rainy_night" }, moods = { "nostalgic", "easy", "lonely" } },
    { name = "霓虹裂隙", bonus = 12, genres = { "electronic" }, themes = { "cosmos" }, moods = { "dark", "epic", "glam", "heartbeat" } },
    { name = "星轨失焦", bonus = 15, genres = { "electronic" }, themes = { "cosmos" }, moods = { "heartbeat", "dark" }, textures = { "synth" } },
    { name = "数码倒影", bonus = 16, genres = { "electronic" }, themes = { "cosmos" }, moods = { "glam", "dark" }, textures = { "synth" } },
    { name = "镜中倒影", bonus = 15, genres = { "electronic" }, themes = { "cosmos" }, moods = { "dark", "rebel", "heartbeat" } },
    { name = "星尘坠落", bonus = 13, genres = { "electronic" }, themes = { "cosmos" }, moods = { "dark", "epic", "heartbeat" } },
    { name = "追光配乐", bonus = 12, genres = { "electronic", "dance" }, themes = { "cosmos" }, moods = { "heartbeat", "fiery", "easy" } },
    { name = "滤镜之下", bonus = 14, genres = { "electronic" }, themes = { "cosmos", "idol_daily" }, moods = { "heartbeat", "rebel", "playful" } },
    { name = "主舞台降临", bonus = 15, genres = { "electronic" }, themes = { "festival" }, moods = { "heartbeat", "epic", "fiery" }, textures = { "heavy_drums", "synth" } },
    { name = "回归首秀", bonus = 16, genres = { "dance", "electronic", "pop" }, themes = { "comeback_king", "festival" }, moods = { "glam", "fiery", "epic" } },
    { name = "安可冲刺", bonus = 14, genres = { "rock", "pop" }, themes = { "comeback_king", "dream", "youth" }, moods = { "fiery", "rebel", "epic" } },
    { name = "荣光时刻", bonus = 17, genres = { "rock", "pop" }, themes = { "comeback_king", "dream" }, moods = { "epic", "fiery" }, textures = { "guitar", "strings" } },
    { name = "王座回响", bonus = 18, genres = { "pop", "dance" }, themes = { "comeback_king", "festival" }, moods = { "fiery", "glam", "epic", "heartbeat" } },
    { name = "万人合唱", bonus = 17, genres = { "pop", "rock" }, themes = { "comeback_king", "festival" }, moods = { "epic", "glam", "fiery" } },
    { name = "安可烟火", bonus = 19, genres = { "rock" }, themes = { "festival", "travel" }, moods = { "epic", "heartbeat" }, textures = { "strings", "vocal_stack" } },
    { name = "回归倒计时", bonus = 15, genres = { "rock", "pop" }, themes = { "comeback_king", "dream" }, moods = { "epic", "rebel", "fiery" } },
    { name = "国民慢歌", bonus = 16, genres = { "ballad", "pop" }, themes = { "comeback_king", "friendship" }, moods = { "nostalgic", "heal", "epic" } },
    { name = "巡回派对", bonus = 16, genres = { "latin", "disco", "dance" }, themes = { "festival", "summer" }, moods = { "sexy", "glam", "fiery" } },
    { name = "时差派对", bonus = 14, genres = { "disco", "latin" }, themes = { "travel", "club" }, moods = { "glam", "sexy", "fiery" } },
    { name = "十年之约", bonus = 17, genres = { "ballad", "rnb" }, themes = { "friendship", "idol_daily" }, moods = { "heal", "nostalgic" } },
    { name = "应援灯海", bonus = 15, genres = { "ballad" }, themes = { "friendship", "dream" }, moods = { "heal", "sweet" } },
    { name = "闪光舞厅", bonus = 13, genres = { "disco", "pop", "dance" }, themes = { "festival", "club", "summer" }, moods = { "playful", "heartbeat", "glam" } },
    { name = "镜球心跳", bonus = 14, genres = { "disco" }, themes = { "club", "festival" }, moods = { "heartbeat", "glam" }, textures = { "synth", "heavy_drums" } },
    { name = "末班钢琴", bonus = 12, genres = { "jazz" }, themes = { "club", "city", "rainy_night" }, moods = { "lonely", "sexy", "easy" } },
    { name = "午夜桑巴", bonus = 13, genres = { "latin", "disco" }, themes = { "club", "city" }, moods = { "sexy", "glam", "heartbeat" } },
    -- ===== 嘻哈路线补全（街头/夏天/梦想/雨夜）=====
    { name = "巷口涂鸦", bonus = 12, genres = { "hiphop" }, themes = { "youth", "campus", "friendship" }, moods = { "playful", "rebel", "fiery" } },
    { name = "夏日街拍", bonus = 13, genres = { "hiphop" }, themes = { "summer", "city" }, moods = { "easy", "rebel" } },
    { name = "雨夜 Free", bonus = 14, genres = { "hiphop" }, themes = { "rainy_night", "breakup" }, moods = { "dark", "lonely" } },
    { name = "地下王座", bonus = 17, genres = { "hiphop" }, themes = { "dream", "comeback_king" }, moods = { "fiery", "rebel" }, textures = { "heavy_drums" } },
    -- ===== 爵士路线补全（校园/旅行/偶像日常/回归）=====
    { name = "蓝调课堂", bonus = 12, genres = { "jazz" }, themes = { "campus", "youth" }, moods = { "playful", "heartbeat" } },
    { name = "初恋即兴", bonus = 13, genres = { "jazz" }, themes = { "first_love" }, moods = { "sweet", "heartbeat" }, textures = { "piano" } },
    { name = "后台慢板", bonus = 13, genres = { "jazz" }, themes = { "idol_daily" }, moods = { "glam", "easy" }, textures = { "piano" } },
    { name = "公路爵士", bonus = 14, genres = { "jazz" }, themes = { "travel" }, moods = { "easy", "nostalgic" }, textures = { "guitar" } },
    { name = "爵士巨星", bonus = 17, genres = { "jazz" }, themes = { "comeback_king", "festival" }, moods = { "glam", "epic" }, textures = { "strings" } },
    -- ===== 摇滚路线补全（校园/音乐节/夜店/宇宙）=====
    { name = "毕业演出", bonus = 13, genres = { "rock" }, themes = { "campus", "youth" }, moods = { "fiery", "playful" }, textures = { "guitar" } },
    { name = "音乐节后台", bonus = 15, genres = { "rock" }, themes = { "festival", "summer" }, moods = { "fiery", "glam" }, textures = { "guitar" } },
    { name = "夜店现场", bonus = 15, genres = { "rock" }, themes = { "club" }, moods = { "sexy", "fiery" }, textures = { "heavy_drums" } },
    { name = "霓虹吉他", bonus = 16, genres = { "rock" }, themes = { "cosmos", "city" }, moods = { "dark", "rebel" }, textures = { "guitar" } },
    -- ===== 电子路线补全（夏天/都市/失恋/梦想）=====
    { name = "夏日合成器", bonus = 13, genres = { "electronic" }, themes = { "summer" }, moods = { "easy", "playful" }, textures = { "synth" } },
    { name = "赛博恋爱", bonus = 14, genres = { "electronic" }, themes = { "city", "first_love" }, moods = { "sweet", "heartbeat" }, textures = { "synth" } },
    { name = "电子信", bonus = 15, genres = { "electronic" }, themes = { "breakup", "rainy_night" }, moods = { "lonely", "melancholy" }, textures = { "synth" } },
    { name = "追光电子", bonus = 15, genres = { "electronic" }, themes = { "dream", "youth" }, moods = { "fiery", "dark" }, textures = { "synth" } },
    -- ===== 质感均衡（人声堆叠/弦乐）+ 后期情绪回报 =====
    { name = "毕业合唱", bonus = 14, genres = { "pop", "ballad" }, themes = { "campus", "friendship" }, moods = { "heal", "sweet" }, textures = { "vocal_stack" } },
    { name = "星海弦诗", bonus = 17, genres = { "rnb", "ballad" }, themes = { "cosmos", "rainy_night" }, moods = { "epic", "lonely" }, textures = { "strings" } },
    -- ===== 第二批：无质感限定，填补剩余主题缺口 =====
    { name = "咖啡馆日记", bonus = 12, genres = { "jazz" }, themes = { "summer", "travel" }, moods = { "easy", "heartbeat" } },
    { name = "午夜蓝调", bonus = 14, genres = { "jazz" }, themes = { "cosmos", "dream" }, moods = { "lonely", "epic" } },
    { name = "初恋摇滚", bonus = 13, genres = { "rock" }, themes = { "first_love" }, moods = { "sweet", "rebel" } },
    { name = "后台反拍", bonus = 12, genres = { "rock" }, themes = { "idol_daily" }, moods = { "playful", "fiery" } },
    { name = "和弦友谊赛", bonus = 14, genres = { "rock" }, themes = { "friendship" }, moods = { "fiery", "dark" } },
    { name = "初恋押韵", bonus = 13, genres = { "hiphop" }, themes = { "first_love" }, moods = { "sweet", "playful" } },
    { name = "夜店 Freestyle", bonus = 13, genres = { "hiphop" }, themes = { "club" }, moods = { "sexy", "rebel" } },
    { name = "拉丁毕业舞会", bonus = 13, genres = { "latin" }, themes = { "campus", "youth" }, moods = { "playful", "heartbeat" } },
    { name = "星空拉丁", bonus = 15, genres = { "latin" }, themes = { "cosmos" }, moods = { "lonely", "epic" } },
    { name = "刀群舞", bonus = 13, genres = { "dance" }, themes = { "friendship" }, moods = { "fiery", "heartbeat" } },
    { name = "应援和声", bonus = 13, genres = { "pop", "dance" }, themes = { "idol_daily" }, moods = { "glam", "playful" }, textures = { "vocal_stack" } },
    -- ===== 第三批：收尾，覆盖拉丁/钢琴/迪斯科/舞曲剩余缺口 =====
    { name = "拉丁情书", bonus = 13, genres = { "latin" }, themes = { "first_love" }, moods = { "sweet", "heartbeat" } },
    { name = "拉丁逆袭", bonus = 15, genres = { "latin" }, themes = { "dream", "comeback_king" }, moods = { "fiery", "glam" } },
    { name = "琴房夜话", bonus = 13, genres = { "ballad", "rnb" }, themes = { "rainy_night" }, moods = { "heal", "lonely" }, textures = { "piano" } },
    { name = "迪斯科信使", bonus = 13, genres = { "disco" }, themes = { "dream", "idol_daily" }, moods = { "glam", "playful" } },
    { name = "霓虹舞池", bonus = 14, genres = { "dance" }, themes = { "city" }, moods = { "lonely", "dark" }, textures = { "synth" } },
}

-- 粉丝评论池（按内部曲类/结果，公开后可见；禁止展示曲类名）
Catalogs.COMMENTS = {
    earworm = {
        "副歌一出来就循环了！",
        "记忆点太强，通勤单曲循环。",
        "这旋律黏人，舞室都在放。",
    },
    slowburn = {
        "越听越有味道，后劲很足。",
        "旋律慢慢铺开，越听越上头。",
        "适合夜听，细节很多。",
    },
    lyricLead = {
        "词写得太准了，评论区都在对号入座。",
        "这歌词 interlude 都能当文案发。",
        "故事线比编曲先抓住人。",
    },
    arrangeLead = {
        "编曲层次慢慢铺开，很高级。",
        "混音和音色选择太会了。",
        "听的是制作，不是只听副歌。",
    },
    danceHook = {
        "这段编舞位记忆点太狠。",
        "鼓点和卡点一出来就想跟。",
        "舞台一响，副歌钩子就钉死了。",
    },
    tearjerker = {
        "词曲一起砸过来，直播间都在哭。",
        "高音收得漂亮，安可必哭场。",
        "这感情线太准，夜听杀伤力很大。",
    },
    summerBop = {
        "夏天单曲预定，旋律和钩子都亮。",
        "副歌一出就想去海边循环。",
        "又甜又上头，通勤必放。",
    },
    nicheArt = {
        "词和编曲都偏实验，小众但真的好。",
        "不是爆款路径，是品味路径。",
        "记忆点不抢，细节党会爱。",
    },
    balanced = {
        "完成度很高，四维都站得住。",
        "概念统一，造型也搭。",
        "首周表现值得期待。",
    },
    polar = {
        "完成度有点两极，有人狂爱有人过门。",
        "听感很分裂，圈里吵起来了。",
        "概念大胆，但整体还没收住。",
    },
    filler = {
        "还在发酵，多通告会更好。",
        "概念喜欢，希望下一首再冲。",
        "先当专辑厚度，主打再等下一发。",
    },
    solid = {
        "完成度稳，团体感很强。",
        "中上水准，听完会回味一点。",
        "不爆但耐听，专辑位很合适。",
    },
    number_one = {
        "一位实至名归！",
        "舞台分爆了，当之无愧。",
        "打歌一位！全员高光。",
    },
    sales_hot = {
        "销量爬得好快，实体也在补。",
        "预售就卷起来了。",
        "粉丝应援很猛，销量稳。",
    },
    soft = {
        "还在发酵，多通告会更好。",
        "概念喜欢，希望多露脸。",
        "下一周再冲一把。",
    },
}

-- 内部曲类对销量/舞台的倍率（玩家不可见）
Catalogs.SONG_CLASS_EFFECTS = {
    earworm = { sales = 1.16, stage = 1.04 },
    slowburn = { sales = 0.94, stage = 1.06 },
    lyricLead = { sales = 1.02, stage = 1.08 },
    arrangeLead = { sales = 1.04, stage = 1.02 },
    danceHook = { sales = 1.08, stage = 1.14 },
    tearjerker = { sales = 1.05, stage = 1.10 },
    summerBop = { sales = 1.14, stage = 1.06 },
    nicheArt = { sales = 0.88, stage = 1.00 },
    balanced = { sales = 1.08, stage = 1.06 },
    polar = { sales = 0.82, stage = 0.92 },
    filler = { sales = 0.78, stage = 0.90 },
    solid = { sales = 1.00, stage = 1.00 },
}

local function TagListByAxis(axis)
    if axis == "genre" then return Catalogs.GENRE_TAGS end
    if axis == "theme" then return Catalogs.THEME_TAGS end
    if axis == "texture" then return Catalogs.TEXTURE_TAGS end
    if axis == "mood" then return Catalogs.MOOD_TAGS end
    return nil
end

function Catalogs.TagPool(axis)
    return TagListByAxis(axis)
end

function Catalogs.FindTagDef(axis, id)
    local list = TagListByAxis(axis)
    if not list or not id then return nil end
    for _, tag in ipairs(list) do
        if tag.id == id then return tag end
    end
    return nil
end

local function ListHas(list, id)
    if not list or not id then return false end
    for _, item in ipairs(list) do
        if item == id then return true end
    end
    return false
end

Catalogs.DIM_KEYS = { "melody", "lyric", "arrange", "hook" }

-- 做曲四层，无固定底数。
-- 四维 = 班底(staffMul) + 词条形状(tagMul×风格一致度) + 涌现(按词条权重铺开+主维加成，乘风格一致度) + 制作档位(tierPerLevel) ± 2 随机。
-- 风格一致度：曲风/主题/情绪/质感四个 styleBias 投票，
--   多数票 4 个 → 词条与涌现层 ×1.10；3 个 → 不变；2 个 → ×0.90；各不相同 → ×0.80。
-- 设计曲线：差班底+乱配+风格打架 ≈ F 下限；新手默认班底+基础档+配方 ≈ D；C/B 靠班底养成+高档；
-- A 为高档上限；S 仅极限配置（满班底+最强配方+高档+风格一致）可达。
-- 档位另受公司等级门槛约束（PRODUCTION_TIERS.unlockLevel）：T5/T6 高档前期买不到，钱无法直接跨评级。
Catalogs.SONG_SCORE = {
    tagMul = 1.5,
    recipeMul = 2.75,
    recipeLead = 0.60,
    recipeSecond = 0.25,
    staffMul = 0.40,
    tierPerLevel = 2.0,
    -- key = styleBias 多数票票数；缺失档位回退 1.0
    coherenceMul = { [4] = 1.10, [3] = 1.00, [2] = 0.90, [1] = 0.80 },
}

local function EmptyDims()
    return { melody = 0, lyric = 0, arrange = 0, hook = 0 }
end

local function AddDims(dst, src, mul)
    mul = mul or 1
    if type(src) ~= "table" then return dst end
    for _, key in ipairs(Catalogs.DIM_KEYS) do
        dst[key] = (dst[key] or 0) + (tonumber(src[key]) or 0) * mul
    end
    return dst
end

local function ClampRound(value)
    value = math.floor((tonumber(value) or 0) + 0.5)
    if value < 1 then return 1 end
    if value > 99 then return 99 end
    return value
end

local function RankedDimKeys(weights)
    local keys = { "melody", "lyric", "arrange", "hook" }
    table.sort(keys, function(a, b)
        local wa, wb = tonumber(weights[a]) or 0, tonumber(weights[b]) or 0
        if wa == wb then return a < b end
        return wa > wb
    end)
    return keys
end

--- 单条词条的维向。稀有只在已有正维向上微增，不另开一条更强路线。
function Catalogs.TagDimBias(tag)
    local out = EmptyDims()
    if type(tag) ~= "table" then return out end
    AddDims(out, tag.dims)
    if tag.rarity == "rare" then
        local ranked = RankedDimKeys(out)
        local added = 0
        for _, key in ipairs(ranked) do
            if (out[key] or 0) > 0 then
                out[key] = out[key] + 1
                added = added + 1
                if added >= 2 then break end
            end
        end
    end
    return out
end

function Catalogs.AxesDimBias(genreId, themeId, moodId, textureId)
    local out = EmptyDims()
    AddDims(out, Catalogs.TagDimBias(Catalogs.FindTagDef("genre", genreId)))
    AddDims(out, Catalogs.TagDimBias(Catalogs.FindTagDef("theme", themeId)))
    AddDims(out, Catalogs.TagDimBias(Catalogs.FindTagDef("mood", moodId)))
    AddDims(out, Catalogs.TagDimBias(Catalogs.FindTagDef("texture", textureId)))
    return out
end

--- 四轴风格一致度：统计曲风/主题/情绪/质感的 styleBias 投票，
--- 取多数票票数在 SONG_SCORE.coherenceMul 中查倍率（词条层与涌现层共用）。
--- 四轴同风格 → ×1.10；最分散 → ×0.80。
function Catalogs.AxesStyleCoherence(genreId, themeId, moodId, textureId)
    local axes = {
        { kind = "genre", id = genreId },
        { kind = "theme", id = themeId },
        { kind = "mood", id = moodId },
        { kind = "texture", id = textureId },
    }
    local votes = {}
    for _, axis in ipairs(axes) do
        local def = Catalogs.FindTagDef(axis.kind, axis.id)
        if def and def.styleBias then
            votes[def.styleBias] = (votes[def.styleBias] or 0) + 1
        end
    end
    local majority = 0
    for _, v in pairs(votes) do
        if v > majority then majority = v end
    end
    local mulTable = Catalogs.SONG_SCORE.coherenceMul or {}
    return tonumber(mulTable[majority]) or 1.0, majority
end

--- 配方按当前四轴维向放大，而不是给每条词条排高低。
function Catalogs.RecipeDimBonus(recipe, tagBias)
    local out = EmptyDims()
    if type(recipe) ~= "table" then return out end
    local bonus = tonumber(recipe.bonus) or 0
    if bonus <= 0 then return out end
    local cfg = Catalogs.SONG_SCORE
    local weights = tagBias or EmptyDims()
    local sum = 0
    for _, key in ipairs(Catalogs.DIM_KEYS) do
        sum = sum + math.max(0, tonumber(weights[key]) or 0)
    end
    if sum <= 0 then
        out.hook = bonus * (cfg.recipeMul or 1.75)
        return out
    end
    for _, key in ipairs(Catalogs.DIM_KEYS) do
        out[key] = bonus * (cfg.recipeMul or 1.75) * (math.max(0, tonumber(weights[key]) or 0) / sum)
    end
    local ranked = RankedDimKeys(weights)
    out[ranked[1]] = (out[ranked[1]] or 0) + bonus * (cfg.recipeLead or 0.40)
    if ranked[2] then
        out[ranked[2]] = (out[ranked[2]] or 0) + bonus * (cfg.recipeSecond or 0.15)
    end
    return out
end

--- 匹配四轴涌现。多条命中时取 bonus 最高；同 bonus 取先声明的。
function Catalogs.MatchEmergence(genreId, themeId, moodId, textureId)
    local best = nil
    for _, recipe in ipairs(Catalogs.EMERGENCE_RECIPES or {}) do
        if ListHas(recipe.genres, genreId)
            and ListHas(recipe.themes, themeId)
            and ListHas(recipe.moods, moodId)
            and (not recipe.textures or ListHas(recipe.textures, textureId))
        then
            if not best or (recipe.bonus or 0) > (best.bonus or 0) then
                best = recipe
            end
        end
    end
    if not best then return nil end
    local tagBias = Catalogs.AxesDimBias(genreId, themeId, moodId, textureId)
    return {
        name = best.name,
        bonus = best.bonus or 0,
        dims = Catalogs.RecipeDimBonus(best, tagBias),
    }
end

--- 歌曲四维 → 微博「维度组合反馈」池键列表（与 quality 分档并行）。
--- 返回可适用的池键，生成评论时随机取一池：同一讨论串内可从多角度评价
--- （如「副歌没记忆点」与「词太空了」并存）。
--- 优先级：记忆点 × 旋律的矛盾组合 → 歌词/编曲独立维度 → 四维中庸兜底。
--- 档位与 QualityBand 对齐：>= 78 高、< 57 低。
function Catalogs.DimsFeedbackKeys(dims)
    dims = dims or {}
    local hook = tonumber(dims.hook) or 50
    local melody = tonumber(dims.melody) or 50
    local lyric = tonumber(dims.lyric) or 50
    local arrange = tonumber(dims.arrange) or 50
    local keys = {}
    -- 记忆点 × 旋律（核心矛盾组合，互斥）
    if hook >= 78 then
        if melody < 57 then
            keys[#keys + 1] = "hook_high_melody_low" -- 很洗脑，但不好听
        elseif melody >= 78 then
            keys[#keys + 1] = "hook_high_melody_high" -- 又洗脑又好听
        else
            keys[#keys + 1] = "hook_high" -- 记忆点强，旋律不惊艳
        end
    elseif hook < 57 then
        if melody >= 78 then
            keys[#keys + 1] = "melody_high_hook_low" -- 旋律好但副歌不抓耳
        else
            keys[#keys + 1] = "hook_low" -- 没什么记忆点
        end
    end
    -- 歌词 / 编曲独立维度（可与上面叠加）
    if lyric >= 78 then
        keys[#keys + 1] = "lyric_high"
    elseif lyric < 57 then
        keys[#keys + 1] = "lyric_low"
    end
    if arrange >= 78 then
        keys[#keys + 1] = "arrange_high"
    elseif arrange < 57 then
        keys[#keys + 1] = "arrange_low"
    end
    -- 四维全部中庸：均衡评价
    if #keys == 0 then
        keys[1] = "balanced"
    end
    return keys
end

--- 成曲四维：班底 + 词条形状 + 涌现 + 档位，无固定底数。
function Catalogs.ScoreSongDims(opts)
    opts = opts or {}
    local cfg = Catalogs.SONG_SCORE
    local tagBias = Catalogs.AxesDimBias(opts.genreId, opts.themeId, opts.moodId, opts.textureId)
    local emergence = Catalogs.MatchEmergence(opts.genreId, opts.themeId, opts.moodId, opts.textureId)
    local recipeDims = (emergence and emergence.dims) or EmptyDims()
    local staff = opts.staff or {}
    local tierPoints = (tonumber(opts.tier) or 2) * (cfg.tierPerLevel or 2.5)
    -- 风格一致度作用于词条与涌现两层（概念层）；班底与档位不受影响。
    local coherence, coherenceVotes = Catalogs.AxesStyleCoherence(opts.genreId, opts.themeId, opts.moodId, opts.textureId)
    local randomFn = opts.random
    local dims = EmptyDims()
    local parts = {
        staff = EmptyDims(),
        tags = EmptyDims(),
        recipe = EmptyDims(),
        tier = EmptyDims(),
    }
    for _, key in ipairs(Catalogs.DIM_KEYS) do
        local roll = 0
        if randomFn then
            roll = tonumber(randomFn(key)) or 0
        else
            roll = math.random(-2, 2)
        end
        local staffPart = (tonumber(staff[key]) or 0) * (cfg.staffMul or 0.40)
        local tagPart = (tagBias[key] or 0) * (cfg.tagMul or 1.5) * coherence
        local recipePart = (recipeDims[key] or 0) * coherence
        parts.staff[key] = staffPart
        parts.tags[key] = tagPart
        parts.recipe[key] = recipePart
        parts.tier[key] = tierPoints
        dims[key] = ClampRound(staffPart + tagPart + recipePart + tierPoints + roll)
    end
    return {
        dims = dims,
        tagBias = tagBias,
        recipeDims = recipeDims,
        emergence = emergence,
        parts = parts,
        coherence = coherence,
        coherenceVotes = coherenceVotes,
    }
end

function Catalogs.ClassEffects(internalClass)
    return Catalogs.SONG_CLASS_EFFECTS[internalClass] or Catalogs.SONG_CLASS_EFFECTS.solid
end

function Catalogs.PickComments(internalClass, opts)
    opts = opts or {}
    local pool = {}
    local classPool = Catalogs.COMMENTS[internalClass] or Catalogs.COMMENTS.balanced
    for _, line in ipairs(classPool) do table.insert(pool, line) end
    if opts.numberOne then
        for _, line in ipairs(Catalogs.COMMENTS.number_one) do table.insert(pool, line) end
    end
    if (opts.sales or 0) >= 800 then
        for _, line in ipairs(Catalogs.COMMENTS.sales_hot) do table.insert(pool, line) end
    elseif (opts.sales or 0) < 200 then
        for _, line in ipairs(Catalogs.COMMENTS.soft) do table.insert(pool, line) end
    end
    local result = {}
    local used = {}
    local want = math.min(opts.count or 3, #pool)
    local guard = 0
    while #result < want and guard < 40 do
        guard = guard + 1
        local line = pool[math.random(1, #pool)]
        if not used[line] then
            used[line] = true
            table.insert(result, line)
        end
    end
    return result
end

-- 制作向导·班底席位对当前词条组合的点评文案池。
-- 文风：日式模拟游戏的 NPC 随口一评——短句、语气词收尾（呢/吧/嘛）、情绪平和收敛，
-- 不点歌名、不写行话、少用感叹号。
-- situation 由四轴推导，语气就是搭配信号：
--   recipeHit 命中涌现 → 认可（挺搭/不错）；coherent/partial 未命中但可用 → 平淡（一般般）；
--   clashy 各自为战 → 轻微为难（……）。
-- 三席分工发言：producer 给整体结论；composer 只谈旋律；lyricist 只谈词/主题。
-- 词汇预算：描述词跨池唯一（如 平淡/别扭/卡/拧 各只归一人），
-- 档位信号词（挺搭/一般般/不太行）只放在制作人嘴里，避免同屏撞词。
Catalogs.CREW_COMMENTS = {
    producer = {
        recipeHit = {
            "嗯，这个组合挺搭的呢。",
            "感觉不错，可以试试。",
            "挺顺的，就这个吧。",
        },
        coherent = {
            "中规中矩吧，还算协调。",
            "还算顺眼，就是不出彩呢。",
            "嘛，就这样吧。",
        },
        partial = {
            "总觉得有点别扭呢……",
            "一般般吧，差了点意思。",
        },
        clashy = {
            "搭不上啊……",
            "这组合不太行啊……",
        },
    },
    composer = {
        recipeHit = {
            "旋律的感觉出来了呢。",
            "应该能出好旋律。",
            "写起来很舒服呢。",
        },
        coherent = {
            "旋律嘛，勉勉强强吧。",
            "写倒是可以，但少了点亮点呢。",
        },
        partial = {
            "写起来卡卡的呢……",
            "有两处怪怪的……",
        },
        clashy = {
            "这么配，旋律不太好写啊……",
            "就是拧不上劲啊……",
        },
    },
    lyricist = {
        recipeHit = {
            "很有画面感，词好写。",
            "主题很清楚，词有得写。",
            "有想法了，落笔应该很快。",
        },
        coherent = {
            "词能写，就是没什么惊喜呢。",
            "嗯……普普通通吧。",
        },
        partial = {
            "主题对不太上……",
            "下笔有点难呢。",
        },
        clashy = {
            "这几个概念打起来了……",
            "不知道词往哪写呢……",
        },
    },
    -- 员工风格与曲风对口时补的一句（偶像席无 style，不加）
    styleMatch = {
        "正合我的风格呢。",
        "这个方向我很熟。",
        "这类我还算拿手。",
    },
}

--- 班底席位点评。同一（席位×词条组合）稳定取同一句，词条或班底变化才换。
--- job: producer/composer/lyricist；staffStyle: 该员工 styleBias（偶像席传 nil）；
--- personId: 用于区分同人不同时期的取样（传 nil 亦可）。
function Catalogs.CrewSeatComment(job, staffStyle, genreId, themeId, moodId, textureId, personId)
    if not genreId or not themeId or not moodId or not textureId then return nil end
    local genreDef = Catalogs.FindTagDef("genre", genreId)
    local emergence = Catalogs.MatchEmergence(genreId, themeId, moodId, textureId)
    local _, majority = Catalogs.AxesStyleCoherence(genreId, themeId, moodId, textureId)
    local situation = emergence and "recipeHit"
        or ((majority or 0) >= 3 and "coherent" or ((majority or 0) == 2 and "partial" or "clashy"))
    local pool = (Catalogs.CREW_COMMENTS[job] or {})[situation]
    if not pool or #pool == 0 then return nil end
    -- 确定性取样：key 的稳定哈希选句，避免无关刷新导致换词
    local key = table.concat({ tostring(job), tostring(personId), genreId, themeId, moodId, textureId }, "|")
    local hash = 0
    for i = 1, #key do
        hash = (hash * 31 + key:byte(i)) % 2147483647
    end
    ---@type string
    local line = pool[hash % #pool + 1]
    if type(line) ~= "string" then return nil end
    if staffStyle and genreDef and staffStyle == genreDef.styleBias then
        local suffixPool = Catalogs.CREW_COMMENTS.styleMatch or {}
        local suffix = suffixPool[hash % #suffixPool + 1]
        if type(suffix) == "string" then
            line = line .. " " .. suffix
        end
    end
    return line
end

return Catalogs
