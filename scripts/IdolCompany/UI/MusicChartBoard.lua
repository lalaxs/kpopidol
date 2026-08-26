--[[
  MusicChartBoard.lua — 音源榜（办公室入口）：实时榜 / 日榜 / 周榜
  参考韩国主流音源平台（Melon 24Hits 等）榜单样式：名次 + 变化标识 + 作品 + 播放量
]]

return function(M2Pages)
---@type table<string, any>
local Shared = require("IdolCompany.UI.Shared")
local FormatNumber = Shared.FormatNumber
local SegmentedTabs = Shared.SegmentedTabs
local ui = Shared.ui

local CHART_TABS = {
    { id = "stark", label = "Mellow" },
    { id = "wave", label = "Genius" },
    { id = "echo", label = "Buzz" },
}

-- 时间维度页签：各平台都有 实时 / 日榜 / 周榜（参考现实音源平台）
local TIME_TABS = {
    { id = "realtime", label = "实时" },
    { id = "daily", label = "日榜" },
    { id = "weekly", label = "周榜" },
}

-- 弹窗高度固定：占屏高 75%（减页头与上下内边距），不随榜单内容自适应
local MODAL_HEIGHT_RATIO = 0.75
local MODAL_FIXED_EXTRA = 84

-- 让 ScrollView 在非触摸输入（鼠标/笔）下也能拖动滚动（与打歌舞台一致）。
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

--- 作品名清理：去掉书名号（NPC 数据可能自带《》）
local function CleanTitle(title)
    if not title or title == "" then return "未命名曲目" end
    return (title:gsub("^《", ""):gsub("》$", ""))
end

--- 名次变化标识：▲n 上升 / ▼n 下降 / "" 持平（NEW 标记跟随作品名展示）
local function DeltaText(entry)
    if entry.delta and entry.delta > 0 then return "▲" .. tostring(entry.delta) end
    if entry.delta and entry.delta < 0 then return "▼" .. tostring(-entry.delta) end
    return ""
end

--- 榜单行：#名次 + 变化标识 + 作品名/艺人 + 播放量；我方行主题色描边 + 左竖条
local function ChartRow(ctx, entry)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local isMe = entry.me == true
    local deltaText = DeltaText(entry)
    local leftKids = {}
    if isMe then
        table.insert(leftKids, UI.Panel {
            width = 3, height = 26,
            borderRadius = 2,
            backgroundColor = COLORS.primaryPressed,
        })
    end
    table.insert(leftKids, UI.Label {
        text = (entry.rank or 0) > 100 and "not in" or ("#" .. tostring(entry.rank or 0)),
        width = 48, fontSize = (entry.rank or 0) > 100 and 10 or 14,
        fontWeight = "bold",
        fontColor = (entry.rank or 0) > 100 and COLORS.caption
            or ((entry.rank or 0) == 1 and COLORS.primaryPressed or (isMe and COLORS.primaryPressed or COLORS.hero)),
        textAlign = "center",
    })
    -- 变化标识（NEW 跟随作品名）
    if deltaText ~= "" then
        local deltaColor = COLORS.primary
        if deltaText:sub(1, 1) == "▼" then
            deltaColor = COLORS.lavenderText or COLORS.hero
        end
        table.insert(leftKids, UI.Panel {
            width = 34, flexShrink = 0,
            children = {
                UI.Label {
                    text = deltaText,
                    fontSize = 10, fontWeight = "bold",
                    fontColor = deltaColor, textAlign = "center", maxLines = 1,
                },
            },
        })
    end
    -- 作品 + 艺人（NEW 胶囊挂在作品名后面）
    local nameKids = {
        UI.Label {
            text = CleanTitle(entry.title),
            fontSize = 14, fontWeight = "bold",
            fontColor = isMe and COLORS.primaryPressed or COLORS.text,
            maxLines = 1, flexShrink = 1,
        },
    }
    if entry.isNew then
        table.insert(nameKids, UI.Panel {
            padding = { 2, 6 }, borderRadius = 6, flexShrink = 0,
            backgroundColor = COLORS.primaryPressed,
            children = {
                UI.Label {
                    text = "NEW",
                    fontSize = 8, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1,
                },
            },
        })
    end
    -- 作品 + 艺人
    table.insert(leftKids, UI.Panel { gap = 1, flexShrink = 1, children = {
        UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 6,
            children = nameKids,
        },
        UI.Label {
            text = entry.artist .. (entry.company and entry.company ~= "" and (" · " .. entry.company) or ""),
            fontSize = 9, fontColor = COLORS.caption, maxLines = 1,
        },
    }})
    return UI.Panel {
        padding = 12, gap = 2,
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "space-between",
        minHeight = 70,
        backgroundColor = COLORS.surface,
        borderColor = isMe and COLORS.primaryPressed or COLORS.line,
        borderWidth = 1, borderRadius = 12,
        children = {
            UI.Panel {
                flexDirection = "row", alignItems = "center", gap = 10, flexShrink = 1,
                children = leftKids,
            },
            UI.Label {
                text = FormatNumber(entry.streams or 0),
                fontSize = 14, fontWeight = "bold",
                fontColor = isMe and COLORS.primaryPressed or COLORS.caption, maxLines = 1,
            },
        },
    }
