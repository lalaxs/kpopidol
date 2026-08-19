--[[
  StaffService — 制作员工招聘、培训、词条、灵感
]]

local Schema = require("IdolCompany.Data.Schema")
local Catalogs = require("IdolCompany.Data.Catalogs")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")

local StaffService = {}

local function CountStaff(state)
    local n = 0
    for _ in pairs(state.staff or {}) do n = n + 1 end
    return n
end

local function EnsureStudio(state)
    state.studio = state.studio or { level = 1 }
    if not state.studio.level then state.studio.level = 1 end
    return state.studio
end

local function NormalizeStaffRecord(staff)
    if not staff then return nil end
    staff.attrs = Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
    staff.level = math.max(1, tonumber(staff.level) or 1)
    staff.exp = math.max(0, tonumber(staff.exp) or 0)
    staff.dailyTagUsed = tonumber(staff.dailyTagUsed) or 0
    staff.dailyTagLimit = Schema.StaffDailyTagLimit(staff)
    staff.dailySalary = Schema.CalcStaffSalary(staff.job, staff.level, staff.attrs)
    staff.assignment = nil
    return staff
end

function StaffService.NormalizeState(sim)
    local state = sim.state
    if not state then return end
    EnsureStudio(state)
    for _, staff in pairs(state.staff or {}) do
        NormalizeStaffRecord(staff)
    end
end

function StaffService.GetCapacity(sim)
    EnsureStudio(sim.state)
    local cap = Schema.GetStudioCapacity(sim.state)
    local nextLevel = (cap.level or 1) + 1
    local nextDef = Catalogs.StudioLevelDef(nextLevel)
    if nextDef and nextDef.level == nextLevel then
        cap.nextFee = nextDef.upgradeFee
        cap.nextLevel = nextLevel
    end
    cap.staffCount = CountStaff(sim.state)
    return cap
end

