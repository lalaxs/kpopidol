require "LuaScripts/Utilities/Sample"

local UI = require("urhox-libs/UI")
local Simulation = require("IdolCompany.Domain.SimulationFacade")
local RoomRenderer = require("IdolCompany.RoomRenderer")
local CharacterEditor = require("IdolCompany.CharacterEditor")
local PracticeRoomSimulation = require("IdolCompany.PracticeRoomSimulation")
local AvatarPortrait = require("IdolCompany.AvatarPortrait")
local CharacterFigure = require("IdolCompany.CharacterFigure")
local Onboarding = require("IdolCompany.Onboarding")
local OnboardingUI = require("IdolCompany.OnboardingUI")
local PlayerProfile = require("IdolCompany.Persistence.PlayerProfile")
local LocalCompanySession = require("IdolCompany.Session.LocalCompanySession")
local RemoteCompanySessionAdapter = require("IdolCompany.Session.RemoteCompanySessionAdapter")
local M2Pages = require("IdolCompany.UI.M2Pages")
local CharacterPage = require("IdolCompany.UI.CharacterPage")
local Shared = require("IdolCompany.UI.Shared")

-- 主路径：SimulationFacade + M2Pages + 命令网关。旧企划/部门/RoomModal 栈已移除。

-- 对标 HTML 原型：深顶栏 + 珊瑚主色 + 青绿辅色 + 圆角软边
local COLORS = {
    primary = { 255, 90, 122, 255 },
    primaryHover = { 255, 120, 145, 255 },
    primaryPressed = { 230, 70, 105, 255 },
    dark = { 55, 48, 58, 255 },
    darkPressed = { 35, 30, 40, 255 },
    canvas = { 248, 244, 248, 255 },
    surface = { 255, 255, 255, 255 },
    surfacePink = { 255, 236, 240, 255 },
    mint = { 64, 196, 168, 255 },
    mintText = { 24, 120, 100, 255 },
    lemon = { 255, 202, 93, 255 },
    lemonText = { 117, 81, 29, 255 },
    lavender = { 133, 158, 229, 255 },
    lavenderText = { 67, 78, 133, 255 },
    coral = { 255, 90, 122, 255 },
    text = { 48, 42, 52, 255 },
    muted = { 120, 112, 125, 255 },
    caption = { 140, 130, 145, 255 },
    line = { 230, 220, 228, 255 },
    disabled = { 236, 230, 236, 255 },
    white = { 255, 255, 255, 255 },
    hero = { 36, 28, 48, 255 },
    heroSub = { 190, 180, 200, 255 },
    chip = { 255, 240, 244, 255 },
    topbar = { 32, 24, 42, 255 },
    teal = { 48, 188, 168, 255 },
    tabIdle = { 255, 255, 255, 255 },
    tabSelected = { 36, 30, 40, 255 },
}

local BUTTON_SHADOW = { { x = 0, y = 3, blur = 8, color = { 40, 20, 40, 40 } } }
local PANEL_SHADOW = { { x = 0, y = 6, blur = 16, color = { 40, 20, 40, 35 } } }
local MODAL_SHADOW = { { x = 0, y = 10, blur = 28, color = { 40, 20, 40, 70 } } }
local ROOM_MODAL_HEIGHT_RATIO = 0.70

local LUMEN_THEME = UI.Theme.ExtendTheme(UI.Theme.defaultTheme, {
    fonts = {
        -- 阿里妈妈方圆体：方中带圆，可爱且清晰
        { family = "sans", weights = {
            normal = "Fonts/AlimamaFangYuanTi-Regular.ttf",
            bold = "Fonts/AlimamaFangYuanTi-Regular.ttf",
        } },
    },
    colors = {
        primary = COLORS.primary,
        primaryHover = COLORS.primaryHover,
        primaryPressed = COLORS.primaryPressed,
        secondary = COLORS.surfacePink,
        secondaryHover = { 255, 220, 228, 255 },
        secondaryPressed = { 245, 200, 212, 255 },
        success = COLORS.mint,
        successHover = { 90, 210, 185, 255 },
        error = COLORS.coral,
        errorHover = { 255, 130, 150, 255 },
        warning = COLORS.lemon,
        background = COLORS.canvas,
        surface = COLORS.surface,
        surfaceHover = COLORS.surfacePink,
        text = COLORS.text,
        textSecondary = COLORS.muted,
        textDisabled = { 170, 160, 170, 255 },
        border = COLORS.line,
        borderFocus = COLORS.primary,
        disabled = COLORS.disabled,
        disabledText = { 170, 160, 170, 255 },
    },
    radius = { none = 0, sm = 10, md = 16, lg = 22, xl = 28, full = 999 },
    componentDefaults = { fontWeight = "bold" },
    components = {
        Button = {
            height = 44, fontSize = 12, borderRadius = 22,
            borderWidth = 0, borderColor = COLORS.line,
            boxShadow = false, hoverBoxShadow = false,
            pressedBoxShadow = false,
            transition = "backgroundColor 0.15s easeOut",
        },
    },
})

---@type NVGContextWrapper
local nvgContext_ = nil
local fontId_ = -1
local simulation_ = Simulation.New()
local companySession_ = nil
local rankingProvider_ = nil
local isOnlineMode_ = IsNetworkMode() and not IsServerMode()
local characterEditor_ = CharacterEditor.New()
---@type table|nil
local playerProfile_ = nil
---@type table|nil
local onboarding_ = nil
local rivalRankAvatars_ = {
    CharacterEditor.CreateRandomAppearance("星野澪"),
    CharacterEditor.CreateRandomAppearance("沈知夏"),
}
local function GetStressActorCount()
    for _, argument in ipairs(GetArguments()) do
        local count = argument:match("^%-character%-stress=(%d+)$")
        if count then return math.max(1, math.min(30, tonumber(count))) end
    end
    return 3
end

