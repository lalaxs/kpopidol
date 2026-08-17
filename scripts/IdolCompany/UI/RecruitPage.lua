--[[
  RecruitPage.lua — registers into M2Pages table
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Hero = Shared.Hero

function M2Pages.BuildRecruit(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local run = ctx.RunCommand
    local status = sim:GetRecruitmentStatus()
    local audition = status.audition
    local active = audition and audition.active

    local children = {}

    if not active then
        table.insert(children, Hero(UI, COLORS, PANEL_SHADOW, "试镜",
            "试镜发掘更多练习生",
            nil, nil))
        table.insert(children, UI.Panel {
            flexDirection = "row", gap = 10,
            children = {
                UI.Button {
                    text = "普通\n花费 18,000",
                    variant = "secondary",
                    height = 64, fontSize = 12, flexGrow = 1,
                    borderRadius = 18, borderWidth = 0,
                    onClick = function() run("StartAudition", { tier = "normal" }) end,
                },
                UI.Button {
                    text = "高级\n花费 42,000",
                    variant = "primary",
                    height = 64, fontSize = 12, flexGrow = 1,
                    borderRadius = 18, borderWidth = 0,
                    onClick = function() run("StartAudition", { tier = "high" }) end,
                },
            },
        })
    else
        local tierLabel = (Catalogs.AUDITION[audition.tier] and Catalogs.AUDITION[audition.tier].label) or audition.tier
        table.insert(children, Hero(UI, COLORS, PANEL_SHADOW, tierLabel .. " 进行中",
            string.format("已签约 %d 人", audition.signedCount or 0),
            "结束试镜", function()
                M2Pages.Confirm(ctx, "结束试镜", "未签约候选人将离场作废，无法再签。", "结束试镜", function()
                    run("EndAudition", {})
                end)
            end))

        -- 试镜 2 列全身立绘卡
        local cards = {}
        for _, card in ipairs(audition.cards or {}) do
            local c = card.candidate
            local disabled = card.signed or card.dismissed
            local badge
            if card.signed then badge = "已签约"
            elseif card.dismissed then badge = "已离场"
            end
            table.insert(cards, IdolWidgets.IdolCard(ctx, {
                candidate = c,
                badge = badge,
                onClick = function()
                    if disabled then return end
                    IdolWidgets.OpenCandidateProfile(ctx, card)
                end,
            }))
        end
        table.insert(children, IdolWidgets.IdolCardGrid(ctx, cards, 3))
    end

    if active then
        return children
    end

    local idols = sim:GetIdols()
    if #idols == 0 then
        table.insert(children, UI.Label { text = "还没有签约练习生。", fontSize = 11, fontColor = COLORS.caption })
    else
        local cards = {}
        for _, idol in ipairs(idols) do
            local iid = idol.id
            table.insert(cards, IdolWidgets.IdolCard(ctx, {
                idol = idol,
                sim = sim,
                onClick = function() M2Pages.OpenIdolProfile(ctx, iid) end,
            }))
        end
        table.insert(children, IdolWidgets.IdolCardGrid(ctx, cards, 3))
    end
    return children
end

end
