--[[
  EventArt — 横向长条活动海报（上图下文排版中的顶部横条）。
  素材为 assets/image/activities/banner_<artId>.png（1388x308 横幅插画），
  按 cover 模式铺满横条（等比缩放、居中裁剪），图片缺失时回退主题色块。
]]

local UI = require("urhox-libs/UI")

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

-- artId → 素材路径（assets/ 是资源根，路径从下一级开始）
local BANNERS = {
    stage = "image/activities/banner_stage.png",         -- 新秀场
    channel = "image/activities/banner_channel.png",     -- 频道之夜
    chart = "image/activities/banner_chart.png",         -- 国民歌谣
    bank = "image/activities/banner_bank.png",           -- 音源银行
    talk = "image/activities/banner_talk.png",           -- 一周偶像秀
    radio = "image/activities/banner_radio.png",         -- 午夜电台
    street = "image/activities/banner_street.png",       -- 街头流行电台
    variety = "image/activities/banner_variety.png",     -- 名曲挑战
    social = "image/activities/banner_social.png",       -- 社交媒体更新
    fansign = "image/activities/banner_fansign.png",     -- 粉丝见面会
    magazine = "image/activities/banner_magazine.png",   -- 杂志拍摄
    teaser = "image/activities/banner_teaser.png",       -- 预告片
}

-- 加载失败时的回退底色（与各活动主题色对应）
local FALLBACK_BG = {
    stage = { 38, 18, 68, 255 },
    channel = { 86, 196, 148, 255 },
    chart = { 198, 248, 238, 255 },
    bank = { 232, 186, 78, 255 },
    talk = { 248, 244, 255, 255 },
    radio = { 255, 214, 122, 255 },
    street = { 150, 196, 224, 255 },
    variety = { 255, 214, 226, 255 },
    social = { 168, 220, 248, 255 },
    fansign = { 255, 214, 176, 255 },
    magazine = { 255, 214, 226, 255 },
    teaser = { 176, 148, 214, 255 },
}

-- 按路径缓存图片句柄（vg 上下文内建一次复用，避免每帧显存泄漏）
local imageCache = {}

---@param nvg NVGContextWrapper
---@param artId string
---@return integer|nil
local function GetBannerImage(nvg, artId)
    local path = BANNERS[artId]
    if not path then return nil end
    local cached = imageCache[path]
    if cached ~= nil then
        return cached or nil
    end
    local ok, handle = pcall(nvgCreateImage, nvg, path, 0)
    if ok and handle and handle ~= 0 then
        imageCache[path] = handle
        return handle
    end
    print(string.format("[EventArt] 活动横幅加载失败: %s (%s)", path, tostring(artId)))
    imageCache[path] = false
    return nil
end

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

    local img = GetBannerImage(nvg, artId)
    if img then
        -- cover 模式：等比缩放到完全覆盖横条，居中裁剪溢出部分
        local iw, ih = nvgImageSize(nvg, img)
        if iw and iw > 0 and ih and ih > 0 then
            local scale = math.max(w / iw, h / ih)
            local dw, dh = iw * scale, ih * scale
            local dx = layout.x + (w - dw) * 0.5
            local dy = layout.y + (h - dh) * 0.5
            nvgBeginPath(nvg)
            nvgRect(nvg, layout.x, layout.y, w, h)
            nvgFillPaint(nvg, nvgImagePattern(nvg, dx, dy, dw, dh, 0, img, 1.0))
            nvgFill(nvg)
        end
    else
        local bg = FALLBACK_BG[artId] or FALLBACK_BG.stage
        nvgBeginPath(nvg)
        nvgRect(nvg, layout.x, layout.y, w, h)
        nvgFillColor(nvg, nvgRGBA(bg[1], bg[2], bg[3], bg[4]))
        nvgFill(nvg)
    end

    -- 1px 白色描边（外扩矩形与圆角内区求洞后填充）
    nvgBeginPath(nvg)
    nvgRect(nvg, layout.x - 1, layout.y - 1, w + 2, h + 2)
    nvgRoundedRect(nvg, layout.x, layout.y, w, h, radius)
    nvgPathWinding(nvg, NVG_HOLE)
    nvgFillColor(nvg, nvgRGBA(255, 255, 255, 255))
    nvgFill(nvg)
    nvgRestore(nvg)
end

return EventArt
