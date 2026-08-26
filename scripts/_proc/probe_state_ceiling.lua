-- 极端上限测量：把所有集合填到上限，验证存档理论上限
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local MathUtil = require("IdolCompany.Core.MathUtil")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        sim:DebugEnsureGroup({})
        local state = sim.state

        -- 灌满微博流：500 帖 × 20 评论
        local wb = state.weibo
        for i = 1, 500 do
            local post = {
                id = "post_" .. i, kind = "social", source = "social",
                ownerId = sim.ownerId, groupId = "g1", groupName = "LUMEN ONE",
                text = "日常分享第" .. i .. "条，今天也是元气满满的一天！请多多支持我们组合的最新作品",
                at = state.now - i * 60, likes = 1000 + i, reposts = 200 + i,
                comments = {},
            }
            for c = 1, 20 do
                table.insert(post.comments, {
                    id = "cmt_" .. i .. "_" .. c,
                    text = "评论内容第" .. c .. "条，好喜欢好喜欢，永远支持你们！",
                    likes = 50, at = state.now - i * 60 + c,
                })
            end
            table.insert(wb.posts, post)
        end
        while #wb.posts > 500 do table.remove(wb.posts) end

        -- 灌满热搜：50 条（会截断到 30）
        for i = 1, 50 do
            table.insert(wb.hot, {
                id = "hot_" .. i, eventId = "e" .. i, text = "热搜话题" .. i .. "引发全网热议",
                heat = 100 - i, source = "event", at = state.now - i,
                groupName = "LUMEN ONE", detail = "营销号长文内容，包含大量细节描述和评价文字",
                tone = "good", ownerId = sim.ownerId,
            })
        end

        -- 大量歌曲 / 专辑 / 发行
        for i = 1, 200 do
            state.songs["song_" .. i] = {
                id = "song_" .. i, title = "歌曲标题" .. i, quality = 80,
                axes = { genreId = "pop" }, dims = { a = 1, b = 2, c = 3 },
                status = "completed", composer = "staff_1", lyricist = "staff_1",
                ownerGroupId = "g1", duration = 240, level = 5,
            }
        end
        for i = 1, 30 do
            local release = {
                id = "rel_" .. i, title = "专辑" .. i, state = "closed",
                type = "single", groupId = "g1", windowDays = 3,
                titleSongId = "song_1", bsideSongIds = {},
                promo = { comments = {}, summary = {} }, summary = { comments = {} },
                settledAt = state.now - i * 100000,
            }
            for c = 1, 10 do
                table.insert(release.promo.comments, {
                    id = "pc_" .. i .. "_" .. c, text = "回归宣传评论第" .. c .. "条",
                    likes = 10,
                })
                table.insert(release.summary.comments, {
                    id = "sc_" .. i .. "_" .. c, text = "结算评论第" .. c .. "条",
                    likes = 10,
                })
            end
            state.releases["rel_" .. i] = release
            state.albums["album_" .. i] = {
                id = "album_" .. i, title = "专辑" .. i, type = "single",
                groupId = "g1", releaseId = "rel_" .. i,
            }
        end
        -- 每日经营报告累积
        state.dailyReports = state.dailyReports or {}
        for i = 1, 200 do
            state.dailyReports["day_" .. i] = {
                day = i, fans = 10000 + i, revenue = 50000 + i,
                bestSong = "song_1", report = "当日经营报告内容摘要",
            }
        end

        local data = sim:ExportSaveData()
        local encoded = cjson.encode(data)
        print(string.format("[U] 极端上限存档: %d 字节 (%.1f KB, %.2f MB)", #encoded, #encoded / 1024, #encoded / 1048576))
        local wbE = cjson.encode(data.weibo)
        local songsE = cjson.encode(data.songs)
        local relE = cjson.encode(data.releases)
        print(string.format("[U]   weibo=%d B  songs=%d B  releases=%d B  albums=%d B  dailyReports=%d B",
            #wbE, #songsE, #relE, #cjson.encode(data.albums), #cjson.encode(data.dailyReports)))
        print("[U] DONE")
    end)
    if not ok then
        print("[U] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
