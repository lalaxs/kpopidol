--[[
  _room_lift_smoke.lua — 房间挂机上抬的前置检测逻辑冒烟测试
  验证 main 层「有进行中任务 → 上抬底部操作卡」所需的检测数据：
  练习/上课任务、休息日程、录音/MV 进行中。
]]

function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local gatewayMod = require("IdolCompany.Net.CompanyCommandGateway")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local gw = gatewayMod.New(sim)
        local function exec(cmd, payload)
            local okCmd, msg, result = gw:Execute(cmd, payload or {})
            assert(okCmd, cmd .. " failed: " .. tostring(msg))
            return result
        end

        -- 1) 空闲时：练习室/教学室无进行中任务
        assert(sim:GetActiveRoomSchedule("practice_1") == nil, "practice idle")
        assert(sim:GetActiveRoomSchedule("classroom") == nil, "classroom idle")
        local function anyRestRunning()
            for _, schedule in ipairs(sim.state.schedules or {}) do
                if schedule.kind == "rest" and (tonumber(schedule.endsAt) or 0) > (sim.state.now or 0) then
                    return true
                end
            end
            return false
        end
        assert(not anyRestRunning(), "no rest running initially")
        local function anyStudioTask()
            for _, song in pairs(sim.state.songs or {}) do
                if song.state == "recording" or song.mvState == "shooting" then
                    return true
                end
            end
            return false
        end
        assert(not anyStudioTask(), "no studio task initially")

        -- 2) 安排成员进入练习室并开始训练 → 练习室任务出现
        local idolIds = {}
        for _, idol in pairs(sim.state.idols) do
            table.insert(idolIds, idol.id)
            if #idolIds >= 3 then break end
        end
        assert(#idolIds >= 3, "need 3 members")
        exec("PlaceMembersInRoom", { roomId = "practice_1", idolIds = idolIds })
        exec("StartPractice", { roomId = "practice_1", target = "vocal", intensity = "normal", hours = 1 })
        local schedule = sim:GetActiveRoomSchedule("practice_1")
        assert(schedule ~= nil, "practice task detected after StartPractice")
        assert(schedule.kind == "practice" and schedule.endsAt > sim.state.now, "practice schedule active")

        -- 3) 休息：取消练习后安排休息 → 休息日程进行中（休息室挂机检测）
        exec("CancelSchedule", { scheduleId = schedule.id })
        assert(sim:GetActiveRoomSchedule("practice_1") == nil, "practice idle after cancel")
        exec("StartRest", { hours = 1 })
        assert(anyRestRunning(), "rest running after StartRest")

        -- 4) 制作室：debug seed 曲目已录（library_idle），直接拍摄 MV → 制作室任务出现
        local songId = nil
        for _, song in pairs(sim.state.songs) do
            if song.state == "library_idle" and not (song.hasMv == true or song.mvState == "ready") then
                songId = song.id break
            end
        end
        assert(songId, "has song for MV")
        exec("StartMusicVideo", { songId = songId })
        assert(anyStudioTask(), "studio mv detected")

        print("[ROOM_LIFT_SMOKE] all assertions passed")
        engine:Exit()
    end)
    if not ok then
        print("[ROOM_LIFT_SMOKE] FAILED: " .. tostring(err))
        error(err)
    end
end
