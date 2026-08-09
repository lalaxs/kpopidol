local RemoteCommandGateway = {}
RemoteCommandGateway.__index = RemoteCommandGateway

function RemoteCommandGateway.New(session, onCompleted)
    local self = setmetatable({}, RemoteCommandGateway)
    self.session = session
    self.onCompleted = onCompleted
    self.source = "remote"
    return self
end

function RemoteCommandGateway:Execute(command, ...)
    local args = { ... }
    local submitted, message = self.session:Execute(command, function(ok, responseMessage, response)
        if self.onCompleted then self.onCompleted(ok, responseMessage, response) end
    end, table.unpack(args))
    if not submitted then return false, message end
    return false, message
end

function RemoteCommandGateway:GetSource()
    return self.source
end

return RemoteCommandGateway
