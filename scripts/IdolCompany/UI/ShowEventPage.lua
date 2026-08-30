--[[
  ShowEventPage — 活动进行中：展示演出进度与成员完成度（固定高度弹窗，内部滚动）。
  兼容回归节目与活动页独立节目两种场次数据。
]]

return function(M2Pages)
local Time = require("IdolCompany.Core.Time")
local EventArt = require("IdolCompany.UI.EventArt")
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")

local function CompletionColor(COLORS, completion)
    completion = tonumber(completion) or 0
    -- 阈值单一来源 Catalogs.COMPLETION（>= GOOD 高亮 / >= MID 正常 / < MID 危险红）
    if completion >= Catalogs.COMPLETION.GOOD then return COLORS.mintText or COLORS.primaryPressed end
    if completion >= Catalogs.COMPLETION.MID then return COLORS.text end
    return COLORS.coral
end

local function ShowEventElapsed(live, now)
    return math.max(0, (tonumber(now) or 0) - (tonumber(live and live.startedAt) or 0))
end

local function FindReleaseShow(sim, releaseId, showId)
    local release = releaseId and sim.state.releases[releaseId] or nil
    if not release or not release.promo then return nil end
    for _, show in ipairs(release.promo.shows or {}) do
        if show.id == showId then return show end
    end
    return nil
end

local function FindActivityShow(sim, activityShowId)
    for _, show in ipairs(sim.state.activityShows or {}) do
        if show.id == activityShowId then return show end
    end
    return nil
end

