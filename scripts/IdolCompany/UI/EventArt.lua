--[[
  EventArt — 横向长条活动海报。
  标题条占顶部一小条，人物和关键道具铺满下方可见区。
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

-- 更秀：夜场灯条横向铺开，人物站在完整舞台上
local function DrawStage(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 46, 28, 62, 255 })
    Box(nvg, x, y, w, h * 0.28, { 28, 16, 40, 255 })
    for i = 0, 10 do
        local barX = x + w * (0.04 + i * 0.085)
        local barH = unit * (0.10 + (i % 3) * 0.04)
        local color = (i % 3 == 0) and P.coral or ((i % 3 == 1) and P.lavender or P.sky)
        Box(nvg, barX, y + h * 0.08, unit * 0.045, barH, color)
    end
    Box(nvg, x, y + h - unit * 0.18, w, unit * 0.18, { 30, 18, 36, 255 })
    Box(nvg, x + w * 0.03, y + h - unit * 0.22, w * 0.94, unit * 0.06, P.coral)
    local s = ScaleOf(h, 1.0)
    local foot = Ground(y, h)
    DrawIdol(nvg, Idol("stageC", "female", { outfit = "pop", outfitColor = P.coral }), x + w * 0.38, foot, s, "sing")
    DrawIdol(nvg, Idol("stageR", "male", { outfit = "streetIdol", outfitColor = P.sky }), x + w * 0.70, foot, s * 0.90, "dance")
end

-- 音乐银行：金厅 + 横向宽屏，屏幕保持扁长但不压扁色块
local function DrawBank(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 255, 226, 168, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 196, 140, 64, 255 })
    local screenW = w * 0.56
    local screenH = unit * 0.42
    local screenX = x + w * 0.38
    local screenY = y + h * 0.18
    Box(nvg, screenX, screenY, screenW, screenH, { 176, 112, 42, 255 })
    Box(nvg, screenX + unit * 0.04, screenY + unit * 0.04, screenW - unit * 0.08, screenH - unit * 0.08, { 255, 244, 210, 255 })
    local cellW = (screenW - unit * 0.16) / 3
    local cellH = unit * 0.12
    Box(nvg, screenX + unit * 0.08, screenY + unit * 0.12, cellW, cellH, P.sun)
    Box(nvg, screenX + unit * 0.10 + cellW, screenY + unit * 0.12, cellW, cellH, P.coral)
    Box(nvg, screenX + unit * 0.12 + cellW * 2, screenY + unit * 0.12, cellW, cellH, P.ink)
    local cam = unit * 0.22
    Box(nvg, x + w * 0.04, y + h * 0.42, cam, cam, P.outline)
    Box(nvg, x + w * 0.04 + unit * 0.04, y + h * 0.42 + unit * 0.04, cam - unit * 0.08, cam - unit * 0.08, { 80, 80, 80, 255 })
    Box(nvg, x + w * 0.04 + cam * 0.42, y + h * 0.42 + cam, unit * 0.04, unit * 0.08, P.outline)
    local s = ScaleOf(h, 1.0)
    local foot = Ground(y, h)
    DrawIdol(nvg, Idol("bankCam", "male", { outfit = "practice", outfitColor = P.ink }), x + w * 0.16, foot, s * 0.86, "idle")
    DrawIdol(nvg, Idol("bankStar", "female", { outfit = "cheerPop", outfitColor = P.sun }), x + w * 0.72, foot, s, "sing")
end

-- 人气歌谣：横向领奖台，三级台面保持扁平台阶而不是竖条
local function DrawChart(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 186, 214, 255, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 48, 70, 120, 255 })
    local stepW = w * 0.22
    local stepH = unit * 0.10
    Box(nvg, x + w * 0.08, y + h - unit * 0.26, stepW, stepH, P.sky)
    Box(nvg, x + w * 0.39, y + h - unit * 0.32, stepW, unit * 0.16, P.sun)
    Box(nvg, x + w * 0.70, y + h - unit * 0.26, stepW, stepH, P.coral)
    Box(nvg, x + w * 0.47, y + h - unit * 0.42, unit * 0.06, unit * 0.10, P.cream)
    Box(nvg, x + w * 0.485, y + h - unit * 0.48, unit * 0.03, unit * 0.06, P.sun)
    local s = ScaleOf(h, 1.0)
    local foot = Ground(y, h)
    DrawIdol(nvg, Idol("chart1", "female", { outfit = "cyberIdol", outfitColor = P.coral }), x + w * 0.50, foot, s, "sing")
    DrawIdol(nvg, Idol("chart2", "female", { outfit = "sailor", outfitColor = P.sky }), x + w * 0.80, foot, s * 0.88, "idle")
