function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local LocalCompanySession = require("IdolCompany.Session.LocalCompanySession")
        local Protocol = require("IdolCompany.Net.CompanyProtocol")

        local savedState = nil
        local profileStore = {
            LoadGameSave = function() return savedState, savedState and nil or "not_found" end,
            SaveGameSave = function(state)
                savedState = state
                return true
            end,
        }

        local sim = SimulationFacade.New()
        local session = LocalCompanySession.New(sim, profileStore, {})
        assert(session:GetSource() == "local", "local source")
        assert(not session:IsOnline(), "local session must not be online")
        assert(session:CanExecute("DebugEnsureGroup"), "local debug command allowed")
        assert(session:CanExecute("CreateGroup"), "local business command allowed")
        assert(not session:CanExecute("CreateTeam"), "unknown command rejected")

        local loaded = session:LoadOrBootstrap()
        assert(not loaded, "missing save creates seed")
        assert(sim.state.flags.debugSeed == true, "debug seed created")

        local grouped, groupMessage = session:Execute("DebugEnsureGroup", {})
        assert(grouped, "local debug group: " .. tostring(groupMessage))
        assert(#sim:GetGroups() >= 1, "group created")

        local _, changed = session:Update(1.0)
        assert(type(changed) == "boolean", "update result")
        local saved, saveMessage = session:Save(true)
        assert(saved, "session save: " .. tostring(saveMessage))
        assert(type(savedState) == "table" and savedState.version == 2, "state saved")

        local reloaded = SimulationFacade.New()
        local reloadSession = LocalCompanySession.New(reloaded, profileStore, {})
        local restored, restoreMessage = reloadSession:LoadOrBootstrap()
        assert(restored, "session load: " .. tostring(restoreMessage))
        assert(#reloaded:GetGroups() >= 1, "group restored")
        assert(not Protocol.IsRemoteCommandAllowed("DebugEnsureGroup"), "online debug rejected")

        print("[COMPANY SESSION SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[COMPANY SESSION SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
