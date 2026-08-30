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
local SystemNotification = require("urhox-libs.System.SystemNotification")
local Simulation = require("IdolCompany.Domain.SimulationFacade")
local RoomRenderer = require("IdolCompany.RoomRenderer")
local CharacterEditor = require("IdolCompany.CharacterEditor")
local PracticeRoomSimulation = require("IdolCompany.PracticeRoomSimulation")
local SoundService = require("IdolCompany.Audio.SoundService")
local BgmManager = require("IdolCompany.Audio.BgmManager")

-- ============================================================
-- UI 按钮点击音效：对 UI 库的 Button / Widget 点击方法做全局挂钩。
-- urhox-libs 为引擎只读参考副本，运行时通过 require 拿到真实类再打补丁；
-- 由于 require 有缓存，这里补丁对游戏内所有按钮（含 Modal 内部按钮）生效。
-- 注意：Button 重写了 Widget.OnClick，需分别挂钩；Widget 挂钩覆盖
-- Panel 等自定义 onClick 控件（头像、徽章、资源胶囊等）。
-- ============================================================
local ButtonClass = require("urhox-libs/UI/Widgets/Button")
local WidgetClass = require("urhox-libs/UI/Core/Widget")
local buttonOrigOnClick = ButtonClass.OnClick
local widgetOrigOnClick = WidgetClass.OnClick

function ButtonClass:OnClick(event)
    if not self.props.disabled then
        SoundService.PlayUiClick()
    end
    return buttonOrigOnClick(self, event)
end

function WidgetClass:OnClick(event)
    if self.props and self.props.onClick then
        SoundService.PlayUiClick()
    end
    return widgetOrigOnClick(self, event)
end

-- 滑动防误触：按下→抬起位移超过 tap 阈值时不再触发 click，
-- 修复触摸滚动列表结束抬手时误开卡片的问题。需在 UI.Init 前安装。
require("IdolCompany.UI.PanClickGuard").Install(UI)
local AvatarPortrait = require("IdolCompany.AvatarPortrait")
local CharacterFigure = require("IdolCompany.CharacterFigure")
local Onboarding = require("IdolCompany.Onboarding")
local OnboardingUI = require("IdolCompany.OnboardingUI")
local PlayerProfile = require("IdolCompany.Persistence.PlayerProfile")
local RemoteCompanySessionAdapter = require("IdolCompany.Session.RemoteCompanySessionAdapter")
local M2Pages = require("IdolCompany.UI.M2Pages")
local CharacterPage = require("IdolCompany.UI.CharacterPage")
local Shared = require("IdolCompany.UI.Shared")
local FloatingNotice = require("IdolCompany.UI.FloatingNotice")
local LumenTheme = require("IdolCompany.UI.LumenTheme")
local RoomInteraction = require("IdolCompany.Client.RoomInteraction")
local ClientEventHost = require("IdolCompany.Client.ClientEventHost")
local ClientFrameLoop = require("IdolCompany.Client.ClientFrameLoop")
local ClientApplication = require("IdolCompany.Client.ClientApplication")
local ClientPresentationState = require("IdolCompany.Client.ClientPresentationState")
local ClientDisplayMetrics = require("IdolCompany.Client.ClientDisplayMetrics")
local ClientDisplayClock = require("IdolCompany.Client.ClientDisplayClock")
local ClientSceneRenderer = require("IdolCompany.Client.ClientSceneRenderer")
local RoomCoordinator = require("IdolCompany.Client.RoomCoordinator")
local RoomInputRouter = require("IdolCompany.Client.RoomInputRouter")
local DecorMode = require("IdolCompany.Client.DecorMode")
local DecorService = require("IdolCompany.Domain.DecorService")
local ClientSessionController = require("IdolCompany.Client.ClientSessionController")
local ModalController = require("IdolCompany.Client.ModalController")

-- 主界面常量与配置（拆分自本文件，见 IdolCompany/UI/MainConstants.lua）
local MainConstants = require("IdolCompany.UI.MainConstants")
local TOPBAR_HEIGHT = MainConstants.TOPBAR_HEIGHT
local ROOM_TAB_HEIGHT = MainConstants.ROOM_TAB_HEIGHT
local ROOM_TAB_GAP = MainConstants.ROOM_TAB_GAP
local ROOM_TAB_TOP = MainConstants.ROOM_TAB_TOP
local PRACTICE_SUBTAB_HEIGHT = MainConstants.PRACTICE_SUBTAB_HEIGHT
local PRACTICE_SUBTAB_GAP = MainConstants.PRACTICE_SUBTAB_GAP
local ROOM_VIEWPORT = MainConstants.ROOM_VIEWPORT
local FLOOR_RATIO = MainConstants.FLOOR_RATIO
local ROOM_CARD_TOP_RATIO = MainConstants.ROOM_CARD_TOP_RATIO
local TASK_LIFT_PX = MainConstants.TASK_LIFT_PX
local ROOM_NAMES = MainConstants.ROOM_NAMES
local STUDIO_SUBTABS = MainConstants.STUDIO_SUBTABS
local ROOM_ORDER = MainConstants.ROOM_ORDER
local PAGE_NAMES = MainConstants.PAGE_NAMES
local RESOURCE_DESCRIPTIONS = MainConstants.RESOURCE_DESCRIPTIONS
local COMPANY_RATING_COLORS = MainConstants.COMPANY_RATING_COLORS
local COMPANY_RATING_SHORT = MainConstants.COMPANY_RATING_SHORT
local Time = require("IdolCompany.Core.Time")

