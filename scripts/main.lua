-- 通用入口的服务端兜底：部分旧构建或运行器可能忽略 entry@server，回退到 entry。
-- 服务端绝不能加载下方的 UI/NanoVG 客户端依赖；明确转入权威服务入口后立即结束本 chunk。
if IsServerMode() then
    local CompanyServer = require("IdolCompany.Net.CompanyServer")

    function Start()
        CompanyServer.Start()
    end

    function Stop()
        CompanyServer.Stop()
    end

    return
end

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
local LumenTheme = require("IdolCompany.UI.LumenTheme")
local RoomInteraction = require("IdolCompany.Client.RoomInteraction")
local DecorMode = require("IdolCompany.Client.DecorMode")
local DecorService = require("IdolCompany.Domain.DecorService")
local ClientSessionController = require("IdolCompany.Client.ClientSessionController")
local ModalController = require("IdolCompany.Client.ModalController")
local Time = require("IdolCompany.Core.Time")

local themeDefinition_ = LumenTheme.Create(UI)
local COLORS = themeDefinition_.colors
local BUTTON_SHADOW = themeDefinition_.buttonShadow
local PANEL_SHADOW = themeDefinition_.panelShadow
local MODAL_SHADOW = themeDefinition_.modalShadow
local ROOM_MODAL_HEIGHT_RATIO = 0.70
local LUMEN_THEME = themeDefinition_.theme

---@type NVGContextWrapper
local nvgContext_ = nil
local fontId_ = -1
local simulation_ = Simulation.New()
local sessionController_ = nil
local modalController_ = nil
local isOnlineMode_ = IsNetworkMode() and not IsServerMode()
local characterEditor_ = CharacterEditor.New()
---@type table|nil
local playerProfile_ = nil
---@type table|nil
local onboarding_ = nil
-- 前向声明：弹窗函数定义在文件末尾，供顶部 BuildUI 的 onClick 引用
local OpenProfilePopup = nil
local ClosePrototypeModal = nil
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
local sessionReplaced_ = false
local sessionReplacedMessage_ = nil
local refreshAccumulator_ = 0
local saveAccumulator_ = 0
local saveDirty_ = false
-- 服务端时间基准：快照到达时记录 serverTime（服务端 os.time）与 state.now，
-- 用于在两次快照之间插值推进客户端倒计时显示（在线模式下客户端自身不推进游戏时钟）
local serverNowBase_ = nil
local stateNowBase_ = nil

--- 客户端展示用当前游戏时间：有服务端基准则插值（含倍速），否则直接用本地状态时钟
local function GetDisplayNow()
    if serverNowBase_ and stateNowBase_ then
        local elapsed = os.time() - serverNowBase_
        if elapsed >= 0 and elapsed <= Time.OFFLINE_CAP then
            local speed = tonumber(simulation_.state.debugSpeed) or 1
            return stateNowBase_ + elapsed * speed
        end
    end
    return simulation_.state.now or 0
end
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
-- 底部操作卡顶部比例（无进行中任务时）
local ROOM_CARD_TOP_RATIO = 0.76
-- 有进行中任务（练习/上课/录音/MV/休息）时，操作卡与房间场景上抬的像素量。
-- 上抬后操作卡高度增大，进度条显示在上方，下方按钮不再被挤压。
local TASK_LIFT_PX = 64
-- 当前上抬量（BuildUI 时按任务状态计算，渲染/拖拽复用）
local taskLiftPx_ = 0
local recruitListSignature_ = nil
local groupsPageSignature_ = nil
local roomInteraction_ = nil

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
    weibo = "网络社区",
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

local function GetLogicalScreenSize()
    local dpr = graphics:GetDPR()
    return graphics:GetWidth() / dpr, graphics:GetHeight() / dpr
end

--- 当前房间视口：无任务时默认，有进行中任务时整体上抬（与底部操作卡同步）
local function GetRoomViewport()
    local viewport = { x = ROOM_VIEWPORT.x, y = ROOM_VIEWPORT.y, w = ROOM_VIEWPORT.w, h = ROOM_VIEWPORT.h }
    if (taskLiftPx_ or 0) > 0 then
        local _, logicalHeight = GetLogicalScreenSize()
        if logicalHeight and logicalHeight > 0 then
            viewport.y = math.max(0.02, viewport.y - taskLiftPx_ / logicalHeight)
        end
    end
    return viewport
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
local GetWeiboPageSignature
local RefreshLiveTexts
local hudSignature_ = nil
local roomsPageSignature_ = nil
local rankPageSignature_ = nil
local producePageSignature_ = nil
local reportPageSignature_ = nil
local weiboPageSignature_ = nil

local function GetCompanySession()
    return sessionController_ and sessionController_:GetSession() or nil
end

local function SaveGameProgress(manual)
    return sessionController_ and sessionController_:Save(manual) or false
end

local function MarkGameSaveDirty()
    saveDirty_ = true
end

local function LoadGameProgress()
    return sessionController_ and sessionController_:LoadOrBootstrap() or false
end

SetNotice = function(message, variant)
    floatingNotice_:Show(message, variant or "warning")
    print("[LUMEN] " .. tostring(message))
end

local function RunCommand(command, payload, onCompleted)
    local ok, message, result = sessionController_:Execute(command, payload, onCompleted)
    return ok, message, result
end

local function IsModalOpen()
    return modalController_ and modalController_:IsOpen() == true
end

local function SyncModalState()
    if not modalController_ then return end
    modalController_:Sync(function(modal, key, config)
        activeModal_ = modal
        activeModalKey_ = key
        prototypeModalConfig_ = config
    end)
end

ClosePrototypeModal = function()
    if modalController_ then modalController_:Close() end
    SyncModalState()
end

local function OpenPrototypeModal(config)
    if not modalController_ then return end
    modalController_:Open(config)
    SyncModalState()
end

local function RefreshPrototypeModal()
    if modalController_ then modalController_:Refresh() end
end

local function EnableDragScroll(scroll)
    if not scroll then return scroll end
    function scroll:OnPanStart(event)
        if not self.props.scrollX and not self.props.scrollY then return false end
        if self.CancelSnap_ then self:CancelSnap_() end
        self.state.isDragging = true
        self.dragStartScrollX_ = self.state.scrollX
        self.dragStartScrollY_ = self.state.scrollY
        self.state.velocityX = 0
        self.state.velocityY = 0
        return true
    end
    function scroll:OnPanMove(event)
        if not self.state.isDragging then return end
        self:SetScroll(
            self.dragStartScrollX_ + (self.props.scrollX and -event.totalDeltaX or 0),
            self.dragStartScrollY_ + (self.props.scrollY and -event.totalDeltaY or 0)
        )
        self.state.velocityX = self.props.scrollX and -event.deltaX or 0
        self.state.velocityY = self.props.scrollY and -event.deltaY or 0
    end
    function scroll:OnPanEnd(event)
        if not self.state.isDragging then return end
        self.state.isDragging = false
        self.state.velocityX = 0
        self.state.velocityY = 0
    end
    return scroll
end

