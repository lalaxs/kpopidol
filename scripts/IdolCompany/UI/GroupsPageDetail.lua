-- 拆分自 UI/GroupsPage.lua：组合详情视图（Install 模式，挂载回 M2Pages 表）
local Shared = require("IdolCompany.UI.Shared")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local Catalogs = require("IdolCompany.Data.Catalogs")
local ActivityService = require("IdolCompany.Domain.ActivityService")
local Time = require("IdolCompany.Core.Time")
local TrophyMark = require("IdolCompany.UI.TrophyMark")
local ArchiveMark = require("IdolCompany.UI.ArchiveMark")
local EditMark = require("IdolCompany.UI.EditMark")
local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local FormLabel = Shared.FormLabel
local Chip = Shared.Chip
local GetGroup = Shared.GetGroup
local UI_Footer = Shared.UI_Footer

-- 修改团名费用（与服务端 GroupService.GROUP_RENAME_FEE 一致）
local GROUP_RENAME_FEE = 100000

--- 组合是否处于回归周期（筹备 / 回归中 / 回归结算未归档）：
--- 期间服务端禁止解散组合与调整成员，UI 同步锁定解散入口。
local function InComebackCycle(sim, group)
    if not group or not group.currentReleaseId then return false end
    local rel = sim.state.releases and sim.state.releases[group.currentReleaseId] or nil
    return rel ~= nil and (rel.state == "preparing" or rel.state == "published" or rel.state == "ended")
end

--- 修改团名弹窗：输入新团名，确认后扣除改名费用
local function OpenRenameGroupModal(ctx, group)
    local UI, sim = ctx.UI, ctx.simulation
    local draft = group.name
    local submitting = false
    ctx.OpenModal({
        key = "group_rename",
        title = "修改团名",
        subtitle = string.format("改名费用 %s · 当前资金 %s",
            FormatNumber(GROUP_RENAME_FEE),
            FormatNumber(sim.state.resources and sim.state.resources.cash or 0)),
        body = function()
            return UI.TextField {
                value = draft,
                placeholder = "输入新团名",
                height = 40,
                onChange = function(_, value) draft = value or "" end,
            }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "再想想", variant = "secondary", onClick = close },
                {
                    text = "确认改名",
                    variant = "primary",
                    onClick = function()
                        if submitting then return end
                        submitting = true
                        Shared.SubmitCommand(ctx, "RenameGroup", { groupId = group.id, name = draft }, function(success)
                            submitting = false
                            if success then close() end
                        end)
                    end,
                },
            })
        end,
    })
end

return function(M2Pages, deps)
    local BuildGroupList = deps.BuildGroupList
    local CurrentGroupActivities = deps.CurrentGroupActivities
    local ConfirmDisbandGroup = deps.ConfirmDisbandGroup
    local BuildStatusBoard = deps.BuildStatusBoard

