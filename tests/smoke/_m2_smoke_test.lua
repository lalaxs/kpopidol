-- Headless smoke: M2 最短闭环
function Start()
    local okRun, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")

        local function assertTrue(cond, msg)
            if not cond then
                error(msg or "assert failed")
            end
        end

        local sim = SimulationFacade.New()
        local ok, msg = sim:BootstrapNewGame({ debugSeed = true })
        assertTrue(ok, msg)
        assertTrue(sim.state.flags.debugSeed, "debugSeed")
        assertTrue(#sim:GetIdols() >= 6, "idols")
        assertTrue(#sim:GetIdleSongs() >= 1, "songs")

        ok, msg = sim:DebugEnsureGroup({})
        assertTrue(ok, "group: " .. tostring(msg))
        local groups = sim:GetGroups()
        assertTrue(#groups == 1, "one group")
        -- 节目参与门槛（minGroupFans）测试豁免：本用例测报名/结算闭环，不测门槛
        groups[1].dedicatedFans = 100000

        local song = sim:GetIdleSongs()[1]
        ok, msg = sim:CreateReleasePlan({
            groupId = groups[1].id,
            type = "single",
            title = song.title,
            windowDays = 1,
            titleSongId = song.id,
            bsideSongIds = {},
        })
        assertTrue(ok, "release: " .. tostring(msg))
        local release = sim:GetActiveRelease(groups[1].id)
        assertTrue(release and release.state == "preparing", "preparing")
        assertTrue(sim.state.songs[song.id].state == "locked_in_release", "locked")

        ok, msg = sim:PublishRelease({ releaseId = release.id })
        assertTrue(not ok, "should block publish before checklist is ready")

        ok, msg = sim:DebugAddPrep({ amount = 100 })
        assertTrue(ok, "prep: " .. tostring(msg))
        assertTrue((release.prep.vocal or 0) >= 100 and (release.prep.dance or 0) >= 100, "prep 100")
        assertTrue(sim.state.songs[song.id].hasMv == true, "title mv ready")

        ok, msg = sim:PublishRelease({ releaseId = release.id })
        assertTrue(ok, "publish: " .. tostring(msg))
        assertTrue(release.state == "published", "published")
        assertTrue(release.promo and #release.promo.shows > 0, "shows")

        local booked = false
        for _, show in ipairs(release.promo.shows) do
            if show.status == "open" and show.category == "music_show" then
                ok, msg = sim:BookShow({ releaseId = release.id, showId = show.id })
                assertTrue(ok, "book: " .. tostring(msg))
                booked = true
                local remain = show.startAt - sim.state.now + 5
                sim.state.debugSpeed = 1
                sim.state.lastTickAt = sim.state.now
                sim.state.now = show.startAt + 10
                sim:_Advance(math.max(60, remain))
                sim.state.lastTickAt = sim.state.now
                assertTrue(show.status == "done", "settled status=" .. tostring(show.status))
                assertTrue(show.result and show.result.score, "result")
                break
            end
        end
        -- 若窗内没有打歌（短窗可能跨不到目标星期），用任意 open 节目
        if not booked then
            for _, show in ipairs(release.promo.shows) do
                if show.status == "open" then
                    ok, msg = sim:BookShow({ releaseId = release.id, showId = show.id })
                    assertTrue(ok, "book any: " .. tostring(msg))
                    booked = true
                    local remain = show.startAt - sim.state.now + 5
                    sim.state.now = show.startAt + 10
                    sim:_Advance(math.max(60, remain))
                    sim.state.lastTickAt = sim.state.now
                    assertTrue(show.status == "done", "settled any status=" .. tostring(show.status))
                    break
                end
            end
        end
        assertTrue(booked, "booked a show")

        local salesBefore = release.promo.sales.units
        sim.state.now = sim.state.now + 3600
        sim:_Advance(3600)
        sim.state.lastTickAt = sim.state.now
        assertTrue(release.promo.sales.units > salesBefore, "sales grew")

        ok, msg = sim:EndPromoWindow({ releaseId = release.id })
        assertTrue(ok, "end: " .. tostring(msg))
        assertTrue(release.state == "ended", "ended")
        assertTrue(release.summary ~= nil, "summary")
        assertTrue(sim.state.songs[song.id].state == "locked_in_release", "still locked")

        local song2 = nil
        for _, s in ipairs(sim:GetIdleSongs()) do
            song2 = s
            break
        end
        assertTrue(song2 ~= nil, "second song")
        ok, msg = sim:CreateReleasePlan({
            groupId = groups[1].id,
            type = "single",
            title = song2.title,
            windowDays = 1,
            titleSongId = song2.id,
            bsideSongIds = {},
        })
        assertTrue(ok, "release2: " .. tostring(msg))
        local release2 = sim:GetActiveRelease(groups[1].id)
        ok, msg = sim:CancelReleasePlan({ releaseId = release2.id })
        assertTrue(ok, "cancel: " .. tostring(msg))
        assertTrue(sim.state.songs[song2.id].state == "library_idle", "unlocked")

        print("[M2 SMOKE] ALL PASSED")
    end)
    if not okRun then
        print("[M2 SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, "[M2 SMOKE] " .. tostring(err))
    end
    engine:Exit()
end
