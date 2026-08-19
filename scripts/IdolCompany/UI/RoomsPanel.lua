--[[
  RoomsPanel.lua — registers into M2Pages table
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local UILib = require("urhox-libs/UI")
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
local MemberNames = Shared.MemberNames
local ReleaseStatusChip = Shared.ReleaseStatusChip

function M2Pages.GetRoomTabs()
    return {
        { id = "office", label = "办公室" },
        { id = "practice", label = "练习室" },
        { id = "studio", label = "制作室" },
        { id = "classroom", label = "教学室" },
        { id = "lounge", label = "休息室" },
    }
end

function M2Pages.GetRoomActions(ctx, roomId)
    local sim = ctx.simulation
    local run = ctx.RunCommand
    if roomId == "office" then
        return {
            { text = "公司概况", hint = "资金粉口碑日薪", onClick = function()
                local f = sim:GetFinancialSummary()
                ctx.OpenModal({
                    key = "company_overview",
                    title = "公司概况",
                    subtitle = sim.state.name,
                    body = function()
                        return ctx.UI.Panel {
                            gap = 8,
                            children = {
                                ctx.UI.Label { text = "资金 " .. FormatNumber(f.cash), fontSize = 14, fontWeight = "bold", fontColor = ctx.COLORS.text },
                                ctx.UI.Label { text = "粉丝 " .. FormatNumber(f.fans) .. " · 口碑 " .. FormatNumber(f.reputation), fontSize = 12, fontColor = ctx.COLORS.mintText },
                                ctx.UI.Label { text = "灵感 " .. FormatNumber(f.inspiration) .. " · 日薪合计 " .. FormatNumber(f.dailyPayroll), fontSize = 12, fontColor = ctx.COLORS.caption, whiteSpace = "normal" },
                                ctx.UI.Label { text = sim:GetTimeText(), fontSize = 11, fontColor = ctx.COLORS.caption },
                            },
                        }
                    end,
                    footer = nil,
                })
            end },
            { text = "活动", hint = "打歌 / 综艺 / 电台", full = true, onClick = function()
                M2Pages.OpenActivityHub(ctx)
            end },
            { text = "打开组合页", hint = "主经营路径", onClick = function()
                if ctx.SelectPage then ctx.SelectPage("groups") end
            end },
        }
    elseif roomId == "practice" then
        local trainingRoomId = ui.selectedPracticeRoomId or "practice_1"
        return {
            { text = "安排成员", hint = "只放入房间", onClick = function()
                M2Pages.OpenRoomMemberPicker(ctx, trainingRoomId)
            end },
            { text = "设定目标", hint = "给房内成员", onClick = function()
                M2Pages.OpenRoomGoalPicker(ctx, trainingRoomId)
            end },
        }
    elseif roomId == "studio" then
        -- 制作室：按子页签分流（录音棚 / 摄影棚），成员占用共用同一个房间
        local subTab = ui.studioSubTab or "record"
        if subTab == "mv" then
            return {
                { text = "安排成员", hint = "放入制作室", onClick = function()
                    M2Pages.OpenRoomMemberPicker(ctx, "studio")
                end },
                { text = "拍摄 MV", hint = "主打曲必拍", onClick = function()
                    M2Pages.OpenStudioMvShooting(ctx)
                end },
            }
        end
        return {
            { text = "安排成员", hint = "放入制作室", onClick = function()
                M2Pages.OpenRoomMemberPicker(ctx, "studio")
            end },
            { text = "录音", hint = "录专辑曲目", onClick = function()
                M2Pages.OpenStudioRecording(ctx)
            end },
        }
    elseif roomId == "classroom" then
        return {
            { text = "安排成员", hint = "只放入房间", onClick = function()
                M2Pages.OpenRoomMemberPicker(ctx, "classroom")
            end },
            { text = "设定目标", hint = "给房内成员", onClick = function()
                M2Pages.OpenRoomGoalPicker(ctx, "classroom")
            end },
        }
    else -- lounge
        return {
            { text = "全体休息 2h", hint = "恢复状态", onClick = function()
                run("StartRest", { hours = 2 })
            end },
            { text = "谁在休息", hint = "状态一览", onClick = function()
                local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
                ctx.OpenModal({
                    key = "rest_list",
                    title = "谁在休息",
                    body = function()
                        local cards = {}
                        for _, idol in ipairs(sim:GetIdols()) do
                            local iid = idol.id
                            table.insert(cards, IdolWidgets.IdolCard(ctx, {
                                idol = idol,
                                sim = sim,
                                trailing = IdolWidgets.StatusLabel(idol),
                                onClick = function()
                                    if ctx.CloseModal then ctx.CloseModal() end
                                    M2Pages.OpenIdolProfile(ctx, iid)
                                end,
                            }))
                        end
                        if #cards == 0 then
                            return ctx.UI.Label { text = "暂无成员", fontSize = 12, fontColor = ctx.COLORS.caption }
                        end
                        return ctx.UI.ScrollView {
                            flexGrow = 1, scrollY = true, gap = 8,
                            children = { IdolWidgets.IdolCardGrid(ctx, cards, 3) },
                        }
                    end,
                    footer = nil,
                })
            end },
            { text = "回办公室", hint = "切换房间", onClick = function()
                if ctx.SelectRoom then ctx.SelectRoom("office") end
            end },
            { text = "去练习室", hint = "切换房间", onClick = function()
                if ctx.SelectRoom then ctx.SelectRoom("practice") end
            end },
        }
    end
end

local function AssignCapacity()
    return 6
end

local function ResolveAssignGroup(sim)
    if ui.assignGroupId and sim.state.groups[ui.assignGroupId] then
        return sim.state.groups[ui.assignGroupId]
    end
    return nil
end

local function IsAssignIdolSelected(id)
    for _, mid in ipairs(ui.assignIdolIds or {}) do
        if mid == id then return true end
    end
    return false
end

local function ToggleAssignIdol(id)
    if IsAssignIdolSelected(id) then
        local nextIds = {}
        for _, mid in ipairs(ui.assignIdolIds or {}) do
            if mid ~= id then table.insert(nextIds, mid) end
        end
        ui.assignIdolIds = nextIds
        return false
    end
    if #(ui.assignIdolIds or {}) >= AssignCapacity() then return nil end
    table.insert(ui.assignIdolIds, id)
    return true
end

local function ApplyAssignCardSelected(card, COLORS, selected)
    if not card then return end
    local selectedBg = COLORS.chipSelected or { 255, 150, 172, 255 }
    local selectedBorder = COLORS.primaryPressed or COLORS.primary
    card:SetBackgroundColor(selected and selectedBg or COLORS.surface)
    card:SetBorderColor(selected and selectedBorder or COLORS.line)
    card:SetBorderWidth(selected and 2 or 1)
end

local function GoalModalBodyHeight()
    local screenH = (UILib.GetHeight and UILib.GetHeight()) or 800
    if type(screenH) ~= "number" or screenH < 200 then
        screenH = 800
    end
    -- 去掉页头/页脚后占大部分屏幕，保证能滚到预估卡片
    return math.max(480, math.floor(screenH * 0.70))
end

local function EnableGoalDragScroll(scroll)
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

local function OptionChipRow(UI, COLORS, items, current, onPick)
    local btns = {}
    for _, item in ipairs(items) do
        local id, text = item.id, item.label
        local selected = current == id
        local btn = UI.Button {
            text = text,
            variant = selected and "primary" or "secondary",
            height = 40, fontSize = 13, flexGrow = 1, borderWidth = 0, borderRadius = 16,
            onClick = function()
                onPick(id)
            end,
        }
        table.insert(btns, { id = id, widget = btn })
    end
    local function apply(selectedId)
        for _, entry in ipairs(btns) do
            if entry.widget.props then
                entry.widget.props.variant = entry.id == selectedId and "primary" or "secondary"
            end
        end
    end
    local kids = {}
    for _, entry in ipairs(btns) do
        table.insert(kids, entry.widget)
    end
    local row = UI.Panel { flexDirection = "row", gap = 8, children = kids }
    row.ApplySelected = apply
    return row
end

local STAT_LABELS = {
    vocal = "唱功",
    dance = "舞蹈",
    stage = "台风",
    rap = "说唱",
    looks = "造型",
    eq = "情商",
    iq = "文化",
    creative = "创作",
}

local INTENSITY_HINTS = {
    easy = "收益低 · 耗体少",
    normal = "均衡提升",
    hard = "收益高 · 更耗体",
}

local function TargetHint(target, isClassroom)
    if not target then return "选择一项训练目标" end
    local stat = STAT_LABELS[target.stat] or target.label
    if target.kind == "prep" then
        return "推进专辑筹备，并小幅提升" .. stat
    end
    if isClassroom then
        return "提升" .. stat .. "，不推进专辑筹备"
    end
    return "提升" .. stat .. "，不推进专辑筹备"
end

local function OccupantMiniRow(ctx, occupants)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local chips = {}
    for index, idol in ipairs(occupants or {}) do
        if index > 4 then break end
        table.insert(chips, UI.Panel {
            padding = { 4, 0, 4, 0 },
            children = {
                UI.Label {
                    text = idol.name or "成员",
                    fontSize = 14,
                    fontWeight = "bold",
                    fontColor = COLORS.text,
                    maxLines = 1,
                },
            },
        })
        if index < math.min(4, #(occupants or {})) then
            table.insert(chips, UI.Label {
                text = "·",
                fontSize = 14,
                fontColor = COLORS.caption,
            })
        end
    end
    if #(occupants or {}) > 4 then
        table.insert(chips, UI.Label {
            text = " 等" .. tostring(#occupants) .. "人",
            fontSize = 12,
            fontColor = COLORS.caption,
        })
    end
    return UI.Panel {
        flexDirection = "row",
        flexWrap = "wrap",
        alignItems = "center",
        gap = 6,
        children = chips,
    }
end

local function FormatDelta(minV, maxV, digits)
    digits = digits or 1
    minV = tonumber(minV) or 0
    maxV = tonumber(maxV) or minV
    local fmt = "%." .. tostring(digits) .. "f"
    if math.abs(maxV - minV) < 0.05 then
        return string.format(fmt, minV)
    end
    return string.format(fmt .. "～" .. fmt, math.min(minV, maxV), math.max(minV, maxV))
end

local function BuildEstimateText(sim, roomId)
    local estimate = sim.EstimatePracticeSession and sim:EstimatePracticeSession({
        roomId = roomId,
        target = ui.assignTarget,
        intensity = ui.assignIntensity,
        hours = ui.assignHours,
    }) or nil
    if not estimate then
        return "练唱 · 标准 · 2 小时", "预估暂不可用", "体力 / 心情暂无变化"
    end
    local target = estimate.target
    local intensity = estimate.intensity
    local title = string.format("%s · %s · %d 小时",
        target and target.label or "未选目标",
        intensity and intensity.label or "标准",
        estimate.hours or 2)
    local stat = STAT_LABELS[target and target.stat] or "属性"
    local ups = { string.format("%s +%s", stat, FormatDelta(estimate.gainMin, estimate.gainMax)) }
    if estimate.prepMin then
        table.insert(ups, string.format("专辑筹备 +%s", FormatDelta(estimate.prepMin, estimate.prepMax)))
    end
    local downs = {
        string.format("体力 -%s", FormatDelta(estimate.staminaMin, estimate.staminaMax)),
        string.format("心情 -%s", FormatDelta(estimate.moodMin, estimate.moodMax)),
    }
    return title, table.concat(ups, "  ·  "), table.concat(downs, "  ·  ")
end

local function ResolvePrepRelease(sim, preparing)
    if not preparing or #preparing == 0 then return nil end
    if ui.assignReleaseId then
        for _, item in ipairs(preparing) do
            if item.release and item.release.id == ui.assignReleaseId then
                return item
            end
        end
    end
    return preparing[1]
end

local function PrepProgressValue(item, targetId)
    if not item or not item.release or not item.release.prep then return 0 end
    local key = "vocal"
    if targetId == "prep_dance" then key = "dance" end
    return MathUtil.Clamp(tonumber(item.release.prep[key]) or 0, 0, 100)
end

local function PrepProgressLabel(targetId)
    return targetId == "prep_dance" and "编舞筹备" or "声乐筹备"
end

local function BuildPrepProgressRow(UI, COLORS, item, targetId)
    local value = PrepProgressValue(item, targetId)
    local title = UI.Label {
        text = PrepProgressLabel(targetId),
        fontSize = 12,
        fontWeight = "bold",
        fontColor = COLORS.text,
        flexGrow = 1,
    }
    local percent = UI.Label {
        text = string.format("%.0f%%", value),
        fontSize = 12,
        fontWeight = "bold",
        fontColor = COLORS.primary,
    }
    local fill = UI.ProgressBar {
        value = value / 100,
        max = 1,
        height = 14,
        variant = "primary",
        showLabel = false,
        fillColor = COLORS.primary,
        backgroundColor = { 210, 196, 204, 255 },
        borderWidth = 0,
        borderRadius = 8,
    }
    local row = UI.Panel {
        gap = 6,
        children = {
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                children = { title, percent },
            },
            fill,
        },
    }
    function row:ApplyPrep(nextItem, nextTargetId)
        local nextValue = PrepProgressValue(nextItem, nextTargetId)
        if title.SetText then title:SetText(PrepProgressLabel(nextTargetId)) end
        if percent.SetText then percent:SetText(string.format("%.0f%%", nextValue)) end
        if fill.SetValue then
            fill:SetValue(nextValue / 100)
        elseif fill.props then
            fill.props.value = nextValue / 100
        end
    end
    return row
end

function M2Pages.GetRoomTrainingInfo(ctx, roomKey)
    local sim = ctx and ctx.simulation
    if not sim then return nil end
    local roomId = roomKey
    if roomKey == "practice" then
        roomId = ui.selectedPracticeRoomId or "practice_1"
    elseif roomKey == "classroom" then
        roomId = "classroom"
    end
    if not roomId then return nil end
    local schedule = sim.GetActiveRoomSchedule and sim:GetActiveRoomSchedule(roomId)
    if not schedule then return nil end
    local now = sim.state.now or 0
    local startedAt = tonumber(schedule.startedAt) or now
    local endsAt = tonumber(schedule.endsAt) or now
    local span = math.max(1, endsAt - startedAt)
    local remain = math.max(0, endsAt - now)
    local progress = MathUtil.Clamp((now - startedAt) / span, 0, 1)
    local target = Catalogs.PRACTICE_TARGETS[schedule.target]
    local intensity = Catalogs.INTENSITY[schedule.intensity]
    local names = {}
    for _, idolId in ipairs(schedule.idolIds or {}) do
        local idol = sim.state.idols[idolId]
        if idol then table.insert(names, idol.name) end
        if #names >= 3 then break end
    end
    local remainHours = remain / Time.HOUR
    local remainText
    if remainHours >= 1 then
        remainText = string.format("剩余 %.1f 小时", remainHours)
    else
        remainText = string.format("剩余 %d 分钟", math.max(1, math.ceil(remain / 60)))
    end
    local verb = schedule.lesson and "上课" or (schedule.prep and "专辑筹备" or "基础训练")
    local who = #names > 0 and table.concat(names, "、") or tostring(#(schedule.idolIds or {})) .. " 人"
    if #(schedule.idolIds or {}) > #names then
        who = who .. " 等"
    end
    local releaseTitle
    if schedule.releaseId and sim.state.releases[schedule.releaseId] then
        releaseTitle = sim.state.releases[schedule.releaseId].title
    end
    local detail
    if schedule.prep and releaseTitle then
        detail = string.format("%s · %s", releaseTitle, remainText)
    else
        detail = string.format("%s · %s", intensity and intensity.label or "标准", remainText)
    end
    return {
        schedule = schedule,
        progress = progress,
        title = string.format("%s · %s", verb, target and target.label or "进行中"),
        detail = detail,
        people = who,
        cancelText = schedule.lesson and "取消上课" or "取消训练",
    }
end

function M2Pages.BuildRoomProgress(ctx, roomKey)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local info = M2Pages.GetRoomTrainingInfo(ctx, roomKey)
    if not info then return nil end
    return UI.Panel {
        gap = 6,
        padding = { 2, 0, 2, 0 },
        children = {
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                children = {
                    UI.Panel {
                        flexGrow = 1,
                        flexBasis = 0,
                        gap = 2,
                        children = {
                            UI.Label {
                                text = info.title,
                                fontSize = 13,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                                maxLines = 1,
                            },
                            UI.Label {
                                text = info.people .. " · " .. info.detail,
                                fontSize = 10,
                                fontColor = COLORS.caption,
                                maxLines = 1,
                            },
                        },
                    },
                    UI.Button {
                        text = info.cancelText,
                        variant = "secondary",
                        width = 84,
                        height = 32,
                        fontSize = 11,
                        borderRadius = 16,
                        borderWidth = 0,
                        backgroundColor = COLORS.surfacePink,
                        onClick = function()
                            ctx.RunCommand("CancelSchedule", { scheduleId = info.schedule.id })
                            if ctx.Rebuild then ctx.Rebuild() end
                        end,
                    },
                },
            },
            UI.Panel {
                height = 18,
                padding = 2,
                borderRadius = 10,
                backgroundColor = { 255, 232, 236, 255 },
                borderWidth = 0,
                children = {
                    UI.ProgressBar {
                        value = info.progress,
                        max = 1,
                        height = 14,
                        variant = "primary",
                        showLabel = false,
                        fillColor = COLORS.primary,
                        borderWidth = 0,
                        borderRadius = 7,
                    },
                },
            },
        },
    }
end

function M2Pages.OpenHireTeacher(ctx)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local run = ctx.RunCommand
    ctx.OpenModal({
        key = "hire_teacher",
        title = "雇佣老师",
        subtitle = "老师可分配到练习室，匹配科目时有加成。",
        body = function()
            local kids = {}
            for _, subject in ipairs({ "vocal", "dance", "stage", "rap" }) do
                local def = Catalogs.TEACHERS[subject]
                if def then
                    local sid = subject
                    table.insert(kids, UI.Button {
                        text = string.format("%s · 签约 %s / 日薪 %s",
                            def.label, FormatNumber(def.signingFee), FormatNumber(def.dailySalary)),
                        variant = "secondary",
                        height = 44,
                        fontSize = 12,
                        onClick = function()
                            run("HireTeacher", { subject = sid })
                            if ctx.CloseModal then ctx.CloseModal() end
                        end,
                    })
                end
            end
            return UI.Panel { gap = 8, children = kids }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "关闭", variant = "secondary", onClick = close },
            })
        end,
    })
