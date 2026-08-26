--[[
  RecruitPage.lua — registers into M2Pages table
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Hero = Shared.Hero

-- 成员/试镜候选卡片：统一拉高 20%（原总高 96+72=168 → 202），角色形象同步放大 20%
local TALL_FIGURE_AREA_HEIGHT = 130
local TALL_FIGURE_WIDTH = 86
local TALL_FIGURE_HEIGHT = 106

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
        -- 档位卡牌：横排 3 张，双行 Label 结构（UI.Button 的 nvgText 不支持 \n 换行，会把换行符渲染成方块）；
        -- 用填充色区分档位层级，不使用描边。
        local function openAuditionModal()
            local unlocks = sim.GetCompanyUnlocks and sim:GetCompanyUnlocks() or nil
            local tiers = { "normal", "high", "star" }
            -- 三档配色：普通（浅粉）→ 高潜（浅紫）→ 星级（深色）
            local tierTints = {
                normal = {
                    bg = COLORS.chip, fg = COLORS.text, feeFg = COLORS.primaryPressed, subFg = COLORS.caption,
                },
                high = {
                    bg = { 232, 226, 255, 255 }, fg = COLORS.lavenderText, feeFg = COLORS.lavenderText, subFg = COLORS.muted,
                },
                star = {
                    bg = COLORS.hero, fg = COLORS.white, feeFg = COLORS.lemon, subFg = COLORS.heroSub,
                },
            }
            local lockedTint = {
                bg = COLORS.disabled, fg = COLORS.caption, feeFg = COLORS.caption, subFg = COLORS.caption,
            }
            local cards = {}
            for _, tierId in ipairs(tiers) do
                local tier = Catalogs.AUDITION[tierId]
                if tier then
                    local unlockInfo = unlocks and unlocks.audition and unlocks.audition[tierId]
                    local locked = unlockInfo and not unlockInfo.unlocked
                    local requireLevel = (unlockInfo and unlockInfo.requireLevel) or (tier.unlockLevel or 1)
                    local starFee = tonumber(tier.starFee) or 0
                    local rarePct = math.floor((tonumber(tier.rareChance) or 0) * 100)
                    local tint = locked and lockedTint or (tierTints[tierId] or tierTints.normal)
                    local submitting = false
                    table.insert(cards, UI.Panel {
                        flexGrow = 1,
                        flexBasis = 0,
                        height = 252,
                        flexShrink = 0,
                        alignItems = "center",
                        justifyContent = "center",
                        gap = 9,
                        borderRadius = 20,
                        backgroundColor = tint.bg,
                        boxShadow = locked and nil or PANEL_SHADOW,
                        onClick = locked and nil or function()
                            if submitting then return end
                            -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                            submitting = Shared.SubmitCommand(ctx, "StartAudition", { tier = tierId }, function(success)
                                submitting = false
                                if success and ctx.CloseModal then ctx.CloseModal() end
                                if success and ctx.Rebuild then ctx.Rebuild() end
                            end)
                        end,
                        children = {
                            -- 档位名
                            UI.Label {
                                text = tier.label,
                                fontSize = 17,
                                fontWeight = "bold",
                                fontColor = tint.fg,
                                maxLines = 1,
                            },
                            -- 花费 / 锁定提示
                            locked and UI.Label {
                                text = string.format("Lv.%d 解锁", requireLevel),
                                fontSize = 11,
                                fontWeight = "bold",
                                fontColor = COLORS.caption,
                                maxLines = 1,
                            } or UI.Label {
                                text = string.format("花费 %d 星光", starFee),
                                fontSize = 13,
                                fontWeight = "bold",
                                fontColor = tint.feeFg,
                                maxLines = 1,
                            },
                            -- 稀有率
                            UI.Label {
                                text = string.format("稀有率 %d%%", rarePct),
                                fontSize = 11,
                                fontColor = tint.subFg,
                                maxLines = 1,
                            },
                        },
                    })
                end
            end
            if ctx.OpenModal then
                ctx.OpenModal({
                    key = "audition_choose",
                    title = "选择试镜方式",
                    subtitle = "试镜发掘更多练习生。高潜/星级试镜随公司等级解锁。",
                    -- 竖屏比例固定高度：比内容略高一点，底部留少量空隙
                    modalSize = "md",
                    modalFit = "portrait",
                    modalHeightRatio = 0.46,
                    contentPadding = { 16, 16, 20, 16 },
                    contentGap = 12,
                    body = function()
                        return UI.Panel {
                            flexGrow = 1,
                            justifyContent = "center",
                            children = {
                                UI.Panel {
                                    flexDirection = "row",
                                    alignItems = "stretch",
                                    gap = 8,
                                    children = cards,
                                },
                            },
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
                figureAreaHeight = TALL_FIGURE_AREA_HEIGHT,
                figureWidth = TALL_FIGURE_WIDTH,
                figureHeight = TALL_FIGURE_HEIGHT,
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
                figureAreaHeight = TALL_FIGURE_AREA_HEIGHT,
                figureWidth = TALL_FIGURE_WIDTH,
                figureHeight = TALL_FIGURE_HEIGHT,
                onClick = function() M2Pages.OpenIdolProfile(ctx, iid) end,
            }))
        end
        table.insert(children, IdolWidgets.IdolCardGrid(ctx, cards, 3))
    end
    return children
end

end
