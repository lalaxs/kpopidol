--[[
  WeiboPage.lua — 模拟微博社区页（注册进 M2Pages）
  双页签（参考制作功能页签样式）：
    1. 趋势：热搜榜，点击打开话题讨论页
    2. 公司微博：公司账号资料卡 + 微博流（头像/名字/引用卡片/互动栏），
       点击整卡进详情查看固定 10 条精选评论（发博时已生成）
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Time = require("IdolCompany.Core.Time")
local AlbumCover = require("IdolCompany.UI.AlbumCover")

local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local SegmentedTabs = Shared.SegmentedTabs

-- 新浪微博品牌蓝（认证标识/链接色）
local WEIBO_BLUE = { 58, 126, 232, 255 }
local WEIBO_BLUE_SOFT = { 58, 126, 232, 24 }

local function PostTimeText(post, now)
    -- at 缺失或为 0（如旧存档里的默认热搜）时回退为"刚刚"，避免显示成 1970-01-01
    local at = tonumber(post and post.at) or 0
    if at <= 0 then return "刚刚" end
    local diff = math.max(0, (now or 0) - at)
    if diff < 60 then return "刚刚"
    elseif diff < 3600 then return string.format("%d 分钟前", math.floor(diff / 60))
    elseif diff < 86400 then return string.format("%d 小时前", math.floor(diff / 3600))
    end
    return Time.FormatMd(at)
end

-- 详情页评论展示条数语义已改为「固定 10 条、发博时生成」；
-- 评论展示总量仍按点赞派生（见 PostCommentTotal / 热搜话题页互动栏，同口径）
local COMMENT_COUNT_RATIO = 0.35

-- 微博评论总数展示值：按点赞量派生评论总量（列表固定 10 条），
-- 避免出现"评论 10"这种一眼假的数字。
local function PostCommentTotal(post)
    local actual = #(post.comments or {})
    if actual <= 0 then return 0 end
    local derived = math.floor((tonumber(post.likes) or 0) * COMMENT_COUNT_RATIO)
    return math.max(actual, derived)
end

-- 让 ScrollView 在非触摸输入（鼠标/笔）下也能拖动滚动（与 RankPage 相同的模式）。
-- 引擎默认 ScrollView:OnPanStart 只对 touch 指针生效，预览环境里拖不动导致底部内容看不到。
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
        self:SetScroll(
            self.dragStartScrollX_ + (self.props.scrollX and -event.totalDeltaX or 0),
            self.dragStartScrollY_ + (self.props.scrollY and -event.totalDeltaY or 0)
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

-- 稳定字符串哈希：同一 key 任何会话得到同一取值（营销号名/评论头像配色共用）
local function StableHash(key)
    local hash = 0
    for i = 1, #key do
        hash = (hash * 31 + key:byte(i)) % 2147483647
    end
    return hash
end

-- 模拟营销号（娱乐博主）名字池：热搜资讯顶部展示的发布者
local MARKETING_ACCOUNT_NAMES = {
    "娱乐速递君",
    "八卦搬运工",
    "饭圈情报站",
    "圈内老瓜",
    "星闻研究所",
    "吃瓜第一线",
    "娱乐小喇叭",
    "热点雷达",
    "星扒客",
    "瓜田观察员",
    "娱记老王",
    "前排吃瓜",
    "内娱速报",
    "追星观察员",
    "每日星闻",
    "爆客工作室",
}

-- 按话题稳定哈希选营销号名字（同一条热搜始终展示同一个发布者）
local function MarketingAccountName(seedKey)
    local hash = StableHash(tostring(seedKey or "热搜"))
    return MARKETING_ACCOUNT_NAMES[(hash % #MARKETING_ACCOUNT_NAMES) + 1]
end

-- 公司圆形头像：深色底 + 公司名首字 + 蓝色认证角标
local function CompanyAvatar(ctx, size, companyName)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local initial = string.sub(tostring(companyName or "官"), 1, 1)
    return UI.Panel {
        width = size, height = size, borderRadius = size / 2, flexShrink = 0,
        backgroundColor = COLORS.hero,
        alignItems = "center", justifyContent = "center",
        pointerEvents = "none",
        children = {
            UI.Label {
                text = initial, fontSize = math.floor(size * 0.42),
                fontWeight = "bold", fontColor = COLORS.white, maxLines = 1,
            },
        },
    }
end

-- 蓝色认证角标（V）
local function VerifyBadge(ctx, size)
    local UI, COLORS = ctx.UI, ctx.COLORS
    return UI.Panel {
        width = size, height = size, borderRadius = size / 2, flexShrink = 0,
        backgroundColor = WEIBO_BLUE,
        alignItems = "center", justifyContent = "center",
        pointerEvents = "none",
        children = {
            UI.Label {
                text = "V", fontSize = math.floor(size * 0.62),
                fontWeight = "bold", fontColor = COLORS.white, maxLines = 1,
            },
        },
    }
end

-- 评论头像：柔和主题色池（与页面粉色系协调），按昵称稳定哈希选色
local AVATAR_COLORS = {
    { 255, 214, 226, 255 }, -- 粉
    { 214, 236, 226, 255 }, -- 薄荷
    { 224, 214, 246, 255 }, -- 淡紫
    { 255, 234, 196, 255 }, -- 淡黄
    { 210, 228, 246, 255 }, -- 淡蓝
    { 250, 214, 214, 255 }, -- 桃
}

local function AvatarColorFor(name)
    local hash = StableHash(tostring(name or "网"))
    return AVATAR_COLORS[(hash % #AVATAR_COLORS) + 1]
end

-- 单条评论（微博风格）：头像 + ID + 内容，右侧赞/踩
local function CommentRow(ctx, comment)
    local UI, COLORS = ctx.UI, ctx.COLORS
    return UI.Panel {
        flexDirection = "row",
        gap = 10,
        padding = { 10, 12 },
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line,
        borderWidth = 1,
        borderRadius = 14,
        children = {
            -- 左侧：头像 + ID + 内容
            UI.Panel {
                width = 30, height = 30, borderRadius = 15, flexShrink = 0,
                backgroundColor = AvatarColorFor(comment.author),
                alignItems = "center", justifyContent = "center",
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = string.sub(tostring(comment.author or "网"), 1, 1),
                        fontSize = 13, fontWeight = "bold",
                        fontColor = COLORS.text, maxLines = 1,
                    },
                },
            },
            UI.Panel {
                flexGrow = 1, flexShrink = 1, gap = 4,
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = tostring(comment.author or "网友"),
                        fontSize = 12, fontWeight = "bold",
                        fontColor = COLORS.primaryPressed or COLORS.coral or COLORS.primary, maxLines = 1,
                    },
                    UI.Label {
                        text = tostring(comment.text or ""),
                        fontSize = 12, fontColor = COLORS.text, whiteSpace = "normal",
                    },
                },
            },
            -- 右侧：赞 / 踩 数量
            UI.Panel {
                flexShrink = 0,
                alignItems = "flex-end",
                gap = 3,
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = "赞 " .. FormatNumber(comment.likes or 0),
                        fontSize = 10, fontWeight = "bold",
                        fontColor = COLORS.text, maxLines = 1,
                    },
                    UI.Label {
                        text = "踩 " .. FormatNumber(comment.dislikes or 0),
                        fontSize = 10, fontWeight = "bold",
                        fontColor = COLORS.caption, maxLines = 1,
                    },
                },
            },
        },
    }
end

-- 微博引用卡片（参考内容）：按动态类型展示专辑/舞台/杂志上下文
local POST_KIND_LABELS = {
    debut = "出道官宣",
    comeback = "回归官宣",
    show = "舞台动态",
    magazine = "杂志动态",
}

local function AlbumQuoteCard(ctx, post)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local release = sim.state.releases[post.releaseId]
    local group = sim.state.groups[post.groupId]
    local kindLabel = POST_KIND_LABELS[post.kind] or "官方动态"
    if post.kind == "show" then
        return UI.Panel {
            padding = 8, gap = 2,
            backgroundColor = COLORS.chip,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 10,
            children = {
                UI.Label {
                    text = string.format("舞台：%s", tostring(post.showName or "现场舞台")),
                    fontSize = 10, fontWeight = "bold", fontColor = COLORS.text,
                },
                UI.Label {
                    text = string.format("歌曲：《%s》", tostring(post.songTitle or "未命名歌曲")),
                    fontSize = 9, fontColor = WEIBO_BLUE, maxLines = 1,
                },
            },
        }
    end
    if post.kind == "magazine" then
        return UI.Panel {
            padding = 8, gap = 2,
            backgroundColor = COLORS.chip,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 10,
            children = {
                UI.Label {
                    text = string.format("杂志：《%s》", tostring(post.magazineName or "未命名杂志")),
                    fontSize = 10, fontWeight = "bold", fontColor = COLORS.text,
                },
                UI.Label {
                    text = tostring(group and group.name or "官方造型动态"),
                    fontSize = 9, fontColor = WEIBO_BLUE, maxLines = 1,
                },
            },
        }
    end
    local albumType = release and release.type or "single"
    local styleId = group and group.groupStyle or "pure"
    local typeLabel = "单曲"
    if albumType == "mini" then typeLabel = "迷你专辑"
    elseif albumType == "full" then typeLabel = "正规专辑" end
    return UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        padding = 8,
        backgroundColor = COLORS.chip,
        borderColor = COLORS.line,
        borderWidth = 1,
        borderRadius = 10,
        children = {
            AlbumCover {
                width = 44, height = 44, cornerRadius = 8, flexShrink = 0,
                albumType = albumType, styleId = styleId,
                seed = post.albumTitle or post.id,
            },
            UI.Panel {
                flexGrow = 1, flexShrink = 1, gap = 2,
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = "专辑《" .. tostring(post.albumTitle or "未命名") .. "》",
                        fontSize = 11, fontWeight = "bold",
                        fontColor = COLORS.text, whiteSpace = "normal",
                    },
                    UI.Label {
                        text = string.format("%s · %s", typeLabel, kindLabel),
                        fontSize = 9, fontColor = WEIBO_BLUE, maxLines = 1,
                    },
                },
            },
        },
    }
