--[[
  WeiboPage.lua — 模拟微博社区页（注册进 M2Pages）
  双页签（参考制作功能页签样式）：
    1. 趋势：热搜榜，点击事件热搜直达对应微博
    2. 公司微博：公司账号资料卡 + 新浪微博风格微博流（头像/名字/介绍/引用内容/评论区）
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Time = require("IdolCompany.Core.Time")
local AlbumCover = require("IdolCompany.UI.AlbumCover")

local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local Hero = Shared.Hero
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

local function ToneLabel(tone)
    if tone == "praise" then return "好评" end
    if tone == "critic" then return "吐槽" end
    return "评论"
end

local function ToneColor(COLORS, tone)
    if tone == "praise" then return COLORS.mintText end
    if tone == "critic" then return COLORS.coral end
    return COLORS.muted
end

local function TopicText(topic)
    if topic == "idol" then return "成员" end
    if topic == "song" then return "曲目" end
    if topic == "stage" then return "舞台" end
    return "动态"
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
    local key = tostring(seedKey or "热搜")
    local hash = 0
    for i = 1, #key do
        hash = (hash * 31 + key:byte(i)) % 2147483647
    end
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
    local key = tostring(name or "网")
    local hash = 0
    for i = 1, #key do
        hash = (hash * 31 + key:byte(i)) % 2147483647
    end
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
    ctx.OpenModal({
        key = "weibo_post_" .. tostring(postId),
        title = topicTitle and ("#" .. tostring(topicTitle) .. "#") or "微博正文",
        modalSize = "md",
        modalMaxHeight = math.floor(screenH * 0.88),
        contentPadding = { 14, 16, 24, 16 },
        body = function()
            local post = nil
            for _, item in ipairs(sim:GetWeiboPosts()) do
                if item.id == postId then post = item break end
            end
            if not post then
                return UI.Label { text = "微博不存在", fontSize = 12, fontColor = COLORS.coral }
            end
            -- 评论区补足到至少 10 条
            if sim.EnsureWeiboPostComments then
                sim:EnsureWeiboPostComments(post, 10)
            end
            local companyName = sim.GetCompanyName and sim:GetCompanyName() or sim.state.name or "官方微博"
            local group = sim.state.groups[post.groupId]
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
                            text = "评论 " .. tostring(#(post.comments or {})),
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
                    text = string.format("评论 %d", #(post.comments or {})),
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.text,
                },
            }
            local comments = post.comments or {}
            if #comments == 0 then
                table.insert(kids, UI.Label {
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
                for _, c in ipairs(ordered) do
                    table.insert(kids, CommentRow(ctx, c))
                end
            end
            -- 引用来源：组合信息（若有）
            if group then
                table.insert(kids, UI.Label {
                    text = string.format("关联组合：%s（%s）", group.name,
                        group.debuted and "已出道" or "未出道"),
                    fontSize = 9, fontColor = COLORS.caption, maxLines = 1,
                })
            end
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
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
            local heat = math.max(1, tonumber(item and item.heat) or 0)
            -- 互动数据仅展示：按热度派生转发/评论/赞。
            -- 下方评论区只展示 20 条热门评论，上方互动栏用热度派生的总量，不显示实际展示条数。
            local likes = math.floor(heat * 10000 * 0.6)
            local reposts = math.floor(heat * 10000 * 0.2)
            local totalComments = math.floor(heat * 10000 * 0.35)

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

            -- 资讯正文卡片：话题标签 chip + 纯文本正文（保持默认颜色与字号，不显示来源）
            local cardKids = {
                -- 话题标签（微博蓝话题 chip）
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

-- 公司微博页签顶部的公司账号资料卡（头像 / 名字 / 介绍）
local function CompanyProfileCard(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local companyName = sim.GetCompanyName and sim:GetCompanyName() or sim.state.name or "官方微博"
    local posts = sim:GetWeiboPosts()
    local groups = sim:GetGroups()
    local groupNames = {}
    for _, g in ipairs(groups) do
        table.insert(groupNames, g.name)
    end
    local totalReposts = 0
    for _, p in ipairs(posts) do
        totalReposts = totalReposts + (p.reposts or 0)
    end
    local intro = "官方微博 · 旗下组合："
        .. (#groupNames > 0 and table.concat(groupNames, "、") or "暂无")
        .. "\n出道 / 回归动态与粉丝反馈第一时间发布。"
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
                        text = intro,
                        fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                    },
                    UI.Label {
                        text = string.format("已发布微博 %d 条 · 累计转发 %s",
                            #posts, FormatNumber(totalReposts)),
                        fontSize = 9, fontColor = WEIBO_BLUE, maxLines = 1,
                    },
                },
            },
        },
    }
end

-- 微博卡片（新浪微博风格）
local function PostCard(ctx, post)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local companyName = sim.GetCompanyName and sim:GetCompanyName() or sim.state.name or "官方微博"
    local commentCount = #(post.comments or {})
    local comments = post.comments or {}

    -- 评论预览：吐槽优先展示，再补好评
    local previews = {}
    for _, c in ipairs(comments) do
        if c.tone == "critic" then table.insert(previews, c) end
    end
    for _, c in ipairs(comments) do
        if c.tone ~= "critic" then table.insert(previews, c) end
    end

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
                UI.Panel {
                    width = 56, height = 26,
                    alignItems = "center", justifyContent = "center",
                    backgroundColor = WEIBO_BLUE_SOFT,
                    borderRadius = 13,
                    pointerEvents = "none",
                    children = {
                        UI.Label {
                            text = "关注",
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

    -- 评论预览（最多 3 条，微博"热门评论"风格）
    local previewCount = math.min(3, #previews)
    for i = 1, previewCount do
        local c = previews[i]
        table.insert(kids, UI.Panel {
            gap = 2,
            children = {
                UI.Label {
                    text = string.format("%s：%s",
                        tostring(c.author or "网友"), tostring(c.text or "")),
                    fontSize = 10, fontColor = ToneColor(COLORS, c.tone),
                    whiteSpace = "normal",
                },
                UI.Label {
                    text = string.format("%s · %s · 赞 %s",
                        ToneLabel(c.tone), TopicText(c.topic), FormatNumber(c.likes or 0)),
                    fontSize = 9, fontColor = COLORS.caption, maxLines = 1,
                },
            },
        })
    end

    -- 互动栏：转发 / 评论 / 赞（微博风格三栏）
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
                text = "评论 " .. tostring(commentCount),
                fontSize = 11, fontWeight = "bold",
                fontColor = COLORS.muted, maxLines = 1,
                pointerEvents = "none",
            },
            UI.Button {
                text = "赞 " .. FormatNumber(post.likes or 0),
                variant = "secondary",
                height = 30,
                fontSize = 10,
                padding = { 0, 12 },
                borderRadius = 15,
                backgroundColor = WEIBO_BLUE_SOFT,
                borderWidth = 0,
                onClick = function()
                    M2Pages.OpenWeiboPost(ctx, post.id)
                end,
            },
        },
    })

    -- 查看全部评论按钮
    table.insert(kids, UI.Button {
        text = commentCount > 0
            and string.format("查看全部 %d 条评论", commentCount)
            or "查看评论区",
        variant = "secondary",
        height = 34,
        fontSize = 10,
        borderRadius = 17,
        backgroundColor = COLORS.surfacePink,
        borderWidth = 0,
        onClick = function()
            M2Pages.OpenWeiboPost(ctx, post.id)
        end,
    })

    return UI.Panel {
        padding = 12, gap = 8,
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line, borderWidth = 1, borderRadius = 16,
        boxShadow = ctx.PANEL_SHADOW,
        children = kids,
    }
end

-- ========== 页签内容 ==========

local function BuildTrendTab(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local hot = sim:GetWeiboHot()
    local children = {
        Hero(UI, COLORS, PANEL_SHADOW, "趋势",
            string.format("全网热搜 %d 条 · 点击可查看话题或微博", #hot),
            nil, nil),
    }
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
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local posts = sim:GetWeiboPosts()
    local children = {
        Hero(UI, COLORS, PANEL_SHADOW, "公司微博",
            string.format("出道 / 回归公开自动发布的官方动态 · 共 %d 条", #posts),
            nil, nil),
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
