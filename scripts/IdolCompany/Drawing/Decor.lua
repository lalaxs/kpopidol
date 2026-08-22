--[[
  Drawing/Decor.lua — 房间装饰的程序化绘制

  与角色同源的「扁平方块」视觉语言：纯色块 + 硬边、无渐变无圆角，
  全部用 Common.FillRect（吸附像素网格）绘制，参照参考图逐件重构：
    · poster_lumen   舞台海报：深蓝底 + 灯光三角 + 粉色五角星 + LUMEN 字 + 观众剪影
    · board_cork     软木公告板：木框 + 棕板 + 白纸 + 红图钉
    · cube_*         墙面展示格：黄色方盒 + 物品简笔色块
    · mic_hand       手持话筒：黑柄 + 圆头
    · floor_set      音响控制台：灰色层叠机架 + 旋钮 + 顶部绿植 + 线缆圈
    · floor_plant    观叶绿植：红陶盆 + 叶块
  Draw(ctx, fontId, itemId, x, y, w, h)：在给定矩形内自适配绘制。
]]

local Common = require("IdolCompany.Drawing.Common")

local Decor = {}

local FillRect = Common.FillRect

-- ===== 调色板（LUMEN 主题 + 参考图取色） =====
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

-- ===== 小工具 =====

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

