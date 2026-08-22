--[[
  ShowEventPage — 打歌舞台进行中：展示本场事件进程与成员完成度。
  该弹窗只在打开或权威状态快照更新时构建，不使用定时重建。
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Time = require("IdolCompany.Core.Time")
local EventArt = require("IdolCompany.UI.EventArt")

local function FindShow(sim, releaseId, showId)
    local release = releaseId and sim.state.releases[releaseId] or nil
    if not release or not release.promo then return nil, nil end
    for _, show in ipairs(release.promo.shows or {}) do
        if show.id == showId then return release, show end
    end
    return release, nil
end

local function CompletionColor(COLORS, completion)
    completion = tonumber(completion) or 0
    if completion >= 80 then return COLORS.mintText or COLORS.primaryPressed end
    if completion >= 60 then return COLORS.text end
    return COLORS.coral
end

local function ShowEventElapsed(live, now)
    return math.max(0, (tonumber(now) or 0) - (tonumber(live and live.startedAt) or 0))
end

function M2Pages.OpenShowLive(ctx, releaseId, showId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local release, show = FindShow(sim, releaseId, showId)
    if not show then
        ctx.SetNotice("没有找到这场舞台")
        return
    end
    if show.status ~= "live" or type(show.live) ~= "table" then
        if show.status == "done" and M2Pages.OpenShowResult then
            M2Pages.OpenShowResult(ctx, releaseId, showId)
        else
            ctx.SetNotice("这场舞台尚未开演")
        end
        return
    end

    ctx.OpenModal({
        key = "show_live",
        title = show.name or "打歌舞台",
        subtitle = "活动进行中",
        modalSize = "fullscreen",
        footer = nil,
        body = function()
            local live = show.live
            local remaining = math.max(0, (live.endsAt or sim.state.now) - sim.state.now)
            local elapsed = math.max(0, ShowEventElapsed(live, sim.state.now))
            local progress = math.min(1, elapsed / math.max(1, (live.endsAt or 0) - (live.startedAt or 0)))
            local kids = {
                EventArt {
                    artId = "stage",
                    width = "100%",
                    height = 120,
                    cornerRadius = 12,
                },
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
                                UI.Label {
                                    text = "活动进行中",
                                    fontSize = 14,
                                    fontWeight = "bold",
                                    fontColor = COLORS.white,
                                },
                                UI.Label {
                                    text = "剩余 " .. Time.FormatDuration(remaining),
                                    fontSize = 12,
                                    fontWeight = "bold",
                                    fontColor = COLORS.white,
                                },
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
                            flexGrow = 1,
                            padding = 10,
                            gap = 2,
                            backgroundColor = COLORS.disabled,
                            borderColor = COLORS.line,
                            borderWidth = 1,
                            borderRadius = 12,
                            children = {
                                UI.Label { text = "舞台稳定度", fontSize = 10, fontColor = COLORS.caption },
                                UI.Label {
                                    text = tostring(live.stability or 0),
                                    fontSize = 16,
                                    fontWeight = "bold",
                                    fontColor = CompletionColor(COLORS, live.stability),
                                },
                            },
                        },
                        UI.Panel {
                            flexGrow = 1,
                            padding = 10,
                            gap = 2,
                            backgroundColor = COLORS.disabled,
                            borderColor = COLORS.line,
                            borderWidth = 1,
                            borderRadius = 12,
                            children = {
                                UI.Label { text = "应援热度", fontSize = 10, fontColor = COLORS.caption },
                                UI.Label {
                                    text = string.format("%+d", live.audienceHeat or 0),
                                    fontSize = 16,
                                    fontWeight = "bold",
                                    fontColor = (live.audienceHeat or 0) >= 0 and (COLORS.mintText or COLORS.primaryPressed) or COLORS.coral,
                                },
                            },
                        },
                    },
                },
                UI.Label { text = "成员完成度", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
            }

            local members = {}
            for _, member in pairs(live.members or {}) do table.insert(members, member) end
            table.sort(members, function(a, b)
                return (a.completion or 0) > (b.completion or 0)
            end)
            for _, member in ipairs(members) do
                local diff = (member.completion or 0) - (member.baseCompletion or member.completion or 0)
                table.insert(kids, UI.Panel {
                    padding = 10,
                    gap = 5,
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line,
                    borderWidth = 1,
                    borderRadius = 12,
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            justifyContent = "space-between",
                            alignItems = "center",
                            children = {
                                UI.Label {
                                    text = member.name or "成员",
                                    fontSize = 12,
                                    fontWeight = "bold",
                                    fontColor = COLORS.text,
                                },
                                UI.Label {
                                    text = string.format("%d%%  %+d", member.completion or 0, diff),
                                    fontSize = 12,
                                    fontWeight = "bold",
                                    fontColor = CompletionColor(COLORS, member.completion),
                                },
                            },
                        },
                        UI.ProgressBar {
                            value = math.max(0, math.min(1, (member.completion or 0) / 100)),
                            max = 1,
                            height = 7,
                            showLabel = false,
                            variant = (member.completion or 0) >= 60 and "success" or "error",
                            backgroundColor = COLORS.disabled,
                        },
                    },
                })
            end

            table.insert(kids, UI.Label { text = "活动事件", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, marginTop = 4 })
            local events = live.events or {}
            if #events == 0 then
                table.insert(kids, UI.Label {
                    text = "舞台刚刚开始，首个事件即将发生。",
                    fontSize = 11,
                    fontColor = COLORS.caption,
                    whiteSpace = "normal",
                })
            else
                for i = #events, 1, -1 do
                    local event = events[i]
                    local positive = event.category ~= "negative"
                    table.insert(kids, UI.Panel {
                        padding = 10,
                        gap = 4,
                        backgroundColor = COLORS.surface,
                        borderColor = positive and COLORS.line or COLORS.coral,
                        borderWidth = 1,
                        borderRadius = 12,
                        children = {
                            UI.Panel {
                                flexDirection = "row",
                                justifyContent = "space-between",
                                alignItems = "center",
                                children = {
                                    UI.Label {
                                        text = "第 " .. tostring(event.minute or i) .. " 分钟",
                                        fontSize = 10,
                                        fontWeight = "bold",
                                        fontColor = COLORS.caption,
                                    },
                                    UI.Label {
                                        text = string.format("完成度 %+d", event.completionDelta or 0),
                                        fontSize = 10,
                                        fontWeight = "bold",
                                        fontColor = positive and (COLORS.mintText or COLORS.primaryPressed) or COLORS.coral,
                                    },
                                },
                            },
                            UI.Label {
                                text = event.text or "",
                                fontSize = 12,
                                fontColor = COLORS.text,
                                whiteSpace = "normal",
                            },
                        },
                    })
                end
            end

            return UI.ScrollView {
                flexGrow = 1,
                flexBasis = 0,
                scrollY = true,
                scrollX = false,
                gap = 8,
                children = kids,
            }
        end,
    })
end
end
