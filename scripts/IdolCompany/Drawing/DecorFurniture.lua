--[[
  Drawing/DecorFurniture.lua — 墙面/地面装饰的程序化绘制（拆分自 Decor.lua）

  与 Decor.lua / DecorExtra.lua 同源的「扁平方块」视觉语言：纯色块 + 硬边，
  全部用 Common.FillRect（吸附像素网格）绘制。
  通过 DecorFurniture.Drawers 表暴露绘制函数，由 Decor.lua 合并进 DRAWERS。
]]

local Common = require("IdolCompany.Drawing.Common")

local FillRect = Common.FillRect

-- ===== 调色板（与 Decor.lua 一致） =====
local C = {
    outline = { 58, 56, 53, 255 },
    white = { 255, 255, 255, 255 },
    pink = { 255, 130, 165, 255 },
    pinkDeep = { 235, 90, 130, 255 },
    teal = { 90, 190, 170, 255 },
    lemon = { 240, 180, 70, 255 },
    lemonDark = { 200, 140, 50, 255 },
    navy = { 62, 68, 116, 255 },
    navyDeep = { 44, 48, 88, 255 },
    lavender = { 150, 120, 210, 255 },
    orange = { 240, 170, 90, 255 },
    crowd = { 52, 46, 74, 255 },
    wood = { 170, 110, 70, 255 },
    cork = { 200, 150, 100, 255 },
    paper = { 245, 242, 235, 255 },
    red = { 210, 70, 70, 255 },
    grey = { 120, 130, 150, 255 },
    greyDark = { 80, 90, 110, 255 },
    greyLight = { 170, 180, 195, 255 },
    black = { 40, 40, 46, 255 },
    leaf = { 70, 160, 90, 255 },
    leafDark = { 45, 120, 70, 255 },
    pot = { 200, 100, 70, 255 },
    potDark = { 165, 80, 55, 255 },
    gold = { 250, 200, 80, 255 },
    green = { 90, 150, 120, 255 },
    beam = { 240, 230, 170, 200 },
}

-- ===== 小工具（复制自 Decor.lua） =====

local function Star(ctx, cx, cy, r, color)
    nvgBeginPath(ctx)
    for i = 0, 9 do
        local angle = -math.pi / 2 + i * math.pi / 5
        local radius = (i % 2 == 0) and r or r * 0.45
        local px = cx + math.cos(angle) * radius
        local py = cy + math.sin(angle) * radius
        if i == 0 then nvgMoveTo(ctx, px, py) else nvgLineTo(ctx, px, py) end
    end
    nvgClosePath(ctx)
    nvgFillColor(ctx, Common.Color(color))
    nvgFill(ctx)
end


local function Tri(ctx, x1, y1, x2, y2, x3, y3, color)
    nvgBeginPath(ctx)
    nvgMoveTo(ctx, x1, y1)
    nvgLineTo(ctx, x2, y2)
    nvgLineTo(ctx, x3, y3)
    nvgClosePath(ctx)
    nvgFillColor(ctx, Common.Color(color))
    nvgFill(ctx)
end

-- ===== 各物品绘制（x,y,w,h 为目标矩形） =====


local function DrawFloorSet(ctx, x, y, w, h)
    -- 顶部绿植（小盆 + 叶块）
    FillRect(ctx, x + w * 0.06, y + h * 0.02, w * 0.20, h * 0.16, C.leaf)
    FillRect(ctx, x + w * 0.10, y - h * 0.06, w * 0.12, h * 0.12, C.leafDark)
    FillRect(ctx, x + w * 0.08, y + h * 0.18, w * 0.16, h * 0.14, C.pot)
    -- 线缆圈
    FillRect(ctx, x + w * 0.52, y + h * 0.16, w * 0.24, h * 0.10, C.black)
    FillRect(ctx, x + w * 0.56, y + h * 0.20, w * 0.16, h * 0.04, C.greyLight)
    -- 机架两层
    FillRect(ctx, x, y + h * 0.34, w, h * 0.30, C.grey)
    FillRect(ctx, x + w * 0.04, y + h * 0.66, w * 0.92, h * 0.30, C.greyDark)
    -- 旋钮/指示灯
    FillRect(ctx, x + w * 0.08, y + h * 0.42, w * 0.16, h * 0.06, C.black)
    FillRect(ctx, x + w * 0.70, y + h * 0.42, w * 0.06, h * 0.06, C.orange)
    FillRect(ctx, x + w * 0.10, y + h * 0.74, w * 0.30, h * 0.08, C.black)
    FillRect(ctx, x + w * 0.66, y + h * 0.76, w * 0.08, h * 0.05, C.leaf)
end

local function DrawFloorPlant(ctx, x, y, w, h)
    -- 叶块：三层错落
    FillRect(ctx, x + w * 0.20, y, w * 0.60, h * 0.22, C.leaf)
    FillRect(ctx, x + w * 0.06, y + h * 0.14, w * 0.88, h * 0.24, C.leaf)
    FillRect(ctx, x + w * 0.14, y + h * 0.34, w * 0.72, h * 0.18, C.leafDark)
    FillRect(ctx, x + w * 0.30, y + h * 0.06, w * 0.14, h * 0.14, C.leafDark)
    -- 盆：口沿 + 锥身（两段收边）
    FillRect(ctx, x + w * 0.14, y + h * 0.52, w * 0.72, h * 0.12, C.pot)
    FillRect(ctx, x + w * 0.20, y + h * 0.64, w * 0.60, h * 0.22, C.pot)
    FillRect(ctx, x + w * 0.26, y + h * 0.86, w * 0.48, h * 0.10, C.potDark)
end

local function DrawFloorSpeakers(ctx, x, y, w, h)
    -- 左右监听音箱：高光面、单元和靠墙的矮底座。
    local speakerW, speakerH = w * 0.32, h * 0.60
    for _, sx in ipairs({ x + w * 0.06, x + w * 0.62 }) do
        FillRect(ctx, sx, y + h * 0.20, speakerW, speakerH, C.greyDark)
        FillRect(ctx, sx + speakerW * 0.10, y + h * 0.28, speakerW * 0.80, speakerH * 0.54, C.black)
        FillRect(ctx, sx + speakerW * 0.28, y + h * 0.34, speakerW * 0.44, speakerH * 0.20, C.pink)
        FillRect(ctx, sx + speakerW * 0.22, y + h * 0.61, speakerW * 0.56, speakerH * 0.15, C.teal)
        FillRect(ctx, sx + speakerW * 0.08, y + h * 0.20, speakerW * 0.10, speakerH * 0.60, C.greyLight)
    end
    FillRect(ctx, x, y + h * 0.82, w, h * 0.14, C.navyDeep)
    FillRect(ctx, x + w * 0.44, y + h * 0.08, w * 0.12, h * 0.14, C.orange)
end

