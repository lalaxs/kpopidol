-- _proc/hot_multi_check.lua — 多人共享热搜榜验证：
--   1. 两个玩家的事件提交到同一 GlobalHotBoard 共享榜（跨玩家竞争）
--   2. 不同玩家事件共存、按热度降序、榜容量竞争
--   3. 同事件重复提交只刷新热度不新增词条
--   4. 每个玩家本地冷却独立（A 的冷却不影响 B）
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/hot_multi_check.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local WeiboService = require("IdolCompany.Domain.WeiboService")
        local GlobalHotBoard = require("IdolCompany.Net.GlobalHotBoard")
        local Catalogs = require("IdolCompany.Data.Catalogs")
        local Schema = require("IdolCompany.Data.Schema")

        -- 正式开局无赠曲（CreateOfficialStartState 设计如此）：
        -- 为会话注入一首已录音空闲曲，作为发行计划的组盘素材
        local function InjectIdleSong(sim, title)
            local song = Schema.CreateSong({ title = title })
            sim.state.songs[song.id] = song
            return song
        end

        -- fake cloud：同步回调（BatchCommit/Set/Get/list:Get）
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

        -- 玩家 A：预告片 + 见面会
        local simA = SimulationFacade.New()
        simA:SetOwnerId("player_A")
        simA:SetHotSubmitter(function(sim, cand) return hotBoard:Submit(sim, cand) end)
        simA:SetHotBoardProvider(function() return hotBoard:GetEntries() end)
        simA:BootstrapNewGame({})
        local okA, gmsgA = simA:DebugEnsureGroup({})
        assert(okA, "A group: " .. tostring(gmsgA))
        local groupA = simA:GetGroups()[1]
        local songA = InjectIdleSong(simA, "Multi A Probe")
        local okPlanA, pmsgA = simA:CreateReleasePlan({
            groupId = groupA.id, type = "single", title = "Multi A",
            windowDays = 7, titleSongId = songA.id, bsideSongIds = {},
        })
        assert(okPlanA, "A plan: " .. tostring(pmsgA))
        simA:DebugAddPrep({ amount = 100 })

        -- 玩家 B：见面会 + 回归发布环境趋势
        local simB = SimulationFacade.New()
        simB:SetOwnerId("player_B")
        simB:SetHotSubmitter(function(sim, cand) return hotBoard:Submit(sim, cand) end)
        simB:SetHotBoardProvider(function() return hotBoard:GetEntries() end)
        simB:BootstrapNewGame({})
        local okB, gmsgB = simB:DebugEnsureGroup({})
        assert(okB, "B group: " .. tostring(gmsgB))
        local groupB = simB:GetGroups()[1]
        local songB = InjectIdleSong(simB, "Multi B Probe")
        local okPlanB, pmsgB = simB:CreateReleasePlan({
            groupId = groupB.id, type = "single", title = "Multi B",
            windowDays = 7, titleSongId = songB.id, bsideSongIds = {},
        })
        assert(okPlanB, "B plan: " .. tostring(pmsgB))
        simB:DebugAddPrep({ amount = 100 })

        -- A：teaser（首次保证触发），冷却内再次应被本地节流
        local defT = Catalogs.Activity("teaser")
        local schedT = {
            id = "sA1", kind = "activity", activityId = "teaser",
            scope = "group", groupId = groupA.id, idolIds = groupA.memberIds,
            startedAt = simA.state.now, endsAt = simA.state.now + 600,
        }
        WeiboService.OnActivitySettled(simA, schedT, defT, groupA)
        WeiboService.OnActivitySettled(simA, schedT, defT, groupA)

        -- B：fansign（首次保证触发）
        local defF = Catalogs.Activity("fansign")
        local schedF = {
            id = "sB1", kind = "activity", activityId = "fansign",
            scope = "group", groupId = groupB.id, idolIds = groupB.memberIds,
            startedAt = simB.state.now, endsAt = simB.state.now + 600,
        }
        WeiboService.OnActivitySettled(simB, schedF, defF, groupB)

        -- B：发布回归 + 环境趋势
        local releaseB = simB:GetActiveRelease(groupB.id)
        local okPubB, pubMsgB = simB:PublishRelease({ releaseId = releaseB.id })
        assert(okPubB, "B publish: " .. tostring(pubMsgB))
        WeiboService.AdvanceAmbientTrends(simB, 8)

        -- 1. 共享榜包含双方事件
        local entries = hotBoard:GetEntries()
        assert(#entries > 0, "shared board should have entries")
        local fromA, fromB = 0, 0
        for _, e in ipairs(entries) do
            if e.ownerId == "player_A" then fromA = fromA + 1 end
            if e.ownerId == "player_B" then fromB = fromB + 1 end
        end
        assert(fromA >= 1, "board should contain A events, got " .. fromA)
        assert(fromB >= 1, "board should contain B events, got " .. fromB)
        print("[hot_multi_check] 1. shared board A=" .. fromA .. " B=" .. fromB .. " total=" .. #entries)

        -- 2. 按热度降序
        local prev = math.huge
        for _, e in ipairs(entries) do
            local h = tonumber(e.heat) or 0
            assert(h <= prev, "board not sorted by heat desc (" .. tostring(h) .. " > " .. tostring(prev) .. ")")
            prev = h
        end
        print("[hot_multi_check] 2. heat desc order OK")

        -- 3. A 的 teaser 去重（重复提交只刷新，不新增）
        local aTeaser = 0
        for _, e in ipairs(entries) do
            if e.ownerId == "player_A" and (e.source == "teaser" or e.source == "teaser_bad") then
                aTeaser = aTeaser + 1
            end
        end
        assert(aTeaser <= 1, "A teaser should be deduped to 1, got " .. aTeaser)
        print("[hot_multi_check] 3. teaser dedup OK (" .. aTeaser .. ")")

        -- 4. 冷却独立：B 已做过 fansign，A 再触发 fansign 仍应提交
        local function CountFansign()
            local n = 0
            for _, e in ipairs(hotBoard:GetEntries()) do
                if e.source == "fansign" or e.source == "fansign_bad" then n = n + 1 end
            end
            return n
        end
        local beforeFansign = CountFansign()
        local defF2 = Catalogs.Activity("fansign")
        local schedF2 = {
            id = "sA2", kind = "activity", activityId = "fansign",
            scope = "group", groupId = groupA.id, idolIds = groupA.memberIds,
            startedAt = simA.state.now, endsAt = simA.state.now + 600,
        }
        WeiboService.OnActivitySettled(simA, schedF2, defF2, groupA)
        local afterFansign = CountFansign()
        assert(afterFansign > beforeFansign,
            "A fansign should submit independently of B cooldown (" .. afterFansign .. " vs " .. beforeFansign .. ")")
        print("[hot_multi_check] 4. per-player cooldown independent OK")

        -- 打印共享榜
        print("[hot_multi_check] final shared hot board:")
        for i, e in ipairs(hotBoard:GetEntries()) do
            print(string.format("  #%d [%s] %s owner=%s heat=%s", i, e.source, e.text, e.ownerId, tostring(e.heat)))
        end
        print("[hot_multi_check] ALL PASS")
    end)
    if not ok then
        print("[hot_multi_check] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
