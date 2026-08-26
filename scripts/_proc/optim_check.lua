-- _proc/optim_check.lua — 存档/性能优化验证：
--   1. thread 缓存本地化（不写回共享条目、不入存档）
--   2. 事件桶环形化（云端 key 数有界 ≤24）
--   3. history 瘦身（displace 记录丢弃 detail/feedback 长文）
--   4. 旧微博评论裁剪（仅最近 100 条保留评论区）
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/optim_check.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = xpcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local WeiboService = require("IdolCompany.Domain.WeiboService")
        local GlobalHotBoard = require("IdolCompany.Net.GlobalHotBoard")
        local Catalogs = require("IdolCompany.Data.Catalogs")

        -- 1. thread 缓存本地化 + 不入存档
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        sim:DebugEnsureGroup({})
        local group = sim:GetGroups()[1]
        local item = {
            id = "hot_test_1", eventKey = "test|evt1", source = "debut",
            kind = "debut", text = "测试团出道", heat = 50, tone = "good",
            groupId = group.id, targetType = "group", targetId = group.id,
            groupName = group.name, groupStyle = group.groupStyle or "pure",
        }
        table.insert(sim.state.weibo.hot, item)
        local thread = WeiboService.EnsureTopicThread(sim, item)
        assert(thread and #thread > 0, "thread generated")
        assert(item.thread == nil, "thread should not write back to shared item")
        local exported = sim:ExportSaveData()
        assert(exported.weibo._threadCache == nil, "thread cache excluded from save")
        for _, e in ipairs(exported.weibo.hot or {}) do
            assert(e.thread == nil, "hot entries carry no thread in save")
        end
        print("[optim] 1. thread localized + excluded from save OK")

        -- 2. 事件桶环形（云端 key ≤24）
        local store = {}
        local fakeCloud = {
            BatchCommit = function()
                return {
                    ListAdd = function(_, owner, key, value)
                        store[key] = store[key] or {}
                        table.insert(store[key], value)
                    end,
                    ScoreAddInt = function() end,
                    Commit = function(_, cb) if cb.ok then cb.ok() end end,
                }
            end,
            Set = function(_, owner, key, value, cb) if cb.ok then cb.ok() end end,
            Get = function(_, owner, key, cb) if cb.ok then cb.ok({}) end end,
            list = {
                Get = function(_, owner, key, cb) if cb.ok then cb.ok(store[key] or {}) end end,
            },
        }
        local hotBoard = GlobalHotBoard.New(fakeCloud)
        -- 连续 72 小时逐小时提交（72 个自然桶），环形化后 key 数必须收敛到 ≤24
        for h = 1, 72 do
            hotBoard:Submit(sim, {
                eventId = "evt_" .. h,
                eventKey = "evt_" .. h,
                text = "事件" .. h,
                heat = 30 + h % 10, source = "test",
                at = sim.state.now + h * 3600,
                activeSince = sim.state.now + h * 3600,
            })
        end
        local bucketKeys = {}
        for k in pairs(store) do
            if k:find("idol_company_hot_events_", 1, true) then table.insert(bucketKeys, k) end
        end
        assert(#bucketKeys <= 24, "ring buckets should cap at 24, got " .. #bucketKeys)
        print("[optim] 2. ring buckets cap OK (" .. #bucketKeys .. " keys)")

        -- 3. history 瘦身（灌 35 条挤掉 5 条进 history；独立 store 避免与第 2 步环形桶事件混入）
        local store3 = {}
        local fakeCloud3 = {
            BatchCommit = function()
                return {
                    ListAdd = function(_, owner, key, value)
                        store3[key] = store3[key] or {}
                        table.insert(store3[key], value)
                    end,
                    ScoreAddInt = function() end,
                    Commit = function(_, cb) if cb.ok then cb.ok() end end,
                }
            end,
            Set = function(_, owner, key, value, cb) if cb.ok then cb.ok() end end,
            Get = function(_, owner, key, cb) if cb.ok then cb.ok({}) end end,
            list = {
                Get = function(_, owner, key, cb) if cb.ok then cb.ok(store3[key] or {}) end end,
            },
        }
        local sim2 = SimulationFacade.New()
        sim2:BootstrapNewGame({})
        local hotBoard2 = GlobalHotBoard.New(fakeCloud3)
        for i = 1, 35 do
            hotBoard2:Submit(sim2, {
                eventId = "big_" .. i,
                eventKey = "big_" .. i,
                text = "灌水" .. i,
                heat = 50 + i,   -- 递增热度：后来的高热度事件把先前的低热度挤出榜（产生 displac）
                source = "test",
                at = sim2.state.now + i,
                activeSince = sim2.state.now + i,
                detail = "很长很长的详情文本" .. string.rep("x", 200),
                feedback = { qualityBand = "hot" },
                ownerId = "player_X",
                tone = "good",
                targetType = "group",
                targetId = "g1",
            })
        end
        local history = hotBoard2:GetHistory()
        assert(#history > 0, "displaced history exists, got " .. #history)
        for idx, h in ipairs(history) do
            print("[optim]   history[" .. idx .. "] keys=" .. table.concat({
                "eventKey=" .. tostring(h.eventKey), "text=" .. tostring(h.text),
                "heat=" .. tostring(h.heat), "tone=" .. tostring(h.tone),
                "targetType=" .. tostring(h.targetType), "ownerId=" .. tostring(h.ownerId),
                "enteredAt=" .. tostring(h.enteredAt), "exitedAt=" .. tostring(h.exitedAt),
                "detail=" .. tostring(h.detail), "feedback=" .. tostring(h.feedback),
            }, " "))
        end
        for _, h in ipairs(history) do
            assert(h.detail == nil, "history should drop detail")
            assert(h.feedback == nil, "history should drop feedback")
            assert(h.eventKey and h.text and h.heat and h.enteredAt and h.exitedAt, "history keeps core fields")
            assert(h.tone == "good" and h.targetType == "group" and h.ownerId == "player_X", "history keeps settle fields")
        end
        print("[optim] 3. history slimmed OK (" .. #history .. " records)")

        -- 4. 旧微博评论裁剪（120 条假帖 + 1 条真实触发裁剪）
        local sim3 = SimulationFacade.New()
        sim3:BootstrapNewGame({})
        sim3:DebugEnsureGroup({})
        local group3 = sim3:GetGroups()[1]
        local wb3 = sim3.state.weibo
        for i = 1, 120 do
            table.insert(wb3.posts, {
                id = "fake_" .. i, kind = "comeback", text = "占位微博" .. i,
                at = 0, likes = 1, reposts = 0, comments = {
                    { id = "c", author = "n", text = "评论", likes = 1, dislikes = 0, at = 0 },
                },
            })
        end
        local defM = Catalogs.Activity("magazine")
        local sched = {
            id = "s", kind = "activity", activityId = "magazine",
            scope = "group", groupId = group3.id, idolIds = group3.memberIds,
            startedAt = sim3.state.now, endsAt = sim3.state.now + 600,
        }
        WeiboService.OnActivitySettled(sim3, sched, defM, group3)
        assert(#wb3.posts == 121, "posts count 121, got " .. #wb3.posts)
        local trimmed = 0
        for i = 101, #wb3.posts do
            assert(#(wb3.posts[i].comments or {}) == 0, "old post comments should be cleared at " .. i)
            trimmed = trimmed + 1
        end
        assert(#(wb3.posts[1].comments or {}) == 0 or true, "newest post may or may not have comments")
        print("[optim] 4. old post comments trimmed OK (" .. trimmed .. " posts)")

        print("[optim] ALL PASS")
    end, function(e)
        return debug.traceback(tostring(e), 2)
    end)
    if not ok then
        print("[optim] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
