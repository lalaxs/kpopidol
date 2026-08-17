local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")

local CompanyCommandGateway = {}
CompanyCommandGateway.__index = CompanyCommandGateway

function CompanyCommandGateway.New(simulation)
    local self = setmetatable({}, CompanyCommandGateway)
    self.simulation = simulation
    self.source = "local"
    return self
end

function CompanyCommandGateway:Execute(command, ...)
    if not CompanyProtocol.IsLocalCommandAllowed(command) then
        return false, "未注册的本地经营命令：" .. tostring(command)
    end
    local definition = CompanyProtocol.GetCommandDefinition(command)
    local method = definition and self.simulation[definition.method]
    if type(method) ~= "function" then
        return false, "经营命令未实现：" .. tostring(command)
    end

    local args = { ... }
    if #args == 0 then
        local ok, payloadOrMessage = CompanyProtocol.NormalizeLocalCommand(command, {})
        if not ok then return false, payloadOrMessage end
        return method(self.simulation, payloadOrMessage)
    end
    if #args == 1 and type(args[1]) == "table" then
        local ok, payloadOrMessage = CompanyProtocol.NormalizeLocalCommand(command, args[1])
        if not ok then return false, payloadOrMessage end
        return method(self.simulation, payloadOrMessage)
    end

    -- 仅保留旧工具脚本的位置参数直通；UI 与远程路径只接受表驱动 payload。
    return method(self.simulation, ...)
end

function CompanyCommandGateway:CanExecute(command)
    return CompanyProtocol.IsLocalCommandAllowed(command)
end

function CompanyCommandGateway:GetSource()
    return self.source
end

function CompanyCommandGateway:GetCommands()
    return CompanyProtocol.GetCommands("local")
end

return CompanyCommandGateway
