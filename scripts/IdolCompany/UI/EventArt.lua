--[[
  EventArt — 横向长条活动海报。
  上图下文排版不变；这里用游戏角色立绘 + 色块场景铺满顶部横条。
]]

local UI = require("urhox-libs/UI")
local Common = require("IdolCompany.Drawing.Common")
local CharacterEditor = require("IdolCompany.CharacterEditor")

local P = {
    coral = { 220, 111, 104, 255 },
    sun = { 239, 194, 76, 255 },
    mint = { 101, 186, 147, 255 },
    sky = { 110, 181, 236, 255 },
    lavender = { 151, 132, 206, 255 },
    ink = { 68, 81, 119, 255 },
    cream = { 246, 219, 159, 255 },
    white = { 255, 255, 255, 255 },
    outline = { 58, 56, 53, 255 },
}

---@class EventArt : Widget
local EventArt = UI.Widget:Extend("EventArt")

---@param props table
function EventArt:Init(props)
    props = props or {}
    props.width = props.width or "100%"
    props.height = props.height or 140
    props.cornerRadius = props.cornerRadius or 12
    props.pointerEvents = props.pointerEvents or "none"
    UI.Widget.Init(self, props)
end

local CAST = {}

local function Seeded(key)
    local n = 2166136261
    for i = 1, #key do
        n = (n * 16777619 + key:byte(i)) % 2147483647
    end
    return function(maximum)
        n = (n * 1103515245 + 12345) % 2147483647
        return n % maximum + 1
    end
end

---@param key string
---@param gender string|nil
---@param look table|nil
local function Idol(key, gender, look)
    local cached = CAST[key]
    if cached then return cached end
    local appearance = CharacterEditor.CreateRandomAppearance(key, gender or "female", Seeded(key))
    if look then
        for field, value in pairs(look) do
            appearance[field] = value
        end
        appearance = CharacterEditor.NormalizeAppearance(appearance)
    end
    CAST[key] = appearance
    return appearance
end

local function Box(nvg, x, y, w, h, color)
    Common.FillRect(nvg, x, y, w, h, color)
end

local function DrawIdol(nvg, appearance, cx, footY, scale, action)
    CharacterEditor.DrawCharacter(nvg, appearance, cx, footY, scale, action or "idle", 0.35, 0, nil)
end

-- 横条海报按高度定人物大小，保证头脚都在条内。
local function ScaleOf(h, mul)
    return math.max(0.22, (h * 0.72 / 260) * (mul or 1))
end

local function Ground(y, h)
    return y + h * 0.98
end

-- 更秀：夜场灯条铺满，粉衣歌手 + 蓝衣舞者
local function DrawStage(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 38, 18, 68, 255 })
    Box(nvg, x, y, w, h * 0.22, { 24, 12, 42, 255 })
    local bars = { P.coral, P.lavender, P.sky, P.sun, { 80, 220, 210, 255 } }
    for i = 0, 7 do
        local barX = x + w * (0.03 + i * 0.12)
        Box(nvg, barX, y + h * 0.06, unit * 0.055, unit * (0.12 + (i % 3) * 0.05), bars[(i % 5) + 1])
    end
    for i = 0, 5 do
        Box(nvg, x + w * (0.06 + i * 0.16), y + h * (0.08 + (i % 2) * 0.08), w * 0.10, unit * 0.035, bars[(i % 5) + 1])
    end
    Box(nvg, x, y + h - unit * 0.20, w, unit * 0.20, { 54, 44, 78, 255 })
    Box(nvg, x + w * 0.08, y + h - unit * 0.24, w * 0.84, unit * 0.05, P.coral)
    local s = ScaleOf(h, 1.0)
    local foot = Ground(y, h)
    DrawIdol(nvg, Idol("stageC", "female", { outfit = "pop", outfitColor = P.coral }), x + w * 0.36, foot, s, "sing")
    DrawIdol(nvg, Idol("stageR", "male", { outfit = "streetIdol", outfitColor = P.sky }), x + w * 0.66, foot, s * 0.92, "dance")