end

-- 微博详情弹窗：公司信息 + 正文 + 引用内容 + 互动栏 + 评论区
function M2Pages.OpenWeiboPost(ctx, postId, topicTitle)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local screenH = (UI.GetHeight and UI.GetHeight()) or 800
    -- 弹窗按屏高 90% 渲染（fullscreen 档位，与热搜话题页一致；md 档 maxHeight 600 太矮，
    -- 评论区滚动空间不足）。内容区高度 = 弹窗高度 - 标题栏(56) - 内容上下 padding(14+24)。
    -- 头部内容（发布者/正文/互动栏）固定，评论区独立滚动（与热搜话题页同款结构），
    -- 避免 ScrollView 缺 flexShrink 时以内容全高溢出弹窗被裁剪、无法滚动。
    local modalHeight = math.floor(screenH * 0.9)
    local bodyHeight = math.max(340, modalHeight - 94)
    ctx.OpenModal({
        key = "weibo_post_" .. tostring(postId),
        title = topicTitle and ("#" .. tostring(topicTitle) .. "#") or "微博正文",
        modalSize = "fullscreen",
        modalMaxHeight = modalHeight,
        contentPadding = { 14, 16, 24, 16 },
        body = function()
            local post = nil
            for _, item in ipairs(sim:GetWeiboPosts()) do
                if item.id == postId then post = item break end
            end
            if not post then
                return UI.Label { text = "微博不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            -- 评论固定 10 条（发博时已一次性生成）；旧档帖子评论不足时按需补齐
            if sim.EnsureWeiboPostComments then
                sim:EnsureWeiboPostComments(post, 10)
            end
            local companyName = sim.GetCompanyName and sim:GetCompanyName() or sim.state.name or "官方微博"
            local kindLabel = POST_KIND_LABELS[post.kind] or "官方动态"
            local kids = {
                -- 发布者信息（微博风格）
                UI.Panel {
                    flexDirection = "row", gap = 10, alignItems = "center",
                    children = {
                        CompanyAvatar(ctx, 40, companyName),
                        UI.Panel {
                            flexGrow = 1, flexShrink = 1, gap = 2,
                            children = {
                                UI.Panel {
                                    flexDirection = "row", alignItems = "center", gap = 5,
                                    children = {
                                        UI.Label {
                                            text = tostring(companyName),
                                            fontSize = 13, fontWeight = "bold",
                                            fontColor = COLORS.text, maxLines = 1,
                                        },
                                        VerifyBadge(ctx, 14),
                                    },
                                },
                                UI.Label {
                                    text = string.format("%s · %s",
                                        kindLabel, PostTimeText(post, sim.state.now)),
                                    fontSize = 10, fontColor = COLORS.caption, maxLines = 1,
                                },
                            },
                        },
                    },
                },
                -- 正文
                UI.Panel {
                    padding = 10, gap = 6,
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                    children = {
                        UI.Label {
                            text = tostring(post.text or ""),
                            fontSize = 12, fontColor = COLORS.text, whiteSpace = "normal",
                        },
                        AlbumQuoteCard(ctx, post),
                        UI.Label {
                            text = string.format("%s · 来自官方微博",
                                PostTimeText(post, sim.state.now)),
                            fontSize = 9, fontColor = COLORS.caption, maxLines = 1,
                        },
                    },
                },
                -- 互动栏
                UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-around",
                    padding = { 6, 0 },
                    children = {
                        UI.Label {
                            text = "转发 " .. FormatNumber(post.reposts or 0),
                            fontSize = 11, fontWeight = "bold",
                            fontColor = COLORS.muted, maxLines = 1,
                        },
                        UI.Label {
                            text = "评论 " .. FormatNumber(PostCommentTotal(post)),
                            fontSize = 11, fontWeight = "bold",
                            fontColor = COLORS.muted, maxLines = 1,
                        },
                        UI.Label {
                            text = "赞 " .. FormatNumber(post.likes or 0),
                            fontSize = 11, fontWeight = "bold",
                            fontColor = COLORS.muted, maxLines = 1,
                        },
                    },
                },
                UI.Label {
                    text = "热门评论",
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.text,
                },
            }
            -- 评论区：独立滚动区域（固定 10 条，发博时已生成）
            local commentKids = {}
            local comments = post.comments or {}
            if #comments == 0 then
                table.insert(commentKids, UI.Label {
                    text = "还没有评论，等回归进行一段时间再来看看吧。",
                    fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                })
            else
                -- 吐槽优先置顶，让玩家先看到负面反馈；再按点赞排
                local ordered = {}
                for _, c in ipairs(comments) do table.insert(ordered, c) end
                table.sort(ordered, function(a, b)
                    if a.tone ~= b.tone then
                        local ta = a.tone == "critic" and 0 or 1
                        local tb = b.tone == "critic" and 0 or 1
                        if ta ~= tb then return ta < tb end
                    end
                    return (a.likes or 0) > (b.likes or 0)
                end)
                -- 吐槽优先 → 点赞降序，全部展示（每条微博固定展示 10 条评论）
                for _, c in ipairs(ordered) do
                    table.insert(commentKids, CommentRow(ctx, c))
                end
            end
            -- 固定高度容器承载全部内容；评论区占满剩余空间并独立滚动
            -- （flexBasis=0 + flexShrink=1：内容超高时压缩到可视区，内部出滚动条）
            table.insert(kids, EnableDragScroll(UI.ScrollView {
                width = "100%",
                flexGrow = 1,
                flexBasis = 0,
                flexShrink = 1,
                scrollX = false,
                scrollY = true,
                showScrollbar = false,
                scrollbarInteractive = false,
                bounces = true,
                gap = 8,
                children = commentKids,
            }))
            return UI.Panel {
                width = "100%",
                height = bodyHeight,
                flexDirection = "column",
                gap = 8,
                children = kids,
            }
        end,
    })
