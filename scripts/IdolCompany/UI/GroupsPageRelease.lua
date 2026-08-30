return function(M2Pages, deps)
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

-- 由 GroupsPage 注入的共享组件
local ActivityProgressRow = deps.ActivityProgressRow
local ChecklistNotice = deps.ChecklistNotice
local Confirm = deps.Confirm
local MvProgressValue = deps.MvProgressValue
local MvReadyLabel = deps.MvReadyLabel
local OpenPrepareRelease = deps.OpenPrepareRelease
local OpenPreparingAlbum = deps.OpenPreparingAlbum
local RecordedLabel = deps.RecordedLabel
local ReleaseRecordProgress = deps.ReleaseRecordProgress
local ReleaseSongIds = deps.ReleaseSongIds

function M2Pages.OpenReleaseSongDetail(ctx, releaseId, songId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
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
            if song.state == "recording" and song.recordEndsAt then
                local remain = math.max(0, (song.recordEndsAt or sim.state.now) - sim.state.now)
                table.insert(kids, UI.Label {
                    text = "录音中 · " .. Time.FormatDuration(remain),
                    fontSize = 13, fontWeight = "bold", fontColor = COLORS.hero,
                })
            end
            if song.mvState == "shooting" then
                local remain = math.max(0, (song.mvEndsAt or sim.state.now) - sim.state.now)
                table.insert(kids, UI.Label {
                    text = "拍摄中 · " .. Time.FormatDuration(remain),
                    fontSize = 13, fontWeight = "bold", fontColor = COLORS.hero,
                })
            elseif not Shared.SongHasMv(song) then
                if Shared.SongIsRecorded(song) then
                    -- 录音/拍摄都必须在房间安排成员完成，这里只做引导，不直接开拍
                    table.insert(kids, UI.Button {
                        text = "去摄影棚拍摄 MV",
                        variant = "secondary",
                        height = 40, fontSize = 12,
                        onClick = function()
                            if ctx.CloseModal then ctx.CloseModal() end
                            Shared.ui.studioSubTab = "mv"
                            if ctx.SelectPage then ctx.SelectPage("rooms") end
                            if ctx.SelectRoom then ctx.SelectRoom("studio") end
                            if ctx.SetNotice then
                                ctx.SetNotice("已前往「摄影棚」，安排成员后即可拍摄《" .. tostring(song.title or "") .. "》的 MV。")
                            end
                        end,
                    })
                else
                    table.insert(kids, UI.Label {
                        text = "先在录音棚安排成员完成录音，才能去摄影棚拍 MV",
                        fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                    })
                end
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
        -- 关闭走右上角 X，不再提供 footer 关闭按钮
    })
end

-- 公开：在公开时选定回归周期（时间不再在发售专辑时选择）
function M2Pages.OpenPublishRelease(ctx, release)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local group = sim.state.groups[release.groupId]
    local kind = group and group.debuted and "回归公开" or "出道公开"
    ui.releaseWindowDays = release.windowDays or 3
    ctx.OpenModal({
        key = "publish_release",
        title = kind,
        subtitle = "《" .. (release.title or "") .. "》",
        body = function()
            local kids = {
                UI.Label { text = "选择回归周期", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
            }
            local dayRow = {}
            for _, d in ipairs(Catalogs.WINDOW_DAYS) do
                local days = d
                table.insert(dayRow, UI.Button {
                    text = tostring(days) .. " 天",
                    variant = ui.releaseWindowDays == days and "primary" or "secondary",
                    height = 36, fontSize = 11, flexGrow = 1,
                    onClick = function()
                        ui.releaseWindowDays = days
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                })
            end
            table.insert(kids, UI.Panel { flexDirection = "row", gap = 6, children = dayRow })
            table.insert(kids, UI.Label {
                text = "公开后进入 " .. tostring(ui.releaseWindowDays) .. " 天回归期。当前粉丝激情会兑成销量与舞台加成。",
                fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
            })
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
        end,
        footer = function(close)
            local submitting = false
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "确认公开",
                    variant = "primary",
                    onClick = function()
                        if submitting then return end
                        -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                        submitting = Shared.SubmitCommand(ctx, "PublishRelease", {
                            releaseId = release.id,
                            windowDays = ui.releaseWindowDays,
                        }, function(success)
                            submitting = false
                            if success then
                                close()
                                if ctx.Rebuild then ctx.Rebuild() end
                            end
                        end)
                    end,
                },
            })
        end,
    })
end

