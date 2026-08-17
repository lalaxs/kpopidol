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
    return Shared.SortedList(state.groups, "name")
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
