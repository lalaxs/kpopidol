-- 删除歌曲 smoke：
-- 1. 删除空闲曲库歌曲（library_idle / demo_ready）成功，从 state.songs 移除，资金不退还；
-- 2. 已入专辑的歌曲不可删除（曲库也不展示）；
-- 3. 不存在的歌曲删除失败。
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local CompanyCommandGateway = require("IdolCompany.Net.CompanyCommandGateway")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local gateway = CompanyCommandGateway.New(sim)

        -- ===== 1. 删除空闲曲库歌曲：成功 + 资金不变 =====
        local idleSong
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" and not s.ownerAlbumId then idleSong = s break end
        end
        assert(idleSong, "开局应有空闲曲库歌曲")
        local cashBefore = sim.state.resources.cash
        local okCmd, msgCmd, result = gateway:Execute("DeleteSong", { songId = idleSong.id })
        assert(okCmd, "DeleteSong 命令执行失败: " .. tostring(msgCmd))
        assert(sim.state.songs[idleSong.id] == nil, "歌曲应从曲库移除")
        assert(sim.state.resources.cash == cashBefore, "删除不应退还资金")
        assert(result and result.id == idleSong.id, "应返回被删歌曲信息")
        print("[DELETE_SONG] 删除空闲歌曲《" .. tostring(idleSong.title) .. "》成功，资金不变")

        -- ===== 2. 已入专辑歌曲不可删除 =====
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")
        local seedSong
        for _, s in pairs(sim.state.songs) do
            if s.state == "library_idle" and not s.ownerAlbumId then seedSong = s break end
        end
        assert(seedSong, "seed song")
        local albumOk, albumMsg = sim:CreateAlbum({
            groupId = group.id, type = "single",
            titleSongId = seedSong.id, bsideSongIds = {},
        })
        assert(albumOk, "create album: " .. tostring(albumMsg))
        assert(seedSong.state == "locked_in_album", "组盘后歌曲应锁定入专辑")
        local okRej, msgRej = gateway:Execute("DeleteSong", { songId = seedSong.id })
        assert(not okRej, "已入专辑的歌曲不应能删除")
        assert(sim.state.songs[seedSong.id] ~= nil, "已入专辑歌曲应保留")
        print("[DELETE_SONG] 已入专辑歌曲不可删除：" .. tostring(msgRej))

        -- ===== 3. 删除 demo_ready（制作完待录音）空闲曲 =====
        local demoSong
        for _, s in pairs(sim.state.songs) do
            if s.state == "demo_ready" and not s.ownerAlbumId then demoSong = s break end
        end
        if demoSong then
            local okDemo, msgDemo = gateway:Execute("DeleteSong", { songId = demoSong.id })
            assert(okDemo, "demo_ready 歌曲应可删除: " .. tostring(msgDemo))
            assert(sim.state.songs[demoSong.id] == nil, "demo_ready 歌曲应从曲库移除")
            print("[DELETE_SONG] demo_ready 空闲曲可删除")
        else
            print("[DELETE_SONG] 开局无 demo_ready 曲，跳过该断言")
        end

        -- ===== 4. 不存在的歌曲删除失败 =====
        local okNone, msgNone = gateway:Execute("DeleteSong", { songId = "song_not_exist" })
        assert(not okNone, "不存在的歌曲应删除失败")
        print("[DELETE_SONG] 不存在的歌曲删除失败：" .. tostring(msgNone))

        print("[DELETE SONG SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[DELETE SONG SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
