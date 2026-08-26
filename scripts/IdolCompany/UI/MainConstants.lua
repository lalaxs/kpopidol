-- 主界面常量与配置（拆分自 main.lua）
local MainConstants = {}

MainConstants.TOPBAR_HEIGHT = 100

MainConstants.ROOM_TAB_HEIGHT = 52

MainConstants.ROOM_TAB_GAP = 14

MainConstants.ROOM_TAB_TOP = 100 + 14

MainConstants.PRACTICE_SUBTAB_HEIGHT = 56

MainConstants.PRACTICE_SUBTAB_GAP = 8

MainConstants.ROOM_VIEWPORT = { x = 0, y = 0.228, w = 1, h = 0.485 }

MainConstants.FLOOR_RATIO = 0.70

MainConstants.ROOM_CARD_TOP_RATIO = 0.76

MainConstants.TASK_LIFT_PX = 64

MainConstants.ROOM_NAMES = {
    office = "办公室",
    practice = "练习室",
    studio = "制作室",
    classroom = "教学室",
    lounge = "休息室",
    storage = "物料仓库", -- 兼容旧
}

MainConstants.STUDIO_SUBTABS = {
    { id = "record", label = "录音棚" },
    { id = "mv", label = "摄影棚" },
}

MainConstants.ROOM_ORDER = { "office", "practice", "studio", "classroom", "lounge" }

MainConstants.PAGE_NAMES = {
    rooms = "房间",
    rank = "活动",
    recruit = "招募",
    produce = "制作",
    groups = "组合",
    report = "报告",
    weibo = "网络社区",
    character = "形象工作室",
    -- 兼容旧 id
    lobby = "房间",
    production = "制作",
    inventory = "制作",
}

MainConstants.RESOURCE_DESCRIPTIONS = {
    cash = {
        title = "资金",
        desc = "公司日常运营货币，用于支付日薪、制作、录音与舞台报名等开销。",
        sources = { "专辑销量收入", "粉丝见面会门票", "打歌 / 综艺 / 电台结算" },
    },
    fans = {
        title = "粉丝",
        desc = "公司粉丝总量（全体签约成员个人粉之和），决定周评级与榜单名次。",
        sources = { "舞台与打歌吸粉", "专辑销量沉淀", "日常活动与热搜曝光" },
    },
    inspiration = {
        title = "灵感",
        desc = "制作歌曲消耗的创意资源。",
        sources = { "员工培训与做歌产出", "随时间自然恢复" },
    },
    starlight = {
        title = "星光",
        desc = "招募专用货币，用于开启试镜。",
        sources = { "每日登录奖励", "周评级上榜", "打歌舞台上榜", "每日资金兑换" },
    },
}

MainConstants.COMPANY_RATING_COLORS = {
    gold = { 255, 204, 92, 255 },
    silver = { 198, 212, 228, 255 },
    bronze = { 216, 156, 114, 255 },
}

MainConstants.COMPANY_RATING_SHORT = { gold = "金", silver = "银", bronze = "铜" }

return MainConstants