end

-- 按发行计划定位并打开对应微博
function M2Pages.OpenWeiboPostByRelease(ctx, releaseId)
    local sim = ctx.simulation
    local post = sim.GetWeiboPostByRelease and sim:GetWeiboPostByRelease(releaseId) or nil
    if not post then
        if ctx.SetNotice then ctx.SetNotice("这条回归还没有微博动态") end
        return false
    end
    M2Pages.OpenWeiboPost(ctx, post.id)
    return true
end

-- 热搜运营叠加弹窗：加热 / 压热搜（点击话题详情"运营"按钮打开）。
-- 直接用 UI.Modal 构建独立弹窗：话题详情弹窗（ModalController 单例）保持打开，
-- 运营弹窗叠加在其上层，关闭/失败都不影响话题详情的展示。
local activeTrendOpModal = nil -- 模块级引用：当前打开的运营叠加弹窗
local function CloseTrendOpModal()
    if activeTrendOpModal then
        local modal = activeTrendOpModal
        activeTrendOpModal = nil
        modal:Close()
    end
end

local function OpenTrendOpModal(ctx, item)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local topic = tostring(item and item.text or "热搜")
    -- 拉取榜单最新词条：热度/冷却取实时值
    local fresh = nil
    for _, hot in ipairs(sim:GetWeiboHot() or {}) do
        if tostring(hot.id or "") == tostring(item and item.id or "") then
            fresh = hot
            break
        end
    end
    local heatSource = fresh or item or {}
    local heat = math.max(1, math.floor(tonumber(heatSource.heat) or 0))
    -- 共享冷却：玩家级（state.weibo.trendOpAt），运营任一条后所有热搜共用同一冷却
    local lastOp = tonumber(sim.state.weibo and sim.state.weibo.trendOpAt) or 0
    -- 冷却状态（与领域层共用 Catalogs.WEIBO_TREND_OP 口径）
    local trendOpConfig = (sim.GetCatalogs and sim:GetCatalogs().WEIBO_TREND_OP) or {}
    local trendOpCooldown = math.max(0, tonumber(trendOpConfig.cooldown) or 0)
    local remainSeconds = trendOpCooldown - ((tonumber(sim.state.now) or 0) - lastOp)
    local cooledDown = remainSeconds > 0
    local cooldownHint = cooledDown
        and string.format("冷却中 · %d 分钟后可再运营", math.ceil(remainSeconds / 60))
        or "所有热搜共用 30 分钟冷却"
    -- 花费/效果
    local boostEffect, boostCost = sim:GetTrendOpPlan(heat, "boost")
    local suppressEffect, suppressCost = sim:GetTrendOpPlan(heat, "suppress")

    -- 运营按钮：执行命令；成功后关闭运营弹窗并刷新下方的话题详情（热度已随快照更新）
    -- 样式：加热 = 主题红（coral）；压热搜 = 主题黑（hero），花费信息加粗醒目
    local function TrendOpButton(action, actionName, effect, cost, buttonColor)
        local commandId = (action == "suppress") and "SuppressHotTopic" or "BoostHotTopic"
        local sign = (action == "suppress") and "-" or "+"
        return UI.Panel {
            width = "100%", gap = 5,
            children = {
                UI.Button {
                    text = string.format("%s %s%d万", actionName, sign, effect),
                    width = "100%", height = 48, fontSize = 14,
                    fontWeight = "bold",
                    backgroundColor = buttonColor,
                    textColor = COLORS.white,
                    disabled = cooledDown,
                    onClick = function()
                        Shared.SubmitCommand(ctx, commandId, { entryId = item.id }, function(success, message)
                            ctx.SetNotice(message or (success and "操作成功" or "操作失败"))
                            if success then
                                CloseTrendOpModal()
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            end
                        end)
                    end,
                },
                UI.Label {
                    text = cooledDown and "冷却中，暂不可操作" or string.format("花费 %d 资金", cost),
                    fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
                    width = "100%", textAlign = "center", maxLines = 1,
                },
            },
        }
    end

    -- 已有运营弹窗时先关旧的，防重复叠加
    CloseTrendOpModal()
    -- 弹窗宽度参考其他弹窗（md = 480）：窄屏（<540）自动降为 90% 屏宽，避免贴边
    local screenW = (UI.GetWidth and UI.GetWidth()) or 390
    local screenH = (UI.GetHeight and UI.GetHeight()) or 800
    local modalSize = (screenW >= 540) and "md" or "fullscreen"
    -- 内容容器固定高度（约屏高 34%，比自然高度加高约 20%），子元素垂直均匀分布
    local bodyHeight = math.max(300, math.floor(screenH * 0.34))
    activeTrendOpModal = UI.Modal {
        size = modalSize,
        title = "热搜运营",
        contentPadding = { 16, 18, 16, 18 },
        borderRadius = 22,
        borderWidth = 0,
        backgroundColor = COLORS.surface,
        boxShadow = ctx.PANEL_SHADOW,
        closeOnOverlay = true,
        closeOnEscape = true,
        showCloseButton = true,
        onClose = function() activeTrendOpModal = nil end,
        children = {
            UI.Panel {
                width = "100%", height = bodyHeight,
                justifyContent = "space-evenly",
                children = {
                    UI.Label {
                        text = "#" .. topic .. "#",
                        fontSize = 13, fontWeight = "bold", fontColor = WEIBO_BLUE, maxLines = 1,
                    },
                    UI.Panel {
                        flexDirection = "row", alignItems = "center", justifyContent = "space-between",
                        children = {
                            UI.Label {
                                text = string.format("当前热度 %s万", FormatNumber(heat)),
                                fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                            },
                            UI.Label {
                                text = cooldownHint,
                                fontSize = 10, fontColor = cooledDown and COLORS.coral or COLORS.caption, maxLines = 1,
                            },
                        },
                    },
                    TrendOpButton("boost", "加热", boostEffect, boostCost, COLORS.coral),
                    TrendOpButton("suppress", "压热搜", suppressEffect, suppressCost, COLORS.hero),
                },
            },
        },
    }
    -- 与 ModalController:Open 同款：直接进入展开状态（跳过动画）
    activeTrendOpModal:Open()
    activeTrendOpModal.animProgress_ = 1
    activeTrendOpModal.targetAnimProgress_ = 1
    -- 兜底：内容测量不足时按 bodyHeight 计算弹窗高度（ModalController:ApplyMinHeight 同款手法）
    local originalMeasure = activeTrendOpModal.CalculateContentHeight
    activeTrendOpModal.CalculateContentHeight = function(modal, availableWidth)
        local measured = originalMeasure(modal, availableWidth) or 0
        return math.max(measured, bodyHeight)
    end