local function DrawFloorRefresh(ctx, x, y, w, h)
    -- 两层补给推车：水瓶、毛巾与能量饮，车轮直接落在矩形底边。
    FillRect(ctx, x + w * 0.10, y + h * 0.30, w * 0.80, h * 0.10, C.greyLight)
    FillRect(ctx, x + w * 0.10, y + h * 0.62, w * 0.80, h * 0.10, C.grey)
    FillRect(ctx, x + w * 0.14, y + h * 0.38, w * 0.08, h * 0.46, C.greyDark)
    FillRect(ctx, x + w * 0.78, y + h * 0.38, w * 0.08, h * 0.46, C.greyDark)
    FillRect(ctx, x + w * 0.26, y + h * 0.12, w * 0.12, h * 0.20, C.teal)
    FillRect(ctx, x + w * 0.28, y + h * 0.08, w * 0.08, h * 0.05, C.white)
    FillRect(ctx, x + w * 0.46, y + h * 0.16, w * 0.22, h * 0.14, C.pink)
    FillRect(ctx, x + w * 0.34, y + h * 0.48, w * 0.14, h * 0.14, C.orange)
    FillRect(ctx, x + w * 0.56, y + h * 0.48, w * 0.14, h * 0.14, C.lemon)
    FillRect(ctx, x + w * 0.08, y + h * 0.84, w * 0.18, h * 0.12, C.black)
    FillRect(ctx, x + w * 0.74, y + h * 0.84, w * 0.18, h * 0.12, C.black)
end

local function DrawFloorSofa(ctx, x, y, w, h)
    -- 分层方块软垫和矮脚，构成温暖的粉色休息区。
    FillRect(ctx, x + w * 0.08, y + h * 0.42, w * 0.84, h * 0.34, C.pink)
    FillRect(ctx, x + w * 0.16, y + h * 0.22, w * 0.68, h * 0.28, C.pinkDeep)
    FillRect(ctx, x + w * 0.14, y + h * 0.52, w * 0.72, h * 0.18, { 255, 165, 190, 255 })
    FillRect(ctx, x + w * 0.24, y + h * 0.32, w * 0.18, h * 0.18, C.lavender)
    FillRect(ctx, x + w * 0.58, y + h * 0.32, w * 0.16, h * 0.16, C.teal)
    FillRect(ctx, x + w * 0.14, y + h * 0.76, w * 0.12, h * 0.20, C.greyDark)
    FillRect(ctx, x + w * 0.74, y + h * 0.76, w * 0.12, h * 0.20, C.greyDark)
end

local function DrawFloorSongCart(ctx, x, y, w, h)
    -- 企划推车：上层乐谱和耳机，下层便签与台灯。
    FillRect(ctx, x + w * 0.10, y + h * 0.28, w * 0.80, h * 0.10, C.greyLight)
    FillRect(ctx, x + w * 0.10, y + h * 0.62, w * 0.80, h * 0.10, C.grey)
    FillRect(ctx, x + w * 0.16, y + h * 0.36, w * 0.08, h * 0.48, C.greyDark)
    FillRect(ctx, x + w * 0.76, y + h * 0.36, w * 0.08, h * 0.48, C.greyDark)
    FillRect(ctx, x + w * 0.24, y + h * 0.12, w * 0.24, h * 0.16, C.paper)
    FillRect(ctx, x + w * 0.28, y + h * 0.17, w * 0.16, h * 0.04, C.greyDark)
    FillRect(ctx, x + w * 0.56, y + h * 0.10, w * 0.16, h * 0.18, C.teal)
    FillRect(ctx, x + w * 0.30, y + h * 0.47, w * 0.18, h * 0.14, C.lemon)
    FillRect(ctx, x + w * 0.60, y + h * 0.45, w * 0.07, h * 0.16, C.orange)
    FillRect(ctx, x + w * 0.54, y + h * 0.42, w * 0.20, h * 0.05, C.orange)
    FillRect(ctx, x + w * 0.08, y + h * 0.84, w * 0.18, h * 0.12, C.black)
    FillRect(ctx, x + w * 0.74, y + h * 0.84, w * 0.18, h * 0.12, C.black)
end

local function DrawFloorScoreStand(ctx, x, y, w, h)
    -- 乐谱架以分段矩形表现支撑与倾斜谱板，底座对齐地面。
    FillRect(ctx, x + w * 0.12, y + h * 0.10, w * 0.76, h * 0.28, C.greyDark)
    FillRect(ctx, x + w * 0.18, y + h * 0.14, w * 0.64, h * 0.20, C.paper)
    FillRect(ctx, x + w * 0.24, y + h * 0.20, w * 0.52, h * 0.03, C.grey)
    FillRect(ctx, x + w * 0.24, y + h * 0.27, w * 0.52, h * 0.03, C.grey)
    FillRect(ctx, x + w * 0.46, y + h * 0.38, w * 0.08, h * 0.48, C.black)
    FillRect(ctx, x + w * 0.12, y + h * 0.86, w * 0.76, h * 0.10, C.black)
    FillRect(ctx, x + w * 0.26, y + h * 0.78, w * 0.08, h * 0.08, C.greyDark)
    FillRect(ctx, x + w * 0.66, y + h * 0.78, w * 0.08, h * 0.08, C.greyDark)
end

local function DrawCampaignPoster(ctx, x, y, w, h)
    -- 单张主视觉回归海报：人物剪影、舞台光与唱片徽记。
    local px, py, pw, ph = x + w * 0.22, y + h * 0.08, w * 0.56, h * 0.78
    FillRect(ctx, px, py, pw, ph, C.pink)
    Tri(ctx, px + pw * 0.10, py + ph * 0.12, px + pw * 0.36, py + ph * 0.58, px + pw * 0.02, py + ph * 0.58, C.beam)
    Tri(ctx, px + pw * 0.90, py + ph * 0.12, px + pw * 0.64, py + ph * 0.58, px + pw * 0.98, py + ph * 0.58, C.beam)
    FillRect(ctx, px + pw * 0.44, py + ph * 0.25, pw * 0.12, ph * 0.12, C.navyDeep)
    FillRect(ctx, px + pw * 0.38, py + ph * 0.38, pw * 0.24, ph * 0.22, C.navyDeep)
    FillRect(ctx, px + pw * 0.22, py + ph * 0.44, pw * 0.16, ph * 0.05, C.navyDeep)
    FillRect(ctx, px + pw * 0.62, py + ph * 0.34, pw * 0.16, ph * 0.05, C.navyDeep)
    Star(ctx, px + pw * 0.50, py + ph * 0.16, pw * 0.10, C.lemon)
    FillRect(ctx, px + pw * 0.12, py + ph * 0.68, pw * 0.76, ph * 0.08, C.teal)
    FillRect(ctx, px + pw * 0.72, py + ph * 0.72, pw * 0.12, ph * 0.12, C.black)
    FillRect(ctx, px + pw * 0.76, py + ph * 0.76, pw * 0.04, ph * 0.04, C.white)
    FillRect(ctx, px, py - ph * 0.05, pw * 0.07, ph * 0.08, C.white)
end

local function DrawPracticeMirror(ctx, x, y, w, h)
    -- 大面积镜面仅保留一束斜向高光和底部导轨。
    FillRect(ctx, x, y, w, h, C.greyDark)
    FillRect(ctx, x + w * 0.06, y + h * 0.05, w * 0.88, h * 0.84, { 182, 220, 228, 255 })
    Tri(ctx, x + w * 0.14, y + h * 0.12, x + w * 0.42, y + h * 0.12, x + w * 0.16, y + h * 0.66, { 235, 252, 255, 210 })
    FillRect(ctx, x + w * 0.08, y + h * 0.90, w * 0.84, h * 0.07, C.lavender)
    FillRect(ctx, x + w * 0.16, y + h * 0.90, w * 0.18, h * 0.07, C.white)
end

