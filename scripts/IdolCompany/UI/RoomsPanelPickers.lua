return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local ConditionService = require("IdolCompany.Domain.ConditionService")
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

local function AssignCapacity()
    -- 房间容量随房间等级提升（OpenRoomMemberPicker 打开时写入 ui.assignCapacity）
    return ui.assignCapacity or 6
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
    -- 内容区撑满竖屏弹窗：去掉页头/页脚后仍占大部分屏幕
    return math.max(640, math.floor(screenH * 0.90) - 110)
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

local GOAL_CHIP_IDLE = { 236, 232, 236, 255 }
local GOAL_CHIP_IDLE_TEXT = { 72, 64, 76, 255 }
local GOAL_SECTION_BG = { 246, 244, 247, 255 }

local function ApplyGoalChipLook(btn, selected, locked)
    if not btn or not btn.props then return end
    btn.props.disabled = locked
    if locked then
        btn.props.variant = "secondary"
        btn.props.backgroundColor = { 232, 228, 232, 255 }
        btn.props.textColor = { 158, 150, 158, 255 }
        btn.props.hoverBackgroundColor = { 232, 228, 232, 255 }
        btn.props.pressedBackgroundColor = { 232, 228, 232, 255 }
        return
    end
    if selected then
        btn.props.variant = "primary"
        btn.props.backgroundColor = nil
        btn.props.textColor = nil
        btn.props.hoverBackgroundColor = nil
        btn.props.pressedBackgroundColor = nil
        return
    end
    btn.props.variant = "secondary"
    btn.props.backgroundColor = GOAL_CHIP_IDLE
    btn.props.textColor = GOAL_CHIP_IDLE_TEXT
    btn.props.hoverBackgroundColor = { 226, 222, 228, 255 }
    btn.props.pressedBackgroundColor = { 214, 210, 216, 255 }
end

local function OptionChipRow(UI, COLORS, items, current, onPick, opts)
    opts = opts or {}
    local locked = opts.disabled == true
    local btns = {}
    for _, item in ipairs(items) do
        local id, text = item.id, item.label
        local selected = (not locked) and current == id
        local btn = UI.Button {
            text = text,
            height = 40,
            fontSize = 13,
            flexGrow = 1,
            flexShrink = 0,
            minWidth = 0,
            paddingHorizontal = 8,
            borderWidth = 0,
            borderRadius = 10,
            onClick = function()
                if locked then return end
                onPick(id)
            end,
        }
        ApplyGoalChipLook(btn, selected, locked)
        table.insert(btns, { id = id, widget = btn })
    end
    local function apply(selectedId)
        for _, entry in ipairs(btns) do
            ApplyGoalChipLook(entry.widget, (not locked) and entry.id == selectedId, locked)
        end
    end
    local kids = {}
    for _, entry in ipairs(btns) do
        table.insert(kids, entry.widget)
    end
    local row = UI.Panel {
        flexDirection = "row",
        gap = 8,
        width = "100%",
        children = kids,
    }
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
        return "练唱 · 标准 · 1 小时", "预估暂不可用", "体力 暂无变化", "心情 暂无变化"
    end
    local target = estimate.target
    local intensity = estimate.intensity
    local title = string.format("%s · %s · %s",
        target and target.label or "未选目标",
        intensity and intensity.label or "标准",
        Time.FormatHours(estimate.hours or 1))
    local stat = STAT_LABELS[target and target.stat] or "属性"
    -- 属性收益按心情 + IQ 结算，带 ±10% 波动区间
    local ups = { string.format("%s +%s", stat, FormatDelta(estimate.gainMin, estimate.gainMax)) }
    if estimate.prepMin then
        table.insert(ups, string.format("专辑筹备 +%s", FormatDelta(estimate.prepMin, estimate.prepMax)))
    end
    local staminaText = string.format("体力 -%s", FormatDelta(estimate.staminaMin, estimate.staminaMax))
    local moodText = string.format("心情 -%s", FormatDelta(estimate.moodMin, estimate.moodMax))
    return title, table.concat(ups, "  ·  "), staminaText, moodText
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

