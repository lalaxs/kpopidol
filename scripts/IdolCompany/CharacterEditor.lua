local CharacterEditor = {}
CharacterEditor.__index = CharacterEditor

local SAVE_PATH = "character_editor.json"

local COLORS = {
    sky = { 186, 220, 239, 255 },
    ground = { 203, 189, 157, 255 },
    panel = { 246, 236, 211, 255 },
    panelLine = { 62, 58, 52, 255 },
    shadow = { 105, 96, 81, 255 },
    text = { 49, 46, 42, 255 },
    muted = { 92, 85, 73, 255 },
    accent = { 110, 181, 236, 255 },
    outline = { 58, 56, 53, 255 },
    white = { 255, 255, 255, 255 },
    hair = { 73, 72, 70, 255 },
}

local PALETTE = {
    { id = "coral", name = "珊瑚", color = { 220, 111, 104, 255 } },
    { id = "sun", name = "向日葵", color = { 239, 194, 76, 255 } },
    { id = "mint", name = "薄荷", color = { 101, 186, 147, 255 } },
    { id = "sky", name = "晴空", color = { 110, 181, 236, 255 } },
    { id = "lavender", name = "薰衣草", color = { 151, 132, 206, 255 } },
    { id = "ink", name = "墨蓝", color = { 68, 81, 119, 255 } },
    { id = "cream", name = "奶油", color = { 246, 219, 159, 255 } },
}

local BANGS_OPTIONS = {
    -- 通用刘海：两种形象都可使用。
    { id = "bob", name = "短碎刘海" },
    { id = "center", name = "中分刘海" },
    { id = "side", name = "侧分刘海" },
    { id = "layered", name = "层次刘海" },
    -- 女偶像专属刘海。
    { id = "straight", name = "女偶像齐刘海", gender = "female" },
    { id = "hime", name = "女偶像公主切", gender = "female" },
    { id = "wave", name = "女偶像波浪刘海", gender = "female" },
    { id = "ribbon", name = "女偶像丝带刘海", gender = "female" },
    -- 男偶像专属刘海。
    { id = "crop", name = "男偶像短碎发", gender = "male" },
    { id = "comma", name = "男偶像逗号刘海", gender = "male" },
    { id = "textured", name = "男偶像舞台纹理", gender = "male" },
    { id = "slick", name = "男偶像背梳湿发", gender = "male" },
    { id = "fringe", name = "男偶像轻薄碎刘海", gender = "male" },
    { id = "spike", name = "男偶像上扬碎发", gender = "male" },
}

local BACK_HAIR_OPTIONS = {
    -- 通用后发：两种形象都可使用。
    { id = "bob", name = "齐耳后发" },
    { id = "wolf", name = "层次短狼尾" },
    -- 女偶像专属后发。
    { id = "side", name = "女偶像侧马尾", gender = "female" },
    { id = "long", name = "女偶像中分长发", gender = "female" },
    { id = "curl", name = "女偶像双马尾", gender = "female" },
    { id = "bun", name = "女偶像高丸子头", gender = "female" },
    { id = "wave", name = "女偶像舞台卷发", gender = "female" },
    { id = "hime", name = "女偶像公主切长发", gender = "female" },
    { id = "twinHigh", name = "女偶像高双马尾", gender = "female" },
    { id = "twinBun", name = "女偶像双丸子头", gender = "female" },
    { id = "braid", name = "女偶像侧编发", gender = "female" },
    { id = "cascade", name = "女偶像瀑布长发", gender = "female" },
    -- 男偶像专属后发。
    { id = "shortCrop", name = "男偶像清爽短后发", gender = "male" },
    { id = "mullet", name = "男偶像舞台短狼尾", gender = "male" },
    { id = "perm", name = "男偶像蓬松微卷", gender = "male" },
    { id = "undercut", name = "男偶像利落渐层", gender = "male" },
    { id = "shag", name = "男偶像摇滚层次", gender = "male" },
    { id = "spikeBack", name = "男偶像立体短发", gender = "male" },
    { id = "sideCrop", name = "男偶像侧削短发", gender = "male" },
}

