require "LuaScripts/Utilities/Sample"

local UI = require("urhox-libs/UI")
local Simulation = require("IdolCompany.Simulation")
local RoomRenderer = require("IdolCompany.RoomRenderer")
local CharacterEditor = require("IdolCompany.CharacterEditor")
local PracticeRoomSimulation = require("IdolCompany.PracticeRoomSimulation")
local AvatarPortrait = require("IdolCompany.AvatarPortrait")
local Onboarding = require("IdolCompany.Onboarding")
local OnboardingUI = require("IdolCompany.OnboardingUI")
local PlayerProfile = require("IdolCompany.PlayerProfile")
local LocalClock = require("IdolCompany.LocalClock")
local LocalCompanyRepository = require("IdolCompany.LocalCompanyRepository")
local LocalRankingProvider = require("IdolCompany.LocalRankingProvider")
local CompanyCommandGateway = require("IdolCompany.CompanyCommandGateway")
local RemoteCompanySession = require("IdolCompany.RemoteCompanySession")
local RemoteCommandGateway = require("IdolCompany.RemoteCommandGateway")
local RemoteRankingProvider = require("IdolCompany.RemoteRankingProvider")

local COLORS = {
    primary = { 230, 113, 160, 255 },
    primaryHover = { 242, 145, 184, 255 },
    primaryPressed = { 194, 79, 126, 255 },
    dark = { 58, 56, 53, 255 },
    darkPressed = { 38, 37, 35, 255 },
    canvas = { 255, 239, 246, 255 },
    surface = { 255, 248, 251, 255 },
    surfacePink = { 246, 217, 229, 255 },
    mint = { 117, 205, 151, 255 },
    mintText = { 49, 93, 66, 255 },
    lemon = { 255, 202, 93, 255 },
    lemonText = { 117, 81, 29, 255 },
    lavender = { 133, 158, 229, 255 },
    lavenderText = { 67, 78, 133, 255 },
    coral = { 237, 137, 137, 255 },
    text = { 49, 46, 42, 255 },
    muted = { 92, 85, 73, 255 },
    caption = { 113, 102, 85, 255 },
    line = { 132, 122, 101, 255 },
    disabled = { 219, 210, 191, 255 },
}

local BUTTON_SHADOW = { { x = 3, y = 4, blur = 0, color = { 58, 56, 53, 175 } } }
local PANEL_SHADOW = { { x = 3, y = 4, blur = 0, color = { 58, 56, 53, 110 } } }
local MODAL_SHADOW = { { x = 6, y = 8, blur = 0, color = { 58, 56, 53, 190 } } }
local ROOM_MODAL_HEIGHT_RATIO = 0.70

local LUMEN_THEME = UI.Theme.ExtendTheme(UI.Theme.defaultTheme, {
    fonts = {
        { family = "sans", weights = { normal = "Fonts/Alibaba-PuHuiTi-Regular.ttf", bold = "Fonts/AlibabaPuHuiTi-3-85-Bold.ttf" } },
    },
    colors = {
        primary = COLORS.primary,
        primaryHover = COLORS.primaryHover,
        primaryPressed = COLORS.primaryPressed,
        secondary = COLORS.surfacePink,
        secondaryHover = { 241, 190, 211, 255 },
        secondaryPressed = { 222, 162, 189, 255 },
        success = COLORS.mint,
        successHover = { 143, 218, 174, 255 },
        error = COLORS.coral,
        errorHover = { 245, 160, 160, 255 },
        warning = COLORS.lemon,
        background = COLORS.canvas,
        surface = COLORS.surface,
        surfaceHover = COLORS.surfacePink,
        text = COLORS.text,
        textSecondary = COLORS.muted,
        textDisabled = { 163, 151, 130, 255 },
        border = COLORS.dark,
        borderFocus = COLORS.primary,
        disabled = COLORS.disabled,
        disabledText = { 163, 151, 130, 255 },
    },
    radius = { none = 0, sm = 0, md = 0, lg = 0, xl = 0, full = 0 },
    componentDefaults = { fontWeight = "bold" },
    components = {
        Button = {
            height = 44, fontSize = 11, borderRadius = 0,
            borderWidth = 2, borderColor = COLORS.dark,
            boxShadow = BUTTON_SHADOW, hoverBoxShadow = BUTTON_SHADOW,
            pressedBoxShadow = false,
            transition = "backgroundColor 0.15s easeOut",
        },
    },
})

---@type NVGContextWrapper
local nvgContext_ = nil
local fontId_ = -1
local simulation_ = Simulation.New()
local localClock_ = LocalClock.New()
local companyRepository_ = LocalCompanyRepository.New(PlayerProfile)
local characterEditor_ = CharacterEditor.New()
---@type table|nil
local playerProfile_ = nil
---@type table|nil
local onboarding_ = nil
local rivalRankAvatars_ = {
    CharacterEditor.CreateRandomAppearance("星野澪"),
    CharacterEditor.CreateRandomAppearance("沈知夏"),
}
local rankingProvider_ = LocalRankingProvider.New({ rivalRankAvatars = rivalRankAvatars_ })
local commandGateway_ = CompanyCommandGateway.New(simulation_)
local remoteSession_ = nil
local isOnlineMode_ = IsNetworkMode() and not IsServerMode()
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
local activePage_ = "lobby"
local activeRoom_ = "office"
local activeModalKey_ = nil
local activeModal_ = nil
local rebuildingModal_ = false
local elapsed_ = 0
local perfLogAccumulator_ = 0
local uiRoot_ = nil
local refreshAccumulator_ = 0
local saveAccumulator_ = 0
local saveDirty_ = false
local selectedConceptId_ = "campus"
local selectedCenterId_ = nil
local selectedRouteId_ = "digital"
local brandNameInput_ = nil
local selectedTeamType_ = "女子团体"
local selectedTeamColor_ = "薄荷绿"
local selectedFandom_ = "LIT"
local selectedSlogan_ = "一起点亮每一刻"
local characterNameInput_ = nil
local draggedRoomActor_ = nil
local draggedRoomSimulation_ = nil
local activeDragTouchId_ = nil

local ROOM_NAMES = {
    office = "代表办公室",
    practice = "综合练习室",
    lounge = "艺人休息室",
    studio = "录音与制作室",
    storage = "物料仓库",
}

local ROOM_HOTSPOTS = {
    { id = "office", top = "13%", left = "2%", width = "96%", height = "35%" },
    { id = "practice", top = "51%", left = "2%", width = "96%", height = "35%" },
}

local PAGE_NAMES = {
    rank = "排行",
    recruit = "招募",
    lobby = "大厅",
    production = "制作",
    inventory = "库存",
    character = "形象工作室",
}

local function GetLogicalPointer(x, y)
    local dpr = graphics:GetDPR()
    return x / dpr, y / dpr
end

local function GetRoomDragContext(logicalX, logicalY)
    local physicalWidth, physicalHeight = graphics:GetWidth(), graphics:GetHeight()
    local dpr = graphics:GetDPR()
    local width, height = physicalWidth / dpr, physicalHeight / dpr
    local roomX = width * 0.02
    local roomWidth = width * 0.96
    local roomY, roomHeight = height * 0.16, height * 0.50
    local activityX, activityY, activityWidth, activityHeight
    local actorSimulation

    if activeRoom_ == "office" then
        activityX = roomX + roomWidth * 0.26
        activityY = roomY + roomHeight * 0.79
        activityWidth = roomWidth * 0.42
        activityHeight = roomHeight * 0.14
        actorSimulation = officeManagerSimulation_
    elseif activeRoom_ == "practice" then
        activityX = roomX + roomWidth * 0.08
        activityY = roomY + roomHeight * 0.79
        activityWidth = roomWidth * 0.78
        activityHeight = roomHeight * 0.14
        actorSimulation = practiceRoomSimulation_
    else
        return nil, 0, 0
    end

    return actorSimulation,
        (logicalX - activityX) / activityWidth,
        (logicalY - activityY) / activityHeight
end

local function CanDragRoomActor()
    return activePage_ == "lobby"
        and (activeRoom_ == "office" or activeRoom_ == "practice")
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
    if value >= 10000 or value <= -10000 then return string.format("%.1f 万", value / 10000) end
    return tostring(value)
end

local function FormatDuration(seconds)
    local totalSeconds = math.max(0, math.ceil(seconds))
    local minutes = math.floor(totalSeconds / 60)
    local remainSeconds = totalSeconds % 60
    return minutes > 0 and (minutes .. " 分 " .. remainSeconds .. " 秒") or (remainSeconds .. " 秒")
end

local SetNotice

local function SaveGameProgress(manual)
    if isOnlineMode_ then
        if manual then SetNotice("联网模式由服务器自动保存经营进度。") end
        return false
    end
    if not simulation_:HasActiveSaveData() then
        if manual then SetNotice("尚未产生可保存的经营进度。") end
        return false
    end
    local ok = companyRepository_:Save(simulation_)
    if ok then
        saveDirty_ = false
        saveAccumulator_ = 0
        if manual then SetNotice("经营进度已保存。") end
        print("[SAVE] 经营进度已保存（" .. companyRepository_:GetSource() .. "）。")
        return true
    end
    if manual then SetNotice("经营进度保存失败。") end
    return false
end

local function LoadGameProgress()
    if isOnlineMode_ then return false end
    local data, errorCode = companyRepository_:Load()
    if not data then
        print("[SAVE] 未恢复经营存档：" .. tostring(errorCode))
        return false
    end
    local ok, message = simulation_:ImportSaveData(data)
    if ok then
        print("[SAVE] 已恢复经营进度：" .. message)
        return true
    end
    print("[SAVE] 经营存档恢复失败：" .. message)
    return false
end

local function MarkGameSaveDirty()
    saveDirty_ = true
end

