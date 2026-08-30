--[[
  PromotionService — 回归期宣发：被动销量、粉丝增长、结束总结
  节目表（打歌/综艺/电台）已移除，回归期 = 纯被动销量 + 销量带粉 + 微博氛围。
]]

local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")
-- 场次竞争榜由 ShowService 提供（ShowService 不反向依赖本模块，无循环引用）
local ShowService = require("IdolCompany.Domain.ShowService")

local PromotionService = {}

--- 未结算场次的竞争榜预估（已报名未开演 / 旧档已结算但缺榜兜底）。
--- 开演结算后 ShowService.SettleShow 会把真实榜单写入 show.result.ranking。
---@param sim table 经营模拟上下文
---@param show table 场次数据
---@param opts? table { score?, numberOne?, groupName?, companyName? }
---@return table { board = {rank, name, company, score, me} 列表 }
function PromotionService.BuildShowRanking(sim, show, opts)
    opts = opts or {}
    if type(show) ~= "table" then return { board = {} } end
    local groupName = opts.groupName
    if not groupName or groupName == "" then groupName = "我方组合" end
    local companyName = opts.companyName
    if not companyName or companyName == "" then
        companyName = (sim and sim.state and sim.state.name) or ""
    end
    -- 已报名未开演：opts.score 缺省 → BuildStageBoard 按基准中位给出预估位次；
    -- 旧档已结算但缺榜：opts.score 为保存的当场分 → 还原真实位次。
    local board = ShowService.BuildStageBoard(sim, show, {
        myScore = tonumber(opts.score),
        groupName = groupName,
        companyName = companyName,
    })
    return { board = board }
end

function PromotionService.CollectEligibleAlbums(sim, groupId)
    local albums = {}
    for _, album in pairs(sim.state.albums or {}) do
        if album.groupId == groupId and (album.state == "library" or album.state == "releasing") then table.insert(albums, album) end
    end
    return albums
end

function PromotionService.ProgramIdOf(show)
    return show and (show.programId or show.catalogId or show.defId or show.id)
end

function PromotionService.GetProgramBookings(sim, programId)
    local result = {}
    for _, release in pairs(sim.state.releases or {}) do
        for _, show in ipairs((release.promo and release.promo.shows) or {}) do
            if PromotionService.ProgramIdOf(show) == programId
                and (show.status == "booked" or show.status == "live") then
                table.insert(result, {
                    releaseId = release.id,
                    showId = show.id,
                    status = show.status,
                    groupName = release.groupId and sim.state.groups[release.groupId]
                        and sim.state.groups[release.groupId].name or "组合",
                    startAt = show.startAt,
                    weekday = Time.Weekday(show.startAt or sim.state.now),
                    slotLabel = show.slotLabel or "场次",
                })
            end
        end
    end
    for _, show in ipairs((sim.state.activityShows or {})) do
        if show.programId == programId and (show.status == "booked" or show.status == "live") then
            local group = show.groupId and sim.state.groups[show.groupId] or nil
            -- 综艺/电台支持单人参加：报名名单只有 1 人时附带成员名供展示
            local memberIds = show.memberIds or {}
            local memberName
            if #memberIds == 1 then
                local idol = sim.state.idols and sim.state.idols[memberIds[1]]
                memberName = idol and idol.name or nil
            end
            table.insert(result, {
                activityShowId = show.id,
                status = show.status,
                groupName = group and group.name or "组合",
                memberName = memberName,
                startAt = show.startAt,
                weekday = Time.Weekday(show.startAt or sim.state.now),
                slotLabel = show.slotLabel or "场次",
            })
        end
    end
    table.sort(result, function(a, b) return (a.startAt or 0) < (b.startAt or 0) end)
    return result
end

local function ProgramWeekdays(program)
    if not program then return {} end
    if program.weekdays and #program.weekdays > 0 then return program.weekdays end
    if program.weekday ~= nil then return { program.weekday } end
    return {}
end

--- 是否开放指定星期：电台/综艺未配置星期即每天开放（与活动页场次调度规则一致）
local function OpensOn(program, wd, weekdays)
    if #weekdays == 0 then
        return program ~= nil and program.category ~= nil and program.category ~= "music_show"
    end
    for _, weekday in ipairs(weekdays) do
        if weekday == wd then return true end
    end
    return false
