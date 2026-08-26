--[[
  SpeedUpService — 加速道具（加速券）
  用途：挂机行为（制作歌曲/制作专辑/房间训练/录音/拍摄MV）即时加速。
  规则：
    - 四种券：5/10/30/60 分钟，可累计选择；选择总时长允许超出剩余时间（超出部分不返还）。
    - 加速 = 缩短对应任务的 endsAt；加速到 0 时立即结算（调用对应 Advance*）。
    - 库存持久化在 state.speedUp.items，旧档自动补默认结构。
    - 获取途径：开局赠送 / 资金购买 / 调试发放。
]]

local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Shared = require("IdolCompany.Domain.Shared")

local SpeedUpService = {}

local SPEED_UP_TARGET_TYPES = {
    song_produce = "song_produce",
    album_assemble = "album_assemble",
    practice = "practice",
    recording = "recording",
    mv_shooting = "mv_shooting",
    staff_train = "staff_train",
    room_upgrade = "room_upgrade",
}

function SpeedUpService.IsTargetType(targetType)
    return SPEED_UP_TARGET_TYPES[targetType] ~= nil
end

--- 归一化：旧档/快照缺 speedUp 字段时补齐，保证任何入口读到的结构一致。
function SpeedUpService.NormalizeState(state)
    if type(state) ~= "table" then return state end
    state.speedUp = state.speedUp or {}
    local bag = state.speedUp.items
    if type(bag) ~= "table" then
        bag = {}
        state.speedUp.items = bag
    end
    for _, def in pairs(Catalogs.SPEED_UP_ITEMS) do
        bag[def.id] = math.max(0, math.floor(tonumber(bag[def.id]) or 0))
    end
    return state
end

--- 当前各券库存（按 SPEED_UP_ORDER 返回 itemId → count）
function SpeedUpService.GetInventory(sim)
    local state = SpeedUpService.NormalizeState(sim.state)
    local out = {}
    for _, itemId in ipairs(Catalogs.SPEED_UP_ORDER) do
        out[itemId] = state.speedUp.items[itemId] or 0
    end
    return out
end

--- 发放加速券（内部）。reason 非空时记录经营日志。
function SpeedUpService.Grant(sim, itemId, count, reason)
    local state = SpeedUpService.NormalizeState(sim.state)
    local def = Catalogs.SPEED_UP_ITEMS[itemId]
    if not def then return false end
    count = math.max(0, math.floor(tonumber(count) or 0))
    if count <= 0 then return true end
    state.speedUp.items[itemId] = (state.speedUp.items[itemId] or 0) + count
    if reason and reason ~= "" then
        Shared.PushNotice(state, string.format("%s ×%d%s（当前 %d）", def.label, count, reason, state.speedUp.items[itemId]))
    end
    return true
end

--- 开局赠送：四种券各 2 张。
function SpeedUpService.GrantStarter(sim)
    local state = SpeedUpService.NormalizeState(sim.state)
    for _, itemId in ipairs(Catalogs.SPEED_UP_ORDER) do
        state.speedUp.items[itemId] = (state.speedUp.items[itemId] or 0) + 2
    end
    Shared.PushNotice(state, "开局赠送：5/10/30/60 分钟加速券各 ×2")
end

