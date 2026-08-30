-- 拆分自 Data/Schema.lua：歌曲/专辑数据域（经 Schema 聚合导出）
local Schema = {}

local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")

local function Pick(list)
    return list[math.random(1, #list)]
end

function Schema.CreateSong(options)
    options = options or {}
    local genre = options.genre or Pick(Catalogs.GENRE_TAGS)
    local theme = options.theme or Pick(Catalogs.THEME_TAGS)
    local texture = options.texture or Pick(Catalogs.TEXTURE_TAGS)
    local mood = options.mood or Pick(Catalogs.MOOD_TAGS)
    local tier = options.tier or math.random(2, 4)
    local emergence = options.emergence
    if emergence == nil then
        emergence = Catalogs.MatchEmergence(genre.id, theme.id, mood.id, texture.id)
    end
    local dims = options.dims or {
        melody = MathUtil.Clamp(math.random(48, 78), 1, 99),
        lyric = MathUtil.Clamp(math.random(48, 78), 1, 99),
        arrange = MathUtil.Clamp(math.random(48, 78), 1, 99),
        hook = MathUtil.Clamp(math.random(48, 78), 1, 99),
    }
    local quality = (dims.melody + dims.lyric + dims.arrange + dims.hook) / 4
    local performance = {
        vocal = genre.vocal,
        dance = genre.dance,
        rap = genre.rap,
    }
    local title = options.title
    if emergence and emergence.name then
        title = emergence.name
    elseif not title or title == "" then
        title = Pick(Catalogs.SONG_TITLES)
    end
    return {
        id = options.id or Id.Next("song"),
        title = title,
        axes = {
            genreId = genre.id,
            themeId = theme.id,
            textureId = texture.id,
            moodId = mood.id,
        },
        emergenceName = emergence and emergence.name or nil,
        emergenceBonus = emergence and (emergence.bonus or 0) or 0,
        emergenceDims = emergence and emergence.dims or nil,
        tier = tier,
        credits = options.credits or {},
        dims = dims,
        quality = quality,
        grade = Schema.GradeFromQuality(quality),
        internalClass = Schema.ClassifySong(dims),
        performance = performance,
        state = options.state or "library_idle",
        ownerAlbumId = options.ownerAlbumId,
        ownerReleaseId = nil,
        createdAt = options.createdAt or Time.Now(),
        recordedAt = options.recordedAt or Time.Now(),
        produceEndsAt = nil,
        recordEndsAt = nil,
        hasMv = options.hasMv == true,
        mvState = options.mvState or (options.hasMv and "ready" or "none"),
        mvEndsAt = options.mvEndsAt,
        mvShotAt = options.mvShotAt,
    }
end

function Schema.CreateAlbum(options)
    options = options or {}
    local typeId = options.type or "single"
    local typeDef = Catalogs.ReleaseType(typeId)
    local makeHours = tonumber(options.makeHours) or (typeDef and typeDef.makeHours) or 0
    local totalSeconds = tonumber(options.assembleTotalSeconds)
    if not totalSeconds or totalSeconds <= 0 then
        totalSeconds = makeHours * Time.HOUR
    end
    return {
        id = options.id or Id.Next("album"),
        groupId = options.groupId,
        type = typeDef and typeDef.id or "single",
        title = options.title or "未命名专辑",
        titleSongId = options.titleSongId,
        bsideSongIds = MathUtil.DeepCopy(options.bsideSongIds or {}),
        state = options.state or "library",
        releaseId = options.releaseId,
        makeFee = options.makeFee or (typeDef and typeDef.makeFee) or 0,
        makeHours = makeHours,
        -- 专辑制作档位：standard / deluxe / premium，销量加成 = 1 + salesBonus（旧档缺省视为标准档）
        makeTier = options.makeTier or "standard",
        makeTierMul = options.makeTierMul or 1,
        assembleEndsAt = options.assembleEndsAt,
        -- 组盘挂机进度三件套：与歌曲制作字段对齐。
        -- 缺失时按 endsAt/makeHours 反推（旧档或非组盘路径创建时兜底）。
        assembleStartedAt = options.assembleStartedAt
            or (options.assembleEndsAt and options.assembleEndsAt - totalSeconds) or nil,
        assembleTotalSeconds = totalSeconds > 0 and totalSeconds or nil,
        assembleAcceleratedSeconds = math.max(0, math.floor(tonumber(options.assembleAcceleratedSeconds) or 0)),
        createdAt = options.createdAt or Time.Now(),
    }
end

function Schema.GradeFromQuality(quality)
    quality = tonumber(quality) or 0
    if quality >= 90 then return "S"
    elseif quality >= 80 then return "A"
    elseif quality >= 70 then return "B"
    elseif quality >= 60 then return "C"
    elseif quality >= 50 then return "D"
    else return "F" end -- 与 Schema.StatGrade（偶像属性）统一：最低档为 F，UI 配色表均含 F 无 E
end

function Schema.ClassifySong(dims)
    dims = dims or {}
    local melody = tonumber(dims.melody) or 50
    local lyric = tonumber(dims.lyric) or 50
    local arrange = tonumber(dims.arrange) or 50
    local hook = tonumber(dims.hook) or 50
    local mean = (melody + lyric + arrange + hook) / 4
    local spread = math.max(melody, lyric, arrange, hook) - math.min(melody, lyric, arrange, hook)
    local function high(value) return value >= 70 end
    local function mid(value) return value >= 52 and value < 70 end
    local function lead(value)
        return value >= mean + 8 and value >= 68
    end

    if mean < 48 then return "filler" end
    if spread >= 28 and mean < 62 then return "polar" end
    if mean >= 70 and spread <= 12 then return "balanced" end
    if high(hook) and high(arrange) and mid(melody) then return "danceHook" end
    if high(hook) and high(melody) then return "summerBop" end
    if high(lyric) and high(melody) and not high(hook) then return "tearjerker" end
    if high(arrange) and high(lyric) and hook < 62 then return "nicheArt" end
    if high(hook) and melody < 62 then return "earworm" end
    if high(melody) and hook < 62 then return "slowburn" end
    if lead(lyric) and lyric >= melody and lyric >= arrange and lyric >= hook then return "lyricLead" end
    if lead(arrange) and arrange >= melody and arrange >= lyric and arrange >= hook then return "arrangeLead" end
    return "solid"
end


function Schema.NormalizeSongRecord(song)
    if type(song) ~= "table" then return song end
    song.axes = song.axes or {}
    local genre = Catalogs.FindTagDef("genre", song.axes.genreId) or Catalogs.GENRE_TAGS[1]
    local theme = Catalogs.FindTagDef("theme", song.axes.themeId) or Catalogs.THEME_TAGS[1]
    local texture = Catalogs.FindTagDef("texture", song.axes.textureId) or Catalogs.TEXTURE_TAGS[1]
    local mood = Catalogs.FindTagDef("mood", song.axes.moodId) or Catalogs.MOOD_TAGS[1]
    song.axes.genreId = genre.id
    song.axes.themeId = theme.id
    song.axes.textureId = texture.id
    song.axes.moodId = mood.id
    local emergence = Catalogs.MatchEmergence(genre.id, theme.id, mood.id, texture.id)
    song.emergenceName = emergence and emergence.name or nil
    song.emergenceBonus = emergence and (emergence.bonus or 0) or 0
    song.emergenceDims = emergence and emergence.dims or nil
    if emergence and emergence.name then
        song.title = emergence.name
    end
    song.internalClass = Schema.ClassifySong(song.dims)
    if song.hasMv == true or song.mvState == "ready" then
        song.hasMv = true
        song.mvState = "ready"
    elseif song.mvState == "shooting" then
        song.hasMv = false
        song.mvState = "shooting"
    else
        song.hasMv = false
        song.mvState = "none"
        song.mvEndsAt = nil
    end
    return song
end


return Schema
