-- 验证 CompanyServer 与协议模块可加载（服务端入口 require 链）
function Start()
    local ok, err = pcall(function()
        local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")
        assert(CompanyProtocol.EVENTS.STATE_SNAPSHOT_CHUNK, "STATE_SNAPSHOT_CHUNK 事件应已注册")
        assert(CompanyProtocol.EVENTS.STATE_SNAPSHOT_CHUNK == "IdolCompanyStateSnapshotChunk", "chunk 事件名错误")
        local found = false
        for _, name in ipairs(CompanyProtocol.CLIENT_EVENTS) do
            if name == CompanyProtocol.EVENTS.STATE_SNAPSHOT_CHUNK then found = true break end
        end
        assert(found, "STATE_SNAPSHOT_CHUNK 应在 CLIENT_EVENTS 中")
        print("[V] CompanyProtocol: STATE_SNAPSHOT_CHUNK 已注册进 CLIENT_EVENTS")

        local CompanyServer = require("IdolCompany.Net.CompanyServer")
        assert(type(CompanyServer.Start) == "function", "CompanyServer.Start 应存在")
        print("[V] CompanyServer 模块加载成功")
        print("[V] ALL PASSED")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