--- 解析加速目标。
--- 返回 { label, remaining, reduce = fn(seconds), complete = fn() } 或 nil, 错误信息。
--- reduce：按秒缩短剩余时间；complete：目标已归零时立即结算（训练/休息按剩余时长一次性结算并释放成员）。
function SpeedUpService.ResolveTarget(sim, targetType, targetId)
    local state = sim.state
    local now = state.now or 0

    if targetType == "song_produce" then
        local song = targetId and state.songs and state.songs[targetId]
        if not song then return nil, "歌曲不存在" end
        if song.state ~= "producing" or not song.produceEndsAt then
            return nil, "该歌曲不在制作中"
        end
        local ProductionService = require("IdolCompany.Domain.ProductionService")
        return {
            label = string.format("制作歌曲《%s》", song.title or "未命名"),
            remaining = math.max(0, song.produceEndsAt - now),
            reduce = function(seconds)
                song.produceEndsAt = math.max(now, song.produceEndsAt - seconds)
                song.produceAcceleratedSeconds = (song.produceAcceleratedSeconds or 0) + seconds
            end,
            complete = function()
                song.produceEndsAt = now
                ProductionService.AdvanceProducing(sim)
            end,
        }
    end

    if targetType == "album_assemble" then
        local album = targetId and state.albums and state.albums[targetId]
        if not album then return nil, "专辑不存在" end
        if album.state ~= "assembling" or not album.assembleEndsAt then
            return nil, "该专辑不在制作中"
        end
        local AlbumService = require("IdolCompany.Domain.AlbumService")
        return {
            label = string.format("制作专辑《%s》", album.title or "未命名"),
            remaining = math.max(0, album.assembleEndsAt - now),
            reduce = function(seconds)
                album.assembleEndsAt = math.max(now, album.assembleEndsAt - seconds)
                album.assembleAcceleratedSeconds = (album.assembleAcceleratedSeconds or 0) + seconds
            end,
            complete = function()
                album.assembleEndsAt = now
                AlbumService.AdvanceAssembling(sim)
            end,
        }
    end

    if targetType == "practice" then
        local schedule
        for _, s in ipairs(state.schedules or {}) do
            if s.id == targetId then
                schedule = s
                break
            end
        end
        if not schedule then return nil, "日程不存在" end
        -- 同时支持房间训练与休息室休息（两种都是 schedules 中的挂机日程）
        if schedule.kind ~= "practice" and schedule.kind ~= "rest" then
            return nil, "该日程不在进行中"
        end
        if (tonumber(schedule.endsAt) or now) <= now then
            return nil, "该日程不在进行中"
        end
        local PracticeService = require("IdolCompany.Domain.PracticeService")
        local label
        if schedule.kind == "rest" then
            label = "休息 · 恢复状态"
        else
            local target = Catalogs.PRACTICE_TARGETS[schedule.target]
            label = "训练 · " .. ((target and target.label) or "练习")
        end
        return {
            label = label,
            remaining = math.max(0, schedule.endsAt - now),
            reduce = function(seconds)
                schedule.endsAt = math.max(now, schedule.endsAt - seconds)
                schedule.acceleratedSeconds = (schedule.acceleratedSeconds or 0) + seconds
            end,
            complete = function()
                -- 按当前剩余时长一次性结算收益并释放成员（reduce 未执行，endsAt 仍是原值）
                PracticeService.SkipSchedule(sim, schedule)
            end,
        }
    end

    if targetType == "recording" then
        local song = targetId and state.songs and state.songs[targetId]
        if not song then return nil, "歌曲不存在" end
        if song.state ~= "recording" or not song.recordEndsAt then
            return nil, "该歌曲不在录音中"
        end
        local SongLibraryService = require("IdolCompany.Domain.SongLibraryService")
        return {
            label = string.format("录音《%s》", song.title or "未命名"),
            remaining = math.max(0, song.recordEndsAt - now),
            reduce = function(seconds)
                song.recordEndsAt = math.max(now, song.recordEndsAt - seconds)
                song.recordAcceleratedSeconds = (song.recordAcceleratedSeconds or 0) + seconds
            end,
            complete = function()
                song.recordEndsAt = now
                SongLibraryService.AdvanceRecording(sim)
            end,
        }
    end

    if targetType == "mv_shooting" then
        local song = targetId and state.songs and state.songs[targetId]
        if not song then return nil, "歌曲不存在" end
        if song.mvState ~= "shooting" or not song.mvEndsAt then
            return nil, "该歌曲不在拍摄 MV"
        end
        local SongLibraryService = require("IdolCompany.Domain.SongLibraryService")
        return {
            label = string.format("拍摄 MV《%s》", song.title or "未命名"),
            remaining = math.max(0, song.mvEndsAt - now),
            reduce = function(seconds)
                song.mvEndsAt = math.max(now, song.mvEndsAt - seconds)
                song.mvAcceleratedSeconds = (song.mvAcceleratedSeconds or 0) + seconds
            end,
            complete = function()
                song.mvEndsAt = now
                SongLibraryService.AdvanceMusicVideo(sim)
            end,
        }
    end

    if targetType == "staff_train" then
        local staff = targetId and state.staff and state.staff[targetId]
        if not staff then return nil, "员工不存在" end
        if not staff.trainEndsAt or (tonumber(staff.trainEndsAt) or 0) <= now then
            return nil, "该员工不在培训中"
        end
        local StaffService = require("IdolCompany.Domain.StaffService")
        local def = Catalogs.STAFF_TRAINING[staff.trainKind]
        return {
            label = string.format("培训 · %s", (def and def.label) or "培训"),
            remaining = math.max(0, staff.trainEndsAt - now),
            reduce = function(seconds)
                staff.trainEndsAt = math.max(now, staff.trainEndsAt - seconds)
                staff.trainAcceleratedSeconds = (staff.trainAcceleratedSeconds or 0) + seconds
            end,
            complete = function()
                staff.trainEndsAt = now
                StaffService.AdvanceTraining(sim)
            end,
        }
    end

    if targetType == "room_upgrade" then
        local RoomService = require("IdolCompany.Domain.RoomService")
        -- 子房间（practice_1/lounge_1）归一为设施主键，升级任务挂在主键房间上
        local roomKey = RoomService.NormalizeRoomKey(targetId)
        local rooms = RoomService.NormalizeState(state)
        local room = rooms and rooms[roomKey]
        if not room or not room.upgrade then return nil, "该房间不在升级中" end
        local upgrade = room.upgrade
        if (tonumber(upgrade.endsAt) or now) <= now then
            return nil, "该房间升级即将完成"
        end
        local info = RoomService.GetUpgradeInfo(sim, roomKey)
        return {
            label = string.format("升级%s · Lv.%d → Lv.%d",
                (info and info.label) or tostring(roomKey),
                (RoomService.GetRoomLevel(state, roomKey)),
                upgrade.targetLevel),
            remaining = math.max(0, upgrade.endsAt - now),
            reduce = function(seconds)
                upgrade.endsAt = math.max(now, upgrade.endsAt - seconds)
                upgrade.acceleratedSeconds = (upgrade.acceleratedSeconds or 0) + seconds
            end,
            complete = function()
                -- 加速到 0：立即完成升级（设置新等级并清空升级任务）
                RoomService.CompleteUpgrade(sim, roomKey)
            end,
        }
    end

    return nil, "未知加速目标"
