--[[
  DecorService — 房间装修系统

  玩家可在五个房间内摆放四类装饰（墙纸/地面/墙面摆设/地面摆设），获得经营增益：
    · train       练习室训练收益 +%
    · teach       教学室教学收益 +%
    · recover     休息室恢复效率 +%
    · quality     制作室录音品质 +%
    · inspiration 办公室灵感产出 +/h
  物品首次摆放需购买（扣资金），购得后永久拥有；每件装饰仅可在其适配房间布置。

  存储结构（state.rooms[roomId].decor）：
    decor.wallpaper = itemId                 -- 墙纸：整面墙替换式
    decor.floor     = itemId                 -- 地面：整块地板替换式
    decor.wall      = { { itemId, x, y } }   -- 墙面摆设：墙上自由摆放（归一化中心）
    decor.floorItem = { { itemId, x, y } }   -- 地面摆设：地板靠墙带自由摆放（x 归一化中心，y 归一化落地位置）
  state.decorOwned[itemId] = true 表示已购买。
  重叠规则：wall / floor_item 各自内部不可重叠；墙与地面之间互不检测。
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local Shared = require("IdolCompany.Domain.Shared")

-- RoomService 与本模块互相依赖（增益叠加），延迟到函数内 require 打破循环
local function RoomService()
    return require("IdolCompany.Domain.RoomService")
end

local DecorService = {}

DecorService.ZONES = { "wallpaper", "floor", "wall", "floor_item" }

DecorService.ZONE_LABELS = {
    wallpaper = "墙纸",
    floor = "地面",
    wall = "墙面摆设",
    floor_item = "地面摆设",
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

-- 自由摆放的规范几何（分辨率无关的参考画布）：
-- 墙面区从 WALL_TOP（屏高比例，向上扩张可摆范围）延伸到地板顶边；
-- 地面摆设只允许落在靠墙带（地板区高度 0~FLOOR_BAND，仅靠墙的一条）。
-- 与 RoomRenderer 视口几何近似一致（视口 y=0.228、h=0.485、FLOOR_RATIO=0.70 →
-- floorY≈0.5675，墙区高度≈0.5075；地板区≈0.2125）。
DecorService.CANON_W = 1000
DecorService.CANON_H = 2000
DecorService.WALL_TOP = 0.06
DecorService.ZONE_H = { wall = 0.5075, floor_item = 0.21 }
DecorService.FLOOR_BAND = 0.18
DecorService.OVERLAP_GAP = 8 -- 规范像素：两件物品之间留的最小间距

local function NormalizeOwned(state)
    if type(state.decorOwned) ~= "table" then
        state.decorOwned = {}
    end
    return state.decorOwned
end

local function ResolveRoomFit(roomId)
    if type(roomId) == "string" and roomId:find("^practice_") then return "practice" end
    if type(roomId) == "string" and roomId:find("^lounge_") then return "lounge" end
    return roomId
end

local function GetRoomEntry(state, roomId)
    local rooms = RoomService().NormalizeState(state)
    if not rooms then return nil end
    if type(roomId) == "string" and roomId:find("^practice_") then
        for _, room in ipairs(rooms.practice.rooms or {}) do
            if room.id == roomId then return room end
        end
        return nil
    end
    if type(roomId) == "string" and roomId:find("^lounge_") then
        for _, room in ipairs(rooms.lounge.rooms or {}) do
            if room.id == roomId then return room end
        end
        return nil
    end
    return rooms[roomId]
end

--- 房间装饰表（decor.wallpaper / decor.floor / decor.wall / decor.floorItem）
function DecorService.GetDecorMap(state, roomId)
    local room = GetRoomEntry(state, roomId)
    if not room then return nil end
    local decor = room.decor
    if type(decor) ~= "table" then
        decor = {}
        room.decor = decor
    end
    if type(decor.wall) ~= "table" then decor.wall = {} end
    if type(decor.floorItem) ~= "table" then decor.floorItem = {} end
    return decor
end

--- 当前墙纸 itemId（无则 nil）
function DecorService.GetWallpaperId(state, roomId)
    local decor = DecorService.GetDecorMap(state, roomId)
    return decor and decor.wallpaper or nil
end

--- 当前地面 itemId（无则 nil）
function DecorService.GetFloorId(state, roomId)
    local decor = DecorService.GetDecorMap(state, roomId)
    return decor and decor.floor or nil
end

--- 某区域自由摆放列表：{ { itemId, x, y }, ... }（仅 wall / floor_item）
function DecorService.GetZoneItems(state, roomId, zone)
    local decor = DecorService.GetDecorMap(state, roomId)
    if not decor then return {} end
    if zone == "wall" then return decor.wall or {} end
    if zone == "floor_item" then return decor.floorItem or {} end
    return {}
end

--- 房间内已摆放列表（绘制顺序）：{ { zone, item, x, y }, ... }
function DecorService.GetRoomDecorList(state, roomId)
    local decor = DecorService.GetDecorMap(state, roomId)
    if not decor then return {} end
    local list = {}
    local function push(zone, itemId, x, y)
        local item = itemId and Catalogs.DecorItem(itemId)
        if item then
            table.insert(list, { zone = zone, item = item, x = x or 0.5, y = y or 0.5 })
        end
    end
    push("wallpaper", decor.wallpaper, 0.5, 0.5)
    push("floor", decor.floor, 0.5, 0.5)
    for _, entry in ipairs(decor.wall) do push("wall", entry.itemId, entry.x, entry.y) end
    for _, entry in ipairs(decor.floorItem) do push("floor_item", entry.itemId, entry.x, entry.y) end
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
--- 仅汇总适配该房间的装饰，作为旧档或外部数据的兜底。
function DecorService.GetRoomBonuses(state, roomId)
    local totals = { train = 0, teach = 0, recover = 0, quality = 0, inspiration = 0 }
    for _, entry in ipairs(DecorService.GetRoomDecorList(state, roomId)) do
        local bonus = entry.item.bonus
        if bonus and totals[bonus.kind] and entry.item.roomFit == ResolveRoomFit(roomId) then
            if bonus.kind == "inspiration" then
                totals.inspiration = totals.inspiration + (bonus.rate or 0)
            else
                totals[bonus.kind] = totals[bonus.kind] + (bonus.pct or 0)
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

--- 待领取的装修礼包数量（打歌舞台一位时累计）
function DecorService.GetDecorGiftPacks(state)
    return math.max(0, math.floor(tonumber(state and state.decorGiftPacks) or 0))
end

-- ===== 装修礼包：一位奖励，办公室经纪人处领取 =====
-- 领取规则：从未拥有的家具中随机下发 1 个；若全部家具都已拥有，则发放 10000 资金。

--- 所有仍未拥有的家具列表（可下发的候选池）
function DecorService.GetUnownedItems(state)
    local owned = NormalizeOwned(state)
    local list = {}
    for _, item in ipairs(Catalogs.DECOR_ITEMS) do
        if not owned[item.id] then
            table.insert(list, item)
        end
    end
    return list
end

--- 领取一个装修礼包：随机下发未拥有家具（或资金兜底）
--- 返回 Ok(消息, { kind = "decor", itemId, label, zone, roomFit } | { kind = "cash", amount })
function DecorService.ClaimDecorGift(sim, payload)
    local state = sim.state
    if DecorService.GetDecorGiftPacks(state) <= 0 then
        return Shared.Fail("暂无待领取的装修礼包")
    end
    state.decorGiftPacks = state.decorGiftPacks - 1
    local owned = NormalizeOwned(state)
    local candidates = DecorService.GetUnownedItems(state)
    if #candidates > 0 then
        local item = candidates[math.random(#candidates)]
        owned[item.id] = true
        local result = {
            kind = "decor",
            itemId = item.id,
            label = item.label,
            zone = item.zone,
            roomFit = item.roomFit,
        }
        Shared.PushNotice(state, string.format("经纪人送来了装修礼包：获得「%s」", item.label))
        sim:_SyncLegacyViews()
        return Shared.Ok("已获得「" .. item.label .. "」", result)
    end
    -- 全部家具已拥有：资金兜底
    local amount = 10000
    state.resources.cash = (state.resources.cash or 0) + amount
    local result = { kind = "cash", amount = amount }
    Shared.PushNotice(state, "家具已集齐，装修礼包转化为 " .. amount .. " 资金")
    sim:_SyncLegacyViews()
    return Shared.Ok("家具已集齐，获得 " .. amount .. " 资金", result)
end

-- ===== 自由摆放几何（规范画布，分辨率无关） =====

--- 物品在规范画布上的矩形
function DecorService.ItemCanonRect(zone, item, x, y)
    local boxW = (item.size or 0.12) * DecorService.CANON_W
    local boxH = boxW / (item.aspect or 1)
    if zone == "wall" then
        local cx = (x or 0.5) * DecorService.CANON_W
        local cy = (y or 0.5) * DecorService.ZONE_H.wall * DecorService.CANON_H
        return cx - boxW * 0.5, cy - boxH * 0.5, boxW, boxH
    end
    -- floor_item：y 为落地点（矩形底边）
    local cx = (x or 0.5) * DecorService.CANON_W
    local bottom = (y or 0.5) * DecorService.ZONE_H.floor_item * DecorService.CANON_H
    return cx - boxW * 0.5, bottom - boxH, boxW, boxH
end

--- 把请求位置吸附进合法范围（越界自动贴边），返回归一化 x, y
function DecorService.ClampPosition(zone, item, x, y)
    x = tonumber(x) or 0.5
    y = tonumber(y) or 0.5
    local boxW = (item.size or 0.12) * DecorService.CANON_W
    local boxH = boxW / (item.aspect or 1)
    local minX = boxW * 0.5 / DecorService.CANON_W
    local maxX = 1 - minX
    if zone == "wall" then
        local zoneH = DecorService.ZONE_H.wall * DecorService.CANON_H
        local minY = boxH * 0.5 / zoneH
        local maxY = 1 - minY
        return math.max(minX, math.min(maxX, x)), math.max(minY, math.min(maxY, y))
    end
    -- floor_item：y 为落地位置，只允许落在靠墙带内
    return math.max(minX, math.min(maxX, x)), math.max(0, math.min(DecorService.FLOOR_BAND, y))
end

--- 两件物品是否重叠（带最小间距）
function DecorService.IsOverlapping(zone, itemA, xa, ya, itemB, xb, yb)
    local ax, ay, aw, ah = DecorService.ItemCanonRect(zone, itemA, xa, ya)
    local bx, by, bw, bh = DecorService.ItemCanonRect(zone, itemB, xb, yb)
    local gap = DecorService.OVERLAP_GAP
    return ax < bx + bw - gap and bx < ax + aw - gap and ay < by + bh - gap and by < ay + ah - gap
end

--- 校验摆放：越界吸附后检查同区重叠（排除 selfItemId 自身）
--- 返回 ok, message, cx, cy
function DecorService.ValidatePlacement(zone, item, x, y, others, selfItemId)
    local cx, cy = DecorService.ClampPosition(zone, item, x, y)
    for _, entry in ipairs(others or {}) do
        if entry.itemId ~= selfItemId then
            local other = Catalogs.DecorItem(entry.itemId)
            if other and DecorService.IsOverlapping(zone, item, cx, cy, other, entry.x, entry.y) then
                return false, "该位置与其他物品重叠"
            end
        end
    end
    return true, nil, cx, cy
end

--- 物品当前在房间内的摆放信息：{ zone, x, y } 或 nil
function DecorService.FindPlacement(state, roomId, itemId)
    local decor = DecorService.GetDecorMap(state, roomId)
    if not decor then return nil end
    if decor.wallpaper == itemId then return { zone = "wallpaper", x = 0.5, y = 0.5 } end
    if decor.floor == itemId then return { zone = "floor", x = 0.5, y = 0.5 } end
    for _, entry in ipairs(decor.wall) do
        if entry.itemId == itemId then return { zone = "wall", x = entry.x, y = entry.y } end
    end
    for _, entry in ipairs(decor.floorItem) do
        if entry.itemId == itemId then return { zone = "floor_item", x = entry.x, y = entry.y } end
    end
    return nil
end

local function RemoveFromArray(list, itemId)
    for i = #(list or {}), 1, -1 do
        if list[i].itemId == itemId then
            table.remove(list, i)
        end
    end
end

local function RoomIds(state)
    local ids = { "office", "studio", "classroom" }
    local rooms = RoomService().NormalizeState(state)
    for _, room in ipairs(rooms and rooms.practice and rooms.practice.rooms or {}) do table.insert(ids, room.id) end
    for _, room in ipairs(rooms and rooms.lounge and rooms.lounge.rooms or {}) do table.insert(ids, room.id) end
    return ids
end

--- 将物品从当前房间收起（同一装饰可分别布置在各个子房间）。
function DecorService.ClearItemEverywhere(state, roomId, itemId)
    local decor = DecorService.GetDecorMap(state, roomId)
    if decor then
        if decor.wallpaper == itemId then decor.wallpaper = nil end
        if decor.floor == itemId then decor.floor = nil end
        RemoveFromArray(decor.wall, itemId)
        RemoveFromArray(decor.floorItem, itemId)
    end
end

--- 摆放装饰（wallpaper/floor 替换式；wall/floor_item 自由摆放）
function DecorService.PlaceDecor(sim, payload)
    payload = payload or {}
    local state = sim.state
    local roomId = payload.roomId
    local zone = payload.zone
    local itemId = payload.itemId
    if not GetRoomEntry(state, roomId) then
        return Shared.Fail("未知房间")
    end
    local item = Catalogs.DecorItem(itemId)
    if not item then
        return Shared.Fail("未知装饰")
    end
    if item.zone ~= zone then
        return Shared.Fail(string.format("「%s」属于%s区域", item.label, DecorService.ZONE_LABELS[item.zone] or ""))
    end
    if item.roomFit ~= ResolveRoomFit(roomId) then
        return Shared.Fail(string.format("「%s」仅可布置在%s", item.label,
            DecorService.RoomFitLabel(item) or "对应房间"))
    end
    if zone ~= "wallpaper" and zone ~= "floor" then
        if payload.x == nil or payload.y == nil then
            return Shared.Fail("缺少摆放位置")
        end
    end
    -- 家具不再可购买：仅可布置已拥有（礼包下发）的家具
    local owned = NormalizeOwned(state)
    if not owned[itemId] then
        return Shared.Fail(string.format("尚未拥有「%s」，家具可通过打歌舞台一位的装修礼包获得", item.label))
    end
    local decor = DecorService.GetDecorMap(state, roomId)
    if zone == "wallpaper" then
        -- 换墙纸：旧墙纸自动收回仓库（仍拥有，只是不再铺设）
        DecorService.ClearItemEverywhere(state, roomId, itemId)
        decor.wallpaper = itemId
    elseif zone == "floor" then
        DecorService.ClearItemEverywhere(state, roomId, itemId)
        decor.floor = itemId
    else
        -- 自由摆放：同区重叠校验 + 越界吸附
        local others = DecorService.GetZoneItems(state, roomId, zone)
        local ok, message, cx, cy = DecorService.ValidatePlacement(zone, item, payload.x, payload.y, others, itemId)
        if not ok then
            return Shared.Fail(message)
        end
        DecorService.ClearItemEverywhere(state, roomId, itemId)
        local list = (zone == "wall") and decor.wall or decor.floorItem
        local placed = false
        for _, entry in ipairs(list) do
            if entry.itemId == itemId then
                entry.x, entry.y = cx, cy
                placed = true
                break
            end
        end
        if not placed then
            table.insert(list, { itemId = itemId, x = cx, y = cy })
        end
    end
    Shared.PushNotice(state, string.format("%s已布置「%s」", RoomService().ROOM_LABELS[roomId] or roomId, item.label))
    sim:_SyncLegacyViews()
    return Shared.Ok("布置成功", { roomId = roomId, zone = zone, itemId = itemId })
end

--- 移除装饰（不退款，物品保留在仓库可再摆）
function DecorService.RemoveDecor(sim, payload)
    payload = payload or {}
    local state = sim.state
    local roomId = payload.roomId
    local zone = payload.zone
    local itemId = payload.itemId
    if not GetRoomEntry(state, roomId) then
        return Shared.Fail("未知房间")
    end
    local item = Catalogs.DecorItem(itemId)
    if not item then
        return Shared.Fail("未知装饰")
    end
    local decor = DecorService.GetDecorMap(state, roomId)
    local removed = false
    if zone == "wallpaper" then
        if decor.wallpaper == itemId then decor.wallpaper = nil; removed = true end
    elseif zone == "floor" then
        if decor.floor == itemId then decor.floor = nil; removed = true end
    else
        local list = (zone == "wall") and decor.wall or decor.floorItem
        for i = #(list or {}), 1, -1 do
            if list[i].itemId == itemId then
                table.remove(list, i)
                removed = true
            end
        end
    end
    if not removed then
        return Shared.Fail("该位置没有装饰")
    end
    Shared.PushNotice(state, string.format("已收起「%s」", item.label))
    sim:_SyncLegacyViews()
    return Shared.Ok("已收起", { roomId = roomId, zone = zone, itemId = itemId })
end

--- 装修面板数据：四区已摆 + 仓库（已拥有物品）+ 商店（未拥有）+ 房间增益汇总
function DecorService.GetDecorOverview(sim, roomId)
    local state = sim.state
    if not GetRoomEntry(state, roomId) then return nil end
    local decor = DecorService.GetDecorMap(state, roomId)
    local slots = {}
    for _, zone in ipairs(DecorService.ZONES) do
        local placed
        if zone == "wallpaper" then
            placed = decor.wallpaper
        elseif zone == "floor" then
            placed = decor.floor
        else
            for _, entry in ipairs((zone == "wall") and decor.wall or decor.floorItem) do
                if not placed then placed = entry.itemId end
            end
        end
        local item = placed and Catalogs.DecorItem(placed) or nil
        table.insert(slots, {
            zone = zone,
            item = item,
            bonusText = item and DecorService.BonusText(item) or "",
            fullEffect = item and item.roomFit == ResolveRoomFit(roomId) or false,
        })
    end
    local warehouse = {}
    for itemId in pairs(NormalizeOwned(state)) do
        local item = Catalogs.DecorItem(itemId)
        if item and DecorService.FindPlacement(state, roomId, itemId) == nil then
            table.insert(warehouse, {
                item = item,
                bonusText = DecorService.BonusText(item),
                fullEffect = item.roomFit == ResolveRoomFit(roomId),
            })
        end
    end
    table.sort(warehouse, function(a, b) return a.item.id < b.item.id end)
    -- 家具不再可购买：商店清空（全部家具仅通过装修礼包获得）
    local shop = {}
    return {
        roomId = roomId,
        slots = slots,
        warehouse = warehouse,
        shop = shop,
        bonuses = DecorService.GetRoomBonuses(state, roomId),
        cash = state.resources.cash or 0,
    }
end

--- 规范化装修状态：确保所有权存在，并将旧档中不适配房间的摆设收回仓库。
function DecorService.NormalizeState(state)
    Schema.NormalizeRooms(state)
    -- 旧档兼容：装修礼包数量缺失时补 0
    state.decorGiftPacks = math.max(0, math.floor(tonumber(state.decorGiftPacks) or 0))
    local owned = NormalizeOwned(state)
    for _, roomId in ipairs(RoomIds(state)) do
        local decor = DecorService.GetDecorMap(state, roomId)
        if decor then
            local function keep(itemId)
                local item = itemId and Catalogs.DecorItem(itemId)
                if item and item.roomFit == ResolveRoomFit(roomId) then return true end
                if item then owned[itemId] = true end
                return false
            end
            if decor.wallpaper and not keep(decor.wallpaper) then decor.wallpaper = nil end
            if decor.floor and not keep(decor.floor) then decor.floor = nil end
            for i = #decor.wall, 1, -1 do
                if not keep(decor.wall[i].itemId) then table.remove(decor.wall, i) end
            end
            for i = #decor.floorItem, 1, -1 do
                if not keep(decor.floorItem[i].itemId) then table.remove(decor.floorItem, i) end
            end
        end
    end
    return state
end


return DecorService
