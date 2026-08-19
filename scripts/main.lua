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
local FloatingNotice = require("IdolCompany.UI.FloatingNotice")
local Time = require("IdolCompany.Core.Time")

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
    chipSelected = { 255, 150, 172, 255 },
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
-- 前向声明：弹窗函数定义在文件末尾，供顶部 BuildUI 的 onClick 引用
local OpenProfilePopup = nil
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
local floatingNotice_ = FloatingNotice.New()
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
local groupsPageSignature_ = nil
local draggedRoomActor_ = nil
local draggedRoomSimulation_ = nil
local activeDragTouchId_ = nil

local ROOM_NAMES = {
    office = "办公室",
    practice = "练习室",
    studio = "制作室",
    classroom = "教学室",
    lounge = "休息室",
    storage = "物料仓库", -- 兼容旧
}

-- 制作室子页签：录音棚（录音）/ 摄影棚（拍摄 MV）
local STUDIO_SUBTABS = {
    { id = "record", label = "录音棚" },
    { id = "mv", label = "摄影棚" },
}

local ROOM_ORDER = { "office", "practice", "studio", "classroom", "lounge" }


-- 原型模态：配置表驱动（标题/副标题/body/footer）
local prototypeModalConfig_ = nil

local PAGE_NAMES = {
    rooms = "房间",
    rank = "活动",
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
    elseif activeRoom_ == "practice" or activeRoom_ == "lounge" or activeRoom_ == "classroom" or activeRoom_ == "studio" then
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
        and (activeRoom_ == "office" or activeRoom_ == "practice" or activeRoom_ == "classroom" or activeRoom_ == "lounge" or activeRoom_ == "studio")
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
local GetGroupsPageSignature
local GetHudSignature
local GetRoomsPageSignature
local GetRankPageSignature
local GetProducePageSignature
local GetReportPageSignature
local RefreshLiveTexts
local hudSignature_ = nil
local roomsPageSignature_ = nil
local rankPageSignature_ = nil
local producePageSignature_ = nil
local reportPageSignature_ = nil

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

SetNotice = function(message, variant)
    if simulation_.state then
        simulation_.state.notice = message
    end
    simulation_.notice = message
    floatingNotice_:Show(message, variant or "warning")
    print("[LUMEN] " .. tostring(message))
end

local function RunCommand(command, payload, onCompleted)
    if not companySession_ then
        local message = "经营会话尚未初始化。"
        if onCompleted then onCompleted(false, message) end
        return false, message
    end
    local ok, message, result = companySession_:Execute(command, payload or {}, onCompleted)
    if ok and command == "ExpandPracticeRoom" and result and result.id then
        Shared.ui.selectedPracticeRoomId = result.id
        print("[ROOM] 扩建成功，切到 " .. tostring(result.id))
    end
    if command ~= "ResolveReleaseAlbum" then
        SetNotice(message)
    elseif not ok then
        SetNotice(message)
    end
    if not companySession_:IsOnline() then
        MarkGameSaveDirty()
        if command ~= "ResolveReleaseAlbum" and not (activeModal_ and activeModalKey_) then
            BuildUI()
        elseif not ok then
            print("[CMD] " .. tostring(command) .. " 失败：" .. tostring(message))
        end
    end
    return ok, message, result
end

local suppressModalDismiss_ = false

local function ClosePrototypeModal()
    if activeModal_ then
        suppressModalDismiss_ = true
        activeModal_:Close()
        suppressModalDismiss_ = false
        activeModal_ = nil
    end
    activeModalKey_ = nil
    prototypeModalConfig_ = nil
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
        showCloseButton = config.showCloseButton ~= false,
        maxHeight = config.modalMaxHeight,
        onClose = function()
            activeModal_ = nil
            activeModalKey_ = nil
            local dismiss = prototypeModalConfig_ and prototypeModalConfig_.onDismiss
            prototypeModalConfig_ = nil
            if dismiss and not suppressModalDismiss_ then
                dismiss()
            end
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
    if config.modalFit == "portrait" then
        local screenW = (UI.GetWidth and UI.GetWidth()) or 390
        local screenH = (UI.GetHeight and UI.GetHeight()) or 800
        local heightRatio = tonumber(config.modalHeightRatio) or 0.86
        local fitSize = {
            width = math.min(420, math.max(300, math.floor(screenW * 0.92))),
            maxHeight = math.floor(screenH * heightRatio),
        }
        local originalRender = activeModal_.Render
        activeModal_.Render = function(self, nvg)
            local saved = self.size_
            rawset(self, "size_", fitSize)
            originalRender(self, nvg)
            rawset(self, "size_", saved)
        end
    end
    activeModal_:Open()
    activeModal_.animProgress_ = 1
    activeModal_.targetAnimProgress_ = 1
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

local function SelectStudioSubTab(subTab)
    EndRoomActorDrag()
    Shared.ui.studioSubTab = subTab or "record"
    print("[ROOM] 制作室子页签：" .. tostring(Shared.ui.studioSubTab))
    SetNotice(Shared.ui.studioSubTab == "mv" and "已切换到「摄影棚」。" or "已切换到「录音棚」。")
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
        companySessionOnline = function()
            return companySession_ and companySession_:IsOnline() == true
        end,
        SetNotice = SetNotice,
        OpenModal = OpenPrototypeModal,
        CloseModal = ClosePrototypeModal,
        RefreshModal = RefreshPrototypeModal,
        SuppressModalDismiss = function()
            if prototypeModalConfig_ then
                prototypeModalConfig_.onDismiss = nil
            end
        end,
        GetActiveModal = function()
            return activeModal_
        end,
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

local function ResourceCapsule(label, value, valueId)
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
            UI.Label { id = valueId, text = value, fontSize = 11, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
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

-- 制作室子页签状态文案：录音中 / MV 拍摄中 / 空闲
local function StudioSubTabStatus(subTabId)
    local songs = simulation_ and simulation_.state and simulation_.state.songs or {}
    if subTabId == "record" then
        for _, song in pairs(songs) do
            if song.state == "recording" then
                return "录音中"
            end
        end
        return "空闲"
    end
    for _, song in pairs(songs) do
        if song.mvState == "shooting" then
            return "拍摄中"
        end
    end
    return "空闲"
end

local function StudioSubTabButton(def, selected, onClick)
    local bg = selected and COLORS.primary or COLORS.surface
    local fg = selected and COLORS.white or COLORS.text
    return UI.Panel {
        width = 84,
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
                text = def.label,
                fontSize = 12,
                fontWeight = "bold",
                fontColor = fg,
                textAlign = "center",
                maxLines = 1,
            },
            UI.Label {
                text = StudioSubTabStatus(def.id),
                fontSize = 10,
                fontWeight = "bold",
                fontColor = fg,
                textAlign = "center",
                maxLines = 1,
            },
        },
    }