local function DrawPoster(ctx, fontId, x, y, w, h)
    -- 背景：上深蓝舞台 + 下观众区
    FillRect(ctx, x, y, w, h * 0.62, C.navy)
    FillRect(ctx, x, y + h * 0.62, w, h * 0.38, { 150, 80, 90, 255 })
    -- 顶部灯架黑条 + 四盏灯
    FillRect(ctx, x, y, w, h * 0.05, C.black)
    for i = 0, 3 do
        local lx = x + w * (0.14 + i * 0.24)
        FillRect(ctx, lx, y + h * 0.05, w * 0.08, h * 0.06, C.black)
    end
    -- 灯光三角（左二暖黄、右二粉）
    Tri(ctx, x + w * 0.18, y + h * 0.11, x + w * 0.02, y + h * 0.42, x + w * 0.34, y + h * 0.42, C.beam)
    Tri(ctx, x + w * 0.42, y + h * 0.11, x + w * 0.26, y + h * 0.42, x + w * 0.58, y + h * 0.42, C.beam)
    Tri(ctx, x + w * 0.62, y + h * 0.11, x + w * 0.46, y + h * 0.42, x + w * 0.78, y + h * 0.42, C.beam)
    Tri(ctx, x + w * 0.86, y + h * 0.11, x + w * 0.70, y + h * 0.42, x + w * 1.02, y + h * 0.42, C.beam)
    -- 两侧音箱塔：粉块 + 青块 + 黑喇叭
    for _, sx in ipairs({ 0.02, 0.80 }) do
        FillRect(ctx, x + w * sx, y + h * 0.30, w * 0.18, h * 0.20, C.pink)
        FillRect(ctx, x + w * (sx + 0.04), y + h * 0.34, w * 0.05, h * 0.08, C.teal)
        FillRect(ctx, x + w * sx, y + h * 0.50, w * 0.18, h * 0.12, C.black)
        FillRect(ctx, x + w * (sx + 0.05), y + h * 0.53, w * 0.08, h * 0.06, C.greyDark)
    end
    -- 中央舞台：薰衣草台 + 橙色台口
    FillRect(ctx, x + w * 0.24, y + h * 0.44, w * 0.52, h * 0.14, C.lavender)
    FillRect(ctx, x + w * 0.20, y + h * 0.56, w * 0.60, h * 0.06, C.orange)
    -- 五角星（外粉内白描边感：叠两层）
    Star(ctx, x + w * 0.5, y + h * 0.34, w * 0.22, C.pink)
    Star(ctx, x + w * 0.5, y + h * 0.34, w * 0.13, C.white)
    Star(ctx, x + w * 0.5, y + h * 0.34, w * 0.09, C.pinkDeep)
    -- LUMEN 白条字
    FillRect(ctx, x + w * 0.26, y + h * 0.40, w * 0.48, h * 0.10, C.white)
    if fontId and fontId ~= -1 then
        nvgFontFaceId(ctx, fontId)
        nvgFontSize(ctx, math.max(6, h * 0.075))
        nvgTextAlign(ctx, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
        nvgFillColor(ctx, Common.Color(C.navyDeep))
        nvgText(ctx, x + w * 0.5, y + h * 0.455, "LUMEN", nil)
    end
    -- 观众剪影：底区两排头块
    for row = 0, 1 do
        local hy = y + h * (0.70 + row * 0.14)
        for i = 0, 7 do
            local hx = x + w * (0.02 + i * 0.125 + row * 0.05)
            FillRect(ctx, hx, hy, w * 0.09, h * 0.10, C.crowd)
            if (i + row) % 2 == 0 then
                -- 举手
                FillRect(ctx, hx + w * 0.02, hy - h * 0.06, w * 0.02, h * 0.06, C.crowd)
            end
        end
    end
end

local function DrawCorkBoard(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, C.wood)
    FillRect(ctx, x + w * 0.07, y + h * 0.10, w * 0.86, h * 0.80, C.cork)
    -- 两张白纸
    FillRect(ctx, x + w * 0.16, y + h * 0.22, w * 0.30, h * 0.42, C.paper)
    FillRect(ctx, x + w * 0.54, y + h * 0.34, w * 0.26, h * 0.36, C.paper)
    -- 红图钉
    FillRect(ctx, x + w * 0.28, y + h * 0.18, w * 0.06, h * 0.10, C.red)
    FillRect(ctx, x + w * 0.64, y + h * 0.30, w * 0.06, h * 0.10, C.red)
    -- 纸上文字行
    FillRect(ctx, x + w * 0.20, y + h * 0.34, w * 0.22, h * 0.05, C.greyLight)
    FillRect(ctx, x + w * 0.20, y + h * 0.46, w * 0.18, h * 0.05, C.greyLight)
end

--- 墙面展示格通用壳：黄盒 + 内阴影边
local function CubeShell(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, C.lemon)
    FillRect(ctx, x + w * 0.08, y + h * 0.08, w * 0.84, h * 0.84, C.lemonDark)
    FillRect(ctx, x + w * 0.14, y + h * 0.14, w * 0.72, h * 0.72, C.lemon)
end

local function DrawCubeHeadphones(ctx, x, y, w, h)
    CubeShell(ctx, x, y, w, h)
    local cx, cy, s = x + w * 0.5, y + h * 0.52, w * 0.5
    -- 头梁：倒 U（三段矩形）
    FillRect(ctx, cx - s * 0.42, cy - s * 0.42, s * 0.84, s * 0.18, C.greyDark)
    FillRect(ctx, cx - s * 0.42, cy - s * 0.42, s * 0.16, s * 0.62, C.greyDark)
    FillRect(ctx, cx + s * 0.26, cy - s * 0.42, s * 0.16, s * 0.62, C.greyDark)
    -- 耳罩
    FillRect(ctx, cx - s * 0.50, cy + s * 0.08, s * 0.26, s * 0.30, C.black)
    FillRect(ctx, cx + s * 0.24, cy + s * 0.08, s * 0.26, s * 0.30, C.black)
end

local function DrawCubeKeyboard(ctx, x, y, w, h)
    CubeShell(ctx, x, y, w, h)
    local kx, ky, kw, kh = x + w * 0.18, y + h * 0.38, w * 0.64, h * 0.30
    FillRect(ctx, kx, ky, kw, kh, C.black)
    -- 白键缝
    for i = 1, 5 do
        FillRect(ctx, kx + kw * i / 6, ky + kh * 0.45, math.max(1, kw * 0.03), kh * 0.55, C.white)
    end
    -- 黑键
    for i = 0, 4 do
        FillRect(ctx, kx + kw * (0.10 + i * 0.20), ky, kw * 0.08, kh * 0.45, C.greyDark)
    end
end

local function DrawCubeMusic(ctx, x, y, w, h)
    CubeShell(ctx, x, y, w, h)
    local cx, cy = x + w * 0.5, y + h * 0.5
    local s = w * 0.42
    -- 双音符：两根符干 + 顶部符杠 + 符头
    FillRect(ctx, cx - s * 0.40, cy - s * 0.50, s * 0.14, s * 0.90, C.black)
    FillRect(ctx, cx + s * 0.26, cy - s * 0.62, s * 0.14, s * 0.90, C.black)
    FillRect(ctx, cx - s * 0.40, cy - s * 0.62, s * 0.80, s * 0.18, C.black)
    FillRect(ctx, cx - s * 0.62, cy + s * 0.28, s * 0.36, s * 0.26, C.black)
    FillRect(ctx, cx + s * 0.04, cy + s * 0.16, s * 0.36, s * 0.26, C.black)
end

local function DrawCubeTrophy(ctx, x, y, w, h)
    CubeShell(ctx, x, y, w, h)
    local cx, cy = x + w * 0.5, y + h * 0.5
    local s = w * 0.44
    -- 杯身 + 双耳 + 杯柱 + 底座
    FillRect(ctx, cx - s * 0.40, cy - s * 0.55, s * 0.80, s * 0.62, C.gold)
    FillRect(ctx, cx - s * 0.62, cy - s * 0.50, s * 0.16, s * 0.36, C.gold)
    FillRect(ctx, cx + s * 0.46, cy - s * 0.50, s * 0.16, s * 0.36, C.gold)
    FillRect(ctx, cx - s * 0.12, cy + s * 0.07, s * 0.24, s * 0.28, C.gold)
    FillRect(ctx, cx - s * 0.34, cy + s * 0.35, s * 0.68, s * 0.20, C.lemonDark)
    -- 杯身高光
    FillRect(ctx, cx - s * 0.26, cy - s * 0.44, s * 0.14, s * 0.36, C.white)
end

local function DrawCubeScore(ctx, x, y, w, h)
    CubeShell(ctx, x, y, w, h)
    local px, py, pw, ph = x + w * 0.22, y + h * 0.22, w * 0.56, h * 0.56
    FillRect(ctx, px, py, pw, ph, C.paper)
    -- 五线谱
    for i = 0, 3 do
        FillRect(ctx, px + pw * 0.10, py + ph * (0.22 + i * 0.18), pw * 0.80, math.max(1, ph * 0.04), C.greyDark)
    end
    -- 音符点
    FillRect(ctx, px + pw * 0.24, py + ph * 0.50, pw * 0.16, ph * 0.14, C.black)
    FillRect(ctx, px + pw * 0.56, py + ph * 0.32, pw * 0.16, ph * 0.14, C.black)
end

local function DrawCubeCamera(ctx, x, y, w, h)
    CubeShell(ctx, x, y, w, h)
    local bx, by, bw, bh = x + w * 0.20, y + h * 0.34, w * 0.60, h * 0.36
    FillRect(ctx, bx, by, bw, bh, C.grey)
    FillRect(ctx, bx + bw * 0.10, by - bh * 0.24, bw * 0.28, bh * 0.24, C.greyDark)
    -- 镜头
    FillRect(ctx, bx + bw * 0.52, by + bh * 0.16, bw * 0.34, bh * 0.62, C.black)
    FillRect(ctx, bx + bw * 0.60, by + bh * 0.30, bw * 0.16, bh * 0.30, C.greyLight)
    -- 快门
    FillRect(ctx, bx + bw * 0.12, by + bh * 0.18, bw * 0.14, bh * 0.16, C.white)
end

local function DrawCubeMicstand(ctx, x, y, w, h)
    CubeShell(ctx, x, y, w, h)
    local cx, cy = x + w * 0.5, y + h * 0.5
    local s = w * 0.5
    -- 立杆 + 斜杆 + 话筒头
    FillRect(ctx, cx - s * 0.06, cy - s * 0.20, s * 0.12, s * 0.85, C.black)
    FillRect(ctx, cx - s * 0.44, cy + s * 0.62, s * 0.88, s * 0.12, C.black)
    FillRect(ctx, cx - s * 0.40, cy - s * 0.55, s * 0.55, s * 0.12, C.black)
    FillRect(ctx, cx - s * 0.52, cy - s * 0.72, s * 0.26, s * 0.26, C.greyDark)
end

local function DrawCubeCamcorder(ctx, x, y, w, h)
    CubeShell(ctx, x, y, w, h)
    local bx, by, bw, bh = x + w * 0.20, y + h * 0.36, w * 0.52, h * 0.34
    FillRect(ctx, bx, by, bw, bh, C.green)
    -- 侧翻屏 + 镜头筒
    FillRect(ctx, bx - bw * 0.24, by + bh * 0.12, bw * 0.20, bh * 0.66, C.greyDark)
    FillRect(ctx, bx + bw * 1.04, by + bh * 0.18, bw * 0.30, bh * 0.52, C.black)
    -- 顶部提手
    FillRect(ctx, bx + bw * 0.16, by - bh * 0.30, bw * 0.52, bh * 0.22, C.greyDark)
end

local function DrawMicHand(ctx, x, y, w, h)
    -- 话筒头（方块化的圆：三层矩形）+ 黑柄 + 红点
    local cx = x + w * 0.5
    FillRect(ctx, cx - w * 0.30, y, w * 0.60, h * 0.22, C.greyDark)
    FillRect(ctx, cx - w * 0.38, y + h * 0.06, w * 0.76, h * 0.14, C.greyDark)
    FillRect(ctx, cx - w * 0.30, y + h * 0.20, w * 0.60, h * 0.06, C.black)
    FillRect(ctx, cx - w * 0.16, y + h * 0.26, w * 0.32, h * 0.68, C.black)
    FillRect(ctx, cx - w * 0.06, y + h * 0.34, w * 0.12, h * 0.10, C.red)
end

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

local DRAWERS = {
    poster_lumen = DrawPoster,
    board_cork = DrawCorkBoard,
    cube_headphones = DrawCubeHeadphones,
    cube_keyboard = DrawCubeKeyboard,
    cube_music = DrawCubeMusic,
    cube_trophy = DrawCubeTrophy,
    cube_score = DrawCubeScore,
    cube_camera = DrawCubeCamera,
    cube_micstand = DrawCubeMicstand,
    cube_camcorder = DrawCubeCamcorder,
    mic_hand = DrawMicHand,
    floor_set = DrawFloorSet,
    floor_plant = DrawFloorPlant,
}

--- 在 (x, y, w, h) 矩形内程序化绘制指定装饰
function Decor.Draw(ctx, fontId, itemId, x, y, w, h)
    local fn = DRAWERS[itemId]
    if not fn then return end
    if itemId == "poster_lumen" then
        fn(ctx, fontId, x, y, w, h)
    else
        fn(ctx, x, y, w, h)
    end
end

return Decor