local LEGACY_HAIR_COMBINATIONS = {
    bob = { bangs = "bob", backHair = "bob" },
    long = { bangs = "center", backHair = "long" },
    curl = { bangs = "bob", backHair = "curl" },
    side = { bangs = "side", backHair = "side" },
    bun = { bangs = "bob", backHair = "bun" },
    wave = { bangs = "wave", backHair = "wave" },
    straight = { bangs = "straight", backHair = "long" },
    hime = { bangs = "hime", backHair = "hime" },
    twinHigh = { bangs = "bob", backHair = "twinHigh" },
    twinBun = { bangs = "bob", backHair = "twinBun" },
    braid = { bangs = "side", backHair = "braid" },
    wolf = { bangs = "layered", backHair = "wolf" },
}

local CATEGORIES = {
    { id = "gender", label = "形象", options = {
        { id = "female", name = "女偶像" },
        { id = "male", name = "男偶像" },
    } },
    { id = "skin", label = "肤色", options = {
        { id = "porcelain", name = "瓷白", color = { 255, 231, 215, 255 } },
        { id = "warm", name = "暖杏", color = { 247, 207, 184, 255 } },
        { id = "peach", name = "蜜桃", color = { 255, 222, 203, 255 } },
        { id = "golden", name = "金蜜", color = { 226, 171, 130, 255 } },
        { id = "tan", name = "小麦", color = { 196, 142, 111, 255 } },
        { id = "cocoa", name = "可可", color = { 132, 89, 67, 255 } },
        { id = "umber", name = "深褐", color = { 91, 58, 47, 255 } },
    } },
    { id = "bangs", label = "刘海", options = BANGS_OPTIONS },
    { id = "backHair", label = "后发", options = BACK_HAIR_OPTIONS },
    { id = "eyes", label = "眼睛", options = {
        { id = "round", name = "方形大眼" },
        { id = "wide", name = "宽方眼" },
        { id = "tall", name = "竖方眼" },
        { id = "sleepy", name = "半睁眼" },
        { id = "smile", name = "眯眯方眼" },
        { id = "star", name = "高光方眼" },
        { id = "wink", name = "元气眨眼" },
        { id = "soft", name = "女偶像温柔垂眸", gender = "female" },
        { id = "surprise", name = "女偶像惊喜圆眼", gender = "female" },
        { id = "doll", name = "女偶像玩偶大眼", gender = "female" },
        { id = "lash", name = "女偶像舞台睫毛眼", gender = "female" },
        { id = "cool", name = "男偶像酷感半睁眼", gender = "male" },
        { id = "sharp", name = "锐利舞台眼", gender = "male" },
        { id = "calm", name = "清冷长眸", gender = "male" },
        { id = "spark", name = "星光舞台眼", gender = "male" },
        { id = "warmSmile", name = "温柔笑眼", gender = "male" },
    } },
    { id = "top", label = "上衣", options = {
        -- 通用上衣。
        { id = "hoodie", name = "方块卫衣" },
        { id = "sweater", name = "方块针织衫" },
        { id = "jacket", name = "方块夹克" },
        { id = "denim", name = "复古牛仔外套" },
        { id = "stripedTee", name = "条纹针织衫" },
        { id = "graphicTee", name = "印花短袖" },
        { id = "shirt", name = "休闲翻领衬衫" },
        { id = "suit", name = "修身西装外套" },
        { id = "satinTop", name = "缎面舞台上衣" },
        -- 女偶像专属上衣。
        { id = "idolBlouse", name = "女偶像蝴蝶结衬衫", gender = "female" },
        { id = "cardigan", name = "女偶像短款开衫", gender = "female" },
        { id = "sailorTop", name = "女偶像水手上衣", gender = "female" },
        { id = "stageCorset", name = "女偶像舞台束身衣", gender = "female" },
        { id = "camisole", name = "女偶像吊带背心", gender = "female" },
        { id = "puffBlouse", name = "女偶像泡袖衬衫", gender = "female" },
        { id = "laceTop", name = "女偶像蕾丝上衣", gender = "female" },
        -- 男偶像专属上衣。
        { id = "idolJacket", name = "男偶像短夹克", gender = "male" },
        { id = "stageShirt", name = "舞台立领衬衫", gender = "male" },
        { id = "varsity", name = "校园棒球外套", gender = "male" },
        { id = "bomber", name = "男偶像飞行夹克", gender = "male" },
        { id = "vestShirt", name = "男偶像马甲衬衫", gender = "male" },
        { id = "longCoat", name = "男偶像长款大衣", gender = "male" },
    } },
    { id = "bottom", label = "下装", options = {
        -- 通用下装。
        { id = "shorts", name = "方块短裤" },
        { id = "pants", name = "拼接长裤" },
        { id = "denimPants", name = "复古牛仔裤" },
        -- 女偶像专属下装。
        { id = "skirt", name = "百褶短裙", gender = "female" },
        { id = "cargoShorts", name = "工装短裤", gender = "female" },
        { id = "overallShorts", name = "背带短裤", gender = "female" },
        { id = "balloonBloomers", name = "蓬蓬灯笼裤", gender = "female" },
        { id = "tieredSkirt", name = "双层蛋糕短裙", gender = "female" },
        { id = "ribbonSkirt", name = "女偶像丝带短裙", gender = "female" },
        { id = "stageShorts", name = "女偶像亮片短裤", gender = "female" },
        -- 男偶像专属下装。
        { id = "slimPants", name = "男偶像修身长裤", gender = "male" },
        { id = "cargoPants", name = "舞台工装长裤", gender = "male" },
        { id = "widePants", name = "宽松阔腿裤", gender = "male" },
        { id = "stripePants", name = "男偶像条纹西裤", gender = "male" },
        { id = "taperedPants", name = "男偶像束脚裤", gender = "male" },
    } },
    { id = "outfit", label = "服装套装", options = {
        { id = "none", name = "不使用套装" },
        { id = "dress", name = "贴身连衣裙", gender = "female" },
        { id = "school", name = "校园舞台装", gender = "female" },
        { id = "pop", name = "甜酷打歌服", gender = "female" },
        { id = "practice", name = "偶像练习服" },
        { id = "sailor", name = "海盐水手演出服", gender = "female" },
        { id = "stageTuxedo", name = "舞台礼服短套装", gender = "female" },
        { id = "cyberIdol", name = "像素机能偶像装" },
        { id = "cheerPop", name = "元气应援短裙装", gender = "female" },
        { id = "princeStage", name = "王子舞台礼服", gender = "male" },
        { id = "streetIdol", name = "街头男团打歌服", gender = "male" },
        { id = "concertSuit", name = "演唱会长外套", gender = "male" },
        { id = "academyIdol", name = "学院风偶像制服", gender = "male" },
    } },
    { id = "hat", label = "帽子", options = {
        { id = "none", name = "不佩戴" },
        { id = "cap", name = "方块棒球帽" },
        { id = "beanie", name = "方块针织帽" },
        { id = "beret", name = "甜心贝雷帽", gender = "female" },
        { id = "ribbonBow", name = "舞台蝴蝶结", gender = "female" },
        { id = "miniCrown", name = "迷你偶像皇冠", gender = "female" },
        { id = "catEars", name = "猫耳应援帽", gender = "female" },
        { id = "sailorCap", name = "海盐水手帽", gender = "female" },
        { id = "flowerCrown", name = "花冠发饰", gender = "female" },
        { id = "topHat", name = "王子高礼帽", gender = "male" },
        { id = "newsboy", name = "复古报童帽", gender = "male" },
        { id = "fedora", name = "舞台爵士礼帽", gender = "male" },
        { id = "crownBand", name = "王冠头带", gender = "male" },
        { id = "headset", name = "演唱会耳返", gender = "male" },
        { id = "bandana", name = "街头印花头巾", gender = "male" },
    } },
    { id = "accessory", label = "饰品", options = {
        { id = "none", name = "不佩戴" },
        { id = "glasses", name = "方框眼镜" },
        { id = "halfGlasses", name = "半框眼镜" },
        { id = "star", name = "方块耳饰" },
        { id = "heartEarrings", name = "爱心耳坠", gender = "female" },
        { id = "pearlChoker", name = "珍珠颈链", gender = "female" },
        { id = "ribbonChoker", name = "舞台蝴蝶结颈饰", gender = "female" },
        { id = "flowerClip", name = "花朵发夹", gender = "female" },
        { id = "glowBracelet", name = "应援荧光手环", gender = "female" },
        { id = "earCuff", name = "金属耳骨夹", gender = "male" },
        { id = "chainNecklace", name = "舞台链条项链", gender = "male" },
        { id = "tiePin", name = "星徽领带夹", gender = "male" },
        { id = "visor", name = "未来感护目镜", gender = "male" },
        { id = "crossEarring", name = "摇滚十字耳饰", gender = "male" },
    } },
}