local function DrawStageCountdown(ctx, x, y, w, h)
    -- 舞台倒计时改为四段灯组和发光进度，不呈现数字或文字。
    local colors = { C.pink, C.teal, C.lemon, C.lavender }
    for i, color in ipairs(colors) do
        local px = x + w * (0.10 + (i - 1) * 0.22)
        FillRect(ctx, px, y + h * 0.24, w * 0.14, h * 0.40, C.navyDeep)
        FillRect(ctx, px + w * 0.03, y + h * 0.30, w * 0.08, h * 0.11, color)
        FillRect(ctx, px + w * 0.05, y + h * 0.45, w * 0.04, h * 0.10, C.white)
        if i <= 3 then Star(ctx, px + w * 0.07, y + h * 0.70, w * 0.035, color) end
    end
    FillRect(ctx, x + w * 0.08, y + h * 0.84, w * 0.84, h * 0.06, C.orange)
    FillRect(ctx, x + w * 0.08, y + h * 0.84, w * 0.54, h * 0.06, C.lemon)
end

local function DrawWaveformTriptych(ctx, x, y, w, h)
    -- 三条连续折线波形，以节点和播放头取代条形码式柱子。
    local colors = { C.pink, C.teal, C.lavender }
    for row, color in ipairs(colors) do
        local baseY = y + h * (0.18 + (row - 1) * 0.31)
        for step = 0, 7 do
            local px = x + w * (0.08 + step * 0.10)
            local lift = ((step * 2 + row) % 4) * h * 0.038
            FillRect(ctx, px, baseY - lift, w * 0.045, h * 0.045 + lift, color)
            if step < 7 then FillRect(ctx, px + w * 0.04, baseY - lift, w * 0.07, h * 0.022, color) end
        end
        Tri(ctx, x + w * 0.88, baseY - h * 0.07, x + w * 0.88, baseY + h * 0.07, x + w * 0.95, baseY, C.lemon)
    end
end

local function DrawEqKnobStickersLegacy(ctx, x, y, w, h)
    -- 六枚不同档位的旋钮贴纸，使用指针和环形阶梯替代信息条。
    local colors = { C.pink, C.teal, C.lemon, C.lavender, C.teal, C.pink }
    for i, color in ipairs(colors) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        local px, py = x + w * (0.12 + col * 0.29), y + h * (0.18 + row * 0.42)
        FillRect(ctx, px, py, w * 0.16, h * 0.20, color)
        FillRect(ctx, px + w * 0.035, py + h * 0.04, w * 0.09, h * 0.12, C.navyDeep)
        FillRect(ctx, px + w * 0.065, py + h * 0.07, w * 0.03, h * 0.06, C.white)
        FillRect(ctx, px + w * (0.04 + (i % 3) * 0.025), py, w * 0.025, h * 0.05, C.black)
    end
end

local function DrawSunroomArt(ctx, x, y, w, h)
    -- 窗框、晨光与叶片直接组成墙饰，不再包裹外框或纸底。
    FillRect(ctx, x + w * 0.16, y + h * 0.14, w * 0.68, h * 0.48, C.lavender)
    FillRect(ctx, x + w * 0.52, y + h * 0.22, w * 0.16, h * 0.16, C.lemon)
    FillRect(ctx, x + w * 0.16, y + h * 0.48, w * 0.68, h * 0.14, C.teal)
    FillRect(ctx, x + w * 0.16, y + h * 0.68, w * 0.68, h * 0.10, C.pink)
    FillRect(ctx, x + w * 0.22, y + h * 0.36, w * 0.10, h * 0.18, C.leaf)
    FillRect(ctx, x + w * 0.70, y + h * 0.32, w * 0.08, h * 0.22, C.leafDark)
end

local function DrawPlanningDesk(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.04, y + h * 0.48, w * 0.92, h * 0.16, C.wood)
    FillRect(ctx, x + w * 0.12, y + h * 0.64, w * 0.10, h * 0.30, C.greyDark)
    FillRect(ctx, x + w * 0.78, y + h * 0.64, w * 0.10, h * 0.30, C.greyDark)
    FillRect(ctx, x + w * 0.18, y + h * 0.24, w * 0.26, h * 0.20, C.paper)
    FillRect(ctx, x + w * 0.24, y + h * 0.18, w * 0.22, h * 0.10, C.pink)
    FillRect(ctx, x + w * 0.58, y + h * 0.26, w * 0.20, h * 0.18, C.teal)
    FillRect(ctx, x + w * 0.62, y + h * 0.30, w * 0.12, h * 0.04, C.white)
end

local function DrawBalletBarre(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.04, y + h * 0.24, w * 0.92, h * 0.10, C.wood)
    FillRect(ctx, x + w * 0.04, y + h * 0.48, w * 0.92, h * 0.10, C.lemonDark)
    for _, px in ipairs({ 0.18, 0.76 }) do
        FillRect(ctx, x + w * px, y + h * 0.20, w * 0.06, h * 0.66, C.greyDark)
        FillRect(ctx, x + w * (px - 0.10), y + h * 0.86, w * 0.26, h * 0.10, C.greyDark)
    end
end

local function DrawMixConsole(ctx, x, y, w, h)
    FillRect(ctx, x, y + h * 0.30, w, h * 0.56, C.greyDark)
    FillRect(ctx, x + w * 0.06, y + h * 0.18, w * 0.88, h * 0.22, C.black)
    local colors = { C.teal, C.pink, C.lavender, C.teal, C.pink, C.lavender }
    for i, color in ipairs(colors) do
        local px = x + w * (0.10 + (i - 1) * 0.14)
        FillRect(ctx, px, y + h * 0.22, w * 0.06, h * 0.46, color)
        FillRect(ctx, px - w * 0.01, y + h * 0.52, w * 0.08, h * 0.07, C.white)
    end
    FillRect(ctx, x + w * 0.08, y + h * 0.86, w * 0.84, h * 0.10, C.navyDeep)
end

local function DrawVocalBooth(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.08, y, w * 0.84, h * 0.96, C.navyDeep)
    FillRect(ctx, x + w * 0.16, y + h * 0.12, w * 0.68, h * 0.60, { 160, 210, 220, 255 })
    FillRect(ctx, x + w * 0.22, y + h * 0.20, w * 0.16, h * 0.44, C.greyDark)
    FillRect(ctx, x + w * 0.62, y + h * 0.20, w * 0.14, h * 0.44, C.greyDark)
    FillRect(ctx, x + w * 0.46, y + h * 0.38, w * 0.07, h * 0.32, C.black)
    FillRect(ctx, x + w * 0.38, y + h * 0.68, w * 0.24, h * 0.06, C.black)
    FillRect(ctx, x + w * 0.44, y + h * 0.04, w * 0.12, h * 0.06, C.red)
end

local function DrawWorkshopTable(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.06, y + h * 0.44, w * 0.88, h * 0.18, C.wood)
    for _, px in ipairs({ 0.14, 0.76 }) do
        FillRect(ctx, x + w * px, y + h * 0.62, w * 0.10, h * 0.30, C.greyDark)
    end
    local colors = { C.pink, C.teal, C.lavender, C.lemon }
    for i, color in ipairs(colors) do
        FillRect(ctx, x + w * (0.10 + (i - 1) * 0.21), y + h * 0.24, w * 0.14, h * 0.16, color)
    end
    FillRect(ctx, x + w * 0.38, y + h * 0.16, w * 0.24, h * 0.16, C.paper)
end