end

-- 热搜话题页：微博资讯主体（新浪微博风格）+ 互动数据（仅展示）+ 评论区
function M2Pages.OpenHotTopic(ctx, item)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local screenH = (UI.GetHeight and UI.GetHeight()) or 800
    local topic = tostring(item and item.text or "热搜")
    -- 弹窗拉高：fullscreen 档位按屏高 90% 渲染，为下方评论区留出更多可视空间
    local modalHeight = math.floor(screenH * 0.9)
    -- 内容区高度 = 弹窗高度 - 标题栏(56) - 内容上下 padding(14+24)
    local bodyHeight = math.max(340, modalHeight - 94)
    ctx.OpenModal({
        key = "weibo_topic_" .. tostring(item and item.id or "x"),
        title = "#" .. topic .. "#",
        modalSize = "fullscreen",
        modalMaxHeight = modalHeight,
        contentPadding = { 14, 16, 24, 16 },
        body = function()
            local thread = (sim.EnsureWeiboTopicThread and sim:EnsureWeiboTopicThread(item)) or {}
            -- 重新拉取榜单最新条目：运营命令回执后 RefreshModal 重跑 body，热度/冷却需取最新值
            local fresh = nil
            for _, hot in ipairs(sim:GetWeiboHot() or {}) do
                if tostring(hot.id or "") == tostring(item and item.id or "") then
                    fresh = hot
                    break
                end
            end
            local heatSource = fresh or item or {}
            local heat = math.max(1, math.floor(tonumber(heatSource.heat) or 0))
            -- 互动数据仅展示：按热度派生转发/评论/赞。
            -- 下方评论区只展示 20 条热门评论，上方互动栏用热度派生的总量，不显示实际展示条数。
            local likes = math.floor(heat * 10000 * 0.6)
            local reposts = math.floor(heat * 10000 * 0.2)
            local totalComments = math.floor(heat * 10000 * COMMENT_COUNT_RATIO)

            -- 排名徽标（沸/热/新）
            local rank = tonumber(item and item.rank) or 99
            local rankLabel, rankColor
            if rank <= 3 then rankLabel, rankColor = "沸", COLORS.coral
            elseif rank <= 6 then rankLabel, rankColor = "热", COLORS.lemonText
            else rankLabel, rankColor = "新", COLORS.mintText end

            -- 发布者：按话题稳定模拟一个营销号名字（同一条热搜始终是同一个号）
            ---@type string
            local publisherName = MarketingAccountName(item and (item.id or item.text) or topic)

            -- 评论区：吐槽/好评不强制排序，按点赞数排（热门评论风格）
            local commentKids = {}
            if #thread == 0 then
                table.insert(commentKids, UI.Label {
                    text = "这个话题暂时还没有讨论。",
                    fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
                })
            else
                local ordered = {}
                for _, c in ipairs(thread) do table.insert(ordered, c) end
                table.sort(ordered, function(a, b)
                    return (a.likes or 0) > (b.likes or 0)
                end)
                for _, c in ipairs(ordered) do
                    table.insert(commentKids, CommentRow(ctx, c))
                end
            end

            -- 资讯正文卡片：话题标签 chip（左）+ 热度显示（右）+ 纯文本正文
            local cardKids = {
                -- 话题标签行：微博蓝话题 chip + 右侧热度显示
                UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    children = {
                        UI.Panel {
                            alignSelf = "flex-start",
                            padding = { 3, 9 },
                            borderRadius = 10,
                            backgroundColor = WEIBO_BLUE_SOFT,
                            children = {
                                UI.Label {
                                    text = "#" .. topic .. "#",
                                    fontSize = 11, fontWeight = "bold",
                                    fontColor = WEIBO_BLUE, maxLines = 1,
                                },
                            },
                        },
                        UI.Label {
                            text = string.format("热度 %s万", FormatNumber(heat)),
                            fontSize = 10, fontWeight = "bold", fontColor = COLORS.coral, maxLines = 1,
                        },
                    },
                },
                -- 正文：默认正文色、正常字号
                UI.Label {
                    text = tostring(item and item.detail or ""),
                    fontSize = 12, fontColor = COLORS.text, whiteSpace = "normal",
                },
            }

            return UI.Panel {
                width = "100%",
                height = bodyHeight,
                flexDirection = "column",
                gap = 8,
                children = {
                    -- 顶部资讯：发布者行（话题头像 + 昵称 + 认证 + 时间 + 排名徽标）
                    UI.Panel {
                        flexDirection = "row", gap = 10, alignItems = "center",
                        children = {
                            UI.Panel {
                                width = 40, height = 40, borderRadius = 12, flexShrink = 0,
                                backgroundColor = COLORS.coral,
                                alignItems = "center", justifyContent = "center",
                                pointerEvents = "none",
                                children = {
                                    UI.Label {
                                        text = string.sub(publisherName, 1, 1),
                                        fontSize = 20, fontWeight = "bold",
                                        fontColor = COLORS.white, maxLines = 1,
                                    },
                                },
                            },
                            UI.Panel {
                                flexGrow = 1, flexShrink = 1, gap = 2,
                                pointerEvents = "none",
                                children = {
                                    UI.Panel {
                                        flexDirection = "row", alignItems = "center", gap = 5,
                                        children = {
                                            UI.Label {
                                                text = publisherName,
                                                fontSize = 13, fontWeight = "bold",
                                                fontColor = COLORS.text, maxLines = 1,
                                            },
                                            VerifyBadge(ctx, 14),
                                        },
                                    },
                                    UI.Label {
                                        text = string.format("热榜第 %d 名 · %s",
                                            rank, PostTimeText(item, sim.state.now)),
                                        fontSize = 10, fontColor = COLORS.caption, maxLines = 1,
                                    },
                                },
                            },
                            -- 热搜运营入口：红色醒目按钮，点击弹出加热/压热搜操作弹窗
                            UI.Button {
                                text = "运营",
                                width = 76, height = 36, fontSize = 14,
                                fontWeight = "bold",
                                flexShrink = 0,
                                backgroundColor = COLORS.coral,
                                textColor = COLORS.white,
                                onClick = function() OpenTrendOpModal(ctx, item) end,
                            },
                            UI.Panel {
                                width = 28, height = 20, flexShrink = 0,
                                alignItems = "center", justifyContent = "center",
                                backgroundColor = { rankColor[1], rankColor[2], rankColor[3], 26 },
                                borderRadius = 7,
                                pointerEvents = "none",
                                children = {
                                    UI.Label {
                                        text = rankLabel, fontSize = 10, fontWeight = "bold",
                                        fontColor = rankColor, maxLines = 1,
                                    },
                                },
                            },
                        },
                    },
                    -- 资讯正文（话题标签 + 富文本正文 + 来源）
                    UI.Panel {
                        padding = 12, gap = 8,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                        children = cardKids,
                    },
                    -- 互动栏（转发 / 评论 / 赞，仅展示，参考微博三栏）
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "space-around",
                        padding = { 6, 0 },
                        children = {
                            UI.Label {
                                text = "转发 " .. FormatNumber(reposts),
                                fontSize = 11, fontWeight = "bold",
                                fontColor = COLORS.muted, maxLines = 1,
                            },
                            UI.Label {
                                text = "评论 " .. FormatNumber(totalComments),
                                fontSize = 11, fontWeight = "bold",
                                fontColor = COLORS.muted, maxLines = 1,
                            },
                            UI.Label {
                                text = "赞 " .. FormatNumber(likes),
                                fontSize = 11, fontWeight = "bold",
                                fontColor = COLORS.muted, maxLines = 1,
                            },
                        },
                    },
                    -- 分隔线
                    UI.Panel {
                        height = 1,
                        backgroundColor = COLORS.line,
                    },
                    -- 评论区标题（热门评论，不带条数：列表仅展示部分热门评论）
                    UI.Label {
                        text = "热门评论",
                        fontSize = 12, fontWeight = "bold", fontColor = COLORS.text,
                    },
                    -- 评论区：支持拖动滚动，隐藏进度条
                    EnableDragScroll(UI.ScrollView {
                        width = "100%",
                        flexGrow = 1,
                        flexBasis = 0,
                        flexShrink = 1,
                        scrollX = false,
                        scrollY = true,
                        showScrollbar = false,
                        scrollbarInteractive = false,
                        bounces = true,
                        gap = 8,
                        children = commentKids,
                    }),
                },
            }
        end,
    })