local COLOR_FIELDS = {
    bangs = "hairColor",
    backHair = "hairColor",
    top = "topColor",
    bottom = "bottomColor",
    outfit = "outfitColor",
    hat = "hatColor",
    accessory = "accessoryColor",
    eyes = "eyeColor",
}

local RANDOM_COLOR_FIELDS = {
    "hairColor",
    "topColor",
    "bottomColor",
    "outfitColor",
    "hatColor",
    "accessoryColor",
    "eyeColor",
}

local ACTION_DEFINITIONS = {
    { id = "idle", name = "待机", caption = "平滑呼吸与自然眨眼" },
    { id = "walk", name = "走动", caption = "节奏步伐与摆臂" },
    { id = "dance", name = "舞蹈", caption = "舞台律动与开心眯眼" },
    { id = "laugh", name = "开怀大笑", caption = "挤眼、笑泪与张嘴大笑" },
    { id = "sing", name = "唱歌", caption = "手持麦克风演唱" },
    { id = "tired", name = "疲劳", caption = "垂手喘息与身体下沉" },
    { id = "dragged", name = "被拎起", caption = "双手上举与身体悬空" },
    { id = "rest", name = "休息", caption = "双腿并拢上收与放松抱手" },
}

local function FindAction(actionId)
    for _, action in ipairs(ACTION_DEFINITIONS) do
        if action.id == actionId then return action end
    end
    return ACTION_DEFINITIONS[1]