local function DrawReadingNook(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.08, y + h * 0.42, w * 0.64, h * 0.34, C.lavender)
    FillRect(ctx, x + w * 0.18, y + h * 0.28, w * 0.44, h * 0.20, C.pink)
    FillRect(ctx, x + w * 0.14, y + h * 0.56, w * 0.52, h * 0.14, { 205, 178, 225, 255 })
    FillRect(ctx, x + w * 0.18, y + h * 0.76, w * 0.10, h * 0.18, C.greyDark)
    FillRect(ctx, x + w * 0.56, y + h * 0.76, w * 0.10, h * 0.18, C.greyDark)
    FillRect(ctx, x + w * 0.74, y + h * 0.26, w * 0.18, h * 0.60, C.wood)
    FillRect(ctx, x + w * 0.76, y + h * 0.34, w * 0.14, h * 0.08, C.paper)
    FillRect(ctx, x + w * 0.76, y + h * 0.52, w * 0.14, h * 0.08, C.teal)
end

local function DrawSnackShelf(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.12, y + h * 0.20, w * 0.76, h * 0.10, C.wood)
    FillRect(ctx, x + w * 0.12, y + h * 0.56, w * 0.76, h * 0.10, C.wood)
    FillRect(ctx, x + w * 0.16, y + h * 0.30, w * 0.08, h * 0.56, C.greyDark)
    FillRect(ctx, x + w * 0.76, y + h * 0.30, w * 0.08, h * 0.56, C.greyDark)
    FillRect(ctx, x + w * 0.30, y + h * 0.08, w * 0.14, h * 0.12, C.teal)
    FillRect(ctx, x + w * 0.54, y + h * 0.10, w * 0.14, h * 0.10, C.lemon)
    FillRect(ctx, x + w * 0.30, y + h * 0.42, w * 0.14, h * 0.14, C.pink)
    FillRect(ctx, x + w * 0.56, y + h * 0.44, w * 0.12, h * 0.12, C.orange)
    FillRect(ctx, x + w * 0.12, y + h * 0.86, w * 0.76, h * 0.10, C.greyDark)
end

local function DrawReleaseTimeline(ctx, x, y, w, h)
    -- 回归节点：一条轨道与两色节点错落呈现，去掉竖线、星徽与箭头。
    FillRect(ctx, x + w * 0.08, y + h * 0.52, w * 0.84, h * 0.045, C.navyDeep)
    local nodes = { { 0.12, 0.34 }, { 0.33, 0.56 }, { 0.56, 0.24 }, { 0.78, 0.48 } }
    for i, node in ipairs(nodes) do
        local px, py = x + w * node[1], y + h * node[2]
        FillRect(ctx, px, py, w * 0.12, h * 0.18, (i % 2 == 0) and C.teal or C.pink)
    end
end

local function DrawMoveArrowGrid(ctx, x, y, w, h)
    local colors = { C.pink, C.teal, C.lavender, C.lemon, C.teal, C.pink }
    for i, color in ipairs(colors) do
        local col = (i - 1) % 3
        local row = math.floor((i - 1) / 3)
        local px = x + w * (0.08 + col * 0.31)
        local py = y + h * (0.20 + row * 0.35)
        FillRect(ctx, px, py, w * 0.16, h * 0.10, color)
        FillRect(ctx, px + w * 0.12, py - h * 0.06, w * 0.08, h * 0.22, color)
    end
end

local function DrawPatchCableRoutes(ctx, x, y, w, h)
    local colors = { C.teal, C.pink, C.lemon, C.lavender }
    for i, color in ipairs(colors) do
        local px = x + w * (0.12 + (i - 1) * 0.20)
        FillRect(ctx, px, y + h * 0.18, w * 0.06, h * 0.52, C.greyDark)
        FillRect(ctx, px, y + h * (0.24 + (i % 2) * 0.18), w * 0.42, h * 0.05, color)
        FillRect(ctx, px + w * 0.38, y + h * (0.24 + (i % 2) * 0.18), w * 0.07, h * 0.14, color)
    end
end

local function DrawCurriculumTiles(ctx, x, y, w, h)
    local colors = { C.pink, C.teal, C.lemon, C.lavender, C.teal, C.pink }
    for i, color in ipairs(colors) do
        local col = (i - 1) % 3
        local row = math.floor((i - 1) / 3)
        local px = x + w * (0.08 + col * 0.31)
        local py = y + h * (0.12 + row * 0.42)
        FillRect(ctx, px, py, w * 0.22, h * 0.28, color)
        FillRect(ctx, px + w * 0.05, py + h * 0.09, w * 0.12, h * 0.05, C.white)
        FillRect(ctx, px + w * 0.05, py + h * 0.18, w * 0.08, h * 0.05, C.white)
    end
end

local function DrawMoodPhotoStrip(ctx, x, y, w, h)
    local colors = { C.pink, C.teal, C.lavender }
    for i, color in ipairs(colors) do
        local px = x + w * (0.08 + (i - 1) * 0.31)
        local py = y + h * (0.16 + ((i - 1) % 2) * 0.09)
        FillRect(ctx, px, py, w * 0.24, h * 0.52, color)
        FillRect(ctx, px + w * 0.06, py + h * 0.12, w * 0.12, h * 0.14, C.white)
        FillRect(ctx, px + w * 0.05, py + h * 0.40, w * 0.14, h * 0.05, C.navyDeep)
    end
end

local function DrawBriefingStand(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.20, y + h * 0.08, w * 0.60, h * 0.58, C.teal)
    FillRect(ctx, x + w * 0.28, y + h * 0.18, w * 0.44, h * 0.10, C.navyDeep)
    FillRect(ctx, x + w * 0.28, y + h * 0.36, w * 0.32, h * 0.07, C.pink)
    FillRect(ctx, x + w * 0.28, y + h * 0.50, w * 0.20, h * 0.07, C.lemon)
    FillRect(ctx, x + w * 0.46, y + h * 0.66, w * 0.08, h * 0.20, C.greyDark)
    FillRect(ctx, x + w * 0.20, y + h * 0.86, w * 0.60, h * 0.10, C.greyDark)
end

local function DrawRhythmStepMat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.04, y + h * 0.24, w * 0.92, h * 0.58, C.navyDeep)
    local colors = { C.pink, C.teal, C.lemon, C.lavender }
    for i, color in ipairs(colors) do
        local px = x + w * (0.12 + (i - 1) * 0.20)
        FillRect(ctx, px, y + h * (0.34 + (i % 2) * 0.18), w * 0.12, h * 0.16, color)
    end
    FillRect(ctx, x + w * 0.08, y + h * 0.86, w * 0.84, h * 0.08, C.greyDark)
end

local function DrawSynthRack(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.08, y + h * 0.22, w * 0.84, h * 0.60, C.greyDark)
    for row = 0, 1 do
        local py = y + h * (0.30 + row * 0.24)
        FillRect(ctx, x + w * 0.14, py, w * 0.72, h * 0.16, C.black)
        for col, color in ipairs({ C.teal, C.pink, C.lavender, C.lemon }) do
            FillRect(ctx, x + w * (0.20 + (col - 1) * 0.16), py + h * 0.04, w * 0.07, h * 0.08, color)
        end
    end
    FillRect(ctx, x + w * 0.14, y + h * 0.84, w * 0.12, h * 0.12, C.navyDeep)
    FillRect(ctx, x + w * 0.74, y + h * 0.84, w * 0.12, h * 0.12, C.navyDeep)
end

local function DrawDemoPodium(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.08, y + h * 0.36, w * 0.84, h * 0.42, C.wood)
    FillRect(ctx, x + w * 0.14, y + h * 0.46, w * 0.20, h * 0.16, C.pink)
    FillRect(ctx, x + w * 0.40, y + h * 0.46, w * 0.20, h * 0.16, C.teal)
    FillRect(ctx, x + w * 0.66, y + h * 0.46, w * 0.20, h * 0.16, C.lavender)
    FillRect(ctx, x + w * 0.34, y + h * 0.18, w * 0.32, h * 0.18, C.paper)
    FillRect(ctx, x, y + h * 0.80, w, h * 0.16, C.greyDark)
