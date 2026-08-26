--[[
  RankPage.lua — 活动节目单：当天舞台、倒计时、组合/专辑报名
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local Time = require("IdolCompany.Core.Time")
local PromotionService = require("IdolCompany.Domain.PromotionService")
local ActivityService = require("IdolCompany.Domain.ActivityService")
local DomainShared = require("IdolCompany.Domain.Shared")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local Chip = Shared.Chip
local SegmentedTabs = Shared.SegmentedTabs
local EventArt = require("IdolCompany.UI.EventArt")
local UI_Footer = Shared.UI_Footer

local WEEK_LABEL = { [0] = "日", [1] = "一", [2] = "二", [3] = "三", [4] = "四", [5] = "五", [6] = "六" }

-- 舞台结算成员评级配色（S/A/B/C/D/F），右上角徽章
local GRADE_COLORS = {
    S = { 255, 90, 122, 255 },
    A = { 245, 158, 11, 255 },
    B = { 64, 196, 168, 255 },
    C = { 133, 158, 229, 255 },
    D = { 120, 112, 125, 255 },
    F = { 55, 48, 58, 255 },
}
local GRADE_ORDER = { S = 1, A = 2, B = 3, C = 4, D = 5, F = 6 }

local function CategoryLabel(category)
    if category == "music_show" then return "打歌"
    elseif category == "radio" then return "电台"
    elseif category == "variety" then return "综艺"
    end
    return "活动"
end

local function EventWeekdays(event)
    local weekdays = event.weekdays
    if weekdays and #weekdays > 0 then return weekdays end
    if event.weekday ~= nil then return { event.weekday } end
    return {}
end

local function OpenDaysText(weekdays)
    local parts = {}
    for _, weekday in ipairs(weekdays or {}) do
        table.insert(parts, "周" .. (WEEK_LABEL[weekday] or "?"))
    end
    if #parts == 0 then return "" end
    return table.concat(parts, " / ")
end

local function HubTabOf(event)
    if event.category == "music_show" then return "stage" end
    -- 综艺与电台合并为「综艺」页签
    return "variety"
end


local function CountdownText(remain)
    remain = math.max(0, tonumber(remain) or 0)
    if remain <= 0 then return "已开演" end
    return Time.FormatDuration(remain)
end

-- 让 ScrollView 在非触摸输入（鼠标/笔）下也能拖动滚动。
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

--- 该节目今日（游戏内自然日）的场次，按开演时间升序
local function CollectTodayShows(sim, programId)
    local now = sim.state.now
    local dayKey = Time.DayKey(now)
    local list = {}
    for _, release in pairs(sim.state.releases or {}) do
        for _, show in ipairs((release.promo and release.promo.shows) or {}) do
            if PromotionService.ProgramIdOf(show) == programId
                and Time.DayKey(show.startAt or 0) == dayKey then
                table.insert(list, { show = show, release = release })
            end
        end
    end
    table.sort(list, function(a, b) return (a.show.startAt or 0) < (b.show.startAt or 0) end)
    return list
end

--- 组装场次榜单数据：
---  已结算 → 实际榜单；已报名未开演 → 竞争组合预估榜（我方在列）；
---  未报名 → 空榜单（不能拿已报名的预设来冒充连报几场）
local function BuildRankingPreview(sim, item, myName)
    local show = item.show
    if show.result and show.result.ranking then
        return {
            board = show.result.ranking,
            score = show.result.score or 0,
            rank = show.result.rank or 0,
            total = show.result.total or 0,
            one = show.result.numberOne == true,
            settled = true,
        }
    end
    -- 本场未报名：排名为空，不显示我方占位
    if show.status ~= "booked" then
        return {
            board = {},
            settled = false,
            unbooked = true,
        }
    end
    local board = PromotionService.BuildShowRanking(sim, show, {
        score = 0,
        numberOne = false,
        groupName = myName,
        companyName = sim.state.name,
    })
    return {
        board = board.board,
        settled = false,
    }
end

local function NextOpenText(view)
    if not view then return "暂无下场" end
    if view.isToday and view.today and view.today.nextSlot then
        return string.format("今日 %s · %s 后开演（现在可报名）",
            view.today.nextSlot.slotLabel or "场次",
            CountdownText(view.remain))
    end
    if view.nextOcc then
        return string.format("%s %s · %s 后开演（开放日当天可报名）",
            "周" .. (WEEK_LABEL[view.nextOcc.weekday] or "?"),
            view.nextOcc.slotLabel or Time.FormatHm(view.nextOcc.startAt),
            CountdownText(view.remain))
    end
    return "本周暂无下场"
end

local function EligibleAlbums(sim, groupId)
    if sim.GetEligibleShowAlbums then
        return sim:GetEligibleShowAlbums(groupId)
    end
    return PromotionService.CollectEligibleAlbums(sim, groupId)
end

local function AlbumEligibleForShow(sim, group, album)
    if not group or not album then return false, "请选择组合和专辑" end
    if album.groupId ~= group.id then
        return false, "这张专辑不属于所选组合"
    end
    local release = sim.GetActiveRelease and sim:GetActiveRelease(group.id) or nil
    if release and release.state == "published" then
        if album.state == "releasing" and (not release.albumId or release.albumId == album.id) then
            return true, "当前回归专辑"
        end
        if release.albumId == album.id then
            return true, "当前回归专辑"
        end
        return false, "该组合已在用另一张专辑回归"
    end
    if album.state == "library" then
        return false, "库存专辑还没进入回归期"
    end
    if album.state == "released" then
        return false, "已发售专辑不在回归期"
    end
    return false, "所选组合与专辑当前无法报名"
end

local function ProgramView(sim, event)
    local now = sim.state.now
    local weekdays = EventWeekdays(event)
    local program = {
        id = event.id,
        name = event.name,
        category = event.category,
        weekdays = weekdays,
        weekday = event.weekday,
        hourOfDay = event.hourOfDay,
    }
    local today = PromotionService.TodayOccurrence(program, now)
    local nextOcc = PromotionService.NextOccurrence(program, now)
    return {
        program = event,
        today = today,
        nextOcc = nextOcc,
        bookings = {},
        isToday = today ~= nil,
        remain = (today and today.nextSlot and today.remain)
            or (nextOcc and math.max(0, nextOcc.startAt - now) or 0),
        nextStartAt = (today and today.nextSlot and today.nextSlot.startAt)
            or (nextOcc and nextOcc.startAt)
            or nil,
    }
end

local function AlbumTracks(sim, album)
    local tracks = {}
    if not album then return tracks end
    local function push(songId, kind)
        local song = songId and sim.state.songs[songId]
        if not song then return end
        table.insert(tracks, {
            id = song.id,
            title = song.title or "未命名曲目",
            kind = kind,
            quality = song.quality,
            grade = song.grade,
        })
    end
    push(album.titleSongId, "title")
    for _, songId in ipairs(album.bsideSongIds or {}) do
        push(songId, "bside")
    end
    return tracks
end

local function EligibleGroupReason(sim, group)
    local albums = EligibleAlbums(sim, group.id)
    if #albums == 0 then
        return false, nil, "该组合当前没有回归专辑"
    end
    for _, album in ipairs(albums) do
        local ok, reason = AlbumEligibleForShow(sim, group, album)
        if ok then
            return true, album, reason
        end
    end
    return false, albums[1], select(2, AlbumEligibleForShow(sim, group, albums[1]))
end

--- 综艺/电台免选曲目：只需要组合处于回归期即可报名。
local function VarietyGroupEligible(sim, group)
    if not group then return false, nil, "请选择组合" end
    local release = group.currentReleaseId and sim.state.releases[group.currentReleaseId] or nil
    if release and release.state == "published" and release.promo then
        return true, release, "回归期可报名"
    end
    return false, nil, "该组合当前不在回归期，无法报名"
end

local function CompanyFanRequirement(sim, def)
    return DomainShared.CompanyFanRequirement(sim, def, false)
end

local function EligibilityChip(UI, COLORS, requirement)
    return Chip(UI, COLORS, requirement.met and "可参加" or "不可参加", requirement.met)
end

local function CompanyFanRequirementPanel(ctx, def)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local requirement = CompanyFanRequirement(ctx.simulation, def)
    return UI.Panel {
        padding = 12,
        gap = 6,
        backgroundColor = COLORS.disabled,
        borderColor = COLORS.line,
        borderWidth = 1,
        borderRadius = 14,
        children = {
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                justifyContent = "space-between",
                gap = 8,
                children = {
                    UI.Label {
                        text = "参加门槛",
                        fontSize = 12,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                    },
                    EligibilityChip(UI, COLORS, requirement),
                },
            },
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                justifyContent = "space-between",
                gap = 8,
                children = {
                    UI.Label {
                        text = "公司粉丝",
                        fontSize = 11,
                        fontColor = COLORS.caption,
                    },
                    UI.Label {
                        text = FormatNumber(requirement.current) .. " / " .. FormatNumber(requirement.required),
                        fontSize = 12,
                        fontWeight = "bold",
                        fontColor = requirement.met and COLORS.mintText or COLORS.coral,
                    },
                },
            },
        },
    }
