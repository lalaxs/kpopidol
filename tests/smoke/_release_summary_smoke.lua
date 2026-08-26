-- 回归详情报告 smoke：验证 EndRelease 聚合 shows/memberStats/stageFee/breakdown 进 summary
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local PromotionService = require("IdolCompany.Domain.PromotionService")
        local Time = require("IdolCompany.Core.Time")

        local sim = SimulationFacade.New()
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local groups = sim:GetGroups()
        local group = groups[1]
        assert(group, "group")

        -- 从 debug seed 取一首空闲已录曲作为主打
        local song
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" then
                song = s
                break
            end
        end
        assert(song, "idle song")

        local memberIds = group.memberIds
        assert(#memberIds >= 2, "members >= 2")

        -- 构造已发布回归期（跳过真实模拟，直接填充回归期产生的数据）
        local release = {
            id = "release_test_1",
            groupId = group.id,
            type = "single",
            title = "测试回归",
            windowDays = 3,
            prepFee = 500,
            titleSongId = song.id,
            bsideSongIds = {},
            parts = { [memberIds[1]] = 60, [memberIds[2]] = 40 },
            prep = { vocal = 100, dance = 90 },
            state = "published",
            kind = "comeback",
            publishedAt = 1000000,
            windowEndsAt = 1000000 + 3 * 3600,
            promo = {
                shows = {
                    {
                        id = "show_1",
                        name = "音乐银行",
                        category = "music_show",
                        startAt = 1000000 + 3600,
                        status = "done",
                        feePaid = 100,
                        result = {
                            score = 80,
                            rank = 1,
                            total = 8,
                            numberOne = true,
                            stageFans = 300,
                            members = {
                                { idolId = memberIds[1], name = "成员A", part = 60, completion = 90, fanGain = 120 },
                                { idolId = memberIds[2], name = "成员B", part = 40, completion = 80, fanGain = 80 },
                            },
                        },
                    },
                    {
                        id = "show_2",
                        name = "音乐中心",
                        category = "music_show",
                        startAt = 1000000 + 2 * 3600,
                        status = "done",
                        feePaid = 100,
                        result = {
                            score = 70,
                            rank = 3,
                            total = 8,
                            numberOne = false,
                            stageFans = 200,
                            members = {
                                { idolId = memberIds[1], name = "成员A", part = 60, completion = 85, fanGain = 100 },
                                { idolId = memberIds[2], name = "成员B", part = 40, completion = 75, fanGain = 60 },
                            },
                        },
                    },
                },
                sales = { units = 1200, revenue = 8400 },
                stage = { sessions = 2, numberOnes = 1, fanGain = 500, heat = 88 },
                comments = { { text = "好听" } },
                memberReports = {},
                booked = {},
            },
        }
        -- memberReports 存的是每场 show.result
        for _, sh in ipairs(release.promo.shows) do
            table.insert(release.promo.memberReports, sh.result)
        end
        sim.state.releases[release.id] = release
        group.currentReleaseId = release.id -- 与真实流程 StartAlbumRelease 设置的占用一致

        PromotionService.EndRelease(sim, release, "回归期结束")
        local s = release.summary
        assert(s, "summary")
        assert(release.state == "ended", "state ended")

        -- shows 聚合
        assert(#s.shows == 2, "shows count: " .. tostring(#s.shows))
        assert(s.shows[1].name == "音乐银行" and s.shows[1].numberOne == true, "show1 明细")
        assert(s.shows[2].rank == 3, "show2 rank")
        assert(s.stageFee == 200, "stageFee: " .. tostring(s.stageFee))

        -- memberStats 聚合
        local stats = {}
        for _, m in ipairs(s.memberStats or {}) do stats[m.idolId] = m end
        local a = stats[memberIds[1]]
        local b = stats[memberIds[2]]
        assert(a and b, "memberStats 覆盖所有成员")
        assert(a.completionAvg == 88, "a avg: " .. tostring(a.completionAvg)) -- (90+85)/2=87.5 → 88
        assert(a.fanGain == 220, "a fan: " .. tostring(a.fanGain))
        assert(a.shows == 2, "a shows")
        assert(b.completionAvg == 78, "b avg: " .. tostring(b.completionAvg)) -- (80+75)/2=77.5 → 78
        assert(b.fanGain == 140, "b fan: " .. tostring(b.fanGain))

        -- breakdown 与成本
        local bd = s.breakdown or {}
        assert(bd.cost.prepFee == 500, "prepFee")
        assert(bd.cost.stageFee == 200, "stageFee breakdown")
        local totalCost = 500 + 200 + (bd.cost.payroll or 0)
        assert(s.costEst == totalCost, "costEst == 成本合计")
        assert(s.net == s.revenue - totalCost, "net == 收入-成本")

        -- GetReleaseArchive
        local archive = sim:GetReleaseArchive()
        assert(#archive == 1 and archive[1].id == release.id, "回归档案收录")

        -- ===== 状态流转闭环：回归结算 → 回归结束 → 下一轮筹备 =====
        -- 1) 结算后 currentReleaseId 保留（组合停留在「回归结算」状态）
        assert(group.currentReleaseId == release.id, "结算后 currentReleaseId 保留（回归结算状态）")

        -- 2) 未归档时无法开始下一轮发行
        local AlbumService = require("IdolCompany.Domain.AlbumService")
        local albumOk, albumMsg, album = sim:CreateAlbum({
            groupId = group.id, type = "single",
            titleSongId = song.id, bsideSongIds = {},
        })
        assert(albumOk, "create album: " .. tostring(albumMsg))
        sim.state.now = sim.state.now + 3 * Time.HOUR
        AlbumService.AdvanceAssembling(sim)
        assert(album.state == "library", "专辑已入库")
        local blocked, blockMsg = sim:StartAlbumRelease({ albumId = album.id, groupId = group.id, windowDays = 3 })
        assert(not blocked, "未归档应阻塞下一轮: " .. tostring(blockMsg))
        assert(string.find(tostring(blockMsg), "回归结算"), "阻塞文案含回归结算: " .. tostring(blockMsg))

        -- 3) 回归结束（归档）
        local closed, closeMsg = sim:CloseRelease({ releaseId = release.id })
        assert(closed, "close release: " .. tostring(closeMsg))
        assert(group.currentReleaseId == nil, "归档后 currentReleaseId 清空")
        local closedAgain, againMsg = sim:CloseRelease({ releaseId = release.id })
        assert(not closedAgain, "重复归档应失败: " .. tostring(againMsg))

        -- 4) 归档后可开始下一轮发行筹备
        local started2, startMsg2, secondRelease = sim:StartAlbumRelease({ albumId = album.id, groupId = group.id, windowDays = 3 })
        assert(started2, "归档后可开始下一轮: " .. tostring(startMsg2))
        assert(group.currentReleaseId == album.releaseId, "进入下一轮发行筹备")

        -- ===== 调试功能验证 =====
        -- 一键资金
        local cashBefore = sim.state.resources.cash
        local cashOk, cashMsg = sim:DebugAddCash({ amount = 1000000 })
        assert(cashOk, "debug cash: " .. tostring(cashMsg))
        assert(sim.state.resources.cash == cashBefore + 1000000, "资金增加 100 万")

        -- 快速完成专辑制作
        local idleSong2
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" then idleSong2 = s break end
        end
        assert(idleSong2, "找到第二首空闲已录曲")
        local album2Ok, album2Msg, album2 = sim:CreateAlbum({
            groupId = group.id, type = "single",
            titleSongId = idleSong2.id, bsideSongIds = {},
        })
        assert(album2Ok, "create album2: " .. tostring(album2Msg))
        assert(album2.state == "assembling", "专辑进入制作中")
        local finOk, finMsg = sim:DebugFinishAlbum({})
        assert(finOk, "debug finish album: " .. tostring(finMsg))
        assert(album2.state == "library", "专辑制作已跳过，入库")

        -- 跳过当前房间的训练（prep_vocal 结算并释放成员）
        local targetIdol = sim.state.idols[memberIds[1]]
        local prepBefore = secondRelease.prep.vocal or 0
        targetIdol.roomId = "practice_1"
        targetIdol.status = "training"
        local sched = {
            id = "sched_test_1",
            kind = "practice",
            idolIds = { memberIds[1] },
            roomId = "practice_1",
            target = "prep_vocal",
            intensity = "normal",
            startedAt = sim.state.now,
            endsAt = sim.state.now + 2 * Time.HOUR,
            releaseId = secondRelease.id,
            teacherMul = 1,
            groupId = group.id,
            lesson = false,
            prep = true,
        }
        table.insert(sim.state.schedules, sched)
        local skipOk, skipMsg, skipResult = sim:DebugSkipTraining({})
        assert(skipOk, "debug skip training: " .. tostring(skipMsg))
        assert(skipResult.count == 1, "跳过 1 项日程")
        assert(secondRelease.prep.vocal > prepBefore, "筹备演唱训练已结算")
        assert(targetIdol.status == "idle", "成员已释放")
        local stillRunning = false
        for _, s2 in ipairs(sim.state.schedules) do
            if s2.id == "sched_test_1" then stillRunning = true break end
        end
        assert(not stillRunning, "日程已移除")

        -- 完成 MV 拍摄
        local mvSong
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" and not (s.hasMv == true or s.mvState == "ready") then
                mvSong = s
                break
            end
        end
        assert(mvSong, "找到可拍 MV 的已录曲")
        local mvStartOk, mvStartMsg = sim:StartMusicVideo({ songId = mvSong.id })
        assert(mvStartOk, "start mv: " .. tostring(mvStartMsg))
        assert(mvSong.mvState == "shooting", "MV 进入拍摄")
        local mvOk, mvMsg = sim:DebugFinishMusicVideo({})
        assert(mvOk, "debug finish mv: " .. tostring(mvMsg))
        assert(mvSong.hasMv == true and mvSong.mvState == "ready", "MV 拍摄完成")

        -- 联机适配器仅允许已连接后的远程命令
        local RemoteCompanySessionAdapter = require("IdolCompany.Session.RemoteCompanySessionAdapter")
        local remote = RemoteCompanySessionAdapter.New()
        assert(not remote:CanExecute("DebugAddCash"), "联机适配器拒绝远程调试命令")
        assert(not remote:CanExecute("SwitchStartMode"), "联机适配器拒绝远程切换开局模式")
        assert(not remote:CanExecute("DebugAddSpeedUpItems"), "联机适配器拒绝远程发放加速券")
        assert(not remote:CanExecute("DebugUnknown"), "未知调试命令被拒绝")
        local execOk, execMessage = remote:Execute("DebugAddCash", { amount = 100 }, function() end)
        assert(not execOk and execMessage == "经营服务器尚未就绪，请等待连接恢复。", "未连接时不执行本地命令")

        print("[RELEASE SUMMARY SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[RELEASE SUMMARY SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