end

local function DrawTeaCorner(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.12, y + h * 0.46, w * 0.54, h * 0.18, C.wood)
    FillRect(ctx, x + w * 0.20, y + h * 0.64, w * 0.09, h * 0.26, C.greyDark)
    FillRect(ctx, x + w * 0.50, y + h * 0.64, w * 0.09, h * 0.26, C.greyDark)
    FillRect(ctx, x + w * 0.26, y + h * 0.30, w * 0.12, h * 0.16, C.pink)
    FillRect(ctx, x + w * 0.44, y + h * 0.28, w * 0.12, h * 0.18, C.teal)
    FillRect(ctx, x + w * 0.70, y + h * 0.52, w * 0.20, h * 0.22, C.lavender)
    FillRect(ctx, x + w * 0.74, y + h * 0.74, w * 0.12, h * 0.16, C.greyDark)
end

local function DrawOrgFlow(ctx, x, y, w, h)
    -- 协作分工：三枚粉色系色块错落排列，去掉连接线与细支撑。
    local colors = { C.pink, { 255, 165, 190, 255 }, C.pinkDeep }
    for i, color in ipairs(colors) do
        local px = x + w * (0.08 + (i - 1) * 0.31)
        FillRect(ctx, px, y + h * (0.20 + (i % 2) * 0.16), w * 0.20, h * 0.20, color)
    end
end

local function DrawGestureSequence(ctx, x, y, w, h)
    local colors = { C.pink, C.teal, C.lavender, C.lemon }
    for i, color in ipairs(colors) do
        local px = x + w * (0.08 + (i - 1) * 0.23)
        FillRect(ctx, px + w * 0.05, y + h * 0.25, w * 0.08, h * 0.34, color)
        FillRect(ctx, px, y + h * (0.35 + (i % 2) * 0.12), w * 0.18, h * 0.08, color)
        FillRect(ctx, px + w * 0.03, y + h * 0.70, w * 0.12, h * 0.05, C.greyDark)
    end
end

local function DrawEqKnobStickers(ctx, x, y, w, h)
    local colors = { C.pink, C.teal, C.lemon, C.lavender, C.teal, C.pink }
    for i, color in ipairs(colors) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        local px, py = x + w * (0.12 + col * 0.29), y + h * (0.18 + row * 0.42)
        FillRect(ctx, px, py, w * 0.16, h * 0.20, color)
        FillRect(ctx, px + w * 0.05, py + h * 0.05, w * 0.06, h * 0.10, C.black)
        FillRect(ctx, px + w * 0.07, py, w * 0.03, h * 0.06, C.white)
    end
end

local function DrawAwardRibbons(ctx, x, y, w, h)
    -- 单枚金质奖章与两条缎带尾，聚焦一处荣誉，配色收敛为金色系。
    FillRect(ctx, x + w * 0.34, y + h * 0.14, w * 0.32, h * 0.34, C.gold)
    FillRect(ctx, x + w * 0.40, y + h * 0.48, w * 0.20, h * 0.12, C.gold)
    Tri(ctx, x + w * 0.34, y + h * 0.60, x + w * 0.42, y + h * 0.82, x + w * 0.50, y + h * 0.60, C.gold)
    Tri(ctx, x + w * 0.50, y + h * 0.60, x + w * 0.58, y + h * 0.82, x + w * 0.66, y + h * 0.60, C.gold)
    Star(ctx, x + w * 0.50, y + h * 0.31, w * 0.14, C.lemonDark)
    Star(ctx, x + w * 0.50, y + h * 0.31, w * 0.06, C.white)
end

local function DrawChoreoPoster(ctx, x, y, w, h)
    -- 四个不同舞姿分镜，以动作轨迹代替说明条。
    local poses = {
        { 0.19, 0.10, 0.06, 0.12, 0.18, 0.06 }, { 0.18, 0.08, 0.14, 0.05, 0.05, 0.16 },
        { 0.20, 0.08, 0.06, 0.14, 0.22, 0.04 }, { 0.20, 0.08, 0.12, 0.06, 0.08, 0.14 },
    }
    for row = 0, 1 do
        for col = 0, 1 do
            local index = row * 2 + col + 1
            local px, py = x + w * (0.10 + col * 0.44), y + h * (0.10 + row * 0.44)
            local pose = poses[index]
            FillRect(ctx, px, py, w * 0.36, h * 0.34, C.navyDeep)
            FillRect(ctx, px + w * pose[1], py + h * pose[2], w * 0.07, h * 0.08, C.pink)
            FillRect(ctx, px + w * pose[3], py + h * pose[4], w * 0.12, h * 0.12, C.pink)
            FillRect(ctx, px + w * pose[5], py + h * 0.23, w * 0.10, h * 0.05, C.teal)
            Tri(ctx, px + w * 0.05, py + h * 0.28, px + w * 0.13, py + h * 0.21, px + w * 0.18, py + h * 0.28, C.lavender)
        end
    end
    FillRect(ctx, x + w * 0.45, y + h * 0.05, w * 0.10, h * 0.90, C.lemon)
end

local function DrawAcousticTiles(ctx, x, y, w, h)
    -- 每块吸音砖有不同方向凹槽，避免统一卡片标题线。
    local colors = { C.navy, C.teal, C.lavender, C.navyDeep, C.teal, C.lavender }
    for i, color in ipairs(colors) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        local px, py = x + w * (0.08 + col * 0.30), y + h * (0.12 + row * 0.42)
        FillRect(ctx, px, py, w * 0.24, h * 0.30, color)
        if (i % 2) == 0 then
            FillRect(ctx, px + w * 0.05, py + h * 0.05, w * 0.04, h * 0.20, C.greyDark)
            FillRect(ctx, px + w * 0.14, py + h * 0.05, w * 0.04, h * 0.20, C.greyDark)
        else
            Tri(ctx, px + w * 0.04, py + h * 0.22, px + w * 0.20, py + h * 0.05, px + w * 0.20, py + h * 0.12, C.greyDark)
        end
    end
end

local function DrawSkillConstellation(ctx, x, y, w, h)
    -- 能力徽章：中心金星与四枚统一底色徽块，去掉连线与外围星。
    Star(ctx, x + w * 0.50, y + h * 0.50, w * 0.12, C.gold)
    Star(ctx, x + w * 0.50, y + h * 0.50, w * 0.055, C.white)
    local nodes = { { 0.12, 0.40 }, { 0.76, 0.40 }, { 0.44, 0.10 }, { 0.44, 0.72 } }
    for _, node in ipairs(nodes) do
        FillRect(ctx, x + w * node[1], y + h * node[2], w * 0.14, h * 0.14, C.navy)
    end
end

local function DrawStoryArc(ctx, x, y, w, h)
    -- 歌词故事用上升舞台、转折星徽与收束月牙呈现，取消流程条。
    local stages = {
        { 0.10, 0.62, C.pink }, { 0.30, 0.48, C.teal }, { 0.50, 0.26, C.lemon }, { 0.70, 0.50, C.lavender },
    }
    for i, stage in ipairs(stages) do
        local px, py = x + w * stage[1], y + h * stage[2]
        FillRect(ctx, px, py, w * 0.14, h * 0.13, stage[3])
        if i == 3 then Star(ctx, px + w * 0.07, py + h * 0.065, w * 0.045, C.white) end
        if i < #stages then Tri(ctx, px + w * 0.14, py + h * 0.08, px + w * 0.20, py + h * 0.02, px + w * 0.20, py + h * 0.14, C.greyDark) end
    end
    FillRect(ctx, x + w * 0.76, y + h * 0.38, w * 0.07, h * 0.07, C.navyDeep)
    FillRect(ctx, x + w * 0.80, y + h * 0.34, w * 0.04, h * 0.04, C.navyDeep)