local stressActorCount_ = GetStressActorCount()
local practiceRoomSimulation_ = PracticeRoomSimulation.New(CharacterEditor.CreateRandomAppearance, stressActorCount_)
local officeManagerSimulation_ = PracticeRoomSimulation.New(function(name)
    local appearance = CharacterEditor.NormalizeAppearance(characterEditor_:GetAvatar())
    appearance.name = name
    return appearance
end, 1)
local activePage_ = "rooms"
local activeRoom_ = "office"
local activeModalKey_ = nil
local activeModal_ = nil
local editedIdolId_ = nil
local elapsed_ = 0
local perfLogAccumulator_ = 0
local uiRoot_ = nil
local refreshAccumulator_ = 0
local saveAccumulator_ = 0
local saveDirty_ = false
-- 列表页自动全量重建会闪烁；仅房间页较勤刷新时间/通知
local LIST_PAGE_REFRESH_SEC = 8
local ROOM_PAGE_REFRESH_SEC = 2
-- 单行顶栏：头像跨两行 + 公司名/时间 + 经纪人与资源胶囊同行
local TOPBAR_HEIGHT = 100
local ROOM_TAB_HEIGHT = 52
local ROOM_TAB_GAP = 14
-- 页签必须完全落在资源栏下方，避免和资金/粉丝胶囊重叠。
local ROOM_TAB_TOP = TOPBAR_HEIGHT + ROOM_TAB_GAP
-- 练习室选中后会出现第二排子页签（练习室 / +扩建）。
local PRACTICE_SUBTAB_HEIGHT = 56
local PRACTICE_SUBTAB_GAP = 8
-- 地面左右拉通，角色走在地面顶边上。
local ROOM_VIEWPORT = { x = 0, y = 0.228, w = 1, h = 0.485 }
local FLOOR_RATIO = 0.70
local recruitListSignature_ = nil
local draggedRoomActor_ = nil
local draggedRoomSimulation_ = nil
local activeDragTouchId_ = nil

local ROOM_NAMES = {
    office = "办公室",
    practice = "练习室",
    studio = "录音棚",
    classroom = "教学室",
    lounge = "休息室",
    storage = "物料仓库", -- 兼容旧
}

local ROOM_ORDER = { "office", "practice", "studio", "classroom", "lounge" }


-- 原型模态：配置表驱动（标题/副标题/body/footer）
local prototypeModalConfig_ = nil

local PAGE_NAMES = {
    rooms = "房间",
    rank = "排名",
    recruit = "招募",
    produce = "制作",
    groups = "组合",
    report = "报告",
    character = "形象工作室",
    -- 兼容旧 id
    lobby = "房间",
    production = "制作",
    inventory = "制作",
}

local function GetLogicalPointer(x, y)
    local dpr = graphics:GetDPR()
    return x / dpr, y / dpr
end

local function GetRoomDragContext(logicalX, logicalY)
    local physicalWidth, physicalHeight = graphics:GetWidth(), graphics:GetHeight()
    local dpr = graphics:GetDPR()
    local width, height = physicalWidth / dpr, physicalHeight / dpr
    -- 与 RoomRenderer 共享同一房间视口，保证放大后拖拽命中仍准确。
    local roomX = width * ROOM_VIEWPORT.x
    local roomWidth = width * ROOM_VIEWPORT.w
    local roomY, roomHeight = height * ROOM_VIEWPORT.y, height * ROOM_VIEWPORT.h
    local activityX, activityY, activityWidth, activityHeight
    local actorSimulation

    local floorY = roomY + roomHeight * FLOOR_RATIO
    local floorH = math.max(1, height * 0.78 - floorY)
    if activeRoom_ == "office" then
        activityX = 0
        activityY = floorY
        activityWidth = width
        activityHeight = floorH
        actorSimulation = officeManagerSimulation_
    elseif activeRoom_ == "practice" or activeRoom_ == "lounge" then
        activityX = 0
        activityY = floorY
        activityWidth = width
        activityHeight = floorH
        actorSimulation = practiceRoomSimulation_
    else
        return nil, 0, 0
    end

    return actorSimulation,
        (logicalX - activityX) / activityWidth,
        (logicalY - activityY) / activityHeight
end

local function CanDragRoomActor()
    return (activePage_ == "rooms" or activePage_ == "lobby")
        and (activeRoom_ == "office" or activeRoom_ == "practice" or activeRoom_ == "lounge")
end

local function BeginRoomActorDrag(physicalX, physicalY)
    if not CanDragRoomActor() then return false end
    local logicalX, logicalY = GetLogicalPointer(physicalX, physicalY)
    local actorSimulation, actorX, actorY = GetRoomDragContext(logicalX, logicalY)
    if not actorSimulation then return false end

    local actor = actorSimulation:FindActorAt(actorX, actorY)
    if not actor then return false end

    draggedRoomActor_ = actor
    draggedRoomSimulation_ = actorSimulation
    actorSimulation:BeginDrag(actor, actorX, actorY)
    print("[ROOM] 拎起角色：" .. actor.name)
    return true
end

local function UpdateRoomActorDrag(physicalX, physicalY)
    if not draggedRoomActor_ or not draggedRoomSimulation_ then return end
    local logicalX, logicalY = GetLogicalPointer(physicalX, physicalY)
    local actorSimulation, actorX, actorY = GetRoomDragContext(logicalX, logicalY)
    if actorSimulation ~= draggedRoomSimulation_ then return end
    draggedRoomSimulation_:DragTo(draggedRoomActor_, actorX, actorY)
end

local function EndRoomActorDrag()
    if not draggedRoomActor_ or not draggedRoomSimulation_ then return end
    print("[ROOM] 放下角色：" .. draggedRoomActor_.name)
    draggedRoomSimulation_:EndDrag(draggedRoomActor_)
    draggedRoomActor_ = nil
    draggedRoomSimulation_ = nil
end

local function FormatNumber(value)
    value = tonumber(value) or 0
    if value >= 10000 or value <= -10000 then return string.format("%.1f 万", value / 10000) end
    return tostring(math.floor(value + (value >= 0 and 0.5 or -0.5)))
