--[[
  ShowScheduleModal.lua — 回归期节目日程弹窗（打歌 / 综艺 / 电台）
  入口：历史回归日程兼容入口；活动页三页签是当前唯一报名入口。
  每个节目一行：时间 · 名称 · 类别/难度/报名费 · 报名/放弃/进行中/已结算
  进行中（live）节目就地刷新剩余时间，并滚动展示随机舞台事件。
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local Chip = Shared.Chip
local UI_Footer = Shared.UI_Footer
local SubmitCommand = Shared.SubmitCommand

local WEEK_LABELS = { [0] = "日", "一", "二", "三", "四", "五", "六" }

local function CategoryLabel(category)
    if category == "music_show" then return "打歌" end
    if category == "radio" then return "电台" end
    return "综艺"
end

--- 单个节目行的状态区（报名/放弃/进行中/已结算）
local function ShowAction(ctx, release, show)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    -- 时钟统一走 Shared.DisplayNow()（内部取 ctx.GetDisplayNow，快照基准 +
    -- 真实流逝外推），与 MainRefresh 的就地刷新分支同源；sim.state.now 只在
    -- 快照到达时跳变，两个时钟混用会导致联机下倒计时错帧、报名窗口与服务端判定不一致。
    local now = Shared.DisplayNow(ctx, sim)
    local submitting = false
    if show.status == "open" then
        return UI.Button {
            text = "报名",
            variant = "primary", height = 36, fontSize = 11, width = 72,
            onClick = function()
                if submitting then return end
                submitting = true
                SubmitCommand(ctx, "BookShow", { releaseId = release.id, showId = show.id }, function(ok)
                    submitting = false
                    if ok and ctx.RefreshModal then ctx.RefreshModal() end
                end)
            end,
        }
    elseif show.status == "booked" then
        return UI.Button {
            text = "放弃",
            variant = "secondary", height = 36, fontSize = 11, width = 72,
            onClick = function()
                if submitting then return end
                submitting = true
                SubmitCommand(ctx, "CancelBooking", { releaseId = release.id, showId = show.id }, function(ok)
                    submitting = false
                    if ok and ctx.RefreshModal then ctx.RefreshModal() end
                end)
            end,
        }
    elseif show.status == "live" then
        local remain = math.max(0, (show.liveEndsAt or now) - now)
        return UI.Panel {
            width = 72, alignItems = "flex-end", gap = 2,
            children = {
                Chip(UI, COLORS, "LIVE", true),
                UI.Label {
                    id = "show_live_remain_" .. tostring(show.id),
                    text = Time.FormatDuration(remain),
                    fontSize = 9, fontColor = COLORS.caption, textAlign = "right", width = 72,
                },
            },
        }
    end
    -- done：已结算
    local r = show.result or {}
    local scoreText = r.score and ("完成度 " .. tostring(r.score)) or "已结算"
    if r.one then scoreText = scoreText .. " · 一位" end
    return UI.Label {
        text = scoreText,
        fontSize = 10, fontColor = r.one and COLORS.mintText or COLORS.caption,
        width = 72, textAlign = "right",
    }
end

--- live 节目下方的随机舞台事件列表：统一读 show.live.events（ShowEventService 格式），
--- 最多展示最近 3 条（倒序）。旧档 {tone,text} 池格式已随 STATE_VERSION=3 失效，
--- live 状态下 live 表必然存在，不再保留双路径兜底。
local function LiveEventsBlock(ctx, show)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local live = show.live
    if type(live) ~= "table" then return nil end
    local entries = {}
    for i = #(live.events or {}), math.max(1, #(live.events or {}) - 2), -1 do
        table.insert(entries, live.events[i])
    end
    if #entries == 0 then return nil end
    local kids = {}
    for _, ev in ipairs(entries) do
        local tone = ev.category == "negative" and "bad" or "good"
        local toneColor = tone == "good" and COLORS.mintText
            or (tone == "bad" and COLORS.coral or COLORS.text)
        local tag = tone == "good" and "事件" or (tone == "bad" and "意外" or "花絮")
        local text = ev.text or ""
        if (ev.completionDelta or 0) ~= 0 then
            text = text .. string.format("（完成度 %+d）", ev.completionDelta)
        end
        table.insert(kids, UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 6,
            children = {
                UI.Label {
                    text = tag,
                    fontSize = 9, fontWeight = "bold", fontColor = toneColor,
                    width = 32, textAlign = "center",
                },
                UI.Label {
                    text = text,
                    fontSize = 10, fontColor = COLORS.text, flexGrow = 1, whiteSpace = "normal",
                },
            },
        })
    end
    return UI.Panel {
        padding = { 8, 10 }, gap = 4,
        backgroundColor = COLORS.chip,
        borderColor = COLORS.line, borderWidth = 1, borderRadius = 10,
        children = kids,
    }
end

--- 节目日程 body：星期筛选 + 节目列表
local function BuildShowScheduleBody(ctx, releaseId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local release = sim.state.releases[releaseId]
    if not release or not release.promo then
        return UI.Label { text = "暂无节目。出道/回归公开后会排出日程。", fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal" }
    end

    -- 星期筛选 pills
    local pills = {
        UI.Button {
            text = "全部",
            variant = ui.showWeekday == nil and "primary" or "secondary",
            height = 32, fontSize = 10, width = 52,
            onClick = function()
                ui.showWeekday = nil
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
        },
    }
    for d = 0, 6 do
        local day = d
        table.insert(pills, UI.Button {
            text = "周" .. WEEK_LABELS[day],
            variant = ui.showWeekday == day and "primary" or "secondary",
            height = 32, fontSize = 10, width = 48,
            onClick = function()
                ui.showWeekday = day
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
        })
    end

    local rows = {
        UI.Panel { flexDirection = "row", gap = 4, children = pills },
    }
    local any = false
    for _, show in ipairs(release.promo.shows or {}) do
        local wd = Time.Weekday(show.startAt or 0)
        if ui.showWeekday == nil or ui.showWeekday == wd then
            any = true
            local statusColor = show.status == "live" and COLORS.primary
                or (show.status == "booked" and COLORS.lemonText or COLORS.caption)
            local rowKids = {
                UI.Panel {
                    flexDirection = "row", alignItems = "center", gap = 8,
                    children = {
                        UI.Panel {
                            flexGrow = 1, gap = 2,
                            children = {
                                UI.Panel {
                                    flexDirection = "row", alignItems = "center", gap = 6,
                                    children = {
                                        UI.Label {
                                            text = show.status == "live"
                                                and (Time.FormatClock(show.startAt) .. " 开演")
                                                or Time.FormatClock(show.startAt),
                                            fontSize = 10, fontColor = COLORS.caption,
                                        },
                                        Chip(UI, COLORS, CategoryLabel(show.category),
                                            show.category == "music_show"),
                                        show.status == "booked" and Chip(UI, COLORS, "已报名", true) or nil,
                                        show.status == "live" and Chip(UI, COLORS, "进行中", true) or nil,
                                    },
                                },
                                UI.Label {
                                    text = show.name,
                                    fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                                },
                                UI.Label {
                                    text = string.format("难度%d · 报名费 %s",
                                        show.difficulty or 0,
                                        FormatNumber(show.fee or 0)),
                                    fontSize = 9, fontColor = statusColor, whiteSpace = "normal",
                                },
                            },
                        },
                        ShowAction(ctx, release, show),
                    },
                },
            }
            if show.status == "live" then
                local events = LiveEventsBlock(ctx, show)
                if events then table.insert(rowKids, events) end
            end
            table.insert(rows, UI.Panel {
                padding = 10, gap = 6,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                children = rowKids,
            })
        end
    end
    if not any then
        table.insert(rows, UI.Label {
            text = "本周没有排期节目。",
            fontSize = 12, fontColor = COLORS.caption,
        })
    end
    return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = rows }
end

--- 打开节目日程弹窗
function M2Pages.OpenShowSchedule(ctx, releaseId)
    ui.showWeekday = nil
    ui.showScheduleReleaseId = releaseId
    ui.showScheduleSeen = nil
    ctx.OpenModal({
        key = "show_schedule",
        title = "节目日程",
        subtitle = "历史回归日程兼容查看",
        body = function() return BuildShowScheduleBody(ctx, releaseId) end,
        footer = function(close)
            return UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
        end,
    })
end

end