local function BuildPrepProgressRow(UI, COLORS, item, targetId)
    local value = PrepProgressValue(item, targetId)
    local percent = UI.Label {
        text = string.format("%.0f%%", value),
        fontSize = 12,
        fontWeight = "bold",
        fontColor = COLORS.lavenderText,
        width = 44,
        textAlign = "right",
        flexShrink = 0,
    }
    local fill = UI.ProgressBar {
        value = value / 100,
        max = 1,
        height = 12,
        flexGrow = 1,
        minWidth = 0,
        variant = "primary",
        showLabel = false,
        fillColor = COLORS.lavender,
        backgroundColor = { 168, 160, 176, 255 },
        borderWidth = 0,
        borderRadius = 6,
    }
    local row = UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        gap = 10,
        width = "100%",
        children = { fill, percent },
    }
    function row:ApplyPrep(nextItem, nextTargetId)
        local nextValue = PrepProgressValue(nextItem, nextTargetId)
        if percent.SetText then percent:SetText(string.format("%.0f%%", nextValue)) end
        if fill.SetValue then
            fill:SetValue(nextValue / 100)
        elseif fill.props then
            fill.props.value = nextValue / 100
        end
    end
    return row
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

-- 组合当前正在进行的制作室工作（"录音"/"拍MV"，nil=未占用）：
-- 仅「安排了事情」（开始录音/拍MV）才算忙碌；放置到棚内不算占用。
local function StudioBusyLabelOfGroup(sim, group)
    if not group then return nil end
    local idols = sim.state and sim.state.idols or {}
    local now = sim.state and sim.state.now or 0
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = idols[idolId]
        if idol and idol.studioBusyUntil and idol.studioBusyUntil > now then
            return idol.studioBusyLabel or "录音"
        end
    end
    return nil
end


function M2Pages.OpenRoomMemberPicker(ctx, roomId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
    local run = ctx.RunCommand
    roomId = roomId or ui.selectedPracticeRoomId or "practice_1"
    local isClassroom = roomId == "classroom"
    local isStudio = roomId == "studio"
    local isLounge = type(roomId) == "string" and roomId:find("^lounge_") ~= nil
    -- 制作室按当前子页签确定放入哪个棚（录音棚 record / 摄影棚 mv）
    if isStudio then
        ui.assignStudioZone = ui.studioSubTab == "mv" and "mv" or "record"
    else
        ui.assignStudioZone = nil
    end
    Shared.ResetAssignWizard({
        mode = isStudio and "group" or (ui.assignMode or "member"),
        roomId = roomId,
        groupId = ui.selectedGroupId,
        defaultTarget = isClassroom and "iq" or "vocal",
        focus = "people",
    })
    -- 若当前选中的组合正在录音/拍MV（忙碌占用），清掉选择（该组合当前不可再安排）
    if isStudio and ui.assignGroupId then
        local selected = sim.state.groups[ui.assignGroupId]
        if StudioBusyLabelOfGroup(sim, selected) then
            ui.assignGroupId = nil
        end
    end
    ui.assignIdolIds = sim.GetRoomOccupantIds and sim:GetRoomOccupantIds(roomId, ui.assignStudioZone) or {}
    ui.assignError = nil
    -- 房间容量随房间等级提升（练习室/教学室/制作室共用等级容量）
    local RoomService = require("IdolCompany.Domain.RoomService")
    ui.assignCapacity = RoomService.GetRoomCapacity(sim.state, roomId)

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
        title = isStudio and ("安排" .. (ui.assignStudioZone == "mv" and "摄影棚" or "录音棚") .. "成员")
            or (isLounge and "安排休息成员" or (isClassroom and "安排上课成员" or "安排练习成员")),
        subtitle = (not isStudio) and "只把人选进房间，不会开始" .. (isLounge and "休息。" or "训练。") or nil,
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
                        -- 制作室：组合成员正在录音/拍MV（已安排事情）时显示为忙碌（不可选）
                        local busyText = nil
                        if isStudio then
                            local busyLabel = StudioBusyLabelOfGroup(sim, group)
                            if busyLabel then
                                busyText = "该团正在" .. busyLabel
                            end
                        end
                        table.insert(rows, IdolWidgets.GroupCard(ctx, {
                            group = group,
                            sim = sim,
                            selected = (ui.assignGroupId or "") == gid,
                            busyText = busyText,
                            onClick = function()
                                if busyText then
                                    ctx.SetNotice(busyText .. "，请先移出制作室再安排")
                                    return
                                end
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
            local submitting = false
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "确认放入",
                    variant = "primary",
                    onClick = function()
                        if submitting then return end
                        local payload = { roomId = roomId }
                        if isStudio then payload.studioZone = ui.assignStudioZone end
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
                        -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                        submitting = Shared.SubmitCommand(ctx, "PlaceMembersInRoom", payload, function(success, message)
                            submitting = false
                            if success then
                                close()
                                if ctx.Rebuild then ctx.Rebuild() end
                            else
                                -- 失败原因在弹窗内展示，避免被全屏遮罩盖住看不见
                                ui.assignError = message or "安排失败"
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            end
                        end)
                        if not submitting then
                            ui.assignError = "安排提交失败，请稍后重试"
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end
                    end,
                },
            })
        end,
    })
