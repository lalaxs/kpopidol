return function(M2Pages, deps)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local ProduceWizard = require("IdolCompany.UI.ProduceWizard")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local UILib = require("urhox-libs/UI")
local ui = Shared.ui

-- 由 ProducePage 注入的共享组件
local Chip = Shared.Chip
local TagChip = Shared.TagChip
local TagChipRow = Shared.TagChipRow
local ReleaseStatusChip = Shared.ReleaseStatusChip
local FormatNumber = Shared.FormatNumber
local FormLabel = Shared.FormLabel
local PrepAvg = Shared.PrepAvg
local UI_Footer = Shared.UI_Footer
local AttrBar = deps.AttrBar
local RatioBar = deps.RatioBar
local SongOwnerGroupName = deps.SongOwnerGroupName
local SongStateLabel = deps.SongStateLabel
local SongLibraryTagChips = deps.SongLibraryTagChips
local SongPerformancePercents = deps.SongPerformancePercents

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
    local total = math.max(1, album.assembleTotalSeconds or ((album.makeHours or 2) * Time.HOUR))
    -- startedAt 缺失时按 endsAt - 总时长反推，避免 TaskProgress 把进度顶满
    local startedAt = album.assembleStartedAt or (album.assembleEndsAt - total)
    return {
        remain = remain,
        -- 进度 = 已消耗(含累计加速量) / 原始计划总时长
        progress = Shared.TaskProgress(startedAt, total,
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
    local maxH = tonumber(opts.maxHeight) or AlbumModalBodyMaxHeight(opts.hasFooter ~= false)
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
                    "档位花费",
                    FormatNumber(Catalogs.AlbumTierFee(ui.albumTier, ui.albumType)),
                    Time.FormatHours((typeDef and typeDef.makeHours or 0) + (Catalogs.AlbumTier(ui.albumTier).hours or 0)),
                    COLORS.chip
                ),
            },
        })
        -- 制作档位：标准 / 精良 / 豪华（紧凑三选一，不展开明细）
        table.insert(kids, UI.Label { text = "制作档位", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text })
        table.insert(kids, UI.Panel {
            flexDirection = "row", gap = 8,
            children = {
                UI.Button {
                    text = "标准",
                    variant = ui.albumTier == "standard" and "primary" or "secondary",
                    flexGrow = 1, height = 40, fontSize = 13,
                    onClick = function()
                        ui.albumTier = "standard"
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                },
                UI.Button {
                    text = "精良",
                    variant = ui.albumTier == "deluxe" and "primary" or "secondary",
                    flexGrow = 1, height = 40, fontSize = 13,
                    onClick = function()
                        ui.albumTier = "deluxe"
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                },
                UI.Button {
                    text = "豪华",
                    variant = ui.albumTier == "premium" and "primary" or "secondary",
                    flexGrow = 1, height = 40, fontSize = 13,
                    onClick = function()
                        ui.albumTier = "premium"
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                },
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

    -- 弹窗整体高度约 60% 屏高（fullscreen 上限 90% × 2/3 = 60%）：
    -- body 固定高（min=max），内容多时在滚动区内部滚动，弹窗高度保持稳定不随内容变高。
    local bodyH = math.max(280, math.floor(AlbumModalMaxHeight() * 2 / 3) - 148)
    return AlbumScrollBody(kids, { hasFooter = true, gap = 8, minHeight = bodyH, maxHeight = bodyH })
end

local function AlbumWizardModalSize()
    -- 竖屏锁定，用 fullscreen 预设（宽 90% 屏宽、高上限 90% 屏高）。
    -- 不能用 md：md 预设的 maxHeight 会把弹窗高度钳死在矮高度，
    -- body 的 minHeight/modalMaxHeight 都绕不过；WelfareModal 已验证 fullscreen 可行。
    return "fullscreen"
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
        -- 不用 modalFit="portrait"：该模式会把尺寸表覆盖为自定义表，
        -- SIZE_PRESETS 查询落到 md 预设（maxHeight=600），弹窗高度被截断。
        -- 用 fullscreen 预设（高上限 90% 屏高）+ body minHeight 撑满（参照 WelfareModal）。
        modalMaxHeight = AlbumModalMaxHeight(),
        contentPadding = { 16, 16, 16, 16 },
        contentGap = 10,
        body = function() return M2Pages.BuildAlbumWizardBody(ctx) end,
        footer = function(close)
            local UI, COLORS = ctx.UI, ctx.COLORS
            local submitting = false
            local leftText = ui.albumStep == 1 and "取消" or "上一步"
            local rightText = ui.albumStep == 3 and "完成组盘" or "下一步"
            -- 制作花费汇总：组盘费 + 档位费，展示在完成按钮上方
            local costRow = nil
            if ui.albumStep == 3 then
                local typeDef = Catalogs.ReleaseType(ui.albumType)
                local tierDef = Catalogs.AlbumTier(ui.albumTier)
                local totalFee = Catalogs.AlbumTierFee(ui.albumTier, ui.albumType)
                local totalHours = ((typeDef and typeDef.makeHours) or 0) + (tierDef.hours or 0)
                costRow = UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    gap = 8,
                    padding = { 8, 12 },
                    backgroundColor = COLORS.disabled,
                    borderRadius = 10,
                    children = {
                        UI.Label {
                            text = "制作花费",
                            fontSize = 11, fontWeight = "bold", fontColor = COLORS.caption,
                        },
                        UI.Label {
                            text = string.format("%s · %s · %s", FormatNumber(totalFee), tierDef.label, Time.FormatHours(totalHours)),
                            fontSize = 12, fontWeight = "bold", fontColor = COLORS.hero, maxLines = 1,
                        },
                    },
                }
            end
            local buttons = {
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
                        if submitting then return end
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
                            -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                            submitting = Shared.SubmitCommand(ctx, "CreateAlbum", {
                                groupId = ui.albumGroupId,
                                type = ui.albumType,
                                tier = ui.albumTier,
                                title = ui.albumTitle,
                                titleSongId = ui.albumTitleSongId,
                                bsideSongIds = ui.albumBsides,
                            }, function(success)
                                submitting = false
                                if success then
                                    close()
                                    ui.produceSeg = "albums"
                                    ui.selectedGroupId = ui.albumGroupId
                                    if ctx.Rebuild then ctx.Rebuild() end
                                end
                            end)
                            return
                        end
                        if ctx.SuppressModalDismiss then ctx.SuppressModalDismiss() end
                        close()
                        M2Pages.OpenAlbumWizard(ctx, ui.albumGroupId, true)
                    end,
                },
            }
            if ui.albumStep == 3 then
                return UI.Panel {
                    gap = 6,
                    children = {
                        costRow,
                        UI_Footer(ctx, buttons),
                    },
                }
            end
            return UI_Footer(ctx, buttons)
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
            local submitting = false
            local album = sim.state.albums[albumId]
            local canScrap = album and sim.CanScrapAlbum and select(1, sim:CanScrapAlbum(album))
            if canScrap and not ctx.hideAlbumScrap then
                return UI_Footer(ctx, {
                    {
                        text = "拆盘",
                        variant = "secondary",
                        onClick = function()
                            if submitting then return end
                            if M2Pages.Confirm then
                                M2Pages.Confirm(ctx, "拆盘", "曲目会回到空闲曲库，专辑从库存移除。", "确认拆盘", function()
                                    -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                                    submitting = Shared.SubmitCommand(ctx, "ScrapAlbum", { albumId = albumId }, function(success)
                                        submitting = false
                                        if success then
                                            close()
                                            if ctx.Rebuild then ctx.Rebuild() end
                                        end
                                    end)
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


-- 导出专辑组件（供 ProducePage 的 BuildProduce 使用）
M2Pages.ProducePageAlbum = {
    OpenAlbumWizard = OpenAlbumWizard,
    AlbumTrackList = AlbumTrackList,
    AlbumAssembleProgress = AlbumAssembleProgress,
    AlbumStatusBadge = AlbumStatusBadge,
    AlbumTypeShort = AlbumTypeShort,
    AlbumTitleSongName = AlbumTitleSongName,
}
end
