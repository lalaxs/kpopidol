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


-- 房间弹窗（成员选择/休息选择/目标选择，拆分自本文件，见 IdolCompany/UI/RoomsPanelPickers.lua）
require("IdolCompany.UI.RoomsPanelPickers")(M2Pages)
local _roomPickers = M2Pages.RoomsPanelPickers
local GOAL_SECTION_BG = _roomPickers.GOAL_SECTION_BG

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
        detail = remainText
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
                        borderRadius = 10,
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
                        borderRadius = 10,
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
                        borderRadius = 10,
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
        -- 关闭走右上角 X，不再提供 footer 关闭按钮
    })
end

function M2Pages.BuildRoomUpgradeRow(ctx, roomId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local info = sim.GetRoomInfo and sim:GetRoomInfo(roomId)
    if not info then return nil end
    -- 等级胶囊：实心主色（无描边）；满级置灰；升级中显示「当前 → 目标」并保持醒目
    local chipText
    if info.isUpgrading then
        chipText = string.format("Lv.%d → Lv.%d", info.level, info.upgradeTargetLevel or (info.level + 1))
    else
        chipText = "Lv." .. tostring(info.level)
    end
    local chip = UI.Panel {
        flexDirection = "row", alignItems = "center",
        height = 32, padding = { 0, 14 },
        borderRadius = 999, flexShrink = 0,
        backgroundColor = info.isMax and COLORS.disabled
            or (info.isUpgrading and COLORS.lemon or COLORS.primary),
        boxShadow = { { x = 0, y = 3, blur = 8, color = { 255, 90, 122, 60 } } },
        children = {
            UI.Label {
                text = chipText,
                fontSize = 13, fontWeight = "bold",
                fontColor = info.isMax and COLORS.caption or COLORS.white,
                maxLines = 1,
            },
        },
    }
    local action
    if info.isUpgrading then
        -- 升级中：金色胶囊展示「升级中」，点击打开升级弹窗看进度/加速
        action = UI.Button {
            text = "升级中",
            variant = "secondary",
            height = 42,
            width = 108,
            fontSize = 15,
            fontWeight = "bold",
            borderRadius = 12,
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
    elseif info.isMax then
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
            borderRadius = 12,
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
        borderRadius = 12,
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
    -- 重置「升级完成 → 弹窗刷新」防抖标记，每次打开弹窗均可再次触发
    ui.roomUpgradeRefreshed = ui.roomUpgradeRefreshed or {}
    ui.roomUpgradeRefreshed[roomId] = nil
    ctx.OpenModal({
        key = "room_upgrade_" .. tostring(roomId),
        title = info.label .. "升级",
        -- 与安排成员/设定目标弹窗一致的版式：fullscreen 尺寸、浅紫圆角卡片、居中标标题
        modalSize = "fullscreen",
        -- 右上角 × 作为唯一关闭手段，底部只留「升级」操作按钮
        showCloseButton = true,
        -- 等级变化行改在 body 内自定义居中展示（subtitle 全局字号偏小，不使用）
        body = function()
            -- 打开期间升级可能已完成/状态变化：body 重新拉取最新升级信息
            local info = sim.GetRoomUpgradeInfo and sim:GetRoomUpgradeInfo(roomId) or info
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
            -- 升级中：展示进度与剩余时间（卡片底部按钮在 footer 中禁用）
            if info.isUpgrading then
                return UI.Panel {
                    gap = 12,
                    children = {
                        UI.Label {
                            text = string.format("等级%d → 等级%d（升级中）", info.level, info.upgradeTargetLevel or info.nextLevel),
                            fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
                            textAlign = "center", width = "100%",
                        },
                        UI.Panel {
                            width = "100%", gap = 8, padding = { 14, 14 },
                            borderRadius = 18,
                            backgroundColor = GOAL_SECTION_BG,
                            children = {
                                UI.Label {
                                    text = "升级施工中，完成后效果立即生效。",
                                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.muted,
                                    textAlign = "center", width = "100%",
                                },
                                UI.ProgressBar {
                                    id = "room_upgrade_modal_bar",
                                    value = info.upgradeProgress,
                                    max = 1,
                                    height = 10,
                                    variant = "primary",
                                    showLabel = false,
                                    fillColor = COLORS.lemon,
                                    backgroundColor = COLORS.surface,
                                    borderWidth = 0,
                                    borderRadius = 5,
                                },
                                UI.Label {
                                    id = "room_upgrade_modal_remain",
                                    text = "剩余 " .. Time.FormatDuration(info.upgradeRemain),
                                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.lemonText,
                                    textAlign = "center", width = "100%",
                                },
                            },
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
                                    width = "100%",
                                    gap = 4,
                                    children = {
                                        -- 第一行：效果名 + 分隔线（占满整行宽度）
                                        UI.Panel {
                                            flexDirection = "row", alignItems = "center", gap = 8,
                                            width = "100%",
                                            children = {
                                                UI.Label { text = row.label, fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, maxLines = 1 },
                                                UI.Panel { flexGrow = 1, flexBasis = 0, height = 1, backgroundColor = COLORS.line },
                                            },
                                        },
                                        -- 第二行：当前值 → 新值（flexWrap 自动换行，避免长值溢出卡片）
                                        UI.Panel {
                                            flexDirection = "row", flexWrap = "wrap",
                                            alignItems = "center", gap = 6,
                                            width = "100%",
                                            children = {
                                                UI.Label { text = row.current, fontSize = 12, fontColor = COLORS.muted, flexShrink = 0, maxLines = 1 },
                                                UI.Label { text = "→", fontSize = 12, fontColor = COLORS.muted, flexShrink = 0 },
                                                UI.Label { text = row.next, fontSize = 12, fontWeight = "bold", fontColor = COLORS.primary, flexShrink = 0, maxLines = 1 },
                                            },
                                        },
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
            -- 打开期间升级可能已完成/状态变化：footer 重新拉取最新升级信息
            local info = sim.GetRoomUpgradeInfo and sim:GetRoomUpgradeInfo(roomId) or info
            -- 满级无操作，仅靠右上角 × 关闭
            if info.isMax then
                return nil
            end
            -- 升级中：升级按钮禁用（进度展示在 body），可点「加速」弹窗加速
            if info.isUpgrading then
                return UI_Footer(ctx, {
                    {
                        text = "升级中",
                        variant = "primary",
                        disabled = true,
                        onClick = function() end,
                    },
                })
            end
            local submitting = false
            return UI_Footer(ctx, {
                {
                    text = "升级",
                    variant = "primary",
                    disabled = not (info.levelOk and info.canAfford),
                    onClick = function()
                        if submitting then return end
                        if not info.levelOk then
                            ctx.SetNotice("公司等级不足：需 Lv." .. tostring(info.needCompanyLevel))
                            return
                        end
                        if not info.canAfford then
                            ctx.SetNotice("资金不足：升级需 " .. FormatNumber(info.fee))
                            return
                        end
                        submitting = Shared.SubmitCommand(ctx, "UpgradeRoom", { roomId = roomId }, function(success)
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

--- 房间升级进度卡：升级中展示在房间信息栏（类似训练进度条），带就地刷新 id 与加速按钮。
--- label/bar 带 id，供 main.RefreshLiveTexts 就地更新倒计时与进度。
function M2Pages.BuildRoomUpgradeProgress(ctx, roomId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local info = sim.GetRoomUpgradeInfo and sim:GetRoomUpgradeInfo(roomId)
    if not info or not info.isUpgrading then return nil end
    local now = sim.state and sim.state.now or 0
    local remain = math.max(0, (info.upgradeEndsAt or 0) - now)
    local targetLabel = info.upgradeTargetLevel or info.nextLevel
    -- 样式参考训练进度条：淡紫卡片 + 金色升级进度条（升级是「消费」动作，与训练紫色区分）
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
                                text = string.format("升级中 · Lv.%d → Lv.%d", info.level, targetLabel),
                                fontSize = 13,
                                fontWeight = "bold",
                                fontColor = COLORS.lavenderText,
                                maxLines = 1,
                            },
                            UI.Label {
                                id = "room_upgrade_remain",
                                text = "剩余 " .. Time.FormatDuration(remain),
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
                        borderRadius = 10,
                        borderWidth = 1,
                        borderColor = COLORS.lavender,
                        backgroundColor = COLORS.surface,
                        textColor = COLORS.lavenderText,
                        onClick = function()
                            if M2Pages.OpenSpeedUp then
                                M2Pages.OpenSpeedUp(ctx, "room_upgrade", roomId)
                            end
                        end,
                    },
                },
            },
            -- 金色胶囊进度条：加速后进度即时前移
            UI.ProgressBar {
                id = "room_upgrade_bar",
                value = info.upgradeProgress,
                max = 1,
                height = 10,
                variant = "primary",
                showLabel = false,
                fillColor = COLORS.lemon,
                backgroundColor = COLORS.surface,
                borderWidth = 0,
                borderRadius = 5,
            },
        },
    }
end

function M2Pages.BuildRoomActionGrid(ctx, roomId)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local actions = M2Pages.GetRoomActions(ctx, roomId)

    -- 办公室全部使用深色实心按钮（与顶部资源栏底图同色）；其余房间保留首行主按钮、次行描边按钮的层级。
    local styled = {}
    for index, action in ipairs(actions) do
        local isOffice = roomId == "office"
        local isPrimaryRow = index <= 2
        local isTeal = index == 2
        local bg, fg, borderW, borderC
        if isOffice then
            bg, fg, borderW, borderC = COLORS.topbar, COLORS.white, 0, COLORS.topbar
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
            borderRadius = 12,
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
    -- 升级进度条：升级中显示在房间信息栏（带加速按钮），所有房间通用
    local upgradeProgress = M2Pages.BuildRoomUpgradeProgress(ctx, roomId)
    if upgradeProgress then
        table.insert(kids, upgradeProgress)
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
    -- 录音费随歌曲+专辑造价波动（时长随制作室等级缩短）；未选曲时不展示费用
    local RoomService = require("IdolCompany.Domain.RoomService")
    local recHours = RoomService.RecordHours(sim.state)
    local function CurrentRecFee()
        local song = ui.studioRecordSongId and sim.state.songs[ui.studioRecordSongId]
        if not song then return nil end
        return Catalogs.RecordingFee(song, sim.state)
    end
    local function RecFeeText()
        local fee = CurrentRecFee()
        if not fee then
            return "请先选择曲目查看录音费"
        end
        return string.format("录音费 ¥%s · 预计 %s", FormatNumber(fee), Time.FormatHours(recHours))
    end
    ui.studioRecordGroupId = ui.studioRecordGroupId or (StudioGroupFromRoom(sim, "record") and StudioGroupFromRoom(sim, "record").id)
    ui.studioRecordSongId = nil
    ctx.OpenModal({
        key = "studio_record",
        title = "录音",
        -- fullscreen：宽 90% / 高上限 90% 屏高；
        -- modalMinHeightRatio：内容不足时弹窗至少撑到 65% 屏高（内容超出则自然滚动）
        modalSize = "fullscreen",
        modalMinHeightRatio = 0.65,
        -- 关闭走 footer 的「取消」按钮，右上角不再显示关闭图标
        showCloseButton = false,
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
                        UI.Label {
                            text = "录音费 ¥" .. FormatNumber(Catalogs.RecordingFee(song, sim.state)),
                            fontSize = 11, fontWeight = "bold", fontColor = COLORS.primary,
                        },
                    },
                })
            end
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
        end,
        footer = function(close)
            local submitting = false
            -- 未选曲时不显示费用（选中后按钮文案带出录音费）
            local recordFee = CurrentRecFee()
            -- 底部信息排：选曲后显示录音费与预计时长，未选曲时显示说明文案
            local infoBar = UI.Panel {
                width = "100%",
                padding = { 4, 0 },
                alignItems = "center",
                justifyContent = "center",
                children = {
                    UI.Label {
                        text = recordFee and RecFeeText() or "录音完成后曲目进入专辑，可用于组盘发行",
                        fontSize = 12,
                        fontWeight = recordFee and "bold" or "normal",
                        fontColor = recordFee and COLORS.primary or COLORS.caption,
                        textAlign = "center",
                    },
                },
            }
            return UI.Panel {
                width = "100%",
                flexDirection = "column",
                gap = 2,
                children = {
                    infoBar,
                    UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "开始录音",
                    variant = "primary",
                    onClick = function()
                        if submitting then return end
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
                            -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                            submitting = Shared.SubmitCommand(ctx, "StartRecording", { songId = ui.studioRecordSongId }, function(success)
                                submitting = false
                                if success then
                                    close()
                                    if ctx.Rebuild then ctx.Rebuild() end
                                end
                            end)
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
                },
            }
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
                        borderRadius = 10,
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
    -- 拍摄费随歌曲+专辑造价波动（时长随制作室等级缩短）；未选曲时不展示费用
    local RoomService = require("IdolCompany.Domain.RoomService")
    local mvHours = RoomService.MvHours(sim.state)
    local function CurrentMvFee()
        local song = ui.studioMvSongId and sim.state.songs[ui.studioMvSongId]
        if not song then return nil end
        return Catalogs.MvFee(song, sim.state)
    end
    local function MvFeeText()
        local fee = CurrentMvFee()
        if not fee then
            return "请先选择曲目查看拍摄费"
        end
        return string.format("拍摄费 ¥%s · 预计 %s", FormatNumber(fee), Time.FormatHours(mvHours))
    end
    ui.studioMvGroupId = ui.studioMvGroupId or (StudioGroupFromRoom(sim, "mv") and StudioGroupFromRoom(sim, "mv").id)
    ui.studioMvSongId = nil
    ctx.OpenModal({
        key = "studio_mv",
        title = "拍摄 MV",
        body = function()
            local kids = {
                UI.Panel {
                    padding = 10,
                    gap = 2,
                    borderRadius = 12,
                    backgroundColor = COLORS.chip or COLORS.surfacePink,
                    children = {
                        UI.Label { text = MvFeeText(), fontSize = 12, fontWeight = "bold", fontColor = COLORS.primary, textAlign = "center" },
                        UI.Label { text = "主打曲必拍；MV 就绪后专辑可公开发行", fontSize = 10, fontColor = COLORS.caption, textAlign = "center" },
                    },
                },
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
                        UI.Label {
                            text = "拍摄费 ¥" .. FormatNumber(Catalogs.MvFee(song, sim.state)),
                            fontSize = 11, fontWeight = "bold", fontColor = COLORS.primary, maxLines = 1,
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
            local submitting = false
            -- 未选曲时不显示费用（选中后按钮文案带出拍摄费）
            local mvFee = CurrentMvFee()
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = mvFee and ("开始拍摄 · ¥" .. FormatNumber(mvFee)) or "开始拍摄",
                    variant = "primary",
                    onClick = function()
                        if submitting then return end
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
                        submitting = Shared.SubmitCommand(ctx, "StartMusicVideo", { songId = ui.studioMvSongId }, function(success)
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

end