end

--- 使用加速券加速指定挂机任务。
--- payload: { targetType, targetId, items = { [itemId] = count } }
function SpeedUpService.UseSpeedUpItems(sim, payload)
    payload = payload or {}
    local state = SpeedUpService.NormalizeState(sim.state)
    local targetType = payload.targetType
    local target, err = SpeedUpService.ResolveTarget(sim, targetType, payload.targetId)
    if not target then return Shared.Fail(err or "加速目标无效") end
    local remaining = target.remaining
    if remaining <= 0 then
        return Shared.Fail(target.label .. "即将完成，无需加速")
    end

    local items = payload.items
    if type(items) ~= "table" then return Shared.Fail("请选择加速券") end
    local consume, totalSeconds = {}, 0
    for itemId, count in pairs(items) do
        local def = Catalogs.SPEED_UP_ITEMS[itemId]
        count = math.floor(tonumber(count) or 0)
        if not def then return Shared.Fail("未知加速券") end
        if count < 0 then return Shared.Fail("加速券数量无效") end
        if count > 0 then
            if (state.speedUp.items[itemId] or 0) < count then
                return Shared.Fail(string.format("%s 数量不足（持有 %d）", def.label, state.speedUp.items[itemId] or 0))
            end
            consume[itemId] = count
            totalSeconds = totalSeconds + count * def.seconds
        end
    end
    if totalSeconds <= 0 then return Shared.Fail("请选择要使用的加速券") end
    -- 规则：允许总时长超出剩余时间 —— 超出部分直接结算任务（不返还），不报错

    for itemId, count in pairs(consume) do
        state.speedUp.items[itemId] = state.speedUp.items[itemId] - count
    end

    local completed = remaining - totalSeconds <= 0
    if completed then
        target.complete()
    else
        target.reduce(totalSeconds)
    end

    local consumedTexts = {}
    for itemId, count in pairs(consume) do
        local def = Catalogs.SPEED_UP_ITEMS[itemId]
        table.insert(consumedTexts, string.format("%s×%d", def.label, count))
    end
    table.sort(consumedTexts)
    Shared.PushNotice(state, string.format("使用加速券：%s 加速 %s（%s）",
        target.label, Time.FormatDuration(totalSeconds), table.concat(consumedTexts, "、")))
    sim:_SyncLegacyViews()
    return Shared.Ok(completed and "加速完成" or "加速成功", {
        reduced = totalSeconds,
        remaining = math.max(0, remaining - totalSeconds),
        completed = completed,
    })
end

--- 调试：全种类加速券各 +count。
function SpeedUpService.DebugAddSpeedUpItems(sim, payload)
    payload = payload or {}
    local state = SpeedUpService.NormalizeState(sim.state)
    local count = math.max(1, math.floor(tonumber(payload.count) or 10))
    for _, itemId in ipairs(Catalogs.SPEED_UP_ORDER) do
        state.speedUp.items[itemId] = (state.speedUp.items[itemId] or 0) + count
    end
    Shared.PushNotice(state, string.format("调试：全加速券 +%d", count))
    sim:_SyncLegacyViews()
    return Shared.Ok("已发放加速券", SpeedUpService.GetInventory(sim))
end

return SpeedUpService
