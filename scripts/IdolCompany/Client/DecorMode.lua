--[[
  Client/DecorMode.lua — 装修模式（全屏态，替代原装修弹窗）

  进入后：
    · 常规 UI（顶栏/页签/动作格/导航）由 main 隐藏；
    · NanoVG 叠加：槽位覆盖层（已摆白框 / 选中层可摆高亮框）+ 底部横滑物品列表 + 右上「完成」；
    · 交互：列表点选物品 → 点同层空槽摆放（未拥有自动购买）；点已摆物品收起。
  输入由 main 的鼠标/触摸处理器转发 BeginDrag/UpdateDrag/EndDrag。
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local DecorService = require("IdolCompany.Domain.DecorService")
local DecorDrawing = require("IdolCompany.Drawing.Decor")
local Common = require("IdolCompany.Drawing.Common")
local RoomRenderer = require("IdolCompany.RoomRenderer")

local DecorMode = {}

local LIST_H = 148
local CARD_W = 96
local CARD_GAP = 10
local CARD_X0 = 12

local PINK = { 255, 90, 122, 255 }
local PINK_LIGHT = { 255, 236, 240, 255 }
local SURFACE = { 255, 255, 255, 255 }
local TEXT = { 64, 56, 68, 255 }
local CAPTION = { 150, 142, 152, 255 }
local LINE = { 228, 224, 232, 255 }
local MINT = { 40, 150, 120, 255 }

---@type boolean
local active = false
---@type string|nil
local selectedItemId = nil
local scrollX = 0
local deps = nil --- { RunCommand, GetSimulation, GetActiveRoom, SetNotice, Rebuild }
local drag = { down = false, startX = 0, startY = 0, lastX = 0, moved = false, inList = false }

local function Sim()
    return deps and deps.GetSimulation() or nil
end

function DecorMode.IsActive()
    return active
end

function DecorMode.GetSelectedItem()
    return selectedItemId and Catalogs.DecorItem(selectedItemId) or nil
end

--- 直接选中物品（测试/脚本用）
function DecorMode.SelectItem(itemId)
    selectedItemId = itemId
end

function DecorMode.Enter(nextDeps)
    deps = nextDeps
    active = true
    selectedItemId = nil
    scrollX = 0
    print("[DECORMODE] 进入装修模式")
end

function DecorMode.Exit()
    active = false
    selectedItemId = nil
    drag.down = false
    print("[DECORMODE] 退出装修模式")
end

-- ===== 布局 =====

local function ListBarRect(width, height)
    return 0, height - LIST_H, width, LIST_H
end

local function DoneBtnRect(width)
    return width - 100, 14, 88, 40
end

local function CardRect(index, height)
    local _, barY = ListBarRect(0, height)
    local x = CARD_X0 + index * (CARD_W + CARD_GAP) - scrollX
    return x, barY + 10, CARD_W, LIST_H - 20
end

local function InRect(px, py, x, y, w, h)
    return px >= x and px <= x + w and py >= y and py <= y + h
end

-- ===== 渲染叠加层 =====

local function DrawSlotOverlays(ctx, width, height)
    local sim = Sim()
    if not sim then return end
    local roomId = deps.GetActiveRoom()
    local _, _, _, _, floorY, floorH = RoomRenderer.GetRoomMetrics(width, height)
    local decor = DecorService.GetDecorMap(sim.state, roomId)
    local selected = DecorMode.GetSelectedItem()
    for _, slot in ipairs(Catalogs.DECOR_SLOTS) do
        local itemId = decor[slot.id]
        local placed = itemId and Catalogs.DecorItem(itemId) or nil
        local probe = placed or selected
        if probe then
            local rx, ry, bw, bh = RoomRenderer.SlotRect(slot, probe, width, floorY, floorH)
            if placed then
                -- 已摆：白色描边（点它收起）
                Common.StrokeRect(ctx, rx - 2, ry - 2, bw + 4, bh + 4, SURFACE, 2)
            elseif selected and selected.layer == slot.layer then
                -- 可摆目标：粉色高亮框 + 半透明提示底
                nvgBeginPath(ctx)
                nvgRect(ctx, rx - 2, ry - 2, bw + 4, bh + 4)
                nvgStrokeColor(ctx, Common.Color(PINK))
                nvgStrokeWidth(ctx, 2.5)
                nvgStroke(ctx)
                nvgBeginPath(ctx)
                nvgRect(ctx, rx, ry, bw, bh)
                nvgFillColor(ctx, Common.Color({ 255, 90, 122, 40 }))
                nvgFill(ctx)
            end
        end
    end
end

local function DrawList(ctx, fontId, width, height)
    local sim = Sim()
    if not sim then return end
    local roomId = deps.GetActiveRoom()
    local barX, barY, barW, barH = ListBarRect(width, height)
    Common.FillRect(ctx, barX, barY, barW, barH, SURFACE)
    Common.FillRect(ctx, barX, barY, barW, 2, LINE)

    local items = Catalogs.DECOR_ITEMS
    for index, item in ipairs(items) do
        local cx, cy, cw, ch = CardRect(index - 1, height)
        if cx + cw >= 0 and cx <= width then
            local isSel = selectedItemId == item.id
            local owned = DecorService.IsOwned(sim.state, item.id)
            local placedHere = false
            local decor = DecorService.GetDecorMap(sim.state, roomId)
            for _, placedId in pairs(decor) do
                if placedId == item.id then placedHere = true break end
            end
            -- 卡片底
            Common.FillRect(ctx, cx, cy, cw, ch, isSel and PINK_LIGHT or { 248, 246, 250, 255 })
            Common.StrokeRect(ctx, cx, cy, cw, ch, isSel and PINK or LINE, isSel and 2 or 1)
            -- 程序化缩略图
            local tw, th = 60, 60
            DecorDrawing.Draw(ctx, fontId, item.id, cx + (cw - tw) / 2, cy + 8, tw, th)
            -- 名称 + 状态
            Common.Text(ctx, fontId, cx + cw / 2, cy + 84, 11, NVG_ALIGN_CENTER + NVG_ALIGN_TOP, TEXT, item.label)
            local status, statusColor
            if placedHere then
                status, statusColor = "已摆", MINT
            elseif owned then
                status, statusColor = "仓库", CAPTION
            else
                status, statusColor = tostring(item.price), PINK
            end
            Common.Text(ctx, fontId, cx + cw / 2, cy + 102, 10, NVG_ALIGN_CENTER + NVG_ALIGN_TOP, statusColor, status)
        end
    end
end

local function DrawTopHint(ctx, fontId, width)
    local dx, dy, dw, dh = DoneBtnRect(width)
    Common.FillRect(ctx, dx, dy, dw, dh, PINK)
    Common.Text(ctx, fontId, dx + dw / 2, dy + dh / 2, 15, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE, SURFACE, "完成")
    local selected = DecorMode.GetSelectedItem()
    local hint = selected and ("已选：" .. selected.label .. " · 点粉色槽位摆放")
        or "点下方列表选择装饰 · 点已摆物品收起"
    Common.Text(ctx, fontId, 14, dy + dh / 2, 12, NVG_ALIGN_LEFT + NVG_ALIGN_MIDDLE, TEXT, hint)
end

function DecorMode.Draw(ctx, fontId, width, height)
    if not active then return end
    DrawSlotOverlays(ctx, width, height)
    DrawList(ctx, fontId, width, height)
    DrawTopHint(ctx, fontId, width)
end

-- ===== 交互 =====

local function CommandOk(ok, message)
    if ok == false then
        deps.SetNotice(message or "操作失败")
        return false
    end
    if deps.Rebuild then deps.Rebuild() end
    return true
end

local function TapItem(index)
    local item = Catalogs.DECOR_ITEMS[index + 1]
    if not item then return end
    selectedItemId = (selectedItemId == item.id) and nil or item.id
end

local function TapRoom(px, py, width, height)
    local sim = Sim()
    if not sim then return end
    local roomId = deps.GetActiveRoom()
    local _, _, _, _, floorY, floorH = RoomRenderer.GetRoomMetrics(width, height)
    local decor = DecorService.GetDecorMap(sim.state, roomId)
    -- 命中顺序：先已摆（收起），再空槽（摆放）
    for _, slot in ipairs(Catalogs.DECOR_SLOTS) do
        local itemId = decor[slot.id]
        if itemId then
            local item = Catalogs.DecorItem(itemId)
            if item then
                local rx, ry, bw, bh = RoomRenderer.SlotRect(slot, item, width, floorY, floorH)
                if InRect(px, py, rx - 4, ry - 4, bw + 8, bh + 8) then
                    CommandOk(deps.RunCommand("RemoveDecor", { roomId = roomId, slotId = slot.id }))
                    return
                end
            end
        end
    end
    local selected = DecorMode.GetSelectedItem()
    if selected then
        for _, slot in ipairs(Catalogs.DECOR_SLOTS) do
            if not decor[slot.id] and slot.layer == selected.layer then
                local rx, ry, bw, bh = RoomRenderer.SlotRect(slot, selected, width, floorY, floorH)
                if InRect(px, py, rx - 4, ry - 4, bw + 8, bh + 8) then
                    local cash = sim.state.resources.cash or 0
                    if not DecorService.IsOwned(sim.state, selected.id) and cash < selected.price then
                        deps.SetNotice("资金不足：购买需 " .. tostring(selected.price))
                        return
                    end
                    CommandOk(deps.RunCommand("PlaceDecor", { roomId = roomId, slotId = slot.id, itemId = selected.id }))
                    return
                end
            end
        end
    end
end

function DecorMode.BeginDrag(x, y, width, height)
    if not active then return false end
    drag.down = true
    drag.moved = false
    drag.startX, drag.startY = x, y
    drag.lastX = x
    local _, barY = ListBarRect(width, height)
    drag.inList = y >= barY
    return true
end

function DecorMode.UpdateDrag(x, y)
    if not active or not drag.down then return end
    if math.abs(x - drag.startX) + math.abs(y - drag.startY) > 8 then
        drag.moved = true
    end
    if drag.inList and drag.moved then
        scrollX = math.max(0, scrollX - (x - drag.lastX))
    end
    drag.lastX = x
end

function DecorMode.EndDrag(x, y, width, height)
    if not active or not drag.down then return end
    drag.down = false
    if drag.moved then return end
    -- 视为点击
    local dx, dy, dw, dh = DoneBtnRect(width)
    if InRect(x, y, dx, dy, dw, dh) then
        DecorMode.Exit()
        if deps.Rebuild then deps.Rebuild() end
        return
    end
    local _, barY = ListBarRect(width, height)
    if y >= barY then
        local index = math.floor((x + scrollX - CARD_X0) / (CARD_W + CARD_GAP))
        local cx = CARD_X0 + index * (CARD_W + CARD_GAP) - scrollX
        if InRect(x, y, cx, barY + 10, CARD_W, LIST_H - 20) then
            TapItem(index)
        end
        return
    end
    TapRoom(x, y, width, height)
end

--- 列表最大滚动量（限制 scrollX）
function DecorMode.ClampScroll(width)
    local total = #Catalogs.DECOR_ITEMS * (CARD_W + CARD_GAP) + CARD_X0 * 2
    scrollX = math.max(0, math.min(scrollX, math.max(0, total - width)))
end

return DecorMode
