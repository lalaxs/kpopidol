--[[
  GroupsPage.lua — registers into M2Pages table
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

-- ========== 偶像档案 / 确认（统一组件） ==========

function M2Pages.BuildIdolProfileBody(ctx, idolId)
    local idol = ctx.simulation.state.idols[idolId]
    return IdolWidgets.BuildProfileBody(ctx, idol)
end

function M2Pages.OpenIdolProfile(ctx, idolId)
    IdolWidgets.OpenIdolProfile(ctx, idolId)
end

function M2Pages.Confirm(ctx, title, subtitle, confirmText, onConfirm)
    IdolWidgets.Confirm(ctx, title, subtitle, confirmText, onConfirm)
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
        body = function() return M2Pages.BuildShowScheduleBody(ctx, releaseId) end,
        -- 关闭仅用右上角 X
        footer = nil,
    })
end

function M2Pages.OpenSummary(ctx, release)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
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
                table.insert(kids, UI.Label { text = "成员", fontSize = 11, fontWeight = "bold", fontColor = COLORS.text })
                local cards = {}
                for _, m in ipairs(s.members) do
                    local idol = sim and sim.state.idols[m.idolId]
                    if idol then
                        local iid = idol.id
                        table.insert(cards, IdolWidgets.IdolCard(ctx, {
                            idol = idol,
                            sim = sim,
                            trailing = string.format("Part %d%% · 粉 %s", m.part or 0, FormatNumber(m.personalFans or 0)),
                            onClick = function() M2Pages.OpenIdolProfile(ctx, iid) end,
                        }))
                    end
                end
                if #cards > 0 then
                    table.insert(kids, IdolWidgets.IdolCardGrid(ctx, cards, 3))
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

local function BuildGroupList(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local contention = sim:GetContentionStatus()
    local children = {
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
                UI.Panel { flexGrow = 1 },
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

    do
        local cards = {}
        for _, idolId in ipairs(group.memberIds) do
            local idol = sim.state.idols[idolId]
            if idol then
                local iid = idol.id
                table.insert(cards, IdolWidgets.IdolCard(ctx, {
                    idol = idol,
                    sim = sim,
                    onClick = function() M2Pages.OpenIdolProfile(ctx, iid) end,
                }))
            end
        end
        table.insert(children, IdolWidgets.IdolCardGrid(ctx, cards, 3))
    end

    table.insert(children, UI.Label { text = "发行", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
    if not release then
        table.insert(children, UI.Panel {
            padding = 12, gap = 8,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1,
            children = {
                UI.Label { text = "还没有进行中的发行计划", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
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
end
