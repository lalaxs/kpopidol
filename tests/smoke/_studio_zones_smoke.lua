-- 制作室录音棚/摄影棚分区 smoke：
-- 验证成员可分别放入录音棚(record)与摄影棚(mv)、整团在两棚间转移、
-- 移出制作室清理 studioZone、旧档成员（无 studioZone）默认归录音棚。
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local gatewayMod = require("IdolCompany.Net.CompanyCommandGateway")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local gw = gatewayMod.New(sim)

        local function exec(cmd, payload)
            local cmdOk, msg, result = gw:Execute(cmd, payload or {})
            assert(cmdOk, cmd .. " failed: " .. tostring(msg))
            return result
        end

        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")
        local members = group.memberIds
        assert(#members >= 2, "members >= 2")

        -- 1) 整团放入录音棚：摄影棚应无人
        exec("PlaceMembersInRoom", { roomId = "studio", groupId = group.id, studioZone = "record" })
        local rec = sim:GetRoomOccupantIds("studio", "record")
        local mv = sim:GetRoomOccupantIds("studio", "mv")
        assert(#rec == #members, "录音棚应整团进入, got " .. tostring(#rec))
        assert(#mv == 0, "摄影棚应无人, got " .. tostring(#mv))
        for _, idolId in ipairs(members) do
            assert(sim.state.idols[idolId].studioZone == "record", "成员 studioZone 应为 record")
        end
        print("[STUDIO_ZONES] 整团放入录音棚 OK（录音棚 " .. #rec .. " 人 · 摄影棚 0 人）")

        -- 2) 仅放置不算占用：团在录音棚（未安排事情）可直接改放到摄影棚
        exec("PlaceMembersInRoom", { roomId = "studio", groupId = group.id, studioZone = "mv" })
        rec = sim:GetRoomOccupantIds("studio", "record")
        mv = sim:GetRoomOccupantIds("studio", "mv")
        assert(#rec == 0 and #mv == #members, "未安排事情时跨棚调整放置应允许")
        for _, idolId in ipairs(members) do
            assert(sim.state.idols[idolId].studioZone == "mv", "成员 studioZone 应为 mv")
        end
        print("[STUDIO_ZONES] 仅放置不算占用：录音棚团可改放到摄影棚 OK（录音棚 0 人 · 摄影棚 " .. #mv .. " 人）")

        -- 3) 安排了事情（正在拍MV → 忙碌占用）→ 跨棚安排应被拦截
        for _, idolId in ipairs(members) do
            sim.state.idols[idolId].studioBusyUntil = sim.state.now + 3600
            sim.state.idols[idolId].studioBusyLabel = "拍MV"
        end
        local blocked, blockMsg = sim:PlaceMembersInRoom({ roomId = "studio", groupId = group.id, studioZone = "record" })
        assert(blocked == false, "正在拍MV时安排录音棚应被拦截")
        assert(blocked == false and string.find(tostring(blockMsg), "拍MV", 1, true) ~= nil,
            "拦截提示应说明正在拍MV, got " .. tostring(blockMsg))
        rec = sim:GetRoomOccupantIds("studio", "record")
        mv = sim:GetRoomOccupantIds("studio", "mv")
        assert(#rec == 0 and #mv == #members, "拦截后成员仍留在摄影棚")
        print("[STUDIO_ZONES] 忙碌占用互斥：正在拍MV时安排录音棚被拦截 OK（提示：" .. tostring(blockMsg) .. "）")
        -- 清除模拟忙碌，恢复放置态
        for _, idolId in ipairs(members) do
            sim.state.idols[idolId].studioBusyUntil = nil
            sim.state.idols[idolId].studioBusyLabel = nil
            sim.state.idols[idolId].studioBusySongId = nil
        end
        exec("PlaceMembersInRoom", { roomId = "practice_1", groupId = group.id })
        rec = sim:GetRoomOccupantIds("studio", "record")
        mv = sim:GetRoomOccupantIds("studio", "mv")
        assert(#rec == 0 and #mv == 0, "移出后制作室应清空")
        for _, idolId in ipairs(members) do
            assert(sim.state.idols[idolId].studioZone == nil, "移出制作室后 studioZone 应清理")
        end
        print("[STUDIO_ZONES] 移出制作室清理 studioZone OK")

        -- 4) 旧档兼容：roomId == "studio" 且无 studioZone → 默认归录音棚
        local legacyId = members[1]
        local legacy = sim.state.idols[legacyId]
        legacy.roomId = "studio"
        legacy.studioZone = nil
        rec = sim:GetRoomOccupantIds("studio", "record")
        mv = sim:GetRoomOccupantIds("studio", "mv")
        assert(#rec == 1 and rec[1] == legacyId, "旧档成员应默认归录音棚")
        assert(#mv == 0, "旧档成员不应在摄影棚")
        print("[STUDIO_ZONES] 旧档兼容：无 studioZone 默认录音棚 OK")

        -- 5) 不传 zone 时返回整间制作室（旧行为保留）
        local all = sim:GetRoomOccupantIds("studio")
        assert(#all == 1, "不传 zone 应返回整间制作室成员, got " .. tostring(#all))
        print("[STUDIO_ZONES] 不传 zone 返回整间制作室成员 OK")

        -- 6) 数据层双棚独立：同团可分别占两棚（先放录音棚，再放摄影棚不同团/不同人不受影响）
        -- 验证：录音棚成员不参与摄影棚查询，反之亦然
        legacy.studioZone = "record"
        local legacy2 = sim.state.idols[members[2]]
        legacy2.roomId = "studio"
        legacy2.studioZone = "mv"
        rec = sim:GetRoomOccupantIds("studio", "record")
        mv = sim:GetRoomOccupantIds("studio", "mv")
        assert(#rec == 1 and rec[1] == legacyId, "录音棚只含 record 成员")
        assert(#mv == 1 and mv[1] == members[2], "摄影棚只含 mv 成员")
        print("[STUDIO_ZONES] 录音棚/摄影棚成员互不可见，完全独立 OK")

        print("[STUDIO_ZONES SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[STUDIO_ZONES SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
