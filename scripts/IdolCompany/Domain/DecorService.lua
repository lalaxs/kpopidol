--[[
  DecorService — 房间装修系统

  玩家可在五个房间内摆放三类装饰（背景/墙面/落地），获得经营增益：
    · train       练习室训练收益 +%
    · teach       教学室教学收益 +%
    · recover     休息室恢复效率 +%
    · quality     制作室录音品质 +%
    · inspiration 办公室灵感产出 +/h
  物品首次摆放需购买（扣资金），购得后永久拥有、可在房间间自由移动；
  物品放到「适配房间」全额生效，放到其他房间减半生效。
  数据落在 state.rooms[roomId].decor[slotId] = itemId，state.decorOwned[itemId] = true。
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local Shared = require("IdolCompany.Domain.Shared")

-- RoomService 与本模块互相依赖（增益叠加），延迟到函数内 require 打破循环
local function RoomService()
    return require("IdolCompany.Domain.RoomService")
end

local DecorService = {}

DecorService.LAYER_LABELS = {
    backdrop = "背景物品",
    wall = "墙面物品",
    floor = "落地物品",
}

local BONUS_KIND_LABELS = {
    train = "训练收益",
    teach = "教学收益",
    recover = "恢复效率",
    quality = "录音品质",
    inspiration = "灵感产出",
}

local BONUS_KIND_TO_ROOM = {
    train = "practice",
    teach = "classroom",
    recover = "lounge",
    quality = "studio",
    inspiration = "office",
}

local function NormalizeOwned(state)
    if type(state.decorOwned) ~= "table" then
        state.decorOwned = {}
    end
    return state.decorOwned
end

--- 房间装饰表（slotId → itemId）
function DecorService.GetDecorMap(state, roomId)
    local rooms = RoomService().NormalizeState(state)
    local room = rooms and rooms[roomId]
    if not room then return {} end
    if type(room.decor) ~= "table" then room.decor = {} end
    return room.decor
end

--- 房间内已摆放列表：{ { slot = slotDef, item = itemDef } }（按槽位目录顺序）
function DecorService.GetRoomDecorList(state, roomId)
    local decor = DecorService.GetDecorMap(state, roomId)
    local list = {}
    for _, slot in ipairs(Catalogs.DECOR_SLOTS) do
        local itemId = decor[slot.id]
        local item = itemId and Catalogs.DecorItem(itemId) or nil
        if item and item.layer == slot.layer then
            table.insert(list, { slot = slot, item = item })
        end
    end
    return list
end

--- 单件物品的增益文案：+6% 训练收益 / +0.6 灵感/小时
function DecorService.BonusText(item)
    local bonus = item and item.bonus
    if not bonus then return "" end
    local label = BONUS_KIND_LABELS[bonus.kind] or "增益"
    if bonus.kind == "inspiration" then
        return string.format("+%.1f %s/小时", bonus.rate or 0, label)
    end
    return string.format("+%d%% %s", math.floor((bonus.pct or 0) * 100 + 0.5), label)
end

--- 物品适配房间标签（全额生效的房间）
function DecorService.RoomFitLabel(item)
    local roomId = item and item.roomFit
    return roomId and (RoomService().ROOM_LABELS[roomId] or roomId) or nil
end

--- 汇总某房间的装饰增益：
--- { train=0.10, teach=0.05, recover=0.05, quality=0.12, inspiration=1.4 }
--- 适配房间全额、其他房间减半。
function DecorService.GetRoomBonuses(state, roomId)
    local totals = { train = 0, teach = 0, recover = 0, quality = 0, inspiration = 0 }
    for _, entry in ipairs(DecorService.GetRoomDecorList(state, roomId)) do
        local bonus = entry.item.bonus
        if bonus and totals[bonus.kind] then
            local factor = (entry.item.roomFit == roomId) and 1 or 0.5
            if bonus.kind == "inspiration" then
                totals.inspiration = totals.inspiration + (bonus.rate or 0) * factor
            else
                totals[bonus.kind] = totals[bonus.kind] + (bonus.pct or 0) * factor
            end
        end
    end
    return totals
end

--- 增益倍率（1 + 百分比），供 RoomService 叠加
function DecorService.GetGainMul(state, roomId, kind)
    return 1 + (DecorService.GetRoomBonuses(state, roomId)[kind] or 0)
end

--- 办公室灵感加成（每小时额外值）
function DecorService.GetInspirationRate(state)
    return DecorService.GetRoomBonuses(state, "office").inspiration
end

--- 物品是否已拥有
function DecorService.IsOwned(state, itemId)
    return NormalizeOwned(state)[itemId] == true
end

--- 物品当前是否已摆在本房间某槽位
local function FindSlotOfItem(state, roomId, itemId)
    local decor = DecorService.GetDecorMap(state, roomId)
    for slotId, placedId in pairs(decor) do
        if placedId == itemId then return slotId end
    end
    return nil
end

local ROOM_KEYS = { "office", "practice", "studio", "lounge", "classroom" }

--- 物品是实物：摆放到新位置前，先清掉它在其他房间/槽位的占用
local function ClearItemFromRooms(state, roomId, itemId)
    for _, rid in ipairs(ROOM_KEYS) do
        if rid ~= roomId then
            local decor = DecorService.GetDecorMap(state, rid)
            for slotId, placedId in pairs(decor) do
                if placedId == itemId then
                    decor[slotId] = nil
                end
            end
        end
    end
end

--- 摆放装饰：校验槽位层/物品层匹配、已拥有或资金足够 → 记录并扣款
function DecorService.PlaceDecor(sim, payload)
    payload = payload or {}
    local state = sim.state
    local roomId = payload.roomId
    local slotId = payload.slotId
    local itemId = payload.itemId
    if not Catalogs.RoomLevelConfig(roomId) then
        return Shared.Fail("未知房间")
    end
    local slot = Catalogs.DecorSlot(slotId)
    if not slot then
        return Shared.Fail("未知槽位")
    end
    local item = Catalogs.DecorItem(itemId)
    if not item then
        return Shared.Fail("未知装饰")
    end
    if item.layer ~= slot.layer then
        return Shared.Fail(string.format("%s只能放在%s层", item.label, DecorService.LAYER_LABELS[item.layer] or ""))
    end
    -- 已摆在本房间其他槽位：先取下（换槽不重复收费）
    local owned = NormalizeOwned(state)
    if not owned[itemId] then
        local cash = state.resources.cash or 0
        if cash < item.price then
            return Shared.Fail(string.format("资金不足：购买需 %d（当前 %d）", item.price, cash))
        end
        state.resources.cash = cash - item.price
        owned[itemId] = true
    end
    local decor = DecorService.GetDecorMap(state, roomId)
    ClearItemFromRooms(state, roomId, itemId)
    decor[slotId] = itemId
    Shared.PushNotice(state, string.format("%s已布置「%s」", RoomService().ROOM_LABELS[roomId] or roomId, item.label))
    sim:_SyncLegacyViews()
    return Shared.Ok("布置成功", { roomId = roomId, slotId = slotId, itemId = itemId })
end

--- 移除装饰（不退款，物品保留在仓库可再摆）
function DecorService.RemoveDecor(sim, payload)
    payload = payload or {}
    local state = sim.state
    local roomId = payload.roomId
    local slotId = payload.slotId
    if not Catalogs.RoomLevelConfig(roomId) then
        return Shared.Fail("未知房间")
    end
    local slot = Catalogs.DecorSlot(slotId)
    if not slot then
        return Shared.Fail("未知槽位")
    end
    local decor = DecorService.GetDecorMap(state, roomId)
    local itemId = decor[slotId]
    if not itemId then
        return Shared.Fail("该位置没有装饰")
    end
    decor[slotId] = nil
    local item = Catalogs.DecorItem(itemId)
    Shared.PushNotice(state, string.format("已收起「%s」", item and item.label or itemId))
    sim:_SyncLegacyViews()
    return Shared.Ok("已收起", { roomId = roomId, slotId = slotId })
end

--- 装修面板数据：槽位列表（含已摆物品）+ 仓库（已拥有物品）+ 房间增益汇总
function DecorService.GetDecorOverview(sim, roomId)
    local state = sim.state
    if not Catalogs.RoomLevelConfig(roomId) then return nil end
    local decor = DecorService.GetDecorMap(state, roomId)
    local slots = {}
    for _, slot in ipairs(Catalogs.DECOR_SLOTS) do
        local itemId = decor[slot.id]
        local item = (itemId and Catalogs.DecorItem(itemId) or nil)
        if item and item.layer == slot.layer then
            table.insert(slots, {
                slot = slot,
                item = item,
                bonusText = DecorService.BonusText(item),
                fullEffect = item.roomFit == roomId,
            })
        else
            table.insert(slots, { slot = slot, item = nil })
        end
    end
    local warehouse = {}
    for itemId in pairs(NormalizeOwned(state)) do
        local item = Catalogs.DecorItem(itemId)
        if item and FindSlotOfItem(state, roomId, itemId) == nil then
            table.insert(warehouse, {
                item = item,
                bonusText = DecorService.BonusText(item),
                fullEffect = item.roomFit == roomId,
            })
        end
    end
    table.sort(warehouse, function(a, b) return a.item.id < b.item.id end)
    local shop = {}
    for _, item in ipairs(Catalogs.DECOR_ITEMS) do
        if not NormalizeOwned(state)[item.id] then
            table.insert(shop, {
                item = item,
                bonusText = DecorService.BonusText(item),
                fullEffect = item.roomFit == roomId,
            })
        end
    end
    return {
        roomId = roomId,
        slots = slots,
        warehouse = warehouse,
        shop = shop,
        bonuses = DecorService.GetRoomBonuses(state, roomId),
        cash = state.resources.cash or 0,
    }
end

--- 供 Schema 旧档兜底：确保 decorOwned 存在（ImportSaveData 后可不调用）
function DecorService.NormalizeState(state)
    Schema.NormalizeRooms(state)
    NormalizeOwned(state)
    return state
end


return DecorService
