--[[
  CompanyOverview.lua — 办公室「公司概况」：今日资源快照 + 昨日经营报告（日薪支出/涨粉）
  + 昨日音源榜 + 本周排行榜上榜情况
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local FormatNumber = Shared.FormatNumber

-- 昨日涨粉构成文案（与 Shared.TrackDayFanGain 的 source 对应）
local FAN_SOURCE_LABELS = {
    stage = "打歌舞台",
    sales = "专辑销量",
    activity = "日常活动",
    trend = "热搜趋势",
}

-- 平台展示顺序（与音源榜页签一致）
local CHART_PLATFORM_ORDER = {
    { id = "stark", label = "Mellow" },
    { id = "wave", label = "Genius" },
    { id = "echo", label = "Buzz" },
}

-- 弹窗内容区高度固定：body 撑满全屏弹窗，内部滚动
local MODAL_HEIGHT_RATIO = 0.78
local MODAL_FIXED_EXTRA = 84

-- 让 ScrollView 在非触摸输入（鼠标/笔）下也能拖动滚动（与打歌舞台/音源榜一致）
local function EnableDragScroll(scroll)
    if not scroll then return scroll end
    function scroll:OnPanStart(event)
        if not self.props.scrollX and not self.props.scrollY then
            return false
        end
        if self.CancelSnap_ then self:CancelSnap_() end
        self.state.isDragging = true
        self.dragStartScrollX_ = self.state.scrollX
        self.dragStartScrollY_ = self.state.scrollY
        self.state.velocityX = 0
        self.state.velocityY = 0
        return true
    end
    function scroll:OnPanMove(event)
        if not self.state.isDragging then return end
        local dx = self.props.scrollX and -event.totalDeltaX or 0
        local dy = self.props.scrollY and -event.totalDeltaY or 0
        self:SetScroll(
            self.dragStartScrollX_ + dx,
            self.dragStartScrollY_ + dy
        )
        self.state.velocityX = -event.deltaX
        self.state.velocityY = -event.deltaY
    end
    function scroll:OnPanEnd(event)
        if not self.state.isDragging then return end
        self.state.isDragging = false
        self.state.velocityX = 0
        self.state.velocityY = 0
    end
    return scroll
end

--- 公司实力榜奖牌（前 10 名上榜区），未上榜返回 nil
local function CompanyMedal(rank)
    if not rank or rank < 1 or rank > 10 then return nil end
    for _, badge in ipairs(Catalogs.COMPANY_RATING_BADGES or {}) do
        if rank >= badge.rankFrom and rank <= badge.rankTo then
            return badge.rating
        end
    end
    return nil
end

function M2Pages.OpenCompanyOverview(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local f = sim:GetFinancialSummary()
    local yesterday = sim:GetYesterdayReport()
    local chartSummary = sim:GetYesterdayChartSummary()
    local ranking = sim:GetRankingStatus()
    local shadow = ctx.PANEL_SHADOW

    -- 区块标题：左侧主色条 + 标题
    local function SectionTitle(text)
        return UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 8,
            children = {
                UI.Panel { width = 4, height = 16, borderRadius = 2, backgroundColor = COLORS.primary },
                UI.Label { text = text, fontSize = 14, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
            },
        }
    end

    -- 标准内容卡：白底 + 细边框 + 轻阴影
    local function Card(children)
        return UI.Panel {
            gap = 10,
            padding = 12,
            borderRadius = 16,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line,
            borderWidth = 1,
            boxShadow = shadow,
            children = children,
        }
    end

    -- 金/银/铜奖牌胶囊
    local function MedalChip(medalId)
        local def = Catalogs.RatingDef(medalId)
        return UI.Panel {
            flexDirection = "row", alignItems = "center",
            height = 20, padding = { 0, 8 },
            borderRadius = 999, flexShrink = 0,
            backgroundColor = def.color,
            children = {
                UI.Label {
                    text = def.short,
                    fontSize = 9, fontWeight = "bold",
                    fontColor = { 60, 40, 20, 255 },
                    maxLines = 1,
                },
            },
        }
    end

    -- 涨粉来源胶囊：标签 + 数量
    local function FanSourceChip(source, amount)
        return UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 4,
            height = 26, padding = { 0, 10 },
            borderRadius = 999,
            backgroundColor = COLORS.chip,
            children = {
                UI.Label { text = FAN_SOURCE_LABELS[source] or source, fontSize = 11, fontColor = COLORS.text, maxLines = 1 },
                UI.Label {
                    text = "+" .. FormatNumber(amount),
                    fontSize = 11, fontWeight = "bold", fontColor = COLORS.mintText, maxLines = 1,
                },
            },
        }
    end

    ctx.OpenModal({
        key = "company_overview",
        title = "公司概况",
        subtitle = (sim.state.name or "") .. " · " .. sim:GetTimeText(),
        modalSize = "fullscreen",
        contentPadding = 16,
        contentGap = 12,
        body = function()
            local screenH = (UI.GetHeight and UI.GetHeight()) or 800
            local fixedBodyHeight = math.max(320, math.floor(screenH * MODAL_HEIGHT_RATIO) - MODAL_FIXED_EXTRA)

            local kids = {}

            -- ===== 今日资源快照 =====
            local snapshotCells = {}
            local snapshotDefs = {
                { label = "资金", value = f.cash },
                { label = "粉丝", value = f.fans },
                { label = "灵感", value = f.inspiration },
            }
            for index, def in ipairs(snapshotDefs) do
                if index > 1 then
                    table.insert(snapshotCells, UI.Panel {
                        width = 1, height = 30, flexShrink = 0,
                        backgroundColor = { 255, 255, 255, 36 },
                    })
                end
                table.insert(snapshotCells, UI.Panel {
                    flexGrow = 1, flexBasis = 0,
                    alignItems = "center", gap = 2,
                    children = {
                        UI.Label { text = def.label, fontSize = 10, fontColor = COLORS.heroSub, maxLines = 1 },
                        UI.Label {
                            text = FormatNumber(def.value),
                            fontSize = 18, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1,
                        },
                    },
                })
            end
            table.insert(kids, UI.Panel {
                padding = 14, gap = 10,
                backgroundColor = COLORS.hero, borderRadius = 16,
                children = {
                    UI.Panel {
                        flexDirection = "row", alignItems = "center", gap = 8,
                        children = snapshotCells,
                    },
                    UI.Panel { height = 1, backgroundColor = { 255, 255, 255, 26 } },
                    UI.Panel {
                        flexDirection = "row", alignItems = "center", justifyContent = "space-between",
                        children = {
                            UI.Label { text = "当前日薪", fontSize = 11, fontColor = COLORS.heroSub, maxLines = 1 },
                            UI.Label {
                                text = FormatNumber(f.dailyPayroll) .. " / 天",
                                fontSize = 13, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1,
                            },
                        },
                    },
                },
            })

            -- ===== 昨日经营报告 =====
            table.insert(kids, SectionTitle("昨日经营报告"))
            local reportKids = {
                -- 日薪支出 | 涨粉 双大数字对比
                UI.Panel {
                    flexDirection = "row", gap = 10,
                    children = {
                        UI.Panel {
                            flexGrow = 1, flexBasis = 0,
                            alignItems = "center", gap = 2,
                            padding = { 12, 10 },
                            borderRadius = 14,
                            backgroundColor = COLORS.surfacePink,
                            children = {
                                UI.Label { text = "日薪支出", fontSize = 10, fontColor = COLORS.caption, maxLines = 1 },
                                UI.Label {
                                    text = "-" .. FormatNumber(yesterday.payrollPaid or 0),
                                    fontSize = 20, fontWeight = "bold", fontColor = COLORS.coral, maxLines = 1,
                                },
                            },
                        },
                        UI.Panel {
                            flexGrow = 1, flexBasis = 0,
                            alignItems = "center", gap = 2,
                            padding = { 12, 10 },
                            borderRadius = 14,
                            backgroundColor = COLORS.surfacePink,
                            children = {
                                UI.Label { text = "涨粉", fontSize = 10, fontColor = COLORS.caption, maxLines = 1 },
                                UI.Label {
                                    text = "+" .. FormatNumber(yesterday.fanGain or 0),
                                    fontSize = 20, fontWeight = "bold", fontColor = COLORS.mintText, maxLines = 1,
                                },
                            },
                        },
                    },
                },
            }
            -- 涨粉构成：来源胶囊（有数据才显示）
            local sourceChips = {}
            for source, amount in pairs(yesterday.fanGainBySource or {}) do
                table.insert(sourceChips, FanSourceChip(source, amount))
            end
            if #sourceChips > 0 then
                table.insert(reportKids, UI.Panel {
                    flexDirection = "row", flexWrap = "wrap", gap = 8,
                    children = sourceChips,
                })
            end
            table.insert(kids, Card(reportKids))

            -- ===== 昨日音源榜（日榜） =====
            table.insert(kids, SectionTitle("昨日音源榜 · 日榜"))
            local platformColors = {
                stark = COLORS.primary,
                wave = COLORS.lavender,
                echo = COLORS.mint,
            }
            local chartRows = {}
            for _, platform in ipairs(CHART_PLATFORM_ORDER) do
                local best = chartSummary and chartSummary[platform.id]
                local accent = platformColors[platform.id] or COLORS.primary
                local leftKids = {
                    UI.Panel {
                        width = 4, height = 22, borderRadius = 2, flexShrink = 0,
                        backgroundColor = accent,
                    },
                    UI.Label {
                        text = platform.label,
                        fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, maxLines = 1,
                    },
                }
                local rightKids = {}
                if best and best.rank then
                    table.insert(rightKids, UI.Label {
                        text = best.title or "未知曲目",
                        fontSize = 12, fontColor = COLORS.muted, flexShrink = 1, maxLines = 1,
                    })
                    table.insert(rightKids, UI.Label {
                        text = "#" .. tostring(best.rank),
                        fontSize = 16, fontWeight = "bold", fontColor = accent, flexShrink = 0, maxLines = 1,
                    })
                else
                    table.insert(rightKids, UI.Label {
                        text = "未上榜",
                        fontSize = 12, fontColor = COLORS.caption, flexShrink = 0, maxLines = 1,
                    })
                end
                table.insert(chartRows, UI.Panel {
                    flexDirection = "row", alignItems = "center", justifyContent = "space-between", gap = 10,
                    height = 44, padding = { 0, 12 },
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                    children = {
                        UI.Panel {
                            flexDirection = "row", alignItems = "center", gap = 8, flexShrink = 0,
                            children = leftKids,
                        },
                        UI.Panel {
                            flexDirection = "row", alignItems = "center", gap = 8, flexShrink = 1,
                            children = rightKids,
                        },
                    },
                })
            end
            table.insert(kids, Card(chartRows))

            -- ===== 排行榜上榜情况（本周） =====
            table.insert(kids, SectionTitle("排行榜上榜情况 · 本周"))
            local rankRows = {}
            local function RankRow(label, rankText, rankColor, extra)
                local rowKids = {
                    UI.Label { text = label, fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, maxLines = 1 },
                }
                if extra then table.insert(rowKids, extra) end
                table.insert(rowKids, UI.Label {
                    text = rankText,
                    fontSize = 15, fontWeight = "bold", fontColor = rankColor,
                    flexShrink = 1, maxLines = 1,
                })
                return UI.Panel {
                    flexDirection = "row", alignItems = "center", justifyContent = "space-between", gap = 8,
                    height = 40,
                    children = rowKids,
                }
            end
            -- 公司实力榜（前 10 名上榜，带奖牌）
            local companyRank = ranking.companyRank
            local medal = CompanyMedal(companyRank)
            if medal then
                table.insert(rankRows, RankRow("公司实力榜", "第 " .. tostring(companyRank) .. " 名", COLORS.primaryPressed, MedalChip(medal)))
            else
                table.insert(rankRows, RankRow("公司实力榜", "未上榜", COLORS.caption))
            end
            -- 团体热度榜：我方最佳组合
            if ranking.bestGroupRank then
                table.insert(rankRows, RankRow("团体热度榜",
                    string.format("第 %d 名 · %s", ranking.bestGroupRank, tostring(ranking.bestGroupName or "组合")),
                    COLORS.primaryPressed))
            else
                table.insert(rankRows, RankRow("团体热度榜", "未上榜", COLORS.caption))
            end
            -- 粉丝总榜：我方最佳成员
            if ranking.bestIdolRank then
                table.insert(rankRows, RankRow("粉丝总榜",
                    string.format("第 %d 名 · %s", ranking.bestIdolRank, tostring(ranking.bestIdolName or "成员")),
                    COLORS.primaryPressed))
            else
                table.insert(rankRows, RankRow("粉丝总榜", "未上榜", COLORS.caption))
            end
            table.insert(kids, Card(rankRows))

            return UI.Panel {
                width = "100%",
                height = fixedBodyHeight,
                children = {
                    EnableDragScroll(UI.ScrollView {
                        flexGrow = 1,
                        flexBasis = 0,
                        flexShrink = 1,
                        scrollY = true,
                        scrollX = false,
                        showScrollbar = false,
                        bounces = false,
                        gap = 10,
                        children = kids,
                    }),
                },
            }
        end,
        -- 无底部按钮：右上角叉号关闭
    })
end

end