-- 回归档案：本团历次已结算回归的浏览入口（数据一直在 sim.state.releases 的 summary 里，此前无 UI 可看）
function M2Pages.OpenGroupReleaseArchive(ctx, group)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation

    -- portrait fit 固定高弹窗：内容区用 minHeight 撑满，底部自然留白（同奖项殿堂口径）
    local screenH = (UI.GetHeight and UI.GetHeight()) or 800
    local bodyMinH = math.max(280, math.floor(screenH * 0.7) - 140)

    ctx.OpenModal({
        key = "group_release_archive",
        title = "回归档案",
        modalFit = "portrait",
        modalHeightRatio = 0.7,
        body = function()
            -- 每次渲染现取现排
            local list = {}
            for _, release in pairs(sim.state.releases or {}) do
                local s = release.summary
                -- 跳过调试期生成的示例数据（summary.reason = "示例数据"），不展示也不再新增
                if release.groupId == group.id and release.state == "ended" and s
                    and s.reason ~= "示例数据" then
                    table.insert(list, release)
                end
            end
            table.sort(list, function(a, b)
                local ta = (a.summary and a.summary.endedAt) or a.createdAt or 0
                local tb = (b.summary and b.summary.endedAt) or b.createdAt or 0
                if ta == tb then return tostring(a.id) < tostring(b.id) end
                return ta > tb
            end)

            local kids = {}
            if #list == 0 then
                table.insert(kids, UI.Label {
                    text = "暂无回归记录",
                    fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
                })
            end
            -- 效果胶囊：柔粉底圆角，一位金色、正净利薄荷绿（与旧版回归档案同款）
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
            for _, release in ipairs(list) do
                local s = release.summary or {}
                local typeDef = Catalogs.ReleaseType(release.type)
                local pills = {
                    Pill("销量 " .. FormatNumber(s.sales or 0)),
                    Pill("净利 " .. FormatNumber(s.net or 0),
                        (s.net or 0) >= 0 and COLORS.mintText or COLORS.primaryPressed),
                }
                if (s.stageSessions or 0) > 0 then
                    table.insert(pills, Pill("打歌 " .. tostring(s.stageSessions or 0)))
                end
                if (s.stageNumberOnes or 0) > 0 then
                    table.insert(pills, Pill("一位 " .. tostring(s.stageNumberOnes or 0), COLORS.lemonText))
                end
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 6,
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                    onClick = function() M2Pages.OpenSummary(ctx, release) end,
                    children = {
                        -- 第一排：专辑名
                        UI.Label {
                            text = "《" .. (release.title or "未命名") .. "》",
                            fontSize = 15, fontWeight = "bold", fontColor = COLORS.text,
                            maxLines = 1,
                        },
                        -- 第二排：类型 · 收入 · 涨粉（正常字号，非小字）
                        UI.Label {
                            text = string.format("%s · 收入 %s · 涨粉 %s",
                                (typeDef and typeDef.label) or release.type or "专辑",
                                FormatNumber(s.revenue or 0),
                                FormatNumber(s.fanGain or s.stageFanGain or 0)),
                            fontSize = 13, fontWeight = "bold", fontColor = COLORS.text,
                            whiteSpace = "normal",
                        },
                        UI.Panel {
                            flexDirection = "row", flexWrap = "wrap", gap = 6, alignItems = "center",
                            children = pills,
                        },
                    },
                })
            end
            -- 底部留白
            table.insert(kids, UI.Panel { height = 24, flexShrink = 0 })
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 10, minHeight = bodyMinH, children = kids }
        end,
    })
end

