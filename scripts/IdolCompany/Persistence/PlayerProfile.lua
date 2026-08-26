local PlayerProfile = {}

local PROFILE_PATH = "player_profile.json"
local DRAFT_PATH = "player_onboarding_draft.json"
local AUDIO_PATH = "player_audio.json"
local PROFILE_VERSION = 2
local DRAFT_VERSION = 1

local MANAGER_SURNAMES = {
    "白", "林", "沈", "苏", "顾", "江", "叶", "夏", "许", "周",
    "陆", "程", "唐", "宋", "乔", "温", "洛", "简", "安", "黎",
}

local MANAGER_GIVEN_NAMES = {
    "禾", "澈", "宁", "岚", "夏", "晴", "星", "月", "羽", "音",
    "晓", "然", "可", "言", "念", "初", "沐", "遥", "清", "悦",
    "星野", "予安", "晴川", "知夏", "若溪", "向晚", "云舒", "景澄",
    "安歌", "乐言", "清和", "南星", "映雪", "时雨", "望舒", "朝颜",
}

local COMPANY_PREFIXES = {
    "星河", "晴空", "月桂", "云端", "流光", "绮梦", "青柠", "琥珀",
    "极光", "微光", "春日", "银河", "晨曦", "晚风", "海盐", "花火",
}

local COMPANY_CORES = {
    "方块", "新星", "回声", "旋律", "舞台", "星火", "光年", "梦想",
    "音浪", "霓虹", "云雀", "萤火",
}

local COMPANY_SUFFIXES = {
    "娱乐", "文化", "艺能", "工作室",
}

local function CopyValue(source)
    if type(source) ~= "table" then return source end
    local result = {}
    for key, value in pairs(source) do result[key] = CopyValue(value) end
    return result
end

local function Trim(value)
    return tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function Utf8Length(value)
    local ok, length = pcall(utf8.len, value)
    return ok and length or nil
end

-- 打开失败后短暂冷却：文件系统状态不一致时（如清除存档后 FileExists 残留缓存、文件被删除后立即重建），
-- 反复 File() 打开会刷引擎 "Could not open file" 错误，冷却期内直接按未找到处理，避免刷屏。
local brokenReadPaths_ = {}

local function ReadJson(path)
    if brokenReadPaths_[path] and brokenReadPaths_[path] > os.time() then
        return nil, "not_found"
    end
    if not fileSystem:FileExists(path) then return nil, "not_found" end
    local file = File(path, FILE_READ)
    if not file:IsOpen() then
        brokenReadPaths_[path] = os.time() + 5
        return nil, "open_failed"
    end
    local text = file:ReadString()
    file:Close()
    local ok, data = pcall(cjson.decode, text)
    if not ok or type(data) ~= "table" then return nil, "invalid_json" end
    return data, nil
end

local function WriteJson(path, data)
    local ok, text = pcall(cjson.encode, data)
    if not ok then
        print("[PROFILE] JSON 编码失败：" .. tostring(text))
        return false
    end
    -- 原子写入：先写临时文件，再替换正式文件，避免写入中途崩溃留下截断 JSON。
    -- 优先尝试直接重命名（POSIX 语义下目标存在时原子覆盖）；失败则删旧档后重试（Windows 语义）。
    -- 兜底直接写正式文件，保证极端情况下存档仍能写入。
    local tmpPath = path .. ".tmp"
    local function WriteDirect(targetPath)
        local file = File(targetPath, FILE_WRITE)
        if not file:IsOpen() then return false end
        file:WriteString(text)
        file:Close()
        return true
    end
    if not WriteDirect(tmpPath) then
        print("[PROFILE] 无法打开存档写入：" .. tmpPath)
        return false
    end
    if not fileSystem:Rename(tmpPath, path) then
        if fileSystem:FileExists(path) then
            fileSystem:Delete(path)
        end
        if not fileSystem:Rename(tmpPath, path) then
            if WriteDirect(path) then
                print("[PROFILE] 临时文件替换失败，已回退直接写入：" .. path)
            else
                print("[PROFILE] 存档写入失败：" .. path)
                return false
            end
        end
    end
    brokenReadPaths_[path] = nil
    return true
end

function PlayerProfile.Load()
    local data, errorCode = ReadJson(PROFILE_PATH)
    if not data then return nil, errorCode end
    if data.version ~= PROFILE_VERSION or data.onboardingCompleted ~= true then
        return nil, "incomplete"
    end
    -- 轻量字段级校验：损坏/缺字段的档案按「档案损坏」处理，由调用方区分提示
    if type(data.manager) ~= "table" or type(data.company) ~= "table" then
        return nil, "invalid_profile"
    end
    if type(data.manager.name) ~= "string" or type(data.manager.appearance) ~= "table"
        or type(data.company.name) ~= "string" then
        return nil, "invalid_profile"
    end
    return data, nil