-- 叶子组件（拆分自本文件，见 IdolCompany/UI/MainWidgets.lua）
local EnableDragScroll, Card, SectionLabel, ResourceCapsule, CompanyLevelBadge, CompanyRatingBadge, RoomTabButton, PracticeRoomStatus, PracticeSubTab, ExpandPracticeTab, BuildPracticeSubTabs, LoungeRoomStatus, LoungeSubTab, LoungeRoomCap, ExpandLoungeTab, BuildLoungeSubTabs, StudioSubTabStatus, StudioSubTabButton, BuildStudioSubTabs

local themeDefinition_ = LumenTheme.Create(UI)
local COLORS = themeDefinition_.colors
local BUTTON_SHADOW = themeDefinition_.buttonShadow
local PANEL_SHADOW = themeDefinition_.panelShadow
local MODAL_SHADOW = themeDefinition_.modalShadow
local ROOM_MODAL_HEIGHT_RATIO = 0.70
local LUMEN_THEME = themeDefinition_.theme

---@type NVGContextWrapper
local nvgContext_ = nil
local clientEventHost_ = nil
local clientFrameLoop_ = nil
local clientApplication_ = nil
local fontId_ = -1
local simulation_ = Simulation.New()
local sessionController_ = nil
local modalController_ = nil
local characterEditor_ = CharacterEditor.New()
---@type table|nil
local playerProfile_ = nil
---@type table|nil
local onboarding_ = nil
-- 前向声明：弹窗函数定义在文件末尾，供顶部 BuildUI 的 onClick 引用
local OpenProfilePopup = nil

-- 主界面弹窗（拆分自本文件，见 IdolCompany/UI/MainModals.lua）
local OpenResourceModal, OpenDecorBonusModal, OpenDecorGiftModal, BuildSessionReplacedUI, OpenSettingsPopup, OpenClearSaveConfirm
local ClosePrototypeModal = nil
local IsModalOpen = nil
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
-- 偶像（及办公室经纪人）被拎起后落地的瞬间播放卡通回弹音效
practiceRoomSimulation_.onLandingSound = function()
    SoundService.PlayIdolBounce()
end
officeManagerSimulation_.onLandingSound = function()
    SoundService.PlayIdolBounce()
end
local activePage_ = "rooms"
local activeRoom_ = "office"
local presentationState_ = ClientPresentationState.New()
local displayMetrics_ = nil
local displayClock_ = nil
local sceneRenderer_ = nil
local activeModalKey_ = nil
local activeModal_ = nil
local editedIdolId_ = nil
local elapsed_ = 0
local perfLogAccumulator_ = 0
local uiRoot_ = nil
local sessionReplaced_ = false
local sessionReplacedMessage_ = nil
local refreshAccumulator_ = 0
-- 服务端时间基准和屏幕度量由客户端基础层统一管理。
local floatingNotice_ = FloatingNotice.New()
-- 单行顶栏：头像跨两行 + 公司名/时间 + 经纪人与资源胶囊同行
-- 页签必须完全落在资源栏下方，避免和资金/粉丝胶囊重叠。
-- 练习室选中后会出现第二排子页签（练习室 / +扩建）。
-- 地面左右拉通，角色走在地面顶边上。
-- 底部操作卡顶部比例（无进行中任务时）
-- 有进行中任务（练习/上课/录音/MV/休息）时，操作卡与房间场景上抬的像素量。
-- 上抬后操作卡高度增大，进度条显示在上方，下方按钮不再被挤压。
-- 当前上抬量（BuildUI 时按任务状态计算，渲染/拖拽复用）
local taskLiftPx_ = 0
local presentationState_ = ClientPresentationState.New()
local roomCoordinator_ = nil
local roomInputRouter_ = nil
local roomInteraction_ = nil


-- 制作室子页签：录音棚（录音）/ 摄影棚（拍摄 MV）



-- 原型模态：配置表驱动（标题/副标题/body/footer）
local prototypeModalConfig_ = nil


local function GetLogicalPointer(x, y)
    return displayMetrics_:ToLogical(x, y)
end

local function GetLogicalScreenSize()
    return displayMetrics_:GetLogicalScreenSize()
end

--- 当前房间视口：无任务时默认，有进行中任务时整体上抬（与底部操作卡同步）
local function GetRoomViewport()
    return displayMetrics_:GetRoomViewport()
end

