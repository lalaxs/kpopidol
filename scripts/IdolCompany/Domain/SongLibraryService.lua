--[[
  SongLibraryService — 录音与曲库到期
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")

local SongLibraryService = {}

function SongLibraryService.StartRecording(sim, payload)
    payload = payload or {}
    local song = sim.state.songs[payload.songId]
    if not song then return Shared.Fail("曲目不存在") end
    if song.state ~= "demo_ready" then return Shared.Fail("仅 demo 就绪曲目可录音") end
    local fee = Catalogs.RECORDING.fee
    if sim.state.resources.cash < fee then return Shared.Fail("资金不足，录音费 " .. fee) end
    sim.state.resources.cash = sim.state.resources.cash - fee
    song.state = "recording"
    song.recordEndsAt = sim.state.now + Catalogs.RECORDING.hours * Time.HOUR
    Shared.PushNotice(sim.state, "开始录音：" .. song.title)
    sim:_SyncLegacyViews()
    return Shared.Ok("录音已开始", song)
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
            song.state = "library_idle"
            song.recordedAt = state.now
            song.recordEndsAt = nil
            Shared.PushNotice(state, "录音完成：" .. song.title .. " 已入库（空闲已录）。")
        end
    end
end

return SongLibraryService