local function BuildGroupDetail(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local group = GetGroup(sim, ui.selectedGroupId)
    if not group then
        ui.groupsView = "list"
        return BuildGroupList(ctx)
    end
    local comebackLocked = InComebackCycle(sim, group)
    local topBarKids = {
        UI.Button {
            text = "← 组合",
            variant = "secondary", height = 36, fontSize = 12, width = 88,
            borderWidth = 0, borderRadius = 12,
            onClick = function()
                ui.groupsView = "list"
                ui.selectedGroupId = nil
                if ctx.Rebuild then ctx.Rebuild() end
            end,
        },
        UI.Panel { flexGrow = 1 },
    }
    if comebackLocked then
        table.insert(topBarKids, UI.Label {
            text = "回归期间不可解散",
            fontSize = 11, fontColor = COLORS.caption,
        })
    end
    table.insert(topBarKids, UI.Button {
        text = "解散",
        variant = "secondary", height = 36, fontSize = 12, width = 72,
        borderWidth = 0, borderRadius = 12,
        disabled = comebackLocked,
        onClick = function() ConfirmDisbandGroup(ctx, group) end,
    })
    local children = {
        UI.Panel {
            flexDirection = "row", gap = 8, alignItems = "center",
            children = topBarKids,
        },
        UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 12,
            padding = 16,
            backgroundColor = COLORS.hero,
            borderColor = COLORS.line, borderWidth = 0, borderRadius = 20,
            boxShadow = PANEL_SHADOW,
            children = {
                UI.Panel {
                    flexGrow = 1,
                    gap = 10,
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 8,
                            children = {
                                UI.Label {
                                    text = group.name, fontSize = 22, fontWeight = "bold", fontColor = COLORS.white,
                                    maxLines = 1, flexShrink = 1,
                                },
                                -- 改名入口：传统 APP 风格的小铅笔图标（矢量绘制），点击弹出改名弹窗
                                UI.Panel {
                                    width = 28, height = 28,
                                    alignItems = "center", justifyContent = "center",
                                    backgroundColor = { 255, 255, 255, 18 },
                                    borderRadius = 10,
                                    onClick = function() OpenRenameGroupModal(ctx, group) end,
                                    children = { EditMark { width = 18, height = 18 } },
                                },
                            },
                        },
                        UI.Panel {
                            flexDirection = "row", flexWrap = "wrap", gap = 6,
                            children = {
                                Chip(UI, COLORS, FormLabel(group.form), false),
                                Chip(UI, COLORS, Catalogs.StyleLabel(group.groupStyle), false),
                                Chip(UI, COLORS, group.debuted and "已出道" or "未出道", group.debuted),
                            },
                        },
                        UI.Panel {
                            flexDirection = "row", gap = 16, alignItems = "flex-end",
                            children = {
                                UI.Panel {
                                    gap = 2, flexGrow = 1,
                                    children = {
                                        UI.Label { text = "粉丝", fontSize = 10, fontColor = COLORS.heroSub },
                                        UI.Label {
                                            text = FormatNumber(group.groupFans),
                                            fontSize = 18, fontWeight = "bold", fontColor = COLORS.white,
                                        },
                                    },
                                },
                                UI.Panel {
                                    gap = 2, flexGrow = 1,
                                    children = {
                                        UI.Label { text = "粉丝激情", fontSize = 10, fontColor = COLORS.heroSub },
                                        UI.Label {
                                            text = tostring(ActivityService.HeatOf(group)) .. "／100",
                                            fontSize = 18, fontWeight = "bold", fontColor = COLORS.primary,
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
                UI.Panel {
                    flexDirection = "row",
                    gap = 8,
                    alignItems = "center",
                    children = {
                        UI.Panel {
                            width = 52, height = 52,
                            alignItems = "center",
                            justifyContent = "center",
                            backgroundColor = { 255, 255, 255, 18 },
                            borderRadius = 16,
                            onClick = function() M2Pages.OpenGroupTrophies(ctx, group.id) end,
                            children = {
                                TrophyMark { width = 36, height = 42 },
                            },
                        },
                        -- 回归档案入口：历次已结算回归的浏览（数据在 sim.state.releases）
                        UI.Panel {
                            width = 52, height = 52,
                            alignItems = "center",
                            justifyContent = "center",
                            backgroundColor = { 255, 255, 255, 18 },
                            borderRadius = 16,
                            onClick = function() M2Pages.OpenGroupReleaseArchive(ctx, group) end,
                            children = {
                                ArchiveMark { width = 36, height = 42 },
                            },
                        },
                    },
                },
            },
        },
        BuildStatusBoard(ctx, group),
    }

    local running = CurrentGroupActivities(sim, group)
    if #running > 0 then
        table.insert(children, UI.Label { text = "进行中通告", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
        for _, row in ipairs(running) do
            table.insert(children, UI.Label {
                id = "group_running_" .. tostring(row.startAt or row.endsAt or row.label),
                text = row.label .. " · " .. Time.FormatHm(row.endsAt) .. " 结束",
                fontSize = 12, fontColor = COLORS.caption,
            })
        end
    end

    table.insert(children, UI.Label { text = "成员", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
    do
        local cards = {}
        for _, idolId in ipairs(group.memberIds) do
            local idol = sim.state.idols[idolId]
            if idol then
                local iid = idol.id
                table.insert(cards, IdolWidgets.IdolCard(ctx, {
                    idol = idol,
                    sim = sim,
                    subtitle = IdolWidgets.StatusLabel(idol, sim),
                    onClick = function() M2Pages.OpenIdolProfile(ctx, iid) end,
                }))
            end
        end
        table.insert(children, IdolWidgets.IdolCardGrid(ctx, cards, 3))
    end

    return children
end




M2Pages.GroupsPageDetail = {
    BuildGroupDetail = BuildGroupDetail,
}
end
