--[[
  RankPage.lua — 活动节目单：当天舞台、倒计时、组合/专辑报名
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local PromotionService = require("IdolCompany.Domain.PromotionService")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local Chip = Shared.Chip
local SegmentedTabs = Shared.SegmentedTabs
local EventArt = require("IdolCompany.UI.EventArt")
local UI_Footer = Shared.UI_Footer

local WEEK_LABEL = { [0] = "日", [1] = "一", [2] = "二", [3] = "三", [4] = "四", [5] = "五", [6] = "六" }

local function CategoryLabel(category)
    if category == "music_show" then return "打歌"
    elseif category == "radio" then return "电台"
    elseif category == "variety" then return "综艺"
    end
    return "活动"
end

local function OpenDaysText(weekdays)
    local parts = {}
    for _, weekday in ipairs(weekdays or {}) do
        table.insert(parts, "周" .. (WEEK_LABEL[weekday] or "?"))
    end
    if #parts == 0 then return "" end
    return table.concat(parts, " / ")
end

local function HubTabOf(event)
    if event.category == "music_show" then return "stage" end
    if event.category == "variety" then return "variety" end
    return "radio"
end

local function CountdownText(remain)
    remain = math.max(0, tonumber(remain) or 0)
    if remain <= 0 then return "已开演" end
    return Time.FormatDuration(remain)
end

-- 让 ScrollView 在非触摸输入（鼠标/笔）下也能拖动滚动。
-- 引擎默认 ScrollView:OnPanStart 只对 touch 指针生效，预览环境里拖不动导致底部内容看不到。
local function EnableDragScroll(scroll)
    if not scroll then return scroll end
    function scroll:OnPanStart(event)
        if not self.props.scrollX and not self.props.scrollY then
            return false
        end
        if self.CancelSnap_ then self:CancelSnap_() end
        self.state.isDragging = true
        self.dragStartScrollX_ = self.state.scrollX
        self.dragStartScrollY_ = self.state.scrollY
        self.state.velocityX = 0
        self.state.velocityY = 0
        return true
    end
    function scroll:OnPanMove(event)
        if not self.state.isDragging then return end
        local dx = self.props.scrollX and -event.totalDeltaX or 0
        local dy = self.props.scrollY and -event.totalDeltaY or 0
        self:SetScroll(
            self.dragStartScrollX_ + dx,
            self.dragStartScrollY_ + dy
        )
        self.state.velocityX = -event.deltaX
        self.state.velocityY = -event.deltaY
    end
    function scroll:OnPanEnd(event)
        if not self.state.isDragging then return end
        self.state.isDragging = false
        self.state.velocityX = 0
        self.state.velocityY = 0
    end
    return scroll
end

local function NextOpenText(view)
    if not view then return "暂无下场" end
    if view.isToday and view.today and view.today.nextSlot then
        return string.format("下场 %s · %s 后开演",
            view.today.nextSlot.slotLabel or "场次",
            CountdownText(view.remain))
    end
    if view.nextOcc then
        return string.format("下场 %s %s · %s 后开演",
            "周" .. (WEEK_LABEL[view.nextOcc.weekday] or "?"),
            view.nextOcc.slotLabel or Time.FormatHm(view.nextOcc.startAt),
            CountdownText(view.remain))
    end
    return "本周暂无下场"
end

local function EligibleAlbums(sim, groupId)
    if sim.GetEligibleShowAlbums then
        return sim:GetEligibleShowAlbums(groupId)
    end
    return PromotionService.CollectEligibleAlbums(sim, groupId)
end

local function AlbumEligibleForShow(sim, group, album)
    if not group or not album then return false, "请选择组合和专辑" end
    if album.groupId ~= group.id then
        return false, "这张专辑不属于所选组合"
    end
    local release = sim.GetActiveRelease and sim:GetActiveRelease(group.id) or nil
    if release and release.state == "published" then
        if album.state == "releasing" and (not release.albumId or release.albumId == album.id) then
            return true, "当前回归专辑"
        end
        if release.albumId == album.id then
            return true, "当前回归专辑"
        end
        return false, "该组合已在用另一张专辑回归"
    end
    if album.state == "library" then
        return false, "库存专辑还没进入回归期"
    end
    if album.state == "released" then
        return false, "已发售专辑不在回归期"
    end
    return false, "所选组合与专辑当前无法报名"
end

local function ProgramView(sim, event)
    if sim.GetTodayProgramView then
        return sim:GetTodayProgramView(event.id)
    end
    local now = sim.state.now
    local today = PromotionService.TodayOccurrence(event, now)
    local nextOcc = PromotionService.NextOccurrence(event, now)
    return {
        program = event,
        today = today,
        nextOcc = nextOcc,
        bookings = {},
        isToday = today ~= nil,
        remain = (today and today.nextSlot and today.remain)
            or (nextOcc and math.max(0, nextOcc.startAt - now) or 0),
        nextStartAt = (today and today.nextSlot and today.nextSlot.startAt)
            or (nextOcc and nextOcc.startAt)
            or nil,
    }
end

local function AlbumTracks(sim, album)
    local tracks = {}
    if not album then return tracks end
    local function push(songId, kind)
        local song = songId and sim.state.songs[songId]
        if not song then return end
        table.insert(tracks, {
            id = song.id,
            title = song.title or "未命名曲目",
            kind = kind,
            quality = song.quality,
            grade = song.grade,
        })
    end
    push(album.titleSongId, "title")
    for _, songId in ipairs(album.bsideSongIds or {}) do
        push(songId, "bside")
    end
    return tracks
end

local function EligibleGroupReason(sim, group)
    local albums = EligibleAlbums(sim, group.id)
    if #albums == 0 then
        return false, nil, "该组合当前没有回归专辑"
    end
    for _, album in ipairs(albums) do
        local ok, reason = AlbumEligibleForShow(sim, group, album)
        if ok then
            return true, album, reason
        end
    end
    return false, albums[1], select(2, AlbumEligibleForShow(sim, group, albums[1]))
end

local function ScoringPanel(ctx, event)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local scoring = Catalogs.ProgramScoring(event)
    local rows = {
        UI.Label { text = "评分标准", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
        UI.Label {
            text = "按韩娱打歌台常见拆分：音源、投票、现场、放送、SNS。",
            fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
        },
    }
    for _, axis in ipairs(scoring) do
        local weight = math.max(0, tonumber(axis.weight) or 0)
        table.insert(rows, UI.Panel {
            gap = 4,
            children = {
                UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    children = {
                        UI.Label {
                            text = axis.label or axis.id,
                            fontSize = 12, fontWeight = "bold", fontColor = COLORS.text,
                        },
                        UI.Label {
                            text = tostring(weight) .. "%",
                            fontSize = 12, fontWeight = "bold", fontColor = COLORS.hero,
                        },
                    },
                },
                UI.ProgressBar {
                    value = weight / 100,
                    max = 1,
                    height = 8,
                    variant = "primary",
                    showLabel = false,
                    backgroundColor = COLORS.disabled,
                    borderColor = COLORS.line,
                    borderWidth = 1,
                },
                UI.Label {
                    text = axis.hint or "",
                    fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                },
            },
        })
    end
    return UI.Panel {
        padding = 12, gap = 8,
        backgroundColor = COLORS.disabled,
        borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
        children = rows,
    }
end

local function SubmitBooking(ctx, event, close)
    local sim = ctx.simulation
    local groupId = ui.bookShowGroupId
    local albumId = ui.bookShowAlbumId
    local songId = ui.bookShowSongId
    if not groupId then
        ctx.SetNotice("请先选择组合")
        return false
    end
    if not albumId then
        ctx.SetNotice("该组合没有可报名的回归专辑")
        return false
    end
    if not songId then
        ctx.SetNotice("请选择要上场的曲目")
        return false
    end
    local group = sim.state.groups[groupId]
    local album = sim.state.albums and sim.state.albums[albumId]
    local eligible, reason = AlbumEligibleForShow(sim, group, album)
    if not eligible then
        ctx.SetNotice(reason or "所选组合与专辑无法报名这场舞台")
        return false
    end
    print(string.format("[SHOW] 尝试报名 %s group=%s album=%s song=%s",
        tostring(event and event.id), tostring(groupId), tostring(albumId), tostring(songId)))
    local ok = ctx.RunCommand("BookShow", {
        groupId = groupId,
        albumId = albumId,
        songId = songId,
        programId = event.id,
    })
    if ok then
        print("[SHOW] 报名成功 " .. tostring(event and event.name))
        Shared.ResetBookShowWizard()
        if close then close() end
        if ctx.Rebuild then ctx.Rebuild() end
        return true
    end
    print("[SHOW] 报名失败 " .. tostring(event and event.name))
    return false
end

function M2Pages.OpenShowBooking(ctx, event)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    Shared.ResetBookShowWizard()
    ui.bookShowProgramId = event.id
    ui.bookShowPicking = false
    ctx.OpenModal({
        key = "show_booking",
        title = event.name,
        subtitle = CategoryLabel(event.category) .. " · " .. OpenDaysText(event.weekdays),
        modalSize = "fullscreen",
        body = function()
            local view = ProgramView(sim, event)
            local bodyMinHeight = math.max(320, math.floor(((UI.GetHeight and UI.GetHeight()) or 800) * 0.58))
            local kids = {
                EventArt {
                    artId = event.art or event.category,
                    width = "100%",
                    height = 132,
                    cornerRadius = 12,
                },
                UI.Label {
                    id = "show_book_countdown",
                    text = NextOpenText(view),
                    fontSize = 16, fontWeight = "bold",
                    fontColor = view.isToday and COLORS.primaryPressed or COLORS.hero,
                    whiteSpace = "normal",
                },
                UI.Panel {
                    flexDirection = "row",
                    gap = 8,
                    children = {
                        UI.Panel {
                            flexGrow = 1, padding = 10, gap = 2,
                            backgroundColor = COLORS.disabled,
                            borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                            children = {
                                UI.Label { text = "报名费", fontSize = 10, fontColor = COLORS.caption },
                                UI.Label {
                                    text = FormatNumber(event.fee or 0),
                                    fontSize = 16, fontWeight = "bold", fontColor = COLORS.text,
                                },
                            },
                        },
                        UI.Panel {
                            flexGrow = 1, padding = 10, gap = 2,
                            backgroundColor = COLORS.disabled,
                            borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                            children = {
                                UI.Label { text = "开放日", fontSize = 10, fontColor = COLORS.caption },
                                UI.Label {
                                    text = OpenDaysText(event.weekdays),
                                    fontSize = 16, fontWeight = "bold", fontColor = COLORS.text,
                                },
                            },
                        },
                    },
                },
                ScoringPanel(ctx, event),
            }

            if ui.bookShowPicking then
                local groups = sim:GetGroups()
                table.insert(kids, UI.Label { text = "选择组合", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text })
                if #groups == 0 then
                    table.insert(kids, UI.Label {
                        text = "还没有组合，先去组合页建团。",
                        fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
                    })
                end
                for _, group in ipairs(groups) do
                    local gid = group.id
                    local eligible = select(1, EligibleGroupReason(sim, group))
                    table.insert(kids, IdolWidgets.GroupCard(ctx, {
                        group = group,
                        sim = sim,
                        selected = ui.bookShowGroupId == gid,
                        onClick = function()
                            ui.bookShowGroupId = gid
                            ui.bookShowAlbumId = nil
                            ui.bookShowSongId = nil
                            local ok, album = EligibleGroupReason(sim, group)
                            if ok and album then
                                ui.bookShowAlbumId = album.id
                                ui.bookShowSongId = album.titleSongId
                            end
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    }))
                    if ui.bookShowGroupId == gid and not eligible then
                        table.insert(kids, UI.Label {
                            text = select(3, EligibleGroupReason(sim, group)) or "该组合当前不能报名",
                            fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
                        })
                    end
                end

                local selectedGroup = ui.bookShowGroupId and sim.state.groups[ui.bookShowGroupId] or nil
                local selectedAlbum = ui.bookShowAlbumId and sim.state.albums and sim.state.albums[ui.bookShowAlbumId] or nil
                if selectedGroup then
                    local eligible, album, reason = EligibleGroupReason(sim, selectedGroup)
                    if eligible and selectedAlbum then
                        table.insert(kids, UI.Label {
                            text = "选择上场曲目",
                            fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
                        })
                        table.insert(kids, UI.Label {
                            text = string.format("回归专辑《%s》", selectedAlbum.title or album.title or ""),
                            fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
                        })
                        for _, track in ipairs(AlbumTracks(sim, selectedAlbum)) do
                            local selected = ui.bookShowSongId == track.id
                            table.insert(kids, UI.Panel {
                                padding = 12, gap = 4,
                                backgroundColor = selected and (COLORS.chipSelected or { 255, 150, 172, 255 }) or COLORS.surface,
                                borderColor = selected and (COLORS.primaryPressed or COLORS.primary) or COLORS.line,
                                borderWidth = selected and 2 or 1,
                                borderRadius = 14,
                                onClick = function()
                                    ui.bookShowSongId = track.id
                                    if ctx.RefreshModal then ctx.RefreshModal() end
                                end,
                                children = {
                                    UI.Panel {
                                        flexDirection = "row",
                                        alignItems = "center",
                                        justifyContent = "space-between",
                                        children = {
                                            UI.Label {
                                                text = track.title,
                                                fontSize = 14, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                                            },
                                            Chip(UI, COLORS, track.kind == "title" and "主打" or "收录", selected),
                                        },
                                    },
                                    UI.Label {
                                        text = string.format("%s · 质量 %.0f", track.grade or "?", track.quality or 0),
                                        fontSize = 11, fontColor = COLORS.caption,
                                    },
                                },
                            })
                        end
                    elseif reason then
                        table.insert(kids, UI.Label {
                            text = reason,
                            fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
                        })
                    end
                end
            end
            return EnableDragScroll(UI.ScrollView {
                minHeight = bodyMinHeight,
                flexGrow = 1,
                flexBasis = 0,
                flexShrink = 1,
                scrollY = true,
                scrollX = false,
                showScrollbar = false,
                bounces = false,
                gap = 10,
                children = kids,
            })
        end,
        footer = function(close)
            local view = ProgramView(sim, event)
            if not ui.bookShowPicking then
                return UI_Footer(ctx, {
                    { text = "关闭", variant = "secondary", onClick = function()
                        Shared.ResetBookShowWizard()
                        close()
                    end },
                    {
                        text = "报名",
                        variant = "primary",
                        disabled = not (view and view.isToday and view.today and view.today.nextSlot),
                        onClick = function()
                            if not (view and view.isToday and view.today and view.today.nextSlot) then
                                ctx.SetNotice("今天这场还没到报名时间")
                                return
                            end
                            ui.bookShowPicking = true
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    },
                })
            end
            local selectedGroup = ui.bookShowGroupId and sim.state.groups[ui.bookShowGroupId] or nil
            local selectedAlbum = ui.bookShowAlbumId and sim.state.albums and sim.state.albums[ui.bookShowAlbumId] or nil
            local eligible = selectedGroup and selectedAlbum and ui.bookShowSongId
                and select(1, AlbumEligibleForShow(sim, selectedGroup, selectedAlbum))
            return UI_Footer(ctx, {
                { text = "返回", variant = "secondary", onClick = function()
                    ui.bookShowPicking = false
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end },
                {
                    text = "确认报名 · " .. FormatNumber(event.fee or 0),
                    variant = "primary",
                    disabled = not eligible,
                    onClick = function()
                        SubmitBooking(ctx, event, close)
                    end,
                },
            })
        end,
    })
end

local function OpenEventDetail(ctx, event)
    M2Pages.OpenShowBooking(ctx, event)
end

local function CardCountdownText(view)
    if not view then return "暂无下场" end
    if view.isToday and view.today and view.today.nextSlot then
        return string.format("%s后开演", CountdownText(view.remain))
    end
    if view.isToday and view.today and view.today.current then
        return (view.today.current.slotLabel or "本场") .. "已开演"
    end
    if view.isToday then
        return "今日场次已结束"
    end
    if view.nextOcc then
        return string.format("%s后开演", CountdownText(view.remain))
    end
    return "本周暂无下场"
end

local function BuildEventCard(ctx, packed)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local event, view = packed.event, packed.view
    return UI.Panel {
        padding = 8,
        gap = 8,
        backgroundColor = COLORS.white,
        borderColor = COLORS.line,
        borderWidth = 1,
        borderRadius = 16,
        boxShadow = ctx.PANEL_SHADOW,
        onClick = function() OpenEventDetail(ctx, event) end,
        children = {
            EventArt {
                artId = event.art or event.category,
                width = "100%",
                height = 132,
                cornerRadius = 12,
            },
            UI.Label {
                text = event.name,
                fontSize = 20,
                fontWeight = "bold",
                fontColor = COLORS.text,
                maxLines = 1,
            },
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                justifyContent = "space-between",
                gap = 8,
                children = {
                    UI.Label {
                        text = OpenDaysText(event.weekdays),
                        fontSize = 12,
                        fontWeight = "bold",
                        fontColor = COLORS.caption,
                        maxLines = 1,
                    },
                    UI.Label {
                        id = "rank_cd_" .. event.id,
                        text = CardCountdownText(view),
                        fontSize = 13,
                        fontWeight = "bold",
                        fontColor = view.isToday and COLORS.primaryPressed or COLORS.hero,
                        maxLines = 1,
                    },
                },
            },
        },
    }
end

function M2Pages.BuildRank(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    if ui.rankSeg ~= "stage" and ui.rankSeg ~= "variety" and ui.rankSeg ~= "radio" then
        ui.rankSeg = "stage"
    end

    local tabRow = SegmentedTabs(UI, COLORS, {
        { id = "stage", label = "舞台" },
        { id = "variety", label = "综艺" },
        { id = "radio", label = "电台" },
    }, ui.rankSeg, function(sid)
        ui.rankSeg = sid
        if ctx.Rebuild then ctx.Rebuild() end
    end)

    -- 所有舞台按节目表固定顺序依次排列，不再区分「今日」与「其他场次」。
    local allEvents = {}
    for _, event in ipairs(Catalogs.AllPrograms()) do
        if HubTabOf(event) == ui.rankSeg then
            local view = ProgramView(sim, event)
            table.insert(allEvents, { event = event, view = view })
        end
    end

    local children = {
        UI.Panel {
            padding = 14, gap = 6,
            backgroundColor = COLORS.hero,
            borderColor = COLORS.line, borderWidth = 1,
            boxShadow = PANEL_SHADOW,
            children = {
                UI.Label { text = "活动", fontSize = 18, fontWeight = "bold", fontColor = COLORS.white },
                UI.Label {
                    text = "当天舞台优先。点卡片看评分标准，再报名上场。",
                    fontSize = 10, fontColor = COLORS.heroSub, whiteSpace = "normal",
                },
            },
        },
        tabRow,
    }

    if #allEvents == 0 then
        table.insert(children, UI.Panel {
            padding = 16, gap = 6,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 16,
            children = {
                UI.Label { text = "这个栏目暂无舞台", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                UI.Label {
                    text = "固定节目按星期开演。点卡片看评分标准，到当天会出现报名入口。",
                    fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
                },
            },
        })
    end

    for _, packed in ipairs(allEvents) do
        table.insert(children, BuildEventCard(ctx, packed))
    end

    return children
end

function M2Pages.OpenActivityHub(ctx)
    if ctx.SelectPage then
        ctx.SelectPage("rank")
        return
    end
    ctx.OpenModal({
        key = "activity_hub",
        title = "活动",
        body = function()
            return ctx.UI.ScrollView {
                flexGrow = 1, scrollY = true, gap = 10,
                children = M2Pages.BuildRank(ctx),
            }
        end,
        footer = function(close)
            return Shared.UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
        end,
    })
end
end
