--[[
  GroupService — 多团、担当、改团
]]

local Id = require("IdolCompany.Core.Id")
local Schema = require("IdolCompany.Data.Schema")
local Catalogs = require("IdolCompany.Data.Catalogs")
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

local function FindIdolByName(state, name, used)
    if not name or name == "" then return nil end
    for _, idol in pairs(state.idols or {}) do
        if idol and idol.name == name and not used[idol.id] then
            return idol
        end
    end
    return nil
end

--- 组合当前是否处于回归周期：筹备 / 回归中 / 回归结算未归档。
--- 回归周期内禁止解散组合与调整成员，直到发行计划取消或回归归档。
local function ActiveCycleRelease(state, group)
    if not group or not group.currentReleaseId then return nil end
    local rel = state.releases and state.releases[group.currentReleaseId] or nil
    if rel and (rel.state == "preparing" or rel.state == "published" or rel.state == "ended") then
        return rel
    end
    return nil
end

-- 修改团名费用
local GROUP_RENAME_FEE = 100000

function GroupService.BuildRestorePayloads(sim, sourceState)
    local payloads = {}
    if type(sourceState) ~= "table" or type(sim.state) ~= "table" then
        return payloads
    end
    for _, group in pairs(sourceState.groups or {}) do
        if type(group) == "table" and group.name then
            local exists = false
            for _, current in pairs(sim.state.groups or {}) do
                if current and current.name == group.name then
                    exists = true
                    break
                end
            end
            if not exists then
                local used, memberIds, roles = {}, {}, {}
                for _, oldIdolId in ipairs(group.memberIds or {}) do
                    local oldIdol = sourceState.idols and sourceState.idols[oldIdolId]
                    local name = oldIdol and oldIdol.name or nil
                    local idol = FindIdolByName(sim.state, name, used)
                    if not idol and type(sim.state.idols) == "table" then
                        idol = sim.state.idols[oldIdolId]
                        if idol and used[idol.id] then idol = nil end
                    end
                    if idol then
                        used[idol.id] = true
                        table.insert(memberIds, idol.id)
                        local roleId = group.roles and (group.roles[oldIdolId] or group.roles[tostring(oldIdolId)])
                        if type(roleId) == "string" and roleId ~= "" then
                            roles[idol.id] = roleId
                        end
                    end
                end
                if #memberIds > 0 then
                    local fallbackRoles = { "leader", "main_vocal", "main_dance", "center", "visual" }
                    for index, idolId in ipairs(memberIds) do
                        if type(roles[idolId]) ~= "string" or roles[idolId] == "" then
                            roles[idolId] = fallbackRoles[index] or "sub_vocal"
                        end
                    end
                    table.insert(payloads, {
                        name = group.name,
                        memberIds = memberIds,
                        groupStyle = group.groupStyle or "pure",
                        roles = roles,
                    })
                end
            end
        end
    end
    return payloads
end

function GroupService.RestoreMissingGroups(sim, sourceState)
    local restored = 0
    for _, payload in ipairs(GroupService.BuildRestorePayloads(sim, sourceState)) do
        local ok, message = GroupService.CreateGroup(sim, payload)
        if ok then
            restored = restored + 1
        else
            print("[GROUP] 恢复组合失败 " .. tostring(payload.name) .. "：" .. tostring(message))
        end
    end
    return restored
end