end


local SetNotice
local GetRecruitListSignature

local function SaveGameProgress(manual)
    if not companySession_ then return false end
    local ok, message = companySession_:Save(manual)
    if message and message ~= "" and manual then SetNotice(message) end
    if ok then
        saveDirty_ = false
        saveAccumulator_ = 0
        print("[SAVE] 经营进度已保存（" .. companySession_:GetSource() .. "）。")
    end
    return ok
end

local function MarkGameSaveDirty()
    saveDirty_ = true
end

local function LoadGameProgress()
    if not companySession_ then return false end
    local ok, message = companySession_:LoadOrBootstrap()
    print("[SAVE] " .. tostring(message))
    if not ok then MarkGameSaveDirty() end
    return ok
end

SetNotice = function(message)
    if simulation_.state then
        simulation_.state.notice = message
    end
    simulation_.notice = message
    print("[LUMEN] " .. message)
end

local function RunCommand(command, payload)
    if not companySession_ then return false, "经营会话尚未初始化。" end
    local ok, message, result = companySession_:Execute(command, payload or {})
    if ok and command == "ExpandPracticeRoom" and result and result.id then
        Shared.ui.selectedPracticeRoomId = result.id
        print("[ROOM] 扩建成功，切到 " .. tostring(result.id))
    end
    SetNotice(message)
    if not companySession_:IsOnline() then
        MarkGameSaveDirty()
        if not (activeModal_ and activeModalKey_) then
            BuildUI()
        elseif not ok then
            print("[CMD] " .. tostring(command) .. " 失败：" .. tostring(message))
        end
    end
    return ok, message
end

local function ClosePrototypeModal()
    if activeModal_ then
        activeModal_:Close()
        activeModal_ = nil
    end
    activeModalKey_ = nil
    prototypeModalConfig_ = nil
end

local function RefreshPrototypeModal()
    if not activeModal_ or not prototypeModalConfig_ then return end
    activeModal_:ClearContent()
    if prototypeModalConfig_.subtitle and prototypeModalConfig_.subtitle ~= "" then
        activeModal_:AddContent(UI.Label {
            text = prototypeModalConfig_.subtitle,
            fontSize = 11,
            fontColor = COLORS.caption,
            whiteSpace = "normal",
        })
    end
    if prototypeModalConfig_.body then
        activeModal_:AddContent(prototypeModalConfig_.body())
    end
    if prototypeModalConfig_.footer then
        activeModal_:SetFooter(prototypeModalConfig_.footer(ClosePrototypeModal))
    end
end

local function OpenPrototypeModal(config)
    if not config then return end
    ClosePrototypeModal()
    prototypeModalConfig_ = config
    activeModalKey_ = config.key or "prototype"
    activeModal_ = UI.Modal {
        size = config.modalSize or "md",
        title = config.title or "",
        contentPadding = config.contentPadding or 14,
        contentGap = config.contentGap or 8,
        footerPadding = config.footerPadding,
        headerHeight = config.headerHeight,
        borderRadius = 22,
        borderWidth = 0,
        borderColor = COLORS.line,
        backgroundColor = COLORS.surface,
        headerBgColor = config.headerBgColor,
        titleTextColor = config.titleTextColor,
        closeIconColor = config.closeIconColor,
        headerBorderWidth = config.headerBorderWidth,
        headerStripeColor = config.headerStripeColor,
        headerStripeHeight = config.headerStripeHeight,
        contentBgColor = config.contentBgColor,
        footerBorderWidth = config.footerBorderWidth,
        boxShadow = MODAL_SHADOW,
        closeOnOverlay = false, -- 防误触
        closeOnEscape = true,
        showCloseButton = true,
        onClose = function()
            activeModal_ = nil
            activeModalKey_ = nil
            prototypeModalConfig_ = nil
        end,
    }
    if config.subtitle and config.subtitle ~= "" then
        activeModal_:AddContent(UI.Label {
            text = config.subtitle,
            fontSize = 11,
            fontColor = COLORS.caption,
            whiteSpace = "normal",
        })
    end
    if config.body then
        activeModal_:AddContent(config.body())
    end
    if config.footer then
        activeModal_:SetFooter(config.footer(ClosePrototypeModal))
    end
    activeModal_:Open()
    activeModal_.animProgress_ = 1
    activeModal_.targetAnimProgress_ = 1
end

local function SyncOfficeManager(profile)
    local actor = officeManagerSimulation_:GetActors()[1]
    if not actor then return end

    local manager = profile and profile.manager or nil
    local appearance = manager and manager.appearance or characterEditor_:GetAvatar()
    local managerName = manager and manager.name or appearance.name or "经纪人"

    actor.name = managerName
    actor.appearance = CharacterEditor.NormalizeAppearance(appearance)
    actor.appearance.name = managerName
    actor.wanderOnly = true
    actor.wanderLabel = managerName
    actor.x = 0.52
    actor.y = 0.52
    officeManagerSimulation_:EnterState(actor, 1, true)
    print("[OFFICE] 经纪人已进入办公室：" .. managerName)
end

local function BeginIdolAppearanceEdit(idolId)
    local idol = simulation_.state and simulation_.state.idols and simulation_.state.idols[idolId]
    if not idol then
        SetNotice("成员不存在")
        return
    end

    local appearance = idol.appearance
    if type(appearance) ~= "table" then
        appearance = CharacterEditor.CreateDefaultAppearance(idol.name)
        idol.appearance = appearance
        print("[CHARACTER] 成员缺少外形数据，已生成默认外形：" .. tostring(idol.name))
    end
    appearance = CharacterEditor.NormalizeAppearance(appearance)
    appearance.name = idol.name or appearance.name
    idol.appearance = appearance

    editedIdolId_ = idolId
    characterEditor_:SetCurrent(appearance)
    characterEditor_:SetCurrentName(idol.name)
    ClosePrototypeModal()
    activePage_ = "character"
    SetNotice("正在编辑「" .. tostring(idol.name) .. "」的外形。")
    BuildUI()
