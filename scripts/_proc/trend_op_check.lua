-- 热搜运营（加热/压热搜）验证脚本：
--   1. 单机路径：facade 直接改本地榜（热度/资金/冷却/压出榜/资金不足）
--   2. 多人路径：GlobalHotBoard 运营事件落日志 + TrySync 重建后热度/opAt 保留
--   3. 协议校验：PackCommand/ValidateCommand（BoostHotTopic / SuppressHotTopic）
-- 运行方式：headless 引擎执行，无需渲染。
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

local function NewMockCloud()
    local cloud = {
        scores = {}, iscores = {}, lists = {},
    }
    function cloud:Get(uid, key, events)
        local bucket = cloud.scores[uid] or {}
        if events and events.ok then events.ok({ [key] = bucket[key] }) end
    end
    function cloud:Set(uid, key, value, events)
        cloud.scores[uid] = cloud.scores[uid] or {}
        cloud.scores[uid][key] = value
        if events and events.ok then events.ok() end
    end
    function cloud:BatchCommit(_description)
        local tx = { ops = {} }
        function tx:ScoreSet(uid, key, value) table.insert(self.ops, { kind = "set", uid = uid, key = key, value = value }) end
        function tx:ScoreAddInt(uid, key, delta) table.insert(self.ops, { kind = "addint", uid = uid, key = key, value = delta }) end
        function tx:ListAdd(uid, key, value) table.insert(self.ops, { kind = "listadd", uid = uid, key = key, value = value }) end
        function tx:Commit(events)
            for _, op in ipairs(self.ops) do
                if op.kind == "set" then
                    cloud.scores[op.uid] = cloud.scores[op.uid] or {}
                    cloud.scores[op.uid][op.key] = op.value
                elseif op.kind == "addint" then
                    cloud.iscores[op.uid] = cloud.iscores[op.uid] or {}
                    cloud.iscores[op.uid][op.key] = (cloud.iscores[op.uid][op.key] or 0) + op.value
                elseif op.kind == "listadd" then
                    cloud.lists[op.uid] = cloud.lists[op.uid] or {}
                    cloud.lists[op.uid][op.key] = cloud.lists[op.uid][op.key] or {}
                    table.insert(cloud.lists[op.uid][op.key], { value = op.value })
                end
            end
            if events and events.ok then events.ok() end
        end
        return tx
    end
    local listTable = {}
    function listTable:Get(uid, key, events)
        local rows = (cloud.lists[uid] or {})[key] or {}
        if events and events.ok then events.ok(rows) end
    end
    cloud.list = listTable
    return cloud
end

local cloud = NewMockCloud()
_G.serverCloud = cloud
_G.network = nil

local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")
local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
local GlobalHotBoard = require("IdolCompany.Net.GlobalHotBoard")
local WeiboService = require("IdolCompany.Domain.WeiboService")
local Catalogs = require("IdolCompany.Data.Catalogs")

local TEST_UID = 27098
local profile = {
    profileId = "trend-op-probe",
    manager = { name = "探针", appearance = { gender = "female" } },
    company = { name = "热搜运营探针娱乐" },
}

--- 建一个资金充足的测试会话
local function NewTestSim()
    local sim = SimulationFacade.New()
    sim:SetOwnerId(TEST_UID)
    sim:SetPlayerProfile(profile)
    sim:BootstrapNewGame({})
    sim.state.resources.cash = (tonumber(sim.state.resources.cash) or 0) + 1000000
    return sim
end

--- 向 board 直接插入一条热搜词条（带 eventKey，模拟事件已提交入榜）
local function InjectEntry(sim, key, text, heat)
    local wb = sim.state.weibo
    wb.hot = wb.hot or {}
    local item = WeiboService.ApplyHotEntry(wb, {
        eventId = key, eventKey = key,
        ownerId = TEST_UID, source = "event", kind = "comeback",
        text = text, heat = heat, at = sim.state.now,
    })
    return item
end

local function FindEntry(entries, id)
    for _, item in ipairs(entries or {}) do
        if tostring(item.id or "") == tostring(id or "") then return item end
    end
    return nil
end