end

-- 音乐银行：金厅、摄像机、色块榜单屏、主持 + 偶像
local function DrawBank(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 232, 186, 78, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 214, 214, 214, 255 })
    Box(nvg, x, y + h - unit * 0.16, w * 0.18, unit * 0.16, { 176, 176, 176, 255 })
    Box(nvg, x + w * 0.36, y + h - unit * 0.16, w * 0.18, unit * 0.16, { 176, 176, 176, 255 })
    Box(nvg, x + w * 0.72, y + h - unit * 0.16, w * 0.18, unit * 0.16, { 176, 176, 176, 255 })
    local screenW = w * 0.42
    local screenH = unit * 0.48
    local screenX = x + w * 0.54
    local screenY = y + h * 0.10
    Box(nvg, screenX, screenY, screenW, screenH, { 176, 118, 32, 255 })
    Box(nvg, screenX + unit * 0.03, screenY + unit * 0.03, screenW - unit * 0.06, screenH - unit * 0.06, { 196, 148, 42, 255 })
    local rowH = (screenH - unit * 0.12) / 4
    local rowColors = { P.sun, P.coral, P.ink, P.cream }
    for i = 0, 3 do
        Box(nvg, screenX + unit * 0.08, screenY + unit * 0.08 + i * rowH, screenW - unit * 0.16, rowH * 0.72, rowColors[i + 1])
    end
    local cam = unit * 0.20
    Box(nvg, x + w * 0.05, y + h * 0.38, cam, cam * 0.72, P.outline)
    Box(nvg, x + w * 0.05 + unit * 0.03, y + h * 0.38 + unit * 0.03, cam - unit * 0.06, cam * 0.72 - unit * 0.06, { 72, 72, 72, 255 })
    Box(nvg, x + w * 0.05 + cam * 0.42, y + h * 0.38 + cam * 0.72, unit * 0.04, unit * 0.16, P.outline)
    Box(nvg, x + w * 0.04, y + h * 0.38 + cam * 0.72 + unit * 0.14, cam * 0.90, unit * 0.04, P.outline)
    local s = ScaleOf(h, 0.96)
    local foot = Ground(y, h)
    DrawIdol(nvg, Idol("bankCam", "male", { outfit = "practice", outfitColor = P.ink }), x + w * 0.18, foot, s * 0.86, "idle")
    DrawIdol(nvg, Idol("bankHost", "male", { outfit = "stageTuxedo", outfitColor = P.ink }), x + w * 0.40, foot, s * 0.92, "idle")
    DrawIdol(nvg, Idol("bankStar", "female", { outfit = "cheerPop", outfitColor = P.sun }), x + w * 0.78, foot, s, "sing")
end

-- 人气歌谣：浅蓝领奖台 + 大金杯，两人分站高低台
local function DrawChart(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 198, 248, 238, 255 })
    local lowH = unit * 0.22
    local midH = unit * 0.32
    local highH = unit * 0.46
    Box(nvg, x + w * 0.04, y + h - lowH, w * 0.28, lowH, { 150, 210, 236, 255 })
    Box(nvg, x + w * 0.68, y + h - midH, w * 0.28, midH, { 164, 220, 244, 255 })
    Box(nvg, x + w * 0.28, y + h - highH, w * 0.44, highH, { 132, 198, 236, 255 })
    local cupW = unit * 0.16
    local cupX = x + w * 0.38
    local cupY = y + h - highH - unit * 0.28
    Box(nvg, cupX, cupY + unit * 0.08, cupW, unit * 0.16, P.sun)
    Box(nvg, cupX - unit * 0.04, cupY + unit * 0.10, unit * 0.05, unit * 0.10, P.sun)
    Box(nvg, cupX + cupW - unit * 0.01, cupY + unit * 0.10, unit * 0.05, unit * 0.10, P.sun)
    Box(nvg, cupX + cupW * 0.28, cupY + unit * 0.24, cupW * 0.44, unit * 0.10, P.sun)
    Box(nvg, cupX + cupW * 0.12, cupY + unit * 0.34, cupW * 0.76, unit * 0.05, { 214, 164, 48, 255 })
    local s = ScaleOf(h, 0.92)
    DrawIdol(nvg, Idol("chartL", "female", { outfit = "sailor", outfitColor = P.sky }), x + w * 0.18, y + h - lowH + unit * 0.02, s * 0.88, "idle")
    DrawIdol(nvg, Idol("chart1", "female", { outfit = "cyberIdol", outfitColor = P.coral }), x + w * 0.62, y + h - highH + unit * 0.02, s, "sing")
