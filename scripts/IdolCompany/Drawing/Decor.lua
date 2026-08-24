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
    -- 无文字舞台海报：灯光、剪影和徽记承担视觉中心。
    FillRect(ctx, x, y, w, h * 0.66, C.navyDeep)
    FillRect(ctx, x, y + h * 0.66, w, h * 0.34, C.crowd)
    FillRect(ctx, x, y, w, h * 0.05, C.black)
    for i = 0, 3 do
        local lx = x + w * (0.12 + i * 0.25)
        FillRect(ctx, lx, y + h * 0.05, w * 0.10, h * 0.05, C.greyDark)
        Tri(ctx, lx + w * 0.05, y + h * 0.10, lx - w * 0.09, y + h * 0.44, lx + w * 0.19, y + h * 0.44,
            (i % 2 == 0) and C.beam or { 245, 190, 215, 180 })
    end
    -- 中央偶像剪影：头、躯干、双臂与舞台台面。
    FillRect(ctx, x + w * 0.44, y + h * 0.25, w * 0.12, h * 0.12, C.pink)
    FillRect(ctx, x + w * 0.40, y + h * 0.37, w * 0.20, h * 0.20, C.pink)
    FillRect(ctx, x + w * 0.27, y + h * 0.40, w * 0.14, h * 0.06, C.pink)
    FillRect(ctx, x + w * 0.59, y + h * 0.34, w * 0.14, h * 0.06, C.pink)
    Star(ctx, x + w * 0.50, y + h * 0.20, w * 0.12, C.lemon)
    Star(ctx, x + w * 0.50, y + h * 0.20, w * 0.06, C.white)
    FillRect(ctx, x + w * 0.20, y + h * 0.57, w * 0.60, h * 0.09, C.lavender)
    FillRect(ctx, x + w * 0.16, y + h * 0.66, w * 0.68, h * 0.05, C.orange)
    for i = 0, 7 do
        local hx = x + w * (0.03 + i * 0.125)
        FillRect(ctx, hx, y + h * (0.78 + (i % 2) * 0.08), w * 0.08, h * 0.12, C.black)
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

local function DrawCubeLightstick(ctx, x, y, w, h)
    CubeShell(ctx, x, y, w, h)
    local sx = w * 0.18
    local sw = w * 0.15
    local stems = { C.pink, C.teal, C.lavender }
    for i, color in ipairs(stems) do
        local px = x + sx + (i - 1) * w * 0.25
        FillRect(ctx, px, y + h * 0.38, sw, h * 0.36, color)
        Star(ctx, px + sw * 0.5, y + h * 0.30, w * 0.10, C.white)
        Star(ctx, px + sw * 0.5, y + h * 0.30, w * 0.06, color)
    end
    FillRect(ctx, x + w * 0.18, y + h * 0.76, w * 0.64, h * 0.06, C.greyDark)
end

local function DrawCubeAlbum(ctx, x, y, w, h)
    CubeShell(ctx, x, y, w, h)
    local ax, ay, aw, ah = x + w * 0.24, y + h * 0.24, w * 0.52, h * 0.54
    FillRect(ctx, ax, ay, aw, ah, C.navyDeep)
    FillRect(ctx, ax + aw * 0.12, ay + ah * 0.12, aw * 0.76, ah * 0.22, C.pink)
    FillRect(ctx, ax + aw * 0.12, ay + ah * 0.42, aw * 0.48, ah * 0.12, C.teal)
    FillRect(ctx, ax + aw * 0.68, ay + ah * 0.56, aw * 0.16, ah * 0.16, C.gold)
    FillRect(ctx, ax + aw * 0.16, ay + ah * 0.72, aw * 0.56, ah * 0.05, C.white)
end