end

local function FinishIdolAppearanceEdit()
    local idol = editedIdolId_ and simulation_.state.idols[editedIdolId_]
    editedIdolId_ = nil
    activePage_ = "recruit"
    SetNotice(idol and ("已应用「" .. tostring(idol.name) .. "」的新外形。") or "外形编辑已结束。")
    BuildUI()
end

local function SelectPage(page)
    if onboarding_ and onboarding_:IsBlocking() then return end
    EndRoomActorDrag()
    activeDragTouchId_ = nil
    activePage_ = page
    SetNotice("已进入「" .. PAGE_NAMES[page] .. "」。")
    BuildUI()
end

local function GetPracticeRooms()
    local rooms = simulation_ and simulation_.state
        and simulation_.state.rooms
        and simulation_.state.rooms.practice
        and simulation_.state.rooms.practice.rooms
    if type(rooms) ~= "table" or #rooms == 0 then
        return { { id = "practice_1", capacity = 6, teacherId = nil } }
    end
    return rooms
end

local function EnsureSelectedPracticeRoom()
    local rooms = GetPracticeRooms()
    local current = Shared.ui.selectedPracticeRoomId
    for _, room in ipairs(rooms) do
        if room.id == current then
            return current
        end
    end
    Shared.ui.selectedPracticeRoomId = rooms[1].id
    return rooms[1].id
end

local function SelectPracticeRoom(roomId)
    EndRoomActorDrag()
    Shared.ui.selectedPracticeRoomId = roomId or "practice_1"
    print("[ROOM] 选中练习室：" .. tostring(Shared.ui.selectedPracticeRoomId))
    SetNotice("已选中「练习室」。")
    BuildUI()
end

local function SelectRoom(room)
    EndRoomActorDrag()
    activeDragTouchId_ = nil
    activeRoom_ = room
    if room == "practice" then
        EnsureSelectedPracticeRoom()
    end
    SetNotice("已进入房间「" .. (ROOM_NAMES[room] or room) .. "」。")
    BuildUI()
end




local function Card(children)
    return UI.Panel {
        padding = 12, borderRadius = 0,
        backgroundColor = COLORS.surface, borderColor = COLORS.dark, borderWidth = 2,
        boxShadow = PANEL_SHADOW, gap = 4,
        children = children,
    }
end

local function SectionLabel(text)
    return UI.Label {
        text = text, fontSize = 12, fontWeight = "bold", fontColor = COLORS.mintText,
        textStroke = { width = 1, color = COLORS.canvas },
    }
end



local function GetM2Context()
    return {
        UI = UI,
        COLORS = COLORS,
        PANEL_SHADOW = PANEL_SHADOW,
        simulation = simulation_,
        rankingProvider = rankingProvider_,
        playerProfile = playerProfile_,
        characterEditor = characterEditor_,
        AvatarPortrait = AvatarPortrait,
        CharacterFigure = CharacterFigure,
        Card = Card,
        SectionLabel = SectionLabel,
        RunCommand = RunCommand,
        CanRunCommand = function(command)
            return companySession_ and companySession_:CanExecute(command) or false
        end,
        SetNotice = SetNotice,
        OpenModal = OpenPrototypeModal,
        CloseModal = ClosePrototypeModal,
        RefreshModal = RefreshPrototypeModal,
        Rebuild = function()
            if not (activeModal_ and activeModalKey_) then BuildUI() end
        end,
        BeginIdolAppearanceEdit = BeginIdolAppearanceEdit,
        FinishIdolAppearanceEdit = FinishIdolAppearanceEdit,
        editedIdol = editedIdolId_ and simulation_.state.idols[editedIdolId_] or nil,
        SelectPage = SelectPage,
        SelectRoom = SelectRoom,
    }
end

local function BuildPageContent()
    local ctx = GetM2Context()
    if activePage_ == "rank" then return M2Pages.BuildRank(ctx) end
    if activePage_ == "recruit" then return M2Pages.BuildRecruit(ctx) end
    if activePage_ == "produce" or activePage_ == "production" or activePage_ == "inventory" then
        return M2Pages.BuildProduce(ctx)
    end
    if activePage_ == "groups" then return M2Pages.BuildGroups(ctx) end
    if activePage_ == "report" then return M2Pages.BuildReport(ctx) end
    if activePage_ == "character" then return CharacterPage.Build(GetM2Context()) end
    return {}
end

local function ResourceCapsule(label, value)
    return UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "center",
        gap = 3,
        height = 22,
        padding = { 0, 8 },
        borderRadius = 999,
        backgroundColor = { 255, 255, 255, 28 },
        flexShrink = 1,
        children = {
            UI.Label { text = label, fontSize = 9, fontColor = { 255, 255, 255, 180 }, maxLines = 1 },
            UI.Label { text = value, fontSize = 11, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
        },
    }
end

local function RoomTabButton(label, selected, onClick)
    return UI.Button {
        text = label,
        variant = selected and "primary" or "secondary",
        flexGrow = 1, flexBasis = 0, flexShrink = 1,
        height = ROOM_TAB_HEIGHT,
        fontSize = 12,
        fontWeight = "bold",
        borderRadius = 16,
        borderWidth = 0,
        backgroundColor = selected and COLORS.tabSelected or COLORS.tabIdle,
        textColor = selected and COLORS.white or COLORS.text,
        boxShadow = { { x = 0, y = 3, blur = 8, color = { 40, 20, 40, 28 } } },
        onClick = onClick,
    }
end

local function PracticeRoomStatus(room)
    if not room then return "空闲" end
    local schedules = simulation_ and simulation_.state and simulation_.state.schedules or {}
    for _, schedule in ipairs(schedules) do
        if schedule.roomId == room.id and schedule.kind == "practice" then
            return "使用中"
        end
    end
    return "空闲"
end

