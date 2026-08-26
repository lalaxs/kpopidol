--[[
  Drawing/DecorExtra.lua — 第二批房间装饰的程序化绘制

  视觉语言：扁平方块硬边像素风，全部用 Common.FillRect 绘制。

  设计规则（v4）：
    · 墙纸 = 底色 + 错落分布的主题小图案（云朵/小花/卡片/信号灯等），
      参考休息室「云朵午后墙纸」的图案化风格；不使用条纹、
      细条纹、几何纹理或横向大色带；
    · 地板 = 与同房间墙纸保持明度/色相对比（墙浅则地深、墙暖则地冷），
      保证墙地分界线清晰；
    · 摆件 = 简洁可辨识的结构轮廓（靠背+座垫、表盘+刻度+指针、
      杯身+杯脚+底座），不用抽象方块堆叠。

  色调：「奶油陶土·莫兰迪」大地色系：
    cream/creamLt 奶油底 · terra/terraDk 陶土 · olive/oliveDk 橄榄
    misty/mistyDk 雾蓝 · cocoa/cocoaLt 深咖 · mustard 芥末 · sand/clay 沙土

  统一规则：
    · 墙摆设：深咖细边（2px 轻装裱），内容物自画衬底
    · 地摆设：主体轮廓 + 底部 3px 投影线
  通过 ExtraDecor.Drawers 表暴露绘制函数，由 Decor.lua 合并进 DRAWERS。
]]

local Common = require("IdolCompany.Drawing.Common")

local FillRect = Common.FillRect

-- ===== 新色调：奶油陶土·莫兰迪大地色系 =====
local C = {
    cream   = { 242, 234, 220, 255 },  -- 奶油底
    creamLt = { 250, 246, 238, 255 },  -- 米白高亮
    sand    = { 216, 198, 170, 255 },  -- 沙色
    sandDk  = { 186, 164, 134, 255 },  -- 深沙
    clay    = { 170, 140, 118, 255 },  -- 黏土
    clayLt  = { 200, 172, 148, 255 },  -- 浅黏土
    terra   = { 192, 120, 88, 255 },   -- 陶土橘
    terraDk = { 156, 94, 66, 255 },    -- 深陶土
    olive   = { 132, 140, 100, 255 },  -- 橄榄绿
    oliveDk = { 102, 110, 76, 255 },   -- 深橄榄
    misty   = { 124, 152, 170, 255 },  -- 雾霾蓝
    mistyDk = { 94, 120, 140, 255 },   -- 深雾蓝
    cocoa   = { 110, 86, 68, 255 },    -- 深咖
    cocoaLt = { 148, 122, 100, 255 },  -- 浅咖
    mustard = { 214, 176, 96, 255 },   -- 芥末黄
}

--- 墙摆设轻装裱：深咖细边
local function Mat(ctx, x, y, w, h)
    FillRect(ctx, x, y, w, 2, C.cocoa)
    FillRect(ctx, x, y + h - 2, w, 2, C.cocoa)
    FillRect(ctx, x, y, 2, h, C.cocoa)
    FillRect(ctx, x + w - 2, y, 2, h, C.cocoa)
end

--- 地摆设底部投影线
local function GroundShadow(ctx, x, y, w, h)
    FillRect(ctx, x, y + h - 3, w, 3, C.cocoa)
end

-- ===== 墙纸（细密纹理，无横向大色带） =====

local function DrawWallpaperLinen(ctx, x, y, w, h)
    -- 亚麻暖墙：奶油底 + 错落深沙色节点（布料肌理点缀）。
    FillRect(ctx, x, y, w, h, C.cream)
    local cols = math.max(4, math.floor(w / 42))
    local rows = math.max(3, math.floor(h / 42))
    for row = 0, rows - 1 do
        for col = 0, cols - 1 do
            if (col + row) % 2 == 0 then
                local px = x + w * (col + 0.5) / cols + ((col * 5) % 6) - 3
                local py = y + h * (row + 0.5) / rows + ((row * 7) % 6) - 3
                FillRect(ctx, px, py, 5, 5, C.sandDk)
            end
        end
    end
