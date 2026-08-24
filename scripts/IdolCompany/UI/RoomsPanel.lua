--[[
  RoomsPanel.lua — registers into M2Pages table
]]

---@param M2Pages table<string, function>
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
    if roomId == "office" then
        return {
            { text = "公司概况", hint = "昨日报告 · 资金粉丝日薪", onClick = function()
                if M2Pages.OpenCompanyOverview then
                    M2Pages.OpenCompanyOverview(ctx)
                end
            end },
            { text = "音源", hint = "实时 / 日 / 周榜", full = true, onClick = function()
                M2Pages.OpenMusicChart(ctx)
            end },
            { text = "排行榜", hint = "三轨榜 · 排名", onClick = function()
                if M2Pages.OpenRankingBoard then
                    M2Pages.OpenRankingBoard(ctx)
                end
            end },
            { text = "网络社区", hint = "热搜 / 公司微博", onClick = function()
                if ctx.SelectPage then ctx.SelectPage("weibo") end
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
        -- 制作室：按子页签分流（录音棚 / 摄影棚），成员分棚独立占用
        local subTab = ui.studioSubTab or "record"
        if subTab == "mv" then
            return {
                { text = "安排成员", hint = "放入摄影棚", onClick = function()
                    M2Pages.OpenRoomMemberPicker(ctx, "studio")
                end },
                { text = "拍摄 MV", hint = "主打曲必拍", onClick = function()
                    M2Pages.OpenStudioMvShooting(ctx)
                end },
            }
        end
        return {
            { text = "安排成员", hint = "放入录音棚", onClick = function()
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
        local loungeRoomId = ui.selectedLoungeRoomId or "lounge_1"
        return {
            { text = "安排成员", hint = "只放入房间", onClick = function()
                M2Pages.OpenRoomMemberPicker(ctx, loungeRoomId)
            end },
            { text = "休息", hint = "给房内成员", onClick = function()
                M2Pages.OpenLoungeRestPicker(ctx, loungeRoomId)
            end },
        }
    end
end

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
            borderRadius = 20,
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
    local totalSeconds = tonumber(schedule.totalSeconds) or math.max(1, endsAt - startedAt)
    local remain = math.max(0, endsAt - now)
    -- 进度 = 已消耗(含累计加速量) / 原始计划总时长（加速不改变总时长）
    local progress = Shared.TaskProgress(startedAt, totalSeconds, schedule.acceleratedSeconds, now)
    local target = Catalogs.PRACTICE_TARGETS[schedule.target]
    local intensity = Catalogs.INTENSITY[schedule.intensity]
    local names = {}
    for _, idolId in ipairs(schedule.idolIds or {}) do
        local idol = sim.state.idols[idolId]
        if idol then table.insert(names, idol.name) end
        if #names >= 3 then break end
    end
    local remainText = "剩余 " .. Time.FormatDuration(remain)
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
    -- 样式参考「专辑封套制作」进度条：淡紫卡片 + 紫色胶囊进度条
    return UI.Panel {
        gap = 8,
        padding = 12,
        borderRadius = 16,
        backgroundColor = { 232, 226, 255, 255 },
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
                                fontColor = COLORS.lavenderText,
                                maxLines = 1,
                            },
                            UI.Label {
                                text = info.people,
                                fontSize = 10,
                                fontColor = COLORS.lavenderText,
                                maxLines = 1,
                            },
                            -- 剩余时间：带 id，供 main.RefreshLiveTexts 就地刷新（训练倒计时）
                            UI.Label {
                                id = "room_train_remain",
                                text = info.detail,
                                fontSize = 10,
                                fontColor = COLORS.lavenderText,
                                maxLines = 1,
                            },
                        },
                    },
                    -- 加速按钮：打开加速弹窗选择加速券
                    UI.Button {
                        text = "加速",
                        variant = "secondary",
                        width = 76,
                        height = 38,
                        fontSize = 13,
                        borderRadius = 19,
                        borderWidth = 1,
                        borderColor = COLORS.lavender,
                        backgroundColor = COLORS.surface,
                        textColor = COLORS.lavenderText,
                        onClick = function()
                            if M2Pages.OpenSpeedUp then
                                M2Pages.OpenSpeedUp(ctx, "practice", info.schedule.id)
                            end
                        end,
                    },
                    UI.Button {
                        text = info.cancelText,
                        variant = "secondary",
                        width = 96,
                        height = 38,
                        fontSize = 13,
                        borderRadius = 19,
                        borderWidth = 1,
                        borderColor = COLORS.lavender,
                        backgroundColor = COLORS.surface,
                        textColor = COLORS.lavenderText,
                        onClick = function()
                            ctx.RunCommand("CancelSchedule", { scheduleId = info.schedule.id })
                            if ctx.Rebuild then ctx.Rebuild() end
                        end,
                    },
                },
            },
            -- 胶囊进度条（参考专辑封套制作样式）：白色轨道底，紫色填充；带 id 供就地刷新
            UI.ProgressBar {
                id = "room_train_bar",
                value = info.progress,
                max = 1,
                height = 10,
                variant = "primary",
                showLabel = false,
                fillColor = COLORS.lavender,
                backgroundColor = COLORS.surface,
                borderWidth = 0,
                borderRadius = 5,
            },
        },
    }