end

local function OccupantNames(sim, roomId)
    local names = {}
    local occupants = sim.GetRoomOccupants and sim:GetRoomOccupants(roomId) or {}
    for _, idol in ipairs(occupants) do
        table.insert(names, idol.name)
        if #names >= 4 then break end
    end
    if #occupants > #names then
        return table.concat(names, "、") .. " 等 " .. tostring(#occupants) .. " 人"
    end
    if #names == 0 then return "房间空着" end
    return table.concat(names, "、")
end

function M2Pages.OpenRoomMemberPicker(ctx, roomId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
    local run = ctx.RunCommand
    roomId = roomId or ui.selectedPracticeRoomId or "practice_1"
    local isClassroom = roomId == "classroom"
    local isStudio = roomId == "studio"
    Shared.ResetAssignWizard({
        mode = isStudio and "group" or (ui.assignMode or "member"),
        roomId = roomId,
        groupId = ui.selectedGroupId,
        defaultTarget = isClassroom and "iq" or "vocal",
        focus = "people",
    })
    ui.assignIdolIds = sim.GetRoomOccupantIds and sim:GetRoomOccupantIds(roomId) or {}
    ui.assignError = nil

    local function ModeTabs()
        return Shared.SegmentedTabs(UI, COLORS, {
            { id = "member", label = "成员" },
            { id = "group", label = "组合" },
        }, ui.assignMode or "member", function(id)
            if ui.assignMode == id then return end
            ui.assignMode = id
            if id == "group" then
                ui.assignIdolIds = {}
            else
                ui.assignGroupId = nil
            end
            if ctx.RefreshModal then ctx.RefreshModal() end
        end)
    end

    ctx.OpenModal({
        key = "room_members",
        title = isStudio and "安排制作成员" or (isClassroom and "安排上课成员" or "安排练习成员"),
        subtitle = (not isStudio) and "只把人选进房间，不会开始训练。" or nil,
        modalSize = "fullscreen",
        body = function()
            local kids = {}
            if ui.assignError then
                table.insert(kids, UI.Label {
                    text = ui.assignError,
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.coral, whiteSpace = "normal",
                })
            end
            -- 制作室：不展示解说文本与当前房间行，仅保留组合选择/空状态
            if not isStudio then
                table.insert(kids, UI.Label {
                    text = "当前房间：" .. OccupantNames(sim, roomId),
                    fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                })
                table.insert(kids, ModeTabs())
            end
            if ui.assignMode == "group" then
                local groups = sim:GetGroups()
                if #groups == 0 then
                    table.insert(kids, UI.Label {
                        text = isStudio and "暂无符合条件的组合" or "请先建团。",
                        fontSize = 12, fontColor = COLORS.coral,
                    })
                else
                    if not isStudio then
                        table.insert(kids, UI.Label { text = "选择整团进入房间", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
                    end
                    local rows = {}
                    for _, group in ipairs(groups) do
                        local gid = group.id
                        table.insert(rows, IdolWidgets.GroupCard(ctx, {
                            group = group,
                            sim = sim,
                            selected = (ui.assignGroupId or "") == gid,
                            onClick = function()
                                ui.assignGroupId = gid
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            end,
                        }))
                    end
                    table.insert(kids, UI.Panel { gap = 8, children = rows })
                end
            else
                table.insert(kids, UI.Label {
                    id = "assign_member_hint",
                    text = string.format("选择成员（最多 %d 人）· 已选 %d 人", AssignCapacity(), #(ui.assignIdolIds or {})),
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.text,
                })
                local cards = {}
                ui.assignMemberCards = {}
                for _, idol in ipairs(sim:GetIdols()) do
                    local selected = IsAssignIdolSelected(idol.id)
                    local idolId = idol.id
                    local card = IdolWidgets.IdolCard(ctx, {
                        id = "assign_member_" .. tostring(idolId),
                        idol = idol,
                        sim = sim,
                        selected = selected,
                        trailing = IdolWidgets.StatusLabel(idol, sim),
                        onClick = function()
                            local nowSelected = ToggleAssignIdol(idolId)
                            if nowSelected == nil then
                                ctx.SetNotice("该房间最多 " .. tostring(AssignCapacity()) .. " 人")
                                return
                            end
                            ApplyAssignCardSelected(ui.assignMemberCards[idolId], COLORS, nowSelected)
                            local modal = ctx.GetActiveModal and ctx.GetActiveModal()
                            local hint = modal and modal.FindById and modal:FindById("assign_member_hint")
                            if hint and hint.SetText then
                                hint:SetText(string.format("选择成员（最多 %d 人）· 已选 %d 人", AssignCapacity(), #(ui.assignIdolIds or {})))
                            end
                        end,
                    })
                    ui.assignMemberCards[idolId] = card
                    table.insert(cards, card)
                end
                if #cards == 0 then
                    table.insert(kids, UI.Label { text = "没有可安排成员", fontSize = 12, fontColor = COLORS.coral })
                else
                    table.insert(kids, IdolWidgets.IdolCardGrid(ctx, cards, 3))
                end
            end
            table.insert(kids, UI.Panel { height = 28, flexShrink = 0 })
            -- 制作室组合列表内容稀疏时弹窗过矮，给一个默认最小高度
            local minBodyHeight = 0
            if isStudio then
                local screenH = (UI.GetHeight and UI.GetHeight()) or 600
                minBodyHeight = math.floor(screenH * 0.55)
            end
            return UI.Panel {
                flexGrow = 1,
                flexBasis = 0,
                minHeight = minBodyHeight,
                children = {
                    UI.ScrollView {
                        flexGrow = 1,
                        flexBasis = 0,
                        minHeight = 0,
                        scrollY = true,
                        gap = 10,
                        padding = { 0, 0, 8, 0 },
                        children = kids,
                    },
                },
            }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "确认放入",
                    variant = "primary",
                    onClick = function()
                        local payload = { roomId = roomId }
                        if ui.assignMode == "group" then
                            local group = ResolveAssignGroup(sim)
                            if not group then
                                ctx.SetNotice("请先选择组合")
                                return
                            end
                            if #(group.memberIds or {}) == 0 then
                                ctx.SetNotice("该组合没有成员")
                                return
                            end
                            payload.groupId = group.id
                        else
                            payload.idolIds = ui.assignIdolIds or {}
                        end
                        local ok, message = run("PlaceMembersInRoom", payload)
                        if ok ~= false then
                            close()
                            if ctx.Rebuild then ctx.Rebuild() end
                        else
                            -- 失败原因在弹窗内展示，避免被全屏遮罩盖住看不见
                            ui.assignError = message or "安排失败"
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end
                    end,
                },
            })
        end,
    })
end

function M2Pages.OpenRoomGoalPicker(ctx, roomId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    roomId = roomId or ui.selectedPracticeRoomId or "practice_1"
    local isClassroom = roomId == "classroom"
    local occupants = sim.GetRoomOccupants and sim:GetRoomOccupants(roomId) or {}
    if #occupants == 0 then
        ctx.SetNotice("请先安排成员进入房间")
        return
    end
    if sim.GetActiveRoomSchedule and sim:GetActiveRoomSchedule(roomId) then
        ctx.SetNotice("该房间正在训练，请结束后再设定")
        return
    end

    ui.assignRoomId = roomId
    ui.assignTarget = ui.assignTarget or (isClassroom and "iq" or "vocal")
    ui.assignIntensity = ui.assignIntensity or "normal"
    ui.assignHours = ui.assignHours or 2
    if isClassroom and (not Catalogs.PRACTICE_TARGETS[ui.assignTarget] or Catalogs.PRACTICE_TARGETS[ui.assignTarget].room ~= "classroom") then
        ui.assignTarget = "iq"
    elseif (not isClassroom) and Catalogs.PRACTICE_TARGETS[ui.assignTarget] and Catalogs.PRACTICE_TARGETS[ui.assignTarget].room == "classroom" then
        ui.assignTarget = "vocal"
    end

    local function section(title, hint, content)
        local kids = {
            UI.Label { text = title, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
        }
        if hint and hint ~= "" then
            table.insert(kids, UI.Label {
                text = hint,
                fontSize = 11,
                fontColor = COLORS.caption,
                whiteSpace = "normal",
            })
        end
        table.insert(kids, content)
        return UI.Panel { gap = 8, children = kids }
    end

    ctx.OpenModal({
        key = "room_goal",
        title = isClassroom and "设定课程" or "设定训练目标",
        modalSize = "fullscreen",
        body = function()
            local idolIds = sim.GetRoomOccupantIds and sim:GetRoomOccupantIds(roomId) or {}
            local preparing = (not isClassroom and sim.GetPreparingReleasesForIdols)
                and sim:GetPreparingReleasesForIdols(idolIds) or {}
            local hasPrep = #preparing > 0
            if Catalogs.PRACTICE_TARGETS[ui.assignTarget] and Catalogs.PRACTICE_TARGETS[ui.assignTarget].kind == "prep" and not hasPrep then
                ui.assignTarget = "vocal"
                ui.assignReleaseId = nil
            end
            local purpose = Catalogs.PRACTICE_TARGETS[ui.assignTarget]
            local intensity = Catalogs.INTENSITY[ui.assignIntensity]
            local targetHint = UI.Label {
                text = TargetHint(purpose, isClassroom),
                fontSize = 11,
                fontColor = COLORS.caption,
                whiteSpace = "normal",
            }
            local intensityHint = UI.Label {
                text = INTENSITY_HINTS[ui.assignIntensity] or "",
                fontSize = 11,
                fontColor = COLORS.caption,
                whiteSpace = "normal",
            }
            local summaryTitle, summaryUp, summaryDown = BuildEstimateText(sim, roomId)
            local summaryLabel = UI.Label {
                text = summaryTitle,
                fontSize = 14,
                fontWeight = "bold",
                fontColor = COLORS.dark,
                whiteSpace = "normal",
            }
            local summaryGain = UI.Label {
                text = summaryUp,
                fontSize = 13,
                fontWeight = "bold",
                fontColor = COLORS.mintText,
                whiteSpace = "normal",
            }
            local summaryCost = UI.Label {
                text = summaryDown,
                fontSize = 13,
                fontWeight = "bold",
                fontColor = COLORS.coral,
                whiteSpace = "normal",
            }
            local basicRow, prepRow, releaseRow, intensityRow, hoursRow, prepProgress
            local function refreshSummary()
                local nextPurpose = Catalogs.PRACTICE_TARGETS[ui.assignTarget]
                local nextIntensity = Catalogs.INTENSITY[ui.assignIntensity]
                if targetHint.SetText then
                    targetHint:SetText(TargetHint(nextPurpose, isClassroom) or "")
                end
                if intensityHint.SetText then
                    intensityHint:SetText(INTENSITY_HINTS[ui.assignIntensity] or "")
                end
                local nextTitle, nextUp, nextDown = BuildEstimateText(sim, roomId)
                if summaryLabel and summaryLabel.SetText then
                    summaryLabel:SetText(nextTitle)
                end
                if summaryGain and summaryGain.SetText then
                    summaryGain:SetText(nextUp)
                end
                if summaryCost and summaryCost.SetText then
                    summaryCost:SetText(nextDown)
                end
                if basicRow and basicRow.ApplySelected then basicRow.ApplySelected(ui.assignTarget) end
                if prepRow and prepRow.ApplySelected then prepRow.ApplySelected(ui.assignTarget) end
                if releaseRow and releaseRow.ApplySelected then releaseRow.ApplySelected(ui.assignReleaseId) end
                if intensityRow and intensityRow.ApplySelected then intensityRow.ApplySelected(ui.assignIntensity) end
                if hoursRow and hoursRow.ApplySelected then hoursRow.ApplySelected(ui.assignHours) end
                if prepProgress and prepProgress.ApplyPrep then
                    local nextTargetId = ui.assignTarget
                    if not Catalogs.PRACTICE_TARGETS[nextTargetId] or Catalogs.PRACTICE_TARGETS[nextTargetId].kind ~= "prep" then
                        nextTargetId = "prep_vocal"
                    end
                    prepProgress:ApplyPrep(ResolvePrepRelease(sim, preparing), nextTargetId)
                end
            end
            basicRow = OptionChipRow(
                UI, COLORS,
                isClassroom and Catalogs.PracticeTargetList(Catalogs.CLASSROOM_ORDER) or Catalogs.PracticeTargetList(Catalogs.PRACTICE_BASIC_ORDER),
                ui.assignTarget,
                function(id)
                    ui.assignTarget = id
                    if Catalogs.PRACTICE_TARGETS[id] and Catalogs.PRACTICE_TARGETS[id].kind ~= "prep" then
                        ui.assignReleaseId = nil
                    end
                    refreshSummary()
                end
            )
            local kids = {
                section(
                    string.format("训练对象 · %d 人", #occupants),
                    nil,
                    OccupantMiniRow(ctx, occupants)
                ),
                section(
                    isClassroom and "课程" or "训练目标",
                    nil,
                    UI.Panel { gap = 8, children = { targetHint, basicRow } }
                ),
            }
            if hasPrep then
                local currentPrep = ResolvePrepRelease(sim, preparing)
                local prepHint = currentPrep and string.format("%s · %s", currentPrep.group.name, currentPrep.release.title or "筹备中") or "当前组合正在筹备专辑"
                local shownPrepTarget = (Catalogs.PRACTICE_TARGETS[ui.assignTarget] and Catalogs.PRACTICE_TARGETS[ui.assignTarget].kind == "prep") and ui.assignTarget or "prep_vocal"
                prepRow = OptionChipRow(
                    UI, COLORS,
                    Catalogs.PracticeTargetList(Catalogs.PRACTICE_PREP_ORDER),
                    ui.assignTarget,
                    function(id)
                        ui.assignTarget = id
                        ui.assignReleaseId = preparing[1] and preparing[1].release.id or nil
                        refreshSummary()
                    end
                )
                prepProgress = BuildPrepProgressRow(UI, COLORS, currentPrep, shownPrepTarget)
                table.insert(kids, section(
                    "专辑筹备",
                    prepHint,
                    UI.Panel { gap = 10, children = { prepProgress, prepRow } }
                ))
                if #preparing > 1 then
                    local releaseChoices = {}
                    for _, item in ipairs(preparing) do
                        table.insert(releaseChoices, {
                            id = item.release.id,
                            label = item.release.title or item.group.name,
                        })
                    end
                    if not ui.assignReleaseId then
                        ui.assignReleaseId = preparing[1].release.id
                    end
                    releaseRow = OptionChipRow(UI, COLORS, releaseChoices, ui.assignReleaseId, function(id)
                        ui.assignReleaseId = id
                        refreshSummary()
                    end)
                    table.insert(kids, section(
                        "筹备对象",
                        nil,
                        releaseRow
                    ))
                elseif preparing[1] then
                    ui.assignReleaseId = preparing[1].release.id
                end
            end
            intensityRow = OptionChipRow(UI, COLORS, {
                { id = "easy", label = "轻松" },
                { id = "normal", label = "标准" },
                { id = "hard", label = "特训" },
            }, ui.assignIntensity, function(id)
                ui.assignIntensity = id
                refreshSummary()
            end)
            hoursRow = OptionChipRow(UI, COLORS, {
                { id = 1, label = "1 小时" },
                { id = 2, label = "2 小时" },
                { id = 4, label = "4 小时" },
            }, ui.assignHours, function(id)
                ui.assignHours = id
                refreshSummary()
            end)
            table.insert(kids, section("强度", nil, UI.Panel { gap = 8, children = { intensityHint, intensityRow } }))
            table.insert(kids, section("时长", nil, hoursRow))
            table.insert(kids, UI.Panel {
                padding = { 12, 14 },
                gap = 6,
                borderRadius = 16,
                backgroundColor = { 246, 248, 250, 255 },
                borderWidth = 1,
                borderColor = COLORS.line,
                children = {
                    UI.Label {
                        text = "训练预估",
                        fontSize = 11,
                        fontColor = COLORS.muted,
                    },
                    summaryLabel,
                    summaryGain,
                    summaryCost,
                },
            })
            table.insert(kids, UI.Panel { height = 96, flexShrink = 0 })
            return UI.Panel {
                flexGrow = 1,
                flexBasis = 0,
                minHeight = 0,
                height = "100%",
                children = {
                    EnableGoalDragScroll(UI.ScrollView {
                        flexGrow = 1,
                        flexBasis = 0,
                        minHeight = 0,
                        height = "100%",
                        scrollY = true,
                        scrollX = false,
                        showScrollbar = true,
                        bounces = true,
                        gap = 16,
                        padding = { 2, 0, 24, 0 },
                        children = kids,
                    }),
                },
            }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                {
                    text = "开始训练",
                    variant = "primary",
                    onClick = function()
                        local purpose = Catalogs.PRACTICE_TARGETS[ui.assignTarget]
                        if not purpose then
                            ctx.SetNotice("请选择目标")
                            return
                        end
                        if purpose.kind == "prep" then
                            local preparing = sim.GetPreparingReleasesForIdols
                                and sim:GetPreparingReleasesForIdols(sim:GetRoomOccupantIds(roomId)) or {}
                            if #preparing == 0 then
                                ctx.SetNotice("当前没有专辑筹备日程")
                                return
                            end
                            if not ui.assignReleaseId then
                                ui.assignReleaseId = preparing[1].release.id
                            end
                        end
                        local payload = {
                            target = ui.assignTarget or (isClassroom and "iq" or "vocal"),
                            intensity = ui.assignIntensity or "normal",
                            hours = ui.assignHours or 2,
                            roomId = roomId,
                        }
                        if purpose.kind == "prep" then
                            payload.releaseId = ui.assignReleaseId
                        end
                        local ok = run("StartPractice", payload)
                        if ok ~= false then
                            close()
                            if ctx.Rebuild then ctx.Rebuild() end
                        end
                    end,
                },
            })
        end,
    })
end

function M2Pages.BuildRoomActionGrid(ctx, roomId)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local actions = M2Pages.GetRoomActions(ctx, roomId)

    -- 对标原型：上排两枚实心主按钮（粉/青），下排两枚描边次按钮
    local styled = {}
    for index, action in ipairs(actions) do
        local isPrimaryRow = index <= 2
        local isTeal = index == 2
        local bg, fg, borderW, borderC
        if action.full then
            bg, fg, borderW, borderC = COLORS.primary, COLORS.white, 0, COLORS.primary
        elseif isPrimaryRow and isTeal then
            bg, fg, borderW, borderC = COLORS.mint or { 64, 196, 168, 255 }, COLORS.white, 0, COLORS.mint
        elseif isPrimaryRow then
            bg, fg, borderW, borderC = COLORS.primary, COLORS.white, 0, COLORS.primary
        else
            bg, fg, borderW, borderC = COLORS.surface, COLORS.text, 1, COLORS.line
        end
        table.insert(styled, UI.Button {
            text = action.text,
            variant = isPrimaryRow and "primary" or "secondary",
            height = 48,
            fontSize = 13,
            fontWeight = "bold",
            flexGrow = 1,
            flexBasis = 0,
            borderRadius = 24,
            backgroundColor = bg,
            borderWidth = borderW,
            borderColor = borderC,
            onClick = action.onClick,
        })
    end

    local row1, row2 = {}, {}
    for index, btn in ipairs(styled) do
        if index <= 2 then table.insert(row1, btn) else table.insert(row2, btn) end
    end
    local gridChildren = {}
    if #row1 > 0 then table.insert(gridChildren, UI.Panel { flexDirection = "row", gap = 10, children = row1 }) end
    if #row2 > 0 then table.insert(gridChildren, UI.Panel { flexDirection = "row", gap = 10, children = row2 }) end

    local kids = {}
    if roomId == "practice" or roomId == "classroom" then
        local progress = M2Pages.BuildRoomProgress(ctx, roomId)
        if progress then
            table.insert(kids, progress)
        end
    elseif roomId == "studio" then
        local progress = M2Pages.BuildStudioProgress(ctx, ui.studioSubTab or "record")
        if progress then
            table.insert(kids, progress)
        end
    end
    table.insert(kids, UI.Panel { gap = 10, flexGrow = 1, children = gridChildren })
    return UI.Panel {
        gap = 8,
        flexGrow = 1,
        children = kids,
    }
end

function M2Pages.BuildRoomsHint(ctx)
    -- 兼容旧调用：房间主 UI 在 main 壳层
    return {
        ctx.UI.Label { text = "请使用房间页下方动作格。", fontSize = 11, fontColor = ctx.COLORS.caption },
    }
end

local function StudioGroupFromRoom(sim)
    local occupants = sim.GetRoomOccupants and sim:GetRoomOccupants("studio") or {}
    local groupCounts = {}
    for _, idol in ipairs(occupants) do
        if idol.groupId then
            groupCounts[idol.groupId] = (groupCounts[idol.groupId] or 0) + 1
        end
    end
    local bestId, bestCount = nil, 0
    for groupId, count in pairs(groupCounts) do
        if count > bestCount then
            bestId, bestCount = groupId, count
        end
    end
    return bestId and sim.state.groups[bestId] or nil
end

function M2Pages.OpenStudioRecording(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    ui.studioRecordGroupId = ui.studioRecordGroupId or (StudioGroupFromRoom(sim) and StudioGroupFromRoom(sim).id)
    ui.studioRecordSongId = nil
    ctx.OpenModal({
        key = "studio_record",
        title = "录音",
        body = function()
            local kids = {
                UI.Label { text = "组合", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
            }
            local groups = sim:GetGroups()
            if #groups == 0 then
                table.insert(kids, UI.Label { text = "还没有组合", fontSize = 12, fontColor = COLORS.coral })
            end
            for _, group in ipairs(groups) do
                local gid = group.id
                local selected = ui.studioRecordGroupId == gid
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 2,
                    backgroundColor = selected and (COLORS.chip or COLORS.surfacePink) or COLORS.surface,
                    borderColor = selected and COLORS.primary or COLORS.line,
                    borderWidth = selected and 2 or 1,
                    borderRadius = 14,
                    onClick = function()
                        ui.studioRecordGroupId = gid
                        ui.studioRecordSongId = nil
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                    children = {
                        UI.Label { text = group.name, fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                        UI.Label {
                            text = group.debuted and "已出道" or "未出道",
                            fontSize = 11, fontColor = COLORS.caption,
                        },
                    },
                })
            end

            local songs = {}
            if ui.studioRecordGroupId and sim.GetUnrecordedAlbumSongs then
                songs = sim:GetUnrecordedAlbumSongs(ui.studioRecordGroupId)
            end
            table.insert(kids, UI.Label { text = "未录音曲目", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
            if not ui.studioRecordGroupId then
                table.insert(kids, UI.Label { text = "先选组合", fontSize = 12, fontColor = COLORS.caption })
            elseif #songs == 0 then
                table.insert(kids, UI.Label { text = "这个团没有未录音的专辑曲", fontSize = 12, fontColor = COLORS.caption })
            end
            for _, song in ipairs(songs) do
                local sid = song.id
                local selected = ui.studioRecordSongId == sid
                local album = song.ownerAlbumId and sim.state.albums[song.ownerAlbumId]
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 2,
                    backgroundColor = selected and (COLORS.chip or COLORS.surfacePink) or COLORS.surface,
                    borderColor = selected and COLORS.primary or COLORS.line,
                    borderWidth = selected and 2 or 1,
                    borderRadius = 14,
                    onClick = function()
                        ui.studioRecordSongId = sid
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                    children = {
                        UI.Label { text = song.title or "未命名", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                        UI.Label {
                            text = album and ("《" .. (album.title or "专辑") .. "》") or "专辑曲",
                            fontSize = 11, fontColor = COLORS.caption,
                        },
                    },
                })
            end
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "开始录音",
                    variant = "primary",
                    onClick = function()
                        if not ui.studioRecordGroupId then
                            ctx.SetNotice("请先选择组合")
                            return
                        end
                        if not ui.studioRecordSongId then
                            ctx.SetNotice("请选择未录音曲目")
                            return
                        end
                        local occupants = sim.GetRoomOccupantIds and sim:GetRoomOccupantIds("studio") or {}
                        local group = sim.state.groups[ui.studioRecordGroupId]
                        local inRoom = false
                        if group then
                            local occupantSet = {}
                            for _, idolId in ipairs(occupants) do occupantSet[idolId] = true end
                            for _, idolId in ipairs(group.memberIds or {}) do
                                if occupantSet[idolId] then inRoom = true break end
                            end
                        end
                        if not inRoom then
                            ctx.SetNotice("先把这个团的成员安排进制作室")
                            return
                        end
                        local ok = run("StartRecording", { songId = ui.studioRecordSongId })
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

-- 制作室当前进行中的任务（录音或 MV 拍摄）进度卡
-- label/bar 带 id，供 main.RefreshLiveTexts 就地更新倒计时与进度
function M2Pages.BuildStudioProgress(ctx, subTab)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local sim = ctx.simulation
    local now = sim.state.now or 0
    local song, endsAt, totalHours, verb
    if subTab == "mv" then
        verb = "拍摄 MV"
        for _, s in pairs(sim.state.songs or {}) do
            if s.mvState == "shooting" and s.mvEndsAt then
                song = s
                endsAt = s.mvEndsAt
                totalHours = (Catalogs.MV and Catalogs.MV.hours) or 6
                break
            end
        end
    else
        verb = "录音"
        for _, s in pairs(sim.state.songs or {}) do
            if s.state == "recording" and s.recordEndsAt then
                song = s
                endsAt = s.recordEndsAt
                totalHours = Catalogs.RECORDING.hours
                break
            end
        end
    end
    if not song then return nil end
    local total = totalHours * Time.HOUR
    local remain = math.max(0, endsAt - now)
    local progress = MathUtil.Clamp(total > 0 and (1 - remain / total) or 1, 0, 1)
    local remainText = Time.FormatDuration(remain)
    return UI.Panel {
        gap = 6,
        padding = { 2, 0, 2, 0 },
        children = {
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                children = {
                    UI.Panel {
                        flexGrow = 1,
                        flexBasis = 0,
                        gap = 2,
                        children = {
                            UI.Label {
                                text = verb .. " · " .. (song.title or "未命名"),
                                fontSize = 13,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                                maxLines = 1,
                            },
                            UI.Label {
                                id = "studio_task_remain",
                                text = "剩余 " .. remainText,
                                fontSize = 10,
                                fontColor = COLORS.caption,
                                maxLines = 1,
                            },
                        },
                    },
                },
            },
            UI.Panel {
                height = 18,
                padding = 2,
                borderRadius = 10,
                backgroundColor = { 255, 232, 236, 255 },
                borderWidth = 0,
                children = {
                    UI.ProgressBar {
                        id = "studio_task_bar",
                        value = progress,
                        max = 1,
                        height = 14,
                        variant = "primary",
                        showLabel = false,
                        fillColor = COLORS.primary,
                        borderWidth = 0,
                        borderRadius = 7,
                    },
                },
            },
        },
    }
end

-- 摄影棚：选择组合 + 已录音未拍 MV 的专辑曲（主打置顶），确认后 StartMusicVideo
function M2Pages.OpenStudioMvShooting(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    ui.studioMvGroupId = ui.studioMvGroupId or (StudioGroupFromRoom(sim) and StudioGroupFromRoom(sim).id)
    ui.studioMvSongId = nil
    ctx.OpenModal({
        key = "studio_mv",
        title = "拍摄 MV",
        body = function()
            local kids = {
                UI.Label { text = "组合", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
            }
            local groups = sim:GetGroups()
            if #groups == 0 then
                table.insert(kids, UI.Label { text = "还没有组合", fontSize = 12, fontColor = COLORS.coral })
            end
            for _, group in ipairs(groups) do
                local gid = group.id
                local selected = ui.studioMvGroupId == gid
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 2,
                    backgroundColor = selected and (COLORS.chip or COLORS.surfacePink) or COLORS.surface,
                    borderColor = selected and COLORS.primary or COLORS.line,
                    borderWidth = selected and 2 or 1,
                    borderRadius = 14,
                    onClick = function()
                        ui.studioMvGroupId = gid
                        ui.studioMvSongId = nil
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                    children = {
                        UI.Label { text = group.name, fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                        UI.Label {
                            text = group.debuted and "已出道" or "未出道",
                            fontSize = 11, fontColor = COLORS.caption,
                        },
                    },
                })
            end

            local songs = {}
            if ui.studioMvGroupId and sim.GetMvCandidateSongs then
                songs = sim:GetMvCandidateSongs(ui.studioMvGroupId)
            end
            table.insert(kids, UI.Label { text = "可拍摄曲目（已录音未拍 MV）", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
            if not ui.studioMvGroupId then
                table.insert(kids, UI.Label { text = "先选组合", fontSize = 12, fontColor = COLORS.caption })
            elseif #songs == 0 then
                table.insert(kids, UI.Label { text = "这个团没有可拍摄 MV 的曲目，先去录音棚录音", fontSize = 12, fontColor = COLORS.caption })
            end
            for _, song in ipairs(songs) do
                local sid = song.id
                local selected = ui.studioMvSongId == sid
                local album = song.ownerAlbumId and sim.state.albums[song.ownerAlbumId]
                local isTitle = album and album.titleSongId == song.id
                local rowKids = {}
                if isTitle then
                    table.insert(rowKids, Chip(UI, COLORS, "主打", true))
                end
                table.insert(rowKids, UI.Panel {
                    flexGrow = 1,
                    flexShrink = 1,
                    gap = 2,
                    children = {
                        UI.Label { text = song.title or "未命名", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                        UI.Label {
                            text = album and ("收录于《" .. (album.title or "专辑") .. "》") or "专辑曲",
                            fontSize = 11, fontColor = COLORS.caption, maxLines = 1,
                        },
                    },
                })
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 8,
                    flexDirection = "row",
                    alignItems = "center",
                    backgroundColor = selected and (COLORS.chip or COLORS.surfacePink) or COLORS.surface,
                    borderColor = selected and COLORS.primary or COLORS.line,
                    borderWidth = selected and 2 or 1,
                    borderRadius = 14,
                    onClick = function()
                        ui.studioMvSongId = sid
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                    children = rowKids,
                })
            end
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "开始拍摄",
                    variant = "primary",
                    onClick = function()
                        if not ui.studioMvGroupId then
                            ctx.SetNotice("请先选择组合")
                            return
                        end
                        if not ui.studioMvSongId then
                            ctx.SetNotice("请选择可拍摄的曲目")
                            return
                        end
                        local occupants = sim.GetRoomOccupantIds and sim:GetRoomOccupantIds("studio") or {}
                        local group = sim.state.groups[ui.studioMvGroupId]
                        local inRoom = false
                        if group then
                            local occupantSet = {}
                            for _, idolId in ipairs(occupants) do occupantSet[idolId] = true end
                            for _, idolId in ipairs(group.memberIds or {}) do
                                if occupantSet[idolId] then inRoom = true break end
                            end
                        end
                        if not inRoom then
                            ctx.SetNotice("先把这个团的成员安排进制作室")
                            return
                        end
                        local ok = run("StartMusicVideo", { songId = ui.studioMvSongId })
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

end
