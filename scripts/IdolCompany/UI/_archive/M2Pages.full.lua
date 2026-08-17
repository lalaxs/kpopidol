--[[
  原型对标 UI：组合 Wizard / 筹备 LIVE / 薄页形态
  规范见对话「对标原型：UI 与交互设计规范」
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")

local M2Pages = {}

-- 跨帧 UI 状态（Build 会重建控件树，状态放这里）
local ui = {
    groupsView = "list", -- list | detail
    selectedGroupId = nil,
    produceSeg = "library", -- team | inspire | library
    rankSeg = "fans", -- fans | stage | promo
    debugOpen = false,
    roomTab = "office",
    showWeekday = nil, -- 0-6 or nil=all
    createStep = 1,
    createMemberIds = {},
    createName = "",
    createStyle = "pure",
    createRoles = {},
    releaseStep = 1,
    releaseGroupId = nil,
    releaseType = "single",
    releaseTitleSongId = nil,
    releaseBsides = {},
    releaseParts = {},
    releaseTitle = "",
    releaseWindowDays = 3,
    toast = nil,
    toastUntil = 0,
}

function M2Pages.GetUI()
    return ui
end

function M2Pages.ResetCreateWizard()
    ui.createStep = 1
    ui.createMemberIds = {}
    ui.createName = ""
    ui.createStyle = "pure"
    ui.createRoles = {}
end

function M2Pages.ResetReleaseWizard()
    ui.releaseStep = 1
    ui.releaseGroupId = nil
    ui.releaseType = "single"
    ui.releaseTitleSongId = nil
    ui.releaseBsides = {}
    ui.releaseParts = {}
    ui.releaseTitle = ""
    ui.releaseWindowDays = 3
end

local function FormatNumber(value)
    value = tonumber(value) or 0
    local abs = math.abs(value)
    if abs >= 10000 then return string.format("%.1f万", value / 10000) end
    return tostring(MathUtil.Round(value))
end

local function FormLabel(form)
    if form == "solo" then return "Solo"
    elseif form == "girl" then return "女团"
    elseif form == "boy" then return "男团"
    elseif form == "mixed" then return "混团"
    end
    return tostring(form or "")
end

local function PrepAvg(release)
    if not release or not release.prep then return 0 end
    return ((release.prep.vocal or 0) + (release.prep.dance or 0)) / 2
end

local function TraitText(traits)
    local labels = {}
    for _, id in ipairs(traits or {}) do
        table.insert(labels, Catalogs.TraitLabel(id))
    end
    return #labels > 0 and table.concat(labels, "、") or "无"
end

local function EqualParts(memberIds)
    local parts = {}
    local n = #memberIds
    if n == 0 then return parts end
    local base = math.floor(100 / n)
    local remain = 100 - base * n
    for index, idolId in ipairs(memberIds) do
        parts[idolId] = base + (index <= remain and 1 or 0)
    end
    return parts
end

local function PartsSum(parts)
    local sum = 0
    for _, v in pairs(parts or {}) do sum = sum + (tonumber(v) or 0) end
    return sum
end

local function Chip(UI, COLORS, text, selected)
    return UI.Panel {
        padding = { 4, 8 },
        backgroundColor = selected and COLORS.primary or COLORS.chip,
        borderColor = selected and COLORS.primaryPressed or COLORS.line,
        borderWidth = 1,
        children = {
            UI.Label {
                text = text,
                fontSize = 9,
                fontWeight = "bold",
                fontColor = selected and COLORS.white or COLORS.text,
                maxLines = 1,
            },
        },
    }
end

local function Hero(UI, COLORS, PANEL_SHADOW, title, subtitle, ctaText, onCta)
    local kids = {
        UI.Label { text = title, fontSize = 18, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
    }
    if subtitle and subtitle ~= "" then
        table.insert(kids, UI.Label { text = subtitle, fontSize = 10, fontColor = COLORS.heroSub, whiteSpace = "normal" })
    end
    if ctaText and onCta then
        table.insert(kids, UI.Button {
            text = ctaText,
            variant = "primary",
            height = 44,
            fontSize = 12,
            onClick = onCta,
        })
    end
    return UI.Panel {
        padding = 14,
        gap = 8,
        backgroundColor = COLORS.hero,
        borderColor = COLORS.line,
        borderWidth = 1,
        boxShadow = PANEL_SHADOW,
        children = kids,
    }
end

local function CtaButton(UI, text, onClick, disabled)
    return UI.Button {
        text = text,
        variant = "primary",
        height = 48,
        fontSize = 13,
        disabled = disabled == true,
        onClick = onClick,
    }
end

local function GhostButton(UI, text, onClick, disabled)
    return UI.Button {
        text = text,
        variant = "secondary",
        height = 40,
        fontSize = 11,
        disabled = disabled == true,
        onClick = onClick,
    }
end

local function SectionLead(UI, COLORS, title, lead)
    return UI.Panel {
        gap = 2,
        children = {
            UI.Label { text = title, fontSize = 18, fontWeight = "bold", fontColor = COLORS.text },
            UI.Label { text = lead, fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
        },
    }
end

local function ProgressRow(UI, COLORS, label, value)
    value = MathUtil.Clamp(tonumber(value) or 0, 0, 100)
    return UI.Panel {
        gap = 4,
        children = {
            UI.Label { text = label .. "  " .. string.format("%.0f%%", value), fontSize = 11, fontWeight = "bold", fontColor = COLORS.text },
            UI.ProgressBar {
                value = value / 100,
                max = 1,
                height = 12,
                variant = "primary",
                showLabel = false,
                backgroundColor = COLORS.disabled,
                borderColor = COLORS.line,
                borderWidth = 1,
            },
        },
    }
end

local function UI_Footer(ctx, buttons)
    local UI = ctx.UI
    local kids = {}
    for _, btn in ipairs(buttons or {}) do
        table.insert(kids, UI.Button {
            text = btn.text,
            variant = btn.variant or "secondary",
            flexGrow = 1,
            height = 44,
            fontSize = 12,
            disabled = btn.disabled == true,
            onClick = btn.onClick,
        })
    end
    return UI.Panel {
        flexDirection = "row",
        gap = 8,
        padding = { 8, 0 },
        children = kids,
    }
end

local function GetGroup(sim, groupId)
    return groupId and sim.state.groups[groupId] or nil
end

local function MemberNames(sim, group)
    local names = {}
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = sim.state.idols[idolId]
        if idol then table.insert(names, idol.name) end
    end
    return names
end

local function ReleaseStatusChip(release, group)
    if not release then
        return group.debuted and "可回归" or "可出道"
    end
    if release.state == "preparing" then return "发行筹备"
    elseif release.state == "published" then return "宣发中"
    elseif release.state == "ended" then return "已结算"
    end
    return release.state or ""
end

-- ========== 偶像档案 ==========

function M2Pages.BuildIdolProfileBody(ctx, idolId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local idol = sim.state.idols[idolId]
    if not idol then
        return UI.Label { text = "成员不存在", fontSize = 12, fontColor = COLORS.coral }
    end
    local group = idol.groupId and sim.state.groups[idol.groupId]
    return UI.ScrollView {
        flexGrow = 1, scrollY = true, gap = 8,
        children = {
            UI.Label { text = idol.name, fontSize = 20, fontWeight = "bold", fontColor = COLORS.text, textAlign = "center" },
            UI.Label {
                text = (idol.gender == "M" and "男" or "女") .. " · 房间 " .. tostring(idol.roomId or "-") .. (group and (" · " .. group.name) or " · 未入团"),
                fontSize = 11, fontColor = COLORS.caption, textAlign = "center", whiteSpace = "normal",
            },
            UI.Label { text = "特质 " .. TraitText(idol.traits), fontSize = 11, fontColor = COLORS.mintText, textAlign = "center", whiteSpace = "normal" },
            UI.Label { text = "个人属性 · 八维", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
            UI.Label {
                text = string.format("外貌%d  演唱%d  舞蹈%d  台风%d\n说唱%d  情商%d  智商%d  创作%d",
                    idol.stats.looks, idol.stats.vocal, idol.stats.dance, idol.stats.stage,
                    idol.stats.rap, idol.stats.eq, idol.stats.iq, idol.stats.creative),
                fontSize = 11, fontColor = COLORS.text, whiteSpace = "normal",
            },
            UI.Label { text = "风格  " .. Catalogs.StyleLabel(idol.style), fontSize = 11, fontColor = COLORS.text },
            UI.Label {
                text = string.format("状态  健康%.0f  心情%.0f  体力%.0f",
                    idol.condition.health, idol.condition.mood, idol.condition.stamina),
                fontSize = 11, fontColor = COLORS.text, whiteSpace = "normal",
            },
            UI.Label {
                text = "日薪 " .. FormatNumber(idol.dailySalary) .. " · 个人粉 " .. FormatNumber(idol.personalFans),
                fontSize = 11, fontColor = COLORS.caption,
            },
        },
    }
end

function M2Pages.OpenIdolProfile(ctx, idolId)
    if not ctx.OpenModal then return end
    ctx.OpenModal({
        key = "idol_profile",
        title = "偶像档案",
        subtitle = "只读 · 不在此管理行程",
        body = function() return M2Pages.BuildIdolProfileBody(ctx, idolId) end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "关闭", variant = "secondary", onClick = close },
            })
        end,
    })
end

function M2Pages.Confirm(ctx, title, subtitle, confirmText, onConfirm)
    if not ctx.OpenModal then return end
    ctx.OpenModal({
        key = "confirm",
        title = title,
        subtitle = subtitle,
        body = function()
            return ctx.UI.Label {
                text = subtitle or "",
                fontSize = 12,
                fontColor = ctx.COLORS.text,
                whiteSpace = "normal",
            }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "再想想", variant = "secondary", onClick = close },
                {
                    text = confirmText or "确认",
                    variant = "primary",
                    onClick = function()
                        close()
                        if onConfirm then onConfirm() end
                    end,
                },
            })
        end,
    })
