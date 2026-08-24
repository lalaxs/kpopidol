--[[
  GroupsPage.lua — registers into M2Pages table
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local FormLabel = Shared.FormLabel
local PrepAvg = Shared.PrepAvg
local TraitText = Shared.TraitText
local EqualParts = Shared.EqualParts
local PartsSum = Shared.PartsSum
local Chip = Shared.Chip
local Hero = Shared.Hero
local CtaButton = Shared.CtaButton
local GhostButton = Shared.GhostButton
local ProgressRow = Shared.ProgressRow
local UI_Footer = Shared.UI_Footer
local GetGroup = Shared.GetGroup
local ReleaseStatusChip = Shared.ReleaseStatusChip
local ActivityService = require("IdolCompany.Domain.ActivityService")
local PromotionService = require("IdolCompany.Domain.PromotionService")
local DomainShared = require("IdolCompany.Domain.Shared")
local TrophyMark = require("IdolCompany.UI.TrophyMark")
local ArchiveMark = require("IdolCompany.UI.ArchiveMark")

local function ActivityColor(COLORS, colorId)
    return (Catalogs.ACTIVITY_COLORS and Catalogs.ACTIVITY_COLORS[colorId]) or COLORS.disabled
end

local function PhaseOf(sim, group)
    if sim.GetGroupPhase then return sim:GetGroupPhase(group.id) end
    return ActivityService.PhaseOf(sim.state, group)
end

local function HeatBonusText(group)
    local bonus = ActivityService.HeatBonus(ActivityService.HeatOf(group))
    return string.format("粉丝激情 %d／100 · 回归期销量约 +%d%%", ActivityService.HeatOf(group), bonus.salesPct or 0)
end

local function GroupCenterIdol(sim, group)
    local roles = group and group.roles or {}
    for _, idolId in ipairs(group.memberIds or {}) do
        local role = roles[idolId] or roles[tostring(idolId)]
        if role == "center" then
            return sim.state.idols[idolId]
        end
    end
    local firstId = group.memberIds and group.memberIds[1]
    return firstId and sim.state.idols[firstId] or nil
end

local function GroupStatusText(sim, group, release)
    release = release or (sim.GetActiveRelease and sim:GetActiveRelease(group.id)) or nil
    if release then
        if release.state == "preparing" then
            return string.format("发行筹备 %.0f%%", PrepAvg(release))
        elseif release.state == "published" then
            local remain = math.max(0, (release.windowEndsAt or sim.state.now) - sim.state.now)
            return "回归期 · 剩 " .. Time.FormatDuration(remain)
        end
    end
    return ReleaseStatusChip(release, group)
end

-- 收集该组合参与过的所有已结算舞台/活动（打歌/综艺/电台），按时间倒序
local function CollectGroupStageEntries(sim, group)
    local entries = {}
    for _, release in pairs(sim.state.releases or {}) do
        if release.groupId == group.id and release.promo then
            for _, show in ipairs(release.promo.shows or {}) do
                if show.status == "done" and show.result then
                    table.insert(entries, { show = show, release = release })
                end
            end
        end
    end
    table.sort(entries, function(a, b)
        return (a.show.settledAt or a.show.startAt or 0) > (b.show.settledAt or b.show.startAt or 0)
    end)
    return entries
end

local function CurrentGroupActivities(sim, group)
    local now = sim.state.now
    local rows = {}
    local memberSet = {}
    for _, idolId in ipairs(group.memberIds or {}) do
        memberSet[idolId] = true
    end
    for _, schedule in ipairs(sim.state.schedules or {}) do
        if schedule.groupId == group.id or schedule.scope == "group" then
            local hit = schedule.groupId == group.id
            if not hit then
                for _, idolId in ipairs(schedule.idolIds or {}) do
                    if memberSet[idolId] then hit = true break end
                end
            end
            local endsAt = schedule.endsAt or 0
            if hit and endsAt > now then
                local def = schedule.activityId and Catalogs.Activity(schedule.activityId) or nil
                table.insert(rows, {
                    label = def and def.label or (schedule.kind == "rest" and "休息" or (schedule.kind == "practice" and "练习" or "活动")),
                    startAt = schedule.startedAt or schedule.startAt or now,
                    endsAt = endsAt,
                })
            end
        end
    end
    table.sort(rows, function(a, b) return (a.startAt or 0) < (b.startAt or 0) end)
    return rows
end

local OpenGroupHonors

local function ActivityProgressRow(UI, COLORS, label, value)
    value = math.max(0, math.min(100, tonumber(value) or 0))
    return UI.Panel {
        gap = 6,
        children = {
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                children = {
                    UI.Label { text = label, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, flexGrow = 1 },
                    UI.Label { text = string.format("%.0f%%", value), fontSize = 13, fontWeight = "bold", fontColor = COLORS.primary },
                },
            },
            UI.Panel {
                height = 16,
                backgroundColor = { 210, 196, 204, 255 },
                borderWidth = 0,
                borderRadius = 8,
                overflow = "hidden",
                children = value > 0 and {
                    UI.Panel {
                        width = string.format("%.0f%%", value),
                        height = "100%",
                        backgroundColor = COLORS.primary,
                        borderWidth = 0,
                        borderRadius = 8,
                    },
                } or {},
            },
        },
    }
end

local function OpenPrepareRelease(ctx, groupId)
    -- 直接打开库存专辑选择弹窗：有专辑就选，没有则由弹窗提示并跳转制作页
    M2Pages.OpenReleaseWizard(ctx, groupId)
end

local function ReleaseSongIds(release)
    local ids = {}
    if release and release.titleSongId then
        table.insert(ids, { id = release.titleSongId, kind = "title" })
    end
    for _, songId in ipairs((release and release.bsideSongIds) or {}) do
        table.insert(ids, { id = songId, kind = "bside" })
    end
    return ids
end

local function OpenPreparingAlbum(ctx, release)
    local sim = ctx.simulation
    local function openAlbum(album)
        if type(album) ~= "table" then return false end
        local target = album
        if not target.id and type(album.result) == "table" then
            target = album.result
        end
        if target.id and M2Pages.OpenAlbumDetail then
            ctx.hideAlbumScrap = true
            M2Pages.OpenAlbumDetail(ctx, target.id)
            return true
        end
        return false
    end
    local existing = release and release.albumId and sim.state.albums[release.albumId]
    if openAlbum(existing) then return end

    local ok, message, result = ctx.RunCommand("ResolveReleaseAlbum", {
        releaseId = release and release.id,
    }, function(cmdOk, cmdMessage, cmdResult)
        if cmdOk and openAlbum(cmdResult) then return end
        local latest = release and release.albumId and sim.state.albums[release.albumId]
        if openAlbum(latest) then return end
        ctx.SetNotice(cmdMessage or "找不到这张专辑")
    end)
    if openAlbum(result) then return end
    if ok then
        existing = release and release.albumId and sim.state.albums[release.albumId]
        if openAlbum(existing) then return end
        return
    end
    ctx.SetNotice(message or "找不到这张专辑")
end

local function MvReadyLabel(song)
    if Shared.SongHasMv(song) then return "MV 已就绪" end
    if song and song.mvState == "shooting" then return "MV 拍摄中" end
    return "未拍 MV"
end

local function RecordedLabel(song)
    if not song then return "曲目缺失" end
    if song.state == "recording" then return "录音中" end
    if song.state == "demo_ready" then return "待录音" end
    if song.recordedAt or song.state == "library_idle" then
        return "已录音"
    end
    return "未录音"
end

local function MvProgressValue(song)
    if Shared.SongHasMv(song) then return 100 end
    if song and song.mvState == "shooting" then return 50 end
    return 0
end

-- 发行计划内曲目的录音完成度（0-100），供筹备中状态板显示
local function ReleaseRecordProgress(state, release)
    if not release then return 0 end
    local songIds = {}
    if release.titleSongId then table.insert(songIds, release.titleSongId) end
    for _, id in ipairs(release.bsideSongIds or {}) do
        table.insert(songIds, id)
    end
    if #songIds == 0 then return 0 end
    local recorded = 0
    for _, id in ipairs(songIds) do
        local song = state.songs and state.songs[id]
        if Shared.SongIsRecorded(song) then recorded = recorded + 1 end
    end
    return recorded / #songIds * 100
end

local function ChecklistNotice(checklist)
    if checklist.ready then return "可以公开" end
    return table.concat(checklist.missing or {}, "、")
end

local function CompactAction(UI, text, onClick)
    return UI.Button {
        text = text,
        variant = "secondary",
        height = 36,
        fontSize = 12,
        flexGrow = 1,
        flexBasis = 0,
        onClick = onClick,
    }
end

function M2Pages.OpenReleaseProgress(ctx, releaseId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ctx.OpenModal({
        key = "release_progress",
        title = "进度",
        contentPadding = { 14, 16, 24, 16 },
        body = function()
            local release = sim.state.releases[releaseId]
            if not release then
                return UI.Label { text = "发行计划不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            local checklist = Shared.ReleaseChecklist(sim.state, release)
            local kids = {
                UI.Label {
                    text = checklist.ready and "可以公开" or "未齐",
                    fontSize = 18, fontWeight = "bold",
                    fontColor = checklist.ready and COLORS.mintText or COLORS.coral,
                },
            }
            for _, item in ipairs(checklist.required or checklist.items or {}) do
                table.insert(kids, UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    padding = { 10, 12 },
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line,
                    borderWidth = 1,
                    borderRadius = 12,
                    children = {
                        UI.Label {
                            text = item.label,
                            fontSize = 13, fontWeight = "bold",
                            fontColor = COLORS.text,
                            flexGrow = 1,
                        },
                        UI.Label {
                            text = item.ready and "完成" or "未完成",
                            fontSize = 12, fontWeight = "bold",
                            fontColor = item.ready and COLORS.mintText or COLORS.coral,
                        },
                    },
                })
            end
            table.insert(kids, ActivityProgressRow(UI, COLORS, "演唱训练", checklist.vocal or 0))
            table.insert(kids, ActivityProgressRow(UI, COLORS, "舞蹈筹备", checklist.dance or 0))
            table.insert(kids, UI.Panel { height = 28, flexShrink = 0 })
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
        end,
        footer = nil,
    })
end

function M2Pages.OpenReleaseSongDetail(ctx, releaseId, songId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    ctx.OpenModal({
        key = "release_song_detail",
        title = "曲目",
        body = function()
            local song = sim.state.songs[songId]
            local release = sim.state.releases[releaseId]
            if not song then
                return UI.Label { text = "曲目不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            local isTitle = release and release.titleSongId == songId
            local kids = {
                UI.Label {
                    text = (isTitle and "主打  " or "") .. (song.title or "未命名"),
                    fontSize = 20, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal",
                },
                UI.Label {
                    text = string.format("%s · %s · %s",
                        song.grade or "?",
                        RecordedLabel(song),
                        MvReadyLabel(song)),
                    fontSize = 12, fontColor = COLORS.caption,
                },
            }
            if song.mvState == "shooting" then
                local remain = math.max(0, (song.mvEndsAt or sim.state.now) - sim.state.now)
                table.insert(kids, UI.Label {
                    text = "拍摄中 · " .. Time.FormatDuration(remain),
                    fontSize = 13, fontWeight = "bold", fontColor = COLORS.hero,
                })
            elseif not Shared.SongHasMv(song) then
                local fee = (Catalogs.MV and Catalogs.MV.fee) or 22000
                local hours = (Catalogs.MV and Catalogs.MV.hours) or 6
                table.insert(kids, CtaButton(UI, string.format("拍摄 MV · %s", FormatNumber(fee)), function()
                    local ok = run("StartMusicVideo", { songId = songId })
                    if ok and ctx.RefreshModal then ctx.RefreshModal() end
                end))
                table.insert(kids, UI.Label {
                    text = Time.FormatHours(hours),
                    fontSize = 11, fontColor = COLORS.caption,
                })
            end
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 10, children = kids }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                {
                    text = "返回",
                    variant = "secondary",
                    onClick = function()
                        close()
                        M2Pages.OpenReleaseTracks(ctx, releaseId)
                    end,
                },
            })
        end,
    })
end

function M2Pages.OpenReleaseTracks(ctx, releaseId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ctx.OpenModal({
        key = "release_tracks",
        title = "曲目",
        body = function()
            local release = sim.state.releases[releaseId]
            if not release then
                return UI.Label { text = "发行计划不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            local kids = {}
            for _, entry in ipairs(ReleaseSongIds(release)) do
                local song = sim.state.songs[entry.id]
                local sid = entry.id
                local isTitle = entry.kind == "title"
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 4,
                    backgroundColor = isTitle and (COLORS.surfacePink or COLORS.chip) or COLORS.surface,
                    borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                    onClick = function()
                        if ctx.CloseModal then ctx.CloseModal() end
                        M2Pages.OpenReleaseSongDetail(ctx, releaseId, sid)
                    end,
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 8,
                            children = {
                                isTitle and Chip(UI, COLORS, "主打", true) or Chip(UI, COLORS, "曲目", false),
                                UI.Label {
                                    text = (song and song.title) or "未命名",
                                    fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
                                    flexGrow = 1, maxLines = 1,
                                },
                            },
                        },
                        UI.Label {
                            text = string.format("%s · %s",
                                RecordedLabel(song),
                                MvReadyLabel(song)),
                            fontSize = 11, fontColor = COLORS.caption,
                        },
                    },
                })
            end
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
        end,
        footer = function(close)
            return UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
        end,
    })