end

local function BuildPose(actionId, elapsed, scale, pose)
    local action = FindAction(actionId).id
    pose = pose or {}
    pose.id = action
    pose.offsetX = 0
    pose.offsetY = 0
    pose.floatY = 0
    pose.leftArmX = 0
    pose.leftArmY = 0
    pose.rightArmX = 0
    pose.rightArmY = 0
    pose.leftLegX = 0
    pose.leftLegY = 0
    pose.rightLegX = 0
    pose.rightLegY = 0
    pose.expression = "normal"

    if action == "idle" then
        -- 只通过整体 NanoVG 平移实现呼吸，方块局部坐标保持整数，避免逐像素跳动。
        pose.floatY = math.sin(elapsed * 2.2) * 2.4 * scale
    elseif action == "walk" then
        local step = math.sin(elapsed * 8.0)
        -- 两条完整腿做轻微的交替水平摆动；不缩短、不分离，也不生成独立脚部。
        pose.offsetX = step * 1.5 * scale
        pose.offsetY = math.abs(step) * 2.2 * scale
        pose.leftLegX = step * 2.5 * scale
        pose.rightLegX = -step * 2.5 * scale
        pose.leftArmX = -step * 8 * scale
        pose.rightArmX = step * 8 * scale
        pose.leftArmY = math.max(0, -step) * 4 * scale
        pose.rightArmY = math.max(0, step) * 4 * scale
    elseif action == "dance" then
        local beat = math.sin(elapsed * 6.0)
        pose.expression = "happy_closed"
        pose.offsetX = beat * 9 * scale
        pose.offsetY = math.abs(beat) * 5 * scale
        pose.leftArmX = -12 * scale
        pose.leftArmY = -18 * scale + beat * 6 * scale
        pose.rightArmX = 12 * scale
        pose.rightArmY = -18 * scale - beat * 6 * scale
        pose.leftLegX = -beat * 5 * scale
        pose.rightLegX = beat * 5 * scale
    elseif action == "laugh" then
        local laugh = math.sin(elapsed * 5.0)
        pose.expression = "laugh"
        pose.offsetY = math.abs(laugh) * 2.5 * scale
        pose.leftArmX = -10 * scale
        pose.rightArmX = 10 * scale
        pose.leftArmY = -10 * scale
        pose.rightArmY = -10 * scale
    elseif action == "sing" then
        pose.floatY = math.sin(elapsed * 3.0) * 2.0 * scale
        pose.leftArmX = -6 * scale
        pose.leftArmY = -8 * scale
        pose.rightArmX = -17 * scale
        pose.rightArmY = -31 * scale
    elseif action == "tired" then
        local breath = (math.sin(elapsed * 4.0) + 1) * 0.5
        pose.expression = "rest_closed"
        pose.offsetY = (7 + breath * 3) * scale
        pose.leftArmX = -5 * scale
        pose.rightArmX = 5 * scale
        pose.leftArmY = (8 + breath * 2) * scale
        pose.rightArmY = (8 + breath * 2) * scale
        pose.leftLegX = -2 * scale
        pose.rightLegX = 2 * scale
    elseif action == "dragged" then
        local sway = math.sin(elapsed * 5.0)
        pose.expression = "laugh"
        pose.offsetX = sway * 2.0 * scale
        pose.floatY = sway * 1.4 * scale
        pose.leftArmX = 7 * scale
        pose.leftArmY = -24 * scale
        pose.rightArmX = -7 * scale
        pose.rightArmY = -24 * scale
        pose.leftLegX = -2 * scale
        pose.rightLegX = 2 * scale
    elseif action == "rest" then
        pose.expression = "rest_closed"
        pose.offsetY = 12 * scale
        pose.leftArmX = 12 * scale
        pose.rightArmX = -12 * scale
        pose.leftArmY = 13 * scale
        pose.rightArmY = 13 * scale
        pose.leftLegX = 9 * scale
        pose.rightLegX = -9 * scale
        pose.leftLegY = 8 * scale
        pose.rightLegY = 8 * scale
    end

    return pose
