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
        -- 应用层回调契约（Shared.SubmitCommand）：第三参为命令结果本体。
        -- 服务端响应是信封 { ok, requestId, message, revision, result }，这里统一解包 result，
        -- 否则 UI 按 result.tag 等字段取值会拿到 nil（如发现词条飘字退化为「未知词条」）。
        local result = type(response) == "table" and response.result or nil
        if extraCallback then extraCallback(ok, responseMessage, result) end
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