local function DrawComebackBoard(ctx, x, y, w, h)
    -- 回归行程板：照片、贴纸、唱片与节点图钉取代所有文字行。
    FillRect(ctx, x, y, w, h, C.wood)
    FillRect(ctx, x + w * 0.06, y + h * 0.10, w * 0.88, h * 0.80, C.cork)
    -- 三张错位素材卡
    FillRect(ctx, x + w * 0.16, y + h * 0.24, w * 0.28, h * 0.38, C.paper)
    FillRect(ctx, x + w * 0.21, y + h * 0.30, w * 0.18, h * 0.16, C.pink)
    Star(ctx, x + w * 0.30, y + h * 0.38, w * 0.05, C.white)
    FillRect(ctx, x + w * 0.52, y + h * 0.18, w * 0.22, h * 0.30, C.teal)
    FillRect(ctx, x + w * 0.57, y + h * 0.24, w * 0.12, h * 0.12, C.navyDeep)
    FillRect(ctx, x + w * 0.60, y + h * 0.27, w * 0.06, h * 0.06, C.lavender)
    FillRect(ctx, x + w * 0.50, y + h * 0.56, w * 0.26, h * 0.22, C.lemon)
    FillRect(ctx, x + w * 0.57, y + h * 0.60, w * 0.12, h * 0.12, C.black)
    FillRect(ctx, x + w * 0.60, y + h * 0.63, w * 0.06, h * 0.06, C.pink)
    -- 红色图钉和粉色胶带。
    for _, pin in ipairs({ { 0.20, 0.18 }, { 0.68, 0.14 }, { 0.72, 0.52 } }) do
        FillRect(ctx, x + w * pin[1], y + h * pin[2], w * 0.05, h * 0.08, C.red)
        FillRect(ctx, x + w * pin[1] + w * 0.015, y + h * pin[2] - h * 0.025, w * 0.02, h * 0.03, C.white)
    end
    FillRect(ctx, x + w * 0.28, y + h * 0.68, w * 0.18, h * 0.06, C.pink)
end

local function DrawGoldRecord(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, C.outline)
    FillRect(ctx, x + w * 0.08, y + h * 0.08, w * 0.84, h * 0.84, C.gold)
    -- 阶梯式唱片轮廓：以方形同心层保持现有硬边像素风。
    FillRect(ctx, x + w * 0.20, y + h * 0.20, w * 0.60, h * 0.60, C.navyDeep)
    FillRect(ctx, x + w * 0.28, y + h * 0.28, w * 0.44, h * 0.44, C.black)
    FillRect(ctx, x + w * 0.39, y + h * 0.39, w * 0.22, h * 0.22, C.pink)
    FillRect(ctx, x + w * 0.45, y + h * 0.45, w * 0.10, h * 0.10, C.white)
    FillRect(ctx, x + w * 0.16, y + h * 0.78, w * 0.68, h * 0.06, C.lemonDark)
end

local function DrawPracticeMirror(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, C.greyDark)
    FillRect(ctx, x + w * 0.08, y + h * 0.06, w * 0.84, h * 0.82, C.greyLight)
    FillRect(ctx, x + w * 0.16, y + h * 0.14, w * 0.16, h * 0.58, { 205, 235, 235, 255 })
    FillRect(ctx, x + w * 0.40, y + h * 0.12, w * 0.12, h * 0.42, C.white)
    FillRect(ctx, x + w * 0.64, y + h * 0.22, w * 0.16, h * 0.52, { 180, 220, 225, 255 })
    FillRect(ctx, x, y + h * 0.88, w, h * 0.12, C.lavender)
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