function StaffService.HireStaff(sim, payload)
    payload = payload or {}
    StaffService.NormalizeState(sim)
    local cap = StaffService.GetCapacity(sim)
    if CountStaff(sim.state) >= (cap.staffSlots or 1) then
        return Shared.Fail(string.format("工位已满（%d/%d），请先升级工作室", CountStaff(sim.state), cap.staffSlots or 1))
    end
    local channel = Catalogs.HireChannel(payload.channel or "normal")
    if not channel then return Shared.Fail("未知招聘渠道") end
    if sim.state.resources.cash < channel.fee then
        return Shared.Fail("资金不足，招聘费 " .. tostring(channel.fee))
    end
    local jobs = { "producer", "composer", "lyricist" }
    local job = payload.job or jobs[math.random(1, #jobs)]
    if not Catalogs.STAFF_JOBS[job] then job = "composer" end

    sim.state.resources.cash = sim.state.resources.cash - channel.fee
    local staff = Schema.CreateStaff(job, { boost = channel.boost })
    sim.state.staff[staff.id] = staff
    Shared.PushNotice(sim.state, string.format("招聘成功：%s · %s · %s", staff.name, Catalogs.STAFF_JOBS[job].label, channel.label))
    sim:_SyncLegacyViews()
    return Shared.Ok("已招聘", staff)
end

function StaffService.FireStaff(sim, payload)
    payload = payload or {}
    StaffService.NormalizeState(sim)
    local staff = sim.state.staff[payload.staffId]
    if not staff then return Shared.Fail("员工不存在") end
    if Schema.IsStaffBusy(staff, sim.state.now) then
        return Shared.Fail("制作或培训中不可解雇")
    end
    local fee = Schema.CalcFireFee(staff)
    if sim.state.resources.cash < fee then
        return Shared.Fail("资金不足，解雇补偿 " .. tostring(fee))
    end
    sim.state.resources.cash = sim.state.resources.cash - fee
    sim.state.staff[staff.id] = nil
    Shared.PushNotice(sim.state, string.format("已解雇 %s · 补偿 %s", staff.name, fee))
    sim:_SyncLegacyViews()
    return Shared.Ok("已解雇", { fireFee = fee })
end

function StaffService.UpgradeStudio(sim, payload)
    payload = payload or {}
    StaffService.NormalizeState(sim)
    local studio = EnsureStudio(sim.state)
    local current = Catalogs.StudioLevelDef(studio.level or 1)
    local nextLevel = (current.level or 1) + 1
    if nextLevel > Catalogs.MaxStudioLevel() then
        return Shared.Fail("工作室已满级")
    end
    local nextDef = Catalogs.StudioLevelDef(nextLevel)
    local fee = nextDef.upgradeFee or 0
    if sim.state.resources.cash < fee then
        return Shared.Fail("资金不足，升级费 " .. tostring(fee))
    end
    sim.state.resources.cash = sim.state.resources.cash - fee
    studio.level = nextDef.level
    Shared.PushNotice(sim.state, string.format("工作室升至 %d 级：工位 %d · 同时制作 %d",
        nextDef.level, nextDef.staffSlots, nextDef.produceSlots))
    sim:_SyncLegacyViews()
    return Shared.Ok("工作室已升级", studio)
end

function StaffService.SetStaffAssignment(sim, payload)
    -- 研究 / 休息已取消，保留命令以免旧客户端报未注册。
    payload = payload or {}
    local staff = sim.state.staff[payload.staffId]
    if not staff then return Shared.Fail("员工不存在") end
    staff.assignment = nil
    return Shared.Ok("员工不再区分研究/休息", staff)
end

local function StartTimedTraining(sim, staff, kind, def)
    if Schema.IsStaffBusy(staff, sim.state.now) then
        return Shared.Fail("制作或培训中不可再安排培训")
    end
    if sim.state.resources.cash < def.fee then
        return Shared.Fail("资金不足，培训费 " .. tostring(def.fee))
    end
    sim.state.resources.cash = sim.state.resources.cash - def.fee
    staff.trainKind = kind
    staff.trainEndsAt = sim.state.now + (def.hours or 5) * Time.HOUR
    staff.trainGain = def.gain or 4
    staff.trainExp = Catalogs.StaffTrainExp(staff.level, def.expMul)
    Shared.PushNotice(sim.state, string.format("%s 开始%s，预计 %.0f 小时", staff.name, def.label, def.hours or 5))
    sim:_SyncLegacyViews()
    return Shared.Ok("培训已开始", staff)
end

function StaffService.TrainStaff(sim, payload)
    payload = payload or {}
    StaffService.NormalizeState(sim)
    local staff = sim.state.staff[payload.staffId]
    if not staff then return Shared.Fail("员工不存在") end
    local kind = payload.kind or payload.attr
    if kind == "muse" then kind = "melody"
    elseif kind == "craft" then kind = "arrange"
    elseif kind == "mastery" then kind = "lyric" end
    local def = Catalogs.STAFF_TRAINING[kind]
    if not def then return Shared.Fail("未知培训项目") end

    if kind == "restyle" then
        if Schema.IsStaffBusy(staff, sim.state.now) then
            return Shared.Fail("制作或培训中不可改变风格")
        end
        if sim.state.resources.cash < def.fee then
            return Shared.Fail("资金不足，培训费 " .. tostring(def.fee))
        end
        local styles = {}
        for _, style in ipairs(Catalogs.STYLES) do
            if style.id ~= staff.style then table.insert(styles, style.id) end
        end
        if #styles == 0 then return Shared.Fail("没有可切换的风格") end
        sim.state.resources.cash = sim.state.resources.cash - def.fee
        staff.style = styles[math.random(1, #styles)]
        Shared.PushNotice(sim.state, string.format("%s 风格变为 %s", staff.name, Catalogs.StyleLabel(staff.style)))
        sim:_SyncLegacyViews()
        return Shared.Ok("风格已改变", staff)
    end

    if kind == "exp" then
        if Schema.IsStaffBusy(staff, sim.state.now) then
            return Shared.Fail("制作或培训中不可提升经验")
        end
        if sim.state.resources.cash < def.fee then
            return Shared.Fail("资金不足，培训费 " .. tostring(def.fee))
        end
        sim.state.resources.cash = sim.state.resources.cash - def.fee
        local gained = Schema.ApplyStaffExp(staff, Catalogs.StaffBoostExp(staff.level))
        Shared.PushNotice(sim.state, string.format("%s 获得 %d 经验", staff.name, gained))
        sim:_SyncLegacyViews()
        return Shared.Ok("经验已提升", staff)
    end

    return StartTimedTraining(sim, staff, kind, def)
end

-- 兼容旧命令名：TrainStaffAttr
function StaffService.TrainStaffAttr(sim, payload)
    return StaffService.TrainStaff(sim, payload)
end

function StaffService.ProduceDailyTag(sim, payload)
    payload = payload or {}
    StaffService.NormalizeState(sim)
    local staff = sim.state.staff[payload.staffId]
    if not staff then return Shared.Fail("员工不存在") end
    if Schema.IsStaffBusy(staff, sim.state.now) then
        return Shared.Fail("制作或培训中不可发现词条")
    end
    local limit = Schema.StaffDailyTagLimit(staff)
    staff.dailyTagLimit = limit
    if (staff.dailyTagUsed or 0) >= limit then
        return Shared.Fail("该员工今日词条次数已用完")
    end
    local cost = Catalogs.STAFF_TAG_COST or 5
    if (sim.state.resources.inspiration or 0) < cost then
        return Shared.Fail("灵感不足（需要 " .. tostring(cost) .. " 点）")
    end

    sim.state.resources.inspiration = MathUtil.Round(sim.state.resources.inspiration) - cost
    staff.dailyTagUsed = (staff.dailyTagUsed or 0) + 1

    local allowed = Catalogs.JOB_TAG_AXES[staff.job] or { "theme" }
    local allowedSet = {}
    for _, axisId in ipairs(allowed) do allowedSet[axisId] = true end
    local axis = payload.axis
    if not allowedSet[axis] then
        axis = allowed[math.random(1, #allowed)]
    end

    local pool = Catalogs.TagPool(axis) or Catalogs.THEME_TAGS
    local rareChance = 0.10 + Schema.StaffAttrValue(staff, "lyric") / 500 + (staff.level or 1) / 80
    local candidates = {}
    for _, tag in ipairs(pool) do
        local preferStyle = (tag.styleBias == staff.style) and 2 or 1
        local weight = preferStyle
        if tag.rarity == "rare" then
            -- 稀有更难抽出；数值上只在已有维向上微增
            weight = (math.random() < rareChance) and preferStyle or 0
        end
        for _ = 1, weight do
            table.insert(candidates, tag)
        end
    end
    if #candidates == 0 then
        for _, tag in ipairs(pool) do
            if tag.rarity ~= "rare" then table.insert(candidates, tag) end
        end
    end
    local picked = candidates[math.random(1, #candidates)] or pool[1]

    local result
    if axis == "mood" then
        result = Schema.EnsureMoodTag(sim.state.tags, picked)
    else
        result = Schema.AddConsumableTag(sim.state.tags, axis, picked)
    end

    Shared.PushNotice(sim.state, string.format("今日词条：%s 产出【%s/%s】", staff.name, axis, picked.name))
    sim:_SyncLegacyViews()
    return Shared.Ok("词条已产出", { axis = axis, tag = result })
end

function StaffService.AdvanceResearch(sim, hours)
    local state = sim.state
    StaffService.NormalizeState(sim)
    for _, staff in pairs(state.staff or {}) do
        if not Schema.IsStaffBusy(staff, state.now) then
            local rate = Schema.StaffInspirationPerHour(staff)
            state.resources.inspiration = (state.resources.inspiration or 0) + rate * hours
        end
    end
end

function StaffService.AdvanceTraining(sim)
    local state = sim.state
    for _, staff in pairs(state.staff or {}) do
        if staff.trainEndsAt and state.now >= staff.trainEndsAt then
            local kind = staff.trainKind
            local gain = staff.trainGain or 4
            local expGain = staff.trainExp or Catalogs.StaffTrainExp(staff.level, 1.2)
            staff.attrs = Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
            if kind == "melody" or kind == "lyric" or kind == "arrange" then
                staff.attrs[kind] = MathUtil.Clamp((staff.attrs[kind] or 40) + gain, 1, 99)
            end
            Schema.ApplyStaffExp(staff, expGain)
            local label = Catalogs.STAFF_TRAINING[kind] and Catalogs.STAFF_TRAINING[kind].label or "培训"
            Shared.PushNotice(state, string.format("%s 完成%s", staff.name, label))
            staff.trainKind = nil
            staff.trainEndsAt = nil
            staff.trainGain = nil
            staff.trainExp = nil
        end
    end
end

return StaffService