local function PracticeSubTab(room, selected, onClick)
    local bg = selected and COLORS.primary or COLORS.surface
    local fg = selected and COLORS.white or COLORS.text
    return UI.Panel {
        width = 72,
        height = PRACTICE_SUBTAB_HEIGHT,
        padding = { 6, 4 },
        borderRadius = 16,
        backgroundColor = bg,
        alignItems = "center",
        justifyContent = "center",
        gap = 2,
        boxShadow = { { x = 0, y = 3, blur = 8, color = { 40, 20, 40, 28 } } },
        onClick = onClick,
        children = {
            UI.Label {
                text = "练习室",
                fontSize = 12,
                fontWeight = "bold",
                fontColor = fg,
                textAlign = "center",
                maxLines = 1,
            },
            UI.Label {
                text = PracticeRoomStatus(room),
                fontSize = 10,
                fontWeight = "bold",
                fontColor = fg,
                textAlign = "center",
                maxLines = 1,
            },
        },
    }
end

local function ExpandPracticeTab()
    return UI.Panel {
        width = 72,
        height = PRACTICE_SUBTAB_HEIGHT,
        padding = { 6, 4 },
        borderRadius = 16,
        backgroundColor = COLORS.surface,
        alignItems = "center",
        justifyContent = "center",
        gap = 2,
        boxShadow = { { x = 0, y = 3, blur = 8, color = { 40, 20, 40, 28 } } },
        onClick = function()
            RunCommand("ExpandPracticeRoom", {})
        end,
        children = {
            UI.Label {
                text = "+ 扩建",
                fontSize = 12,
                fontWeight = "bold",
                fontColor = COLORS.text,
                textAlign = "center",
                maxLines = 1,
            },
            UI.Label {
                text = "¥60,000",
                fontSize = 10,
                fontWeight = "bold",
                fontColor = COLORS.caption,
                textAlign = "center",
                maxLines = 1,
            },
        },
    }
end

local function BuildPracticeSubTabs()
    local selectedId = EnsureSelectedPracticeRoom()
    local rooms = GetPracticeRooms()
    local kids = {}
    for _, room in ipairs(rooms) do
        local roomId = room.id
        table.insert(kids, PracticeSubTab(room, roomId == selectedId, function()
            SelectPracticeRoom(roomId)
        end))
    end
    if #rooms < 4 then
        table.insert(kids, ExpandPracticeTab())
    end
    return UI.Panel {
        position = "absolute",
        left = 12,
        right = 12,
        top = ROOM_TAB_TOP + ROOM_TAB_HEIGHT + PRACTICE_SUBTAB_GAP,
        height = PRACTICE_SUBTAB_HEIGHT,
        flexDirection = "row",
        justifyContent = "center",
        alignItems = "center",
        gap = 8,
        pointerEvents = "auto",
        children = kids,
    }
end


