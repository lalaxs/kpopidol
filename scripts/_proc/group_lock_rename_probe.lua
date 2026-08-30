-- 探针：回归周期锁定（解散/踢人/解雇）+ 组合改名收费
-- 覆盖：preparing / published / ended（回归结算未归档）三阶段拦截，归档后放行；
--       RenameGroup 费用 100000、同名拒绝、重名拒绝、空名拒绝、资金不足拒绝。
-- 服务方法返回多值 (ok, message, result)。
local debugLib = type(debug) == "table" and debug or {
    traceback = function(e) return tostring(e) end,
}

local passCount, failCount = 0, 0
local function Run(name, fn)
    local ok, err = xpcall(fn, function(e) return debugLib.traceback(e, 2) end)
    if ok then
        passCount = passCount + 1
        print("[PASS] " .. name)
    else
        failCount = failCount + 1
        print("[FAIL] " .. name .. "\n" .. tostring(err))
    end
end

_G.serverCloud = { scores = {}, iscores = {}, lists = {} }
_G.network = nil

local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
local Schema = require("IdolCompany.Data.Schema")

local TEST_UID = 27100
local profile = {
    profileId = "probe-group-lock-1",
    manager = { name = "探针", appearance = { gender = "female" } },
    company = { name = "探针娱乐" },
}

local function NewSim()
    local sim = SimulationFacade.New()
    sim:SetOwnerId(TEST_UID)
    sim:SetPlayerProfile(profile)
    sim:BootstrapNewGame({})
    -- 开局没有在册练习生，直接造 6 名供建团/踢人测试
    for _ = 1, 6 do
        local idol = Schema.CreateIdol({ roomId = "office" })
        sim.state.idols[idol.id] = idol
    end
    return sim
end

--- 建一个组合并注入指定状态的发行计划（回归周期模拟）
local function NewSimWithRelease(releaseState)
    local sim = NewSim()
    local ok, msg, group = sim:DebugEnsureGroup({ count = 3, name = "LOCK探针团" })
    assert(ok, "DebugEnsureGroup 应成功: " .. tostring(msg))
    assert(group and group.id, "应有组合")
    local releaseId = "release_probe_" .. releaseState
    sim.state.releases[releaseId] = {
        id = releaseId,
        groupId = group.id,
        state = releaseState,
        title = "探针专辑",
        prep = {},
        promo = {},
    }
    group.currentReleaseId = releaseId
    return sim, group
end

-- ===== 1. 回归周期三阶段禁止解散 =====
for _, st in ipairs({ "preparing", "published", "ended" }) do
    Run("DisbandGroup blocked in " .. st, function()
        local sim, group = NewSimWithRelease(st)
        sim.state.resources.cash = 500000
        local ok, msg = sim:DisbandGroup({ groupId = group.id })
        assert(not ok, st .. " 阶段应拒绝解散")
        assert(sim.state.groups[group.id] ~= nil, st .. " 阶段组合不应被移除")
        print("  [info] " .. tostring(msg))
    end)
end

Run("DisbandGroup allowed after archived", function()
    local sim, group = NewSimWithRelease("ended")
    sim.state.resources.cash = 500000
    group.currentReleaseId = nil
    local ok, msg = sim:DisbandGroup({ groupId = group.id })
    assert(ok, "归档后应允许解散: " .. tostring(msg))
    assert(sim.state.groups[group.id] == nil, "归档后组合应被移除")
end)

-- ===== 2. 回归周期三阶段禁止踢人 =====
for _, st in ipairs({ "preparing", "published", "ended" }) do
    Run("RemoveGroupMember blocked in " .. st, function()
        local sim, group = NewSimWithRelease(st)
        local idolId = group.memberIds[1]
        local ok, msg = sim:RemoveGroupMember({ groupId = group.id, idolId = idolId })
        assert(not ok, st .. " 阶段应拒绝踢人")
        assert(group.memberIds[1] == idolId, st .. " 阶段成员不应被移出")
        print("  [info] " .. tostring(msg))
    end)
end