local function DrawAwardRibbons(ctx, x, y, w, h)
    -- 一枚主奖章与两条宽缎带尾，作为单一荣誉焦点。
    FillRect(ctx, x + w * 0.28, y + h * 0.12, w * 0.16, h * 0.46, C.pink)
    FillRect(ctx, x + w * 0.56, y + h * 0.12, w * 0.16, h * 0.46, C.lavender)
    Tri(ctx, x + w * 0.28, y + h * 0.58, x + w * 0.36, y + h * 0.76, x + w * 0.44, y + h * 0.58, C.pink)
    Tri(ctx, x + w * 0.56, y + h * 0.58, x + w * 0.64, y + h * 0.76, x + w * 0.72, y + h * 0.58, C.lavender)
    Star(ctx, x + w * 0.50, y + h * 0.54, w * 0.19, C.gold)
    Star(ctx, x + w * 0.50, y + h * 0.54, w * 0.10, C.navyDeep)
    Star(ctx, x + w * 0.50, y + h * 0.54, w * 0.045, C.white)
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
    -- 回归节点以彩色阶段旗和连接轨道呈现，不再像表格进度条。
    FillRect(ctx, x + w * 0.08, y + h * 0.52, w * 0.84, h * 0.045, C.navyDeep)
    local nodes = {
        { 0.12, 0.34, C.pink }, { 0.33, 0.56, C.teal }, { 0.56, 0.24, C.lemon }, { 0.78, 0.48, C.lavender },
    }
    for i, node in ipairs(nodes) do
        local px, py = x + w * node[1], y + h * node[2]
        FillRect(ctx, px, py, w * 0.12, h * 0.18, node[3])
        Star(ctx, px + w * 0.06, py + h * 0.09, w * 0.035, C.white)
        FillRect(ctx, px + w * 0.045, py + h * 0.18, w * 0.03, math.max(2, y + h * 0.54 - (py + h * 0.18)), node[3])
        if i == 4 then Tri(ctx, px + w * 0.12, py, px + w * 0.19, py + h * 0.09, px + w * 0.12, py + h * 0.18, C.gold) end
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
    local colors = { C.pink, C.teal, C.lemon }
    for i, color in ipairs(colors) do
        local px = x + w * (0.08 + (i - 1) * 0.31)
        FillRect(ctx, px, y + h * (0.20 + (i % 2) * 0.16), w * 0.20, h * 0.20, color)
        FillRect(ctx, px + w * 0.20, y + h * 0.34, w * 0.08, h * 0.05, C.greyDark)
        FillRect(ctx, px + w * 0.08, y + h * 0.70, w * 0.05, h * 0.08, C.greyDark)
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
    local colors = { C.pink, C.gold, C.lavender }
    for i, color in ipairs(colors) do
        local cx = x + w * (0.16 + (i - 1) * 0.31)
        FillRect(ctx, cx, y + h * 0.12, w * 0.16, h * 0.42, color)
        FillRect(ctx, cx + w * 0.03, y + h * 0.50, w * 0.10, h * 0.16, color)
        Tri(ctx, cx, y + h * 0.66, cx + w * 0.08, y + h * 0.80, cx + w * 0.16, y + h * 0.66, color)
        Star(ctx, cx + w * 0.08, y + h * 0.83, w * 0.065, C.navyDeep)
        Star(ctx, cx + w * 0.08, y + h * 0.83, w * 0.030, C.white)
    end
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
    -- 中心星徽与外围技能徽记，减少流程图的文本感。
    FillRect(ctx, x + w * 0.22, y + h * 0.46, w * 0.18, h * 0.04, C.greyDark)
    FillRect(ctx, x + w * 0.54, y + h * 0.46, w * 0.18, h * 0.04, C.greyDark)
    FillRect(ctx, x + w * 0.48, y + h * 0.26, w * 0.04, h * 0.16, C.greyDark)
    FillRect(ctx, x + w * 0.48, y + h * 0.58, w * 0.04, h * 0.16, C.greyDark)
    Star(ctx, x + w * 0.50, y + h * 0.50, w * 0.12, C.gold)
    Star(ctx, x + w * 0.50, y + h * 0.50, w * 0.055, C.white)
    local nodes = { { 0.12, 0.40, C.pink }, { 0.76, 0.40, C.teal }, { 0.44, 0.10, C.lavender }, { 0.44, 0.72, C.orange } }
    for _, node in ipairs(nodes) do
        FillRect(ctx, x + w * node[1], y + h * node[2], w * 0.14, h * 0.14, node[3])
        Star(ctx, x + w * (node[1] + 0.07), y + h * (node[2] + 0.07), w * 0.035, C.white)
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
    -- 窗边枝叶墙饰：一根斜枝与两组叶片，替换原有吊顶构图。
    Tri(ctx, x + w * 0.10, y + h * 0.78, x + w * 0.18, y + h * 0.78, x + w * 0.78, y + h * 0.16, C.wood)
    local leaves = {
        { 0.26, 0.56, C.leaf }, { 0.38, 0.44, C.leafDark }, { 0.50, 0.34, C.leaf },
        { 0.62, 0.24, C.leafDark }, { 0.32, 0.68, C.teal }, { 0.70, 0.40, C.teal },
    }
    for _, leaf in ipairs(leaves) do
        local px, py = x + w * leaf[1], y + h * leaf[2]
        FillRect(ctx, px, py, w * 0.13, h * 0.09, leaf[3])
        FillRect(ctx, px + w * 0.04, py - h * 0.04, w * 0.06, h * 0.04, leaf[3])
    end
    Star(ctx, x + w * 0.80, y + h * 0.18, w * 0.045, C.lemon)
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
    -- 温暖办公室木饰面：交错竖板、木芯与浅色拼接条。
    FillRect(ctx, x, y, w, h, { 218, 174, 124, 255 })
    local cols = math.max(4, math.floor(w / 52))
    for c = 0, cols - 1 do
        local px = x + w * c / cols
        local tone = (c % 2 == 0) and { 230, 188, 138, 255 } or { 202, 154, 108, 255 }
        FillRect(ctx, px + 1, y, w / cols - 2, h, tone)
        FillRect(ctx, px + w / cols * 0.18, y + h * 0.16, w / cols * 0.16, h * 0.06, { 184, 136, 94, 255 })
        FillRect(ctx, px + w / cols * 0.58, y + h * 0.66, w / cols * 0.20, h * 0.05, { 184, 136, 94, 255 })
        if c % 3 == 0 then FillRect(ctx, px + w / cols * 0.42, y + h * 0.34, w / cols * 0.10, h * 0.12, C.lemonDark) end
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
    -- 练习室墙纸收束为两条宽节奏带和三枚固定拍点。
    FillRect(ctx, x, y, w, h, { 224, 238, 230, 255 })
    FillRect(ctx, x, y + h * 0.24, w, h * 0.14, C.pink)
    FillRect(ctx, x, y + h * 0.62, w, h * 0.14, C.teal)
    for _, px in ipairs({ 0.20, 0.50, 0.80 }) do
        Star(ctx, x + w * px, y + h * 0.31, math.min(w, h) * 0.038, C.white)
        Star(ctx, x + w * px, y + h * 0.69, math.min(w, h) * 0.038, C.lemon)
    end