end

local function CopyColor(color)
    return { color[1], color[2], color[3], color[4] or 255 }
end

local function CopyTable(source)
    if type(source) ~= "table" then return source end
    local result = {}
    for key, value in pairs(source) do
        result[key] = CopyTable(value)
    end
    return result
end

local function FindCategory(categoryId)
    for _, category in ipairs(CATEGORIES) do
        if category.id == categoryId then return category end
    end
    return CATEGORIES[1]
end

local function FindOption(categoryId, optionId)
    local category = FindCategory(categoryId)
    for _, option in ipairs(category.options) do
        if option.id == optionId then return option end
    end
    return category.options[1]
end

local function HasOption(categoryId, optionId)
    local category = FindCategory(categoryId)
    for _, option in ipairs(category.options) do
        if option.id == optionId then return true end
    end
    return false
end

local function IsOptionAvailable(categoryId, optionId, gender)
    local option = FindOption(categoryId, optionId)
    return not option.gender or option.gender == gender
end

local function FirstAvailableOption(categoryId, gender)
    local category = FindCategory(categoryId)
    for _, option in ipairs(category.options) do
        if not option.gender or option.gender == gender then return option end
    end
    return category.options[1]
end

local function NormalizeGenderOptions(character)
    for _, category in ipairs(CATEGORIES) do
        if not IsOptionAvailable(category.id, character[category.id], character.gender) then
            character[category.id] = FirstAvailableOption(category.id, character.gender).id
        end
    end
end