end

local function DrawWallpaperIvoryPanel(ctx, x, y, w, h)
    -- 象牙拼板：米白底 + 错落沙色菱形徽章（中心奶油点）。
    FillRect(ctx, x, y, w, h, C.creamLt)
    local cols = math.max(4, math.floor(w / 48))
    local rows = math.max(3, math.floor(h / 48))
    for row = 0, rows - 1 do
        for col = 0, cols - 1 do
            if (col + row) % 3 == 0 then
                local px = x + w * (col + 0.5) / cols
                local py = y + h * (row + 0.5) / rows
                FillRect(ctx, px - 5, py - 5, 10, 10, C.sand)
                FillRect(ctx, px - 2, py - 2, 4, 4, C.cream)
            end
        end
    end
end

local function DrawWallpaperSkyband(ctx, x, y, w, h)
    -- 晨空墙：浅雾蓝底 + 三朵错落白色小云（参考云朵墙纸）。
    FillRect(ctx, x, y, w, h, { 200, 220, 234, 255 })
    local clouds = { { 0.16, 0.20, 0.22 }, { 0.54, 0.46, 0.17 }, { 0.78, 0.14, 0.15 } }
    for _, cl in ipairs(clouds) do
        local px = x + w * cl[1]
        local py = y + h * cl[2]
        local cw = w * cl[3]
        FillRect(ctx, px, py, cw, h * 0.07, C.creamLt)
        FillRect(ctx, px + cw * 0.12, py - h * 0.045, cw * 0.40, h * 0.05, C.creamLt)
        FillRect(ctx, px + cw * 0.55, py - h * 0.03, cw * 0.28, h * 0.04, C.creamLt)
    end
end

local function DrawWallpaperCarbon(ctx, x, y, w, h)
    -- 炭黑墙：深咖底 + 错落指示灯色块（录音设备信号灯）。
    FillRect(ctx, x, y, w, h, C.cocoa)
    local dots = {
        { 0.14, 0.20, C.mustard }, { 0.36, 0.38, C.terra }, { 0.60, 0.18, C.mustard },
        { 0.82, 0.44, C.terra }, { 0.24, 0.64, C.misty }, { 0.52, 0.72, C.mustard }, { 0.78, 0.70, C.terra },
    }
    for _, d in ipairs(dots) do
        FillRect(ctx, x + w * d[1], y + h * d[2], w * 0.05, h * 0.05, d[3])
    end
end

local function DrawWallpaperCreamBoard(ctx, x, y, w, h)
    -- 米白课堂墙：奶油底 + 错落彩色卡片（便利贴带翻角）。
    FillRect(ctx, x, y, w, h, C.cream)
    local cards = {
        { 0.12, 0.20, C.olive }, { 0.38, 0.46, C.terra }, { 0.66, 0.22, C.mustard },
        { 0.26, 0.70, C.misty }, { 0.58, 0.66, C.olive }, { 0.84, 0.56, C.terra },
    }
    for _, cd in ipairs(cards) do
        FillRect(ctx, x + w * cd[1], y + h * cd[2], w * 0.12, h * 0.08, cd[3])
        FillRect(ctx, x + w * cd[1] + w * 0.02, y + h * cd[2] - h * 0.03, w * 0.04, h * 0.03, C.creamLt)
    end
end

local function DrawWallpaperPeach(ctx, x, y, w, h)
    -- 蜜桃墙：淡陶土底 + 错落白色小花（十字花瓣 + 芥末花心）。
    FillRect(ctx, x, y, w, h, { 238, 208, 184, 255 })
    local cols = math.max(4, math.floor(w / 44))
    local rows = math.max(3, math.floor(h / 44))
    for row = 0, rows - 1 do
        for col = 0, cols - 1 do
            if (col + row) % 2 == 0 then
                local px = x + w * (col + 0.5) / cols
                local py = y + h * (row + 0.5) / rows
                FillRect(ctx, px - 5, py - 2, 10, 4, C.creamLt)
                FillRect(ctx, px - 2, py - 5, 4, 10, C.creamLt)
                FillRect(ctx, px - 2, py - 2, 4, 4, C.mustard)
            end
        end
    end
