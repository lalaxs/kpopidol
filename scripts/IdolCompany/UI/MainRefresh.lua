-- 主界面就地刷新与页面签名（拆分自 main.lua，工厂注入共享依赖）
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.UI.Shared")
local M2Pages = require("IdolCompany.UI.M2Pages")
local MainConstants = require("IdolCompany.UI.MainConstants")

local MainRefresh = {}

--- 创建刷新工厂。ctx: GetSimulation/GetUIRoot/GetActiveModal/GetActiveModalKey/GetActivePage/GetActiveRoom/
---     GetPageSig/SetPageSig/GetDisplayNow/FormatNumber/IsModalOpen/Rebuild/GetPracticeRooms/GetLoungeRooms/EnsureSelectedLoungeRoom
function MainRefresh.Create(ctx)
    local COLORS = ctx.COLORS
    local COMPANY_RATING_SHORT = MainConstants.COMPANY_RATING_SHORT
    local COMPANY_RATING_COLORS = MainConstants.COMPANY_RATING_COLORS
    local function GetSim() return ctx.GetSimulation() end
    local function Sig(name) return ctx.GetPageSig(name) end
    local function SetSig(name, value) ctx.SetPageSig(name, value) end

    local SetLabelText, SetBarValue, SetBarWidth, RefreshStudioLiveTexts, RefreshRoomScheduleLiveTexts, RefreshModalLiveTexts, RefreshHudInPlace, ShouldRebuildForCurrentPage, GetRecruitListSignature, GetGroupsPageSignature, GetHudSignature, GetRoomsPageSignature, GetRankPageSignature, GetProducePageSignature, GetReportPageSignature, GetWeiboPageSignature, RefreshLiveTexts

SetLabelText = function(id, text, color)
    local function apply(root)
        if not root or not root.FindById then return false end
        local node = root:FindById(id)
        if node and node.SetText then
            node:SetText(text or "")
            if color and node.SetFontColor then
                node:SetFontColor(color)
            end
            return true
        end
        return false
    end
    if apply(ctx.GetUIRoot()) then return true end
    if apply(ctx.GetActiveModal()) then return true end
    return false
end

SetBarValue = function(id, value)
    local function apply(root)
        if not root or not root.FindById then return false end
        local node = root:FindById(id)
        if node and node.SetValue then
            node:SetValue(value)
            return true
        end
        return false
    end
    if apply(ctx.GetUIRoot()) then return true end
    if apply(ctx.GetActiveModal()) then return true end
    return false
end

SetBarWidth = function(id, fraction)
    local function apply(root)
        if not root or not root.FindById then return false end
        local node = root:FindById(id)
        if node and node.SetWidth then
            node:SetWidth(string.format("%.1f%%", math.max(0, math.min(1, fraction)) * 100))
            return true
        end
        return false
    end
    if apply(ctx.GetUIRoot()) then return true end
    if apply(ctx.GetActiveModal()) then return true end
    return false
end

RefreshStudioLiveTexts = function()
    local Catalogs = require("IdolCompany.Data.Catalogs")
    local now = ctx.GetDisplayNow()
    local songs = GetSim().state.songs or {}
    local subTab = Shared.ui.studioSubTab or "record"
    local song, endsAt, totalSeconds, acceleratedSeconds, startedAt
    if subTab == "mv" then
        for _, s in pairs(songs) do
            if s.mvState == "shooting" and s.mvEndsAt then
                song = s
                endsAt = s.mvEndsAt
                totalSeconds = s.mvTotalSeconds
                    or ((s.mvStartedAt and (s.mvEndsAt - s.mvStartedAt))
                        or ((Catalogs.MV and Catalogs.MV.hours or 6) * Time.HOUR))
                acceleratedSeconds = s.mvAcceleratedSeconds or 0
                startedAt = s.mvStartedAt or now
                break
            end
        end
    else
        for _, s in pairs(songs) do
            if s.state == "recording" and s.recordEndsAt then
                song = s
                endsAt = s.recordEndsAt
                totalSeconds = s.recordTotalSeconds
                    or ((s.recordStartedAt and (s.recordEndsAt - s.recordStartedAt))
                        or (Catalogs.RECORDING.hours * Time.HOUR))
                acceleratedSeconds = s.recordAcceleratedSeconds or 0
                startedAt = s.recordStartedAt or now
                break
            end
        end
    end
    if not endsAt then return end
    local remain = math.max(0, endsAt - now)
    SetLabelText("studio_task_remain", "剩余 " .. Time.FormatDuration(remain))
    if song and totalSeconds and totalSeconds > 0 then
        SetBarValue("studio_task_bar", Shared.TaskProgress(startedAt, totalSeconds, acceleratedSeconds, now))
    end
