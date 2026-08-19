--[[
  Domain shared helpers for IDOL LAB services.
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")

local Shared = {}

function Shared.Ok(message, result)
    return true, message or "ok", result
end

function Shared.Fail(message)
    return false, message or "失败"
end

function Shared.PushNotice(state, text)
    state.notice = text
    state.notices = state.notices or {}
    table.insert(state.notices, 1, {
        at = state.now,
        text = text,
    })
    while #state.notices > 30 do
        table.remove(state.notices)
    end
end

function Shared.SortedList(map, sortKey)
    local list = MathUtil.ListFromMap(map)
    table.sort(list, function(a, b)
        local ka = sortKey and a[sortKey] or a.id
        local kb = sortKey and b[sortKey] or b.id
        return tostring(ka) < tostring(kb)
    end)
    return list
end

function Shared.GetIdolList(state)
    return Shared.SortedList(state.idols, "name")
end

function Shared.GetGroupList(state)
    local seen, list = {}, {}
    for _, group in pairs(state.groups or {}) do
        if type(group) == "table" and group.id and not seen[group.id] then
            seen[group.id] = true
            table.insert(list, group)
        end
    end
    table.sort(list, function(a, b)
        return tostring(a.name or a.id) < tostring(b.name or b.id)
    end)
    return list
end

function Shared.GetSongList(state, filterState)
    local list = {}
    for _, song in pairs(state.songs) do
        if not filterState or song.state == filterState then
            table.insert(list, song)
        end
    end
    table.sort(list, function(a, b) return a.title < b.title end)
    return list
end

function Shared.GetAlbumList(state, filterState)
    local list = {}
    for _, album in pairs(state.albums or {}) do
        if not filterState or album.state == filterState then
            table.insert(list, album)
        end
    end
    table.sort(list, function(a, b)
        local ta = tonumber(a.createdAt) or 0
        local tb = tonumber(b.createdAt) or 0
        if ta == tb then return tostring(a.id) < tostring(b.id) end
        return ta > tb
    end)
    return list
end

function Shared.GetReleaseList(state)
    return Shared.SortedList(state.releases, "id")
end

function Shared.FindGenre(id)
    for _, tag in ipairs(Catalogs.GENRE_TAGS) do
        if tag.id == id then return tag end
    end
    return Catalogs.GENRE_TAGS[1]
end

function Shared.PartsSum(parts)
    local sum = 0
    for _, percent in pairs(parts or {}) do
        sum = sum + (tonumber(percent) or 0)
    end
    return sum
end

function Shared.EqualParts(memberIds)
    local parts = {}
    local n = #memberIds
    if n == 0 then return parts end
    local base = math.floor(100 / n)
    local remain = 100 - base * n
    for index, idolId in ipairs(memberIds) do
        parts[idolId] = base + (index <= remain and 1 or 0)
    end
    return parts
end

function Shared.PrepAverage(release)
    if not release or not release.prep then return 0 end
    return ((release.prep.vocal or 0) + (release.prep.dance or 0)) / 2
end

local function SongIdsOfRelease(release)
    local ids = {}
    if release and release.titleSongId then
        table.insert(ids, release.titleSongId)
    end
    for _, songId in ipairs((release and release.bsideSongIds) or {}) do
        table.insert(ids, songId)
    end
    return ids
end

local function SongRecorded(song)
    if not song then return false end
    if song.recordedAt then return true end
    local state = song.state
    return state == "library_idle" or state == "locked_in_album" or state == "locked_in_release"
end

local function SongHasMv(song)
    return song ~= nil and (song.hasMv == true or song.mvState == "ready")
end

function Shared.ReleaseChecklist(state, release)
    state = state or {}
    local vocal = release and tonumber(release.prep and release.prep.vocal) or 0
    local dance = release and tonumber(release.prep and release.prep.dance) or 0
    local required = {
        {
            id = "album",
            label = "选定专辑",
            ready = release ~= nil and (release.albumId ~= nil or release.titleSongId ~= nil),
        },
        {
            id = "title_mv",
            label = "主打已拍 MV",
            ready = false,
        },
        {
            id = "recorded",
            label = "曲目已录音",
            ready = false,
        },
    }
    local quality = {
        {
            id = "vocal",
            label = "演唱训练",
            value = vocal,
        },
        {
            id = "dance",
            label = "舞蹈筹备",
            value = dance,
        },
    }
    if not release then
        return {
            ready = false,
            items = required,
            required = required,
            quality = quality,
            missing = { "发行计划不存在" },
            vocal = 0,
            dance = 0,
        }
    end

    local titleSong = release.titleSongId and state.songs and state.songs[release.titleSongId] or nil
    required[2].ready = SongHasMv(titleSong)

    local allRecorded = true
    local songIds = SongIdsOfRelease(release)
    if #songIds == 0 then
        allRecorded = false
    end
    for _, songId in ipairs(songIds) do
        local song = state.songs and state.songs[songId]
        if not SongRecorded(song) then
            allRecorded = false
            break
        end
    end
    required[3].ready = allRecorded

    local missing = {}
    local readyCount = 0
    for _, item in ipairs(required) do
        if item.ready then
            readyCount = readyCount + 1
        else
            table.insert(missing, item.label)
        end
    end
    return {
        ready = #missing == 0,
        readyCount = readyCount,
        total = #required,
        items = required,
        required = required,
        quality = quality,
        missing = missing,
        titleHasMv = required[2].ready,
        allRecorded = allRecorded,
        vocal = vocal,
        dance = dance,
        vocalReady = vocal >= 100,
        danceReady = dance >= 100,
    }
end

function Shared.ReleaseReady(state, release)
    local checklist = Shared.ReleaseChecklist(state, release)
    return checklist.ready, checklist
end

function Shared.StyleFit(groupStyle, songStyleBias)
    if not groupStyle or not songStyleBias then return 0.7 end
    if groupStyle == songStyleBias then return 1.0 end
    return 0.75
end

function Shared.LooksEfficiency(looks)
    return 0.75 + (tonumber(looks) or 50) / 200
end

function Shared.TraitFanMul(traits)
    local mul = 1
    for _, traitId in ipairs(traits or {}) do
        if traitId == "everyman" then mul = mul * 1.08 end
        if traitId == "diehard" then mul = mul * 1.05 end
    end
    return mul
end

function Shared.HasTrait(traits, id)
    for _, traitId in ipairs(traits or {}) do
        if traitId == id then return true end
    end
    return false
end

return Shared
