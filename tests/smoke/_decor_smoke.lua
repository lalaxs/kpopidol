--[[
  _decor_smoke.lua — 房间装修系统冒烟测试
  验证：
    1) Schema 归一化 decor 表存在
    2) PlaceDecor 购买扣款 / 仓库复用不重复扣款
    3) 槽位层匹配校验（墙面物品不能放背景槽）
    4) 增益汇总：适配房间全额、其他房间减半
    5) RoomService.GetRoomGainMul / RecordQuality / GetLoungeRecoverMul 叠加装饰增益
    6) 跨房间排他：物品换房后原房间不再持有
    7) RemoveDecor 收起后增益归零、物品仍在仓库
]]

function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local DecorService = require("IdolCompany.Domain.DecorService")
        local RoomService = require("IdolCompany.Domain.RoomService")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        sim.state.resources.cash = 10000

        -- 1) 归一化（读取房间信息会触发 NormalizeRooms 补齐 decor 表）
        sim:GetRoomInfo("practice")
        assert(type(sim.state.rooms.practice.decor) == "table", "practice.decor should exist")
        print("[DECOR] 1) decor table normalized")

        -- 2) 购买并摆放海报到练习室背景槽
        local okPlace, msg = sim:PlaceDecor({ roomId = "practice", slotId = "backdrop_center", itemId = "poster_lumen" })
        assert(okPlace, "place poster should ok: " .. tostring(msg))
        assert(sim.state.resources.cash == 10000 - 800, "cash should deduct 800, got " .. tostring(sim.state.resources.cash))
        assert(DecorService.IsOwned(sim.state, "poster_lumen"), "poster should be owned")
        print("[DECOR] 2) purchase ok, cash=" .. tostring(sim.state.resources.cash))

        -- 3) 层校验：墙面物品放背景槽应失败
        local okBad, msgBad = sim:PlaceDecor({ roomId = "practice", slotId = "backdrop_center", itemId = "cube_music" })
        assert(okBad == false, "layer mismatch should fail")
        print("[DECOR] 3) layer check ok: " .. tostring(msgBad))

        -- 4) 增益汇总：海报在练习室（适配）全额 +6%；办公室无装饰为 0
        local bonuses = DecorService.GetRoomBonuses(sim.state, "practice")
        assert(math.abs(bonuses.train - 0.06) < 1e-9, "practice train bonus should be 0.06, got " .. tostring(bonuses.train))
        local officeBonuses = DecorService.GetRoomBonuses(sim.state, "office")
        assert(officeBonuses.train == 0, "office should have no decor bonus yet")
        print("[DECOR] 4) bonus full ok, office empty ok")

        -- 5) RoomService 叠加：训练倍率 = 等级 × (1+6%)
        local baseMul = RoomService.GetRoomDef(sim.state, "practice").gainMul or 1
        local expect = baseMul * 1.06
        local actual = RoomService.GetRoomGainMul(sim.state, "practice")
        assert(math.abs(actual - expect) < 1e-9, "gainMul should be " .. expect .. ", got " .. actual)
        print("[DECOR] 5) RoomService gainMul overlay ok: " .. tostring(actual))

        -- 6) 跨房间排他：海报换到办公室背景槽后，练习室应清空
        local okMove, msgMove = sim:PlaceDecor({ roomId = "office", slotId = "backdrop_center", itemId = "poster_lumen" })
        assert(okMove, "move poster should ok: " .. tostring(msgMove))
        assert(sim.state.rooms.practice.decor.backdrop_center == nil, "practice slot should be cleared")
        assert(sim.state.resources.cash == 10000 - 800, "move should not charge again")
        local officeAfter = DecorService.GetRoomBonuses(sim.state, "office")
        assert(math.abs(officeAfter.train - 0.03) < 1e-9, "office train bonus should be halved 0.03, got " .. tostring(officeAfter.train))
        print("[DECOR] 6) cross-room exclusivity + halved bonus ok")

        -- 7) 收起：办公室增益归零，物品仍在仓库
        local okRemove, msgRemove = sim:RemoveDecor({ roomId = "office", slotId = "backdrop_center" })
        assert(okRemove, "remove should ok: " .. tostring(msgRemove))
        local after = DecorService.GetRoomBonuses(sim.state, "office")
        assert(after.train == 0, "office bonus should reset to 0")
        assert(DecorService.IsOwned(sim.state, "poster_lumen"), "item should stay in warehouse")
        print("[DECOR] 7) remove + warehouse ok")

        -- 8) 概览数据结构
        local overview = sim:GetDecorOverview("studio")
        assert(overview and #overview.slots == 10, "overview should have 10 slots")
        assert(type(overview.shop) == "table" and #overview.shop == 12, "shop should list 12 unowned items, got " .. tostring(overview.shop and #overview.shop))
        print("[DECOR] 8) overview structure ok, shop=" .. #overview.shop .. " warehouse=" .. #overview.warehouse)

        print("[DECOR] ALL SMOKE PASSED")
    end)
    if not ok then
        print("[DECOR] SMOKE FAILED: " .. tostring(err))
        error(err)
    end
end
