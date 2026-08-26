local CharacterRenderer = {}
CharacterRenderer.__index = CharacterRenderer

function CharacterRenderer.New(drawCharacter, drawDecoration)
    local self = setmetatable({}, CharacterRenderer)
    self:Init(drawCharacter, drawDecoration)
    return self
end

function CharacterRenderer:Init(drawCharacter, drawDecoration)
    self.drawCharacter = drawCharacter
    self.drawDecoration = drawDecoration
    self.queue = {}
    self.visibleQueue = {}
    self.queueCount = 0
    self.frameNumber = 0
    self.stats = {
        submitted = 0,
        visible = 0,
        full = 0,
        culled = 0,
    }
end

function CharacterRenderer:BeginFrame()
    self.queueCount = 0
    self.frameNumber = self.frameNumber + 1
    local stats = self.stats
    stats.submitted = 0
    stats.visible = 0
    stats.full = 0
    stats.culled = 0
end

function CharacterRenderer:Submit(actor, x, baseY, scale, elapsed, boundsX, boundsY, boundsWidth, boundsHeight,
        roomHeight, showLabel, visualLiftPixels, scaleX, scaleY)
    local count = self.queueCount + 1
    self.queueCount = count
    local item = self.queue[count]
    if not item then
        item = {}
        self.queue[count] = item
    end

    item.actor = actor
    item.x = x
    item.baseY = baseY
    item.scale = scale
    item.elapsed = elapsed
    item.boundsX = boundsX
    item.boundsY = boundsY
    item.boundsWidth = boundsWidth
    item.boundsHeight = boundsHeight
    item.roomHeight = roomHeight
    item.showLabel = showLabel
    item.visualLiftPixels = visualLiftPixels or 0
    item.scaleX = scaleX or 1
    item.scaleY = scaleY or 1
    self.stats.submitted = self.stats.submitted + 1
end

local function IsVisible(item)
    if not item.boundsWidth then return true end
    local halfWidth = 92 * item.scale
    local height = 260 * item.scale
    local visualBaseY = item.baseY - (item.visualLiftPixels or 0)
    return item.x + halfWidth >= item.boundsX
        and item.x - halfWidth <= item.boundsX + item.boundsWidth
        and visualBaseY >= item.boundsY
        and visualBaseY - height <= item.boundsY + item.boundsHeight
end

local function CompareDepth(left, right)
    if left.baseY == right.baseY then
        return left.actor.id < right.actor.id
    end
    return left.baseY < right.baseY
end

local function SoftBound(value, minimum, maximum)
    if value < minimum then return minimum + (value - minimum) * 0.55 end
    if value > maximum then return maximum + (value - maximum) * 0.55 end
    return value
end

local function ResolveDialogueBubbleLayout(actor, item, bubbleWidth, bubbleHeight)
    local bubble = actor.bubble
    local anchorX = item.x
    local anchorBaseY = item.baseY - (item.visualLiftPixels or 0)
    local scale = item.scale
    bubbleWidth = bubbleWidth or 174
    bubbleHeight = bubbleHeight or 48
    local roomLeft = (item.boundsX or 0) + 4
    local roomRight = item.boundsWidth and (item.boundsX + item.boundsWidth - 4) or (anchorX + bubbleWidth * 0.5)
    local targetX = SoftBound(anchorX - bubbleWidth * 0.5, roomLeft, roomRight - bubbleWidth)
    local targetY = math.max((item.boundsY or 0) + 4, anchorBaseY - 270 * scale - bubbleHeight - 12)

    -- 气泡和文字共用同一坐标，只在角色实际位置改变时更新，避免两套插值产生错位。
    bubble.renderX = targetX
    bubble.renderY = targetY

    local tailX = math.max(bubble.renderX + 16, math.min(bubble.renderX + bubbleWidth - 16, anchorX))
    return bubble.renderX, bubble.renderY, tailX, bubbleWidth, bubbleHeight
end

CharacterRenderer.ResolveDialogueBubbleLayout = ResolveDialogueBubbleLayout

local function MeasureDialogueBubble(ctx, fontId, bubble, item)
    local fontSize = 13
    local paddingX, paddingY = 12, 9
    local roomWidth = item.boundsWidth or 390
    local maxWidth = math.max(80, math.min(250, roomWidth - 16))
    local minWidth = math.min(112, maxWidth)

    nvgFontFaceId(ctx, fontId)
    nvgFontSize(ctx, fontSize)
    nvgTextAlign(ctx, NVG_ALIGN_LEFT + NVG_ALIGN_TOP)

    local singleWidth = nvgTextBounds(ctx, 0, 0, bubble.text) or 0
    local contentWidth = math.max(minWidth - paddingX * 2,
        math.min(maxWidth - paddingX * 2, singleWidth))
    local bounds = nvgTextBoxBounds(ctx, 0, 0, contentWidth, bubble.text)
    local textHeight = fontSize
    if bounds and bounds[2] and bounds[4] then
        textHeight = math.max(fontSize, bounds[4] - bounds[2])
    end
    return contentWidth + paddingX * 2, textHeight + paddingY * 2, paddingX, paddingY
end

-- 装修礼包气泡：礼物图标（emoji）+ 贴在礼物右下角的数量角标
local GIFT_BUBBLE_W = 92
local GIFT_BUBBLE_H = 64
local GIFT_BADGE_R = 8