function BuildUI()
    -- 原型模态打开时：禁止整页每帧重绘（防丢点击/闪烁）
    if activeModal_ and activeModalKey_ and prototypeModalConfig_ then
        return
    end

    local resources = simulation_:GetResources()
    local companyName = simulation_:GetCompanyName()
    local managerName = simulation_:GetManagerName()
    local managerAppearance = playerProfile_ and playerProfile_.manager and playerProfile_.manager.appearance
        or characterEditor_:GetAvatar()
    local isRoomsPage = (activePage_ == "rooms" or activePage_ == "lobby")
    local badges = simulation_.GetHudBadges and simulation_:GetHudBadges() or {}
    local reportCount = (badges.pendingShows or 0) + (badges.endingSoon or 0) + (badges.demoReady or 0)
    local reportLabel = reportCount > 0 and ("报告 " .. tostring(reportCount)) or "报告"

    local navigation = {
        { id = "rank", text = "排名" },
        { id = "recruit", text = "成员" },
        { id = "rooms", text = "房间" },
        { id = "produce", text = "制作" },
        { id = "groups", text = "组合" },
    }
    local navButtons = {}
    for _, item in ipairs(navigation) do
        local selected = activePage_ == item.id or (item.id == "rooms" and activePage_ == "lobby")
        local pageId = item.id
        table.insert(navButtons, UI.Button {
            text = item.text,
            variant = selected and "primary" or "secondary",
            flexGrow = 1, flexBasis = 0, flexShrink = 1,
            height = "100%",
            fontSize = 13,
            fontWeight = "bold",
            borderRadius = 0,
            borderWidth = 0,
            backgroundColor = selected and { 255, 236, 240, 255 } or { 0, 0, 0, 0 },
            onClick = function() SelectPage(pageId) end,
        })
    end

    local children = {
        -- 顶栏：头像 | 公司名+时间 / 经纪人+资源胶囊
        UI.Panel {
            position = "absolute", top = 0, left = 0, right = 0,
            height = TOPBAR_HEIGHT, padding = { 12, 14, 12, 14 },
            flexDirection = "row",
            alignItems = "center",
            gap = 12,
            backgroundColor = COLORS.topbar,
            overflow = "visible",
            pointerEvents = "box-none",
            children = {
                AvatarPortrait {
                    appearance = managerAppearance,
                    width = 56, height = 56,
                    flexShrink = 0,
                    maskColor = COLORS.topbar,
                },
                UI.Panel {
                    flexGrow = 1,
                    flexShrink = 1,
                    gap = 6,
                    justifyContent = "center",
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            justifyContent = "space-between",
                            gap = 8,
                            children = {
                                UI.Label {
                                    text = companyName,
                                    flexGrow = 1,
                                    flexShrink = 1,
                                    fontSize = 16,
                                    fontWeight = "bold",
                                    fontColor = COLORS.white,
                                    maxLines = 1,
                                },
                                UI.Label {
                                    text = simulation_:GetClockText(),
                                    flexShrink = 0,
                                    fontSize = 16,
                                    fontWeight = "bold",
                                    fontColor = COLORS.white,
                                    maxLines = 1,
                                },
                            },
                        },
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            children = {
                                UI.Label {
                                    text = managerName,
                                    flexShrink = 0,
                                    fontSize = 11,
                                    fontColor = COLORS.heroSub,
                                    maxLines = 1,
                                },
                                ResourceCapsule("资金", FormatNumber(resources.cash)),
                                ResourceCapsule("粉丝", FormatNumber(resources.fans)),
                                ResourceCapsule("灵感", FormatNumber(resources.inspiration)),
                            },
                        },
                    },
                },
            },
        },
        -- 底栏：纯文字填满
        UI.Panel {
            position = "absolute", left = 0, right = 0, bottom = 0, height = 60,
            flexDirection = "row", gap = 0, padding = { 4, 0 },
            backgroundColor = COLORS.surface,
            boxShadow = { { x = 0, y = -4, blur = 16, color = { 40, 20, 40, 28 } } },
            pointerEvents = "box-none",
            children = navButtons,
        },
    }

    if isRoomsPage then
        local roomTabs = {}
        for _, roomId in ipairs(ROOM_ORDER) do
            local rid = roomId
            local selected = activeRoom_ == rid
            table.insert(roomTabs, RoomTabButton(
                ROOM_NAMES[rid],
                selected,
                function() SelectRoom(rid) end
            ))
        end
        table.insert(children, UI.Panel {
            position = "absolute", left = 12, right = 12, top = ROOM_TAB_TOP, height = ROOM_TAB_HEIGHT,
            flexDirection = "row", gap = 8, pointerEvents = "auto",
            children = roomTabs,
        })

        local showPracticeSubTabs = activeRoom_ == "practice"
        if showPracticeSubTabs then
            table.insert(children, BuildPracticeSubTabs())
        end

        local headerBottom = ROOM_TAB_TOP + ROOM_TAB_HEIGHT + (showPracticeSubTabs and (PRACTICE_SUBTAB_GAP + PRACTICE_SUBTAB_HEIGHT) or 0)
        table.insert(children, UI.Panel {
            position = "absolute", top = headerBottom + 8, right = 16,
            pointerEvents = "auto",
            children = {
                UI.Button {
                    text = reportLabel,
                    variant = "primary",
                    width = reportCount > 0 and 84 or 68, height = 36, fontSize = 12,
                    borderRadius = 999, borderWidth = 0,
                    onClick = function() SelectPage("report") end,
                },
            },
        })

        -- 中间场景透传
        table.insert(children, UI.Panel {
            position = "absolute", left = 0, right = 0, top = headerBottom + 8, bottom = "24%",
            backgroundColor = { 0, 0, 0, 0 },
            pointerEvents = "none",
            children = {},
        })

        -- 底部操作卡随房间略上移
        table.insert(children, UI.Panel {
            position = "absolute", left = 0, right = 0, top = "76%", bottom = 60,
            padding = { 14, 16, 10, 16 }, gap = 8,
            backgroundColor = COLORS.surface,
            borderRadius = { 24, 24, 0, 0 },
            boxShadow = { { x = 0, y = -6, blur = 18, color = { 40, 20, 40, 30 } } },
            overflow = "hidden",
            pointerEvents = "auto",
            children = {
                M2Pages.BuildRoomActionGrid(GetM2Context(), activeRoom_),
                UI.Label {
                    text = simulation_:GetNotice() or "",
                    fontSize = 9, fontColor = COLORS.caption, maxLines = 1, whiteSpace = "normal",
                },
            },
        })
    elseif activePage_ == "character" then
        -- 角色预览由底层 NanoVG 绘制，此层必须透明，避免遮挡成员形象。
        table.insert(children, UI.Panel {
            position = "absolute", left = 0, right = 0, top = TOPBAR_HEIGHT, bottom = 60,
            backgroundColor = { 0, 0, 0, 0 },
            pointerEvents = "none",
            children = {},
        })
        table.insert(children, UI.Panel {
            position = "absolute", left = 12, right = 12, top = "50%", height = "40%",
            padding = 12, gap = 6,
            backgroundColor = COLORS.surface, borderRadius = 20,
            boxShadow = PANEL_SHADOW, overflow = "hidden", pointerEvents = "auto",
            children = {
                UI.ScrollView { flexGrow = 1, scrollY = true, gap = 6, children = CharacterPage.Build(GetM2Context()) },
            },
        })
    else
        -- 内容区紧贴顶栏底部，避免露出底层深色缝
        table.insert(children, UI.Panel {
            position = "absolute", left = 0, right = 0, top = TOPBAR_HEIGHT, bottom = 60,
            backgroundColor = COLORS.canvas,
            pointerEvents = "none",
            children = {},
        })
        table.insert(children, UI.Panel {
            position = "absolute", left = 12, right = 12, top = TOPBAR_HEIGHT + 8, bottom = 68,
            padding = 4, gap = 6,
            backgroundColor = COLORS.canvas,
            overflow = "hidden", pointerEvents = "auto",
            children = {
                UI.ScrollView {
                    flexGrow = 1, flexBasis = 0, scrollY = true, scrollX = false,
                    showScrollbar = false, gap = 10,
                    children = BuildPageContent(),
                },
                UI.Label {
                    text = simulation_:GetNotice() or "",
                    fontSize = 9, fontColor = COLORS.caption, maxLines = 1,
                },
            },
        })
    end

    -- 根节点透明：房间场景由 NanoVG 在底层绘制
    uiRoot_ = UI.Panel {
        width = "100%", height = "100%",
        backgroundColor = { 0, 0, 0, 0 },
        pointerEvents = "box-none",
        children = {
            -- 全宽顶栏底色只覆盖资源栏，不再把房间页签吃进深色顶栏。
            UI.Panel {
                position = "absolute", top = 0, left = 0, right = 0,
                height = TOPBAR_HEIGHT,
                backgroundColor = COLORS.topbar,
                pointerEvents = "none",
                children = {},
            },
            UI.SafeAreaView {
                width = "100%", height = "100%",
                edges = { "top", "bottom" },
                backgroundColor = { 0, 0, 0, 0 },
                pointerEvents = "box-none",
                children = children,
            },
        },
    }
    if activePage_ == "recruit" then
        recruitListSignature_ = GetRecruitListSignature()
    end
    UI.SetRoot(uiRoot_, true)
