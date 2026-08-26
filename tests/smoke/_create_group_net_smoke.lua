function Start()
    local ok, err = pcall(function()
        local Protocol = require("IdolCompany.Net.CompanyProtocol")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Gateway = require("IdolCompany.Net.CompanyCommandGateway")

        assert(Protocol.IsRemoteCommandAllowed("CreateGroup"), "CreateGroup remote allowed")
        assert(Protocol.IsLocalCommandAllowed("DebugEnsureGroup"), "debug group local allowed")
        assert(not Protocol.IsRemoteCommandAllowed("BootstrapNewGame"), "bootstrap remote rejected")
        assert(not Protocol.IsRemoteCommandAllowed("SwitchStartMode"), "start mode remote rejected")
        assert(not Protocol.IsRemoteCommandAllowed("SetDebugSpeed"), "debug speed remote rejected")
        assert(not Protocol.IsRemoteCommandAllowed("DebugEnsureGroup"), "debug group remote rejected")
        assert(not Protocol.IsRemoteCommandAllowed("DebugAddPrep"), "debug prep remote rejected")
        assert(not Protocol.IsRemoteCommandAllowed("DebugAddSpeedUpItems"), "debug speed-up remote rejected")
        assert(not Protocol.IsRemoteCommandAllowed("CreateTeam"), "old CreateTeam rejected")

        local packed = Protocol.PackCommand("CreateGroup", {
            name = "  星火团  ",
            memberIds = { "idol_1", "idol_2" },
            groupStyle = "cool",
            roles = { idol_1 = "leader", idol_2 = "main_vocal" },
        })
        assert(packed.version == Protocol.VERSION, "pack version")
        assert(packed.command == "CreateGroup", "pack command")
        assert(type(packed.params) == "table", "pack params")
        assert(packed.params.name == "星火团", "name normalized before transport")

        local valid, cmd, args = Protocol.ValidateCommand(packed)
        assert(valid, "validate ok: " .. tostring(cmd))
        assert(cmd == "CreateGroup", "cmd")
        assert(type(args) == "table" and type(args[1]) == "table", "args payload table")
        assert(args[1].name == "星火团", "name remains normalized")
        assert(#args[1].memberIds == 2, "memberIds")

        local debugValid = Protocol.ValidateCommand({
            version = Protocol.VERSION,
            command = "SetDebugSpeed",
            params = { mul = 60 },
        })
        assert(not debugValid, "remote debug command must be rejected")

        local malformedValid = Protocol.ValidateCommand({
            version = Protocol.VERSION,
            command = "CreateGroup",
            params = { name = "", memberIds = {} },
        })
        assert(not malformedValid, "malformed group must be rejected")

        -- Domain create path
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local gw = Gateway.New(sim)
        local free = {}
        for _, idol in ipairs(sim:GetIdols()) do
            if not idol.groupId then table.insert(free, idol.id) end
        end
        assert(#free >= 2, "free idols")
        local okCmd, msg = gw:Execute("CreateGroup", {
            name = "协议联调团",
            memberIds = { free[1], free[2] },
            groupStyle = "pure",
            roles = { [free[1]] = "leader", [free[2]] = "main_vocal" },
        })
        assert(okCmd, "create via gateway: " .. tostring(msg))
        local groups = sim:GetGroups()
        assert(#groups >= 1, "group created")
        local found
        for _, g in ipairs(groups) do
            if g.name == "协议联调团" then found = g end
        end
        assert(found, "named group")
        assert(#found.memberIds == 2, "2 members")

        -- Server-style call: method(sim, payload)
        local free2 = {}
        for _, idol in ipairs(sim:GetIdols()) do
            if not idol.groupId then table.insert(free2, idol.id) end
        end
        if #free2 >= 1 then
            local ok2, msg2 = sim:CreateGroup({
                name = "第二团",
                memberIds = { free2[1] },
                groupStyle = "cute",
                roles = { [free2[1]] = "center" },
            })
            assert(ok2, "second group " .. tostring(msg2))
        end

        print("[CREATE GROUP NET SMOKE] ALL PASSED groups=" .. #sim:GetGroups())
    end)
    if not ok then
        print("[CREATE GROUP NET SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
