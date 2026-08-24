local PlayerProfile = {}

local PROFILE_PATH = "player_profile.json"
local DRAFT_PATH = "player_onboarding_draft.json"
local GAME_SAVE_PATH = "idol_lab_save_v2.json"
local AUDIO_PATH = "player_audio.json"
local PROFILE_VERSION = 2
local DRAFT_VERSION = 1
local GAME_SAVE_VERSION = 3
local STATE_VERSION = 3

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
    local file = File(path, FILE_WRITE)
    if not file:IsOpen() then
        print("[PROFILE] 无法打开存档写入：" .. path)
        return false
    end
    file:WriteString(text)
    file:Close()
    brokenReadPaths_[path] = nil
    return true
end

function PlayerProfile.Load()
    local data, errorCode = ReadJson(PROFILE_PATH)
    if not data then return nil, errorCode end
    if data.version ~= PROFILE_VERSION or data.onboardingCompleted ~= true then
        return nil, "incomplete"
    end
    if type(data.manager) ~= "table" or type(data.company) ~= "table" then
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

local function CountRecords(raw)
    if type(raw) ~= "table" then return 0 end
    if raw[1] ~= nil then return #raw end
    local count = 0
    for _ in pairs(raw) do count = count + 1 end
    return count
end

function PlayerProfile.LoadGameSave()
    local data, errorCode = ReadJson(GAME_SAVE_PATH)
    if not data then return nil, errorCode end
    if data.version ~= GAME_SAVE_VERSION or type(data.simulation) ~= "table" then
        return nil, "invalid_game_save"
    end
    -- 版本检查：不匹配即清除重建（上线前不做存档迁移，保持逻辑简单）
    if data.simulation.version ~= STATE_VERSION then
        return nil, "obsolete_state_version"
    end
    print(string.format("[SAVE] 读取本地经营档 groups=%d idols=%d",
        CountRecords(data.simulation.groups), CountRecords(data.simulation.idols)))
    return data.simulation, nil
end

function PlayerProfile.SaveGameSave(simulationData)
    local incomingGroups = CountRecords(simulationData and simulationData.groups)
    local existing = ReadJson(GAME_SAVE_PATH)
    if type(existing) == "table" and type(existing.simulation) == "table" then
        local existingGroups = CountRecords(existing.simulation.groups)
        if incomingGroups == 0 and existingGroups > 0 then
            print(string.format("[SAVE] 拒绝用空组合覆盖本地档 existing=%d incoming=0", existingGroups))
            return false
        end
    end
    local ok = WriteJson(GAME_SAVE_PATH, {
        version = GAME_SAVE_VERSION,
        schemaVersion = STATE_VERSION,
        savedAt = os.time(),
        simulation = CopyValue(simulationData),
    })
    if ok then
        print(string.format("[SAVE] 本地经营档落盘成功 groups=%d", incomingGroups))
    end
    return ok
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

-- 清除全部本地存档（玩家资料 + 经营进度 + 草稿），用于「清除存档并重新开始」。
function PlayerProfile.ClearSave()
    local removed = 0
    for _, path in ipairs({ PROFILE_PATH, DRAFT_PATH, GAME_SAVE_PATH }) do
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
    if not music or music < 0 or music > 1 then music = 1 end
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