local function DrawGiftBubble(ctx, fontId, actor, item)
    local bubble = actor.bubble
    if not bubble or fontId == nil or fontId == -1 then return end

    local bubbleWidth, bubbleHeight = GIFT_BUBBLE_W, GIFT_BUBBLE_H
    local bubbleX, bubbleY, tailX = ResolveDialogueBubbleLayout(actor, item, bubbleWidth, bubbleHeight)
    local radius = 13

    nvgSave(ctx)

    -- 阴影 + 纯白气泡与尾巴
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, bubbleX, bubbleY + 3, bubbleWidth, bubbleHeight, radius)
    nvgFillColor(ctx, nvgRGBA(75, 33, 56, 55))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgMoveTo(ctx, tailX - 9, bubbleY + bubbleHeight - 1)
    nvgLineTo(ctx, tailX, bubbleY + bubbleHeight + 9)
    nvgLineTo(ctx, tailX + 9, bubbleY + bubbleHeight - 1)
    nvgClosePath(ctx)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, bubbleX, bubbleY, bubbleWidth, bubbleHeight, radius)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgFill(ctx)

    -- 礼物图标（引擎内置 emoji fallback）
    nvgFontFaceId(ctx, fontId)
    nvgFontSize(ctx, 30)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, 255))
    nvgText(ctx, bubbleX + bubbleWidth * 0.5, bubbleY + bubbleHeight * 0.5 + 2, "🎁")

    -- 数量角标：红色圆形 + 白色数字，贴在礼物图标右下角
    local count = math.max(1, tonumber(bubble.count) or 1)
    local badgeX = bubbleX + bubbleWidth * 0.5 + 15
    local badgeY = bubbleY + bubbleHeight * 0.5 + 13
    local badgeR = GIFT_BADGE_R
    nvgBeginPath(ctx)
    nvgCircle(ctx, badgeX, badgeY, badgeR)
    nvgFillColor(ctx, nvgRGBA(232, 72, 88, 255))
    nvgFill(ctx)
    nvgBeginPath(ctx)
    nvgCircle(ctx, badgeX, badgeY, badgeR)
    nvgStrokeColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgStrokeWidth(ctx, 1.5)
    nvgStroke(ctx)

    nvgFontSize(ctx, 9)
    nvgTextAlign(ctx, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgText(ctx, badgeX, badgeY + 1, tostring(count))
    nvgRestore(ctx)
end

local function DrawDialogueBubble(ctx, fontId, actor, item)
    local bubble = actor.bubble
    if not bubble or not bubble.text or fontId == nil or fontId == -1 then return end

    local bubbleWidth, bubbleHeight, paddingX, paddingY = MeasureDialogueBubble(ctx, fontId, bubble, item)
    local bubbleX, bubbleY, tailX = ResolveDialogueBubbleLayout(actor, item, bubbleWidth, bubbleHeight)
    local radius = 14

    nvgSave(ctx)

    -- 纯白气泡与尾巴，不使用描边。
    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, bubbleX, bubbleY + 3, bubbleWidth, bubbleHeight, radius)
    nvgFillColor(ctx, nvgRGBA(75, 33, 56, 55))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgMoveTo(ctx, tailX - 9, bubbleY + bubbleHeight - 1)
    nvgLineTo(ctx, tailX, bubbleY + bubbleHeight + 9)
    nvgLineTo(ctx, tailX + 9, bubbleY + bubbleHeight - 1)
    nvgClosePath(ctx)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgFill(ctx)

    nvgBeginPath(ctx)
    nvgRoundedRect(ctx, bubbleX, bubbleY, bubbleWidth, bubbleHeight, radius)
    nvgFillColor(ctx, nvgRGBA(255, 255, 255, 255))
    nvgFill(ctx)

    nvgFontFaceId(ctx, fontId)
    nvgFontSize(ctx, 13)
    nvgTextAlign(ctx, NVG_ALIGN_LEFT + NVG_ALIGN_TOP)
    nvgFillColor(ctx, nvgRGBA(0, 0, 0, 255))
    nvgTextBox(ctx, bubbleX + paddingX, bubbleY + paddingY, bubbleWidth - paddingX * 2, bubble.text, nil)
    nvgRestore(ctx)
end

function CharacterRenderer:Flush(ctx, fontId)
    local visibleQueue = self.visibleQueue
    local visibleCount = 0
    local stats = self.stats
    for index = 1, self.queueCount do
        local item = self.queue[index]
        if IsVisible(item) then
            visibleCount = visibleCount + 1
            visibleQueue[visibleCount] = item
        else
            stats.culled = stats.culled + 1
        end
    end
    for index = visibleCount + 1, #visibleQueue do
        visibleQueue[index] = nil
    end

    table.sort(visibleQueue, CompareDepth)
    stats.visible = visibleCount
    stats.full = visibleCount

    for index = 1, visibleCount do
        local item = visibleQueue[index]
        local actor = item.actor
        local visual = {
            liftPixels = item.visualLiftPixels,
            scaleX = item.scaleX,
            scaleY = item.scaleY,
        }
        actor.renderPose = self.drawCharacter(ctx, actor.appearance, item.x, item.baseY, item.scale,
            actor.action, item.elapsed, actor.lift, actor.renderPose, visual)

        if self.drawDecoration and (item.showLabel or actor.dragged or actor.selected) then
            self.drawDecoration(ctx, fontId, actor, item.x, item.baseY, item.roomHeight)
        end
    end

    -- 所有角色完成后统一绘制气泡，避免后排角色覆盖前排台词。
    for index = 1, visibleCount do
        local item = visibleQueue[index]
        local actor = item.actor
        if actor.bubble and actor.bubble.kind == "gift" then
            -- 装修礼包气泡：礼物图标 + 数量角标
            DrawGiftBubble(ctx, fontId, actor, item)
        else
            DrawDialogueBubble(ctx, fontId, actor, item)
        end
    end
end

function CharacterRenderer:GetStats()
    return self.stats
end

return CharacterRenderer