end

-- 热搜单行：所有趋势统一进入话题页，不提供原微博路径
local function HotRow(ctx, item)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local rank = tonumber(item.rank) or 99
    local badge, badgeColor
    if rank <= 3 then badge, badgeColor = "沸", COLORS.coral
    elseif rank <= 6 then badge, badgeColor = "热", COLORS.lemonText
    else badge, badgeColor = "新", COLORS.mintText end
    -- 趋势统一打开话题页，不显示关联微博状态
    local rankBg = rank <= 3 and COLORS.coral or COLORS.chip
    local rankFg = rank <= 3 and COLORS.white or COLORS.caption
    return UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        gap = 10,
        padding = { 9, 12 },
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line,
        borderWidth = 1,
        borderRadius = 14,
        onClick = function()
            M2Pages.OpenHotTopic(ctx, item)
        end,
        children = {
            -- 排名徽章
            UI.Panel {
                width = 24, height = 24, borderRadius = 12, flexShrink = 0,
                alignItems = "center", justifyContent = "center",
                backgroundColor = rankBg,
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = tostring(rank),
                        fontSize = 12, fontWeight = "bold",
                        fontColor = rankFg, maxLines = 1,
                    },
                },
            },
            UI.Panel {
                flexGrow = 1, flexShrink = 1, gap = 3,
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = tostring(item.text or ""),
                        fontSize = 12.5, fontWeight = "bold",
                        fontColor = COLORS.text, whiteSpace = "normal",
                    },
                    UI.Label {
                        text = string.format("热度 %s万",
                            tostring(math.floor(tonumber(item.heat) or 0))),
                        fontSize = 9, fontColor = COLORS.caption, maxLines = 1,
                    },
                },
            },
            UI.Panel {
                width = 28, height = 20,
                alignItems = "center", justifyContent = "center",
                backgroundColor = { badgeColor[1], badgeColor[2], badgeColor[3], 26 },
                borderRadius = 7,
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = badge, fontSize = 10, fontWeight = "bold",
                        fontColor = badgeColor, maxLines = 1,
                    },
                },
            },
        },
    }