end

-- 频道打歌：导播台 + 舞台 + 监视器
local function DrawChannel(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 86, 196, 148, 255 })
    Box(nvg, x, y, w, h * 0.20, { 36, 92, 78, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 24, 78, 68, 255 })
    Box(nvg, x + w * 0.03, y + h - unit * 0.22, w * 0.94, unit * 0.06, P.mint)
    Box(nvg, x + w * 0.04, y + h * 0.30, unit * 0.16, unit * 0.28, P.ink)
    Box(nvg, x + w * 0.05, y + h * 0.34, unit * 0.14, unit * 0.06, P.mint)
    Box(nvg, x + w * 0.05, y + h * 0.44, unit * 0.14, unit * 0.06, P.coral)
    local tvW = unit * 0.30
    local tvH = unit * 0.24
    local tvX = x + w * 0.76
    local tvY = y + h * 0.24
    Box(nvg, tvX, tvY, tvW, tvH, P.outline)
    Box(nvg, tvX + unit * 0.03, tvY + unit * 0.03, tvW - unit * 0.06, tvH - unit * 0.06, { 40, 48, 70, 255 })
    Box(nvg, tvX + tvW * 0.36, tvY + tvH, unit * 0.08, unit * 0.05, P.outline)
    local s = ScaleOf(h, 1.0)
    DrawIdol(nvg, Idol("chStar", "female", { outfit = "cyberIdol", outfitColor = P.mint }), x + w * 0.48, Ground(y, h), s, "dance")
end

-- 名曲挑战：左右对战台 + 中间计分板
local function DrawVariety(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 255, 214, 226, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 92, 36, 56, 255 })
    Box(nvg, x, y + h - unit * 0.30, w * 0.30, unit * 0.14, P.coral)
    Box(nvg, x + w * 0.70, y + h - unit * 0.30, w * 0.30, unit * 0.14, P.lavender)
    local boardW = w * 0.22
    local boardH = unit * 0.36
    local boardX = x + w * 0.39
    local boardY = y + h * 0.12
    Box(nvg, boardX, boardY, boardW, boardH, P.ink)
    Box(nvg, boardX + boardW * 0.12, boardY + unit * 0.05, boardW * 0.76, unit * 0.06, P.sun)
    Box(nvg, boardX + boardW * 0.12, boardY + unit * 0.14, boardW * 0.34, unit * 0.08, P.coral)
    Box(nvg, boardX + boardW * 0.54, boardY + unit * 0.14, boardW * 0.34, unit * 0.08, P.lavender)
    Box(nvg, boardX + boardW * 0.12, boardY + unit * 0.25, boardW * 0.76, unit * 0.05, P.cream)
    local s = ScaleOf(h, 1.0)
    local foot = Ground(y, h)
    DrawIdol(nvg, Idol("varL", "female", { outfit = "pop", outfitColor = P.coral }), x + w * 0.20, foot, s, "sing")
    DrawIdol(nvg, Idol("varR", "female", { outfit = "cheerPop", outfitColor = P.lavender }), x + w * 0.80, foot, s, "dance")
end

