function Start()
    local ok, err = pcall(function()
        local Time = require("IdolCompany.Core.Time")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        assert(Time.DayKey(1755260000.75) ~= nil, "DayKey float")
        assert(Time.WeekKey(1755260000.25) ~= nil, "WeekKey float")
        assert(Time.FormatClock(1755260000.9) ~= nil, "FormatClock float")
        assert(Time.AsUnix(12.9) == 12, "AsUnix floor")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        -- simulate server frame ticks
        for i = 1, 120 do
            sim:Tick(1/60)
        end
        assert(type(sim.state.now) == "number", "now number")
        assert(sim.state.now == math.floor(sim.state.now), "now integer")
        print("[FLOAT TICK SMOKE] ALL PASSED now=" .. tostring(sim.state.now))
    end)
    if not ok then
        print("[FLOAT TICK SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
