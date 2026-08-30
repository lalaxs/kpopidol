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

--- 节目开放日文案：电台/综艺未配置星期即每天开放（与场次调度规则一致）
local function ProgramOpenDaysText(event)
    local weekdays = EventWeekdays(event)
    local text = OpenDaysText(weekdays)
    if text == "" then
        return event.category ~= nil and event.category ~= "music_show" and "每天开放" or ""
    end
    return text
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

local EnableDragScroll = Shared.EnableDragScroll

--- 该节目今日（游戏内自然日）的场次，按开演时间升序
--- now：UI 层统一走 ctx.GetDisplayNow()（显示时钟），与服务端报名判定同相位
local function CollectTodayShows(sim, programId, now)
    now = now or sim.state.now
    local dayKey = Time.DayKey(now)
    local list = {}
    -- 活动页场次（现役报名/结算系统）：报名与结算结果（result.ranking）都落在这里，
    -- 是今日排名与结算报告的数据源，必须先于回归日程采集
    for _, show in ipairs(sim.state.activityShows or {}) do
        if PromotionService.ProgramIdOf(show) == programId
            and Time.DayKey(show.startAt or 0) == dayKey then
            table.insert(list, { show = show, activity = true })
        end
    end
    -- 回归节目日程（旧路径：ShowScheduleModal 直报的 promo 场次）；
    -- 与活动页场次撞同一场次时以活动页场次为准（电台/综艺按日去重，舞台按 30 分钟桶）
    local function slotTaken(promoShow)
        local isVarietyLike = promoShow.category ~= nil and promoShow.category ~= "music_show"
        for _, item in ipairs(list) do
            if item.activity then
                if isVarietyLike then return true end
                if math.floor((item.show.startAt or 0) / 1800) == math.floor((promoShow.startAt or 0) / 1800) then
                    return true
                end
            end
        end
        return false
    end
    for _, release in pairs(sim.state.releases or {}) do
        for _, show in ipairs((release.promo and release.promo.shows) or {}) do
            if PromotionService.ProgramIdOf(show) == programId
                and Time.DayKey(show.startAt or 0) == dayKey
                and not slotTaken(show) then
                table.insert(list, { show = show, release = release })
            end
        end
    end
    table.sort(list, function(a, b) return (a.show.startAt or 0) < (b.show.startAt or 0) end)
    return list
end

--- 组装场次榜单数据：仅已结算场次出真实榜单（SettleShow 写入 result.ranking；旧档缺榜时按保存分兜底重建）。
--- 未报名 / 已报名未开演 / 演出中一律不出榜（预估榜不在此展示），只返回状态提示。
local function BuildRankingPreview(sim, item, myName)
    local show = item.show
    if show.result then
        local board = show.result.ranking
        if type(board) ~= "table" or #board == 0 then
            -- 兼容旧档：已结算但快照里没有 ranking 数据，按保存的当场分还原一份榜单
            board = PromotionService.BuildShowRanking(sim, show, {
                score = show.result.score,
                numberOne = show.result.one == true,
                groupName = myName,
                companyName = sim.state.name,
            }).board
        end
        return {
            board = board,
            settled = true,
        }
    end
    local hint
    if show.status == "live" then
        hint = "演出进行中 · 结算后公布排名"
    elseif show.status == "booked" then
        hint = "已报名本场 · 开演结算后公布排名"
    else
        hint = "未报名本场"
    end
    return {
        board = {},
        settled = false,
        hint = hint,
    }
end

--- 舞台的下次开场时间卡片文案：今日不是开放日直接提示「未到开放日」（与舞台卡倒计时口径一致）；
--- 开放日当天优先显示已报名/进行中场——该场已开演时显示「本场已开场」，
--- 不再回显过去的开演时刻（避免 5:38 还看到「下次开场 5:30」的错位）。
local function NextStartText(view)
    if not view or not view.isToday then return "未到开放日" end
    if not view.nextStartAt then return "暂无场次" end
    -- 焦点场次为已报名/进行中且已过开演时刻：不回显过去时间
    if view.bookedShow and (tonumber(view.remain) or 0) <= 0 then
        return "本场已开场"
    end
    local hm = Time.FormatHm(view.nextStartAt)
    if view.today and view.today.nextSlot then
        return "今日 " .. hm
    end
    if view.nextOcc then
        return "周" .. (WEEK_LABEL[view.nextOcc.weekday] or "?") .. " " .. hm
    end
    return hm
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

--- now：UI 层统一走 ctx.GetDisplayNow()，倒计时/开放日判定与显示时钟同源
local function ProgramView(sim, event, now)
    now = now or sim.state.now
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

--- 组合粉丝门槛快照：卡片/详情层没有组合上下文，取全公司 groupFans 最高的组合判定；
--- 报名向导内另有按所选组合的逐一校验，领域层报名接口为最终权威。
local function BestGroupFanRequirement(sim, def)
    local best, bestFans = nil, -1
    for _, group in pairs(sim.state.groups or {}) do
        local fans = tonumber(group.groupFans) or 0
        if fans > bestFans then bestFans = fans best = group end
    end
    return DomainShared.GroupFanRequirement(best, def)
end

local function EligibilityChip(UI, COLORS, requirement)
    return Chip(UI, COLORS, requirement.met and "可参加" or "不可参加", requirement.met)
end

--- 今天是否为该节目的开放日（按 weekdays 配置；未配置星期的电台/综艺即每天开放），
--- 配置了 weekdays 的节目在非开放日必须返回 false。
local function IsOpenToday(event, now)
    local weekdays = EventWeekdays(event)
    if #weekdays > 0 then
        local wd = Time.Weekday(now)
        for _, weekday in ipairs(weekdays) do
            if weekday == wd then return true end
        end
        return false
    end
    return event.category ~= nil and event.category ~= "music_show"
end

--- 名字右侧的资格标签：
---   综艺/电台每日限次——当日名额已用 → 「X小时X分后可参加」（次日零点重置）；
---   门槛不满足，或舞台不在开放日 → 「不可参加」；
---   其余情况 → 「可参加」。
--- now：UI 层统一走 ctx.GetDisplayNow()——开放日/重置倒计时是报名窗口的预判，
--- 必须与显示时钟同相位，避免「看到还没关窗、点了却被服务端拒绝」的错帧。
local function ProgramEligibilityChip(UI, COLORS, sim, event, fanRequirement, now)
    local isVarietyLike = event.category ~= nil and event.category ~= "music_show"

    -- 综艺/电台：本节目当日名额已用时优先显示重置倒计时（每节目独立计次）
    if isVarietyLike and sim.HasVarietyParticipationToday and sim:HasVarietyParticipationToday(event.id) then
        now = now or sim.state.now
        local remain = math.max(0, Time.DayStart(now) + Time.DAY - now)
        return Chip(UI, COLORS, CountdownText(remain) .. "后可参加", false)
    end

    -- 门槛不满足 / 舞台不在开放日
    if (fanRequirement and not fanRequirement.met) or not IsOpenToday(event, now or sim.state.now) then
        return Chip(UI, COLORS, "不可参加", false)
    end

    return Chip(UI, COLORS, "可参加", true)
end

