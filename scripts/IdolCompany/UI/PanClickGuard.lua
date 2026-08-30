--- PanClickGuard.lua — 触摸/鼠标拖动防误触包装。
---
--- 背景：urhox-libs/UI 判定点击的条件是「PointerUp 命中的控件 == 按下时按压的控件」，
--- 不校验本次按住期间的位移。因此在可滚动列表里滑动后抬手，
--- 若落点仍在原来的卡片上，会误触发该卡片的 onClick。
---
--- 方案：包装 UI.HandlePointerDown / HandlePointerUp / HandlePointerCancel：
--- 按下时记录起点坐标（归一化 base px），抬起时若位移超过 tap 阈值，
--- 则把抬起事件坐标平移出屏幕，使库内「widget == pressedWidget」命中判定失败，
--- 本次手势被识别为滚动而非点击。
---
--- 安全性：Gesture 系统（Pan/Swipe/Tap）经 Input.DispatchGlobal 先于 UI 层消费
--- 原始真实坐标，滚动、惯性等手势识别不受本层影响；
--- 仅 UI 的 OnClick 触发链路被抑制。判定完成后由库内部照常清理按压态。
---
--- 阈值与库内 Gesture.Config.tapMaxDistance（10px，引擎物理像素）保持一致；
--- 注意：起止坐标都必须取【库内部归一化(/scale)之前的原始引擎像素】，
--- 否则不同 DPR 下量纲错配会把普通点击误判为滑动。

local M = { installed = false }

local TAP_SLOP = 10

---@param UI table urhox-libs/UI 模块表
function M.Install(UI)
    if M.installed or not UI then return end
    M.installed = true

    local starts ---@type table<integer, {x:number, y:number}>
    starts = {}

    local origDown = UI.HandlePointerDown
    local origUp = UI.HandlePointerUp
    local origCancel = UI.HandlePointerCancel

    UI.HandlePointerDown = function(event)
        -- 必须在调用 origDown 之前记录起点：origDown 会把 event.x/y 归一化为
        -- base px（除以 scale）；而抬起侧我们在 origUp 之前读到的是原始
        -- 引擎像素。两侧必须同量纲（均为原始物理像素）才能正确比较位移。
        starts[event.pointerId] = { x = event.x, y = event.y }
        if origDown then origDown(event) end
    end

    UI.HandlePointerCancel = function(event)
        starts[event.pointerId] = nil
        if origCancel then origCancel(event) end
    end

    UI.HandlePointerUp = function(event)
        local start = starts[event.pointerId]
        starts[event.pointerId] = nil
        local movedFar = false
        if start and event.x and event.y then
            local dx, dy = event.x - start.x, event.y - start.y
            movedFar = (dx * dx + dy * dy) > TAP_SLOP * TAP_SLOP
        end
        if movedFar then
            -- 抬起坐标移出屏幕：库内 findWidgetAt 找不到任何控件，
            -- 「抬起命中 == 按下按压」不成立 → 不触发 OnClick。
            event.x, event.y = -10000, -10000
        end
        if origUp then return origUp(event) end
    end
end

return M
