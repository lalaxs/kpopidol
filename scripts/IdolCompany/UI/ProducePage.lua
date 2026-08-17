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
local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local SegmentedTabs = Shared.SegmentedTabs
local UI_Footer = Shared.UI_Footer
local TagChip = Shared.TagChip
local TagChipRow = Shared.TagChipRow

local function FirstAvailableTagId(tags, axis)
    local bucket = tags and tags[axis]
    if type(bucket) ~= "table" then return nil end
    for _, item in ipairs(bucket) do
        if axis == "mood" or (item.count or 0) > 0 then
            return item.id
        end
    end
    return nil
end

local function StaffByJob(sim, job)
    local list = {}
    for _, staff in pairs(sim.state.staff) do
        if staff.job == job then table.insert(list, staff) end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function StudioCap(sim)
    return Schema.GetStudioCapacity(sim.state)
end

local function CountProducing(sim)
    local n = 0
    for _, song in pairs(sim.state.songs) do
        if song.state == "producing" then n = n + 1 end
    end
    return n
end

local function ProducingList(sim)
    local list = {}
    for _, song in pairs(sim.state.songs) do
        if song.state == "producing" then table.insert(list, song) end
    end
    table.sort(list, function(a, b)
        return (a.produceEndsAt or 0) < (b.produceEndsAt or 0)
    end)
    return list
end

local function StaffList(sim)
    local list = {}
    for _, staff in pairs(sim.state.staff) do table.insert(list, staff) end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function AttrGrade(value)
    return Schema.StatGrade(value)
end

local function StaffStatusLabel(staff, now)
    local status = Schema.StaffStatus(staff, now)
    if status == "producing" then return "制作中" end
    if status == "training" then return "培训中" end
    return "空闲"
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
    local release = song and song.ownerReleaseId and sim.state.releases[song.ownerReleaseId]
    if not release then return nil end
    local group = release.groupId and sim.state.groups[release.groupId]
    return group and group.name or nil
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

local function StaffModalShell(ctx, extra)
    extra = extra or {}
    extra.modalSize = extra.modalSize or "fullscreen"
    extra.contentPadding = extra.contentPadding or { 12, 16, 20, 16 }
    extra.contentGap = extra.contentGap or 10
    extra.footerPadding = extra.footerPadding or { 0, 16, 16, 16 }
    extra.headerHeight = extra.headerHeight or 48
    extra.titleTextColor = extra.titleTextColor or ctx.COLORS.text
    extra.closeIconColor = extra.closeIconColor or ctx.COLORS.text
    extra.headerBorderWidth = extra.headerBorderWidth or 0
    extra.contentBgColor = extra.contentBgColor or ctx.COLORS.surface
    extra.footerBorderWidth = extra.footerBorderWidth or 0
    extra.footer = extra.footer or function() return nil end
    return extra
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

local function OpenReleaseFromProduce(ctx)
    local sim = ctx.simulation
    local groups = sim:GetGroups()
    if #groups == 0 then
        ctx.SetNotice("请先在组合页组建组合，再制作专辑")
        if ctx.SelectPage then ctx.SelectPage("groups") end
        return
    end
    local idle = sim:GetIdleSongs()
    if #idle == 0 then
        ctx.SetNotice("没有空闲已录曲，无法制作专辑")
        ui.produceSeg = "library"
        if ctx.Rebuild then ctx.Rebuild() end
        return
    end
    local target = groups[1]
    for _, group in ipairs(groups) do
        if not sim:GetActiveRelease(group.id) then
            target = group
            break
        end
    end
    if sim:GetActiveRelease(target.id) then
        ctx.SetNotice(target.name .. " 已有进行中的发行计划")
        ui.selectedGroupId = target.id
        ui.groupsView = "detail"
        if ctx.SelectPage then ctx.SelectPage("groups") end
        return
    end
    ui.selectedGroupId = target.id
    ui.groupsView = "detail"
    if M2Pages.OpenReleaseWizard then
        M2Pages.OpenReleaseWizard(ctx, target.id)
    end
end

