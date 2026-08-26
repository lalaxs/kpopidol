--[[
  TrophyRoom.lua — 奖项殿堂：组合的奖杯墙

  设计参考（现实韩娱 → 游戏内）：
  · 专辑认证      → Circle Chart 金 / 铂金 / 钻石唱片认证（按累计销量）
  · 杂志封面      → Vogue / Elle 等顶级时尚杂志资源（按拍摄通告完成次数）
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local TrophyService = require("IdolCompany.Domain.TrophyService")
local TrophyMark = require("IdolCompany.UI.TrophyMark")
local FormatNumber = Shared.FormatNumber
local GetGroup = Shared.GetGroup

-- 里程碑档位 → 奖杯颜色：金 / 铂金（银杯）/ 钻石（青瓷杯）
local TIER_VARIANTS = { gold = "gold", platinum = "silver", diamond = "jade" }

-- 专辑认证（对应 Circle Chart）：金 / 铂金 / 钻石（按累计销量）
local CERTIFICATIONS = {
    { id = "gold", label = "金唱片", threshold = 5000, variant = "gold", tint = { 239, 194, 76, 255 } },
    { id = "platinum", label = "铂金唱片", threshold = 20000, variant = "silver", tint = { 198, 212, 228, 255 } },
    { id = "diamond", label = "钻石唱片", threshold = 50000, variant = "jade", tint = { 133, 158, 229, 255 } },
}

--- 里程碑档位奖杯颜色（未达标灰杯）
local function MilestoneVariant(exposure)
    local tier = TrophyService.ExposureTier(exposure)
    return tier and (TIER_VARIANTS[tier.id] or "gold") or "dim"
end

--- 奖杯卡：奖杯 + 名称 + 数量（紧凑布局，不依赖弹窗内滚动）
local function TrophyCard(UI, COLORS, opts)
    local has = opts.count > 0
    return UI.Panel {
        flexGrow = 1, flexBasis = 0,
        alignItems = "center", gap = 3,
        padding = { 8, 6 },
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
        children = {
            TrophyMark {
                width = 34, height = 40,
                variant = has and opts.variant or "dim",
            },
            UI.Label {
                text = opts.name,
                fontSize = 10, fontWeight = "bold",
                fontColor = COLORS.text, maxLines = 1, textAlign = "center",
            },
            UI.Label {
                text = has and opts.countText or opts.emptyText,
                fontSize = 10, fontWeight = "bold",
                fontColor = has and opts.tint or COLORS.caption,
                maxLines = 1, textAlign = "center",
            },
        },
    }
end

--- 里程碑卡：按累计销量分档显示奖杯 + 累计销量
local function MilestoneCard(UI, COLORS, opts)
    local exposure = opts.exposure or 0
    local tier = TrophyService.ExposureTier(exposure)
    return TrophyCard(UI, COLORS, {
        name = opts.name,
        variant = MilestoneVariant(exposure),
        count = tier and 1 or 0,
        countText = string.format("累计%s %s", opts.unit, FormatNumber(exposure)),
        emptyText = "未达里程碑",
        tint = tier and COLORS.mintText or COLORS.caption,
    })
end

--- 专辑认证卡：奖杯 + 名称 + 状态
local function CertCard(UI, COLORS, def, totalSales)
    local unlocked = totalSales >= def.threshold
    return UI.Panel {
        flexGrow = 1, flexBasis = 0,
        alignItems = "center", gap = 4,
        padding = { 8, 6 },
        backgroundColor = COLORS.surface,
        borderColor = unlocked and def.tint or COLORS.line,
        borderWidth = 1, borderRadius = 12,
        children = {
            TrophyMark {
                width = 34, height = 40,
                variant = unlocked and (TIER_VARIANTS[def.variant] or "gold") or "dim",
            },
            UI.Label {
                text = def.label,
                fontSize = 12, fontWeight = "bold",
                fontColor = COLORS.text, maxLines = 1, textAlign = "center",
            },
            UI.Label {
                text = unlocked and "已认证" or string.format("累计销量 %s", FormatNumber(def.threshold)),
                fontSize = 10, fontWeight = "bold",
                fontColor = unlocked and COLORS.mintText or COLORS.caption,
                maxLines = 1, textAlign = "center",
            },
        },
    }
end

function M2Pages.OpenGroupTrophies(ctx, groupId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ctx.OpenModal({
        key = "group_trophies",
        title = "奖项殿堂",
        modalFit = "portrait",
        modalHeightRatio = 0.98,
        contentPadding = { 14, 16, 30, 16 },
        body = function()
            local group = GetGroup(sim, groupId)
            if not group then
                return UI.Label { text = "组合不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            local t = TrophyService.CollectGroupTrophies(sim, group)
            local kids = {}

            -- 撑高弹窗并留底部余量：minHeight 让内容区占满可用高度，内容下方自然留白
            local screenH = (UI.GetHeight and UI.GetHeight()) or 800
            local bodyMinH = math.max(360, math.floor(screenH * 0.95) - 100)

            -- 顶部统计卡：累计销量 / 累计发行
            local function StatCard(label, value, tint)
                return UI.Panel {
                    flexGrow = 1, flexBasis = 0, padding = 8, gap = 2,
                    alignItems = "center",
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                    children = {
                        UI.Label {
                            text = value, fontSize = 18, fontWeight = "bold",
                            fontColor = tint or COLORS.text, maxLines = 1,
                        },
                        UI.Label { text = label, fontSize = 10, fontColor = COLORS.caption, maxLines = 1 },
                    },
                }
            end
            table.insert(kids, UI.Panel {
                flexDirection = "row", gap = 8,
                children = {
                    StatCard("累计销量", FormatNumber(t.totalSales), COLORS.lemonText),
                    StatCard("累计发行", tostring(t.totalReleases)),
                },
            })

            -- 奖杯列表：专辑认证 + 杂志封面（4 个一行，同尺寸）
            do
                local cards = {}
                for _, def in ipairs(CERTIFICATIONS) do
                    table.insert(cards, CertCard(UI, COLORS, def, t.totalSales))
                end
                -- 杂志封面（杂志销量里程碑：人气越旺，杂志越好卖，与专辑认证同口径分档）
                table.insert(cards, MilestoneCard(UI, COLORS, {
                    name = "杂志封面",
                    exposure = t.magazineSales or 0,
                    unit = "销量",
                }))
                -- 每行 4 个，不足 4 个补透明占位保持等宽
                for i = 1, #cards, 4 do
                    local rowKids = {}
                    local filled = 0
                    for j = i, math.min(#cards, i + 3) do
                        table.insert(rowKids, cards[j])
                        filled = filled + 1
                    end
                    for _ = filled + 1, 4 do
                        table.insert(rowKids, UI.Panel { flexGrow = 1, flexBasis = 0 })
                    end
                    table.insert(kids, UI.Panel { flexDirection = "row", gap = 8, children = rowKids })
                end
            end

            -- 空态引导
            local anyTrophy = t.totalSales > 0 or (t.magazineSales or 0) > 0
            if not anyTrophy then
                table.insert(kids, UI.Label {
                    text = "还没有荣誉。专辑与杂志攒足销量，就能点亮唱片认证与杂志里程碑。",
                    fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                })
            end

            -- 底部留白
            table.insert(kids, UI.Panel { height = 30, flexShrink = 0 })

            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, minHeight = bodyMinH, children = kids }
        end,
    })
end

end
