--[[
  RecruitService — 试镜开卡 / 签约 / 结束
]]

local Schema = require("IdolCompany.Data.Schema")
local Catalogs = require("IdolCompany.Data.Catalogs")
local CharacterEditor = require("IdolCompany.CharacterEditor")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Shared = require("IdolCompany.Domain.Shared")

local RecruitService = {}

function RecruitService.GetAudition(sim)
    return sim.state.audition
end

function RecruitService.StartAudition(sim, payload)
    payload = payload or {}
    if sim.state.audition and sim.state.audition.active then
        return Shared.Fail("已有进行中的试镜，请先结束")
    end
    local tierId = payload.tier or "normal"
    local tier = Catalogs.AUDITION[tierId]
    if not tier then return Shared.Fail("未知试镜档位") end
    -- 公司等级门槛：高潜/星级试镜需先提升公司等级
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    local unlockLevel = CompanyGrowthService.AuditionUnlockLevel(tierId)
    local companyLevel = CompanyGrowthService.NormalizeState(sim).level
    if companyLevel < unlockLevel then
        return Shared.Fail(string.format("%s需公司等级 Lv.%d（当前 Lv.%d），多做活动/回归提升公司等级",
            tier.label, unlockLevel, companyLevel))
    end
    -- 开场费改收星光（招募专用货币），签约费仍为资金
    local starFee = tonumber(tier.starFee) or 0
    local StarLightService = require("IdolCompany.Domain.StarLightService")
    if StarLightService.GetBalance(sim.state) < starFee then
        return Shared.Fail(string.format("星光不足，开场费 %d 星光（当前 %d）", starFee, StarLightService.GetBalance(sim.state)))
    end
    StarLightService.Spend(sim.state, starFee)
    -- 本场候选与在册偶像避让重名：同场 9 卡不重名，也不与已签约成员撞名
    local usedNames = {}
    for _, idol in pairs(sim.state.idols or {}) do
        if idol.name then usedNames[idol.name] = true end
    end
    local cards = {}
    for i = 1, 9 do
        local idol = Schema.CreateIdol({
            boost = tier.boost,
            rareChance = tier.rareChance,
            roomId = "office",
            usedNames = usedNames,
        })
        usedNames[idol.name] = true
        -- 未签约前只在试镜池，不进 idols
        table.insert(cards, {
            index = i,
            signed = false,
            dismissed = false,
            candidate = idol,
            signingFee = idol.signingFeePaid,
            dailySalary = idol.dailySalary,
        })
    end
    sim.state.audition = {
        active = true,
        tier = tierId,
        feePaid = starFee,
        cards = cards,
        signedCount = 0,
        startedAt = sim.state.now,
    }
    Shared.PushNotice(sim.state, string.format("开启%s：已付开场费 %d 星光，9 张卡全开可见", tier.label, starFee))
    sim:_SyncLegacyViews()
    return Shared.Ok("试镜已开启", sim.state.audition)
end

function RecruitService.SignTrainee(sim, payload)
    payload = payload or {}
    local audition = sim.state.audition
    if not audition or not audition.active then return Shared.Fail("当前没有进行中的试镜") end
    local index = tonumber(payload.cardIndex) or tonumber(payload.index)
    if not index or index < 1 or index > #audition.cards then return Shared.Fail("无效卡位") end
    local card = audition.cards[index]
    if card.signed then return Shared.Fail("该候选人已签约") end
    if card.dismissed then return Shared.Fail("该候选人已离场") end

    -- 偶像在册上限随办公室等级提升
    local RoomService = require("IdolCompany.Domain.RoomService")
    local idolCap = RoomService.GetIdolCap(sim.state)
    local idolCount = 0
    for _ in pairs(sim.state.idols or {}) do idolCount = idolCount + 1 end
    if idolCount >= idolCap then
        return Shared.Fail(string.format("在册成员已达上限（%d 人），升级办公室可扩充上限", idolCap))
    end

    local fee = card.signingFee or card.candidate.signingFeePaid or 0
    if sim.state.resources.cash < fee then
        return Shared.Fail("资金不足，签约费 " .. tostring(fee))
    end

    sim.state.resources.cash = sim.state.resources.cash - fee
    local idol = card.candidate
    idol.signingFeePaid = fee
    idol.roomId = "office"
    idol.status = "idle"
    sim.state.idols[idol.id] = idol
    card.signed = true
    audition.signedCount = (audition.signedCount or 0) + 1
    Shared.PushNotice(sim.state, string.format("签约成功：%s · 签约费 %d · 日薪 %d", idol.name, fee, idol.dailySalary))
    sim:_SyncLegacyViews()
    return Shared.Ok("签约成功", idol)
end

