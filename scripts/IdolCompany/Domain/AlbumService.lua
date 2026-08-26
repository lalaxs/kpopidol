--[[
  AlbumService — 专辑库：组盘、拆盘、给指定组合发售
]]

local Id = require("IdolCompany.Core.Id")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")

local AlbumService = {}

local function TypeDef(typeId)
    return Catalogs.ReleaseType(typeId or "single")
end

local function GroupName(sim, groupId)
    local group = groupId and sim.state.groups[groupId]
    return group and group.name or nil
end

local function SongIdsOf(album)
    local ids = {}
    if album and album.titleSongId then
        table.insert(ids, album.titleSongId)
    end
    for _, songId in ipairs((album and album.bsideSongIds) or {}) do
        table.insert(ids, songId)
    end
    return ids
end

local function BindSongs(sim, album)
    for _, songId in ipairs(SongIdsOf(album)) do
        local song = sim.state.songs[songId]
        if song then
            song.state = "locked_in_album"
            song.ownerAlbumId = album.id
            song.ownerReleaseId = nil
        end
    end
end

local function UnlockSongsToIdle(sim, album)
    for _, songId in ipairs(SongIdsOf(album)) do
        local song = sim.state.songs[songId]
        if song and song.ownerAlbumId == album.id then
            song.ownerAlbumId = nil
            song.ownerReleaseId = nil
            -- 已录音的回到曲库空闲；未录音的（制作完未录音就组盘）回到 demo 就绪继续等待录音
            song.state = song.recordedAt and "library_idle" or "demo_ready"
        end
    end
end

-- 组盘候选：已录音的空闲曲或制作完待录音的 demo 曲（录音在组盘后于制作室进行）
local function SongAvailableForAlbum(song)
    return song ~= nil
        and (song.state == "library_idle" or song.state == "demo_ready")
        and not song.ownerAlbumId
        and not song.ownerReleaseId
end

local function ValidateTrackPicks(sim, typeDef, titleSongId, bsideSongIds)
    if not titleSongId then return Shared.Fail("必须指定主打") end
    local titleSong = sim.state.songs[titleSongId]
    if not SongAvailableForAlbum(titleSong) then
        return Shared.Fail("主打必须为空闲曲目（可未录音，组盘后录音）")
    end
    if titleSong.ownerAlbumId or titleSong.ownerReleaseId then
        return Shared.Fail("主打已被占用")
    end

    bsideSongIds = bsideSongIds or {}
    local bCount = #bsideSongIds
    if bCount < typeDef.bsideMin or bCount > typeDef.bsideMax then
        return Shared.Fail(string.format("%s 的 B-side 数量须在 %d～%d", typeDef.label, typeDef.bsideMin, typeDef.bsideMax))
    end
    for _, songId in ipairs(bsideSongIds) do
        if songId == titleSongId then return Shared.Fail("主打不能同时作为 B-side") end
        local song = sim.state.songs[songId]
        if not SongAvailableForAlbum(song) then
            return Shared.Fail("B-side 曲不可用")
        end
    end
    return Shared.Ok("ok", titleSong)
end