end

local function DrawWallpaperStudioWave(ctx, x, y, w, h)
    -- 声波暗纹收束为一条主波形和两枚节拍灯。
    FillRect(ctx, x, y, w, h, C.navyDeep)
    local points = { 0.20, 0.48, 0.32, 0.66, 0.38, 0.54 }
    for i = 1, #points do
        local px = x + w * (0.10 + (i - 1) * 0.15)
        local ph = h * points[i]
        FillRect(ctx, px, y + h * 0.50 - ph * 0.50, w * 0.08, ph, C.teal)
        if i < #points then FillRect(ctx, px + w * 0.07, y + h * 0.48, w * 0.10, h * 0.04, C.teal) end
    end
    Star(ctx, x + w * 0.16, y + h * 0.16, math.min(w, h) * 0.045, C.lavender)
    Star(ctx, x + w * 0.84, y + h * 0.78, math.min(w, h) * 0.045, C.pink)
end

local function DrawWallpaperClassroomNote(ctx, x, y, w, h)
    -- 教学室墙纸仅保留三张大课程卡，图标统一、留白充足。
    FillRect(ctx, x, y, w, h, { 240, 236, 210, 255 })
    local cards = { { 0.12, C.pink, "star" }, { 0.41, C.teal, "note" }, { 0.70, C.lemon, "plus" } }
    for _, card in ipairs(cards) do
        local px = x + w * card[1]
        FillRect(ctx, px, y + h * 0.28, w * 0.18, h * 0.42, card[2])
        if card[3] == "star" then
            Star(ctx, px + w * 0.09, y + h * 0.49, w * 0.055, C.white)
        elseif card[3] == "note" then
            FillRect(ctx, px + w * 0.08, y + h * 0.38, w * 0.04, h * 0.17, C.white)
            FillRect(ctx, px + w * 0.04, y + h * 0.54, w * 0.12, h * 0.05, C.white)
        else
            FillRect(ctx, px + w * 0.05, y + h * 0.47, w * 0.08, h * 0.05, C.white)
            FillRect(ctx, px + w * 0.075, y + h * 0.41, w * 0.03, h * 0.17, C.white)
        end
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
    -- 简洁宽木板：仅三行错缝与单一木芯，不再叠加碎细节。
    FillRect(ctx, x, y, w, h, { 195, 145, 98, 255 })
    for row = 0, 2 do
        local py = y + h * row / 3
        local offset = (row % 2) * 0.18
        for col = -1, 3 do
            local px = x + w * (col * 0.34 + offset)
            local tone = ((row + col) % 2 == 0) and { 220, 169, 115, 255 } or { 181, 128, 85, 255 }
            FillRect(ctx, px + 1, py + 1, w * 0.32 - 2, h / 3 - 2, tone)
            FillRect(ctx, px + w * 0.11, py + h * 0.16, w * 0.08, h * 0.025, { 150, 102, 68, 255 })
        end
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
    -- 办公室拼色地砖：六块低饱和大砖，配色从冷灰改为暖木与薄荷。
    FillRect(ctx, x, y, w, h, { 222, 214, 200, 255 })
    local colors = { { 226, 188, 164, 255 }, { 192, 214, 202, 255 }, { 232, 210, 150, 255 } }
    for row = 0, 1 do
        for col = 0, 2 do
            local px, py = x + w * col / 3, y + h * row / 2
            FillRect(ctx, px + 2, py + 2, w / 3 - 4, h / 2 - 4, colors[((row * 3 + col) % #colors) + 1])
        end
    end
end

local function DrawFloorPracticeMarks(ctx, x, y, w, h)
    -- 舞步地胶：中线、落点和转向箭头组成，避免零散色块。
    FillRect(ctx, x, y, w, h, { 70, 72, 88, 255 })
    FillRect(ctx, x + w * 0.48, y, w * 0.04, h, { 210, 212, 225, 190 })
    local marks = {
        { 0.18, 0.22, C.pink }, { 0.68, 0.36, C.teal }, { 0.20, 0.62, C.lemon }, { 0.66, 0.72, C.lavender },
    }
    for _, mark in ipairs(marks) do
        FillRect(ctx, x + w * mark[1], y + h * mark[2], w * 0.12, h * 0.16, mark[3])
        FillRect(ctx, x + w * (mark[1] + 0.04), y + h * (mark[2] + 0.04), w * 0.04, h * 0.08, C.white)
    end
    Tri(ctx, x + w * 0.44, y + h * 0.16, x + w * 0.56, y + h * 0.16, x + w * 0.50, y + h * 0.28, C.orange)
end

local function DrawFloorStudioCable(ctx, x, y, w, h)
    -- 线路导轨地面收束为一条 S 形主线与两个端口。
    FillRect(ctx, x, y, w, h, { 58, 60, 76, 255 })
    FillRect(ctx, x + w * 0.14, y + h * 0.24, w * 0.32, h * 0.07, C.teal)
    FillRect(ctx, x + w * 0.40, y + h * 0.24, w * 0.07, h * 0.46, C.teal)
    FillRect(ctx, x + w * 0.40, y + h * 0.64, w * 0.34, h * 0.07, C.teal)
    FillRect(ctx, x + w * 0.12, y + h * 0.17, w * 0.13, h * 0.20, C.greyDark)
    FillRect(ctx, x + w * 0.70, y + h * 0.57, w * 0.14, h * 0.20, C.greyDark)
    Star(ctx, x + w * 0.19, y + h * 0.27, w * 0.035, C.pink)
    Star(ctx, x + w * 0.77, y + h * 0.67, w * 0.035, C.lavender)
end

local function DrawFloorClassroomBlocks(ctx, x, y, w, h)
    -- 课程地砖化为四块大拼图砖，中心一枚星标即可。
    FillRect(ctx, x, y, w, h, { 222, 230, 220, 255 })
    local tiles = {
        { 0.08, 0.12, C.pink }, { 0.52, 0.12, C.teal }, { 0.08, 0.54, C.lavender }, { 0.52, 0.54, C.lemon },
    }
    for _, tile in ipairs(tiles) do
        FillRect(ctx, x + w * tile[1], y + h * tile[2], w * 0.34, h * 0.28, tile[3])
    end
    Star(ctx, x + w * 0.50, y + h * 0.50, math.min(w, h) * 0.075, C.white)
end

local function DrawFloorLoungeRug(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, h, { 220, 202, 220, 255 })
    FillRect(ctx, x + w * 0.08, y + h * 0.12, w * 0.84, h * 0.76, C.lavender)
    local colors = { C.pink, C.teal, C.lemon, C.white }
    for i, color in ipairs(colors) do
        FillRect(ctx, x + w * (0.16 + (i - 1) * 0.18), y + h * (0.34 + (i % 2) * 0.16), w * 0.12, h * 0.14, color)
    end
end

local DRAWERS = {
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
    cube_lightstick = DrawCubeLightstick,
    cube_album = DrawCubeAlbum,
    board_comeback = DrawComebackBoard,
    gold_record = DrawGoldRecord,
    mirror_practice = DrawPracticeMirror,
    mic_hand = DrawMicHand,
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