-- 一周偶像秀：长沙发 + 盆栽
local function DrawTalk(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 248, 244, 255, 255 })
    Box(nvg, x, y + h - unit * 0.14, w, unit * 0.14, { 226, 216, 246, 255 })
    Box(nvg, x + w * 0.06, y + h * 0.28, unit * 0.14, unit * 0.38, P.mint)
    Box(nvg, x + w * 0.08, y + h * 0.22, unit * 0.10, unit * 0.10, { 46, 120, 88, 255 })
    Box(nvg, x + w * 0.07, y + h * 0.62, unit * 0.12, unit * 0.12, { 132, 86, 46, 255 })
    Box(nvg, x + w * 0.22, y + h - unit * 0.34, w * 0.72, unit * 0.20, P.lavender)
    Box(nvg, x + w * 0.22, y + h - unit * 0.44, unit * 0.08, unit * 0.14, { 124, 96, 176, 255 })
    Box(nvg, x + w * 0.86, y + h - unit * 0.44, unit * 0.08, unit * 0.14, { 124, 96, 176, 255 })
    local s = ScaleOf(h, 0.92)
    local seat = y + h - unit * 0.30
    DrawIdol(nvg, Idol("talkL", "female", { outfit = "school", outfitColor = P.coral }), x + w * 0.42, seat, s, "rest")
    DrawIdol(nvg, Idol("talkC", "male", { outfit = "academyIdol", outfitColor = P.sky }), x + w * 0.70, seat, s, "laugh")
end

-- 偶像电台：主持台 + 圆形麦克风
local function DrawRadio(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 255, 214, 122, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 196, 140, 56, 255 })
    for i = 0, 3 do
        Box(nvg, x + w * 0.04, y + h * 0.18 + i * unit * 0.08, unit * 0.12, unit * 0.05, { 196, 150, 96, 255 })
    end
    Box(nvg, x + w * 0.18, y + h - unit * 0.36, w * 0.34, unit * 0.18, { 96, 62, 34, 255 })
    Box(nvg, x + w * 0.22, y + h - unit * 0.30, unit * 0.10, unit * 0.06, P.coral)
    Box(nvg, x + w * 0.36, y + h - unit * 0.30, unit * 0.10, unit * 0.06, P.mint)
    local mic = unit * 0.32
    Box(nvg, x + w * 0.68, y + h * 0.14, mic, mic, P.coral)
    Box(nvg, x + w * 0.68 + unit * 0.05, y + h * 0.14 + unit * 0.05, mic - unit * 0.10, mic - unit * 0.10, P.white)
    Box(nvg, x + w * 0.68 + mic * 0.42, y + h * 0.14 + mic, unit * 0.05, unit * 0.14, P.outline)
    local s = ScaleOf(h, 1.0)
    DrawIdol(nvg, Idol("radioH", "female", { outfit = "pop", outfitColor = P.sun }), x + w * 0.34, Ground(y, h), s, "sing")
end

-- 街头电台：音响墙 + 路灯
local function DrawStreet(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 150, 196, 224, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 86, 92, 104, 255 })
    Box(nvg, x + w * 0.04, y + h * 0.18, unit * 0.16, unit * 0.30, { 92, 110, 138, 255 })
    Box(nvg, x + w * 0.16, y + h * 0.10, unit * 0.18, unit * 0.38, { 72, 88, 116, 255 })
    Box(nvg, x + w * 0.30, y + h * 0.20, unit * 0.14, unit * 0.28, { 110, 126, 150, 255 })
    Box(nvg, x + w * 0.06, y + h * 0.50, unit * 0.20, unit * 0.20, P.outline)
    Box(nvg, x + w * 0.09, y + h * 0.54, unit * 0.14, unit * 0.06, P.white)
    Box(nvg, x + w * 0.09, y + h * 0.62, unit * 0.14, unit * 0.06, P.sun)
    Box(nvg, x + w * 0.88, y + h * 0.16, unit * 0.04, unit * 0.42, P.outline)
    Box(nvg, x + w * 0.85, y + h * 0.16, unit * 0.10, unit * 0.06, P.sun)
    local s = ScaleOf(h, 1.0)
    DrawIdol(nvg, Idol("streetP", "male", { outfit = "streetIdol", outfitColor = P.coral }), x + w * 0.62, Ground(y, h), s, "sing")
