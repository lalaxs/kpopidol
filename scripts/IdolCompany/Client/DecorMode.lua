--[[
  Client/DecorMode.lua — 装修模式（全屏态）

  四大可布局区域（Catalogs.DECOR_ZONES）：
    · 墙纸 / 地面：点物品卡片直接整面铺设（替换式，换新时旧款自动收回仓库）；
    · 墙面摆设 / 地面摆设：点物品卡片直接放到该区域自动空位；
  已摆物品：
    · 拖动直接移动（越界自动吸附，同区重叠实时红色提示并阻止）
    · 点一下已摆物品 = 收起回仓库
  底部列表按标签页（墙纸 / 地面 / 墙面摆设 / 地面摆设）展示对应物品。
  输入由 main 的鼠标/触摸处理器转发 BeginDrag/UpdateDrag/EndDrag。
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local DecorService = require("IdolCompany.Domain.DecorService")
local DecorDrawing = require("IdolCompany.Drawing.Decor")
local Common = require("IdolCompany.Drawing.Common")
local RoomRenderer = require("IdolCompany.RoomRenderer")

local DecorMode = {}

local LIST_H = 168
local TAB_H = 30
local CARD_W = 96
local CARD_GAP = 10
local CARD_X0 = 12
local CARD_Y0 = TAB_H + 6

local PINK = { 255, 90, 122, 255 }
local PINK_LIGHT = { 255, 236, 240, 255 }
local SURFACE = { 255, 255, 255, 255 }
local TEXT = { 64, 56, 68, 255 }
local CAPTION = { 150, 142, 152, 255 }
local LINE = { 228, 224, 232, 255 }
local MINT = { 40, 150, 120, 255 }
local RED = { 235, 80, 80, 255 }

-- 各页签的空状态提示：引导玩家通过活动（打歌舞台一位的装修礼包等）获取装修内容
local EMPTY_ZONE_TITLES = {
    wallpaper = "还没有墙纸",
    floor = "还没有地面装饰",
    wall = "还没有墙面摆设",
    floor_item = "还没有地面摆设",
}
local EMPTY_ZONE_HINT = "参加打歌舞台等活动，赢取装修礼包解锁吧"

---@type boolean
local active = false
---@type string
local activeZone = "wallpaper"
local scrollX = 0
local deps = nil --- { RunCommand, GetSimulation, GetActiveRoom, SetNotice, Rebuild }
local viewW_, viewH_ = 0, 0
local hoverX, hoverY = 0, 0
local drag = { down = false, startX = 0, startY = 0, lastX = 0, moved = false, inList = false, inTopAction = false,
    itemId = nil, zone = nil, x = nil, y = nil }

local function Sim()
    return deps and deps.GetSimulation() or nil
end

local function RoomId()
    return deps and deps.GetActiveRoom() or nil
end

function DecorMode.IsActive()
    return active
end

function DecorMode.Enter(nextDeps)
    deps = nextDeps
    active = true
    activeZone = "wallpaper"
    scrollX = 0
    drag.down = false
    drag.itemId = nil
    RoomRenderer.SetHiddenItem(nil)
    RoomRenderer.SetDecorMode(true)
    print("[DECORMODE] 进入装修模式")
end

function DecorMode.Exit()
    active = false
    drag.down = false
    drag.itemId = nil
    RoomRenderer.SetHiddenItem(nil)
    RoomRenderer.SetDecorMode(false)
    print("[DECORMODE] 退出装修模式")
end

-- ===== 布局 =====

local function ListBarRect(width, height)
    return 0, height - LIST_H, width, LIST_H
end

local ACTION_W = 88
local ACTION_H = 40
local ACTION_GAP = 8
local ACTION_MARGIN = 12

local function DoneBtnRect(width, height)
    local _, barY = ListBarRect(width, height)
    return width - ACTION_MARGIN - ACTION_W, barY - ACTION_H - ACTION_GAP, ACTION_W, ACTION_H
end

local function BonusBtnRect(width, height)
    local doneX, doneY = DoneBtnRect(width, height)
    return doneX - ACTION_GAP - ACTION_W, doneY, ACTION_W, ACTION_H
end

local function CardRect(index, height)
    local _, barY = ListBarRect(0, height)
    local x = CARD_X0 + index * (CARD_W + CARD_GAP) - scrollX
    return x, barY + CARD_Y0, CARD_W, LIST_H - CARD_Y0 - 10
end

local function InRect(px, py, x, y, w, h)
    return px >= x and px <= x + w and py >= y and py <= y + h
end

--- 屏幕点 → 区域归一化坐标（wall：中心；floor_item：落地位置）
local function PointerToNormalized(zone, px, py, width, height)
    local wall, floor = RoomRenderer.GetZoneMetrics(width, height)
    local rect = (zone == "wall") and wall or floor
    return (px - rect.x) / rect.w, (py - rect.y) / rect.h
end

--- 客户端精确吸附：把归一化位置限制在合法范围
local function ClampClient(zone, item, nx, ny, width, height)
    local wall, floor = RoomRenderer.GetZoneMetrics(width, height)
    local boxW = (item.size or 0.12) * width
    local boxH = boxW / (item.aspect or 1)
    if zone == "wall" then
        local minX = boxW * 0.5 / wall.w
        local maxX = 1 - minX
        local minY = boxH * 0.5 / wall.h
        local maxY = 1 - minY
        return math.max(minX, math.min(maxX, nx)), math.max(minY, math.min(maxY, ny))
    end
    local minX = boxW * 0.5 / floor.w
    local maxX = 1 - minX
    return math.max(minX, math.min(maxX, nx)), math.max(0, math.min(DecorService.FLOOR_BAND, ny))
end

--- 客户端精确重叠检测：同区其他物品（排除 selfItemId）
local function OverlapsOthers(zone, item, nx, ny, selfItemId, width, height)
    local sim = Sim()
    if not sim then return false end
    local list = DecorService.GetZoneItems(sim.state, RoomId(), zone)
    local rx, ry, rw, rh = RoomRenderer.ItemRect(zone, item, nx, ny, width, height)
    local gap = 6
    for _, entry in ipairs(list) do
        if entry.itemId ~= selfItemId then
            local other = Catalogs.DecorItem(entry.itemId)
            if other then
                local ox, oy, ow, oh = RoomRenderer.ItemRect(zone, other, entry.x, entry.y, width, height)
                if rx < ox + ow - gap and ox < rx + rw - gap and ry < oy + oh - gap and oy < ry + rh - gap then
                    return true
                end
            end
        end
    end
    return false
end

--- 物品当前是否摆在本房间
local function IsPlacedHere(state, roomId, itemId)
    return DecorService.FindPlacement(state, roomId, itemId) ~= nil
end

--- 本区域已拥有（可布置）的家具列表：家具不可购买，仅显示装修礼包获得的家具
local function OwnedItems(state, zone, roomId)
    local items = {}
    for _, item in ipairs(Catalogs.DecorItemsByZone(zone, roomId)) do
        if DecorService.IsOwned(state, item.id) then
            table.insert(items, item)
        end
    end
    return items
end

--- 找一个不与其他物品重叠的自动空位（用服务端规范几何，保证服务器校验一致）
--- 返回 nx, ny 或 nil（区域已满）
local function AutoPosition(state, roomId, item)
    local zone = item.zone
    local others = DecorService.GetZoneItems(state, roomId, zone)
    -- 地面摆设只在靠墙带（FLOOR_BAND）内取点
    local yDefault = (zone == "floor_item") and 0.12 or 0.5
    local candidates = {
        { 0.5, yDefault },
        { 0.5, zone == "floor_item" and 0.06 or 0.35 },
        { 0.30, yDefault },
        { 0.70, yDefault },
        { 0.5, zone == "floor_item" and 0.15 or 0.65 },
        { 0.20, zone == "floor_item" and 0.06 or 0.40 },
        { 0.80, zone == "floor_item" and 0.06 or 0.40 },
        { 0.12, zone == "floor_item" and 0.12 or 0.30 },
        { 0.88, zone == "floor_item" and 0.12 or 0.30 },
    }
    for _, cand in ipairs(candidates) do
        local cx, cy = DecorService.ClampPosition(zone, item, cand[1], cand[2])
        local ok = true
        for _, entry in ipairs(others) do
            local other = Catalogs.DecorItem(entry.itemId)
            if other and DecorService.IsOverlapping(zone, item, cx, cy, other, entry.x, entry.y) then
                ok = false
                break
            end
        end
        if ok then return cx, cy end
    end
    return nil
end

-- ===== 渲染叠加层 =====

local function DrawZoneOverlays(ctx, width, height)
    local sim = Sim()
    if not sim then return end
    -- 已摆物品：白色描边（点它收起 / 拖动它移动）；被拖动的物品原地隐藏
    local list = DecorService.GetRoomDecorList(sim.state, RoomId())
    for _, entry in ipairs(list) do
        if entry.zone == "wall" or entry.zone == "floor_item" then
            if entry.item.id ~= drag.itemId then
                local rx, ry, rw, rh = RoomRenderer.ItemRect(entry.zone, entry.item, entry.x, entry.y, width, height)
                Common.StrokeRect(ctx, rx - 2, ry - 2, rw + 4, rh + 4, SURFACE, 2)
            end
        end
    end
    -- 拖动已摆物品：幽灵跟随（画实际物品图 + 描边）
    if drag.down and drag.itemId then
        local item = Catalogs.DecorItem(drag.itemId)
        if item and drag.x and drag.y then
            local nx, ny = ClampClient(drag.zone, item, drag.x, drag.y, width, height)
            local overlap = OverlapsOthers(drag.zone, item, nx, ny, drag.itemId, width, height)
            local rx, ry, rw, rh = RoomRenderer.ItemRect(drag.zone, item, nx, ny, width, height)
            DecorDrawing.Draw(ctx, nil, item.id, rx, ry, rw, rh)
            nvgBeginPath(ctx)
            nvgRect(ctx, rx - 2, ry - 2, rw + 4, rh + 4)
            nvgStrokeColor(ctx, Common.Color(overlap and RED or PINK))
            nvgStrokeWidth(ctx, 2)
            nvgStroke(ctx)
        end
    end
end

local function DrawList(ctx, fontId, width, height)
    local sim = Sim()
    if not sim then return end
    local roomId = RoomId()
    local barX, barY, barW, barH = ListBarRect(width, height)
    Common.FillRect(ctx, barX, barY, barW, barH, SURFACE)
    Common.FillRect(ctx, barX, barY, barW, 2, LINE)
    -- 标签条：墙纸 / 地面 / 墙面摆设 / 地面摆设
    local tabW = barW / #Catalogs.DECOR_ZONES
    for i, zone in ipairs(Catalogs.DECOR_ZONES) do
        local tx = barX + (i - 1) * tabW
        local isSel = activeZone == zone.id
        Common.Text(ctx, fontId, tx + tabW / 2, barY + TAB_H / 2, 13,
            NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, isSel and PINK or CAPTION, zone.label)
        if isSel then
            Common.FillRect(ctx, tx + tabW * 0.28, barY + TAB_H - 3, tabW * 0.44, 3, PINK)
        end
    end
    -- 当前标签的物品卡片：点卡片 = 直接放置/替换
    -- 家具不可购买：仅显示已拥有的家具（由打歌舞台一位的装修礼包获得）
    local items = OwnedItems(sim.state, activeZone, roomId)
    if #items == 0 then
        -- 空状态提示：引导玩家通过活动获取装修内容
        local ex, ey = barX + barW / 2, barY + TAB_H + (LIST_H - TAB_H) * 0.42
        Common.Text(ctx, fontId, ex, ey, 14, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, CAPTION,
            EMPTY_ZONE_TITLES[activeZone] or "暂无装饰物")
        Common.Text(ctx, fontId, ex, ey + 26, 12, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, LINE, EMPTY_ZONE_HINT)
        return
    end
    for index, item in ipairs(items) do
        local cx, cy, cw, ch = CardRect(index - 1, height)
        if cx + cw >= 0 and cx <= width then
            local placedHere = IsPlacedHere(sim.state, roomId, item.id)
            Common.FillRect(ctx, cx, cy, cw, ch, placedHere and PINK_LIGHT or { 248, 246, 250, 255 })
            Common.StrokeRect(ctx, cx, cy, cw, ch, placedHere and MINT or LINE, placedHere and 2 or 1)
            -- 缩略图
            local tw, th = 60, 60
            DecorDrawing.Draw(ctx, fontId, item.id, cx + (cw - tw) / 2, cy + 8, tw, th)
            Common.Text(ctx, fontId, cx + cw / 2, cy + 74, 11, NVG_ALIGN_CENTER + NVG_ALIGN_TOP, TEXT, item.label)
            Common.Text(ctx, fontId, cx + cw / 2, cy + 92, 10, NVG_ALIGN_CENTER + NVG_ALIGN_TOP,
                placedHere and MINT or CAPTION, placedHere and "已摆" or "仓库")
        end
    end
end

local function DrawTopActions(ctx, fontId, width, height)
    local bx, by, bw, bh = BonusBtnRect(width, height)
    Common.FillRect(ctx, bx, by, bw, bh, { 246, 242, 248, 255 })
    Common.StrokeRect(ctx, bx, by, bw, bh, LINE, 1)
    Common.Text(ctx, fontId, bx + bw / 2, by + bh / 2, 14, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, TEXT, "增益")

    local dx, dy, dw, dh = DoneBtnRect(width, height)
    Common.FillRect(ctx, dx, dy, dw, dh, PINK)
    Common.Text(ctx, fontId, dx + dw / 2, dy + dh / 2, 15, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, SURFACE, "完成")
end

function DecorMode.Draw(ctx, fontId, width, height)
    if not active then return end
    viewW_, viewH_ = width, height
    DrawZoneOverlays(ctx, width, height)
    DrawTopActions(ctx, fontId, width, height)
    DrawList(ctx, fontId, width, height)
end

-- ===== 交互 =====

--- 执行装饰命令：
--- 在线模式 = 本地乐观执行（即时生效无延迟）+ 远程静默提交（服务器持久化）；
--- 本地模式 = 同步执行。失败统一提示。
local function ExecuteDecor(command, payload)
    local sim = deps.GetSimulation()
    local ok, message
    if deps.IsOnline and deps.IsOnline() then
        local method = sim and sim[command]
        if type(method) ~= "function" then return false end
        -- 本地乐观执行：立即更新本地状态，拖动/放置零延迟
        ok, message = method(sim, payload)
        if ok == false then
            deps.SetNotice(message or "操作失败")
            return false
        end
        -- 远程提交持久化（成功静默；失败通过回调提示，服务器快照随后回滚）
        if deps.RunCommand then
            deps.RunCommand(command, payload, function(cok, cmsg)
                if cok == false then deps.SetNotice(cmsg or "操作失败") end
            end)
        end
        return true
    end
    ok, message = deps.RunCommand(command, payload)
    if ok == false then
        deps.SetNotice(message or "操作失败")
        return false
    end
    return true
end

local function TapTab(index)
    local zone = Catalogs.DECOR_ZONES[index + 1]
    if not zone then return end
    activeZone = zone.id
    scrollX = 0
end

--- 点物品卡片：墙纸/地面直接替换（已铺则收回）；墙面/地面摆设放到自动空位（已摆则收回）
local function TapItem(index)
    local sim = Sim()
    if not sim then return end
    local roomId = RoomId()
    local items = OwnedItems(sim.state, activeZone, roomId)
    local item = items[index + 1]
    if not item then return end
    if item.zone == "wallpaper" or item.zone == "floor" then
        -- 整面铺设：已铺同款则收回（切回仓库），未铺则直接铺设
        if IsPlacedHere(sim.state, roomId, item.id) then
            ExecuteDecor("RemoveDecor", {
                roomId = roomId, zone = item.zone, itemId = item.id,
            })
        else
            ExecuteDecor("PlaceDecor", {
                roomId = roomId, zone = item.zone, itemId = item.id,
            })
        end
        return
    end
    -- 自由摆设：已摆本房间则收回；否则放到自动空位
    local placed = DecorService.FindPlacement(sim.state, roomId, item.id)
    if placed then
        ExecuteDecor("RemoveDecor", {
            roomId = roomId, zone = placed.zone, itemId = item.id,
        })
        return
    end
    local nx, ny = AutoPosition(sim.state, roomId, item)
    if not nx then
        deps.SetNotice("该区域没有空位，请先收起其他物品")
        return
    end
    ExecuteDecor("PlaceDecor", {
        roomId = roomId, zone = item.zone, itemId = item.id, x = nx, y = ny,
    })
end

--- 命中已摆物品（地面摆设优先，视觉上它在墙地交界之上）
local function HitPlacedItem(px, py, width, height)
    local sim = Sim()
    if not sim then return nil end
    local list = DecorService.GetRoomDecorList(sim.state, RoomId())
    local function match(zone)
        for _, entry in ipairs(list) do
            if entry.zone == zone then
                local rx, ry, rw, rh = RoomRenderer.ItemRect(zone, entry.item, entry.x, entry.y, width, height)
                if InRect(px, py, rx - 4, ry - 4, rw + 8, rh + 8) then
                    return { zone = zone, itemId = entry.item.id, x = entry.x, y = entry.y }
                end
            end
        end
        return nil
    end
    local hit = match("floor_item")
    if hit then return hit end
    return match("wall")
end

--- 房间区点击的最终落点：移动提交 / 点已摆物品收起
local function TapRoom(px, py, width, height)
    local sim = Sim()
    if not sim then return end
    local roomId = RoomId()
    if not drag.itemId then return end
    local item = Catalogs.DecorItem(drag.itemId)
    if not item then return end
    if drag.moved then
        local nx, ny = PointerToNormalized(drag.zone, px, py, width, height)
        nx, ny = ClampClient(drag.zone, item, nx, ny, width, height)
        if OverlapsOthers(drag.zone, item, nx, ny, drag.itemId, width, height) then
            deps.SetNotice("该位置与其他物品重叠")
            return
        end
        ExecuteDecor("PlaceDecor", {
            roomId = roomId, zone = drag.zone, itemId = drag.itemId, x = nx, y = ny,
        })
    else
        -- 点一下已摆物品 = 收起回仓库
        ExecuteDecor("RemoveDecor", {
            roomId = roomId, zone = drag.zone, itemId = drag.itemId,
        })
    end
end

function DecorMode.BeginDrag(x, y, width, height)
    if not active then return false end
    drag.down = true
    drag.moved = false
    drag.startX, drag.startY = x, y
    drag.lastX = x
    drag.itemId = nil
    drag.zone = nil
    drag.x, drag.y = nil, nil
    drag.inTopAction = false
    local bonusX, bonusY, bonusW, bonusH = BonusBtnRect(width, height)
    local doneX, doneY, doneW, doneH = DoneBtnRect(width, height)
    if InRect(x, y, bonusX, bonusY, bonusW, bonusH) or InRect(x, y, doneX, doneY, doneW, doneH) then
        drag.inTopAction = true
        drag.inList = false
        return true
    end
    local _, barY = ListBarRect(width, height)
    drag.inList = y >= barY
    if not drag.inList then
        local hit = HitPlacedItem(x, y, width, height)
        if hit then
            drag.itemId = hit.itemId
            drag.zone = hit.zone
            drag.x, drag.y = hit.x, hit.y
            -- 原地隐藏该物品，只保留跟随拖动的那个
            RoomRenderer.SetHiddenItem(hit.itemId)
        end
    end
    return true
end

function DecorMode.UpdateDrag(x, y)
    hoverX, hoverY = x, y
    if not active or not drag.down then return end
    if math.abs(x - drag.startX) + math.abs(y - drag.startY) > 8 then
        drag.moved = true
    end
    if drag.inList then
        if drag.moved then
            scrollX = math.max(0, scrollX - (x - drag.lastX))
        end
    elseif drag.itemId and drag.zone then
        local item = Catalogs.DecorItem(drag.itemId)
        if item and viewW_ > 0 and viewH_ > 0 then
            drag.x, drag.y = PointerToNormalized(drag.zone, x, y, viewW_, viewH_)
        end
    end
    drag.lastX = x
end

function DecorMode.EndDrag(x, y, width, height)
    if not active or not drag.down then return end
    drag.down = false
    if drag.inTopAction then
        if not drag.moved then
            local bonusX, bonusY, bonusW, bonusH = BonusBtnRect(width, height)
            local doneX, doneY, doneW, doneH = DoneBtnRect(width, height)
            if InRect(x, y, bonusX, bonusY, bonusW, bonusH) then
                if deps.OpenBonusModal then deps.OpenBonusModal(RoomId()) end
            elseif InRect(x, y, doneX, doneY, doneW, doneH) then
                DecorMode.Exit()
                if deps.Rebuild then deps.Rebuild() end
            end
        end
        drag.inTopAction = false
        RoomRenderer.SetHiddenItem(nil)
        return
    end
    if drag.moved then
        -- 拖动结束：仅房间区处理（列表区只滚动）
        if not drag.inList then
            TapRoom(x, y, width, height)
        end
    else
        -- 视为点击
        local _, barY = ListBarRect(width, height)
        if y >= barY then
            local tabW = width / #Catalogs.DECOR_ZONES
            if y <= barY + TAB_H then
                TapTab(math.floor(x / tabW))
            else
                local index = math.floor((x + scrollX - CARD_X0) / (CARD_W + CARD_GAP))
                local cx = CARD_X0 + index * (CARD_W + CARD_GAP) - scrollX
                if InRect(x, y, cx, barY + CARD_Y0, CARD_W, LIST_H - CARD_Y0 - 10) then
                    TapItem(index)
                end
            end
            RoomRenderer.SetHiddenItem(nil)
            return
        end
        TapRoom(x, y, width, height)
    end
    -- 拖动结束：恢复被拖动物品原位置渲染
    RoomRenderer.SetHiddenItem(nil)
end

--- 列表最大滚动量（限制 scrollX，按当前标签已拥有物品数）
function DecorMode.ClampScroll(width)
    local sim = Sim()
    local count = 0
    if sim and sim.state then
        count = #OwnedItems(sim.state, activeZone, RoomId())
    end
    local total = count * (CARD_W + CARD_GAP) + CARD_X0 * 2
    scrollX = math.max(0, math.min(scrollX, math.max(0, total - width)))
end

return DecorMode