end

-- ===== 地面（与墙纸明度/色相对比，分界清晰） =====

local function DrawFloorSand(ctx, x, y, w, h)
    -- 沙色地胶：中深沙整铺 + 底部深沙带（配浅奶油墙形成对比）。
    FillRect(ctx, x, y, w, h, { 198, 178, 148, 255 })
    FillRect(ctx, x, y + h * 0.88, w, h * 0.12, C.sandDk)
end

local function DrawFloorSpring(ctx, x, y, w, h)
    -- 弹性地胶：深雾蓝整铺 + 两条米白分区线（配亮晨空墙形成对比）。
    FillRect(ctx, x, y, w, h, C.mistyDk)
    FillRect(ctx, x + w * 0.30, y, 2, h, C.creamLt)
    FillRect(ctx, x + w * 0.70, y, 2, h, C.creamLt)
end

local function DrawFloorDarkOak(ctx, x, y, w, h)
    -- 抛光水泥地：浅灰整铺 + 底部深灰带（配深咖炭黑墙形成对比）。
    FillRect(ctx, x, y, w, h, { 178, 182, 190, 255 })
    FillRect(ctx, x, y + h * 0.86, w, h * 0.14, { 150, 154, 164, 255 })
end

local function DrawFloorSoftmat(ctx, x, y, w, h)
    -- 软质地垫：沙色整铺 + 中央奶油软垫区 + 深沙边线（配米白格纹墙区分）。
    FillRect(ctx, x, y, w, h, C.sand)
    FillRect(ctx, x + w * 0.08, y + h * 0.14, w * 0.84, h * 0.72, { 234, 222, 200, 255 })
    FillRect(ctx, x + w * 0.08, y + h * 0.14, w * 0.84, 3, C.sandDk)
    FillRect(ctx, x + w * 0.08, y + h * 0.14, 3, h * 0.72, C.sandDk)
end

local function DrawFloorCloudRug(ctx, x, y, w, h)
    -- 雾蓝绒毯：雾蓝灰整铺 + 中央浅雾蓝云块（配蜜桃暖墙形成对比）。
    FillRect(ctx, x, y, w, h, { 150, 168, 182, 255 })
    FillRect(ctx, x + w * 0.12, y + h * 0.18, w * 0.76, h * 0.60, { 178, 194, 206, 255 })
end

local function DrawFloorArena(ctx, x, y, w, h)
    -- 竞技舞台地胶：深蓝灰整铺 + 中央陶土舞台区。
    FillRect(ctx, x, y, w, h, { 66, 74, 92, 255 })
    FillRect(ctx, x + w * 0.20, y + h * 0.24, w * 0.60, h * 0.52, C.clay)
end

-- ===== 墙面摆设（可辨识结构轮廓 + 深咖细边） =====

local function DrawWallCertificates(ctx, x, y, w, h)
    -- 荣誉证书：奶油纸面 + 芥末徽带 + 陶土印章 + 签名线。
    FillRect(ctx, x, y, w, h, C.cream)
    Mat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.10, y + h * 0.10, w * 0.80, h * 0.18, C.mustard)
    FillRect(ctx, x + w * 0.66, y + h * 0.62, w * 0.16, h * 0.16, C.terra)
    FillRect(ctx, x + w * 0.14, y + h * 0.86, w * 0.48, 3, C.cocoaLt)
end

