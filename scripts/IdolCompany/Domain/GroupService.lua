--[[
  GroupService — 多团、担当、改团
]]

local Id = require("IdolCompany.Core.Id")
local Schema = require("IdolCompany.Data.Schema")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Shared = require("IdolCompany.Domain.Shared")

local GroupService = {}

local function RecomputeChemistry(state, group)
    local skillSum = 0
    local n = 0
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then
            skillSum = skillSum + (idol.stats.vocal + idol.stats.dance + idol.stats.stage + idol.stats.rap + idol.stats.looks) / 5
            n = n + 1
        end
    end
    local skillMean = n > 0 and (skillSum / n) or 0
    group.chemistry = MathUtil.Round(skillMean * 0.75 + 20)
    return group.chemistry
end

local function CollectGenders(state, memberIds)
    local genders = {}
    for _, idolId in ipairs(memberIds) do
        local idol = state.idols[idolId]
        if idol then table.insert(genders, idol.gender) end
    end
    return genders
end

function GroupService.CreateGroup(sim, payload)
    payload = payload or {}
    local name = tostring(payload.name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return Shared.Fail("请填写团名") end
    local memberIds = payload.memberIds or {}
    if #memberIds < 1 then return Shared.Fail("至少选择 1 名成员") end
    if #memberIds > 5 then return Shared.Fail("人数上限 5") end

    local genders = {}
    for _, idolId in ipairs(memberIds) do
        local idol = sim.state.idols[idolId]
        if not idol then return Shared.Fail("成员不存在：" .. tostring(idolId)) end
        if idol.groupId then return Shared.Fail(idol.name .. " 已在其他组合") end
        table.insert(genders, idol.gender)
    end

    local group = {
        id = Id.Next("group"),
        name = name,
        memberIds = MathUtil.DeepCopy(memberIds),
        form = Schema.DetectForm(genders),
        groupStyle = payload.groupStyle or "pure",
        roles = payload.roles or {},
        groupFans = 0,
        debuted = false,
        currentReleaseId = nil,
        chemistry = 0,
    }
    for _, idolId in ipairs(memberIds) do
        local idol = sim.state.idols[idolId]
        idol.groupId = group.id
        idol.roomId = "practice_1"
    end
    RecomputeChemistry(sim.state, group)

    sim.state.groups[group.id] = group
    Shared.PushNotice(sim.state, "组合成立：" .. group.name .. "（" .. group.form .. "）")
    sim:_SyncLegacyViews()
    return Shared.Ok("组合已创建", group)
end

function GroupService.RenameGroup(sim, payload)
    payload = payload or {}
    local group = sim.state.groups[payload.groupId]
    if not group then return Shared.Fail("组合不存在") end
    local name = tostring(payload.name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return Shared.Fail("请填写团名") end
    group.name = name
    Shared.PushNotice(sim.state, "团名已更新：" .. name)
    sim:_SyncLegacyViews()
    return Shared.Ok("已改名", group)
end

function GroupService.SetGroupRoles(sim, payload)
    payload = payload or {}
    local group = sim.state.groups[payload.groupId]
    if not group then return Shared.Fail("组合不存在") end
    group.roles = payload.roles or {}
    Shared.PushNotice(sim.state, "担当已更新：" .. group.name)
    sim:_SyncLegacyViews()
    return Shared.Ok("担当已更新", group)
end

function GroupService.AddGroupMember(sim, payload)
    payload = payload or {}
    local group = sim.state.groups[payload.groupId]
    if not group then return Shared.Fail("组合不存在") end
    if group.currentReleaseId then
        local rel = sim.state.releases[group.currentReleaseId]
        if rel and (rel.state == "preparing" or rel.state == "published") then
            return Shared.Fail("进行中的发行计划期间不可加人")
        end
    end
    if #(group.memberIds or {}) >= 5 then return Shared.Fail("人数上限 5") end
    local idol = sim.state.idols[payload.idolId]
    if not idol then return Shared.Fail("成员不存在") end
    if idol.groupId then return Shared.Fail(idol.name .. " 已在其他组合") end

    local fee = 0
    local repLoss = 0
    if group.debuted then
        fee = 35000
        repLoss = 2
        if sim.state.resources.cash < fee then return Shared.Fail("出道后加人需费用 " .. tostring(fee)) end
        sim.state.resources.cash = sim.state.resources.cash - fee
        sim.state.resources.reputation = MathUtil.Clamp((sim.state.resources.reputation or 0) - repLoss, 0, 999)
    end

    table.insert(group.memberIds, idol.id)
    idol.groupId = group.id
    idol.roomId = "practice_1"
    group.form = Schema.DetectForm(CollectGenders(sim.state, group.memberIds))
    RecomputeChemistry(sim.state, group)
    Shared.PushNotice(sim.state, string.format("%s 加入 %s%s", idol.name, group.name, fee > 0 and (" · 费用 " .. fee) or ""))
    sim:_SyncLegacyViews()
    return Shared.Ok("已加人", group)
end

function GroupService.RemoveGroupMember(sim, payload)
    payload = payload or {}
    local group = sim.state.groups[payload.groupId]
    if not group then return Shared.Fail("组合不存在") end
    if group.currentReleaseId then
        local rel = sim.state.releases[group.currentReleaseId]
        if rel and (rel.state == "preparing" or rel.state == "published") then
            return Shared.Fail("进行中的发行计划期间不可换人/踢人")
        end
    end
    local idolId = payload.idolId
    local found = false
    local nextMembers = {}
    for _, id in ipairs(group.memberIds or {}) do
        if id == idolId then found = true else table.insert(nextMembers, id) end
    end
    if not found then return Shared.Fail("该成员不在团内") end
    if #nextMembers < 1 then return Shared.Fail("团内至少保留 1 人；若要解散请用解散组合") end

    local fee = 0
    if group.debuted then
        fee = 35000
        if sim.state.resources.cash < fee then return Shared.Fail("出道后换人需费用 " .. tostring(fee)) end
        sim.state.resources.cash = sim.state.resources.cash - fee
        sim.state.resources.reputation = MathUtil.Clamp((sim.state.resources.reputation or 0) - 4, 0, 999)
        group.groupFans = MathUtil.Round((group.groupFans or 0) * 0.92)
    end

    local idol = sim.state.idols[idolId]
    if idol then
        idol.groupId = nil
        idol.roomId = "office"
    end
    -- 清理担当
    if group.roles then group.roles[idolId] = nil end
    group.memberIds = nextMembers
    group.form = Schema.DetectForm(CollectGenders(sim.state, group.memberIds))
    RecomputeChemistry(sim.state, group)
    Shared.PushNotice(sim.state, string.format("%s 离开 %s%s", idol and idol.name or idolId, group.name, fee > 0 and (" · 费用 " .. fee) or ""))
    sim:_SyncLegacyViews()
    return Shared.Ok("已移出成员", group)
end

function GroupService.DisbandGroup(sim, payload)
    payload = payload or {}
    local group = sim.state.groups[payload.groupId]
    if not group then return Shared.Fail("组合不存在") end
    if group.currentReleaseId then
        local rel = sim.state.releases[group.currentReleaseId]
        if rel and (rel.state == "preparing" or rel.state == "published") then
            return Shared.Fail("有进行中的发行计划，禁止解散")
        end
    end
    local fee = 0
    if group.debuted then
        fee = 35000
        if sim.state.resources.cash < fee then return Shared.Fail("出道后解散需费用 " .. tostring(fee)) end
        sim.state.resources.cash = sim.state.resources.cash - fee
        sim.state.resources.reputation = MathUtil.Clamp((sim.state.resources.reputation or 0) - 4, 0, 999)
    end
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = sim.state.idols[idolId]
        if idol then
            idol.groupId = nil
            idol.roomId = "office"
        end
    end
    local name = group.name
    sim.state.groups[group.id] = nil
    Shared.PushNotice(sim.state, "已解散组合：" .. name .. (fee > 0 and (" · 费用 " .. fee) or ""))
    sim:_SyncLegacyViews()
    return Shared.Ok("已解散", { fee = fee })
end

return GroupService
