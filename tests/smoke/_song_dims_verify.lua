-- 验证：歌曲维度组合反馈（song_dims）—— 记忆点×旋律矛盾组合 → 针对性评论
-- 用例1：hook 高 + melody 低 → 评论表达「很洗脑，但是不好听」
-- 用例2：hook 低 → 评论表达「没什么记忆点」
-- 以及歌词/编曲独立维度、均衡兜底、讨论串内并行出现
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Catalogs = require("IdolCompany.Data.Catalogs")
        local WeiboService = require("IdolCompany.Domain.WeiboService")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local state = sim.state

        -- ===== 1. DimsFeedbackKeys 分档验证 =====
        local cases = {
            { dims = { melody = 45, lyric = 60, arrange = 60, hook = 85 }, want = "hook_high_melody_low", label = "洗脑但不好听" },
            { dims = { melody = 55, lyric = 60, arrange = 60, hook = 50 }, want = "hook_low", label = "记忆点不够" },
            { dims = { melody = 85, lyric = 60, arrange = 60, hook = 50 }, want = "melody_high_hook_low", label = "旋律好但副歌弱" },
            { dims = { melody = 85, lyric = 60, arrange = 60, hook = 85 }, want = "hook_high_melody_high", label = "又洗脑又好听" },
            { dims = { melody = 80, lyric = 85, arrange = 50, hook = 65 }, want = "lyric_high", label = "歌词好" },
            { dims = { melody = 60, lyric = 45, arrange = 50, hook = 65 }, want = "lyric_low", label = "歌词差" },
            { dims = { melody = 55, lyric = 60, arrange = 85, hook = 65 }, want = "arrange_high", label = "编曲好" },
            { dims = { melody = 60, lyric = 60, arrange = 45, hook = 65 }, want = "arrange_low", label = "编曲差" },
            { dims = { melody = 60, lyric = 62, arrange = 60, hook = 63 }, want = "balanced", label = "中庸" },
        }
        for _, c in ipairs(cases) do
            local keys = Catalogs.DimsFeedbackKeys(c.dims)
            local found = false
            for _, k in ipairs(keys) do
                if k == c.want then found = true end
            end
            assert(found, "DimsFeedbackKeys 期望含 " .. c.want .. " 实际 " .. table.concat(keys, ","))
            print("[VERIFY] 分档 OK: " .. c.label .. " -> " .. table.concat(keys, ","))
        end

        -- ===== 2. 讨论串中 song_dims 评论生成 =====
        local song
        for _, s in pairs(state.songs) do
            if s.state == "library_idle" then song = s break end
        end
        assert(song, "空闲已录曲")

        -- 场景 A：hook 高 + melody 低（用户用例2：很洗脑但不好听）
        song.dims = { melody = 45, lyric = 70, arrange = 70, hook = 85 }
        song.quality = (45 + 70 + 70 + 85) / 4
        local wb = state.weibo
        assert(wb, "weibo state")
        local entryA = WeiboService.ApplyHotEntry(wb, {
            text = "测试曲全网安利",
            heat = 80,
            source = "song_hot",
            kind = "song_hot",
            at = state.now,
            songId = song.id,
            songTitle = song.title,
            groupName = "测试团",
            feedback = {
                qualityBand = "mid",
                emergenceBand = "miss",
                dimsPoolKeys = Catalogs.DimsFeedbackKeys(song.dims),
            },
        })
        assert(entryA, "热搜入榜A")
        local sawWashbrain, sawOther = false, false
        for attempt = 1, 8 do
            entryA.thread = nil
            local thread = WeiboService.EnsureTopicThread(sim, entryA)
            for _, c in ipairs(thread) do
                if c.topic == "song_dims" then
                    sawWashbrain = sawWashbrain or c.text:find("洗脑", 1, true) ~= nil
                    sawOther = true
                end
            end
        end
        print("[VERIFY] 场景A(洗脑但不好听): 出现song_dims评论=" .. tostring(sawOther) .. " 含「洗脑」=" .. tostring(sawWashbrain))
        assert(sawOther, "场景A 应出现 song_dims 评论")
        assert(sawWashbrain, "场景A 评论应表达「洗脑」")

        -- 场景 B：hook 低（用户用例1：没什么记忆点）
        song.dims = { melody = 60, lyric = 62, arrange = 60, hook = 50 }
        song.quality = (60 + 62 + 60 + 50) / 4
        local entryB = WeiboService.ApplyHotEntry(wb, {
            text = "测试曲2全网安利",
            heat = 80,
            source = "song_hot",
            kind = "song_hot",
            at = state.now,
            songId = song.id,
            songTitle = song.title,
            groupName = "测试团",
            feedback = {
                qualityBand = "mid",
                emergenceBand = "miss",
                dimsPoolKeys = Catalogs.DimsFeedbackKeys(song.dims),
            },
        })
        assert(entryB, "热搜入榜B")
        local sawMemory = false
        for attempt = 1, 8 do
            entryB.thread = nil
            local thread = WeiboService.EnsureTopicThread(sim, entryB)
            for _, c in ipairs(thread) do
                if c.topic == "song_dims" then
                    sawMemory = sawMemory or (c.text:find("记忆点", 1, true) ~= nil)
                end
            end
        end
        print("[VERIFY] 场景B(记忆点不够): 出现含「记忆点」的song_dims评论=" .. tostring(sawMemory))
        assert(sawMemory, "场景B 评论应表达「记忆点」")

        -- 场景 C：与 quality 分档并行（同一讨论串可同时出现 song_review + song_dims）
        song.dims = { melody = 45, lyric = 70, arrange = 70, hook = 85 }
        song.quality = (45 + 70 + 70 + 85) / 4
        local entryC = WeiboService.ApplyHotEntry(wb, {
            text = "测试曲3全网安利",
            heat = 80,
            source = "song_hot",
            kind = "song_hot",
            at = state.now,
            songId = song.id,
            songTitle = song.title,
            groupName = "测试团",
            feedback = {
                qualityBand = "weak",
                emergenceBand = "miss",
                dimsPoolKeys = Catalogs.DimsFeedbackKeys(song.dims),
            },
        })
        local sawReview, sawDims = false, false
        for attempt = 1, 10 do
            entryC.thread = nil
            local thread = WeiboService.EnsureTopicThread(sim, entryC)
            for _, c in ipairs(thread) do
                if c.topic == "song_review" then sawReview = true end
                if c.topic == "song_dims" then sawDims = true end
            end
        end
        print("[VERIFY] 场景C(并行): song_review出现=" .. tostring(sawReview) .. " song_dims出现=" .. tostring(sawDims))
        assert(sawReview and sawDims, "场景C 两类评论应并行出现")

        print("[VERIFY] PASS 歌曲维度组合反馈全部通过")
    end)
    if not ok then
        print("[VERIFY] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