local function GetDisplayNow()
    -- displayClock_ 在 Start 内创建；兜底 sim 时钟防初始化前调用
    if displayClock_ then return displayClock_:GetNow() end
    return simulation_ and simulation_.state and simulation_.state.now or 0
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

local _refresh -- 页面签名/就地刷新工厂（见 IdolCompany/UI/MainRefresh.lua）
local RefreshModalLiveTexts
local ShouldRebuildForCurrentPage
local function GetCompanySession()
    return sessionController_ and sessionController_:GetSession() or nil
end

local function SaveGameProgress(manual)
    return sessionController_ and sessionController_:Save(manual) or false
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

--- 待领取的装修礼包数量（本地/服务器权威状态）
local function GetDecorGiftPacks()
    local state = simulation_.state
    if not state then return 0 end
    return math.max(0, math.floor(tonumber(state.decorGiftPacks) or 0))
end

--- 点击办公室经纪人领取装修礼包：命令下发后弹窗展示获得的家具/资金
local function ClaimDecorGiftFromManager()
    if GetDecorGiftPacks() <= 0 then return end
    if IsModalOpen() then return end
    RunCommand("ClaimDecorGift", {}, function(ok, message, result)
        if ok then
            -- 远程模式回调携带响应包装（含 .result），本地模式直接返回结果表
            local reward = result
            if type(reward) == "table" and type(reward.result) == "table" then
                reward = reward.result
            end
            if OpenDecorGiftModal then
                OpenDecorGiftModal(reward)
            end
        else
            SetNotice(message or "领取失败")
        end
    end)
end

function IsModalOpen()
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




--- 判断两份（已 NormalizeAppearance）外形的关键字段是否完全一致。
--- 服务器快照同步频繁（autosave/命令回执），内容相同就不必整表替换，
--- 避免外部在渲染帧间换表引起潜在的画面抖动或日志噪音。
local function SameManagerAppearance(current, nextAppearance)
    if type(current) ~= "table" or type(nextAppearance) ~= "table" then return false end
    for _, key in ipairs({
        "gender", "skin", "bangs", "backHair", "eyes", "top", "bottom", "outfit",
        "hat", "accessory", "hairColor", "eyeColor", "topColor", "bottomColor",
        "outfitColor", "hatColor", "accessoryColor",
    }) do
        local a, b = current[key], nextAppearance[key]
        if type(b) == "table" then
            if type(a) ~= "table"
                or a[1] ~= b[1] or a[2] ~= b[2] or a[3] ~= b[3]
                or (a[4] or 255) ~= (b[4] or 255) then
                return false
            end
        elseif a ~= b then
            return false
        end
    end
    return true
end

local function SyncOfficeManager(profile)
    local actor = officeManagerSimulation_:GetActors()[1]
    if not actor then return end

    local manager = profile and profile.manager or nil
    local appearance = manager and manager.appearance or characterEditor_:GetAvatar()
    local managerName = manager and manager.name or appearance.name or "经纪人"

    local normalized = CharacterEditor.NormalizeAppearance(appearance)
    normalized.name = managerName

    local nameChanged = actor.name ~= managerName
    if not SameManagerAppearance(actor.appearance, normalized) then
        print("[OFFICE] 经纪人形象已应用：" .. managerName)
    end
    actor.name = managerName
    actor.role = "manager"
    actor.appearance = normalized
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
    presentationState_.activePage = page
    print("[NAV] 切换页面：" .. tostring(page))
    BuildUI()
end

local function GetPracticeRooms()
    return roomCoordinator_:GetPracticeRooms()
end

local function GetLoungeRooms()
    return roomCoordinator_:GetLoungeRooms()
end

local function EnsureSelectedPracticeRoom()
    return roomCoordinator_:EnsureSelectedPracticeRoom()
end

local function EnsureSelectedLoungeRoom()
    return roomCoordinator_:EnsureSelectedLoungeRoom()
end

local function SelectPracticeRoom(roomId)
    if roomInteraction_ then roomInteraction_:EndDrag() end
    roomCoordinator_:SelectPracticeRoom(roomId)
    print("[ROOM] 选中练习室：" .. tostring(Shared.ui.selectedPracticeRoomId))
    BuildUI()
end

local function SelectLoungeRoom(roomId)
    if roomInteraction_ then roomInteraction_:EndDrag() end
    roomCoordinator_:SelectLoungeRoom(roomId)
    print("[ROOM] 选中休息室：" .. tostring(Shared.ui.selectedLoungeRoomId))
    BuildUI()
end

local function SelectStudioSubTab(subTab)
    if roomInteraction_ then roomInteraction_:EndDrag() end
    roomCoordinator_:SelectStudioSubTab(subTab)
    print("[ROOM] 制作室子页签：" .. tostring(Shared.ui.studioSubTab))
    BuildUI()
end

local function SelectRoom(room)
    if roomInteraction_ then roomInteraction_:Cancel() end
    activeRoom_ = room
    presentationState_.activeRoom = room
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