end

-- 公司微博账号资料统计（模拟微博账号主页数据）：
-- 粉丝数 = 公司总粉丝（游戏内粉丝即微博关注者）；总点赞 = 全部微博点赞合计
local function WeiboAccountStats(sim)
    local resources = sim.state and sim.state.resources
    local fans = tonumber(resources and resources.fans) or 0
    local totalLikes = 0.0 -- number 累加器：tonumber 结果为 number，避免 integer 收窄冲突
    for _, post in ipairs(sim:GetWeiboPosts() or {}) do
        totalLikes = totalLikes + (tonumber(post.likes) or 0)
    end
    return fans, totalLikes
end

-- 单个账号统计项：加粗数字 + 灰色小标签（微博资料页风格）
local function AccountStatItem(UI, COLORS, value, label)
    return UI.Panel {
        flexDirection = "row", alignItems = "flex-end", gap = 4,
        pointerEvents = "none",
        children = {
            UI.Label {
                text = FormatNumber(value), fontSize = 13, fontWeight = "bold",
                fontColor = COLORS.text, maxLines = 1,
            },
            UI.Label {
                text = label, fontSize = 10, fontColor = COLORS.caption, maxLines = 1,
            },
        },
    }
end

-- 公司微博页签顶部的公司账号资料卡（头像 / 名字 / 介绍 / 粉丝数与总点赞）
local function CompanyProfileCard(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local companyName = sim.GetCompanyName and sim:GetCompanyName() or sim.state.name or "官方微博"
    local fans, totalLikes = WeiboAccountStats(sim)
    return UI.Panel {
        flexDirection = "row",
        gap = 10,
        padding = 12,
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line,
        borderWidth = 1,
        borderRadius = 16,
        boxShadow = ctx.PANEL_SHADOW,
        children = {
            CompanyAvatar(ctx, 44, companyName),
            UI.Panel {
                flexGrow = 1, flexShrink = 1, gap = 3,
                pointerEvents = "none",
                children = {
                    UI.Panel {
                        flexDirection = "row", alignItems = "center", gap = 5,
                        children = {
                            UI.Label {
                                text = tostring(companyName),
                                fontSize = 14, fontWeight = "bold",
                                fontColor = COLORS.text, maxLines = 1,
                            },
                            VerifyBadge(ctx, 15),
                            UI.Panel {
                                padding = { 2, 6 },
                                borderRadius = 7,
                                backgroundColor = WEIBO_BLUE_SOFT,
                                children = {
                                    UI.Label {
                                        text = "官方账号",
                                        fontSize = 9, fontWeight = "bold",
                                        fontColor = WEIBO_BLUE, maxLines = 1,
                                    },
                                },
                            },
                        },
                    },
                    UI.Label {
                        text = "出道 / 回归动态与粉丝反馈第一时间发布。",
                        fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                    },
                    -- 账号统计：粉丝数 / 总点赞
                    UI.Panel {
                        flexDirection = "row", alignItems = "flex-end", gap = 16,
                        children = {
                            AccountStatItem(UI, COLORS, fans, "粉丝"),
                            AccountStatItem(UI, COLORS, totalLikes, "总点赞"),
                        },
                    },
                },
            },
        },
    }
end

-- 微博卡片（新浪微博风格）：入口只展示正文与互动数据，点击整卡进入详情查看精选评论
local function PostCard(ctx, post)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local companyName = sim.GetCompanyName and sim:GetCompanyName() or sim.state.name or "官方微博"

    local kids = {
        -- 头部：头像 + 公司名 + 认证 + 关注
        UI.Panel {
            flexDirection = "row", gap = 10, alignItems = "center",
            children = {
                CompanyAvatar(ctx, 38, companyName),
                UI.Panel {
                    flexGrow = 1, flexShrink = 1, gap = 2,
                    pointerEvents = "none",
                    children = {
                        UI.Panel {
                            flexDirection = "row", alignItems = "center", gap = 5,
                            children = {
                                UI.Label {
                                    text = tostring(companyName),
                                    fontSize = 12, fontWeight = "bold",
                                    fontColor = COLORS.text, maxLines = 1,
                                },
                                VerifyBadge(ctx, 13),
                            },
                        },
                        UI.Label {
                            text = string.format("%s 官方账号 · %s",
                                tostring(post.groupName or "组合"),
                                PostTimeText(post, sim.state.now)),
                            fontSize = 9, fontColor = COLORS.caption, maxLines = 1,
                        },
                    },
                },
                -- 关注状态：公司官方微博默认已关注（运营者视角）
                UI.Panel {
                    width = 56, height = 26,
                    alignItems = "center", justifyContent = "center",
                    backgroundColor = WEIBO_BLUE_SOFT,
                    borderRadius = 13,
                    pointerEvents = "none",
                    children = {
                        UI.Label {
                            text = "已关注",
                            fontSize = 10, fontWeight = "bold",
                            fontColor = WEIBO_BLUE, maxLines = 1,
                        },
                    },
                },
            },
        },
        -- 正文
        UI.Label {
            text = tostring(post.text or ""),
            fontSize = 12, fontColor = COLORS.text, whiteSpace = "normal",
        },
        -- 参考内容：专辑引用卡片
        AlbumQuoteCard(ctx, post),
        -- 时间来源
        UI.Label {
            text = string.format("%s · 来自官方微博", PostTimeText(post, sim.state.now)),
            fontSize = 9, fontColor = COLORS.caption, maxLines = 1,
        },
        -- 分隔线
        UI.Panel {
            height = 1,
            backgroundColor = COLORS.line,
        },
    }

    -- 互动栏：转发 / 评论 / 赞（微博风格三栏，仅展示）
    table.insert(kids, UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "space-around",
        padding = { 4, 0 },
        children = {
            UI.Label {
                text = "转发 " .. FormatNumber(post.reposts or 0),
                fontSize = 11, fontWeight = "bold",
                fontColor = COLORS.muted, maxLines = 1,
                pointerEvents = "none",
            },
            UI.Label {
                text = "评论 " .. FormatNumber(PostCommentTotal(post)),
                fontSize = 11, fontWeight = "bold",
                fontColor = COLORS.muted, maxLines = 1,
                pointerEvents = "none",
            },
            UI.Label {
                text = "赞 " .. FormatNumber(post.likes or 0),
                fontSize = 11, fontWeight = "bold",
                fontColor = COLORS.muted, maxLines = 1,
                pointerEvents = "none",
            },
        },
    })

    return UI.Panel {
        padding = 12, gap = 8,
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line, borderWidth = 1, borderRadius = 16,
        boxShadow = ctx.PANEL_SHADOW,
        -- 点击整张微博卡片打开详情（评论区在详情弹窗中精选展示）
        onClick = function()
            M2Pages.OpenWeiboPost(ctx, post.id)
        end,
        children = kids,
    }
