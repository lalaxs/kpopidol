-- 探针：复现公司微博详情页评论生成流程，定位「只显示 3 条评论」
--  1) BootstrapNewGame + DebugEnsureGroup
--  2) 构造已发布回归（含主打歌）→ OnReleasePublished 生成微博与初始评论
--  3) EnsurePostComments(post, 20) 补齐（详情页同款调用）
--  4) 打印各阶段评论数与讨论串产出
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local WeiboService = require("IdolCompany.Domain.WeiboService")
        local Time = require("IdolCompany.Core.Time")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local okGroup, groupMessage = sim:DebugEnsureGroup({})
        assert(okGroup, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")
        group.debuted = true

        -- 构造主打歌 + 已发布回归
        local song = {
            id = "song_probe_1", title = "探针主打", groupId = group.id,
            quality = 82, emergenceBonus = 16,
            dims = { vocal = 80, dance = 76, rap = 60, look = 84, stage = 78 },
            state = "done",
        }
        sim.state.songs[song.id] = song
        local release = {
            id = "rel_weibo_probe", kind = "comeback", title = "探针专辑",
            groupId = group.id, state = "published",
            windowDays = 3, publishedAt = sim.state.now,
            windowEndsAt = sim.state.now + 3 * Time.DAY,
            prep = { vocal = 72, dance = 66 }, parts = {},
            titleSongId = song.id,
        }
        for _, idolId in ipairs(group.memberIds) do
            release.parts[idolId] = math.floor(100 / #group.memberIds)
        end
        sim.state.releases[release.id] = release
        release.promo = {
            sales = { units = 0, revenue = 0 }, comments = {}, _commentAcc = 0, salesMul = 1,
            stage = { sessions = 0, heat = 0, fanGain = 0, numberOnes = 0 },
        }

        local post = WeiboService.OnReleasePublished(sim, release)
        assert(post, "OnReleasePublished 应生成微博")
        print("[PROBE] kind=" .. tostring(post.kind) .. " 初始评论数=" .. #post.comments)

        -- 详情页同款补齐
        sim:EnsureWeiboPostComments(post, 20)
        print("[PROBE] EnsurePostComments(20) 后评论数=" .. #post.comments)

        -- 直接看讨论串产出（与 EnsurePostComments 内部一致的伪条目）
        local pseudoItem = {
            kind = (post.kind == "show" and (post.source == "stage_low" and "stage_low" or "stage_high"))
                or (post.kind == "magazine" and "magazine")
                or (post.kind == "debut" and "debut")
                or (post.kind == "comeback" and "comeback") or "default",
            source = post.source, groupId = post.groupId, releaseId = post.releaseId,
            songId = post.songId, groupName = post.groupName, songTitle = post.songTitle,
            albumTitle = post.albumTitle, groupStyle = post.groupStyle, memberName = post.memberName,
            tone = post.tone or "good", feedback = post.feedback,
            heat = math.max(1, math.floor((post.likes or 6000) / 100)),
        }
        local thread = sim:EnsureWeiboTopicThread(pseudoItem)
        print("[PROBE] 讨论串条数=" .. #thread)
        for i, c in ipairs(thread) do
            print(string.format("[PROBE][thread] %02d [%s][%s] %s", i, tostring(c.tone), tostring(c.topic), tostring(c.text)))
        end
        for i, c in ipairs(post.comments) do
            print(string.format("[PROBE][post] %02d [%s][%s] %s", i, tostring(c.tone), tostring(c.topic), tostring(c.text)))
        end
    end)
    if not ok then print("[PROBE][ERROR] " .. tostring(err)) end
    engine:Exit()
end