end

-- 频道打歌：左侧导播条 + 中间舞台 + 右侧监视器
local function DrawChannel(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 168, 228, 208, 255 })
    Box(nvg, x, y, w, h * 0.22, { 36, 92, 78, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 24, 78, 68, 255 })
    Box(nvg, x + w * 0.03, y + h - unit * 0.22, w * 0.94, unit * 0.06, P.mint)

    local barW = unit * 0.10
    local barH = unit * 0.18
    Box(nvg, x + w * 0.04, y + h * 0.30, barW, barH, P.ink)
    Box(nvg, x + w * 0.04 + unit * 0.02, y + h * 0.30 + unit * 0.03, barW - unit * 0.04, unit * 0.05, P.mint)
    Box(nvg, x + w * 0.04 + unit * 0.02, y + h * 0.30 + unit * 0.10, barW - unit * 0.04, unit * 0.05, P.coral)

    local tvW = unit * 0.28
    local tvH = unit * 0.22
    local tvX = x + w * 0.78
    local tvY = y + h * 0.26
    Box(nvg, tvX, tvY, tvW, tvH, P.outline)
    Box(nvg, tvX + unit * 0.03, tvY + unit * 0.03, tvW - unit * 0.06, tvH - unit * 0.06, { 40, 48, 70, 255 })
    Box(nvg, tvX + tvW * 0.36, tvY + tvH, unit * 0.08, unit * 0.04, P.outline)

    local s = ScaleOf(h, 1.0)
    local foot = Ground(y, h)
    DrawIdol(nvg, Idol("chStar", "female", { outfit = "cyberIdol", outfitColor = P.mint }), x + w * 0.46, foot, s, "dance")
end

-- 名曲挑战：左右对战台横向铺开
local function DrawVariety(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 255, 214, 226, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 92, 36, 56, 255 })
    Box(nvg, x, y + h - unit * 0.28, w * 0.32, unit * 0.12, P.coral)
    Box(nvg, x + w * 0.68, y + h - unit * 0.28, w * 0.32, unit * 0.12, P.lavender)
    local board = unit * 0.22
    Box(nvg, x + w * 0.5 - board * 0.5, y + h * 0.22, board, board, P.ink)
    Box(nvg, x + w * 0.5 - board * 0.32, y + h * 0.22 + unit * 0.04, board * 0.64, unit * 0.06, P.sun)
    Box(nvg, x + w * 0.5 - board * 0.32, y + h * 0.22 + unit * 0.12, board * 0.28, unit * 0.06, P.coral)
    Box(nvg, x + w * 0.5 + board * 0.04, y + h * 0.22 + unit * 0.12, board * 0.28, unit * 0.06, P.lavender)
    local s = ScaleOf(h, 1.0)
    local foot = Ground(y, h)
    DrawIdol(nvg, Idol("varL", "female", { outfit = "pop", outfitColor = P.coral }), x + w * 0.22, foot, s, "sing")
    DrawIdol(nvg, Idol("varR", "female", { outfit = "cheerPop", outfitColor = P.lavender }), x + w * 0.78, foot, s, "dance")
end

-- 一周偶像秀：横向长沙发
local function DrawTalk(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 226, 216, 255, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 78, 58, 122, 255 })
    Box(nvg, x + w * 0.80, y + h * 0.22, unit * 0.16, unit * 0.16, P.mint)
    Box(nvg, x + w * 0.83, y + h * 0.16, unit * 0.08, unit * 0.08, { 46, 120, 88, 255 })
    Box(nvg, x + w * 0.04, y + h - unit * 0.30, w * 0.92, unit * 0.14, P.lavender)
    Box(nvg, x + w * 0.04, y + h - unit * 0.38, unit * 0.08, unit * 0.12, P.ink)
    Box(nvg, x + w * 0.88, y + h - unit * 0.38, unit * 0.08, unit * 0.12, P.ink)
    local s = ScaleOf(h, 0.92)
    local seat = y + h - unit * 0.28
    DrawIdol(nvg, Idol("talkL", "female", { outfit = "school", outfitColor = P.coral }), x + w * 0.32, seat, s, "rest")
    DrawIdol(nvg, Idol("talkC", "male", { outfit = "academyIdol", outfitColor = P.sky }), x + w * 0.62, seat, s, "laugh")
