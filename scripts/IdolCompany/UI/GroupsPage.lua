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
local RoomService = require("IdolCompany.Domain.RoomService")
local TrophyMark = require("IdolCompany.UI.TrophyMark")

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

-- 公开前的飘字提示：未齐时提示主打录音或 MV 未完成
local function ChecklistNotice(checklist, sim, release)
    if checklist.ready then return "可以公开" end
    local titleSong = release and release.titleSongId and sim and sim.state.songs[release.titleSongId] or nil
    if not checklist.titleHasMv or not Shared.SongIsRecorded(titleSong) then
        return "主打录音或MV未完成"
    end
    return "还有曲目未录音"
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


-- 回归进度（拆分自本文件，见 IdolCompany/UI/GroupsPageRelease.lua）
require("IdolCompany.UI.GroupsPageRelease")(M2Pages, {
    ActivityProgressRow = ActivityProgressRow,
    ChecklistNotice = ChecklistNotice,
    CompactAction = CompactAction,
    Confirm = M2Pages.Confirm,
    MvProgressValue = MvProgressValue,
    MvReadyLabel = MvReadyLabel,
    OpenPrepareRelease = OpenPrepareRelease,
    OpenPreparingAlbum = OpenPreparingAlbum,
    RecordedLabel = RecordedLabel,
    ReleaseRecordProgress = ReleaseRecordProgress,
    ReleaseSongIds = ReleaseSongIds,
})
local _release = M2Pages.GroupsPageRelease
local BuildStatusBoard = _release.BuildStatusBoard
local ConfirmDisbandGroup = _release.ConfirmDisbandGroup
local OpenReleaseProgress = _release.OpenReleaseProgress
local OpenReleaseTracks = _release.OpenReleaseTracks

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

function M2Pages.OpenSummary(ctx, release)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local s = release.summary or {}
    local kindLabel = s.kind == "debut" and "出道" or (s.kind == "comeback" and "回归" or "回归期")
    ctx.OpenModal({
        key = "promo_summary",
        title = "回归结算",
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

            -- 舞台轨：回归期节目表结算（打歌场次 / 一位 / 舞台涨粉 / 热度）
            if (s.stageSessions or 0) > 0 or (s.stageNumberOnes or 0) > 0 then
                table.insert(kids, StatRow({
                    StatCard("打歌", tostring(s.stageSessions or 0)),
                    StatCard("一位", tostring(s.stageNumberOnes or 0),
                        (s.stageNumberOnes or 0) > 0 and COLORS.mintText or nil),
                    StatCard("舞台涨粉", FormatNumber(s.stageFanGain or 0)),
                    StatCard("热度", FormatNumber(s.stageHeat or 0)),
                }))
            end

            -- 回归报告已下线：成本构成 / 成员表现 / 粉丝热评 / 微博评论区入口不再展示，仅保留成绩总览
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
                local submitting = false
                -- 关闭走右上角 X，footer 只保留主操作按钮
                return UI_Footer(ctx, {
                    {
                        text = "回归结束",
                        variant = "primary",
                        onClick = function()
                            if submitting then return end
                            -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                            submitting = Shared.SubmitCommand(ctx, "CloseRelease", { releaseId = release.id }, function(success)
                                submitting = false
                                if success then
                                    close()
                                    if ctx.Rebuild then ctx.Rebuild() end
                                end
                            end)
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
    local groupCap = RoomService.GetGroupCap(sim.state)
    local children = {
        Hero(UI, COLORS, PANEL_SHADOW, "组合工作室",
            string.format("组合上限 %d/%d",
                contention.groupCount or 0,
                groupCap),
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
                        text = string.format("剩余 %s · 销量 %s · 收入 %s",
                            Time.FormatDuration(remain),
                            FormatNumber(promo.sales.units or 0),
                            FormatNumber(promo.sales.revenue or 0)),
                        fontSize = 10, fontColor = COLORS.heroSub, whiteSpace = "normal",
                    },
                },
            },
            UI.Panel {
                padding = 12, gap = 6,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line, borderWidth = 1,
                children = {
                    UI.Label { text = "销量看板", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
                    UI.Label {
                        text = string.format("销量 %s · 收入 %s",
                            FormatNumber(promo.sales.units), FormatNumber(promo.sales.revenue)),
                        fontSize = 11, fontColor = COLORS.mintText, whiteSpace = "normal",
                    },
                    UI.Button {
                        text = "去活动页安排日常活动",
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
                        local submitting = false
                        M2Pages.Confirm(ctx, "提前结束回归期", "将按当前进度结算双轨，无法继续接回归节目。", "结束并结算", function()
                            if submitting then return end
                            -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再打开结算
                            submitting = Shared.SubmitCommand(ctx, "EndPromoWindow", { releaseId = release.id }, function(success)
                                submitting = false
                                if success then
                                    local latest = sim.state.releases[release.id]
                                    if latest and latest.summary then
                                        M2Pages.OpenSummary(ctx, latest)
                                    end
                                end
                            end)
                        end)
                    end),
                },
            },
        },
    }
end

-- 组合详情视图（拆分自本文件，见 IdolCompany/UI/GroupsPageDetail.lua）
require("IdolCompany.UI.GroupsPageDetail")(M2Pages, {
    BuildGroupList = BuildGroupList,
    CurrentGroupActivities = CurrentGroupActivities,
    ConfirmDisbandGroup = ConfirmDisbandGroup,
    BuildStatusBoard = BuildStatusBoard,
})
local BuildGroupDetail = M2Pages.GroupsPageDetail.BuildGroupDetail
function M2Pages.BuildGroups(ctx)
    if ui.groupsView == "detail" and ui.selectedGroupId then
        return BuildGroupDetail(ctx)
    end
    return BuildGroupList(ctx)
end
end