end

local function ProgramSlots(program)
    return Catalogs.ProgramSlots(program) or Catalogs.SHOW_SLOTS
end

function PromotionService.NextOccurrence(program, now)
    if not program then return nil end
    now = Time.AsUnix(now)
    local dayStart = Time.DayStart(now)
    local weekdays = ProgramWeekdays(program)
    for offset = 0, 13 do
        local cursor = dayStart + offset * Time.DAY
        local wd = Time.Weekday(cursor)
        if OpensOn(program, wd, weekdays) then
            for _, slot in ipairs(ProgramSlots(program)) do
                local startAt = Time.AtHour(cursor, slot.hour or 19) + (tonumber(slot.minute) or 0) * 60
                if startAt > now then
                    return { startAt = startAt, slotId = slot.id, slotLabel = slot.label, weekday = wd }
                end
            end
        end
    end
    return nil
end

function PromotionService.TodayOccurrence(program, now)
    if not program then return nil end
    now = Time.AsUnix(now)
    local dayStart = Time.DayStart(now)
    local wd = Time.Weekday(now)
    local weekdays = ProgramWeekdays(program)
    if not OpensOn(program, wd, weekdays) then return nil end
    local current, nextSlot, lastSlot
    for _, slot in ipairs(ProgramSlots(program)) do
        local startAt = Time.AtHour(dayStart, slot.hour or 19) + (tonumber(slot.minute) or 0) * 60
        lastSlot = { startAt = startAt, slotId = slot.id, slotLabel = slot.label, weekday = wd }
        if now < startAt then
            if not nextSlot then nextSlot = lastSlot end
        else
            current = lastSlot
        end
    end
    return { weekday = wd, current = current, nextSlot = nextSlot, lastSlot = lastSlot, remain = nextSlot and math.max(0, nextSlot.startAt - now) or 0 }
end



