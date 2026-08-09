local CompanyProtocol = {}

CompanyProtocol.VERSION = 2
CompanyProtocol.SEASON_ID = "preseason_1"
CompanyProtocol.COMPETITION_POOL_COUNT = 16
CompanyProtocol.EVENTS = {
    CLIENT_READY = "IdolCompanyClientReady",
    COMMAND_REQUEST = "IdolCompanyCommandRequest",
    COMMAND_RESPONSE = "IdolCompanyCommandResponse",
    STATE_SNAPSHOT = "IdolCompanyStateSnapshot",
    LEADERBOARD_REQUEST = "IdolCompanyLeaderboardRequest",
    LEADERBOARD_RESPONSE = "IdolCompanyLeaderboardResponse",
}

CompanyProtocol.SERVER_EVENTS = {
    CompanyProtocol.EVENTS.CLIENT_READY,
    CompanyProtocol.EVENTS.COMMAND_REQUEST,
    CompanyProtocol.EVENTS.LEADERBOARD_REQUEST,
}

CompanyProtocol.CLIENT_EVENTS = {
    CompanyProtocol.EVENTS.COMMAND_RESPONSE,
    CompanyProtocol.EVENTS.STATE_SNAPSHOT,
    CompanyProtocol.EVENTS.LEADERBOARD_RESPONSE,
}

local COMMANDS = {
    RefreshCandidates = true,
    AuditionCandidate = true,
    ToggleFavoriteCandidate = true,
    SignCandidate = true,
    SetTeamConcept = true,
    CreateTeam = true,
    CycleRole = true,
    SetTeamBrand = true,
    StartProject = true,
    ReleaseProject = true,
    ReprintInventory = true,
    BoostReleasePromotion = true,
    BookStageExposure = true,
    StopReleaseOperations = true,
    UpgradeDepartment = true,
}

local ROLE_KEYS = { leader = true, vocal = true, dance = true, rap = true, center = true }
local DEPARTMENT_KEYS = { production = true, promotion = true, distribution = true }

local function BoundedString(value, maximum)
    local text = tostring(value or "")
    local length = utf8.len(text)
    if not length or length > maximum then return nil end
    return text
end

local function PositiveIndex(value)
    local number = tonumber(value)
    if not number or number % 1 ~= 0 or number < 1 or number > 1000 then return nil end
    return number
end

local function Budget(value)
    local number = tonumber(value)
    if not number or number % 1 ~= 0 or number < 0 or number > 1000000000 then return nil end
    return number
end

function CompanyProtocol.RegisterServerEvents()
    for _, eventName in ipairs(CompanyProtocol.SERVER_EVENTS) do
        network:RegisterRemoteEvent(eventName)
    end
end

function CompanyProtocol.RegisterClientEvents()
    for _, eventName in ipairs(CompanyProtocol.CLIENT_EVENTS) do
        network:RegisterRemoteEvent(eventName)
    end
end

function CompanyProtocol.IsCommandAllowed(command)
    return COMMANDS[command] == true
end

function CompanyProtocol.PackCommand(command, ...)
    local args = { ... }
    local params = {}
    if command == "AuditionCandidate" or command == "ToggleFavoriteCandidate" or command == "SignCandidate"
        or command == "ReprintInventory" or command == "BoostReleasePromotion"
        or command == "BookStageExposure" or command == "StopReleaseOperations" then
        params.index = args[1]
    elseif command == "SetTeamConcept" then
        params.conceptId = args[1]
    elseif command == "CycleRole" then
        params.roleKey = args[1]
    elseif command == "SetTeamBrand" then
        params.name = args[1]
        params.teamType = args[2]
        params.color = args[3]
        params.fandom = args[4]
        params.slogan = args[5]
    elseif command == "StartProject" then
        params.productionBudget = args[1]
        params.promotionBudget = args[2]
        params.conceptId = args[3]
        params.centerId = args[4]
        params.routeId = args[5]
    elseif command == "UpgradeDepartment" then
        params.departmentId = args[1]
    end
    return { version = CompanyProtocol.VERSION, command = command, params = params }
end

function CompanyProtocol.ValidateCommand(payload)
    if type(payload) ~= "table" or payload.version ~= CompanyProtocol.VERSION then
        return false, "命令协议版本不兼容。"
    end
    local command = payload.command
    if type(command) ~= "string" or not COMMANDS[command] then
        return false, "未注册的经营命令。"
    end
    local params = type(payload.params) == "table" and payload.params or {}
    if command == "AuditionCandidate" or command == "ToggleFavoriteCandidate" or command == "SignCandidate"
        or command == "ReprintInventory" or command == "BoostReleasePromotion"
        or command == "BookStageExposure" or command == "StopReleaseOperations" then
        local index = PositiveIndex(params.index)
        if not index then return false, "索引参数无效。" end
        return true, command, { index }
    elseif command == "SetTeamConcept" then
        local conceptId = BoundedString(params.conceptId, 32)
        if not conceptId then return false, "团体概念参数无效。" end
        return true, command, { conceptId }
    elseif command == "CycleRole" then
        local roleKey = BoundedString(params.roleKey, 16)
        if not roleKey or not ROLE_KEYS[roleKey] then return false, "团体职能参数无效。" end
        return true, command, { roleKey }
    elseif command == "SetTeamBrand" then
        local name = BoundedString(params.name, 20)
        local teamType = BoundedString(params.teamType, 20)
        local color = BoundedString(params.color, 20)
        local fandom = BoundedString(params.fandom, 20)
        local slogan = BoundedString(params.slogan, 40)
        if not name or not teamType or not color or not fandom or not slogan then
            return false, "团体品牌参数无效。"
        end
        return true, command, { name, teamType, color, fandom, slogan }
    elseif command == "StartProject" then
        local productionBudget = Budget(params.productionBudget)
        local promotionBudget = Budget(params.promotionBudget)
        local conceptId = BoundedString(params.conceptId, 32)
        local centerId = PositiveIndex(params.centerId)
        local routeId = BoundedString(params.routeId, 32)
        if not productionBudget or not promotionBudget or not conceptId or not centerId or not routeId then
            return false, "回归企划参数无效。"
        end
        return true, command, { productionBudget, promotionBudget, conceptId, centerId, routeId }
    elseif command == "UpgradeDepartment" then
        local departmentId = BoundedString(params.departmentId, 24)
        if not departmentId or not DEPARTMENT_KEYS[departmentId] then return false, "部门参数无效。" end
        return true, command, { departmentId }
    end
    return true, command, {}
end

function CompanyProtocol.SanitizeProfile(profile)
    local manager = type(profile) == "table" and profile.manager or nil
    local company = type(profile) == "table" and profile.company or nil
    local managerName = BoundedString(manager and manager.name, 12) or "经纪人"
    local companyName = BoundedString(company and company.name, 16) or "新星娱乐"
    local appearance = {}
    local allowedAppearance = {
        "gender", "skin", "bangs", "backHair", "eyes", "top", "bottom", "outfit", "hat", "accessory",
        "hairColor", "eyeColor", "topColor", "bottomColor", "outfitColor", "hatColor", "accessoryColor",
    }
    local sourceAppearance = manager and type(manager.appearance) == "table" and manager.appearance or {}
    for _, key in ipairs(allowedAppearance) do
        local value = BoundedString(sourceAppearance[key], 64)
        if value then appearance[key] = value end
    end
    appearance.name = managerName
    return {
        manager = { name = managerName, appearance = appearance },
        company = { name = companyName },
        onboardingCompleted = true,
    }
end

return CompanyProtocol
