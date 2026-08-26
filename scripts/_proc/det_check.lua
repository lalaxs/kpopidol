-- _proc/det_check.lua — 讨论串确定性验证：
--   1. 同一热搜（同 cacheKey）跨会话生成完全一致（文本+作者+赞踩）
--   2. 不同热搜生成不同内容
--   3. 反复重建稳定（LCG 无会话状态泄漏）
--   4. 会话内缓存命中
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/det_check.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = xpcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local WeiboService = require("IdolCompany.Domain.WeiboService")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        sim:DebugEnsureGroup({})
        local group = sim:GetGroups()[1]

        local function MakeItem(tag)
            return {
                id = "hot_" .. tag, eventKey = "test|" .. tag,
                source = "debut", kind = "debut", text = "测试团出道 " .. tag,
                heat = 50, tone = "good",
                groupId = group.id, targetType = "group", targetId = group.id,
                groupName = group.name, groupStyle = group.groupStyle or "pure",
            }
        end

        local function Fingerprint(thread)
            local parts = {}
            for _, c in ipairs(thread or {}) do
                table.insert(parts, tostring(c.author) .. "|" .. tostring(c.text)
                    .. "|" .. tostring(c.likes) .. "|" .. tostring(c.dislikes))
            end
            return table.concat(parts, "\n")
        end

        -- 1. 同一热搜两次生成（清缓存模拟跨会话读档重建）必须完全一致
        local itemA = MakeItem("alpha")
        local t1 = WeiboService.EnsureTopicThread(sim, itemA)
        sim.state.weibo._threadCache = {}
        local t2 = WeiboService.EnsureTopicThread(sim, itemA)
        assert(Fingerprint(t1) == Fingerprint(t2),
            "same hot topic must produce identical thread across sessions")
        print("[det] 1. same-topic determinism OK (" .. #t1 .. " comments)")

        -- 2. 不同热搜生成不同内容
        local itemB = MakeItem("beta")
        sim.state.weibo._threadCache = {}
        local tb = WeiboService.EnsureTopicThread(sim, itemB)
        assert(Fingerprint(t1) ~= Fingerprint(tb), "different topics should differ")
        print("[det] 2. different topics differ OK")

        -- 3. 第三次重建仍一致
        sim.state.weibo._threadCache = {}
        local t3 = WeiboService.EnsureTopicThread(sim, itemA)
        assert(Fingerprint(t1) == Fingerprint(t3), "stable across repeated regenerations")
        print("[det] 3. repeated regeneration stable OK")

        -- 4. 会话内缓存命中（同一表引用）
        local t4 = WeiboService.EnsureTopicThread(sim, itemA)
        assert(t4 == t3, "cache hit returns same table")
        print("[det] 4. cache hit OK")

        -- 5. 样例展示（含作者/文本/赞踩）
        sim.state.weibo._threadCache = {}
        local sample = WeiboService.EnsureTopicThread(sim, MakeItem("sample"))
        print("[det] sample thread:")
        for i, c in ipairs(sample) do
            print(string.format("  %d. %s: %s (赞%d 踩%d)", i, c.author, c.text, c.likes, c.dislikes))
        end
        print("[det] ALL PASS")
    end, function(e)
        return debug.traceback(tostring(e), 2)
    end)
    if not ok then
        print("[det] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
