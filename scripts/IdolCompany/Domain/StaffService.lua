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
    for _, staff in pairs(state.staff or {}) do
        NormalizeStaffRecord(staff)
    end
end

function StaffService.GetCapacity(sim)
    local cap = Schema.GetStudioCapacity(sim.state)
    -- 下一级信息（办公室等级扩展后最高 5 级）
    if (cap.level or 1) < (cap.maxLevel or 1) then
        cap.nextLevel = (cap.level or 1) + 1
        local RoomService = require("IdolCompany.Domain.RoomService")
        cap.nextFee = Catalogs.RoomLevelDef("office", cap.nextLevel).fee
    end
    -- 公司等级加成：每 5 级 +1 个额外工位
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    local growth = CompanyGrowthService.NormalizeState(sim)
    local levelBonus = CompanyGrowthService.StaffSlotsBonus(growth.level)
    cap.baseStaffSlots = cap.staffSlots
    cap.staffSlots = (cap.staffSlots or 1) + levelBonus
    cap.staffSlotsFromLevel = levelBonus
    cap.companyLevel = growth.level
    cap.staffCount = CountStaff(sim.state)
    return cap
end

local STAFF_RECRUIT_POOL_SIZE = 6

local STAFF_JOBS = { "producer", "composer", "lyricist" }