function GroupService.CreateGroup(sim, payload)
    payload = payload or {}
    local name = tostring(payload.name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return Shared.Fail("请填写团名") end
    for _, existing in pairs(sim.state.groups or {}) do
        if existing and existing.name == name then
            return Shared.Fail("已有同名组合：" .. name)
        end
    end
    -- 组合数量上限随办公室等级提升
    local RoomService = require("IdolCompany.Domain.RoomService")
    local groupCapCount = RoomService.GetGroupCap(sim.state)
    local groupCount = 0
    for _ in pairs(sim.state.groups or {}) do groupCount = groupCount + 1 end
    if groupCount >= groupCapCount then
        return Shared.Fail(string.format("组合数量已达上限（%d 个），升级办公室可组建更多组合", groupCapCount))
    end
    local memberIds = payload.memberIds or {}
    if #memberIds < 1 then return Shared.Fail("至少选择 1 名成员") end
    -- 组合规模上限随公司等级提升
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    local groupCap = CompanyGrowthService.GroupSizeCap(CompanyGrowthService.NormalizeState(sim).level)
    if #memberIds > groupCap then
        if groupCap == 5 then
            return Shared.Fail("人数上限 5，公司 Lv.5 可扩至 6 人")
        elseif groupCap == 6 then
            return Shared.Fail("人数上限 6，公司 Lv.12 可扩至 7 人")
        end
        return Shared.Fail("人数上限 7，已达最大规模")
    end

    local rawRoles = payload.roles or {}
    local roles = Schema.NormalizeGroupRoles and Schema.NormalizeGroupRoles(rawRoles) or rawRoles
    local genders = {}
    for _, idolId in ipairs(memberIds) do
        local idol = sim.state.idols[idolId]
        if not idol then return Shared.Fail("成员不存在：" .. tostring(idolId)) end
        if idol.groupId then return Shared.Fail(idol.name .. " 已在其他组合") end
        local roleId = roles[idolId] or roles[tostring(idolId)]
        if type(roleId) ~= "string" or roleId == "" then
            return Shared.Fail((idol.name or "成员") .. " 必须选择担当")
        end
        if Catalogs.RoleDef and not Catalogs.RoleDef(roleId) then
            return Shared.Fail((idol.name or "成员") .. " 的担当无效")
        end
        roles[idolId] = roleId
        roles[tostring(idolId)] = roleId
        table.insert(genders, idol.gender)
    end

    local group = {
        id = Id.Next("group"),
        name = name,
        memberIds = MathUtil.DeepCopy(memberIds),
        form = Schema.DetectForm(genders),
        groupStyle = payload.groupStyle or "pure",
        roles = roles,
        groupFans = 0,
        dedicatedFans = 0, -- 专属团粉盘：组合粉 = 成员个人粉之和 + 团粉盘
        fanHeat = 0,
        activityCooldown = {},
        debuted = false,
        currentReleaseId = nil,
        chemistry = 0,
    }
    for _, idolId in ipairs(memberIds) do
        local idol = sim.state.idols[idolId]
        idol.groupId = group.id
        idol.roomId = "practice_1"
        idol.studioZone = nil
    end
    RecomputeChemistry(sim.state, group)

    sim.state.groups[group.id] = group
    print(string.format("[GROUP] 组合已创建 id=%s name=%s members=%d",
        tostring(group.id), tostring(group.name), #group.memberIds))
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
    if name == group.name then return Shared.Fail("新团名与当前团名相同") end
    for _, existing in pairs(sim.state.groups or {}) do
        if existing and existing.id ~= group.id and existing.name == name then
            return Shared.Fail("已有同名组合：" .. name)
        end
    end
    if (sim.state.resources.cash or 0) < GROUP_RENAME_FEE then
        return Shared.Fail(string.format("资金不足，修改团名需要 %d", GROUP_RENAME_FEE))
    end
    local oldName = group.name
    sim.state.resources.cash = sim.state.resources.cash - GROUP_RENAME_FEE
    group.name = name
    print(string.format("[GROUP] 组合改名 id=%s %s -> %s fee=%d",
        tostring(group.id), tostring(oldName), name, GROUP_RENAME_FEE))
    Shared.PushNotice(sim.state, string.format("%s 改名为 %s · 费用 %d", oldName, name, GROUP_RENAME_FEE))
    sim:_SyncLegacyViews()
    return Shared.Ok("已改名", group)
end

function GroupService.SetGroupRoles(sim, payload)
    payload = payload or {}
    local group = sim.state.groups[payload.groupId]
    if not group then return Shared.Fail("组合不存在") end
    group.roles = Schema.NormalizeGroupRoles and Schema.NormalizeGroupRoles(payload.roles) or (payload.roles or {})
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
    if #(group.memberIds or {}) >= 5 then
        -- 组合规模上限随公司等级提升
        local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
        local groupCap = CompanyGrowthService.GroupSizeCap(CompanyGrowthService.NormalizeState(sim).level)
        if #(group.memberIds or {}) >= groupCap then
            if groupCap == 5 then
                return Shared.Fail("人数上限 5，公司 Lv.5 可扩至 6 人")
            elseif groupCap == 6 then
                return Shared.Fail("人数上限 6，公司 Lv.12 可扩至 7 人")
            end
            return Shared.Fail("人数上限 7，已达最大规模")
        end
    end
    local idol = sim.state.idols[payload.idolId]
    if not idol then return Shared.Fail("成员不存在") end
    if idol.groupId then return Shared.Fail(idol.name .. " 已在其他组合") end

    local fee = 0
    if group.debuted then
        fee = 35000
        if sim.state.resources.cash < fee then return Shared.Fail("出道后加人需费用 " .. tostring(fee)) end
        sim.state.resources.cash = sim.state.resources.cash - fee
    end

    table.insert(group.memberIds, idol.id)
    idol.groupId = group.id
    idol.roomId = "practice_1"
    idol.studioZone = nil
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
    if ActiveCycleRelease(sim.state, group) then
        return Shared.Fail("回归期间禁止调整成员，请等回归归档后再操作")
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
        -- 专属团粉盘随成员离开缩水（组合粉 = 成员个人粉之和 + 团粉盘）
        group.dedicatedFans = MathUtil.Round((group.dedicatedFans or 0) * 0.92)
    end

    local idol = sim.state.idols[idolId]
    if idol then
        idol.groupId = nil
        idol.roomId = "office"
        idol.studioZone = nil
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
    if ActiveCycleRelease(sim.state, group) then
        return Shared.Fail("回归期间禁止解散组合，请等回归归档后再操作")
    end
    for _, album in pairs(sim.state.albums or {}) do
        if album.groupId == group.id and album.state == "releasing" then
            return Shared.Fail("有进行中的专辑发行，禁止解散")
        end
    end
    local fee = 0
    if group.debuted then
        fee = 35000
        if sim.state.resources.cash < fee then return Shared.Fail("出道后解散需费用 " .. tostring(fee)) end
        sim.state.resources.cash = sim.state.resources.cash - fee
    end
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = sim.state.idols[idolId]
        if idol then
            idol.groupId = nil
            idol.roomId = "office"
            idol.studioZone = nil
        end
    end
    local name = group.name
    for _, album in pairs(sim.state.albums or {}) do
        if album.groupId == group.id and album.state == "library" then
            local AlbumService = require("IdolCompany.Domain.AlbumService")
            AlbumService.ScrapAlbum(sim, { albumId = album.id })
        end
    end
    sim.state.groups[group.id] = nil
    Shared.PushNotice(sim.state, "已解散组合：" .. name .. (fee > 0 and (" · 费用 " .. fee) or ""))
    sim:_SyncLegacyViews()
    return Shared.Ok("已解散", { fee = fee })
end

return GroupService