end

--- 当前进行中的休息日程信息（休息室挂机进度展示）
function M2Pages.GetRoomRestInfo(ctx, roomKey)
    local sim = ctx.simulation
    local roomId = roomKey or ui.selectedLoungeRoomId or "lounge_1"
    local now = sim.state.now or 0
    local best
    for _, schedule in ipairs(sim.state.schedules or {}) do
        if schedule.kind == "rest" and schedule.roomId == roomId and (tonumber(schedule.endsAt) or 0) > now then
            if not best or (tonumber(schedule.startedAt) or 0) > (tonumber(best.startedAt) or 0) then
                best = schedule
            end
        end
    end
    if not best then return nil end
    local startedAt = tonumber(best.startedAt) or now
    local endsAt = tonumber(best.endsAt) or now
    local span = math.max(1, endsAt - startedAt)
    local remain = math.max(0, endsAt - now)
    local progress = MathUtil.Clamp((now - startedAt) / span, 0, 1)
    local remainText = "剩余 " .. Time.FormatDuration(remain)
    return {
        schedule = best,
        progress = progress,
        title = "休息中 · " .. Time.FormatDuration(span),
        people = tostring(#(best.idolIds or {})) .. " 人恢复中",
        detail = remainText,
    }
end

--- 休息室进度条：样式参考「专辑封套制作」进度条
function M2Pages.BuildLoungeProgress(ctx, roomKey)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local info = M2Pages.GetRoomRestInfo(ctx, roomKey)
    if not info then return nil end
    return UI.Panel {
        gap = 8,
        padding = 12,
        borderRadius = 16,
        backgroundColor = { 232, 226, 255, 255 },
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
                                fontColor = COLORS.lavenderText,
                                maxLines = 1,
                            },
                            UI.Label {
                                text = info.people,
                                fontSize = 10,
                                fontColor = COLORS.lavenderText,
                                maxLines = 1,
                            },
                            -- 剩余时间：带 id，供 main.RefreshLiveTexts 就地刷新（休息倒计时）
                            UI.Label {
                                id = "lounge_remain",
                                text = info.detail,
                                fontSize = 10,
                                fontColor = COLORS.lavenderText,
                                maxLines = 1,
                            },
                        },
                    },
                    -- 加速按钮：打开加速弹窗选择加速券（休息室）
                    UI.Button {
                        text = "加速",
                        variant = "secondary",
                        width = 76,
                        height = 38,
                        fontSize = 13,
                        borderRadius = 19,
                        borderWidth = 1,
                        borderColor = COLORS.lavender,
                        backgroundColor = COLORS.surface,
                        textColor = COLORS.lavenderText,
                        onClick = function()
                            if M2Pages.OpenSpeedUp then
                                M2Pages.OpenSpeedUp(ctx, "practice", info.schedule.id)
                            end
                        end,
                    },
                },
            },
            -- 胶囊进度条（参考专辑封套制作样式）：白色轨道底，紫色填充；带 id 供就地刷新
            UI.ProgressBar {
                id = "lounge_bar",
                value = info.progress,
                max = 1,
                height = 10,
                variant = "primary",
                showLabel = false,
                fillColor = COLORS.lavender,
                backgroundColor = COLORS.surface,
                borderWidth = 0,
                borderRadius = 5,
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
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "确认放入",
                    variant = "primary",
                    onClick = function()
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
            borderRadius = 21,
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
            borderRadius = 21,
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
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "开始休息",
                    variant = "primary",
                    onClick = function()
                        local ok = run("StartRest", {
                            roomId = roomId,
                            idolIds = sim:GetRoomOccupantIds(roomId),
                            method = ui.loungeRestMethod,
                            hours = ui.loungeRestHours,
                        })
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
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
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
                            hours = ui.assignHours or 1,
                            roomId = roomId,
                        }
                        if purpose.kind == "prep" then
                            payload.releaseId = ui.assignReleaseId
                        end
                        local function doStart()
                            local ok = run("StartPractice", payload)
                            if ok ~= false then
                                close()
                                if ctx.Rebuild then ctx.Rebuild() end
                            end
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
function M2Pages.BuildRoomUpgradeRow(ctx, roomId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local info = sim.GetRoomInfo and sim:GetRoomInfo(roomId)
    if not info then return nil end
    -- 等级胶囊：实心主色（无描边）；满级置灰
    local chip = UI.Panel {
        flexDirection = "row", alignItems = "center",
        height = 32, padding = { 0, 14 },
        borderRadius = 999, flexShrink = 0,
        backgroundColor = info.isMax and COLORS.disabled or COLORS.primary,
        boxShadow = { { x = 0, y = 3, blur = 8, color = { 255, 90, 122, 60 } } },
        children = {
            UI.Label {
                text = "Lv." .. tostring(info.level),
                fontSize = 13, fontWeight = "bold",
                fontColor = info.isMax and COLORS.caption or COLORS.white,
                maxLines = 1,
            },
        },
    }
    local action
    if info.isMax then
        action = UI.Panel {
            flexDirection = "row", alignItems = "center",
            height = 42, padding = { 0, 20 },
            borderRadius = 999,
            backgroundColor = COLORS.disabled,
            children = {
                UI.Label {
                    text = "已满级",
                    fontSize = 13, fontWeight = "bold",
                    fontColor = COLORS.caption, maxLines = 1,
                },
            },
        }
    else
        -- 金色实心胶囊：升级是「消费」动作，用金色与主色粉区分开
        action = UI.Button {
            text = "升级",
            variant = "secondary",
            height = 42,
            width = 108,
            fontSize = 15,
            fontWeight = "bold",
            borderRadius = 999,
            borderWidth = 0,
            backgroundColor = COLORS.lemon,
            hoverBackgroundColor = { 250, 190, 72, 255 },
            pressedBackgroundColor = { 235, 172, 55, 255 },
            textColor = COLORS.lemonText,
            boxShadow = { { x = 0, y = 3, blur = 8, color = { 117, 81, 29, 55 } } },
            onClick = function()
                M2Pages.OpenRoomUpgradeModal(ctx, roomId)
            end,
        }
    end
    -- 装修入口：描边次按钮，放在升级按钮左侧
    local decorBtn = UI.Button {
        text = "装修",
        variant = "secondary",
        height = 42,
        width = 88,
        fontSize = 14,
        fontWeight = "bold",
        borderRadius = 999,
        borderWidth = 1,
        borderColor = COLORS.line,
        backgroundColor = COLORS.surface,
        textColor = COLORS.text,
        onClick = function()
            if ctx.EnterDecorMode then ctx.EnterDecorMode() end
        end,
    }
    -- 两端布局：左侧房间名 + 等级胶囊，右侧装修 + 升级按钮
    return UI.Panel {
        flexDirection = "row", alignItems = "center", gap = 10,
        padding = { 4, 0 },
        children = {
            UI.Panel {
                flexDirection = "row", alignItems = "center", gap = 10, flexGrow = 1,
                children = {
                    UI.Label {
                        text = info.label,
                        fontSize = 17, fontWeight = "bold",
                        fontColor = COLORS.text, flexShrink = 0, maxLines = 1,
                    },
                    chip,
                },
            },
            decorBtn,
            action,
        },
    }
end

--- 房间升级弹窗：升级条件（公司等级 + 资金）+ 升级后效果对比
function M2Pages.OpenRoomUpgradeModal(ctx, roomId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local info = sim.GetRoomUpgradeInfo and sim:GetRoomUpgradeInfo(roomId)
    if not info then
        ctx.SetNotice("该房间暂不支持升级")
        return
    end
    ctx.OpenModal({
        key = "room_upgrade_" .. tostring(roomId),
        title = info.label .. "升级",
        -- 与安排成员/设定目标弹窗一致的版式：fullscreen 尺寸、浅紫圆角卡片、居中标标题
        modalSize = "fullscreen",
        -- 右上角 × 作为唯一关闭手段，底部只留「升级」操作按钮
        showCloseButton = true,
        -- 等级变化行改在 body 内自定义居中展示（subtitle 全局字号偏小，不使用）
        body = function()
            if info.isMax then
                return UI.Panel {
                    gap = 12,
                    children = {
                        UI.Label {
                            text = string.format("等级%d（已满级）", info.level),
                            fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
                            textAlign = "center", width = "100%",
                        },
                        UI.Label {
                            text = "全部效果已解锁。",
                            fontSize = 13, fontWeight = "bold", fontColor = COLORS.muted,
                            textAlign = "center", width = "100%", whiteSpace = "normal",
                        },
                    },
                }
            end
            local levelOk, moneyOk = info.levelOk, info.canAfford
            -- 条件汇总：全达标给绿色确认，否则列出未达标项
            local condText, condColor
            if levelOk and moneyOk then
                condText, condColor = "条件已满足", COLORS.mintText
            else
                local fails = {}
                if not levelOk then table.insert(fails, "公司等级未达标") end
                if not moneyOk then table.insert(fails, "资金不足") end
                condText, condColor = table.concat(fails, " · "), COLORS.coral
            end
            return UI.Panel {
                gap = 12,
                children = {
                    -- 等级变化行：居中放大展示
                    UI.Label {
                        text = string.format("等级%d → 等级%d", info.level, info.nextLevel),
                        fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
                        textAlign = "center", width = "100%",
                    },
                    -- 升级条件卡：两栏信息行（标签左、数值右）
                    UI.Panel {
                        width = "100%", gap = 8, padding = { 14, 14 },
                        borderRadius = 18,
                        backgroundColor = GOAL_SECTION_BG,
                        children = {
                            UI.Label {
                                text = "升级条件",
                                fontSize = 13, fontWeight = "bold", fontColor = COLORS.text,
                                textAlign = "center", width = "100%",
                            },
                            UI.Panel {
                                flexDirection = "row", alignItems = "center", justifyContent = "space-between",
                                width = "100%", gap = 8,
                                children = {
                                    UI.Label { text = "公司等级", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, maxLines = 1 },
                                    UI.Label {
                                        text = string.format("当前 Lv.%d ／ 需 Lv.%d", info.companyLevel, info.needCompanyLevel),
                                        fontSize = 13, fontWeight = "bold",
                                        fontColor = levelOk and COLORS.mintText or COLORS.coral,
                                        flexShrink = 0, maxLines = 1,
                                    },
                                },
                            },
                            UI.Panel {
                                flexDirection = "row", alignItems = "center", justifyContent = "space-between",
                                width = "100%", gap = 8,
                                children = {
                                    UI.Label { text = "升级费用", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, maxLines = 1 },
                                    UI.Label {
                                        text = string.format("%s ／ 持有 %s", FormatNumber(info.fee), FormatNumber(info.cash)),
                                        fontSize = 13, fontWeight = "bold",
                                        fontColor = moneyOk and COLORS.mintText or COLORS.coral,
                                        flexShrink = 0, maxLines = 1,
                                    },
                                },
                            },
                            UI.Label {
                                text = condText,
                                fontSize = 11, fontWeight = "bold",
                                fontColor = condColor,
                                textAlign = "center", width = "100%",
                            },
                        },
                    },
                    -- 升级效果对比卡：每行 名称 + 分隔线 + 当前值 → 新值
                    UI.Panel {
                        width = "100%", gap = 8, padding = { 14, 14 },
                        borderRadius = 18,
                        backgroundColor = GOAL_SECTION_BG,
                        children = (function()
                            local rows = {
                                UI.Label {
                                    text = "升级后效果",
                                    fontSize = 13, fontWeight = "bold", fontColor = COLORS.text,
                                    textAlign = "center", width = "100%",
                                },
                            }
                            for _, row in ipairs(info.effects or {}) do
                                table.insert(rows, UI.Panel {
                                    flexDirection = "row", alignItems = "center", gap = 8,
                                    width = "100%",
                                    children = {
                                        UI.Label { text = row.label, fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, maxLines = 1 },
                                        UI.Panel { flexGrow = 1, flexBasis = 0, height = 1, backgroundColor = COLORS.line },
                                        UI.Label { text = row.current, fontSize = 12, fontColor = COLORS.muted, flexShrink = 0, maxLines = 1 },
                                        UI.Label { text = "→", fontSize = 12, fontColor = COLORS.muted, flexShrink = 0 },
                                        UI.Label { text = row.next, fontSize = 12, fontWeight = "bold", fontColor = COLORS.primary, flexShrink = 0, maxLines = 1 },
                                    },
                                })
                            end
                            return rows
                        end)(),
                    },
                },
            }
        end,
        footer = function(close)
            -- 满级无操作，仅靠右上角 × 关闭
            if info.isMax then
                return nil
            end
            return UI_Footer(ctx, {
                {
                    text = "升级",
                    variant = "primary",
                    disabled = not (info.levelOk and info.canAfford),
                    onClick = function()
                        if not info.levelOk then
                            ctx.SetNotice("公司等级不足：需 Lv." .. tostring(info.needCompanyLevel))
                            return
                        end
                        if not info.canAfford then
                            ctx.SetNotice("资金不足：升级需 " .. FormatNumber(info.fee))
                            return
                        end
                        local ok = run("UpgradeRoom", { roomId = roomId })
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

function M2Pages.BuildRoomActionGrid(ctx, roomId)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local actions = M2Pages.GetRoomActions(ctx, roomId)

    -- 办公室全部使用红色实心按钮；其余房间保留首行主按钮、次行描边按钮的层级。
    local styled = {}
    for index, action in ipairs(actions) do
        local isOffice = roomId == "office"
        local isPrimaryRow = index <= 2
        local isTeal = index == 2
        local bg, fg, borderW, borderC
        if isOffice then
            bg, fg, borderW, borderC = COLORS.primary, COLORS.white, 0, COLORS.primary
        elseif action.full then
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
            textColor = fg,
            borderWidth = borderW,
            borderColor = borderC,
            onClick = action.onClick,
        })
    end

    local rows = {}
    for index, btn in ipairs(styled) do
        local rowIndex = math.ceil(index / 2)
        rows[rowIndex] = rows[rowIndex] or {}
        table.insert(rows[rowIndex], btn)
    end
    local gridChildren = {}
    for _, row in ipairs(rows) do
        table.insert(gridChildren, UI.Panel { flexDirection = "row", gap = 10, children = row })
    end

    local kids = {}
    -- 房间升级行：等级胶囊 + 升级按钮（点击打开升级弹窗）
    local upgradeRow = M2Pages.BuildRoomUpgradeRow(ctx, roomId)
    if upgradeRow then
        table.insert(kids, upgradeRow)
    end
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
    elseif roomId == "lounge" then
        local loungeRoomId = ui.selectedLoungeRoomId or "lounge_1"
        local progress = M2Pages.BuildLoungeProgress(ctx, loungeRoomId)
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

local function StudioGroupFromRoom(sim, zone)
    local occupants = sim.GetRoomOccupants and sim:GetRoomOccupants("studio", zone) or {}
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
    ui.studioRecordGroupId = ui.studioRecordGroupId or (StudioGroupFromRoom(sim, "record") and StudioGroupFromRoom(sim, "record").id)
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
                        local occupants = sim.GetRoomOccupantIds and sim:GetRoomOccupantIds("studio", "record") or {}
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
                            ctx.SetNotice("先把这个团的成员安排进录音棚")
                            return
                        end
                        local function doRecord()
                            local ok = run("StartRecording", { songId = ui.studioRecordSongId })
                            if ok then
                                close()
                                if ctx.Rebuild then ctx.Rebuild() end
                            end
                        end
                        -- 状态警告弹窗：体力/心情低仅提示，不强制拒绝，确认后照常录音
                        local warnings = ConditionService.CollectWarnings(sim.state, occupants)
                        if #warnings > 0 then
                            local lines = {}
                            for _, w in ipairs(warnings) do
                                table.insert(lines, w.name .. "（" .. table.concat(w.reasons, " / ") .. "）")
                            end
                            local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
                            IdolWidgets.Confirm(ctx,
                                "成员状态不佳",
                                "制作室成员状态不佳，录音品质将下降：\n" .. table.concat(lines, "、")
                                    .. "\n\n是否仍继续？",
                                "仍继续", doRecord)
                            return
                        end
                        doRecord()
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
    local song, endsAt, totalSeconds, acceleratedSeconds, startedAt, verb
    if subTab == "mv" then
        verb = "拍摄 MV"
        for _, s in pairs(sim.state.songs or {}) do
            if s.mvState == "shooting" and s.mvEndsAt then
                song = s
                endsAt = s.mvEndsAt
                -- 原始计划总时长（加速不改变）；旧档无 mvTotalSeconds 时回退默认档
                totalSeconds = s.mvTotalSeconds
                    or ((s.mvStartedAt and (s.mvEndsAt - s.mvStartedAt))
                        or ((Catalogs.MV and Catalogs.MV.hours or 6) * Time.HOUR))
                acceleratedSeconds = s.mvAcceleratedSeconds or 0
                startedAt = s.mvStartedAt or now
                break
            end
        end
    else
        verb = "录音"
        for _, s in pairs(sim.state.songs or {}) do
            if s.state == "recording" and s.recordEndsAt then
                song = s
                endsAt = s.recordEndsAt
                -- 原始计划总时长（加速不改变）；旧档无 recordTotalSeconds 时回退默认档
                totalSeconds = s.recordTotalSeconds
                    or ((s.recordStartedAt and (s.recordEndsAt - s.recordStartedAt))
                        or (Catalogs.RECORDING.hours * Time.HOUR))
                acceleratedSeconds = s.recordAcceleratedSeconds or 0
                startedAt = s.recordStartedAt or now
                break
            end
        end
    end
    if not song then return nil end
    local remain = math.max(0, endsAt - now)
    -- 进度 = 已消耗(含累计加速量) / 原始计划总时长
    local progress = Shared.TaskProgress(startedAt, totalSeconds, acceleratedSeconds, now)
    local remainText = Time.FormatDuration(remain)
    -- 样式参考「专辑封套制作」进度条：淡紫卡片 + 紫色胶囊进度条
    return UI.Panel {
        gap = 8,
        padding = 12,
        borderRadius = 16,
        backgroundColor = { 232, 226, 255, 255 },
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
                                fontColor = COLORS.lavenderText,
                                maxLines = 1,
                            },
                            UI.Label {
                                id = "studio_task_remain",
                                text = "剩余 " .. remainText,
                                fontSize = 10,
                                fontColor = COLORS.lavenderText,
                                maxLines = 1,
                            },
                        },
                    },
                    -- 加速按钮：打开加速弹窗选择加速券（录音棚 → recording / 摄影棚 → mv_shooting）
                    UI.Button {
                        text = "加速",
                        variant = "secondary",
                        width = 76,
                        height = 38,
                        fontSize = 13,
                        borderRadius = 19,
                        borderWidth = 1,
                        borderColor = COLORS.lavender,
                        backgroundColor = COLORS.surface,
                        textColor = COLORS.lavenderText,
                        onClick = function()
                            if M2Pages.OpenSpeedUp then
                                M2Pages.OpenSpeedUp(ctx, subTab == "mv" and "mv_shooting" or "recording", song.id)
                            end
                        end,
                    },
                },
            },
            -- 胶囊进度条（参考专辑封套制作样式）：白色轨道底，紫色填充
            UI.ProgressBar {
                id = "studio_task_bar",
                value = progress,
                max = 1,
                height = 10,
                variant = "primary",
                showLabel = false,
                fillColor = COLORS.lavender,
                backgroundColor = COLORS.surface,
                borderWidth = 0,
                borderRadius = 5,
            },
        },
    }
end

-- 摄影棚：选择组合 + 已录音未拍 MV 的专辑曲（主打置顶），确认后 StartMusicVideo
function M2Pages.OpenStudioMvShooting(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    ui.studioMvGroupId = ui.studioMvGroupId or (StudioGroupFromRoom(sim, "mv") and StudioGroupFromRoom(sim, "mv").id)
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
            table.insert(kids, UI.Label { text = "可拍摄曲目（未拍 MV）", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
            if not ui.studioMvGroupId then
                table.insert(kids, UI.Label { text = "先选组合", fontSize = 12, fontColor = COLORS.caption })
            elseif #songs == 0 then
                table.insert(kids, UI.Label { text = "这个团没有可拍摄 MV 的曲目", fontSize = 12, fontColor = COLORS.caption })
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
                        local occupants = sim.GetRoomOccupantIds and sim:GetRoomOccupantIds("studio", "mv") or {}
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
                            ctx.SetNotice("先把这个团的成员安排进摄影棚")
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
