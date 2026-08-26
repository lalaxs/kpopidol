local PracticeRoomSimulation = {}
PracticeRoomSimulation.__index = PracticeRoomSimulation

local CatalogDialogue = require("IdolCompany.Data.CatalogDialogue")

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
-- 疲劳/休息状态的动作循环：先走两步（走动动画），再回到休息姿势，往复循环
local REST_ACTION_CYCLE = 4.0
local REST_ACTION_WALK = 1.2
local INITIAL_DIALOGUE_DELAY_MIN = 4.0
local INITIAL_DIALOGUE_DELAY_MAX = 7.0
local REPEAT_DIALOGUE_DELAY_MIN = 5.0
local REPEAT_DIALOGUE_DELAY_MAX = 9.0
local STATE_DIALOGUE_DELAY_MIN = 2.5
local STATE_DIALOGUE_DELAY_MAX = 4.5
local RELEASE_FALL_MIN_DURATION = 0.20
local RELEASE_FALL_MAX_DURATION = 0.32
local LANDING_DURATION = 0.20
local MAX_DRAG_HEIGHT = 0.72

local function RandomRange(minimum, maximum)
    return minimum + math.random() * (maximum - minimum)
end

local function Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local PUNCTUATION = {
    "，", "。", "！", "？", "、", "；", "：", "“", "”", "‘", "’",
    "（", "）", "【", "】", "《", "》", "〈", "〉", "「", "」", "『", "』",
    "…", "—", "～", "·",
}

local function NormalizeBubbleText(text)
    text = tostring(text or "")
    text = text:gsub("{[%w_]+}", "")
    text = text:gsub("[!\"#%$%%&'%(%)%*%+,%-%./:;<=>%?@%[%]%^_`{|}~]", "")
    for _, mark in ipairs(PUNCTUATION) do
        text = text:gsub(mark, "")
    end
    text = text:gsub("%s+", " ")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    return text
end

PracticeRoomSimulation.NormalizeBubbleText = NormalizeBubbleText

local ENTRY_X_SLOTS = { 0.50, 0.26, 0.74, 0.38, 0.62, 0.14, 0.86, 0.32, 0.68, 0.44, 0.56, 0.20, 0.80 }
local ENTRY_Y_SLOTS = { 0.48, 0.34, 0.58, 0.72, 0.42, 0.64, 0.28 }

