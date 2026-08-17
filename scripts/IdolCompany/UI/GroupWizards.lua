--[[
  GroupWizards — 建团 / 准备发行 Wizard
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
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

local function FreeIdols(sim)
    local list = {}
    for _, idol in ipairs(sim:GetIdols()) do
        if not idol.groupId then table.insert(list, idol) end
    end
    return list
end

local function IsSelectedMember(id)
    for _, mid in ipairs(ui.createMemberIds) do
        if mid == id then return true end
    end
    return false
end

local function ToggleMember(id)
    if IsSelectedMember(id) then
        local nextIds = {}
        for _, mid in ipairs(ui.createMemberIds) do
            if mid ~= id then table.insert(nextIds, mid) end
        end
        ui.createMemberIds = nextIds
    else
        if #ui.createMemberIds >= 5 then return end
        table.insert(ui.createMemberIds, id)
    end
end

function M2Pages.BuildCreateWizardBody(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local step = ui.createStep
    local kids = {
        UI.Label { text = "步骤 " .. step .. " / 3", fontSize = 10, fontColor = COLORS.caption },
    }

    if step == 1 then
        table.insert(kids, UI.Label { text = "选择成员（1～5）与团名、团风", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal" })
        table.insert(kids, UI.TextField {
            value = ui.createName,
            placeholder = "输入团名",
            height = 40,
            onChange = function(_, value) ui.createName = value or "" end,
        })
        local styleRow = {}
        for _, style in ipairs(Catalogs.STYLES) do
            local sid = style.id
            table.insert(styleRow, UI.Button {
                text = style.label,
                variant = ui.createStyle == sid and "primary" or "secondary",
                height = 36, fontSize = 11, flexGrow = 1,
                onClick = function()
                    ui.createStyle = sid
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end,
            })
        end
        table.insert(kids, UI.Panel { flexDirection = "row", gap = 6, children = styleRow })
        do
            local cards = {}
            for _, idol in ipairs(FreeIdols(sim)) do
                local selected = IsSelectedMember(idol.id)
                local idolId = idol.id
                table.insert(cards, IdolWidgets.IdolCard(ctx, {
                    idol = idol,
                    sim = sim,
                    selected = selected,
                    onClick = function()
                        ToggleMember(idolId)
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                }))
            end
            table.insert(kids, IdolWidgets.IdolCardGrid(ctx, cards, 3))
        end
        if #FreeIdols(sim) == 0 then
            table.insert(kids, UI.Label { text = "没有未入团练习生。", fontSize = 11, fontColor = COLORS.coral })
        end
    elseif step == 2 then
        table.insert(kids, UI.Label { text = "为成员选择担当（可跳过）", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal" })
        for _, idolId in ipairs(ui.createMemberIds) do
            local idol = sim.state.idols[idolId]
            if idol then
                local roleBtns = {}
                for _, r in ipairs({ "leader", "main_vocal", "main_dance", "center", "rap", "visual" }) do
                    ---@type string
                    local rid = r
                    local label = rid
                    for _, def in ipairs(Catalogs.ROLES) do
                        if def.id == rid then
                            ---@type string
                            label = def.label
                        end
                    end
                    table.insert(roleBtns, UI.Button {
                        text = label,
                        variant = ui.createRoles[idolId] == rid and "primary" or "secondary",
                        height = 32, fontSize = 10, width = "48%",
                        onClick = function()
                            ui.createRoles[idolId] = rid
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    })
                end
                table.insert(kids, UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 8,
                    children = {
                        UI.Panel {
                            width = 108,
                            children = {
                                IdolWidgets.IdolCard(ctx, {
                                    idol = idol,
                                    sim = sim,
                                }),
                            },
                        },
                        UI.Panel {
                            flexGrow = 1,
                            flexBasis = 0,
                            flexDirection = "row",
                            flexWrap = "wrap",
                            gap = 6,
                            children = roleBtns,
                        },
                    },
                })
            end
        end
    else
        table.insert(kids, UI.Label { text = "确认组建", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
        table.insert(kids, UI.Label { text = "团名：" .. (ui.createName ~= "" and ui.createName or "（未填）"), fontSize = 12, fontColor = COLORS.text })
        table.insert(kids, UI.Label { text = "团风：" .. Catalogs.StyleLabel(ui.createStyle), fontSize = 12, fontColor = COLORS.text })
        do
            local cards = {}
            for _, idolId in ipairs(ui.createMemberIds) do
                local idol = sim.state.idols[idolId]
                if idol then
                    table.insert(cards, IdolWidgets.IdolCard(ctx, {
                        idol = idol,
                        sim = sim,
                    }))
                end
            end
            table.insert(kids, IdolWidgets.IdolCardGrid(ctx, cards, 3))
        end
    end

    return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
end

function M2Pages.OpenCreateWizard(ctx)
    M2Pages.ResetCreateWizard()
    if ctx.simulation.state.flags.debugSeed and ui.createName == "" then
        ui.createName = "LUMEN ONE"
    end
    local function open()
        ctx.OpenModal({
            key = "create_group",
            title = "组建新组合",
            modalSize = "fullscreen",
            body = function() return M2Pages.BuildCreateWizardBody(ctx) end,
            footer = function(close)
                local leftText = ui.createStep == 1 and "取消" or "上一步"
                local rightText = ui.createStep == 3 and "确认组建" or "下一步"
                return UI_Footer(ctx, {
                    {
                        text = leftText,
                        variant = "secondary",
                        onClick = function()
                            if ui.createStep == 1 then
                                close()
                            else
                                ui.createStep = ui.createStep - 1
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            end
                        end,
                    },
                    {
                        text = rightText,
                        variant = "primary",
                        onClick = function()
                            if ui.createStep == 1 then
                                if #ui.createMemberIds < 1 then
                                    ctx.SetNotice("至少选择 1 名成员")
                                    return
                                end
                                if tostring(ui.createName):gsub("%s+", "") == "" then
                                    ctx.SetNotice("请填写团名")
                                    return
                                end
                                ui.createStep = 2
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            elseif ui.createStep == 2 then
                                ui.createStep = 3
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            else
                                local ok = ctx.RunCommand("CreateGroup", {
                                    name = ui.createName,
                                    memberIds = ui.createMemberIds,
                                    groupStyle = ui.createStyle,
                                    roles = ui.createRoles,
                                })
                                if ok then
                                    close()
                                    local groups = ctx.simulation:GetGroups()
                                    for _, g in ipairs(groups) do
                                        if g.name == ui.createName then
                                            ui.selectedGroupId = g.id
                                            ui.groupsView = "detail"
                                            break
                                        end
                                    end
                                    if #groups > 0 and not ui.selectedGroupId then
                                        ui.selectedGroupId = groups[#groups].id
                                        ui.groupsView = "detail"
                                    end
                                    if ctx.SelectPage then ctx.SelectPage("groups") end
                                end
                            end
                        end,
                    },
                })
            end,
        })
    end
    open()
end

-- ========== 准备发行 4 步 ==========

function M2Pages.BuildReleaseWizardBody(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local step = ui.releaseStep
    local typeDef = Catalogs.ReleaseType(ui.releaseType)
    local kids = {
        UI.Label { text = "步骤 " .. step .. " / 4", fontSize = 10, fontColor = COLORS.caption },
    }

    if step == 1 then
        table.insert(kids, UI.Label { text = "选择发行类型", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
        for _, key in ipairs({ "single", "mini", "full" }) do
            local def = Catalogs.ReleaseType(key)
            local selected = ui.releaseType == key
            table.insert(kids, UI.Button {
                text = string.format("%s%s\n主打1 · B-side %d～%d · 筹备费 %s",
                    selected and "✓ " or "",
                    def.label, def.bsideMin, def.bsideMax, FormatNumber(def.prepFee)),
                variant = selected and "primary" or "secondary",
                height = 64, fontSize = 11,
                onClick = function()
                    ui.releaseType = key
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end,
            })
        end
    elseif step == 2 then
        table.insert(kids, UI.Label { text = "选曲入盘并设置主打", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
        table.insert(kids, UI.Label {
            text = string.format("%s：B-side 需 %d～%d 首（可 0 若为单曲专辑）",
                typeDef.label, typeDef.bsideMin, typeDef.bsideMax),
            fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
        })
        local idle = sim:GetIdleSongs()
        if #idle == 0 then
            table.insert(kids, UI.Label { text = "没有空闲已录曲，无法准备发行。", fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal" })
            table.insert(kids, GhostButton(UI, "去制作页看曲库", function()
                if ctx.CloseModal then ctx.CloseModal() end
                if ctx.SelectPage then ctx.SelectPage("produce") end
            end))
        end
        for _, song in ipairs(idle) do
            local isTitle = ui.releaseTitleSongId == song.id
            local isB = false
            for _, id in ipairs(ui.releaseBsides) do if id == song.id then isB = true end end
            local sid = song.id
            table.insert(kids, UI.Panel {
                padding = 10, gap = 6,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line, borderWidth = 1,
                children = {
                    UI.Label { text = song.title .. " · " .. song.grade, fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
                    UI.Label { text = string.format("质量 %.0f · 唱%d 跳%d 说%d", song.quality, song.performance.vocal, song.performance.dance, song.performance.rap), fontSize = 9, fontColor = COLORS.caption },
                    UI.Panel {
                        flexDirection = "row", gap = 6,
                        children = {
                            UI.Button {
                                text = isTitle and "主打 ✓" or "设为主打",
                                variant = isTitle and "primary" or "secondary",
                                height = 34, fontSize = 10, flexGrow = 1,
                                onClick = function()
                                    ui.releaseTitleSongId = sid
                                    local nextB = {}
                                    for _, id in ipairs(ui.releaseBsides) do
                                        if id ~= sid then table.insert(nextB, id) end
                                    end
                                    ui.releaseBsides = nextB
                                    if ui.releaseTitle == "" then ui.releaseTitle = song.title end
                                    if ctx.RefreshModal then ctx.RefreshModal() end
                                end,
                            },
                            UI.Button {
                                text = isB and "B-side ✓" or "加入 B-side",
                                variant = isB and "primary" or "secondary",
                                height = 34, fontSize = 10, flexGrow = 1,
                                disabled = isTitle,
                                onClick = function()
                                    if isB then
                                        local nextB = {}
                                        for _, id in ipairs(ui.releaseBsides) do
                                            if id ~= sid then table.insert(nextB, id) end
                                        end
                                        ui.releaseBsides = nextB
                                    else
                                        if #ui.releaseBsides >= typeDef.bsideMax then return end
                                        table.insert(ui.releaseBsides, sid)
                                    end
                                    if ctx.RefreshModal then ctx.RefreshModal() end
                                end,
                            },
                        },
                    },
                },
            })
        end
    elseif step == 3 then
        local group = GetGroup(sim, ui.releaseGroupId)
        if not group then
            table.insert(kids, UI.Label { text = "组合丢失", fontSize = 12, fontColor = COLORS.coral })
        else
            if not ui.releaseParts or PartsSum(ui.releaseParts) == 0 then
                ui.releaseParts = EqualParts(group.memberIds)
            end
            table.insert(kids, UI.Label { text = "分配 Part%（合计须 100）", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
            table.insert(kids, GhostButton(UI, "一键均分", function()
                ui.releaseParts = EqualParts(group.memberIds)
                if ctx.RefreshModal then ctx.RefreshModal() end
            end))
            for _, idolId in ipairs(group.memberIds) do
                local idol = sim.state.idols[idolId]
                local percent = ui.releaseParts[idolId] or 0
                local iid = idolId
                table.insert(kids, UI.Panel {
                    gap = 6,
                    children = {
                        IdolWidgets.IdolCard(ctx, {
                            idol = idol,
                            sim = sim,
                            trailing = tostring(percent) .. "%",
                        }),
                        UI.Panel {
                            flexDirection = "row", alignItems = "center", gap = 6,
                            children = {
                                UI.Button {
                                    text = "−",
                                    variant = "secondary", width = 40, height = 36, fontSize = 16,
                                    onClick = function()
                                        ui.releaseParts[iid] = MathUtil.Clamp((ui.releaseParts[iid] or 0) - 1, 0, 100)
                                        if ctx.RefreshModal then ctx.RefreshModal() end
                                    end,
                                },
                                UI.Label { text = tostring(percent) .. "%", width = 48, textAlign = "center", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
                                UI.Button {
                                    text = "+",
                                    variant = "secondary", width = 40, height = 36, fontSize = 16,
                                    onClick = function()
                                        ui.releaseParts[iid] = MathUtil.Clamp((ui.releaseParts[iid] or 0) + 1, 0, 100)
                                        if ctx.RefreshModal then ctx.RefreshModal() end
                                    end,
                                },
                            },
                        },
                    },
                })
            end
            local sum = PartsSum(ui.releaseParts)
            table.insert(kids, UI.Label {
                text = "合计 " .. tostring(sum) .. "% " .. (sum == 100 and "✓" or "（需 100）"),
                fontSize = 12,
                fontColor = sum == 100 and COLORS.mintText or COLORS.coral,
            })
        end
    else
        table.insert(kids, UI.Label { text = "命名 · 窗口 · 费用摘要", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
        table.insert(kids, UI.TextField {
            value = ui.releaseTitle,
            placeholder = "发行计划名称",
            height = 40,
            onChange = function(_, value) ui.releaseTitle = value or "" end,
        })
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
        local group = GetGroup(sim, ui.releaseGroupId)
        local kind = group and group.debuted and "回归公开" or "出道公开"
        table.insert(kids, UI.Label {
            text = string.format("类型 %s · 主打 1 · B-side %d · 窗口 %d 天\n筹备费 %s · 公开后身份：%s",
                typeDef.label, #ui.releaseBsides, ui.releaseWindowDays, FormatNumber(typeDef.prepFee), kind),
            fontSize = 11, fontColor = COLORS.mintText, whiteSpace = "normal",
        })
    end

    return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
end

function M2Pages.OpenReleaseWizard(ctx, groupId)
    M2Pages.ResetReleaseWizard()
    ui.releaseGroupId = groupId
    local group = GetGroup(ctx.simulation, groupId)
    if group then ui.releaseParts = EqualParts(group.memberIds) end
    ctx.OpenModal({
        key = "release_wizard",
        title = "准备发行",
        body = function() return M2Pages.BuildReleaseWizardBody(ctx) end,
        footer = function(close)
            local leftText = ui.releaseStep == 1 and "取消" or "上一步"
            local rightText = ui.releaseStep == 4 and "确认发行计划" or "下一步"
            return UI_Footer(ctx, {
                {
                    text = leftText,
                    variant = "secondary",
                    onClick = function()
                        if ui.releaseStep == 1 then close()
                        else
                            ui.releaseStep = ui.releaseStep - 1
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end
                    end,
                },
                {
                    text = rightText,
                    variant = "primary",
                    onClick = function()
                        local typeDef = Catalogs.ReleaseType(ui.releaseType)
                        if ui.releaseStep == 1 then
                            ui.releaseStep = 2
                        elseif ui.releaseStep == 2 then
                            if not ui.releaseTitleSongId then
                                ctx.SetNotice("请设置主打")
                                return
                            end
                            local b = #ui.releaseBsides
                            if b < typeDef.bsideMin or b > typeDef.bsideMax then
                                ctx.SetNotice(string.format("B-side 数量须在 %d～%d", typeDef.bsideMin, typeDef.bsideMax))
                                return
                            end
                            ui.releaseStep = 3
                        elseif ui.releaseStep == 3 then
                            if MathUtil.Round(PartsSum(ui.releaseParts)) ~= 100 then
                                ctx.SetNotice("Part 合计必须为 100%")
                                return
                            end
                            ui.releaseStep = 4
                        else
                            local ok = ctx.RunCommand("CreateReleasePlan", {
                                groupId = ui.releaseGroupId,
                                type = ui.releaseType,
                                title = ui.releaseTitle,
                                windowDays = ui.releaseWindowDays,
                                titleSongId = ui.releaseTitleSongId,
                                bsideSongIds = ui.releaseBsides,
                                parts = ui.releaseParts,
                            })
                            if ok then
                                close()
                                ui.groupsView = "detail"
                                ui.selectedGroupId = ui.releaseGroupId
                            end
                            return
                        end
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                },
            })
        end,
    })
end


end
