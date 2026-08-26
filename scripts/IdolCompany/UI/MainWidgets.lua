-- 主界面叶子组件（拆分自 main.lua，工厂注入共享依赖）
local MainConstants = require("IdolCompany.UI.MainConstants")
local Shared = require("IdolCompany.UI.Shared")

local MainWidgets = {}

--- 创建组件工厂。ctx: UI/COLORS/PANEL_SHADOW/GetSimulation/RunCommand/Select*/Ensure*/Get*Rooms
function MainWidgets.Create(ctx)
    local UI = ctx.UI
    local COLORS = ctx.COLORS
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local ROOM_TAB_HEIGHT = MainConstants.ROOM_TAB_HEIGHT
    local ROOM_TAB_TOP = MainConstants.ROOM_TAB_TOP
    local PRACTICE_SUBTAB_HEIGHT = MainConstants.PRACTICE_SUBTAB_HEIGHT
    local PRACTICE_SUBTAB_GAP = MainConstants.PRACTICE_SUBTAB_GAP
    local COMPANY_RATING_COLORS = MainConstants.COMPANY_RATING_COLORS
    local COMPANY_RATING_SHORT = MainConstants.COMPANY_RATING_SHORT
    local STUDIO_SUBTABS = MainConstants.STUDIO_SUBTABS
    local RunCommand = ctx.RunCommand
    local SelectPracticeRoom = ctx.SelectPracticeRoom
    local SelectLoungeRoom = ctx.SelectLoungeRoom
    local SelectStudioSubTab = ctx.SelectStudioSubTab
    local EnsureSelectedPracticeRoom = ctx.EnsureSelectedPracticeRoom
    local EnsureSelectedLoungeRoom = ctx.EnsureSelectedLoungeRoom
    local GetPracticeRooms = ctx.GetPracticeRooms
    local GetLoungeRooms = ctx.GetLoungeRooms
    local function S() return ctx.GetSimulation() end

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
    local schedules = S() and S().state and S().state.schedules or {}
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
    for _, schedule in ipairs(S() and S().state and S().state.schedules or {}) do
        if schedule.roomId == room.id and schedule.kind == "rest" and (schedule.endsAt or 0) > (S().state.now or 0) then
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
    local growth = S() and S().GetCompanyGrowth and S():GetCompanyGrowth() or {}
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
local function StudioSubTabStatus(subTabId)
    local songs = S() and S().state and S().state.songs or {}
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
    return {
        EnableDragScroll = EnableDragScroll,
        Card = Card,
        SectionLabel = SectionLabel,
        ResourceCapsule = ResourceCapsule,
        CompanyLevelBadge = CompanyLevelBadge,
        CompanyRatingBadge = CompanyRatingBadge,
        RoomTabButton = RoomTabButton,
        PracticeRoomStatus = PracticeRoomStatus,
        PracticeSubTab = PracticeSubTab,
        ExpandPracticeTab = ExpandPracticeTab,
        BuildPracticeSubTabs = BuildPracticeSubTabs,
        LoungeRoomStatus = LoungeRoomStatus,
        LoungeSubTab = LoungeSubTab,
        LoungeRoomCap = LoungeRoomCap,
        ExpandLoungeTab = ExpandLoungeTab,
        BuildLoungeSubTabs = BuildLoungeSubTabs,
        StudioSubTabStatus = StudioSubTabStatus,
        StudioSubTabButton = StudioSubTabButton,
        BuildStudioSubTabs = BuildStudioSubTabs,
    }
end

return MainWidgets
