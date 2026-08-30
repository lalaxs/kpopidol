--[[
  CompanyPanel.lua — 公司经营面板：等级/经验进度、每周评级(金·银·铜)、等级解锁清单
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local FormatNumber = Shared.FormatNumber

--- 评级徽章：金/银/铜小胶囊（未上榜为灰色）
local function RatingBadge(UI, ratingId, opts)
    opts = opts or {}
    local def = Catalogs.RatingDef(ratingId)
    local textColor = (ratingId == "none") and { 120, 112, 125, 255 } or { 60, 40, 20, 255 }
    return UI.Panel {
        flexDirection = "row", alignItems = "center",
        height = opts.height or 24, padding = { 0, 10 },
        borderRadius = 999, flexShrink = 0,
        backgroundColor = def.color,
        children = {
            UI.Label {
                text = opts.long and def.label or def.short,
                fontSize = opts.fontSize or 11, fontWeight = "bold",
                fontColor = textColor, maxLines = 1,
            },
        },
    }
end

--- 解锁清单一行：左侧 名称+当前值，右侧 下一解锁提示
local function UnlockRow(UI, COLORS, opts)
    local unlocked = opts.unlocked
    local valueColor = unlocked and COLORS.mintText or COLORS.caption
    return UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "space-between",
        gap = 12,
        children = {
            UI.Panel {
                flexDirection = "row", alignItems = "center", gap = 8,
                flexShrink = 0,
                children = {
                    UI.Label { text = opts.label, fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                    UI.Label { text = opts.value, fontSize = 12, fontWeight = "bold", fontColor = valueColor, maxLines = 1 },
                },
            },
            UI.Label {
                text = opts.next or (unlocked and "" or "未解锁"),
                fontSize = 10, fontColor = COLORS.caption,
                flexShrink = 1, maxLines = 1,
            },
        },
    }
end

function M2Pages.OpenCompanyPanel(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    if not sim.GetCompanyGrowth then return end
    local growth = sim:GetCompanyGrowth()
    local unlocks = sim:GetCompanyUnlocks()
    local rating = sim:GetCompanyRating()
    local cap = sim.GetCompanyGrowthSummary and sim:GetCompanyGrowthSummary() or {}

    ctx.OpenModal({
        key = "company_growth",
        title = "公司经营",
        modalSize = "md",
        contentGap = 8,
        body = function()
            local history = rating.history or {}
            local historyTail = {}
            for i = math.max(1, #history - 4), #history do
                table.insert(historyTail, history[i])
            end
            -- 最新一次评级的名次/总人数（新档无历史时显示 "-"，避免 %d 收到字符串报错）
            local lastRankText, lastTotalText = "-", "-"
            if #history > 0 then
                lastRankText = history[#history].rank or "-"
                lastTotalText = history[#history].total or "-"
            end

            return UI.Panel {
                gap = 12,
                children = {
                    -- 等级卡片：公司等级 + 评级徽章 + 经验进度条
                    UI.Panel {
                        padding = 12, gap = 10,
                        backgroundColor = COLORS.surfacePink,
                        borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                        children = {
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 10,
                                children = {
                                    UI.Label {
                                        text = string.format("公司等级 Lv.%d", growth.level or 1),
                                        fontSize = 22, fontWeight = "bold", fontColor = COLORS.text,
                                        maxLines = 1,
                                    },
                                    RatingBadge(UI, rating.rating, { long = true, fontSize = 12, height = 28 }),
                                },
                            },
                            UI.ProgressBar {
                                value = growth.pct or 0, max = 1,
                                height = 12, variant = "primary",
                                showLabel = false,
                                backgroundColor = COLORS.disabled,
                                borderColor = COLORS.line, borderWidth = 1,
                            },
                        },
                    },
                    -- 本周评级：周评分 / 名次 + 近5周
                    UI.Panel {
                        padding = 12, gap = 8,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                        children = {
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 10,
                                children = {
                                    UI.Label {
                                        text = string.format("周评分 %s", FormatNumber(rating.weeklyScore or 0)),
                                        fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                                    },
                                    UI.Label {
                                        text = string.format("本周池内第 %s / %s 名", lastRankText, lastTotalText),
                                        fontSize = 10, fontColor = COLORS.caption, maxLines = 1, flexShrink = 1,
                                    },
                                },
                            },
                            UI.Label {
                                text = rating.ratingDef and rating.ratingDef.desc or "",
                                fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                            },
                            -- 近5周评级
                            #historyTail > 0 and UI.Panel {
                                flexDirection = "row", alignItems = "center", gap = 8, flexWrap = "wrap",
                                children = (function()
                                    local chips = {
                                        UI.Label { text = "近5周", fontSize = 9, fontColor = COLORS.caption, flexShrink = 0, maxLines = 1 },
                                    }
                                    for _, item in ipairs(historyTail) do
                                        local def = Catalogs.RatingDef(item.rating)
                                        table.insert(chips, UI.Panel {
                                            flexDirection = "row", alignItems = "center", gap = 4,
                                            height = 20, padding = { 0, 8 }, borderRadius = 999,
                                            backgroundColor = def.color,
                                            children = {
                                                UI.Label {
                                                    text = string.format("W%s %s",
                                                        tostring(item.weekKey or ""):match("W(%d+)$") or "?",
                                                        item.rating == "none" and "未上榜" or def.short),
                                                    fontSize = 9, fontWeight = "bold",
                                                    fontColor = (item.rating == "none") and { 120, 112, 125, 255 } or { 60, 40, 20, 255 },
                                                    maxLines = 1,
                                                },
                                            },
                                        })
                                    end
                                    return chips
                                end)(),
                            } or nil,
                        },
                    },
                    -- 等级解锁清单
                    UI.Panel {
                        padding = 12, gap = 8,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                        children = {
                            UI.Label { text = "等级解锁", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
                            UnlockRow(UI, COLORS, {
                                label = "员工工位",
                                value = string.format("%d 席", (cap.staffSlots or 1)),
                                unlocked = true,
                                next = "办公室升级最多拓展至 20 席",
                            }),
                            UnlockRow(UI, COLORS, {
                                label = "高潜试镜",
                                value = (unlocks.audition and unlocks.audition.high and unlocks.audition.high.unlocked) and "已解锁" or "未解锁",
                                unlocked = unlocks.audition and unlocks.audition.high and unlocks.audition.high.unlocked or false,
                                next = (unlocks.audition and unlocks.audition.high and unlocks.audition.high.unlocked)
                                    and "可开启高潜试镜"
                                    or "公司 Lv.3 解锁高潜试镜",
                            }),
                            UnlockRow(UI, COLORS, {
                                label = "星级试镜",
                                value = (unlocks.audition and unlocks.audition.star and unlocks.audition.star.unlocked) and "已解锁" or "未解锁",
                                unlocked = unlocks.audition and unlocks.audition.star and unlocks.audition.star.unlocked or false,
                                next = (unlocks.audition and unlocks.audition.star and unlocks.audition.star.unlocked)
                                    and "可开启星级试镜"
                                    or "公司 Lv.8 解锁星级试镜",
                            }),
                            UnlockRow(UI, COLORS, {
                                label = "组合规模",
                                value = string.format("最多 %d 人", unlocks.groupSize and unlocks.groupSize.cap or 5),
                                unlocked = unlocks.groupSize and unlocks.groupSize.cap >= 5,
                                next = unlocks.groupSize and unlocks.groupSize.nextCapAt
                                    and string.format("公司 Lv.%d 扩至 %d 人", unlocks.groupSize.nextCapAt,
                                        unlocks.groupSize.cap == 5 and 6 or 7)
                                    or "已达最大规模",
                            }),
                            UnlockRow(UI, COLORS, {
                                label = "练习室",
                                value = string.format("%d 间", unlocks.practiceRooms and unlocks.practiceRooms.cap or 1),
                                unlocked = unlocks.practiceRooms and unlocks.practiceRooms.cap >= 1,
                                next = unlocks.practiceRooms and unlocks.practiceRooms.nextCapAt
                                    and string.format("公司 Lv.%d 解锁第 %d 间", unlocks.practiceRooms.nextCapAt,
                                        (unlocks.practiceRooms.cap or 1) + 1)
                                    or "已达最大规模",
                            }),
                            UnlockRow(UI, COLORS, {
                                label = "休息室",
                                value = string.format("%d 间", unlocks.loungeRooms and unlocks.loungeRooms.cap or 1),
                                unlocked = unlocks.loungeRooms and unlocks.loungeRooms.cap >= 1,
                                next = unlocks.loungeRooms and unlocks.loungeRooms.nextCapAt
                                    and string.format("公司 Lv.%d 解锁第 %d 间", unlocks.loungeRooms.nextCapAt,
                                        (unlocks.loungeRooms.cap or 1) + 1)
                                    or "已达最大规模",
                            }),
                        },
                    },
                },
            }
        end,
        -- 关闭走右上角 X，不再提供 footer 关闭按钮
    })
end

end