end

local function DrawCloudMobile(ctx, x, y, w, h)
    -- 窗边云月吊饰：右上弯月与两朵错落云朵，柔和大色块，替换枝叶。
    FillRect(ctx, x + w * 0.56, y + h * 0.12, w * 0.36, h * 0.36, { 248, 228, 156, 255 })
    FillRect(ctx, x + w * 0.66, y + h * 0.18, w * 0.20, h * 0.24, { 252, 240, 196, 255 })
    FillRect(ctx, x + w * 0.10, y + h * 0.54, w * 0.40, h * 0.14, { 248, 250, 252, 255 })
    FillRect(ctx, x + w * 0.16, y + h * 0.46, w * 0.24, h * 0.10, { 248, 250, 252, 255 })
    FillRect(ctx, x + w * 0.48, y + h * 0.68, w * 0.34, h * 0.13, { 234, 238, 246, 255 })
    FillRect(ctx, x + w * 0.54, y + h * 0.61, w * 0.20, h * 0.09, { 234, 238, 246, 255 })
end

local function DrawCallStation(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.06, y + h * 0.44, w * 0.88, h * 0.20, C.greyDark)
    FillRect(ctx, x + w * 0.14, y + h * 0.20, w * 0.28, h * 0.22, C.teal)
    FillRect(ctx, x + w * 0.50, y + h * 0.18, w * 0.30, h * 0.24, C.navyDeep)
    FillRect(ctx, x + w * 0.22, y + h * 0.48, w * 0.16, h * 0.10, C.pink)
    FillRect(ctx, x + w * 0.12, y + h * 0.64, w * 0.10, h * 0.28, C.black)
    FillRect(ctx, x + w * 0.78, y + h * 0.64, w * 0.10, h * 0.28, C.black)
end

local function DrawTumbleMatStack(ctx, x, y, w, h)
    local colors = { C.navyDeep, C.lavender, C.pink }
    for i, color in ipairs(colors) do
        FillRect(ctx, x + w * (0.08 + (i - 1) * 0.08), y + h * (0.34 + (3 - i) * 0.14), w * 0.76, h * 0.16, color)
        FillRect(ctx, x + w * 0.68, y + h * (0.38 + (3 - i) * 0.14), w * 0.08, h * 0.05, C.white)
    end
    FillRect(ctx, x + w * 0.08, y + h * 0.82, w * 0.84, h * 0.12, C.greyDark)
end

local function DrawTurntableDesk(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.08, y + h * 0.42, w * 0.84, h * 0.20, C.wood)
    FillRect(ctx, x + w * 0.16, y + h * 0.20, w * 0.34, h * 0.20, C.black)
    FillRect(ctx, x + w * 0.25, y + h * 0.25, w * 0.16, h * 0.10, C.lavender)
    FillRect(ctx, x + w * 0.54, y + h * 0.20, w * 0.18, h * 0.16, C.greyDark)
    FillRect(ctx, x + w * 0.14, y + h * 0.62, w * 0.10, h * 0.28, C.greyDark)
    FillRect(ctx, x + w * 0.76, y + h * 0.62, w * 0.10, h * 0.28, C.greyDark)
end

local function DrawTabletTower(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.24, y + h * 0.12, w * 0.52, h * 0.78, C.greyDark)
    local colors = { C.teal, C.pink, C.lemon }
    for i, color in ipairs(colors) do
        FillRect(ctx, x + w * 0.32, y + h * (0.20 + (i - 1) * 0.20), w * 0.36, h * 0.13, color)
        FillRect(ctx, x + w * 0.64, y + h * (0.24 + (i - 1) * 0.20), w * 0.04, h * 0.04, C.white)
    end
    FillRect(ctx, x + w * 0.12, y + h * 0.90, w * 0.76, h * 0.08, C.black)
end

local function DrawGameConsoleCorner(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.08, y + h * 0.42, w * 0.64, h * 0.18, C.wood)
    FillRect(ctx, x + w * 0.20, y + h * 0.16, w * 0.40, h * 0.22, C.navyDeep)
    FillRect(ctx, x + w * 0.28, y + h * 0.22, w * 0.24, h * 0.08, C.teal)
    FillRect(ctx, x + w * 0.16, y + h * 0.64, w * 0.18, h * 0.10, C.pink)
    FillRect(ctx, x + w * 0.44, y + h * 0.64, w * 0.18, h * 0.10, C.lavender)
    FillRect(ctx, x + w * 0.12, y + h * 0.78, w * 0.12, h * 0.16, C.greyDark)
    FillRect(ctx, x + w * 0.58, y + h * 0.78, w * 0.12, h * 0.16, C.greyDark)
end

-- ===== 墙纸（铺满墙面，平铺图案） =====

local function DrawWallpaperNight(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, { 46, 52, 88, 255 })
    local cols = math.max(5, math.floor(w / 30))
    local rows = math.max(4, math.floor(h / 30))
    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            local jx = ((c * 7 + r * 11) % 5) - 2
            local jy = ((c * 13 + r * 3) % 5) - 2
            local sx = x + w * (c + 0.5) / cols + jx
            local sy = y + h * (r + 0.5) / rows + jy
            local s = math.max(1, math.min(3, math.floor((w * h) / 90000)))
            FillRect(ctx, sx, sy, s, s, ((c + r) % 3 == 0) and { 255, 220, 140, 255 } or { 240, 245, 255, 255 })
        end
    end
end

local function DrawWallpaperPink(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, { 250, 220, 228, 255 })
    local cols = math.max(5, math.floor(w / 34))
    local rows = math.max(4, math.floor(h / 34))
    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            if (c + r) % 2 == 0 then
                local cx = x + w * (c + 0.5) / cols + ((c * 5) % 4) - 2
                local cy = y + h * (r + 0.5) / rows + ((r * 7) % 4) - 2
                local s = math.max(2, math.min(5, math.floor((w * h) / 50000)))
                -- 花瓣：横竖两瓣 + 花心
                FillRect(ctx, cx - s, cy - s * 0.3, s * 2, s * 0.6, { 250, 150, 170, 255 })
                FillRect(ctx, cx - s * 0.3, cy - s, s * 0.6, s * 2, { 250, 150, 170, 255 })
                FillRect(ctx, cx - s * 0.2, cy - s * 0.2, s * 0.4, s * 0.4, { 255, 200, 110, 255 })
            end
        end
    end
end

local function DrawWallpaperWood(ctx, x, y, w, h)
    -- 暖调木饰面：两块低对比竖板交替，去掉木芯与拼色条，配色更干净。
    FillRect(ctx, x, y, w, h, { 218, 174, 124, 255 })
    local cols = math.max(4, math.floor(w / 52))
    for c = 0, cols - 1 do
        local px = x + w * c / cols
        local tone = (c % 2 == 0) and { 230, 188, 138, 255 } or { 205, 158, 110, 255 }
        FillRect(ctx, px + 1, y, w / cols - 2, h, tone)
    end
end