local function DrawWallWhiteboard(ctx, x, y, w, h)
    -- 会议白板：米白板面 + 两条马克笔线 + 底部笔托。
    FillRect(ctx, x, y, w, h, C.creamLt)
    Mat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.10, y + h * 0.30, w * 0.50, 4, C.misty)
    FillRect(ctx, x + w * 0.10, y + h * 0.48, w * 0.30, 4, C.terra)
    FillRect(ctx, x + w * 0.08, y + h * 0.86, w * 0.84, h * 0.06, C.cocoaLt)
end

local function DrawWallTrophyRow(ctx, x, y, w, h)
    -- 奖杯陈列架：架板 + 三枚奖杯（杯身+杯脚+底座）。
    FillRect(ctx, x, y, w, h, C.creamLt)
    Mat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.04, y + h * 0.34, w * 0.92, 4, C.cocoaLt)
    for i = 0, 2 do
        local cx = x + w * (0.16 + i * 0.28)
        FillRect(ctx, cx, y + h * 0.06, w * 0.10, h * 0.24, C.mustard)
        FillRect(ctx, cx + w * 0.03, y + h * 0.30, w * 0.04, h * 0.04, C.mustard)
        FillRect(ctx, cx - w * 0.02, y + h * 0.34, w * 0.14, h * 0.05, C.terra)
    end
end

local function DrawWallMirrorPanel(ctx, x, y, w, h)
    -- 条形镜面：深框 + 雾蓝镜面 + 米白高光条。
    FillRect(ctx, x, y, w, h, C.mistyDk)
    Mat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.05, y + h * 0.05, w * 0.90, h * 0.90, C.misty)
    FillRect(ctx, x + w * 0.14, y + h * 0.14, w * 0.10, h * 0.36, C.creamLt)
end

local function DrawWallFoamPanel(ctx, x, y, w, h)
    -- 吸音棉墙块：深雾蓝底 + 两块大方棉块（带孔点）。
    FillRect(ctx, x, y, w, h, C.mistyDk)
    Mat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.06, y + h * 0.08, w * 0.40, h * 0.84, C.misty)
    FillRect(ctx, x + w * 0.54, y + h * 0.08, w * 0.40, h * 0.84, C.olive)
    FillRect(ctx, x + w * 0.13, y + h * 0.20, w * 0.06, h * 0.05, C.mistyDk)
    FillRect(ctx, x + w * 0.13, y + h * 0.36, w * 0.06, h * 0.05, C.mistyDk)
    FillRect(ctx, x + w * 0.61, y + h * 0.20, w * 0.06, h * 0.05, C.mistyDk)
    FillRect(ctx, x + w * 0.61, y + h * 0.36, w * 0.06, h * 0.05, C.mistyDk)
end

local function DrawWallGoldDisk(ctx, x, y, w, h)
    -- 金碟荣誉墙饰：深咖底 + 芥末唱片 + 陶土中圈 + 盘心与高光。
    FillRect(ctx, x, y, w, h, C.cocoa)
    Mat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.12, y + h * 0.12, w * 0.76, h * 0.76, C.mustard)
    FillRect(ctx, x + w * 0.30, y + h * 0.30, w * 0.40, h * 0.40, C.terra)
    FillRect(ctx, x + w * 0.44, y + h * 0.44, w * 0.12, h * 0.12, C.creamLt)
    FillRect(ctx, x + w * 0.18, y + h * 0.18, w * 0.14, h * 0.06, C.creamLt)
end

local function DrawWallBlackboardMini(ctx, x, y, w, h)
    -- 教室小黑板：木框 + 深橄榄板面 + 粉笔字 + 粉笔托。
    FillRect(ctx, x, y, w, h, C.cocoa)
    Mat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.05, y + h * 0.05, w * 0.90, h * 0.90, C.oliveDk)
    FillRect(ctx, x + w * 0.12, y + h * 0.24, w * 0.42, 5, C.creamLt)
    FillRect(ctx, x + w * 0.10, y + h * 0.88, w * 0.80, h * 0.05, C.cocoaLt)
    FillRect(ctx, x + w * 0.20, y + h * 0.81, w * 0.05, h * 0.08, C.creamLt)
