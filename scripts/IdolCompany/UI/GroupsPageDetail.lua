-- 拆分自 UI/GroupsPage.lua：组合详情视图（Install 模式，挂载回 M2Pages 表）
local Shared = require("IdolCompany.UI.Shared")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local Catalogs = require("IdolCompany.Data.Catalogs")
local ActivityService = require("IdolCompany.Domain.ActivityService")
local Time = require("IdolCompany.Core.Time")
local TrophyMark = require("IdolCompany.UI.TrophyMark")
local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local FormLabel = Shared.FormLabel
local Chip = Shared.Chip
local GetGroup = Shared.GetGroup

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
    local children = {
        UI.Panel {
            flexDirection = "row", gap = 8, alignItems = "center",
            children = {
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
                UI.Button {
                    text = "解散",
                    variant = "secondary", height = 36, fontSize = 12, width = 72,
                    borderWidth = 0, borderRadius = 12,
                    onClick = function() ConfirmDisbandGroup(ctx, group) end,
                },
            },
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
                        UI.Label { text = group.name, fontSize = 22, fontWeight = "bold", fontColor = COLORS.white },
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
