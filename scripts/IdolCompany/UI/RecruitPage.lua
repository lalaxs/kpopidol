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
        -- 试镜入口：黑色底图上放"开始试镜"按钮（与制作页"制作歌曲"同款），点击后在弹窗中选择三档试镜方式。
        local function openAuditionModal()
            local unlocks = sim.GetCompanyUnlocks and sim:GetCompanyUnlocks() or nil
            local tiers = { { id = "normal", variant = "primary" }, { id = "high", variant = "primary" }, { id = "star", variant = "primary" } }
            local buttons = {}
            for _, item in ipairs(tiers) do
                local tier = Catalogs.AUDITION[item.id]
                if tier then
                    local locked = unlocks and unlocks.audition and not unlocks.audition[item.id].unlocked
                    local requireLevel = tier.unlockLevel or 1
                    local text = locked
                        and string.format("%s\n公司 Lv.%d 解锁", tier.label, requireLevel)
                        or string.format("%s\n花费 %d 星光", tier.label, tonumber(tier.starFee) or 0)
                    table.insert(buttons, UI.Button {
                        text = text,
                        variant = item.variant,
                        disabled = locked,
                        width = "100%",
                        height = 64,
                        fontSize = 12,
                        borderRadius = 18,
                        borderWidth = 0,
                        onClick = function()
                            local ok = run("StartAudition", { tier = item.id })
                            if ok and ctx.CloseModal then ctx.CloseModal() end
                            if ok and ctx.Rebuild then ctx.Rebuild() end
                        end,
                    })
                end
            end
            if ctx.OpenModal then
                ctx.OpenModal({
                    key = "audition_choose",
                    title = "选择试镜方式",
                    subtitle = "试镜发掘更多练习生。高潜/星级试镜随公司等级解锁。",
                    body = function()
                        return UI.Panel {
                            gap = 8,
                            children = buttons,
                        }
                    end,
                })
            end
        end

        -- 黑色底图（试镜标题 + 描述 + 开始试镜按钮）
        table.insert(children, UI.Panel {
            padding = 14,
            gap = 10,
            backgroundColor = COLORS.hero,
            borderColor = COLORS.line,
            borderWidth = 1,
            boxShadow = PANEL_SHADOW,
            children = {
                UI.Label { text = "试镜", fontSize = 18, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
                UI.Label {
                    text = "试镜发掘更多练习生。高潜/星级试镜随公司等级解锁。",
                    fontSize = 10,
                    fontColor = COLORS.heroSub,
                    whiteSpace = "normal",
                },
                UI.Panel {
                    flexDirection = "row",
                    gap = 8,
                    children = {
                        UI.Button {
                            text = "开始试镜", variant = "primary",
                            height = 48, fontSize = 13, flexGrow = 1, borderWidth = 0, borderRadius = 14,
                            onClick = function() openAuditionModal() end,
                        },
                    },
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
