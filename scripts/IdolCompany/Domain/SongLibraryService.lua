--[[
  SongLibraryService — 录音与曲库到期
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")
local ConditionService = require("IdolCompany.Domain.ConditionService")

local SongLibraryService = {}

-- 已录音 = 存在 recordedAt；library_idle 是已录音空闲状态的唯一载体，兼容旧档缺失 recordedAt
local function SongRecorded(song)
    if not song then return false end
    if song.recordedAt then return true end
    return song.state == "library_idle"
end

local function CanRecordSong(song)
    if not song then return false, "曲目不存在" end
    if SongRecorded(song) then return false, "这首歌已经录过" end
    if song.state == "recording" then return false, "这首歌正在录音" end
    if song.state == "producing" then return false, "这首歌还在制作" end
    return true
end

-- 制作室成员归属：旧档无 studioZone 时默认录音棚 record
local function StudioZoneOf(idol)
    if type(idol) ~= "table" then return "record" end
    if idol.studioZone == "mv" then return "mv" end
    return "record"
end

-- 制作室指定棚成员：录音结算用录音棚（zone="record"），MV 用摄影棚（zone="mv"）
local function GetStudioMembers(state, zone)
    zone = zone or "record"
    local list = {}
    for _, idol in pairs((state and state.idols) or {}) do
        if idol.roomId == "studio" and idol.status ~= "retired" and StudioZoneOf(idol) == zone then
            table.insert(list, idol)
        end
    end
    return list
end

-- 录音棚正在录制的歌（第一首，用于提示）
local function GetRecordingSong(sim)
    for _, song in pairs((sim.state and sim.state.songs) or {}) do
        if song.state == "recording" then
            return song
        end
    end
    return nil
end

-- 录音棚正在录制的歌数量（受制作室等级 recordTracks 限制）
local function CountRecordingSongs(state)
    local count = 0
    for _, song in pairs((state and state.songs) or {}) do
        if song.state == "recording" then count = count + 1 end
    end
    return count
end

-- 摄影棚正在拍摄的 MV 数量（受制作室等级 mvSlots 限制）
local function CountShootingMvs(state)
    local count = 0
    for _, song in pairs((state and state.songs) or {}) do
        if song.mvState == "shooting" then count = count + 1 end
    end
    return count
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
    -- 同时录音数受制作室等级限制
    local RoomService = require("IdolCompany.Domain.RoomService")
    local tracks = RoomService.RecordTracks(sim.state)
    if CountRecordingSongs(sim.state) >= tracks then
        local busySong = GetRecordingSong(sim)
        if busySong then
            return Shared.Fail("录音棚正在录《" .. (busySong.title or "未命名") .. "》，同时最多录 " .. tostring(tracks) .. " 首")
        end
        return Shared.Fail("同时最多录 " .. tostring(tracks) .. " 首")
    end
    -- 录音费随歌曲+专辑造价波动（基础价上调见 Catalogs）
    local fee = Catalogs.RecordingFee(song, sim.state)
    if sim.state.resources.cash < fee then return Shared.Fail("资金不足，录音费 " .. fee) end
    sim.state.resources.cash = sim.state.resources.cash - fee
    local previousState = song.state
    song.state = "recording"
    song.recordResumeState = previousState
    local recordHours = RoomService.RecordHours(sim.state)
    song.recordStartedAt = sim.state.now
    song.recordEndsAt = sim.state.now + recordHours * Time.HOUR
    -- 原始计划时长与累计加速量：加速不改变总时长，进度按已消耗+加速量计算
    song.recordTotalSeconds = recordHours * Time.HOUR
    song.recordAcceleratedSeconds = 0
    -- 标记录音棚成员为忙碌占用（录音期间不可跨棚/移出制作室）
    local members = GetStudioMembers(sim.state, "record")
    for _, idol in ipairs(members) do
        idol.studioBusySongId = song.id
        idol.studioBusyUntil = song.recordEndsAt
        idol.studioBusyLabel = "录音"
    end
    Shared.PushNotice(sim.state, "开始录音：" .. song.title)
    sim:_SyncLegacyViews()
    return Shared.Ok("录音已开始", song)
end

-- 摄影棚候选曲：该团专辑内未拍 MV 的曲目（主打置顶）。
-- 不要求先录音：录音与 MV 是并行筹备，公开门槛（曲目已录音 + 主打已拍 MV）另行把关。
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
                if song and song.mvState ~= "shooting"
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
    -- 录音品质加成（制作室等级）
    local RoomService = require("IdolCompany.Domain.RoomService")
    local qualityMul = RoomService.RecordQuality(state)
    for _, song in pairs(state.songs) do
        if song.state == "recording" and song.recordEndsAt and state.now >= song.recordEndsAt then
            -- 录音时长（旧档无 recordStartedAt 时按当前制作室实际时长回退）
            local startedAt = song.recordStartedAt or (song.recordEndsAt - RoomService.RecordHours(state) * Time.HOUR)
            local hours = math.max(1/6, (song.recordEndsAt - startedAt) / Time.HOUR)
            -- 制作室成员：录音期间消耗体力/心情；心情越高录音品质越高
            local members = GetStudioMembers(state)
            local moodSum, moodCount = 0, 0
            for _, idol in ipairs(members) do
                idol.condition = idol.condition or {}
                idol.condition.stamina = MathUtil.Clamp((idol.condition.stamina or 100) - 2 * hours, 0, 100)
                idol.condition.mood = MathUtil.Clamp((idol.condition.mood or 80) - 1 * hours, 0, 100)
                local moodVal = tonumber(idol.condition.mood)
                moodSum = moodSum + (moodVal or 80)
                moodCount = moodCount + 1
            end
            local moodMul = 1
            if moodCount > 0 then
                moodMul = ConditionService.MoodEfficiency(moodSum / moodCount)
            end
            -- 品质加成随时长减半（4h→2h），保持每首曲的收益密度一致
            song.dims.arrange = MathUtil.Clamp((song.dims.arrange or 50) + 3 * moodMul * qualityMul, 1, 99)
            song.dims.melody = MathUtil.Clamp((song.dims.melody or 50) + 1 * moodMul * qualityMul, 1, 99)
            song.dims.lyric = MathUtil.Clamp((song.dims.lyric or 50) + 1 * moodMul * qualityMul, 1, 99)
            song.dims.hook = MathUtil.Clamp((song.dims.hook or 50) + 1.5 * moodMul * qualityMul, 1, 99)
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
            -- 释放绑定该曲目的棚内成员（录音结束）
            for _, idol in pairs(state.idols or {}) do
                if idol.studioBusySongId == song.id then
                    idol.studioBusySongId = nil
                    idol.studioBusyUntil = nil
                    idol.studioBusyLabel = nil
                end
            end
            Shared.PushNotice(state, "录音完成：" .. song.title)
            -- 公司经验：录音完成一首
            local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
            CompanyGrowthService.AddExp(sim, Catalogs.COMPANY_EXP_SOURCES.recording_done or 30,
                "录音《" .. tostring(song.title or "未命名") .. "》")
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
    -- 录音与 MV 并行筹备：不要求先录音，公开门槛（曲目已录音 + 主打已拍 MV）另行把关
    return true
end

function SongLibraryService.StartMusicVideo(sim, payload)
    payload = payload or {}
    local song = sim.state.songs[payload.songId]
    local ok, message = CanShootMv(song)
    if not ok then return Shared.Fail(message) end
    -- 同时拍摄数受制作室等级限制
    local RoomService = require("IdolCompany.Domain.RoomService")
    local slots = RoomService.MvSlots(sim.state)
    if CountShootingMvs(sim.state) >= slots then
        return Shared.Fail("摄影棚正在拍摄其他 MV，同时最多拍 " .. tostring(slots) .. " 首")
    end
    -- MV 拍摄费随歌曲+专辑造价波动（基础价上调见 Catalogs）
    local fee = Catalogs.MvFee(song, sim.state)
    local hours = RoomService.MvHours(sim.state)
    if sim.state.resources.cash < fee then
        return Shared.Fail("资金不足，拍摄 MV 需要 " .. fee)
    end
    sim.state.resources.cash = sim.state.resources.cash - fee
    song.hasMv = false
    song.mvState = "shooting"
    song.mvStartedAt = sim.state.now
    song.mvEndsAt = sim.state.now + hours * Time.HOUR
    -- 原始计划时长与累计加速量：加速不改变总时长，进度按已消耗+加速量计算
    song.mvTotalSeconds = hours * Time.HOUR
    song.mvAcceleratedSeconds = 0
    -- 标记摄影棚成员为忙碌占用（拍摄期间不可跨棚/移出制作室）
    local members = GetStudioMembers(sim.state, "mv")
    for _, idol in ipairs(members) do
        idol.studioBusySongId = song.id
        idol.studioBusyUntil = song.mvEndsAt
        idol.studioBusyLabel = "拍MV"
    end
    Shared.PushNotice(sim.state, string.format("开始拍摄 MV：《%s》· %s", song.title or "未命名", Time.FormatHours(hours)))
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
            -- 释放绑定该曲目的棚内成员（拍摄结束）
            for _, idol in pairs(state.idols or {}) do
                if idol.studioBusySongId == song.id then
                    idol.studioBusySongId = nil
                    idol.studioBusyUntil = nil
                    idol.studioBusyLabel = nil
                end
            end
            Shared.PushNotice(state, "MV 拍摄完成：" .. (song.title or "未命名"))
            -- 公司经验：MV 拍摄完成一首
            local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
            CompanyGrowthService.AddExp(sim, Catalogs.COMPANY_EXP_SOURCES.mv_done or 35,
                "拍摄MV《" .. tostring(song.title or "未命名") .. "》")
        end
    end
end

-- 曲库可见状态（制作中/待录音/录音中/可入盘）。已入专辑（locked_in_*）不在曲库展示，也不允许删除。
local function IsLibraryVisibleSong(song)
    if not song then return false end
    if song.ownerAlbumId or song.ownerReleaseId then return false end
    local state = song.state
    return state == "producing" or state == "demo_ready"
        or state == "recording" or state == "library_idle"
end

-- 删除歌曲：从曲库移除该曲目。制作费/录音费/MV 费等已投入资金与词条一律不退还。
function SongLibraryService.DeleteSong(sim, payload)
    payload = payload or {}
    local song = payload.songId and sim.state.songs[payload.songId] or nil
    if not song then return Shared.Fail("歌曲不存在") end
    if not IsLibraryVisibleSong(song) then
        return Shared.Fail("已入专辑的歌曲不能删除")
    end
    local title = song.title or "未命名"
    -- 释放该曲目占用的成员席位（制作席/创作席/录音棚/摄影棚），避免删除后成员持续被占用
    for _, staff in pairs(sim.state.staff or {}) do
        if staff.busySongId == song.id then
            staff.busySongId = nil
        end
    end
    for _, idol in pairs(sim.state.idols or {}) do
        if idol.busySongId == song.id then
            idol.busySongId = nil
        end
        if idol.studioBusySongId == song.id then
            idol.studioBusySongId = nil
            idol.studioBusyUntil = nil
            idol.studioBusyLabel = nil
        end
    end
    sim.state.songs[song.id] = nil
    Shared.PushNotice(sim.state, string.format("已删除歌曲《%s》，制作投入不退还", title))
    sim:_SyncLegacyViews()
    return Shared.Ok("歌曲已删除", { id = song.id, title = title })
end

return SongLibraryService
