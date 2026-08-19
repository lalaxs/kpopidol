--[[
  SongLibraryService — 录音与曲库到期
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")

local SongLibraryService = {}

local function SongRecorded(song)
    if not song then return false end
    if song.recordedAt then return true end
    local state = song.state
    return state == "library_idle" or state == "locked_in_album" or state == "locked_in_release"
end

local function CanRecordSong(song)
    if not song then return false, "曲目不存在" end
    if SongRecorded(song) then return false, "这首歌已经录过" end
    if song.state == "recording" then return false, "这首歌正在录音" end
    if song.state == "producing" then return false, "这首歌还在制作" end
    return true
end

-- 录音棚同时只能录 1 首：找出当前正在录制的歌
local function GetRecordingSong(sim)
    for _, song in pairs((sim.state and sim.state.songs) or {}) do
        if song.state == "recording" then
            return song
        end
    end
    return nil
end

local function IsAlbumTitleSong(state, song)
    if not (song and song.ownerAlbumId) then return false end
    local album = state.albums and state.albums[song.ownerAlbumId]
    return album ~= nil and album.titleSongId == song.id
end

function SongLibraryService.GetUnrecordedAlbumSongs(sim, groupId)
    local list = {}
    for _, album in pairs((sim.state and sim.state.albums) or {}) do
        if album.groupId == groupId and album.state ~= "scrapped" then
            local ids = {}
            if album.titleSongId then table.insert(ids, album.titleSongId) end
            for _, songId in ipairs(album.bsideSongIds or {}) do
                table.insert(ids, songId)
            end
            for _, songId in ipairs(ids) do
                local song = sim.state.songs[songId]
                if song and not SongRecorded(song) and song.state ~= "recording" then
                    table.insert(list, song)
                end
            end
        end
    end
    table.sort(list, function(a, b)
        return tostring(a.title or a.id) < tostring(b.title or b.id)
    end)
    return list
end

function SongLibraryService.StartRecording(sim, payload)
    payload = payload or {}
    local song = sim.state.songs[payload.songId]
    local ok, message = CanRecordSong(song)
    if not ok then return Shared.Fail(message) end
    local busySong = GetRecordingSong(sim)
    if busySong then
        return Shared.Fail("录音棚正在录《" .. (busySong.title or "未命名") .. "》，一次只能录一首")
    end
    local fee = Catalogs.RECORDING.fee
    if sim.state.resources.cash < fee then return Shared.Fail("资金不足，录音费 " .. fee) end
    sim.state.resources.cash = sim.state.resources.cash - fee
    local previousState = song.state
    song.state = "recording"
    song.recordResumeState = previousState
    song.recordEndsAt = sim.state.now + Catalogs.RECORDING.hours * Time.HOUR
    Shared.PushNotice(sim.state, "开始录音：" .. song.title)
    sim:_SyncLegacyViews()
    return Shared.Ok("录音已开始", song)
end

-- 摄影棚候选曲：该团专辑内已录音但未拍 MV 的曲目（主打置顶）
function SongLibraryService.GetMvCandidateSongs(sim, groupId)
    local list = {}
    for _, album in pairs((sim.state and sim.state.albums) or {}) do
        if album.groupId == groupId and album.state ~= "scrapped" then
            local ids = {}
            if album.titleSongId then table.insert(ids, album.titleSongId) end
            for _, songId in ipairs(album.bsideSongIds or {}) do
                table.insert(ids, songId)
            end
            for _, songId in ipairs(ids) do
                local song = sim.state.songs[songId]
                if song and SongRecorded(song) and song.mvState ~= "shooting"
                    and not (song.hasMv == true or song.mvState == "ready") then
                    table.insert(list, song)
                end
            end
        end
    end
    table.sort(list, function(a, b)
        local aTitle = IsAlbumTitleSong(sim.state, a) and 0 or 1
        local bTitle = IsAlbumTitleSong(sim.state, b) and 0 or 1
        if aTitle ~= bTitle then return aTitle < bTitle end
        return tostring(a.title or a.id) < tostring(b.title or b.id)
    end)
    return list
end


function SongLibraryService.AdvanceRecording(sim)
    local state = sim.state
    for _, song in pairs(state.songs) do
        if song.state == "recording" and song.recordEndsAt and state.now >= song.recordEndsAt then
            song.dims.arrange = MathUtil.Clamp((song.dims.arrange or 50) + 6, 1, 99)
            song.dims.melody = MathUtil.Clamp((song.dims.melody or 50) + 2, 1, 99)
            song.dims.lyric = MathUtil.Clamp((song.dims.lyric or 50) + 2, 1, 99)
            song.dims.hook = MathUtil.Clamp((song.dims.hook or 50) + 3, 1, 99)
            song.quality = (song.dims.melody + song.dims.lyric + song.dims.arrange + song.dims.hook) / 4
            song.grade = Schema.GradeFromQuality(song.quality)
            song.internalClass = Schema.ClassifySong(song.dims)
            local resume = song.recordResumeState
            if resume == "locked_in_release" then
                song.state = "locked_in_release"
            elseif resume == "locked_in_album" or song.ownerAlbumId then
                song.state = "locked_in_album"
            else
                song.state = "library_idle"
            end
            song.recordedAt = state.now
            song.recordEndsAt = nil
            song.recordResumeState = nil
            Shared.PushNotice(state, "录音完成：" .. song.title)
        end
    end
end

local function CanShootMv(song)
    if not song then return false, "曲目不存在" end
    if song.hasMv == true or song.mvState == "ready" then
        return false, "这首歌已经拍过 MV"
    end
    if song.mvState == "shooting" then
        return false, "这首歌正在拍摄 MV"
    end
    local state = song.state
    if state ~= "library_idle" and state ~= "locked_in_album" and state ~= "locked_in_release" then
        return false, "只有已录音的曲目才能拍 MV"
    end
    return true
end

function SongLibraryService.StartMusicVideo(sim, payload)
    payload = payload or {}
    local song = sim.state.songs[payload.songId]
    local ok, message = CanShootMv(song)
    if not ok then return Shared.Fail(message) end
    local fee = (Catalogs.MV and Catalogs.MV.fee) or 22000
    local hours = (Catalogs.MV and Catalogs.MV.hours) or 6
    if sim.state.resources.cash < fee then
        return Shared.Fail("资金不足，拍摄 MV 需要 " .. fee)
    end
    sim.state.resources.cash = sim.state.resources.cash - fee
    song.hasMv = false
    song.mvState = "shooting"
    song.mvEndsAt = sim.state.now + hours * Time.HOUR
    Shared.PushNotice(sim.state, string.format("开始拍摄 MV：《%s》· %d 小时", song.title or "未命名", hours))
    sim:_SyncLegacyViews()
    return Shared.Ok("MV 拍摄已开始", song)
end

function SongLibraryService.AdvanceMusicVideo(sim)
    local state = sim.state
    for _, song in pairs(state.songs or {}) do
        if song.mvState == "shooting" and song.mvEndsAt and state.now >= song.mvEndsAt then
            song.hasMv = true
            song.mvState = "ready"
            song.mvShotAt = state.now
            song.mvEndsAt = nil
            Shared.PushNotice(state, "MV 拍摄完成：" .. (song.title or "未命名"))
        end
    end
end

return SongLibraryService