end

local function DrawWallHonorBoard(ctx, x, y, w, h)
    -- 班级荣誉榜：木框 + 奶油榜面 + 标题条 + 三条名次条。
    FillRect(ctx, x, y, w, h, C.cocoa)
    Mat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.05, y + h * 0.05, w * 0.90, h * 0.90, C.cream)
    FillRect(ctx, x + w * 0.10, y + h * 0.10, w * 0.80, h * 0.07, C.cocoaLt)
    for i = 0, 2 do
        FillRect(ctx, x + w * 0.12, y + h * (0.26 + i * 0.22), w * 0.56, h * 0.09, C.terra)
    end
end

local function DrawWallHangingPlant(ctx, x, y, w, h)
    -- 吊兰挂饰：吊线 + 橄榄叶丛 + 陶土吊盆。
    FillRect(ctx, x, y, w, h, C.creamLt)
    Mat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.48, y, w * 0.03, h * 0.22, C.cocoaLt)
    FillRect(ctx, x + w * 0.14, y + h * 0.22, w * 0.72, h * 0.26, C.olive)
    FillRect(ctx, x + w * 0.24, y + h * 0.14, w * 0.28, h * 0.12, C.oliveDk)
    FillRect(ctx, x + w * 0.22, y + h * 0.44, w * 0.56, h * 0.06, C.terraDk)
    FillRect(ctx, x + w * 0.26, y + h * 0.48, w * 0.48, h * 0.32, C.terra)
end

local function DrawWallClock(ctx, x, y, w, h)
    -- 圆形挂钟：木边 + 米白表盘 + 四向刻度 + 时针分针 + 中心。
    FillRect(ctx, x, y, w, h, C.cocoa)
    Mat(ctx, x, y, w, h)
    FillRect(ctx, x + w * 0.08, y + h * 0.08, w * 0.84, h * 0.84, C.creamLt)
    FillRect(ctx, x + w * 0.48, y + h * 0.10, w * 0.04, h * 0.07, C.cocoa)
    FillRect(ctx, x + w * 0.48, y + h * 0.83, w * 0.04, h * 0.07, C.cocoa)
    FillRect(ctx, x + w * 0.10, y + h * 0.48, w * 0.07, h * 0.04, C.cocoa)
    FillRect(ctx, x + w * 0.83, y + h * 0.48, w * 0.07, h * 0.04, C.cocoa)
    FillRect(ctx, x + w * 0.49, y + h * 0.20, w * 0.04, h * 0.30, C.cocoa)
    FillRect(ctx, x + w * 0.49, y + h * 0.50, w * 0.28, h * 0.04, C.terra)
    FillRect(ctx, x + w * 0.47, y + h * 0.47, w * 0.06, h * 0.06, C.mustard)
end

-- ===== 地面摆设（可辨识结构轮廓 + 底部投影线） =====

local function DrawFloorFileCabinet(ctx, x, y, w, h)
    -- 文件柜：雾蓝柜体 + 两层抽屉 + 拉手 + 顶部小物。
    FillRect(ctx, x + w * 0.10, y + h * 0.08, w * 0.80, h * 0.84, C.misty)
    FillRect(ctx, x + w * 0.14, y + h * 0.36, w * 0.72, 3, C.mistyDk)
    FillRect(ctx, x + w * 0.14, y + h * 0.60, w * 0.72, 3, C.mistyDk)
    FillRect(ctx, x + w * 0.42, y + h * 0.20, w * 0.16, h * 0.05, C.cocoa)
    FillRect(ctx, x + w * 0.42, y + h * 0.44, w * 0.16, h * 0.05, C.cocoa)
    FillRect(ctx, x + w * 0.26, y + h * 0.04, w * 0.14, h * 0.08, C.terra)
    GroundShadow(ctx, x, y, w, h)
end