end

local function ScoringPanel(ctx, event)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local scoring = Catalogs.ProgramScoring(event)
    local rows = {
        UI.Label { text = "评分标准", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
    }
    for _, axis in ipairs(scoring) do
        local weight = math.max(0, tonumber(axis.weight) or 0)
        table.insert(rows, UI.Panel {
            gap = 4,
            children = {
                UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    children = {
                        UI.Label {
                            text = axis.label or axis.id,
                            fontSize = 12, fontWeight = "bold", fontColor = COLORS.text,
                        },
                        UI.Label {
                            text = tostring(weight) .. "%",
                            fontSize = 12, fontWeight = "bold", fontColor = COLORS.hero,
                        },
                    },
                },
                UI.ProgressBar {
                    value = weight / 100,
                    max = 1,
                    height = 8,
                    variant = "primary",
                    showLabel = false,
                    backgroundColor = COLORS.disabled,
                    borderColor = COLORS.line,
                    borderWidth = 1,
                },
                UI.Label {
                    text = axis.hint or "",
                    fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                },
            },
        })
    end
    return UI.Panel {
        padding = 12, gap = 8,
        backgroundColor = COLORS.disabled,
        borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
        children = rows,
    }
end

local function EventView(sim, event)
    local view = ProgramView(sim, event)
    local activityShows = sim.GetActivitySchedule and sim:GetActivitySchedule() or {}
    local openShow
    local bookedShow
    for _, show in ipairs(activityShows) do
        if show.programId == event.id then
            if show.status == "open" and not openShow then openShow = show end
            if (show.status == "booked" or show.status == "live") and not bookedShow then bookedShow = show end
        end
    end
    if openShow then
        view.activityShow = openShow
        view.nextStartAt = openShow.startAt
        view.remain = math.max(0, openShow.startAt - sim.state.now)
    elseif bookedShow then
        view.activityShow = bookedShow
        view.nextStartAt = bookedShow.startAt
        view.remain = math.max(0, bookedShow.startAt - sim.state.now)
    end
    return view
end