local function ConfirmDisbandGroup(ctx, group)
    local submitting = false
    M2Pages.Confirm(ctx, "解散组合",
        group.debuted and "已出道解散将扣除费用；回归期间（筹备/回归中/结算）不可解散。" or "确认解散该组合？成员将变为未入团；回归期间（筹备/回归中/结算）不可解散。",
        "确认解散", function()
            if submitting then return end
            -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再切换视图
            submitting = Shared.SubmitCommand(ctx, "DisbandGroup", { groupId = group.id }, function(success)
                submitting = false
                if success then
                    ui.groupsView = "list"
                    ui.selectedGroupId = nil
                    if ctx.Rebuild then ctx.Rebuild() end
                end
            end)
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
            text = string.format("销量 %s · 收入 %s · 净利 %s",
                FormatNumber(s.sales or 0), FormatNumber(s.revenue or 0),
                FormatNumber(s.net or 0)),
            fontSize = 13, fontColor = COLORS.caption,
        })
        table.insert(kids, UI.Label {
            text = "本轮回归已结算。点击「回归结束」归档成绩，即可开始下一轮发行。",
            fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
        })
        -- 回归结束（原「查看报告」入口迁移至此；回归报告已下线）
        local submitting = false
        table.insert(kids, CtaButton(UI, "回归结束", function()
            if submitting then return end
            submitting = true
            Shared.SubmitCommand(ctx, "CloseRelease", { releaseId = settledRelease.id }, function(success)
                submitting = false
                if success then
                    if ctx.Rebuild then ctx.Rebuild() end
                    -- 归档成功后弹出回归结算弹窗回顾本轮成绩（与档案历史回归一致）；
                    -- 在线模式快照可能尚未送达，archived 标记确保 footer 固定「知道了」
                    local latest = sim.state.releases[settledRelease.id]
                    if latest and latest.summary then
                        M2Pages.OpenSummary(ctx, latest, { archived = true })
                    end
                end
            end)
        end))
    elseif release and release.state == "published" then
        local remain = math.max(0, (release.windowEndsAt or sim.state.now) - sim.state.now)
        local promo = release.promo or { sales = {} }
        table.insert(kids, UI.Label { text = "当前状态  回归中", fontSize = 12, fontWeight = "bold", fontColor = COLORS.primary })
        table.insert(kids, UI.Label { text = "《" .. release.title .. "》", fontSize = 22, fontWeight = "bold", fontColor = COLORS.text })
        table.insert(kids, UI.Label {
            id = "group_remain",
            text = "回归中 · 剩余 " .. Time.FormatDuration(remain),
            fontSize = 14, fontWeight = "bold", fontColor = COLORS.hero,
        })
        table.insert(kids, UI.Label {
            text = string.format("销量 %s · 收入 %s · 涨粉 %s",
                FormatNumber((promo.sales and promo.sales.units) or 0),
                FormatNumber((promo.sales and promo.sales.revenue) or 0),
                FormatNumber(promo.fanGain or 0)),
            fontSize = 13, fontColor = COLORS.caption,
        })
        -- live 中的节目：随机事件横幅（直播现场氛围）
        for _, show in ipairs((promo.shows) or {}) do
            if show.status == "live" then
                local liveText = "正在直播「" .. show.name .. "」"
                for _, ev in ipairs(show.events or {}) do
                    liveText = liveText .. " · " .. ev.text
                end
                table.insert(kids, UI.Label {
                    text = liveText,
                    fontSize = 11, fontWeight = "bold", fontColor = COLORS.primary, whiteSpace = "normal",
                })
                break
            end
        end
        -- 节目报名统一从活动页进入，不在组合回归看板提供节目入口。
        table.insert(kids, CtaButton(UI, "去活动页安排日常活动", function()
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
                        -- 点击曲目行（含主打）打开这张专辑的详情
                        OpenPreparingAlbum(ctx, release)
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
        table.insert(kids, UI.Button {
            text = "公开",
            variant = "primary",
            height = 52,
            fontSize = 16,
            fontWeight = "bold",
            width = "100%",
            onClick = function()
                if not canPublish then
                    ctx.SetNotice(ChecklistNotice(checklist, sim, release))
                    return
                end
                M2Pages.OpenPublishRelease(ctx, release)
            end,
        })
    else
        table.insert(kids, UI.Label {
            text = "当前状态  " .. (group.debuted and "未回归" or "尚未出道"),
            fontSize = 12, fontWeight = "bold", fontColor = COLORS.primary,
        })
        -- 未出道 / 未回归统一提示：引导从库存选专辑开筹备
        table.insert(kids, UI.Label {
            text = "从库存中挑选一张专辑开始筹备",
            fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
        })
        -- 发售专辑按钮靠右下角
        table.insert(kids, UI.Panel {
            flexDirection = "row",
            justifyContent = "flex-end",
            children = {
                CtaButton(UI, "发售专辑", function()
                    OpenPrepareRelease(ctx, group.id)
                end),
            },
        })
    end

    return UI.Panel {
        padding = 16, gap = 10,
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line, borderWidth = 1, borderRadius = 18,
        boxShadow = PANEL_SHADOW,
        children = kids,
    }
end


-- 导出组件（供 GroupsPage 的组合页构建使用）
M2Pages.GroupsPageRelease = {
    BuildStatusBoard = BuildStatusBoard,
    ConfirmDisbandGroup = ConfirmDisbandGroup,
    OpenPublishRelease = M2Pages.OpenPublishRelease,
    OpenReleaseTracks = M2Pages.OpenReleaseTracks,
    OpenGroupReleaseArchive = M2Pages.OpenGroupReleaseArchive,
}
end