--- 回归期推进：被动销量与销量带粉（每 tick 调用，dt 为秒）
function PromotionService.AdvancePromotion(sim, release, dt)
    local state = sim.state
    local hours = dt / Time.HOUR
    local song = state.songs[release.titleSongId]
    local group = state.groups[release.groupId]
    if not song or not group then return end

    -- 被动销量
    local bsideCount = #(release.bsideSongIds or {})
    local bsideQuality = 55
    if bsideCount > 0 then
        local sum = 0
        for _, songId in ipairs(release.bsideSongIds) do
            local s = state.songs[songId]
            sum = sum + (s and s.quality or 50)
        end
        bsideQuality = sum / bsideCount
    end
    local thickness = 0.8 + bsideCount * 0.12 + bsideQuality / 200
    local heat = 0.7 + (song.quality or 50) / 120 + (song.dims.hook or 50) / 250
    local classMul = Catalogs.ClassEffects(song.internalClass).sales or 1
    local decay = 1
    if release.windowEndsAt then
        local total = math.max(1, release.windowEndsAt - (release.publishedAt or state.now))
        local left = math.max(0, release.windowEndsAt - state.now)
        decay = 0.55 + 0.45 * (left / total)
    end
    local eco = Catalogs.ECONOMY or {}
    -- 死忠粉拉动专辑销量：对数缩放（每 8000 死忠 +100% 起步，之后收益递减），
    -- 与 FAN_GROWTH 同一套思路，避免后期粉丝滚雪球导致销量/收入失控
    local loyalMul = 1 + math.log(1 + Shared.GroupLoyal(state, group) / (Catalogs.FAN_POWER.loyalSalesCoef or 8000))
    local haterSales = Shared.HaterSalesFactor(Shared.GroupHaters(state, group))
    -- 专辑制作档位加成：组盘时选择的制作规格（标准/精良/豪华），高档位销量更高
    local album = release.albumId and state.albums and state.albums[release.albumId] or nil
    local albumMul = (album and album.makeTierMul) or 1
    local salesDelta = ((eco.salesBase or 6.5) + (song.quality or 50) * (eco.salesQualityCoef or 0.08))
        * thickness * heat * classMul * decay * loyalMul * haterSales * hours * albumMul * ((release.promo and release.promo.salesMul) or 1)
    local revenueDelta = salesDelta * (eco.priceUnit or 7)
    -- 福利·永久节点60：资金获取 +10%（收入与销量统计同步加成）
    local WelfareService = require("IdolCompany.Domain.WelfareService")
    revenueDelta = WelfareService.ApplyCashGain(sim, revenueDelta)
    release.promo.sales.units = (release.promo.sales.units or 0) + salesDelta
    release.promo.sales.revenue = (release.promo.sales.revenue or 0) + revenueDelta
    state.resources.cash = state.resources.cash + revenueDelta
    local fanGain = salesDelta * (eco.salesFanCoef or 0.18)
    -- 福利·永久节点80：粉丝获取 +10%
    fanGain = WelfareService.ApplyFanGain(sim, fanGain)
    -- 回归期涨粉累计：销量带粉（组合详情「回归中」看板显示，旧档无此字段按 0 起算）
    release.promo.fanGain = (release.promo.fanGain or 0) + fanGain
    -- 黑粉压制组合粉丝增长率
    local haterFactor = Shared.HaterGrowthFactor(Shared.GroupHaters(state, group))
    -- 当日涨粉累计：专辑销量（办公室「公司概况」昨日经营报告）
    Shared.TrackDayFanGain(state, fanGain, "sales")
    group.dedicatedFans = (group.dedicatedFans or 0) + fanGain * 0.3 * haterFactor
    -- 个人粉按整数发放：单 tick 的粉丝量可能 <1，先浮点累计，攒够整数才入账（避免被 Round 截断为 0）
    -- 按回归分趴分摊到成员各自的浮点累积器，成员独立攒整数发放
    local partTotal = 0
    local partsById = {}
    for _, idolId in ipairs(group.memberIds or {}) do
        local part = (release.parts and release.parts[idolId]) or 0
        partsById[idolId] = part
        partTotal = partTotal + part
    end
    local salesShare = fanGain * 0.7 * haterFactor
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then
            local share = 1
            local part = partsById[idolId] or 0
            if partTotal > 0 then share = part / partTotal end
            idol._fanAcc = (idol._fanAcc or 0) + salesShare * share
            local toGive = math.floor(idol._fanAcc)
            if toGive > 0 then
                idol._fanAcc = idol._fanAcc - toGive
                Shared.AddIdolFans(idol, toGive, "sales")
            end
        end
    end

    -- 公开后热评（节流：约每 2 小时补 1 条，最多 8 条）
    release.promo.comments = release.promo.comments or {}
    release.promo._commentAcc = (release.promo._commentAcc or 0) + hours
    if release.promo._commentAcc >= 2 and #release.promo.comments < 8 then
        release.promo._commentAcc = 0
        local lines = Catalogs.PickComments(song.internalClass, {
            count = 1,
            sales = release.promo.sales.units,
        })
        for _, line in ipairs(lines) do
            table.insert(release.promo.comments, {
                text = line,
                at = state.now,
            })
        end
    end

    -- 微博点赞等互动数据发布时即固定，回归期不再推进（微博增长通道已移除）
end