local function SubmitBooking(ctx, event, close)
    local sim = ctx.simulation
    local groupId = ui.bookShowGroupId
    local needsSong = Catalogs.ProgramNeedsSong(event)
    if not groupId then
        ctx.SetNotice("请先选择组合")
        return false
    end
    local group = sim.state.groups[groupId]
    if not group then
        ctx.SetNotice("请选择有效组合")
        return false
    end
    local memberIds = group.memberIds or {}
    if event.solo and ui.bookShowScope == "member" then
        if not ui.bookShowMemberId then
            ctx.SetNotice("请选择参加成员")
            return false
        end
        memberIds = { ui.bookShowMemberId }
    end
    local payload = {
        activityShowId = event.activityShowId,
        groupId = groupId,
        memberIds = memberIds,
    }
    if not payload.activityShowId then
        local schedule = sim.GetActivitySchedule and sim:GetActivitySchedule() or {}
        for _, show in ipairs(schedule) do
            if show.programId == event.id and show.status == "open" then
                payload.activityShowId = show.id
                break
            end
        end
    end
    if not payload.activityShowId then
        ctx.SetNotice("本周没有可报名的节目场次")
        return false
    end
    print(string.format("[SHOW] 尝试报名 %s group=%s members=%d activityShow=%s",
        tostring(event and event.id), tostring(groupId), #memberIds, tostring(payload.activityShowId)))
    local ok = ctx.RunCommand("BookShow", payload)
    if ok then
        print("[SHOW] 报名成功 " .. tostring(event and event.name))
        Shared.ResetBookShowWizard()
        if close then close() end
        if ctx.Rebuild then ctx.Rebuild() end
        return true
    end
    print("[SHOW] 报名失败 " .. tostring(event and event.name))
    return false
end

function M2Pages.OpenShowBooking(ctx, event)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    Shared.ResetBookShowWizard()
    ui.bookShowProgramId = event.id
    ctx.OpenModal({
        key = "show_booking",
        title = event.name,
        subtitle = CategoryLabel(event.category) .. " · " .. OpenDaysText(EventWeekdays(event)),
        modalSize = "fullscreen",
        body = function()
            local view = EventView(sim, event)
            local bookings = sim.GetProgramBookings and sim:GetProgramBookings(event.id) or {}
            local booked = #bookings > 0
            local isActivityBooking = booked and bookings[1].activityShowId ~= nil
            local bookingLines = {}
            for _, b in ipairs(bookings) do
                local who = b.memberName or ((b.groupName ~= "" and b.groupName) or "组合")
                local statusText = b.status == "live" and "进行中" or "已报名"
                table.insert(bookingLines, string.format("%s：周%s %s · %s · %s",
                    statusText,
                    WEEK_LABEL[b.weekday] or "?",
                    b.slotLabel or "场次",
                    who,
                    Time.FormatHm(b.startAt or 0)))
            end
            local bodyMinHeight = math.max(320, math.floor(((UI.GetHeight and UI.GetHeight()) or 800) * 0.58))
            local kids = {
                EventArt {
                    artId = event.art or event.category,
                    width = "100%",
                    height = 132,
                    cornerRadius = 12,
                },
                UI.Label {
                    id = "show_book_countdown",
                    text = NextOpenText(view),
                    fontSize = 16, fontWeight = "bold",
                    fontColor = view.isToday and COLORS.primaryPressed or COLORS.hero,
                    whiteSpace = "normal",
                },
                UI.Label {
                    text = (view.isToday and view.today and view.today.nextSlot)
                        and "报名窗口：本场开演前开放，到点自动出结果。"
                        or "报名仅限开放日当天开演前，请留意节目时间表。",
                    fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                },
                CompanyFanRequirementPanel(ctx, event),
                UI.Panel {
                    flexDirection = "row",
                    gap = 8,
                    children = {
                        UI.Panel {
                            flexGrow = 1, padding = 10, gap = 2,
                            backgroundColor = COLORS.disabled,
                            borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                            children = {
                                UI.Label { text = "报名费", fontSize = 10, fontColor = COLORS.caption },
                                UI.Label {
                                    text = FormatNumber(event.fee or 0),
                                    fontSize = 16, fontWeight = "bold", fontColor = COLORS.text,
                                },
                            },
                        },
                        UI.Panel {
                            flexGrow = 1, padding = 10, gap = 2,
                            backgroundColor = COLORS.disabled,
                            borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                            children = {
                                UI.Label { text = "开放日", fontSize = 10, fontColor = COLORS.caption },
                                UI.Label {
                                    text = OpenDaysText(EventWeekdays(event)),
                                    fontSize = 16, fontWeight = "bold", fontColor = COLORS.text,
                                },
                            },
                        },
                    },
                },
                ScoringPanel(ctx, event),
            }

            -- 综艺/电台免选曲目提示（条件插入，避免 nil 子项截断 ipairs 遍历）
            if event.category ~= "music_show" then
                table.insert(kids, UI.Label {
                    text = (event.solo and "支持整团或单人参与 · " or "") .. "综艺/电台报名无需选择曲目。",
                    fontSize = 11, fontColor = COLORS.mintText, whiteSpace = "normal",
                })
            end

            -- 今日场次排名入口（条件插入，避免 nil 子项截断 ipairs 遍历）
            local todayShows = CollectTodayShows(sim, event.id)
            if #todayShows > 0 then
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 4,
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                    onClick = function() M2Pages.OpenTodayRankings(ctx, event) end,
                    children = {
                        UI.Panel { gap = 2, flexShrink = 1, children = {
                            UI.Label {
                                text = "今日场次排名",
                                fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                            },
                            UI.Label {
                                text = string.format("今日 %d 场 · 组合排名", #todayShows),
                                fontSize = 10, fontColor = COLORS.caption, maxLines = 1,
                            },
                        }},
                        UI.Label {
                            text = "查看 →",
                            fontSize = 12, fontWeight = "bold", fontColor = COLORS.hero, maxLines = 1,
                        },
                    },
                })
            end

            -- 已报名信息卡
            if #bookings > 0 then
                table.insert(kids, UI.Panel {
                    padding = 10, gap = 4,
                    backgroundColor = COLORS.disabled,
                    borderColor = COLORS.primaryPressed, borderWidth = 1, borderRadius = 12,
                    children = {
                        UI.Label {
                            text = "已报名 · 开演后自动出结果",
                            fontSize = 11, fontWeight = "bold", fontColor = COLORS.mintText, whiteSpace = "normal",
                        },
                        UI.Label {
                            text = table.concat(bookingLines, "\n"),
                            fontSize = 11, fontColor = COLORS.text, whiteSpace = "normal",
                        },
                    },
                })
            end

            local liveShow
            for _, booking in ipairs(bookings) do
                if booking.activityShowId then
                    local activityShow
                    for _, candidate in ipairs(sim.state.activityShows or {}) do
                        if candidate.id == booking.activityShowId then
                            activityShow = candidate
                            break
                        end
                    end
                    if activityShow and activityShow.status == "live" then
                        liveShow = { show = activityShow, activity = true }
                        break
                    end
                else
                    local release = booking.releaseId and sim.state.releases[booking.releaseId] or nil
                    if release and release.promo then
                        for _, show in ipairs(release.promo.shows or {}) do
                            if show.id == booking.showId and show.status == "live" then
                                liveShow = { release = release, show = show }
                                break
                            end
                        end
                    end
                    if liveShow then break end
                end
            end
            if liveShow then
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 4,
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.primaryPressed, borderWidth = 1, borderRadius = 12,
                    onClick = function()
                        if M2Pages.OpenShowLive then
                            if liveShow.activity then
                                M2Pages.OpenActivityShowLive(ctx, liveShow.show.id)
                            else
                                M2Pages.OpenShowLive(ctx, liveShow.release.id, liveShow.show.id)
                            end
                        end
                    end,
                    children = {
                        UI.Panel { gap = 2, flexShrink = 1, children = {
                            UI.Label {
                                text = "活动进行中",
                                fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                            },
                            UI.Label {
                                text = "查看成员表现与活动事件",
                                fontSize = 10, fontColor = COLORS.caption, maxLines = 1,
                            },
                        }},
                        UI.Label {
                            text = "查看 →",
                            fontSize = 12, fontWeight = "bold", fontColor = COLORS.hero, maxLines = 1,
                        },
                    },
                })
            end

            -- 调试结算按钮
            if booked and ctx.CanRunCommand and ctx.CanRunCommand("DebugSettleShow") then
                table.insert(kids, UI.Panel {
                    padding = 10, gap = 6,
                    backgroundColor = { 40, 40, 40, 255 },
                    borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                    children = {
                        UI.Label { text = "DEBUG · 仅本地可用", fontSize = 10, fontColor = COLORS.primary },
                        UI.Button {
                            text = "立即结算本舞台（跳过等待）",
                            variant = "secondary", height = 36, fontSize = 11, borderWidth = 0,
                            onClick = function()
                                local target = bookings[1]
                                local ok = ctx.RunCommand("DebugSettleShow", { programId = event.id })
                                if ok and target and target.releaseId and target.showId then
                                    M2Pages.OpenShowResult(ctx, target.releaseId, target.showId)
                                end
                            end,
                        },
                    },
                })
            end

            return EnableDragScroll(UI.ScrollView {
                minHeight = bodyMinHeight,
                flexGrow = 1,
                flexBasis = 0,
                flexShrink = 1,
                scrollY = true,
                scrollX = false,
                showScrollbar = false,
                bounces = false,
                gap = 10,
                children = kids,
            })
        end,
        footer = function(close)
            local view = EventView(sim, event)
            local bookings = sim.GetProgramBookings and sim:GetProgramBookings(event.id) or {}
            local booked = #bookings > 0
            local fanRequirement = CompanyFanRequirement(sim, event)
            local activityShow = view.activityShow
            local canBook = not booked and fanRequirement.met
                and activityShow and activityShow.status == "open"
            local buttonText = booked and "已报名 · 待开演"
                or (not fanRequirement.met and "公司粉丝未达门槛")
                or (canBook and "报名" or "开放场次后可报名")
            return UI_Footer(ctx, {
                { text = "关闭", variant = "secondary", onClick = function()
                    Shared.ResetBookShowWizard()
                    close()
                end },
                {
                    text = buttonText,
                    variant = "primary",
                    disabled = not canBook,
                    onClick = function()
                        if booked then
                            ctx.SetNotice("该节目已报名，开演后自动出结果")
                            return
                        end
                        if not fanRequirement.met then
                            ctx.SetNotice(string.format("公司粉丝不足：当前 %d / 目标 %d",
                                fanRequirement.current, fanRequirement.required))
                            return
                        end
                        if not activityShow or activityShow.status ~= "open" then
                            ctx.SetNotice("当前没有开放的节目场次")
                            return
                        end
                        event.activityShowId = activityShow.id
                        M2Pages.OpenShowBookingSelect(ctx, event)
                    end,
                },
            })
        end,
    })
end