local function EntryPosition(slot)
    local zeroBased = math.max(0, slot - 1)
    local x = ENTRY_X_SLOTS[zeroBased % #ENTRY_X_SLOTS + 1]
    local row = math.floor(zeroBased / #ENTRY_X_SLOTS)
    local y = ENTRY_Y_SLOTS[(zeroBased + row * 2) % #ENTRY_Y_SLOTS + 1]
    return x, Clamp(y + (row % 2) * 0.06, 0.24, 0.82)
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
    -- 公司全部艺人名单（含其他房间），供台词 {member} 占位符引用
    self.companyMemberNames = {}
    -- 落地回弹音效回调（由客户端注入，nil 表示不播放）
    self.onLandingSound = nil

    local count = math.max(1, math.min(actorCount or 3, #ACTOR_NAMES))
    for index = 1, count do
        local name = ACTOR_NAMES[index]
        local actor = self:CreateActor(index, name, createAppearance(name))
        self.actors[index] = actor
        self:EnterState(actor, actor.stateIndex, true)
    end

    print("[PRACTICE] 练习室行为模拟已启动，随机角色数量 " .. #self.actors)
end

function PracticeRoomSimulation:CreateActor(id, name, appearance, slotIndex)
    -- id 可能是数字（占位 NPC）或字符串（新规则 idolId），布局只用数字 slotIndex
    local slot = tonumber(slotIndex) or tonumber(id) or 1
    if slot < 1 then slot = 1 end
    local entryX, entryY = EntryPosition(slot)
    return {
        id = id,
        name = name,
        appearance = appearance,
        personality = nil,
        style = nil,
        activity = nil,
        -- 角色类型：nil/"idol" = 偶像；"manager" = 办公室经纪人（台词走经纪人专属池）
        role = "idol",
        -- 公司其他艺人名单（排除自己），供台词 {member} 占位符引用
        companyNames = nil,
        personalFans = 0,
        casualFans = 0,
        loyalFans = 0,
        x = entryX,
        y = entryY,
        targetX = 0.5,
        targetY = 0.5,
        moveSpeed = RandomRange(0.10, 0.16),
        stateIndex = ((slot - 1) % #STATE_SEQUENCE) + 1,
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
        bubble = nil,
        lastDialogue = nil,
        dialogueTurn = 0,
        dialogueCooldown = RandomRange(INITIAL_DIALOGUE_DELAY_MIN, INITIAL_DIALOGUE_DELAY_MAX),
        -- 装修礼包数量：>0 时由 main 层同步，气泡优先显示礼物图标+数量角标（不播普通闲聊）
        giftCount = 0,
        dropPhase = nil,
        dropDelay = 0,
        dropElapsed = 0,
        dropDuration = 0,
        dropStartHeight = 0,
        -- 落地回弹音效是否已播放（每次拖拽-落地周期只响一次）
        landSoundPlayed = false,
        visualHeight = 0,
        squashX = 1,
        squashY = 1,
    }
end

local function MemberFatigue(member)
    if not member then return 0 end
    if member.fatigue ~= nil then return member.fatigue end
    -- 新规则 idol：用体力反推疲劳感
    local stamina = member.condition and member.condition.stamina
    if stamina ~= nil then return Clamp(100 - stamina, 0, 100) end
    return 0
end

local function MemberIsTraining(member)
    if not member then return false end
    return member.status == "training" or member.status == "practice"
end

local function MemberIsResting(member)
    if not member then return false end
    return member.status == "resting" or member.status == "rest"
end

function PracticeRoomSimulation:SyncMembers(members, project)
    local membersById = {}
    local signatureParts = {}
    for _, member in ipairs(members or {}) do
        membersById[member.id] = member
        table.insert(signatureParts, tostring(member.id) .. ":" .. tostring(member.name))
    end
    local signature = table.concat(signatureParts, "|")
    if signature ~= self.memberSignature then
        self.actors = {}
        for index, member in ipairs(members or {}) do
            -- 优先使用成员的实际形象（idol.appearance）；旧档缺形象时才随机生成兜底
            local appearance = member.appearance
            if type(appearance) ~= "table" then
                appearance = self.createAppearance(member.name)
            end
            local actor = self:CreateActor(member.id, member.name, appearance, index)
            actor.memberId = member.id
            actor.personality = member.personality
            actor.style = member.style
            actor.personalFans = math.max(0, tonumber(member.personalFans) or 0)
            actor.casualFans = math.max(0, tonumber(member.casualFans) or 0)
            actor.loyalFans = math.max(0, tonumber(member.loyalFans) or 0)
            self.actors[index] = actor
        end
        self.memberSignature = signature
        print("[PRACTICE] 已同步签约成员到练习室，当前人数 " .. #self.actors)
    end

    -- 新规则 idol.status；project 参数可选（兼容旧调用）
    local isProducing = false
    local isChoreographyActive = false
    if type(project) == "table" then
        isProducing = project.status == "制作中" or project.state == "producing"
        if type(project.tasks) == "table" then
            for _, task in ipairs(project.tasks) do
                if task.id == "choreography" and task.status == "制作中" then
                    isChoreographyActive = true
                    break
                end
            end
        end
    end

    for _, actor in ipairs(self.actors) do
        local member = membersById[actor.memberId]
        if member then
            actor.personality = member.personality
            actor.style = member.style
            actor.personalFans = math.max(0, tonumber(member.personalFans) or 0)
            actor.casualFans = math.max(0, tonumber(member.casualFans) or 0)
            actor.loyalFans = math.max(0, tonumber(member.loyalFans) or 0)
        end
        local isTired = MemberFatigue(member) >= 75
        local training = MemberIsTraining(member) or isProducing
        local resting = MemberIsResting(member)
        -- 业务安排优先决定房间行为；空闲且高疲劳时进入疲惫循环，其余自由漫游。
        local targetState = training and "practice" or (resting and "rest" or (isTired and "tired" or "wander"))
        local targetLabel = resting and "休息中"
            or (isTired and "高疲劳休息")
            or (isChoreographyActive and "编舞排练")
            or (training and "练习中")
            or "自由活动"

        -- 业务状态台词场景：教学室→教学，制作室→录音/拍MV，练习室训练中→训练。
        -- 无业务场景（休息室/办公室/自由活动）时 activity 为空，走原有性格/风格/粉丝台词。
        local roomId = member and member.roomId or nil
        actor.activity = nil
        if roomId == "classroom" then
            actor.activity = "teaching"
        elseif roomId == "studio" then
            actor.activity = (member and member.studioZone == "mv") and "mv" or "recording"
        elseif type(roomId) == "string" and (roomId:find("^practice_") or roomId == "practice") then
            if targetState == "practice" then
                actor.activity = "training"
            end
        end

        if actor.forcedState ~= targetState or actor.forcedLabel ~= targetLabel then
            local isInitialState = actor.forcedState == nil
            actor.forcedState = targetState
            actor.forcedLabel = targetLabel
            local stateIndex = targetState == "practice" and 2
                or (targetState == "tired" and 3 or (targetState == "rest" and 4 or 1))
            self:EnterState(actor, stateIndex, true, isInitialState)
            actor.stateLabel = targetLabel
        end
    end
end

--- 同步公司全部艺人名单（含其他房间的成员），供台词 {member} 占位符引用。
function PracticeRoomSimulation:SetCompanyMemberNames(names)
    self.companyMemberNames = {}
    for _, name in ipairs(names or {}) do
        table.insert(self.companyMemberNames, tostring(name))
    end
    -- 给每个 actor 生成「其他成员」名单（排除自己）；重建 actor 后也会被刷新
    for _, actor in ipairs(self.actors) do
        actor.companyNames = nil
        if #self.companyMemberNames > 0 then
            local others = {}
            for _, name in ipairs(self.companyMemberNames) do
                if name ~= actor.name then table.insert(others, name) end
            end
            actor.companyNames = others
        end
    end
end

function PracticeRoomSimulation:EnterState(actor, stateIndex, silent, initial)
    actor.stateIndex = stateIndex
    actor.state = STATE_SEQUENCE[stateIndex]
    actor.stateLabel = STATE_LABELS[actor.state]
    actor.stateTime = 0
    actor.bubble = nil
    actor.dialogueCooldown = RandomRange(
        initial and INITIAL_DIALOGUE_DELAY_MIN or STATE_DIALOGUE_DELAY_MIN,
        initial and INITIAL_DIALOGUE_DELAY_MAX or STATE_DIALOGUE_DELAY_MAX
    )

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
        -- 从「走两步」开始，进入走→歇循环
        actor.action = "walk"
        actor.stateDuration = RandomRange(4.0, 6.0)
    else
        actor.action = "walk"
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

function PracticeRoomSimulation:ShowDialogue(actor)
    if not actor or actor.dragged or actor.dropPhase then return end
    -- 同一时刻只允许一个角色说话：只要还有其他人正在说话（闲聊气泡），就先等一等。
    -- 装修礼包气泡（kind == "gift"）是常驻提示，不参与占用，否则会永久挡掉所有闲聊。
    local activeCount = 0
    for _, other in ipairs(self.actors) do
        if other.bubble and other.bubble.kind ~= "gift" then activeCount = activeCount + 1 end
    end
    if activeCount >= 1 then
        actor.dialogueCooldown = RandomRange(1.0, 2.0)
        return
    end

    local text = CatalogDialogue.GetLine(actor, actor.state)
    if not text then return end
    actor.lastDialogue = text
    actor.bubble = {
        text = NormalizeBubbleText(text),
        rawText = text,
        elapsed = 0,
        duration = 4.2,
    }
    actor.dialogueTurn = actor.dialogueTurn + 1
    actor.dialogueCooldown = actor.bubble.duration
        + RandomRange(REPEAT_DIALOGUE_DELAY_MIN, REPEAT_DIALOGUE_DELAY_MAX)
    -- 随机闲聊台词仅供气泡展示，不输出到日志（避免刷屏）
end

function PracticeRoomSimulation:UpdateDialogue(actor, timeStep)
    if actor.dragged or actor.dropPhase then
        actor.bubble = nil
        return
    end
    -- 装修礼包气泡：有待领取礼包时钉住显示（礼物图标 + 数量角标），优先于普通闲聊
    local giftCount = math.max(0, tonumber(actor.giftCount) or 0)
    if giftCount > 0 then
        if not (actor.bubble and actor.bubble.kind == "gift") then
            actor.bubble = {
                kind = "gift",
                text = "",
                count = giftCount,
                elapsed = 0,
                duration = math.huge,
            }
        else
            actor.bubble.count = giftCount
        end
        actor.dialogueCooldown = 0
        return
    end
    if actor.bubble and actor.bubble.kind == "gift" then
        actor.bubble = nil
    end
    actor.dialogueCooldown = math.max(0, (actor.dialogueCooldown or 0) - timeStep)
    if actor.bubble then
        actor.bubble.elapsed = actor.bubble.elapsed + timeStep
        if actor.bubble.elapsed >= actor.bubble.duration then
            actor.bubble = nil
        end
    elseif actor.dialogueCooldown <= 0 then
        self:ShowDialogue(actor)
    end
end

function PracticeRoomSimulation:ShowLandingDialogue(actor)
    local text = CatalogDialogue.GetDragReleaseLine(actor)
    if not text then return end
    -- 落地台词是玩家操作触发的高优先级反馈：先请其他角色安静，避免两个气泡同时出现。
    for _, other in ipairs(self.actors) do
        if other ~= actor and other.bubble and other.bubble.kind ~= "gift" then
            other.bubble = nil
        end
    end
    actor.lastDialogue = text
    actor.bubble = {
        text = NormalizeBubbleText(text),
        rawText = text,
        elapsed = 0,
        duration = 3.2,
        kind = "landing",
    }
    actor.dialogueTurn = actor.dialogueTurn + 1
    actor.dialogueCooldown = actor.bubble.duration
        + RandomRange(REPEAT_DIALOGUE_DELAY_MIN, REPEAT_DIALOGUE_DELAY_MAX)
end

function PracticeRoomSimulation:UpdateDrop(actor, timeStep)
    local phase = actor.dropPhase
    if not phase then return false end

    actor.dropElapsed = actor.dropElapsed + timeStep
    local progress = Clamp(actor.dropElapsed / math.max(0.001, actor.dropDuration), 0, 1)
    if phase == "release" then
        actor.action = "dragged"
        actor.visualHeight = actor.dropStartHeight * (1 - progress * progress)
        actor.squashX = 1 - 0.025 * math.sin(progress * math.pi)
        actor.squashY = 1 + 0.04 * math.sin(progress * math.pi)
        if progress >= 1 then
            actor.visualHeight = 0
            actor.dropPhase = "landing"
            actor.dropElapsed = 0
            actor.dropDuration = LANDING_DURATION
            actor.action = "landing"
            actor.landWithGag = phase == "release" and actor.landWithGag == true
        end
        return true
    end

    if phase == "landing" then
        -- 落地瞬间播放卡通回弹音效（每次拖拽-落地周期只响一次）
        if not actor.landSoundPlayed then
            actor.landSoundPlayed = true
            if self.onLandingSound then self.onLandingSound(actor) end
        end
        if progress < 0.45 then
            local squash = math.sin((progress / 0.45) * math.pi * 0.5)
            actor.squashX = 1 + 0.07 * squash
            actor.squashY = 1 - 0.06 * squash
        else
            local rebound = math.sin(((progress - 0.45) / 0.55) * math.pi)
            actor.squashX = 1 - 0.02 * rebound
            actor.squashY = 1 + 0.025 * rebound
        end
        if progress >= 1 then
            local showGag = actor.landWithGag == true
            actor.dropPhase = nil
            actor.dropElapsed = 0
            actor.visualHeight = 0
            actor.squashX = 1
            actor.squashY = 1
            actor.landWithGag = false
            actor.landSoundPlayed = false
            self:RestoreActorAction(actor)
            if showGag then self:ShowLandingDialogue(actor) end
        end
        return true
    end
    return false
end

function PracticeRoomSimulation:RestoreActorAction(actor)
    if actor.forcedState then
        local stateIndex = actor.forcedState == "practice" and 2
            or (actor.forcedState == "tired" and 3 or (actor.forcedState == "rest" and 4 or 1))
        self:EnterState(actor, stateIndex, true, false)
        actor.stateLabel = actor.forcedLabel or actor.stateLabel
    else
        self:EnterState(actor, actor.stateIndex or 1, true, false)
    end
end

function PracticeRoomSimulation:Tick(timeStep)
    self.elapsed = self.elapsed + timeStep

    for _, actor in ipairs(self.actors) do
        actor.stateTime = actor.stateTime + timeStep
        local transient = self:UpdateDrop(actor, timeStep)
        if not transient then
            self:UpdateDialogue(actor, timeStep)
        end
        if not actor.dragged and not transient and actor.state == "wander" then
            self:UpdateWander(actor, timeStep)
        end

        -- 疲劳/休息状态：走两步 → 休息 → 走两步 循环，避免一直静止
        if not actor.dragged and not transient and (actor.state == "tired" or actor.state == "rest") then
            local cycleTime = actor.stateTime % REST_ACTION_CYCLE
            if cycleTime < REST_ACTION_WALK then
                actor.action = "walk"
            else
                actor.action = actor.state == "tired" and "tired" or "rest"
            end
        end

        if not actor.dragged and not transient and not actor.forcedState then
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
    actor.dropPhase = nil
    actor.dropElapsed = 0
    actor.visualHeight = math.max(actor.visualHeight or 0, 0)
    actor.squashX = 1
    actor.squashY = 1
    actor.landSoundPlayed = false
    actor.lift = 0
    actor.dragOffsetX = actor.x - x
    actor.dragGroundY = actor.y
    actor.dragStartPointerY = y
    actor.dragStartVisualHeight = actor.visualHeight
    actor.action = "dragged"
    actor.stateLabel = "被拎起"
    actor.stateTime = 0
    actor.bubble = nil
    return true
end

function PracticeRoomSimulation:DragTo(actor, x, y)
    if not actor or not actor.dragged then return end
    actor.x = Clamp(x + actor.dragOffsetX, 0.06, 0.94)
    actor.visualHeight = Clamp(
        actor.dragStartVisualHeight + actor.dragStartPointerY - y,
        0,
        MAX_DRAG_HEIGHT
    )
    actor.y = Clamp(actor.dragGroundY, 0.08, 0.92)
end

function PracticeRoomSimulation:EndDrag(actor, dropped)
    if not actor then return end
    actor.dragged = false
    actor.dropPhase = "release"
    actor.dropElapsed = 0
    actor.dropDelay = 0
    actor.dropStartHeight = math.max(0.16, actor.visualHeight or 0)
    actor.dropDuration = RELEASE_FALL_MIN_DURATION
        + (RELEASE_FALL_MAX_DURATION - RELEASE_FALL_MIN_DURATION)
        * Clamp(actor.dropStartHeight / MAX_DRAG_HEIGHT, 0, 1)
    actor.landWithGag = dropped ~= false
    actor.action = "dragged"
    actor.stateLabel = "空降中"
    actor.bubble = nil
end

-- 安静取消拖拽：角色原地恢复，不触发任何下落/落地动画。
-- 用于弹窗打开、切页、异地登录等打断场景，避免角色出现不必要的"空降"。
function PracticeRoomSimulation:CancelDrag(actor)
    if not actor then return end
    actor.dragged = false
    actor.dropPhase = nil
    actor.dropElapsed = 0
    actor.dropDelay = 0
    actor.visualHeight = 0
    actor.squashX = 1
    actor.squashY = 1
    actor.landWithGag = false
    actor.landSoundPlayed = false
    actor.bubble = nil
    self:RestoreActorAction(actor)
end

function PracticeRoomSimulation:FindActorAt(x, y)
    local bestActor = nil
    local bestDistance = math.huge
    -- 办公室经纪人有装修礼包气泡时放宽向上命中区域，便于点击气泡领取
    local wideTop = self.giftBubble == true
    for _, actor in ipairs(self.actors) do
        local distanceX = math.abs(actor.x - x)
        local visualY = actor.y - (actor.visualHeight or 0)
        local bodyTop = visualY - (wideTop and 1.85 or 1.15)
        local bodyBottom = visualY + 0.16
        if distanceX < 0.18 and y >= bodyTop and y <= bodyBottom then
            local distance = distanceX * 1.25 + math.abs(y - visualY) * 0.35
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
        actor.lift = 0
    end
end

function PracticeRoomSimulation:GetActors()
    return self.actors
end

function PracticeRoomSimulation:GetAnimationTime(actor)
    return self.elapsed + actor.animationOffset
end

return PracticeRoomSimulation