end

function M2Pages.OpenLoungeRestPicker(ctx, roomId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    roomId = roomId or ui.selectedLoungeRoomId or "lounge_1"
    local run = ctx.RunCommand
    local RoomService = require("IdolCompany.Domain.RoomService")
    local occupants = sim.GetRoomOccupants and sim:GetRoomOccupants(roomId) or {}
    if #occupants == 0 then
        ctx.SetNotice("请先安排成员进入休息室")
        return
    end
    if M2Pages.GetRoomRestInfo(ctx, roomId) then
        ctx.SetNotice("休息室正在休息，请结束后再安排")
        return
    end

    local allowedHours = RoomService.GetAllowedHours(sim.state, "lounge")
    local selectedHours = ui.loungeRestHours
    local validHours = false
    for _, hours in ipairs(allowedHours) do
        if hours == selectedHours then
            validHours = true
            break
        end
    end
    if not validHours then
        selectedHours = allowedHours[1] or 1
    end
    ui.loungeRestHours = selectedHours
    local selectedMethod = Catalogs.REST_METHODS[ui.loungeRestMethod] and ui.loungeRestMethod or "stamina"
    ui.loungeRestMethod = selectedMethod

    local recoverMul = RoomService.GetLoungeRecoverMul(sim.state, roomId)
    local function BuildRestResult(hours, methodId)
        local method = Catalogs.REST_METHODS[methodId] or Catalogs.REST_METHODS.stamina
        local stamina, mood, health = 0, 0, 0
        for _, idol in ipairs(occupants) do
            local condition = idol.condition or {}
            stamina = stamina + math.max(0, math.min(100, tonumber(condition.stamina) or 100) + 10 * hours * recoverMul * method.stamina - (tonumber(condition.stamina) or 100))
            mood = mood + math.max(0, math.min(100, tonumber(condition.mood) or 80) + 6 * hours * recoverMul * method.mood - (tonumber(condition.mood) or 80))
            health = health + math.max(0, math.min(100, tonumber(condition.health) or 100) + 2 * hours * recoverMul * method.health - (tonumber(condition.health) or 100))
        end
        return string.format("%s · %s · %d 人", method.label, Time.FormatHours(hours), #occupants),
            string.format("体力 +%.0f", stamina),
            string.format("心情 +%.0f", mood),
            string.format("健康 +%.0f", health)
    end

    local summaryTitle, summaryStamina, summaryMood, summaryHealth = BuildRestResult(selectedHours, selectedMethod)
    local summaryLabel = UI.Label {
        text = summaryTitle,
        fontSize = 14,
        fontWeight = "bold",
        fontColor = COLORS.dark,
    }
    local summaryStaminaLabel = UI.Label {
        text = summaryStamina,
        fontSize = 13,
        fontWeight = "bold",
        fontColor = COLORS.mintText,
    }
    local summaryMoodLabel = UI.Label {
        text = summaryMood,
        fontSize = 13,
        fontWeight = "bold",
        fontColor = COLORS.mintText,
    }
    local summaryHealthLabel = UI.Label {
        text = summaryHealth,
        fontSize = 13,
        fontWeight = "bold",
        fontColor = COLORS.mintText,
    }

    local hourButtons = {}
    local methodButtons = {}
    local function RefreshRestResult()
        local title, stamina, mood, health = BuildRestResult(ui.loungeRestHours, ui.loungeRestMethod)
        summaryLabel:SetText(title)
        summaryStaminaLabel:SetText(stamina)
        summaryMoodLabel:SetText(mood)
        summaryHealthLabel:SetText(health)
    end
    local function ApplySelectedMethod(methodId)
        ui.loungeRestMethod = methodId
        RefreshRestResult()
        for _, entry in ipairs(methodButtons) do
            local selected = entry.id == methodId
            entry.button.props.variant = selected and "primary" or "secondary"
            entry.button.props.backgroundColor = selected and COLORS.primary or COLORS.surface
            entry.button.props.borderWidth = selected and 0 or 1
            entry.button.props.borderColor = selected and COLORS.primary or COLORS.line
            entry.button.props.textColor = selected and COLORS.white or COLORS.text
        end
    end
    local function ApplySelectedHours(hours)
        ui.loungeRestHours = hours
        RefreshRestResult()
        for _, entry in ipairs(hourButtons) do
            local selected = entry.hours == hours
            entry.button.props.variant = selected and "primary" or "secondary"
            entry.button.props.backgroundColor = selected and COLORS.primary or COLORS.surface
            entry.button.props.borderWidth = selected and 0 or 1
            entry.button.props.borderColor = selected and COLORS.primary or COLORS.line
            entry.button.props.textColor = selected and COLORS.white or COLORS.text
        end
    end

    for _, hours in ipairs(allowedHours) do
        local button = UI.Button {
            text = Time.FormatHours(hours),
            height = 42,
            fontSize = 13,
            fontWeight = "bold",
            flexGrow = 1,
            flexBasis = 0,
            borderRadius = 10,
            onClick = function()
                ApplySelectedHours(hours)
            end,
        }
        table.insert(hourButtons, { hours = hours, button = button })
    end
    ApplySelectedHours(selectedHours)
    for _, methodId in ipairs(Catalogs.REST_METHOD_ORDER) do
        local method = Catalogs.REST_METHODS[methodId]
        local button = UI.Button {
            text = method.label,
            height = 42,
            fontSize = 13,
            fontWeight = "bold",
            flexGrow = 1,
            flexBasis = 0,
            borderRadius = 10,
            onClick = function()
                ApplySelectedMethod(methodId)
            end,
        }
        table.insert(methodButtons, { id = methodId, button = button })
    end
    ApplySelectedMethod(selectedMethod)

    ctx.OpenModal({
        key = "lounge_rest",
        title = "休息",
        showCloseButton = false,
        body = function()
            return UI.Panel {
                gap = 12,
                children = {
                    UI.Panel {
                        flexDirection = "row",
                        gap = 8,
                        width = "100%",
                        children = (function()
                            local buttons = {}
                            for _, entry in ipairs(methodButtons) do
                                table.insert(buttons, entry.button)
                            end
                            return buttons
                        end)(),
                    },
                    UI.Panel {
                        flexDirection = "row",
                        flexWrap = "wrap",
                        gap = 8,
                        children = (function()
                            local rows = {}
                            for index = 1, #hourButtons, 3 do
                                local row = {}
                                for offset = 0, 2 do
                                    local entry = hourButtons[index + offset]
                                    if entry then table.insert(row, entry.button) end
                                end
                                table.insert(rows, UI.Panel {
                                    flexDirection = "row",
                                    gap = 8,
                                    width = "100%",
                                    children = row,
                                })
                            end
                            return rows
                        end)(),
                    },
                    UI.Panel {
                        width = "100%",
                        gap = 8,
                        padding = { 12, 12 },
                        borderRadius = 18,
                        backgroundColor = GOAL_SECTION_BG,
                        alignItems = "center",
                        children = {
                            UI.Label {
                                text = "休息结果",
                                fontSize = 13,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                                textAlign = "center",
                                width = "100%",
                            },
                            summaryLabel,
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "center",
                                gap = 14,
                                children = { summaryStaminaLabel, summaryMoodLabel, summaryHealthLabel },
                            },
                        },
                    },
                },
            }
        end,
        footer = function(close)
            local submitting = false
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "开始休息",
                    variant = "primary",
                    onClick = function()
                        if submitting then return end
                        -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                        submitting = Shared.SubmitCommand(ctx, "StartRest", {
                            roomId = roomId,
                            idolIds = sim:GetRoomOccupantIds(roomId),
                            method = ui.loungeRestMethod,
                            hours = ui.loungeRestHours,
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
    ui.assignHours = ui.assignHours or 1
    if isClassroom and (not Catalogs.PRACTICE_TARGETS[ui.assignTarget] or Catalogs.PRACTICE_TARGETS[ui.assignTarget].room ~= "classroom") then
        ui.assignTarget = "iq"
    elseif (not isClassroom) and Catalogs.PRACTICE_TARGETS[ui.assignTarget] and Catalogs.PRACTICE_TARGETS[ui.assignTarget].room == "classroom" then
        ui.assignTarget = "vocal"
    end

    local function ChoiceCard(title, content, extra)
        extra = extra or {}
        local kids = {
            UI.Label {
                text = title,
                fontSize = 13,
                fontWeight = "bold",
                fontColor = extra.titleColor or COLORS.text,
                textAlign = "center",
                width = "100%",
            },
        }
        if extra.hint and extra.hint ~= "" then
            table.insert(kids, UI.Label {
                text = extra.hint,
                fontSize = 11,
                fontColor = extra.hintColor or COLORS.caption,
                textAlign = "center",
                width = "100%",
                maxLines = 1,
            })
        end
        table.insert(kids, content)
        if extra.footer then
            table.insert(kids, extra.footer)
        end
        return UI.Panel {
            width = "100%",
            gap = 8,
            padding = { 12, 12 },
            borderRadius = 18,
            backgroundColor = extra.backgroundColor or GOAL_SECTION_BG,
            alignItems = "center",
            children = kids,
        }
    end

    ctx.OpenModal({
        key = "room_goal",
        title = isClassroom and "设定课程" or "设定训练目标",
        -- fullscreen 预设 = 宽度 90% 屏宽 / 高度上限 90% 屏高；
        -- body 内容固定高度后弹窗撑到 90% 屏高（引擎内置 Modal 仅支持预设，不支持自定义 height）
        modalSize = "fullscreen",
        showCloseButton = false,
        body = function()
            local idolIds = sim.GetRoomOccupantIds and sim:GetRoomOccupantIds(roomId) or {}
            local preparing = (not isClassroom and sim.GetPreparingReleasesForIdols)
                and sim:GetPreparingReleasesForIdols(idolIds) or {}
            local hasPrep = #preparing > 0
            if Catalogs.PRACTICE_TARGETS[ui.assignTarget] and Catalogs.PRACTICE_TARGETS[ui.assignTarget].kind == "prep" and not hasPrep then
                ui.assignTarget = "vocal"
                ui.assignReleaseId = nil
            end
            if hasPrep and not ui.assignReleaseId then
                ui.assignReleaseId = preparing[1] and preparing[1].release.id or nil
            end
            local summaryTitle, summaryUp, summaryStamina, summaryMood = BuildEstimateText(sim, roomId)
            local summaryLabel = UI.Label {
                text = summaryTitle,
                fontSize = 14,
                fontWeight = "bold",
                fontColor = COLORS.dark,
            }
            local summaryGain = UI.Label {
                text = summaryUp,
                fontSize = 13,
                fontWeight = "bold",
                fontColor = COLORS.mintText,
            }
            local summaryStaminaLabel = UI.Label {
                text = summaryStamina,
                fontSize = 13,
                fontWeight = "bold",
                fontColor = COLORS.coral,
            }
            local summaryMoodLabel = UI.Label {
                text = summaryMood,
                fontSize = 13,
                fontWeight = "bold",
                fontColor = COLORS.coral,
            }
            local basicRow, prepRow, releaseRow, intensityRow, hoursRow, prepProgress
            local function refreshSummary()
                local nextTitle, nextUp, nextStamina, nextMood = BuildEstimateText(sim, roomId)
                if summaryLabel and summaryLabel.SetText then
                    summaryLabel:SetText(nextTitle)
                end
                if summaryGain and summaryGain.SetText then
                    summaryGain:SetText(nextUp)
                end
                if summaryStaminaLabel and summaryStaminaLabel.SetText then
                    summaryStaminaLabel:SetText(nextStamina)
                end
                if summaryMoodLabel and summaryMoodLabel.SetText then
                    summaryMoodLabel:SetText(nextMood)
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
            local kids = {}
            if isClassroom then
                table.insert(kids, ChoiceCard("课程", basicRow))
            else
                table.insert(kids, ChoiceCard("训练目标", basicRow))
                local currentPrep = ResolvePrepRelease(sim, preparing)
                local shownPrepTarget = (Catalogs.PRACTICE_TARGETS[ui.assignTarget] and Catalogs.PRACTICE_TARGETS[ui.assignTarget].kind == "prep") and ui.assignTarget or "prep_vocal"
                local prepHint = hasPrep
                    and (currentPrep and string.format("%s · %s", currentPrep.group.name, currentPrep.release.title or "筹备中") or "当前组合正在筹备专辑")
                    or "暂无筹备中的专辑"
                prepRow = OptionChipRow(
                    UI, COLORS,
                    Catalogs.PracticeTargetList(Catalogs.PRACTICE_PREP_ORDER),
                    ui.assignTarget,
                    function(id)
                        if not hasPrep then return end
                        ui.assignTarget = id
                        ui.assignReleaseId = (ResolvePrepRelease(sim, preparing) or preparing[1]).release.id
                        refreshSummary()
                    end,
                    { disabled = not hasPrep }
                )
                local prepFooter
                if hasPrep then
                    prepProgress = BuildPrepProgressRow(UI, COLORS, currentPrep, shownPrepTarget)
                    prepFooter = prepProgress
                    if #preparing > 1 then
                        local releaseChoices = {}
                        for _, item in ipairs(preparing) do
                            table.insert(releaseChoices, {
                                id = item.release.id,
                                label = item.release.title or item.group.name,
                            })
                        end
                        releaseRow = OptionChipRow(UI, COLORS, releaseChoices, ui.assignReleaseId, function(id)
                            ui.assignReleaseId = id
                            refreshSummary()
                        end)
                        prepFooter = UI.Panel { gap = 8, width = "100%", children = { prepProgress, releaseRow } }
                    end
                end
                table.insert(kids, ChoiceCard("专辑筹备", prepRow, {
                    hint = prepHint,
                    footer = prepFooter,
                    titleColor = hasPrep and COLORS.text or COLORS.muted,
                }))
            end
            intensityRow = OptionChipRow(UI, COLORS, {
                { id = "easy", label = "轻松" },
                { id = "normal", label = "标准" },
                { id = "hard", label = "特训" },
            }, ui.assignIntensity, function(id)
                ui.assignIntensity = id
                refreshSummary()
            end)
            -- 可训练时长随房间等级提升：只展示当前等级已解锁的时长
            local RoomService = require("IdolCompany.Domain.RoomService")
            local allowedHours = RoomService.GetAllowedHours(sim.state, roomId)
            local hoursValid = false
            for _, h in ipairs(allowedHours) do
                if h == ui.assignHours then hoursValid = true break end
            end
            if not hoursValid then ui.assignHours = 1 end
            local hourChoices = {}
            for _, h in ipairs(allowedHours) do
                table.insert(hourChoices, { id = h, label = Time.FormatHours(h) })
            end
            hoursRow = OptionChipRow(UI, COLORS, hourChoices, ui.assignHours, function(id)
                ui.assignHours = id
                refreshSummary()
            end)
            table.insert(kids, ChoiceCard("强度", intensityRow))
            table.insert(kids, ChoiceCard("时长", hoursRow))
            -- 训练预估卡：标题 + 收益 + 消耗（体力/心情分开居中）
            table.insert(kids, ChoiceCard("训练预估", UI.Panel {
                width = "100%",
                gap = 6,
                alignItems = "center",
                children = {
                    summaryLabel,
                    summaryGain,
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "center",
                        gap = 14,
                        children = {
                            summaryStaminaLabel,
                            summaryMoodLabel,
                        },
                    },
                },
            }))
            return EnableGoalDragScroll(UI.ScrollView {
                flexGrow = 1,
                minHeight = 616,
                scrollY = true,
                scrollX = false,
                showScrollbar = true,
                bounces = true,
                gap = 12,
                padding = { 2, 0, 8, 0 },
                children = kids,
            })
        end,
        footer = function(close)
            local submitting = false
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "开始训练",
                    variant = "primary",
                    onClick = function()
                        if submitting then return end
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
                            hours = ui.assignHours or 1,
                            roomId = roomId,
                        }
                        if purpose.kind == "prep" then
                            payload.releaseId = ui.assignReleaseId
                        end
                        local function doStart()
                            -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                            submitting = Shared.SubmitCommand(ctx, "StartPractice", payload, function(success)
                                submitting = false
                                if success then
                                    close()
                                    if ctx.Rebuild then ctx.Rebuild() end
                                end
                            end)
                        end
                        -- 状态警告弹窗：体力/心情低仅提示，不强制拒绝，确认后照常开始
                        local occupantIds = sim.GetRoomOccupantIds and sim:GetRoomOccupantIds(roomId) or {}
                        local warnings = ConditionService.CollectWarnings(sim.state, occupantIds)
                        if #warnings > 0 then
                            local lines = {}
                            for _, w in ipairs(warnings) do
                                table.insert(lines, w.name .. "（" .. table.concat(w.reasons, " / ") .. "）")
                            end
                            local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
                            IdolWidgets.Confirm(ctx,
                                "成员状态不佳",
                                "以下成员状态不佳，本次训练收益将下降：\n" .. table.concat(lines, "、")
                                    .. "\n\n是否仍继续？",
                                "仍继续", doStart)
                            return
                        end
                        doStart()
                    end,
                },
            })
        end,
    })
end

--- 房间升级行：房间名 + 等级胶囊 + 金色升级按钮，居中并放大展示。
--- 放在房间底部白卡动作格上方。

M2Pages.RoomsPanelPickers = {
    GOAL_SECTION_BG = GOAL_SECTION_BG,
    GOAL_CHIP_IDLE = GOAL_CHIP_IDLE,
    GOAL_CHIP_IDLE_TEXT = GOAL_CHIP_IDLE_TEXT,
}
end