local function DrawFloorOfficeChair(ctx, x, y, w, h)
    -- 办公椅：橄榄靠背 + 座垫（L 形轮廓）+ 杆 + 底座。
    FillRect(ctx, x + w * 0.22, y + h * 0.04, w * 0.42, h * 0.40, C.olive)
    FillRect(ctx, x + w * 0.14, y + h * 0.44, w * 0.72, h * 0.18, C.olive)
    FillRect(ctx, x + w * 0.44, y + h * 0.62, w * 0.12, h * 0.22, C.cocoaLt)
    FillRect(ctx, x + w * 0.14, y + h * 0.84, w * 0.72, h * 0.06, C.cocoa)
    GroundShadow(ctx, x, y, w, h)
end

local function DrawFloorFoamRack(ctx, x, y, w, h)
    -- 泡沫轴架：横架 + 两根橄榄轴 + 两条落地腿。
    FillRect(ctx, x + w * 0.06, y + h * 0.30, w * 0.88, h * 0.10, C.cocoaLt)
    FillRect(ctx, x + w * 0.14, y + h * 0.16, w * 0.28, h * 0.16, C.olive)
    FillRect(ctx, x + w * 0.58, y + h * 0.16, w * 0.28, h * 0.16, C.olive)
    FillRect(ctx, x + w * 0.10, y + h * 0.40, w * 0.08, h * 0.50, C.cocoa)
    FillRect(ctx, x + w * 0.82, y + h * 0.40, w * 0.08, h * 0.50, C.cocoa)
    GroundShadow(ctx, x, y, w, h)
end

local function DrawFloorPianoKeyboard(ctx, x, y, w, h)
    -- 电钢琴：深咖琴身 + 奶油琴键（带黑键）+ 两条琴腿。
    FillRect(ctx, x + w * 0.02, y + h * 0.28, w * 0.96, h * 0.22, C.cocoa)
    FillRect(ctx, x + w * 0.04, y + h * 0.50, w * 0.92, h * 0.10, C.creamLt)
    for i = 0, 3 do
        FillRect(ctx, x + w * (0.10 + i * 0.20), y + h * 0.50, w * 0.06, h * 0.05, C.cocoa)
    end
    FillRect(ctx, x + w * 0.06, y + h * 0.60, w * 0.08, h * 0.30, C.cocoa)
    FillRect(ctx, x + w * 0.86, y + h * 0.60, w * 0.08, h * 0.30, C.cocoa)
    GroundShadow(ctx, x, y, w, h)
end

local function DrawFloorMicBoom(ctx, x, y, w, h)
    -- 话筒吊臂：立杆 + 横臂 + 话筒头 + 底座。
    FillRect(ctx, x + w * 0.42, y, w * 0.08, h * 0.66, C.mistyDk)
    FillRect(ctx, x + w * 0.48, y + h * 0.06, w * 0.40, h * 0.06, C.mistyDk)
    FillRect(ctx, x + w * 0.84, y, w * 0.10, h * 0.16, C.misty)
    FillRect(ctx, x + w * 0.26, y + h * 0.66, w * 0.36, h * 0.08, C.cocoaLt)
    GroundShadow(ctx, x, y, w, h)
end

local function DrawFloorPodiumDesk(ctx, x, y, w, h)
    -- 讲台：深咖台面 + 浅咖柜身 + 一本陶土书。
    FillRect(ctx, x + w * 0.06, y + h * 0.36, w * 0.88, h * 0.14, C.cocoa)
    FillRect(ctx, x + w * 0.14, y + h * 0.50, w * 0.62, h * 0.40, C.cocoaLt)
    FillRect(ctx, x + w * 0.24, y + h * 0.22, w * 0.20, h * 0.14, C.terra)
    GroundShadow(ctx, x, y, w, h)
end