local function DefaultCharacter(name)
    return {
        name = name or "晴夏",
        gender = "female",
        skin = "warm", bangs = "bob", backHair = "bob", eyes = "round",
        top = "hoodie", bottom = "pants", outfit = "none", hat = "none", accessory = "none",
        hairColor = CopyColor(COLORS.hair), eyeColor = { 68, 68, 67, 255 },
        topColor = { 239, 239, 238, 255 }, bottomColor = { 194, 194, 194, 255 }, outfitColor = { 220, 111, 104, 255 },
        hatColor = { 220, 111, 104, 255 }, accessoryColor = { 239, 194, 76, 255 },
    }
end

local function NormalizeCharacter(source)
    local result = DefaultCharacter(source and source.name or "晴夏")
    if type(source) ~= "table" then return result end

    for _, category in ipairs(CATEGORIES) do
        local value = source[category.id]
        if HasOption(category.id, value) then result[category.id] = value end
    end

    local gender = result.gender
    for _, category in ipairs(CATEGORIES) do
        if not IsOptionAvailable(category.id, result[category.id], gender) then
            result[category.id] = FirstAvailableOption(category.id, gender).id
        end
    end

    -- 旧存档仅有 hair；新字段缺失时按既有组合表迁移，确保原角色外观保持一致。
    local legacyCombination = LEGACY_HAIR_COMBINATIONS[source.hair]
    if not HasOption("bangs", source.bangs) and legacyCombination then
        result.bangs = legacyCombination.bangs
    end
    if not HasOption("backHair", source.backHair) and legacyCombination then
        result.backHair = legacyCombination.backHair
    end

    for _, colorField in ipairs(RANDOM_COLOR_FIELDS) do
        if type(source[colorField]) == "table" then result[colorField] = CopyColor(source[colorField]) end
    end
    if source.top == "dress" then result.outfit = "dress" end
    return result
end

local CharacterDrawing = require("IdolCompany.CharacterDrawing")

local function ToSaveData(state)
    local result = {}
    for key, value in pairs(state) do
        if key ~= "name" then result[key] = CopyTable(value) end
    end
    result.name = state.name
    return result
end

local function WriteData(data)
    local file = File(SAVE_PATH, FILE_WRITE)
    if not file:IsOpen() then
        print("[CHARACTER] 无法打开角色存档写入。")
        return false
    end
    file:WriteString(cjson.encode(data))
    file:Close()
    return true
end

local function ReadData()
    if not fileSystem:FileExists(SAVE_PATH) then return nil end
    local file = File(SAVE_PATH, FILE_READ)
    if not file:IsOpen() then return nil end
    local text = file:ReadString()
    file:Close()
    local ok, data = pcall(cjson.decode, text)
    if not ok or type(data) ~= "table" then
        print("[CHARACTER] 角色存档无效，将使用默认形象。")
        return nil
    end
    return data
end