end

function BuildRootUI()
    if onboarding_ and onboarding_:IsBlocking() then
        uiRoot_ = OnboardingUI.Build(onboarding_)
        UI.SetRoot(uiRoot_, true)
        return
    end
    BuildUI()
end

GetRecruitListSignature = function()
    local status = simulation_:GetRecruitmentStatus()
    local parts = {}
    for _, idol in ipairs(simulation_:GetIdols()) do
        table.insert(parts, tostring(idol.id))
    end
    local audition = status.audition
    if audition and audition.active then
        table.insert(parts, "audition:" .. tostring(audition.tier))
        for _, card in ipairs(audition.cards or {}) do
            local candidate = card.candidate or {}
            table.insert(parts, table.concat({
                tostring(candidate.id or candidate.name or ""),
                card.signed and "signed" or "",
                card.dismissed and "dismissed" or "",
            }, ":"))
        end
    end
    return table.concat(parts, "|")
end

local function SetupCompanySession(profile)
    if companySession_ then return end
    if isOnlineMode_ and not profile then return end
    if not isOnlineMode_ then
        companySession_ = LocalCompanySession.New(simulation_, PlayerProfile, { rivalRankAvatars = rivalRankAvatars_ })
        rankingProvider_ = companySession_:GetRankingProvider()
        companySession_:Start(profile)
        return
    end

    local localFallback = LocalCompanySession.New(simulation_, PlayerProfile, { rivalRankAvatars = rivalRankAvatars_ })
    localFallback:Start(profile)
    companySession_ = RemoteCompanySessionAdapter.New(localFallback)
    rankingProvider_ = companySession_:GetRankingProvider()
    companySession_:SetStateListener(function(snapshot)
        local ok, message = simulation_:ImportSaveData(snapshot.state)
        if not ok then
            print("[NETWORK] 权威状态导入失败：" .. tostring(message) .. "，本地暂用调试种子")
            simulation_:BootstrapNewGame({ debugSeed = true })
            if type(snapshot.profile) == "table" then
                playerProfile_ = snapshot.profile
                simulation_:SetPlayerProfile(playerProfile_)
            end
            SetNotice("服务器旧档已作废，等待权威服重建新档…")
            BuildUI()
            return
        end
        if type(snapshot.profile) == "table" then
            playerProfile_ = snapshot.profile
            simulation_:SetPlayerProfile(playerProfile_)
            SyncOfficeManager(playerProfile_)
        end
        saveDirty_ = false
        SetNotice("服务器经营状态已同步，版本 " .. tostring(snapshot.revision or 0)
            .. "，竞争池 " .. tostring(snapshot.competitionPoolId or "未分配") .. "。")
        if activePage_ ~= "recruit" or recruitListSignature_ ~= GetRecruitListSignature() then
            BuildUI()
        end
    end)
    companySession_:SetRankingListener(function()
        if activePage_ == "rank" then BuildUI() end
    end)
    companySession_:SetStatusListener(function(status, message)
        print("[NETWORK] " .. status .. "：" .. message)
        if status == "disconnected" or status == "unavailable" then
            SetNotice(message)
        elseif status == "command_rejected" then
            SetNotice(message)
            BuildUI()
        end
    end)
    companySession_:Start(profile)
end

function Start()
    SampleStart()
    graphics.windowTitle = isOnlineMode_ and "LUMEN 娱乐 · 在线经营" or "LUMEN 娱乐 · 单机竖屏原型"
    SampleInitMouseMode(MM_FREE)
    nvgContext_ = nvgCreate(1)
    if not nvgContext_ then print("ERROR: 无法创建 NanoVG 上下文") return end
    fontId_ = nvgCreateFont(nvgContext_, "lumen", "Fonts/AlimamaFangYuanTi-Regular.ttf")
    if fontId_ == -1 then print("ERROR: 无法加载 Fonts/AlimamaFangYuanTi-Regular.ttf") return end

    UI.Init({ theme = LUMEN_THEME, scale = UI.Scale.DEFAULT, autoEvents = { input = true, update = true, render = true } })
    onboarding_ = Onboarding.New(characterEditor_, {
        onChanged = function() BuildRootUI() end,
        onCompleted = function(profile)
            playerProfile_ = profile
            simulation_:SetPlayerProfile(profile)
            SyncOfficeManager(profile)
            SetupCompanySession(profile)
            SetNotice("欢迎，" .. profile.manager.name .. "。你的娱乐公司正式开业。")
            BuildUI()
        end,
    })
    onboarding_:Initialize()
    if stressActorCount_ > 3 then
        onboarding_ = nil
        activePage_ = "rooms"
        activeRoom_ = "practice"
    end
    playerProfile_ = onboarding_ and onboarding_:GetProfile() or nil
    SetupCompanySession(playerProfile_)
    if not isOnlineMode_ then
        LoadGameProgress()
    elseif not playerProfile_ then
        simulation_:BootstrapNewGame({ debugSeed = true })
    end
    SyncOfficeManager(playerProfile_)
    SubscribeToEvent(nvgContext_, "NanoVGRender", "HandleNanoVGRender")
    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("MouseButtonDown", "HandlePracticeMouseDown")
    SubscribeToEvent("MouseMove", "HandlePracticeMouseMove")
    SubscribeToEvent("MouseButtonUp", "HandlePracticeMouseUp")
    SubscribeToEvent("TouchBegin", "HandlePracticeTouchBegin")
    SubscribeToEvent("TouchMove", "HandlePracticeTouchMove")
    SubscribeToEvent("TouchEnd", "HandlePracticeTouchEnd")
    BuildRootUI()
    print("[LUMEN] 启动流程已加载。")
    if stressActorCount_ > 3 then
        print(string.format("[PERF] 已启用角色压力模式：%d 名练习室角色。", stressActorCount_))
    end