local function DrawWallpaperNeon(ctx, x, y, w, h)
    -- 录音室霓虹只保留两根主灯管与中心星光。
    FillRect(ctx, x, y, w, h, { 31, 30, 50, 255 })
    local tubes = { { 0.16, 0.20, 0.42, 0.68, C.pink }, { 0.82, 0.22, 0.56, 0.70, C.teal } }
    for _, tube in ipairs(tubes) do
        local x1, y1, x2, y2 = x + w * tube[1], y + h * tube[2], x + w * tube[3], y + h * tube[4]
        local dx, dy = x2 - x1, y2 - y1
        for step = 0, 8 do
            FillRect(ctx, x1 + dx * step / 8 - 3, y1 + dy * step / 8 - 3, 7, 7, tube[5])
        end
    end
    Star(ctx, x + w * 0.50, y + h * 0.46, math.min(w, h) * 0.10, C.lemon)
    Star(ctx, x + w * 0.50, y + h * 0.46, math.min(w, h) * 0.045, C.white)
end

local function DrawWallpaperChalk(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, { 176, 208, 168, 255 })
    local borderH = math.max(3, h * 0.05)
    FillRect(ctx, x, y, w, borderH, { 224, 236, 220, 255 })
    FillRect(ctx, x, y + h - borderH, w, borderH, { 224, 236, 220, 255 })
    -- 粉笔勾
    local cols = math.max(4, math.floor(w / 40))
    for c = 0, cols - 1 do
        local cy = y + h * (0.25 + (c % 2) * 0.45)
        FillRect(ctx, x + w * (c + 0.5) / cols, cy, 3, 3, { 255, 252, 240, 200 })
    end
end

local function DrawWallpaperOfficeGrid(ctx, x, y, w, h)
    -- 企划网格墙纸只保留三条大轨道；无便签/星徽等背景挂饰。
    FillRect(ctx, x, y, w, h, { 238, 232, 218, 255 })
    FillRect(ctx, x + w * 0.24, y, 2, h, { 212, 194, 176, 255 })
    FillRect(ctx, x + w * 0.62, y, 2, h, { 212, 194, 176, 255 })
    FillRect(ctx, x, y + h * 0.54, w, 2, { 212, 194, 176, 255 })
end

local function DrawWallpaperPracticeStripe(ctx, x, y, w, h)
    -- 练习室墙：上浅下深两块大色块，深色带上四枚同色方形拍点。
    FillRect(ctx, x, y, w, h, { 226, 234, 228, 255 })
    FillRect(ctx, x, y + h * 0.62, w, h * 0.38, { 62, 82, 78, 255 })
    for _, px in ipairs({ 0.16, 0.39, 0.61, 0.84 }) do
        FillRect(ctx, x + w * px - w * 0.05, y + h * 0.72, w * 0.10, h * 0.14, C.teal)
    end
end

local function DrawWallpaperStudioWave(ctx, x, y, w, h)
    -- 录音室墙：深蓝整铺，中部宽青绿带与底部窄带，两块白色电平指示，大块面构图。
    FillRect(ctx, x, y, w, h, C.navyDeep)
    FillRect(ctx, x, y + h * 0.34, w, h * 0.26, C.teal)
    FillRect(ctx, x, y + h * 0.80, w, h * 0.07, { 64, 90, 118, 255 })
    FillRect(ctx, x + w * 0.14, y + h * 0.44, w * 0.08, h * 0.12, C.white)
    FillRect(ctx, x + w * 0.78, y + h * 0.44, w * 0.08, h * 0.12, C.white)
end

local function DrawWallpaperClassroomNote(ctx, x, y, w, h)
    -- 教学墙（黑板系列）：上半暖白、下半墨绿黑板两块大色块，三枚米白粉笔条。
    FillRect(ctx, x, y, w, h, { 240, 236, 220, 255 })
    FillRect(ctx, x, y + h * 0.52, w, h * 0.48, { 76, 94, 86, 255 })
    FillRect(ctx, x, y + h * 0.52, w, h * 0.02, { 224, 214, 196, 255 })
    for _, px in ipairs({ 0.18, 0.44, 0.70 }) do
        FillRect(ctx, x + w * px, y + h * 0.70, w * 0.13, h * 0.05, { 236, 228, 208, 255 })
    end
end

local function DrawWallpaperLoungeCloud(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, { 236, 224, 242, 255 })
    local cols = math.max(4, math.floor(w / 56))
    for c = 0, cols - 1 do
        local px = x + w * (c + 0.20) / cols
        local py = y + h * (0.24 + (c % 2) * 0.36)
        FillRect(ctx, px, py, w / cols * 0.42, h * 0.09, C.white)
        FillRect(ctx, px + w / cols * 0.10, py - h * 0.06, w / cols * 0.20, h * 0.08, C.white)
        FillRect(ctx, px + w / cols * 0.17, py - h * 0.11, w / cols * 0.08, h * 0.05, C.lemon)
    end
end

-- ===== 地面（铺满地板，平铺图案） =====

local function DrawFloorWood(ctx, x, y, w, h)
    -- 横向整板铺地：三条大横板占满全宽，暖木深浅交替，仅保留横向板缝。
    local bandH = h / 3
    local tones = { { 208, 158, 112, 255 }, { 192, 142, 98, 255 }, { 208, 158, 112, 255 } }
    for i, tone in ipairs(tones) do
        FillRect(ctx, x, y + bandH * (i - 1), w, bandH, tone)
    end
    for i = 1, 2 do
        FillRect(ctx, x, y + bandH * i - 1, w, 2, { 148, 100, 66, 255 })
    end
end

local function DrawFloorStage(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, { 72, 70, 82, 255 })
    FillRect(ctx, x + w * 0.15, y, w * 0.70, h, { 88, 86, 100, 255 })
    -- 舞台胶带边
    FillRect(ctx, x, y, w, math.max(2, h * 0.04), { 220, 210, 180, 200 })
    FillRect(ctx, x + w * 0.15, y, math.max(2, w * 0.012), h, { 220, 210, 180, 200 })
    FillRect(ctx, x + w * 0.85, y, math.max(2, w * 0.012), h, { 220, 210, 180, 200 })
    -- 中线标记
    FillRect(ctx, x + w * 0.4, y + h * 0.6, w * 0.2, math.max(2, h * 0.03), { 240, 240, 235, 160 })
end

local function DrawFloorMarble(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, { 228, 230, 236, 255 })
    local cols = math.max(3, math.floor(w / 44))
    local rows = math.max(2, math.floor(h / 44))
    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            local tx = x + w * c / cols
            local ty = y + h * r / rows
            local tw, th = w / cols, h / rows
            if (c + r) % 2 == 1 then FillRect(ctx, tx, ty, tw, th, { 238, 240, 246, 255 }) end
            FillRect(ctx, tx, ty, tw, math.max(1, th * 0.02), { 190, 194, 204, 255 })
            FillRect(ctx, tx, ty, math.max(1, tw * 0.02), th, { 190, 194, 204, 255 })
            if (c + r) % 3 == 0 then
                FillRect(ctx, tx + tw * 0.3, ty + th * 0.3, tw * 0.3, math.max(1, th * 0.03), { 205, 210, 220, 255 })
            end
        end
    end
end

local function DrawFloorCarpet(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, { 214, 190, 196, 255 })
    -- 地毯内区 + 边框
    FillRect(ctx, x + w * 0.08, y + h * 0.10, w * 0.84, h * 0.80, { 224, 202, 208, 255 })
    FillRect(ctx, x + w * 0.08, y + h * 0.10, w * 0.84, math.max(2, h * 0.05), { 190, 160, 168, 255 })
    FillRect(ctx, x + w * 0.08, y + h * 0.85, w * 0.84, math.max(2, h * 0.05), { 190, 160, 168, 255 })
    -- 波点
    local cols = math.max(3, math.floor(w / 30))
    for c = 0, cols - 1 do
        local cy = y + h * (0.3 + (c % 2) * 0.3)
        FillRect(ctx, x + w * (0.2 + c * 0.6 / cols), cy, 4, 4, { 240, 226, 230, 255 })
    end