--- 结束态视图：live 结束就地呈现的「结果结算 UI」摘要（设计 §9.6），
--- 含评分构成（ProgramScoring 轴权重 × axisScores）与当日榜单入口。
local function BuildSettleView(ctx, UI, COLORS, sim, show, artId)
    local result = show.result
    local release = show.releaseId and sim.state.releases[show.releaseId] or nil
    local axisScores = result.axisScores or {}
    local program = show.programId and Catalogs.Program(show.programId) or nil
    local kids = {
        EventArt {
            artId = artId or show.art or show.category or "stage",
            width = "100%", height = 120, cornerRadius = 12,
        },
        UI.Panel {
            padding = 12, gap = 4, alignItems = "center",
            backgroundColor = (result.one and (COLORS.primaryPressed or COLORS.primary)) or COLORS.hero,
            borderRadius = 14,
            children = {
                UI.Label {
                    text = result.one and "🏆 一位！" or string.format("第 %d 名 · 得分 %d", result.rank or 0, result.score or 0),
                    fontSize = 20, fontWeight = "bold", fontColor = COLORS.white, whiteSpace = "normal",
                },
                UI.Label {
                    text = string.format("涨粉 %s · 当日榜 %d/%d",
                        tostring(result.stageFans or result.fanGain or 0),
                        result.rank or 0, result.total or 1),
                    fontSize = 11, fontColor = COLORS.heroSub, whiteSpace = "normal",
                },
            },
        },
    }
    -- 评分构成：按节目评分轴逐项展示（三维评分的可视化落点）
    local scoring = Catalogs.ProgramScoring(program or { category = show.category })
    local axisKids = { UI.Label { text = "评分构成", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text } }
    for _, axis in ipairs(scoring) do
        local value = axisScores[tostring(axis.id or "")]
        table.insert(axisKids, UI.Panel {
            padding = 10, gap = 3,
            backgroundColor = COLORS.surface, borderColor = COLORS.line,
            borderWidth = 1, borderRadius = 12,
            children = {
                UI.Panel {
                    flexDirection = "row", justifyContent = "space-between", alignItems = "center",
                    children = {
                        UI.Label { text = string.format("%s · 权重 %d%%", axis.label, axis.weight or 0),
                            fontSize = 11, fontColor = COLORS.caption },
                        UI.Label { text = value ~= nil and tostring(value) or "-",
                            fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                    },
                },
            },
        })
    end
    table.insert(kids, UI.Panel { gap = 6, children = axisKids })
    table.insert(kids, UI.Button {
        text = "查看当日榜单", variant = "primary",
        onClick = function()
            if M2Pages.OpenShowRanking then
                if ctx.CloseModal then ctx.CloseModal() end
                M2Pages.OpenShowRanking(ctx, show, release)
            else
                ctx.SetNotice("当日榜单暂不可用")
            end
        end,
    })
    return UI.ScrollView { flexGrow = 1, flexBasis = 0, scrollY = true, scrollX = false, gap = 8, children = kids }
end

local function OpenLive(ctx, show, title, artId, opts)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    if not show then
        ctx.SetNotice("没有找到这场活动")
        return
    end
    -- live 结束后重新点击也允许进入：结算视图见 body 内 done 分支（设计 §9.6）
    local hasLive = show.status == "live" and type(show.live) == "table"
    if not hasLive and not (show.status == "done" and type(show.result) == "table") then
        ctx.SetNotice(show.status == "done" and "这场活动已经结束" or "这场活动尚未开始")
        return
    end
    -- 供 MainRefresh 检测本弹窗对应的演出是否已结束，结束后就地重建为结算视图
    Shared.ui.showLiveContext = show
    Shared.ui.showLiveSeenDone = nil

    ctx.OpenModal({
        key = "show_live",
        title = title or show.name or "活动",
        -- 从详情页等入口进入时，关闭本弹窗回到原页面（如详情弹窗）
        onDismiss = opts and opts.onDismiss or nil,
        -- 固定高度 = 屏高 72%（原 fullscreen 上限 90% 整体压缩 20%），
        -- 内容区域固定并内部上下滚动（ApplyPortraitFit + modalFillHeight）
        modalFit = "portrait",
        modalHeightRatio = 0.72,
        modalFillHeight = true,
        modalSize = "fullscreen",
        footer = nil,
        body = function()
            -- live 结束 → 就地切换为结算视图（由 MainRefresh 在状态变化时触发重建）
            if show.status == "done" and type(show.result) == "table" then
                return BuildSettleView(ctx, UI, COLORS, sim, show, artId)
            end
            local live = show.live
            local remaining = math.max(0, (live.endsAt or sim.state.now) - sim.state.now)
            local elapsed = ShowEventElapsed(live, sim.state.now)
            local duration = math.max(1, (live.endsAt or 0) - (live.startedAt or 0))
            local progress = math.min(1, elapsed / duration)
            local kids = {
                UI.Panel {
                    padding = 12,
                    gap = 6,
                    backgroundColor = COLORS.hero,
                    borderRadius = 14,
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            justifyContent = "space-between",
                            alignItems = "center",
                            children = {
                                UI.Label { text = "活动进行中", fontSize = 14, fontWeight = "bold", fontColor = COLORS.white },
                                UI.Label { text = "剩余 " .. Time.FormatDuration(remaining), fontSize = 12, fontWeight = "bold", fontColor = COLORS.white },
                            },
                        },
                        UI.ProgressBar {
                            value = progress,
                            max = 1,
                            height = 8,
                            showLabel = false,
                            backgroundColor = { 255, 255, 255, 70 },
                            fillColor = COLORS.white,
                        },
                    },
                },
                UI.Panel {
                    flexDirection = "row",
                    gap = 6,
                    children = {
                        UI.Panel {
                            flexGrow = 1, padding = 10, gap = 2,
                            backgroundColor = COLORS.disabled,
                            borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                            children = {
                                UI.Label { text = "活动稳定度", fontSize = 10, fontColor = COLORS.caption },
                                UI.Label {
                                    text = tostring(live.stability or 0),
                                    fontSize = 16, fontWeight = "bold",
                                    fontColor = CompletionColor(COLORS, live.stability),
                                },
                            },
                        },
                        UI.Panel {
                            flexGrow = 1, padding = 10, gap = 2,
                            backgroundColor = COLORS.disabled,
                            borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                            children = {
                                UI.Label { text = "现场反应", fontSize = 10, fontColor = COLORS.caption },
                                UI.Label {
                                    text = string.format("%+d", live.audienceHeat or 0),
                                    fontSize = 16, fontWeight = "bold",
                                    fontColor = (live.audienceHeat or 0) >= 0
                                        and (COLORS.mintText or COLORS.primaryPressed) or COLORS.coral,
                                },
                            },
                        },
                    },
                },
                UI.Label { text = "成员表现", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
            }

            local members = {}
            for _, member in pairs(live.members or {}) do table.insert(members, member) end
            table.sort(members, function(a, b) return (a.completion or 0) > (b.completion or 0) end)
            for _, member in ipairs(members) do
                local diff = (member.completion or 0) - (member.baseCompletion or member.completion or 0)
                table.insert(kids, UI.Panel {
                    padding = 10, gap = 5,
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                    children = {
                        UI.Panel {
                            flexDirection = "row", justifyContent = "space-between", alignItems = "center",
                            children = {
                                UI.Label { text = member.name or "成员", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
                                UI.Label {
                                    text = string.format("%d%%  %+d", member.completion or 0, diff),
                                    fontSize = 12, fontWeight = "bold",
                                    fontColor = CompletionColor(COLORS, member.completion),
                                },
                            },
                        },
                        UI.ProgressBar {
                            value = math.max(0, math.min(1, (member.completion or 0) / 100)),
                            max = 1, height = 7, showLabel = false,
                            variant = (member.completion or 0) >= Catalogs.COMPLETION.MID and "success" or "error",
                            backgroundColor = COLORS.disabled,
                        },
                    },
                })
            end

            -- 活动事件流已从进行中视图移除（需要时可在结算/榜单视图回看结果）
            return UI.ScrollView {
                flexGrow = 1, flexBasis = 0,
                scrollY = true, scrollX = false, gap = 8,
                children = kids,
            }
        end,
    })
end

function M2Pages.OpenShowLive(ctx, releaseId, showId, opts)
    local show = FindReleaseShow(ctx.simulation, releaseId, showId)
    OpenLive(ctx, show, show and show.name or "活动", "stage", opts)
end

function M2Pages.OpenActivityShowLive(ctx, activityShowId, opts)
    local show = FindActivityShow(ctx.simulation, activityShowId)
    OpenLive(ctx, show, show and show.name or "活动", show and (show.art or show.category) or "stage", opts)
end
end