--- 单场舞台结算报告：名次 / 分数 / 成员表现 / 实时榜单
---@param opts? table compact=true 时隐藏实时榜单入口和底部按钮（用于回归档案等只读入口）
function M2Pages.OpenShowResult(ctx, releaseId, showId, opts)
    opts = opts or {}
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local release = releaseId and sim.state.releases[releaseId] or nil
    local show
    if release and release.promo then
        for _, item in ipairs(release.promo.shows or {}) do
            if item.id == showId then show = item break end
        end
    end
    if not show or not show.result then
        ctx.SetNotice("没有找到这场舞台的结算结果")
        return
    end
    local r = show.result
    local score = r.score or 0
    local rank = r.rank or 0
    local total = r.total or 0
    local one = r.numberOne == true
    local song = release and (sim.state.songs[show.bookedSongId] or sim.state.songs[release.titleSongId]) or nil
    local group = (show.bookedGroupId and sim.state.groups[show.bookedGroupId])
        or (release and sim.state.groups[release.groupId])

    local function StatCard(label, value, tint)
        return UI.Panel {
            flexGrow = 1, flexBasis = 0,
            padding = { 8, 6 }, gap = 2,
            alignItems = "center",
            backgroundColor = COLORS.disabled,
            borderRadius = 12,
            children = {
                UI.Label { text = value, fontSize = 14, fontWeight = "bold", fontColor = tint or COLORS.text, maxLines = 1 },
                UI.Label { text = label, fontSize = 10, fontColor = COLORS.caption, maxLines = 1 },
            },
        }
    end
    local function StatRow(cards)
        local row = {}
        for _, c in ipairs(cards) do table.insert(row, c) end
        return UI.Panel { flexDirection = "row", gap = 6, children = row }
    end

    ctx.OpenModal({
        key = "show_result",
        title = show.name or "舞台",
        subtitle = "结算报告 · " .. Time.FormatClock(show.startAt or 0),
        modalSize = "fullscreen",
        body = function()
            local kids = {
                EventArt {
                    artId = (show.category == "variety" and "variety")
                        or (show.category == "radio" and "radio")
                        or "stage",
                    width = "100%",
                    height = 120,
                    cornerRadius = 12,
                },
                -- 名次横幅
                UI.Panel {
                    padding = 12, gap = 4,
                    alignItems = "center",
                    backgroundColor = one and (COLORS.primaryPressed or COLORS.primary) or COLORS.hero,
                    borderRadius = 14,
                    children = {
                        UI.Label {
                            text = one and "🏆 一位！" or string.format("第 %d 名 · 得分 %d", rank, score),
                            fontSize = 20, fontWeight = "bold", fontColor = COLORS.white, whiteSpace = "normal",
                        },
                        UI.Label {
                            text = string.format("%s · 参赛 %d 组", group and group.name or "我方组合", total),
                            fontSize = 11, fontColor = COLORS.heroSub, whiteSpace = "normal",
                        },
                    },
                },
                StatRow({
                    StatCard("涨粉", FormatNumber(r.stageFans or 0)),
                    StatCard("报名费", FormatNumber(show.feePaid or show.fee or 0)),
                    StatCard("榜单", tostring(rank) .. "/" .. tostring(total)),
                }),
                (function()
                    local summary = r.eventSummary
                    if type(summary) ~= "table" or type(summary.events) ~= "table" or #summary.events == 0 then
                        return UI.Panel { height = 0 }
                    end
                    local eventKids = {
                        UI.Label { text = "舞台事件回顾", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
                    }
                    for _, event in ipairs(summary.events) do
                        local positive = event.category ~= "negative"
                        table.insert(eventKids, UI.Panel {
                            padding = 10, gap = 4,
                            backgroundColor = COLORS.surface,
                            borderColor = positive and COLORS.line or COLORS.coral,
                            borderWidth = 1, borderRadius = 12,
                            children = {
                                UI.Panel {
                                    flexDirection = "row",
                                    justifyContent = "space-between",
                                    children = {
                                        UI.Label {
                                            text = "第 " .. tostring(event.minute or 0) .. " 分钟",
                                            fontSize = 10, fontWeight = "bold", fontColor = COLORS.caption,
                                        },
                                        UI.Label {
                                            text = string.format("完成度 %+d", event.completionDelta or 0),
                                            fontSize = 10, fontWeight = "bold",
                                            fontColor = positive and COLORS.mintText or COLORS.coral,
                                        },
                                    },
                                },
                                UI.Label {
                                    text = event.text or "",
                                    fontSize = 11, fontColor = COLORS.text, whiteSpace = "normal",
                                },
                            },
                        })
                    end
                    return UI.Panel { gap = 6, children = eventKids }
                end)(),
                -- 评分构成：按节目权重展示各分项得分（音源/现场/投票/SNS 热度）
                (function()
                    local scoring
                    if show.programId and Catalogs.Program then
                        local program = Catalogs.Program(show.programId)
                        if program then scoring = Catalogs.ProgramScoring(program) end
                    end
                    scoring = scoring or Catalogs.ProgramScoring(show)
                    local cards = {}
                    for _, axis in ipairs(scoring) do
                        local value = r.axisScores and r.axisScores[axis.id]
                        if value ~= nil then
                            table.insert(cards, StatCard(
                                string.format("%s · %d%%", axis.label, axis.weight or 0),
                                tostring(value)))
                        end
                    end
                    if #cards == 0 then return nil end
                    -- 每行 3 个，最多 5 个分项排两行
                    local rowKids = {}
                    for i = 1, #cards, 3 do
                        local row = {}
                        for j = i, math.min(i + 2, #cards) do table.insert(row, cards[j]) end
                        table.insert(rowKids, StatRow(row))
                    end
                    return UI.Panel { gap = 6, children = rowKids }
                end)(),
            }

            if song and (show.category == "music_show") then
                table.insert(kids, UI.Label {
                    text = string.format("回归曲《%s》%s", song.title or "", (song.grade and (" · 评级 " .. song.grade)) or ""),
                    fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                })
            end

            -- 成员表现：网格卡片，按评级排序（S>A>B>C>D>F，同级按完成度降序）
            if type(r.members) == "table" and #r.members > 0 then
                table.insert(kids, UI.Label { text = "成员表现", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
                table.sort(r.members, function(a, b)
                    local ga = GRADE_ORDER[Schema.StatGrade(a.completion)] or 9
                    local gb = GRADE_ORDER[Schema.StatGrade(b.completion)] or 9
                    if ga ~= gb then return ga < gb end
                    return (a.completion or 0) > (b.completion or 0)
                end)
                local memberCards = {}
                for _, m in ipairs(r.members) do
                    local idol = sim and sim.state.idols[m.idolId]
                    local iid = idol and idol.id
                    local grade = Schema.StatGrade(m.completion)
                    local appearance = idol and IdolWidgets.EnsureAppearance(idol)
                    table.insert(memberCards, UI.Panel {
                        position = "relative",
                        flexGrow = 1,
                        flexBasis = 0,
                        minHeight = 148,
                        padding = { 4, 4, 8, 4 },
                        gap = 2,
                        alignItems = "center",
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                        onClick = iid and function() M2Pages.OpenIdolProfile(ctx, iid) end or nil,
                        children = {
                            UI.Panel {
                                width = "100%",
                                height = 82,
                                alignItems = "center",
                                justifyContent = "flex-start",
                                children = { (ctx.CharacterFigure and appearance) and ctx.CharacterFigure {
                                    appearance = appearance,
                                    width = 60, height = 80,
                                    actionId = "idle",
                                    pointerEvents = "none",
                                } or UI.Label {
                                    text = "?",
                                    fontSize = 12, fontColor = COLORS.caption,
                                } },
                            },
                            UI.Label {
                                text = m.name or "成员",
                                fontSize = 12, fontWeight = "bold", fontColor = COLORS.text,
                                textAlign = "center", maxLines = 1,
                            },
                            UI.Label {
                                text = string.format("完成度 %d%%", m.completion or 0),
                                fontSize = 10, fontColor = COLORS.caption,
                                textAlign = "center", maxLines = 1,
                            },
                            UI.Label {
                                text = "涨粉 " .. FormatNumber(m.fanGain or 0),
                                fontSize = 10, fontWeight = "bold", fontColor = COLORS.mintText,
                                textAlign = "center", maxLines = 1,
                            },
                            -- 右上角评级徽章
                            UI.Panel {
                                position = "absolute",
                                top = -5, right = -3,
                                width = 24, height = 24,
                                justifyContent = "center", alignItems = "center",
                                borderRadius = 12,
                                backgroundColor = GRADE_COLORS[grade] or COLORS.primary,
                                children = {
                                    UI.Label {
                                        text = grade,
                                        fontSize = 13, fontWeight = "bold", fontColor = COLORS.white,
                                        textAlign = "center",
                                    },
                                },
                            },
                        },
                    })
                end
                table.insert(kids, IdolWidgets.IdolCardGrid(ctx, memberCards, 3))
            end

            -- 实时榜单入口（compact 只读模式隐藏）
            if not opts.compact and type(r.ranking) == "table" and #r.ranking > 0 then
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 4,
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                    onClick = function() M2Pages.OpenShowRanking(ctx, show, release) end,
                    children = {
                        UI.Panel { gap = 2, flexShrink = 1, children = {
                            UI.Label {
                                text = "实时榜单",
                                fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                            },
                            UI.Label {
                                text = string.format("我方组合第 %d/%d 名", rank, total),
                                fontSize = 10, fontColor = COLORS.caption, maxLines = 1,
                            },
                        }},
                        UI.Label {
                            text = "查看 →",
                            fontSize = 12, fontWeight = "bold", fontColor = COLORS.hero, maxLines = 1,
                        },
                    },
                })
            end

            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
        end,
        footer = (not opts.compact) and function(close)
            return UI_Footer(ctx, {
                { text = "关闭", variant = "secondary", onClick = function()
                    Shared.ResetBookShowWizard()
                    close()
                end },
                { text = "返回活动页", variant = "primary", onClick = function()
                    Shared.ResetBookShowWizard()
                    close()
                end },
            })
        end or nil,
    })
end

--- 单场舞台实时榜单弹窗（组合排名）
function M2Pages.OpenShowRanking(ctx, show, release)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    if not show or not show.result or not show.result.ranking then
        ctx.SetNotice("这场舞台还没有榜单数据")
        return
    end
    local r = show.result
    local group = (show.bookedGroupId and sim.state.groups[show.bookedGroupId])
        or (release and sim.state.groups[release.groupId])
    local myName = group and group.name or "我方组合"
    ctx.OpenModal({
        key = "show_ranking",
        title = show.name or "舞台",
        subtitle = "实时榜单 · 组合排名",
        modalSize = "fullscreen",
        body = function()
            local kids = {}
            local one = r.numberOne == true
            table.insert(kids, UI.Panel {
                padding = 12, gap = 4,
                alignItems = "center",
                backgroundColor = one and (COLORS.primaryPressed or COLORS.primary) or COLORS.hero,
                borderRadius = 14,
                children = {
                    UI.Label {
                        text = one and "🏆 一位！" or string.format("第 %d 名 · 得分 %d", r.rank or 0, r.score or 0),
                        fontSize = 18, fontWeight = "bold", fontColor = COLORS.white, whiteSpace = "normal",
                    },
                    UI.Label {
                        text = string.format("参赛 %d 组", r.total or 0),
                        fontSize = 10, fontColor = COLORS.heroSub, whiteSpace = "normal",
                    },
                },
            })
            for _, entry in ipairs(r.ranking) do
                local isMe = entry.me == true
                table.insert(kids, UI.Panel {
                    padding = 10, gap = 2,
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    backgroundColor = isMe and (COLORS.chipSelected or COLORS.primary) or COLORS.surface,
                    borderColor = isMe and COLORS.primaryPressed or COLORS.line,
                    borderWidth = 1, borderRadius = 12,
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 10,
                            flexShrink = 1,
                            children = {
                                UI.Label {
                                    text = "#" .. tostring(entry.rank or 0),
                                    fontSize = 14, fontWeight = "bold",
                                    fontColor = (entry.rank == 1 and not isMe) and (COLORS.primaryPressed or COLORS.primary) or COLORS.hero,
                                    maxLines = 1,
                                },
                                UI.Panel { gap = 1, flexShrink = 1, children = {
                                    UI.Label {
                                        text = isMe and myName or (entry.company or entry.name or "对手组合"),
                                        fontSize = 12, fontWeight = "bold",
                                        fontColor = isMe and COLORS.white or COLORS.text, maxLines = 1,
                                    },
                                    UI.Label {
                                        text = (not isMe and entry.name and entry.name ~= entry.company)
                                            and entry.name or (isMe and "我方" or ""),
                                        fontSize = 9,
                                        fontColor = isMe and COLORS.white or COLORS.caption, maxLines = 1,
                                    },
                                }},
                            },
                        },
                        UI.Label {
                            text = tostring(entry.score or 0),
                            fontSize = 14, fontWeight = "bold",
                            fontColor = isMe and COLORS.white or COLORS.hero, maxLines = 1,
                        },
                    },
                })
            end
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "关闭", variant = "secondary", onClick = close },
                { text = "查看成员表现", variant = "primary", onClick = function()
                    close()
                    if M2Pages.OpenShowResult then
                        M2Pages.OpenShowResult(ctx, release and release.id, show.id)
                    end
                end },
            })
        end,
    })