SetNotice = function(message)
    simulation_.notice = message
    print("[LUMEN] " .. message)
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

local BuildOfficeContent
local BuildFinanceContent
local BuildDepartmentContent
local BuildPracticeContent
local BuildRosterContent
local BuildBrandContent
local BuildRecruitPage
local BuildProductionPage
local CloseRoomModal

local ROOM_MODAL_CONFIG = {
    finance = {
        room = "代表办公室", title = "财务账本",
        subtitle = "掌握现金流、安全线与经营风险", accent = COLORS.lemon,
    },
    departments = {
        room = "代表办公室", title = "部门建设",
        subtitle = "投资公司能力，解锁更高经营效率", accent = COLORS.mint,
    },
    recruit = {
        room = "代表办公室", title = "星探招募",
        subtitle = "试镜候选人，为企划签下新面孔", accent = COLORS.primary,
    },
    roster = {
        room = "综合练习室", title = "成员管理",
        subtitle = "查看能力、状态与团体职位安排", accent = COLORS.lavender,
    },
    brand = {
        room = "综合练习室", title = "团体品牌",
        subtitle = "定义团体定位、应援色与粉丝文化", accent = COLORS.surfacePink,
    },
    production = {
        room = "综合练习室", title = "回归制作",
        subtitle = "决定概念、中心成员、路线与预算", accent = COLORS.lemon,
    },
}

local function ScaleRoomModalWidget(widget)
    if not widget then return end

    local className = widget._className
    if className == "Label" then
        local fontSize = widget.props.fontSize or 10
        widget:SetStyle({
            fontSize = math.max(12, math.floor(fontSize * 1.25 + 0.5)),
        })
    elseif className == "Button" then
        local fontSize = widget.props.fontSize or 11
        local height = widget.props.height
        local scaledHeight = type(height) == "number" and math.max(46, height + 8) or 50
        widget:SetStyle({
            fontSize = math.max(12, math.floor(fontSize * 1.2 + 0.5)),
            height = scaledHeight,
            paddingHorizontal = math.max(14, widget.props.paddingHorizontal or 0),
        })
    elseif className == "ProgressBar" then
        local height = widget.props.height
        if type(height) == "number" then
            widget:SetStyle({ height = math.max(12, height + 4) })
        end
    end

    for _, child in ipairs(widget.children or {}) do
        ScaleRoomModalWidget(child)
    end
end

local function BuildRoomModalContent(modalKey)
    local content = modalKey == "finance" and BuildFinanceContent()
        or (modalKey == "departments" and BuildDepartmentContent())
        or (modalKey == "recruit" and BuildRecruitPage())
        or (modalKey == "roster" and BuildRosterContent())
        or (modalKey == "brand" and BuildBrandContent())
        or BuildProductionPage()
    for _, widget in ipairs(content) do
        ScaleRoomModalWidget(widget)
    end
    return content
end

local function BuildRoomModalBody(modalKey)
    local config = ROOM_MODAL_CONFIG[modalKey] or ROOM_MODAL_CONFIG.production
    return UI.Panel {
        width = "100%", flexGrow = 1, flexBasis = 0,
        backgroundColor = COLORS.canvas, overflow = "hidden",
        children = {
            UI.Panel {
                height = 112, flexShrink = 0,
                padding = { 10, 12 }, gap = 10,
                flexDirection = "row", alignItems = "center",
                backgroundColor = config.accent,
                borderColor = COLORS.dark, borderWidth = 2,
                children = {
                    UI.Panel {
                        flexGrow = 1, flexBasis = 0, gap = 3,
                        justifyContent = "center",
                        pointerEvents = "none",
                        children = {
                            UI.Label {
                                text = "LUMEN · " .. config.room,
                                height = 18, flexShrink = 0,
                                fontSize = 11, lineHeight = 1.2,
                                fontWeight = "bold", fontColor = COLORS.mintText,
                                maxLines = 1,
                            },
                            UI.Label {
                                text = config.title,
                                height = 36, flexShrink = 0,
                                fontSize = 21, lineHeight = 1.2,
                                fontWeight = "bold", fontColor = COLORS.text,
                                maxLines = 1,
                            },
                            UI.Label {
                                text = config.subtitle,
                                height = 18, flexShrink = 0,
                                fontSize = 10, lineHeight = 1.2,
                                fontColor = COLORS.muted,
                                maxLines = 1,
                            },
                        },
                    },
                    UI.Button {
                        text = "×", variant = "secondary",
                        width = 50, height = 50, flexShrink = 0,
                        padding = 0, fontSize = 27,
                        onClick = function() CloseRoomModal() end,
                    },
                },
            },
            UI.Panel {
                flexGrow = 1, flexBasis = 0,
                padding = 12, backgroundColor = COLORS.surfacePink,
                overflow = "hidden",
                children = {
                    UI.ScrollView {
                        width = "100%", flexGrow = 1, flexBasis = 0,
                        padding = 14, gap = 12,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.dark, borderWidth = 2,
                        borderRadius = 0,
                        scrollY = true, scrollX = false, showScrollbar = false,
                        children = BuildRoomModalContent(modalKey),
                    },
                },
            },
            UI.Panel {
                height = 36, flexShrink = 0,
                paddingHorizontal = 12,
                flexDirection = "row", alignItems = "center",
                backgroundColor = COLORS.mint,
                borderColor = COLORS.dark, borderWidth = 2,
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = "公司动态  ·  " .. simulation_.notice,
                        fontSize = 10, fontWeight = "bold", fontColor = COLORS.mintText,
                        maxLines = 1,
                    },
                },
            },
        },
    }
end

local function RefreshRoomModalContent()
    if not activeModal_ or not activeModalKey_ then return end
    activeModal_:ClearContent()
    activeModal_:AddContent(BuildRoomModalBody(activeModalKey_))
end

CloseRoomModal = function()
    if activeModal_ then
        activeModal_:Close()
        activeModal_ = nil
    end
    activeModalKey_ = nil
end

local function OpenRoomModal(modalKey)
    CloseRoomModal()
    activeModalKey_ = modalKey
    activeModal_ = UI.Modal {
        size = "fullscreen",
        contentPadding = 0,
        borderRadius = 0,
        borderWidth = 3,
        borderColor = COLORS.dark,
        backgroundColor = COLORS.canvas,
        boxShadow = MODAL_SHADOW,
        closeOnOverlay = true,
        closeOnEscape = true,
        showCloseButton = false,
        onClose = function()
            activeModal_ = nil
            activeModalKey_ = nil
        end,
    }
    -- Modal 的 size 预设只提供最大高度；这里锁定为更紧凑的游戏面板高度。
    activeModal_.CalculateContentHeight = function()
        return (UI.GetHeight() or 800) * ROOM_MODAL_HEIGHT_RATIO
    end
    activeModal_:AddContent(BuildRoomModalBody(modalKey))
    activeModal_:Open()
    -- 房间功能面板不使用 Modal 缩放动画，打开后立即处于最终状态。
    activeModal_.animProgress_ = 1
    activeModal_.targetAnimProgress_ = 1
end

local function RebuildRoomModal()
    if not activeModalKey_ or rebuildingModal_ then return end
    rebuildingModal_ = true
    local modalKey = activeModalKey_
    CloseRoomModal()
    OpenRoomModal(modalKey)
    rebuildingModal_ = false
end

local function OpenFinanceModal()
    OpenRoomModal("finance")
end

local function OpenDepartmentModal()
    OpenRoomModal("departments")
end

local function OpenRecruitModal()
    OpenRoomModal("recruit")
end

local function OpenRosterModal()
    OpenRoomModal("roster")
end

local function OpenBrandModal()
    OpenRoomModal("brand")
end

local function OpenProductionModal()
    OpenRoomModal("production")
end

local function SelectPage(page)
    if onboarding_ and onboarding_:IsBlocking() then return end
    EndRoomActorDrag()
    activeDragTouchId_ = nil
    activePage_ = page
    SetNotice("已进入「" .. PAGE_NAMES[page] .. "」。")
    BuildUI()
end

local function SelectRoom(room)
    EndRoomActorDrag()
    activeDragTouchId_ = nil
    activeRoom_ = room
    SetNotice("已进入大厅内的「" .. ROOM_NAMES[room] .. "」。")
    BuildUI()
end

local function SwitchRoom(direction)
    local rooms = { "office", "practice" }
    local currentIndex = activeRoom_ == rooms[1] and 1 or 2
    local nextIndex = currentIndex + direction
    if nextIndex < 1 then nextIndex = #rooms end
    if nextIndex > #rooms then nextIndex = 1 end
    SelectRoom(rooms[nextIndex])
end

local function RefreshRecruitment()
    local _, message = commandGateway_:Execute("RefreshCandidates")
    MarkGameSaveDirty()
    SetNotice(message)
    BuildUI()
end

local function AuditionCandidate(index)
    local _, message = commandGateway_:Execute("AuditionCandidate", index)
    SetNotice(message)
    BuildUI()
end

local function ToggleFavoriteCandidate(index)
    local _, message = commandGateway_:Execute("ToggleFavoriteCandidate", index)
    SetNotice(message)
    BuildUI()
end

local function SignCandidate(index)
    local ok, message = commandGateway_:Execute("SignCandidate", index)
    if ok then MarkGameSaveDirty() end
    SetNotice(message)
    BuildUI()
end

