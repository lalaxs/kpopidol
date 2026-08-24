--[[
  CompanyService — 开局、日切、调试倍速、资金摘要
]]

local Schema = require("IdolCompany.Data.Schema")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")

local CompanyService = {}

function CompanyService.BootstrapNewGame(sim, payload)
    payload = payload or {}
    -- 新档默认正式开局（情绪按等级解锁）；调试种子需显式传入 debugSeed = true
    local debugSeed = payload.debugSeed == true
    local name = sim.state and sim.state.name or "LUMEN 方块娱乐"
    if sim.playerProfile and sim.playerProfile.company and sim.playerProfile.company.name then
        name = sim.playerProfile.company.name
    end
    if debugSeed then
        sim.state = Schema.CreateDebugSeedState({ name = name })
    else
        -- 正式开局：2 练习生 + 1 制作人，无赠曲
        if Schema.CreateOfficialStartState then
            sim.state = Schema.CreateOfficialStartState({ name = name })
        else
            sim.state = Schema.CreateEmptyState({ name = name, debugSeed = false })
        end
        Shared.PushNotice(sim.state, "正式开局：资金偏紧。招募 → 建团 → 制作 → 准备发行 → 手动公开。")
    end
    -- 加速券开局礼包：四种券各 2 张（挂机任务可用加速弹窗消耗）
    local SpeedUpService = require("IdolCompany.Domain.SpeedUpService")
    SpeedUpService.GrantStarter(sim)
    sim:_SyncLegacyViews()
    return Shared.Ok(debugSeed and "已创建调试种子新档" or "已创建正式新档", sim.state)
end

function CompanyService.SwitchStartMode(sim, payload)
    payload = payload or {}
    local debugSeed = payload.debugSeed == true
    return CompanyService.BootstrapNewGame(sim, { debugSeed = debugSeed })
end

function CompanyService.SetDebugSpeed(sim, payload)
    payload = payload or {}
    local mul = tonumber(payload.mul) or 1
    mul = MathUtil.Clamp(mul, 1, 3600)
    sim.state.debugSpeed = mul
    return Shared.Ok("调试倍速 ×" .. tostring(mul))
end