end

-- 今日场次固定页签：上午 / 下午 / 晚间
local SLOT_TABS = {
    { id = "am", label = "上午场" },
    { id = "pm", label = "下午场" },
    { id = "night", label = "晚间场" },
}

--- 按时段从今日场次中取对应场次（无 slotId 时按开演小时兜底）
local function FindSlotShow(todayShows, slotId)
    for _, item in ipairs(todayShows or {}) do
        local show = item.show
        if show.slotId == slotId then return item end
        if not show.slotId or show.slotId == "" then
            local hour = Time.HourOfDay(show.startAt or 0)
            local ok = (slotId == "am" and hour < 13)
                or (slotId == "pm" and hour >= 13 and hour < 17)
                or (slotId == "night" and hour >= 17)
            if ok then return item end
        end
    end
    return nil
end

--- NPC 组合的稳定占位形象（无真实成员，按名字哈希生成，多次查看一致）
local function NpcAvatarAppearance(entry)
    return IdolWidgets.EnsureAppearance({
        id = "npc_" .. tostring(entry.company or entry.name or "npc"),
        name = entry.name or entry.company or "对手组合",
        gender = "F",
    })
end

--- 榜单行：#名次 + C 位头像 + 组合名；我方行与其它行同底色，仅加主题色描边/左条作选中标记
local function RankRow(ctx, entry, isMe, groupName, data, avatarAppearance)
    local UI, COLORS = ctx.UI, ctx.COLORS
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
    table.insert(leftKids, UI.Label {
        text = isMe and (groupName ~= "" and groupName or "我方组合")
            or (entry.company or entry.name or "对手组合"),
        fontSize = 14, fontWeight = isMe and "bold" or "normal",
        fontColor = isMe and COLORS.primaryPressed or COLORS.text, maxLines = 1,
        flexShrink = 1,
    })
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
                text = (isMe and not data.settled) and "待开演"
                    or (data.settled and tostring(entry.score or 0)) or "—",
                fontSize = 14, fontWeight = "bold",
                fontColor = isMe and COLORS.primaryPressed or COLORS.caption, maxLines = 1,
            },
        },
    }
end

--- 当前页签上下文：选中时段 / 场次 / 榜单数据 / 我方组合名 / 我方组合
local function TodaySlotContext(sim, event)
    local selectedSlot = ui.showRankSlot
    if selectedSlot ~= "am" and selectedSlot ~= "pm" and selectedSlot ~= "night" then
        selectedSlot = "am"
    end
    local item = FindSlotShow(CollectTodayShows(sim, event.id), selectedSlot)
    local group = item and item.show.bookedGroupId and sim.state.groups[item.show.bookedGroupId] or nil
    local groupName = group and group.name or ""
    -- 单人参与：榜单上以成员名标注我方
    if item and item.show.bookedMemberId then
        local idol = sim.state.idols[item.show.bookedMemberId]
        if idol then
            groupName = string.format("%s · %s", idol.name, groupName)
        end
    end
    local data = item and BuildRankingPreview(sim, item, groupName) or nil
    return selectedSlot, item, data, groupName, group
end

--- 今日场次排名弹窗：独立样式，固定三场页签 + 榜单；底部固定我方排名（无按钮）
function M2Pages.OpenTodayRankings(ctx, event)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    if not ui.showRankSlot then ui.showRankSlot = "am" end
    ctx.OpenModal({
        key = "today_rankings",
        title = event.name,
        modalSize = "fullscreen",
        body = function()
            -- 列表可视高度（屏高 49%，下方留出固定我方行空间）
            local listHeight = math.max(346, math.floor(((UI.GetHeight and UI.GetHeight()) or 800) * 0.49))
            local selectedSlot, item, data, groupName, group = TodaySlotContext(sim, event)
            local kids = {
                SegmentedTabs(UI, COLORS, SLOT_TABS, selectedSlot, function(sid)
                    ui.showRankSlot = sid
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end),
            }
            -- 我方固定行（不随列表滚动，始终贴在弹窗底部）
            local mineRow = nil
            if not item then
                table.insert(kids, UI.Label {
                    text = "本时段无场次",
                    fontSize = 11, fontColor = COLORS.caption,
                })
            elseif data.unbooked then
                table.insert(kids, UI.Label {
                    text = "未报名本场",
                    fontSize = 11, fontColor = COLORS.caption,
                })
            else
                -- 竞争组合按名次完整展示（可滚动），我方行从列表中抽出
                local mineEntry
                local myAvatarAppearance = nil
                if group then
                    local centerIdol = IdolWidgets.GroupCenterIdol(sim, group)
                    if centerIdol then
                        myAvatarAppearance = IdolWidgets.EnsureAppearance(centerIdol)
                    end
                end
                for _, entry in ipairs(data.board) do
                    if entry.me == true then
                        mineEntry = entry
                    else
                        table.insert(kids, RankRow(ctx, entry, false, groupName, data, NpcAvatarAppearance(entry)))
                    end
                end
                if mineEntry then
                    mineRow = RankRow(ctx, mineEntry, true, groupName, data, myAvatarAppearance)
                end
            end
            local listArea = EnableDragScroll(UI.ScrollView {
                height = listHeight,
                scrollY = true,
                scrollX = false,
                showScrollbar = false,
                bounces = false,
                gap = 10,
                children = kids,
            })
            if mineRow then
                return UI.Panel {
                    gap = 8,
                    children = { listArea, mineRow },
                }
            end
            return listArea
        end,
        -- 无底部按钮/横幅，右上角叉号关闭；我方信息体现在列表底部选中行
    })