end

-- 杂志拍摄：射灯 + 封面框
local function DrawMagazine(nvg, x, y, w, h)
    Box(nvg, x, y, w, h, { 255, 214, 226, 255 })
    Box(nvg, x, y + h * 0.80, w, h * 0.20, { 214, 176, 184, 255 })
    Box(nvg, x + w * 0.04, y + h * 0.38, w * 0.08, h * 0.24, P.cream)
    Box(nvg, x + w * 0.06, y + h * 0.34, w * 0.04, h * 0.08, P.sun)
    Box(nvg, x + w * 0.18, y + h * 0.36, w * 0.08, h * 0.22, P.white)
    Box(nvg, x + w * 0.20, y + h * 0.32, w * 0.04, h * 0.07, P.coral)
    Box(nvg, x + w * 0.52, y + h * 0.18, w * 0.42, h * 0.74, P.outline)
    Box(nvg, x + w * 0.55, y + h * 0.22, w * 0.36, h * 0.64, P.white)
    Box(nvg, x + w * 0.58, y + h * 0.26, w * 0.30, h * 0.10, P.coral)
    local s = ScaleOf(h, 1.02)
    DrawIdol(nvg, Idol("magM", "female", { outfit = "dress", outfitColor = P.lavender }), x + w * 0.28, Ground(y, h), s, "idle")
    DrawIdol(nvg, Idol("magC", "female", { outfit = "dress", outfitColor = P.coral }), x + w * 0.74, y + h * 0.86, s * 0.78, "idle")
end

-- 社交更新：大手机 + 自拍
local function DrawSocial(nvg, x, y, w, h)
    Box(nvg, x, y, w, h, { 168, 220, 248, 255 })
    Box(nvg, x, y + h * 0.80, w, h * 0.20, { 148, 176, 214, 255 })
    Box(nvg, x + w * 0.52, y + h * 0.16, w * 0.40, h * 0.74, P.outline)
    Box(nvg, x + w * 0.55, y + h * 0.20, w * 0.34, h * 0.58, P.white)
    Box(nvg, x + w * 0.58, y + h * 0.24, w * 0.28, h * 0.18, P.sky)
    Box(nvg, x + w * 0.58, y + h * 0.46, w * 0.18, h * 0.08, P.coral)
    Box(nvg, x + w * 0.58, y + h * 0.58, w * 0.28, h * 0.08, { 220, 226, 236, 255 })
    Box(nvg, x + w * 0.66, y + h * 0.82, w * 0.10, h * 0.04, P.outline)
    local s = ScaleOf(h, 1.0)
    DrawIdol(nvg, Idol("socP", "female", { outfit = "pop", outfitColor = P.mint }), x + w * 0.24, Ground(y, h), s, "laugh")
end

-- 粉丝见面会：长桌 + 气球
local function DrawFansign(nvg, x, y, w, h)
    Box(nvg, x, y, w, h, { 255, 214, 176, 255 })
    Box(nvg, x, y + h * 0.80, w, h * 0.20, { 156, 102, 64, 255 })
    Box(nvg, x + w * 0.03, y + h * 0.66, w * 0.94, h * 0.16, P.cream)
    Box(nvg, x + w * 0.08, y + h * 0.70, w * 0.12, h * 0.07, P.white)
    Box(nvg, x + w * 0.28, y + h * 0.70, w * 0.12, h * 0.07, P.white)
    Box(nvg, x + w * 0.48, y + h * 0.70, w * 0.12, h * 0.07, P.white)
    Box(nvg, x + w * 0.68, y + h * 0.70, w * 0.12, h * 0.07, P.white)
    Box(nvg, x + w * 0.88, y + h * 0.38, w * 0.07, h * 0.22, { 220, 80, 90, 255 })
    Box(nvg, x + w * 0.86, y + h * 0.30, w * 0.11, h * 0.12, { 220, 80, 90, 255 })
    Box(nvg, x + w * 0.04, y + h * 0.30, w * 0.08, h * 0.12, P.sky)
    local s = ScaleOf(h, 0.96)
    local seat = y + h * 0.68
    DrawIdol(nvg, Idol("fanL", "female", { outfit = "sailor", outfitColor = P.coral }), x + w * 0.30, seat, s, "rest")
    DrawIdol(nvg, Idol("fanC", "male", { outfit = "princeStage", outfitColor = P.sky }), x + w * 0.58, seat, s, "idle")