end

function Stop()
    if companySession_ then companySession_:Stop() companySession_ = nil end
    UI.Shutdown()
    if nvgContext_ then nvgDelete(nvgContext_) nvgContext_ = nil end
end

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    local rawDelta = eventData:GetFloat("TimeStep")
    local delta = rawDelta
    if companySession_ and not (onboarding_ and onboarding_:IsBlocking()) then
        delta = select(1, companySession_:Update(rawDelta))
    end
    elapsed_ = elapsed_ + delta
    if onboarding_ and onboarding_:IsBlocking() then
        onboarding_:Tick(delta)
        return
    end

    if companySession_ and not companySession_:IsOnline() then
        saveDirty_ = companySession_.saveDirty == true
        saveAccumulator_ = 0
    end
    if stressActorCount_ <= 3 then
        local idols = simulation_:GetIdols()
        if activeRoom_ == "practice" then
            local roomId = Shared.ui.selectedPracticeRoomId or "practice_1"
            local filtered = {}
            for _, idol in ipairs(idols) do
                if (idol.roomId or "practice_1") == roomId then
                    table.insert(filtered, idol)
                end
            end
            practiceRoomSimulation_:SyncMembers(filtered, nil)
        else
            practiceRoomSimulation_:SyncMembers(idols, nil)
        end
    end
    practiceRoomSimulation_:Tick(delta)
    officeManagerSimulation_:Tick(delta)

    if stressActorCount_ > 3 then
        perfLogAccumulator_ = perfLogAccumulator_ + delta
        if perfLogAccumulator_ >= 5 then
            perfLogAccumulator_ = perfLogAccumulator_ - 5
            local stats = RoomRenderer.GetCharacterRenderStats()
            print(string.format("[PERF] FPS %.1f · 角色提交 %d · 可见完整 %d · 剔除 %d",
                GetTime():GetFramesPerSecond(), stats.submitted, stats.full, stats.culled))
        end
    end

    refreshAccumulator_ = refreshAccumulator_ + delta
    -- 原型/房间模态打开期间：禁止整页每帧重绘（防丢点击、闪烁）
    if activeModal_ and activeModalKey_ then
        if refreshAccumulator_ >= 1 then refreshAccumulator_ = 0 end
        return
    end
    -- 形象编辑页：仅用户操作时重建，保留滚动位置
    if activePage_ == "character" then
        if refreshAccumulator_ >= 1 then refreshAccumulator_ = 0 end
        return
    end
    -- 成员页保留当前列表实例；仅在切页、执行命令或候选/成员结构变化时重建。
    if activePage_ == "recruit" then
        if refreshAccumulator_ >= 1 then refreshAccumulator_ = 0 end
        return
    end
    -- 非成员页维持原有的定时刷新策略。
    local interval = (activePage_ == "rooms" or activePage_ == "lobby") and ROOM_PAGE_REFRESH_SEC or LIST_PAGE_REFRESH_SEC
    if refreshAccumulator_ >= interval then
        refreshAccumulator_ = 0
        BuildUI()
    end
end

---@param eventType string
---@param eventData MouseButtonDownEventData
function HandlePracticeMouseDown(eventType, eventData)
    if eventData:GetInt("Button") ~= MOUSEB_LEFT then return end
    BeginRoomActorDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
end

---@param eventType string
---@param eventData MouseMoveEventData
function HandlePracticeMouseMove(eventType, eventData)
    UpdateRoomActorDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
end

---@param eventType string
---@param eventData MouseButtonUpEventData
function HandlePracticeMouseUp(eventType, eventData)
    if eventData:GetInt("Button") == MOUSEB_LEFT then EndRoomActorDrag() end
end

---@param eventType string
---@param eventData TouchBeginEventData
function HandlePracticeTouchBegin(eventType, eventData)
    if activeDragTouchId_ ~= nil then return end
    if BeginRoomActorDrag(eventData:GetInt("X"), eventData:GetInt("Y")) then
        activeDragTouchId_ = eventData:GetInt("TouchID")
    end
end

---@param eventType string
---@param eventData TouchMoveEventData
function HandlePracticeTouchMove(eventType, eventData)
    if eventData:GetInt("TouchID") ~= activeDragTouchId_ then return end
    UpdateRoomActorDrag(eventData:GetInt("X"), eventData:GetInt("Y"))
end

---@param eventType string
---@param eventData TouchEndEventData
function HandlePracticeTouchEnd(eventType, eventData)
    if eventData:GetInt("TouchID") ~= activeDragTouchId_ then return end
    activeDragTouchId_ = nil
    EndRoomActorDrag()
end

function HandleNanoVGRender(eventType, eventData)
    if not nvgContext_ or fontId_ == -1 then return end
    local physicalWidth, physicalHeight = graphics:GetWidth(), graphics:GetHeight()
    local dpr = graphics:GetDPR()
    local logicalWidth, logicalHeight = physicalWidth / dpr, physicalHeight / dpr
    nvgBeginFrame(nvgContext_, logicalWidth, logicalHeight, dpr)
    if onboarding_ and onboarding_:IsBlocking() and onboarding_.state == "appearance" then
        characterEditor_:Draw(nvgContext_, fontId_, logicalWidth, logicalHeight, elapsed_, true)
    elseif onboarding_ and onboarding_:IsBlocking() then
        -- 非捏脸步骤使用 UI 组件中的圆形头像预览，不绘制房间背景。
    elseif activePage_ == "character" then
        characterEditor_:Draw(nvgContext_, fontId_, logicalWidth, logicalHeight, elapsed_)
    else
        RoomRenderer.Draw(nvgContext_, fontId_, logicalWidth, logicalHeight, simulation_, activeRoom_, elapsed_,
            activePage_ == "rooms" or activePage_ == "lobby", practiceRoomSimulation_, officeManagerSimulation_)
    end
    nvgEndFrame(nvgContext_)
end
