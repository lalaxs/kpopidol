-- 拆分自 Data/Schema.lua：员工数据域（经 Schema 聚合导出）
local Schema = {}

local Id = require("IdolCompany.Core.Id")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")

local function Pick(list)
    return list[math.random(1, #list)]
end

local function RandomStyle()
    return Pick(Catalogs.STYLES).id
end

function Schema.StaffAttrValue(staff, attr)
    if not staff then return 0 end
    local attrs = staff.attrs or {}
    if attr == "arrange" then
        return tonumber(attrs.arrange or attrs.craft) or 0
    elseif attr == "melody" then
        return tonumber(attrs.melody or attrs.muse) or 0
    elseif attr == "lyric" then
        return tonumber(attrs.lyric or attrs.mastery) or 0
    end
    return tonumber(attrs[attr]) or 0
end

function Schema.NormalizeStaffAttrs(raw, job, opts)
    raw = raw or {}
    opts = opts or {}
    local jobDef = Catalogs.STAFF_JOBS[job]
    local primary = jobDef and jobDef.primaryAttr or "arrange"
    local function pick(attr, legacy)
        local value = raw[attr]
        if value == nil then value = raw[legacy] end
        return MathUtil.Clamp(tonumber(value) or 40, 1, 99)
    end
    local attrs = {
        arrange = pick("arrange", "craft"),
        melody = pick("melody", "muse"),
        lyric = pick("lyric", "mastery"),
    }
    -- 仅创建时抬主属性，避免培训副属性后被每帧冲掉
    if opts.ensurePrimary then
        local otherMax = 0
        for key, value in pairs(attrs) do
            if key ~= primary and value > otherMax then otherMax = value end
        end
        if attrs[primary] <= otherMax then
            attrs[primary] = MathUtil.Clamp(otherMax + 6, 1, 99)
        end
    end
    return attrs
end

function Schema.CalcStaffSalary(job, level, attrs)
    local base = Catalogs.STAFF_JOBS[job] and Catalogs.STAFF_JOBS[job].baseSalary or 10000
    attrs = attrs or {}
    local avg = ((attrs.arrange or 50) + (attrs.melody or 50) + (attrs.lyric or 50)) / 3
    return MathUtil.Round(base * (0.8 + (level or 1) * 0.07 + avg / 400))
end

function Schema.StaffExpToNext(level)
    return Catalogs.StaffExpToNext(level)
end

function Schema.StaffInspirationPerHour(staff)
    return Catalogs.StaffInspirationPerHour(staff)
end

function Schema.StaffDailyTagLimit(staff)
    return Catalogs.StaffDailyTagLimit(staff and staff.level or 1)
end

function Schema.ApplyStaffExp(staff, amount)
    if not staff then return 0 end
    local gained = math.max(0, MathUtil.Round(tonumber(amount) or 0))
    if gained <= 0 then return 0 end
    staff.exp = math.max(0, tonumber(staff.exp) or 0) + gained
    local maxLevel = Catalogs.STAFF_MAX_LEVEL or 20
    local leveled = 0
    while (staff.level or 1) < maxLevel do
        local need = Schema.StaffExpToNext(staff.level or 1)
        if (staff.exp or 0) < need then break end
        staff.exp = (staff.exp or 0) - need
        staff.level = (staff.level or 1) + 1
        leveled = leveled + 1
        staff.attrs = Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
        for _, key in ipairs({ "arrange", "melody", "lyric" }) do
            staff.attrs[key] = MathUtil.Clamp((staff.attrs[key] or 40) + 1, 1, 99)
        end
    end
    if (staff.level or 1) >= maxLevel then
        staff.level = maxLevel
        staff.exp = math.min(staff.exp or 0, Schema.StaffExpToNext(maxLevel) - 1)
    end
    staff.dailyTagLimit = Schema.StaffDailyTagLimit(staff)
    staff.dailySalary = Schema.CalcStaffSalary(staff.job, staff.level, staff.attrs)
    return gained
end

function Schema.IsStaffBusy(staff, now)
    if not staff then return false end
    if staff.busySongId then return true end
    local untilAt = tonumber(staff.trainEndsAt)
    return untilAt ~= nil and (tonumber(now) or 0) < untilAt
end

function Schema.StaffStatus(staff, now)
    if not staff then return "idle" end
    if staff.busySongId then return "producing" end
    local untilAt = tonumber(staff.trainEndsAt)
    if untilAt and (tonumber(now) or 0) < untilAt then return "training" end
    return "idle"
end

function Schema.CreateStaff(job, options)
    options = options or {}
    if not Catalogs.STAFF_JOBS[job] then job = "composer" end
    local boost = (options.boost or 0) * 6
    local jobDef = Catalogs.STAFF_JOBS[job]
    local primary = jobDef and jobDef.primaryAttr or "arrange"
    local function roll(isPrimary)
        local lo = isPrimary and 48 or 32
        local hi = isPrimary and 72 or 56
        return MathUtil.Clamp(math.random(lo, hi) + boost, 20, 99)
    end
    local attrs = Schema.NormalizeStaffAttrs({
        arrange = roll(primary == "arrange"),
        melody = roll(primary == "melody"),
        lyric = roll(primary == "lyric"),
    }, job, { ensurePrimary = true })
    local level = options.level or 1
    -- 员工名字：约 15% 概率生成韩式姓名（金智秀 / 朴敏浩），其余用中式自然名
    -- 传入 usedNames（名字集合）时自动避让重名；尝试上限防止名字空间耗尽时死循环
    local gender = options.gender or (math.random() < 0.5 and "M" or "F")
    local name = options.name
    if not name then
        local used = options.usedNames
        local attempts = 0
        repeat
            if math.random() < 0.15 then
                local kPool = (gender == "M") and Catalogs.STAFF_KOREAN_MALE_NAMES or Catalogs.STAFF_KOREAN_FEMALE_NAMES
                name = Pick(Catalogs.STAFF_KOREAN_LAST_NAMES) .. Pick(kPool)
            else
                -- 中式名：单字名权重 45%（两字姓名），双字名 55%（三字姓名）
                local singlePool = (gender == "M") and Catalogs.STAFF_MALE_SINGLE_NAMES or Catalogs.STAFF_FEMALE_SINGLE_NAMES
                local doublePool = (gender == "M") and Catalogs.STAFF_MALE_NAMES or Catalogs.STAFF_FEMALE_NAMES
                local givenPool = (math.random() < 0.45) and singlePool or doublePool
                name = Pick(Catalogs.LAST_NAMES) .. Pick(givenPool)
            end
            attempts = attempts + 1
        until (not used) or (not used[name]) or attempts >= 30
    end
    local staff = {
        id = options.id or Id.Next("staff"),
        name = name,
        job = job,
        style = options.style or RandomStyle(),
        attrs = attrs,
        level = level,
        exp = options.exp or 0,
        dailySalary = Schema.CalcStaffSalary(job, level, attrs),
        dailyTagUsed = 0,
        dailyTagLimit = Schema.StaffDailyTagLimit({ level = level }),
        busySongId = nil,
        trainKind = nil,
        trainEndsAt = nil,
    }
    return staff
end


return Schema