Run("RemoveGroupMember allowed after archived", function()
    local sim, group = NewSimWithRelease("ended")
    group.currentReleaseId = nil
    local idolId = group.memberIds[2]
    local ok, msg = sim:RemoveGroupMember({ groupId = group.id, idolId = idolId })
    assert(ok, "归档后应允许踢人: " .. tostring(msg))
end)

-- ===== 3. 回归期禁止解雇团内成员（FireTrainee 等价于踢出）=====
Run("FireTrainee blocked for group member in ended", function()
    local sim, group = NewSimWithRelease("ended")
    local idol = sim.state.idols[group.memberIds[1]]
    sim.state.resources.cash = 500000
    local ok, msg = sim:FireTrainee({ idolId = idol.id })
    assert(not ok, "回归结算阶段应拒绝解雇团内成员")
    assert(idol.groupId == group.id, "成员仍应在团内")
    print("  [info] " .. tostring(msg))
end)

-- ===== 4. 改名收费 100000 =====
Run("RenameGroup charges 100000", function()
    local sim = NewSim()
    local ok, msg, group = sim:DebugEnsureGroup({ count = 3, name = "改名探针团" })
    assert(ok and group, "建团失败: " .. tostring(msg))
    sim.state.resources.cash = 150000
    local ok2, msg2 = sim:RenameGroup({ groupId = group.id, name = "星轨计划" })
    assert(ok2, "改名应成功: " .. tostring(msg2))
    assert(group.name == "星轨计划", "团名应更新")
    assert(sim.state.resources.cash == 50000, "应扣除 100000，实际余额 " .. tostring(sim.state.resources.cash))
end)

Run("RenameGroup fails when cash < 100000", function()
    local sim = NewSim()
    local ok, msg, group = sim:DebugEnsureGroup({ count = 3, name = "改名探针团" })
    assert(ok and group, "建团失败: " .. tostring(msg))
    sim.state.resources.cash = 99999
    local ok2, msg2 = sim:RenameGroup({ groupId = group.id, name = "星轨计划" })
    assert(not ok2, "资金不足应拒绝")
    assert(group.name == "改名探针团", "团名不应变化")
    assert(sim.state.resources.cash == 99999, "不应扣款")
    print("  [info] " .. tostring(msg2))
end)

Run("RenameGroup rejects same name / duplicate / empty", function()
    local sim = NewSim()
    local ok, msg, group = sim:DebugEnsureGroup({ count = 3, name = "改名探针团" })
    assert(ok and group, "建团失败: " .. tostring(msg))
    sim.state.resources.cash = 500000

    local sameOk, _ = sim:RenameGroup({ groupId = group.id, name = "改名探针团" })
    assert(not sameOk, "同名应拒绝")
    assert(sim.state.resources.cash == 500000, "同名拒绝不应扣款")

    -- 建第二个组合做重名校验
    local idolIds = {}
    for _, idol in pairs(sim.state.idols) do
        if not idol.groupId then table.insert(idolIds, idol.id) end
        if #idolIds >= 2 then break end
    end
    assert(#idolIds >= 2, "应有至少 2 名未入团练习生")
    local ok3, msg3, dupGroup = sim:CreateGroup({
        name = "重名团",
        memberIds = idolIds,
        roles = { [idolIds[1]] = "leader", [idolIds[2]] = "center" },
    })
    assert(ok3 and dupGroup, "第二个建团应成功: " .. tostring(msg3))
    local dupOk, dupMsg = sim:RenameGroup({ groupId = group.id, name = "重名团" })
    assert(not dupOk, "重名应拒绝: " .. tostring(dupMsg))
    assert(sim.state.resources.cash == 500000, "重名拒绝不应扣款")

    local emptyOk, _ = sim:RenameGroup({ groupId = group.id, name = "   " })
    assert(not emptyOk, "空名应拒绝")
    assert(sim.state.resources.cash == 500000, "空名拒绝不应扣款")
end)

print(string.format("\n===== 探针结果: %d pass, %d fail =====", passCount, failCount))
if failCount > 0 then error("存在失败用例") end