local function ChangeStyle()
    if not simulation_.team then
        SetNotice("请先成立团体。")
        return
    end
    local concepts = simulation_:GetConcepts()
    local currentIndex = 1
    for index, concept in ipairs(concepts) do
        if concept.id == simulation_.team.concept.id then
            currentIndex = index
            break
        end
    end
    local nextConcept = concepts[currentIndex % #concepts + 1]
    local _, message = commandGateway_:Execute("SetTeamConcept", nextConcept.id)
    SetNotice(message)
    selectedConceptId_ = nextConcept.id
    BuildUI()
end

local function CreateTeam()
    local ok, message = commandGateway_:Execute("CreateTeam")
    SetNotice(message)
    if ok then
        selectedConceptId_ = simulation_.team.concept.id
        selectedCenterId_ = simulation_.team.roles.center
        brandNameInput_ = simulation_.team.name
        selectedTeamType_ = simulation_.team.type
        selectedTeamColor_ = simulation_.team.color
        selectedFandom_ = simulation_.team.fandom
        selectedSlogan_ = simulation_.team.slogan
    end
    BuildUI()
end

local function CycleRole(roleKey)
    local _, message = commandGateway_:Execute("CycleRole", roleKey)
    SetNotice(message)
    if simulation_.team then selectedCenterId_ = simulation_.team.roles.center end
    BuildUI()
end

local function SaveTeamBrand()
    local _, message = commandGateway_:Execute("SetTeamBrand", brandNameInput_, selectedTeamType_, selectedTeamColor_, selectedFandom_, selectedSlogan_)
    SetNotice(message)
    BuildUI()
end

local function SelectTeamType(teamType)
    selectedTeamType_ = teamType
    BuildUI()
end

local function SelectTeamColor(color)
    selectedTeamColor_ = color
    BuildUI()
end

local function SelectTeamFandom(fandom)
    selectedFandom_ = fandom
    BuildUI()
end

local function SelectTeamSlogan(slogan)
    selectedSlogan_ = slogan
    BuildUI()
end

local function SelectConcept(conceptId)
    selectedConceptId_ = conceptId
    BuildUI()
end

local function SelectCenter(memberId)
    selectedCenterId_ = memberId
    BuildUI()
end

local function SelectRoute(routeId)
    selectedRouteId_ = routeId
    BuildUI()
end

local function StartProject(productionBudget, promotionBudget)
    local _, message = commandGateway_:Execute("StartProject", productionBudget, promotionBudget, selectedConceptId_, selectedCenterId_, selectedRouteId_)
    SetNotice(message)
    BuildUI()
end

local function ReleaseProject()
    local _, message = commandGateway_:Execute("ReleaseProject")
    SetNotice(message)
    BuildUI()
end

local function ReprintInventory(index)
    local _, message = commandGateway_:Execute("ReprintInventory", index)
    SetNotice(message)
    BuildUI()
end

local function BoostReleasePromotion(index)
    local _, message = commandGateway_:Execute("BoostReleasePromotion", index)
    SetNotice(message)
    BuildUI()
end

local function BookStageExposure(index)
    local _, message = commandGateway_:Execute("BookStageExposure", index)
    SetNotice(message)
    BuildUI()
end

local function StopReleaseOperations(index)
    local _, message = commandGateway_:Execute("StopReleaseOperations", index)
    SetNotice(message)
    BuildUI()
end

local function UpgradeDepartment(departmentId)
    local _, message = commandGateway_:Execute("UpgradeDepartment", departmentId)
    SetNotice(message)
    BuildUI()
end

local function StatChip(label, value, color)
    return UI.Panel {
        paddingHorizontal = 8, paddingVertical = 4, borderRadius = 0,
        backgroundColor = color, borderColor = COLORS.dark, borderWidth = 2,
        pointerEvents = "none",
        children = { UI.Label { text = label .. " " .. value, fontSize = 10, fontWeight = "bold", fontColor = COLORS.text } },
    }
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

BuildFinanceContent = function()
    local finance = simulation_:GetFinancialSummary()
    local latest = simulation_:GetLatestRelease()
    local alerts = simulation_:GetCompanyAlerts()
    local children = {
        UI.Label { text = "现金与风险", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
        UI.Panel { flexDirection = "row", gap = 6, pointerEvents = "none", children = {
            StatChip("现金", FormatNumber(finance.cash), finance.isBelowSafetyLine and COLORS.coral or COLORS.lemon),
            StatChip("日支出", FormatNumber(finance.dailyFixedCost), COLORS.lavender),
        } },
        UI.Label { text = "工资 " .. FormatNumber(finance.payroll) .. " · 固定支出 " .. FormatNumber(finance.overhead), fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
        UI.Label { text = "安全线 " .. FormatNumber(finance.safetyLine) .. " · 可覆盖约 " .. finance.projectedDays .. " 日", fontSize = 10, fontColor = finance.isBelowSafetyLine and COLORS.coral or COLORS.mintText, whiteSpace = "normal" },
    }
    if latest then
        local roi = simulation_:GetReleaseReturnOnInvestment(latest)
        table.insert(children, SectionLabel("最近发行"))
        table.insert(children, UI.Label { text = "#" .. latest.rank .. " · 净利润 " .. FormatNumber(latest.profit) .. " · ROI " .. roi .. "%", fontSize = 11, fontColor = roi >= 0 and COLORS.lemonText or COLORS.coral, whiteSpace = "normal" })
    end
    if #alerts > 0 then
        table.insert(children, SectionLabel("待处理"))
        for _, alert in ipairs(alerts) do
            table.insert(children, UI.Label { text = "• " .. alert.text, fontSize = 10, fontColor = alert.level == "danger" and COLORS.coral or COLORS.caption, whiteSpace = "normal" })
        end
    end
    table.insert(children, UI.Button { text = "保存进度", variant = "secondary", height = 44, fontSize = 11, onClick = function() SaveGameProgress(true) end })
    return children
end

BuildDepartmentContent = function()
    local growth = simulation_:GetCompanyGrowthSummary()
    local children = {
        UI.Label { text = "公司成长", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
        UI.Label { text = "Lv." .. growth.level .. " " .. growth.name .. " · 声望 " .. FormatNumber(growth.reputation) .. (growth.isMaxLevel and "（已满级）" or (" / " .. FormatNumber(growth.nextRequired))), fontSize = 11, fontColor = COLORS.lemonText, whiteSpace = "normal" },
        UI.ProgressBar { value = growth.isMaxLevel and 1 or math.max(0, growth.reputation - growth.currentRequired), max = growth.isMaxLevel and 1 or math.max(1, growth.nextRequired - growth.currentRequired), height = 10, variant = "primary", showLabel = false, backgroundColor = COLORS.disabled, borderColor = COLORS.dark, borderWidth = 1 },
        SectionLabel("部门升级"),
    }
    for _, department in ipairs(simulation_:GetDepartmentUpgradeOptions()) do
        local current = department.unlocked and department.currentEffect or ("公司 Lv." .. department.unlockCompanyLevel .. " 解锁")
        table.insert(children, Card({
            UI.Label { text = department.name .. " Lv." .. department.level .. "/" .. department.maxLevel, fontSize = 12, fontColor = department.unlocked and COLORS.text or COLORS.caption },
            UI.Label { text = current, fontSize = 10, fontColor = COLORS.mintText, whiteSpace = "normal" },
            UI.Label { text = department.isMaxLevel and "已满级" or ("下一档：" .. department.nextEffect), fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
            UI.Button { text = department.isMaxLevel and "已满级" or ("升级 " .. FormatNumber(department.nextCost) .. " · 声望 " .. department.nextReputationRequired), variant = "primary", height = 44, fontSize = 11, disabled = department.isMaxLevel or not department.unlocked or growth.reputation < department.nextReputationRequired or simulation_.cash < department.nextCost, onClick = function() UpgradeDepartment(department.id) end },
        }))
    end
    return children
end

BuildOfficeContent = function()
    local latest = simulation_:GetLatestRelease()
    local finance = simulation_:GetFinancialSummary()
    local alerts = simulation_:GetCompanyAlerts()
    local growth = simulation_:GetCompanyGrowthSummary()
    local departments = simulation_:GetDepartmentUpgradeOptions()
    local projectText = "暂无进行中的单曲企划"
    if simulation_.project then
        local project = simulation_.project
        projectText = project.status == "待发行" and "单曲已完成，等待你在制作页决定发行时机" or string.format("单曲自动制作中 %d%%", math.floor(project.elapsed / project.duration * 100))
    end
    local children = {
        UI.Label { text = "代表办公室", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
        UI.Label { text = simulation_:GetTimeText() .. "，公司经营持续运行。", fontSize = 10, fontColor = COLORS.mintText },
        UI.Label { text = projectText, fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal" },
        UI.Panel { flexDirection = "row", gap = 6, pointerEvents = "none", children = {
            StatChip("现金", FormatNumber(simulation_.cash), finance.isBelowSafetyLine and COLORS.coral or COLORS.lemon),
            StatChip("粉丝", FormatNumber(simulation_.fans), COLORS.mint),
            StatChip("成员", tostring(#simulation_.members) .. "/4", COLORS.lavender),
        } },
        UI.Label { text = "日固定支出 " .. FormatNumber(finance.dailyFixedCost) .. "（工资 " .. FormatNumber(finance.payroll) .. " + 公司 " .. FormatNumber(finance.overhead) .. "）", fontSize = 9, fontColor = COLORS.caption, whiteSpace = "normal" },
        UI.Label { text = "现金安全线 " .. FormatNumber(finance.safetyLine) .. " · 当前可覆盖约 " .. finance.projectedDays .. " 日", fontSize = 9, fontColor = finance.isBelowSafetyLine and COLORS.coral or COLORS.mintText, whiteSpace = "normal" },
        SectionLabel("公司成长"),
        UI.Label { text = "Lv." .. growth.level .. " " .. growth.name .. " · 声望 " .. FormatNumber(growth.reputation) .. (growth.isMaxLevel and "（已满级）" or (" / " .. FormatNumber(growth.nextRequired))), fontSize = 10, fontColor = COLORS.lemonText, whiteSpace = "normal" },
        UI.ProgressBar {
            value = growth.isMaxLevel and 1 or math.max(0, growth.reputation - growth.currentRequired),
            max = growth.isMaxLevel and 1 or math.max(1, growth.nextRequired - growth.currentRequired),
            height = 8, variant = "primary", showLabel = false,
            backgroundColor = COLORS.disabled, borderColor = COLORS.dark, borderWidth = 1,
        },
    }
    table.insert(children, SectionLabel("部门投资"))
    for _, department in ipairs(departments) do
        local title = department.name .. " Lv." .. department.level .. "/" .. department.maxLevel
        local description = department.unlocked and ("当前：" .. department.currentEffect) or ("公司 Lv." .. department.unlockCompanyLevel .. " 解锁")
        table.insert(children, UI.Label { text = title .. " · " .. description, fontSize = 9, fontColor = department.unlocked and COLORS.mintText or COLORS.caption, whiteSpace = "normal" })
        if not department.isMaxLevel then
            local canUpgrade = department.unlocked and growth.reputation >= department.nextReputationRequired and simulation_.cash >= department.nextCost
            local buttonText = department.unlocked
                and ("升级：" .. department.nextEffect .. " · " .. FormatNumber(department.nextCost) .. " / 声望 " .. department.nextReputationRequired)
                or ("未解锁：需要公司 Lv." .. department.unlockCompanyLevel)
            table.insert(children, UI.Button {
                text = buttonText,
                variant = canUpgrade and "primary" or "secondary",
                fontSize = 8, height = 30, disabled = not canUpgrade,
                onClick = function() UpgradeDepartment(department.id) end,
            })
        end
    end
    if latest then
        local roi = simulation_:GetReleaseReturnOnInvestment(latest)
        table.insert(children, UI.Label { text = "最近发行：周榜 #" .. latest.rank .. " · 净利润 " .. FormatNumber(latest.profit) .. " · ROI " .. roi .. "%", fontSize = 10, fontColor = roi >= 0 and COLORS.lemonText or COLORS.coral, whiteSpace = "normal" })
    end
    if #alerts > 0 then
        table.insert(children, SectionLabel("待决策提醒"))
        for _, alert in ipairs(alerts) do
            local color = alert.level == "danger" and COLORS.coral or (alert.level == "warning" and COLORS.lemonText or COLORS.mintText)
            table.insert(children, UI.Label { text = "• " .. alert.text, fontSize = 9, fontColor = color, whiteSpace = "normal" })
        end
    end
    return children
end

BuildPracticeContent = function()
    local ability, coverage, affinity = simulation_:GetTeamReadiness()
    local children = {
        UI.Label { text = "综合练习室", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
    }

    if not simulation_.team then
        local memberCount = #simulation_.members
        local canCreateTeam = memberCount >= 2
        table.insert(children, UI.Label { text = "已签约 " .. memberCount .. "/2 名成员。签约至少两名成员后即可成立第一支团体。", fontSize = 11, fontColor = canCreateTeam and COLORS.mintText or COLORS.caption, whiteSpace = "normal" })
        table.insert(children, UI.Button { text = "前往招募", variant = "secondary", height = 32, fontSize = 10, onClick = function() SelectPage("recruit") end })
        table.insert(children, UI.Button { text = "成立团体", variant = "primary", height = 34, fontSize = 10, disabled = not canCreateTeam, onClick = function() CreateTeam() end })
        return children
    end

    local team = simulation_.team
    table.insert(children, UI.Label { text = team.name .. " · " .. team.type, fontSize = 12, fontColor = COLORS.lemonText })
    table.insert(children, UI.Label { text = "应援色 " .. team.color .. " · 粉丝名 " .. team.fandom .. " · 定位 " .. team.concept.name, fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" })
    table.insert(children, UI.Label { text = "口号：" .. team.slogan, fontSize = 10, fontColor = COLORS.mintText, whiteSpace = "normal" })
    table.insert(children, UI.Label { text = "品牌一致性 " .. simulation_:GetBrandConsistency() .. "%", fontSize = 10, fontColor = COLORS.lemonText })
    local teamName = tostring(team.name)
    table.insert(children, UI.TextField { value = teamName, placeholder = "团体名称", maxLength = 20, height = 34, fontSize = 10, onChange = function(_, value) brandNameInput_ = value end })

    local brandOptions = simulation_:GetTeamBrandOptions()
    table.insert(children, UI.Panel { flexDirection = "row", flexWrap = "wrap", gap = 4, children = (function()
        local options = {}
        for _, teamType in ipairs(brandOptions.types) do
            table.insert(options, UI.Button { text = teamType, variant = selectedTeamType_ == teamType and "primary" or "secondary", fontSize = 8, height = 28, onClick = function() SelectTeamType(teamType) end })
        end
        return options
    end)() })
    table.insert(children, UI.Panel { flexDirection = "row", flexWrap = "wrap", gap = 4, children = (function()
        local options = {}
        for _, color in ipairs(brandOptions.colors) do
            table.insert(options, UI.Button { text = color, variant = selectedTeamColor_ == color and "primary" or "secondary", fontSize = 8, height = 28, onClick = function() SelectTeamColor(color) end })
        end
        return options
    end)() })
    table.insert(children, UI.Panel { flexDirection = "row", flexWrap = "wrap", gap = 4, children = (function()
        local options = {}
        for _, fandom in ipairs(brandOptions.fandoms) do
            table.insert(options, UI.Button { text = fandom, variant = selectedFandom_ == fandom and "primary" or "secondary", fontSize = 8, height = 28, onClick = function() SelectTeamFandom(fandom) end })
        end
        return options
    end)() })
    table.insert(children, UI.Panel { flexDirection = "row", flexWrap = "wrap", gap = 4, children = (function()
        local options = {}
        for _, slogan in ipairs(brandOptions.slogans) do
            table.insert(options, UI.Button { text = slogan, variant = selectedSlogan_ == slogan and "primary" or "secondary", fontSize = 8, height = 28, onClick = function() SelectTeamSlogan(slogan) end })
        end
        return options
    end)() })
    table.insert(children, UI.Button { text = "保存团体品牌", variant = "primary", height = 34, fontSize = 10, onClick = function() SaveTeamBrand() end })

    table.insert(children, UI.Panel { flexDirection = "row", gap = 6, pointerEvents = "none", children = {
        StatChip("综合", tostring(ability), COLORS.primary),
        StatChip("职能", coverage .. "%", COLORS.lavender),
        StatChip("适配", affinity .. "%", COLORS.mint),
    } })

    for _, roleKey in ipairs({ "leader", "vocal", "dance", "rap", "center" }) do
        local member = simulation_:GetMemberById(team.roles[roleKey])
        local name = member and member.name or "未分配"
        table.insert(children, UI.Button { text = roleKey .. " · " .. name .. "  点击切换", variant = "secondary", fontSize = 10, onClick = function() CycleRole(roleKey) end })
    end
    for _, member in ipairs(simulation_.members) do
        local status, detail = simulation_:GetMemberStatus(member)
        table.insert(children, UI.Label { text = member.name .. " · " .. simulation_:GetRoleLabel(member) .. " · " .. status .. " · 疲劳 " .. math.floor(member.fatigue) .. " · 心情 " .. math.floor(member.mood), fontSize = 10, fontColor = COLORS.text, whiteSpace = "normal" })
        table.insert(children, UI.Label { text = "  " .. detail, fontSize = 9, fontColor = COLORS.caption })
    end
    return children
end

BuildRosterContent = function()
    local children = {
        UI.Label { text = "成员与职位", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
    }
    if not simulation_.team then
        local memberCount = #simulation_.members
        local canCreateTeam = memberCount >= 2
        table.insert(children, UI.Label { text = "已签约 " .. memberCount .. "/2 名成员。至少两名成员才能组团。", fontSize = 11, fontColor = canCreateTeam and COLORS.mintText or COLORS.caption, whiteSpace = "normal" })
        table.insert(children, UI.Button { text = "成立团体", variant = "primary", height = 50, fontSize = 13, disabled = not canCreateTeam, onClick = function() CreateTeam() end })
        return children
    end
    local team = simulation_.team
    table.insert(children, UI.Label { text = team.name .. " · " .. team.type, fontSize = 13, fontColor = COLORS.lemonText })
    table.insert(children, UI.Panel { flexDirection = "row", gap = 6, pointerEvents = "none", children = {
        StatChip("综合", tostring(select(1, simulation_:GetTeamReadiness())), COLORS.primary),
        StatChip("成员", tostring(#simulation_.members) .. "/4", COLORS.lavender),
    } })
    table.insert(children, SectionLabel("职位分配"))
    for _, roleKey in ipairs({ "leader", "vocal", "dance", "rap", "center" }) do
        local member = simulation_:GetMemberById(team.roles[roleKey])
        table.insert(children, UI.Button { text = roleKey .. " · " .. (member and member.name or "未分配"), variant = "secondary", height = 44, fontSize = 11, onClick = function() CycleRole(roleKey) end })
    end
    table.insert(children, SectionLabel("成员状态"))
    for _, member in ipairs(simulation_.members) do
        local status = simulation_:GetMemberStatus(member)
        table.insert(children, UI.Label { text = member.name .. " · " .. simulation_:GetRoleLabel(member) .. " · " .. status .. " · 疲劳 " .. math.floor(member.fatigue), fontSize = 10, fontColor = COLORS.text, whiteSpace = "normal" })
    end
    return children
end

BuildBrandContent = function()
    local children = {
        UI.Label { text = "团体品牌", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
    }
    if not simulation_.team then
        table.insert(children, UI.Label { text = "请先在「成员」中成立团体。", fontSize = 11, fontColor = COLORS.caption })
        return children
    end
    local team = simulation_.team
    local teamName = tostring(team.name)
    local brandOptions = simulation_:GetTeamBrandOptions()
    table.insert(children, UI.TextField { value = teamName, placeholder = "团体名称", maxLength = 20, height = 44, fontSize = 12, onChange = function(_, value) brandNameInput_ = value end })
    table.insert(children, SectionLabel("团体类型"))
    table.insert(children, UI.Panel { flexDirection = "row", flexWrap = "wrap", gap = 6, children = (function()
        local options = {}
        for _, teamType in ipairs(brandOptions.types) do
            table.insert(options, UI.Button { text = teamType, variant = selectedTeamType_ == teamType and "primary" or "secondary", height = 38, fontSize = 10, onClick = function() SelectTeamType(teamType) end })
        end
        return options
    end)() })
    table.insert(children, SectionLabel("应援色"))
    table.insert(children, UI.Panel { flexDirection = "row", flexWrap = "wrap", gap = 6, children = (function()
        local options = {}
        for _, color in ipairs(brandOptions.colors) do
            table.insert(options, UI.Button { text = color, variant = selectedTeamColor_ == color and "primary" or "secondary", height = 38, fontSize = 10, onClick = function() SelectTeamColor(color) end })
        end
        return options
    end)() })
    table.insert(children, UI.Button { text = "保存品牌", variant = "primary", height = 50, fontSize = 13, onClick = function() SaveTeamBrand() end })
    return children
end

local function BuildLoungeContent()
    local payroll = 0
    for _, member in ipairs(simulation_.members) do payroll = payroll + member.salary end
    local children = {
        UI.Label { text = "艺人休息室", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
        UI.Label { text = "当前成员 " .. #simulation_.members .. " 人 · 每日自动工资 " .. FormatNumber(payroll), fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal" },
    }
    if #simulation_.members == 0 then
        table.insert(children, UI.Label { text = "休息室尚未启用。签约艺人后可在此查看成员状态。", fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" })
    else
        for _, member in ipairs(simulation_.members) do
            local status = simulation_:GetMemberStatus(member)
            table.insert(children, UI.Label { text = member.name .. "：" .. status .. " · 疲劳 " .. math.floor(member.fatigue) .. " · 心情 " .. math.floor(member.mood) .. " · 日薪 " .. FormatNumber(member.salary), fontSize = 10, fontColor = COLORS.text, whiteSpace = "normal" })
        end
    end
    return children
end

local function BuildStudioContent()
    local children = {
        UI.Label { text = "录音与制作室", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
        UI.Label { text = "制作业务在底部「制作」页签统一管理；这里显示当前工作状态。", fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
    }
    if simulation_.project then
        local project = simulation_.project
        local state = project.status == "待发行" and "制作已完成" or string.format("制作进度 %d%%", math.floor(project.elapsed / project.duration * 100))
        table.insert(children, UI.Label { text = project.title .. " · " .. state, fontSize = 11, fontColor = COLORS.lemonText, whiteSpace = "normal" })
    else
        table.insert(children, UI.Label { text = "当前没有制作项目。", fontSize = 10, fontColor = COLORS.caption })
    end
    return children
end

local function BuildStorageContent()
    local children = {
        UI.Label { text = "物料仓库", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
        UI.Label { text = "库存明细在底部「库存」页签统一查看。", fontSize = 10, fontColor = COLORS.caption },
    }
    if #simulation_.inventory == 0 then
        table.insert(children, UI.Label { text = "仓库目前没有已发行实体专辑。", fontSize = 10, fontColor = COLORS.caption })
    else
        local item = simulation_.inventory[1]
        table.insert(children, UI.Label { text = "最近入库：" .. item.title .. " · 已售 " .. item.stock, fontSize = 10, fontColor = COLORS.lemonText, whiteSpace = "normal" })
    end
    return children
end

local function OpenCharacterEditor()
    activePage_ = "character"
    BuildUI()
end

local function SelectCharacterGender(gender)
    characterEditor_:SetGender(gender)
    BuildUI()
end

local function SelectCharacterCategory(categoryId)
    characterEditor_:SetCategory(categoryId)
    BuildUI()
end

local function SelectCharacterOption(optionId)
    characterEditor_:SetOption(optionId)
    BuildUI()
end

local function SelectCharacterColor(color)
    characterEditor_:SetColor(color)
    BuildUI()
end

local function SelectCharacterAction(actionId)
    characterEditor_:SetAction(actionId)
    SetNotice("已切换角色动作：" .. characterEditor_:GetAction().name .. "。")
    BuildUI()
end

local function RandomizeCharacter()
    characterEditor_:Randomize()
    BuildUI()
end

local function ResetCharacter()
    characterEditor_:NewCharacter()
    BuildUI()
end

local function SaveCharacter(name)
    local ok = characterEditor_:SaveCurrent(name)
    SetNotice(ok and "形象已保存到游戏内 JSON 存档。" or "形象保存失败，请稍后重试。")
    BuildUI()
end

local function SetCharacterAvatar()
    local ok = characterEditor_:SetCurrentAsAvatar()
    SetNotice(ok and "已将当前形象设为排行榜头像。前往排行页查看效果。" or "头像保存失败，请稍后重试。")
    BuildUI()
end

local function LoadCharacter(index)
    if characterEditor_:LoadSaved(index) then
        SetNotice("已载入保存的形象。")
        BuildUI()
    end
end

local function DeleteCharacter(index)
    if characterEditor_:DeleteSaved(index) then
        SetNotice("已删除保存的形象。")
        BuildUI()
    end
end

local function BuildCharacterPage()
    local categories = characterEditor_:GetCategories()
    local activeCategory = characterEditor_:GetCategory()
    local current = characterEditor_:GetCurrent()
    local activeAction = characterEditor_:GetAction()
    local activeOptions = categories[1].options
    for _, category in ipairs(categories) do
        if category.id == activeCategory then activeOptions = category.options break end
    end
    local visibleOptions = {}
    for _, option in ipairs(activeOptions) do
        if not option.gender or option.gender == current.gender then table.insert(visibleOptions, option) end
    end

    local children = {
        UI.Panel { flexDirection = "row", justifyContent = "space-between", alignItems = "center", children = {
            UI.Label { text = "角色部件", fontSize = 18, fontWeight = "bold", fontColor = COLORS.text },
            UI.Label { text = current.name, fontSize = 11, fontColor = COLORS.mintText },
        } },
        UI.Panel { flexDirection = "row", gap = 5, children = {
            UI.Button { text = "女偶像", variant = current.gender == "female" and "primary" or "secondary", flexGrow = 1, height = 38, onClick = function() SelectCharacterGender("female") end },
            UI.Button { text = "男偶像", variant = current.gender == "male" and "primary" or "secondary", flexGrow = 1, height = 38, onClick = function() SelectCharacterGender("male") end },
        } },
        UI.Label { text = "统一动作形象", fontSize = 12, fontColor = COLORS.mintText },
        UI.Panel { flexDirection = "row", flexWrap = "wrap", gap = 5, children = (function()
            local result = {}
            for _, action in ipairs(characterEditor_:GetActions()) do
                table.insert(result, UI.Button {
                    text = action.name,
                    variant = activeAction.id == action.id and "primary" or "secondary",
                    fontSize = 9, height = 32,
                    onClick = function() SelectCharacterAction(action.id) end,
                })
            end
            return result
        end)() },
        UI.Panel { flexDirection = "row", flexWrap = "wrap", gap = 5, children = (function()
            local result = {}
            for _, category in ipairs(categories) do
                if category.id ~= "gender" then
                    table.insert(result, UI.Button { text = category.label, variant = activeCategory == category.id and "primary" or "secondary", fontSize = 9, height = 32, onClick = function() SelectCharacterCategory(category.id) end })
                end
            end
            return result
        end)() },
        UI.Panel { flexDirection = "row", flexWrap = "wrap", gap = 5, children = (function()
            local result = {}
            for _, option in ipairs(visibleOptions) do
                table.insert(result, UI.Button { text = option.name, variant = current[activeCategory] == option.id and "primary" or "secondary", fontSize = 10, height = 34, onClick = function() SelectCharacterOption(option.id) end })
            end
            return result
        end)() },
        UI.Panel { flexDirection = "row", flexWrap = "wrap", gap = 7, children = (function()
            local result = {}
            for _, palette in ipairs(characterEditor_:GetPalette()) do
                table.insert(result, UI.Button { text = palette.name, width = 56, height = 30, fontSize = 8, padding = 0, backgroundColor = palette.color, textColor = { 45, 39, 61, 255 }, borderColor = COLORS.dark, borderWidth = 2, onClick = function() SelectCharacterColor(palette.color) end })
            end
            return result
        end)() },
        UI.Panel { flexDirection = "row", gap = 5, children = {
            UI.Button { text = "随机形象", variant = "primary", flexGrow = 1, onClick = function() RandomizeCharacter() end },
            UI.Button { text = "重置", variant = "secondary", flexGrow = 1, onClick = function() ResetCharacter() end },
        } },
        UI.Panel { flexDirection = "row", gap = 5, alignItems = "center", children = {
            AvatarPortrait { appearance = characterEditor_:GetAvatar(), width = 64, height = 64, maskColor = COLORS.surface },
            UI.Panel { flexGrow = 1, flexBasis = 0, gap = 3, children = {
                UI.Label { text = "排行榜头像", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
                UI.Label { text = "头像会保存当前形象快照，之后修改角色不会自动覆盖。", fontSize = 9, fontColor = COLORS.caption, whiteSpace = "normal" },
                UI.Button { text = "将当前形象设为头像", variant = "primary", height = 34, fontSize = 9, onClick = function() SetCharacterAvatar() end },
            } },
        } },
        UI.TextField { value = current.name, placeholder = "输入形象名称", maxLength = 20, height = 38, fontSize = 11, onSubmit = function(_, value) SaveCharacter(value) end },
        UI.Button { text = "保存到 JSON", variant = "success", onClick = function() SaveCharacter(current.name) end },
    }

    for index, saved in ipairs(characterEditor_:GetSaved()) do
        table.insert(children, UI.Panel { flexDirection = "row", alignItems = "center", gap = 5, children = {
            UI.Label { text = saved.name, fontSize = 10, flexGrow = 1, fontColor = COLORS.text },
            UI.Button { text = "载入", variant = "secondary", width = 52, height = 30, fontSize = 9, onClick = function() LoadCharacter(index) end },
            UI.Button { text = "删除", variant = "danger", width = 52, height = 30, fontSize = 9, onClick = function() DeleteCharacter(index) end },
        } })
    end
    return children
end

local function BuildLobbyContent()
    if activeRoom_ == "practice" then return BuildPracticeContent() end
    if activeRoom_ == "lounge" then return BuildLoungeContent() end
    if activeRoom_ == "studio" then return BuildStudioContent() end
    if activeRoom_ == "storage" then return BuildStorageContent() end
    return BuildOfficeContent()
end

local function BuildRankPage()
    local latest = simulation_:GetLatestRelease()
    local entries = rankingProvider_:GetEntries(simulation_, playerProfile_, characterEditor_)
    local operationInfo = simulation_:GetReleaseOperationInfo()
    local children = {
        UI.Label { text = "偶像人气排行榜", fontSize = 18, fontWeight = "bold", fontColor = COLORS.text },
        UI.Label { text = rankingProvider_:GetDescription() .. "。正式联网版本将由服务器提供赛季竞争池数据。", fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
    }
    for _, entry in ipairs(entries) do
        local cardColor = entry.me and { 255, 241, 184, 255 } or COLORS.surface
        table.insert(children, UI.Panel {
            height = 78, padding = 8, flexDirection = "row", alignItems = "center", gap = 9,
            backgroundColor = cardColor, borderColor = COLORS.dark, borderWidth = 2, boxShadow = PANEL_SHADOW,
            children = {
                UI.Label { text = "#" .. entry.rank, width = 30, fontSize = entry.rank == 1 and 17 or 14, fontWeight = "bold", fontColor = entry.rank == 1 and COLORS.lemonText or COLORS.text, textAlign = "center" },
                AvatarPortrait { appearance = entry.appearance, width = 58, height = 58, maskColor = cardColor },
                UI.Panel { flexGrow = 1, flexBasis = 0, gap = 2, children = {
                    UI.Label { text = entry.name .. (entry.me and "（我）" or ""), fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                    UI.Label { text = entry.company, fontSize = 9, fontColor = COLORS.caption, maxLines = 1 },
                } },
                UI.Panel { alignItems = "flex-end", gap = 2, children = {
                    UI.Label { text = FormatNumber(entry.score), fontSize = 14, fontWeight = "bold", fontColor = entry.me and COLORS.primaryPressed or COLORS.mintText },
                    UI.Label { text = "人气值", fontSize = 8, fontColor = COLORS.caption },
                } },
            },
        })
    end
    if latest then
        local lifecycle = latest.active and ("持续传播中 · 长尾听众 " .. FormatNumber(latest.longTailListeners) .. " · 长尾销量 " .. FormatNumber(latest.longTailSales)) or "长尾传播已结束"
        table.insert(children, Card({
            UI.Label { text = "最新作品 · #" .. latest.rank .. "  " .. latest.title, fontSize = 13, fontColor = COLORS.lemonText },
            UI.Label { text = "独立听众 " .. latest.listeners .. " · 实体销量 " .. latest.sales, fontSize = 10, fontColor = COLORS.text },
            UI.Label { text = lifecycle, fontSize = 9, fontColor = latest.active and COLORS.mintText or COLORS.caption, whiteSpace = "normal" },
            UI.Label { text = "净利润 " .. FormatNumber(latest.profit) .. " · 新增粉丝 " .. FormatNumber(latest.fanGain) .. " · 品牌一致性 " .. latest.brandConsistency .. "%", fontSize = 10, fontColor = COLORS.mintText, whiteSpace = "normal" },
        }))
        table.insert(children, SectionLabel("打歌节目成绩"))
        for _, score in ipairs(latest.musicShowScores or {}) do
            table.insert(children, Card({
                UI.Label { text = score.name .. " · 第 " .. score.rank .. " 名 · " .. score.focus, fontSize = 11, fontColor = score.rank == 1 and COLORS.lemonText or COLORS.text, whiteSpace = "normal" },
                UI.Label { text = "总分 " .. score.total .. " · 音源 " .. score.digital .. " · 销量 " .. score.sales .. " · 舞台 " .. score.stage .. " · 完成度 " .. score.quality .. " · 粉丝 " .. score.fandom, fontSize = 9, fontColor = COLORS.mintText, whiteSpace = "normal" },
            }))
        end
        table.insert(children, SectionLabel("长尾运营决策"))
        for index, release in ipairs(simulation_.releaseHistory) do
            if index > 3 then break end
            local operationState = release.active and "运营中" or (release.stopped and "已止损" or "自然结束")
            local promotionText = release.promotionBoostRemaining > 0 and ("数字宣传剩余 " .. math.ceil(release.promotionBoostRemaining / 300) .. " 日") or "未加码数字宣传"
            local stageText = release.stageExposureRemaining > 0 and ("舞台曝光剩余 " .. math.ceil(release.stageExposureRemaining / 300) .. " 日") or "未安排舞台曝光"
            table.insert(children, Card({
                UI.Label { text = release.title .. " · " .. operationState, fontSize = 11, fontColor = release.active and COLORS.lemonText or COLORS.caption, whiteSpace = "normal" },
                UI.Label { text = promotionText .. " · " .. stageText, fontSize = 9, fontColor = COLORS.mintText, whiteSpace = "normal" },
                UI.Label { text = "长尾听众 " .. FormatNumber(release.longTailListeners) .. " · 长尾销量 " .. FormatNumber(release.longTailSales) .. " · 当前净利润 " .. FormatNumber(release.profit), fontSize = 9, fontColor = COLORS.text, whiteSpace = "normal" },
                UI.Panel { flexDirection = "row", gap = 4, children = {
                    UI.Button { text = "数字宣传 " .. FormatNumber(operationInfo.promotionCost), variant = "secondary", fontSize = 8, height = 30, flexGrow = 1, onClick = function() BoostReleasePromotion(index) end },
                    UI.Button { text = "舞台曝光 " .. FormatNumber(operationInfo.stageCost), variant = "primary", fontSize = 8, height = 30, flexGrow = 1, onClick = function() BookStageExposure(index) end },
                    UI.Button { text = "停止运营", variant = "danger", fontSize = 8, height = 30, flexGrow = 1, onClick = function() StopReleaseOperations(index) end },
                } },
            }))
        end
        table.insert(children, SectionLabel("发行复盘"))
        for index, release in ipairs(simulation_.releaseHistory) do
            if index > 5 then break end
            table.insert(children, Card({
                UI.Label { text = "#" .. release.rank .. " · " .. release.title, fontSize = 11, fontColor = COLORS.text },
                UI.Label { text = release.concept .. " · " .. release.route .. " · 中心 " .. release.center, fontSize = 9, fontColor = COLORS.caption, whiteSpace = "normal" },
                UI.Label { text = "质量 " .. release.quality .. " · 听众 " .. FormatNumber(release.listeners) .. " · 销量 " .. FormatNumber(release.sales) .. " · 净利润 " .. FormatNumber(release.profit) .. " · ROI " .. simulation_:GetReleaseReturnOnInvestment(release) .. "%", fontSize = 9, fontColor = COLORS.mintText, whiteSpace = "normal" },
            }))
        end
    end
    return children
end

BuildRecruitPage = function()
    local recruitment = simulation_:GetRecruitmentStatus()
    local refreshText = recruitment.freeRefreshAvailable and "使用今日免费刷新" or ("刷新候选人 · " .. FormatNumber(recruitment.refreshCost))
    local children = {
        UI.Panel { flexDirection = "row", justifyContent = "space-between", alignItems = "center", pointerEvents = "box-none", children = {
            UI.Label { text = "候选练习生", fontSize = 18, fontWeight = "bold", fontColor = COLORS.text },
            UI.Button { text = refreshText, variant = "secondary", fontSize = 10, onClick = function() RefreshRecruitment() end },
        } },
        UI.Label { text = "试镜花费 " .. FormatNumber(recruitment.auditionCost) .. "，可揭示潜力与特长；收藏 " .. recruitment.favorites .. "/" .. recruitment.favoriteLimit .. "。", fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
    }
    for index, candidate in ipairs(simulation_.candidates) do
        local potentialText = candidate.auditioned and ("潜力 " .. candidate.potential .. " · " .. candidate.specialty) or "潜力与特长待试镜揭示"
        local title = candidate.name .. " · " .. candidate.style
        local stats = string.format("声%d 舞%d Rap%d 舞台%d", candidate.stats.vocal, candidate.stats.dance, candidate.stats.rap, candidate.stats.stage)
        table.insert(children, Card({
            UI.Label { text = title, fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
            UI.Label { text = potentialText, fontSize = 10, fontColor = candidate.auditioned and COLORS.mintText or COLORS.caption, whiteSpace = "normal" },
            UI.Label { text = stats .. " · 日薪 " .. FormatNumber(candidate.salary), fontSize = 10, fontColor = COLORS.text, whiteSpace = "normal" },
            UI.Panel { flexDirection = "row", gap = 5, children = {
                UI.Button { text = candidate.auditioned and "已试镜" or "试镜", variant = "secondary", height = 32, fontSize = 9, flexGrow = 1, onClick = function() AuditionCandidate(index) end },
                UI.Button { text = candidate.favorite and "取消收藏" or "收藏", variant = "secondary", height = 32, fontSize = 9, flexGrow = 1, onClick = function() ToggleFavoriteCandidate(index) end },
                UI.Button { text = "签约 " .. FormatNumber(candidate.signingFee), variant = "primary", height = 32, fontSize = 9, flexGrow = 1, onClick = function() SignCandidate(index) end },
            } },
        }))
    end
    return children
end

BuildProductionPage = function()
    local children = {
        UI.Label { text = "单曲制作", fontSize = 18, fontWeight = "bold", fontColor = COLORS.text },
        UI.Label { text = "批准后项目随现实时间自动推进；完成后由你决定发行时机。", fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal" },
    }
    if simulation_.project then
        local project = simulation_.project
        local progress = (project.completion or 0) / 100
        local activeTaskName = "等待前置任务"
        for _, task in ipairs(project.tasks) do
            if task.status == "制作中" then
                activeTaskName = task.name
                break
            end
        end
        local state = project.status == "待发行" and "制作完成，等待发行" or ("制作中 " .. math.floor(progress * 100) .. "% · 当前 " .. activeTaskName)
        table.insert(children, Card({
            UI.Label { text = tostring(project.title), fontSize = 14, fontColor = project.status == "待发行" and COLORS.primaryPressed or COLORS.lemonText },
            UI.Label { text = project.concept.name .. " · 中心 " .. project.center.name .. " · " .. project.route.name, fontSize = 10, fontColor = COLORS.text, whiteSpace = "normal" },
            UI.ProgressBar { value = progress, max = 1, height = 12, variant = "primary", showLabel = false, backgroundColor = COLORS.disabled, borderColor = COLORS.dark, borderWidth = 1 },
            UI.Label { text = state, fontSize = 11, fontColor = project.status == "待发行" and COLORS.primaryPressed or COLORS.lavenderText, whiteSpace = "normal" },
            UI.Label { text = "制作 " .. FormatNumber(project.productionBudget) .. " · 宣发 " .. FormatNumber(project.promotionBudget), fontSize = 10, fontColor = COLORS.caption },
            UI.Label { text = "任务完成 " .. (project.completedTasks or 0) .. "/" .. #project.tasks .. " · 当前品牌一致性 " .. simulation_:GetBrandConsistency(project.concept) .. "%", fontSize = 9, fontColor = COLORS.mintText, whiteSpace = "normal" },
        }))
        table.insert(children, SectionLabel("回归制作流水线"))
        for _, task in ipairs(project.tasks) do
            local taskProgress = task.elapsed / task.duration
            local requirementText = #task.requires == 0 and "可直接执行" or ("前置：" .. table.concat(task.requires, "、"))
            local statusColor = task.status == "已完成" and COLORS.mintText or (task.status == "制作中" and COLORS.lemonText or COLORS.caption)
            table.insert(children, Card({
                UI.Panel { flexDirection = "row", justifyContent = "space-between", children = {
                    UI.Label { text = task.name, fontSize = 11, fontWeight = "bold", fontColor = COLORS.text },
                    UI.Label { text = task.status, fontSize = 10, fontColor = statusColor },
                } },
                UI.ProgressBar { value = taskProgress, max = 1, height = 8, variant = task.status == "已完成" and "success" or "primary", showLabel = false, backgroundColor = COLORS.disabled, borderColor = COLORS.dark, borderWidth = 1 },
                UI.Label { text = requirementText .. " · " .. math.floor(taskProgress * 100) .. "% · 预计 " .. FormatDuration(task.duration), fontSize = 9, fontColor = COLORS.caption, whiteSpace = "normal" },
            }))
        end
        if project.status == "待发行" then
            table.insert(children, UI.Button { text = "现在发行并结算", variant = "primary", onClick = function() ReleaseProject() end })
        end
        return children
    end

    if not simulation_.team then
        table.insert(children, UI.Label { text = "请先到大厅的综合练习室成立团体，才可以制定回归企划。", fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal" })
        return children
    end

    table.insert(children, SectionLabel("1. 选择回归概念"))
    for _, concept in ipairs(simulation_:GetConcepts()) do
        table.insert(children, UI.Button { text = concept.name .. " · " .. concept.label, variant = selectedConceptId_ == concept.id and "primary" or "secondary", fontSize = 10, onClick = function() SelectConcept(concept.id) end })
    end

    table.insert(children, SectionLabel("2. 选择中心成员"))
    for _, member in ipairs(simulation_.members) do
        table.insert(children, UI.Button { text = member.name .. " · 舞台 " .. member.stats.stage .. " · " .. simulation_:GetRoleLabel(member), variant = selectedCenterId_ == member.id and "primary" or "secondary", fontSize = 10, onClick = function() SelectCenter(member.id) end })
    end

    table.insert(children, SectionLabel("3. 选择宣发路线"))
    for _, route in ipairs(simulation_:GetPromotionRoutes()) do
        table.insert(children, UI.Button { text = route.name .. " · " .. route.label, variant = selectedRouteId_ == route.id and "primary" or "secondary", fontSize = 10, onClick = function() SelectRoute(route.id) end })
    end

    table.insert(children, SectionLabel("4. 批准预算"))
    table.insert(children, UI.Button { text = "轻量回归 · 制作4万 / 宣发2万", variant = "secondary", fontSize = 11, onClick = function() StartProject(40000, 20000) end })
    table.insert(children, UI.Button { text = "标准回归 · 制作7万 / 宣发5万", variant = "primary", fontSize = 11, onClick = function() StartProject(70000, 50000) end })
    return children
end

local function BuildInventoryPage()
    local reprintInfo = simulation_:GetReprintInfo()
    local children = {
        UI.Label { text = "实体专辑库存", fontSize = 18, fontWeight = "bold", fontColor = COLORS.text },
        UI.Label { text = "库存售罄会停止实体销量；可花费 " .. FormatNumber(reprintInfo.cost) .. " 追加生产 " .. reprintInfo.batchSize .. " 张。", fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
    }
    if #simulation_.inventory == 0 then
        table.insert(children, UI.Label { text = "没有库存记录。发行单曲后将自动生成实体专辑记录。", fontSize = 12, fontColor = COLORS.caption, whiteSpace = "normal" })
    else
        for index, item in ipairs(simulation_.inventory) do
            local stockColor = item.stock <= 80 and COLORS.coral or COLORS.mintText
            table.insert(children, Card({
                UI.Label { text = item.title, fontSize = 13, fontColor = COLORS.lemonText },
                UI.Label { text = "现货 " .. item.stock .. " 张 · 已售 " .. item.sold .. " / 生产 " .. item.produced .. " · 售罄率 " .. item.sellThrough .. "%", fontSize = 10, fontColor = stockColor, whiteSpace = "normal" },
                UI.Label { text = "实体收入 " .. FormatNumber(item.revenue) .. " · 生产成本 " .. FormatNumber(item.productionCost) .. " · 单张收入 " .. item.unitRevenue, fontSize = 9, fontColor = COLORS.caption, whiteSpace = "normal" },
                UI.Button { text = "追加生产 " .. reprintInfo.batchSize .. " 张 · " .. FormatNumber(reprintInfo.cost), variant = "secondary", height = 32, fontSize = 9, onClick = function() ReprintInventory(index) end },
            }))
        end
    end
    return children
end

local function BuildPageContent()
    if activePage_ == "rank" then return BuildRankPage() end
    if activePage_ == "recruit" then return BuildRecruitPage() end
    if activePage_ == "production" then return BuildProductionPage() end
    if activePage_ == "inventory" then return BuildInventoryPage() end
    if activePage_ == "character" then return BuildCharacterPage() end
    return BuildLobbyContent()
end

function BuildUI()
    if activeModalKey_ and activeModal_ and not rebuildingModal_ then
        RefreshRoomModalContent()
        return
    end
    local navigation = {
        { id = "rank", text = "排行" }, { id = "recruit", text = "招募" }, { id = "lobby", text = "大厅" }, { id = "production", text = "制作" }, { id = "inventory", text = "库存" },
    }
    local navButtons = {}
    for _, item in ipairs(navigation) do
        table.insert(navButtons, UI.Button {
            text = item.text, variant = activePage_ == item.id and "primary" or "secondary", fontSize = 10,
            flexGrow = 1, flexBasis = 0, flexShrink = 1, height = "100%",
            onClick = function() SelectPage(item.id) end,
        })
    end

    local contentTop = activePage_ == "character" and "51%" or "16%"
    local contentHeight = activePage_ == "character" and "43%" or "73%"
    local children = {
        UI.Panel {
            position = "absolute", top = 8, left = 10, right = 10,
            height = 64, flexDirection = "row", gap = 4,
            pointerEvents = "none", children = {
                UI.Panel {
                    flexGrow = 1, flexBasis = 0, flexShrink = 1,
                    padding = { 6, 8 }, justifyContent = "center", gap = 2,
                    borderRadius = 0, backgroundColor = COLORS.surface,
                    borderColor = COLORS.dark, borderWidth = 2, boxShadow = PANEL_SHADOW,
                    children = {
                        UI.Label { text = "公司", fontSize = 9, fontColor = COLORS.caption },
                        UI.Label { text = simulation_.companyName, fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                    },
                },
                UI.Panel {
                    flexGrow = 1, flexBasis = 0, flexShrink = 1,
                    padding = { 6, 8 }, justifyContent = "center", gap = 2,
                    borderRadius = 0, backgroundColor = COLORS.lemon,
                    borderColor = COLORS.dark, borderWidth = 2, boxShadow = PANEL_SHADOW,
                    children = {
                        UI.Label { text = "现金", fontSize = 9, fontColor = COLORS.lemonText },
                        UI.Label { text = FormatNumber(simulation_.cash), fontSize = 16, fontWeight = "bold", fontColor = COLORS.lemonText, maxLines = 1 },
                    },
                },
                UI.Panel {
                    flexGrow = 1, flexBasis = 0, flexShrink = 1,
                    padding = { 6, 8 }, justifyContent = "center", gap = 4,
                    borderRadius = 0, backgroundColor = COLORS.mint,
                    borderColor = COLORS.dark, borderWidth = 2, boxShadow = PANEL_SHADOW,
                    children = {
                        UI.Label { text = "第 " .. simulation_.day .. " 天", fontSize = 12, fontWeight = "bold", fontColor = COLORS.mintText, maxLines = 1 },
                        UI.ProgressBar {
                            value = simulation_:GetDayProgress(), max = 1, height = 10,
                            variant = "success", showLabel = false,
                            backgroundColor = COLORS.surface, borderColor = COLORS.dark, borderWidth = 1,
                        },
                    },
                },
            },
        },
        UI.Panel { position = "absolute", left = 0, right = 0, bottom = 0, height = 56, flexDirection = "row", gap = 0, pointerEvents = "box-none", children = navButtons },
    }
    if activePage_ == "lobby" then
        local actions
        if activeRoom_ == "office" then
            actions = {
                { text = "财务", onClick = OpenFinanceModal, variant = "secondary" },
                { text = "部门", onClick = OpenDepartmentModal, variant = "secondary" },
            }
        else
            actions = {
                { text = "成员", onClick = OpenRosterModal, variant = "secondary" },
                { text = "品牌", onClick = OpenBrandModal, variant = "secondary" },
                { text = "制作", onClick = OpenProductionModal, variant = "secondary" },
            }
        end
        table.insert(children, 3, UI.Panel {
            position = "absolute", left = 10, right = 10, top = 78, height = 44,
            flexDirection = "row", gap = 6, alignItems = "stretch",
            pointerEvents = "auto",
            children = {
                UI.Button { text = "‹", variant = "secondary", width = 52, height = 44, fontSize = 24, onClick = function() SwitchRoom(-1) end },
                UI.Panel {
                    flexGrow = 1, flexBasis = 0, height = 44,
                    justifyContent = "center", alignItems = "center",
                    backgroundColor = COLORS.surface, borderColor = COLORS.dark, borderWidth = 2,
                    children = {
                        UI.Label { text = ROOM_NAMES[activeRoom_], fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                    },
                },
                UI.Button { text = "›", variant = "secondary", width = 52, height = 44, fontSize = 24, onClick = function() SwitchRoom(1) end },
            },
        })
        local actionButtons = {}
        for _, action in ipairs(actions) do
            table.insert(actionButtons, UI.Button {
                text = action.text, variant = action.variant,
                width = 112, height = 72,
                flexGrow = 0, flexShrink = 0,
                fontSize = 15, onClick = action.onClick,
            })
        end
        table.insert(children, 4, UI.Panel {
            position = "absolute", left = 10, right = 10, top = "68%", height = 92,
            flexDirection = "row", justifyContent = "center", alignItems = "center",
            padding = 8, gap = 10, pointerEvents = "box-none",
            children = actionButtons,
        })
    end
    if activePage_ ~= "lobby" then
        table.insert(children, 3, UI.Panel {
            position = "absolute", left = 10, right = 10, top = contentTop, height = contentHeight,
            padding = 10, gap = 6, borderRadius = 0,
            backgroundColor = COLORS.surface, borderColor = COLORS.dark, borderWidth = 2,
            boxShadow = PANEL_SHADOW,
            overflow = "hidden", pointerEvents = "auto",
            children = {
                UI.Label { text = PAGE_NAMES[activePage_], fontSize = 11, fontWeight = "bold", fontColor = COLORS.mintText },
                UI.ScrollView { flexGrow = 1, flexBasis = 0, scrollY = true, scrollX = false, showScrollbar = false, gap = 6, children = BuildPageContent() },
                UI.Label { text = simulation_.notice, fontSize = 9, fontColor = COLORS.caption, maxLines = 1 },
            },
        })
    end
    uiRoot_ = UI.Panel {
        width = "100%", height = "100%", pointerEvents = "box-none",
        children = {
            UI.SafeAreaView {
                width = "100%", height = "100%", pointerEvents = "box-none",
                children = children,
            },
        },
    }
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

local function SetupOnlineSession(profile)
    if not isOnlineMode_ or not profile or remoteSession_ then return end
    remoteSession_ = RemoteCompanySession.New()
    local remoteRankingProvider = RemoteRankingProvider.New(remoteSession_)
    rankingProvider_ = remoteRankingProvider
    remoteSession_:SetStateListener(function(snapshot)
        local ok, message = simulation_:ImportSaveData(snapshot.state)
        if not ok then
            SetNotice("服务器状态同步失败：" .. tostring(message))
            return
        end
        if type(snapshot.profile) == "table" then
            playerProfile_ = snapshot.profile
            simulation_:SetPlayerProfile(playerProfile_)
            SyncOfficeManager(playerProfile_)
        end
        if simulation_.team then
            selectedConceptId_ = simulation_.team.concept.id
            selectedCenterId_ = simulation_.team.roles.center
            brandNameInput_ = simulation_.team.name
            selectedTeamType_ = simulation_.team.type
            selectedTeamColor_ = simulation_.team.color
            selectedFandom_ = simulation_.team.fandom
            selectedSlogan_ = simulation_.team.slogan
        end
        saveDirty_ = false
        remoteRankingProvider:Invalidate()
        SetNotice("服务器经营状态已同步，版本 " .. tostring(snapshot.revision or 0)
            .. "，竞争池 " .. tostring(snapshot.competitionPoolId or "未分配") .. "。")
        BuildUI()
    end)
    remoteSession_:SetLeaderboardListener(function(leaderboard)
        remoteRankingProvider:SetEntries(leaderboard.entries)
        if activePage_ == "rank" then BuildUI() end
    end)
    remoteSession_:SetStatusListener(function(status, message)
        print("[NETWORK] " .. status .. "：" .. message)
        if status == "disconnected" or status == "unavailable" then SetNotice(message) end
    end)
    commandGateway_ = RemoteCommandGateway.New(remoteSession_, function(ok, message)
        SetNotice(message)
        if not ok then BuildUI() end
    end)
    remoteSession_:Start(profile)
end

function Start()
    SampleStart()
    graphics.windowTitle = isOnlineMode_ and "LUMEN 娱乐 · 在线经营" or "LUMEN 娱乐 · 单机竖屏原型"
    SampleInitMouseMode(MM_FREE)
    nvgContext_ = nvgCreate(1)
    if not nvgContext_ then print("ERROR: 无法创建 NanoVG 上下文") return end
    fontId_ = nvgCreateFont(nvgContext_, "lumen", "Fonts/Alibaba-PuHuiTi-Regular.ttf")
    if fontId_ == -1 then print("ERROR: 无法加载 Fonts/Alibaba-PuHuiTi-Regular.ttf") return end

    UI.Init({ theme = LUMEN_THEME, scale = UI.Scale.DEFAULT, autoEvents = { input = true, update = true, render = true } })
    onboarding_ = Onboarding.New(characterEditor_, {
        onChanged = function() BuildRootUI() end,
        onCompleted = function(profile)
            playerProfile_ = profile
            simulation_:SetPlayerProfile(profile)
            SyncOfficeManager(profile)
            SetupOnlineSession(profile)
            SetNotice("欢迎，" .. profile.manager.name .. "。你的娱乐公司正式开业。")
            BuildUI()
        end,
    })
    onboarding_:Initialize()
    if stressActorCount_ > 3 then
        onboarding_ = nil
        activePage_ = "lobby"
        activeRoom_ = "practice"
    end
    playerProfile_ = onboarding_ and onboarding_:GetProfile() or nil
    if playerProfile_ then
        simulation_:SetPlayerProfile(playerProfile_)
        LoadGameProgress()
    end
    SyncOfficeManager(playerProfile_)
    SetupOnlineSession(playerProfile_)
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
    if remoteSession_ then remoteSession_:Stop() remoteSession_ = nil end
    UI.Shutdown()
    if nvgContext_ then nvgDelete(nvgContext_) nvgContext_ = nil end
end

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    local delta = localClock_:Advance(eventData:GetFloat("TimeStep"))
    elapsed_ = elapsed_ + delta
    if onboarding_ and onboarding_:IsBlocking() then
        onboarding_:Tick(delta)
        return
    end

    local projectCompleted = false
    if not isOnlineMode_ then
        projectCompleted = simulation_:Tick(delta)
        if simulation_:HasActiveSaveData() then
            MarkGameSaveDirty()
        end
        saveAccumulator_ = saveAccumulator_ + delta
        if saveDirty_ and saveAccumulator_ >= 15 then
            SaveGameProgress(false)
        end
    end
    if stressActorCount_ <= 3 then
        practiceRoomSimulation_:SyncMembers(simulation_.members, simulation_.project)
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
    -- 弹窗打开期间保持控件树稳定；玩家操作触发的 BuildUI() 仍会主动刷新内容。
    if activeModal_ and activeModalKey_ then
        if refreshAccumulator_ >= 1 then refreshAccumulator_ = 0 end
        return
    end
    -- 形象编辑页的控件仅在用户操作时重建，保留 ScrollView 的当前位置。
    if activePage_ ~= "character" and (projectCompleted or refreshAccumulator_ >= 1) then
        refreshAccumulator_ = 0
        BuildUI()
    elseif activePage_ == "character" and refreshAccumulator_ >= 1 then
        refreshAccumulator_ = 0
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
            activePage_ == "lobby", practiceRoomSimulation_, officeManagerSimulation_)
    end
    nvgEndFrame(nvgContext_)
end