end

local function ConfirmDisbandGroup(ctx, group)
    local run = ctx.RunCommand
    M2Pages.Confirm(ctx, "解散组合",
        group.debuted and "已出道解散将扣除费用，且有进行中发行时不可解散。" or "确认解散该组合？成员将变为未入团。",
        "确认解散", function()
            local ok = run("DisbandGroup", { groupId = group.id })
            if ok then
                ui.groupsView = "list"
                ui.selectedGroupId = nil
                if ctx.Rebuild then ctx.Rebuild() end
            end
        end)
end

local function BuildStatusBoard(ctx, group)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local run = ctx.RunCommand
    local release = sim:GetActiveRelease(group.id)
    local kids = {}

    -- 回归结算：本轮回归已结束但尚未归档，停留在该状态供玩家查看报告
    local settledRelease = nil
    if group.currentReleaseId then
        local cur = sim.state.releases[group.currentReleaseId]
        if cur and cur.state == "ended" then settledRelease = cur end
    end

    if settledRelease then
        local s = settledRelease.summary or {}
        table.insert(kids, UI.Label { text = "当前状态  回归结算", fontSize = 12, fontWeight = "bold", fontColor = COLORS.primary })
        table.insert(kids, UI.Label { text = "《" .. settledRelease.title .. "》", fontSize = 22, fontWeight = "bold", fontColor = COLORS.text })
        table.insert(kids, UI.Label {
            text = string.format("销量 %s · 收入 %s · 一位 %d · 打歌 %d",
                FormatNumber(s.sales or 0), FormatNumber(s.revenue or 0),
                s.numberOnes or 0, s.sessions or 0),
            fontSize = 13, fontColor = COLORS.caption,
        })
        table.insert(kids, UI.Label {
            text = "本轮回归已结算。查看报告确认成绩后，即可结束本轮、开始下一轮发行。",
            fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
        })
        table.insert(kids, CtaButton(UI, "查看报告", function()
            M2Pages.OpenSummary(ctx, settledRelease)
        end))
    elseif release and release.state == "published" then
        local remain = math.max(0, (release.windowEndsAt or sim.state.now) - sim.state.now)
        local promo = release.promo or { stage = {}, sales = {} }
        table.insert(kids, UI.Label { text = "当前状态  回归中", fontSize = 12, fontWeight = "bold", fontColor = COLORS.primary })
        table.insert(kids, UI.Label { text = "《" .. release.title .. "》", fontSize = 22, fontWeight = "bold", fontColor = COLORS.text })
        table.insert(kids, UI.Label {
            id = "group_remain",
            text = "回归中 · 剩余 " .. Time.FormatDuration(remain),
            fontSize = 14, fontWeight = "bold", fontColor = COLORS.hero,
        })
        table.insert(kids, UI.Label {
            text = string.format("销量 %s · 一位 %d · 打歌 %d",
                FormatNumber((promo.sales and promo.sales.units) or 0),
                (promo.stage and promo.stage.numberOnes) or 0,
                (promo.stage and promo.stage.sessions) or 0),
            fontSize = 13, fontColor = COLORS.caption,
        })
        table.insert(kids, CtaButton(UI, "去活动页报名舞台", function()
            if ctx.SelectPage then ctx.SelectPage("rank") end
        end))
    elseif release and release.state == "preparing" then
        local checklist = Shared.ReleaseChecklist(sim.state, release)
        local canPublish = checklist.ready == true
        local titleSong = release.titleSongId and sim.state.songs[release.titleSongId]
        table.insert(kids, UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 8,
            children = {
                UI.Label {
                    text = "当前状态  筹备中",
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.primary,
                    flexGrow = 1,
                },
                UI.Button {
                    text = "取消",
                    variant = "secondary",
                    height = 32,
                    fontSize = 12,
                    width = 64,
                    onClick = function()
                        M2Pages.Confirm(ctx, "取消发行计划", "仅筹备阶段可取消。将退回 50% 筹备费，专辑回到库存。", "确认取消", function()
                            run("CancelReleasePlan", { releaseId = release.id })
                            if ctx.Rebuild then ctx.Rebuild() end
                        end)
                    end,
                },
            },
        })
        table.insert(kids, UI.Label { text = "《" .. release.title .. "》", fontSize = 22, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 })
        table.insert(kids, ActivityProgressRow(UI, COLORS, "曲目录音", ReleaseRecordProgress(sim.state, release)))
        table.insert(kids, ActivityProgressRow(UI, COLORS, "主打 MV", MvProgressValue(titleSong)))
        table.insert(kids, ActivityProgressRow(UI, COLORS, "演唱训练", release.prep.vocal or 0))
        table.insert(kids, ActivityProgressRow(UI, COLORS, "舞蹈筹备", release.prep.dance or 0))
        -- 曲目准备明细：每首歌的录音 / MV 拍摄状态（回归筹备的关键进度），id 供 main 实时刷新倒计时
        do
            local trackKids = {}
            for _, entry in ipairs(ReleaseSongIds(release)) do
                local song = sim.state.songs[entry.id]
                local recordText, recordColor = Shared.SongRecordTag(song, sim.state.now, COLORS)
                local mvText, mvColor = Shared.SongMvTag(song, sim.state.now, COLORS)
                local rowKids = {}
                if entry.kind == "title" then
                    table.insert(rowKids, Chip(UI, COLORS, "主打", true))
                end
                table.insert(rowKids, UI.Label {
                    text = (song and song.title) or "未命名",
                    fontSize = 12, fontWeight = "bold",
                    fontColor = COLORS.text,
                    flexGrow = 1, flexShrink = 1, maxLines = 1,
                })
                table.insert(rowKids, UI.Label {
                    id = "group_rec_" .. tostring(entry.id),
                    text = recordText,
                    fontSize = 10, fontWeight = "bold",
                    fontColor = recordColor, flexShrink = 0,
                })
                table.insert(rowKids, UI.Label {
                    id = "group_mv_" .. tostring(entry.id),
                    text = mvText,
                    fontSize = 10, fontWeight = "bold",
                    fontColor = mvColor, flexShrink = 0,
                })
                table.insert(trackKids, UI.Panel {
                    flexDirection = "row", alignItems = "center", gap = 6,
                    onClick = function()
                        M2Pages.OpenReleaseSongDetail(ctx, release.id, entry.id)
                    end,
                    children = rowKids,
                })
            end
            table.insert(kids, UI.Panel {
                padding = 10, gap = 6,
                backgroundColor = COLORS.chip,
                borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                children = trackKids,
            })
        end
        table.insert(kids, UI.Panel {
            flexDirection = "row",
            gap = 8,
            children = {
                CompactAction(UI, "专辑", function()
                    OpenPreparingAlbum(ctx, release)
                end),
                CompactAction(UI, "进度", function()
                    M2Pages.OpenReleaseProgress(ctx, release.id)
                end),
            },
        })
        table.insert(kids, UI.Button {
            text = "公开",
            variant = "primary",
            height = 52,
            fontSize = 16,
            fontWeight = "bold",
            width = "100%",
            onClick = function()
                if not canPublish then
                    ctx.SetNotice(ChecklistNotice(checklist))
                    return
                end
                M2Pages.Confirm(ctx, "公开", "确认后进入回归期。当前粉丝激情会兑成销量与舞台加成。", "公开", function()
                    run("PublishRelease", { releaseId = release.id })
                    if ctx.Rebuild then ctx.Rebuild() end
                end)
            end,
        })
    else
        table.insert(kids, UI.Label {
            text = "当前状态  " .. (group.debuted and "未回归" or "尚未出道"),
            fontSize = 12, fontWeight = "bold", fontColor = COLORS.primary,
        })
        if not group.debuted then
            table.insert(kids, UI.Label {
                text = "从库存里选一张这个团的专辑，开始出道筹备。",
                fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
            })
            table.insert(kids, CtaButton(UI, "发售专辑", function()
                OpenPrepareRelease(ctx, group.id)
            end))
        else
            local albums = sim.GetGroupAlbums and sim:GetGroupAlbums(group.id, "library") or {}
            if #albums > 0 then
                table.insert(kids, UI.Label {
                    text = string.format("库存专辑 %d 张，可直接发售回归。", #albums),
                    fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
                })
            else
                table.insert(kids, UI.Label {
                    text = "还没有指定给这个团的专辑。",
                    fontSize = 12, fontColor = COLORS.caption,
                })
            end
            table.insert(kids, CtaButton(UI, "发售专辑", function()
                OpenPrepareRelease(ctx, group.id)
            end))
        end
    end

    return UI.Panel {
        padding = 16, gap = 10,
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line, borderWidth = 1, borderRadius = 18,
        boxShadow = PANEL_SHADOW,
        children = kids,
    }
end

local function ResetBookDraft()
    ui.bookActivityId = nil
    ui.bookActivityScope = nil
    ui.bookActivityIdolIds = {}
end

local function ToggleBookIdol(idolId)
    local nextIds = {}
    local found = false
    for _, id in ipairs(ui.bookActivityIdolIds or {}) do
        if id == idolId then found = true else table.insert(nextIds, id) end
    end
    if not found then table.insert(nextIds, idolId) end
    ui.bookActivityIdolIds = nextIds
end

local function HasBookIdol(idolId)
    for _, id in ipairs(ui.bookActivityIdolIds or {}) do
        if id == idolId then return true end
    end
    return false
end

-- ========== 偶像档案 / 确认（统一组件） ==========

function M2Pages.BuildIdolProfileBody(ctx, idolId)
    local idol = ctx.simulation.state.idols[idolId]
    return IdolWidgets.BuildProfileBody(ctx, idol)
end

function M2Pages.OpenIdolProfile(ctx, idolId)
    IdolWidgets.OpenIdolProfile(ctx, idolId)
end

function M2Pages.Confirm(ctx, title, subtitle, confirmText, onConfirm)
    IdolWidgets.Confirm(ctx, title, subtitle, confirmText, onConfirm)
end

-- ========== 节目日程 ==========

function M2Pages.BuildShowScheduleBody(ctx, releaseId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local release = sim.state.releases[releaseId]
    if not release or not release.promo then
        return UI.Label { text = "暂无回归节目。出道/回归公开后会排出日程。", fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal" }
    end

    local weekLabels = { [0] = "日", [1] = "一", [2] = "二", [3] = "三", [4] = "四", [5] = "五", [6] = "六" }
    local pills = {
        UI.Button {
            text = "全部",
            variant = ui.showWeekday == nil and "primary" or "secondary",
            height = 32, fontSize = 10, width = 52,
            onClick = function()
                ui.showWeekday = nil
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
        },
    }
    for d = 0, 6 do
        local day = d
        table.insert(pills, UI.Button {
            text = "周" .. weekLabels[day],
            variant = ui.showWeekday == day and "primary" or "secondary",
            height = 32, fontSize = 10, width = 48,
            onClick = function()
                ui.showWeekday = day
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
        })
    end

    local rows = {
        UI.Panel { flexDirection = "row", gap = 4, children = pills },
        UI.Label {
            text = "当天三个节点：上午 11:00 / 下午 15:00 / 晚间 19:00。开演前都能报名，到点自动出结果。",
            fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
        },
    }
    local any = false
    local shows = {}
    for _, show in ipairs(release.promo.shows or {}) do table.insert(shows, show) end
    table.sort(shows, function(a, b) return (a.startAt or 0) < (b.startAt or 0) end)
    for _, show in ipairs(shows) do
        local wd = Time.Weekday(show.startAt)
        if ui.showWeekday == nil or ui.showWeekday == wd then
            any = true
            local joinState = PromotionService.JoinState(sim.state.now, show)
            local programId = PromotionService.ProgramIdOf(show)
            local program = programId and Catalogs.Program(programId) or nil
            local requirement = DomainShared.CompanyFanRequirement(sim, program or show, false)
            local action
            if joinState == "open" and requirement.met then
                action = UI.Button {
                    text = "报名",
                    variant = "primary", height = 36, fontSize = 11, width = 72,
                    onClick = function()
                        if ctx.CloseModal then ctx.CloseModal() end
                        if program and M2Pages.OpenShowBooking then
                            M2Pages.OpenShowBooking(ctx, program)
                        elseif ctx.SelectPage then
                            ctx.SelectPage("rank")
                        end
                    end,
                }
            elseif joinState == "open" then
                action = UI.Label {
                    text = "不可参加",
                    fontSize = 10, fontColor = COLORS.coral, width = 72, textAlign = "center",
                }
            elseif joinState == "live" then
                action = UI.Button {
                    text = "进行中",
                    variant = "primary", height = 36, fontSize = 11, width = 72,
                    onClick = function()
                        if M2Pages.OpenShowLive then
                            M2Pages.OpenShowLive(ctx, release.id, show.id)
                        end
                    end,
                }
            elseif joinState == "booked" then
                action = UI.Label {
                    text = "已报名",
                    fontSize = 10, fontColor = COLORS.mintText or COLORS.primaryPressed, width = 72, textAlign = "center",
                }
            else
                local label = show.status == "done" and "已出结果" or (show.status == "missed" and "未报名" or "已结束")
                action = UI.Label { text = label, fontSize = 10, fontColor = COLORS.caption, width = 72, textAlign = "center" }
            end
            table.insert(rows, UI.Panel {
                padding = 10, gap = 4,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line, borderWidth = 1,
                children = {
                    UI.Panel {
                        flexDirection = "row", alignItems = "center", gap = 8,
                        children = {
                            UI.Panel {
                                flexGrow = 1, gap = 2,
                                children = {
                                    UI.Label { text = Time.FormatClock(show.startAt), fontSize = 10, fontColor = COLORS.caption },
                                    UI.Label { text = show.name, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                                    UI.Label {
                                        text = string.format("%s · 难度%d · 报名费 %s",
                                            show.category == "music_show" and "打歌" or (show.category == "radio" and "电台" or "综艺"),
                                            show.difficulty or 0,
                                            FormatNumber(show.fee)),
                                        fontSize = 9, fontColor = COLORS.caption, whiteSpace = "normal",
                                    },
                                },
                            },
                            action,
                        },
                    },
                },
            })
        end
    end
    if not any then
        table.insert(rows, UI.Label { text = "暂无回归节目。出道/回归公开后会排出日程。", fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal" })
    end
    return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = rows }
end

function M2Pages.BuildWeeklyClockBody(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local weekLabels = { [0] = "日", [1] = "一", [2] = "二", [3] = "三", [4] = "四", [5] = "五", [6] = "六" }
    local rows = {
        UI.Label {
            text = "每周固定开演。回归期开演前都能报名，到点自动出结果。",
            fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
        },
    }
    local clock = sim.GetWeeklyShowClock and sim:GetWeeklyShowClock() or {}
    for _, item in ipairs(clock) do
        table.insert(rows, UI.Panel {
            padding = 10, gap = 2,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1,
            children = {
                UI.Label {
                    text = string.format("周%s %02d:00  %s", weekLabels[item.weekday] or "?", item.hour or 0, item.name),
                    fontSize = 13, fontWeight = "bold", fontColor = COLORS.text,
                },
                UI.Label {
                    text = (item.category == "music_show" and "打歌" or (item.category == "radio" and "电台" or "综艺"))
                        .. " · 报名费 " .. FormatNumber(item.fee or 0),
                    fontSize = 10, fontColor = COLORS.caption,
                },
            },
        })
    end
    return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = rows }
end

function M2Pages.OpenWeeklyClock(ctx)
    ctx.OpenModal({
        key = "weekly_clock",
        title = "每周舞台时间",
        body = function() return M2Pages.BuildWeeklyClockBody(ctx) end,
        footer = function(close)
            return UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
        end,
    })
end

function M2Pages.OpenShowSchedule(ctx, releaseId)
    ui.showWeekday = nil
    ctx.OpenModal({
        key = "show_schedule",
        title = "回归节目",
        body = function() return M2Pages.BuildShowScheduleBody(ctx, releaseId) end,
        footer = nil,
    })
end

local function OpenSlotEvents(ctx, groupId, slot)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    ctx.OpenModal({
        key = "slot_events",
        title = slot.label .. "档期",
        subtitle = Time.FormatClock(slot.startAt),
        body = function()
            local rows = {}
            if not slot.events or #slot.events == 0 then
                table.insert(rows, UI.Label { text = "这一格还空着。", fontSize = 12, fontColor = COLORS.caption })
            end
            for _, event in ipairs(slot.events or {}) do
                local names = table.concat(event.names or {}, "、")
                local action
                if event.kind == "show" and event.showStatus == "open" then
                    action = UI.Button {
                        text = "报名",
                        variant = "primary", height = 32, fontSize = 10, width = 68,
                        onClick = function()
                            if ctx.CloseModal then ctx.CloseModal() end
                            if ctx.SelectPage then ctx.SelectPage("rank") end
                        end,
                    }
                elseif event.kind == "show" then
                    local label = "已结束"
                    if event.showStatus == "booked" then label = "已报名"
                    elseif event.showStatus == "done" then label = "已出结果"
                    elseif event.showStatus == "open" then label = "可报名"
                    end
                    action = UI.Label {
                        text = label,
                        fontSize = 10, fontColor = COLORS.caption, width = 68, textAlign = "center",
                    }
                elseif event.kind == "activity" then
                    action = UI.Button {
                        text = "取消",
                        variant = "secondary", height = 32, fontSize = 10, width = 68,
                        onClick = function()
                            run("CancelActivity", { scheduleId = event.sourceId })
                            if ctx.CloseModal then ctx.CloseModal() end
                            M2Pages.OpenWeekGrid(ctx, groupId)
                        end,
                    }
                elseif event.kind == "practice" or event.kind == "rest" then
                    action = UI.Button {
                        text = "取消",
                        variant = "secondary", height = 32, fontSize = 10, width = 68,
                        onClick = function()
                            run("CancelSchedule", { scheduleId = event.sourceId })
                            if ctx.CloseModal then ctx.CloseModal() end
                            M2Pages.OpenWeekGrid(ctx, groupId)
                        end,
                    }
                else
                    action = UI.Label { text = event.kind == "producing" and "制作中" or "", fontSize = 10, fontColor = COLORS.caption, width = 68 }
                end
                table.insert(rows, UI.Panel {
                    padding = 10, gap = 4,
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line, borderWidth = 1,
                    children = {
                        UI.Label { text = event.label, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
                        UI.Label {
                            text = (names ~= "" and names or "全员") .. " · " .. Time.FormatHm(event.startAt) .. "–" .. Time.FormatHm(event.endsAt),
                            fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                        },
                        action,
                    },
                })
            end
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = rows }
        end,
        footer = function(close)
            return UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
        end,
    })
end

function M2Pages.BuildBookActivityBody(ctx, groupId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local group = GetGroup(sim, groupId)
    if not group then
        return UI.Label { text = "组合不存在", fontSize = 12, fontColor = COLORS.coral }
    end
    local phase = PhaseOf(sim, group)
    local kids = {
        UI.Label {
            text = ActivityService.PhaseLabel(phase) .. " · " .. HeatBonusText(group),
            fontSize = 11, fontColor = COLORS.mintText, whiteSpace = "normal",
        },
    }

    local order = { "teaser", "magazine", "social", "fansign" }
    for _, activityId in ipairs(order) do
        local def = Catalogs.Activity(activityId)
        if def then
            local phaseAllowed = Catalogs.ActivityAllowedInPhase(def, phase)
            local requirement = DomainShared.CompanyFanRequirement(sim, def, false)
            local allowed = phaseAllowed and requirement.met
            local selected = ui.bookActivityId == activityId
            local aid = activityId
            table.insert(kids, UI.Panel {
                padding = 10, gap = 4,
                backgroundColor = selected and COLORS.chip or COLORS.surface,
                borderColor = COLORS.line, borderWidth = 1,
                onClick = function()
                    if not requirement.met then
                        ctx.SetNotice(string.format("公司粉丝不足：当前 %d / 目标 %d",
                            requirement.current, requirement.required))
                        return
                    end
                    if not phaseAllowed then return end
                    ui.bookActivityId = aid
                    ui.bookActivityScope = def.scope == "both" and "group" or def.scope
                    ui.bookActivityIdolIds = {}
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end,
                children = {
                    UI.Panel {
                        flexDirection = "row", alignItems = "center", justifyContent = "space-between", gap = 8,
                        children = {
                            UI.Label {
                                text = def.label,
                                fontSize = 13, fontWeight = "bold",
                                fontColor = allowed and COLORS.text or COLORS.caption,
                            },
                            Chip(UI, COLORS, allowed and "可参加" or "不可参加", allowed),
                        },
                    },
                    UI.Label {
                        text = string.format("%s · %s · %s · 激情 +%d",
                            def.scope == "group" and "整团" or (def.scope == "member" and "个人" or "整团/个人"),
                            Time.FormatHours(def.durationHours or 0),
                            (def.fee or 0) > 0 and ("¥" .. FormatNumber(def.fee)) or "免费",
                            def.heat or 0),
                        fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                    },
                    UI.Label {
                        text = "公司粉丝 " .. FormatNumber(requirement.current) .. " / " .. FormatNumber(requirement.required),
                        fontSize = 10,
                        fontWeight = "bold",
                        fontColor = requirement.met and COLORS.mintText or COLORS.coral,
                    },
                },
            })
        end
    end

    local def = ui.bookActivityId and Catalogs.Activity(ui.bookActivityId) or nil
    if def then
        if def.scope == "both" then
            table.insert(kids, UI.Panel {
                flexDirection = "row", gap = 6,
                children = {
                    UI.Button {
                        text = "整团",
                        variant = ui.bookActivityScope == "group" and "primary" or "secondary",
                        height = 34, fontSize = 11, flexGrow = 1,
                        onClick = function()
                            ui.bookActivityScope = "group"
                            ui.bookActivityIdolIds = {}
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    },
                    UI.Button {
                        text = "个人",
                        variant = ui.bookActivityScope == "member" and "primary" or "secondary",
                        height = 34, fontSize = 11, flexGrow = 1,
                        onClick = function()
                            ui.bookActivityScope = "member"
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    },
                },
            })
        end
        if (ui.bookActivityScope or def.scope) == "member" then
            table.insert(kids, UI.Label { text = "选择成员（忙的人不可选）", fontSize = 11, fontWeight = "bold", fontColor = COLORS.text })
            local startAt = sim.state.now
            local endsAt = startAt + (def.durationHours or 4) * Time.HOUR
            for _, idolId in ipairs(group.memberIds or {}) do
                local idol = sim.state.idols[idolId]
                if idol then
                    local reason = ActivityService.BusyReason(sim.state, idolId, startAt, endsAt)
                    local selected = HasBookIdol(idolId)
                    local iid = idolId
                    table.insert(kids, UI.Button {
                        text = idol.name .. (reason and (" · 冲突") or (selected and " · 已选" or " · 空闲")),
                        variant = selected and "primary" or "secondary",
                        height = 36, fontSize = 11,
                        disabled = reason ~= nil,
                        onClick = function()
                            if reason then return end
                            ToggleBookIdol(iid)
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    })
                end
            end
        end
    end

    return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
end

function M2Pages.OpenBookActivity(ctx, groupId, opts)
    opts = opts or {}
    ResetBookDraft()
    ui.bookGroupId = groupId
    ui.bookWeekday = opts.weekday
    ui.bookSlotId = opts.slotId
    if opts.activityId then
        ui.bookActivityId = opts.activityId
        local def = Catalogs.Activity(opts.activityId)
        ui.bookActivityScope = def and (def.scope == "both" and "group" or def.scope) or "group"
    end
    if opts.weekOffset ~= nil then ui.scheduleWeekOffset = opts.weekOffset end
    ctx.OpenModal({
        key = "book_activity",
        title = "安排通告",
        body = function() return M2Pages.BuildBookActivityBody(ctx, groupId) end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "现在开始",
                    variant = "primary",
                    onClick = function()
                        if not ui.bookActivityId then
                            ctx.SetNotice("请先选择活动")
                            return
                        end
                        local def = Catalogs.Activity(ui.bookActivityId)
                        local scope = ui.bookActivityScope or (def and def.scope)
                        local ok = ctx.RunCommand("BookActivity", {
                            groupId = groupId,
                            activityId = ui.bookActivityId,
                            scope = scope,
                            idolIds = scope == "member" and ui.bookActivityIdolIds or nil,
                        })
                        if ok then
                            close()
                            if ctx.Rebuild then ctx.Rebuild() end
                        end
                    end,
                },
            })
        end,
    })
end

local function BuildSlotCell(ctx, group, day, slot, weekOffset)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local blocks = {}
    for _, block in ipairs(slot.blocks or {}) do
        local title = block.groupWide and block.label or ((block.names[1] or "") .. " · " .. block.label)
        if (block.more or 0) > 0 then
            title = title .. " +" .. tostring(block.more)
        end
        local bg = ActivityColor(COLORS, block.color)
        local fg = block.color == "show" and COLORS.white or COLORS.text
        table.insert(blocks, UI.Panel {
            width = "100%",
            minHeight = 20,
            padding = { 2, 4 },
            backgroundColor = bg,
            borderRadius = 4,
            children = {
                UI.Label { text = title, fontSize = 9, fontWeight = "bold", fontColor = fg, maxLines = 1 },
            },
        })
    end
    if #blocks == 0 then
        table.insert(blocks, UI.Label {
            text = "—",
            fontSize = 11, fontColor = COLORS.caption, textAlign = "center",
        })
    end
    return UI.Panel {
        flexGrow = 1, flexBasis = 0, minHeight = 44, padding = 4, gap = 2,
        justifyContent = "center",
        backgroundColor = slot.current and COLORS.chip or (slot.past and COLORS.disabled or COLORS.surface),
        borderColor = day.isToday and COLORS.primary or COLORS.line,
        borderWidth = 1, borderRadius = 6,
        onClick = function()
            if slot.empty then return end
            OpenSlotEvents(ctx, group.id, slot)
        end,
        children = blocks,
    }
end

function M2Pages.BuildWeekGridBody(ctx, groupId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local group = GetGroup(sim, groupId)
    if not group then
        return UI.Label { text = "组合不存在", fontSize = 12, fontColor = COLORS.coral }
    end
    local weekOffset = ui.scheduleWeekOffset or 0
    local grid = sim:GetWeekGrid(group.id, weekOffset)
    if not grid then
        return UI.Label { text = "档期表不可用", fontSize = 12, fontColor = COLORS.caption }
    end

    local headerCells = {
        UI.Panel {
            width = 44, justifyContent = "center",
            children = { UI.Label { text = "星期", fontSize = 9, fontColor = COLORS.caption, textAlign = "center" } },
        },
    }
    for _, slotDef in ipairs(Catalogs.SCHEDULE_SLOTS) do
        table.insert(headerCells, UI.Panel {
            flexGrow = 1, flexBasis = 0, alignItems = "center", justifyContent = "center",
            children = {
                UI.Label {
                    text = slotDef.label,
                    fontSize = 11, fontWeight = "bold",
                    fontColor = COLORS.text, textAlign = "center",
                },
            },
        })
    end

    local rows = {
        UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 6,
            children = {
                UI.Label {
                    text = weekOffset == 0 and "本周档期" or "下周档期",
                    fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, flexGrow = 1,
                },
                UI.Button {
                    text = "本周",
                    variant = weekOffset == 0 and "primary" or "secondary",
                    height = 28, fontSize = 10, width = 52,
                    onClick = function()
                        ui.scheduleWeekOffset = 0
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                },
                UI.Button {
                    text = "下周",
                    variant = weekOffset == 1 and "primary" or "secondary",
                    height = 28, fontSize = 10, width = 52,
                    onClick = function()
                        ui.scheduleWeekOffset = 1
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                },
            },
        },
        UI.Panel { flexDirection = "row", gap = 4, children = headerCells },
    }

    for _, day in ipairs(grid.days) do
        local cells = {
            UI.Panel {
                width = 44, justifyContent = "center", alignItems = "center", gap = 0,
                children = {
                    UI.Label {
                        text = "周" .. day.label,
                        fontSize = 11, fontWeight = "bold",
                        fontColor = day.isToday and COLORS.primary or COLORS.text,
                        textAlign = "center",
                    },
                    UI.Label { text = day.dateText, fontSize = 8, fontColor = COLORS.caption, textAlign = "center" },
                },
            },
        }
        for _, slot in ipairs(day.slots) do
            table.insert(cells, BuildSlotCell(ctx, group, day, slot, weekOffset))
        end
        table.insert(rows, UI.Panel { flexDirection = "row", gap = 4, children = cells })
    end

    table.insert(rows, UI.Label {
        text = "舞台节目在舞台页报名，不占档期。预告片、杂志、社交更新、见面会在组合页安排。",
        fontSize = 9, fontColor = COLORS.caption, whiteSpace = "normal",
    })
    return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 6, children = rows }
end

function M2Pages.OpenWeekGrid(ctx, groupId)
    ui.scheduleWeekOffset = ui.scheduleWeekOffset or 0
    ctx.OpenModal({
        key = "week_grid",
        title = "查看档期",
        body = function() return M2Pages.BuildWeekGridBody(ctx, groupId) end,
        footer = function(close)
            return UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
        end,
    })
end

function M2Pages.OpenSummary(ctx, release)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local s = release.summary or {}
    local kindLabel = s.kind == "debut" and "出道" or (s.kind == "comeback" and "回归" or "回归期")
    ctx.OpenModal({
        key = "promo_summary",
        title = "回归详情报告",
        subtitle = kindLabel .. " · 《" .. (s.titleSongName ~= "" and s.titleSongName or release.title) .. "》",
        body = function()
            local kids = {}
            -- 头部：组合 / 评级 / 回归天数
            table.insert(kids, UI.Label {
                text = string.format("%s · %s · 回归期 %d 天",
                    (s.groupName ~= nil and s.groupName ~= "") and s.groupName or "组合",
                    (s.grade ~= nil and s.grade ~= "") and ("评级 " .. s.grade) or "双轨总结",
                    s.windowDays or release.windowDays or 0),
                fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal",
            })

            -- 成绩总览卡：销量 / 收入 / 净利 / 热度 / 一位
            local function StatCard(label, value, tint)
                return UI.Panel {
                    flexGrow = 1, flexBasis = 0,
                    padding = { 8, 6 }, gap = 2,
                    alignItems = "center",
                    backgroundColor = COLORS.disabled,
                    borderRadius = 12,
                    children = {
                        UI.Label { text = value, fontSize = 14, fontWeight = "bold", fontColor = tint or COLORS.text, maxLines = 1 },
                        UI.Label { text = label, fontSize = 10, fontColor = COLORS.caption, maxLines = 1 },
                    },
                }
            end
            local function StatRow(cards)
                local row = {}
                for _, c in ipairs(cards) do table.insert(row, c) end
                return UI.Panel { flexDirection = "row", gap = 6, children = row }
            end
            table.insert(kids, StatRow({
                StatCard("销量", FormatNumber(s.sales or 0)),
                StatCard("收入", FormatNumber(s.revenue or 0)),
                StatCard("净利", FormatNumber(s.net or 0), (s.net or 0) >= 0 and COLORS.mintText or COLORS.primaryPressed),
            }))
            table.insert(kids, StatRow({
                StatCard("热度", FormatNumber(s.heat or 0)),
                StatCard("一位", tostring(s.numberOnes or 0)),
                StatCard("打歌", tostring(s.sessions or 0)),
            }))

            -- 舞台轨：每场结算明细
            if type(s.shows) == "table" and #s.shows > 0 then
                table.insert(kids, UI.Label { text = "舞台轨", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
                for _, sh in ipairs(s.shows) do
                    local oneMark = sh.numberOne and " · 一位!" or ""
                    table.insert(kids, UI.Panel {
                        padding = 10, gap = 2,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                        children = {
                            UI.Label {
                                text = (sh.name or "节目") .. oneMark .. " · " .. Time.FormatClock(sh.startAt or 0),
                                fontSize = 11, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal",
                            },
                            UI.Label {
                                text = string.format("得分 %d · 第 %d/%d 名 · 涨粉 %s%s",
                                    sh.score or 0, sh.rank or 0, sh.total or 0,
                                    FormatNumber(sh.stageFans or 0),
                                    (sh.fee and sh.fee > 0) and (" · 报名费 " .. FormatNumber(sh.fee)) or ""),
                                fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                            },
                        },
                    })
                end
            end

            -- 销量与成本构成
            local bd = s.breakdown or {}
            local cost = bd.cost or {}
            local prepFee = cost.prepFee or 0
            local stageFee = cost.stageFee or s.stageFee or 0
            local payroll = cost.payroll or 0
            table.insert(kids, UI.Label { text = "销量与成本", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
            if prepFee > 0 or stageFee > 0 or payroll > 0 then
                table.insert(kids, UI.Label {
                    text = string.format("收入  销量 %s\n成本  筹备费 %s · 报名费 %s · 薪酬 %s\n净利  %s",
                        FormatNumber(s.revenue or 0),
                        FormatNumber(prepFee), FormatNumber(stageFee), FormatNumber(payroll),
                        FormatNumber(s.net or 0)),
                    fontSize = 11, fontColor = COLORS.text, whiteSpace = "normal",
                })
            else
                table.insert(kids, UI.Label {
                    text = string.format("销量 %s · 收入 %s · 估算成本 %s · 净利 %s",
                        FormatNumber(s.sales or 0), FormatNumber(s.revenue or 0),
                        FormatNumber(s.costEst or 0), FormatNumber(s.net or 0)),
                    fontSize = 11, fontColor = COLORS.text, whiteSpace = "normal",
                })
            end

            -- 成员表现：优先聚合明细，旧档回退到 members
            local memberRows = s.memberStats or {}
            if #memberRows == 0 and type(s.members) == "table" then
                for _, m in ipairs(s.members) do
                    table.insert(memberRows, {
                        idolId = m.idolId,
                        name = m.name,
                        part = m.part or 0,
                        completionAvg = nil,
                        fanGain = m.personalFans or 0,
                    })
                end
            end
            if #memberRows > 0 then
                table.insert(kids, UI.Label { text = "成员表现", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
                for _, m in ipairs(memberRows) do
                    local idol = sim and sim.state.idols[m.idolId]
                    local iid = idol and idol.id
                    local completion = m.completionAvg
                    table.insert(kids, UI.Panel {
                        padding = 10, gap = 2,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                        onClick = iid and function() M2Pages.OpenIdolProfile(ctx, iid) end or nil,
                        children = {
                            UI.Label {
                                text = m.name or "成员",
                                fontSize = 11, fontWeight = "bold", fontColor = COLORS.text,
                            },
                            UI.Label {
                                text = string.format("Part %d%% · 完成度 %s · 上舞台 %d 场 · 涨粉 %s",
                                    m.part or 0,
                                    completion and (tostring(completion) .. "%") or "—",
                                    m.shows or 0,
                                    FormatNumber(m.fanGain or 0)),
                                fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                            },
                        },
                    })
                end
            end

            -- 粉丝热评
            if type(s.comments) == "table" and #s.comments > 0 then
                table.insert(kids, UI.Label { text = "粉丝热评", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
                for i, line in ipairs(s.comments) do
                    if i > 5 then break end
                    table.insert(kids, UI.Label {
                        text = "「" .. tostring(line) .. "」",
                        fontSize = 11, fontColor = COLORS.mintText, whiteSpace = "normal",
                    })
                end
            end
            -- 查看模拟微博评论区（成员/曲目/舞台反馈的完整模拟评论）
            table.insert(kids, GhostButton(UI, "查看微博评论区", function()
                M2Pages.OpenWeiboPostByRelease(ctx, release.id)
            end))
            table.insert(kids, UI.Label {
                text = "结束原因：" .. tostring(s.reason or "") .. " · 结束于 " .. Time.FormatClock(s.endedAt or 0),
                fontSize = 10, fontColor = COLORS.caption,
            })
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
        end,
        footer = function(close)
            -- 即时结算场景（本组合当前回归）→ 提供「回归结束」归档并循环到下一轮
            local group = sim.state.groups[release.groupId]
            local isCurrentSettled = group ~= nil
                and group.currentReleaseId == release.id
                and release.state == "ended"
            if isCurrentSettled then
                return UI_Footer(ctx, {
                    {
                        text = "关闭",
                        variant = "secondary",
                        onClick = close,
                    },
                    {
                        text = "回归结束",
                        variant = "primary",
                        onClick = function()
                            local ok = ctx.RunCommand("CloseRelease", { releaseId = release.id })
                            if ok then
                                close()
                                if ctx.Rebuild then ctx.Rebuild() end
                            end
                        end,
                    },
                })
            end
            return UI_Footer(ctx, { { text = "知道了", variant = "primary", onClick = close } })
        end,
    })
end

-- ========== 建团 Wizard ==========

local function BuildGroupList(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local contention = sim:GetContentionStatus()
    local children = {
        Hero(UI, COLORS, PANEL_SHADOW, "组合工作室",
            string.format("%s · 团 %d · 发行中 %d · 练习中 %d 人",
                contention.message or "",
                contention.groupCount or 0,
                contention.activeReleases or 0,
                contention.training or 0),
            "组建新组合", function()
                M2Pages.OpenCreateWizard(ctx)
            end),
    }

    local groups = sim:GetGroups()
    if #groups == 0 then
        table.insert(children, UI.Panel {
            padding = 14, gap = 6,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
            children = {
                UI.Label { text = "还没有组合", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
            },
        })
        return children
    end

    for _, group in ipairs(groups) do
        local gid = group.id
        table.insert(children, IdolWidgets.GroupCard(ctx, {
            group = group,
            sim = sim,
            onClick = function()
                ui.selectedGroupId = gid
                ui.groupsView = "detail"
                if ctx.Rebuild then ctx.Rebuild() end
            end,
        }))
    end
    return children
end

local function BuildPrepCard(ctx, group, release)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local checklist = Shared.ReleaseChecklist(sim.state, release)
    local canPublish = checklist.ready == true
    local titleSong = sim.state.songs[release.titleSongId]
    local publishLabel = group.debuted and "回归公开" or "出道公开"
    local kids = {
        UI.Label { text = "发行筹备", fontSize = 12, fontWeight = "bold", fontColor = COLORS.lemonText },
        UI.Label { text = "《" .. release.title .. "》 · " .. (titleSong and titleSong.title or "主打"), fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
        ProgressRow(UI, COLORS, "演唱训练筹备", release.prep.vocal or 0),
        ProgressRow(UI, COLORS, "舞蹈筹备", release.prep.dance or 0),
        ProgressRow(UI, COLORS, "主打 MV", Shared.SongHasMv(titleSong) and 100 or (titleSong and titleSong.mvState == "shooting" and 50 or 0)),
        UI.Label {
            text = string.format("%s · %d 天", canPublish and "可以公开" or "筹备中", release.windowDays or 0),
            fontSize = 11,
            fontColor = canPublish and COLORS.mintText or COLORS.coral,
        },
        CtaButton(UI, publishLabel, function()
            if not canPublish then return end
            M2Pages.Confirm(ctx, publishLabel, "确认后进入回归期，当前粉丝激情将兑成销量与舞台加成。歌曲占用不可回库。", publishLabel .. "！！", function()
                run("PublishRelease", { releaseId = release.id })
            end)
        end, not canPublish),
        GhostButton(UI, "查看曲目", function()
            M2Pages.OpenReleaseTracks(ctx, release.id)
        end),
        GhostButton(UI, "进度", function()
            M2Pages.OpenReleaseProgress(ctx, release.id)
        end),
        GhostButton(UI, "去练主打", function()
            if ctx.SelectRoom then ctx.SelectRoom("practice") end
            if ctx.SelectPage then ctx.SelectPage("rooms") end
        end),
        GhostButton(UI, "取消发行计划", function()
            M2Pages.Confirm(ctx, "取消发行计划", "仅筹备阶段可取消。将退回 50% 筹备费，专辑回到库存。", "确认取消", function()
                run("CancelReleasePlan", { releaseId = release.id })
            end)
        end),
    }
    -- Part 列表
    local partLines = {}
    for idolId, percent in pairs(release.parts or {}) do
        local idol = sim.state.idols[idolId]
        table.insert(partLines, string.format("%s %d%%", idol and idol.name or idolId, percent))
    end
    if #partLines > 0 then
        table.insert(kids, 3, UI.Label { text = "Part  " .. table.concat(partLines, " · "), fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" })
    end
    return UI.Panel {
        padding = 12, gap = 8,
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line, borderWidth = 1,
        children = kids,
    }
end

local function BuildLiveCard(ctx, group, release)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local remain = math.max(0, (release.windowEndsAt or sim.state.now) - sim.state.now)
    local promo = release.promo
    return UI.Panel {
        gap = 8,
        children = {
            UI.Panel {
                padding = 12, gap = 6,
                backgroundColor = COLORS.hero,
                borderColor = COLORS.line, borderWidth = 1,
                children = {
                    UI.Label { text = "回归期", fontSize = 10, fontWeight = "bold", fontColor = COLORS.primary },
                    UI.Label { text = "《" .. release.title .. "》", fontSize = 16, fontWeight = "bold", fontColor = COLORS.white },
                    UI.Label {
                        id = "group_live_remain",
                        text = string.format("剩余 %s · 舞台粉 %s · 销量 %s · 一位 %d",
                            Time.FormatDuration(remain),
                            FormatNumber(promo.stage.fanGain or 0),
                            FormatNumber(promo.sales.units or 0),
                            promo.stage.numberOnes or 0),
                        fontSize = 10, fontColor = COLORS.heroSub, whiteSpace = "normal",
                    },
                },
            },
            UI.Panel {
                padding = 12, gap = 6,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line, borderWidth = 1,
                children = {
                    UI.Label { text = "双轨看板", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
                    UI.Label {
                        text = string.format("销量轨  销量 %s · 收入 %s\n舞台轨  打歌 %d · 热度 %.0f · 其他曲目 %d",
                            FormatNumber(promo.sales.units), FormatNumber(promo.sales.revenue),
                            promo.stage.sessions or 0, promo.stage.heat or 0, #(release.bsideSongIds or {})),
                        fontSize = 11, fontColor = COLORS.mintText, whiteSpace = "normal",
                    },
                    UI.Button {
                        text = "去活动页报名舞台",
                        variant = "primary", height = 40, fontSize = 11,
                        onClick = function()
                            if ctx.CloseModal then ctx.CloseModal() end
                            if ctx.SelectPage then ctx.SelectPage("rank") end
                        end,
                    },
                    GhostButton(UI, "查看微博评论区", function()
                        M2Pages.OpenWeiboPostByRelease(ctx, release.id)
                    end),
                    CtaButton(UI, "提前结束回归期", function()
                        M2Pages.Confirm(ctx, "提前结束回归期", "将按当前进度结算双轨，无法继续接回归节目。", "结束并结算", function()
                            local ok = run("EndPromoWindow", { releaseId = release.id })
                            if ok then
                                local latest = sim.state.releases[release.id]
                                if latest and latest.summary then
                                    M2Pages.OpenSummary(ctx, latest)
                                end
                            end
                        end)
                    end),
                },
            },
        },
    }
end

OpenGroupHonors = function(ctx, groupId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ctx.OpenModal({
        key = "group_honors",
        title = "回归档案",
        modalFit = "portrait",
        modalHeightRatio = 0.98,
        body = function()
            local group = GetGroup(sim, groupId)
            if not group then
                return UI.Label { text = "组合不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            local stageEntries = CollectGroupStageEntries(sim, group)
            -- 撑高弹窗并留底部余量：minHeight 让内容区占满可用高度，内容下方自然留白
            local screenH = (UI.GetHeight and UI.GetHeight()) or 800
            local bodyMinH = math.max(360, math.floor(screenH * 0.95) - 100)
            local kids = {}
            if #stageEntries == 0 then
                table.insert(kids, UI.Label {
                    text = "还没有参与过舞台或活动的结算。完成打歌/综艺/电台后，成绩会记在这里。",
                    fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
                })
            else
                -- 效果胶囊：柔粉底圆角，一位金色、涨粉薄荷绿
                local function Pill(text, tint)
                    return UI.Panel {
                        flexDirection = "row", alignItems = "center",
                        padding = { 4, 10 },
                        borderRadius = 999,
                        backgroundColor = COLORS.chip,
                        children = {
                            UI.Label {
                                text = text,
                                fontSize = 11, fontWeight = "bold",
                                fontColor = tint or COLORS.text, maxLines = 1,
                            },
                        },
                    }
                end
                for _, entry in ipairs(stageEntries) do
                    local sh = entry.show
                    local rel = entry.release
                    local r = sh.result or {}
                    local one = r.numberOne == true
                    -- 效果胶囊：综艺看收视，电台看收听，其余看涨粉
                    local pills = {}
                    if one then
                        table.insert(pills, Pill("🏆 一位", COLORS.lemonText))
                    end
                    table.insert(pills, Pill(string.format("得分 %d", r.score or 0)))
                    table.insert(pills, Pill(string.format("第 %d/%d 名", r.rank or 0, r.total or 0)))
                    if sh.category == "variety" then
                        table.insert(pills, Pill(string.format("收视 %s", FormatNumber(r.viewers or 0))))
                    elseif sh.category == "radio" then
                        table.insert(pills, Pill(string.format("收听 %s", FormatNumber(r.listeners or 0))))
                    else
                        table.insert(pills, Pill(string.format("涨粉 %s", FormatNumber(r.stageFans or 0)), COLORS.mintText))
                    end
                    table.insert(kids, UI.Panel {
                        padding = 12, gap = 6,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                        onClick = function() M2Pages.OpenShowResult(ctx, rel.id, sh.id, { compact = true }) end,
                        children = {
                            -- 标题行：节目名放大居左，时间靠右
                            UI.Panel {
                                flexDirection = "row", alignItems = "center", gap = 8,
                                children = {
                                    UI.Label {
                                        text = sh.name or "节目",
                                        fontSize = 16, fontWeight = "bold",
                                        fontColor = COLORS.text,
                                        flexGrow = 1, flexShrink = 1, maxLines = 1,
                                    },
                                    UI.Label {
                                        text = Time.FormatClock(sh.startAt or 0),
                                        fontSize = 11, fontColor = COLORS.caption, maxLines = 1,
                                    },
                                },
                            },
                            -- 回归曲（深色大字）
                            UI.Label {
                                text = string.format("回归曲《%s》", rel.title or "—"),
                                fontSize = 13, fontWeight = "bold",
                                fontColor = COLORS.text, whiteSpace = "normal",
                            },
                            -- 效果胶囊行
                            UI.Panel {
                                flexDirection = "row", flexWrap = "wrap", gap = 6, alignItems = "center",
                                children = pills,
                            },
                        },
                    })
                end
            end
            -- 底部留白
            table.insert(kids, UI.Panel { height = 30, flexShrink = 0 })

            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 10, minHeight = bodyMinH, children = kids }
        end,
    })
end

local function BuildGroupDetail(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local group = GetGroup(sim, ui.selectedGroupId)
    if not group then
        ui.groupsView = "list"
        return BuildGroupList(ctx)
    end
    local children = {
        UI.Panel {
            flexDirection = "row", gap = 8, alignItems = "center",
            children = {
                UI.Button {
                    text = "← 组合",
                    variant = "secondary", height = 36, fontSize = 12, width = 88,
                    borderWidth = 0, borderRadius = 12,
                    onClick = function()
                        ui.groupsView = "list"
                        ui.selectedGroupId = nil
                        if ctx.Rebuild then ctx.Rebuild() end
                    end,
                },
                UI.Panel { flexGrow = 1 },
                UI.Button {
                    text = "解散",
                    variant = "secondary", height = 36, fontSize = 12, width = 72,
                    borderWidth = 0, borderRadius = 12,
                    onClick = function() ConfirmDisbandGroup(ctx, group) end,
                },
            },
        },
        UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 12,
            padding = 16,
            backgroundColor = COLORS.hero,
            borderColor = COLORS.line, borderWidth = 0, borderRadius = 20,
            boxShadow = PANEL_SHADOW,
            children = {
                UI.Panel {
                    flexGrow = 1,
                    gap = 10,
                    children = {
                        UI.Label { text = group.name, fontSize = 22, fontWeight = "bold", fontColor = COLORS.white },
                        UI.Panel {
                            flexDirection = "row", flexWrap = "wrap", gap = 6,
                            children = {
                                Chip(UI, COLORS, FormLabel(group.form), false),
                                Chip(UI, COLORS, Catalogs.StyleLabel(group.groupStyle), false),
                                Chip(UI, COLORS, group.debuted and "已出道" or "未出道", group.debuted),
                            },
                        },
                        UI.Panel {
                            flexDirection = "row", gap = 16, alignItems = "flex-end",
                            children = {
                                UI.Panel {
                                    gap = 2, flexGrow = 1,
                                    children = {
                                        UI.Label { text = "粉丝", fontSize = 10, fontColor = COLORS.heroSub },
                                        UI.Label {
                                            text = FormatNumber(group.groupFans),
                                            fontSize = 18, fontWeight = "bold", fontColor = COLORS.white,
                                        },
                                    },
                                },
                                UI.Panel {
                                    gap = 2, flexGrow = 1,
                                    children = {
                                        UI.Label { text = "粉丝激情", fontSize = 10, fontColor = COLORS.heroSub },
                                        UI.Label {
                                            text = tostring(ActivityService.HeatOf(group)) .. "／100",
                                            fontSize = 18, fontWeight = "bold", fontColor = COLORS.primary,
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
                UI.Panel {
                    flexDirection = "row",
                    gap = 8,
                    alignItems = "center",
                    children = {
                        UI.Panel {
                            width = 52, height = 52,
                            alignItems = "center",
                            justifyContent = "center",
                            backgroundColor = { 255, 255, 255, 18 },
                            borderRadius = 16,
                            onClick = function() M2Pages.OpenGroupTrophies(ctx, group.id) end,
                            children = {
                                TrophyMark { width = 36, height = 42 },
                            },
                        },
                        UI.Panel {
                            width = 52, height = 52,
                            alignItems = "center",
                            justifyContent = "center",
                            backgroundColor = { 255, 255, 255, 18 },
                            borderRadius = 16,
                            onClick = function() OpenGroupHonors(ctx, group.id) end,
                            children = {
                                ArchiveMark { width = 36, height = 42 },
                            },
                        },
                    },
                },
            },
        },
        BuildStatusBoard(ctx, group),
    }

    local running = CurrentGroupActivities(sim, group)
    if #running > 0 then
        table.insert(children, UI.Label { text = "进行中通告", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
        for _, row in ipairs(running) do
            table.insert(children, UI.Label {
                id = "group_running_" .. tostring(row.startAt or row.endsAt or row.label),
                text = row.label .. " · " .. Time.FormatHm(row.endsAt) .. " 结束",
                fontSize = 12, fontColor = COLORS.caption,
            })
        end
    end

    table.insert(children, UI.Label { text = "成员", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
    do
        local cards = {}
        for _, idolId in ipairs(group.memberIds) do
            local idol = sim.state.idols[idolId]
            if idol then
                local iid = idol.id
                table.insert(cards, IdolWidgets.IdolCard(ctx, {
                    idol = idol,
                    sim = sim,
                    subtitle = IdolWidgets.StatusLabel(idol, sim),
                    onClick = function() M2Pages.OpenIdolProfile(ctx, iid) end,
                }))
            end
        end
        table.insert(children, IdolWidgets.IdolCardGrid(ctx, cards, 3))
    end

    return children
end

function M2Pages.BuildGroups(ctx)
    if ui.groupsView == "detail" and ui.selectedGroupId then
        return BuildGroupDetail(ctx)
    end
    return BuildGroupList(ctx)
end
end