local function DrawFloorArmchairSolo(ctx, x, y, w, h)
    -- 单人休闲椅：陶土坐垫 + 浅黏土靠背 + 扶手 + 两条腿。
    FillRect(ctx, x + w * 0.06, y + h * 0.36, w * 0.88, h * 0.36, C.terra)
    FillRect(ctx, x + w * 0.16, y + h * 0.08, w * 0.68, h * 0.30, C.clayLt)
    FillRect(ctx, x + w * 0.08, y + h * 0.34, w * 0.10, h * 0.20, C.terraDk)
    FillRect(ctx, x + w * 0.82, y + h * 0.34, w * 0.10, h * 0.20, C.terraDk)
    FillRect(ctx, x + w * 0.18, y + h * 0.72, w * 0.10, h * 0.18, C.cocoa)
    FillRect(ctx, x + w * 0.72, y + h * 0.72, w * 0.10, h * 0.18, C.cocoa)
    GroundShadow(ctx, x, y, w, h)
end

local function DrawFloorBookShelf(ctx, x, y, w, h)
    -- 书墙架：深咖柜体 + 隔板 + 四本书脊。
    FillRect(ctx, x + w * 0.06, y + h * 0.04, w * 0.88, h * 0.88, C.cocoa)
    FillRect(ctx, x + w * 0.10, y + h * 0.42, w * 0.80, h * 0.04, C.cocoaLt)
    FillRect(ctx, x + w * 0.14, y + h * 0.10, w * 0.14, h * 0.30, C.mustard)
    FillRect(ctx, x + w * 0.30, y + h * 0.10, w * 0.12, h * 0.30, C.misty)
    FillRect(ctx, x + w * 0.46, y + h * 0.10, w * 0.12, h * 0.28, C.terra)
    FillRect(ctx, x + w * 0.16, y + h * 0.50, w * 0.12, h * 0.38, C.olive)
    FillRect(ctx, x + w * 0.32, y + h * 0.50, w * 0.16, h * 0.36, C.clayLt)
    GroundShadow(ctx, x, y, w, h)
end

-- ===== 注册表（Decor.lua 合并进 DRAWERS） =====

local ExtraDecor = {}

ExtraDecor.Drawers = {
    -- 墙纸
    wallpaper_linen = DrawWallpaperLinen,
    wallpaper_ivory_panel = DrawWallpaperIvoryPanel,
    wallpaper_skyband = DrawWallpaperSkyband,
    wallpaper_carbon = DrawWallpaperCarbon,
    wallpaper_cream_board = DrawWallpaperCreamBoard,
    wallpaper_peach = DrawWallpaperPeach,
    -- 地面
    floor_sand = DrawFloorSand,
    floor_spring = DrawFloorSpring,
    floor_dark_oak = DrawFloorDarkOak,
    floor_softmat = DrawFloorSoftmat,
    floor_cloud_rug = DrawFloorCloudRug,
    floor_arena = DrawFloorArena,
    -- 墙面摆设
    wall_certificates = DrawWallCertificates,
    wall_whiteboard = DrawWallWhiteboard,
    wall_trophy_row = DrawWallTrophyRow,
    wall_mirror_panel = DrawWallMirrorPanel,
    wall_foam_panel = DrawWallFoamPanel,
    wall_gold_disk = DrawWallGoldDisk,
    wall_blackboard_mini = DrawWallBlackboardMini,
    wall_honor_board = DrawWallHonorBoard,
    wall_hanging_plant = DrawWallHangingPlant,
    wall_wall_clock = DrawWallClock,
    -- 地面摆设
    floor_file_cabinet = DrawFloorFileCabinet,
    floor_office_chair = DrawFloorOfficeChair,
    floor_foam_rack = DrawFloorFoamRack,
    floor_piano_keyboard = DrawFloorPianoKeyboard,
    floor_mic_boom = DrawFloorMicBoom,
    floor_podium_desk = DrawFloorPodiumDesk,
    floor_armchair_solo = DrawFloorArmchairSolo,
    floor_book_shelf = DrawFloorBookShelf,
}

return ExtraDecor
