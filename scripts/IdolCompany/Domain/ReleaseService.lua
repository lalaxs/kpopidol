--[[
  ReleaseService — 准备发行、取消、手动公开
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")
local AlbumService = require("IdolCompany.Domain.AlbumService")

local ReleaseService = {}

function ReleaseService.CreateReleasePlan(sim, payload)
    return AlbumService.CreateReleasePlan(sim, payload)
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
            -- 已录音的回到曲库空闲；未录音的（组盘后尚未录音）回到 demo 就绪等待录音
            song.state = song.recordedAt and "library_idle" or "demo_ready"
        end
    end
    unlock(release.titleSongId)
    for _, songId in ipairs(release.bsideSongIds or {}) do unlock(songId) end

    local group = sim.state.groups[release.groupId]
    if group and group.currentReleaseId == release.id then
        group.currentReleaseId = nil
    end
    release.state = "cancelled"
    if release.albumId then
        AlbumService.OnReleaseCancelled(sim, release)
        Shared.PushNotice(sim.state, string.format("已取消发行计划，退回筹备费 %d，专辑《%s》回到库存", refund, release.title))
    else
        Shared.PushNotice(sim.state, string.format("已取消发行计划，退回筹备费 %d，曲目回到空闲已录曲库", refund))
    end
    sim:_SyncLegacyViews()
    return Shared.Ok("已取消", { refund = refund })
end

function ReleaseService.PublishRelease(sim, payload)
    payload = payload or {}
    local release = sim.state.releases[payload.releaseId]
    if not release then return Shared.Fail("发行计划不存在") end
    if release.state ~= "preparing" then return Shared.Fail("当前不在发行筹备阶段") end
    -- 回归周期在公开时由玩家选定（1/3/5/7 天）
    local windowDays = tonumber(payload.windowDays)
    if windowDays ~= nil then
        local validWindow = false
        for _, d in ipairs(Catalogs.WINDOW_DAYS) do
            if d == windowDays then validWindow = true break end
        end
        if not validWindow then return Shared.Fail("回归期天数须为 1/3/5/7") end
        release.windowDays = windowDays
    end
    local ready, checklist = Shared.ReleaseReady(sim.state, release)
    if not ready then
        local missing = checklist and checklist.missing or {}
        return Shared.Fail("公开条件未齐：" .. table.concat(missing, "、"))
    end

    local group = sim.state.groups[release.groupId]
    if not group then return Shared.Fail("组合不存在") end

    local kind = group.debuted and "comeback" or "debut"
    release.kind = kind
    release.state = "published"
    release.publishedAt = sim.state.now
    local ActivityService = require("IdolCompany.Domain.ActivityService")
    local heatBonus = ActivityService.ConsumeHeat(group)
    release.heatBonus = heatBonus
    release.promo = {
        sales = { units = 0, revenue = 0 },
        comments = {},
        _commentAcc = 0,
        salesMul = heatBonus.salesMul or 1,
        -- 回归期涨粉累计（销量带粉 + 舞台涨粉），供组合详情「回归中」看板显示
        fanGain = 0,
        -- 舞台轨：打歌/综艺/电台节目结算累计（节目表见 ShowService.BuildShowSchedule）
        stage = { sessions = 0, heat = 0, fanGain = 0, numberOnes = 0 },
    }
    -- 回归期窗口：结束后自动结算
    release.windowEndsAt = sim.state.now + release.windowDays * Time.DAY
    -- 公开瞬间生成回归期节目日程（打歌固定排期 + 电台/综艺随机抽选）
    local ShowService = require("IdolCompany.Domain.ShowService")
    ShowService.BuildShowSchedule(sim, release)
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
    -- heatSpent 来自 group.fanHeat，活动加粉可能是浮点（成员活动 ×0.7 系数），
    -- Lua 5.4 的 string.format %d 要求整数类型，必须取整否则抛异常。
    Shared.PushNotice(sim.state, string.format("%s成功：《%s》进入 %d 天回归期（粉丝激情 %d → 销量 +%d%%）",
        label, release.title, release.windowDays, MathUtil.Round(heatBonus.heatSpent or 0), heatBonus.salesPct or 0))
    -- 模拟微博社区：公开瞬间发公司微博 + 网友评论 + 热搜
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    WeiboService.OnReleasePublished(sim, release)
    sim:_SyncLegacyViews()
    return Shared.Ok(label .. "成功", release)
end

return ReleaseService