end

RefreshRoomScheduleLiveTexts = function()
    local now = ctx.GetDisplayNow()
    local roomId = nil
    if ctx.GetActiveRoom() == "practice" then
        roomId = Shared.ui.selectedPracticeRoomId or "practice_1"
    elseif ctx.GetActiveRoom() == "classroom" then
        roomId = "classroom"
    elseif ctx.GetActiveRoom() == "lounge" then
        roomId = ctx.EnsureSelectedLoungeRoom()
    end
    if not roomId then return end

    local schedule = GetSim().GetActiveRoomSchedule and GetSim():GetActiveRoomSchedule(roomId)
    if not schedule then return end
    local startedAt = tonumber(schedule.startedAt) or now
    local endsAt = tonumber(schedule.endsAt) or now
    local remain = math.max(0, endsAt - now)
    local remainHours = remain / Time.HOUR
    local remainText = remainHours >= 1
        and string.format("剩余 %.1f 小时", remainHours)
        or string.format("剩余 %d 分钟", math.max(1, math.ceil(remain / 60)))
    local totalSeconds = tonumber(schedule.totalSeconds) or math.max(1, endsAt - startedAt)
    local progress = Shared.TaskProgress(startedAt, totalSeconds, schedule.acceleratedSeconds, now)

    if schedule.kind == "rest" then
        SetLabelText("lounge_remain", remainText)
        SetBarValue("lounge_bar", progress)
        return
    end

    local release = schedule.releaseId and GetSim().state.releases[schedule.releaseId] or nil
    local label = remainText
    if schedule.prep and release then label = (release.title or "专辑筹备") .. " · " .. remainText end
    SetLabelText("room_train_remain", label)
    SetBarValue("room_train_bar", progress)
end

