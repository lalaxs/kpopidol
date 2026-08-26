--[[
  _room_upgrade_smoke.lua — 房间升级体系领域层冒烟测试
  覆盖：房间等级初始化 / 双门槛校验（公司等级+资金）/ 各房间升级效果 /
  办公室容量（组合/偶像/工位/队列）/ 时长解锁 / 录音缩短与并轨。
]]

function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local gatewayMod = require("IdolCompany.Net.CompanyCommandGateway")
        local RoomService = require("IdolCompany.Domain.RoomService")

        -- 1) 正式档房间初始化：全部 Lv.1，办公室容量基础值
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = false })
        local gw = gatewayMod.New(sim)
        local function exec(cmd, payload)
            local okCmd, msg, result = gw:Execute(cmd, payload or {})
            assert(okCmd, cmd .. " failed: " .. tostring(msg))
            return result
        end
        assert(sim:GetRoomInfo("office").level == 1, "office starts Lv.1")
        assert(sim:GetRoomInfo("practice").level == 1, "practice starts Lv.1")
        assert(sim:GetRoomInfo("studio").level == 1, "studio starts Lv.1")
        assert(sim:GetRoomInfo("lounge").level == 1, "lounge starts Lv.1")
        assert(sim:GetRoomInfo("classroom").level == 1, "classroom starts Lv.1")
        assert(RoomService.GetGroupCap(sim.state) == 2, "office Lv.1 group cap=2")
        assert(RoomService.GetIdolCap(sim.state) == 6, "office Lv.1 idol cap=6")
        assert(RoomService.GetStaffSlots(sim.state) == 3, "office Lv.1 staff slots=3")
        assert(RoomService.GetProduceSlots(sim.state) == 1, "office Lv.1 produce slots=1")
        assert(RoomService.GetRoomGainMul(sim.state, "practice") == 1.0, "practice Lv.1 gain=1.0")
        assert(RoomService.GetRoomCapacity(sim.state, "classroom") == 6, "classroom Lv.1 cap=6")

        -- 2) 办公室升级：公司等级不足（Lv.1 需公司 Lv.3）
        local fail1 = sim:UpgradeRoom({ roomId = "office" })
        assert(not fail1, "office upgrade blocked by company level: " .. tostring(fail1))

        -- 3) 休息室升级：提升公司等级到 Lv.2 后可升 Lv.1→2
        exec("DebugSetCompanyLevel", { level = 2, force = true })
        local fail2 = sim:UpgradeRoom({ roomId = "lounge" })
        assert(fail2, "lounge upgrade should succeed: " .. tostring(fail2))
        assert(sim:GetRoomInfo("lounge").level == 2, "lounge now Lv.2")
        assert(math.abs(RoomService.GetLoungeRecoverMul(sim.state) - 1.2) < 0.001, "lounge recover=1.2")
        assert(not RoomService.IsHourAllowed(sim.state, "lounge", 4), "lounge Lv.2 no 4h rest")
        assert(RoomService.IsHourAllowed(sim.state, "lounge", 2), "lounge Lv.2 allows 2h rest")

        -- 4) 资金不足：classroom 升级被资金门槛拦截
        sim.state.resources.cash = 1000
        local failMoney = sim:UpgradeRoom({ roomId = "classroom" })
        assert(not failMoney, "classroom upgrade blocked by cash: " .. tostring(failMoney))
        sim.state.resources.cash = 99999999

        -- 5) 练习室：Lv.1 不支持 6h；Lv.2（公司 Lv.4）解锁 6h 与 1.15 倍收益
        assert(not RoomService.IsHourAllowed(sim.state, "practice", 6), "practice Lv.1 no 6h")
        exec("DebugSetCompanyLevel", { level = 4, force = true })
        assert(sim:UpgradeRoom({ roomId = "practice" }), "practice upgrade to Lv.2")
        assert(sim:GetRoomInfo("practice").level == 2, "practice now Lv.2")
        assert(RoomService.IsHourAllowed(sim.state, "practice", 2), "practice Lv.2 allows 2h")
        assert(RoomService.IsHourAllowed(sim.state, "practice", 1), "practice Lv.2 allows 1h")
        assert(math.abs(RoomService.GetRoomGainMul(sim.state, "practice") - 1.15) < 0.001, "practice gain=1.15")

        -- 6) 教学室：升到 Lv.3 后班级容量 8
        exec("DebugSetCompanyLevel", { level = 8, force = true })
        assert(sim:UpgradeRoom({ roomId = "classroom" }), "classroom Lv.2")
        assert(sim:UpgradeRoom({ roomId = "classroom" }), "classroom Lv.3")
        assert(sim:GetRoomInfo("classroom").level == 3, "classroom now Lv.3")
        assert(RoomService.GetRoomCapacity(sim.state, "classroom") == 8, "classroom cap=8 at Lv.3")

        -- 7) 制作室：Lv.1 录音 4h / 1 轨；升到 Lv.3 后 3.2h / 2 轨
        assert(math.abs(RoomService.RecordHours(sim.state) - 2.0) < 0.001, "record 2h at studio Lv.1")
        assert(RoomService.RecordTracks(sim.state) == 1, "studio Lv.1 single track")
        exec("DebugSetCompanyLevel", { level = 10, force = true })
        assert(sim:UpgradeRoom({ roomId = "studio" }), "studio Lv.2")
        assert(sim:UpgradeRoom({ roomId = "studio" }), "studio Lv.3")
        assert(sim:GetRoomInfo("studio").level == 3, "studio now Lv.3")
        assert(math.abs(RoomService.RecordHours(sim.state) - 1.6) < 0.001, "record 1.6h at studio Lv.3")
        assert(RoomService.RecordTracks(sim.state) == 2, "studio Lv.3 2 tracks")
        assert(RoomService.MvSlots(sim.state) == 1, "studio Lv.3 1 mv slot")
        assert(math.abs(RoomService.MvHours(sim.state) - 2.4) < 0.001, "mv 2.4h at studio Lv.3")

        -- 8) 办公室升级到 Lv.2：组合上限 2→3、偶像上限 6→10、工位 1→2、队列 1→2
        exec("DebugSetCompanyLevel", { level = 3, force = true })
        assert(sim:UpgradeRoom({ roomId = "office" }), "office Lv.2")
        assert(sim:GetRoomInfo("office").level == 2, "office now Lv.2")
        assert(RoomService.GetGroupCap(sim.state) == 3, "office Lv.2 group cap=3")
        assert(RoomService.GetIdolCap(sim.state) == 10, "office Lv.2 idol cap=10")
        assert(RoomService.GetStaffSlots(sim.state) == 4, "office Lv.2 staff slots=4")
        assert(RoomService.GetProduceSlots(sim.state) == 2, "office Lv.2 produce slots=2")

        -- 9) 组合数量上限：debug seed（office Lv.3）组合上限 4，建 2 个组合不受限
        local sim2 = SimulationFacade.New()
        sim2:BootstrapNewGame({ debugSeed = true }) -- debug seed office Lv.3 cap=4
        local gw2 = gatewayMod.New(sim2)
        local function exec2(cmd, payload)
            local okCmd, msg, result = gw2:Execute(cmd, payload or {})
            assert(okCmd, cmd .. " failed: " .. tostring(msg))
            return result
        end
        exec2("DebugEnsureGroup", { name = "G1", count = 3 })
        assert(RoomService.GetGroupCap(sim2.state) == 4, "debug seed office Lv.3 group cap=4")
        -- G2 用剩余 3 名成员
        local freeIds = {}
        for _, idol in pairs(sim2.state.idols) do
            if not idol.groupId then table.insert(freeIds, idol.id) end
            if #freeIds >= 3 then break end
        end
        assert(#freeIds >= 3, "enough free members for G2")
        exec2("CreateGroup", { name = "G2", memberIds = freeIds, groupStyle = "pure", roles = {
            [freeIds[1]] = "leader", [freeIds[2]] = "main_vocal", [freeIds[3]] = "main_dance",
        } })
        assert(#sim2:GetGroups() == 2, "two groups created under cap")
        print("[ROOM_UPGRADE_SMOKE] debug seed 已建组合数：" .. tostring(#sim2:GetGroups()))

        -- 10) 升级命令经网关（UpgradeRoom 已注册 localAllowed）
        assert(gw:CanExecute("UpgradeRoom"), "UpgradeRoom local allowed")
        exec("DebugSetCompanyLevel", { level = 10, force = true })
        local upgradedViaGateway = exec("UpgradeRoom", { roomId = "lounge" }) -- 休息室 Lv.2→3（公司 Lv.10 已满足）
        assert(upgradedViaGateway.level == 3, "lounge Lv.3 via gateway")

        -- 11) 满级保护：UpgradeRoom 到 maxLevel 后拒绝
        exec("DebugSetCompanyLevel", { level = 30, force = true })
        for _ = 1, 6 do
            sim:UpgradeRoom({ roomId = "lounge" }) -- 忽略中间失败，最终应满级
        end
        local loungeInfo = sim:GetRoomUpgradeInfo("lounge")
        assert(loungeInfo.isMax, "lounge is max level")
        local failMax = sim:UpgradeRoom({ roomId = "lounge" })
        assert(not failMax, "max level upgrade blocked: " .. tostring(failMax))

        engine:Exit()
        print("[ROOM_UPGRADE_SMOKE] all assertions passed")
    end)
    if not ok then
        print("[ROOM_UPGRADE_SMOKE] FAILED: " .. tostring(err))
        error(err)
    end
end
