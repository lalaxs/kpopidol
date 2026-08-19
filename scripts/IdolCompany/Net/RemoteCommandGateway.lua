local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")

local RemoteCommandGateway = {}
RemoteCommandGateway.__index = RemoteCommandGateway

function RemoteCommandGateway.New(session, onCompleted)
    local self = setmetatable({}, RemoteCommandGateway)
    self.session = session
    self.onCompleted = onCompleted
    self.source = "remote"
    return self
end

function RemoteCommandGateway:Execute(command, payload, extraCallback)
    local submitted, message = self.session:Execute(command, function(ok, responseMessage, response)
        if extraCallback then extraCallback(ok, responseMessage, response) end
        if self.onCompleted then self.onCompleted(ok, responseMessage, response) end
    end, payload or {})
    if not submitted then
        if extraCallback then extraCallback(false, message) end
        return false, message
    end
    return true, message
end

function RemoteCommandGateway:CanExecute(command)
    return CompanyProtocol.IsRemoteCommandAllowed(command)
end

function RemoteCommandGateway:GetSource()
    return self.source
end

return RemoteCommandGateway