function CompanyService.DebugEnsureGroup(sim, payload)
    payload = payload or {}
    local existing = Shared.GetGroupList(sim.state)
    if #existing > 0 then
        return Shared.Ok("已有组合：" .. existing[1].name, existing[1])
    end
    local idols = Shared.GetIdolList(sim.state)
    if #idols < 1 then return Shared.Fail("没有可入团的练习生") end
    local count = math.min(5, math.max(1, tonumber(payload.count) or math.min(4, #idols)))
    local memberIds = {}
    local roles = {}
    local fallbackRoles = { "leader", "main_vocal", "main_dance", "center", "visual" }
    for i = 1, count do
        table.insert(memberIds, idols[i].id)
        roles[idols[i].id] = fallbackRoles[i] or "sub_vocal"
    end
    return sim:CreateGroup({
        name = payload.name or "LUMEN ONE",
        memberIds = memberIds,
        groupStyle = payload.groupStyle or "pure",
        roles = roles,
    })
end

function CompanyService.DebugSetCompanyLevel(sim, payload)
    payload = payload or {}
    if not sim.state.flags.debugSeed and not payload.force then
        return Shared.Fail("仅调试种子可用 DebugSetCompanyLevel")
    end
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    local c = CompanyGrowthService.NormalizeState(sim)
    local level = MathUtil.Clamp(tonumber(payload.level) or 1, 1, Catalogs.COMPANY_MAX_LEVEL)
    c.level = level
    c.exp = 0
    Shared.PushNotice(sim.state, string.format("调试：公司等级设为 Lv.%d", level))
    sim:_SyncLegacyViews()
    return Shared.Ok("公司等级已设为 Lv." .. tostring(level), c)
end

--- 调试：一键满级。公司满级、五房间满级、员工满级满属性、
--- 偶像属性全满状态全恢复、资源给足、消耗轴词条给满（情绪留待玩家自行解锁）。
function CompanyService.DebugMaxEverything(sim, payload)
    payload = payload or {}
    local state = sim.state

    -- 公司满级（30）并升为金色评级
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    local c = CompanyGrowthService.NormalizeState(sim)
    c.level = Catalogs.COMPANY_MAX_LEVEL
    c.exp = 0
    c.rating = "gold"
    c.lastRating = "gold"

    -- 五房间升满
    local RoomService = require("IdolCompany.Domain.RoomService")
    local rooms = RoomService.NormalizeState(sim)
    for _, roomKey in ipairs({ "office", "practice", "studio", "lounge", "classroom" }) do
        local room = rooms[roomKey]
        if room then
            room.level = Catalogs.MaxRoomLevel(roomKey)
        end
    end

    -- 员工满级满属性
    local staffMax = Catalogs.STAFF_MAX_LEVEL or 20
    for _, staff in pairs(state.staff or {}) do
        staff.level = staffMax
        staff.exp = 0
        staff.attrs = Schema.NormalizeStaffAttrs({ arrange = 99, melody = 99, lyric = 99 }, staff.job)
        staff.busySongId = nil
        staff.trainEndsAt = nil
        staff.trainKind = nil
        staff.dailyTagLimit = Schema.StaffDailyTagLimit(staff)
        staff.dailySalary = Schema.CalcStaffSalary(staff.job, staff.level, staff.attrs)
    end

    -- 偶像属性全满、状态全恢复
    for _, idol in pairs(state.idols or {}) do
        for key in pairs(idol.stats or {}) do
            idol.stats[key] = 99
        end
        idol.condition = {
            health = 100,
            mood = 100,
            stamina = 100,
            injuryUntil = nil,
        }
        idol.busySongId = nil
        if idol.status ~= "retired" then
            idol.status = "idle"
        end
    end

    -- 资源给足
    state.resources.cash = math.max(state.resources.cash or 0, 100000000)
    state.resources.inspiration = 9999
    state.resources.starlight = 999

    -- 词条：消耗轴给足次数；情绪不自动解锁，留给玩家自己花资金解锁
    for _, axis in ipairs({ "genre", "theme", "texture" }) do
        for _, def in ipairs(Catalogs.TagPool(axis) or {}) do
            Schema.AddConsumableTag(state.tags, axis, def)
            Schema.AddConsumableTag(state.tags, axis, def)
        end
    end

    Shared.PushNotice(state, "调试：一键满级（公司/房间/员工/偶像/词条/资源）")
    sim:_SyncLegacyViews()
    return Shared.Ok("已一键满级", {
        companyLevel = c.level,
        cash = state.resources.cash,
        inspiration = state.resources.inspiration,
    })
end

function CompanyService.DebugAddPrep(sim, payload)
    payload = payload or {}
    local release = payload.releaseId and sim.state.releases[payload.releaseId] or nil
    if not release then
        for _, item in pairs(sim.state.releases) do
            if item.state == "preparing" then release = item break end
        end
    end
    if not release or release.state ~= "preparing" then
        return Shared.Fail("没有筹备中的发行计划")
    end
    local add = tonumber(payload.amount) or 40
    release.prep.vocal = MathUtil.Clamp((release.prep.vocal or 0) + add, 0, 100)
    release.prep.dance = MathUtil.Clamp((release.prep.dance or 0) + add, 0, 100)
    local titleSong = release.titleSongId and sim.state.songs[release.titleSongId]
    if titleSong then
        titleSong.hasMv = true
        titleSong.mvState = "ready"
        titleSong.mvEndsAt = nil
        titleSong.mvShotAt = titleSong.mvShotAt or sim.state.now
    end
    Shared.PushNotice(sim.state, string.format("调试：演唱训练筹备 %.0f / 舞蹈筹备 %.0f（均值 %.0f）",
        release.prep.vocal, release.prep.dance, Shared.PrepAverage(release)))
    sim:_SyncLegacyViews()
    return Shared.Ok("筹备已增加", release)
end

--- 调试：立即完成所有制作中的专辑（assembling → library）。
function CompanyService.DebugFinishAlbum(sim, payload)
    payload = payload or {}
    local count = 0
    for _, album in pairs(sim.state.albums or {}) do
        if album.state == "assembling" then
            album.assembleEndsAt = sim.state.now -- 立即到期
            count = count + 1
        end
    end
    if count > 0 then
        local AlbumService = require("IdolCompany.Domain.AlbumService")
        AlbumService.AdvanceAssembling(sim)
    end
    Shared.PushNotice(sim.state, count > 0
        and ("调试：已完成 " .. count .. " 张专辑制作，入库。")
        or "调试：没有制作中的专辑。")
    sim:_SyncLegacyViews()
    return Shared.Ok("专辑制作已跳过", { count = count })
end

--- 调试：立即完成所有拍摄中的 MV（shooting → ready）。
function CompanyService.DebugFinishMusicVideo(sim, payload)
    payload = payload or {}
    local count = 0
    for _, song in pairs(sim.state.songs or {}) do
        if song.mvState == "shooting" then
            song.mvEndsAt = sim.state.now -- 立即到期
            count = count + 1
        end
    end
    if count > 0 then
        local SongLibraryService = require("IdolCompany.Domain.SongLibraryService")
        SongLibraryService.AdvanceMusicVideo(sim)
    end
    Shared.PushNotice(sim.state, count > 0
        and ("调试：已完成 " .. count .. " 首 MV 拍摄。")
        or "调试：没有拍摄中的 MV。")
    sim:_SyncLegacyViews()
    return Shared.Ok("MV 拍摄已跳过", { count = count })
end

--- 调试：立即完成所有制作中的歌曲（producing → demo_ready）。
function CompanyService.DebugFinishSongProduction(sim, payload)
    payload = payload or {}
    local count = 0
    for _, song in pairs(sim.state.songs or {}) do
        if song.state == "producing" then
            song.produceEndsAt = sim.state.now -- 立即到期
            count = count + 1
        end
    end
    if count > 0 then
        local ProductionService = require("IdolCompany.Domain.ProductionService")
        ProductionService.AdvanceProducing(sim)
    end
    Shared.PushNotice(sim.state, count > 0
        and ("调试：已完成 " .. count .. " 首歌曲制作，进入 demo 就绪。")
        or "调试：没有制作中的歌曲。")
    sim:_SyncLegacyViews()
    return Shared.Ok("歌曲制作已跳过", { count = count })
end

--- 调试：一键增加大量资金。
function CompanyService.DebugAddCash(sim, payload)
    payload = payload or {}
    local amount = tonumber(payload.amount) or 1000000
    sim.state.resources.cash = sim.state.resources.cash + amount
    Shared.PushNotice(sim.state, "调试：资金 +" .. tostring(amount) .. "（当前 " .. tostring(sim.state.resources.cash) .. "）")
    sim:_SyncLegacyViews()
    return Shared.Ok("资金已增加", { cash = sim.state.resources.cash })
end

function CompanyService.DayRollover(sim, dayKey)
    local state = sim.state
    local payroll = 0
    for _, idol in pairs(state.idols) do
        -- 已退圈成员不再支付日薪
        if idol.status ~= "retired" then payroll = payroll + (idol.dailySalary or 0) end
    end
    for _, staff in pairs(state.staff) do payroll = payroll + (staff.dailySalary or 0) end
    for _, teacher in pairs(state.teachers) do payroll = payroll + (teacher.dailySalary or 0) end
    -- 归档昨日经营报告（涨粉 / 日薪支出），办公室「公司概况」展示；
    -- 此时 state.dayKey 仍是上一日，dayStats 累积的是上一日全天的涨粉
    state.dailyReports = state.dailyReports or {}
    local dayStats = state.dayStats or {}
    state.dailyReports[state.dayKey] = {
        dayKey = state.dayKey,
        payrollPaid = payroll,
        fanGain = dayStats.fanGain or 0,
        fanGainBySource = dayStats.fanGainBySource or {},
    }
    state.dayStats = { fanGain = 0, fanGainBySource = {} }
    state.resources.cash = state.resources.cash - payroll
    for _, staff in pairs(state.staff) do
        staff.dailyTagUsed = 0
    end
    -- 黑粉每日自然衰减（负面事件热度随时间消退，约 34 天减半）
    local haterDecay = Catalogs.HATER.decayPerDay or 0.98
    for _, idol in pairs(state.idols) do
        if (idol.haters or 0) > 0 then
            idol.haters = math.max(0, MathUtil.Round((idol.haters or 0) * haterDecay))
        end
    end
    -- 粉丝每日自然衰减（热度消退）：个人粉 + 团粉盘按比例缓慢流失，长期不运营粉丝会掉
    local fanDecay = (Catalogs.FAN_GROWTH and Catalogs.FAN_GROWTH.decayPerDay) or 0
    if fanDecay > 0 then
        local keep = 1 - fanDecay
        for _, idol in pairs(state.idols) do
            if (idol.casualFans or 0) > 0 or (idol.loyalFans or 0) > 0 then
                idol.casualFans = math.max(0, MathUtil.Round((idol.casualFans or 0) * keep))
                idol.loyalFans = math.max(0, MathUtil.Round((idol.loyalFans or 0) * keep))
                idol.personalFans = (idol.casualFans or 0) + (idol.loyalFans or 0)
            end
        end
        for _, group in pairs(state.groups or {}) do
            if (group.dedicatedFans or 0) > 0 then
                group.dedicatedFans = math.max(0, MathUtil.Round((group.dedicatedFans or 0) * keep))
            end
        end
        Shared.SyncCompanyFans(sim)
    end
    state.dayKey = dayKey
    -- 跨自然周时：先结算公司评级（用本周舞台分），再重置周舞台
    local weekKey = Time.WeekKey(state.now)
    state.rankings = state.rankings or { weeklyStage = 0, weekKey = weekKey, npc = {} }
    if state.rankings.weekKey ~= weekKey then
        local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
        CompanyGrowthService.SettleWeekly(sim)
        state.rankings.weekKey = weekKey
        state.rankings.weeklyStage = 0
        for _, npc in ipairs(state.rankings.npc or {}) do
            npc.weeklyStage = math.random(20, 80)
            npc.fans = MathUtil.Round((npc.fans or 1000) * (1 + math.random(-2, 4) / 100))
            npc.promoScore = math.random(80, 320)
        end
        Shared.PushNotice(state, "新的一周：周舞台分已重置")
    end
    Shared.PushNotice(state, string.format("日切：已扣日薪 %s，资金 %s", MathUtil.Round(payroll), MathUtil.Round(state.resources.cash)))
end

function CompanyService.GetFinancialSummary(sim)
    local payroll = 0
    for _, idol in pairs(sim.state.idols) do
        if idol.status ~= "retired" then payroll = payroll + (idol.dailySalary or 0) end
    end
    for _, staff in pairs(sim.state.staff) do payroll = payroll + (staff.dailySalary or 0) end
    for _, teacher in pairs(sim.state.teachers) do payroll = payroll + (teacher.dailySalary or 0) end
    local cash = sim.state.resources.cash
    local safetyLine = payroll * 3
    return {
        cash = cash,
        fans = sim.state.resources.fans,
        inspiration = sim.state.resources.inspiration,
        dailyPayroll = payroll,
        payroll = payroll,
        overhead = 0,
        dailyFixedCost = payroll,
        safetyLine = safetyLine,
        projectedDays = payroll > 0 and MathUtil.Round(math.max(0, cash) / payroll) or 99,
        isBelowSafetyLine = cash < safetyLine,
    }
end

function CompanyService.GetCompanyAlerts(sim)
    local alerts = {}
    if sim.state.resources.cash < 0 then
        table.insert(alerts, "资金为负：不停工，但请尽快通过宣发回血")
    end
    for _, release in pairs(sim.state.releases) do
        if release.state == "preparing" and Shared.PrepAverage(release) < 40 then
            table.insert(alerts, "《" .. release.title .. "》筹备中，均值未达 40%")
        end
    end
    return alerts
end


function CompanyService.AdvanceIdleRecovery(sim, hours)
    -- 设计规则：体力/心情唯一恢复途径是休息日程（见 PracticeService.AdvanceSchedules），
    -- 空闲状态不自动恢复；健康只降不升，仅靠后期道具恢复。
    -- 此处仅维护空闲状态标记与伤病到期清理。
    local state = sim.state
    for _, idol in pairs(state.idols) do
        if idol.status ~= "retired" then
            if idol.condition.injuryUntil and state.now >= idol.condition.injuryUntil then
                idol.condition.injuryUntil = nil
                idol.status = "idle"
            end
            local busy = false
            for _, schedule in ipairs(state.schedules) do
                if schedule.endsAt > state.now then
                    for _, idolId in ipairs(schedule.idolIds or {}) do
                        if idolId == idol.id then busy = true end
                    end
                end
            end
            if not busy and not idol.condition.injuryUntil then
                idol.status = "idle"
            end
        end
    end
end

return CompanyService