function M2Pages.OpenProduceQueue(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ctx.OpenModal({
        key = "produce_queue",
        title = "制作队列",
        body = function()
            local rows = {}
            local list = ProducingList(sim)
            if #list == 0 then
                table.insert(rows, UI.Label { text = "当前没有进行中的歌曲。", fontSize = 12, fontColor = COLORS.caption })
            end
            for _, song in ipairs(list) do
                local left = math.max(0, (song.produceEndsAt or sim.state.now) - sim.state.now)
                local hours = Catalogs.PRODUCTION_TIERS[song.tier or 2]
                local total = (hours and hours.hours or 3) * Time.HOUR
                local progress = 1
                if song.produceEndsAt and total > 0 then
                    progress = MathUtil.Clamp(1 - left / total, 0, 1)
                end
                table.insert(rows, UI.Panel {
                    padding = 10, gap = 6,
                    backgroundColor = COLORS.surface, borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                    children = {
                        UI.Panel {
                            flexDirection = "row", alignItems = "center", gap = 8,
                            children = {
                                UI.Label { text = song.title, flexGrow = 1, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                                UI.Label { text = Time.FormatDuration(left), fontSize = 11, fontColor = COLORS.mintText },
                            },
                        },
                        UI.ProgressBar {
                            value = progress, max = 1, height = 10,
                            variant = "primary", showLabel = false,
                            fillColor = COLORS.teal,
                            backgroundColor = COLORS.disabled,
                        },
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

function M2Pages.OpenStaffTrain(ctx, staffId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    ctx.OpenModal(StaffModalShell(ctx, {
        key = "staff_train",
        title = "培训",
        body = function()
            local staff = sim.state.staff[staffId]
            if not staff then
                return UI.Label { text = "员工不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            staff.attrs = Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
            local need = Schema.StaffExpToNext(staff.level or 1)
            local boost = Catalogs.StaffBoostExp(staff.level or 1)
            local busy = Schema.IsStaffBusy(staff, sim.state.now)
            local trainBtns = {}
            for _, kind in ipairs({ "melody", "lyric", "arrange" }) do
                local def = Catalogs.STAFF_TRAINING[kind]
                table.insert(trainBtns, ModalAction(UI, COLORS, def.label, {
                    inner = { string.format("%.0fh", def.hours) },
                    outer = { "花费" .. tostring(def.fee) },
                }, {
                    disabled = busy,
                    onClick = function()
                        if run("TrainStaff", { staffId = staffId, kind = kind }) then
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end
                    end,
                }))
            end
            return StaffModalBody(UI, COLORS, {
                UI.Label {
                    text = string.format("培训 | %s", staff.name),
                    fontSize = 20, fontWeight = "bold", fontColor = COLORS.text,
                },
                UI.Panel {
                    flexDirection = "row", alignItems = "center", gap = 10,
                    children = {
                        UI.Label { text = "等级" .. tostring(staff.level or 1), fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                        TrackBar(UI, COLORS, staff.exp or 0, need, { height = 16 }),
                        UI.Label {
                            text = string.format("%d/%d", MathUtil.Round(staff.exp or 0), need),
                            fontSize = 12, fontColor = COLORS.caption,
                        },
                    },
                },
                AttrBar(UI, COLORS, "编曲", staff.attrs.arrange),
                AttrBar(UI, COLORS, "旋律", staff.attrs.melody),
                AttrBar(UI, COLORS, "歌词", staff.attrs.lyric),
                ActionRow(UI, trainBtns),
                ActionRow(UI, {
                    ModalAction(UI, COLORS, "提升经验", {
                        inner = { "+" .. tostring(boost) },
                        outer = { "花费" .. Catalogs.STAFF_TRAINING.exp.fee },
                    }, {
                        disabled = busy,
                        onClick = function()
                            if run("TrainStaff", { staffId = staffId, kind = "exp" }) then
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            end
                        end,
                    }),
                    ModalAction(UI, COLORS, "改变风格", {
                        outer = { "花费" .. Catalogs.STAFF_TRAINING.restyle.fee },
                    }, {
                        disabled = busy,
                        onClick = function()
                            if run("TrainStaff", { staffId = staffId, kind = "restyle" }) then
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            end
                        end,
                    }),
                }),
            })
        end,
    }))
end

function M2Pages.OpenStaffProfile(ctx, staffId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    ctx.OpenModal(StaffModalShell(ctx, {
        key = "staff_profile",
        title = "制作人",
        body = function()
            local staff = sim.state.staff[staffId]
            if not staff then
                return UI.Label { text = "员工不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            staff.attrs = Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
            local job = Catalogs.STAFF_JOBS[staff.job]
            local need = Schema.StaffExpToNext(staff.level or 1)
            local rate = Schema.StaffInspirationPerHour(staff)
            local limit = Schema.StaffDailyTagLimit(staff)
            local fireFee = Schema.CalcFireFee(staff)
            local busy = Schema.IsStaffBusy(staff, sim.state.now)
            local function StatCard(title, value)
                return UI.Panel {
                    flexGrow = 1, padding = { 12, 10 }, gap = 4, borderRadius = 14,
                    backgroundColor = COLORS.disabled,
                    children = {
                        UI.Label { text = title, fontSize = 11, fontColor = COLORS.caption },
                        UI.Label { text = value, fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
                    },
                }
            end
            return StaffModalBody(UI, COLORS, {
                UI.Panel {
                    flexDirection = "row", alignItems = "center",
                    children = {
                        UI.Panel {
                            flexGrow = 1, gap = 2,
                            children = {
                                UI.Label { text = staff.name, fontSize = 22, fontWeight = "bold", fontColor = COLORS.text },
                                UI.Label { text = job and job.label or staff.job, fontSize = 13, fontColor = COLORS.caption },
                            },
                        },
                        UI.Label {
                            text = string.format("+%.1f灵感/h", rate),
                            fontSize = 16, fontWeight = "bold", fontColor = COLORS.mintText,
                        },
                    },
                },
                UI.Panel {
                    flexDirection = "row", alignItems = "center", gap = 10,
                    children = {
                        UI.Label { text = "等级" .. tostring(staff.level or 1), fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                        TrackBar(UI, COLORS, staff.exp or 0, need, { height = 16 }),
                        UI.Label {
                            text = string.format("%d/%d", MathUtil.Round(staff.exp or 0), need),
                            fontSize = 12, fontColor = COLORS.caption,
                        },
                    },
                },
                UI.Panel {
                    flexDirection = "row", gap = 8,
                    children = {
                        StatCard("灵感产出", string.format("+%.1f/h", rate)),
                        StatCard("日薪", FormatNumber(staff.dailySalary)),
                        StatCard("状态", StaffStatusLabel(staff, sim.state.now)),
                    },
                },
                UI.Panel {
                    padding = 12, borderRadius = 14, backgroundColor = COLORS.chip,
                    alignItems = "center",
                    children = {
                        UI.Label {
                            text = Catalogs.StyleLabel(staff.style) .. "风格加成",
                            fontSize = 14, fontWeight = "bold", fontColor = COLORS.primaryPressed, textAlign = "center",
                        },
                    },
                },
                AttrBar(UI, COLORS, "编曲", staff.attrs.arrange),
                AttrBar(UI, COLORS, "旋律", staff.attrs.melody),
                AttrBar(UI, COLORS, "歌词", staff.attrs.lyric),
                ActionRow(UI, {
                    ModalAction(UI, COLORS, "解雇", { outer = { "花费" .. FormatNumber(fireFee) } }, {
                        disabled = busy,
                        onClick = function()
                            if M2Pages.Confirm then
                                M2Pages.Confirm(ctx, "解雇 " .. staff.name,
                                    "将支付 7 日日薪补偿 " .. FormatNumber(fireFee),
                                    "确认解雇", function()
                                        if run("FireStaff", { staffId = staffId }) then
                                            if ctx.CloseModal then ctx.CloseModal() end
                                            if ctx.Rebuild then ctx.Rebuild() end
                                        end
                                    end)
                            elseif run("FireStaff", { staffId = staffId }) then
                                if ctx.CloseModal then ctx.CloseModal() end
                                if ctx.Rebuild then ctx.Rebuild() end
                            end
                        end,
                    }),
                    ModalAction(UI, COLORS, "培训", nil, {
                        onClick = function()
                            M2Pages.OpenStaffTrain(ctx, staffId)
                        end,
                    }),
                    ModalAction(UI, COLORS, "发现词条", {
                        inner = { string.format("-%d灵感", Catalogs.STAFF_TAG_COST or 5) },
                        outer = { string.format("今日%d/%d", staff.dailyTagUsed or 0, limit) },
                    }, {
                        disabled = busy or (staff.dailyTagUsed or 0) >= limit,
                        onClick = function()
                            if run("ProduceDailyTag", { staffId = staffId }) then
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            end
                        end,
                    }),
                }),
            })
        end,
    }))
end

function M2Pages.OpenProduceWizard(ctx)
    ProduceWizard.Open(ctx)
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
                },
            }
        end,
    })
end

function M2Pages.BuildProduce(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    if ui.produceSeg == "inspire" then ui.produceSeg = "tags" end
    local cap = StudioCap(sim)
    local producing = CountProducing(sim)
    local staffCount = 0
    for _ in pairs(sim.state.staff) do staffCount = staffCount + 1 end
    local growth = sim.GetCompanyGrowthSummary and sim:GetCompanyGrowthSummary() or {}

    local segs = {
        { id = "team", label = "团队" },
        { id = "tags", label = "词条" },
        { id = "library", label = "曲库" },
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
                            onClick = function() OpenReleaseFromProduce(ctx) end,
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
        local progress = total > 0 and MathUtil.Clamp(1 - left / total, 0, 1) or 0
        table.insert(children, UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 8,
            children = {
                UI.Label { text = song.title, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, width = 86, maxLines = 1 },
                UI.ProgressBar {
                    value = progress, max = 1, height = 12, flexGrow = 1,
                    variant = "primary", showLabel = false, fillColor = COLORS.teal,
                    backgroundColor = COLORS.disabled,
                },
                UI.Label { text = Time.FormatDuration(left), fontSize = 11, fontColor = COLORS.mintText },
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
        table.insert(children, UI.Panel {
            flexDirection = "row", gap = 8,
            children = {
                UI.Button {
                    text = "普通招聘\n花费2000", variant = "primary",
                    height = 56, fontSize = 12, flexGrow = 1, borderWidth = 0, borderRadius = 14,
                    onClick = function() run("HireStaff", { channel = "normal" }) end,
                },
                UI.Button {
                    text = "高级招聘\n花费5000", variant = "primary",
                    height = 56, fontSize = 12, flexGrow = 1, borderWidth = 0, borderRadius = 14,
                    onClick = function() run("HireStaff", { channel = "advanced" }) end,
                },
            },
        })
        if not growth.isMaxLevel then
            table.insert(children, UI.Button {
                text = string.format("升级工作室 Lv%d → Lv%d · %s",
                    cap.level or 1, (cap.level or 1) + 1, FormatNumber(growth.nextRequired or 0)),
                variant = "secondary", height = 40, fontSize = 11, borderWidth = 0, borderRadius = 12,
                onClick = function() run("UpgradeStudio", {}) end,
            })
        end
        local list = StaffList(sim)
        if #list == 0 then
            table.insert(children, UI.Label { text = "还没有制作员工，请先招聘。", fontSize = 11, fontColor = COLORS.caption })
        end
        for _, staff in ipairs(list) do
            staff.attrs = Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
            local job = Catalogs.STAFF_JOBS[staff.job]
            local sid = staff.id
            local rate = Schema.StaffInspirationPerHour(staff)
            local limit = Schema.StaffDailyTagLimit(staff)
            table.insert(children, UI.Panel {
                padding = { 12, 14 },
                gap = 8,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line,
                borderWidth = 1,
                borderRadius = 16,
                onClick = function() M2Pages.OpenStaffProfile(ctx, sid) end,
                children = {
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
                },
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
                if item and (axis == "mood" or (item.count or 0) > 0) then
                    table.insert(chips, TagChip(UI, COLORS, {
                        id = def.id,
                        name = def.name,
                        count = item.count,
                        rarity = def.rarity or item.rarity,
                    }))
                end
            end
            table.insert(children, TagAxisCard(UI, COLORS, axisInfo.title, chips))
        end
    else
        local stateRank = {
            producing = 1,
            demo_ready = 2,
            recording = 3,
            library_idle = 4,
            locked_in_release = 5,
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
            table.insert(children, UI.Label { text = "曲库还是空的，先去制作歌曲。", fontSize = 12, fontColor = COLORS.caption })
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
                                    text = song.grade or "?",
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
            if song.state == "demo_ready" then
                table.insert(cardKids, UI.Panel {
                    padding = { 0, 12, 12, 12 },
                    children = {
                        UI.Button {
                            text = "录音入库 · 1.5万 / 4h",
                            variant = "primary", height = 32, fontSize = 11, borderWidth = 0, borderRadius = 14,
                            onClick = function() run("StartRecording", { songId = sid }) end,
                        },
                    },
                })
            end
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
