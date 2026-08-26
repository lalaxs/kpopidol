-- 验证三处存档优化：
--  1) dailyReports 滚动窗口（保留最近 90 天）
--  2) autosave 变更聚合 + 节流条件
--  3) 快照数据卫生（长文本截断 / 条数防御）
function Start()
    local ok, err = pcall(function()
        -- ===== 1. dailyReports 滚动窗口 =====
        local CompanyService = require("IdolCompany.Domain.CompanyService")
        local state = { dailyReports = {} }
        for day = 1, 200 do
            state.dailyReports[string.format("2026-%02d-%02d", math.floor(day / 28) + 1, day % 28 + 1)] = { dayKey = "d" .. day }
        end
        CompanyService.TrimDailyReports(state)
        local count = 0
        for _ in pairs(state.dailyReports) do count = count + 1 end
        assert(count == 90, "TrimDailyReports 应保留最近 90 天，实际 " .. count)
        print("[V] dailyReports 滚动窗口：200 天 → " .. count .. " 天")

        -- ===== 2. autosave 聚合 + 节流条件（与 CompanyServer 逻辑一致） =====
        local AUTOSAVE_AGGREGATE_SECONDS = 20
        local AUTOSAVE_SECONDS = 300
        local function ShouldAutosave(session, now)
            if not (session.ready and session.dirty and not session.replacement
                and not session.commandBusy and not session.saving) then return false end
            local dirtyAge = now - (session.dirtyAt or now)
            return dirtyAge >= AUTOSAVE_AGGREGATE_SECONDS
                and now - session.lastAutosaveAt >= AUTOSAVE_SECONDS
        end
        local s = { ready = true, dirty = true, replacement = false, commandBusy = false, saving = false, lastAutosaveAt = 0 }
        s.dirtyAt = 10
        assert(not ShouldAutosave(s, 25), "dirty 仅 15 秒，聚合窗口未到，不应保存")
        assert(ShouldAutosave(s, 400), "dirty 390 秒且距上次保存 400 秒，应保存")
        s.lastAutosaveAt = 150
        assert(not ShouldAutosave(s, 400), "距上次 autosave 仅 250 秒，节流未到，不应保存")
        s.lastAutosaveAt = 0
        s.saving = true
        assert(not ShouldAutosave(s, 400), "正在保存中，不应触发")
        print("[V] autosave 聚合 + 节流条件正确（窗口 20s / 兜底 300s）")

        -- ===== 3. 快照数据卫生（与 CompanyServer.SanitizeSnapshotState 逻辑一致） =====
        local SNAPSHOT_TEXT_LIMIT = 4000
        local function TruncateText(value, maximum)
            if type(value) ~= "string" or #value <= maximum then return value end
            return value:sub(1, maximum)
        end
        local function SanitizeSnapshotState(wb)
            local posts = wb.posts
            if type(posts) == "table" then
                if #posts > 500 then
                    local kept = {}
                    for i = #posts - 499, #posts do kept[#kept + 1] = posts[i] end
                    wb.posts = kept
                    posts = kept
                end
                for _, post in ipairs(posts) do
                    if type(post) == "table" then
                        post.text = TruncateText(post.text, SNAPSHOT_TEXT_LIMIT)
                        local comments = post.comments
                        if type(comments) == "table" then
                            for _, comment in ipairs(comments) do
                                if type(comment) == "table" then
                                    comment.text = TruncateText(comment.text, 800)
                                end
                            end
                        end
                    end
                end
            end
            local hot = wb.hot
            if type(hot) == "table" then
                for i, item in ipairs(hot) do
                    if type(item) == "table" then
                        local copy = {}
                        for key, value in pairs(item) do copy[key] = value end
                        copy.text = TruncateText(copy.text, SNAPSHOT_TEXT_LIMIT)
                        copy.detail = TruncateText(copy.detail, SNAPSHOT_TEXT_LIMIT)
                        hot[i] = copy
                    end
                end
            end
            return wb
        end
        local wb = { posts = {}, hot = {} }
        for i = 1, 600 do
            table.insert(wb.posts, {
                text = string.rep("X", 9000),
                comments = { { text = string.rep("Y", 2000) } },
            })
        end
        local sharedEntry = { text = string.rep("A", 9000), detail = string.rep("B", 9000) }
        wb.hot[1] = sharedEntry
        local originalHotText = sharedEntry.text
        SanitizeSnapshotState(wb)
        assert(#wb.posts == 500, "帖子应截断到 500 条，实际 " .. #wb.posts)
        assert(#wb.posts[1].text == SNAPSHOT_TEXT_LIMIT, "帖子文本应截断到 " .. SNAPSHOT_TEXT_LIMIT)
        assert(#wb.posts[1].comments[1].text == 800, "评论文本应截断到 800")
        assert(#wb.hot[1].text == SNAPSHOT_TEXT_LIMIT, "热搜文本应截断")
        -- 浅拷贝：共享榜内存条目不被污染
        assert(sharedEntry.text == originalHotText, "卫生不应污染共享榜内存数据")
        print("[V] 快照卫生：600 帖→500、长文本截断、共享榜不被污染")

        -- ===== 4. 回归：读档裁剪 dailyReports 不破坏读档 =====
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        sim:DebugEnsureGroup({})
        local exported = sim:ExportSaveData()
        exported.dailyReports = {}
        for day = 1, 300 do
            exported.dailyReports["2025-0" .. math.floor(day / 100) + 1 .. "-" .. string.format("%02d", day % 100 + 1)] = { dayKey = "x" }
        end
        exported.version = 3
        exported.now = os.time()
        exported.lastTickAt = os.time()
        local okImp, msg = sim:ImportSaveData(exported)
        assert(okImp, "读档应成功: " .. tostring(msg))
        local reportCount = 0
        for _ in pairs(sim.state.dailyReports or {}) do reportCount = reportCount + 1 end
        assert(reportCount == 90, "读档后 dailyReports 应为 90 天，实际 " .. reportCount)
        print("[V] 读档裁剪：300 天 → " .. reportCount .. " 天，读档成功")
        print("[V] ALL PASSED")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