function AlbumService.CreateAlbum(sim, payload)
    payload = payload or {}
    local group = sim.state.groups[payload.groupId]
    if not group then return Shared.Fail("组合不存在") end

    local typeDef = TypeDef(payload.type or "single")
    if not typeDef then return Shared.Fail("未知专辑类型") end

    local ok, message, titleSong = ValidateTrackPicks(sim, typeDef, payload.titleSongId, payload.bsideSongIds)
    if not ok then return Shared.Fail(message) end

    local title = tostring(payload.title or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if title == "" then title = titleSong.title end

    -- 专辑制作档位：高档位费用与耗时更高，但给专辑销量加成（回归期销量 ×(1+salesBonus)）
    -- 选择规模本身不收费，费用全部来自档位（按规模区分）
    local tier = Catalogs.AlbumTier(payload.tier)
    local makeFee = Catalogs.AlbumTierFee(tier.id, typeDef.id)
    local makeHours = (typeDef.makeHours or 0) + (tier.hours or 0)
    if sim.state.resources.cash < makeFee then
        return Shared.Fail("资金不足，制作专辑需要 " .. makeFee)
    end
    sim.state.resources.cash = sim.state.resources.cash - makeFee

    local assembling = makeHours > 0
    local album = Schema.CreateAlbum({
        groupId = group.id,
        type = typeDef.id,
        title = title,
        titleSongId = payload.titleSongId,
        bsideSongIds = payload.bsideSongIds or {},
        state = assembling and "assembling" or "library",
        makeFee = makeFee,
        makeHours = makeHours,
        makeTier = tier.id,
        makeTierMul = 1 + (tier.salesBonus or 0),
        assembleEndsAt = assembling and (sim.state.now + makeHours * Time.HOUR) or nil,
        -- 原始计划时长与累计加速量：加速不改变总时长，进度按已消耗+加速量计算
        assembleStartedAt = assembling and sim.state.now or nil,
        assembleTotalSeconds = assembling and (makeHours * Time.HOUR) or nil,
        assembleAcceleratedSeconds = 0,
        createdAt = sim.state.now,
    })
    BindSongs(sim, album)
    sim.state.albums[album.id] = album
    Shared.PushNotice(sim.state, assembling
        and string.format("开始制作专辑《%s》· %s · %s · %s制作", album.title, group.name, Time.FormatHours(makeHours), tier.label)
        or string.format("已制作专辑《%s》· 指定给 %s · %s制作 · 已入库", album.title, group.name, tier.label))
    -- 无制作耗时的专辑立即入库：同样视为「制作完成」发放公司经验
    if not assembling then
        local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
        CompanyGrowthService.AddExp(sim, Catalogs.COMPANY_EXP_SOURCES.album_made or 80,
            "制作专辑《" .. tostring(album.title or "未命名") .. "》")
    end
    sim:_SyncLegacyViews()
    return Shared.Ok(assembling and "专辑制作中" or "专辑已入库", album)
end

function AlbumService.AdvanceAssembling(sim)
    local state = sim.state
    for _, album in pairs(state.albums or {}) do
        if album.state == "assembling" and album.assembleEndsAt and state.now >= album.assembleEndsAt then
            album.state = "library"
            album.assembleEndsAt = nil
            Shared.PushNotice(state, string.format("专辑《%s》制作完成，已入库", album.title or "未命名"))
            -- 公司经验：专辑制作完成入库
            local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
            CompanyGrowthService.AddExp(sim, Catalogs.COMPANY_EXP_SOURCES.album_made or 80,
                "制作专辑《" .. tostring(album.title or "未命名") .. "》")
        end
    end
end

local function AlbumUsedInPublishedRelease(sim, album)
    if not album then return false end
    if album.state == "released" then return true end
    local release = album.releaseId and sim.state.releases[album.releaseId]
    if release and (release.state == "published" or release.state == "ended") then
        return true
    end
    return false
end

function AlbumService.CanScrapAlbum(sim, album)
    if not album then return false, "专辑不存在" end
    if AlbumUsedInPublishedRelease(sim, album) then
        return false, "这张专辑已经公开过，不能拆盘"
    end
    if album.state == "scrapped" then
        return false, "这张专辑已经拆过"
    end
    return true
end

function AlbumService.ScrapAlbum(sim, payload)
    payload = payload or {}
    local album = sim.state.albums[payload.albumId]
    if not album then return Shared.Fail("专辑不存在") end
    local ok, message = AlbumService.CanScrapAlbum(sim, album)
    if not ok then return Shared.Fail(message) end
    UnlockSongsToIdle(sim, album)
    album.state = "scrapped"
    album.releaseId = nil
    Shared.PushNotice(sim.state, string.format("已拆盘《%s》，曲目回到空闲曲库", album.title))
    sim:_SyncLegacyViews()
    return Shared.Ok("已拆盘", album)
end

function AlbumService.StartAlbumRelease(sim, payload)
    payload = payload or {}
    local album = payload.albumId and sim.state.albums[payload.albumId] or nil
    if not album then return Shared.Fail("专辑不存在") end
    if album.state ~= "library" then
        return Shared.Fail("这张专辑已在发行或已用过")
    end

    local group = sim.state.groups[payload.groupId or album.groupId]
    if not group then return Shared.Fail("组合不存在") end
    if album.groupId ~= group.id then
        return Shared.Fail("这张专辑是给 " .. (GroupName(sim, album.groupId) or "指定组合") .. " 做的")
    end
    if group.currentReleaseId and sim.state.releases[group.currentReleaseId] then
        local current = sim.state.releases[group.currentReleaseId]
        if current.state == "preparing" or current.state == "published" then
            return Shared.Fail("该团已有进行中的发行计划")
        end
        if current.state == "ended" then
            return Shared.Fail("请先查看报告并结束本轮回归结算")
        end
    end

    local windowDays = tonumber(payload.windowDays) or 3
    local validWindow = false
    for _, d in ipairs(Catalogs.WINDOW_DAYS) do
        if d == windowDays then validWindow = true end
    end
    if not validWindow then return Shared.Fail("回归期天数须为 1/3/5/7") end

    local parts = payload.parts
    if type(parts) ~= "table" or Shared.PartsSum(parts) ~= 100 then
        parts = Shared.EqualParts(group.memberIds)
    end
    if MathUtil.Round(Shared.PartsSum(parts)) ~= 100 then
        return Shared.Fail("Part 合计必须为 100%")
    end

    local typeDef = TypeDef(album.type)
    local fee = typeDef and typeDef.prepFee or 0
    if sim.state.resources.cash < fee then
        return Shared.Fail("资金不足，发行筹备费 " .. fee)
    end

    local release = {
        id = Id.Next("release"),
        albumId = album.id,
        groupId = group.id,
        type = album.type,
        title = album.title,
        windowDays = windowDays,
        prepFee = fee,
        titleSongId = album.titleSongId,
        bsideSongIds = MathUtil.DeepCopy(album.bsideSongIds or {}),
        parts = MathUtil.DeepCopy(parts),
        prep = { vocal = 0, dance = 0 },
        state = "preparing",
        kind = nil,
        publishedAt = nil,
        windowEndsAt = nil,
        promo = nil,
        summary = nil,
        createdAt = sim.state.now,
    }

    sim.state.resources.cash = sim.state.resources.cash - fee
    for _, songId in ipairs(SongIdsOf(album)) do
        local song = sim.state.songs[songId]
        if song then
            song.state = "locked_in_release"
            song.ownerAlbumId = album.id
            song.ownerReleaseId = release.id
        end
    end
    album.state = "releasing"
    album.releaseId = release.id
    group.currentReleaseId = release.id
    sim.state.releases[release.id] = release
    Shared.PushNotice(sim.state, string.format("《%s》进入发行筹备（请练演唱训练筹备/舞蹈筹备）", release.title))
    sim:_SyncLegacyViews()
    return Shared.Ok("发行计划已创建", release)
end

--- 兼容旧命令：先组盘再立刻进入发行筹备。
function AlbumService.CreateReleasePlan(sim, payload)
    payload = payload or {}
    if payload.albumId then
        return AlbumService.StartAlbumRelease(sim, payload)
    end
    local created, message, album = AlbumService.CreateAlbum(sim, payload)
    if not created then return Shared.Fail(message) end
    if album.state == "assembling" then
        album.state = "library"
        album.assembleEndsAt = nil
        -- 兼容路径直接入库：视为「制作完成」发放公司经验
        local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
        CompanyGrowthService.AddExp(sim, Catalogs.COMPANY_EXP_SOURCES.album_made or 80,
            "制作专辑《" .. tostring(album.title or "未命名") .. "》")
    end
    return AlbumService.StartAlbumRelease(sim, {
        albumId = album.id,
        groupId = payload.groupId or album.groupId,
        windowDays = payload.windowDays,
        parts = payload.parts,
    })
end

function AlbumService.OnReleaseCancelled(sim, release)
    local album = release and release.albumId and sim.state.albums[release.albumId] or nil
    if not album then
        return
    end
    album.state = "library"
    album.releaseId = nil
    BindSongs(sim, album)
end

function AlbumService.OnReleaseEnded(sim, release)
    local album = release and release.albumId and sim.state.albums[release.albumId] or nil
    if not album then
        return
    end
    album.state = "released"
    album.releaseId = release.id
    for _, songId in ipairs(SongIdsOf(album)) do
        local song = sim.state.songs[songId]
        if song then
            song.state = "locked_in_album"
            song.ownerAlbumId = album.id
            song.ownerReleaseId = release.id
        end
    end
end

function AlbumService.GetAlbums(sim, filterState)
    return Shared.GetAlbumList(sim.state, filterState)
end

function AlbumService.GetGroupAlbums(sim, groupId, filterState)
    local list = {}
    for _, album in ipairs(Shared.GetAlbumList(sim.state, filterState)) do
        if album.groupId == groupId then
            table.insert(list, album)
        end
    end
    return list
end

function AlbumService.ResolveReleaseAlbum(sim, release)
    if not release then return nil end
    sim.state.albums = sim.state.albums or {}
    if release.albumId and sim.state.albums[release.albumId] then
        return sim.state.albums[release.albumId]
    end
    for _, album in pairs(sim.state.albums) do
        if album.releaseId == release.id then
            release.albumId = album.id
            return album
        end
        if album.groupId == release.groupId and album.titleSongId == release.titleSongId and album.state ~= "scrapped" then
            release.albumId = album.id
            album.releaseId = album.releaseId or release.id
            return album
        end
    end
    local Schema = require("IdolCompany.Data.Schema")
    local album = Schema.CreateAlbum({
        groupId = release.groupId,
        type = release.type or "single",
        title = release.title or "未命名专辑",
        titleSongId = release.titleSongId,
        bsideSongIds = release.bsideSongIds or {},
        state = release.state == "published" and "released" or (release.state == "preparing" and "releasing" or "library"),
        releaseId = release.id,
        createdAt = release.createdAt,
    })
    sim.state.albums[album.id] = album
    release.albumId = album.id
    for _, songId in ipairs(SongIdsOf(album)) do
        local song = sim.state.songs[songId]
        if song then
            song.ownerAlbumId = album.id
            song.ownerReleaseId = song.ownerReleaseId or release.id
        end
    end
    return album
end

return AlbumService