-- ===== 测试主体（Start 内驱动，保证 headless 退出）=====
function Start()
    local ok, err = pcall(function()

-- ===== 1. 运营计划口径 =====
Run("TrendOpPlan 与配置口径一致", function()
    local boostEffect, boostCost = WeiboService.TrendOpPlan(100, "boost")
    assert(boostEffect == 25, "加热效果应为 100*0.25=25，实际 " .. tostring(boostEffect))
    assert(boostCost == 5000, "加热花费应为 25*200=5000，实际 " .. tostring(boostCost))
    local suppressEffect, suppressCost = WeiboService.TrendOpPlan(100, "suppress")
    assert(suppressEffect == 30, "压热搜效果应为 100*0.3=30，实际 " .. tostring(suppressEffect))
    assert(suppressCost == 7800, "压热搜花费应为 30*260=7800，实际 " .. tostring(suppressCost))
    -- 下限夹取
    local minEffect = WeiboService.TrendOpPlan(10, "boost")
    assert(minEffect == Catalogs.WEIBO_TREND_OP.boost.minEffect, "低热度应取下限效果")
    assert(WeiboService.TrendOpPlan(100, "unknown") == 0, "未知操作应返回 0")
end)

-- ===== 2. 单机路径：加热 =====
Run("单机加热：热度+ 资金- opAt写入", function()
    local sim = NewTestSim()
    local entry = InjectEntry(sim, "evt_single_a", "测试热搜A", 100)
    local cashBefore = tonumber(sim.state.resources.cash) or 0

    local ok, message, result = sim:BoostHotTopic({ entryId = entry.id })
    assert(ok, "加热应成功: " .. tostring(message))
    local after = FindEntry(sim.state.weibo.hot, entry.id)
    assert(after, "词条应仍在榜")
    assert(math.floor(after.heat + 0.5) == 125, "热度应为 100+25=125，实际 " .. tostring(after.heat))
    assert((tonumber(sim.state.resources.cash) or 0) == cashBefore - 5000,
        "资金应扣 5000，实际 " .. tostring(sim.state.resources.cash))
    assert(tonumber(sim.state.weibo.trendOpAt) == tonumber(sim.state.now), "trendOpAt 应写入玩家状态")
    assert(result.effect == 25 and result.cost == 5000, "result 应携带 effect/cost")
end)

-- ===== 3. 单机路径：共享冷却 =====
Run("单机冷却：共享冷却期内拒绝所有热搜运营", function()
    local sim = NewTestSim()
    local entry = InjectEntry(sim, "evt_single_b", "测试热搜B", 100)
    local ok = sim:BoostHotTopic({ entryId = entry.id })
    assert(ok, "首次加热应成功")
    local cashAfterFirst = tonumber(sim.state.resources.cash) or 0

    -- 共享冷却：另一条热搜也被拒绝
    local entry2 = InjectEntry(sim, "evt_single_b2", "测试热搜B2", 100)
    local okOther, messageOther = sim:SuppressHotTopic({ entryId = entry2.id })
    assert(not okOther, "共享冷却期内对其他热搜运营应被拒绝")
    assert(tostring(messageOther):find("冷却", 1, true), "失败信息应包含冷却提示: " .. tostring(messageOther))

    local ok2 = sim:BoostHotTopic({ entryId = entry.id })
    assert(not ok2, "冷却期内同条热搜应被拒绝")
    assert((tonumber(sim.state.resources.cash) or 0) == cashAfterFirst, "冷却拒绝不应扣资金")

    sim.state.now = sim.state.now + Catalogs.WEIBO_TREND_OP.cooldown + 1
    local ok3 = sim:SuppressHotTopic({ entryId = entry2.id })
    assert(ok3, "冷却结束后应可再次运营")
end)

-- ===== 4. 单机路径：压热搜与压出榜 =====
Run("单机压热搜：热度- / 压到出榜线以下移出榜单", function()
    local sim = NewTestSim()
    local entry = InjectEntry(sim, "evt_single_c", "测试热搜C", 100)
    local cashBefore = tonumber(sim.state.resources.cash) or 0

    local ok, message = sim:SuppressHotTopic({ entryId = entry.id })
    assert(ok, "压热搜应成功: " .. tostring(message))
    local after = FindEntry(sim.state.weibo.hot, entry.id)
    assert(after, "词条应仍在榜（100-30=70 > 出榜线）")
    assert(math.floor(after.heat + 0.5) == 70, "热度应为 100-30=70，实际 " .. tostring(after.heat))
    assert((tonumber(sim.state.resources.cash) or 0) == cashBefore - 7800, "资金应扣 7800")

    -- 连续压制到出榜线以下（每次冷却后操作；低热度每次固定压 minEffect=15）
    local guard = 0
    while FindEntry(sim.state.weibo.hot, entry.id) and guard < 10 do
        guard = guard + 1
        sim.state.now = sim.state.now + Catalogs.WEIBO_TREND_OP.cooldown + 1
        sim:SuppressHotTopic({ entryId = entry.id })
    end
    assert(not FindEntry(sim.state.weibo.hot, entry.id), "热度压到出榜线以下后词条应移出榜单")
end)

-- ===== 5. 单机路径：资金不足 =====
Run("单机资金不足：拒绝且不改动", function()
    local sim = NewTestSim()
    local entry = InjectEntry(sim, "evt_single_d", "测试热搜D", 100)
    sim.state.resources.cash = 10
    local ok, message = sim:BoostHotTopic({ entryId = entry.id })
    assert(not ok, "资金不足应拒绝")
    assert(tostring(message):find("资金不足", 1, true), "失败信息应包含资金不足: " .. tostring(message))
    local after = FindEntry(sim.state.weibo.hot, entry.id)
    assert(math.floor(after.heat + 0.5) == 100, "热度不应变化")
    assert(sim.state.resources.cash == 10, "资金不应变化")
end)

-- ===== 6. 单机路径：目标不在榜 =====
Run("单机目标不在榜：拒绝", function()
    local sim = NewTestSim()
    local ok, message = sim:BoostHotTopic({ entryId = "hot_not_exist" })
    assert(not ok, "不存在的词条应拒绝")
    assert(tostring(message):find("不在榜", 1, true), "失败信息应包含不在榜提示: " .. tostring(message))
end)

-- ===== 7. 多人路径：全局榜 + 事件重放 =====
Run("多人加热/压热搜：全局榜生效且 TrySync 重建后保留", function()
    local board = GlobalHotBoard.New(cloud)
    board:EnsureReady(0, function() end)

    local sim = NewTestSim()
    sim:SetHotBoardProvider(function()
        return board:GetEntries()
    end)
    sim:SetHotBoardOperator(function(operatedSim, target, action, value, at)
        return board:Operate(operatedSim, target, action, value, at)
    end)

    -- 其他玩家的趋势（ownerId 不同）：运营应对其生效
    local submitted = board:Submit(sim, {
        eventId = "evt_mp_rival", eventKey = "evt_mp_rival",
        ownerId = "someone_else", source = "event", kind = "debut",
        text = "对家组合回归", heat = 200, at = sim.state.now,
    })
    assert(submitted, "原始事件应入榜")

    local ok, message = sim:BoostHotTopic({ entryId = submitted.id })
    assert(ok, "对他人趋势加热应成功: " .. tostring(message))
    local boosted = FindEntry(board:GetEntries(), submitted.id)
    assert(boosted, "加热后词条应在全局榜")
    assert(math.floor(boosted.heat + 0.5) == 250, "加热后热度应为 200+50=250，实际 " .. tostring(boosted.heat))
    assert(tonumber(sim.state.weibo.trendOpAt) == tonumber(sim.state.now), "trendOpAt 应写入玩家状态")

    -- 冷却期内压制应被拒绝
    local okSup, supMsg = sim:SuppressHotTopic({ entryId = submitted.id })
    assert(not okSup, "冷却期内压制应被拒绝: " .. tostring(supMsg))

    sim.state.now = sim.state.now + Catalogs.WEIBO_TREND_OP.cooldown + 1
    local okSup2 = sim:SuppressHotTopic({ entryId = submitted.id })
    assert(okSup2, "冷却结束后压制应成功")
    local suppressed = FindEntry(board:GetEntries(), submitted.id)
    assert(suppressed, "压制后词条应仍在榜")
    -- suppress effect = clamp(250*0.3)=75 → 250-75=175
    assert(math.floor(suppressed.heat + 0.5) == 175, "压制后热度应为 250-75=175，实际 " .. tostring(suppressed.heat))

    -- TrySync 重建：运营事件在日志中可重放，热度不丢
    -- （重建会把事件间隔内的自然衰减补算进去，live 值与重建值允许小幅偏差）
    board.nextSyncAt = 0 -- 绕过节流，强制重建
    board:TrySync(sim)
    local rebuilt = FindEntry(board:GetEntries(), submitted.id)
    assert(rebuilt, "重建后词条应仍在榜（eventKey 合并）")
    assert(math.abs((tonumber(rebuilt.heat) or 0) - 175) <= 5,
        "重建后热度应≈175（含事件间自然衰减），实际 " .. tostring(rebuilt.heat))
    assert(tonumber(sim.state.weibo.trendOpAt) == tonumber(sim.state.now), "重建不影响玩家共享冷却记录")
end)

-- ===== 8. 协议校验 =====
Run("协议校验：BoostHotTopic/SuppressHotTopic 参数归一化", function()
    local packed = CompanyProtocol.PackCommand("BoostHotTopic", { entryId = "hot_12" })
    assert(packed, "PackCommand 应成功")
    local valid, command, arguments = CompanyProtocol.ValidateCommand(packed)
    assert(valid, "ValidateCommand 应通过")
    assert(command == "BoostHotTopic", "命令名应为 BoostHotTopic")
    assert(arguments[1] and arguments[1].entryId == "hot_12", "entryId 应归一化传递")

    local packedSup = CompanyProtocol.PackCommand("SuppressHotTopic", { entryId = "hot_13" })
    local validSup, commandSup, argsSup = CompanyProtocol.ValidateCommand(packedSup)
    assert(validSup and commandSup == "SuppressHotTopic" and argsSup[1].entryId == "hot_13", "压热搜命令应通过校验")

    local badOk = CompanyProtocol.PackCommand("BoostHotTopic", {})
    assert(not badOk, "缺少 entryId 应打包失败")
end)

    end)
    if not ok then
        failCount = failCount + 1
        print("[FATAL] 测试主体异常: " .. tostring(err))
    end
    print(string.format("\n[RESULT] pass=%d fail=%d", passCount, failCount))
    if failCount > 0 then
        print("[RESULT] 有 " .. failCount .. " 项验证失败，见上方 FAIL 明细")
    else
        print("[RESULT] ALL PASSED — 热搜运营（加热/压热搜）全链路验证通过")
    end
    engine:Exit()
end