local function GroupFanRequirementPanel(ctx, def)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local requirement = BestGroupFanRequirement(ctx.simulation, def)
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
                        text = "组合粉丝",
                        fontSize = 11,
                        fontColor = COLORS.caption,
                    },
                    UI.Label {
                        -- 无粉丝门槛（required = 0）时显示「无」，不展示 889 / 0 这类无意义分式
                        text = requirement.required > 0
                            and (FormatNumber(requirement.current) .. " / " .. FormatNumber(requirement.required))
                            or "无",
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

--- now：UI 层统一走 ctx.GetDisplayNow()，倒计时/最近场次判定与显示时钟同源
local function EventView(sim, event, now)
    local view = ProgramView(sim, event, now)
    local activityShows = sim.GetActivitySchedule and sim:GetActivitySchedule() or {}
    local nowSec = now or sim.state.now
    local openShow
    local bookedShow
    local liveShow
    for _, show in ipairs(activityShows) do
        if show.programId == event.id then
            -- open 场只认尚未开演的：开演后、演出窗（0.5h）未结束的场在服务端仍是
            -- open（无人报名不收尾），若不排除会把倒计时压成 0 → 误显示「已开场」。
            -- 取最近的未来场（列表可能未严格按 startAt 升序）。
            if show.status == "open" then
                local startAt = tonumber(show.startAt) or 0
                if startAt > nowSec
                    and (not openShow or startAt < (tonumber(openShow.startAt) or 0)) then
                    openShow = show
                end
            end
            if show.status == "live" and not liveShow then liveShow = show end
            if show.status == "booked" and not bookedShow then bookedShow = show end
        end
    end
    -- open 场保留给报名入口（footer 的可报名判断与 SubmitBooking 取场次 id）；
    -- 「下次开场时间」优先显示已报名/进行中场——打歌一天多场时，玩家关心的
    -- 是自己报的那场几点开，而不是下一个可报名的场。
    view.openShow = openShow
    view.bookedShow = bookedShow
    view.liveShow = liveShow
    view.activityShow = liveShow or bookedShow or openShow
    local focusShow = liveShow or bookedShow or openShow
    if focusShow then
        view.nextStartAt = focusShow.startAt
        if focusShow == liveShow then
            -- 已报名场次演出中：倒计时切「演出中」口径，剩余 = liveEndsAt - now
            view.liveNow = true
            view.remain = math.max(0, (tonumber(focusShow.liveEndsAt) or 0) - nowSec)
        else
            view.remain = math.max(0, (tonumber(focusShow.startAt) or 0) - nowSec)
        end
    end
    return view
end

local function SubmitBooking(ctx, event, close)
    local sim = ctx.simulation
    local groupId = ui.bookShowGroupId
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
    local payload = {
        activityShowId = event.activityShowId,
        groupId = groupId,
        memberIds = memberIds,
        -- 上场曲目：digital 音源轴 / 表演检定 / 结算作品上下文的依据（wizard 选曲步骤）
        songId = ui.bookShowSongId,
    }
    if not payload.songId then
        ctx.SetNotice("请先选择上场曲目")
        return false
    end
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
    local groupName = (group and group.name) or "组合"
    -- 在线模式提交成功仅代表已受理；服务端先推权威快照再回命令响应，
    -- 回调触发时本地状态已含报名结果，此时再飘字并回到详情弹窗（红底已报名横幅）。
    local submitted = Shared.SubmitCommand(ctx, "BookShow", payload, function(success)
        if not success then return end -- 失败提示由会话层统一飘字
        Shared.ResetBookShowWizard()
        if close then close() end
        ctx.SetNotice(groupName .. "报名成功，请等待演出开始", "success")
        M2Pages.OpenShowBooking(ctx, event)
        if ctx.Rebuild then ctx.Rebuild() end
    end)
    if not submitted then
        return false
    end
    return true
end

function M2Pages.OpenShowBooking(ctx, event)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    Shared.ResetBookShowWizard()
    ui.bookShowProgramId = event.id
    -- 综艺/电台是每日活动（不限时段、每天 1 次）；舞台为定时节目
    local isVariety = event.category ~= "music_show"
    ctx.OpenModal({
        key = "show_booking",
        title = event.name,
        modalSize = "fullscreen",
        body = function()
            local displayNow = Shared.DisplayNow(ctx, sim)
            local bookings = sim.GetProgramBookings and sim:GetProgramBookings(event.id) or {}
            local booked = #bookings > 0
            local isActivityBooking = booked and bookings[1].activityShowId ~= nil
            local bodyMinHeight = math.max(320, math.floor(((UI.GetHeight and UI.GetHeight()) or 800) * 0.58))
            -- 顶部海报 + 右下角「今日场次排名」悬浮入口（仅舞台且今日有场次时显示；综艺无排名）
            local todayShows = {}
            if not isVariety then
                todayShows = CollectTodayShows(sim, event.id, displayNow)
            end
            local posterKids = {
                EventArt {
                    artId = event.art or event.category,
                    width = "100%",
                    height = 132,
                    cornerRadius = 12,
                },
            }
            if #todayShows > 0 then
                table.insert(posterKids, UI.Button {
                    position = "absolute",
                    right = 8, bottom = 8,
                    height = 26,
                    fontSize = 11,
                    padding = { 0, 10, 0, 10 },
                    text = "排名",
                    variant = "primary",
                    onClick = function()
                        -- 关闭节目详情弹窗后再打开排名弹窗；排名弹窗关闭时会返回详情
                        if ctx.CloseModal then ctx.CloseModal() end
                        M2Pages.OpenTodayRankings(ctx, event)
                    end,
                })
            end
            local kids = {
                UI.Panel {
                    width = "100%",
                    children = posterKids,
                },
                GroupFanRequirementPanel(ctx, event),
            }
            -- 下次开场时间/开放日仅对有固定场次表的舞台有意义；
            -- 综艺与日常活动报名即开演、每日开放，展示这两项只会出现空文案
            if not isVariety then
                table.insert(kids, UI.Panel {
                    flexDirection = "row",
                    gap = 8,
                    children = {
                        UI.Panel {
                            flexGrow = 1, padding = 10, gap = 2,
                            backgroundColor = COLORS.disabled,
                            borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                            children = {
                                UI.Label { text = "下次开场时间", fontSize = 10, fontColor = COLORS.caption },
                                UI.Label {
                                    text = NextStartText(EventView(sim, event, displayNow)),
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
                })
            end
            table.insert(kids, ScoringPanel(ctx, event))

            -- 已报名横幅：红底整条（仅「已报名待开演」阶段显示；
            -- 进入演出中阶段后由下方「活动进行中」横幅接管，本条隐藏）
            if #bookings > 0 and bookings[#bookings].status ~= "live" then
                local latest = bookings[#bookings]
                -- 舞台固定整团报名 → 一律显示组合名；
                -- 综艺/电台支持单人参加 → 单人时显示成员名，整团时显示组合名
                local who = (isVariety and latest.memberName)
                    or ((latest.groupName ~= "" and latest.groupName) or "组合")
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 4,
                    backgroundColor = COLORS.coral,
                    borderRadius = 12,
                    children = {
                        UI.Label {
                            text = string.format("%s报名成功，请等待演出开始", who),
                            fontSize = 13, fontWeight = "bold", fontColor = COLORS.white, whiteSpace = "normal",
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
                -- 演出进行中是「报名成功」之后的独立阶段：改用同一套红底横幅 UI，
                -- 点击整条进入进行中视图（本阶段不再显示上方「报名成功」横幅），
                -- 关闭进行中/结算视图后返回本详情页
                local reopenDetail = function() M2Pages.OpenShowBooking(ctx, event) end
                table.insert(kids, UI.Panel {
                    padding = 12, gap = 4,
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    backgroundColor = COLORS.coral,
                    borderRadius = 12,
                    onClick = function()
                        if M2Pages.OpenShowLive then
                            if liveShow.activity then
                                M2Pages.OpenActivityShowLive(ctx, liveShow.show.id, { onDismiss = reopenDetail })
                            else
                                M2Pages.OpenShowLive(ctx, liveShow.release.id, liveShow.show.id, { onDismiss = reopenDetail })
                            end
                        end
                    end,
                    children = {
                        UI.Label {
                            text = "活动进行中",
                            fontSize = 13, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1,
                        },
                        UI.Label {
                            text = "查看 →",
                            fontSize = 12, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1,
                        },
                    },
                })
            end

            -- 已结算场次：bookings 不含 done 场，从今日场次里找带结算结果的，
            -- 提供「结算报告」入口（OpenShowLive 的 done 分支即结算报告视图）；
            -- 同日多场结算时指向最新一场，关闭报告后返回本详情页
            if not liveShow then
                local settledItem
                for _, item in ipairs(todayShows) do
                    local show = item.show
                    if show.status == "done" and type(show.result) == "table" then
                        if not settledItem or (show.startAt or 0) >= (settledItem.show.startAt or 0) then
                            settledItem = item
                        end
                    end
                end
                if settledItem then
                    local reopenDetail = function() M2Pages.OpenShowBooking(ctx, event) end
                    table.insert(kids, UI.Panel {
                        padding = 12, gap = 4,
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "space-between",
                        backgroundColor = COLORS.hero,
                        borderRadius = 12,
                        onClick = function()
                            if M2Pages.OpenShowLive then
                                if settledItem.activity then
                                    M2Pages.OpenActivityShowLive(ctx, settledItem.show.id, { onDismiss = reopenDetail })
                                else
                                    M2Pages.OpenShowLive(ctx, settledItem.release.id, settledItem.show.id, { onDismiss = reopenDetail })
                                end
                            end
                        end,
                        children = {
                            UI.Label {
                                text = "本场已结算",
                                fontSize = 13, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1,
                            },
                            UI.Label {
                                text = "查看结算报告 →",
                                fontSize = 12, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1,
                            },
                        },
                    })
                end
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
        footer = function(_close)
            local view = EventView(sim, event, Shared.DisplayNow(ctx, sim))
            local bookings = sim.GetProgramBookings and sim:GetProgramBookings(event.id) or {}
            local booked = #bookings > 0
            local fanRequirement = BestGroupFanRequirement(sim, event)
            -- 综艺/电台每节目每日限 1 次：本节目今天已参加过则锁定报名入口
            local varietyLocked = event.category ~= "music_show"
                and sim.HasVarietyParticipationToday and sim:HasVarietyParticipationToday(event.id)
            local openShow = view.openShow
            local canBook = not booked and not varietyLocked and fanRequirement.met
                and openShow and openShow.status == "open"
            local buttonText = view.liveNow and "演出中"
                or (booked and "已报名 · 待开演")
                or (not fanRequirement.met and "组合粉丝未达门槛")
                or (varietyLocked and "本节目今日已参加")
                or (canBook and "报名" or "开放场次后可报名")
            return UI_Footer(ctx, {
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
                            ctx.SetNotice(string.format("组合粉丝不足：当前 %d / 需要 %d",
                                fanRequirement.current, fanRequirement.required))
                            return
                        end
                        if not openShow or openShow.status ~= "open" then
                            ctx.SetNotice("当前没有开放的节目场次")
                            return
                        end
                        event.activityShowId = openShow.id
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
    if not show then
        -- 活动页独立节目：回归日程查不到时回退 state.activityShows（统一结算链）
        for _, item in ipairs(sim.state.activityShows or {}) do
            if item.id == showId then
                show = item
                release = show.releaseId and sim.state.releases[show.releaseId] or nil
                break
            end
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
        or (show.groupId and sim.state.groups[show.groupId])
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
            -- 排序用副本：result.members 是持久化数据，UI 不原地改写
            if type(r.members) == "table" and #r.members > 0 then
                table.insert(kids, UI.Label { text = "成员表现", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
                local members = {}
                for _, m in ipairs(r.members) do table.insert(members, m) end
                table.sort(members, function(a, b)
                    local ga = GRADE_ORDER[Schema.StatGrade(a.completion)] or 9
                    local gb = GRADE_ORDER[Schema.StatGrade(b.completion)] or 9
                    if ga ~= gb then return ga < gb end
                    return (a.completion or 0) > (b.completion or 0)
                end)
                local memberCards = {}
                for _, m in ipairs(members) do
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
            -- 单一操作：结算报告从活动页打开，关闭即回活动页
            return UI_Footer(ctx, {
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
        subtitle = "当日榜单 · 本场 vs 今日所有参赛者",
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
                                            and entry.name
                                            or (isMe and (entry.timeLabel or "我方") or ""),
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

-- 排名弹窗页签/上下文只列「我方参与中/已结算」的场次：
-- 舞台在活动系统里全天每半小时一场（约 48 场），全量页签会把页签条挤爆，
-- 且未参与场次的榜单只有「未报名本场」占位，没有查看价值。
local function ParticipatedSlots(todayShows)
    local list = {}
    for _, item in ipairs(todayShows or {}) do
        local show = item.show
        if show.result ~= nil or show.status == "booked" or show.status == "live" then
            table.insert(list, item)
        end
    end
    return list
end

-- 今日场次页签：按当日实际场次动态生成（label 为开演时刻）。
-- 场次结构由节目本身决定（打歌每开放日固定档 1 场，电台/综艺每日随机），
-- 固定的「上午/下午/晚间」三页签会与真实场次对不上，出现空页签。
local function TodaySlotTabs(rankSlots)
    local tabs = {}
    for _, item in ipairs(rankSlots or {}) do
        local show = item.show
        local isVarietyLike = show.category ~= nil and show.category ~= "music_show"
        -- 综艺/电台场次 startAt 是当天零点（随时参加），页签用 slotLabel 而不是 00:00
        local label
        if isVarietyLike then
            label = (show.slotLabel and show.slotLabel ~= "") and show.slotLabel or "随时参加"
        else
            label = Time.FormatHm(show.startAt or 0) .. " 场"
        end
        table.insert(tabs, { id = tostring(show.id), label = label })
    end
    return tabs
end

--- 按 tab id（场次 id）取对应场次
local function FindSlotShow(todayShows, slotId)
    for _, item in ipairs(todayShows or {}) do
        if tostring(item.show.id) == tostring(slotId) then return item end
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

--- 榜单行（仅已结算榜单渲染）：#名次 + C 位头像 + 组合名；我方行加主题色描边/左条作选中标记
local function RankRow(ctx, entry, isMe, groupName, avatarAppearance)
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
                text = tostring(entry.score or 0),
                fontSize = 14, fontWeight = "bold",
                fontColor = isMe and COLORS.primaryPressed or COLORS.caption, maxLines = 1,
            },
        },
    }
end

--- 当前页签上下文：选中场次 / 榜单数据 / 我方组合名 / 我方组合
--- （与页签条同集合：只基于「参与中/已结算」场次，见 ParticipatedSlots）
local function TodaySlotContext(sim, event, now)
    local todayShows = ParticipatedSlots(CollectTodayShows(sim, event.id, now))
    -- 上次查看的场次跨天/重排后不在今日列表 → 回退到「当前/下一场」
    local selectedSlot = tostring(ui.showRankSlot or "")
    if FindSlotShow(todayShows, selectedSlot) == nil then
        local fallback
        for _, item in ipairs(todayShows) do
            if (item.show.startAt or 0) <= (now or sim.state.now) then fallback = item end
        end
        fallback = fallback or todayShows[1]
        selectedSlot = fallback and tostring(fallback.show.id) or ""
        ui.showRankSlot = selectedSlot ~= "" and selectedSlot or nil
    end
    local item = FindSlotShow(todayShows, selectedSlot)
    -- 回归期舞台报名未回写 bookedGroupId（show 挂在 release 上）：用所属回归的组合兜底
    local group = item and item.show.bookedGroupId and sim.state.groups[item.show.bookedGroupId] or nil
    -- 活动页场次直读 groupId（BookActivityShow 写入）
    if not group and item and item.show.groupId then
        group = sim.state.groups[item.show.groupId] or nil
    end
    if not group and item and item.release then
        group = item.release.groupId and sim.state.groups[item.release.groupId] or nil
    end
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

--- 今日场次排名弹窗：页签按今日实际场次生成 + 榜单；底部固定我方排名（无按钮）
function M2Pages.OpenTodayRankings(ctx, event)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ctx.OpenModal({
        key = "today_rankings",
        title = event.name,
        modalSize = "fullscreen",
        -- 关闭排名弹窗（叉号/点空白/Esc）时返回节目详情弹窗，而不是直接关闭所有弹窗
        onDismiss = function()
            M2Pages.OpenShowBooking(ctx, event)
        end,
        body = function()
            -- 列表可视高度（屏高 49%，下方留出固定我方行空间）
            local listHeight = math.max(346, math.floor(((UI.GetHeight and UI.GetHeight()) or 800) * 0.49))
            -- 参加判定与页签同口径：只列「我方参与中/已结算」的场次（见 ParticipatedSlots）
            local displayNow = Shared.DisplayNow(ctx, sim)
            local rankSlots = ParticipatedSlots(CollectTodayShows(sim, event.id, displayNow))
            local joinedAny = #rankSlots > 0
            local selectedSlot, item, data, groupName, group = TodaySlotContext(sim, event, displayNow)
            local kids = {}
            local mineRow = nil
            if not joinedAny then
                -- 未参加任何场次：不显示场次页签与排行榜，只给引导提示
                table.insert(kids, UI.Label {
                    text = "今日还没有你参加的场次，报名开演后可在这里查看排名。",
                    fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
                })
            else
                table.insert(kids, SegmentedTabs(UI, COLORS, TodaySlotTabs(rankSlots), selectedSlot, function(sid)
                    ui.showRankSlot = sid
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end))
                -- 我方固定行（不随列表滚动，始终贴在弹窗底部）
                if not item then
                    table.insert(kids, UI.Label {
                        text = "今日暂无场次",
                        fontSize = 11, fontColor = COLORS.caption,
                    })
                elseif not data.settled then
                    -- 未结算：不出榜单，只给状态提示
                    table.insert(kids, UI.Label {
                        text = data.hint,
                        fontSize = 11, fontColor = COLORS.caption,
                    })
                else
                    -- 已结算榜单：竞争组合按名次完整展示（可滚动），我方行从列表中抽出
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
                            table.insert(kids, RankRow(ctx, entry, false, groupName, NpcAvatarAppearance(entry)))
                        end
                    end
                    if mineEntry then
                        mineRow = RankRow(ctx, mineEntry, true, groupName, myAvatarAppearance)
                    end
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

--- 组合横向滑动选择行（弹窗上半区）：紧凑卡片左右滑选，组合再多也只占一行。
--- 卡片给足固定高度，保证选中态边框不被视口裁切。
local function BuildGroupSelectorRow(ctx, sim)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local cards = {}
    for _, group in ipairs(sim:GetGroups()) do
        local gid = group.id
        local selected = ui.bookShowGroupId == gid
        local release = sim.GetActiveRelease and sim:GetActiveRelease(gid) or nil
        local statusText = IdolWidgets.GroupStatusText(sim, group, release)
        local statusActive = release ~= nil
        table.insert(cards, UI.Panel {
            width = 148,
            height = 120,
            padding = { 10, 12 },
            gap = 5,
            justifyContent = "center",
            flexShrink = 0,
            backgroundColor = selected and (COLORS.chipSelected or { 255, 150, 172, 255 }) or COLORS.surface,
            borderColor = selected and (COLORS.primaryPressed or COLORS.primary) or COLORS.line,
            borderWidth = selected and 2 or 1,
            borderRadius = 14,
            onClick = function()
                ui.bookShowGroupId = gid
                ui.bookShowAlbumId = nil
                ui.bookShowSongId = nil
                ui.bookShowScope = nil
                ui.bookShowMemberId = nil
                -- 所有节目统一要求回归专辑 + 上场曲目：默认带出首个合格专辑的主打歌
                local ok, album = EligibleGroupReason(sim, group)
                if ok and album then
                    ui.bookShowAlbumId = album.id
                    ui.bookShowSongId = album.titleSongId
                end
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
            children = {
                UI.Label {
                    text = group.name,
                    fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                },
                UI.Label {
                    text = statusText,
                    fontSize = 10, fontWeight = "bold", fontColor = statusActive and COLORS.primaryPressed or COLORS.caption,
                    maxLines = 1,
                },
                UI.Panel {
                    flexDirection = "row",
                    gap = 6,
                    children = {
                        Chip(UI, COLORS, Shared.FormLabel(group.form), false),
                        Chip(UI, COLORS, tostring(#(group.memberIds or {})) .. " 人", false),
                    },
                },
            },
        })
    end
    -- 方向锁：手势系统 PanStart 无方向判断（起点 5px 任意方向即触发），
    -- 起始位移偏竖直时行不抢手势（返回 false 继续冒泡），让外层弹窗纵向滚动接管，
    -- 避免在组合行上竖滑时既不横滚、也滚不动弹窗。
    local row = EnableDragScroll(UI.ScrollView {
        height = 132,
        scrollX = true,
        scrollY = false,
        showScrollbar = false,
        bounces = false,
        children = {
            UI.Panel {
                flexDirection = "row",
                flexWrap = "nowrap",
                alignItems = "center",
                gap = 8,
                children = cards,
            },
        },
    })
    local rowOnPanStart = row.OnPanStart
    function row:OnPanStart(event)
        if math.abs(event.totalDeltaY or 0) > math.abs(event.totalDeltaX or 0) then
            return false
        end
        return rowOnPanStart(self, event)
    end
    return row
end

--- 下半区空态：无可报名专辑时在区域中部居中显示，可附具体原因小字
local function AlbumEmptyState(UI, COLORS, reason)
    local children = {
        UI.Label {
            text = "暂无可选择的专辑",
            fontSize = 13, fontColor = COLORS.caption, textAlign = "center",
        },
    }
    if reason and reason ~= "" then
        table.insert(children, UI.Label {
            text = reason,
            fontSize = 11, fontColor = COLORS.coral, textAlign = "center",
            whiteSpace = "normal",
        })
    end
    return UI.Panel {
        width = "100%",
        minHeight = 160,
        alignItems = "center",
        justifyContent = "center",
        gap = 6,
        children = children,
    }
end

--- 报名二级弹窗 body：上半区固定为「选择组合」，下半区固定为「当前回归专辑的上场曲目」
--- （回归中专辑至多一张，无需专辑选择列表；不可报名时下半区显示居中空态）
local function BuildShowBookingSelectBody(ctx, event)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local kids = {}

    -- ===== 上半区：选择组合 =====
    table.insert(kids, UI.Label {
        text = "选择报名组合",
        fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
    })
    if #sim:GetGroups() == 0 then
        table.insert(kids, UI.Label {
            text = "还没有组合，先去组合页建团。",
            fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
        })
        return kids
    end
    table.insert(kids, BuildGroupSelectorRow(ctx, sim))

    -- 上下区分隔线
    table.insert(kids, UI.Panel { height = 1, backgroundColor = COLORS.line })

    -- ===== 下半区：当前回归专辑的上场曲目 =====
    table.insert(kids, UI.Label {
        text = "选择上场曲目",
        fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
    })

    local selectedGroup = ui.bookShowGroupId and sim.state.groups[ui.bookShowGroupId] or nil
    if not selectedGroup then
        return kids
    end

    -- 无可报名专辑：下半区中部空态 + 具体原因小字，只此一处
    if not select(1, EligibleGroupReason(sim, selectedGroup)) then
        table.insert(kids, AlbumEmptyState(UI, COLORS,
            select(3, EligibleGroupReason(sim, selectedGroup)) or "该组合当前不能报名"))
        return kids
    end

    -- 回归中专辑至多一张（AlbumEligibleForShow 只放行当前回归期那张）：
    -- 下方不再提供专辑选择列表，直接展示这张回归专辑的曲目
    local eligibleAlbums = {}
    for _, album in ipairs(EligibleAlbums(sim, selectedGroup.id)) do
        if select(1, AlbumEligibleForShow(sim, selectedGroup, album)) then
            table.insert(eligibleAlbums, album)
        end
    end
    if #eligibleAlbums == 0 then
        table.insert(kids, AlbumEmptyState(UI, COLORS, nil))
        return kids
    end
    local currentAlbum = eligibleAlbums[1]

    -- 状态自愈：弹窗打开期间回归状态变化（在线快照回放等）时，
    -- 把选中专辑/曲目对齐到当前回归专辑，避免卡在无法确认的死状态
    if ui.bookShowAlbumId ~= currentAlbum.id then
        ui.bookShowAlbumId = currentAlbum.id
        ui.bookShowSongId = currentAlbum.titleSongId
    end
    local tracks = AlbumTracks(sim, currentAlbum)
    local songFound = false
    for _, track in ipairs(tracks) do
        if track.id == ui.bookShowSongId then songFound = true break end
    end
    if not songFound then
        ui.bookShowSongId = currentAlbum.titleSongId
    end

    table.insert(kids, UI.Label {
        text = string.format("回归专辑《%s》", currentAlbum.title or ""),
        fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal",
    })
    for _, track in ipairs(tracks) do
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

    -- 参与形式：当前节目池全部整团参加（Catalogs.SHOWS 未配置 solo 字段，
    -- 领域报名接口也按整团 memberIds 处理；恢复单人制时再在此加回选择器）
    return kids
end

--- 报名二级弹窗：点击节目详情页的「报名」后弹出，选择报名组合/专辑/曲目
function M2Pages.OpenShowBookingSelect(ctx, event)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    Shared.ResetBookShowWizard()
    ui.bookShowProgramId = event.id
    -- 默认选中：优先取第一个（组合名序）可报名且组合粉丝达门槛的组合，并带出回归专辑 + 主打歌；
    -- 全部不可报名时仍默认选第一个组合，让下半区直接显示「暂无可选择的专辑」空态
    for _, group in ipairs(sim:GetGroups()) do
        local ok, album = EligibleGroupReason(sim, group)
        if ok and album and DomainShared.GroupFanRequirement(group, event).met then
            ui.bookShowGroupId = group.id
            ui.bookShowAlbumId = album.id
            ui.bookShowSongId = album.titleSongId
            break
        end
    end
    if not ui.bookShowGroupId then
        local groups = sim:GetGroups()
        if #groups > 0 then
            ui.bookShowGroupId = groups[1].id
        end
    end
    ctx.OpenModal({
        key = "show_booking_select",
        title = event.name,
        -- 弹窗内首个区块标题已是「选择报名组合」，这里不再挂同义 subtitle 造成重复
        modalSize = "fullscreen",
        -- 底部已有「返回 / 确认报名」按钮，右上角 × 与其语义重复，不显示
        showCloseButton = false,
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
            -- 所有节目统一：必须选定回归专辑 + 上场曲目；可单人节目选择“单人”时还需指定成员。
            local eligible = false
            if selectedGroup then
                local selectedAlbum = ui.bookShowAlbumId and sim.state.albums and sim.state.albums[ui.bookShowAlbumId] or nil
                eligible = (selectedAlbum ~= nil) and (ui.bookShowSongId ~= nil)
                    and select(1, AlbumEligibleForShow(sim, selectedGroup, selectedAlbum)) or false
                -- 综艺/电台每节目每日限 1 次（领域层也会兜底校验）
                if eligible and event.category ~= "music_show"
                    and sim.HasVarietyParticipationToday and sim:HasVarietyParticipationToday(event.id) then
                    eligible = false
                end
                -- 参与门槛：所选组合的组合粉丝须达标（领域层报名接口最终兜底）
                local gateMet = DomainShared.GroupFanRequirement(selectedGroup, event).met
                if eligible and not gateMet then eligible = false end
            end
            local gateBlocked = selectedGroup ~= nil
                and not DomainShared.GroupFanRequirement(selectedGroup, event).met
            return UI_Footer(ctx, {
                { text = "返回", variant = "secondary", onClick = function()
                    Shared.ResetBookShowWizard()
                    M2Pages.OpenShowBooking(ctx, event)
                end },
                {
                    text = gateBlocked and "组合粉丝未达门槛" or "确认报名",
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

--- 舞台卡倒计时：仅开放日当天显示距最近一场开演的时长，其余日子提示未开放；
--- 已报名场次演出中（live）时切换「演出中 · X后结算」口径
local function NextShowCountdownText(view)
    if not view or not view.isToday then
        return "未到开放日"
    end
    local remain = tonumber(view.remain) or 0
    if view.liveNow then
        return "演出中 · " .. Time.FormatDuration(math.max(0, remain)) .. "后结算"
    end
    if remain > 0 then
        return Time.FormatDuration(remain) .. "后开场"
    end
    return "已开场"
end

local function BuildEventCard(ctx, packed)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local sim = ctx.simulation
    local event, view = packed.event, packed.view
    local bookings = sim.GetProgramBookings and sim:GetProgramBookings(event.id) or {}
    local booked = #bookings > 0
    local fanRequirement = BestGroupFanRequirement(sim, event)
    -- 综艺/电台为每日活动：底部只展示「每天开放」，参与状态由名字右侧资格标签表达
    local isVarietyLike = event.category ~= nil and event.category ~= "music_show"

    -- 排版对齐「日常活动」卡片：海报 → 名称+资格 → 徽章行 → 底部信息行
    local kids = {
        EventArt {
            artId = event.art or event.category,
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
                    text = event.name,
                    fontSize = 20,
                    fontWeight = "bold",
                    fontColor = COLORS.text,
                    maxLines = 1,
                    flexShrink = 1,
                },
                ProgramEligibilityChip(UI, COLORS, sim, event, fanRequirement, Shared.DisplayNow(ctx, sim)),
            },
        },
    }

    -- 状态徽章行（按需组合，无内容时不占位）
    local chipKids = {}
    if booked then table.insert(chipKids, Chip(UI, COLORS, "已报名", true)) end
    if #chipKids > 0 then
        table.insert(kids, UI.Panel {
            flexDirection = "row",
            gap = 6,
            children = chipKids,
        })
    end

    -- 底部信息行：
    --   综艺/电台 → 只显示「每天开放」；
    --   舞台     → 开放日 + 最近场开演倒计时。
    if isVarietyLike then
        table.insert(kids, UI.Label {
            text = "每天开放",
            fontSize = 12,
            fontWeight = "bold",
            fontColor = COLORS.caption,
            maxLines = 1,
        })
    else
        local dayText = ProgramOpenDaysText(event)
        if dayText == "" then dayText = "开放日待定" end
        table.insert(kids, UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            justifyContent = "space-between",
            gap = 8,
            children = {
                UI.Label {
                    text = dayText,
                    fontSize = 12,
                    fontWeight = "bold",
                    fontColor = COLORS.caption,
                    maxLines = 1,
                    flexShrink = 1,
                },
                UI.Label {
                    id = "rank_cd_" .. event.id,
                    text = NextShowCountdownText(view),
                    fontSize = 13,
                    fontWeight = "bold",
                    fontColor = COLORS.hero,
                    maxLines = 1,
                },
            },
        })
    end

    return UI.Panel {
        padding = 8,
        gap = 8,
        backgroundColor = COLORS.white,
        borderColor = booked and COLORS.primary or COLORS.line,
        borderWidth = booked and 2 or 1,
        borderRadius = 16,
        boxShadow = ctx.PANEL_SHADOW,
        onClick = function() OpenEventDetail(ctx, event) end,
        children = kids,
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

--- 活动卡片价格文案：分档活动显示价格区间，无档位沿用单值
local function ActivityFeeText(def)
    local tiers = def.tiers
    if tiers and #tiers > 0 then
        local lo = tiers[1].fee or 0
        local hi = tiers[#tiers].fee or 0
        if hi <= 0 then return "免费" end
        if lo == hi then return "¥" .. FormatNumber(lo) end
        return "¥" .. FormatNumber(lo) .. "~" .. FormatNumber(hi)
    end
    return (def.fee or 0) > 0 and ("¥" .. FormatNumber(def.fee)) or "免费"
end

local function BuildDailyActivityCard(ctx, def)
    local UI, COLORS = ctx.UI, ctx.COLORS
    local requirement = BestGroupFanRequirement(ctx.simulation, def)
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
                    -- 参与形式紧跟标题后方（与资格标签同行靠右）
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 6,
                        flexShrink = 0,
                        children = {
                            Chip(UI, COLORS, scopeLabel, false),
                            EligibilityChip(UI, COLORS, requirement),
                        },
                    },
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
                        text = ActivityFeeText(def),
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

--- 日常活动报名 body：活动信息 → 「安排人员」占位行（点击弹选择器）→ 底部档位/效果。
--- 人员选择移入 OpenDailyPicker 二级弹窗；档位切换走原位更新——
--- 注意：ctx.GetUIRoot 在 M2 ctx 中不存在；弹窗内容挂在 modal 的
--- contentContainer_/footerWidget_ 上（不在 modal.children 内），需分别 FindById。
local function BuildDailyBookingBody(ctx, def)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation

    -- 原位局部更新：按 id 找控件只改外观（数据变了才更新，绝不整块重建防闪烁）
    local function findWidget(id)
        local modal = ctx.GetActiveModal and ctx.GetActiveModal() or nil
        if not modal then return nil end
        local cc = modal.contentContainer_
        if cc and cc.FindById then
            local w = cc:FindById(id)
            if w then return w end
        end
        local fw = modal.footerWidget_
        if fw and fw.FindById then
            return fw:FindById(id)
        end
        return nil
    end
    -- 当前档位合并视图（社交更新无档位 → 返回原 def）
    local function currentView()
        return Catalogs.ActivityTierView(def, ui.bookActivityTierId)
    end
    -- 效果行文案：只展示该档位的效果表现（费用在底部「现在开始」按钮上，不重复显示）
    local function tierInfoText(view)
        return string.format("激情 +%d · 体力 -%d", view.heat or 0, view.stamina or 0)
    end
    -- 安排人员：未选显示引导占位；已选直接显示与选择弹窗一致的卡片
    -- （整团 → GroupCard 选中态；个人 → 已选成员 IdolCard 网格），不套外层容器
    local pickHolder
    local pickScope = ui.bookActivityScope or def.scope
    if pickScope == "group" then
        local pickedGroup = ui.bookGroupId and sim.state.groups[ui.bookGroupId] or nil
        if pickedGroup then
            pickHolder = IdolWidgets.GroupCard(ctx, {
                group = pickedGroup,
                sim = sim,
                selected = true,
                onClick = function() M2Pages.OpenDailyPicker(ctx, def) end,
            })
        end
    else
        local pickedCards = {}
        for _, idolId in ipairs(ui.bookActivityIdolIds or {}) do
            local idol = sim.state.idols[idolId]
            if idol then
                table.insert(pickedCards, IdolWidgets.IdolCard(ctx, {
                    sim = sim,
                    idol = idol,
                    selected = true,
                    subtitle = "已选",
                    onClick = function() M2Pages.OpenDailyPicker(ctx, def) end,
                }))
            end
        end
        if #pickedCards > 0 then
            pickHolder = IdolWidgets.IdolCardGrid(ctx, pickedCards, 3)
        end
    end
    if not pickHolder then
        pickHolder = UI.Panel {
            minHeight = 72,
            padding = 12, gap = 6,
            backgroundColor = COLORS.disabled,
            borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
            onClick = function() M2Pages.OpenDailyPicker(ctx, def) end,
            children = {
                UI.Label { text = "安排人员", fontSize = 11, fontColor = COLORS.caption },
                UI.Label { text = "点击选择整团或成员", fontSize = 14, fontWeight = "bold", fontColor = COLORS.caption },
            },
        }
    end
    local kids = {
        EventArt {
            artId = def.id,
            width = "100%",
            height = 132,
            cornerRadius = 12,
        },
        GroupFanRequirementPanel(ctx, def),
        pickHolder,
        -- 弹性占位：把档位选择器与效果行压到底部，紧贴「现在开始/取消」按钮排上方
        UI.Panel { flexGrow = 1, minHeight = 10 },
    }
    -- 制作档位选择（分档活动）：固定在弹窗底部、「现在开始/取消」按钮上方
    if def.tiers and #def.tiers > 0 then
        -- 档位高亮原位同步（选中块换色，不重建弹窗防闪烁）
        local function applyTierVisual()
            for _, t in ipairs(def.tiers) do
                local selected = ui.bookActivityTierId == t.id
                local tierIdStr = tostring(t.id)
                local tab = findWidget("daily_tier_tab_" .. tierIdStr)
                if tab then
                    tab:SetBackgroundColor(selected and COLORS.primary or COLORS.surface)
                    tab:SetBorderColor(selected and COLORS.primaryPressed or COLORS.line)
                end
                local lbl = findWidget("daily_tier_tab_label_" .. tierIdStr)
                if lbl and lbl.SetFontColor then
                    lbl:SetFontColor(selected and COLORS.white or COLORS.text)
                end
                local feeLbl = findWidget("daily_tier_tab_fee_" .. tierIdStr)
                if feeLbl and feeLbl.SetFontColor then
                    feeLbl:SetFontColor(selected and COLORS.white or COLORS.hero)
                end
            end
        end
        -- 确认按钮费用文案原位同步（footer 按钮经 modal.footerWidget_ 可达）
        local function applyConfirmFee()
            local btn = findWidget("daily_confirm_btn")
            if btn and btn.SetText then
                local fee = currentView().fee or 0
                btn:SetText("现在开始 · " .. (fee > 0 and ("¥" .. FormatNumber(fee)) or "免费"))
            end
        end
        local tierTabs = {}
        for _, tierItem in ipairs(def.tiers) do
            local tierSelected = ui.bookActivityTierId == tierItem.id
            local tierIdStr = tostring(tierItem.id)
            table.insert(tierTabs, UI.Panel {
                id = "daily_tier_tab_" .. tierIdStr,
                flexGrow = 1, height = 56,
                alignItems = "center", justifyContent = "center", gap = 2,
                backgroundColor = tierSelected and COLORS.primary or COLORS.surface,
                borderColor = tierSelected and COLORS.primaryPressed or COLORS.line,
                borderWidth = 1, borderRadius = 12,
                onClick = function()
                    if ui.bookActivityTierId == tierItem.id then return end
                    ui.bookActivityTierId = tierItem.id
                    -- 原位更新：高亮 + 效果行 + 底部按钮费用，不重建弹窗（防闪烁）
                    applyTierVisual()
                    local info = findWidget("daily_tier_info_label")
                    if info and info.SetText then info:SetText(tierInfoText(currentView())) end
                    applyConfirmFee()
                end,
                children = {
                    UI.Label {
                        id = "daily_tier_tab_label_" .. tierIdStr,
                        text = tierItem.label, fontSize = 12, fontWeight = "bold", maxLines = 1,
                        fontColor = tierSelected and COLORS.white or COLORS.text,
                    },
                    UI.Label {
                        id = "daily_tier_tab_fee_" .. tierIdStr,
                        text = (tierItem.fee or 0) > 0 and ("¥" .. FormatNumber(tierItem.fee)) or "免费",
                        fontSize = 10, maxLines = 1,
                        fontColor = tierSelected and COLORS.white or COLORS.hero,
                    },
                },
            })
        end
        table.insert(kids, UI.Panel { flexDirection = "row", gap = 6, children = tierTabs })
    end
    -- 效果行：紧跟档位选择下方（社交更新无档位也显示），随档位原位刷新
    table.insert(kids, UI.Panel {
        padding = 10, gap = 2,
        backgroundColor = COLORS.disabled,
        borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
        children = {
            UI.Label {
                id = "daily_tier_info_label",
                text = tierInfoText(currentView()),
                fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal",
            },
        },
    })
    return kids
end

--- 日常活动报名弹窗：从活动页「日常活动」页签进入，选组合后立即安排。
--- opts.keepSelection=true 时保留已选人员/档位（从人员选择弹窗返回时使用）。
function M2Pages.OpenDailyBooking(ctx, activityId, opts)
    opts = opts or {}
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local def = Catalogs.Activity(activityId)
    if not def then return end
    ui.bookActivityId = activityId
    if not opts.keepSelection then
        ui.bookGroupId = nil
        ui.bookActivityScope = def.scope == "both" and "group" or def.scope
        ui.bookActivityIdolIds = {}
        -- 制作档位默认第一档（社交更新无档位，保持 nil）
        ui.bookActivityTierId = def.tiers and def.tiers[1].id or nil
    end
    ctx.OpenModal({
        key = "daily_booking",
        title = def.label,
        -- 弹窗内区块标题已是「选择安排人员」，不再挂同义 subtitle 造成重复
        modalSize = "fullscreen",
        -- 高度基线约 70% 屏高：档位块靠 body 内弹性占位贴底，内容多时（整团卡片回显）略高于基线
        modalMinHeightRatio = 0.7,
        -- 底部已有「取消 / 现在开始」按钮，右上角 × 与其语义重复，不显示
        showCloseButton = false,
        body = function()
            -- 内容固定且不长（海报/门槛/安排人员/档位/效果行），
            -- 不再包 ScrollView：body 内的弹性占位把档位块与效果行压到底部，
            -- 紧贴「现在开始/取消」按钮排上方
            return UI.Panel {
                flexGrow = 1,
                flexBasis = 0,
                minHeight = 0,
                gap = 10,
                children = BuildDailyBookingBody(ctx, def),
            }
        end,
        footer = function(close)
            local selectedGroup = ui.bookGroupId and sim.state.groups[ui.bookGroupId] or nil
            local scope = ui.bookActivityScope or def.scope
            -- 确认按钮费用按当前选中档位显示（社交更新无档位时即 def.fee）
            local bookView = Catalogs.ActivityTierView(def, ui.bookActivityTierId)
            -- 参与门槛按所选组合的组合粉丝判定（未选组合视为 0 粉）
            local fanRequirement = DomainShared.GroupFanRequirement(selectedGroup, def)
            local canBook = selectedGroup ~= nil and fanRequirement.met
            if canBook and scope == "member" then
                canBook = #(ui.bookActivityIdolIds or {}) > 0
            end
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = close },
                {
                    id = "daily_confirm_btn",
                    text = "现在开始 · " .. ((bookView.fee or 0) > 0 and ("¥" .. FormatNumber(bookView.fee)) or "免费"),
                    variant = "primary",
                    disabled = not canBook,
                    onClick = function()
                        if not fanRequirement.met then
                            ctx.SetNotice(string.format("组合粉丝不足：当前 %d / 需要 %d",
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
                            tierId = ui.bookActivityTierId,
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

--- 「安排人员」选择弹窗：整团（组合卡单选）/ 个人（组合 + 成员网格多选），
--- 卡片排版与房间安排成员选择器（RoomsPanelPickers）同一套组件。
--- ModalController 为单弹窗：确定/取消后重开主报名弹窗（选择状态保存在 ui.*，可还原）。
function M2Pages.OpenDailyPicker(ctx, def)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    -- 进入选择器时的选择快照：取消还原，确定提交
    local snapshot = {
        scope = ui.bookActivityScope or def.scope,
        groupId = ui.bookGroupId,
        idolIds = { table.unpack(ui.bookActivityIdolIds or {}) },
    }
    -- 模式受活动 scope 约束：group 只能整团、member 只能个人、both 沿用上次模式
    ui.bookActivityScope = def.scope == "both" and (snapshot.scope or "group") or def.scope
    if snapshot.scope ~= ui.bookActivityScope then
        ui.bookGroupId = nil
        ui.bookActivityIdolIds = {}
    else
        ui.bookGroupId = snapshot.groupId
        ui.bookActivityIdolIds = { table.unpack(snapshot.idolIds) }
    end
    ui.dailyPickError = nil

    --- 组合是否可选：返回 nil 表示可选，否则返回不可选原因文案
    local function groupBlockReason(group)
        local phase = ActivityService.PhaseOf(sim.state, group)
        if not Catalogs.ActivityAllowedInPhase(def, phase) then
            return group.name .. " 当前" .. ActivityService.PhaseLabel(phase) .. "不可" .. def.label
        end
        local requirement = DomainShared.GroupFanRequirement(group, def)
        if not requirement.met then
            return string.format("组合粉丝不足：当前 %d / 需要 %d",
                requirement.current, requirement.required)
        end
        return nil
    end

    local function SelectionValid()
        local selectedGroup = ui.bookGroupId and sim.state.groups[ui.bookGroupId] or nil
        if not selectedGroup then return false, "请先选择组合" end
        local reason = groupBlockReason(selectedGroup)
        if reason then return false, reason end
        if ui.bookActivityScope == "member" and #(ui.bookActivityIdolIds or {}) == 0 then
            return false, "请至少选择 1 名成员"
        end
        return true
    end

    ctx.OpenModal({
        key = "daily_picker",
        title = "选择安排人员",
        -- 高度固定约 70% 屏高（portrait fit）：团少时不过分空旷，团多时内部滚动
        modalFit = "portrait",
        modalHeightRatio = 0.7,
        modalFillHeight = true,
        modalSize = "fullscreen",
        body = function()
            local kids = {}
            if ui.dailyPickError then
                table.insert(kids, UI.Label {
                    text = ui.dailyPickError,
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.coral, whiteSpace = "normal",
                })
            end
            -- 整团/个人切换（仅 both 活动出现），与房间安排成员选择器同一组件
            if def.scope == "both" then
                table.insert(kids, Shared.SegmentedTabs(UI, COLORS, {
                    { id = "group", label = "整团" },
                    { id = "member", label = "个人" },
                }, ui.bookActivityScope, function(id)
                    if ui.bookActivityScope == id then return end
                    ui.bookActivityScope = id
                    ui.bookGroupId = nil
                    ui.bookActivityIdolIds = {}
                    ui.dailyPickError = nil
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end))
            end
            local groups = sim:GetGroups()
            if #groups == 0 then
                table.insert(kids, UI.Label {
                    text = "还没有组合，先去组合页建团。",
                    fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
                })
                return kids
            end
            -- 组合卡列表：单选（整团模式直接提交对象；个人模式作为成员的所属组合）
            table.insert(kids, UI.Label {
                text = ui.bookActivityScope == "group" and "选择整团参加" or "选择参加组合",
                fontSize = 12, fontWeight = "bold", fontColor = COLORS.text,
            })
            local rows = {}
            for _, group in ipairs(groups) do
                local gid = group.id
                local blockReason = groupBlockReason(group)
                table.insert(rows, IdolWidgets.GroupCard(ctx, {
                    group = group,
                    sim = sim,
                    selected = (ui.bookGroupId or "") == gid,
                    busyText = blockReason,
                    onClick = function()
                        if blockReason then
                            ui.dailyPickError = blockReason
                            ctx.SetNotice(blockReason)
                            if ctx.RefreshModal then ctx.RefreshModal() end
                            return
                        end
                        if ui.bookGroupId ~= gid then
                            ui.bookGroupId = gid
                            ui.bookActivityIdolIds = {}
                        end
                        ui.dailyPickError = nil
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                }))
            end
            table.insert(kids, UI.Panel { gap = 8, children = rows })
            -- 个人模式：追加所选组合的成员多选网格
            if ui.bookActivityScope == "member" then
                local selectedGroup = ui.bookGroupId and sim.state.groups[ui.bookGroupId] or nil
                if not selectedGroup then
                    table.insert(kids, UI.Label {
                        text = "先选择组合，再挑选参加成员。",
                        fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                    })
                else
                    table.insert(kids, UI.Label {
                        text = string.format("选择参加成员 · 已选 %d 人", #(ui.bookActivityIdolIds or {})),
                        fontSize = 12, fontWeight = "bold", fontColor = COLORS.text,
                    })
                    -- 显示时钟外推「当前时刻」，与服务端报名窗口判定保持同相位
                    local startAt = Shared.DisplayNow(ctx, sim)
                    local endsAt = startAt + (def.durationHours or 4) * Time.HOUR
                    local cards = {}
                    for _, idolId in ipairs(selectedGroup.memberIds or {}) do
                        local idol = sim.state.idols[idolId]
                        if idol then
                            local reason = ActivityService.BusyReason(sim.state, idolId, startAt, endsAt)
                            local isSelected = false
                            for _, pickedId in ipairs(ui.bookActivityIdolIds or {}) do
                                if pickedId == idolId then isSelected = true break end
                            end
                            table.insert(cards, IdolWidgets.IdolCard(ctx, {
                                sim = sim,
                                idol = idol,
                                selected = isSelected,
                                dimmed = reason ~= nil,
                                subtitle = reason ~= nil and "冲突" or (isSelected and "已选" or "空闲"),
                                badge = reason ~= nil and "冲突" or nil,
                                onClick = reason ~= nil and nil or function()
                                    local nextIds = {}
                                    local was = false
                                    for _, pickedId in ipairs(ui.bookActivityIdolIds or {}) do
                                        if pickedId == idolId then was = true else table.insert(nextIds, pickedId) end
                                    end
                                    if not was then table.insert(nextIds, idolId) end
                                    ui.bookActivityIdolIds = nextIds
                                    if ctx.RefreshModal then ctx.RefreshModal() end
                                end,
                            }))
                        end
                    end
                    if #cards == 0 then
                        table.insert(kids, UI.Label {
                            text = "该组合暂无可安排的成员",
                            fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
                        })
                    else
                        table.insert(kids, IdolWidgets.IdolCardGrid(ctx, cards, 3))
                    end
                end
            end
            return UI.Panel {
                flexGrow = 1,
                flexBasis = 0,
                minHeight = 0,
                children = {
                    UI.ScrollView {
                        flexGrow = 1,
                        flexBasis = 0,
                        minHeight = 0,
                        scrollY = true,
                        scrollX = false,
                        showScrollbar = false,
                        gap = 10,
                        children = kids,
                    },
                },
            }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "取消", variant = "secondary", onClick = function()
                    -- 还原进入选择器前的选择
                    ui.bookActivityScope = snapshot.scope
                    ui.bookGroupId = snapshot.groupId
                    ui.bookActivityIdolIds = snapshot.idolIds
                    ui.dailyPickError = nil
                    close()
                    M2Pages.OpenDailyBooking(ctx, ui.bookActivityId, { keepSelection = true })
                end },
                { text = "确定", variant = "primary", onClick = function()
                    local ok, err = SelectionValid()
                    if not ok then
                        ui.dailyPickError = err
                        ctx.SetNotice(err)
                        if ctx.RefreshModal then ctx.RefreshModal() end
                        return
                    end
                    ui.dailyPickError = nil
                    close()
                    M2Pages.OpenDailyBooking(ctx, ui.bookActivityId, { keepSelection = true })
                end },
            })
        end,
    })
end

--- 活动页页签（舞台 / 综艺 / 日常活动）。
--- 由 main 固定在内容区顶部，卡片列表在下方独立滚动，互不影响。
function M2Pages.RankSegmentTabs(ctx)
    local UI, COLORS = ctx.UI, ctx.COLORS
    if ui.rankSeg ~= "stage" and ui.rankSeg ~= "variety" and ui.rankSeg ~= "daily" then
        ui.rankSeg = "stage"
    end
    return SegmentedTabs(UI, COLORS, {
        { id = "stage", label = "舞台" },
        { id = "variety", label = "综艺" },
        { id = "daily", label = "日常活动" },
    }, ui.rankSeg, function(sid)
        print("[RANK] 页签点击：" .. tostring(sid) .. "（当前 " .. tostring(ui.rankSeg) .. "）")
        ui.rankSeg = sid
        if ctx.Rebuild then ctx.Rebuild() end
    end)
end

function M2Pages.BuildRank(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    if ui.rankSeg ~= "stage" and ui.rankSeg ~= "variety" and ui.rankSeg ~= "daily" then
        ui.rankSeg = "stage"
    end

    -- 深色标题横幅已移除；此处仅返回可滚动的卡片内容。
    local children = {}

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
    -- 节目池只含奖项殿堂占奖位的节目（无奖位的已在 Catalogs.SHOWS 中移除）。
    local allEvents = {}
    for _, event in ipairs(Catalogs.AllPrograms()) do
        if HubTabOf(event) == ui.rankSeg then
            local view = EventView(sim, event, Shared.DisplayNow(ctx, sim))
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
            return ctx.UI.Panel {
                flexDirection = "column",
                flexGrow = 1,
                gap = 10,
                children = {
                    M2Pages.RankSegmentTabs(ctx),
                    ctx.UI.ScrollView {
                        flexGrow = 1, flexBasis = 0, scrollY = true, gap = 10,
                        children = M2Pages.BuildRank(ctx),
                    },
                },
            }
        end,
        footer = function(close)
            return Shared.UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
        end,
    })
end
end