end

local function BuildStudioSubTabs()
    local selectedTab = Shared.ui.studioSubTab or "record"
    local kids = {}
    for _, def in ipairs(STUDIO_SUBTABS) do
        local tabId = def.id
        table.insert(kids, StudioSubTabButton(def, tabId == selectedTab, function()
            SelectStudioSubTab(tabId)
        end))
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
        { id = "rank", text = "活动" },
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
                    pointerEvents = "auto",
                    onClick = function() OpenProfilePopup() end,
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
                                    id = "hud_clock",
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
                                ResourceCapsule("资金", FormatNumber(resources.cash), "hud_cash"),
                                ResourceCapsule("粉丝", FormatNumber(resources.fans), "hud_fans"),
                                ResourceCapsule("灵感", FormatNumber(resources.inspiration), "hud_inspiration"),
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
        local showStudioSubTabs = activeRoom_ == "studio"
        if showStudioSubTabs then
            table.insert(children, BuildStudioSubTabs())
        end
        local hasSubTabs = showPracticeSubTabs or showStudioSubTabs

        local headerBottom = ROOM_TAB_TOP + ROOM_TAB_HEIGHT + (hasSubTabs and (PRACTICE_SUBTAB_GAP + PRACTICE_SUBTAB_HEIGHT) or 0)
        table.insert(children, UI.Panel {
            position = "absolute", top = headerBottom + 8, right = 16,
            pointerEvents = "auto",
            children = {
                UI.Button {
                    id = "hud_report",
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
                    id = "hud_notice",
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
                    id = "hud_notice",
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
    elseif activePage_ == "groups" then
        groupsPageSignature_ = GetGroupsPageSignature()
    elseif activePage_ == "rooms" or activePage_ == "lobby" then
        roomsPageSignature_ = GetRoomsPageSignature()
    elseif activePage_ == "rank" then
        rankPageSignature_ = GetRankPageSignature()
    elseif activePage_ == "produce" or activePage_ == "production" or activePage_ == "inventory" then
        producePageSignature_ = GetProducePageSignature()
    elseif activePage_ == "report" then
        reportPageSignature_ = GetReportPageSignature()
    end
    hudSignature_ = GetHudSignature()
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

GetGroupsPageSignature = function()
    local ui = Shared.ui
    local parts = {
        tostring(ui.groupsView or "list"),
        tostring(ui.selectedGroupId or ""),
    }
    -- 筹备中状态板的"曲目录音 / 主打 MV"进度随制作任务变化，需要触发重建
    for _, song in pairs(simulation_.state.songs or {}) do
        if song.state == "recording" or song.mvState == "shooting" or song.recordedAt or song.hasMv == true then
            table.insert(parts, "gmk:" .. tostring(song.id) .. ":" .. tostring(song.state) .. ":" .. tostring(song.mvState) .. ":" .. tostring(song.recordedAt ~= nil))
        end
    end
    for _, group in ipairs(simulation_:GetGroups()) do
        local release = simulation_:GetActiveRelease(group.id)
        local prepBucket = 0
        if release and release.state == "preparing" then
            prepBucket = math.floor((((release.prep and release.prep.vocal) or 0) + ((release.prep and release.prep.dance) or 0)) / 10)
        end
        table.insert(parts, table.concat({
            tostring(group.id),
            tostring(group.name or ""),
            tostring(group.form or ""),
            tostring(group.groupStyle or ""),
            tostring(group.debuted and 1 or 0),
            tostring(#(group.memberIds or {})),
            release and tostring(release.id) or "",
            release and tostring(release.state) or "",
            tostring(prepBucket),
        }, ":"))
        if ui.groupsView == "detail" and ui.selectedGroupId == group.id then
            for _, schedule in ipairs(simulation_.state.schedules or {}) do
                if schedule.groupId == group.id and (schedule.endsAt or 0) > (simulation_.state.now or 0) then
                    table.insert(parts, table.concat({
                        tostring(schedule.id or ""),
                        tostring(schedule.activityId or schedule.kind or ""),
                    }, ":"))
                end
            end
        end
    end
    return table.concat(parts, "|")
end

GetHudSignature = function()
    local resources = simulation_:GetResources() or {}
    local badges = simulation_.GetHudBadges and simulation_:GetHudBadges() or {}
    return table.concat({
        simulation_:GetClockText() or "",
        FormatNumber(resources.cash),
        FormatNumber(resources.fans),
        FormatNumber(resources.inspiration),
        simulation_:GetNotice() or "",
        tostring((badges.pendingShows or 0) + (badges.endingSoon or 0) + (badges.demoReady or 0)),
    }, "|")
end

GetRoomsPageSignature = function()
    local parts = {
        tostring(activeRoom_ or ""),
        tostring(Shared.ui.selectedPracticeRoomId or ""),
        tostring(#GetPracticeRooms()),
        tostring(Shared.ui.studioSubTab or "record"),
    }
    -- 制作室子页签的状态文案（录音中/拍摄中/空闲）随制作任务变化，需要触发重建
    for _, song in pairs(simulation_.state.songs or {}) do
        if song.state == "recording" or song.mvState == "shooting" then
            table.insert(parts, "mk:" .. tostring(song.id) .. ":" .. tostring(song.state) .. ":" .. tostring(song.mvState))
        end
    end
    for _, schedule in ipairs(simulation_.state.schedules or {}) do
        table.insert(parts, table.concat({
            tostring(schedule.id or ""),
            tostring(schedule.kind or ""),
            tostring(schedule.roomId or ""),
            tostring(schedule.activityId or ""),
            tostring(schedule.groupId or ""),
        }, ":"))
    end
    return table.concat(parts, "|")
end

GetRankPageSignature = function()
    local parts = {
        tostring(Shared.ui.rankSeg or "stage"),
        tostring(Time.Weekday(simulation_.state.now)),
    }
    for _, group in ipairs(simulation_:GetGroups()) do
        local info = simulation_.GetNextShow and simulation_:GetNextShow(group.id) or nil
        if info and info.show then
            table.insert(parts, table.concat({
                tostring(group.id),
                tostring(info.show.id or info.show.name or ""),
                tostring(info.joinState or ""),
            }, ":"))
        end
    end
    for _, release in pairs(simulation_.state.releases or {}) do
        if release.state == "published" then
            table.insert(parts, tostring(release.id) .. ":" .. tostring(release.state))
        end
    end
    return table.concat(parts, "|")
end

GetProducePageSignature = function()
    local parts = { tostring(Shared.ui.produceSeg or "library") }
    for _, song in pairs(simulation_.state.songs or {}) do
        table.insert(parts, table.concat({
            tostring(song.id or ""),
            tostring(song.state or ""),
            tostring(song.tier or ""),
        }, ":"))
    end
    for _, album in pairs(simulation_.state.albums or {}) do
        table.insert(parts, table.concat({
            tostring(album.id or ""),
            tostring(album.state or ""),
            tostring(album.groupId or ""),
        }, ":"))
    end
    for _, staff in pairs(simulation_.state.staff or {}) do
        table.insert(parts, table.concat({
            tostring(staff.id or ""),
            tostring(staff.state or ""),
        }, ":"))
    end
    return table.concat(parts, "|")
end

GetReportPageSignature = function()
    local report = simulation_.GetReport and simulation_:GetReport() or {}
    local parts = {}
    for _, item in ipairs(report.items or {}) do
        table.insert(parts, table.concat({
            tostring(item.kind or item.type or ""),
            tostring(item.releaseId or item.groupId or item.title or ""),
            tostring(item.endingSoon and 1 or 0),
            tostring(item.pendingShows or 0),
            tostring(item.bookedShows or 0),
        }, ":"))
    end
    return table.concat(parts, "|")
end

local function SetLabelText(id, text, color)
    local function apply(root)
        if not root or not root.FindById then return false end
        local node = root:FindById(id)
        if node and node.SetText then
            node:SetText(text or "")
            if color and node.SetFontColor then
                node:SetFontColor(color)
            end
            return true
        end
        return false
    end
    if apply(uiRoot_) then return true end
    if apply(activeModal_) then return true end
    return false
end

local function SetBarValue(id, value)
    local function apply(root)
        if not root or not root.FindById then return false end
        local node = root:FindById(id)
        if node and node.SetValue then
            node:SetValue(value)
            return true
        end
        return false
    end
    if apply(uiRoot_) then return true end
    if apply(activeModal_) then return true end
    return false
end

-- 制作室任务进度（录音/MV）：房间页就地刷新倒计时与进度条
local function RefreshStudioLiveTexts()
    local Catalogs = require("IdolCompany.Data.Catalogs")
    local now = simulation_.state.now or 0
    local songs = simulation_.state.songs or {}
    local subTab = Shared.ui.studioSubTab or "record"
    local endsAt, totalHours
    if subTab == "mv" then
        totalHours = (Catalogs.MV and Catalogs.MV.hours) or 6
        for _, s in pairs(songs) do
            if s.mvState == "shooting" and s.mvEndsAt then
                endsAt = s.mvEndsAt
                break
            end
        end
    else
        totalHours = Catalogs.RECORDING.hours
        for _, s in pairs(songs) do
            if s.state == "recording" and s.recordEndsAt then
                endsAt = s.recordEndsAt
                break
            end
        end
    end
    if not endsAt then return end
    local remain = math.max(0, endsAt - now)
    SetLabelText("studio_task_remain", "剩余 " .. Time.FormatDuration(remain))
    local total = totalHours * Time.HOUR
    if total > 0 then
        SetBarValue("studio_task_bar", math.min(1, math.max(0, 1 - remain / total)))
    end
end

-- 专辑详情弹窗内曲目双标签的实时刷新（录音/MV 倒计时与完成态）
local function RefreshModalLiveTexts()
    if activeModalKey_ ~= "album_detail" then return end
    local now = simulation_.state.now or 0
    for _, song in pairs(simulation_.state.songs or {}) do
        local recText, recColor = Shared.SongRecordTag(song, now, COLORS)
        SetLabelText("album_rec_" .. tostring(song.id), recText, recColor)
        local mvText, mvColor = Shared.SongMvTag(song, now, COLORS)
        SetLabelText("album_mv_" .. tostring(song.id), mvText, mvColor)
    end
end

local function RefreshHudInPlace()
    if not uiRoot_ then return false end
    local resources = simulation_:GetResources() or {}
    local badges = simulation_.GetHudBadges and simulation_:GetHudBadges() or {}
    local reportCount = (badges.pendingShows or 0) + (badges.endingSoon or 0) + (badges.demoReady or 0)
    local reportLabel = reportCount > 0 and ("报告 " .. tostring(reportCount)) or "报告"
    SetLabelText("hud_clock", simulation_:GetClockText())
    SetLabelText("hud_cash", FormatNumber(resources.cash))
    SetLabelText("hud_fans", FormatNumber(resources.fans))
    SetLabelText("hud_inspiration", FormatNumber(resources.inspiration))
    SetLabelText("hud_notice", simulation_:GetNotice() or "")
    local report = uiRoot_:FindById("hud_report")
    if report and report.SetText then
        report:SetText(reportLabel)
    end
    hudSignature_ = GetHudSignature()
    return true
end

local function ShouldRebuildForCurrentPage()
    if activePage_ == "recruit" then
        return recruitListSignature_ ~= GetRecruitListSignature()
    end
    if activePage_ == "groups" then
        return groupsPageSignature_ ~= GetGroupsPageSignature()
    end
    if activePage_ == "rooms" or activePage_ == "lobby" then
        return roomsPageSignature_ ~= GetRoomsPageSignature()
    end
    if activePage_ == "rank" then
        return rankPageSignature_ ~= GetRankPageSignature()
    end
    if activePage_ == "produce" or activePage_ == "production" or activePage_ == "inventory" then
        return producePageSignature_ ~= GetProducePageSignature()
    end
    if activePage_ == "report" then
        return reportPageSignature_ ~= GetReportPageSignature()
    end
    return false
end

RefreshLiveTexts = function()
    if not uiRoot_ then return end
    if GetHudSignature() ~= hudSignature_ then
        RefreshHudInPlace()
    end
    if activePage_ == "rooms" or activePage_ == "lobby" then
        RefreshStudioLiveTexts()
    end
    if activePage_ == "groups" then
        for _, group in ipairs(simulation_:GetGroups()) do
            local release = simulation_:GetActiveRelease(group.id)
            local status = nil
            if release then
                if release.state == "preparing" then
                    local vocal = (release.prep and release.prep.vocal) or 0
                    local dance = (release.prep and release.prep.dance) or 0
                    status = string.format("发行筹备 %.0f%%", (vocal + dance) / 2)
                elseif release.state == "published" then
                    local remain = math.max(0, (release.windowEndsAt or simulation_.state.now) - simulation_.state.now)
                    status = "回归期 · 剩 " .. Time.FormatDuration(remain)
                    SetLabelText("group_remain", "回归中 · 剩余 " .. Time.FormatDuration(remain))
                    local promo = release.promo or { stage = {}, sales = {} }
                    SetLabelText("group_live_remain", string.format("剩余 %s · 舞台粉 %s · 销量 %s · 一位 %d",
                        Time.FormatDuration(remain),
                        FormatNumber((promo.stage and promo.stage.fanGain) or 0),
                        FormatNumber((promo.sales and promo.sales.units) or 0),
                        (promo.stage and promo.stage.numberOnes) or 0))
                end
            end
            if status then
                SetLabelText("group_card_status_" .. tostring(group.id), status)
            end
            SetLabelText("group_card_fans_" .. tostring(group.id), "粉丝  " .. FormatNumber(group.groupFans))
        end
    elseif activePage_ == "produce" or activePage_ == "production" or activePage_ == "inventory" then
        local soonest, left
        for _, song in pairs(simulation_.state.songs or {}) do
            if song.state == "producing" and song.produceEndsAt then
                local remain = math.max(0, song.produceEndsAt - simulation_.state.now)
                if not left or remain < left then
                    soonest = song
                    left = remain
                end
            end
        end
        if left then
            SetLabelText("produce_remain", Time.FormatDuration(left))
        end
    elseif activePage_ == "report" then
        local report = simulation_.GetReport and simulation_:GetReport() or {}
        for _, item in ipairs(report.items or {}) do
            if item.remainSeconds then
                SetLabelText("report_remain_" .. tostring(item.releaseId or item.title or ""),
                    string.format("打歌 %d · 一位 %d · 待办 %d · 已报名 %d · 剩余 %s",
                        item.sessions or 0, item.numberOnes or 0, item.pendingShows or 0, item.bookedShows or 0,
                        Time.FormatDuration(item.remainSeconds or 0)))
            end
        end
    elseif activePage_ == "rank" then
        local Catalogs = require("IdolCompany.Data.Catalogs")
        for _, event in ipairs(Catalogs.AllPrograms()) do
            local view = simulation_.GetTodayProgramView and simulation_:GetTodayProgramView(event.id) or nil
            if view then
                local remain = view.remain or 0
                local status
                if view.isToday and view.today and view.today.nextSlot then
                    status = Time.FormatDuration(remain) .. "后开演"
                elseif view.isToday and view.today and view.today.current then
                    status = (view.today.current.slotLabel or "本场") .. "已开演"
                elseif view.isToday then
                    status = "今日场次已结束"
                elseif view.nextOcc then
                    status = Time.FormatDuration(remain) .. "后开演"
                else
                    status = "本周暂无下场"
                end
                SetLabelText("rank_cd_" .. event.id, status)
                SetLabelText("show_book_countdown", status)
            end
        end
    end
end

local function CountGroups(state)
    if type(state) ~= "table" or type(state.groups) ~= "table" then return 0 end
    local count = 0
    for _ in pairs(state.groups) do count = count + 1 end
    return count
end

local function ReplayLocalGroupsToServer()
    if not (isOnlineMode_ and companySession_ and companySession_:IsOnline()) then return end
    local localSave = companySession_.PeekLocalSave and companySession_:PeekLocalSave() or nil
    if type(localSave) ~= "table" then return end
    local payloads = simulation_:BuildRestoreGroupPayloads(localSave)
    if #payloads == 0 then return end
    print(string.format("[GROUP] 准备向服务器补交 %d 个本地组合", #payloads))
    for _, payload in ipairs(payloads) do
        RunCommand("CreateGroup", payload, function(ok, message)
            print("[GROUP] 补交 " .. tostring(payload.name) .. "：" .. tostring(ok) .. " " .. tostring(message))
            if ok then SaveGameProgress(false) end
        end)
    end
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
        local incomingGroups = CountGroups(snapshot and snapshot.state)
        local localGroups = simulation_.GetGroups and simulation_:GetGroups() or {}
        if incomingGroups == 0 and #localGroups > 0 then
            print(string.format("[NETWORK] 服务器空档，保留本地 %d 个组合并等待补交", #localGroups))
            ReplayLocalGroupsToServer()
            BuildUI()
            return
        end
        local ok, message = simulation_:ImportSaveData(snapshot.state)
        if not ok then
            print("[NETWORK] 权威状态导入失败：" .. tostring(message) .. "，保留本地经营档")
            SetNotice("服务器旧档无法导入，已保留本地组合。")
            ReplayLocalGroupsToServer()
            BuildUI()
            return
        end
        if type(snapshot.profile) == "table" then
            playerProfile_ = snapshot.profile
            simulation_:SetPlayerProfile(playerProfile_)
            SyncOfficeManager(playerProfile_)
        end
        ReplayLocalGroupsToServer()
        saveDirty_ = false
        SetNotice("服务器经营状态已同步，版本 " .. tostring(snapshot.revision or 0)
            .. "，竞争池 " .. tostring(snapshot.competitionPoolId or "未分配") .. "。")
        if ShouldRebuildForCurrentPage() then
            BuildUI()
        else
            RefreshLiveTexts()
        end
    end)
    companySession_:SetRankingListener(function()
        -- 活动页现在是节目单，不再因排行榜心跳整页闪。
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

-- 清除全部本地存档并回到经纪人创建流程（重新开始游戏）。
local function RestartWithClearedSave()
    if companySession_ then
        companySession_:Stop()
        companySession_ = nil
    end
    PlayerProfile.ClearSave()
    simulation_ = Simulation.New()
    onboarding_ = Onboarding.New(characterEditor_, {
        onChanged = function() BuildRootUI() end,
        onCompleted = function(profile)
            playerProfile_ = profile
            simulation_:SetPlayerProfile(profile)
            SyncOfficeManager(profile)
            SetupCompanySession(profile)
            LoadGameProgress()
            SyncOfficeManager(profile)
            BuildRootUI()
        end,
    })
    onboarding_:Initialize()
    playerProfile_ = nil
    BuildRootUI()
    print("[LUMEN] 存档已清除，已返回创建流程。")
end

-- 二次确认：是否清除存档
local function OpenClearSaveConfirm()
    OpenPrototypeModal({
        key = "clear_save_confirm",
        title = "清除存档",
        modalSize = "sm",
        showCloseButton = false,
        closeOnOverlay = false,
        body = function()
            return UI.Label {
                text = "是否确认清除存档？",
                fontSize = 14,
                fontWeight = "bold",
                fontColor = COLORS.text,
                whiteSpace = "normal",
            }
        end,
        footer = function(close)
            return UI.Panel {
                flexDirection = "row",
                gap = 10,
                children = {
                    UI.Button {
                        text = "取消",
                        variant = "secondary",
                        flexGrow = 1,
                        onClick = function() close() end,
                    },
                    UI.Button {
                        text = "确认清除",
                        variant = "error",
                        flexGrow = 1,
                        onClick = function()
                            close()
                            RestartWithClearedSave()
                        end,
                    },
                },
            }
        end,
    })
end

-- 设置弹窗：音乐 / 音效音量 + 清除存档入口（右上角 × 关闭）
local function OpenSettingsPopup()
    local audioSettings = PlayerProfile.LoadAudioSettings()
    OpenPrototypeModal({
        key = "settings",
        title = "音乐和音效",
        modalSize = "md",
        closeOnOverlay = false,
        body = function()
            return UI.Panel {
                gap = 18,
                children = {
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 12,
                        children = {
                            UI.Label { text = "音乐音量", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, width = 76 },
                            UI.Slider {
                                flexGrow = 1,
                                min = 0, max = 1, step = 0.01,
                                value = audioSettings.music,
                                onChange = function(_self, value)
                                    if audio then audio:SetMasterGain(SOUND_MASTER, value) end
                                    PlayerProfile.SaveAudioSettings({ music = value, sfx = audioSettings.sfx })
                                end,
                            },
                        },
                    },
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 12,
                        children = {
                            UI.Label { text = "音效音量", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, width = 76 },
                            UI.Slider {
                                flexGrow = 1,
                                min = 0, max = 1, step = 0.01,
                                value = audioSettings.sfx,
                                onChange = function(_self, value)
                                    if audio then audio:SetMasterGain(SOUND_EFFECT, value) end
                                    PlayerProfile.SaveAudioSettings({ music = audioSettings.music, sfx = value })
                                end,
                            },
                        },
                    },
                    UI.Button {
                        text = "清除存档",
                        variant = "error",
                        width = "100%",
                        onClick = function()
                            ClosePrototypeModal()
                            OpenClearSaveConfirm()
                        end,
                    },
                },
            }
        end,
    })
end

-- 头像主弹窗：公司名 / 玩家名 / 形象 / 说明 / 设置入口
-- 注意：此处赋值给文件顶部已声明的同一 upvalue（非 local function），避免作用域遮蔽导致 onClick 捕获到 nil
OpenProfilePopup = function()
    local manager = playerProfile_ and playerProfile_.manager
    local company = playerProfile_ and playerProfile_.company
    local managerName = (manager and manager.name) or "经纪人"
    local companyName = (company and company.name) or "事务所"
    local appearance = (manager and manager.appearance) or nil
    OpenPrototypeModal({
        key = "profile",
        title = "档案",
        modalSize = "sm",
        body = function()
            return UI.Panel {
                gap = 16,
                alignItems = "center",
                children = {
                    AvatarPortrait {
                        appearance = appearance,
                        width = 96, height = 96,
                        maskColor = COLORS.surface,
                    },
                    UI.Panel {
                        alignItems = "center",
                        gap = 4,
                        children = {
                            UI.Label { text = managerName, fontSize = 18, fontWeight = "bold", fontColor = COLORS.text },
                            UI.Label { text = companyName, fontSize = 13, fontColor = COLORS.muted },
                        },
                    },
                },
            }
        end,
        footer = function(close)
            return UI.Button {
                text = "设置",
                variant = "primary",
                width = "100%",
                onClick = function()
                    close()
                    OpenSettingsPopup()
                end,
            }
        end,
    })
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
            LoadGameProgress()
            SetNotice("欢迎，" .. profile.manager.name .. "。你的娱乐公司正式开业。")
            BuildRootUI()
        end,
    })
    onboarding_:Initialize()
    if stressActorCount_ > 3 then
        onboarding_ = nil
        activePage_ = "rooms"
        activeRoom_ = "practice"
    end
    playerProfile_ = onboarding_ and onboarding_:GetProfile() or nil
    -- 创建经纪人/公司期间不初始化经营会话，避免中途离开时落盘。
    if not (onboarding_ and onboarding_:IsBlocking()) then
        SetupCompanySession(playerProfile_)
        LoadGameProgress()
        SyncOfficeManager(playerProfile_)
    end
    SubscribeToEvent(nvgContext_, "NanoVGRender", "HandleNanoVGRender")
    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("MouseButtonDown", "HandlePracticeMouseDown")
    SubscribeToEvent("MouseMove", "HandlePracticeMouseMove")
    SubscribeToEvent("MouseButtonUp", "HandlePracticeMouseUp")
    SubscribeToEvent("TouchBegin", "HandlePracticeTouchBegin")
    SubscribeToEvent("TouchMove", "HandlePracticeTouchMove")
    SubscribeToEvent("TouchEnd", "HandlePracticeTouchEnd")
    -- 应用已保存的音量设置
    local savedAudio = PlayerProfile.LoadAudioSettings()
    if audio then
        audio:SetMasterGain(SOUND_MASTER, savedAudio.music)
        audio:SetMasterGain(SOUND_EFFECT, savedAudio.sfx)
    end
    BuildRootUI()
    print("[LUMEN] 启动流程已加载。")
    if stressActorCount_ > 3 then
        print(string.format("[PERF] 已启用角色压力模式：%d 名练习室角色。", stressActorCount_))
    end
end

function Stop()
    if companySession_ then
        if companySession_.Save then companySession_:Save(false) end
        companySession_:Stop()
        companySession_ = nil
    end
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
                if idol.roomId == roomId then
                    table.insert(filtered, idol)
                end
            end
            practiceRoomSimulation_:SyncMembers(filtered, nil)
        elseif activeRoom_ == "classroom" then
            local filtered = {}
            for _, idol in ipairs(idols) do
                if idol.roomId == "classroom" then
                    table.insert(filtered, idol)
                end
            end
            practiceRoomSimulation_:SyncMembers(filtered, nil)
        elseif activeRoom_ == "office" then
            local filtered = {}
            for _, idol in ipairs(idols) do
                if (idol.roomId or "office") == "office" then
                    table.insert(filtered, idol)
                end
            end
            practiceRoomSimulation_:SyncMembers(filtered, nil)
        elseif activeRoom_ == "lounge" then
            local filtered = {}
            for _, idol in ipairs(idols) do
                if idol.roomId == "lounge" then
                    table.insert(filtered, idol)
                end
            end
            practiceRoomSimulation_:SyncMembers(filtered, nil)
        elseif activeRoom_ == "studio" then
            local filtered = {}
            for _, idol in ipairs(idols) do
                if idol.roomId == "studio" then
                    table.insert(filtered, idol)
                end
            end
            practiceRoomSimulation_:SyncMembers(filtered, nil)
        else
            practiceRoomSimulation_:SyncMembers({}, nil)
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
        if refreshAccumulator_ >= 1 then
            refreshAccumulator_ = 0
            -- 专辑详情弹窗内录音/MV 双标签倒计时就地刷新
            RefreshModalLiveTexts()
        end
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
    -- 列表页和房间页：时钟/倒计时就地改字，结构变化才整页重建。
    if refreshAccumulator_ >= 1 then
        refreshAccumulator_ = 0
        RefreshLiveTexts()
        if ShouldRebuildForCurrentPage() then
            BuildUI()
        end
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
