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
        for i = 1, 120 do
            sim:Tick(1 / 60)
        end
        assert(type(sim.state.now) == "number", "now number")
        assert(sim.state.now == math.floor(sim.state.now), "now integer")

        local beforeNow = sim.state.now
        local beforeLast = sim.state.lastTickAt
        assert(sim:Tick(0.25) == false, "quarter tick 1")
        assert(sim:Tick(0.25) == false, "quarter tick 2")
        assert(sim:Tick(0.25) == false, "quarter tick 3")
        assert(sim:Tick(0.25) == true, "quarter tick 4")
        assert(sim.state.now == beforeNow + 1, "fractional second accumulation")
        assert(sim.state.lastTickAt == beforeLast + 1, "fractional lastTickAt")
        assert(sim.state._tickFrac >= 0 and sim.state._tickFrac < 1, "fractional remainder")

        sim.state.debugSpeed = 2
        local speedBefore = sim.state.now
        assert(sim:Tick(0.5) == true, "speed tick")
        assert(sim.state.now == speedBefore + 1, "speed affects whole seconds")

        local advanced = 0
        local originalAdvance = sim._Advance
        sim._Advance = function(self, dt)
            advanced = advanced + dt
            return originalAdvance(self, dt)
        end
        local capBefore = sim.state.now
        sim.state.debugSpeed = 1
        sim.state.lastTickAt = capBefore
        assert(sim:Tick(Time.OFFLINE_CAP + 3600) == true, "offline cap tick")
        assert(sim.state.now >= capBefore + Time.OFFLINE_CAP, "clock advances under cap")
        assert(sim.state.lastTickAt == sim.state.now, "lastTickAt follows clock")
        assert(advanced == Time.OFFLINE_CAP, "offline domain cap")
        sim._Advance = originalAdvance

        print("[FLOAT TICK SMOKE] ALL PASSED now=" .. tostring(sim.state.now))
    end)
    if not ok then
        print("[FLOAT TICK SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
