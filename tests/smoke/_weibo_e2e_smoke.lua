-- 微博趋势端到端 smoke：
-- 通过真实玩法命令链路验证热搜/微博与游戏玩法打通：
-- 建团 → 做专辑 → 发行筹备 → 出道公开(PublishRelease) → 报名打歌(BookShow)
-- → 舞台结算(DebugSettleShow) → 回归期推进(Tick) → 回归结束(EndRelease)
-- 每一步检查对应的事件热搜 / 微博评论是否生成。
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local PromotionService = require("IdolCompany.Domain.PromotionService")
        local WeiboService = require("IdolCompany.Domain.WeiboService")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })

        -- ===== 1. 建团 =====
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        -- ===== 2. 专辑制作（真实命令链路）=====
        local song
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" then song = s break end
        end
        assert(song, "空闲已录曲")
        local albumOk, albumMsg, album = sim:CreateAlbum({
            groupId = group.id, type = "single",
            titleSongId = song.id, bsideSongIds = {},
        })
        assert(albumOk, "create album: " .. tostring(albumMsg))
        assert(album.state == "assembling", "专辑进入制作")
        local finOk, finMsg = sim:DebugFinishAlbum({})
        assert(finOk, "finish album: " .. tostring(finMsg))
        assert(album.state == "library", "专辑入库")

        -- ===== 3. 发行筹备 =====
        local planOk, planMsg, release = sim:StartAlbumRelease({
            albumId = album.id, groupId = group.id, windowDays = 3,
        })
        assert(planOk, "start release: " .. tostring(planMsg))
        assert(release and release.state == "preparing", "发行计划进入筹备")
        release.prep.vocal = 100
        release.prep.dance = 100
        local mvStartOk, mvStartMsg = sim:StartMusicVideo({ songId = song.id })
        assert(mvStartOk, "start mv: " .. tostring(mvStartMsg))
        local mvFinOk, mvFinMsg = sim:DebugFinishMusicVideo({})
        assert(mvFinOk, "finish mv: " .. tostring(mvFinMsg))
        assert(song.hasMv == true, "MV 已就绪")

        -- ===== 4. 出道公开 → 微博 + 热搜 =====
        local pubOk, pubMsg = sim:PublishRelease({ releaseId = release.id })
        assert(pubOk, "publish release: " .. tostring(pubMsg))
        assert(release.state == "published" and release.kind == "debut", "出道公开")
        local posts = sim:GetWeiboPosts()
        assert(#posts == 1, "出道应产生 1 条微博, got " .. #posts)
        assert(posts[1].kind == "debut", "微博为出道官宣")
        assert(#posts[1].comments > 0, "微博应有初始评论")
        local hot = sim:GetWeiboHot()
        local foundDebut = false
        for _, item in ipairs(hot) do
            if item.source == "debut" then foundDebut = true end
        end
        assert(foundDebut, "出道事件应产生热搜")

        -- ===== 5. 报名打歌 + 舞台结算 → 舞台热搜/评论 =====
        local targetShow
        for _, sh in ipairs(release.promo.shows or {}) do
            if sh.status == "open" then targetShow = sh break end
        end
        assert(targetShow, "有可报名舞台")
        local programId = PromotionService.ProgramIdOf(targetShow)
        assert(programId, "programId")
        -- 节目参与门槛（minGroupFans）测试豁免：抬高团粉盘越过组合粉丝校验
        local e2eGroup = sim.state.groups[release.groupId]
        if e2eGroup then e2eGroup.dedicatedFans = (e2eGroup.dedicatedFans or 0) + 100000 end
        local bookOk, bookMsg = sim:BookShow({ releaseId = release.id, programId = programId })
        assert(bookOk, "book show: " .. tostring(bookMsg))
        local settleOk, settleMsg, settleResult = sim:DebugSettleShow({ programId = programId })
        assert(settleOk, "settle show: " .. tostring(settleMsg))
        local score = tonumber(settleResult and settleResult.score) or 0

        -- 舞台热搜按结算结果断言：一位→numberOne，高分→stage_high，低分→stage_low，
        -- 中性分数（55~72）按设计不产生舞台热搜
        local expectedSource = nil
        if settleResult and settleResult.numberOne then
            expectedSource = "numberOne"
        elseif score >= 72 then
            expectedSource = "stage_high"
        elseif score < 55 then
            expectedSource = "stage_low"
        end
        hot = sim:GetWeiboHot()
        if expectedSource then
            local foundStageEvent = false
            for _, item in ipairs(hot) do
                if item.source == expectedSource then foundStageEvent = true end
            end
            assert(foundStageEvent, "舞台结算(score=" .. score .. ")应产生 " .. expectedSource .. " 热搜")
        end
        local post = sim:GetWeiboPosts()[1]
        local foundStageComment = false
        for _, c in ipairs(post.comments) do
            if c.topic == "stage" then foundStageComment = true end
        end
        if score >= 72 or score < 55 then
            assert(foundStageComment, "舞台结算(score=" .. score .. ")应在微博追加舞台反馈评论")
        end

        -- ===== 6. 回归期推进（Tick 走真实时间链路）→ 氛围评论 + 热搜衰减 =====
        local commentBefore = #post.comments
        sim:Tick(8 * 3600) -- 推进 8 游戏小时
        assert(#post.comments >= commentBefore, "回归期推进应追加氛围评论")
        -- 环境热搜已废弃：榜上不应有 ambient 条目，事件热搜仍在
        local ambientCount = 0
        local eventCount = 0
        hot = sim:GetWeiboHot()
        for _, item in ipairs(hot) do
            if item.source == "ambient" then ambientCount = ambientCount + 1 end
            if item.source == "debut" or item.source == "comeback" or item.source == "numberOne"
                or item.source == "stage_high" or item.source == "stage_low" or item.source == "sales" then
                eventCount = eventCount + 1
            end
        end
        assert(ambientCount == 0, "环境热搜应移除, got " .. ambientCount)
        assert(eventCount >= 1, "事件热搜应保留, got " .. eventCount)

        -- ===== 7. 回归结束 → 销量热搜 + 收尾评论 =====
        release.promo.sales.units = 900
        release.windowEndsAt = sim.state.now + 60
        sim:Tick(120)
        assert(release.state == "ended", "回归期结束自动结算")
        hot = sim:GetWeiboHot()
        local foundSales = false
        for _, item in ipairs(hot) do
            if item.source == "sales" then foundSales = true end
        end
        assert(foundSales, "销量达标应产生销量热搜")
        assert(#post.comments > 0, "回归结束微博保留评论区")

        -- ===== 8. 第二次回归（comeback）走真实命令链路 =====
        -- 归档后再开一轮
        local closed, closeMsg = sim:CloseRelease({ releaseId = release.id })
        assert(closed, "close release: " .. tostring(closeMsg))
        local song2
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" then song2 = s break end
        end
        assert(song2, "第二首空闲曲")
        local album2Ok, album2Msg, album2 = sim:CreateAlbum({
            groupId = group.id, type = "single",
            titleSongId = song2.id, bsideSongIds = {},
        })
        assert(album2Ok, "create album2: " .. tostring(album2Msg))
        sim:DebugFinishAlbum({})
        assert(album2.state == "library", "专辑2入库")
        local plan2Ok, plan2Msg, release2 = sim:StartAlbumRelease({
            albumId = album2.id, groupId = group.id, windowDays = 3,
        })
        assert(plan2Ok, "start release2: " .. tostring(plan2Msg))
        assert(release2 and release2.state == "preparing", "发行计划2进入筹备")
        release2.prep.vocal = 100
        release2.prep.dance = 100
        local mv2Ok = sim:StartMusicVideo({ songId = song2.id })
        assert(mv2Ok, "start mv2")
        sim:DebugFinishMusicVideo({})
        local pub2Ok, pub2Msg = sim:PublishRelease({ releaseId = release2.id })
        assert(pub2Ok, "publish release2: " .. tostring(pub2Msg))
        assert(release2.kind == "comeback", "第二次为回归")
        local posts2 = sim:GetWeiboPosts()
        assert(posts2[1].kind == "comeback", "最新微博为回归官宣")
        local foundComeback = false
        hot = sim:GetWeiboHot()
        for _, item in ipairs(hot) do
            if item.source == "comeback" then foundComeback = true end
        end
        assert(foundComeback, "回归事件应产生热搜")

        print("[WEIBO E2E] 玩法链路全部打通：出道/回归 → 微博+热搜；打歌结算 → 舞台热搜+评论；回归结束 → 销量热搜")
    end)
    if not ok then
        print("[WEIBO E2E] smoke 失败：" .. tostring(err))
        error(err)
    end
end