local function OpenDecorBonusModal(roomId)
    local totals = DecorService.GetRoomBonuses(simulation_.state, roomId)
    local entries = DecorService.GetRoomDecorList(simulation_.state, roomId)
    local totalRows = {}
    local totalDefs = {
        { key = "train", label = "训练收益", suffix = "%" },
        { key = "teach", label = "教学收益", suffix = "%" },
        { key = "recover", label = "恢复效率", suffix = "%" },
        { key = "quality", label = "录音品质", suffix = "%" },
        { key = "inspiration", label = "灵感产出", suffix = "/小时" },
    }
    for _, def in ipairs(totalDefs) do
        local value = totals[def.key] or 0
        if value > 0 then
            local text
            if def.key == "inspiration" then
                text = string.format("%s  +%.1f%s", def.label, value, def.suffix)
            else
                text = string.format("%s  +%d%s", def.label, math.floor(value * 100 + 0.5), def.suffix)
            end
            table.insert(totalRows, UI.Panel {
                flexDirection = "row", alignItems = "center", justifyContent = "space-between",
                height = 40, padding = { 0, 10 },
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line, borderWidth = 1,
                children = {
                    UI.Label { text = def.label, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                    UI.Label { text = text:match("%+.+$") or text, fontSize = 15, fontWeight = "bold", fontColor = COLORS.primary, maxLines = 1 },
                },
            })
        end
    end
    if #totalRows == 0 then
        table.insert(totalRows, UI.Label {
            text = "暂无装修增益", fontSize = 14, fontColor = COLORS.caption, textAlign = "center", width = "100%",
        })
    end

    local itemRows = {}
    for _, entry in ipairs(entries) do
        local item = entry.item
        local factor = item.roomFit == roomId and 1 or 0.5
        local bonus = item.bonus or {}
        local amount
        if bonus.kind == "inspiration" then
            amount = string.format("+%.1f 灵感产出/小时", (bonus.rate or 0) * factor)
        else
            amount = string.format("+%d%% %s", math.floor((bonus.pct or 0) * factor * 100 + 0.5),
                DecorService.BonusText(item):match("%% (.+)$") or "增益")
        end
        table.insert(itemRows, UI.Panel {
            flexDirection = "row", alignItems = "center", justifyContent = "space-between", gap = 10,
            height = 46, padding = { 0, 12 },
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1,
            children = {
                UI.Label {
                    text = item.label, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text,
                    flexGrow = 1, flexBasis = 0, flexShrink = 1, maxLines = 1,
                },
                UI.Label {
                    text = amount, fontSize = 14, fontWeight = "bold", fontColor = COLORS.mintText,
                    flexShrink = 0, maxLines = 1,
                },
            },
        })
    end

    local screenHeight = (UI.GetHeight and UI.GetHeight()) or 800
    local modalBodyHeight = math.max(320, math.floor(screenHeight * 0.82) - 92)
    OpenPrototypeModal({
        key = "decor_bonus_" .. tostring(roomId),
        title = "装修增益",
        modalSize = "fullscreen",
        contentPadding = 16,
        contentGap = 0,
        body = function()
            return UI.Panel {
                width = "100%",
                height = modalBodyHeight,
                flexDirection = "column",
                children = {
                    UI.Label {
                        text = "总增益",
                        fontSize = 16,
                        fontWeight = "bold",
                        fontColor = COLORS.dark,
                        marginBottom = 8,
                    },
                    EnableDragScroll(UI.ScrollView {
                        width = "100%",
                        flexGrow = 1,
                        flexBasis = 0,
                        flexShrink = 1,
                        scrollX = false,
                        scrollY = true,
                        showScrollbar = true,
                        scrollbarInteractive = true,
                        bounces = true,
                        padding = { 0, 0, 8, 0 },
                        gap = 8,
                        children = (function()
                            local rows = {}
                            for _, row in ipairs(totalRows) do table.insert(rows, row) end
                            if #itemRows > 0 then
                                table.insert(rows, UI.Label {
                                    text = "装修明细",
                                    fontSize = 15,
                                    fontWeight = "bold",
                                    fontColor = COLORS.dark,
                                    marginTop = 8,
                                    marginBottom = 2,
                                })
                                for _, row in ipairs(itemRows) do table.insert(rows, row) end
                            end
                            return rows
                        end)(),
                    }),
                },
            }
        end,
    })
end


local function SyncOfficeManager(profile)
    local actor = officeManagerSimulation_:GetActors()[1]
    if not actor then return end

    local manager = profile and profile.manager or nil
    local appearance = manager and manager.appearance or characterEditor_:GetAvatar()
    local managerName = manager and manager.name or appearance.name or "经纪人"

    local nameChanged = actor.name ~= managerName
    actor.name = managerName
    actor.appearance = CharacterEditor.NormalizeAppearance(appearance)
    actor.appearance.name = managerName
    actor.wanderOnly = true
    actor.wanderLabel = managerName

    -- 只在首次进场时站到房间中央并开始漫游；
    -- 后续服务器快照同步（autosave 每 15 秒/每次命令）只更新外观，
    -- 不再重置位置或重设目标点，避免打断漫游造成「闪烁换位」。
    if not actor.officeEntered then
        actor.officeEntered = true
        actor.x = 0.52
        actor.y = 0.52
        officeManagerSimulation_:EnterState(actor, 1, true)
        print("[OFFICE] 经纪人已进入办公室：" .. managerName)
    elseif nameChanged then
        -- 经纪人形象/名字变更时重新进入漫游状态（保留当前位置，不传送）
        officeManagerSimulation_:EnterState(actor, 1, true)
        print("[OFFICE] 经纪人形象已更新：" .. managerName)
    end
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
    if IsModalOpen() then ClosePrototypeModal() end
    if not PAGE_NAMES[page] then return end
    if roomInteraction_ then roomInteraction_:Cancel() end
    if DecorMode.IsActive() then DecorMode.Exit() end
    activePage_ = page
    print("[NAV] 切换页面：" .. tostring(page))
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

local function GetLoungeRooms()
    local rooms = simulation_ and simulation_.state
        and simulation_.state.rooms
        and simulation_.state.rooms.lounge
        and simulation_.state.rooms.lounge.rooms
    if type(rooms) ~= "table" or #rooms == 0 then
        return { { id = "lounge_1", capacity = 6 } }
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
    if roomInteraction_ then roomInteraction_:EndDrag() end
    Shared.ui.selectedPracticeRoomId = roomId or "practice_1"
    print("[ROOM] 选中练习室：" .. tostring(Shared.ui.selectedPracticeRoomId))
    BuildUI()
end

local function EnsureSelectedLoungeRoom()
    local rooms = GetLoungeRooms()
    local current = Shared.ui.selectedLoungeRoomId
    for _, room in ipairs(rooms) do
        if room.id == current then return current end
    end
    Shared.ui.selectedLoungeRoomId = rooms[1].id
    return rooms[1].id
end

local function SelectLoungeRoom(roomId)
    if roomInteraction_ then roomInteraction_:EndDrag() end
    Shared.ui.selectedLoungeRoomId = roomId or "lounge_1"
    print("[ROOM] 选中休息室：" .. tostring(Shared.ui.selectedLoungeRoomId))
    BuildUI()
end

local function SelectStudioSubTab(subTab)
    if roomInteraction_ then roomInteraction_:EndDrag() end
    Shared.ui.studioSubTab = subTab or "record"
    print("[ROOM] 制作室子页签：" .. tostring(Shared.ui.studioSubTab))
    BuildUI()
end

local function SelectRoom(room)
    if roomInteraction_ then roomInteraction_:Cancel() end
    activeRoom_ = room
    if room == "practice" then
        EnsureSelectedPracticeRoom()
    elseif room == "lounge" then
        EnsureSelectedLoungeRoom()
    end
    BuildUI()
end

--- 进入装修模式：隐藏常规 UI，NanoVG 接管交互（槽位高亮 + 底部物品列表）
local function EnterDecorMode()
    if not (activePage_ == "rooms" or activePage_ == "lobby") then return end
    if IsModalOpen() then ClosePrototypeModal() end
    if roomInteraction_ then roomInteraction_:Cancel() end
    DecorMode.Enter({
        RunCommand = RunCommand,
        GetSimulation = function() return simulation_ end,
        GetActiveRoom = function()
            if activeRoom_ == "practice" then return EnsureSelectedPracticeRoom() end
            if activeRoom_ == "lounge" then return EnsureSelectedLoungeRoom() end
            return activeRoom_
        end,
        OpenBonusModal = OpenDecorBonusModal,
        SetNotice = SetNotice,
        Rebuild = function() BuildUI() end,
        IsOnline = function()
            return sessionController_ and sessionController_:IsOnline() == true or false
        end,
    })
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
        rankingProvider = sessionController_ and sessionController_:GetRankingProvider() or nil,
        playerProfile = playerProfile_,
        characterEditor = characterEditor_,
        AvatarPortrait = AvatarPortrait,
        CharacterFigure = CharacterFigure,
        Card = Card,
        SectionLabel = SectionLabel,
        RunCommand = RunCommand,
        CanRunCommand = function(command)
            return sessionController_ and sessionController_:CanExecute(command) or false
        end,
        companySessionOnline = function()
            return sessionController_ and sessionController_:IsOnline() == true
        end,
        SetNotice = SetNotice,
        OpenModal = OpenPrototypeModal,
        CloseModal = ClosePrototypeModal,
        RefreshModal = RefreshPrototypeModal,
        SuppressModalDismiss = function()
            if modalController_ then modalController_:SuppressDismiss() end
        end,
        GetActiveModal = function()
            return modalController_ and modalController_:GetModal() or nil
        end,
        Rebuild = function()
            if not IsModalOpen() then BuildUI() end
        end,
        ForceRebuild = function()
            BuildUI()
        end,
        BeginIdolAppearanceEdit = BeginIdolAppearanceEdit,
        FinishIdolAppearanceEdit = FinishIdolAppearanceEdit,
        editedIdol = editedIdolId_ and simulation_.state.idols[editedIdolId_] or nil,
        SelectPage = SelectPage,
        SelectRoom = SelectRoom,
        GetActiveRoom = function()
            if activeRoom_ == "practice" then return EnsureSelectedPracticeRoom() end
            if activeRoom_ == "lounge" then return EnsureSelectedLoungeRoom() end
            return activeRoom_
        end,
        EnterDecorMode = EnterDecorMode,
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
    if activePage_ == "weibo" then return M2Pages.BuildWeibo(ctx) end
    if activePage_ == "character" then return CharacterPage.Build(GetM2Context()) end
    return {}
end

local function ResourceCapsule(label, value, valueId, onClick)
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
        pointerEvents = onClick and "auto" or "none",
        onClick = onClick,
        children = {
            UI.Label { text = label, fontSize = 9, fontColor = { 255, 255, 255, 180 }, maxLines = 1 },
            UI.Label { id = valueId, text = value, fontSize = 11, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
        },
    }
end

-- 资源说明弹窗：点击顶栏资源胶囊打开；星光弹窗内含兑换操作。
local RESOURCE_DESCRIPTIONS = {
    cash = {
        title = "资金",
        desc = "公司日常运营货币，用于支付日薪、制作、录音与舞台报名等开销。",
        sources = { "专辑销量收入", "粉丝见面会门票", "打歌 / 综艺 / 电台结算" },
    },
    fans = {
        title = "粉丝",
        desc = "公司粉丝总量（全体签约成员个人粉之和），决定周评级与榜单名次。",
        sources = { "舞台与打歌吸粉", "专辑销量沉淀", "日常活动与热搜曝光" },
    },
    inspiration = {
        title = "灵感",
        desc = "制作歌曲消耗的创意资源。",
        sources = { "员工培训与做歌产出", "随时间自然恢复" },
    },
    starlight = {
        title = "星光",
        desc = "招募专用货币，用于开启试镜。",
        sources = { "每日登录奖励", "周评级上榜", "打歌舞台上榜", "每日资金兑换" },
    },
}

local function OpenResourceModal(resourceKey)
    local def = RESOURCE_DESCRIPTIONS[resourceKey] or RESOURCE_DESCRIPTIONS.cash
    local resources = simulation_:GetResources() or {}
    local valueText = (resourceKey == "cash" and FormatNumber(resources.cash or 0))
        or (resourceKey == "fans" and FormatNumber(resources.fans or 0))
        or (resourceKey == "inspiration" and FormatNumber(resources.inspiration or 0))
        or FormatNumber(resources.starlight or 0)

    local body = function()
        -- 获取途径：每个来源一行独立卡片（文本居中，无描边，中性灰底）
        local rows = {}
        for _, src in ipairs(def.sources or {}) do
            table.insert(rows, UI.Panel {
                padding = { 14, 16 },
                borderRadius = 16,
                backgroundColor = COLORS.disabled,
                children = {
                    UI.Label { text = src, fontSize = 15, fontColor = COLORS.text, textAlign = "center", maxLines = 1 },
                },
            })
        end

        return UI.Panel {
            gap = 14,
            children = {
                -- 信息卡：资源名（左）+ 当前值（右）+ 描述（白底 + 细边框 + 轻阴影）
                UI.Panel {
                    padding = 18,
                    gap = 10,
                    borderRadius = 18,
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line,
                    borderWidth = 1,
                    boxShadow = PANEL_SHADOW,
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            justifyContent = "space-between",
                            gap = 12,
                            children = {
                                UI.Label { text = def.title, fontSize = 18, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                                UI.Label { text = valueText, fontSize = 34, fontWeight = "bold", fontColor = COLORS.primary, maxLines = 1 },
                            },
                        },
                        UI.Panel { height = 1, backgroundColor = COLORS.line },
                        UI.Label { text = def.desc, fontSize = 12, fontColor = COLORS.muted, whiteSpace = "normal" },
                    },
                },
                UI.Label { text = "获取途径", fontSize = 15, fontWeight = "bold", fontColor = COLORS.text },
                table.unpack(rows),
            },
        }
    end

    local footer
    if resourceKey == "starlight" then
        footer = function()
            return UI.Panel {
                children = {
                    UI.Button {
                        text = "兑换星光",
                        variant = "primary",
                        width = "100%",
                        height = 48,
                        fontSize = 15,
                        borderWidth = 0,
                        onClick = function()
                            local ok = RunCommand("ExchangeStarlight", {})
                            if ok and RefreshPrototypeModal then RefreshPrototypeModal() end
                        end,
                    },
                },
            }
        end
    end

    OpenPrototypeModal({
        key = "resource_" .. resourceKey,
        title = def.title,
        modalSize = "fullscreen",
        titleFontSize = 20,
        contentPadding = 20,
        contentGap = 12,
        body = body,
        footer = footer,
    })