end

local function OpenEventDetail(ctx, event)
    M2Pages.OpenShowBooking(ctx, event)
end

--- 报名二级弹窗 body：选择组合 →（打歌）回归专辑 + 上场曲目 /（综艺）可选单人参与
local function BuildShowBookingSelectBody(ctx, event)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local kids = {}
    local needsSong = Catalogs.ProgramNeedsSong(event)

    table.insert(kids, UI.Label {
        text = "选择报名组合",
        fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
    })
    local groups = sim:GetGroups()
    if #groups == 0 then
        table.insert(kids, UI.Label {
            text = "还没有组合，先去组合页建团。",
            fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
        })
    end
    for _, group in ipairs(groups) do
        local gid = group.id
        local eligible
        if needsSong then
            eligible = select(1, EligibleGroupReason(sim, group))
        else
            eligible = select(1, VarietyGroupEligible(sim, group))
        end
        table.insert(kids, IdolWidgets.GroupCard(ctx, {
            group = group,
            sim = sim,
            selected = ui.bookShowGroupId == gid,
            onClick = function()
                ui.bookShowGroupId = gid
                ui.bookShowAlbumId = nil
                ui.bookShowSongId = nil
                ui.bookShowScope = nil
                ui.bookShowMemberId = nil
                if needsSong then
                    local ok, album = EligibleGroupReason(sim, group)
                    if ok and album then
                        ui.bookShowAlbumId = album.id
                        ui.bookShowSongId = album.titleSongId
                    end
                end
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
        }))
        if ui.bookShowGroupId == gid and not eligible then
            table.insert(kids, UI.Label {
                text = needsSong
                    and (select(3, EligibleGroupReason(sim, group)) or "该组合当前不能报名")
                    or (select(3, VarietyGroupEligible(sim, group)) or "该组合当前不在回归期"),
                fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
            })
        end
    end

    local selectedGroup = ui.bookShowGroupId and sim.state.groups[ui.bookShowGroupId] or nil
    if not selectedGroup then
        return kids
    end

    if needsSong then
        local selectedAlbum = ui.bookShowAlbumId and sim.state.albums and sim.state.albums[ui.bookShowAlbumId] or nil
        local eligible, album, reason = EligibleGroupReason(sim, selectedGroup)
        if eligible and selectedAlbum then
            table.insert(kids, UI.Label {
                text = "选择上场曲目",
                fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
            })
            table.insert(kids, UI.Label {
                text = string.format("回归专辑《%s》", selectedAlbum.title or album.title or ""),
                fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
            })
            for _, track in ipairs(AlbumTracks(sim, selectedAlbum)) do
                local selected = ui.bookShowSongId == track.id
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 4,
                    backgroundColor = selected and (COLORS.chipSelected or { 255, 150, 172, 255 }) or COLORS.surface,
                    borderColor = selected and (COLORS.primaryPressed or COLORS.primary) or COLORS.line,
                    borderWidth = selected and 2 or 1,
                    borderRadius = 14,
                    onClick = function()
                        ui.bookShowSongId = track.id
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            justifyContent = "space-between",
                            children = {
                                UI.Label {
                                    text = track.title,
                                    fontSize = 14, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                                },
                                Chip(UI, COLORS, track.kind == "title" and "主打" or "收录", selected),
                            },
                        },
                        UI.Label {
                            text = string.format("%s · 质量 %.0f", track.grade or "?", track.quality or 0),
                            fontSize = 11, fontColor = COLORS.caption,
                        },
                    },
                })
            end
        elseif reason then
            table.insert(kids, UI.Label {
                text = reason,
                fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
            })
        end
        return kids
    end

    -- 综艺/电台：无需选择曲目
    table.insert(kids, UI.Label {
        text = "参与形式",
        fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
    })
    if event.solo then
        table.insert(kids, UI.Panel {
            flexDirection = "row", gap = 6,
            children = {
                UI.Button {
                    text = "整团",
                    variant = (ui.bookShowScope or "group") == "group" and "primary" or "secondary",
                    height = 36, fontSize = 11, flexGrow = 1,
                    onClick = function()
                        ui.bookShowScope = "group"
                        ui.bookShowMemberId = nil
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                },
                UI.Button {
                    text = "单人",
                    variant = ui.bookShowScope == "member" and "primary" or "secondary",
                    height = 36, fontSize = 11, flexGrow = 1,
                    onClick = function()
                        ui.bookShowScope = "member"
                        if not ui.bookShowMemberId then
                            ui.bookShowMemberId = (selectedGroup.memberIds or {})[1]
                        end
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                },
            },
        })
    else
        table.insert(kids, UI.Label {
            text = "整团参加（该节目不支持单人）",
            fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
        })
    end

    if ui.bookShowScope == "member" then
        table.insert(kids, UI.Label { text = "选择参加成员", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
        for _, idolId in ipairs(selectedGroup.memberIds or {}) do
            local idol = sim.state.idols[idolId]
            if idol then
                local selected = ui.bookShowMemberId == idolId
                local iid = idolId
                table.insert(kids, UI.Button {
                    text = idol.name .. (selected and " · 已选" or ""),
                    variant = selected and "primary" or "secondary",
                    height = 36, fontSize = 11,
                    onClick = function()
                        ui.bookShowMemberId = iid
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                })
            end
        end
    end
    return kids
end

--- 报名二级弹窗：点击节目详情页的「报名」后弹出，选择报名组合/专辑/曲目
function M2Pages.OpenShowBookingSelect(ctx, event)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    Shared.ResetBookShowWizard()
    ui.bookShowProgramId = event.id
    ctx.OpenModal({
        key = "show_booking_select",
        title = event.name,
        subtitle = "选择报名组合",
        modalSize = "fullscreen",
        body = function()
            local bodyMinHeight = math.max(320, math.floor(((UI.GetHeight and UI.GetHeight()) or 800) * 0.58))
            return EnableDragScroll(UI.ScrollView {
                minHeight = bodyMinHeight,
                flexGrow = 1,
                flexBasis = 0,
                flexShrink = 1,
                scrollY = true,
                scrollX = false,
                showScrollbar = false,
                bounces = false,
                gap = 10,
                children = BuildShowBookingSelectBody(ctx, event),
            })
        end,
        footer = function(close)
            local selectedGroup = ui.bookShowGroupId and sim.state.groups[ui.bookShowGroupId] or nil
            local eligible = false
            if selectedGroup then
                if Catalogs.ProgramNeedsSong(event) then
                    local selectedAlbum = ui.bookShowAlbumId and sim.state.albums and sim.state.albums[ui.bookShowAlbumId] or nil
                    eligible = selectedAlbum and ui.bookShowSongId
                        and select(1, AlbumEligibleForShow(sim, selectedGroup, selectedAlbum))
                else
                    eligible = select(1, VarietyGroupEligible(sim, selectedGroup))
                    if eligible and event.solo and ui.bookShowScope == "member" then
                        eligible = ui.bookShowMemberId ~= nil
                    end
                end
            end
            return UI_Footer(ctx, {
                { text = "返回", variant = "secondary", onClick = function()
                    Shared.ResetBookShowWizard()
                    M2Pages.OpenShowBooking(ctx, event)
                end },
                {
                    text = "确认报名",
                    variant = "primary",
                    disabled = not eligible,
                    onClick = function()
                        SubmitBooking(ctx, event, close)
                    end,
                },
            })
        end,
    })
end

local function CardCountdownText(view)
    if not view then return "暂无下场" end
    if view.isToday and view.today and view.today.nextSlot then
        return string.format("今日可报 · %s后开演", CountdownText(view.remain))
    end
    if view.isToday and view.today and view.today.current then
        return (view.today.current.slotLabel or "本场") .. "已开演"
    end
    if view.isToday then
        return "今日场次已结束"
    end
    if view.nextOcc then
        return string.format("%s后开演 · 当日可报", CountdownText(view.remain))
    end
    return "下周开放"
end

local function BuildEventCard(ctx, packed)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local sim = ctx.simulation
    local event, view = packed.event, packed.view
    local bookings = sim.GetProgramBookings and sim:GetProgramBookings(event.id) or {}
    local booked = #bookings > 0
    local fanRequirement = CompanyFanRequirement(sim, event)
    local dayText = OpenDaysText(EventWeekdays(event))
    if dayText == "" then dayText = "开放日未配置" end
    local cardKids = {
        EventArt {
            artId = event.art or event.category,
            width = "100%",
            height = 132,
            cornerRadius = 12,
        },
    }
    local headerKids = {
        UI.Label {
            text = event.name,
            fontSize = 20,
            fontWeight = "bold",
            fontColor = COLORS.text,
            maxLines = 1,
            flexShrink = 1,
        },
    }
    if booked then table.insert(headerKids, Chip(UI, COLORS, "已报名", true)) end
    table.insert(headerKids, EligibilityChip(UI, COLORS, fanRequirement))
    table.insert(cardKids, UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "space-between",
        gap = 8,
        children = headerKids,
    })
    -- 综艺/电台差异化标记（条件插入，避免 nil 子项截断 ipairs 遍历）
    if event.solo or event.category ~= "music_show" then
        table.insert(cardKids, UI.Panel {
            flexDirection = "row",
            gap = 6,
            children = {
                event.solo and Chip(UI, COLORS, "可单人", false) or nil,
                event.category ~= "music_show" and Chip(UI, COLORS, "免选曲目", false) or nil,
            },
        })
    end
    table.insert(cardKids, UI.Panel {
        gap = 3,
        children = {
            UI.Label {
                text = "开放日",
                fontSize = 10,
                fontColor = COLORS.caption,
                maxLines = 1,
            },
            UI.Label {
                text = dayText .. (dayText == "开放日未配置" and "" or "开放"),
                fontSize = 14,
                fontWeight = "bold",
                fontColor = COLORS.text,
                maxLines = 1,
            },
        },
    })
    table.insert(cardKids, UI.Label {
        id = "rank_cd_" .. event.id,
        text = CardCountdownText(view),
        fontSize = 13,
        fontWeight = "bold",
        fontColor = view and view.isToday and COLORS.primaryPressed or COLORS.hero,
        maxLines = 1,
    })
    return UI.Panel {
        padding = 8,
        gap = 8,
        backgroundColor = COLORS.white,
        borderColor = booked and COLORS.primary or COLORS.line,
        borderWidth = booked and 2 or 1,
        borderRadius = 16,
        boxShadow = ctx.PANEL_SHADOW,
        onClick = function() OpenEventDetail(ctx, event) end,
        children = cardKids,
    }
end

--- 日常活动允许的时期文案：{"prep","promo"} → 筹备/回归期
local function ActivityPhaseText(def)
    local labels = {}
    for _, phase in ipairs(def.phases or {}) do
        if phase == "prep" then table.insert(labels, "筹备期")
        elseif phase == "promo" then table.insert(labels, "回归期") end
    end
    if #labels == 0 then return "" end
    return table.concat(labels, " / ")
end

local function BuildDailyActivityCard(ctx, def)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local requirement = CompanyFanRequirement(ctx.simulation, def)
    local scopeLabel = def.scope == "group" and "整团"
        or (def.scope == "member" and "个人")
        or "整团·个人"
    return UI.Panel {
        padding = 8,
        gap = 8,
        backgroundColor = COLORS.white,
        borderColor = COLORS.line, borderWidth = 1,
        borderRadius = 16,
        boxShadow = ctx.PANEL_SHADOW,
        onClick = function() M2Pages.OpenDailyBooking(ctx, def.id) end,
        children = {
            EventArt {
                artId = def.id,
                width = "100%",
                height = 132,
                cornerRadius = 12,
            },
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                justifyContent = "space-between",
                gap = 8,
                children = {
                    UI.Label {
                        text = def.label,
                        fontSize = 20,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                        maxLines = 1,
                        flexShrink = 1,
                    },
                    EligibilityChip(UI, COLORS, requirement),
                },
            },
            UI.Panel {
                flexDirection = "row",
                gap = 6,
                children = {
                    Chip(UI, COLORS, scopeLabel, false),
                },
            },
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                justifyContent = "space-between",
                gap = 8,
                children = {
                    UI.Label {
                        text = ActivityPhaseText(def) .. "可安排",
                        fontSize = 12,
                        fontWeight = "bold",
                        fontColor = COLORS.caption,
                        maxLines = 1,
                    },
                    UI.Label {
                        text = (def.fee or 0) > 0 and ("¥" .. FormatNumber(def.fee)) or "免费",
                        fontSize = 13,
                        fontWeight = "bold",
                        fontColor = COLORS.hero,
                        maxLines = 1,
                    },
                },
            },
        },
    }