-- 房间升级进度就地刷新（房间信息栏的升级进度条 + 升级弹窗内的进度条）
RefreshRoomUpgradeLiveTexts = function()
    local now = ctx.GetDisplayNow()
    local sim = GetSim()
    local roomId = nil
    -- 升级弹窗打开时从 modal key 解析房间（弹窗可能从任意房间发起）
    local modalKey = ctx.GetActiveModalKey and ctx.GetActiveModalKey() or nil
    if modalKey and string.find(modalKey, "^room_upgrade_", 1) then
        roomId = string.sub(modalKey, #"room_upgrade_" + 1)
    elseif ctx.GetActiveRoom() == "practice" then
        roomId = Shared.ui.selectedPracticeRoomId or "practice_1"
    elseif ctx.GetActiveRoom() == "classroom" then
        roomId = "classroom"
    elseif ctx.GetActiveRoom() == "lounge" then
        roomId = ctx.EnsureSelectedLoungeRoom()
    else
        roomId = ctx.GetActiveRoom()
    end
    if not roomId then return end
    local info = sim.GetRoomUpgradeInfo and sim:GetRoomUpgradeInfo(roomId)
    if not info or not info.isUpgrading then return end
    local remain = math.max(0, (info.upgradeEndsAt or now) - now)
    local remainText = string.format("剩余 %s", Time.FormatDuration(remain))
    SetLabelText("room_upgrade_remain", remainText)
    SetBarValue("room_upgrade_bar", info.upgradeProgress)
    -- 升级弹窗内的进度展示（若打开）
    SetLabelText("room_upgrade_modal_remain", remainText)
    SetBarValue("room_upgrade_modal_bar", info.upgradeProgress)
end

RefreshModalLiveTexts = function()
    if not ctx.IsModalOpen() then return end
    -- 升级弹窗：升级中进度就地刷新；升级完成时刷新弹窗展示升级后效果
    if ctx.GetActiveModalKey() and string.find(ctx.GetActiveModalKey(), "^room_upgrade_") then
        local sim = GetSim()
        local roomId = string.sub(ctx.GetActiveModalKey(), #"room_upgrade_" + 1)
        local info = sim.GetRoomUpgradeInfo and sim:GetRoomUpgradeInfo(roomId)
        if info and not info.isUpgrading then
            -- 防抖：升级完成后只刷新一次（body/footer 会重新拉取最新状态）
            Shared.ui.roomUpgradeRefreshed = Shared.ui.roomUpgradeRefreshed or {}
            if not Shared.ui.roomUpgradeRefreshed[roomId] then
                Shared.ui.roomUpgradeRefreshed[roomId] = true
                if ctx.RefreshModal then ctx.RefreshModal() end
            end
            return
        end
        RefreshRoomUpgradeLiveTexts()
        return
    end
    -- 加速弹窗：剩余时间与进度条就地刷新
    if ctx.GetActiveModalKey() == "speed_up" then
        local info = M2Pages.GetSpeedUpProgress and M2Pages.GetSpeedUpProgress({ simulation = GetSim() }) or nil
        if info then
            SetLabelText("speedup_remain", "剩余 " .. Time.FormatDuration(info.remaining))
            SetBarValue("speedup_bar", info.progress)
        end
        return
    end
    -- 节目日程弹窗：live 节目剩余时间就地刷新 + 状态/事件变化时重建
    if ctx.GetActiveModalKey() == "show_schedule" then
        local now = ctx.GetDisplayNow()
        local release = GetSim().state.releases[Shared.ui.showScheduleReleaseId]
        local liveCount, bookedCount, eventCount = 0, 0, 0
        for _, show in ipairs((release and release.promo and release.promo.shows) or {}) do
            if show.status == "live" then
                liveCount = liveCount + 1
                -- 事件流统一在 show.live.events（live 状态下 live 表必然存在），变化即重建弹窗
                local streamEvents = (type(show.live) == "table" and show.live.events) or {}
                eventCount = eventCount + #streamEvents
                local remain = math.max(0, (show.liveEndsAt or now) - now)
                SetLabelText("show_live_remain_" .. tostring(show.id), Time.FormatDuration(remain))
            elseif show.status == "booked" then
                bookedCount = bookedCount + 1
            end
        end
        local seen = tostring(liveCount) .. ":" .. tostring(bookedCount) .. ":" .. tostring(eventCount)
        if seen ~= (Shared.ui.showScheduleSeen or "") then
            Shared.ui.showScheduleSeen = seen
            if ctx.RefreshModal then ctx.RefreshModal() end
        end
        return
    end
    -- 「活动进程」弹窗：演出结束后就地重建为结算视图（设计 §9.6，数据变化才重建）
    if ctx.GetActiveModalKey() == "show_live" then
        local show = Shared.ui and Shared.ui.showLiveContext or nil
        if show then
            local seen = Shared.ui.showLiveSeenDone
            if show.status ~= "live" and seen ~= show.id then
                -- 已结算才有数据；未结算的 done 兜底场次也直接切换（body 内按 result 判定）
                Shared.ui.showLiveSeenDone = show.id
                if ctx.RefreshModal then ctx.RefreshModal() end
            end
        end
        return
    end
    -- 主排行榜弹窗：竞争池/自身分数变化才重建（签名驱动，数据没变不重建、不闪烁）。
    -- 服务器仅在 realPool 指纹变化时主动推快照，故这里跟随快照刷新。
    if ctx.GetActiveModalKey() == "ranking_board" then
        local sim = GetSim()
        if sim.GetRankings then
            local signature = Shared.RankingBoardSignature(sim:GetRankings(), Shared.ui.rankBoardSeg)
            if signature ~= (Shared.ui.rankingBoardSeen or "") then
                if ctx.RefreshModal then ctx.RefreshModal() end
            end
        end
        return
    end
    if ctx.GetActiveModalKey() ~= "album_detail" then return end
    local now = ctx.GetDisplayNow()
    for _, song in pairs(GetSim().state.songs or {}) do
        local recText, recColor = Shared.SongRecordTag(song, now, COLORS)
        SetLabelText("album_rec_" .. tostring(song.id), recText, recColor)
        local mvText, mvColor = Shared.SongMvTag(song, now, COLORS)
        SetLabelText("album_mv_" .. tostring(song.id), mvText, mvColor)
    end
end

RefreshHudInPlace = function()
    if not ctx.GetUIRoot() then return false end
    local resources = GetSim():GetResources() or {}
    local badges = GetSim().GetHudBadges and GetSim():GetHudBadges() or {}
    local reportCount = (badges.pendingShows or 0) + (badges.endingSoon or 0) + (badges.demoReady or 0)
    local reportLabel = reportCount > 0 and ("报告 " .. tostring(reportCount)) or "报告"
    SetLabelText("hud_clock", GetSim():GetClockText())
    SetLabelText("hud_cash", ctx.FormatNumber(resources.cash))
    SetLabelText("hud_starlight", ctx.FormatNumber(resources.starlight or 0))
    SetLabelText("hud_fans", ctx.FormatNumber(resources.fans))
    SetLabelText("hud_inspiration", ctx.FormatNumber(resources.inspiration))
    -- 公司等级/评级徽章实时刷新（无奖牌时隐藏评级徽章）
    local growth = GetSim().GetCompanyGrowth and GetSim():GetCompanyGrowth() or nil
    if growth then
        SetLabelText("hud_company_level", "Lv." .. tostring(growth.level or 1))
        local ratingId = growth.rating or "none"
        local wrap = ctx.GetUIRoot() and ctx.GetUIRoot():FindById("hud_rating_badge_wrap")
        if wrap and wrap.SetVisible then
            wrap:SetVisible(ratingId ~= "none")
        end
        if ratingId ~= "none" then
            SetLabelText("hud_company_rating",
                COMPANY_RATING_SHORT[ratingId] or "金",
                COMPANY_RATING_COLORS[ratingId] or COMPANY_RATING_COLORS.gold)
        end
    end
    local report = ctx.GetUIRoot():FindById("hud_report")
    if report and report.SetText then
        report:SetText(reportLabel)
    end
    SetSig("hud", GetHudSignature())
    return true
end

ShouldRebuildForCurrentPage = function()
    if ctx.IsModalOpen() then return false end
    if ctx.GetActivePage() == "recruit" then
        return Sig("recruit") ~= GetRecruitListSignature()
    end
    if ctx.GetActivePage() == "groups" then
        return Sig("groups") ~= GetGroupsPageSignature()
    end
    if ctx.GetActivePage() == "rooms" or ctx.GetActivePage() == "lobby" then
        return Sig("rooms") ~= GetRoomsPageSignature()
    end
    if ctx.GetActivePage() == "rank" then
        return Sig("rank") ~= GetRankPageSignature()
    end
    if ctx.GetActivePage() == "produce" or ctx.GetActivePage() == "production" or ctx.GetActivePage() == "inventory" then
        return Sig("produce") ~= GetProducePageSignature()
    end
    if ctx.GetActivePage() == "report" then
        return Sig("report") ~= GetReportPageSignature()
    end
    if ctx.GetActivePage() == "weibo" then
        return Sig("weibo") ~= GetWeiboPageSignature()
    end
    return false
end

GetRecruitListSignature = function()
    local status = GetSim():GetRecruitmentStatus()
    local parts = {}
    for _, idol in ipairs(GetSim():GetIdols()) do
        table.insert(parts, tostring(idol.id))
    end
    local audition = status.audition
    if audition and audition.active then
        table.insert(parts, "audition:" .. tostring(audition.tier))
        for _, card in ipairs(audition.cards or {}) do
            local candidate = card.candidate or {}
            table.insert(parts, table.concat({
                tostring(candidate.id or candidate.name or ""),
                card.signed and "signed" or "",
                card.dismissed and "dismissed" or "",
            }, ":"))
        end
    end
    return table.concat(parts, "|")
end

GetGroupsPageSignature = function()
    local ui = Shared.ui
    local parts = {
        tostring(ui.groupsView or "list"),
        tostring(ui.selectedGroupId or ""),
    }
    -- 筹备中状态板的"曲目录音 / 主打 MV"进度随制作任务变化，需要触发重建
    for _, song in pairs(GetSim().state.songs or {}) do
        if song.state == "recording" or song.mvState == "shooting" or song.recordedAt or song.hasMv == true then
            table.insert(parts, "gmk:" .. tostring(song.id) .. ":" .. tostring(song.state) .. ":" .. tostring(song.mvState) .. ":" .. tostring(song.recordedAt ~= nil))
        end
    end
    for _, group in ipairs(GetSim():GetGroups()) do
        local release = GetSim():GetActiveRelease(group.id)
        local prepBucket = 0
        if release and release.state == "preparing" then
            prepBucket = math.floor((((release.prep and release.prep.vocal) or 0) + ((release.prep and release.prep.dance) or 0)) / 10)
        end
        table.insert(parts, table.concat({
            tostring(group.id),
            tostring(group.name or ""),
            tostring(group.form or ""),
            tostring(group.groupStyle or ""),
            tostring(group.debuted and 1 or 0),
            tostring(#(group.memberIds or {})),
            release and tostring(release.id) or "",
            release and tostring(release.state) or "",
            tostring(prepBucket),
        }, ":"))
        if ui.groupsView == "detail" and ui.selectedGroupId == group.id then
            for _, schedule in ipairs(GetSim().state.schedules or {}) do
                if schedule.groupId == group.id and (schedule.endsAt or 0) > (GetSim().state.now or 0) then
                    table.insert(parts, table.concat({
                        tostring(schedule.id or ""),
                        tostring(schedule.activityId or schedule.kind or ""),
                    }, ":"))
                end
            end
            -- 回归期节目表：报名/取消/开演/结算/随机事件滚动都触发详情页重建
            if release and release.promo then
                local stage = release.promo.stage or {}
                table.insert(parts, table.concat({
                    "shows",
                    tostring(stage.sessions or 0),
                    tostring(stage.numberOnes or 0),
                    tostring(stage.heat or 0),
                }, ":"))
                for _, show in ipairs(release.promo.shows or {}) do
                    table.insert(parts, table.concat({
                        tostring(show.id or ""),
                        tostring(show.status or ""),
                        tostring(#(show.events or {})),
                        tostring((show.result and show.result.score) or ""),
                    }, ":"))
                end
            end
        end
    end
    return table.concat(parts, "|")
end

GetHudSignature = function()
    local resources = GetSim():GetResources() or {}
    local badges = GetSim().GetHudBadges and GetSim():GetHudBadges() or {}
    return table.concat({
        GetSim():GetClockText() or "",
        ctx.FormatNumber(resources.cash),
        ctx.FormatNumber(resources.starlight or 0),
        ctx.FormatNumber(resources.fans),
        ctx.FormatNumber(resources.inspiration),
        tostring((badges.pendingShows or 0) + (badges.endingSoon or 0) + (badges.demoReady or 0)),
    }, "|")
end

GetRoomsPageSignature = function()
    local parts = {
        tostring(ctx.GetActiveRoom() or ""),
        tostring(Shared.ui.selectedPracticeRoomId or ""),
        tostring(Shared.ui.selectedLoungeRoomId or ""),
        tostring(#ctx.GetPracticeRooms()),
        tostring(#ctx.GetLoungeRooms()),
        tostring(Shared.ui.studioSubTab or "record"),
    }
    -- 福利 / 奖励信箱角标数变化（可领取→已领取）需要重建入口按钮显隐与数字
    local sim = GetSim()
    if sim.GetWelfareInfo then
        local ok, wInfo = pcall(function() return sim:GetWelfareInfo() end)
        parts[#parts + 1] = "wf:" .. tostring(ok and wInfo and wInfo.claimable or 0)
    end
    if sim.GetRewardMailPending then
        local ok, pending = pcall(function() return sim:GetRewardMailPending() end)
        parts[#parts + 1] = "rm:" .. tostring(ok and pending and pending.count or 0)
    end
    -- 房间升级状态（升级开始/完成/加速后目标变化）触发整页重建
    for _, room in pairs((GetSim().state.rooms or {})) do
        if type(room) == "table" and room.upgrade then
            table.insert(parts, table.concat({
                "up:" .. tostring(room.upgrade.targetLevel or ""),
                tostring(room.upgrade.endsAt or ""),
            }, ":"))
        end
    end
    -- 制作室子页签的状态文案（录音中/拍摄中/空闲）随制作任务变化，需要触发重建
    for _, song in pairs(GetSim().state.songs or {}) do
        if song.state == "recording" or song.mvState == "shooting" then
            table.insert(parts, "mk:" .. tostring(song.id) .. ":" .. tostring(song.state) .. ":" .. tostring(song.mvState))
        end
    end
    for _, schedule in ipairs(GetSim().state.schedules or {}) do
        table.insert(parts, table.concat({
            tostring(schedule.id or ""),
            tostring(schedule.kind or ""),
            tostring(schedule.roomId or ""),
            tostring(schedule.activityId or ""),
            tostring(schedule.groupId or ""),
        }, ":"))
    end
    return table.concat(parts, "|")
end

GetRankPageSignature = function()
    local sim = GetSim()
    local parts = {
        tostring(Shared.ui.rankSeg or "daily"),
        tostring(Time.Weekday(sim.state.now)),
    }
    -- 综艺/电台每节目每日名额状态变化触发活动页重建（标签在「可参加/后可参加」间切换）；
    -- 按节目枚举今日已参加的综艺/电台，签名排序保证稳定（数据没变不重建）
    local pageNow = sim.state.now
    local todayKey = Time.DayKey(pageNow)
    local varietyUsed = {}
    local function markVarietyShow(show)
        if not show or show.status == "open" then return end
        if not show.category or show.category == "music_show" then return end
        if Time.DayKey(show.startAt or pageNow) ~= todayKey then return end
        varietyUsed[tostring(show.programId or show.defId or "")] = true
    end
    for _, show in ipairs(sim.state.activityShows or {}) do markVarietyShow(show) end
    for _, release in pairs(sim.state.releases or {}) do
        for _, show in ipairs((release.promo and release.promo.shows) or {}) do
            markVarietyShow(show)
        end
    end
    local usedIds = {}
    for pid in pairs(varietyUsed) do table.insert(usedIds, pid) end
    table.sort(usedIds)
    for _, pid in ipairs(usedIds) do
        table.insert(parts, "vused:" .. pid .. ":" .. todayKey)
    end
    if #usedIds > 0 then
        -- 重置倒计时按 5 分钟粒度进签名，让「X小时X分后可参加」文案保持新鲜
        local remainToReset = math.max(0, Time.DayStart(pageNow) + Time.DAY - pageNow)
        table.insert(parts, "reset_in_" .. tostring(math.floor(remainToReset / 300)))
    end
    -- 活动页节目表逐场状态：booked→live→done 推进、事件滚动、结算完成都触发重建，
    -- 否则页签角标/状态文案滞留（不依赖报名回调等调用顺序兜底）
    for _, show in ipairs(sim.state.activityShows or {}) do
        table.insert(parts, table.concat({
            "as:" .. tostring(show.id or ""),
            tostring(show.status or ""),
            tostring(#((type(show.live) == "table" and show.live.events) or {})),
            tostring((show.result and show.result.score) or ""),
        }, ":"))
    end
    for _, release in pairs(GetSim().state.releases or {}) do
        if release.state == "published" then
            table.insert(parts, tostring(release.id) .. ":" .. tostring(release.state))
        end
    end
    -- 日常活动档期变化也触发活动页刷新
    for _, schedule in ipairs(GetSim().state.schedules or {}) do
        if schedule.kind == "activity" then
            table.insert(parts, table.concat({
                tostring(schedule.id or ""),
                tostring(schedule.activityId or ""),
                tostring(schedule.groupId or ""),
                tostring(schedule.endsAt or ""),
            }, ":"))
        end
    end
    return table.concat(parts, "|")
end

GetProducePageSignature = function()
    local parts = { tostring(Shared.ui.produceSeg or "library") }
    for _, song in pairs(GetSim().state.songs or {}) do
        table.insert(parts, table.concat({
            tostring(song.id or ""),
            tostring(song.state or ""),
            tostring(song.tier or ""),
        }, ":"))
    end
    for _, album in pairs(GetSim().state.albums or {}) do
        table.insert(parts, table.concat({
            tostring(album.id or ""),
            tostring(album.state or ""),
            tostring(album.groupId or ""),
        }, ":"))
    end
    for _, staff in pairs(GetSim().state.staff or {}) do
        table.insert(parts, table.concat({
            tostring(staff.id or ""),
            tostring(staff.state or ""),
            -- 发现词条后快照只变 dailyTagUsed/Limit：入签名才能触发制作页重建，
            -- 否则员工卡片「词条产出N/M」在弹窗关闭后一直显示旧值。
            tostring(staff.dailyTagUsed or 0),
            tostring(staff.dailyTagLimit or 0),
        }, ":"))
    end
    return table.concat(parts, "|")
end

GetReportPageSignature = function()
    local report = GetSim().GetReport and GetSim():GetReport() or {}
    local parts = {}
    for _, item in ipairs(report.items or {}) do
        table.insert(parts, table.concat({
            tostring(item.kind or item.type or ""),
            tostring(item.releaseId or item.groupId or item.title or ""),
            tostring(item.endingSoon and 1 or 0),
            tostring(item.pendingShows or 0),
            tostring(item.bookedShows or 0),
        }, ":"))
    end
    -- 回归档案已下线：不再遍历历史回归触发重建
    return table.concat(parts, "|")
end

GetWeiboPageSignature = function()
    local parts = {}
    -- 只包含「排序后的热搜条目序列」：热度等比衰减不改变相对顺序，
    -- 因此微衰减不会触发重建；只有进榜/出榜/排名变化才需要重建
    local hot = GetSim().GetWeiboHot and GetSim():GetWeiboHot() or {}
    for _, item in ipairs(hot) do
        table.insert(parts, "h:" .. tostring(item.id))
    end
    table.insert(parts, "seg:" .. tostring(Shared.ui.weiboSeg or "trend"))
    local posts = GetSim().GetWeiboPosts and GetSim():GetWeiboPosts() or {}
    for _, post in ipairs(posts) do
        table.insert(parts, "p:" .. tostring(post.id) .. ":" .. tostring(#(post.comments or {})))
    end
    return table.concat(parts, "|")
end

RefreshLiveTexts = function()
    if not ctx.GetUIRoot() then return end
    if GetHudSignature() ~= Sig("hud") then
        RefreshHudInPlace()
    end
    if ctx.GetActivePage() == "rooms" or ctx.GetActivePage() == "lobby" then
        RefreshStudioLiveTexts()
        RefreshRoomScheduleLiveTexts()
        RefreshRoomUpgradeLiveTexts()
    end
    if ctx.GetActivePage() == "groups" then
        -- 组合页筹备状态板的曲目录音/MV 双标签就地刷新（倒计时与完成态）
        for _, song in pairs(GetSim().state.songs or {}) do
            if song.state == "recording" or song.mvState == "shooting" or song.recordedAt or song.hasMv == true then
                local now = ctx.GetDisplayNow()
                local recText, recColor = Shared.SongRecordTag(song, now, COLORS)
                SetLabelText("group_rec_" .. tostring(song.id), recText, recColor)
                local mvText, mvColor = Shared.SongMvTag(song, now, COLORS)
                SetLabelText("group_mv_" .. tostring(song.id), mvText, mvColor)
            end
        end
        for _, group in ipairs(GetSim():GetGroups()) do
            local release = GetSim():GetActiveRelease(group.id)
            local status = nil
            if release then
                if release.state == "preparing" then
                    local vocal = (release.prep and release.prep.vocal) or 0
                    local dance = (release.prep and release.prep.dance) or 0
                    status = string.format("发行筹备 %.0f%%", (vocal + dance) / 2)
                elseif release.state == "published" then
                    local remain = math.max(0, (release.windowEndsAt or GetSim().state.now) - GetSim().state.now)
                    status = "回归期 · 剩 " .. Time.FormatDuration(remain)
                    SetLabelText("group_remain", "回归中 · 剩余 " .. Time.FormatDuration(remain))
                    local promo = release.promo or { sales = {} }
                    SetLabelText("group_live_remain", string.format("剩余 %s · 销量 %s · 收入 %s",
                        Time.FormatDuration(remain),
                        ctx.FormatNumber((promo.sales and promo.sales.units) or 0),
                        ctx.FormatNumber((promo.sales and promo.sales.revenue) or 0)))
                end
            end
            if status then
                SetLabelText("group_card_status_" .. tostring(group.id), status)
            end
            SetLabelText("group_card_fans_" .. tostring(group.id), "粉丝  " .. ctx.FormatNumber(group.groupFans))
        end
    elseif ctx.GetActivePage() == "produce" or ctx.GetActivePage() == "production" or ctx.GetActivePage() == "inventory" then
        -- 员工培训状态变化：整页重建（确保培训进度行出现/消失）
        if Shared.ui.staffTrainChanged then
            Shared.ui.staffTrainChanged = false
            ctx.Rebuild()
            return
        end
        local soonest, left
        local displayNow = ctx.GetDisplayNow()
        -- 就地刷新培训进度与剩余时间
        local trainCatalogs = require("IdolCompany.Data.Catalogs")
        for _, staff in pairs(GetSim().state.staff or {}) do
            if staff.trainEndsAt and staff.trainStartedAt then
                if staff.trainEndsAt <= displayNow then
                    Shared.ui.staffTrainChanged = true
                else
                    local trainDef = trainCatalogs.STAFF_TRAINING[staff.trainKind]
                    local trainTotal = math.max(1, (trainDef and trainDef.hours or 2) * Time.HOUR)
                    local remain = math.max(0, staff.trainEndsAt - displayNow)
                    local elapsed = math.max(0, displayNow - (staff.trainStartedAt or (staff.trainEndsAt - trainTotal)))
                    local progress = math.max(0, math.min(1, elapsed / trainTotal))
                    SetBarWidth("staff_train_bar_" .. tostring(staff.id), progress)
                    SetLabelText("staff_train_remain_" .. tostring(staff.id), "培训中 · 剩余 " .. Time.FormatDuration(remain))
                end
            end
        end
        for _, song in pairs(GetSim().state.songs or {}) do
            if song.state == "producing" and song.produceEndsAt then
                local remain = math.max(0, song.produceEndsAt - displayNow)
                if not left or remain < left then
                    soonest = song
                    left = remain
                end
            end
        end
        if left then
            SetLabelText("produce_remain", Time.FormatDuration(left))
        end
    elseif ctx.GetActivePage() == "report" then
        local report = GetSim().GetReport and GetSim():GetReport() or {}
        for _, item in ipairs(report.items or {}) do
            if item.remainSeconds then
                SetLabelText("report_remain_" .. tostring(item.releaseId or item.title or ""),
                    string.format("回归中 · 销量 %s · 剩余 %s",
                        item.sales or 0,
                        Time.FormatDuration(item.remainSeconds or 0)))
            end
        end
    end
end

    local M = {}
    M.SetLabelText = SetLabelText
    M.SetBarValue = SetBarValue
    M.SetBarWidth = SetBarWidth
    M.RefreshStudioLiveTexts = RefreshStudioLiveTexts
    M.RefreshRoomScheduleLiveTexts = RefreshRoomScheduleLiveTexts
    M.RefreshRoomUpgradeLiveTexts = RefreshRoomUpgradeLiveTexts
    M.RefreshModalLiveTexts = RefreshModalLiveTexts
    M.RefreshHudInPlace = RefreshHudInPlace
    M.ShouldRebuildForCurrentPage = ShouldRebuildForCurrentPage
    M.GetRecruitListSignature = GetRecruitListSignature
    M.GetGroupsPageSignature = GetGroupsPageSignature
    M.GetHudSignature = GetHudSignature
    M.GetRoomsPageSignature = GetRoomsPageSignature
    M.GetRankPageSignature = GetRankPageSignature
    M.GetProducePageSignature = GetProducePageSignature
    M.GetReportPageSignature = GetReportPageSignature
    M.GetWeiboPageSignature = GetWeiboPageSignature
    M.RefreshLiveTexts = RefreshLiveTexts
    M.SetPageSignature = SetSig
    return M
end

return MainRefresh