end

-- ========== 节目日程 ==========

function M2Pages.BuildShowScheduleBody(ctx, releaseId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local release = sim.state.releases[releaseId]
    if not release or not release.promo then
        return UI.Label { text = "暂无节目。出道/回归公开后会排出日程。", fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal" }
    end

    local weekLabels = { [0] = "日", [1] = "一", [2] = "二", [3] = "三", [4] = "四", [5] = "五", [6] = "六" }
    local pills = {
        UI.Button {
            text = "全部",
            variant = ui.showWeekday == nil and "primary" or "secondary",
            height = 32, fontSize = 10, width = 52,
            onClick = function()
                ui.showWeekday = nil
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
        },
    }
    for d = 0, 6 do
        local day = d
        table.insert(pills, UI.Button {
            text = "周" .. weekLabels[day],
            variant = ui.showWeekday == day and "primary" or "secondary",
            height = 32, fontSize = 10, width = 48,
            onClick = function()
                ui.showWeekday = day
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
        })
    end

    local rows = {
        UI.Panel { flexDirection = "row", gap = 4, children = pills },
    }
    local any = false
    for _, show in ipairs(release.promo.shows or {}) do
        local wd = Time.Weekday(show.startAt)
        if ui.showWeekday == nil or ui.showWeekday == wd then
            any = true
            local status = show.status
            local action
            if status == "open" then
                action = UI.Button {
                    text = "报名",
                    variant = "primary", height = 36, fontSize = 11, width = 72,
                    onClick = function()
                        run("BookShow", { releaseId = release.id, showId = show.id })
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                }
            elseif status == "booked" then
                action = UI.Button {
                    text = "放弃",
                    variant = "secondary", height = 36, fontSize = 11, width = 72,
                    onClick = function()
                        run("CancelBooking", { releaseId = release.id, showId = show.id })
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                }
            else
                action = UI.Label { text = status == "done" and "已结算" or status, fontSize = 10, fontColor = COLORS.caption, width = 72, textAlign = "center" }
            end
            table.insert(rows, UI.Panel {
                padding = 10, gap = 4,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line, borderWidth = 1,
                children = {
                    UI.Panel {
                        flexDirection = "row", alignItems = "center", gap = 8,
                        children = {
                            UI.Panel {
                                flexGrow = 1, gap = 2,
                                children = {
                                    UI.Label { text = Time.FormatClock(show.startAt), fontSize = 10, fontColor = COLORS.caption },
                                    UI.Label { text = show.name, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                                    UI.Label {
                                        text = string.format("%s · 难度%d · 报名费 %s",
                                            show.category == "music_show" and "打歌" or (show.category == "radio" and "电台" or "综艺"),
                                            show.difficulty or 0,
                                            FormatNumber(show.fee)),
                                        fontSize = 9, fontColor = COLORS.caption, whiteSpace = "normal",
                                    },
                                },
                            },
                            action,
                        },
                    },
                },
            })
        end
    end
    if not any then
        table.insert(rows, UI.Label { text = "暂无节目。出道/回归公开后会排出日程。", fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal" })
    end
    return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = rows }
end

function M2Pages.OpenShowSchedule(ctx, releaseId)
    ui.showWeekday = nil
    ctx.OpenModal({
        key = "show_schedule",
        title = "节目日程",
        subtitle = "按星期查看 · 报名需付费 · 同时最多 3 档",
        body = function() return M2Pages.BuildShowScheduleBody(ctx, releaseId) end,
        footer = function(close)
            return UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
        end,
    })
end

function M2Pages.OpenSummary(ctx, release)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local s = release.summary or {}
    local kindLabel = s.kind == "debut" and "出道" or (s.kind == "comeback" and "回归" or "宣发")
    ctx.OpenModal({
        key = "promo_summary",
        title = "宣发结算",
        subtitle = kindLabel .. " · 《" .. (s.titleSongName ~= "" and s.titleSongName or release.title) .. "》",
        body = function()
            local kids = {
                UI.Label {
                    text = string.format("%s · %s · 窗口 %d 天",
                        s.groupName ~= "" and s.groupName or "组合",
                        s.grade ~= "" and ("评级 " .. s.grade) or "双轨总结",
                        s.windowDays or release.windowDays or 0),
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal",
                },
                UI.Label {
                    text = string.format("舞台轨  打歌 %d · 一位 %d · 涨粉 %s · 热度 %s",
                        s.sessions or 0, s.numberOnes or 0,
                        FormatNumber(s.stageFans or 0), FormatNumber(s.heat or 0)),
                    fontSize = 12, fontColor = COLORS.mintText, whiteSpace = "normal",
                },
                UI.Label {
                    text = string.format("销量轨  销量 %s · 收入 %s",
                        FormatNumber(s.sales or 0), FormatNumber(s.revenue or 0)),
                    fontSize = 12, fontColor = COLORS.text, whiteSpace = "normal",
                },
                UI.Label {
                    text = string.format("估算成本 %s · 净利 %s",
                        FormatNumber(s.costEst or 0), FormatNumber(s.net or 0)),
                    fontSize = 12, fontWeight = "bold",
                    fontColor = (s.net or 0) >= 0 and COLORS.mintText or COLORS.primaryPressed,
                    whiteSpace = "normal",
                },
            }
            if type(s.members) == "table" and #s.members > 0 then
                table.insert(kids, UI.Label { text = "成员简表", fontSize = 11, fontWeight = "bold", fontColor = COLORS.text })
                for _, m in ipairs(s.members) do
                    table.insert(kids, UI.Label {
                        text = string.format("· %s  Part %d%%  个人粉 %s", m.name, m.part or 0, FormatNumber(m.personalFans or 0)),
                        fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                    })
                end
            end
            if type(s.comments) == "table" and #s.comments > 0 then
                table.insert(kids, UI.Label { text = "粉丝热评", fontSize = 11, fontWeight = "bold", fontColor = COLORS.text })
                for i, line in ipairs(s.comments) do
                    if i > 5 then break end
                    table.insert(kids, UI.Label {
                        text = "「" .. tostring(line) .. "」",
                        fontSize = 11, fontColor = COLORS.mintText, whiteSpace = "normal",
                    })
                end
            end
            table.insert(kids, UI.Label {
                text = "结束原因：" .. tostring(s.reason or ""),
                fontSize = 10, fontColor = COLORS.caption,
            })
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
        end,
        footer = function(close)
            return UI_Footer(ctx, { { text = "知道了", variant = "primary", onClick = close } })
        end,
    })
end

-- ========== 建团 Wizard ==========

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
        for _, idol in ipairs(FreeIdols(sim)) do
            local selected = IsSelectedMember(idol.id)
            local idolId = idol.id
            table.insert(kids, UI.Button {
                text = (selected and "✓ " or "") .. idol.name .. " · " .. Catalogs.StyleLabel(idol.style),
                variant = selected and "primary" or "secondary",
                height = 40, fontSize = 11,
                onClick = function()
                    ToggleMember(idolId)
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end,
            })
        end
        if #FreeIdols(sim) == 0 then
            table.insert(kids, UI.Label { text = "没有未入团练习生。", fontSize = 11, fontColor = COLORS.coral })
        end
    elseif step == 2 then
        table.insert(kids, UI.Label { text = "为成员贴担当标签（可跳过，仅参考）", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal" })
        for _, idolId in ipairs(ui.createMemberIds) do
            local idol = sim.state.idols[idolId]
            if idol then
                local role = ui.createRoles[idolId] or "—"
                table.insert(kids, UI.Label { text = idol.name .. " · 当前 " .. role, fontSize = 11, fontColor = COLORS.text })
                local roleBtns = {}
                for _, r in ipairs({ "leader", "main_vocal", "main_dance", "center", "rap", "visual" }) do
                    local rid = r
                    local label = rid
                    for _, def in ipairs(Catalogs.ROLES) do
                        if def.id == rid then label = def.label end
                    end
                    table.insert(roleBtns, UI.Button {
                        text = label,
                        variant = ui.createRoles[idolId] == rid and "primary" or "secondary",
                        height = 32, fontSize = 9, flexGrow = 1,
                        onClick = function()
                            ui.createRoles[idolId] = rid
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    })
                end
                table.insert(kids, UI.Panel { flexDirection = "row", gap = 4, children = roleBtns })
            end
        end
    else
        local names = {}
        for _, idolId in ipairs(ui.createMemberIds) do
            local idol = sim.state.idols[idolId]
            if idol then table.insert(names, idol.name) end
        end
        table.insert(kids, UI.Label { text = "确认组建", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
        table.insert(kids, UI.Label { text = "团名：" .. (ui.createName ~= "" and ui.createName or "（未填）"), fontSize = 12, fontColor = COLORS.text })
        table.insert(kids, UI.Label { text = "团风：" .. Catalogs.StyleLabel(ui.createStyle), fontSize = 12, fontColor = COLORS.text })
        table.insert(kids, UI.Label { text = "成员：" .. table.concat(names, "、"), fontSize = 12, fontColor = COLORS.mintText, whiteSpace = "normal" })
        table.insert(kids, UI.Label { text = "人数 " .. #ui.createMemberIds .. " · 形态将自动判定", fontSize = 10, fontColor = COLORS.caption })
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
            subtitle = "3 步完成 · 人数上限 5",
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
                    flexDirection = "row", alignItems = "center", gap = 6,
                    children = {
                        UI.Label { text = (idol and idol.name or iid), flexGrow = 1, fontSize = 12, fontColor = COLORS.text, maxLines = 1 },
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
        subtitle = "4 步完成 · 确认后进入发行筹备",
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

-- ========== 组合页 ==========

local function BuildGroupList(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local contention = sim:GetContentionStatus()
    local children = {
        SectionLead(UI, COLORS, "组合", "多团并行 · 准备发行 · 主打备战"),
        Hero(UI, COLORS, PANEL_SHADOW, "组合工作室",
            string.format("%s · 团 %d · 发行中 %d · 练习中 %d 人",
                contention.message or "",
                contention.groupCount or 0,
                contention.activeReleases or 0,
                contention.training or 0),
            "组建新组合", function()
                M2Pages.OpenCreateWizard(ctx)
            end),
    }

    local groups = sim:GetGroups()
    if #groups == 0 then
        table.insert(children, UI.Panel {
            padding = 14, gap = 6,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
            children = {
                UI.Label { text = "还没有组合", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                UI.Label { text = "点上方「组建新组合」开始。调试种子也可在报告页展开调试入口。", fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
            },
        })
        return children
    end

    for _, group in ipairs(groups) do
        local release = sim:GetActiveRelease(group.id)
        local names = MemberNames(sim, group)
        local gid = group.id
        local releaseHint = "空档"
        if release then
            if release.state == "preparing" then
                releaseHint = string.format("筹备 %.0f%%", PrepAvg(release))
            elseif release.state == "published" then
                releaseHint = "宣发中"
            end
        end
        -- 整卡进入：卡片信息 + 单一「进入」主按钮（禁止列表三按钮）
        table.insert(children, UI.Panel {
            padding = 12, gap = 8,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
            boxShadow = PANEL_SHADOW,
            children = {
                UI.Panel {
                    flexDirection = "row", gap = 6, children = {
                        Chip(UI, COLORS, FormLabel(group.form), false),
                        Chip(UI, COLORS, releaseHint, release ~= nil),
                        Chip(UI, COLORS, Catalogs.StyleLabel(group.groupStyle), false),
                        Chip(UI, COLORS, group.debuted and "已出道" or "未出道", group.debuted),
                        Chip(UI, COLORS, ReleaseStatusChip(release, group), release ~= nil),
                    },
                },
                UI.Label { text = group.name, fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
                UI.Label {
                    text = table.concat(names, " · ") .. "  ·  粉 " .. FormatNumber(group.groupFans) .. "  ·  化学反应 " .. tostring(group.chemistry),
                    fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                },
                UI.Button {
                    text = "进入 →",
                    variant = "primary",
                    height = 40,
                    fontSize = 12,
                    onClick = function()
                        ui.selectedGroupId = gid
                        ui.groupsView = "detail"
                        if ctx.Rebuild then ctx.Rebuild() end
                    end,
                },
            },
        })
    end
    return children
end

local function BuildPrepCard(ctx, group, release)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local avg = PrepAvg(release)
    local canPublish = avg >= 40
    local titleSong = sim.state.songs[release.titleSongId]
    local publishLabel = group.debuted and "回归公开" or "出道公开"
    local kids = {
        UI.Label { text = "发行筹备", fontSize = 12, fontWeight = "bold", fontColor = COLORS.lemonText },
        UI.Label { text = "《" .. release.title .. "》 · " .. (titleSong and titleSong.title or "主打"), fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
        ProgressRow(UI, COLORS, "演唱训练筹备", release.prep.vocal or 0),
        ProgressRow(UI, COLORS, "舞蹈筹备", release.prep.dance or 0),
        UI.Label {
            text = string.format("准备度 %.0f%% · 门槛 40%% · 窗口 %d 天", avg, release.windowDays or 0),
            fontSize = 11,
            fontColor = canPublish and COLORS.mintText or COLORS.coral,
        },
        CtaButton(UI, canPublish and (publishLabel .. "！！") or (publishLabel .. "（未达 40%）"), function()
            if not canPublish then return end
            M2Pages.Confirm(ctx, publishLabel, "确认后进入宣发窗口，歌曲将占用不可回库。", publishLabel .. "！！", function()
                run("PublishRelease", { releaseId = release.id })
            end)
        end, not canPublish),
        GhostButton(UI, "去练主打", function()
            if ctx.SelectRoom then ctx.SelectRoom("practice") end
            if ctx.SelectPage then ctx.SelectPage("rooms") end
        end),
        GhostButton(UI, "取消发行计划", function()
            M2Pages.Confirm(ctx, "取消发行计划", "仅筹备阶段可取消。将退回 50% 筹备费，曲目回库。", "确认取消", function()
                run("CancelReleasePlan", { releaseId = release.id })
            end)
        end),
    }
    -- Part 列表
    local partLines = {}
    for idolId, percent in pairs(release.parts or {}) do
        local idol = sim.state.idols[idolId]
        table.insert(partLines, string.format("%s %d%%", idol and idol.name or idolId, percent))
    end
    if #partLines > 0 then
        table.insert(kids, 3, UI.Label { text = "Part  " .. table.concat(partLines, " · "), fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" })
    end
    return UI.Panel {
        padding = 12, gap = 8,
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line, borderWidth = 1,
        children = kids,
    }
end

local function BuildLiveCard(ctx, group, release)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local remain = math.max(0, (release.windowEndsAt or sim.state.now) - sim.state.now)
    local promo = release.promo
    return UI.Panel {
        gap = 8,
        children = {
            UI.Panel {
                padding = 12, gap = 6,
                backgroundColor = COLORS.hero,
                borderColor = COLORS.line, borderWidth = 1,
                children = {
                    UI.Label { text = "RELEASE LIVE", fontSize = 10, fontWeight = "bold", fontColor = COLORS.primary },
                    UI.Label { text = "《" .. release.title .. "》", fontSize = 16, fontWeight = "bold", fontColor = COLORS.white },
                    UI.Label {
                        text = string.format("剩余 %s · 舞台粉 %s · 销量 %s · 一位 %d",
                            Time.FormatDuration(remain),
                            FormatNumber(promo.stage.fanGain or 0),
                            FormatNumber(promo.sales.units or 0),
                            promo.stage.numberOnes or 0),
                        fontSize = 10, fontColor = COLORS.heroSub, whiteSpace = "normal",
                    },
                },
            },
            UI.Panel {
                padding = 12, gap = 6,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line, borderWidth = 1,
                children = {
                    UI.Label { text = "双轨看板", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
                    UI.Label {
                        text = string.format("销量轨  销量 %s · 收入 %s\n舞台轨  打歌 %d · 热度 %.0f · B-side %d",
                            FormatNumber(promo.sales.units), FormatNumber(promo.sales.revenue),
                            promo.stage.sessions or 0, promo.stage.heat or 0, #(release.bsideSongIds or {})),
                        fontSize = 11, fontColor = COLORS.mintText, whiteSpace = "normal",
                    },
                    UI.Panel {
                        flexDirection = "row", gap = 6,
                        children = {
                            UI.Button {
                                text = "接节目",
                                variant = "primary", height = 40, fontSize = 11, flexGrow = 1,
                                onClick = function() M2Pages.OpenShowSchedule(ctx, release.id) end,
                            },
                            UI.Button {
                                text = "刷新",
                                variant = "secondary", height = 40, fontSize = 11, flexGrow = 1,
                                onClick = function() if ctx.Rebuild then ctx.Rebuild() end end,
                            },
                        },
                    },
                    CtaButton(UI, "提前结束窗口", function()
                        M2Pages.Confirm(ctx, "提前结束宣发窗口", "将按当前进度结算双轨，无法继续接节目。", "结束并结算", function()
                            local ok = run("EndPromoWindow", { releaseId = release.id })
                            if ok then
                                local latest = sim.state.releases[release.id]
                                if latest and latest.summary then
                                    M2Pages.OpenSummary(ctx, latest)
                                end
                            end
                        end)
                    end),
                },
            },
        },
    }
end

local function BuildGroupDetail(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local group = GetGroup(sim, ui.selectedGroupId)
    if not group then
        ui.groupsView = "list"
        return BuildGroupList(ctx)
    end
    local release = sim:GetActiveRelease(group.id)
    local run = ctx.RunCommand
    local children = {
        UI.Panel {
            flexDirection = "row", gap = 8, alignItems = "center",
            children = {
                UI.Button {
                    text = "← 全部组合",
                    variant = "secondary", height = 36, fontSize = 11, width = 120,
                    borderWidth = 0, borderRadius = 12,
                    onClick = function()
                        ui.groupsView = "list"
                        ui.selectedGroupId = nil
                        if ctx.Rebuild then ctx.Rebuild() end
                    end,
                },
                UI.Label { text = "组合详情", flexGrow = 1, fontSize = 11, fontColor = COLORS.caption },
                UI.Button {
                    text = "解散",
                    variant = "secondary", height = 36, fontSize = 11, width = 72,
                    borderWidth = 0, borderRadius = 12,
                    onClick = function()
                        M2Pages.Confirm(ctx, "解散组合",
                            group.debuted and "已出道解散将扣费用与口碑，且有进行中发行时不可解散。" or "确认解散该组合？成员将变为未入团。",
                            "确认解散", function()
                                local ok = run("DisbandGroup", { groupId = group.id })
                                if ok then
                                    ui.groupsView = "list"
                                    ui.selectedGroupId = nil
                                    if ctx.Rebuild then ctx.Rebuild() end
                                end
                            end)
                    end,
                },
            },
        },
        UI.Panel {
            padding = 14, gap = 8,
            backgroundColor = COLORS.hero,
            borderColor = COLORS.line, borderWidth = 1,
            boxShadow = PANEL_SHADOW,
            children = {
                UI.Label { text = group.name, fontSize = 20, fontWeight = "bold", fontColor = COLORS.white },
                UI.Label {
                    text = FormLabel(group.form) .. " · " .. Catalogs.StyleLabel(group.groupStyle) .. (group.debuted and " · 已出道" or " · 未出道"),
                    fontSize = 11, fontColor = COLORS.heroSub,
                },
                UI.Label {
                    text = "组合粉 " .. FormatNumber(group.groupFans) .. " · 化学反应 " .. tostring(group.chemistry),
                    fontSize = 11, fontColor = COLORS.primary,
                },
            },
        },
        UI.Label { text = "成员", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
    }

    for _, idolId in ipairs(group.memberIds) do
        local idol = sim.state.idols[idolId]
        if idol then
            local iid = idol.id
            table.insert(children, UI.Button {
                text = idol.name .. " · " .. Catalogs.StyleLabel(idol.style) .. " · 点开档案",
                variant = "secondary",
                height = 44, fontSize = 11,
                onClick = function() M2Pages.OpenIdolProfile(ctx, iid) end,
            })
        end
    end

    table.insert(children, UI.Label { text = "发行", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
    if not release then
        table.insert(children, UI.Panel {
            padding = 12, gap = 8,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1,
            children = {
                UI.Label { text = "还没有进行中的发行计划", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
                UI.Label { text = "从曲库选空闲已录曲，走 4 步准备发行，再筹备到 40% 后手动公开。", fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
                CtaButton(UI, "准备发行", function()
                    local idle = sim:GetIdleSongs()
                    if #idle == 0 then
                        ctx.SetNotice("无法准备发行：没有空闲已录曲")
                        if ctx.SelectPage then ctx.SelectPage("produce") end
                        return
                    end
                    M2Pages.OpenReleaseWizard(ctx, group.id)
                end),
            },
        })
    elseif release.state == "preparing" then
        table.insert(children, BuildPrepCard(ctx, group, release))
    elseif release.state == "published" then
        table.insert(children, BuildLiveCard(ctx, group, release))
    end

    -- 最近总结
    for _, item in pairs(sim.state.releases) do
        if item.groupId == group.id and item.state == "ended" and item.summary then
            table.insert(children, GhostButton(UI, "查看上次宣发结算 · 《" .. item.title .. "》", function()
                M2Pages.OpenSummary(ctx, item)
            end))
            break
        end
    end

    return children
end

function M2Pages.BuildGroups(ctx)
    if ui.groupsView == "detail" and ui.selectedGroupId then
        return BuildGroupDetail(ctx)
    end
    return BuildGroupList(ctx)
end

-- ========== 制作 / 招募 / 排名 / 报告 ==========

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

function M2Pages.OpenProduceWizard(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local tags = sim.state.tags or {}
    ui.prodTier = ui.prodTier or 2
    ui.prodGenreId = ui.prodGenreId or FirstAvailableTagId(tags, "genre")
    ui.prodThemeId = ui.prodThemeId or FirstAvailableTagId(tags, "theme")
    ui.prodTextureId = ui.prodTextureId or FirstAvailableTagId(tags, "texture")
    ui.prodMoodId = ui.prodMoodId or FirstAvailableTagId(tags, "mood")

    local producers = StaffByJob(sim, "producer")
    local composers = StaffByJob(sim, "composer")
    local lyricists = StaffByJob(sim, "lyricist")
    ui.prodProducerId = ui.prodProducerId or (producers[1] and producers[1].id)
    ui.prodComposerId = ui.prodComposerId or (composers[1] and composers[1].id)
    ui.prodLyricistId = ui.prodLyricistId or (lyricists[1] and lyricists[1].id)

    local function pickRow(label, options, current, onPick)
        local btns = {}
        for _, opt in ipairs(options) do
            local id, text = opt.id, opt.label
            table.insert(btns, UI.Button {
                text = text,
                variant = current == id and "primary" or "secondary",
                height = 34, fontSize = 10, flexGrow = 1, borderWidth = 0, borderRadius = 12,
                disabled = opt.disabled == true,
                onClick = function()
                    if opt.disabled then return end
                    onPick(id)
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end,
            })
        end
        if #btns == 0 then
            return UI.Label { text = label .. "：无可用", fontSize = 11, fontColor = COLORS.coral }
        end
        return UI.Panel {
            gap = 4,
            children = {
                UI.Label { text = label, fontSize = 11, fontWeight = "bold", fontColor = COLORS.text },
                UI.Panel { flexDirection = "row", gap = 6, children = btns },
            },
        }
    end

    local function tagOptions(axis)
        local opts = {}
        for _, item in ipairs((tags[axis] or {})) do
            if axis == "mood" or (item.count or 0) > 0 then
                local label = item.name
                if axis == "mood" then
                    label = string.format("%s Lv%d", item.name, item.level or 1)
                else
                    label = string.format("%s×%d", item.name, item.count or 0)
                end
                table.insert(opts, { id = item.id, label = label })
            end
        end
        return opts
    end

    local function staffOptions(list)
        local opts = {}
        for _, s in ipairs(list) do
            table.insert(opts, {
                id = s.id,
                label = s.name .. (s.busySongId and "(忙)" or ""),
                disabled = s.busySongId ~= nil,
            })
        end
        return opts
    end

    ctx.OpenModal({
        key = "produce_wizard",
        title = "制作新曲",
        subtitle = "选档位 · 四轴词条 · 三席 · 最多同时 2 首",
        body = function()
            local tierOpts = {}
            for _, t in ipairs(Catalogs.PRODUCTION_TIERS) do
                table.insert(tierOpts, {
                    id = t.tier,
                    label = string.format("%d.%s\n%s/%.0fh", t.tier, t.name, FormatNumber(t.fee), t.hours),
                })
            end
            return UI.ScrollView {
                flexGrow = 1, scrollY = true, gap = 10,
                children = {
                    pickRow("投入档", tierOpts, ui.prodTier, function(id) ui.prodTier = id end),
                    pickRow("曲风", tagOptions("genre"), ui.prodGenreId, function(id) ui.prodGenreId = id end),
                    pickRow("主题", tagOptions("theme"), ui.prodThemeId, function(id) ui.prodThemeId = id end),
                    pickRow("质感", tagOptions("texture"), ui.prodTextureId, function(id) ui.prodTextureId = id end),
                    pickRow("情绪", tagOptions("mood"), ui.prodMoodId, function(id) ui.prodMoodId = id end),
                    pickRow("制作人", staffOptions(producers), ui.prodProducerId, function(id) ui.prodProducerId = id end),
                    pickRow("作曲", staffOptions(composers), ui.prodComposerId, function(id) ui.prodComposerId = id end),
                    pickRow("作词", staffOptions(lyricists), ui.prodLyricistId, function(id) ui.prodLyricistId = id end),
                    UI.Label {
                        text = "制作人必须是员工；作曲/作词可用员工（偶像创作≥55 后续可在命令层指定）。",
                        fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                    },
                },
            }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "开始制作",
                    variant = "primary",
                    onClick = function()
                        local ok = run("StartSongProduction", {
                            tier = ui.prodTier,
                            genreId = ui.prodGenreId,
                            themeId = ui.prodThemeId,
                            textureId = ui.prodTextureId,
                            moodId = ui.prodMoodId,
                            producerId = ui.prodProducerId,
                            composerId = ui.prodComposerId,
                            lyricistId = ui.prodLyricistId,
                        })
                        if ok then
                            close()
                            ui.produceSeg = "library"
                            if ctx.Rebuild then ctx.Rebuild() end
                        end
                    end,
                },
            })
        end,
    })
end

function M2Pages.BuildProduce(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local run = ctx.RunCommand
    local segs = {
        { id = "team", label = "团队" },
        { id = "inspire", label = "灵感" },
        { id = "library", label = "曲库" },
    }
    local segRow = {}
    for _, seg in ipairs(segs) do
        local sid = seg.id
        table.insert(segRow, UI.Button {
            text = seg.label,
            variant = ui.produceSeg == sid and "primary" or "secondary",
            height = 36, fontSize = 11, flexGrow = 1, borderWidth = 0, borderRadius = 12,
            onClick = function()
                ui.produceSeg = sid
                if ctx.Rebuild then ctx.Rebuild() end
            end,
        })
    end

    local staffCount = 0
    for _ in pairs(sim.state.staff) do staffCount = staffCount + 1 end
    local producing = 0
    for _, song in pairs(sim.state.songs) do
        if song.state == "producing" then producing = producing + 1 end
    end

    local children = {
        SectionLead(UI, COLORS, "制作", "班底 · 灵感词条 · 做曲 · 录音入库"),
        Hero(UI, COLORS, PANEL_SHADOW, "制作室",
            string.format("工位 %d/6 · 制作中 %d/2 · 灵感 %.0f", staffCount, producing, sim.state.resources.inspiration or 0),
            "制作新曲", function()
                M2Pages.OpenProduceWizard(ctx)
            end),
        UI.Panel { flexDirection = "row", gap = 6, children = segRow },
    }

    if ui.produceSeg == "team" then
        table.insert(children, UI.Panel {
            flexDirection = "row", gap = 8,
            children = {
                UI.Button {
                    text = "内部招聘 8k", variant = "secondary", height = 40, fontSize = 11, flexGrow = 1, borderWidth = 0, borderRadius = 14,
                    onClick = function() run("HireStaff", { channel = "internal" }) end,
                },
                UI.Button {
                    text = "杂志招聘 22k", variant = "secondary", height = 40, fontSize = 11, flexGrow = 1, borderWidth = 0, borderRadius = 14,
                    onClick = function() run("HireStaff", { channel = "magazine" }) end,
                },
                UI.Button {
                    text = "猎头 48k", variant = "primary", height = 40, fontSize = 11, flexGrow = 1, borderWidth = 0, borderRadius = 14,
                    onClick = function() run("HireStaff", { channel = "headhunt" }) end,
                },
            },
        })
        local list = {}
        for _, staff in pairs(sim.state.staff) do table.insert(list, staff) end
        table.sort(list, function(a, b) return a.name < b.name end)
        if #list == 0 then
            table.insert(children, UI.Label { text = "还没有制作员工，请先招聘。", fontSize = 11, fontColor = COLORS.caption })
        end
        for _, staff in ipairs(list) do
            local job = Catalogs.STAFF_JOBS[staff.job]
            local sid = staff.id
            table.insert(children, UI.Panel {
                padding = 10, gap = 6,
                backgroundColor = COLORS.surface, borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                children = {
                    UI.Label {
                        text = staff.name .. " · " .. (job and job.label or staff.job) .. " Lv" .. tostring(staff.level or 1),
                        fontSize = 12, fontWeight = "bold", fontColor = COLORS.text,
                    },
                    UI.Label {
                        text = string.format("灵感%d 技艺%d 造诣%d · %s · 日薪 %s%s",
                            staff.attrs.muse, staff.attrs.craft, staff.attrs.mastery,
                            staff.assignment == "research" and "研究中" or "休息",
                            FormatNumber(staff.dailySalary),
                            staff.busySongId and " · 制作中" or ""),
                        fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                    },
                    UI.Panel {
                        flexDirection = "row", gap = 6,
                        children = {
                            UI.Button {
                                text = staff.assignment == "research" and "改休息" or "改研究",
                                variant = "secondary", height = 34, fontSize = 10, flexGrow = 1, borderWidth = 0, borderRadius = 12,
                                onClick = function()
                                    run("SetStaffAssignment", {
                                        staffId = sid,
                                        assignment = staff.assignment == "research" and "rest" or "research",
                                    })
                                end,
                            },
                            UI.Button {
                                text = "训技艺",
                                variant = "secondary", height = 34, fontSize = 10, flexGrow = 1, borderWidth = 0, borderRadius = 12,
                                onClick = function() run("TrainStaffAttr", { staffId = sid, attr = "craft" }) end,
                            },
                            UI.Button {
                                text = "今日词条",
                                variant = "primary", height = 34, fontSize = 10, flexGrow = 1, borderWidth = 0, borderRadius = 12,
                                onClick = function() run("ProduceDailyTag", { staffId = sid }) end,
                            },
                        },
                    },
                },
            })
        end
    elseif ui.produceSeg == "inspire" then
        local res = sim:GetResources()
        table.insert(children, UI.Panel {
            padding = 12, gap = 6,
            backgroundColor = COLORS.surface, borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
            children = {
                UI.Label { text = "灵感 " .. FormatNumber(res.inspiration), fontSize = 18, fontWeight = "bold", fontColor = COLORS.lemonText },
                UI.Label { text = "研究中的员工持续产出灵感。今日词条每次消耗 1 灵感。", fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
            },
        })
        local function dumpAxis(title, axis)
            local bucket = (sim.state.tags and sim.state.tags[axis]) or {}
            table.insert(children, UI.Label { text = title, fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
            if #bucket == 0 then
                table.insert(children, UI.Label { text = "（空）", fontSize = 10, fontColor = COLORS.caption })
                return
            end
            for _, item in ipairs(bucket) do
                if axis == "mood" then
                    local mid = item.id
                    table.insert(children, UI.Panel {
                        flexDirection = "row", gap = 8, alignItems = "center",
                        padding = 8, backgroundColor = COLORS.surface, borderRadius = 12,
                        children = {
                            UI.Label {
                                text = string.format("%s  Lv%d  exp%d", item.name, item.level or 1, item.exp or 0),
                                flexGrow = 1, fontSize = 11, fontColor = COLORS.text,
                            },
                            UI.Button {
                                text = "养成 8k",
                                variant = "primary", height = 32, fontSize = 10, width = 88, borderWidth = 0, borderRadius = 12,
                                onClick = function() run("UpgradeMoodTag", { moodId = mid }) end,
                            },
                        },
                    })
                else
                    table.insert(children, UI.Label {
                        text = string.format("· %s ×%d%s", item.name, item.count or 0, item.rarity == "rare" and " 稀有" or ""),
                        fontSize = 11, fontColor = COLORS.text,
                    })
                end
            end
        end
        dumpAxis("曲风库存", "genre")
        dumpAxis("主题库存", "theme")
        dumpAxis("质感库存", "texture")
        dumpAxis("情绪（可养成）", "mood")
    else
        local order = {
            { key = "producing", title = "制作中" },
            { key = "demo_ready", title = "待录音 demo" },
            { key = "recording", title = "录音中" },
            { key = "library_idle", title = "空闲已录" },
            { key = "locked_in_release", title = "占用中" },
        }
        for _, section in ipairs(order) do
            local list = {}
            for _, song in pairs(sim.state.songs) do
                if song.state == section.key then table.insert(list, song) end
            end
            table.sort(list, function(a, b) return a.title < b.title end)
            if #list > 0 then
                table.insert(children, UI.Label { text = section.title .. "（" .. #list .. "）", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
                for index, song in ipairs(list) do
                    if index > 12 then break end
                    local owner = song.ownerReleaseId and sim.state.releases[song.ownerReleaseId]
                    local extra = owner and (" · 占用：" .. (owner.title or "")) or ""
                    local rows = {
                        UI.Label { text = song.title .. " · " .. (song.grade or "?"), fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
                        UI.Label {
                            text = string.format("旋律%d 歌词%d 编曲%d 记忆点%d · 档%d%s",
                                MathUtil.Round(song.dims.melody), MathUtil.Round(song.dims.lyric),
                                MathUtil.Round(song.dims.arrange), MathUtil.Round(song.dims.hook),
                                song.tier or 0, extra),
                            fontSize = 9, fontColor = COLORS.caption, whiteSpace = "normal",
                        },
                    }
                    if song.state == "demo_ready" then
                        local sid = song.id
                        table.insert(rows, UI.Button {
                            text = "录音入库 · 1.5万 / 4h",
                            variant = "primary", height = 36, fontSize = 11, borderWidth = 0, borderRadius = 14,
                            onClick = function() run("StartRecording", { songId = sid }) end,
                        })
                    elseif song.state == "producing" and song.produceEndsAt then
                        local left = math.max(0, song.produceEndsAt - sim.state.now)
                        table.insert(rows, UI.Label {
                            text = "剩余约 " .. Time.FormatDuration(left),
                            fontSize = 10, fontColor = COLORS.mintText,
                        })
                    end
                    table.insert(children, UI.Panel {
                        padding = 10, gap = 6,
                        backgroundColor = COLORS.surface, borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                        children = rows,
                    })
                end
            end
        end
    end
    return children
end

function M2Pages.BuildRecruit(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local run = ctx.RunCommand
    local status = sim:GetRecruitmentStatus()
    local audition = status.audition
    local active = audition and audition.active

    local children = {
        SectionLead(UI, COLORS, "招募", "两档试镜 · 9 卡全开 · 可签多人"),
    }

    if not active then
        table.insert(children, Hero(UI, COLORS, PANEL_SHADOW, "今日试镜",
            "普通 1.8 万 / 高潜 4.2 万开场。付费后 9 张卡全开，可签多人。",
            nil, nil))
        table.insert(children, UI.Panel {
            flexDirection = "row", gap = 10,
            children = {
                UI.Button {
                    text = "普通试镜\n开场 18,000",
                    variant = "secondary",
                    height = 64, fontSize = 12, flexGrow = 1,
                    borderRadius = 18, borderWidth = 0,
                    onClick = function() run("StartAudition", { tier = "normal" }) end,
                },
                UI.Button {
                    text = "高潜试镜\n开场 42,000",
                    variant = "primary",
                    height = 64, fontSize = 12, flexGrow = 1,
                    borderRadius = 18, borderWidth = 0,
                    onClick = function() run("StartAudition", { tier = "high" }) end,
                },
            },
        })
        table.insert(children, UI.Label {
            text = string.format("未入团 %d · 已入团 %d", status.freeCount or 0, status.inGroupCount or 0),
            fontSize = 11, fontColor = COLORS.caption,
        })
    else
        local tierLabel = (Catalogs.AUDITION[audition.tier] and Catalogs.AUDITION[audition.tier].label) or audition.tier
        table.insert(children, Hero(UI, COLORS, PANEL_SHADOW, tierLabel .. " 进行中",
            string.format("已签约 %d 人 · 点卡签约 · 未签结束作废", audition.signedCount or 0),
            "结束试镜", function()
                M2Pages.Confirm(ctx, "结束试镜", "未签约候选人将离场作废，无法再签。", "结束试镜", function()
                    run("EndAudition", {})
                end)
            end))

        -- 9 卡网格（3 列）
        local row = {}
        for index, card in ipairs(audition.cards or {}) do
            local c = card.candidate
            local idx = card.index or index
            local disabled = card.signed or card.dismissed
            local title
            if card.signed then
                title = "已签约"
            elseif card.dismissed then
                title = "已离场"
            else
                title = string.format("%s\n%s · 签%d/日%d",
                    c.name,
                    Catalogs.StyleLabel(c.style),
                    card.signingFee or 0,
                    card.dailySalary or 0)
            end
            table.insert(row, UI.Button {
                text = title,
                variant = card.signed and "secondary" or "primary",
                height = 88,
                fontSize = 10,
                flexGrow = 1,
                flexBasis = 0,
                borderRadius = 14,
                borderWidth = 0,
                disabled = disabled,
                onClick = function()
                    if disabled then return end
                    -- 详情确认后签约
                    ctx.OpenModal({
                        key = "audition_card",
                        title = c.name,
                        subtitle = Catalogs.StyleLabel(c.style) .. " · " .. TraitText(c.traits),
                        body = function()
                            return UI.Panel {
                                gap = 8,
                                children = {
                                    UI.Label {
                                        text = string.format("外%d 唱%d 舞%d 台%d\n说%d 情%d 智%d 创%d",
                                            c.stats.looks, c.stats.vocal, c.stats.dance, c.stats.stage,
                                            c.stats.rap, c.stats.eq, c.stats.iq, c.stats.creative),
                                        fontSize = 12, fontColor = COLORS.text, whiteSpace = "normal",
                                    },
                                    UI.Label {
                                        text = string.format("签约费 %s · 日薪 %s",
                                            FormatNumber(card.signingFee), FormatNumber(card.dailySalary)),
                                        fontSize = 12, fontColor = COLORS.mintText,
                                    },
                                },
                            }
                        end,
                        footer = function(close)
                            return UI_Footer(ctx, {
                                { text = "关闭", variant = "secondary", onClick = close },
                                {
                                    text = "签约",
                                    variant = "primary",
                                    onClick = function()
                                        close()
                                        run("SignTrainee", { cardIndex = idx })
                                    end,
                                },
                            })
                        end,
                    })
                end,
            })
            if #row == 3 or index == #audition.cards then
                table.insert(children, UI.Panel { flexDirection = "row", gap = 8, children = row })
                row = {}
            end
        end
    end

    table.insert(children, UI.Label { text = "已签约练习生", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
    local idols = sim:GetIdols()
    if #idols == 0 then
        table.insert(children, UI.Label { text = "还没有签约练习生。", fontSize = 11, fontColor = COLORS.caption })
    else
        for _, idol in ipairs(idols) do
            local iid = idol.id
            local group = idol.groupId and sim.state.groups[idol.groupId]
            table.insert(children, UI.Button {
                text = idol.name .. " · " .. Catalogs.StyleLabel(idol.style) .. (group and (" · " .. group.name) or " · 未入团")
                    .. " · 日薪 " .. FormatNumber(idol.dailySalary),
                variant = "secondary", height = 44, fontSize = 11, borderWidth = 0, borderRadius = 14,
                onClick = function() M2Pages.OpenIdolProfile(ctx, iid) end,
            })
        end
    end
    return children
end

function M2Pages.BuildRank(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local rankings = sim:GetRankings()
    local segs = {
        { id = "fans", label = "粉丝总榜" },
        { id = "stage", label = "周舞台" },
        { id = "promo", label = "宣发窗口" },
    }
    local segRow = {}
    for _, seg in ipairs(segs) do
        local sid = seg.id
        table.insert(segRow, UI.Button {
            text = seg.label,
            variant = ui.rankSeg == sid and "primary" or "secondary",
            height = 36, fontSize = 10, flexGrow = 1, borderWidth = 0, borderRadius = 12,
            onClick = function()
                ui.rankSeg = sid
                if ctx.Rebuild then ctx.Rebuild() end
            end,
        })
    end
    local my = rankings.my or {}
    local children = {
        SectionLead(UI, COLORS, "排名", "三轨榜 · 本地假对手 · 纯展示"),
        Hero(UI, COLORS, PANEL_SHADOW, "竞技看板",
            string.format("%s · 粉榜 #%s · 周舞台 #%s · %s 分",
                tostring(rankings.weekKey or ""),
                tostring(my.fansRank or "-"),
                tostring(my.stageRank or "-"),
                FormatNumber(my.weeklyStage or 0)),
            nil, nil),
        UI.Panel { flexDirection = "row", gap = 6, children = segRow },
    }

    local board = ui.rankSeg == "stage" and rankings.stage
        or ui.rankSeg == "promo" and rankings.promo
        or rankings.fans
    if not board or #board == 0 then
        table.insert(children, UI.Label { text = "暂无榜单数据。", fontSize = 12, fontColor = COLORS.caption })
        return children
    end
    for _, entry in ipairs(board) do
        table.insert(children, UI.Panel {
            height = 60, padding = 8, flexDirection = "row", alignItems = "center", gap = 8,
            backgroundColor = entry.me and COLORS.chip or COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
            children = {
                UI.Label {
                    text = "#" .. tostring(entry.rank),
                    width = 36, fontSize = 14, fontWeight = "bold",
                    fontColor = entry.rank == 1 and COLORS.primaryPressed or COLORS.text,
                    textAlign = "center",
                },
                UI.Panel {
                    flexGrow = 1, gap = 2,
                    children = {
                        UI.Label {
                            text = tostring(entry.name) .. (entry.me and "（我）" or "") .. (entry.ended and " · 已结束" or ""),
                            fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                        },
                        UI.Label {
                            text = tostring(entry.company or ""),
                            fontSize = 9, fontColor = COLORS.caption, maxLines = 1,
                        },
                    },
                },
                UI.Label {
                    text = FormatNumber(entry.score),
                    fontSize = 14, fontWeight = "bold",
                    fontColor = entry.me and COLORS.primaryPressed or COLORS.mintText,
                },
            },
        })
    end
    return children
end

function M2Pages.BuildReport(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local report = sim:GetReport()
    local items = report.items or {}
    local summary = report.summary or {}
    local badges = sim:GetHudBadges()
    local contention = sim:GetContentionStatus()

    local children = {
        SectionLead(UI, COLORS, "报告", "销量 · 待办通告 · 多团压力"),
        UI.Panel {
            padding = 12, gap = 6,
            backgroundColor = COLORS.hero, borderRadius = 16,
            children = {
                UI.Label {
                    text = string.format("宣发 %d · 筹备 %d · 待办节目 %d · 待录 demo %d",
                        summary.activePromo or 0, summary.activePrep or 0,
                        badges.pendingShows or 0, badges.demoReady or 0),
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.white, whiteSpace = "normal",
                },
                UI.Label {
                    text = string.format("组合 %d · 日薪 %s · 资金 %s",
                        summary.groupCount or 0,
                        FormatNumber(summary.dailyPayroll or 0),
                        FormatNumber(summary.cash or 0)),
                    fontSize = 11, fontColor = COLORS.heroSub, whiteSpace = "normal",
                },
                UI.Label {
                    text = contention.message or "",
                    fontSize = 11, fontColor = (contention.pressure or 0) >= 2 and COLORS.primary or COLORS.mint,
                    whiteSpace = "normal",
                },
            },
        },
    }

    if #items == 0 then
        table.insert(children, UI.Label { text = "暂无进行中的筹备/宣发。", fontSize = 12, fontColor = COLORS.caption })
    else
        for _, item in ipairs(items) do
            if item.preparing then
                table.insert(children, UI.Panel {
                    padding = 12, gap = 6,
                    backgroundColor = COLORS.surface, borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                    children = {
                        UI.Label {
                            text = "筹备中 · 《" .. item.title .. "》" .. (item.groupName ~= "" and (" · " .. item.groupName) or ""),
                            fontSize = 13, fontWeight = "bold", fontColor = COLORS.lemonText, whiteSpace = "normal",
                        },
                        UI.Label {
                            text = string.format("均值 %.0f%% · 唱 %.0f · 舞 %.0f", item.prepAvg or 0, item.prepVocal or 0, item.prepDance or 0),
                            fontSize = 11, fontColor = COLORS.text,
                        },
                        GhostButton(UI, "打开组合详情", function()
                            ui.selectedGroupId = item.groupId
                            ui.groupsView = "detail"
                            if ctx.SelectPage then ctx.SelectPage("groups") end
                        end),
                    },
                })
            else
                table.insert(children, UI.Panel {
                    padding = 12, gap = 6,
                    backgroundColor = COLORS.surface, borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                    children = {
                        UI.Label {
                            text = (item.endingSoon and "将结束 · " or "宣发中 · ") .. "《" .. item.title .. "》"
                                .. (item.groupName ~= "" and (" · " .. item.groupName) or ""),
                            fontSize = 13, fontWeight = "bold", fontColor = COLORS.primaryPressed, whiteSpace = "normal",
                        },
                        UI.Label {
                            text = "销量 " .. FormatNumber(item.sales) .. " · 收入 " .. FormatNumber(item.revenue) .. " · 热度 " .. FormatNumber(item.heat),
                            fontSize = 11, fontColor = COLORS.text, whiteSpace = "normal",
                        },
                        UI.Label {
                            text = string.format("打歌 %d · 一位 %d · 待办 %d · 已报名 %d · 剩余 %s",
                                item.sessions or 0, item.numberOnes or 0, item.pendingShows or 0, item.bookedShows or 0,
                                Time.FormatDuration(item.remainSeconds or 0)),
                            fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                        },
                        item.nextShowName and UI.Label {
                            text = "下一档：" .. item.nextShowName .. (item.nextShowAt and (" · " .. Time.FormatClock(item.nextShowAt)) or ""),
                            fontSize = 10, fontColor = COLORS.mintText, whiteSpace = "normal",
                        } or nil,
                        GhostButton(UI, "接节目", function()
                            M2Pages.OpenShowSchedule(ctx, item.releaseId)
                        end),
                    },
                })
            end
        end
    end

    -- 开局模式切换：始终可见，二次确认后清空进度
    table.insert(children, UI.Label { text = " ", fontSize = 6 })
    table.insert(children, UI.Label {
        text = "开局模式：" .. (sim.state.flags.debugSeed and "调试种子（赠人赠曲）" or "正式开局（偏紧）"),
        fontSize = 11, fontColor = COLORS.caption,
    })
    table.insert(children, UI.Panel {
        flexDirection = "row", gap = 8,
        children = {
            UI.Button {
                text = "切正式开局",
                variant = "secondary", height = 40, fontSize = 11, flexGrow = 1, borderWidth = 0, borderRadius = 14,
                onClick = function()
                    M2Pages.Confirm(ctx, "切换正式开局", "将清空当前进度，以偏紧资源重开（2 练习生 + 1 制作人，无赠曲）。", "确认切换", function()
                        run("SwitchStartMode", { debugSeed = false })
                    end)
                end,
            },
            UI.Button {
                text = "切调试种子",
                variant = "primary", height = 40, fontSize = 11, flexGrow = 1, borderWidth = 0, borderRadius = 14,
                onClick = function()
                    M2Pages.Confirm(ctx, "切换调试种子", "将清空当前进度，加载 6 人 + 8 曲 + 词条的调试种子。", "确认切换", function()
                        run("SwitchStartMode", { debugSeed = true })
                    end)
                end,
            },
        },
    })

    -- Debug 折叠：仅 debugSeed，绝不压主 CTA
    if sim.state.flags.debugSeed then
        table.insert(children, UI.Label { text = " ", fontSize = 8 })
        table.insert(children, GhostButton(UI, ui.debugOpen and "收起调试" or "调试入口（种子）", function()
            ui.debugOpen = not ui.debugOpen
            if ctx.Rebuild then ctx.Rebuild() end
        end))
        if ui.debugOpen then
            table.insert(children, UI.Panel {
                padding = 10, gap = 6,
                backgroundColor = { 40, 40, 40, 255 },
                borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                children = {
                    UI.Label { text = "DEBUG · 仅 debugSeed", fontSize = 10, fontColor = COLORS.primary },
                    UI.Button { text = "一键建团", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugEnsureGroup", {}) end },
                    UI.Button { text = "筹备 +40", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugAddPrep", { amount = 40 }) end },
                    UI.Button { text = "倍速 ×60", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("SetDebugSpeed", { mul = 60 }) end },
                    UI.Button { text = "恢复 1×", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("SetDebugSpeed", { mul = 1 }) end },
                },
            })
        end
    end
    return children
end

-- ========== 房间底栏 2×2 ==========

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
                    footer = function(close)
                        return UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
                    end,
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
                run("AssignTeacher", { teacherId = teacherId, practiceRoomId = "practice_1" })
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
                local lines = {}
                for _, idol in ipairs(sim:GetIdols()) do
                    table.insert(lines, string.format("%s %s 体%.0f 心%.0f",
                        idol.name, idol.status or "idle", idol.condition.stamina, idol.condition.mood))
                end
                ctx.OpenModal({
                    key = "rest_list",
                    title = "谁在休息",
                    subtitle = "状态一览",
                    body = function()
                        return ctx.UI.Label { text = #lines > 0 and table.concat(lines, "\n") or "暂无成员", fontSize = 12, fontColor = ctx.COLORS.text, whiteSpace = "normal" }
                    end,
                    footer = function(close)
                        return UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
                    end,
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
        subtitle = "目标 · 强度 · 时长；筹备期练唱/练舞会推双条进度",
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
                                roomId = "practice_1",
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
                                roomId = "practice_1",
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
    local hints = {
        office = "当前：公司经营",
        practice = "当前目标：练唱",
        studio = "当前：录音与制作",
        classroom = "当前：教学培训",
        lounge = "当前：休息恢复",
    }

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
            UI.Label {
                text = hints[roomId] or "",
                fontSize = 12,
                fontWeight = "bold",
                fontColor = COLORS.caption,
                textAlign = "center",
                whiteSpace = "normal",
                maxLines = 1,
            },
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

return M2Pages