end

--- 办公室「音源」入口：实时 / 日 / 周音源榜弹窗
function M2Pages.OpenMusicChart(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    if not sim.GetMusicCharts then
        ctx.SetNotice("音源榜数据暂不可用")
        return
    end
    if ui.musicChartSeg ~= "stark" and ui.musicChartSeg ~= "wave" and ui.musicChartSeg ~= "echo" then
        ui.musicChartSeg = "stark"
    end
    if ui.musicChartTime ~= "realtime" and ui.musicChartTime ~= "daily" and ui.musicChartTime ~= "weekly" then
        ui.musicChartTime = "realtime"
    end
    ctx.OpenModal({
        key = "music_chart",
        title = "音源榜",
        modalSize = "fullscreen",
        body = function()
            -- 弹窗高度固定：body 撑满全屏弹窗，不随榜单内容自适应
            local screenH = (UI.GetHeight and UI.GetHeight()) or 800
            local fixedBodyHeight = math.max(320, math.floor(screenH * MODAL_HEIGHT_RATIO) - MODAL_FIXED_EXTRA)

            local charts = sim:GetMusicCharts()
            local byPlatform = charts[ui.musicChartSeg] or {}
            local board = byPlatform[ui.musicChartTime] or {}
            -- 我方最高名次条目抽出固定底部；其余我方作品正常显示在榜上
            local mineEntry = nil
            local bestScore = -1
            for _, entry in ipairs(board) do
                if entry.me == true and (entry.streams or 0) > bestScore then
                    bestScore = entry.streams or 0
                    mineEntry = entry
                end
            end
            local listRows = {}
            for _, entry in ipairs(board) do
                if entry ~= mineEntry then
                    -- 榜单展示前 100 名
                    if entry.rank <= 100 then
                        table.insert(listRows, ChartRow(ctx, entry))
                    end
                end
            end
            if #listRows == 0 and not mineEntry then
                -- 无 NPC 假作品池：没有在榜作品时展示空态提示
                table.insert(listRows, UI.Panel {
                    padding = { 40, 0 },
                    alignItems = "center",
                    children = {
                        UI.Label {
                            text = "暂无在榜作品 · 发行新曲后即可上榜",
                            fontSize = 13,
                            fontColor = COLORS.muted,
                            maxLines = 2,
                        },
                    },
                })
            end
            local column = {
                -- 平台页签
                SegmentedTabs(UI, COLORS, CHART_TABS, ui.musicChartSeg, function(sid)
                    ui.musicChartSeg = sid
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end),
                -- 时间维度页签：实时 / 日榜 / 周榜
                SegmentedTabs(UI, COLORS, TIME_TABS, ui.musicChartTime, function(sid)
                    ui.musicChartTime = sid
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end),
                EnableDragScroll(UI.ScrollView {
                    flexGrow = 1, flexBasis = 0, flexShrink = 1,
                    scrollY = true,
                    scrollX = false,
                    showScrollbar = false,
                    bounces = false,
                    gap = 10,
                    children = listRows,
                }),
            }
            if mineEntry then
                table.insert(column, ChartRow(ctx, mineEntry))
            end
            return UI.Panel {
                height = fixedBodyHeight,
                gap = 8,
                children = column,
            }
        end,
        -- 无底部按钮/横幅，右上角叉号关闭；我方作品固定在列表下方
    })
end

end
