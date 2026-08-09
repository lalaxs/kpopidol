local PracticeRoomSimulation = {}
PracticeRoomSimulation.__index = PracticeRoomSimulation

local ACTOR_NAMES = {
    "小满", "晴岚", "星野", "沐歌", "知夏", "南星", "清和", "向晚", "云舒", "安歌",
    "乐言", "时雨", "望舒", "朝颜", "初羽", "月宁", "景澄", "若溪", "映雪", "微澜",
    "嘉音", "青禾", "予安", "晨曦", "遥歌", "星遥", "春野", "黎夏", "苏澈", "林悦",
}
local STATE_SEQUENCE = { "wander", "practice", "tired", "rest" }
local STATE_LABELS = {
    wander = "闲逛",
    practice = "练习",
    tired = "累了",
    rest = "休息",
}

local function RandomRange(minimum, maximum)
    return minimum + math.random() * (maximum - minimum)
end

local function Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function PracticeRoomSimulation.New(createAppearance, actorCount)
    local self = setmetatable({}, PracticeRoomSimulation)
    self:Init(createAppearance, actorCount)
    return self
end

function PracticeRoomSimulation:Init(createAppearance, actorCount)
    self.actors = {}
    self.createAppearance = createAppearance
    self.memberSignature = nil
    self.elapsed = 0

    local count = math.max(1, math.min(actorCount or 3, #ACTOR_NAMES))
    for index = 1, count do
        local name = ACTOR_NAMES[index]
        local actor = self:CreateActor(index, name, createAppearance(name))
        self.actors[index] = actor
        self:EnterState(actor, actor.stateIndex, true)
    end

    print("[PRACTICE] 练习室行为模拟已启动，随机角色数量 " .. #self.actors)
end

function PracticeRoomSimulation:CreateActor(id, name, appearance)
    return {
        id = id,
        name = name,
        appearance = appearance,
        x = 0.08 + (((id - 1) % 10) / 9) * 0.84,
        y = 0.12 + (math.floor((id - 1) / 10) % 3) * 0.36,
        targetX = 0.5,
        targetY = 0.5,
        moveSpeed = RandomRange(0.10, 0.16),
        stateIndex = ((id - 1) % #STATE_SEQUENCE) + 1,
        state = "wander",
        stateLabel = STATE_LABELS.wander,
        action = "walk",
        stateTime = 0,
        stateDuration = 1,
        animationOffset = RandomRange(0, 5),
        dragged = false,
        lift = 0,
        dragOffsetX = 0,
        dragOffsetY = 0,
    }
end

function PracticeRoomSimulation:SyncMembers(members, project)
    local membersById = {}
    local signatureParts = {}
    for _, member in ipairs(members) do
        membersById[member.id] = member
        table.insert(signatureParts, tostring(member.id) .. ":" .. member.name)
    end
    local signature = table.concat(signatureParts, "|")
    if signature ~= self.memberSignature then
        self.actors = {}
        for index, member in ipairs(members) do
            local actor = self:CreateActor(member.id, member.name, self.createAppearance(member.name))
            actor.memberId = member.id
            self.actors[index] = actor
        end
        self.memberSignature = signature
        print("[PRACTICE] 已同步签约成员到练习室，当前人数 " .. #self.actors)
    end

    local isProducing = project and project.status == "制作中"
    local isChoreographyActive = false
    if isProducing then
        for _, task in ipairs(project.tasks) do
            if task.id == "choreography" and task.status == "制作中" then
                isChoreographyActive = true
                break
            end
        end
    end
    for _, actor in ipairs(self.actors) do
        local member = membersById[actor.memberId]
        local isTired = member and (member.fatigue or 0) >= 75
        local targetState = isTired and "tired" or (isProducing and "practice" or "rest")
        local targetLabel = isTired and "高疲劳休息" or (isChoreographyActive and "编舞排练" or (isProducing and "回归练习" or "休息恢复"))
        if actor.forcedState ~= targetState or actor.forcedLabel ~= targetLabel then
            actor.forcedState = targetState
            actor.forcedLabel = targetLabel
            local stateIndex = targetState == "practice" and 2 or (targetState == "tired" and 3 or 4)
            self:EnterState(actor, stateIndex, true)
            actor.stateLabel = targetLabel
        end
    end
end

function PracticeRoomSimulation:EnterState(actor, stateIndex, silent)
    actor.stateIndex = stateIndex
    actor.state = STATE_SEQUENCE[stateIndex]
    actor.stateLabel = STATE_LABELS[actor.state]
    actor.stateTime = 0

    if actor.state == "wander" then
        actor.action = "walk"
        actor.stateLabel = actor.wanderLabel or STATE_LABELS.wander
        actor.stateDuration = RandomRange(5.0, 8.0)
        actor.targetX = RandomRange(0.08, 0.92)
        actor.targetY = RandomRange(0.12, 0.88)
        actor.moveSpeed = RandomRange(0.10, 0.16)
    elseif actor.state == "practice" then
        actor.action = math.random() < 0.55 and "dance" or "sing"
        actor.stateLabel = actor.action == "dance" and "练舞" or "练歌"
        actor.stateDuration = RandomRange(5.5, 9.0)
    elseif actor.state == "tired" then
        actor.action = "tired"
        actor.stateDuration = RandomRange(2.0, 3.5)
    else
        actor.action = "rest"
        actor.stateDuration = RandomRange(4.0, 7.0)
    end

    if not silent then
        print(string.format("[PRACTICE] %s：进入%s状态，持续 %.1f 秒", actor.name, actor.stateLabel, actor.stateDuration))
    end
end

function PracticeRoomSimulation:UpdateWander(actor, timeStep)
    local differenceX = actor.targetX - actor.x
    local differenceY = actor.targetY - actor.y
    local distance = math.sqrt(differenceX * differenceX + differenceY * differenceY)
    if distance < 0.025 then
        actor.targetX = RandomRange(0.08, 0.92)
        actor.targetY = RandomRange(0.12, 0.88)
        return
    end

    local movement = math.min(distance, actor.moveSpeed * timeStep)
    actor.x = Clamp(actor.x + differenceX / distance * movement, 0.06, 0.94)
    actor.y = Clamp(actor.y + differenceY / distance * movement, 0.08, 0.92)
end

function PracticeRoomSimulation:Tick(timeStep)
    self.elapsed = self.elapsed + timeStep

    for _, actor in ipairs(self.actors) do
        actor.stateTime = actor.stateTime + timeStep
        if not actor.dragged and actor.state == "wander" then
            self:UpdateWander(actor, timeStep)
        end

        if not actor.dragged and not actor.forcedState then
            while actor.stateTime >= actor.stateDuration do
                local overflow = actor.stateTime - actor.stateDuration
                local nextState = actor.wanderOnly and 1 or actor.stateIndex % #STATE_SEQUENCE + 1
                self:EnterState(actor, nextState, actor.wanderOnly)
                actor.stateTime = overflow
            end
        end
    end
    self:UpdateDragLift(timeStep)
end

function PracticeRoomSimulation:BeginDrag(actor, x, y)
    if not actor then return false end
    actor.dragged = true
    actor.lift = 1
    actor.dragOffsetX = actor.x - x
    actor.dragOffsetY = actor.y - y
    actor.action = "dragged"
    actor.stateLabel = "被拎起"
    actor.stateTime = 0
    return true
end

function PracticeRoomSimulation:DragTo(actor, x, y)
    if not actor or not actor.dragged then return end
    actor.x = Clamp(x + actor.dragOffsetX, 0.06, 0.94)
    actor.y = Clamp(y + actor.dragOffsetY, 0.08, 0.92)
end

function PracticeRoomSimulation:EndDrag(actor)
    if not actor then return end
    actor.dragged = false
    actor.stateIndex = 1
    actor.state = "wander"
    actor.action = "walk"
    actor.stateLabel = actor.wanderLabel or STATE_LABELS.wander
    actor.stateTime = 0
    actor.stateDuration = RandomRange(4.5, 7.0)
    actor.targetX = RandomRange(0.08, 0.92)
    actor.targetY = RandomRange(0.12, 0.88)
end

function PracticeRoomSimulation:FindActorAt(x, y)
    local bestActor = nil
    local bestDistance = math.huge
    for _, actor in ipairs(self.actors) do
        local distanceX = math.abs(actor.x - x)
        local bodyTop = actor.y - 1.15
        local bodyBottom = actor.y + 0.16
        if distanceX < 0.18 and y >= bodyTop and y <= bodyBottom then
            local distance = distanceX * 1.25 + math.abs(y - actor.y) * 0.35
            if distance < bestDistance then
                bestActor = actor
                bestDistance = distance
            end
        end
    end
    return bestActor
end

function PracticeRoomSimulation:UpdateDragLift(timeStep)
    for _, actor in ipairs(self.actors) do
        local targetLift = actor.dragged and 1 or 0
        local speed = actor.dragged and 9 or 5
        actor.lift = actor.lift + (targetLift - actor.lift) * math.min(1, timeStep * speed)
    end
end

function PracticeRoomSimulation:GetActors()
    return self.actors
end

function PracticeRoomSimulation:GetAnimationTime(actor)
    return self.elapsed + actor.animationOffset
end

return PracticeRoomSimulation