--- 生成招聘候选池：三个职业（制作人/作曲/作词）各保底 1 名，其余随机补足，再整体洗牌。
--- usedNames 传入名字集合时，候选彼此及与在册员工避让重名。
local function BuildStaffRecruitPool(channel, usedNames)
    usedNames = usedNames or {}
    local pool = {}
    for _, job in ipairs(STAFF_JOBS) do
        local staff = Schema.CreateStaff(job, { boost = channel.boost, usedNames = usedNames })
        table.insert(pool, staff)
        usedNames[staff.name] = true
    end
    while #pool < STAFF_RECRUIT_POOL_SIZE do
        local job = STAFF_JOBS[math.random(1, #STAFF_JOBS)]
        local staff = Schema.CreateStaff(job, { boost = channel.boost, usedNames = usedNames })
        table.insert(pool, staff)
        usedNames[staff.name] = true
    end
    -- 洗牌：避免前三名职业固定，保证每次推荐顺序随机
    for i = #pool, 2, -1 do
        local j = math.random(1, i)
        pool[i], pool[j] = pool[j], pool[i]
    end
    return pool
end

--- 生成本次招聘的候选人池（不入编，供玩家挑选后录用）。
--- 参考试镜机制：先开卡看人，再确认签约。
function StaffService.StartStaffRecruit(sim, payload)
    payload = payload or {}
    StaffService.NormalizeState(sim)
    local cap = StaffService.GetCapacity(sim)
    if CountStaff(sim.state) >= (cap.staffSlots or 1) then
        return Shared.Fail(string.format("工位已满（%d/%d），请到「房间」页升级办公室后再招聘", CountStaff(sim.state), cap.staffSlots or 1))
    end
    local channel = Catalogs.HireChannel(payload.channel or "normal")
    if not channel then return Shared.Fail("未知招聘渠道") end
    -- 招聘会费用在开场时一次性支付，之后从候选人中录取不再收费
    if sim.state.resources.cash < channel.fee then
        return Shared.Fail(string.format("资金不足，招聘费 %d", channel.fee))
    end
    sim.state.resources.cash = sim.state.resources.cash - channel.fee

    -- 候选与在册员工避让重名
    local usedNames = {}
    for _, staff in pairs(sim.state.staff or {}) do
        if staff.name then usedNames[staff.name] = true end
    end
    local candidates = BuildStaffRecruitPool(channel, usedNames)
    sim.state.staffHire = {
        channel = channel.id,
        fee = channel.fee,
        candidates = candidates,
    }
    sim:_SyncLegacyViews()
    return Shared.Ok(string.format("%s候选已就绪，共 %d 人", channel.label, #candidates), sim.state.staffHire)
end

function StaffService.HireStaff(sim, payload)
    payload = payload or {}
    StaffService.NormalizeState(sim)
    local channel = Catalogs.HireChannel(payload.channel or "normal")
    if not channel then return Shared.Fail("未知招聘渠道") end

    -- 从候选人池中挑选录用（推荐交互：先看人，再确认）；池失效优先提示，避免被容量/资金信息掩盖
    local candidate = nil
    local pool = sim.state.staffHire
    if payload.candidateIndex ~= nil then
        if not pool or pool.channel ~= channel.id then
            return Shared.Fail("候选人已失效，请重新打开招聘")
        end
        candidate = pool.candidates[tonumber(payload.candidateIndex)]
        if not candidate then return Shared.Fail("候选人已失效，请重新打开招聘") end
    end

    local cap = StaffService.GetCapacity(sim)
    if CountStaff(sim.state) >= (cap.staffSlots or 1) then
        return Shared.Fail(string.format("工位已满（%d/%d），请到「房间」页升级办公室后再招聘", CountStaff(sim.state), cap.staffSlots or 1))
    end
    -- 招聘会费用已由 StartStaffRecruit 开场时支付（候选池仍在即已付费）；
    -- 仅旧路径（未开招聘会直接随机录用）在此扣费
    local paidViaRecruit = sim.state.staffHire ~= nil and payload.candidateIndex ~= nil
    if not paidViaRecruit then
        if sim.state.resources.cash < channel.fee then
            return Shared.Fail("资金不足，招聘费 " .. tostring(channel.fee))
        end
        sim.state.resources.cash = sim.state.resources.cash - channel.fee
    end

    local staff
    if candidate then
        staff = NormalizeStaffRecord(candidate)
    else
        -- 旧路径兼容：未指定候选时直接随机招聘
        local job = payload.job or STAFF_JOBS[math.random(1, #STAFF_JOBS)]
        if not Catalogs.STAFF_JOBS[job] then job = "composer" end
        staff = Schema.CreateStaff(job, { boost = channel.boost })
    end
    sim.state.staffHire = nil
    sim.state.staff[staff.id] = staff
    Shared.PushNotice(sim.state, string.format("招聘成功：%s · %s · %s", staff.name, Catalogs.STAFF_JOBS[staff.job].label, channel.label))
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

--- 旧版「升级工作室」命令：等价于升级办公室（房间等级体系）
function StaffService.UpgradeStudio(sim, payload)
    local RoomService = require("IdolCompany.Domain.RoomService")
    return RoomService.UpgradeStudio(sim, payload)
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
    staff.trainStartedAt = sim.state.now
    staff.trainAcceleratedSeconds = 0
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

    -- 情绪不走发现词条（公司等级 + 资金解锁），这里只产出消耗轴
    local result = Schema.AddConsumableTag(sim.state.tags, axis, picked)

    Shared.PushNotice(sim.state, string.format("今日词条：%s 产出【%s/%s】", staff.name, axis, picked.name))
    sim:_SyncLegacyViews()
    -- 返回权威的当日已用次数/上限，供客户端即时刷新按钮次数与飘字
    return Shared.Ok("已产出词条【" .. tostring(result.name) .. "】", {
        axis = axis,
        tag = result,
        dailyTagUsed = staff.dailyTagUsed,
        dailyTagLimit = limit,
    })
end

function StaffService.AdvanceResearch(sim, hours)
    local state = sim.state
    StaffService.NormalizeState(sim)
    -- 办公室装饰提供额外灵感/小时（全额，仅办公室生效）
    local DecorService = require("IdolCompany.Domain.DecorService")
    local decorRate = DecorService.GetInspirationRate(state)
    for _, staff in pairs(state.staff or {}) do
        if not Schema.IsStaffBusy(staff, state.now) then
            local rate = Schema.StaffInspirationPerHour(staff)
            state.resources.inspiration = (state.resources.inspiration or 0) + (rate + decorRate) * hours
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
