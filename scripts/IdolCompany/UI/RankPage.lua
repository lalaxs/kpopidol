--[[
  RankPage.lua — registers into M2Pages table
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local Hero = Shared.Hero
local SegmentedTabs = Shared.SegmentedTabs

function M2Pages.BuildRank(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local rankings = sim:GetRankings()
    local segs = {
        { id = "fans", label = "粉丝总榜" },
        { id = "stage", label = "周舞台" },
        { id = "promo", label = "宣发窗口" },
    }
    local segRow = SegmentedTabs(UI, COLORS, segs, ui.rankSeg, function(sid)
        ui.rankSeg = sid
        if ctx.Rebuild then ctx.Rebuild() end
    end)
    local my = rankings.my or {}
    local children = {
        Hero(UI, COLORS, PANEL_SHADOW, "竞技看板",
            string.format("%s · 粉榜 #%s · 周舞台 #%s · %s 分",
                tostring(rankings.weekKey or ""),
                tostring(my.fansRank or "-"),
                tostring(my.stageRank or "-"),
                FormatNumber(my.weeklyStage or 0)),
            nil, nil),
        segRow,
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

end