end

-- 预告片：场记板 + 摄像机 + 灯光
local function DrawTeaser(nvg, x, y, w, h)
    Box(nvg, x, y, w, h, { 176, 148, 214, 255 })
    Box(nvg, x, y + h * 0.80, w, h * 0.20, { 70, 46, 96, 255 })
    Box(nvg, x + w * 0.04, y + h * 0.36, w * 0.22, h * 0.28, P.outline)
    Box(nvg, x + w * 0.04, y + h * 0.36, w * 0.22, h * 0.08, P.lavender)
    Box(nvg, x + w * 0.07, y + h * 0.38, w * 0.04, h * 0.05, P.sun)
    Box(nvg, x + w * 0.13, y + h * 0.38, w * 0.04, h * 0.05, P.white)
    Box(nvg, x + w * 0.19, y + h * 0.38, w * 0.04, h * 0.05, P.coral)
    Box(nvg, x + w * 0.30, y + h * 0.44, w * 0.16, h * 0.20, P.outline)
    Box(nvg, x + w * 0.33, y + h * 0.48, w * 0.10, h * 0.12, { 40, 40, 40, 255 })
    Box(nvg, x + w * 0.36, y + h * 0.62, w * 0.04, h * 0.14, P.outline)
    Box(nvg, x + w * 0.58, y + h * 0.18, w * 0.36, h * 0.28, { 255, 236, 160, 120 })
    Box(nvg, x + w * 0.72, y + h * 0.16, w * 0.10, h * 0.08, P.sun)
    local s = ScaleOf(h, 1.04)
    DrawIdol(nvg, Idol("teaS", "female", { outfit = "cyberIdol", outfitColor = P.lavender }), x + w * 0.74, Ground(y, h), s, "idle")
end

local DRAW = {
    stage = DrawStage,
    bank = DrawBank,
    chart = DrawChart,
    channel = DrawChannel,
    variety = DrawVariety,
    talk = DrawTalk,
    radio = DrawRadio,
    street = DrawStreet,
    magazine = DrawMagazine,
    social = DrawSocial,
    fansign = DrawFansign,
    teaser = DrawTeaser,
}

---@param nvg NVGContextWrapper
function EventArt:Render(nvg)
    local layout = self:GetAbsoluteLayout()
    local w = layout.w
    local h = layout.h
    if w <= 0 or h <= 0 then return end
    local artId = self.props.artId or "stage"
    local radius = tonumber(self.props.cornerRadius) or 12

    nvgSave(nvg)
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, layout.x, layout.y, w, h, radius)
    nvgFillColor(nvg, nvgRGBA(255, 255, 255, 255))
    nvgFill(nvg)
    nvgIntersectScissor(nvg, layout.x, layout.y, w, h)

    local drawer = DRAW[artId] or DrawStage
    drawer(nvg, layout.x, layout.y, w, h)

    nvgBeginPath(nvg)
    nvgRect(nvg, layout.x - 1, layout.y - 1, w + 2, h + 2)
    nvgRoundedRect(nvg, layout.x, layout.y, w, h, radius)
    nvgPathWinding(nvg, NVG_HOLE)
    nvgFillColor(nvg, nvgRGBA(255, 255, 255, 255))
    nvgFill(nvg)
    nvgRestore(nvg)
end

return EventArt
