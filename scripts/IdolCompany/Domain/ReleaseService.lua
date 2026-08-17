--[[
  ReleaseService — 准备发行、取消、手动公开
]]

local Id = require("IdolCompany.Core.Id")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")
local PromotionService = require("IdolCompany.Domain.PromotionService")

local ReleaseService = {}

function ReleaseService.CreateReleasePlan(sim, payload)
    payload = payload or {}
    local group = sim.state.groups[payload.groupId]
    if not group then return Shared.Fail("组合不存在") end
    if group.currentReleaseId and sim.state.releases[group.currentReleaseId] then
        local current = sim.state.releases[group.currentReleaseId]
        if current.state == "preparing" or current.state == "published" then
            return Shared.Fail("该团已有进行中的发行计划")
        end
    end

    local typeDef = Catalogs.ReleaseType(payload.type or "single")
    if not typeDef then return Shared.Fail("未知发行类型") end

    local titleSongId = payload.titleSongId
    local bsideSongIds = payload.bsideSongIds or {}
    if not titleSongId then return Shared.Fail("必须指定主打") end
    local titleSong = sim.state.songs[titleSongId]
    if not titleSong or titleSong.state ~= "library_idle" then
        return Shared.Fail("主打必须是空闲已录曲")
    end
    if titleSong.ownerReleaseId then return Shared.Fail("主打已被占用") end

    local bCount = #bsideSongIds
    if bCount < typeDef.bsideMin or bCount > typeDef.bsideMax then
        return Shared.Fail(string.format("%s 的 B-side 数量须在 %d～%d", typeDef.label, typeDef.bsideMin, typeDef.bsideMax))
    end
    for _, songId in ipairs(bsideSongIds) do
        if songId == titleSongId then return Shared.Fail("主打不能同时作为 B-side") end
        local song = sim.state.songs[songId]
        if not song or song.state ~= "library_idle" or song.ownerReleaseId then
            return Shared.Fail("B-side 曲不可用：" .. tostring(songId))
        end
    end

    local windowDays = tonumber(payload.windowDays) or 3
    local validWindow = false
    for _, d in ipairs(Catalogs.WINDOW_DAYS) do
        if d == windowDays then validWindow = true end
    end
    if not validWindow then return Shared.Fail("宣发窗口天数须为 1/3/5/7") end

    local parts = payload.parts
    if type(parts) ~= "table" or Shared.PartsSum(parts) ~= 100 then
        parts = Shared.EqualParts(group.memberIds)
    end
    if MathUtil.Round(Shared.PartsSum(parts)) ~= 100 then
        return Shared.Fail("Part 合计必须为 100%")
    end

    local fee = typeDef.prepFee
    if sim.state.resources.cash < fee then
        return Shared.Fail("资金不足，发行筹备费 " .. fee)
    end

    local title = tostring(payload.title or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if title == "" then title = titleSong.title .. " 发行计划" end

    local release = {
        id = Id.Next("release"),
        groupId = group.id,
        type = typeDef.id,
        title = title,
        windowDays = windowDays,
        prepFee = fee,
        titleSongId = titleSongId,
        bsideSongIds = MathUtil.DeepCopy(bsideSongIds),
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
    titleSong.state = "locked_in_release"
    titleSong.ownerReleaseId = release.id
    for _, songId in ipairs(bsideSongIds) do
        local song = sim.state.songs[songId]
        song.state = "locked_in_release"
        song.ownerReleaseId = release.id
    end
    group.currentReleaseId = release.id
    sim.state.releases[release.id] = release
    Shared.PushNotice(sim.state, string.format("准备发行完成：《%s》进入发行筹备（请练演唱训练筹备/舞蹈筹备）", release.title))
    sim:_SyncLegacyViews()
    return Shared.Ok("发行计划已创建", release)
end

function ReleaseService.CancelReleasePlan(sim, payload)
    payload = payload or {}
    local release = sim.state.releases[payload.releaseId]
    if not release then return Shared.Fail("发行计划不存在") end
    if release.state ~= "preparing" then
        return Shared.Fail("仅筹备阶段可取消发行计划")
    end

    local refund = MathUtil.Round(release.prepFee * 0.5)
    sim.state.resources.cash = sim.state.resources.cash + refund

    local function unlock(songId)
        local song = sim.state.songs[songId]
        if song and song.ownerReleaseId == release.id then
            song.ownerReleaseId = nil
            song.state = "library_idle"
        end
    end
    unlock(release.titleSongId)
    for _, songId in ipairs(release.bsideSongIds or {}) do unlock(songId) end

    local group = sim.state.groups[release.groupId]
    if group and group.currentReleaseId == release.id then
        group.currentReleaseId = nil
    end
    release.state = "cancelled"
    Shared.PushNotice(sim.state, string.format("已取消发行计划，退回筹备费 %d，曲目回到空闲已录曲库", refund))
    sim:_SyncLegacyViews()
    return Shared.Ok("已取消", { refund = refund })
end

function ReleaseService.PublishRelease(sim, payload)
    payload = payload or {}
    local release = sim.state.releases[payload.releaseId]
    if not release then return Shared.Fail("发行计划不存在") end
    if release.state ~= "preparing" then return Shared.Fail("当前不在发行筹备阶段") end
    local avg = Shared.PrepAverage(release)
    if avg < 40 then
        return Shared.Fail(string.format("筹备均值未达标：当前 %.1f%%，需要 ≥ 40%%（演唱训练筹备/舞蹈筹备）", avg))
    end

    local group = sim.state.groups[release.groupId]
    if not group then return Shared.Fail("组合不存在") end

    local kind = group.debuted and "comeback" or "debut"
    release.kind = kind
    release.state = "published"
    release.publishedAt = sim.state.now
    release.promo = {
        shows = PromotionService.GenerateShowSchedule(sim, release),
        booked = {},
        stage = { sessions = 0, numberOnes = 0, fanGain = 0, heat = 0 },
        sales = { units = 0, revenue = 0 },
        memberReports = {},
        comments = {},
        _commentAcc = 0,
    }
    -- 公开瞬间评论
    local song = sim.state.songs[release.titleSongId]
    if song then
        local lines = Catalogs.PickComments(song.internalClass, { count = 2, sales = 0 })
        for _, line in ipairs(lines) do
            table.insert(release.promo.comments, { text = line, at = sim.state.now })
        end
    end

    if not group.debuted then
        group.debuted = true
        for _, idolId in ipairs(group.memberIds) do
            local idol = sim.state.idols[idolId]
            if idol then idol.debuted = true end
        end
    end

    local label = kind == "debut" and "出道公开" or "回归公开"
    Shared.PushNotice(sim.state, string.format("%s成功：《%s》进入 %d 天宣发窗口（舞台+销量双轨）", label, release.title, release.windowDays))
    sim:_SyncLegacyViews()
    return Shared.Ok(label .. "成功", release)
end

return ReleaseService
