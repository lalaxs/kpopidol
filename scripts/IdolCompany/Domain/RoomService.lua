--[[
  RoomService — 房间等级统一体系

  五个房间（办公室/练习室/制作室/休息室/教学室）各有等级（1~5），
  升级条件统一为双门槛：公司等级达标 + 消耗资金。
  升级效果见 Catalogs.ROOM_LEVELS：
    · office    ：组合数量上限 / 员工工位 / 偶像在册上限 / 同时制作队列
    · practice  ：训练收益 / 可训练时长 / 单间容量（全部练习间共享）
    · studio    ：录音时长 / 录音品质 / MV 时长 / 同时录音 / 同时拍 MV（录音棚+摄影棚共享）
    · lounge    ：恢复效率 / 可休息时长 / 容量
    · classroom ：教学收益 / 可上课时长 / 班级容量
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")
local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
local DecorService = require("IdolCompany.Domain.DecorService")

local RoomService = {}

RoomService.ROOM_LABELS = {
    office = "办公室",
    practice = "练习室",
    studio = "制作室",
    lounge = "休息室",
    classroom = "教学室",
}

--- 归一化房间状态。
--- 入参可传 simulation 或 state 表。
function RoomService.NormalizeState(sim)
    local state = sim and (sim.state or sim)
    if not state then return nil end
    Schema.NormalizeRooms(state)
    return state.rooms
end

--- 子房间 id（practice_1/practice_2… / lounge_1/lounge_2…）归一为设施主键。
local function ResolveRoomKey(roomId)
    if type(roomId) == "string" and roomId:find("^practice_") then
        return "practice"
    end
    if type(roomId) == "string" and roomId:find("^lounge_") then
        return "lounge"
    end
    return roomId
end

--- 公开的子房间 → 主键归一化（供加速弹窗等外部按 targetId 查找升级任务）
function RoomService.NormalizeRoomKey(roomId)
    return ResolveRoomKey(roomId)
end

local function RoomLabel(roomId)
    local key = ResolveRoomKey(roomId)
    local suffix = type(roomId) == "string" and roomId:match("_(%d+)$")
    return (RoomService.ROOM_LABELS[key] or key) .. (suffix and (" " .. suffix) or "")
end

--- 当前房间等级（1~max）
function RoomService.GetRoomLevel(state, roomId)
    roomId = ResolveRoomKey(roomId)
    local rooms = RoomService.NormalizeState(state)
    local room = rooms and rooms[roomId]
    if not room then return 1 end
    return MathUtil.Clamp(math.floor(tonumber(room.level) or 1), 1, Catalogs.MaxRoomLevel(roomId))
end

--- 当前等级定义（Catalogs.ROOM_LEVELS[roomId].defs[level]）
function RoomService.GetRoomDef(state, roomId)
    roomId = ResolveRoomKey(roomId)
    return Catalogs.RoomLevelDef(roomId, RoomService.GetRoomLevel(state, roomId))
end

-- ===== 办公室容量（组合/工位/偶像/队列） =====

function RoomService.GetGroupCap(state)
    return RoomService.GetRoomDef(state, "office").groupCap or 2
end

function RoomService.GetIdolCap(state)
    return RoomService.GetRoomDef(state, "office").idolCap or 6
end

function RoomService.GetStaffSlots(state)
    return RoomService.GetRoomDef(state, "office").staffSlots or 1
end

function RoomService.GetProduceSlots(state)
    return RoomService.GetRoomDef(state, "office").produceSlots or 1
end

-- ===== 练习室 / 教学室：收益倍率、时长、容量 =====

--- 训练/教学收益倍率（practice / classroom 共用 gainMul，叠加装饰增益）
function RoomService.GetRoomGainMul(state, roomId)
    local def = RoomService.GetRoomDef(state, roomId)
    local mul = tonumber(def.gainMul) or 1
    local kind = roomId == "classroom" and "teach" or "train"
    return mul * DecorService.GetGainMul(state, roomId, kind)
end

--- 房间允许的时长列表（hours = {1/6,1/2,1,...}，单位小时）
function RoomService.GetAllowedHours(state, roomId)
    local def = RoomService.GetRoomDef(state, roomId)
    return def and def.hours or { 1/6, 1/2, 1 }
end

function RoomService.IsHourAllowed(state, roomId, hours)
    local target = tonumber(hours)
    if not target then return false end
    for _, h in ipairs(RoomService.GetAllowedHours(state, roomId)) do
        if math.abs(tonumber(h) - target) < 1e-6 then return true end
    end
    return false
end

--- 房间容量（practice 单间 / studio / lounge / classroom）
function RoomService.GetRoomCapacity(state, roomId)
    local def = RoomService.GetRoomDef(state, roomId)
    return (def and def.capacity) or 6
end

-- ===== 休息室：恢复效率 =====

function RoomService.GetLoungeRecoverMul(state, roomId)
    local def = RoomService.GetRoomDef(state, roomId or "lounge")
    return (tonumber(def.recoverMul) or 1) * DecorService.GetGainMul(state, roomId or "lounge", "recover")
end

-- ===== 制作室：录音 / MV =====

function RoomService.GetStudioDef(state)
    return RoomService.GetRoomDef(state, "studio")
end

--- 实际录音时长（小时，含等级缩短）
function RoomService.RecordHours(state)
    local def = RoomService.GetStudioDef(state)
    return math.max(0.5, (Catalogs.RECORDING and Catalogs.RECORDING.hours or 4) * (def.recordMul or 1))
end

--- 实际 MV 拍摄时长（小时，含等级缩短）
function RoomService.MvHours(state)
    local def = RoomService.GetStudioDef(state)
    return math.max(0.5, ((Catalogs.MV and Catalogs.MV.hours) or 6) * (def.mvMul or 1))
end

--- 录音品质加成（AdvanceRecording 结算用，叠加装饰增益）
function RoomService.RecordQuality(state)
    local def = RoomService.GetStudioDef(state)
    return (tonumber(def.recordQuality) or 1) * DecorService.GetGainMul(state, "studio", "quality")
end

--- 同时可录制的曲目数
function RoomService.RecordTracks(state)
    return RoomService.GetStudioDef(state).recordTracks or 1
end

--- 同时可拍摄的 MV 数
function RoomService.MvSlots(state)
    return RoomService.GetStudioDef(state).mvSlots or 1
end

-- ===== 升级信息与升级命令 =====

local function FormatHours(hours)
    local parts = {}
    for _, h in ipairs(hours) do
        table.insert(parts, Time.FormatHours(h))
    end
    return table.concat(parts, " / ")
end

local function FormatMul(mul)
    return string.format("×%.2f", tonumber(mul) or 1)
end

--- 升级效果对比行（当前 vs 下一级），供升级弹窗展示
local function BuildEffectRows(roomId, def, nextDef)
    local roomKey = ResolveRoomKey(roomId)
    local rows = {}
    local function add(label, currentText, nextText)
        table.insert(rows, { label = label, current = currentText, next = nextText })
    end
    if roomKey == "office" then
        add("组合数量上限", tostring(def.groupCap), tostring(nextDef.groupCap))
        add("员工工位", tostring(def.staffSlots), tostring(nextDef.staffSlots))
        add("偶像在册上限", tostring(def.idolCap), tostring(nextDef.idolCap))
        add("同时制作队列", tostring(def.produceSlots), tostring(nextDef.produceSlots))
    elseif roomKey == "practice" then
        add("训练收益", FormatMul(def.gainMul), FormatMul(nextDef.gainMul))
        add("可训练时长", FormatHours(def.hours), FormatHours(nextDef.hours))
        add("单间容量", tostring(def.capacity) .. " 人", tostring(nextDef.capacity) .. " 人")
    elseif roomId == "studio" then
        add("录音时长", FormatMul(def.recordMul), FormatMul(nextDef.recordMul))
        add("录音品质", FormatMul(def.recordQuality), FormatMul(nextDef.recordQuality))
        add("MV 时长", FormatMul(def.mvMul), FormatMul(nextDef.mvMul))
        add("同时录音", tostring(def.recordTracks) .. " 首", tostring(nextDef.recordTracks) .. " 首")
        add("同时拍 MV", tostring(def.mvSlots) .. " 首", tostring(nextDef.mvSlots) .. " 首")
    elseif roomKey == "lounge" then
        add("恢复效率", FormatMul(def.recoverMul), FormatMul(nextDef.recoverMul))
        add("可休息时长", FormatHours(def.hours), FormatHours(nextDef.hours))
        add("容量", tostring(def.capacity) .. " 人", tostring(nextDef.capacity) .. " 人")
    elseif roomId == "classroom" then
        add("教学收益", FormatMul(def.gainMul), FormatMul(nextDef.gainMul))
        add("可上课时长", FormatHours(def.hours), FormatHours(nextDef.hours))
        add("班级容量", tostring(def.capacity) .. " 人", tostring(nextDef.capacity) .. " 人")
    end
    return rows
end

--- 升级信息（供升级弹窗与升级校验复用）
function RoomService.GetUpgradeInfo(sim, roomId)
    local state = sim and (sim.state or sim)
    if not state then return nil end
    local roomKey = ResolveRoomKey(roomId)
    local config = Catalogs.RoomLevelConfig(roomKey)
    if not config then return nil end
    local rooms = RoomService.NormalizeState(state)
    local level = RoomService.GetRoomLevel(state, roomId)
    local def = Catalogs.RoomLevelDef(roomId, level)
    local isMax = level >= config.maxLevel
    local nextDef = not isMax and Catalogs.RoomLevelDef(roomId, level + 1) or nil
    local companyLevel = CompanyGrowthService.NormalizeState({ state = state }).level
    local cash = (state.resources and state.resources.cash) or 0
    -- 进行中升级任务（升级期间不可再次升级）
    local upgrade = rooms[roomKey] and rooms[roomKey].upgrade or nil
    local now = state.now or 0
    local upgradeRemain = 0
    local upgradeProgress = 0
    if upgrade then
        upgradeRemain = math.max(0, (tonumber(upgrade.endsAt) or 0) - now)
        local total = tonumber(upgrade.totalSeconds) or 1
        local elapsed = math.max(0, now - (tonumber(upgrade.startedAt) or 0) + (tonumber(upgrade.acceleratedSeconds) or 0))
        upgradeProgress = MathUtil.Clamp(elapsed / total, 0, 1)
    end
    return {
        roomId = roomId,
        label = RoomLabel(roomId),
        level = def.level,
        maxLevel = config.maxLevel,
        isMax = isMax,
        nextLevel = nextDef and nextDef.level or nil,
        fee = nextDef and nextDef.fee or 0,
        needCompanyLevel = nextDef and nextDef.companyLevel or nil,
        companyLevel = companyLevel,
        levelOk = nextDef and companyLevel >= nextDef.companyLevel or false,
        canAfford = nextDef and cash >= nextDef.fee or false,
        cash = cash,
        effects = nextDef and BuildEffectRows(roomId, def, nextDef) or {},
        -- 升级任务状态：进行中（含剩余时间与进度，供弹窗/进度条展示）
        isUpgrading = upgrade ~= nil,
        upgradeTargetLevel = upgrade and upgrade.targetLevel or nil,
        upgradeRemain = upgradeRemain,
        upgradeProgress = upgradeProgress,
        upgradeEndsAt = upgrade and tonumber(upgrade.endsAt) or nil,
    }
end

--- 房间等级概要（升级行展示用）
function RoomService.GetRoomInfo(sim, roomId)
    local state = sim and (sim.state or sim)
    if not state then return nil end
    local roomKey = ResolveRoomKey(roomId)
    local config = Catalogs.RoomLevelConfig(roomKey)
    local level = RoomService.GetRoomLevel(state, roomId)
    local rooms = RoomService.NormalizeState(state)
    local upgrade = rooms[roomKey] and rooms[roomKey].upgrade or nil
    return {
        roomId = roomId,
        label = RoomLabel(roomId),
        level = level,
        maxLevel = config and config.maxLevel or 1,
        isMax = level >= (config and config.maxLevel or 1),
        isUpgrading = upgrade ~= nil,
        upgradeTargetLevel = upgrade and upgrade.targetLevel or nil,
        upgradeRemain = upgrade and math.max(0, (tonumber(upgrade.endsAt) or 0) - (state.now or 0)) or 0,
    }
end

--- 升级任务字段：升级命令启动时写入 room.upgrade，
--- 推进循环（AdvanceRoomUpgrades）在到期时完成升级。
--- 加速逻辑通过缩短 endsAt / 累计 acceleratedSeconds 提前完成。

--- 完成房间升级（推进到期 / 加速耗尽共用）：设置新等级并清空升级任务。
--- @return number|nil 新等级；无进行中升级返回 nil
function RoomService.CompleteUpgrade(sim, roomKey)
    local state = sim and (sim.state or sim)
    if not state then return nil end
    local rooms = RoomService.NormalizeState(state)
    local room = rooms and rooms[roomKey]
    if not room or not room.upgrade then return nil end
    local upgrade = room.upgrade
    local targetLevel = upgrade.targetLevel
    room.level = targetLevel
    room.upgrade = nil
    Shared.PushNotice(state, string.format("%s升至 Lv.%d 级", RoomLabel(roomKey), targetLevel))
    if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
    return targetLevel
end

--- 推进房间升级任务：检查所有房间进行中的升级，到期时完成。
--- 由模拟推进循环（SimulationFacade:_Advance）每帧调用。
function RoomService.AdvanceRoomUpgrades(sim)
    local state = sim and (sim.state or sim)
    if not state then return end
    local rooms = state.rooms
    if type(rooms) ~= "table" then return end
    for roomKey, room in pairs(rooms) do
        if type(room) == "table" and room.upgrade then
            if (tonumber(room.upgrade.endsAt) or 0) <= (state.now or 0) then
                RoomService.CompleteUpgrade(sim, roomKey)
            end
        end
    end
end

--- 核心升级命令：公司等级达标 + 资金充足 → 扣款并启动升级任务
--- （升级耗时后完成，见 Catalogs.ROOM_LEVELS[].upgradeHours）
function RoomService.UpgradeRoom(sim, payload)
    payload = payload or {}
    local roomId = payload.roomId
    local roomKey = ResolveRoomKey(roomId)
    if not Catalogs.RoomLevelConfig(roomKey) then
        return Shared.Fail("未知房间")
    end
    local info = RoomService.GetUpgradeInfo(sim, roomId)
    if not info then return Shared.Fail("未知房间") end
    if info.isMax then
        return Shared.Fail("该房间已满级")
    end
    if info.isUpgrading then
        return Shared.Fail("该房间正在升级中")
    end
    if not info.levelOk then
        return Shared.Fail(string.format("公司等级不足：需 Lv.%d（当前 Lv.%d）",
            info.needCompanyLevel, info.companyLevel))
    end
    if not info.canAfford then
        return Shared.Fail(string.format("资金不足：升级需 %d（当前 %d）", info.fee, info.cash))
    end
    -- 升级耗时（目标等级 def.upgradeHours，缺省 2 小时）
    local nextDef = Catalogs.RoomLevelDef(roomKey, info.nextLevel)
    local totalSeconds = (tonumber(nextDef and nextDef.upgradeHours) or 2) * Time.HOUR
    local rooms = RoomService.NormalizeState(sim)
    sim.state.resources.cash = sim.state.resources.cash - info.fee
    rooms[roomKey].upgrade = {
        targetLevel = info.nextLevel,
        startedAt = sim.state.now,
        endsAt = sim.state.now + totalSeconds,
        totalSeconds = totalSeconds,
        acceleratedSeconds = 0,
    }
    Shared.PushNotice(sim.state, string.format("%s升级开始：约 %s 后升至 Lv.%d",
        info.label, Time.FormatDuration(totalSeconds), info.nextLevel))
    sim:_SyncLegacyViews()
    return Shared.Ok("升级开始", {
        roomId = roomId,
        targetLevel = info.nextLevel,
        endsAt = rooms[roomKey].upgrade.endsAt,
        cash = sim.state.resources.cash,
    })
end

--- 旧版「工作室升级」命令：等价于升级办公室
function RoomService.UpgradeStudio(sim, payload)
    payload = payload or {}
    payload.roomId = "office"
    return RoomService.UpgradeRoom(sim, payload)
end

return RoomService