end

-- 公司等级/评级徽章（顶栏），点击打开公司经营面板
local COMPANY_RATING_COLORS = {
    gold = { 255, 204, 92, 255 },
    silver = { 198, 212, 228, 255 },
    bronze = { 216, 156, 114, 255 },
}
local COMPANY_RATING_SHORT = { gold = "金", silver = "银", bronze = "铜" }

local function CompanyLevelBadge(level)
    return UI.Panel {
        flexDirection = "row", alignItems = "center", justifyContent = "center",
        height = 20, padding = { 0, 8 }, borderRadius = 999,
        backgroundColor = { 255, 255, 255, 255 },
        flexShrink = 0,
        pointerEvents = "none",
        children = {
            UI.Label {
                id = "hud_company_level",
                text = "Lv." .. tostring(level or 1),
                fontSize = 10, fontWeight = "bold", fontColor = { 48, 42, 52, 255 }, maxLines = 1,
            },
        },
    }
end

local function CompanyRatingBadge(ratingId)
    local color = COMPANY_RATING_COLORS[ratingId] or COMPANY_RATING_COLORS.bronze
    return UI.Panel {
        flexDirection = "row", alignItems = "center", justifyContent = "center",
        height = 20, padding = { 0, 8 }, borderRadius = 999,
        backgroundColor = { 255, 255, 255, 28 }, flexShrink = 0,
        pointerEvents = "none",
        children = {
            UI.Label {
                id = "hud_company_rating",
                text = COMPANY_RATING_SHORT[ratingId] or "铜",
                fontSize = 10, fontWeight = "bold", fontColor = color, maxLines = 1,
            },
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

local function LoungeRoomStatus(room)
    if not room then return "空闲" end
    for _, schedule in ipairs(simulation_ and simulation_.state and simulation_.state.schedules or {}) do
        if schedule.roomId == room.id and schedule.kind == "rest" and (schedule.endsAt or 0) > (simulation_.state.now or 0) then
            return "休息中"
        end
    end
    return "空闲"
end

local function LoungeSubTab(room, selected, onClick)
    local bg = selected and COLORS.primary or COLORS.surface
    local fg = selected and COLORS.white or COLORS.text
    return UI.Panel {
        width = 72, height = PRACTICE_SUBTAB_HEIGHT, padding = { 6, 4 }, borderRadius = 16,
        backgroundColor = bg, alignItems = "center", justifyContent = "center", gap = 2,
        boxShadow = { { x = 0, y = 3, blur = 8, color = { 40, 20, 40, 28 } } },
        onClick = onClick,
        children = {
            UI.Label { text = "休息室", fontSize = 12, fontWeight = "bold", fontColor = fg, textAlign = "center", maxLines = 1 },
            UI.Label { text = LoungeRoomStatus(room), fontSize = 10, fontWeight = "bold", fontColor = fg, textAlign = "center", maxLines = 1 },
        },
    }
end

local function LoungeRoomCap()
    local growth = simulation_ and simulation_.GetCompanyGrowth and simulation_:GetCompanyGrowth() or {}
    local level = tonumber(growth.level) or 1
    if level >= 22 then return 5 end
    if level >= 14 then return 4 end
    if level >= 6 then return 3 end
    if level >= 2 then return 2 end
    return 1
end

local function ExpandLoungeTab()
    return UI.Panel {
        width = 72, height = PRACTICE_SUBTAB_HEIGHT, padding = { 6, 4 }, borderRadius = 16,
        backgroundColor = COLORS.surface, alignItems = "center", justifyContent = "center", gap = 2,
        boxShadow = { { x = 0, y = 3, blur = 8, color = { 40, 20, 40, 28 } } },
        onClick = function() RunCommand("ExpandLoungeRoom", {}) end,
        children = {
            UI.Label { text = "+ 扩建", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, textAlign = "center", maxLines = 1 },
            UI.Label { text = "¥60,000", fontSize = 10, fontWeight = "bold", fontColor = COLORS.caption, textAlign = "center", maxLines = 1 },
        },
    }
end

local function BuildLoungeSubTabs()
    local selectedId = EnsureSelectedLoungeRoom()
    local rooms = GetLoungeRooms()
    local kids = {}
    for _, room in ipairs(rooms) do
        local roomId = room.id
        table.insert(kids, LoungeSubTab(room, roomId == selectedId, function() SelectLoungeRoom(roomId) end))
    end
    if #rooms < LoungeRoomCap() then table.insert(kids, ExpandLoungeTab()) end
    return UI.Panel {
        position = "absolute", left = 12, right = 12,
        top = ROOM_TAB_TOP + ROOM_TAB_HEIGHT + PRACTICE_SUBTAB_GAP,
        height = PRACTICE_SUBTAB_HEIGHT, flexDirection = "row", justifyContent = "center",
        alignItems = "center", gap = 8, pointerEvents = "auto", children = kids,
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


local function BuildSessionReplacedUI()
    uiRoot_ = UI.Panel {
        width = "100%",
        height = "100%",
        backgroundColor = { 0, 0, 0, 255 },
        pointerEvents = "box-only",
        onPointerDown = function() end,
        onPointerUp = function() end,
        onClick = function() end,
        justifyContent = "center",
        alignItems = "center",
        padding = 32,
        children = {
            UI.Panel {
                width = "100%",
                maxWidth = 360,
                alignItems = "center",
                gap = 14,
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = "账号已在其他设备登录",
                        fontSize = 24,
                        fontWeight = "bold",
                        fontColor = { 255, 255, 255, 255 },
                        textAlign = "center",
                    },
                    UI.Label {
                        text = sessionReplacedMessage_ or "当前会话已退出，无法继续进行游戏操作。",
                        fontSize = 15,
                        fontColor = { 210, 210, 210, 255 },
                        textAlign = "center",
                        whiteSpace = "normal",
                    },
                },
            },
        },
    }
    UI.SetRoot(uiRoot_, true)
end

function BuildUI()
    if sessionReplaced_ then return end
    SyncModalState()
    -- 原型模态打开时：禁止整页每帧重绘（防丢点击/闪烁）
    if IsModalOpen() then
        return
    end
    -- 装修模式：隐藏全部常规 UI，NanoVG 层接管（槽位高亮 + 底部列表 + 完成按钮）
    if DecorMode.IsActive() then
        uiRoot_ = UI.Panel {
            width = "100%", height = "100%",
            backgroundColor = { 0, 0, 0, 0 },
            pointerEvents = "none",
            children = {},
        }
        UI.SetRoot(uiRoot_, true)
        return
    end

    local resources = simulation_:GetResources()
    local companyName = simulation_:GetCompanyName()
    local managerName = simulation_:GetManagerName()
    local companyGrowth = simulation_.GetCompanyGrowth and simulation_:GetCompanyGrowth() or nil
    local companyRatingId = (companyGrowth and companyGrowth.rating) or "bronze"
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
    local function SelectNavigationPage(pageId)
        if activePage_ == pageId or (pageId == "rooms" and activePage_ == "lobby") then return end
        SelectPage(pageId)
    end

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
            onClick = function() SelectNavigationPage(pageId) end,
        })
    end

    local bottomNavigation = UI.Panel {
        position = "absolute", left = 0, right = 0, bottom = 0, height = 60,
        flexDirection = "row", gap = 0, padding = { 4, 0 },
        backgroundColor = COLORS.surface,
        boxShadow = { { x = 0, y = -4, blur = 16, color = { 40, 20, 40, 28 } } },
        pointerEvents = "auto",
        children = navButtons,
    }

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
                -- 头像 + 等级徽章（胶囊叠在头像右下角）
                UI.Panel {
                    width = 54, height = 54,
                    flexShrink = 0,
                    pointerEvents = "auto",
                    children = {
                        AvatarPortrait {
                            appearance = managerAppearance,
                            width = 54, height = 54,
                            flexShrink = 0,
                            maskColor = COLORS.topbar,
                            pointerEvents = "auto",
                            onClick = function() OpenProfilePopup() end,
                        },
                        -- 公司等级徽章：头像下方水平居中
                        UI.Panel {
                            position = "absolute",
                            bottom = -10,
                            left = 0,
                            right = 0,
                            flexDirection = "row",
                            justifyContent = "center",
                            alignItems = "center",
                            pointerEvents = "auto",
                            onClick = function()
                                if M2Pages.OpenCompanyPanel then
                                    M2Pages.OpenCompanyPanel(GetM2Context())
                                end
                            end,
                            children = {
                                CompanyLevelBadge(companyGrowth and companyGrowth.level or 1),
                            },
                        },
                    },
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
                            gap = 6,
                            children = {
                                -- 公司名 + 评级徽章（紧贴名字后面）
                                UI.Panel {
                                    flexDirection = "row",
                                    alignItems = "center",
                                    gap = 4,
                                    flexGrow = 1,
                                    flexShrink = 1,
                                    children = {
                                        UI.Label {
                                            text = companyName,
                                            flexShrink = 1,
                                            fontSize = 16,
                                            fontWeight = "bold",
                                            fontColor = COLORS.white,
                                            maxLines = 1,
                                        },
                                        UI.Panel {
                                            id = "hud_rating_badge_wrap",
                                            flexDirection = "row",
                                            alignItems = "center",
                                            gap = 4,
                                            flexShrink = 0,
                                            visible = companyRatingId ~= "none",
                                            pointerEvents = "auto",
                                            onClick = function()
                                                if M2Pages.OpenCompanyPanel then
                                                    M2Pages.OpenCompanyPanel(GetM2Context())
                                                end
                                            end,
                                            children = {
                                                CompanyRatingBadge(companyRatingId),
                                            },
                                        },
                                    },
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
                                ResourceCapsule("资金", FormatNumber(resources.cash), "hud_cash", function() OpenResourceModal("cash") end),
                                ResourceCapsule("星光", FormatNumber(resources.starlight or 0), "hud_starlight", function() OpenResourceModal("starlight") end),
                                ResourceCapsule("粉丝", FormatNumber(resources.fans), "hud_fans", function() OpenResourceModal("fans") end),
                                ResourceCapsule("灵感", FormatNumber(resources.inspiration), "hud_inspiration", function() OpenResourceModal("inspiration") end),
                            },
                        },
                    },
                },
            },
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
        local showLoungeSubTabs = activeRoom_ == "lounge"
        if showLoungeSubTabs then
            table.insert(children, BuildLoungeSubTabs())
        end
        local showStudioSubTabs = activeRoom_ == "studio"
        if showStudioSubTabs then
            table.insert(children, BuildStudioSubTabs())
        end
        local hasSubTabs = showPracticeSubTabs or showLoungeSubTabs or showStudioSubTabs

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

        -- 检测当前房间是否有进行中的任务（练习/上课/录音/MV/休息）。
        -- 有任务时会显示进度条，将底部操作卡与房间场景整体上抬，避免挤压下方按钮。
        local hasActiveTask = false
        if activeRoom_ == "practice" or activeRoom_ == "classroom" then
            local targetRoomId = activeRoom_ == "practice" and (Shared.ui.selectedPracticeRoomId or "practice_1") or "classroom"
            hasActiveTask = simulation_:GetActiveRoomSchedule(targetRoomId) ~= nil
        elseif activeRoom_ == "studio" then
            for _, song in pairs(simulation_.state.songs or {}) do
                if song.state == "recording" or song.mvState == "shooting" then
                    hasActiveTask = true
                    break
                end
            end
        elseif activeRoom_ == "lounge" then
            local targetRoomId = EnsureSelectedLoungeRoom()
            hasActiveTask = simulation_:GetActiveRoomSchedule(targetRoomId) ~= nil
        end
        taskLiftPx_ = hasActiveTask and TASK_LIFT_PX or 0
        local _, logicalHeight = GetLogicalScreenSize()
        local liftRatio = logicalHeight and logicalHeight > 0 and (taskLiftPx_ / logicalHeight) or 0
        local sceneBottomPct = (1 - ROOM_CARD_TOP_RATIO + liftRatio) * 100
        local cardTopPct = (ROOM_CARD_TOP_RATIO - liftRatio) * 100

        -- 中间场景透传
        table.insert(children, UI.Panel {
            position = "absolute", left = 0, right = 0, top = headerBottom + 8, bottom = string.format("%.2f%%", sceneBottomPct),
            backgroundColor = { 0, 0, 0, 0 },
            pointerEvents = "none",
            children = {},
        })

        -- 底部操作卡：有进行中任务时整体上抬（进度条显示在卡内，按钮不被向下挤压）
        table.insert(children, UI.Panel {
            position = "absolute", left = 0, right = 0, top = string.format("%.2f%%", cardTopPct), bottom = 60,
            padding = { 14, 16, 10, 16 }, gap = 8,
            backgroundColor = COLORS.surface,
            borderRadius = { 24, 24, 0, 0 },
            boxShadow = { { x = 0, y = -6, blur = 18, color = { 40, 20, 40, 30 } } },
            overflow = "hidden",
            pointerEvents = "auto",
            children = {
                M2Pages.BuildRoomActionGrid(GetM2Context(), activeRoom_),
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
        -- 业务页面由 UI 内容区负责绘制；这里用透明层承接底部结构，不让 NanoVG 房间场景覆盖上方页面。
        table.insert(children, UI.Panel {
            position = "absolute", left = 0, right = 0, top = TOPBAR_HEIGHT, bottom = 60,
            backgroundColor = COLORS.canvas,
            pointerEvents = "none",
            children = {},
        })
        table.insert(children, UI.Panel {
            position = "absolute", left = 12, right = 12, top = TOPBAR_HEIGHT + 8, bottom = 60,
            padding = 4, gap = 6,
            backgroundColor = COLORS.canvas,
            overflow = "hidden", pointerEvents = "auto",
            children = {
                EnableDragScroll(UI.ScrollView {
                    flexGrow = 1, flexBasis = 0, scrollY = true, scrollX = false,
                    showScrollbar = false, gap = 10,
                    children = BuildPageContent(),
                }),
            },
        })
    end

    -- 底部导航放在 SafeAreaView 外层，避免页面 ScrollView 截获全局导航点击。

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
            bottomNavigation,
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
    elseif activePage_ == "weibo" then
        weiboPageSignature_ = GetWeiboPageSignature()
    end
    hudSignature_ = GetHudSignature()
    UI.SetRoot(uiRoot_, true)
end

local function BuildRootUI()
    if sessionReplaced_ then
        BuildSessionReplacedUI()
        return
    end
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
        FormatNumber(resources.starlight or 0),
        FormatNumber(resources.fans),
        FormatNumber(resources.inspiration),
        tostring((badges.pendingShows or 0) + (badges.endingSoon or 0) + (badges.demoReady or 0)),
    }, "|")
end

GetRoomsPageSignature = function()
    local parts = {
        tostring(activeRoom_ or ""),
        tostring(Shared.ui.selectedPracticeRoomId or ""),
        tostring(Shared.ui.selectedLoungeRoomId or ""),
        tostring(#GetPracticeRooms()),
        tostring(#GetLoungeRooms()),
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
    -- 日常活动档期变化也触发活动页刷新
    for _, schedule in ipairs(simulation_.state.schedules or {}) do
        if schedule.kind == "activity" then
            table.insert(parts, table.concat({
                tostring(schedule.id or ""),
                tostring(schedule.activityId or ""),
                tostring(schedule.groupId or ""),
                tostring(schedule.endsAt or ""),
            }, ":"))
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
    -- 回归档案：回归结束时新增记录，触发报告页重建
    local archive = simulation_.GetReleaseArchive and simulation_:GetReleaseArchive() or {}
    for _, rel in ipairs(archive) do
        local s = rel.summary or {}
        table.insert(parts, "a:" .. tostring(rel.id) .. ":" .. tostring(s.endedAt or 0))
    end
    return table.concat(parts, "|")
end

GetWeiboPageSignature = function()
    local parts = {}
    -- 只包含「排序后的热搜条目序列」：热度等比衰减不改变相对顺序，
    -- 因此微衰减不会触发重建；只有进榜/出榜/排名变化才需要重建
    local hot = simulation_.GetWeiboHot and simulation_:GetWeiboHot() or {}
    for _, item in ipairs(hot) do
        table.insert(parts, "h:" .. tostring(item.id))
    end
    table.insert(parts, "seg:" .. tostring(Shared.ui.weiboSeg or "trend"))
    local posts = simulation_.GetWeiboPosts and simulation_:GetWeiboPosts() or {}
    for _, post in ipairs(posts) do
        table.insert(parts, "p:" .. tostring(post.id) .. ":" .. tostring(#(post.comments or {})))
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

local function SetBarWidth(id, fraction)
    local function apply(root)
        if not root or not root.FindById then return false end
        local node = root:FindById(id)
        if node and node.SetWidth then
            node:SetWidth(string.format("%.1f%%", math.max(0, math.min(1, fraction)) * 100))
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
    local now = GetDisplayNow()
    local songs = simulation_.state.songs or {}
    local subTab = Shared.ui.studioSubTab or "record"
    local song, endsAt, totalSeconds, acceleratedSeconds, startedAt
    if subTab == "mv" then
        for _, s in pairs(songs) do
            if s.mvState == "shooting" and s.mvEndsAt then
                song = s
                endsAt = s.mvEndsAt
                totalSeconds = s.mvTotalSeconds
                    or ((s.mvStartedAt and (s.mvEndsAt - s.mvStartedAt))
                        or ((Catalogs.MV and Catalogs.MV.hours or 6) * Time.HOUR))
                acceleratedSeconds = s.mvAcceleratedSeconds or 0
                startedAt = s.mvStartedAt or now
                break
            end
        end
    else
        for _, s in pairs(songs) do
            if s.state == "recording" and s.recordEndsAt then
                song = s
                endsAt = s.recordEndsAt
                totalSeconds = s.recordTotalSeconds
                    or ((s.recordStartedAt and (s.recordEndsAt - s.recordStartedAt))
                        or (Catalogs.RECORDING.hours * Time.HOUR))
                acceleratedSeconds = s.recordAcceleratedSeconds or 0
                startedAt = s.recordStartedAt or now
                break
            end
        end
    end
    if not endsAt then return end
    local remain = math.max(0, endsAt - now)
    SetLabelText("studio_task_remain", "剩余 " .. Time.FormatDuration(remain))
    if song and totalSeconds and totalSeconds > 0 then
        SetBarValue("studio_task_bar", Shared.TaskProgress(startedAt, totalSeconds, acceleratedSeconds, now))
    end
end

-- 练习室/教学室训练 + 休息室休息的进度就地刷新（倒计时 + 进度条）
local function RefreshRoomScheduleLiveTexts()
    local now = GetDisplayNow()
    local roomId = nil
    if activeRoom_ == "practice" then
        roomId = Shared.ui.selectedPracticeRoomId or "practice_1"
    elseif activeRoom_ == "classroom" then
        roomId = "classroom"
    elseif activeRoom_ == "lounge" then
        roomId = EnsureSelectedLoungeRoom()
    end
    if not roomId then return end

    local schedule = simulation_.GetActiveRoomSchedule and simulation_:GetActiveRoomSchedule(roomId)
    if not schedule then return end
    local startedAt = tonumber(schedule.startedAt) or now
    local endsAt = tonumber(schedule.endsAt) or now
    local remain = math.max(0, endsAt - now)
    local remainHours = remain / Time.HOUR
    local remainText = remainHours >= 1
        and string.format("剩余 %.1f 小时", remainHours)
        or string.format("剩余 %d 分钟", math.max(1, math.ceil(remain / 60)))
    local totalSeconds = tonumber(schedule.totalSeconds) or math.max(1, endsAt - startedAt)
    local progress = Shared.TaskProgress(startedAt, totalSeconds, schedule.acceleratedSeconds, now)

    if schedule.kind == "rest" then
        SetLabelText("lounge_remain", remainText)
        SetBarValue("lounge_bar", progress)
        return
    end

    local Catalogs = require("IdolCompany.Data.Catalogs")
    local intensity = Catalogs.INTENSITY[schedule.intensity]
    local prefix = intensity and intensity.label or "标准"
    local release = schedule.releaseId and simulation_.state.releases[schedule.releaseId] or nil
    if schedule.prep and release then prefix = release.title or "专辑筹备" end
    SetLabelText("room_train_remain", prefix .. " · " .. remainText)
    SetBarValue("room_train_bar", progress)
end

-- 专辑详情弹窗内曲目双标签的实时刷新（录音/MV 倒计时与完成态）
local function RefreshModalLiveTexts()
    if not IsModalOpen() then return end
    -- 加速弹窗：剩余时间与进度条就地刷新
    if activeModalKey_ == "speed_up" then
        local info = M2Pages.GetSpeedUpProgress and M2Pages.GetSpeedUpProgress({ simulation = simulation_ }) or nil
        if info then
            SetLabelText("speedup_remain", "剩余 " .. Time.FormatDuration(info.remaining))
            SetBarValue("speedup_bar", info.progress)
        end
        return
    end
    if activeModalKey_ ~= "album_detail" then return end
    local now = GetDisplayNow()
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
    SetLabelText("hud_starlight", FormatNumber(resources.starlight or 0))
    SetLabelText("hud_fans", FormatNumber(resources.fans))
    SetLabelText("hud_inspiration", FormatNumber(resources.inspiration))
    -- 公司等级/评级徽章实时刷新（无奖牌时隐藏评级徽章）
    local growth = simulation_.GetCompanyGrowth and simulation_:GetCompanyGrowth() or nil
    if growth then
        SetLabelText("hud_company_level", "Lv." .. tostring(growth.level or 1))
        local ratingId = growth.rating or "none"
        local wrap = uiRoot_ and uiRoot_:FindById("hud_rating_badge_wrap")
        if wrap and wrap.SetVisible then
            wrap:SetVisible(ratingId ~= "none")
        end
        if ratingId ~= "none" then
            SetLabelText("hud_company_rating",
                COMPANY_RATING_SHORT[ratingId] or "金",
                COMPANY_RATING_COLORS[ratingId] or COMPANY_RATING_COLORS.gold)
        end
    end
    local report = uiRoot_:FindById("hud_report")
    if report and report.SetText then
        report:SetText(reportLabel)
    end
    hudSignature_ = GetHudSignature()
    return true
end

local function ShouldRebuildForCurrentPage()
    if IsModalOpen() then return false end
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
    if activePage_ == "weibo" then
        return weiboPageSignature_ ~= GetWeiboPageSignature()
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
        RefreshRoomScheduleLiveTexts()
    end
    if activePage_ == "groups" then
        -- 组合页筹备状态板的曲目录音/MV 双标签就地刷新（倒计时与完成态）
        for _, song in pairs(simulation_.state.songs or {}) do
            if song.state == "recording" or song.mvState == "shooting" or song.recordedAt or song.hasMv == true then
                local now = GetDisplayNow()
                local recText, recColor = Shared.SongRecordTag(song, now, COLORS)
                SetLabelText("group_rec_" .. tostring(song.id), recText, recColor)
                local mvText, mvColor = Shared.SongMvTag(song, now, COLORS)
                SetLabelText("group_mv_" .. tostring(song.id), mvText, mvColor)
            end
        end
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
        -- 员工培训状态变化：整页重建（确保培训进度行出现/消失）
        if Shared.ui.staffTrainChanged then
            Shared.ui.staffTrainChanged = false
            BuildUI()
            return
        end
        local soonest, left
        local displayNow = GetDisplayNow()
        -- 就地刷新培训进度与剩余时间
        local trainCatalogs = require("IdolCompany.Data.Catalogs")
        for _, staff in pairs(simulation_.state.staff or {}) do
            if staff.trainEndsAt and staff.trainStartedAt then
                if staff.trainEndsAt <= displayNow then
                    Shared.ui.staffTrainChanged = true
                else
                    local trainDef = trainCatalogs.STAFF_TRAINING[staff.trainKind]
                    local trainTotal = math.max(1, (trainDef and trainDef.hours or 2) * Time.HOUR)
                    local remain = math.max(0, staff.trainEndsAt - displayNow)
                    local elapsed = math.max(0, displayNow - (staff.trainStartedAt or (staff.trainEndsAt - trainTotal)))
                    local progress = math.max(0, math.min(1, elapsed / trainTotal))
                    SetBarWidth("staff_train_bar_" .. tostring(staff.id), progress)
                    SetLabelText("staff_train_remain_" .. tostring(staff.id), "培训中 · 剩余 " .. Time.FormatDuration(remain))
                end
            end
        end
        for _, song in pairs(simulation_.state.songs or {}) do
            if song.state == "producing" and song.produceEndsAt then
                local remain = math.max(0, song.produceEndsAt - displayNow)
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

local function SetupCompanySession(profile)
    if not sessionController_ then
        sessionController_ = ClientSessionController.New({
            IsOnlineMode = function() return isOnlineMode_ end,
            GetSimulation = function() return simulation_ end,
            CreateLocalSession = function(simulation)
                return LocalCompanySession.New(simulation, PlayerProfile, { rivalRankAvatars = rivalRankAvatars_ })
            end,
            CreateRemoteSession = function() return RemoteCompanySessionAdapter.New() end,
            SetNotice = SetNotice,
            ClearNotice = function()
                floatingNotice_:Clear()
            end,
            ShowSessionReplaced = function(message)
                print("[NETWORK] 客户端进入异地登录锁定：" .. tostring(message))
                if sessionReplaced_ then return end
                sessionReplaced_ = true
                sessionReplacedMessage_ = message
                if modalController_ then modalController_:Close() end
                SyncModalState()
                if roomInteraction_ then roomInteraction_:Cancel() end
                if DecorMode.IsActive() then DecorMode.Exit() end
                BuildRootUI()
            end,
            SetServerTimeBase = function(serverTime, stateNow)
                serverNowBase_ = tonumber(serverTime)
                stateNowBase_ = stateNow
            end,
            SetPlayerProfile = function(profileData) playerProfile_ = profileData end,
            SyncOfficeManager = SyncOfficeManager,
            MarkSaveClean = function()
                saveDirty_ = false
                saveAccumulator_ = 0
            end,
            MarkSaveDirty = MarkGameSaveDirty,
            HasActiveModal = function() return IsModalOpen() end,
            ShouldRebuildPage = ShouldRebuildForCurrentPage,
            BuildUI = BuildUI,
            RefreshLiveTexts = RefreshLiveTexts,
            SetSelectedLoungeRoom = function(roomId)
                Shared.ui.selectedLoungeRoomId = roomId
                print("[ROOM] 扩建成功，切到 " .. tostring(roomId))
            end,
            SetSelectedPracticeRoom = function(roomId)
                Shared.ui.selectedPracticeRoomId = roomId
                print("[ROOM] 扩建成功，切到 " .. tostring(roomId))
            end,
        })
    end
    sessionController_:Start(profile)
end

-- 清除全部本地存档并回到经纪人创建流程（重新开始游戏）。
local function RestartWithClearedSave()
    if sessionController_ then
        sessionController_:Stop()
    end
    serverNowBase_ = nil
    stateNowBase_ = nil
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
    -- 公司等级/经验/评级
    local Catalogs = require("IdolCompany.Data.Catalogs")
    local growth = simulation_.GetCompanyGrowth and simulation_:GetCompanyGrowth() or nil
    local level = growth and growth.level or 1
    local isMax = growth and growth.isMax or false
    local expNow = growth and growth.exp or 0
    local expNext = growth and growth.expToNext or 0
    local ratingId = growth and growth.rating or "none"
    local ratingDef = (Catalogs.RatingDef and ratingId ~= "none") and Catalogs.RatingDef(ratingId) or nil

    -- 评级徽章：金/银/铜胶囊；未上榜为灰色
    local function ratingBadge()
        if ratingId == "none" or not ratingDef then
            return UI.Panel {
                flexDirection = "row", alignItems = "center",
                height = 28, padding = { 0, 14 },
                borderRadius = 999,
                backgroundColor = COLORS.disabled,
                children = {
                    UI.Label { text = "未上榜", fontSize = 12, fontWeight = "bold", fontColor = COLORS.caption, maxLines = 1 },
                },
            }
        end
        return UI.Panel {
            flexDirection = "row", alignItems = "center",
            height = 28, padding = { 0, 14 },
            borderRadius = 999,
            backgroundColor = ratingDef.color,
            children = {
                UI.Label { text = ratingDef.label, fontSize = 12, fontWeight = "bold", fontColor = { 60, 40, 20, 255 }, maxLines = 1 },
            },
        }
    end

    OpenPrototypeModal({
        key = "profile",
        title = "档案",
        modalSize = "fullscreen",
        titleFontSize = 20,
        contentPadding = 20,
        body = function()
            return UI.Panel {
                gap = 14,
                children = {
                    -- 经纪人卡（白底 + 细边框 + 轻阴影，头像居中）
                    UI.Panel {
                        gap = 12,
                        padding = 22,
                        alignItems = "center",
                        borderRadius = 18,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line,
                        borderWidth = 1,
                        boxShadow = PANEL_SHADOW,
                        children = {
                            AvatarPortrait {
                                appearance = appearance,
                                width = 108, height = 108,
                                maskColor = COLORS.surface,
                            },
                            UI.Panel {
                                alignItems = "center",
                                gap = 4,
                                children = {
                                    UI.Label { text = managerName, fontSize = 20, fontWeight = "bold", fontColor = COLORS.text },
                                    UI.Label { text = companyName, fontSize = 13, fontColor = COLORS.muted },
                                },
                            },
                        },
                    },
                    -- 公司成长卡（白底：等级 / 经验条 / 本周评级）
                    UI.Panel {
                        gap = 10,
                        padding = 16,
                        borderRadius = 18,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line,
                        borderWidth = 1,
                        boxShadow = PANEL_SHADOW,
                        children = {
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 10,
                                children = {
                                    UI.Label { text = "公司等级", fontSize = 14, fontWeight = "bold", fontColor = COLORS.muted, maxLines = 1 },
                                    UI.Label { text = "Lv." .. tostring(level), fontSize = 18, fontWeight = "bold", fontColor = COLORS.primary, maxLines = 1 },
                                },
                            },
                            UI.Panel { height = 1, backgroundColor = COLORS.line },
                            -- 经验行（与公司等级同格式：标签左 / 数值右，下方进度条）
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 10,
                                children = {
                                    UI.Label { text = "经验", fontSize = 14, fontWeight = "bold", fontColor = COLORS.muted, maxLines = 1 },
                                    UI.Label {
                                        text = isMax and "已满级" or string.format("%d / %d", expNow, expNext),
                                        fontSize = 18, fontWeight = "bold", fontColor = COLORS.primary, maxLines = 1,
                                    },
                                },
                            },
                            -- 经验进度条（Panel 嵌套自绘：浅灰底可见 + 粉色填充）
                            UI.Panel {
                                width = "100%",
                                height = 10,
                                borderRadius = 5,
                                backgroundColor = COLORS.disabled,
                                overflow = "hidden",
                                children = (function()
                                    local pct = growth and growth.pct or 0
                                    local fill = {}
                                    if pct > 0.001 then
                                        table.insert(fill, UI.Panel {
                                            width = string.format("%d%%", math.floor(pct * 100)),
                                            height = "100%",
                                            borderRadius = 5,
                                            backgroundColor = COLORS.primary,
                                        })
                                    end
                                    return fill
                                end)(),
                            },
                            UI.Panel { height = 1, backgroundColor = COLORS.line },
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 10,
                                children = {
                                    UI.Label { text = "本周评级", fontSize = 14, fontWeight = "bold", fontColor = COLORS.muted, maxLines = 1 },
                                    ratingBadge(),
                                },
                            },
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
                height = 48,
                fontSize = 15,
                borderWidth = 0,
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

    roomInteraction_ = RoomInteraction.New({
        GetActivePage = function() return activePage_ end,
        GetActiveRoom = function()
            if activeRoom_ == "practice" then return EnsureSelectedPracticeRoom() end
            if activeRoom_ == "lounge" then return EnsureSelectedLoungeRoom() end
            return activeRoom_
        end,
        ToLogical = GetLogicalPointer,
        GetLogicalScreenSize = GetLogicalScreenSize,
        GetRoomViewport = GetRoomViewport,
        GetPracticeSimulation = function() return practiceRoomSimulation_ end,
        GetOfficeSimulation = function() return officeManagerSimulation_ end,
        floorRatio = FLOOR_RATIO,
    })
    -- 主循环由 BeginFrame 事件驱动（注册在 UI.Init 之后确保收到事件分发）。
    -- 真实环境中 Update 事件经常不分发（日志证实），而 BeginFrame 每帧可靠触发。
    UI.Init({ theme = LUMEN_THEME, scale = UI.Scale.DEFAULT, autoEvents = { input = true, update = true, render = true } })
    modalController_ = ModalController.New({ UI = UI, COLORS = COLORS, MODAL_SHADOW = MODAL_SHADOW })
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
    -- 主循环由 BeginFrame 每帧驱动（Update 事件在真实环境经常不分发，BeginFrame 可靠）。
    SubscribeToEvent("BeginFrame", function(_, eventData)
        HandleBeginFrameFallback("BeginFrame", eventData)
    end)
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
    if sessionController_ then
        sessionController_:Stop()
    end
    UI.Shutdown()
    if nvgContext_ then nvgDelete(nvgContext_) nvgContext_ = nil end
end

--- BeginFrame 主循环驱动：每帧执行主循环逻辑。
--- 真实环境中 Update 事件经常不分发，因此主循环由 BeginFrame 驱动；异常时记录日志。
---@param eventType string
---@param eventData table
function HandleBeginFrameFallback(eventType, eventData)
    local okInner, errInner = pcall(HandleUpdateInner, eventType, eventData)
    if not okInner then
        print("[LUMEN] 主循环异常：" .. tostring(errInner))
    end
end

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdateInner(eventType, eventData)
    local rawDelta = eventData:GetFloat("TimeStep")
    -- 兜底：部分环境（如 BeginFrame 事件）的 TimeStep 可能为 0，改用引擎帧时间
    if rawDelta <= 0 then
        rawDelta = GetTime():GetTimeStep()
    end
    local delta = rawDelta
    if sessionController_ and not (onboarding_ and onboarding_:IsBlocking()) then
        delta = select(1, sessionController_:Update(rawDelta))
    end
    elapsed_ = elapsed_ + delta
    if onboarding_ and onboarding_:IsBlocking() then
        onboarding_:Tick(delta)
        return
    end

    if sessionController_ and not sessionController_:IsOnline() then
        saveDirty_ = sessionController_:IsSaveDirty()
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
            local roomId = EnsureSelectedLoungeRoom()
            local filtered = {}
            for _, idol in ipairs(idols) do
                if idol.roomId == roomId then
                    table.insert(filtered, idol)
                end
            end
            practiceRoomSimulation_:SyncMembers(filtered, nil)
        elseif activeRoom_ == "studio" then
            -- 制作室按子页签区分：录音棚 record / 摄影棚 mv（旧档无 studioZone 默认录音棚）
            local zone = Shared.ui.studioSubTab or "record"
            local filtered = {}
            for _, idol in ipairs(idols) do
                if idol.roomId == "studio" and (idol.studioZone or "record") == zone then
                    table.insert(filtered, idol)
                end
            end
            practiceRoomSimulation_:SyncMembers(filtered, nil)
        else
            practiceRoomSimulation_:SyncMembers({}, nil)
        end
    end
    if not DecorMode.IsActive() then
        practiceRoomSimulation_:Tick(delta)
        officeManagerSimulation_:Tick(delta)
    end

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
    if IsModalOpen() then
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
    if sessionReplaced_ then return end
    if eventData:GetInt("Button") ~= MOUSEB_LEFT then return end
    if DecorMode.IsActive() then
        if IsModalOpen() then return end
        local lx, ly = GetLogicalPointer(eventData:GetInt("X"), eventData:GetInt("Y"))
        local w, h = GetLogicalScreenSize()
        DecorMode.BeginDrag(lx, ly, w, h)
        return
    end
    if roomInteraction_ then roomInteraction_:BeginDrag(eventData:GetInt("X"), eventData:GetInt("Y")) end
end

---@param eventType string
---@param eventData MouseMoveEventData
function HandlePracticeMouseMove(eventType, eventData)
    if sessionReplaced_ then return end
    if DecorMode.IsActive() then
        if IsModalOpen() then return end
        local lx, ly = GetLogicalPointer(eventData:GetInt("X"), eventData:GetInt("Y"))
        DecorMode.UpdateDrag(lx, ly)
        return
    end
    if roomInteraction_ then roomInteraction_:UpdateDrag(eventData:GetInt("X"), eventData:GetInt("Y")) end
end

---@param eventType string
---@param eventData MouseButtonUpEventData
function HandlePracticeMouseUp(eventType, eventData)
    if sessionReplaced_ then return end
    if eventData:GetInt("Button") ~= MOUSEB_LEFT then return end
    if DecorMode.IsActive() then
        if IsModalOpen() then return end
        local lx, ly = GetLogicalPointer(eventData:GetInt("X"), eventData:GetInt("Y"))
        local w, h = GetLogicalScreenSize()
        DecorMode.EndDrag(lx, ly, w, h)
        return
    end
    if roomInteraction_ then roomInteraction_:EndDrag() end
end

---@param eventType string
---@param eventData TouchBeginEventData
function HandlePracticeTouchBegin(eventType, eventData)
    if sessionReplaced_ then return end
    if DecorMode.IsActive() then
        if IsModalOpen() then return end
        local lx, ly = GetLogicalPointer(eventData:GetInt("X"), eventData:GetInt("Y"))
        local w, h = GetLogicalScreenSize()
        DecorMode.BeginDrag(lx, ly, w, h)
        return
    end
    if roomInteraction_ then
        roomInteraction_:BeginTouch(eventData:GetInt("TouchID"), eventData:GetInt("X"), eventData:GetInt("Y"))
    end
end

---@param eventType string
---@param eventData TouchMoveEventData
function HandlePracticeTouchMove(eventType, eventData)
    if sessionReplaced_ then return end
    if DecorMode.IsActive() then
        if IsModalOpen() then return end
        local lx, ly = GetLogicalPointer(eventData:GetInt("X"), eventData:GetInt("Y"))
        DecorMode.UpdateDrag(lx, ly)
        return
    end
    if roomInteraction_ then
        roomInteraction_:MoveTouch(eventData:GetInt("TouchID"), eventData:GetInt("X"), eventData:GetInt("Y"))
    end
end

---@param eventType string
---@param eventData TouchEndEventData
function HandlePracticeTouchEnd(eventType, eventData)
    if sessionReplaced_ then return end
    if DecorMode.IsActive() then
        if IsModalOpen() then return end
        local lx, ly = GetLogicalPointer(eventData:GetInt("X"), eventData:GetInt("Y"))
        local w, h = GetLogicalScreenSize()
        DecorMode.EndDrag(lx, ly, w, h)
        return
    end
    if roomInteraction_ then roomInteraction_:EndTouch(eventData:GetInt("TouchID")) end
end

function HandleNanoVGRender(eventType, eventData)
    if not nvgContext_ or fontId_ == -1 then return end
    local physicalWidth, physicalHeight = graphics:GetWidth(), graphics:GetHeight()
    local dpr = graphics:GetDPR()
    local logicalWidth, logicalHeight = physicalWidth / dpr, physicalHeight / dpr
    nvgBeginFrame(nvgContext_, logicalWidth, logicalHeight, dpr)
    if sessionReplaced_ then
        nvgBeginPath(nvgContext_)
        nvgRect(nvgContext_, 0, 0, logicalWidth, logicalHeight)
        nvgFillColor(nvgContext_, nvgRGBA(0, 0, 0, 255))
        nvgFill(nvgContext_)
        nvgEndFrame(nvgContext_)
        return
    end
    if onboarding_ and onboarding_:IsBlocking() and onboarding_.state == "appearance" then
        characterEditor_:Draw(nvgContext_, fontId_, logicalWidth, logicalHeight, elapsed_, true)
    elseif onboarding_ and onboarding_:IsBlocking() then
        -- 非捏脸步骤使用 UI 组件中的圆形头像预览，不绘制房间背景。
    elseif activePage_ == "character" then
        characterEditor_:Draw(nvgContext_, fontId_, logicalWidth, logicalHeight, elapsed_)
    elseif activePage_ == "rooms" or activePage_ == "lobby" then
        -- 房间页由 NanoVG 绘制场景；其他业务页完全交给 UI 层，避免残留黑色场景层。
        RoomRenderer.ROOM_VIEWPORT = GetRoomViewport()
        local renderRoom = activeRoom_
        if activeRoom_ == "practice" then renderRoom = EnsureSelectedPracticeRoom() end
        if activeRoom_ == "lounge" then renderRoom = EnsureSelectedLoungeRoom() end
        RoomRenderer.Draw(nvgContext_, fontId_, logicalWidth, logicalHeight, simulation_, renderRoom, elapsed_,
            true, practiceRoomSimulation_, officeManagerSimulation_, not DecorMode.IsActive())
        if DecorMode.IsActive() then
            DecorMode.ClampScroll(logicalWidth)
            DecorMode.Draw(nvgContext_, fontId_, logicalWidth, logicalHeight)
        end
    else
        -- NanoVG 帧默认底色为黑色；业务页不绘制房间时显式铺满 UI 背景，避免页面顶部露黑。
        nvgBeginPath(nvgContext_)
        nvgRect(nvgContext_, 0, 0, logicalWidth, logicalHeight)
        nvgFillColor(nvgContext_, nvgRGBA(COLORS.canvas[1], COLORS.canvas[2], COLORS.canvas[3], COLORS.canvas[4]))
        nvgFill(nvgContext_)
    end
    nvgEndFrame(nvgContext_)
end
