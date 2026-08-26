local CompanyServer = require("IdolCompany.Net.CompanyServer")

function Start()
    if not IsServerMode() then
        print("[PERSISTENT SERVER] persistent_server_main.lua 只能在服务端模式运行。")
        return
    end
    CompanyServer.Start()
end

function Stop()
    CompanyServer.Stop()
end
