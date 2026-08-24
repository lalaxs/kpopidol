--[[
  ProducePage.lua — registers into M2Pages table
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local ProduceWizard = require("IdolCompany.UI.ProduceWizard")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local UILib = require("urhox-libs/UI")
local ui = Shared.ui

-- 给 ScrollView 启用鼠标+触摸拖动（默认只支持触摸拖动与滚轮）
local function EnableDragScroll(scroll)
    if not scroll then return scroll end
    function scroll:OnPanStart(event)
        if not self.props.scrollX and not self.props.scrollY then return false end
        if self.CancelSnap_ then self:CancelSnap_() end
        if UILib.CancelPointer then UILib.CancelPointer(event.pointerId, event.pointerType) end
        self.state.isDragging = true
        self.dragStartScrollX_ = self.state.scrollX
        self.dragStartScrollY_ = self.state.scrollY
        self.state.velocityX = 0
        self.state.velocityY = 0
        return true
    end
    function scroll:OnPanMove(event)
        if not self.state.isDragging then return end
        self:SetScroll(
            self.dragStartScrollX_ + (self.props.scrollX and -event.totalDeltaX or 0),
            self.dragStartScrollY_ + (self.props.scrollY and -event.totalDeltaY or 0)
        )
        self.state.velocityX = self.props.scrollX and -event.deltaX or 0
        self.state.velocityY = self.props.scrollY and -event.deltaY or 0
    end
    function scroll:OnPanEnd(event)
        if not self.state.isDragging then return end
        self.state.isDragging = false
        self.state.velocityX = 0
        self.state.velocityY = 0
    end
    -- RefreshModal 会重建滚动区域，等布局完成后（contentHeight_ 有值）恢复刷新前的滚动位置
    local origUpdate = scroll.Update
    function scroll:Update(dt)
        if origUpdate then origUpdate(self, dt) end
        if self.pendingRestoreY_ ~= nil and (self.contentHeight_ or 0) > 0 then
            local y = self.pendingRestoreY_
            self.pendingRestoreY_ = nil
            self:SetScroll(0, y)
        end
    end
    return scroll
end

local FormatNumber = Shared.FormatNumber
local FormLabel = Shared.FormLabel
local PrepAvg = Shared.PrepAvg
local Chip = Shared.Chip
local ReleaseStatusChip = Shared.ReleaseStatusChip
local SegmentedTabs = Shared.SegmentedTabs
local UI_Footer = Shared.UI_Footer
local TagChip = Shared.TagChip
local TagChipRow = Shared.TagChipRow

local ProduceSupport = require("IdolCompany.UI.ProducePageSupport")
local ProduceQueueModal = require("IdolCompany.UI.ProduceQueueModal")
local StaffModals = require("IdolCompany.UI.StaffModals")
local StaffModalShell = require("IdolCompany.UI.StaffModalShell")
local SupportFirstAvailableTagId = ProduceSupport.FirstAvailableTagId
local SupportStaffByJob = ProduceSupport.StaffByJob
local SupportStudioCap = ProduceSupport.StudioCap
local SupportCountProducing = ProduceSupport.CountProducing
local SupportProducingList = ProduceSupport.ProducingList
local SupportStaffList = ProduceSupport.StaffList
local SupportAttrGrade = ProduceSupport.AttrGrade
local SupportStaffStatusLabel = ProduceSupport.StaffStatusLabel

local function FirstAvailableTagId(tags, axis)
    return SupportFirstAvailableTagId(tags, axis)
end

local function StaffByJob(sim, job)
    return SupportStaffByJob(sim, job)
end

local function StudioCap(sim)
    return SupportStudioCap(sim, Schema)
end

local function CountProducing(sim)
    return SupportCountProducing(sim)
end

local function ProducingList(sim)
    return SupportProducingList(sim)
end

local function StaffList(sim)
    return SupportStaffList(sim)
end

local function AttrGrade(value)
    return SupportAttrGrade(value, Schema)
end

local function StaffStatusLabel(staff, now)
    return SupportStaffStatusLabel(staff, now, Schema)
end

local function StaffChip(UI, COLORS, text, tone)
    local filled = tone == "style" or tone == "attr"
    local bg = COLORS.dark
    local fg = COLORS.white
    local border = COLORS.dark
    if tone == "style" then
        bg = COLORS.primary
        border = COLORS.primaryPressed
    elseif not filled then
        bg = COLORS.chip
        fg = COLORS.text
        border = COLORS.line
    end
    return UI.Panel {
        padding = { 4, 8 },
        backgroundColor = bg,
        borderColor = border,
        borderWidth = 1,
        borderRadius = 8,
        children = {
            UI.Label {
                text = text,
                fontSize = 11,
                fontWeight = "bold",
                fontColor = fg,
                maxLines = 1,
            },
        },
    }
end

local TAG_AXIS_ORDER = {
    { id = "genre", title = "曲风" },
    { id = "theme", title = "主题" },
    { id = "mood", title = "情绪" },
    { id = "texture", title = "质感" },
}

local function TagAxisCard(UI, COLORS, title, chips)
    local body = chips
    if not body or #body == 0 then
        body = {
            UI.Label { text = "暂无库存", fontSize = 11, fontColor = COLORS.caption },
        }
    end
    return UI.Panel {
        padding = 12,
        gap = 8,
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line,
        borderWidth = 1,
        borderRadius = 16,
        children = {
            UI.Label { text = title, fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
            TagChipRow(UI, body),
        },
    }
end

local function SongOwnerGroupName(sim, song)
    local album = song and song.ownerAlbumId and sim.state.albums and sim.state.albums[song.ownerAlbumId]
    if album then
        local group = album.groupId and sim.state.groups[album.groupId]
        return group and group.name or nil
    end
    local release = song and song.ownerReleaseId and sim.state.releases[song.ownerReleaseId]
    if not release then return nil end
    local group = release.groupId and sim.state.groups[release.groupId]
    return group and group.name or nil
end

local function SongStateLabel(sim, song)
    if not song then return "" end
    if song.state == "producing" then return "制作中" end
    if song.state == "demo_ready" then return "待录音" end
    if song.state == "recording" then return "录音中" end
    if song.state == "library_idle" then return "可入盘" end
    if song.state == "locked_in_album" then
        local album = song.ownerAlbumId and sim.state.albums and sim.state.albums[song.ownerAlbumId]
        return album and ("已入盘《" .. (album.title or "") .. "》") or "已入盘"
    end
    if song.state == "locked_in_release" then
        local album = song.ownerAlbumId and sim.state.albums and sim.state.albums[song.ownerAlbumId]
        if album then return "发行中《" .. (album.title or "") .. "》" end
        return "发行占用"
    end
    return song.state or ""
end

local function SongLibraryTagChips(UI, COLORS, song)
    local chips = {}
    for _, axis in ipairs({ "genre", "theme", "mood", "texture" }) do
        local tagId = song.axes and song.axes[axis .. "Id"]
        local def = tagId and Catalogs.FindTagDef(axis, tagId)
        if def then
            table.insert(chips, TagChip(UI, COLORS, {
                id = def.id,
                name = def.name,
                rarity = def.rarity,
                tip = def.tip,
            }, {
                onClick = function(widget)
                    local l = widget and widget:GetAbsoluteLayoutForHitTest()
                    Shared.ShowTagTip(def, l or nil)
                end,
            }))
        end
    end
    return chips
end

local function SongDisplayTitle(sim, song)
    local name = (song and song.title) or "未命名"
    local groupName = SongOwnerGroupName(sim, song)
    if groupName and groupName ~= "" then
        return string.format("%s （%s）", name, groupName)
    end
    return name
end

local function SongPerformancePercents(song)
    local perf = (song and song.performance) or {}
    local vocal = tonumber(perf.vocal) or 0
    local dance = tonumber(perf.dance) or 0
    local rap = tonumber(perf.rap) or 0
    local sum = vocal + dance + rap
    if sum <= 0 then
        return 0, 0, 0
    end
    local vocalPct = MathUtil.Round(vocal / sum * 100)
    local dancePct = MathUtil.Round(dance / sum * 100)
    local rapPct = math.max(0, 100 - vocalPct - dancePct)
    return vocalPct, dancePct, rapPct
end

local ACTION_BTN_WIDTH = 124
local ACTION_BTN_HEIGHT = 64
local ACTION_BTN_GAP = 12

local function TrackBar(UI, COLORS, value, maxValue, opts)
    opts = opts or {}
    local current = tonumber(value) or 0
    local ceiling = math.max(1, tonumber(maxValue) or 1)
    local percent = MathUtil.Clamp(current / ceiling, 0, 1)
    local height = opts.height or 16
    local radius = math.floor(height / 2)
    return UI.Panel {
        flexGrow = opts.flexGrow == nil and 1 or opts.flexGrow,
        height = height,
        borderRadius = radius,
        overflow = "hidden",
        backgroundColor = COLORS.dark,
        children = {
            UI.Panel {
                width = string.format("%.1f%%", percent * 100),
                height = "100%",
                minWidth = height,
                borderRadius = radius,
                overflow = "hidden",
                backgroundColor = opts.fillColor or COLORS.teal,
            },
        },
    }
end

local function AttrBar(UI, COLORS, label, value, opts)
    opts = opts or {}
    value = MathUtil.Clamp(tonumber(value) or 0, 0, 99)
    return UI.Panel {
        flexDirection = "row", alignItems = "center", gap = 10,
        children = {
            UI.Label {
                text = label,
                fontSize = 13,
                fontWeight = "bold",
                fontColor = COLORS.text,
                width = opts.labelWidth or 52,
                flexShrink = 0,
            },
            TrackBar(UI, COLORS, value, 99, { height = 16 }),
            UI.Label {
                text = string.format("%d %s", MathUtil.Round(value), AttrGrade(value)),
                fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, width = 56, flexShrink = 0,
            },
        },
    }
end

local function ModalAction(UI, COLORS, label, detail, opts)
    opts = opts or {}
    local inner = {}
    local outer = {}
    if type(detail) == "table" and (detail.inner or detail.outer) then
        inner = detail.inner or {}
        outer = detail.outer or {}
    elseif type(detail) == "table" then
        outer = detail
    elseif detail and detail ~= "" then
        outer = { detail }
    end
    local buttonKids = {
        UI.Label {
            text = label,
            fontSize = 15,
            fontWeight = "bold",
            fontColor = opts.disabled and COLORS.caption or COLORS.white,
            textAlign = "center",
            maxLines = 1,
        },
    }
    for _, line in ipairs(inner) do
        table.insert(buttonKids, UI.Label {
            text = line,
            fontSize = 11,
            fontColor = opts.disabled and COLORS.caption or { 255, 255, 255, 230 },
            textAlign = "center",
            maxLines = 1,
        })
    end
    local kids = {
        UI.Panel {
            width = ACTION_BTN_WIDTH,
            height = opts.height or ACTION_BTN_HEIGHT,
            padding = { 6, 8 },
            gap = 2,
            justifyContent = "center",
            alignItems = "center",
            borderRadius = 16,
            backgroundColor = opts.disabled and COLORS.disabled or (opts.color or COLORS.primary),
            children = buttonKids,
        },
    }
    for _, line in ipairs(outer) do
        table.insert(kids, UI.Label {
            text = line,
            fontSize = 11,
            fontColor = COLORS.caption,
            textAlign = "center",
            maxLines = 1,
        })
    end
    return UI.Panel {
        width = ACTION_BTN_WIDTH,
        gap = 4,
        alignItems = "center",
        onClick = opts.disabled and nil or opts.onClick,
        children = kids,
    }
end

local function StaffModalBody(UI, COLORS, children)
    local kids = {}
    for _, child in ipairs(children or {}) do
        table.insert(kids, child)
    end
    table.insert(kids, UI.Panel { height = 28 })
    return UI.Panel {
        width = "100%",
        gap = 12,
        children = kids,
    }
end

local function ActionRow(UI, children)
    return UI.Panel {
        flexDirection = "row",
        justifyContent = "center",
        alignItems = "flex-start",
        gap = ACTION_BTN_GAP,
        children = children,
    }
end

-- 0~1 进度比例的进度条（浅色轨道）；与 TrackBar(value, maxValue) 语义不同，勿混用
local function RatioBar(UI, COLORS, value, opts)
    opts = opts or {}
    local height = opts.height or 12
    local fill = opts.fillColor or COLORS.lavender
    local track = opts.trackColor or { 232, 226, 255, 255 }
    local radius = math.floor(height / 2)
    local pct = MathUtil.Clamp((tonumber(value) or 0) * 100, 0, 100)
    return UI.Panel {
        flexGrow = opts.flexGrow,
        height = height,
        borderRadius = radius,
        backgroundColor = track,
        borderWidth = 0,
        overflow = "hidden",
        children = pct > 0 and {
            UI.Panel {
                width = string.format("%.0f%%", pct),
                height = height,
                borderRadius = radius,
                backgroundColor = fill,
                borderWidth = 0,
            },
        } or {},
    }
end

local function AlbumStateLabel(album)
    if not album then return "未知" end
    if album.state == "assembling" then return "制作中" end
    if album.state == "library" then return "库存" end
    if album.state == "releasing" then return "发行中" end
    if album.state == "released" then return "已发售" end
    if album.state == "scrapped" then return "已拆盘" end
    return album.state
end

local function AlbumTypeShort(typeDef, albumType)
    if typeDef and typeDef.label then return typeDef.label end
    if albumType == "mini" then return "迷你专辑" end
    if albumType == "full" then return "正规专辑" end
    return "单曲专辑"
end

local function AlbumStateStyle(COLORS, album)
    local state = album and album.state
    if state == "assembling" then
        return { bg = { 232, 226, 255, 255 }, fg = COLORS.lavenderText, label = "制作中" }
    end
    if state == "library" then
        return { bg = COLORS.surfacePink or COLORS.chip, fg = COLORS.primaryPressed, label = "库存" }
    end
    if state == "releasing" then
        return { bg = { 210, 244, 232, 255 }, fg = COLORS.mintText, label = "发行中" }
    end
    if state == "released" then
        return { bg = { 255, 236, 186, 255 }, fg = COLORS.lemonText, label = "已发售" }
    end
    return { bg = COLORS.disabled, fg = COLORS.caption, label = AlbumStateLabel(album) }
end

local function AlbumStatusBadge(UI, COLORS, album)
    local style = AlbumStateStyle(COLORS, album)
    return UI.Panel {
        padding = { 4, 10 },
        borderRadius = 999,
        backgroundColor = style.bg,
        flexShrink = 0,
        children = {
            UI.Label {
                text = style.label,
                fontSize = 11,
                fontWeight = "bold",
                fontColor = style.fg,
                maxLines = 1,
            },
        },
    }
end

local function AlbumTrackList(sim, album)
    local tracks = {}
    local title = album and album.titleSongId and sim.state.songs[album.titleSongId]
    if title then
        table.insert(tracks, { kind = "title", song = title, label = "主打" })
    end
    for index, songId in ipairs((album and album.bsideSongIds) or {}) do
        local song = sim.state.songs[songId]
        if song then
            table.insert(tracks, { kind = "bside", song = song, label = tostring(index + 1) })
        end
    end
    return tracks
end

local function AlbumTitleSongName(sim, album)
    local song = album and album.titleSongId and sim.state.songs[album.titleSongId]
    return song and (song.title or "未命名") or "未选主打"
end

local function AlbumAssembleProgress(sim, album)
    if not album or album.state ~= "assembling" or not album.assembleEndsAt then
        return nil
    end
    local remain = math.max(0, album.assembleEndsAt - sim.state.now)
    local total = math.max(1, (album.makeHours or 2) * Time.HOUR)
    return {
        remain = remain,
        -- 进度 = 已消耗(含累计加速量) / 原始计划总时长
        progress = Shared.TaskProgress(album.assembleStartedAt, album.assembleTotalSeconds or total,
            album.assembleAcceleratedSeconds, sim.state.now),
        text = Time.FormatDuration(remain),
    }
end

local function GroupCenterIdol(sim, group)
    local roles = group and group.roles or {}
    for _, idolId in ipairs((group and group.memberIds) or {}) do
        local role = roles[idolId] or roles[tostring(idolId)]
        if role == "center" then
            return sim.state.idols[idolId]
        end
    end
    local firstId = group and group.memberIds and group.memberIds[1]
    return firstId and sim.state.idols[firstId] or nil
end

local function AlbumStatCell(UI, COLORS, title, value)
    return UI.Panel {
        flexGrow = 1,
        flexBasis = 0,
        padding = { 10, 8 },
        gap = 4,
        alignItems = "center",
        borderRadius = 14,
        backgroundColor = COLORS.disabled,
        children = {
            UI.Label { text = title, fontSize = 11, fontColor = COLORS.caption, maxLines = 1 },
            UI.Label { text = value, fontSize = 15, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
        },
    }
end

local function OpenAlbumWizard(ctx, presetGroupId)
    local sim = ctx.simulation
    local groups = sim:GetGroups()
    if #groups == 0 then
        ctx.SetNotice("请先在组合页组建组合，再制作专辑")
        if ctx.SelectPage then ctx.SelectPage("groups") end
        return
    end
    local idle = sim:GetIdleSongs()
    if #idle == 0 then
        ctx.SetNotice("没有可组盘的歌曲，先去制作歌曲")
        ui.produceSeg = "library"
        if ctx.Rebuild then ctx.Rebuild() end
        return
    end
    M2Pages.OpenAlbumWizard(ctx, presetGroupId)
end

local function UniqueGroups(sim)
    local seenId, byName, list = {}, {}, {}
    for _, group in ipairs(sim:GetGroups()) do
        if group and group.id and not seenId[group.id] then
            seenId[group.id] = true
            local key = tostring(group.name or group.id)
            byName[key] = byName[key] or {}
            table.insert(byName[key], group)
        end
    end
    for _, bucket in pairs(byName) do
        table.sort(bucket, function(a, b)
            local ca, cb = #(a.memberIds or {}), #(b.memberIds or {})
            if ca ~= cb then return ca > cb end
            return (tonumber(a.groupFans) or 0) > (tonumber(b.groupFans) or 0)
        end)
        table.insert(list, bucket[1])
        for i = 2, #bucket do
            if #(bucket[i].memberIds or {}) > 0 then
                table.insert(list, bucket[i])
            end
        end
    end
    table.sort(list, function(a, b)
        return tostring(a.name or a.id) < tostring(b.name or b.id)
    end)
    return list
end

local function AlbumModalMaxHeight()
    local screenH = (UILib.GetHeight and UILib.GetHeight()) or 800
    if type(screenH) ~= "number" or screenH < 200 then
        screenH = 800
    end
    return math.floor(screenH * 0.90)
end

local function AlbumModalBodyMaxHeight(hasFooter)
    -- 只作为上限：内容少时跟着收缩，内容多时才滚动。
    local chrome = hasFooter == false and 72 or 148
    return math.max(280, AlbumModalMaxHeight() - chrome)
end

local function EnableAlbumDragScroll(scroll)
    if not scroll then return scroll end
    function scroll:OnPanStart(event)
        if not self.props.scrollX and not self.props.scrollY then
            return false
        end
        if self.CancelSnap_ then self:CancelSnap_() end
        if UILib.CancelPointer then
            UILib.CancelPointer(event.pointerId, event.pointerType)
        end
        self.state.isDragging = true
        self.dragStartScrollX_ = self.state.scrollX
        self.dragStartScrollY_ = self.state.scrollY
        self.state.velocityX = 0
        self.state.velocityY = 0
        return true
    end
    return scroll
end

local function AlbumScrollBody(children, opts)
    opts = opts or {}
    local maxH = AlbumModalBodyMaxHeight(opts.hasFooter ~= false)
    local minH = tonumber(opts.minHeight) or nil
    if minH and minH > maxH then minH = maxH end
    return EnableAlbumDragScroll(UILib.ScrollView {
        minHeight = minH,
        maxHeight = maxH,
        flexGrow = 0,
        flexShrink = 1,
        scrollY = true,
        scrollX = false,
        showScrollbar = false,
        bounces = true,
        gap = opts.gap or 10,
        children = children,
    })
end

local function SelectedCardStyle(COLORS, selected, disabled)
    return {
        backgroundColor = disabled and COLORS.disabled or (selected and (COLORS.chipSelected or { 255, 150, 172, 255 }) or COLORS.surface),
        borderColor = selected and (COLORS.primaryPressed or COLORS.primary) or COLORS.line,
        borderWidth = selected and 2 or 1,
    }
end

local function ApplyAlbumCardSelected(card, COLORS, selected, disabled)
    if not card then return end
    local style = SelectedCardStyle(COLORS, selected, disabled)
    if card.SetBackgroundColor then card:SetBackgroundColor(style.backgroundColor) end
    if card.SetBorderColor then card:SetBorderColor(style.borderColor) end
    if card.SetBorderWidth then card:SetBorderWidth(style.borderWidth) end
end

local function AlbumGroupStatusText(sim, group)
    local release = sim.GetActiveRelease and sim:GetActiveRelease(group.id) or nil
    if release then
        if release.state == "preparing" then
            return string.format("发行筹备 %.0f%%", PrepAvg(release))
        elseif release.state == "published" then
            return "回归期"
        end
    end
    return ReleaseStatusChip(release, group)
end

local function CardGrid(UI, cards, columns)
    columns = columns or 2
    if type(cards) ~= "table" or #cards == 0 then
        return UI.Panel { children = {} }
    end
    local rows, row = {}, {}
    for index, card in ipairs(cards) do
        table.insert(row, card)
        if #row == columns or index == #cards then
            while #row < columns do
                table.insert(row, UI.Panel { flexGrow = 1, flexBasis = 0 })
            end
            table.insert(rows, UI.Panel { flexDirection = "row", gap = 8, children = row })
            row = {}
        end
    end
    return UI.Panel { gap = 8, children = rows }
end

local function AlbumTrackSlots(typeDef)
    local slots = { { key = "title", label = "主打" } }
    for i = 1, (typeDef and typeDef.bsideMax or 0) do
        table.insert(slots, { key = "bside", index = i, label = "曲目 " .. (i + 1) })
    end
    return slots
end

local function SongIdInSlot(slot)
    if not slot then return nil end
    if slot.key == "title" then return ui.albumTitleSongId end
    return ui.albumBsides and ui.albumBsides[slot.index] or nil
end

local function AssignSongToSlot(slot, songId)
    if not slot then return end
    if slot.key == "title" then
        local nextB = {}
        for _, id in ipairs(ui.albumBsides or {}) do
            if id ~= songId then table.insert(nextB, id) end
        end
        ui.albumBsides = nextB
        ui.albumTitleSongId = songId
        return
    end
    if ui.albumTitleSongId == songId then ui.albumTitleSongId = nil end
    local nextB = {}
    for index, id in ipairs(ui.albumBsides or {}) do
        if id ~= songId then nextB[index] = id end
    end
    nextB[slot.index] = songId
    local densed = {}
    local maxIndex = math.max(slot.index or 0, #(ui.albumBsides or {}))
    for i = 1, maxIndex do
        densed[i] = nextB[i]
    end
    ui.albumBsides = densed
end

local function CompactAlbumBsides()
    local nextB = {}
    for _, id in ipairs(ui.albumBsides or {}) do
        if id then table.insert(nextB, id) end
    end
    ui.albumBsides = nextB
end

local function AlbumPickedSongIds()
    local ids = {}
    if ui.albumTitleSongId then ids[ui.albumTitleSongId] = true end
    for _, id in ipairs(ui.albumBsides or {}) do
        if id then ids[id] = true end
    end
    return ids
end

local function LibrarySongCard(ctx, song, opts)
    opts = opts or {}
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local groupName = SongOwnerGroupName(sim, song)
    local title = song.title or "未命名"
    if groupName and groupName ~= "" then
        title = string.format("%s (%s)", title, groupName)
    end
    return UI.Panel {
        backgroundColor = opts.selected and (COLORS.chipSelected or { 255, 150, 172, 255 }) or { 248, 244, 248, 255 },
        borderWidth = 0,
        borderRadius = 16,
        onClick = opts.onClick,
        children = {
            UI.Panel {
                padding = 12,
                gap = 8,
                children = {
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        children = {
                            UI.Label {
                                text = title,
                                flexGrow = 1,
                                flexShrink = 1,
                                fontSize = 15,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                                maxLines = 1,
                            },
                            UI.Label {
                                text = SongStateLabel(sim, song),
                                fontSize = 11,
                                fontColor = COLORS.caption,
                                maxLines = 1,
                            },
                            UI.Label {
                                text = "  " .. (song.grade or "?"),
                                fontSize = 22,
                                fontWeight = "bold",
                                fontColor = COLORS.caption,
                            },
                        },
                    },
                    TagChipRow(UI, SongLibraryTagChips(UI, COLORS, song)),
                },
            },
        },
    }
end

local function OpenAlbumSongPreview(ctx, slot, songId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ctx.OpenModal({
        key = "album_song_preview",
        title = "",
        modalSize = "fullscreen",
        headerHeight = 48,
        contentPadding = { 16, 24, 48, 24 },
        contentGap = 18,
        headerBorderWidth = 0,
        footerBorderWidth = 0,
        contentBgColor = COLORS.surface,
        titleTextColor = COLORS.text,
        closeIconColor = COLORS.text,
        onDismiss = function()
            M2Pages.OpenAlbumSongPicker(ctx, slot)
        end,
        body = function()
            local song = sim.state.songs[songId]
            if not song then
                return UI.Label { text = "歌曲不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            local vocalPct, dancePct, rapPct = SongPerformancePercents(song)
            local dims = song.dims or {}
            return UI.Panel {
                width = "100%",
                gap = 16,
                alignItems = "center",
                children = {
                    UI.Label {
                        text = string.format("%s  %s", song.grade or "?", song.title or "未命名"),
                        fontSize = 20,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                        textAlign = "center",
                        maxLines = 2,
                        whiteSpace = "normal",
                    },
                    UI.Label {
                        text = string.format("演唱%d%%  |  舞蹈%d%%  |  说唱%d%%", vocalPct, dancePct, rapPct),
                        fontSize = 14,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                        textAlign = "center",
                        maxLines = 1,
                    },
                    UI.Panel {
                        flexDirection = "row",
                        flexWrap = "wrap",
                        justifyContent = "center",
                        alignItems = "center",
                        gap = 8,
                        children = SongLibraryTagChips(UI, COLORS, song),
                    },
                    UI.Panel {
                        width = "100%",
                        gap = 12,
                        children = {
                            AttrBar(UI, COLORS, "编曲", dims.arrange, { labelWidth = 56 }),
                            AttrBar(UI, COLORS, "旋律", dims.melody, { labelWidth = 56 }),
                            AttrBar(UI, COLORS, "歌词", dims.lyric, { labelWidth = 56 }),
                            AttrBar(UI, COLORS, "记忆点", dims.hook, { labelWidth = 56 }),
                        },
                    },
                },
            }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                {
                    text = "返回",
                    variant = "secondary",
                    onClick = function()
                        if ctx.SuppressModalDismiss then ctx.SuppressModalDismiss() end
                        close()
                        M2Pages.OpenAlbumSongPicker(ctx, slot)
                    end,
                },
                {
                    text = "确认选用",
                    variant = "primary",
                    onClick = function()
                        AssignSongToSlot(slot, songId)
                        local song = sim.state.songs[songId]
                        if slot.key == "title" and song and (not ui.albumTitle or ui.albumTitle == "") then
                            ui.albumTitle = song.title
                        end
                        ui.albumPickSlot = nil
                        ui.albumPickSongId = nil
                        if ctx.SuppressModalDismiss then ctx.SuppressModalDismiss() end
                        close()
                        M2Pages.OpenAlbumWizard(ctx, ui.albumGroupId, true)
                    end,
                },
            })
        end,
    })
end

function M2Pages.OpenAlbumSongPicker(ctx, slot)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ui.albumPickSlot = slot
    ui.albumPickSongId = SongIdInSlot(slot)
    ctx.OpenModal({
        key = "album_song_picker",
        title = slot.key == "title" and "选择主打" or "选择曲目",
        modalSize = "md",
        modalFit = "portrait",
        modalMaxHeight = AlbumModalMaxHeight(),
        contentPadding = { 12, 16, 16, 16 },
        contentGap = 10,
        onDismiss = function()
            ui.albumPickSlot = nil
            M2Pages.OpenAlbumWizard(ctx, ui.albumGroupId, true)
        end,
        body = function()
            local picked = AlbumPickedSongIds()
            local currentId = SongIdInSlot(slot)
            local kids = {
                UI.Label {
                    text = "点进歌曲查看详情，确认后再放进这个栏位。",
                    fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
                },
            }
            local idle = sim:GetIdleSongs()
            local any = false
            for _, song in ipairs(idle) do
                if song.id == currentId or not picked[song.id] then
                    any = true
                    local sid = song.id
                    table.insert(kids, LibrarySongCard(ctx, song, {
                        selected = currentId == sid,
                        onClick = function()
                            ui.albumPickSongId = sid
                            OpenAlbumSongPreview(ctx, slot, sid)
                        end,
                    }))
                end
            end
            if not any then
                table.insert(kids, UI.Label { text = "没有可放入这个栏位的空闲歌曲。", fontSize = 12, fontColor = COLORS.coral })
            end
            table.insert(kids, UI.Panel { height = 28 })
            return AlbumScrollBody(kids, { hasFooter = false, gap = 12 })
        end,
        footer = nil,
    })
end

local function TrackSlotCard(ctx, slot)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local songId = SongIdInSlot(slot)
    local song = songId and sim.state.songs[songId]
    if not song then
        return UI.Panel {
            flexGrow = 1,
            flexBasis = 0,
            minHeight = 112,
            padding = 10,
            gap = 6,
            alignItems = "center",
            justifyContent = "center",
            borderRadius = 16,
            backgroundColor = { 248, 244, 248, 255 },
            borderWidth = 0,
            onClick = function() M2Pages.OpenAlbumSongPicker(ctx, slot) end,
            children = {
                UI.Label { text = slot.label, fontSize = 12, fontColor = COLORS.caption, textAlign = "center" },
                UI.Panel {
                    width = 44, height = 44,
                    borderRadius = 12,
                    alignItems = "center",
                    justifyContent = "center",
                    backgroundColor = { 255, 255, 255, 180 },
                    children = {
                        UI.Label { text = "+", fontSize = 22, fontColor = COLORS.caption },
                    },
                },
                UI.Label { text = "点击选择", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
            },
        }
    end
    return UI.Panel {
        flexGrow = 1,
        flexBasis = 0,
        minHeight = 112,
        padding = 10,
        gap = 4,
        borderRadius = 16,
        backgroundColor = { 248, 244, 248, 255 },
        borderWidth = 0,
        onClick = function() M2Pages.OpenAlbumSongPicker(ctx, slot) end,
        children = {
            UI.Label { text = slot.label, fontSize = 11, fontColor = COLORS.caption },
            UI.Label { text = song.title or "未命名", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
            UI.Label {
                text = string.format("%s · 质量 %.0f", song.grade or "?", song.quality or 0),
                fontSize = 11, fontColor = COLORS.mintText,
            },
            TagChipRow(UI, SongLibraryTagChips(UI, COLORS, song)),
            UI.Label {
                text = "点击更换",
                fontSize = 10, fontColor = COLORS.caption,
            },
        },
    }
end

function M2Pages.BuildAlbumWizardBody(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local step = ui.albumStep or 1
    local typeDef = Catalogs.ReleaseType(ui.albumType)
    local kids = {}
    if step ~= 3 then
        table.insert(kids, UI.Label {
            text = step == 1 and "选择组合" or "选择规格",
            fontSize = 16, fontWeight = "bold", fontColor = COLORS.text,
        })
    end

    if step == 1 then
        local groups = UniqueGroups(sim)
        if #groups == 0 then
            table.insert(kids, UI.Label { text = "还没有组合。", fontSize = 12, fontColor = COLORS.coral })
        end
        if not ui.albumGroupId and #groups == 1 then
            ui.albumGroupId = groups[1].id
        end
        ui.albumGroupCards = {}
        for _, group in ipairs(groups) do
            local selected = ui.albumGroupId == group.id
            local gid = group.id
            local style = SelectedCardStyle(COLORS, selected, false)
            local center = GroupCenterIdol(sim, group)
            local figure = nil
            if center and ctx.CharacterFigure then
                figure = ctx.CharacterFigure {
                    appearance = IdolWidgets.EnsureAppearance(center),
                    width = 72,
                    height = 96,
                    actionId = "idle",
                    pointerEvents = "none",
                }
            end
            local statusText = AlbumGroupStatusText(sim, group)
            local card = UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                padding = { 14, 16 },
                gap = 12,
                backgroundColor = style.backgroundColor,
                borderColor = style.borderColor,
                borderWidth = style.borderWidth,
                borderRadius = 16,
                boxShadow = ctx.PANEL_SHADOW,
                onClick = function()
                    ui.albumGroupId = gid
                    for otherId, otherCard in pairs(ui.albumGroupCards or {}) do
                        ApplyAlbumCardSelected(otherCard, COLORS, otherId == gid, false)
                    end
                end,
                children = {
                    UI.Panel {
                        flexGrow = 1,
                        gap = 8,
                        children = {
                            UI.Label {
                                text = group.name,
                                fontSize = 18,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                                maxLines = 1,
                            },
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                children = {
                                    Chip(UI, COLORS, statusText, selected),
                                },
                            },
                            UI.Panel {
                                flexDirection = "row",
                                flexWrap = "wrap",
                                gap = 6,
                                children = {
                                    Chip(UI, COLORS, FormLabel(group.form), false),
                                    Chip(UI, COLORS, Catalogs.StyleLabel(group.groupStyle), false),
                                },
                            },
                            UI.Label {
                                text = "粉丝  " .. FormatNumber(group.groupFans),
                                fontSize = 13,
                                fontWeight = "bold",
                                fontColor = COLORS.mintText,
                            },
                        },
                    },
                    UI.Panel {
                        width = 76,
                        height = 100,
                        alignItems = "center",
                        justifyContent = "flex-end",
                        pointerEvents = "none",
                        children = figure and { figure } or {},
                    },
                },
            }
            ui.albumGroupCards[gid] = card
            table.insert(kids, card)
        end
    elseif step == 2 then
        local idleCount = #sim:GetIdleSongs()
        local cards = {}
        ui.albumTypeCards = {}
        for _, key in ipairs({ "single", "mini", "full" }) do
            local def = Catalogs.ReleaseType(key)
            local need = 1 + (def.bsideMin or 0)
            local locked = idleCount < need
            local selected = ui.albumType == key
            local style = SelectedCardStyle(COLORS, selected, locked)
            local songLine
            if locked then
                songLine = string.format("还差 %d 首", need - idleCount)
            elseif (def.bsideMax or 0) <= 0 then
                songLine = "1 首主打"
            elseif (def.bsideMin or 0) <= 0 then
                songLine = string.format("1+%d 首", def.bsideMax)
            else
                songLine = string.format("1+%d～%d 首", def.bsideMin, def.bsideMax)
            end
            local typeKey = key
            local card = UI.Panel {
                flexGrow = 1,
                flexBasis = 0,
                minHeight = 168,
                padding = 12,
                gap = 6,
                alignItems = "center",
                justifyContent = "center",
                backgroundColor = style.backgroundColor,
                borderColor = style.borderColor,
                borderWidth = style.borderWidth,
                borderRadius = 12,
                boxShadow = ctx.PANEL_SHADOW,
                onClick = locked and nil or function()
                    ui.albumType = typeKey
                    local nextB = {}
                    for i, id in ipairs(ui.albumBsides or {}) do
                        if i <= def.bsideMax then table.insert(nextB, id) end
                    end
                    ui.albumBsides = nextB
                    for otherKey, otherCard in pairs(ui.albumTypeCards or {}) do
                        local otherDef = Catalogs.ReleaseType(otherKey)
                        local otherLocked = idleCount < (1 + (otherDef.bsideMin or 0))
                        ApplyAlbumCardSelected(otherCard, COLORS, otherKey == typeKey, otherLocked)
                    end
                end,
                children = {
                    UI.Label { text = def.label, fontSize = 14, fontWeight = "bold", fontColor = locked and COLORS.caption or COLORS.text, textAlign = "center", maxLines = 2, whiteSpace = "normal" },
                    UI.Label { text = songLine, fontSize = 12, fontColor = locked and COLORS.coral or COLORS.text, textAlign = "center" },
                    UI.Label { text = FormatNumber(def.makeFee or 0), fontSize = 13, fontWeight = "bold", fontColor = COLORS.mintText, textAlign = "center" },
                    UI.Label { text = Time.FormatHours(def.makeHours or 0), fontSize = 13, fontWeight = "bold", fontColor = locked and COLORS.caption or COLORS.text, textAlign = "center" },
                },
            }
            ui.albumTypeCards[typeKey] = card
            table.insert(cards, card)
        end
        table.insert(kids, CardGrid(UI, cards, 3))
    else
        local needB = typeDef.bsideMin or 0
        local maxB = typeDef.bsideMax or 0
        CompactAlbumBsides()
        local pickedB = #(ui.albumBsides or {})
        local group = ui.albumGroupId and sim.state.groups[ui.albumGroupId]
        local titleField = UI.TextField {
            value = ui.albumTitle or "",
            placeholder = "输入专辑名",
            flexGrow = 1,
            flexBasis = 0,
            height = 48,
            fontSize = 18,
            borderRadius = 14,
            onChange = function(_, value) ui.albumTitle = value or "" end,
        }
        table.insert(kids, UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 8,
            children = {
                titleField,
                UI.Button {
                    text = "随机",
                    variant = "secondary",
                    width = 72,
                    height = 48,
                    fontSize = 13,
                    borderRadius = 14,
                    onClick = function()
                        local titles = Catalogs.SONG_TITLES or {}
                        local picked = titles[math.random(1, math.max(1, #titles))] or "未命名专辑"
                        ui.albumTitle = picked
                        if titleField.SetValue then titleField:SetValue(picked) end
                    end,
                },
            },
        })
        local function InfoCell(label, value, detail, tint)
            return UI.Panel {
                flexGrow = 1,
                flexBasis = 0,
                padding = { 8, 10 },
                gap = 2,
                borderRadius = 12,
                backgroundColor = tint or { 248, 244, 248, 255 },
                children = {
                    UI.Label { text = label, fontSize = 10, fontColor = COLORS.caption, maxLines = 1 },
                    UI.Label { text = value, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                    UI.Label { text = detail, fontSize = 10, fontColor = COLORS.mintText, maxLines = 1 },
                },
            }
        end
        table.insert(kids, UI.Panel {
            flexDirection = "row",
            gap = 6,
            children = {
                InfoCell(
                    "组合",
                    group and group.name or "未选",
                    group and (group.debuted and "已出道" or "未出道") or "请先选组合"
                ),
                InfoCell(
                    "规格",
                    typeDef and typeDef.label or "未选",
                    string.format("曲目 %d/%d", (ui.albumTitleSongId and 1 or 0) + pickedB, 1 + maxB)
                ),
                InfoCell(
                    "消耗",
                    FormatNumber(typeDef and typeDef.makeFee or 0),
                    Time.FormatHours(typeDef and typeDef.makeHours or 0),
                    COLORS.chip
                ),
            },
        })
        local slots = AlbumTrackSlots(typeDef)
        local slotCards = {}
        for _, slot in ipairs(slots) do
            table.insert(slotCards, TrackSlotCard(ctx, slot))
        end
        table.insert(kids, CardGrid(UI, slotCards, 2))
        table.insert(kids, UI.Panel { height = 16 })
    end

    -- 短步骤也留一段底部呼吸空间，避免内容贴着底栏。
    if step < 3 then
        table.insert(kids, UI.Panel { height = 24 })
    end

    local minH = nil
    if step >= 3 then
        -- 第三步曲目卡多，先把可视区抬高，避免只露出半张卡。
        minH = math.floor(AlbumModalBodyMaxHeight(true) * 0.92)
    end
    return AlbumScrollBody(kids, { hasFooter = true, gap = 8, minHeight = minH })
end

local function AlbumWizardModalSize()
    -- 竖屏始终用 md 宽；高度由内容决定，超出 md 上限时内部滚动。
    return "md"
end

function M2Pages.OpenAlbumWizard(ctx, groupId, keepDraft)
    if not keepDraft then
        M2Pages.ResetAlbumWizard()
    end
    if groupId then ui.albumGroupId = groupId end
    ctx.OpenModal({
        key = "album_wizard",
        title = "制作专辑",
        modalSize = AlbumWizardModalSize(),
        modalFit = "portrait",
        modalHeightRatio = (ui.albumStep or 1) >= 3 and 0.92 or 0.86,
        modalMaxHeight = AlbumModalMaxHeight(),
        contentPadding = { 16, 16, 16, 16 },
        contentGap = 10,
        body = function() return M2Pages.BuildAlbumWizardBody(ctx) end,
        footer = function(close)
            local leftText = ui.albumStep == 1 and "取消" or "上一步"
            local rightText = ui.albumStep == 3 and "完成组盘" or "下一步"
            return UI_Footer(ctx, {
                {
                    text = leftText,
                    variant = "secondary",
                    onClick = function()
                        if ui.albumStep == 1 then
                            close()
                        else
                            ui.albumStep = ui.albumStep - 1
                            if ctx.SuppressModalDismiss then ctx.SuppressModalDismiss() end
                            close()
                            M2Pages.OpenAlbumWizard(ctx, ui.albumGroupId, true)
                        end
                    end,
                },
                {
                    text = rightText,
                    variant = "primary",
                    onClick = function()
                        local typeDef = Catalogs.ReleaseType(ui.albumType)
                        if ui.albumStep == 1 then
                            if not ui.albumGroupId then
                                ctx.SetNotice("请先选择这张专辑给哪个组合用")
                                return
                            end
                            ui.albumStep = 2
                        elseif ui.albumStep == 2 then
                            ui.albumStep = 3
                        else
                            CompactAlbumBsides()
                            if not ui.albumTitleSongId then
                                ctx.SetNotice("请先放入主打")
                                return
                            end
                            local b = #(ui.albumBsides or {})
                            if b < typeDef.bsideMin or b > typeDef.bsideMax then
                                ctx.SetNotice(string.format("这张盘还需要 %d～%d 首其他曲目", typeDef.bsideMin, typeDef.bsideMax))
                                return
                            end
                            local ok = ctx.RunCommand("CreateAlbum", {
                                groupId = ui.albumGroupId,
                                type = ui.albumType,
                                title = ui.albumTitle,
                                titleSongId = ui.albumTitleSongId,
                                bsideSongIds = ui.albumBsides,
                            })
                            if ok then
                                close()
                                ui.produceSeg = "albums"
                                ui.selectedGroupId = ui.albumGroupId
                                if ctx.Rebuild then ctx.Rebuild() end
                            end
                            return
                        end
                        if ctx.SuppressModalDismiss then ctx.SuppressModalDismiss() end
                        close()
                        M2Pages.OpenAlbumWizard(ctx, ui.albumGroupId, true)
                    end,
                },
            })
        end,
    })
end

function M2Pages.OpenAlbumDetail(ctx, albumId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ctx.OpenModal({
        key = "album_detail",
        title = "专辑详情",
        modalSize = "md",
        modalFit = "portrait",
        modalMaxHeight = AlbumModalMaxHeight(),
        contentPadding = { 12, 16, 24, 16 },
        contentGap = 10,
        body = function()
            local album = sim.state.albums[albumId]
            if not album then
                return UI.Label { text = "专辑不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            local group = album.groupId and sim.state.groups[album.groupId]
            local typeDef = Catalogs.ReleaseType(album.type)
            local tracks = AlbumTrackList(sim, album)
            local assemble = AlbumAssembleProgress(sim, album)
            local titleSong = album.titleSongId and sim.state.songs[album.titleSongId]
            local kids = {
                UI.Panel {
                    gap = 8,
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            flexWrap = "wrap",
                            alignItems = "center",
                            gap = 6,
                            children = {
                                UI.Label {
                                    text = album.title or "未命名专辑",
                                    fontSize = 20,
                                    fontWeight = "bold",
                                    fontColor = COLORS.text,
                                    flexShrink = 1,
                                    maxLines = 1,
                                },
                                Chip(UI, COLORS, group and Catalogs.StyleLabel(group.groupStyle) or "无风格", false),
                            },
                        },
                        UI.Panel {
                            flexDirection = "row",
                            flexWrap = "wrap",
                            alignItems = "center",
                            gap = 6,
                            children = {
                                AlbumStatusBadge(UI, COLORS, album),
                                Chip(UI, COLORS, AlbumTypeShort(typeDef, album.type), false),
                                Chip(UI, COLORS, group and group.name or "组合已解散", false),
                            },
                        },
                    },
                },
                UI.Panel {
                    flexDirection = "row",
                    gap = 8,
                    children = {
                        AlbumStatCell(UI, COLORS, "曲目", tostring(#tracks) .. " 首"),
                        AlbumStatCell(UI, COLORS, "主打评级", titleSong and (titleSong.grade or "?") or "-"),
                        AlbumStatCell(UI, COLORS, "制作费", FormatNumber(album.makeFee or (typeDef and typeDef.makeFee) or 0)),
                    },
                },
            }
            if assemble then
                table.insert(kids, UI.Panel {
                    padding = 12,
                    gap = 8,
                    borderRadius = 16,
                    backgroundColor = { 232, 226, 255, 255 },
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            children = {
                                UI.Label { text = "封套制作中", fontSize = 13, fontWeight = "bold", fontColor = COLORS.lavenderText, flexGrow = 1 },
                                UI.Label { text = "剩余 " .. assemble.text, fontSize = 12, fontWeight = "bold", fontColor = COLORS.lavenderText },
                            },
                        },
                        RatioBar(UI, COLORS, assemble.progress, {
                            height = 10,
                            fillColor = COLORS.lavender,
                            trackColor = { 232, 226, 255, 255 },
                        }),
                    },
                })
            end
            table.insert(kids, UI.Label { text = "曲目表", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text })
            if #tracks == 0 then
                table.insert(kids, UI.Label { text = "这张盘还没有曲目。", fontSize = 12, fontColor = COLORS.caption })
            end
            -- 未录音/未拍MV → 小按钮跳转对应房间；录音中/拍摄中或已就绪 → 状态标签（id 供实时刷新）
            local function goStudio(subTab, notice)
                if ctx.CloseModal then ctx.CloseModal() end
                Shared.ui.studioSubTab = subTab
                if ctx.SelectPage then ctx.SelectPage("rooms") end
                if ctx.SelectRoom then ctx.SelectRoom("studio") end
                if ctx.SetNotice then ctx.SetNotice(notice) end
            end
            for _, track in ipairs(tracks) do
                local isTitle = track.kind == "title"
                local now = sim.state.now or 0
                local recordText, recordColor = Shared.SongRecordTag(track.song, now, COLORS)
                local mvText, mvColor = Shared.SongMvTag(track.song, now, COLORS)
                local song = track.song
                local rowKids = {}
                if isTitle then
                    table.insert(rowKids, Chip(UI, COLORS, "主打", true))
                end
                table.insert(rowKids, UI.Label {
                    text = (song.title or "未命名") .. "  " .. (song.grade or "?"),
                    fontSize = 14,
                    fontWeight = "bold",
                    fontColor = COLORS.text,
                    flexGrow = 1,
                    flexShrink = 1,
                    maxLines = 1,
                })
                if Shared.SongIsRecorded(song) or song.state == "recording" then
                    -- 已录音 / 录音中：只显示状态标签（不显示按钮）
                    table.insert(rowKids, UI.Label {
                        id = "album_rec_" .. tostring(song.id),
                        text = recordText,
                        fontSize = 11,
                        fontWeight = "bold",
                        fontColor = recordColor,
                        flexShrink = 0,
                    })
                else
                    -- 未录音：显示「录音」按钮，点击跳转录音棚
                    table.insert(rowKids, UI.Button {
                        text = "录音",
                        variant = "primary",
                        height = 28,
                        fontSize = 11,
                        padding = { 0, 12 },
                        flexShrink = 0,
                        onClick = function()
                            goStudio("record", "已前往「录音棚」，去录《" .. tostring(song.title or "") .. "》吧。")
                        end,
                    })
                end
                if Shared.SongHasMv(song) or song.mvState == "shooting" then
                    -- MV 已拍 / 拍摄中：只显示状态标签（不显示按钮）
                    table.insert(rowKids, UI.Label {
                        id = "album_mv_" .. tostring(song.id),
                        text = mvText,
                        fontSize = 11,
                        fontWeight = "bold",
                        fontColor = mvColor,
                        flexShrink = 0,
                    })
                else
                    -- 未拍 MV：显示「拍MV」按钮，点击跳转摄影棚
                    table.insert(rowKids, UI.Button {
                        text = "拍MV",
                        variant = "primary",
                        height = 28,
                        fontSize = 11,
                        padding = { 0, 12 },
                        flexShrink = 0,
                        onClick = function()
                            goStudio("mv", "已前往「摄影棚」，去拍《" .. tostring(song.title or "") .. "》的 MV 吧。")
                        end,
                    })
                end
                table.insert(kids, UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    padding = { 12, 12 },
                    gap = 8,
                    borderRadius = 14,
                    backgroundColor = isTitle and (COLORS.surfacePink or COLORS.chip) or { 248, 244, 248, 255 },
                    children = rowKids,
                })
            end
            table.insert(kids, UI.Panel { height = 28, flexShrink = 0 })
            return AlbumScrollBody(kids, { hasFooter = false, gap = 10 })
        end,
        footer = function(close)
            local album = sim.state.albums[albumId]
            local canScrap = album and sim.CanScrapAlbum and select(1, sim:CanScrapAlbum(album))
            if canScrap and not ctx.hideAlbumScrap then
                return UI_Footer(ctx, {
                    {
                        text = "拆盘",
                        variant = "secondary",
                        onClick = function()
                            if M2Pages.Confirm then
                                M2Pages.Confirm(ctx, "拆盘", "曲目会回到空闲曲库，专辑从库存移除。", "确认拆盘", function()
                                    if ctx.RunCommand("ScrapAlbum", { albumId = albumId }) then
                                        close()
                                        if ctx.Rebuild then ctx.Rebuild() end
                                    end
                                end)
                            end
                        end,
                    },
                })
            end
            return nil
        end,
    })
end

function M2Pages.OpenProduceQueue(ctx)
    ProduceQueueModal.Open(M2Pages, ctx, {
        ProducingList = ProducingList,
        Catalogs = Catalogs,
        Time = Time,
        MathUtil = MathUtil,
        RatioBar = RatioBar,
        UI_Footer = UI_Footer,
    })
end

local function StaffModalDeps()
    return {
        StaffModalShell = StaffModalShell,
        ModalAction = ModalAction,
        StaffModalBody = StaffModalBody,
        TrackBar = TrackBar,
        AttrBar = AttrBar,
        ActionRow = ActionRow,
        MathUtil = MathUtil,
        Schema = Schema,
        Catalogs = Catalogs,
        FormatNumber = FormatNumber,
        StaffStatusLabel = StaffStatusLabel,
    }
end

function M2Pages.OpenProduceWizard(ctx)
    ProduceWizard.Open(ctx)
end

function M2Pages.OpenStaffTrain(ctx, staffId)
    StaffModals.OpenTrain(M2Pages, ctx, StaffModalDeps(), staffId)
end

function M2Pages.OpenStaffProfile(ctx, staffId)
    StaffModals.OpenProfile(M2Pages, ctx, StaffModalDeps(), staffId)
end

function M2Pages.OpenSongDetail(ctx, songId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ctx.OpenModal({
        key = "song_detail",
        title = "",
        modalSize = "fullscreen",
        headerHeight = 48,
        contentPadding = { 16, 24, 48, 24 },
        contentGap = 18,
        headerBorderWidth = 0,
        footerBorderWidth = 0,
        contentBgColor = COLORS.surface,
        titleTextColor = COLORS.text,
        closeIconColor = COLORS.text,
        body = function()
            local song = sim.state.songs[songId]
            if not song then
                return UI.Label { text = "歌曲不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            local vocalPct, dancePct, rapPct = SongPerformancePercents(song)
            local dims = song.dims or {}
            return UI.Panel {
                width = "100%",
                gap = 16,
                alignItems = "center",
                children = {
                    UI.Label {
                        text = string.format("%s  %s", song.grade or "?", SongDisplayTitle(sim, song)),
                        fontSize = 20,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                        textAlign = "center",
                        maxLines = 2,
                        whiteSpace = "normal",
                    },
                    UI.Label {
                        text = string.format("演唱%d%%  |  舞蹈%d%%  |  说唱%d%%", vocalPct, dancePct, rapPct),
                        fontSize = 14,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                        textAlign = "center",
                        maxLines = 1,
                    },
                    UI.Panel {
                        flexDirection = "row",
                        flexWrap = "wrap",
                        justifyContent = "center",
                        alignItems = "center",
                        alignContent = "center",
                        gap = 8,
                        children = SongLibraryTagChips(UI, COLORS, song),
                    },
                    UI.Panel {
                        width = "100%",
                        gap = 12,
                        children = {
                            AttrBar(UI, COLORS, "编曲", dims.arrange, { labelWidth = 56 }),
                            AttrBar(UI, COLORS, "旋律", dims.melody, { labelWidth = 56 }),
                            AttrBar(UI, COLORS, "歌词", dims.lyric, { labelWidth = 56 }),
                            AttrBar(UI, COLORS, "记忆点", dims.hook, { labelWidth = 56 }),
                        },
                    },
                    UI.Panel { height = 12 },
                    (function()
                        if song.mvState == "shooting" then
                            local remain = math.max(0, (song.mvEndsAt or sim.state.now) - sim.state.now)
                            return UI.Label {
                                text = "MV 拍摄中 · 剩余 " .. Time.FormatDuration(remain),
                                fontSize = 12, fontWeight = "bold", fontColor = COLORS.hero,
                            }
                        end
                        if Shared.SongHasMv and Shared.SongHasMv(song) then
                            return UI.Label { text = "MV 已就绪", fontSize = 12, fontColor = COLORS.mintText }
                        end
                        if Shared.SongIsRecorded and Shared.SongIsRecorded(song) then
                            local fee = (Catalogs.MV and Catalogs.MV.fee) or 22000
                            local hours = (Catalogs.MV and Catalogs.MV.hours) or 6
                            return UI.Button {
                                text = string.format("拍摄 MV · %s / %s", FormatNumber(fee), Time.FormatHours(hours)),
                                variant = "primary", height = 40, fontSize = 12,
                                onClick = function()
                                    ctx.RunCommand("StartMusicVideo", { songId = songId })
                                    if ctx.RefreshModal then ctx.RefreshModal() end
                                end,
                            }
                        end
                        return UI.Label { text = "录音完成后才能拍 MV", fontSize = 11, fontColor = COLORS.caption }
                    end)(),
                },
            }
        end,
    })
end

--[[
  招聘制作班底：不再一键随机招人，而是先开一池候选人（3 人）弹窗挑选。
  参考成员招募机制：先看候选人属性，点选后再确认录用。
]]

function M2Pages.OpenStaffRecruit(ctx, channelId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local channel = Catalogs.HireChannel(channelId)
    if not channel then
        if ctx.SetNotice then ctx.SetNotice("未知招聘渠道") end
        return
    end

    -- 工位已满：直接飘字引导去「房间」页升级办公室，不打开招聘弹窗
    local growth = sim.GetCompanyGrowthSummary and sim:GetCompanyGrowthSummary() or nil
    if growth then
        local slots = tonumber(growth.staffSlots) or 0
        local count = tonumber(growth.staffCount) or 0
        if slots > 0 and count >= slots then
            if ctx.SetNotice then
                ctx.SetNotice(string.format("工位已满（%d/%d），请到「房间」页升级办公室后再招聘", count, slots))
            end
            return
        end
    end

    ui.staffRecruitIndex = nil
    ui.staffRecruitError = nil
    ui.staffRecruitPool = nil

    -- 先开弹窗（固定高度加载态）再请求候选池：点击立即有反馈，
    -- 避免在线模式下要等服务器回包（RTT）弹窗才出现，造成明显延迟。
    -- 加载态与候选列表高度一致，数据到达后仅刷新内容，弹窗不会跳变。
    -- 候选数据取自命令响应而不是 sim.state：联网模式状态经快照异步到达，
    -- 若等快照刷新弹窗会出现时序空洞（弹窗打开时快照不会触发页面重建）。
    local function requestPool()
        ui.staffRecruitPool = nil
        ui.staffRecruitIndex = nil
        ui.staffRecruitError = nil
        ui.staffRecruitScrollY = nil
        if ctx.RefreshModal then ctx.RefreshModal() end
        run("StartStaffRecruit", { channel = channelId }, function(ok, message, result)
            if ok then
                -- 本地返回 staffHire 表；联网返回 { ..., result = staffHire }
                local pool = result
                if type(pool) == "table" and type(pool.result) == "table" then
                    pool = pool.result
                end
                if type(pool) ~= "table" or type(pool.candidates) ~= "table" or pool.channel ~= channelId then
                    ui.staffRecruitError = "候选人数据异常，请重试"
                else
                    ui.staffRecruitPool = pool
                end
            else
                -- 连接未就绪/服务不可达等：原因留在弹窗里，附重试按钮
                ui.staffRecruitError = message or "招聘失败"
                if ctx.SetNotice then ctx.SetNotice(ui.staffRecruitError) end
            end
            if ctx.RefreshModal then ctx.RefreshModal() end
        end)
    end

    local confirmBtn = nil
    local recruitScroll = nil
    ctx.OpenModal({
        key = "staff_recruit",
        title = channel.label,
        -- 全屏 90% 尺寸：竖屏下宽度自适应（不超出屏幕），高度拉高
        modalSize = "fullscreen",
        contentPadding = { 12, 16, 24, 16 },
        contentGap = 10,
        body = function()
            local pool = ui.staffRecruitPool
            local candidates = (pool and pool.channel == channelId and pool.candidates) or nil
            -- 招聘会费用已在开场时支付，录取免费，不再展示收费说明
            local kids = {}
            if not candidates or #candidates == 0 then
                -- 加载/错误态：固定高度占位（与候选列表高度一致），避免弹窗跳变
                local hasError = ui.staffRecruitError and ui.staffRecruitError ~= ""
                local center = {
                    UI.Label {
                        text = hasError and ui.staffRecruitError or "正在联系候选人…",
                        fontSize = 13,
                        fontColor = hasError and COLORS.coral or COLORS.caption,
                        textAlign = "center",
                        whiteSpace = "normal",
                    },
                }
                if hasError then
                    table.insert(center, UI.Button {
                        text = "重试",
                        variant = "primary",
                        height = 40,
                        fontSize = 12,
                        borderWidth = 0,
                        borderRadius = 12,
                        onClick = function() requestPool() end,
                    })
                end
                table.insert(kids, UI.Panel {
                    height = 560,
                    justifyContent = "center",
                    alignItems = "center",
                    gap = 10,
                    padding = 16,
                    children = center,
                })
                return UI.Panel { gap = 8, children = kids }
            end
            local cards = {}
            for index, candidate in ipairs(candidates) do
                candidate.attrs = Schema.NormalizeStaffAttrs(candidate.attrs, candidate.job)
                local job = Catalogs.STAFF_JOBS[candidate.job]
                local selected = ui.staffRecruitIndex == index
                local card = UI.Panel {
                    width = "100%",
                    padding = { 8, 12 },
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 10,
                    borderRadius = 14,
                    backgroundColor = selected and (COLORS.chipSelected or { 255, 150, 172, 255 }) or { 248, 244, 248, 255 },
                    borderWidth = selected and 2 or 1,
                    borderColor = selected and (COLORS.primaryPressed or COLORS.primary) or COLORS.line,
                    onClick = function()
                        ui.staffRecruitIndex = index
                        -- 保存当前滚动位置，重建后恢复（选中态由重建渲染保证可见）
                        if recruitScroll and recruitScroll.GetScroll then
                            local _, sy = recruitScroll:GetScroll()
                            ui.staffRecruitScrollY = sy
                        end
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                    children = {
                        UI.Panel {
                            flexGrow = 1,
                            flexBasis = 0,
                            gap = 4,
                            children = {
                                UI.Panel {
                                    flexDirection = "row",
                                    alignItems = "center",
                                    gap = 4,
                                    children = {
                                        UI.Label {
                                            text = candidate.name,
                                            fontSize = 16,
                                            fontWeight = "bold",
                                            fontColor = COLORS.text,
                                            maxLines = 1,
                                        },
                                        Chip(UI, COLORS, job and job.label or candidate.job, selected),
                                        Chip(UI, COLORS, Catalogs.StyleLabel(candidate.style), false),
                                    },
                                },
                                UI.Panel {
                                    flexDirection = "row",
                                    alignItems = "center",
                                    gap = 4,
                                    children = {
                                        StaffChip(UI, COLORS, string.format("编曲 %s", AttrGrade(candidate.attrs.arrange)), "attr"),
                                        StaffChip(UI, COLORS, string.format("旋律 %s", AttrGrade(candidate.attrs.melody)), "attr"),
                                        StaffChip(UI, COLORS, string.format("歌词 %s", AttrGrade(candidate.attrs.lyric)), "attr"),
                                    },
                                },
                            },
                        },
                        UI.Label {
                            text = "日薪 " .. FormatNumber(candidate.dailySalary),
                            fontSize = 11,
                            fontWeight = "bold",
                            fontColor = COLORS.mintText,
                            flexShrink = 0,
                            maxLines = 1,
                        },
                    },
                }
                table.insert(cards, card)
            end
            -- 候选人较多（默认 6 名）：列表放入固定高度滚动区，超高可滚动查看
            local scroll = EnableDragScroll(UI.ScrollView {
                height = 560,
                scrollY = true,
                scrollX = false,
                showScrollbar = false,
                gap = 8,
                children = cards,
            })
            recruitScroll = scroll
            if ui.staffRecruitScrollY then
                scroll.pendingRestoreY_ = ui.staffRecruitScrollY
            end
            table.insert(kids, scroll)
            return UI.Panel { gap = 8, children = kids }
        end,
        footer = function(close)
            -- 右上角叉已提供关闭入口，底部只保留确认按钮（保留引用，选中候选时启用）
            confirmBtn = UI.Button {
                text = "确认录用",
                variant = "primary",
                flexGrow = 1,
                height = 44,
                fontSize = 12,
                disabled = ui.staffRecruitIndex == nil,
                onClick = function()
                    local index = ui.staffRecruitIndex
                    if not index then return end
                    run("HireStaff", { channel = channelId, candidateIndex = index }, function(ok, message)
                        if ok then
                            if ctx.SetNotice then ctx.SetNotice(message or "录用成功") end
                            ui.staffRecruitIndex = nil
                            ui.staffRecruitPool = nil
                            if ctx.CloseModal then ctx.CloseModal() end
                            if ctx.Rebuild then ctx.Rebuild() end
                        else
                            if ctx.SetNotice then ctx.SetNotice(message or "招聘失败") end
                            -- 候选池已在服务端失效（如服务器会话重建）：清掉本地展示，让玩家重新开池
                            if message and string.find(message, "候选人已失效", 1, true) then
                                ui.staffRecruitPool = nil
                                ui.staffRecruitIndex = nil
                                ui.staffRecruitError = message
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            end
                        end
                    end)
                end,
            }
            return UI.Panel {
                flexDirection = "row",
                gap = 8,
                padding = { 8, 0 },
                children = { confirmBtn },
            }
        end,
    })

    requestPool()
end

--- 空状态占位：在页面内容区垂直+水平居中显示提示，三个分段共用同一视觉。
local function EmptyState(UI, COLORS, title, subtitle)
    local screenH = (UI.GetHeight and UI.GetHeight()) or 800
    local kids = {
        UI.Label {
            text = title,
            fontSize = 15,
            fontWeight = "bold",
            fontColor = COLORS.caption,
            textAlign = "center",
            whiteSpace = "normal",
        },
    }
    if subtitle and subtitle ~= "" then
        table.insert(kids, UI.Label {
            text = subtitle,
            fontSize = 12,
            fontColor = COLORS.caption,
            textAlign = "center",
            whiteSpace = "normal",
        })
    end
    return UI.Panel {
        flexGrow = 1,
        minHeight = math.max(260, math.floor(screenH * 0.40)),
        justifyContent = "center",
        alignItems = "center",
        gap = 8,
        padding = 24,
        children = kids,
    }
end

function M2Pages.BuildProduce(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    if ui.produceSeg == "inspire" then ui.produceSeg = "tags" end
    if ui.produceSeg ~= "team" and ui.produceSeg ~= "tags" and ui.produceSeg ~= "library" and ui.produceSeg ~= "albums" then
        ui.produceSeg = "library"
    end
    local cap = StudioCap(sim)
    local producing = CountProducing(sim)
    local staffCount = 0
    for _ in pairs(sim.state.staff) do staffCount = staffCount + 1 end

    local segs = {
        { id = "team", label = "团队" },
        { id = "tags", label = "词条" },
        { id = "library", label = "曲库" },
        { id = "albums", label = "专辑" },
    }
    local segRow = SegmentedTabs(UI, COLORS, segs, ui.produceSeg, function(sid)
        ui.produceSeg = sid
        if ctx.Rebuild then ctx.Rebuild() end
    end)

    local children = {
        UI.Panel {
            padding = 14,
            gap = 10,
            backgroundColor = COLORS.hero,
            borderColor = COLORS.line,
            borderWidth = 1,
            boxShadow = ctx.PANEL_SHADOW,
            children = {
                UI.Label { text = "制作歌曲与专辑", fontSize = 18, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
                UI.Label {
                    text = string.format("制作中 %d/%d   工位 %d/%d",
                        producing, cap.produceSlots or 1, staffCount, cap.staffSlots or 1),
                    fontSize = 10, fontColor = COLORS.heroSub, whiteSpace = "normal",
                },
                UI.Panel {
                    flexDirection = "row", gap = 8,
                    children = {
                        UI.Button {
                            text = "制作歌曲", variant = "primary",
                            height = 48, fontSize = 13, flexGrow = 1, borderWidth = 0, borderRadius = 14,
                            onClick = function() M2Pages.OpenProduceWizard(ctx) end,
                        },
                        UI.Button {
                            text = "制作专辑", variant = "primary",
                            height = 48, fontSize = 13, flexGrow = 1, borderWidth = 0, borderRadius = 14,
                            onClick = function() OpenAlbumWizard(ctx) end,
                        },
                    },
                },
            },
        },
    }

    local queue = ProducingList(sim)
    if #queue > 0 then
        local song = queue[1]
        local left = math.max(0, (song.produceEndsAt or sim.state.now) - sim.state.now)
        local tierInfo = Catalogs.PRODUCTION_TIERS[song.tier or 2]
        local total = (tierInfo and tierInfo.hours or 3) * Time.HOUR
        -- 进度 = 已消耗(含累计加速量) / 原始计划总时长
        local progress = Shared.TaskProgress(song.produceStartedAt, song.produceTotalSeconds or total,
            song.produceAcceleratedSeconds, sim.state.now)
        table.insert(children, UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 8,
            children = {
                UI.Label { text = song.title, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, width = 86, maxLines = 1 },
                RatioBar(UI, COLORS, progress, {
                    flexGrow = 1,
                    height = 10,
                    fillColor = COLORS.teal,
                    trackColor = { 210, 236, 230, 255 },
                }),
                UI.Label { id = "produce_remain", text = Time.FormatDuration(left), fontSize = 11, fontColor = COLORS.mintText },
                UI.Button {
                    text = "加速", variant = "secondary",
                    width = 52, height = 32, fontSize = 11, borderWidth = 1, borderColor = COLORS.line,
                    backgroundColor = COLORS.surface, textColor = COLORS.text,
                    onClick = function()
                        if M2Pages.OpenSpeedUp then M2Pages.OpenSpeedUp(ctx, "song_produce", song.id) end
                    end,
                },
                UI.Button {
                    text = "查看", variant = "primary",
                    width = 56, height = 32, fontSize = 11, borderWidth = 0, borderRadius = 10,
                    onClick = function() M2Pages.OpenProduceQueue(ctx) end,
                },
            },
        })
    end

    table.insert(children, segRow)

    if ui.produceSeg == "team" then
        -- 招聘按钮用双行 Label 结构（UI.Button 的 nvgText 不支持 \n 换行，会把换行符渲染成方块）
        local function RecruitButton(label, cost, onClick)
            return UI.Panel {
                flexGrow = 1, flexBasis = 0,
                height = 56,
                alignItems = "center", justifyContent = "center",
                gap = 3,
                borderRadius = 14,
                backgroundColor = COLORS.primary,
                onClick = onClick,
                children = {
                    UI.Label {
                        text = label,
                        fontSize = 13, fontWeight = "bold",
                        fontColor = COLORS.white,
                        maxLines = 1,
                    },
                    UI.Label {
                        text = "花费 " .. tostring(cost),
                        fontSize = 10,
                        fontColor = { 255, 255, 255, 225 },
                        maxLines = 1,
                    },
                },
            }
        end
        table.insert(children, UI.Panel {
            flexDirection = "row", gap = 8,
            children = {
                RecruitButton("普通招聘", 2000, function() M2Pages.OpenStaffRecruit(ctx, "normal") end),
                RecruitButton("高级招聘", 5000, function() M2Pages.OpenStaffRecruit(ctx, "advanced") end),
            },
        })
        local list = StaffList(sim)
        if #list == 0 then
            table.insert(children, EmptyState(UI, COLORS,
                "还没有制作员工",
                "点上方「招聘」按钮，组建你的制作班底。"))
        end
        for _, staff in ipairs(list) do
            staff.attrs = Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
            local job = Catalogs.STAFF_JOBS[staff.job]
            local sid = staff.id
            local rate = Schema.StaffInspirationPerHour(staff)
            local limit = Schema.StaffDailyTagLimit(staff)
            local cardKids = {
                UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    children = {
                        UI.Label {
                            text = staff.name,
                            fontSize = 16,
                            fontWeight = "bold",
                            fontColor = COLORS.text,
                            maxLines = 1,
                        },
                        UI.Label {
                            text = "  " .. (job and job.label or staff.job),
                            fontSize = 12,
                            fontColor = COLORS.caption,
                            maxLines = 1,
                        },
                        UI.Panel { flexGrow = 1 },
                        UI.Label {
                            text = string.format("词条产出%d/%d", staff.dailyTagUsed or 0, limit),
                            fontSize = 12,
                            fontColor = COLORS.caption,
                        },
                        UI.Label {
                            text = "  等级" .. tostring(staff.level or 1),
                            fontSize = 14,
                            fontWeight = "bold",
                            fontColor = COLORS.text,
                        },
                    },
                },
                UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            flexShrink = 1,
                            children = {
                                StaffChip(UI, COLORS, Catalogs.StyleLabel(staff.style), "style"),
                                StaffChip(UI, COLORS, string.format("编曲 %s", AttrGrade(staff.attrs.arrange)), "attr"),
                                StaffChip(UI, COLORS, string.format("旋律 %s", AttrGrade(staff.attrs.melody)), "attr"),
                                StaffChip(UI, COLORS, string.format("歌词 %s", AttrGrade(staff.attrs.lyric)), "attr"),
                            },
                        },
                        UI.Panel { flexGrow = 1, minWidth = 8 },
                        UI.Label {
                            text = string.format("+%.1f灵感/h", rate),
                            fontSize = 14,
                            fontWeight = "bold",
                            fontColor = COLORS.mintText,
                            maxLines = 1,
                        },
                    },
                },
            }
            -- 培训中：显示培训进度与加速入口
            local training = staff.trainEndsAt and sim.state.now < staff.trainEndsAt
            print("[TEAM] " .. tostring(staff.name) .. " training=" .. tostring(training)
                .. " endsAt=" .. tostring(staff.trainEndsAt) .. " now=" .. tostring(sim.state.now))
            if training then
                local trainDef = Catalogs.STAFF_TRAINING[staff.trainKind]
                local trainTotal = math.max(1, (trainDef and trainDef.hours or 2) * Time.HOUR)
                local remain = math.max(0, staff.trainEndsAt - sim.state.now)
                -- 进度按已耗时计算，时间异常时也保持 0~100% 稳定
                local elapsed = math.max(0, sim.state.now - (staff.trainStartedAt or (staff.trainEndsAt - trainTotal)))
                local trainProgress = math.max(0, math.min(1, elapsed / trainTotal))
                table.insert(cardKids, UI.Panel {
                    gap = 4,
                    children = {
                        -- 第一行：进度条 + 加速按钮
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 8,
                            children = {
                                -- 手绘进度条：轨道 + 深色填充（不依赖 ProgressBar 组件渲染）
                                UI.Panel {
                                    flexGrow = 1,
                                    height = 12,
                                    borderRadius = 6,
                                    borderWidth = 1,
                                    borderColor = COLORS.line,
                                    backgroundColor = { 232, 226, 255, 255 },
                                    overflow = "hidden",
                                    children = {
                                        UI.Panel {
                                            id = "staff_train_bar_" .. tostring(staff.id),
                                            width = string.format("%.1f%%", trainProgress * 100),
                                            height = "100%",
                                            backgroundColor = COLORS.lavenderText or { 67, 78, 133, 255 },
                                        },
                                    },
                                },
                                UI.Button {
                                    text = "加速", variant = "secondary",
                                    width = 48, height = 26, fontSize = 10,
                                    borderWidth = 1, borderColor = COLORS.line,
                                    backgroundColor = COLORS.surface, textColor = COLORS.text,
                                    flexShrink = 0,
                                    onClick = function()
                                        if M2Pages.OpenSpeedUp then M2Pages.OpenSpeedUp(ctx, "staff_train", sid) end
                                    end,
                                },
                            },
                        },
                        -- 第二行：剩余时间
                        UI.Label {
                            id = "staff_train_remain_" .. tostring(staff.id),
                            text = "培训中 · 剩余 " .. Time.FormatDuration(remain),
                            fontSize = 10,
                            fontColor = COLORS.caption,
                        },
                    },
                })
            end
            table.insert(children, UI.Panel {
                padding = { 12, 14 },
                gap = 8,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line,
                borderWidth = 1,
                borderRadius = 16,
                onClick = function() M2Pages.OpenStaffProfile(ctx, sid) end,
                children = cardKids,
            })
        end
    elseif ui.produceSeg == "tags" then
        local owned = sim.state.tags or {}
        local catalogByAxis = {
            genre = Catalogs.GENRE_TAGS,
            theme = Catalogs.THEME_TAGS,
            mood = Catalogs.MOOD_TAGS,
            texture = Catalogs.TEXTURE_TAGS,
        }
        for _, axisInfo in ipairs(TAG_AXIS_ORDER) do
            local axis = axisInfo.id
            local ownedMap = {}
            for _, item in ipairs(owned[axis] or {}) do
                ownedMap[item.id] = item
            end
            local chips = {}
            for _, def in ipairs(catalogByAxis[axis] or {}) do
                local item = ownedMap[def.id]
                local locked = item == nil
                local exhausted = (not locked) and axis ~= "mood" and (item.count or 0) <= 0
                local tipDef = def
                if locked then
                    if axis == "mood" then
                        local info = ctx.simulation and ctx.simulation.GetMoodUnlockInfo
                            and ctx.simulation:GetMoodUnlockInfo({ moodId = def.id }) or nil
                        tipDef = {
                            name = def.name,
                            tip = string.format("公司等级达到 Lv.%d 后，消耗资金 ¥%s 解锁。",
                                def.unlockLevel or 1, FormatNumber(def.unlockFee or 0)),
                        }
                        -- 等级已达标：tips 内直接提供解锁按钮
                        if info and info.levelOk and not info.unlocked then
                            tipDef.action = {
                                label = string.format("¥%s 解锁", FormatNumber(info.fee)),
                                disabled = not info.canAfford,
                                onClick = function()
                                    if not info.canAfford then
                                        if ctx.SetNotice then
                                            ctx.SetNotice(string.format("资金不足：解锁需 ¥%s", FormatNumber(info.fee)))
                                        end
                                        return
                                    end
                                    -- RunCommand 联机下异步返回，执行结果走 onCompleted 回调；
                                    -- 命令响应先于状态快照，等本地状态同步后再重建页面
                                    ctx.RunCommand("UnlockMood", { moodId = def.id }, function(ok, message)
                                        if ok then
                                            Shared.HideTagTip()
                                            Shared.AfterCondition(function()
                                                local bucket = sim.state and sim.state.tags and sim.state.tags.mood
                                                if type(bucket) ~= "table" then return false end
                                                for _, item in ipairs(bucket) do
                                                    if item.id == def.id then return true end
                                                end
                                                return false
                                            end, function()
                                                if ctx.Rebuild then ctx.Rebuild() end
                                            end, 2)
                                        else
                                            if ctx.SetNotice then ctx.SetNotice(message or "解锁失败") end
                                        end
                                    end)
                                end,
                            }
                        end
                    else
                        tipDef = { name = def.name, tip = "通过消耗灵感发现新词条" }
                    end
                elseif exhausted then
                    tipDef = {
                        name = def.name,
                        rarity = def.rarity,
                        tip = "该词条次数已用尽，消耗灵感可再次发现。",
                    }
                end
                table.insert(chips, TagChip(UI, COLORS, {
                    id = def.id,
                    name = locked and "未解锁" or def.name,
                    count = (not locked and axis ~= "mood") and item.count or nil,
                    rarity = def.rarity or (item and item.rarity) or nil,
                    tip = def.tip,
                }, {
                    locked = locked,
                    exhausted = exhausted,
                    onClick = function(widget)
                        local l = widget and widget:GetAbsoluteLayoutForHitTest()
                        Shared.ShowTagTip(tipDef, l or nil)
                    end,
                }))
            end
            table.insert(children, TagAxisCard(UI, COLORS, axisInfo.title, chips))
        end
    elseif ui.produceSeg == "albums" then
        local albums = sim.GetAlbums and sim:GetAlbums() or {}
        local visible = {}
        for _, album in ipairs(albums) do
            if album.state ~= "scrapped" then
                table.insert(visible, album)
            end
        end
        if #visible == 0 then
            table.insert(children, EmptyState(UI, COLORS,
                "还没有专辑",
                "先选组合、把歌曲组进一张盘，封面会在这里收藏。"))
        end
        for _, album in ipairs(visible) do
            local aid = album.id
            local group = album.groupId and sim.state.groups[album.groupId]
            local typeDef = Catalogs.ReleaseType(album.type)
            local tracks = AlbumTrackList(sim, album)
            local assemble = AlbumAssembleProgress(sim, album)
            local infoKids = {
                UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 8,
                    children = {
                        UI.Label {
                            text = album.title or "未命名专辑",
                            flexGrow = 1,
                            flexShrink = 1,
                            fontSize = 16,
                            fontWeight = "bold",
                            fontColor = COLORS.text,
                            maxLines = 1,
                        },
                        AlbumStatusBadge(UI, COLORS, album),
                    },
                },
                UI.Panel {
                    flexDirection = "row",
                    flexWrap = "wrap",
                    alignItems = "center",
                    gap = 6,
                    children = {
                        Chip(UI, COLORS, AlbumTypeShort(typeDef, album.type), false),
                        Chip(UI, COLORS, group and group.name or "组合已解散", false),
                        Chip(UI, COLORS, tostring(#tracks) .. " 首", false),
                    },
                },
                UI.Label {
                    text = "主打  " .. AlbumTitleSongName(sim, album),
                    fontSize = 12,
                    fontWeight = "bold",
                    fontColor = COLORS.text,
                    maxLines = 1,
                },
            }
            if assemble then
                table.insert(infoKids, UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 8,
                    children = {
                        RatioBar(UI, COLORS, assemble.progress, {
                            flexGrow = 1,
                            height = 10,
                            fillColor = COLORS.lavender,
                            trackColor = { 232, 226, 255, 255 },
                        }),
                        UI.Label {
                            text = assemble.text,
                            fontSize = 11,
                            fontWeight = "bold",
                            fontColor = COLORS.lavenderText,
                            flexShrink = 0,
                        },
                        -- 加速按钮：打开加速弹窗选择加速券
                        UI.Button {
                            text = "加速",
                            variant = "secondary",
                            width = 52, height = 28, fontSize = 11,
                            borderWidth = 1, borderColor = COLORS.line,
                            backgroundColor = COLORS.surface, textColor = COLORS.text,
                            flexShrink = 0,
                            onClick = function()
                                if M2Pages.OpenSpeedUp then M2Pages.OpenSpeedUp(ctx, "album_assemble", album.id) end
                            end,
                        },
                    },
                })
            else
                table.insert(infoKids, UI.Label {
                    text = album.state == "released" and "已公开" or "点开查看",
                    fontSize = 11,
                    fontColor = COLORS.caption,
                    maxLines = 1,
                })
            end
            table.insert(children, UI.Panel {
                padding = 12,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line,
                borderWidth = 1,
                borderRadius = 18,
                boxShadow = ctx.PANEL_SHADOW,
                onClick = function() M2Pages.OpenAlbumDetail(ctx, aid) end,
                children = {
                    UI.Panel {
                        gap = 6,
                        children = infoKids,
                    },
                },
            })
        end
    else
        local stateRank = {
            producing = 1,
            demo_ready = 2,
            recording = 3,
            library_idle = 4,
            locked_in_album = 5,
            locked_in_release = 6,
        }
        local list = {}
        for _, song in pairs(sim.state.songs) do
            table.insert(list, song)
        end
        table.sort(list, function(a, b)
            local ra = stateRank[a.state] or 9
            local rb = stateRank[b.state] or 9
            if ra ~= rb then return ra < rb end
            return (a.title or "") < (b.title or "")
        end)
        if #list == 0 then
            table.insert(children, EmptyState(UI, COLORS,
                "曲库还是空的",
                "点上方「制作歌曲」，写出第一首歌。"))
        end
        for _, song in ipairs(list) do
            local sid = song.id
            local groupName = SongOwnerGroupName(sim, song)
            local title = song.title or "未命名"
            if groupName and groupName ~= "" then
                title = string.format("%s (%s)", title, groupName)
            end
            local cardKids = {
                UI.Panel {
                    padding = 12,
                    gap = 8,
                    onClick = function() M2Pages.OpenSongDetail(ctx, sid) end,
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            children = {
                                UI.Label {
                                    text = title,
                                    flexGrow = 1,
                                    flexShrink = 1,
                                    fontSize = 15,
                                    fontWeight = "bold",
                                    fontColor = COLORS.text,
                                    maxLines = 1,
                                },
                                UI.Label {
                                    text = SongStateLabel(sim, song),
                                    fontSize = 11,
                                    fontColor = COLORS.caption,
                                    maxLines = 1,
                                },
                                UI.Label {
                                    text = "  " .. (song.grade or "?"),
                                    fontSize = 22,
                                    fontWeight = "bold",
                                    fontColor = COLORS.caption,
                                },
                            },
                        },
                        TagChipRow(UI, SongLibraryTagChips(UI, COLORS, song)),
                    },
                },
            }
            -- 录音入库不在曲库卡片提供：按流程在制作专辑并把歌曲绑定到组合后，去制作室录音棚执行
            table.insert(children, UI.Panel {
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line,
                borderWidth = 1,
                borderRadius = 16,
                children = cardKids,
            })
        end
    end
    return children
end

end
