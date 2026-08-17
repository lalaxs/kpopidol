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

function RemoteCommandGateway:Execute(command, ...)
    local args = { ... }
    local submitted, message = self.session:Execute(command, function(ok, responseMessage, response)
        if self.onCompleted then self.onCompleted(ok, responseMessage, response) end
    end, table.unpack(args))
    -- 提交成功返回 true：UI 可先关闭向导；权威结果随后以快照刷新
    if not submitted then return false, message end
    return true, message
end

function RemoteCommandGateway:CanExecute(command)
    return CompanyProtocol.IsRemoteCommandAllowed(command)
end

function RemoteCommandGateway:GetSource()
    return self.source
end

return RemoteCommandGateway