end

--- 日常活动报名 body：活动信息 → 选择组合 →（个人活动）选成员
local function BuildDailyBookingBody(ctx, def)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local kids = {
        EventArt {
            artId = def.id,
            width = "100%",
            height = 132,
            cornerRadius = 12,
        },
        UI.Panel {
            padding = 10, gap = 2,
            backgroundColor = COLORS.disabled,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
            children = {
                UI.Label {
                    text = string.format("%s · %s · %s · 激情 +%d · 体力 -%d",
                        def.scope == "group" and "整团"
                            or (def.scope == "member" and "个人" or "整团/个人"),
                        Time.FormatHours(def.durationHours or 0),
                        (def.fee or 0) > 0 and ("¥" .. FormatNumber(def.fee)) or "免费",
                        def.heat or 0,
                        def.stamina or 0),
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal",
                },
            },
        },
        CompanyFanRequirementPanel(ctx, def),
        UI.Label { text = "选择安排组合", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
    }
    local groups = sim:GetGroups()
    local fanRequirement = CompanyFanRequirement(sim, def)
    if #groups == 0 then
        table.insert(kids, UI.Label {
            text = "还没有组合，先去组合页建团。",
            fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
        })
        return kids
    end
    for _, group in ipairs(groups) do
        local gid = group.id
        local phase = ActivityService.PhaseOf(sim.state, group)
        local phaseAllowed = Catalogs.ActivityAllowedInPhase(def, phase)
        local allowed = phaseAllowed and fanRequirement.met
        local selected = ui.bookGroupId == gid
        table.insert(kids, UI.Panel {
            padding = 10, gap = 4,
            backgroundColor = selected and (COLORS.chipSelected or COLORS.chip) or COLORS.surface,
            borderColor = selected and COLORS.primaryPressed or COLORS.line,
            borderWidth = selected and 2 or 1,
            borderRadius = 14,
            opacity = allowed and 1 or 0.6,
            onClick = function()
                if not fanRequirement.met then
                    ctx.SetNotice(string.format("公司粉丝不足：当前 %d / 目标 %d",
                        fanRequirement.current, fanRequirement.required))
                    return
                end
                if not phaseAllowed then
                    ctx.SetNotice(group.name .. " 当前" .. ActivityService.PhaseLabel(phase) .. "不可" .. def.label)
                    return
                end
                ui.bookGroupId = gid
                ui.bookActivityScope = def.scope == "both" and "group" or def.scope
                ui.bookActivityIdolIds = {}
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
            children = {
                UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    gap = 8,
                    children = {
                        UI.Label { text = group.name, fontSize = 14, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                        Chip(UI, COLORS, allowed and (ActivityService.PhaseLabel(phase) .. "可安排") or (ActivityService.PhaseLabel(phase) .. "不可安排"), allowed),
                    },
                },
                UI.Label {
                    text = string.format("组合粉 %s · %d 人", FormatNumber(group.groupFans or 0), #(group.memberIds or {})),
                    fontSize = 11, fontColor = COLORS.caption,
                },
            },
        })
    end

    local selectedGroup = ui.bookGroupId and sim.state.groups[ui.bookGroupId] or nil
    if selectedGroup then
        if def.scope == "both" then
            table.insert(kids, UI.Panel {
                flexDirection = "row", gap = 6,
                children = {
                    UI.Button {
                        text = "整团",
                        variant = ui.bookActivityScope == "group" and "primary" or "secondary",
                        height = 34, fontSize = 11, flexGrow = 1,
                        onClick = function()
                            ui.bookActivityScope = "group"
                            ui.bookActivityIdolIds = {}
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    },
                    UI.Button {
                        text = "个人",
                        variant = ui.bookActivityScope == "member" and "primary" or "secondary",
                        height = 34, fontSize = 11, flexGrow = 1,
                        onClick = function()
                            ui.bookActivityScope = "member"
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    },
                },
            })
        end
        if (ui.bookActivityScope or def.scope) == "member" then
            table.insert(kids, UI.Label { text = "选择成员", fontSize = 11, fontWeight = "bold", fontColor = COLORS.text })
            local startAt = sim.state.now
            local endsAt = startAt + (def.durationHours or 4) * Time.HOUR
            for _, idolId in ipairs(selectedGroup.memberIds or {}) do
                local idol = sim.state.idols[idolId]
                if idol then
                    local reason = ActivityService.BusyReason(sim.state, idolId, startAt, endsAt)
                    local isSelected = false
                    for _, iid in ipairs(ui.bookActivityIdolIds or {}) do
                        if iid == idolId then isSelected = true break end
                    end
                    local iid = idolId
                    table.insert(kids, UI.Button {
                        text = idol.name .. (reason and (" · 冲突") or (isSelected and " · 已选" or " · 空闲")),
                        variant = isSelected and "primary" or "secondary",
                        height = 36, fontSize = 11,
                        disabled = reason ~= nil,
                        onClick = function()
                            if reason then return end
                            local nextIds = {}
                            local found = false
                            for _, id in ipairs(ui.bookActivityIdolIds or {}) do
                                if id == iid then found = true else table.insert(nextIds, id) end
                            end
                            if not found then table.insert(nextIds, iid) end
                            ui.bookActivityIdolIds = nextIds
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    })
                end
            end
        end
    end
    return kids
end

--- 日常活动报名弹窗：从活动页「日常活动」页签进入，选组合后立即安排
function M2Pages.OpenDailyBooking(ctx, activityId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local def = Catalogs.Activity(activityId)
    if not def then return end
    ui.bookActivityId = activityId
    ui.bookGroupId = nil
    ui.bookActivityScope = def.scope == "both" and "group" or def.scope
    ui.bookActivityIdolIds = {}
    ctx.OpenModal({
        key = "daily_booking",
        title = def.label,
        subtitle = "选择安排组合",
        modalSize = "fullscreen",
        body = function()
            local bodyMinHeight = math.max(320, math.floor(((UI.GetHeight and UI.GetHeight()) or 800) * 0.58))
            return EnableDragScroll(UI.ScrollView {
                minHeight = bodyMinHeight,
                flexGrow = 1,
                flexBasis = 0,
                flexShrink = 1,
                scrollY = true,
                scrollX = false,
                showScrollbar = false,
                bounces = false,
                gap = 10,
                children = BuildDailyBookingBody(ctx, def),
            })
        end,
        footer = function(close)
            local selectedGroup = ui.bookGroupId and sim.state.groups[ui.bookGroupId] or nil
            local scope = ui.bookActivityScope or def.scope
            local fanRequirement = CompanyFanRequirement(sim, def)
            local canBook = selectedGroup ~= nil and fanRequirement.met
            if canBook and scope == "member" then
                canBook = #(ui.bookActivityIdolIds or {}) > 0
            end
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    text = "现在开始 · " .. ((def.fee or 0) > 0 and ("¥" .. FormatNumber(def.fee)) or "免费"),
                    variant = "primary",
                    disabled = not canBook,
                    onClick = function()
                        if not fanRequirement.met then
                            ctx.SetNotice(string.format("公司粉丝不足：当前 %d / 目标 %d",
                                fanRequirement.current, fanRequirement.required))
                            return
                        end
                        if not selectedGroup then
                            ctx.SetNotice("请先选择组合")
                            return
                        end
                        local ok = ctx.RunCommand("BookActivity", {
                            groupId = ui.bookGroupId,
                            activityId = ui.bookActivityId,
                            scope = scope,
                            idolIds = scope == "member" and ui.bookActivityIdolIds or nil,
                        })
                        if ok then
                            close()
                            if ctx.Rebuild then ctx.Rebuild() end
                        end
                    end,
                },
            })
        end,
    })