function RecruitService.EndAudition(sim, payload)
    local audition = sim.state.audition
    if not audition or not audition.active then
        return Shared.Fail("没有进行中的试镜")
    end
    local left = 0
    for _, card in ipairs(audition.cards) do
        if not card.signed then
            card.dismissed = true
            left = left + 1
        end
    end
    audition.active = false
    audition.endedAt = sim.state.now
    Shared.PushNotice(sim.state, string.format("试镜结束：签约 %d 人，%d 人离场作废", audition.signedCount or 0, left))
    sim:_SyncLegacyViews()
    return Shared.Ok("试镜已结束", audition)
end

function RecruitService.UpdateIdolAppearance(sim, payload)
    payload = payload or {}
    local idolId = payload.idolId
    local idol = sim.state.idols[idolId]
    if not idol then return Shared.Fail("成员不存在") end
    if type(payload.appearance) ~= "table" then return Shared.Fail("形象数据无效") end

    -- 换装收费：按本次修改的部位计费（以价格表为权威，不信任客户端金额）
    local prices = CharacterEditor.GetAppearanceEditPrices()
    local cost = 0
    local changed = payload.changedCategories
    if type(changed) == "table" then
        for _, categoryId in ipairs(changed) do
            cost = cost + (prices[categoryId] or 0)
        end
    end
    if cost > 0 and sim.state.resources.cash < cost then
        return Shared.Fail(string.format("资金不足，更换外形需 %d（当前 %d）", cost, sim.state.resources.cash))
    end

    idol.appearance = CharacterEditor.NormalizeAppearance(payload.appearance)
    idol.appearance.name = idol.name or idol.appearance.name
    if cost > 0 then
        sim.state.resources.cash = sim.state.resources.cash - cost
        Shared.PushNotice(sim.state, string.format("已更新 %s 的外形 · 花费 %d", tostring(idol.name or idolId), cost))
    else
        Shared.PushNotice(sim.state, "已更新 " .. tostring(idol.name or idolId) .. " 的外形")
    end
    sim:_SyncLegacyViews()
    return Shared.Ok("外形已更新", idol.appearance)
end

--- 解雇已签约练习生
function RecruitService.FireTrainee(sim, payload)
    payload = payload or {}
    local idolId = payload.idolId
    local idol = sim.state.idols[idolId]
    if not idol then return Shared.Fail("成员不存在") end

    local fireFee = Schema.CalcFireFee(idol)
    if sim.state.resources.cash < fireFee then
        return Shared.Fail("资金不足，解雇补偿 " .. tostring(fireFee))
    end

    if idol.groupId then
        local group = sim.state.groups[idol.groupId]
        if group and group.currentReleaseId then
            local rel = sim.state.releases[group.currentReleaseId]
            -- 回归周期（筹备/回归中/结算未归档）内团内成员不可解雇，等价于踢出组合
            if rel and (rel.state == "preparing" or rel.state == "published" or rel.state == "ended") then
                return Shared.Fail("回归期间禁止解雇团内成员，请等回归归档后再操作")
            end
        end
        if group then
            local nextMembers = {}
            for _, mid in ipairs(group.memberIds or {}) do
                if mid ~= idolId then table.insert(nextMembers, mid) end
            end
            if #nextMembers == 0 then
                for _, mid in ipairs(group.memberIds or {}) do
                    local member = sim.state.idols[mid]
                    if member then member.groupId = nil end
                end
                sim.state.groups[group.id] = nil
            else
                if group.roles then group.roles[idolId] = nil end
                group.memberIds = nextMembers
                local genders = {}
                local skillSum, n = 0, 0
                for _, mid in ipairs(nextMembers) do
                    local member = sim.state.idols[mid]
                    if member then
                        table.insert(genders, member.gender)
                        skillSum = skillSum + (member.stats.vocal + member.stats.dance + member.stats.stage + member.stats.rap + member.stats.looks) / 5
                        n = n + 1
                    end
                end
                group.form = Schema.DetectForm(genders)
                group.chemistry = MathUtil.Round((n > 0 and (skillSum / n) or 0) * 0.75 + 20)
                idol.groupId = nil
            end
        end
    end

    -- 从日程中移除
    local remain = {}
    for _, schedule in ipairs(sim.state.schedules or {}) do
        local ids = {}
        for _, sid in ipairs(schedule.idolIds or {}) do
            if sid ~= idolId then table.insert(ids, sid) end
        end
        if #ids > 0 then
            schedule.idolIds = ids
            table.insert(remain, schedule)
        end
    end
    sim.state.schedules = remain

    local name = idol.name or idolId
    sim.state.resources.cash = sim.state.resources.cash - fireFee
    sim.state.idols[idolId] = nil
    Shared.PushNotice(sim.state, "已解雇：" .. tostring(name) .. " · 补偿 " .. tostring(fireFee))
    sim:_SyncLegacyViews()
    return Shared.Ok("已解雇 " .. tostring(name) .. "，支付补偿 " .. tostring(fireFee), { fireFee = fireFee })
end

return RecruitService