end

-- ========== 页签内容 ==========

local function BuildTrendTab(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local hot = sim:GetWeiboHot()
    local children = {}
    if #hot == 0 then
        table.insert(children, UI.Panel {
            padding = 14, gap = 6,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
            children = {
                UI.Label {
                    text = "热搜空空如也",
                    fontSize = 13, fontWeight = "bold", fontColor = COLORS.text,
                },
                UI.Label {
                    text = "让组合出道或回归，粉丝的讨论会出现在这里。",
                    fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                },
            },
        })
    else
        local hotKids = {}
        for index, item in ipairs(hot) do
            if index > 30 then break end
            table.insert(hotKids, HotRow(ctx, item))
        end
        table.insert(children, UI.Panel { gap = 8, children = hotKids })
    end
    return children
end

local function BuildPostsTab(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local posts = sim:GetWeiboPosts()
    local children = {
        CompanyProfileCard(ctx),
    }
    if #posts == 0 then
        table.insert(children, UI.Panel {
            padding = 14, gap = 6,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
            children = {
                UI.Label {
                    text = "还没有微博动态",
                    fontSize = 13, fontWeight = "bold", fontColor = COLORS.text,
                },
                UI.Label {
                    text = "组合公开出道或回归后，这里会出现官方微博和粉丝评论区。",
                    fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                },
            },
        })
    else
        for _, post in ipairs(posts) do
            table.insert(children, PostCard(ctx, post))
        end
    end
    return children
end

-- 网络社区页主体（注册为 M2Pages.BuildWeibo）
function M2Pages.BuildWeibo(ctx)
    local UI, COLORS = ctx.UI, ctx.COLORS
    if ui.weiboSeg ~= "trend" and ui.weiboSeg ~= "posts" then
        ui.weiboSeg = "trend"
    end
    local tabRow = SegmentedTabs(UI, COLORS, {
        { id = "trend", label = "趋势" },
        { id = "posts", label = "公司微博" },
    }, ui.weiboSeg, function(seg)
        if ui.weiboSeg == seg then return end
        ui.weiboSeg = seg
        if ctx.ForceRebuild then ctx.ForceRebuild() elseif ctx.Rebuild then ctx.Rebuild() end
    end)
    local children = { tabRow }
    if ui.weiboSeg == "posts" then
        for _, kid in ipairs(BuildPostsTab(ctx)) do table.insert(children, kid) end
    else
        for _, kid in ipairs(BuildTrendTab(ctx)) do table.insert(children, kid) end
    end
    return children
end
end
