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

function CharacterRenderer:Submit(actor, x, baseY, scale, elapsed, boundsX, boundsY, boundsWidth, boundsHeight, roomHeight, showLabel)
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
    self.stats.submitted = self.stats.submitted + 1
end

local function IsVisible(item)
    if not item.boundsWidth then return true end
    local halfWidth = 92 * item.scale
    local height = 260 * item.scale
    return item.x + halfWidth >= item.boundsX
        and item.x - halfWidth <= item.boundsX + item.boundsWidth
        and item.baseY >= item.boundsY
        and item.baseY - height <= item.boundsY + item.boundsHeight
end

local function CompareDepth(left, right)
    if left.baseY == right.baseY then
        return left.actor.id < right.actor.id
    end
    return left.baseY < right.baseY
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
        actor.renderPose = self.drawCharacter(ctx, actor.appearance, item.x, item.baseY, item.scale,
            actor.action, item.elapsed, actor.lift, actor.renderPose)

        if self.drawDecoration and (item.showLabel or actor.dragged or actor.selected) then
            self.drawDecoration(ctx, fontId, actor, item.x, item.baseY, item.roomHeight)
        end
    end
end

function CharacterRenderer:GetStats()
    return self.stats
end

return CharacterRenderer
