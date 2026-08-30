--[[
  TrophyRoom.lua — 奖项殿堂：组合在各舞台 / 通告赢得的奖杯墙

  设计参考（现实韩娱 → 游戏内）：
  · 打歌节目一位  → 新秀场 / 音源银行等打歌舞台；分数达一位线金杯，前三线银杯（无真实榜单的近似口径）
  · 综艺          → 收视里程碑（对标综艺收视率）；各节目按生涯累计收视分档
  · 电台          → 收听里程碑（对标可视电台/YouTube 播放量认证）；各节目按累计收听分档
  · 专辑认证      → Circle Chart 金 / 铂金 / 钻石唱片认证（按累计销量）
  · 杂志封面      → Vogue / Elle 等顶级时尚杂志资源（按拍摄通告完成次数）
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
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

-- 打歌奖杯按名次分级：拿过一位 → 金杯；只进过前三 → 银杯；未进前三 → 灰杯
local function MusicVariant(count)
    if (count and count.ones or 0) > 0 then return "gold" end
    if (count and count.podiums or 0) > 0 then return "silver" end
    return "dim"
end

-- 奖杯墙固定 8 个节目奖位（对齐原版 4×3 奖杯墙：4 打歌 + 2 综艺 + 2 电台 + 3 认证 + 1 杂志）。
-- 节目池后续扩充的节目（争冠秀 / 音乐主场 / 粉丝见面会）荣誉照常累计进"累计一位"总数，只是不占奖位。
local TROPHY_PROGRAM_IDS = {
    "tue_show", "fri_show", "sun_show", "thu_show",   -- 打歌：新秀场 / 音源银行 / 国民歌谣 / 频道之夜
    "variety_cover", "variety_weekly",                -- 综艺：名曲挑战 / 一周偶像秀
    "radio_midnight", "radio_street",                 -- 电台：午夜电台（原「偶像电台」奖位）/ 街头流行电台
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
            local counts = t.counts
            local kids = {}

            -- 撑高弹窗并留底部余量：minHeight 让内容区占满可用高度，内容下方自然留白
            local screenH = (UI.GetHeight and UI.GetHeight()) or 800
            local bodyMinH = math.max(360, math.floor(screenH * 0.95) - 100)

            -- 顶部统计卡：累计一位 / 累计销量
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
                    StatCard("累计一位", tostring(t.totalOnes), COLORS.lemonText),
                    StatCard("累计销量", FormatNumber(t.totalSales)),
                },
            })

            -- 奖杯列表：打歌一位 + 综艺/电台里程碑 + 专辑认证 + 杂志封面，合并为同一列表（4 个一行，同尺寸）
            do
                local cards = {}
                for _, programId in ipairs(TROPHY_PROGRAM_IDS) do
                    local program = Catalogs.Program(programId)
                    if program then
                        local c = counts[program.id] or { ones = 0, podiums = 0, exposure = 0, shows = 0 }
                        if program.category == "music_show" then
                            local ones, podiums = c.ones or 0, c.podiums or 0
                            local mainCount, countText, tint
                            if ones > 0 then
                                mainCount, countText, tint = ones, string.format("一位 ×%d", ones), COLORS.lemonText
                            elseif podiums > 0 then
                                mainCount, countText, tint = podiums, string.format("前三 ×%d", podiums), { 132, 148, 168, 255 }
                            else
                                mainCount, countText, tint = 0, nil, nil
                            end
                            table.insert(cards, TrophyCard(UI, COLORS, {
                                name = program.name,
                                variant = MusicVariant(c),
                                count = mainCount,
                                countText = countText,
                                emptyText = "未进前三",
                                tint = tint,
                            }))
                        elseif program.category == "variety" or program.category == "radio" then
                            table.insert(cards, MilestoneCard(UI, COLORS, {
                                name = program.name,
                                exposure = c.exposure or 0,
                                unit = program.category == "variety" and "收视" or "收听",
                            }))
                        end
                    end
                end
                -- 专辑认证（销量里程碑）并入同一列表
                for _, def in ipairs(CERTIFICATIONS) do
                    table.insert(cards, CertCard(UI, COLORS, def, t.totalSales))
                end
                -- 杂志封面（杂志销量里程碑：人气越旺，杂志越好卖，与专辑认证同口径分档）
                table.insert(cards, MilestoneCard(UI, COLORS, {
                    name = "杂志封面",
                    exposure = t.magazineSales or 0,
                    unit = "销量",
                }))
                -- 每行 4 个（与一位卡片同尺寸），不足 4 个补透明占位保持等宽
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
            local anyTrophy = (t.totalOnes + t.totalPodiums) > 0 or t.totalSales > 0 or (t.magazineSales or 0) > 0
            if not anyTrophy then
                for _, programId in ipairs(TROPHY_PROGRAM_IDS) do
                    local c = counts[programId]
                    if c and (c.exposure or 0) > 0 then anyTrophy = true break end
                end
            end
            if not anyTrophy then
                table.insert(kids, UI.Label {
                    text = "还没有荣誉。出道后报名打歌，榜单第一拿金杯、前三拿银杯；综艺 / 电台攒足收视与收听，专辑与杂志攒足销量，也能点亮里程碑。",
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