--- 回归期结束结算：汇总销量/收入/成本，生成报告，释放专辑库存
function PromotionService.EndRelease(sim, release, reason)
    local state = sim.state
    if release.state ~= "published" then return end
    release.state = "ended"
    local song = state.songs[release.titleSongId]
    local group = state.groups[release.groupId]
    local memberLines = {}
    if group then
        for _, idolId in ipairs(group.memberIds or {}) do
            local idol = state.idols[idolId]
            if idol then
                table.insert(memberLines, {
                    idolId = idol.id,
                    name = idol.name,
                    part = (release.parts and release.parts[idolId]) or 0,
                    personalFans = idol.personalFans or 0,
                })
            end
        end
    end
    local comments = {}
    for _, c in ipairs((release.promo and release.promo.comments) or {}) do
        table.insert(comments, c.text or c)
    end
    if #comments < 3 and song then
        local extra = Catalogs.PickComments(song.internalClass, {
            count = 3 - #comments,
            sales = release.promo and release.promo.sales.units or 0,
        })
        for _, line in ipairs(extra) do table.insert(comments, line) end
    end
    -- 回归期人力成本：只计本团成员薪酬（员工/其他组合/练习生的日薪是公司日常开销，
    -- 日切时已实时扣除，不应摊到单笔回归结算上；否则多团同回归时每笔都重复分摊全公司薪酬，净利失真）
    local payroll = 0
    if group then
        for _, idolId in ipairs(group.memberIds or {}) do
            local idol = state.idols[idolId]
            if idol and idol.status ~= "retired" then
                payroll = payroll + (idol.dailySalary or 0)
            end
        end
    end
    local revenue = release.promo and MathUtil.Round(release.promo.sales.revenue) or 0
    local sales = release.promo and MathUtil.Round(release.promo.sales.units) or 0
    -- 成本构成：筹备费 + 回归期薪酬占比（回归期薪酬只计入一部分，避免回本压力过大）
    local days = release.windowDays or 1
    local payrollCost = MathUtil.Round((payroll or 0) * days * 0.25)
    local prepFee = release.prepFee or 0
    local totalCost = prepFee + payrollCost
    local net = revenue - totalCost

    release.summary = {
        reason = reason or "结束",
        windowDays = days,
        sales = sales,
        revenue = revenue,
        costEst = totalCost,
        net = net,
        titleSongId = release.titleSongId,
        titleSongName = song and song.title or "",
        grade = song and song.grade or "",
        kind = release.kind,
        groupId = release.groupId,
        groupName = group and group.name or "",
        members = memberLines,
        -- 舞台轨：打歌场次 / 一位次数 / 舞台涨粉 / 热度（回归期节目表结算累计）
        stageSessions = release.promo and release.promo.stage and release.promo.stage.sessions or 0,
        stageNumberOnes = release.promo and release.promo.stage and release.promo.stage.numberOnes or 0,
        stageFanGain = release.promo and release.promo.stage and release.promo.stage.fanGain or 0,
        stageHeat = release.promo and release.promo.stage and release.promo.stage.heat or 0,
        -- 回归期总涨粉：回归档案列表第二排展示用
        fanGain = (release.promo and release.promo.fanGain) or 0,
        breakdown = {
            income = { sales = revenue },
            cost = {
                prepFee = prepFee,
                payroll = payrollCost,
            },
        },
        comments = comments,
        endedAt = state.now,
        publishedAt = release.publishedAt,
    }
    -- 保留 currentReleaseId：组合停留在「回归结算」状态，玩家查看报告后手动归档
    if release.albumId then
        local AlbumService = require("IdolCompany.Domain.AlbumService")
        AlbumService.OnReleaseEnded(sim, release)
    end
    -- 曲目保持占用
    Shared.PushNotice(state, string.format("回归期结束《%s》：销量 %s · 收入 %s · 净利 %s",
        release.title,
        tostring(sales),
        tostring(revenue),
        tostring(net)))
    -- 公司经验：完成一次回归获得
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    CompanyGrowthService.AddExp(sim, Catalogs.COMPANY_EXP_SOURCES.release_ended or 150, "《" .. release.title .. "》回归")
    -- 模拟微博社区：回归结算 → 销量热搜 + 收尾评论
    local WeiboService = require("IdolCompany.Domain.WeiboService")
    WeiboService.OnReleaseEnded(sim, release)
end

--- 归档回归结算：清空组合 currentReleaseId，允许开始下一轮发行。
function PromotionService.CloseRelease(sim, payload)
    payload = payload or {}
    local release = sim.state.releases[payload.releaseId]
    if not release then return Shared.Fail("发行计划不存在") end
    if release.state ~= "ended" then return Shared.Fail("仅回归结算状态可结束") end
    local group = sim.state.groups[release.groupId]
    if not group then return Shared.Fail("组合不存在") end
    if group.currentReleaseId ~= release.id then
        return Shared.Fail("本轮回归已归档")
    end
    group.currentReleaseId = nil
    Shared.PushNotice(sim.state, string.format("《%s》回归已结束，可开始下一轮发行。", release.title or "未命名"))
    sim:_SyncLegacyViews()
    return Shared.Ok("回归已结束", release.summary)
end

function PromotionService.EndPromoWindow(sim, payload)
    payload = payload or {}
    local release = sim.state.releases[payload.releaseId]
    if not release then return Shared.Fail("发行计划不存在") end
    if release.state ~= "published" then return Shared.Fail("不在回归期") end
    PromotionService.EndRelease(sim, release, "提前结束")
    sim:_SyncLegacyViews()
    return Shared.Ok("回归期已结束", release.summary)
end

return PromotionService