end

function M2Pages.BuildRank(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    if ui.rankSeg ~= "stage" and ui.rankSeg ~= "variety" and ui.rankSeg ~= "daily" then
        ui.rankSeg = "stage"
    end

    local tabRow = SegmentedTabs(UI, COLORS, {
        { id = "stage", label = "舞台" },
        { id = "variety", label = "综艺" },
        { id = "daily", label = "日常活动" },
    }, ui.rankSeg, function(sid)
        ui.rankSeg = sid
        if ctx.Rebuild then ctx.Rebuild() end
    end)

    local children = {
        UI.Panel {
            padding = 14, gap = 6,
            backgroundColor = COLORS.hero,
            borderColor = COLORS.line, borderWidth = 1,
            boxShadow = PANEL_SHADOW,
            children = {
                UI.Label { text = "活动", fontSize = 18, fontWeight = "bold", fontColor = COLORS.white },
                UI.Label {
                    text = "舞台需选回归曲目；综艺/电台免选曲目、部分可单人上；日常活动随组合时期开放。",
                    fontSize = 10, fontColor = COLORS.heroSub, whiteSpace = "normal",
                },
            },
        },
        tabRow,
    }

    -- 日常活动页签：预告片 / 杂志 / 社交 / 见面会
    if ui.rankSeg == "daily" then
        local order = { "teaser", "magazine", "social", "fansign" }
        for _, activityId in ipairs(order) do
            local def = Catalogs.Activity(activityId)
            if def then
                table.insert(children, BuildDailyActivityCard(ctx, def))
            end
        end
        return children
    end

    -- 所有舞台按节目表固定顺序依次排列，不再区分「今日」与「其他场次」。
    local allEvents = {}
    for _, event in ipairs(Catalogs.AllPrograms()) do
        if HubTabOf(event) == ui.rankSeg then
            local view = EventView(sim, event)
            table.insert(allEvents, { event = event, view = view })
        end
    end

    if #allEvents == 0 then
        table.insert(children, UI.Panel {
            padding = 16, gap = 6,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 16,
            children = {
                UI.Label { text = "这个栏目暂无舞台", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                UI.Label {
                    text = "固定节目按星期开演。点卡片看评分标准，到当天会出现报名入口。",
                    fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
                },
            },
        })
    end

    for _, packed in ipairs(allEvents) do
        table.insert(children, BuildEventCard(ctx, packed))
    end

    return children
end

function M2Pages.OpenActivityHub(ctx)
    if ctx.SelectPage then
        ctx.SelectPage("rank")
        return
    end
    ctx.OpenModal({
        key = "activity_hub",
        title = "活动",
        body = function()
            return ctx.UI.ScrollView {
                flexGrow = 1, scrollY = true, gap = 10,
                children = M2Pages.BuildRank(ctx),
            }
        end,
        footer = function(close)
            return Shared.UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
        end,
    })
end
end