end

local function DrawFloorChecker(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, { 232, 226, 216, 255 })
    local cols = math.max(4, math.floor(w / 30))
    local rows = math.max(3, math.floor(h / 30))
    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            if (c + r) % 2 == 0 then
                FillRect(ctx, x + w * c / cols, y + h * r / rows, w / cols, h / rows, { 244, 240, 232, 255 })
            end
        end
    end
end

local function DrawOfficeGridFloor(ctx, x, y, w, h)
    -- 企划区地面：暖米整铺，中央一条低对比横带贯穿，不用方格拼色。
    FillRect(ctx, x, y, w, h, { 224, 214, 198, 255 })
    FillRect(ctx, x, y + h * 0.36, w, h * 0.22, { 203, 187, 167, 255 })
    FillRect(ctx, x, y + h * 0.58, w, 2, { 180, 164, 146, 255 })
end

local function DrawFloorPracticeMarks(ctx, x, y, w, h)
    -- 舞步地胶：深色整铺，白中线与两枚同色落点、一枚白色箭头，元素统一。
    FillRect(ctx, x, y, w, h, { 66, 72, 90, 255 })
    FillRect(ctx, x + w * 0.49, y, w * 0.02, h, { 214, 218, 228, 170 })
    FillRect(ctx, x + w * 0.14, y + h * 0.18, w * 0.16, h * 0.20, C.teal)
    FillRect(ctx, x + w * 0.70, y + h * 0.56, w * 0.16, h * 0.20, C.teal)
    Tri(ctx, x + w * 0.44, y + h * 0.44, x + w * 0.56, y + h * 0.44, x + w * 0.50, y + h * 0.58, C.white)
end

local function DrawFloorStudioCable(ctx, x, y, w, h)
    -- 录音室地面：深灰整铺，中央宽青灰走道带与底部深色设备带，大块面构图。
    FillRect(ctx, x, y, w, h, { 56, 60, 76, 255 })
    FillRect(ctx, x + w * 0.34, y, w * 0.32, h, { 74, 106, 116, 255 })
    FillRect(ctx, x, y + h * 0.76, w, h * 0.24, { 42, 46, 60, 255 })
    FillRect(ctx, x + w * 0.12, y + h * 0.85, w * 0.12, h * 0.07, C.greyLight)
    FillRect(ctx, x + w * 0.76, y + h * 0.85, w * 0.12, h * 0.07, C.greyLight)
end

local function DrawFloorClassroomBlocks(ctx, x, y, w, h)
    -- 教室地面（木色系列）：暖木整铺，中央一张大绿地毯色块，一角置物深块。
    FillRect(ctx, x, y, w, h, { 206, 182, 150, 255 })
    FillRect(ctx, x + w * 0.16, y + h * 0.14, w * 0.68, h * 0.68, { 116, 152, 130, 255 })
    FillRect(ctx, x + w * 0.80, y + h * 0.70, w * 0.18, h * 0.26, { 88, 112, 98, 255 })
end

local function DrawFloorLoungeRug(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, { 220, 202, 220, 255 })
    FillRect(ctx, x + w * 0.08, y + h * 0.12, w * 0.84, h * 0.76, C.lavender)
    local colors = { C.pink, C.teal, C.lemon, C.white }
    for i, color in ipairs(colors) do
        FillRect(ctx, x + w * (0.16 + (i - 1) * 0.18), y + h * (0.34 + (i % 2) * 0.16), w * 0.12, h * 0.14, color)
    end
end



local DecorFurniture = {}

DecorFurniture.Drawers = {
    wallpaper_night = DrawWallpaperNight,
    wallpaper_pink = DrawWallpaperPink,
    wallpaper_wood = DrawWallpaperWood,
    wallpaper_neon = DrawWallpaperNeon,
    wallpaper_chalk = DrawWallpaperChalk,
    wallpaper_office_grid = DrawWallpaperOfficeGrid,
    wallpaper_practice_stripe = DrawWallpaperPracticeStripe,
    wallpaper_studio_wave = DrawWallpaperStudioWave,
    wallpaper_classroom_note = DrawWallpaperClassroomNote,
    wallpaper_lounge_cloud = DrawWallpaperLoungeCloud,
    floor_wood = DrawFloorWood,
    floor_stage = DrawFloorStage,
    floor_marble = DrawFloorMarble,
    floor_carpet = DrawFloorCarpet,
    floor_checker = DrawFloorChecker,
    floor_office_tile = DrawOfficeGridFloor,
    floor_practice_marks = DrawFloorPracticeMarks,
    floor_studio_cable = DrawFloorStudioCable,
    floor_classroom_blocks = DrawFloorClassroomBlocks,
    floor_lounge_rug = DrawFloorLoungeRug,
    mirror_practice = DrawPracticeMirror,
    floor_set = DrawFloorSet,
    floor_plant = DrawFloorPlant,
    floor_speakers = DrawFloorSpeakers,
    floor_refresh = DrawFloorRefresh,
    floor_sofa = DrawFloorSofa,
    floor_songcart = DrawFloorSongCart,
    floor_scorestand = DrawFloorScoreStand,
    poster_campaign_grid = DrawCampaignPoster,
    wall_award_ribbons = DrawAwardRibbons,
    poster_choreo_blocks = DrawChoreoPoster,
    wall_stage_countdown = DrawStageCountdown,
    art_waveform_triptych = DrawWaveformTriptych,
    wall_acoustic_tiles = DrawAcousticTiles,
    poster_skill_constellation = DrawSkillConstellation,
    art_sunroom_window = DrawSunroomArt,
    floor_planning_desk = DrawPlanningDesk,
    floor_ballet_barre = DrawBalletBarre,
    floor_mix_console = DrawMixConsole,
    floor_vocal_booth = DrawVocalBooth,
    floor_workshop_table = DrawWorkshopTable,
    floor_reading_nook = DrawReadingNook,
    floor_snack_shelf = DrawSnackShelf,
    wall_release_timeline = DrawReleaseTimeline,
    wall_move_arrow_grid = DrawMoveArrowGrid,
    wall_patch_cable_routes = DrawPatchCableRoutes,
    wall_curriculum_tiles = DrawCurriculumTiles,
    wall_mood_photo_strip = DrawMoodPhotoStrip,
    floor_briefing_stand = DrawBriefingStand,
    floor_rhythm_step_mat = DrawRhythmStepMat,
    floor_synth_rack = DrawSynthRack,
    floor_demo_podium = DrawDemoPodium,
    floor_tea_corner = DrawTeaCorner,
    wall_org_flow = DrawOrgFlow,
    wall_gesture_sequence = DrawGestureSequence,
    wall_eq_knob_stickers = DrawEqKnobStickers,
    wall_story_arc = DrawStoryArc,
    wall_cloud_mobile = DrawCloudMobile,
    floor_call_station = DrawCallStation,
    floor_tumble_mat_stack = DrawTumbleMatStack,
    floor_turntable_desk = DrawTurntableDesk,
    floor_tablet_tower = DrawTabletTower,
    floor_game_console_corner = DrawGameConsoleCorner,
}

return DecorFurniture
