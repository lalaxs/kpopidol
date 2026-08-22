-- 未录音可拍 MV smoke：
-- 摄影棚候选曲不再要求先录音：筹备中专辑的未录音曲目可出现在「可拍摄曲目」，
-- StartMusicVideo 可直接拍摄；拍完后仍可继续录音（两轨并行筹备）。
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Time = require("IdolCompany.Core.Time")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        -- 复制一首已录曲为「未录音」demo 曲并组盘入库
        local seedSong
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" then seedSong = s break end
        end
        assert(seedSong, "seed song")
        local demo = {}
        for k, v in pairs(seedSong) do demo[k] = v end
        demo.id = "song_mv_no_record"
        demo.title = "先拍MV后录音"
        demo.state = "demo_ready"   -- 未录音
        demo.recordedAt = nil
        demo.hasMv = false
        demo.mvState = nil
        sim.state.songs[demo.id] = demo

        local albumOk, albumMsg, album = sim:CreateAlbum({
            groupId = group.id, type = "single",
            titleSongId = demo.id, bsideSongIds = {},
        })
        assert(albumOk, "create album: " .. tostring(albumMsg))
        local finOk, finMsg = sim:DebugFinishAlbum({})
        assert(finOk, "finish album: " .. tostring(finMsg))
        assert(album.state == "library", "专辑入库")

        -- 1) 摄影棚候选曲应包含未录音曲目
        local candidates = sim:GetMvCandidateSongs(group.id)
        local found = false
        for _, s in ipairs(candidates) do
            if s.id == demo.id then found = true end
        end
        assert(found, "未录音曲目应出现在摄影棚候选（可拍摄曲目）中")
        print("[MV_NO_RECORD] 未录音曲目已出现在摄影棚候选列表")

        -- 2) 未录音也可直接开拍 MV（先整团放入摄影棚）
        local placed, placeMsg = sim:PlaceMembersInRoom({ roomId = "studio", groupId = group.id, studioZone = "mv" })
        assert(placed, "把团放入摄影棚: " .. tostring(placeMsg))
        local mvOk, mvMsg = sim:StartMusicVideo({ songId = demo.id })
        assert(mvOk, "未录音曲目应可直接拍 MV: " .. tostring(mvMsg))
        assert(demo.mvState == "shooting", "MV 进入拍摄")
        assert(demo.recordedAt == nil, "MV 拍摄不影响录音状态（仍未录音）")
        -- 开拍后摄影棚成员被标记为忙碌占用（安排了事情）
        for _, idolId in ipairs(group.memberIds or {}) do
            local idol = sim.state.idols[idolId]
            assert(idol.studioBusyUntil and idol.studioBusyUntil > sim.state.now, "摄影棚成员应标记忙碌")
            assert(idol.studioBusyLabel == "拍MV", "忙碌标签应为拍MV")
        end
        print("[MV_NO_RECORD] 未录音曲目直接开拍 MV 成功，摄影棚成员已标记忙碌")

        -- 3) 拍摄中曲目不再出现在候选（防重复）
        candidates = sim:GetMvCandidateSongs(group.id)
        for _, s in ipairs(candidates) do
            assert(s.id ~= demo.id, "拍摄中的曲目不应重复出现在候选")
        end
        print("[MV_NO_RECORD] 拍摄中曲目已从候选移除")

        -- 4) 拍完 MV 后：MV 就绪、成员忙碌释放，但曲目仍未录音，可继续走录音
        sim:Tick((6 + 1) * Time.HOUR)
        assert(demo.hasMv == true and demo.mvState == "ready", "MV 拍摄完成")
        assert(demo.recordedAt == nil, "拍完 MV 后曲目仍未录音（两轨并行）")
        for _, idolId in ipairs(group.memberIds or {}) do
            local idol = sim.state.idols[idolId]
            assert(idol.studioBusyUntil == nil, "MV 完成后成员忙碌应释放")
        end
        local unrecorded = sim:GetUnrecordedAlbumSongs(group.id)
        local stillUnrecorded = false
        for _, s in ipairs(unrecorded) do
            if s.id == demo.id then stillUnrecorded = true end
        end
        assert(stillUnrecorded, "拍完 MV 后曲目仍应可录音（录音候选保留）")
        print("[MV_NO_RECORD] MV 就绪后成员忙碌释放，仍可继续录音（并行筹备）")

        print("[MV BEFORE RECORD SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[MV BEFORE RECORD SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