end

-- 偶像电台：横向主持台 + 圆形麦克风
local function DrawRadio(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 255, 228, 186, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 132, 86, 46, 255 })
    for i = 0, 3 do
        Box(nvg, x + w * 0.03, y + h * 0.22 + i * unit * 0.08, unit * 0.10, unit * 0.05, { 196, 150, 96, 255 })
    end
    Box(nvg, x + w * 0.16, y + h - unit * 0.34, w * 0.30, unit * 0.16, { 96, 62, 34, 255 })
    Box(nvg, x + w * 0.19, y + h - unit * 0.28, unit * 0.10, unit * 0.06, P.coral)
    Box(nvg, x + w * 0.31, y + h - unit * 0.28, unit * 0.10, unit * 0.06, P.mint)
    local mic = unit * 0.28
    Box(nvg, x + w * 0.68, y + h * 0.18, mic, mic, P.coral)
    Box(nvg, x + w * 0.68 + unit * 0.05, y + h * 0.18 + unit * 0.05, mic - unit * 0.10, mic - unit * 0.10, P.white)
    Box(nvg, x + w * 0.68 + mic * 0.42, y + h * 0.18 + mic, unit * 0.05, unit * 0.12, P.outline)
    local s = ScaleOf(h, 1.0)
    DrawIdol(nvg, Idol("radioH", "female", { outfit = "pop", outfitColor = P.sun }), x + w * 0.32, Ground(y, h), s, "sing")
end

-- 街头电台：横向音响墙
local function DrawStreet(nvg, x, y, w, h)
    local unit = math.min(w, h)
    Box(nvg, x, y, w, h, { 168, 196, 224, 255 })
    Box(nvg, x, y + h - unit * 0.16, w, unit * 0.16, { 86, 92, 104, 255 })
    Box(nvg, x + w * 0.04, y + h * 0.18, unit * 0.16, unit * 0.28, { 92, 110, 138, 255 })
    Box(nvg, x + w * 0.16, y + h * 0.12, unit * 0.18, unit * 0.34, { 72, 88, 116, 255 })
    Box(nvg, x + w * 0.30, y + h * 0.20, unit * 0.14, unit * 0.26, { 110, 126, 150, 255 })
    Box(nvg, x + w * 0.04, y + h * 0.50, unit * 0.22, unit * 0.22, P.outline)
    Box(nvg, x + w * 0.07, y + h * 0.54, unit * 0.16, unit * 0.07, P.white)
    Box(nvg, x + w * 0.07, y + h * 0.63, unit * 0.16, unit * 0.07, P.sun)
    Box(nvg, x + w * 0.88, y + h * 0.22, unit * 0.04, unit * 0.36, P.outline)
    Box(nvg, x + w * 0.86, y + h * 0.22, unit * 0.08, unit * 0.05, P.sun)
    local s = ScaleOf(h, 1.0)
    DrawIdol(nvg, Idol("streetP", "male", { outfit = "streetIdol", outfitColor = P.coral }), x + w * 0.62, Ground(y, h), s, "sing")
end

-- 杂志拍摄：封面占右下大半，棚拍人占左下
local function DrawMagazine(nvg, x, y, w, h)
    Box(nvg, x, y, w, h, { 255, 220, 228, 255 })
    Box(nvg, x, y + h * 0.80, w, h * 0.20, { 214, 176, 184, 255 })
    Box(nvg, x + w * 0.04, y + h * 0.40, w * 0.08, h * 0.22, P.cream)
    Box(nvg, x + w * 0.06, y + h * 0.36, w * 0.04, h * 0.07, P.sun)
    Box(nvg, x + w * 0.26, y + h * 0.38, w * 0.08, h * 0.20, P.white)
    Box(nvg, x + w * 0.28, y + h * 0.34, w * 0.04, h * 0.06, P.coral)
    Box(nvg, x + w * 0.50, y + h * 0.32, w * 0.46, h * 0.62, P.outline)
    Box(nvg, x + w * 0.53, y + h * 0.36, w * 0.40, h * 0.54, P.white)
    Box(nvg, x + w * 0.56, y + h * 0.40, w * 0.34, h * 0.10, P.coral)
    local s = ScaleOf(h, 1.04)
    DrawIdol(nvg, Idol("magM", "female", { outfit = "dress", outfitColor = P.lavender }), x + w * 0.28, Ground(y, h), s, "idle")
    DrawIdol(nvg, Idol("magC", "female", { outfit = "dress", outfitColor = P.coral }), x + w * 0.73, y + h * 0.86, s * 0.78, "idle")
