--[[
  RoomsPanel.lua — registers into M2Pages table
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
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
        { id = "studio", label = "录音棚" },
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
            { text = "接节目", hint = "打开节目日程", onClick = function()
                local release
                for _, r in pairs(sim.state.releases) do
                    if r.state == "published" then release = r break end
                end
                if not release then
                    ctx.SetNotice("暂无节目。出道/回归公开后会排出日程。")
                    return
                end
                M2Pages.OpenShowSchedule(ctx, release.id)
            end },
            { text = "已接档期", hint = "查看已报名", onClick = function()
                local release
                for _, r in pairs(sim.state.releases) do
                    if r.state == "published" then release = r break end
                end
                if not release then
                    ctx.SetNotice("当前没有进行中的宣发窗口")
                    return
                end
                M2Pages.OpenShowSchedule(ctx, release.id)
            end },
            { text = "打开组合页", hint = "主经营路径", full = true, onClick = function()
                if ctx.SelectPage then ctx.SelectPage("groups") end
            end },
        }
    elseif roomId == "practice" then
        return {
            { text = "安排人员", hint = "选人练功", onClick = function()
                M2Pages.OpenPracticeAssign(ctx, false)
            end },
            { text = "安排组合", hint = "整团练习", onClick = function()
                M2Pages.OpenPracticeAssign(ctx, true)
            end },
            { text = "练习目标", hint = "唱/舞/台…", onClick = function()
                M2Pages.OpenPracticeAssign(ctx, true)
            end },
            { text = "全体休息", hint = "休息恢复", onClick = function()
                run("StartRest", { hours = 2 })
            end },
        }
    elseif roomId == "studio" then
        return {
            { text = "录曲", hint = "demo → 已录", onClick = function()
                if ctx.SelectPage then ctx.SelectPage("produce") end
                ui.produceSeg = "library"
            end },
            { text = "全体休息", hint = "恢复状态", onClick = function()
                run("StartRest", { hours = 2 })
            end },
        }
    elseif roomId == "classroom" then
        return {
            { text = "雇佣声乐", hint = "老师", onClick = function() run("HireTeacher", { subject = "vocal" }) end },
            { text = "雇佣编舞", hint = "老师", onClick = function() run("HireTeacher", { subject = "dance" }) end },
            { text = "分配到练习室", hint = "每室1名", onClick = function()
                local teacherId
                for id, t in pairs(sim.state.teachers or {}) do
                    if not t.practiceRoomId then teacherId = id break end
                    teacherId = teacherId or id
                end
                if not teacherId then
                    ctx.SetNotice("请先雇佣老师")
                    return
                end
                run("AssignTeacher", { teacherId = teacherId, practiceRoomId = ui.selectedPracticeRoomId or "practice_1" })
            end },
            { text = "制作页班底", hint = "员工列表", full = true, onClick = function()
                ui.produceSeg = "team"
                if ctx.SelectPage then ctx.SelectPage("produce") end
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

function M2Pages.OpenPracticeAssign(ctx, wholeGroup)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    -- 用 ui 表存选择，RefreshModal 可重建
    ui.practiceTarget = ui.practiceTarget or "vocal"
    ui.practiceIntensity = ui.practiceIntensity or "normal"
    ui.practiceHours = ui.practiceHours or 2
    local groups = sim:GetGroups()
    local group = groups[1]
    if ui.selectedGroupId and sim.state.groups[ui.selectedGroupId] then
        group = sim.state.groups[ui.selectedGroupId]
    end

    local function optionRow(label, items, current, onPick)
        local btns = {}
        for _, item in ipairs(items) do
            local id, text = item.id, item.label
            table.insert(btns, UI.Button {
                text = text,
                variant = current == id and "primary" or "secondary",
                height = 34, fontSize = 11, flexGrow = 1, borderWidth = 0, borderRadius = 12,
                onClick = function()
                    onPick(id)
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end,
            })
        end
        return UI.Panel {
            gap = 4,
            children = {
                UI.Label { text = label, fontSize = 11, fontWeight = "bold", fontColor = COLORS.text },
                UI.Panel { flexDirection = "row", gap = 6, children = btns },
            },
        }
    end

    ctx.OpenModal({
        key = "practice_assign",
        title = wholeGroup and "安排组合练习" or "安排人员练习",
        body = function()
            local kids = {
                UI.Label {
                    text = wholeGroup and (group and ("整团：" .. group.name) or "请先建团") or "将安排当前可见成员",
                    fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                },
                optionRow("目标", {
                    { id = "vocal", label = "练唱" },
                    { id = "dance", label = "练舞" },
                    { id = "stage", label = "台风" },
                    { id = "rap", label = "说唱" },
                }, ui.practiceTarget, function(id) ui.practiceTarget = id end),
                optionRow("强度", {
                    { id = "easy", label = "轻松" },
                    { id = "normal", label = "标准" },
                    { id = "hard", label = "特训" },
                }, ui.practiceIntensity, function(id) ui.practiceIntensity = id end),
                optionRow("时长", {
                    { id = 1, label = "1h" },
                    { id = 2, label = "2h" },
                    { id = 4, label = "4h" },
                }, ui.practiceHours, function(id) ui.practiceHours = id end),
            }
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 10, children = kids }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "确认安排",
                    variant = "primary",
                    onClick = function()
                        local target = ui.practiceTarget or "vocal"
                        local intensity = ui.practiceIntensity or "normal"
                        local hours = ui.practiceHours or 2
                        if wholeGroup then
                            if not group then ctx.SetNotice("请先建团") return end
                            run("StartPractice", {
                                groupId = group.id,
                                target = target,
                                intensity = intensity,
                                hours = hours,
                                roomId = ui.selectedPracticeRoomId or "practice_1",
                            })
                        else
                            local ids = {}
                            for _, idol in ipairs(sim:GetIdols()) do
                                table.insert(ids, idol.id)
                            end
                            if #ids == 0 then ctx.SetNotice("没有可安排成员") return end
                            run("StartPractice", {
                                idolIds = ids,
                                groupId = group and group.id or nil,
                                target = target,
                                intensity = intensity,
                                hours = hours,
                                roomId = ui.selectedPracticeRoomId or "practice_1",
                            })
                        end
                        close()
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

    return UI.Panel {
        gap = 8,
        flexGrow = 1,
        children = {
            UI.Panel { gap = 10, flexGrow = 1, children = gridChildren },
        },
    }
end

function M2Pages.BuildRoomsHint(ctx)
    -- 兼容旧调用：房间主 UI 在 main 壳层
    return {
        ctx.UI.Label { text = "请使用房间页下方动作格。", fontSize = 11, fontColor = ctx.COLORS.caption },
    }
end

end