function CharacterEditor.New()
    local data = ReadData()
    local self = setmetatable({}, CharacterEditor)
    self.current = DefaultCharacter("晴夏")
    self.avatar = CopyTable(self.current)
    self.saved = {}
    self.categoryId = "skin"
    self.actionId = "idle"
    if data then
        for _, item in ipairs(data.saved or {}) do table.insert(self.saved, NormalizeCharacter(item)) end
        if data.current then self.current = NormalizeCharacter(data.current) end
        self.avatar = NormalizeCharacter(data.avatar or data.current)
    end
    if #self.saved == 0 then table.insert(self.saved, CopyTable(self.current)) end
    print("[CHARACTER] 方块形象编辑器已加载，存档数量 " .. #self.saved)
    return self
end

function CharacterEditor:GetCategories()
    return CATEGORIES
end

function CharacterEditor:GetPalette()
    return PALETTE
end

function CharacterEditor:GetActions()
    return ACTION_DEFINITIONS
end

function CharacterEditor:GetAction()
    return FindAction(self.actionId)
end

function CharacterEditor:SetAction(actionId)
    local action = FindAction(actionId)
    if action.id == self.actionId then return end
    self.actionId = action.id
    print("[CHARACTER] 动作已切换：" .. action.name)
end

function CharacterEditor:GetCurrent()
    return self.current
end

function CharacterEditor:GetSaved()
    return self.saved
end

function CharacterEditor:SetCategory(categoryId)
    self.categoryId = FindCategory(categoryId).id
end

function CharacterEditor:GetCategory()
    return self.categoryId
end

function CharacterEditor:SetGender(gender)
    if gender ~= "female" and gender ~= "male" or self.current.gender == gender then return end
    self.current.gender = gender
    NormalizeGenderOptions(self.current)
    print("[CHARACTER] 已切换为" .. (gender == "male" and "男偶像" or "女偶像") .. "形象。")
end

function CharacterEditor:SetOption(optionId)
    local category = FindCategory(self.categoryId)
    if not HasOption(category.id, optionId) then return end
    if category.id ~= "gender" and not IsOptionAvailable(category.id, optionId, self.current.gender) then return end
    self.current[category.id] = optionId
    if category.id == "gender" then
        NormalizeGenderOptions(self.current)
        print("[CHARACTER] 已切换为" .. (optionId == "male" and "男偶像" or "女偶像") .. "形象。")
    end
end

function CharacterEditor:SetColor(color)
    local field = COLOR_FIELDS[self.categoryId]
    if field then self.current[field] = CopyColor(color) end
end

function CharacterEditor:NewCharacter()
    self.current = DefaultCharacter("晴夏")
    self.categoryId = "skin"
end

function CharacterEditor.CreateRandomAppearance(name, gender, randomIndex)
    local appearance = DefaultCharacter(name or "随机练习生")
    local pick = randomIndex or math.random
    if gender == "female" or gender == "male" then
        appearance.gender = gender
    else
        appearance.gender = FindCategory("gender").options[pick(2)].id
    end
    for _, category in ipairs(CATEGORIES) do
        if category.id ~= "gender" then
            local available = {}
            for _, option in ipairs(category.options) do
                if not option.gender or option.gender == appearance.gender then
                    table.insert(available, option)
                end
            end
            local option = available[pick(#available)]
            if option then appearance[category.id] = option.id end
        end
    end
    NormalizeGenderOptions(appearance)
    for _, colorField in ipairs(RANDOM_COLOR_FIELDS) do
        local paletteItem = PALETTE[pick(#PALETTE)]
        if paletteItem then appearance[colorField] = CopyColor(paletteItem.color) end
    end
    return appearance
end

function CharacterEditor.DrawCharacter(ctx, appearance, x, baseY, scale, actionId, elapsed, liftAmount, pose, visual)
    local config = appearance or DefaultCharacter("随机练习生")
    pose = BuildPose(actionId or "idle", elapsed or 0, scale, pose)
    local skinColor = FindOption("skin", config.skin).color
    CharacterDrawing.DrawCharacter(ctx, config, x, baseY, scale, pose, skinColor, elapsed, liftAmount, visual)
    return pose
end

function CharacterEditor.DrawAvatar(ctx, appearance, centerX, centerY, diameter, maskColor, maskPadding)
    local config = NormalizeCharacter(appearance)
    local scale = diameter / 215
    local skinColor = FindOption("skin", config.skin).color
    local pose = BuildPose("idle", 0, scale)
    CharacterDrawing.DrawAvatar(ctx, config, centerX, centerY, diameter, maskColor, maskPadding, skinColor, pose)
end

function CharacterEditor:GetAvatar()
    return self.avatar
end

function CharacterEditor:SetCurrentAsAvatar()
    self.avatar = NormalizeCharacter(self.current)
    local ok = WriteData({
        version = 4,
        current = ToSaveData(self.current),
        avatar = ToSaveData(self.avatar),
        saved = self.saved,
    })
    print("[CHARACTER] " .. (ok and "排行榜头像已更新。" or "排行榜头像保存失败。"))
    return ok
end

function CharacterEditor.CreateDefaultAppearance(name)
    return DefaultCharacter(name or "")
end

function CharacterEditor.NormalizeAppearance(appearance)
    return NormalizeCharacter(appearance)
end

function CharacterEditor:GetCurrentCopy()
    return ToSaveData(self.current)
end

function CharacterEditor:SetCurrent(appearance)
    self.current = NormalizeCharacter(appearance)
end

function CharacterEditor:SetCurrentName(name)
    self.current.name = tostring(name or "")
end

function CharacterEditor:ApplyPlayerAppearance(appearance)
    self.current = NormalizeCharacter(appearance)
    self.avatar = NormalizeCharacter(appearance)
end

function CharacterEditor:SavePlayerAppearance()
    self.avatar = NormalizeCharacter(self.current)
    return WriteData({
        version = 4,
        current = ToSaveData(self.current),
        avatar = ToSaveData(self.avatar),
        saved = self.saved,
    })
end

function CharacterEditor:Randomize()
    self.current = CharacterEditor.CreateRandomAppearance(self.current.name, self.current.gender)
end

function CharacterEditor:SaveCurrent(name)
    local finalName = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if finalName == "" then finalName = "新形象" end
    self.current.name = finalName
    local savedCopy = CopyTable(ToSaveData(self.current))
    local replaced = false
    for index, item in ipairs(self.saved) do
        if item.name == finalName then self.saved[index] = savedCopy replaced = true break end
    end
    if not replaced then table.insert(self.saved, 1, savedCopy) end
    local ok = WriteData({ version = 4, current = ToSaveData(self.current), avatar = ToSaveData(self.avatar), saved = self.saved })
    print("[CHARACTER] " .. (ok and "已保存方块形象：" or "保存失败：") .. finalName)
    return ok
end

function CharacterEditor:LoadSaved(index)
    if not self.saved[index] then return false end
    self.current = NormalizeCharacter(self.saved[index])
    return true
end

function CharacterEditor:DeleteSaved(index)
    if #self.saved <= 1 or not self.saved[index] then return false end
    table.remove(self.saved, index)
    return WriteData({ version = 4, current = ToSaveData(self.current), avatar = ToSaveData(self.avatar), saved = self.saved })
end

---@param isOnboarding boolean|nil 捏脸流程模式（粉白底 + 预览区占 41%）
---@param showName boolean|nil 是否在形象上方显示名字（默认 true；编辑成员外形时传 false，顶部已展示名字）
function CharacterEditor:Draw(ctx, fontId, width, height, elapsed, isOnboarding, showName)
    local backgroundColor = isOnboarding and { 248, 244, 248, 255 } or { 184, 184, 184, 255 }
    CharacterDrawing.FillRect(ctx, 0, 0, width, height, backgroundColor)

    local previewTop = height * 0.145
    local previewBottom = height * (isOnboarding and 0.41 or 0.50)
    CharacterDrawing.FillRect(ctx, width * 0.08, previewTop, width * 0.84, previewBottom - previewTop, backgroundColor)

    local previewScale = math.min(width / 430, height / 780)
    local action = self:GetAction()
    local pose = BuildPose(action.id, elapsed, previewScale * 0.92)
    CharacterDrawing.DrawBlockBody(ctx, self.current, width * 0.5, previewBottom - 22, previewScale * 0.92,
        FindOption("skin", self.current.skin).color, pose)
    if showName ~= false then
        CharacterDrawing.Text(ctx, fontId, width * 0.5, previewTop + 22, 12,
            NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, COLORS.text, self.current.name)
    end
    if not isOnboarding then
        CharacterDrawing.Text(ctx, fontId, width * 0.5, previewBottom - 10, 10,
            NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, COLORS.muted,
            "当前动作 · " .. action.name .. " · " .. action.caption)
    end
end

-- 编辑成员外形：更换各部位的收费价格（客户端展示费用与服务端扣费共用同一张表）
-- 价格以「万」为量级起步
local APPEARANCE_EDIT_PRICES = {
    top = 10000,     -- 上衣 1万
    bottom = 10000,  -- 下装 1万
    outfit = 30000,  -- 服装套装 3万
    hat = 10000,     -- 帽子 1万
    accessory = 10000,-- 饰品 1万
}

--- 换装价格表（只读，服务端扣费以此为权威，不信任客户端金额）
function CharacterEditor.GetAppearanceEditPrices()
    return APPEARANCE_EDIT_PRICES
end

return CharacterEditor