end

-- 社交更新：大手机占右下，自拍人占左下
local function DrawSocial(nvg, x, y, w, h)
    Box(nvg, x, y, w, h, { 206, 228, 255, 255 })
    Box(nvg, x, y + h * 0.80, w, h * 0.20, { 148, 176, 214, 255 })
    Box(nvg, x + w * 0.50, y + h * 0.32, w * 0.44, h * 0.62, P.outline)
    Box(nvg, x + w * 0.53, y + h * 0.36, w * 0.38, h * 0.48, P.white)
    Box(nvg, x + w * 0.56, y + h * 0.40, w * 0.32, h * 0.16, P.sky)
    Box(nvg, x + w * 0.56, y + h * 0.58, w * 0.22, h * 0.08, P.coral)
    Box(nvg, x + w * 0.56, y + h * 0.68, w * 0.32, h * 0.06, { 220, 226, 236, 255 })
    Box(nvg, x + w * 0.66, y + h * 0.88, w * 0.10, h * 0.04, P.outline)
    local s = ScaleOf(h, 1.0)
    DrawIdol(nvg, Idol("socP", "female", { outfit = "pop", outfitColor = P.mint }), x + w * 0.24, Ground(y, h), s, "laugh")
end

-- 粉丝见面会：长桌贴底，四人铺满
local function DrawFansign(nvg, x, y, w, h)
    Box(nvg, x, y, w, h, { 255, 232, 204, 255 })
    Box(nvg, x, y + h * 0.80, w, h * 0.20, { 156, 102, 64, 255 })
    Box(nvg, x + w * 0.03, y + h * 0.68, w * 0.94, h * 0.14, P.cream)
    Box(nvg, x + w * 0.08, y + h * 0.72, w * 0.12, h * 0.06, P.white)
    Box(nvg, x + w * 0.28, y + h * 0.72, w * 0.12, h * 0.06, P.white)
    Box(nvg, x + w * 0.48, y + h * 0.72, w * 0.12, h * 0.06, P.white)
    Box(nvg, x + w * 0.68, y + h * 0.72, w * 0.12, h * 0.06, P.white)
    Box(nvg, x + w * 0.88, y + h * 0.46, w * 0.07, h * 0.18, { 220, 80, 90, 255 })
    Box(nvg, x + w * 0.86, y + h * 0.40, w * 0.11, h * 0.08, { 220, 80, 90, 255 })
    local s = ScaleOf(h, 0.96)
    local seat = y + h * 0.70
    DrawIdol(nvg, Idol("fanL", "female", { outfit = "sailor", outfitColor = P.coral }), x + w * 0.30, seat, s, "rest")
    DrawIdol(nvg, Idol("fanC", "male", { outfit = "princeStage", outfitColor = P.sky }), x + w * 0.58, seat, s, "idle")
end

-- 预告片：场记板、镜头、演员都放大贴下半
local function DrawTeaser(nvg, x, y, w, h)
    Box(nvg, x, y, w, h, { 216, 200, 240, 255 })
    Box(nvg, x, y + h * 0.80, w, h * 0.20, { 70, 46, 96, 255 })
    Box(nvg, x + w * 0.03, y + h * 0.42, w * 0.24, h * 0.26, P.outline)
    Box(nvg, x + w * 0.03, y + h * 0.42, w * 0.24, h * 0.08, P.lavender)
    Box(nvg, x + w * 0.06, y + h * 0.44, w * 0.05, h * 0.05, P.sun)
    Box(nvg, x + w * 0.13, y + h * 0.44, w * 0.05, h * 0.05, P.white)
    Box(nvg, x + w * 0.20, y + h * 0.44, w * 0.05, h * 0.05, P.coral)
    Box(nvg, x + w * 0.32, y + h * 0.50, w * 0.16, h * 0.18, P.outline)
    Box(nvg, x + w * 0.35, y + h * 0.54, w * 0.10, h * 0.10, { 40, 40, 40, 255 })
    Box(nvg, x + w * 0.38, y + h * 0.66, w * 0.04, h * 0.12, P.outline)
    Box(nvg, x + w * 0.58, y + h * 0.36, w * 0.36, h * 0.32, { 255, 244, 180, 90 })
    Box(nvg, x + w * 0.70, y + h * 0.34, w * 0.10, h * 0.07, P.sun)
    local s = ScaleOf(h, 1.06)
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