local function GetM2Context()
    return {
        UI = UI,
        COLORS = COLORS,
        PANEL_SHADOW = PANEL_SHADOW,
        simulation = simulation_,
        playerProfile = playerProfile_,
        characterEditor = characterEditor_,
        AvatarPortrait = AvatarPortrait,
        CharacterFigure = CharacterFigure,
        Card = Card,
        SectionLabel = SectionLabel,
        -- 显示时钟（快照基准 + 真实流逝外推）：M2 页面的倒计时/开放日判定
        -- 与服务端报名判定同相位；MainRefresh/工厂模块各自装配，这里供页面用
        GetDisplayNow = GetDisplayNow,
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


-- 资源说明弹窗：点击顶栏资源胶囊打开；星光弹窗内含兑换操作。


-- 公司等级/评级徽章（顶栏），点击打开公司经营面板













-- 制作室子页签状态文案：录音中 / MV 拍摄中 / 空闲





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
    local reportCount = (badges.endingSoon or 0) + (badges.demoReady or 0)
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
        -- 顶栏：头像 | 公司名+时间 / 经纪人+资源胶囊（所有页面一致显示）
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
        -- 福利入口：房间页左上角（与右上角报告对称），有可领取奖励时角标计数
        local welfareClaimable = 0
        if simulation_.GetWelfareInfo then
            local welfareInfo = simulation_:GetWelfareInfo()
            welfareClaimable = (welfareInfo and welfareInfo.claimable) or 0
        end
        local welfareLabel = welfareClaimable > 0 and ("福利 " .. tostring(welfareClaimable)) or "福利"
        table.insert(children, UI.Panel {
            position = "absolute", top = headerBottom + 8, left = 16,
            pointerEvents = "auto",
            children = {
                UI.Button {
                    id = "hud_welfare",
                    text = welfareLabel,
                    variant = "secondary",
                    width = welfareClaimable > 0 and 84 or 68, height = 46, fontSize = 12,
                    borderRadius = 12, borderWidth = 1,
                    borderColor = COLORS.lemon,
                    backgroundColor = COLORS.lemon,
                    textColor = COLORS.lemonText,
                    boxShadow = { { x = 0, y = 3, blur = 8, color = { 117, 81, 29, 55 } } },
                    onClick = function() M2Pages.OpenWelfareModal(GetM2Context()) end,
                },
            },
        })
        -- 奖励入口：福利按钮下方；有待领取奖励邮件（登录/周评级/打歌上榜）时才显示，
        -- 按钮右上角红点提醒（APP 常见样式）。无待领取时整个入口不渲染，
        -- 显隐随房间页签名重建（GetRoomsPageSignature 含 rm: 待领取数）
        local rewardClaimable = simulation_.GetRewardMailPending
            and (simulation_:GetRewardMailPending().count or 0) or 0
        if rewardClaimable > 0 then
            table.insert(children, UI.Panel {
                -- 纵向位置 = 福利按钮（top=headerBottom+8，高46）底部 + 10 间距
                position = "absolute", top = headerBottom + 8 + 46 + 10, left = 16,
                pointerEvents = "auto",
                children = {
                    UI.Panel {
                        position = "relative",
                        children = {
                            UI.Button {
                                id = "hud_reward_mail",
                                text = "奖励",
                                variant = "secondary",
                                width = 68, height = 46, fontSize = 12,
                                borderRadius = 12, borderWidth = 1,
                                borderColor = COLORS.primary,
                                backgroundColor = COLORS.primary,
                                textColor = COLORS.white,
                                boxShadow = { { x = 0, y = 3, blur = 8, color = { 230, 70, 105, 60 } } },
                                onClick = function() M2Pages.OpenRewardMailModal(GetM2Context()) end,
                            },
                            UI.Badge {
                                content = rewardClaimable,
                                size = "md",
                                position = "absolute",
                                right = -8, top = -8,
                                borderWidth = 2,
                                borderColor = COLORS.white,
                                variantBgColor = { error = { 250, 62, 62, 255 } },
                            },
                        },
                    },
                },
            })
        end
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
        local characterCtx = GetM2Context()
        if characterCtx.editedIdol then
            -- 编辑成员外形：与捏脸界面排版一致（预览占上部，底部卡片承载部位/款式/颜色选择）
            table.insert(children, CharacterPage.BuildAppearanceEdit(characterCtx))
        else
            table.insert(children, UI.Panel {
                position = "absolute", left = 12, right = 12, top = "50%", height = "40%",
                padding = 12, gap = 6,
                backgroundColor = COLORS.surface, borderRadius = 20,
                boxShadow = PANEL_SHADOW, overflow = "hidden", pointerEvents = "auto",
                children = {
                    UI.ScrollView { flexGrow = 1, scrollY = true, gap = 6, children = CharacterPage.Build(characterCtx) },
                },
            })
        end
    else
        -- 业务页面由 UI 内容区负责绘制；这里用透明层承接底部结构，不让 NanoVG 房间场景覆盖上方页面。
        -- 所有页面统一从顶栏下方开始布局。
        local contentTop = TOPBAR_HEIGHT
        table.insert(children, UI.Panel {
            position = "absolute", left = 0, right = 0, top = contentTop, bottom = 60,
            backgroundColor = COLORS.canvas,
            pointerEvents = "none",
            children = {},
        })
        if activePage_ == "rank" then
            -- 活动页：页签切换栏固定在内容区顶部，下方卡片列表独立滚动。
            -- SegmentedTabs 实际高度约 46（36 + 上下 padding 4 + 边框 2），预留 62 让出间距。
            -- 容器必须显式高度：absolute 节点若布局高度异常，命中测试会连同整棵子树被跳过，
            -- 表现为「页签看得见但点击无响应」。
            table.insert(children, UI.Panel {
                position = "absolute", left = 12, right = 12, top = TOPBAR_HEIGHT + 8,
                height = 46,
                pointerEvents = "auto",
                children = { M2Pages.RankSegmentTabs(GetM2Context()) },
            })
            table.insert(children, UI.Panel {
                position = "absolute", left = 12, right = 12, top = TOPBAR_HEIGHT + 62, bottom = 60,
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
        else
            table.insert(children, UI.Panel {
                position = "absolute", left = 12, right = 12, top = contentTop + 8, bottom = 60,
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
        _refresh.SetPageSignature("recruit", GetRecruitListSignature())
    elseif activePage_ == "groups" then
        _refresh.SetPageSignature("groups", GetGroupsPageSignature())
    elseif activePage_ == "rooms" or activePage_ == "lobby" then
        _refresh.SetPageSignature("rooms", GetRoomsPageSignature())
    elseif activePage_ == "rank" then
        _refresh.SetPageSignature("rank", GetRankPageSignature())
    elseif activePage_ == "produce" or activePage_ == "production" or activePage_ == "inventory" then
        _refresh.SetPageSignature("produce", GetProducePageSignature())
    elseif activePage_ == "report" then
        _refresh.SetPageSignature("report", GetReportPageSignature())
    elseif activePage_ == "weibo" then
        _refresh.SetPageSignature("weibo", GetWeiboPageSignature())
    end
    _refresh.SetPageSignature("hud", GetHudSignature())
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

--- 进入"异地登录锁定"全黑屏（应用层顶号协议与平台踢出通知共用入口）。
local function EnterSessionReplacedLock(message)
    print("[NETWORK] 客户端进入异地登录锁定：" .. tostring(message))
    if sessionReplaced_ then return end
    sessionReplaced_ = true
    sessionReplacedMessage_ = message
    if modalController_ then modalController_:Close() end
    SyncModalState()
    if roomInteraction_ then roomInteraction_:Cancel() end
    if DecorMode.IsActive() then DecorMode.Exit() end
    BuildRootUI()
end

--- 平台联机通知接管：顶号/移出 → 全黑锁定屏；断线检查/重连 → 顶栏浮动提示；普通弹窗交引擎默认。
local function HandleSystemNotification(info)
    local view = SystemNotification.Resolve(info)
    if view.kind == "kicked" then
        local message
        if view.id == SystemNotification.Id.DuplicateLogin then
            message = "该账号已在其他设备登录，当前会话已退出。"
        elseif view.reason and view.reason ~= "" then
            message = (view.message or "当前会话已退出。") .. "（原因：" .. view.reason .. "）"
        else
            message = view.message or "当前会话已退出。"
        end
        EnterSessionReplacedLock(message)
        -- 网络层同步进入 replaced 终态：停止应用层重试/心跳循环，
        -- 避免与引擎层自动重连互相竞争底层连接（黑屏后 wasm socket.onclose 崩溃的诱因）。
        local companySession = GetCompanySession()
        if companySession and companySession.MarkReplacedByPlatform then
            companySession:MarkReplacedByPlatform(message)
        end
        return true
    end
    if view.kind == "error" then
        SetNotice(view.message or view.title or "连接异常", "warning")
        return true
    end
    return false
end












-- 制作室任务进度（录音/MV）：房间页就地刷新倒计时与进度条

-- 练习室/教学室训练 + 休息室休息的进度就地刷新（倒计时 + 进度条）

-- 专辑详情弹窗内曲目双标签的实时刷新（录音/MV 倒计时与完成态）




local function SetupCompanySession(profile)
    if not sessionController_ then
        sessionController_ = ClientSessionController.New({
            GetSimulation = function() return simulation_ end,
            CreateRemoteSession = function() return RemoteCompanySessionAdapter.New() end,
            SetNotice = SetNotice,
            ClearNotice = function()
                floatingNotice_:Clear()
            end,
            ShowSessionReplaced = function(message)
                EnterSessionReplacedLock(message)
            end,
            SetServerTimeBase = function(serverTime, stateNow)
                displayClock_:SetServerTimeBase(serverTime, stateNow)
            end,
            --- 更新玩家档案；返回外观是否与替换前不同（供快照回调决定是否重建顶栏头像）
            SetPlayerProfile = function(profileData)
                local currentManager = playerProfile_ and playerProfile_.manager or nil
                local nextManager = profileData and profileData.manager or nil
                local appearanceChanged = not SameManagerAppearance(
                    currentManager and currentManager.appearance or nil,
                    nextManager and nextManager.appearance or nil)
                if playerProfile_ ~= profileData then playerProfile_ = profileData end
                return appearanceChanged
            end,
            SyncOfficeManager = SyncOfficeManager,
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
    displayClock_:Reset()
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
            BuildRootUI()
        end,
    })
    onboarding_:Initialize()
    playerProfile_ = nil
    BuildRootUI()
    print("[LUMEN] 存档已清除，已返回创建流程。")
end

-- 二次确认：是否清除存档

-- 设置弹窗：音乐 / 音效音量 + 清除存档入口（右上角 × 关闭）

-- 头像主弹窗：公司名 / 玩家名 / 形象 / 说明 / 设置入口
-- 注意：此处赋值给文件顶部已声明的同一 upvalue（非 local function），避免作用域遮蔽导致 onClick 捕获到 nil

local function InitializeClientApplication()
    SampleStart()
    -- 尽早接管平台联机通知（顶号/断线检查等），避免引擎默认弹窗盖住项目黑屏锁定效果。
    SystemNotification.RegisterHandler(HandleSystemNotification)
    graphics.windowTitle = "LUMEN 娱乐 · 在线经营"
    SampleInitMouseMode(MM_FREE)
    nvgContext_ = nvgCreate(1)
    if not nvgContext_ then print("ERROR: 无法创建 NanoVG 上下文") return end
    fontId_ = nvgCreateFont(nvgContext_, "lumen", "Fonts/AlimamaFangYuanTi-Regular.ttf")
    if fontId_ == -1 then print("ERROR: 无法加载 Fonts/AlimamaFangYuanTi-Regular.ttf") return end

    displayMetrics_ = ClientDisplayMetrics.New({
        GetGraphics = function() return graphics end,
        GetBaseRoomViewport = function() return ROOM_VIEWPORT end,
        GetTaskLiftPx = function() return taskLiftPx_ end,
    })
    displayClock_ = ClientDisplayClock.New({
        GetSimulation = function() return simulation_ end,
        OfflineCap = Time.OFFLINE_CAP,
    })
    sceneRenderer_ = ClientSceneRenderer.New({
        IsSessionReplaced = function() return sessionReplaced_ end,
        GetOnboarding = function() return onboarding_ end,
        GetCharacterEditor = function() return characterEditor_ end,
        GetActivePage = function() return activePage_ end,
        GetIsIdolAppearanceEdit = function() return editedIdolId_ ~= nil end,
        GetRoomRenderer = function() return RoomRenderer end,
        GetRoomViewport = GetRoomViewport,
        GetActiveRoom = function() return activeRoom_ end,
        EnsureSelectedPracticeRoom = EnsureSelectedPracticeRoom,
        EnsureSelectedLoungeRoom = EnsureSelectedLoungeRoom,
        GetSimulation = function() return simulation_ end,
        GetPracticeSimulation = function() return practiceRoomSimulation_ end,
        GetOfficeSimulation = function() return officeManagerSimulation_ end,
        IsDecorActive = function() return DecorMode.IsActive() end,
        GetDecorMode = function() return DecorMode end,
        GetColors = function() return COLORS end,
    })
    roomCoordinator_ = RoomCoordinator.New({
        GetSimulation = function() return simulation_ end,
    })
    roomInputRouter_ = RoomInputRouter.New({
        IsSessionReplaced = function() return sessionReplaced_ end,
        IsModalOpen = IsModalOpen,
        IsPointerOverUI = function() return UI.IsPointerOverUI() end,
        ToLogical = GetLogicalPointer,
        GetLogicalScreenSize = GetLogicalScreenSize,
        DecorMode = DecorMode,
        RoomInteraction = function() return roomInteraction_ end,
    })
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
        -- 装修礼包：办公室经纪人有待领取礼包时，轻点经纪人触发领取
        IsGiftAvailable = function()
            return GetDecorGiftPacks() > 0
        end,
        OnOfficeManagerTap = function()
            ClaimDecorGiftFromManager()
        end,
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
        presentationState_:ResetNavigation("rooms", "practice")
    end
    playerProfile_ = onboarding_ and onboarding_:GetProfile() or nil
    -- 创建经纪人/公司期间不初始化经营会话，避免中途离开时落盘。
    if not (onboarding_ and onboarding_:IsBlocking()) then
        SetupCompanySession(playerProfile_)
        LoadGameProgress()
        SyncOfficeManager(playerProfile_)
    end
    clientFrameLoop_ = ClientFrameLoop.New(HandleUpdateInner)
    clientFrameLoop_:Start()
    clientEventHost_ = ClientEventHost.New({
        onNanoVGRender = HandleNanoVGRender,
        onBeginFrame = function(eventType, eventData)
            clientFrameLoop_:HandleFrame(eventType, eventData)
        end,
        onMouseButtonDown = HandlePracticeMouseDown,
        onMouseMove = HandlePracticeMouseMove,
        onMouseButtonUp = HandlePracticeMouseUp,
        onTouchBegin = HandlePracticeTouchBegin,
        onTouchMove = HandlePracticeTouchMove,
        onTouchEnd = HandlePracticeTouchEnd,
    })
    clientEventHost_:Start(nvgContext_)
    -- 预加载并初始化音效服务（UI 点击 / 偶像回弹）
    SoundService.Init()
    -- 初始化背景音乐：进入游戏后按随机顺序循环播放（切换场景不切歌）
    BgmManager.Init()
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

local function ShutdownClientApplication()
    if sessionController_ then
        sessionController_:Stop()
    end
    SystemNotification.UnregisterHandler()
    UI.Shutdown()
    if clientEventHost_ then clientEventHost_:Stop() end
    clientEventHost_ = nil
    if clientFrameLoop_ then clientFrameLoop_:Stop() end
    clientFrameLoop_ = nil
    if nvgContext_ then nvgDelete(nvgContext_) nvgContext_ = nil end
    BgmManager.Stop()
end

clientApplication_ = ClientApplication.New({
    initialize = InitializeClientApplication,
    shutdown = ShutdownClientApplication,
})

function Start()
    clientApplication_:Start()
end

function Stop()
    clientApplication_:Stop()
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
    -- 公司全部艺人名单同步给房间/办公室模拟，供台词 {member} 占位符引用其他成员
    local companyNames = {}
    if stressActorCount_ <= 3 then
        for _, idol in ipairs(simulation_:GetIdols() or {}) do
            table.insert(companyNames, tostring(idol.name))
        end
    end
    practiceRoomSimulation_:SetCompanyMemberNames(companyNames)
    officeManagerSimulation_:SetCompanyMemberNames(companyNames)
    if not DecorMode.IsActive() then
        -- 装修礼包数量同步给办公室经纪人（气泡展示礼物图标+数量角标）
        local managerActor = officeManagerSimulation_:GetActors()[1]
        if managerActor then
            local giftPacks = GetDecorGiftPacks()
            managerActor.giftCount = giftPacks
            officeManagerSimulation_.giftBubble = giftPacks > 0
        end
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

---@param eventType any
---@param eventData VariantMap
function HandlePracticeMouseDown(eventType, eventData)
    if roomInputRouter_ then roomInputRouter_:OnMouseDown(eventData) end
end

---@param eventType any
---@param eventData VariantMap
function HandlePracticeMouseMove(eventType, eventData)
    if roomInputRouter_ then roomInputRouter_:OnMouseMove(eventData) end
end

---@param eventType any
---@param eventData VariantMap
function HandlePracticeMouseUp(eventType, eventData)
    if roomInputRouter_ then roomInputRouter_:OnMouseUp(eventData) end
end

---@param eventType any
---@param eventData VariantMap
function HandlePracticeTouchBegin(eventType, eventData)
    if roomInputRouter_ then roomInputRouter_:OnTouchBegin(eventData) end
end

---@param eventType any
---@param eventData VariantMap
function HandlePracticeTouchMove(eventType, eventData)
    if roomInputRouter_ then roomInputRouter_:OnTouchMove(eventData) end
end

---@param eventType any
---@param eventData VariantMap
function HandlePracticeTouchEnd(eventType, eventData)
    if roomInputRouter_ then roomInputRouter_:OnTouchEnd(eventData) end
end

function HandleNanoVGRender(eventType, eventData)
    if not nvgContext_ or fontId_ == -1 then return end
    local physicalWidth, physicalHeight = graphics:GetWidth(), graphics:GetHeight()
    local dpr = graphics:GetDPR()
    local logicalWidth, logicalHeight = physicalWidth / dpr, physicalHeight / dpr
    nvgBeginFrame(nvgContext_, logicalWidth, logicalHeight, dpr)
    sceneRenderer_:Draw(nvgContext_, fontId_, logicalWidth, logicalHeight, elapsed_)
    nvgEndFrame(nvgContext_)
end

-- ============================================================
-- UI 工厂装配：绑定拆分自本文件的叶子组件/弹窗/刷新模块。
-- 顺序依赖：1. widgets（提供 EnableDragScroll 等）→
--           2. modals（依赖 EnableDragScroll）→
--           3. refresh（依赖 BuildUI 等前向声明）
-- ============================================================
local function InstallUIFactories()
    -- 1) 叶子组件（拆分自本文件，见 IdolCompany/UI/MainWidgets.lua）
    local Widgets = require("IdolCompany.UI.MainWidgets")
    local _w = Widgets.Create({
        UI = UI, COLORS = COLORS, PANEL_SHADOW = PANEL_SHADOW,
        GetSimulation = function() return simulation_ end,
        RunCommand = RunCommand,
        SelectPracticeRoom = SelectPracticeRoom,
        SelectLoungeRoom = SelectLoungeRoom,
        SelectStudioSubTab = SelectStudioSubTab,
        EnsureSelectedPracticeRoom = EnsureSelectedPracticeRoom,
        EnsureSelectedLoungeRoom = EnsureSelectedLoungeRoom,
        GetPracticeRooms = GetPracticeRooms,
        GetLoungeRooms = GetLoungeRooms,
    })
    EnableDragScroll = _w.EnableDragScroll
    Card = _w.Card
    SectionLabel = _w.SectionLabel
    ResourceCapsule = _w.ResourceCapsule
    CompanyLevelBadge = _w.CompanyLevelBadge
    CompanyRatingBadge = _w.CompanyRatingBadge
    RoomTabButton = _w.RoomTabButton
    PracticeRoomStatus = _w.PracticeRoomStatus
    PracticeSubTab = _w.PracticeSubTab
    ExpandPracticeTab = _w.ExpandPracticeTab
    BuildPracticeSubTabs = _w.BuildPracticeSubTabs
    LoungeRoomStatus = _w.LoungeRoomStatus
    LoungeSubTab = _w.LoungeSubTab
    LoungeRoomCap = _w.LoungeRoomCap
    ExpandLoungeTab = _w.ExpandLoungeTab
    BuildLoungeSubTabs = _w.BuildLoungeSubTabs
    StudioSubTabStatus = _w.StudioSubTabStatus
    StudioSubTabButton = _w.StudioSubTabButton
    BuildStudioSubTabs = _w.BuildStudioSubTabs

    -- 2) 弹窗（拆分自本文件，见 IdolCompany/UI/MainModals.lua）
    --    依赖 EnableDragScroll（步骤 1 绑定）
    local Modals = require("IdolCompany.UI.MainModals")
    local _m = Modals.Create({
        UI = UI, COLORS = COLORS, PANEL_SHADOW = PANEL_SHADOW,
        GetSimulation = function() return simulation_ end,
        GetPlayerProfile = function() return playerProfile_ end,
        GetSessionReplacedMessage = function() return sessionReplacedMessage_ end,
        OpenModal = OpenPrototypeModal,
        CloseModal = ClosePrototypeModal,
        RefreshModal = RefreshPrototypeModal,
        RunCommand = RunCommand,
        EnableDragScroll = EnableDragScroll,
        FormatNumber = FormatNumber,
        RestartWithClearedSave = RestartWithClearedSave,
        SaveGameProgress = SaveGameProgress,
    })
    OpenResourceModal = _m.OpenResourceModal
    OpenDecorBonusModal = _m.OpenDecorBonusModal
    OpenDecorGiftModal = _m.OpenDecorGiftModal
    BuildSessionReplacedUI = _m.BuildSessionReplacedUI
    OpenSettingsPopup = _m.OpenSettingsPopup
    OpenClearSaveConfirm = _m.OpenClearSaveConfirm
    OpenProfilePopup = _m.OpenProfilePopup

    -- 3) 刷新/签名（拆分自本文件，见 IdolCompany/UI/MainRefresh.lua）
    --    依赖 BuildUI 等前向声明
    local Refresh = require("IdolCompany.UI.MainRefresh")
    _refresh = Refresh.Create({
        COLORS = COLORS,
        GetSimulation = function() return simulation_ end,
        GetUIRoot = function() return uiRoot_ end,
        GetActiveModal = function() return activeModal_ end,
        GetActiveModalKey = function() return activeModalKey_ end,
        GetActivePage = function() return activePage_ end,
        GetActiveRoom = function() return activeRoom_ end,
        GetPracticeRooms = GetPracticeRooms,
        GetLoungeRooms = GetLoungeRooms,
        EnsureSelectedLoungeRoom = EnsureSelectedLoungeRoom,
        GetPageSig = function(name)
            return presentationState_:GetPageSignature(name)
        end,
        SetPageSig = function(name, value)
            presentationState_:SetPageSignature(name, value)
        end,
        GetDisplayNow = GetDisplayNow,
        FormatNumber = FormatNumber,
        IsModalOpen = IsModalOpen,
        Rebuild = BuildUI,
        RefreshModal = RefreshPrototypeModal,
    })
    GetRecruitListSignature = _refresh.GetRecruitListSignature
    GetGroupsPageSignature = _refresh.GetGroupsPageSignature
    GetHudSignature = _refresh.GetHudSignature
    GetRoomsPageSignature = _refresh.GetRoomsPageSignature
    GetRankPageSignature = _refresh.GetRankPageSignature
    GetProducePageSignature = _refresh.GetProducePageSignature
    GetReportPageSignature = _refresh.GetReportPageSignature
    GetWeiboPageSignature = _refresh.GetWeiboPageSignature
    RefreshLiveTexts = _refresh.RefreshLiveTexts
    RefreshModalLiveTexts = _refresh.RefreshModalLiveTexts
    ShouldRebuildForCurrentPage = _refresh.ShouldRebuildForCurrentPage
end

InstallUIFactories()
