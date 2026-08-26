--[[
  RankingBoard.lua — 排行榜（办公室入口）：公司实力 / 团体热度 / 粉丝总榜
  样式参考打歌舞台今日场次排名：顶部页签 + 可滚动榜单 + 我方固定底部行
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local Catalogs = require("IdolCompany.Data.Catalogs")
local FormatNumber = Shared.FormatNumber
local SegmentedTabs = Shared.SegmentedTabs
local ui = Shared.ui

local BOARD_TABS = {
    { id = "company", label = "公司实力" },
    { id = "groupHeat", label = "团体热度" },
    { id = "fans", label = "粉丝总榜" },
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

--- 真实玩家/对手的稳定占位形象（按名字哈希生成，多次查看一致）
local function NpcAvatarAppearance(entry)
    return IdolWidgets.EnsureAppearance({
        id = "rival_" .. tostring(entry.name or entry.company or "rival"),
        name = entry.name or entry.company or "对手",
        gender = "F",
    })
end

--- 我方形象：公司维度用经纪人形象
local function MyAvatarAppearance(ctx)
    local profile = ctx.playerProfile
    local manager = profile and profile.manager
    local appearance = manager and manager.appearance
    if not appearance and ctx.characterEditor then
        appearance = ctx.characterEditor:GetAvatar()
    end
    if not appearance then return nil end
    return IdolWidgets.EnsureAppearance({
        id = "manager",
        name = appearance.name or "经纪人",
        appearance = appearance,
    })
end

--- 团体热度榜我方组合的 C 位头像；取不到中心偶像时回退到经纪人形象
local function GroupAvatarAppearance(ctx, entry)
    local sim = ctx.simulation
    local group = entry.groupId and sim.state.groups[entry.groupId] or nil
    local centerIdol = group and IdolWidgets.GroupCenterIdol(sim, group) or nil
    if centerIdol then
        return IdolWidgets.EnsureAppearance(centerIdol)
    end
    return MyAvatarAppearance(ctx)
end

--- 按条目类型取头像：偶像用本人形象、组合用 C 位、公司用经纪人、对手用占位形象
local function EntryAvatar(ctx, entry)
    if entry.kind == "idol" then
        local sim = ctx.simulation
        local idol = entry.idolId and sim.state.idols[entry.idolId] or nil
        if idol then
            return IdolWidgets.EnsureAppearance(idol)
        end
    elseif entry.kind == "group" then
        return GroupAvatarAppearance(ctx, entry)
    elseif entry.kind == "company" then
        return MyAvatarAppearance(ctx)
    end
    return NpcAvatarAppearance(entry)
end

--- 金/银/铜奖牌胶囊（公司实力榜前 10 名）
local function MedalChip(UI, COLORS, medalId)
    local def = Catalogs.RatingDef(medalId)
    return UI.Panel {
        flexDirection = "row", alignItems = "center",
        height = 20, padding = { 0, 8 },
        borderRadius = 999, flexShrink = 0,
        backgroundColor = def.color,
        children = {
            UI.Label {
                text = def.label or def.short,
                fontSize = 9, fontWeight = "bold",
                fontColor = { 60, 40, 20, 255 },
                maxLines = 1,
            },
        },
    }
end

--- 明细副标题（榜上条目与底部固定我方条目使用同一套格式）
local function EntrySubtitle(entry)
    if entry.kind == "company" then
        -- 公司实力榜我方条目：公司名下方显示粉丝数量
        return "粉丝 " .. FormatNumber(entry.fans or 0)
    elseif entry.kind == "real" then
        -- 公司实力榜真实玩家条目：显示赛季实力口径
        return "赛季实力"
    elseif entry.kind == "group" then
        -- 团体热度榜：显示最新回归作品
        return entry.latestTitle and ("最新回归 " .. tostring(entry.latestTitle)) or "暂无回归"
    elseif entry.kind == "idol" then
        -- 粉丝总榜（单角色）：显示所属组合/公司
        return entry.company or ""
    end
    return ""
end

--- 榜单行：#名次 + C 位头像 + 名称/明细 + 分数；我方行主题色描边 + 左竖条
--- 样式对齐打歌舞台今日场次排名
local function RankRow(ctx, entry, avatarAppearance)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local isMe = entry.me == true
    -- 条件插入子项，避免 children 中出现 nil 导致布局异常
    local leftKids = {}
    if isMe then
        table.insert(leftKids, UI.Panel {
            width = 3, height = 26,
            borderRadius = 2,
            backgroundColor = COLORS.primaryPressed,
        })
    end
    table.insert(leftKids, UI.Label {
        text = "#" .. tostring(entry.rank or 0),
        fontSize = 14, fontWeight = "bold",
        fontColor = isMe and COLORS.primaryPressed or COLORS.hero, maxLines = 1,
    })
    if avatarAppearance then
        local avatar
        if ctx.AvatarPortrait then
            avatar = ctx.AvatarPortrait {
                appearance = avatarAppearance,
                width = 46, height = 46,
                maskColor = COLORS.surface,
            }
        elseif ctx.CharacterFigure then
            avatar = ctx.CharacterFigure {
                appearance = avatarAppearance,
                width = 46, height = 46,
                actionId = "idle",
                pointerEvents = "none",
            }
        end
        if avatar then
            table.insert(leftKids, avatar)
        end
    end
    -- 名称行（右侧可挂奖牌胶囊）
    local nameKids = {
        UI.Label {
            text = tostring(entry.name or "") .. (entry.ended and " · 已结束" or ""),
            fontSize = 14, fontWeight = isMe and "bold" or "normal",
            fontColor = isMe and COLORS.primaryPressed or COLORS.text, maxLines = 1,
            flexShrink = 1,
        },
    }
    if entry.medal then
        table.insert(nameKids, MedalChip(UI, COLORS, entry.medal))
    end
    table.insert(leftKids, UI.Panel { gap = 1, flexShrink = 1, children = {
        UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 6,
            children = nameKids,
        },
        UI.Label {
            text = EntrySubtitle(entry),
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
                text = FormatNumber(entry.score or 0),
                fontSize = 14, fontWeight = "bold",
                fontColor = isMe and COLORS.primaryPressed or COLORS.caption, maxLines = 1,
            },
        },
    }
end

--- 办公室「排行榜」入口：顶部页签 + 可滚动列表 + 我方固定底部行
--- 公司实力榜仅展示前 10 名（对应金/银/铜奖牌）
function M2Pages.OpenRankingBoard(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    if not sim.GetRankings then
        ctx.SetNotice("排行数据暂不可用")
        return
    end
    if ui.rankBoardSeg ~= "company" and ui.rankBoardSeg ~= "groupHeat" and ui.rankBoardSeg ~= "fans" then
        ui.rankBoardSeg = "company"
    end
    ctx.OpenModal({
        key = "ranking_board",
        title = "排行榜",
        modalSize = "fullscreen",
        body = function()
            -- 弹窗高度固定：body 撑满全屏弹窗（90% 屏高减页头/边距），不随榜单内容自适应
            local screenH = (UI.GetHeight and UI.GetHeight()) or 800
            local fixedBodyHeight = math.max(320, math.floor(screenH * MODAL_HEIGHT_RATIO) - MODAL_FIXED_EXTRA)

            local rankings = sim:GetRankings()
            local board = ui.rankBoardSeg == "groupHeat" and rankings.groupHeat
                or ui.rankBoardSeg == "company" and rankings.company
                or rankings.fans
            -- 我方最高名次条目抽出固定底部；其余我方条目（如有）正常显示在榜上
            local mineEntry = nil
            local bestScore = -1
            if board and #board > 0 then
                for _, entry in ipairs(board) do
                    if entry.me == true and (entry.score or 0) > bestScore then
                        bestScore = entry.score or 0
                        mineEntry = entry
                    end
                end
            end
            local listRows = {}
            if board and #board > 0 then
                for _, entry in ipairs(board) do
                    if entry ~= mineEntry then
                        if ui.rankBoardSeg == "company" and entry.rank > 10 then
                            -- 公司实力榜仅展示前 10 名（金/银/铜奖牌区）
                        else
                            table.insert(listRows, RankRow(ctx, entry, EntryAvatar(ctx, entry)))
                        end
                    end
                end
            end
            if #listRows == 0 and not mineEntry then
                -- 分数为 0（初始/无经营数据）的条目不上榜，全空时展示空态提示
                table.insert(listRows, UI.Panel {
                    padding = { 40, 0 },
                    alignItems = "center",
                    children = {
                        UI.Label {
                            text = "暂无上榜数据 · 提升经营数据后上榜",
                            fontSize = 13,
                            fontColor = COLORS.muted,
                            maxLines = 2,
                        },
                    },
                })
            end
            local column = {
                -- 顶部直接是页签
                SegmentedTabs(UI, COLORS, BOARD_TABS, ui.rankBoardSeg, function(sid)
                    ui.rankBoardSeg = sid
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
                table.insert(column, RankRow(ctx, mineEntry, EntryAvatar(ctx, mineEntry)))
            end
            return UI.Panel {
                height = fixedBodyHeight,
                gap = 8,
                children = column,
            }
        end,
        -- 无底部按钮/横幅，右上角叉号关闭；我方信息固定在列表下方
    })
end

end
