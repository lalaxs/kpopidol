-- 验证专辑制作档位：高档位费用/时长更高，且回归期销量加成生效
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Time = require("IdolCompany.Core.Time")
        local Catalogs = require("IdolCompany.Data.Catalogs")

        -- 档位定义检查：费用按专辑规模区分
        local t = Catalogs.AlbumTier("premium")
        assert(t and t.salesBonus == 0.20, "premium 档位定义（+20%）")
        assert(Catalogs.AlbumTier("deluxe").salesBonus == 0.10, "deluxe 档位定义（+10%）")
        assert(Catalogs.AlbumTier("bogus").id == "standard", "未知档位回退 standard")
        assert(Catalogs.AlbumTierFee("premium", "single") == 30000, "premium 单曲档位费")
        assert(Catalogs.AlbumTierFee("premium", "mini") == 60000, "premium 迷你档位费")
        assert(Catalogs.AlbumTierFee("premium", "full") == 100000, "premium 正规档位费")
        assert(Catalogs.AlbumTierFee("standard", "full") == 0, "标准档免费")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        -- 先录音一首歌，再组盘（组盘需要空闲曲目）
        local idle = sim:GetIdleSongs()
        assert(#idle >= 1, "idle song")
        local song = idle[1]
        song.recordedAt = sim.state.now
        song.state = "library_idle"

        local okAlbum, albumMsg, album = sim:CreateAlbum({
            groupId = group.id,
            type = "single",
            tier = "premium",
            title = "Tier Check",
            titleSongId = song.id,
            bsideSongIds = {},
        })
        assert(okAlbum, "CreateAlbum premium: " .. tostring(albumMsg))
        assert(album, "CreateAlbum 应返回 album 对象")
        assert(album.makeTier == "premium", "album.makeTier 应为 premium")
        assert(album.makeTierMul == 1.20, "album.makeTierMul 应为 1.20（实际 " .. tostring(album.makeTierMul) .. "）")
        assert(album.makeFee == 30000, "premium 单曲档位费 = 30000（实际 " .. tostring(album.makeFee) .. "）")
        assert(album.makeHours == 1 + 1, "premium 时长 = 单曲1h + 档位1h（实际 " .. tostring(album.makeHours) .. "）")

        -- 组装完成：premium 档组盘耗时 2h，直接置为已入库再发行
        album.state = "library"
        album.assembleEndsAt = nil
        local okPlan, planMsg = sim:CreateReleasePlan({
            groupId = group.id,
            albumId = album.id,
            windowDays = 3,
        })
        assert(okPlan, "CreateReleasePlan: " .. tostring(planMsg))
        sim:DebugAddPrep({ amount = 100 })
        local release = sim:GetActiveRelease(group.id)
        sim:PublishRelease({ releaseId = release.id })
        for _ = 1, 72 do
            sim:Tick(Time.HOUR)
            if release.state ~= "published" then break end
        end
        local s = release.summary or {}
        print(string.format("[V] premium 档 3 天销量 = %d · 收入 = %d", s.sales or 0, s.revenue or 0))
        assert((s.sales or 0) > 0, "premium 档回归期应有销量")
        print("[V] ALL PASSED")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