end

function PlayerProfile.Save(profile)
    local data = CopyValue(profile)
    data.version = PROFILE_VERSION
    data.onboardingCompleted = true
    return WriteJson(PROFILE_PATH, data)
end

function PlayerProfile.LoadDraft()
    local data, errorCode = ReadJson(DRAFT_PATH)
    if not data then return nil, errorCode end
    if data.version ~= DRAFT_VERSION or type(data.appearance) ~= "table" then
        return nil, "invalid_draft"
    end
    return data, nil
end

function PlayerProfile.SaveDraft(draft)
    local data = CopyValue(draft)
    data.version = DRAFT_VERSION
    return WriteJson(DRAFT_PATH, data)
end

function PlayerProfile.DeleteDraft()
    if not fileSystem:FileExists(DRAFT_PATH) then return true end
    return fileSystem:Delete(DRAFT_PATH)
end

function PlayerProfile.CreateDraft(appearance)
    return {
        version = DRAFT_VERSION,
        state = "appearance",
        managerName = "",
        companyName = "LUMEN 方块娱乐",
        appearance = CopyValue(appearance),
    }
end

function PlayerProfile.GenerateManagerName()
    return MANAGER_SURNAMES[math.random(#MANAGER_SURNAMES)]
        .. MANAGER_GIVEN_NAMES[math.random(#MANAGER_GIVEN_NAMES)]
end

function PlayerProfile.GenerateCompanyName()
    return COMPANY_PREFIXES[math.random(#COMPANY_PREFIXES)]
        .. COMPANY_CORES[math.random(#COMPANY_CORES)]
        .. COMPANY_SUFFIXES[math.random(#COMPANY_SUFFIXES)]
end

-- 生成档标识：每个新档唯一，服务器据此识别「清除存档重新开始」并重置权威经营状态。
function PlayerProfile.GenerateProfileId()
    return string.format("%d-%04x%04x", os.time(), math.random(0, 0xffff), math.random(0, 0xffff))
end

function PlayerProfile.ValidateManagerName(value)
    local normalized = Trim(value)
    local length = Utf8Length(normalized)
    if normalized == "" then return false, "请输入经纪人姓名。", normalized end
    if not length then return false, "姓名包含无效字符。", normalized end
    if length > 12 then return false, "姓名最多 12 个字符。", normalized end
    if normalized:find("[%c]") then return false, "姓名不能包含换行或控制字符。", normalized end
    return true, "", normalized
end

function PlayerProfile.ValidateCompanyName(value)
    local normalized = Trim(value)
    local length = Utf8Length(normalized)
    if normalized == "" then return false, "请输入公司名称。", normalized end
    if not length then return false, "公司名称包含无效字符。", normalized end
    if length < 2 then return false, "公司名称至少需要 2 个字符。", normalized end
    if length > 16 then return false, "公司名称最多 16 个字符。", normalized end
    if normalized:find("[%c]") then return false, "公司名称不能包含换行或控制字符。", normalized end
    return true, "", normalized
end

function PlayerProfile.Copy(value)
    return CopyValue(value)
end

-- 清除全部本地存档（玩家资料 + 引导草稿），用于「清除存档并重新开始」。
-- 经营进度由服务器权威维护，清除本地档后新 profileId 会触发服务器重置经营状态。
function PlayerProfile.ClearSave()
    local removed = 0
    for _, path in ipairs({ PROFILE_PATH, DRAFT_PATH }) do
        if fileSystem:FileExists(path) then
            if fileSystem:Delete(path) then removed = removed + 1 end
        end
    end
    print(string.format("[PROFILE] 已清除本地存档 %d 个文件。", removed))
    return removed
end

local function NormalizeAudioSettings(value)
    local music = tonumber(value and value.music)
    local sfx = tonumber(value and value.sfx)
    -- 默认音乐音量 50%（BGM 相对轻柔，不打扰经营操作）；音效保持 100%
    if not music or music < 0 or music > 1 then music = 0.5 end
    if not sfx or sfx < 0 or sfx > 1 then sfx = 1 end
    return { music = music, sfx = sfx }
end

function PlayerProfile.LoadAudioSettings()
    local data = ReadJson(AUDIO_PATH)
    if not data then return NormalizeAudioSettings(nil) end
    return NormalizeAudioSettings(data)
end

function PlayerProfile.SaveAudioSettings(settings)
    return WriteJson(AUDIO_PATH, NormalizeAudioSettings(settings))
end

return PlayerProfile
