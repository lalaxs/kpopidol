local CompanyCommandGateway = {}
CompanyCommandGateway.__index = CompanyCommandGateway

local COMMANDS = {
    RefreshCandidates = "RefreshCandidates",
    AuditionCandidate = "AuditionCandidate",
    ToggleFavoriteCandidate = "ToggleFavoriteCandidate",
    SignCandidate = "SignCandidate",
    SetTeamConcept = "SetTeamConcept",
    CreateTeam = "CreateTeam",
    CycleRole = "CycleRole",
    SetTeamBrand = "SetTeamBrand",
    StartProject = "StartProject",
    ReleaseProject = "ReleaseProject",
    ReprintInventory = "ReprintInventory",
    BoostReleasePromotion = "BoostReleasePromotion",
    BookStageExposure = "BookStageExposure",
    StopReleaseOperations = "StopReleaseOperations",
    UpgradeDepartment = "UpgradeDepartment",
}

function CompanyCommandGateway.New(simulation)
    local self = setmetatable({}, CompanyCommandGateway)
    self.simulation = simulation
    self.source = "local"
    return self
end

function CompanyCommandGateway:Execute(command, ...)
    local methodName = COMMANDS[command]
    if not methodName then
        return false, "未注册的经营命令：" .. tostring(command)
    end
    local method = self.simulation[methodName]
    if type(method) ~= "function" then
        return false, "经营命令未实现：" .. tostring(command)
    end
    return method(self.simulation, ...)
end

function CompanyCommandGateway:GetSource()
    return self.source
end

function CompanyCommandGateway:GetCommands()
    local commands = {}
    for command in pairs(COMMANDS) do
        table.insert(commands, command)
    end
    table.sort(commands)
    return commands
end

return CompanyCommandGateway
