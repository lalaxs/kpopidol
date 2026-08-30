--[[
  GroupWizards — 建团 / 准备发行 Wizard
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local FormLabel = Shared.FormLabel
local PrepAvg = Shared.PrepAvg
local TraitText = Shared.TraitText
local EqualParts = Shared.EqualParts
local PartsSum = Shared.PartsSum
local Chip = Shared.Chip
local Hero = Shared.Hero
local CtaButton = Shared.CtaButton
local GhostButton = Shared.GhostButton
local ProgressRow = Shared.ProgressRow
local UI_Footer = Shared.UI_Footer
local GetGroup = Shared.GetGroup
local MemberNames = Shared.MemberNames
local ReleaseStatusChip = Shared.ReleaseStatusChip

local function FreeIdols(sim)
    local list = {}
    for _, idol in ipairs(sim:GetIdols()) do
        if not idol.groupId then table.insert(list, idol) end
    end
    return list
end

local function IsSelectedMember(id)
    for _, mid in ipairs(ui.createMemberIds) do
        if mid == id then return true end
    end
    return false
end

local function ToggleMember(id)
    if IsSelectedMember(id) then
        local nextIds = {}
        for _, mid in ipairs(ui.createMemberIds) do
            if mid ~= id then table.insert(nextIds, mid) end
        end
        ui.createMemberIds = nextIds
        if ui.createRoles then ui.createRoles[id] = nil end
        return false
    end
    local cap = ui.groupSizeCap or 5
    if #ui.createMemberIds >= cap then return nil end
    table.insert(ui.createMemberIds, id)
    return true
end

local function CreateWizardMinHeight()
    local physH = graphics and graphics.GetHeight and graphics:GetHeight() or 1280
    local dpr = graphics and graphics.GetDPR and graphics:GetDPR() or 1
    if not dpr or dpr <= 0 then dpr = 1 end
    return math.floor((physH / dpr) * 0.78)
end

local function ApplyMemberCardSelected(card, COLORS, selected)
    if not card then return end
    local selectedBg = COLORS.chipSelected or { 255, 150, 172, 255 }
    local selectedBorder = COLORS.primaryPressed or COLORS.primary
    card:SetBackgroundColor(selected and selectedBg or COLORS.surface)
    card:SetBorderColor(selected and selectedBorder or COLORS.line)
    card:SetBorderWidth(selected and 2 or 1)
end

local function RoleOptions(idolId, roles)
    local taken = {}
    for otherId, roleId in pairs(roles or {}) do
        if otherId ~= idolId and roleId then
            local def = Catalogs.RoleDef(roleId)
            if def and def.unique then taken[roleId] = true end
        end
    end
    local options = {}
    for _, def in ipairs(Catalogs.ROLES) do
        table.insert(options, {
            value = def.id,
            label = def.label,
            disabled = taken[def.id] == true,
        })
    end
    return options
end

local function RefreshRoleDropdowns()
    for idolId, dropdown in pairs(ui.createRoleDropdowns or {}) do
        if dropdown and dropdown.SetOptions then
            dropdown:SetOptions(RoleOptions(idolId, ui.createRoles))
        end
    end
end

local function MissingRoleNames(sim)
    local names = {}
    for _, idolId in ipairs(ui.createMemberIds) do
        if not ui.createRoles[idolId] then
            local idol = sim.state.idols[idolId]
            table.insert(names, idol and idol.name or tostring(idolId))
        end
    end
    return names
end

function M2Pages.BuildCreateWizardBody(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local step = ui.createStep
    ui.createMemberCards = {}
    ui.createRoleDropdowns = {}
    local kids = {
        UI.Label { text = "步骤 " .. step .. " / 3", fontSize = 10, fontColor = COLORS.caption },
    }

    if step == 1 then
        table.insert(kids, UI.Label { text = "团名", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
        do
            -- 已占用的组合名集合：随机生成时尽量避开，防止创建时报「已有同名组合」
            local takenNames = {}
            for _, g in ipairs(sim:GetGroups()) do
                if g.name then takenNames[g.name] = true end
            end
            table.insert(kids, UI.Panel {
                flexDirection = "row",
                gap = 6,
                children = {
                    UI.TextField {
                        value = ui.createName,
                        placeholder = "输入团名",
                        height = 40,
                        flexGrow = 1,
                        onChange = function(_, value) ui.createName = value or "" end,
                    },
                    UI.Button {
                        text = "随机生成",
                        variant = "secondary",
                        height = 40,
                        fontSize = 11,
                        onClick = function()
                            ui.createName = Catalogs.RandomGroupName(takenNames)
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    },
                },
            })
        end
        table.insert(kids, UI.Label { text = "团风", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text })
        local styleRow = {}
        for _, style in ipairs(Catalogs.STYLES) do
            local sid = style.id
            table.insert(styleRow, UI.Button {
                text = style.label,
                variant = ui.createStyle == sid and "primary" or "secondary",
                height = 36, fontSize = 11, flexGrow = 1,
                onClick = function()
                    if ui.createStyle == sid then return end
                    ui.createStyle = sid
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end,
            })
        end
        table.insert(kids, UI.Panel { flexDirection = "row", gap = 6, children = styleRow })
        -- 组合规模上限随公司等级动态变化
        local unlocks = sim.GetCompanyUnlocks and sim:GetCompanyUnlocks() or nil
        ui.groupSizeCap = unlocks and unlocks.groupSize and unlocks.groupSize.cap or 5
        local groupCap = ui.groupSizeCap
        ui.createMemberHint = UI.Label {
            id = "create_member_hint",
            text = string.format("选择成员（1～%d）· 已选 %d 人", groupCap, #ui.createMemberIds),
            fontSize = 12,
            fontWeight = "bold",
            fontColor = COLORS.text,
            whiteSpace = "normal",
        }
        table.insert(kids, ui.createMemberHint)
        do
            local cards = {}
            for _, idol in ipairs(FreeIdols(sim)) do
                local selected = IsSelectedMember(idol.id)
                local idolId = idol.id
                local card = IdolWidgets.IdolCard(ctx, {
                    id = "create_member_" .. tostring(idolId),
                    idol = idol,
                    sim = sim,
                    selected = selected,
                    onClick = function()
                        local nowSelected = ToggleMember(idolId)
                        if nowSelected == nil then
                            ctx.SetNotice("最多选择 " .. tostring(groupCap) .. " 名成员")
                            return
                        end
                        ApplyMemberCardSelected(ui.createMemberCards[idolId], COLORS, nowSelected)
                        local modal = ctx.GetActiveModal and ctx.GetActiveModal() or ctx.activeModal
                        local hint = (modal and modal.FindById and modal:FindById("create_member_hint")) or ui.createMemberHint
                        if hint and hint.SetText then
                            hint:SetText(string.format("选择成员（1～%d）· 已选 %d 人", groupCap, #ui.createMemberIds))
                        end
                    end,
                })
                ui.createMemberCards[idolId] = card
                table.insert(cards, card)
            end
            table.insert(kids, IdolWidgets.IdolCardGrid(ctx, cards, 3))
        end
        if #FreeIdols(sim) == 0 then
            table.insert(kids, UI.Label { text = "没有未入团练习生。", fontSize = 11, fontColor = COLORS.coral })
        end
    elseif step == 2 then
        table.insert(kids, UI.Label {
            text = "为每位成员选择担当（必选，一人一个）",
            fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal",
        })
        for _, idolId in ipairs(ui.createMemberIds) do
            local idol = sim.state.idols[idolId]
            if idol then
                local currentId = idolId
                local dropdown = UI.Dropdown {
                    options = RoleOptions(currentId, ui.createRoles),
                    value = ui.createRoles[currentId],
                    placeholder = "选择担当",
                    height = 40,
                    maxVisibleItems = 6,
                    onChange = function(_, value)
                        ui.createRoles[currentId] = value
                        RefreshRoleDropdowns()
                    end,
                }
                ui.createRoleDropdowns[currentId] = dropdown
                table.insert(kids, UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 8,
                    children = {
                        UI.Panel {
                            width = 108,
                            children = {
                                IdolWidgets.IdolCard(ctx, {
                                    idol = idol,
                                    sim = sim,
                                }),
                            },
                        },
                        UI.Panel {
                            flexGrow = 1,
                            flexBasis = 0,
                            gap = 6,
                            children = {
                                UI.Label {
                                    text = idol.name .. " 的担当",
                                    fontSize = 11,
                                    fontWeight = "bold",
                                    fontColor = COLORS.text,
                                },
                                dropdown,
                            },
                        },
                    },
                })
            end
        end
    else
        table.insert(kids, UI.Label { text = "确认组建", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
        table.insert(kids, UI.Panel {
            flexDirection = "row",
            gap = 10,
            children = {
                UI.Panel {
                    flexGrow = 1,
                    flexBasis = 0,
                    minHeight = 84,
                    padding = { 12, 14 },
                    gap = 6,
                    backgroundColor = COLORS.hero,
                    borderRadius = 16,
                    children = {
                        UI.Label { text = "团名", fontSize = 11, fontWeight = "bold", fontColor = COLORS.heroSub },
                        UI.Label {
                            text = ui.createName ~= "" and ui.createName or "（未填）",
                            fontSize = 22,
                            fontWeight = "bold",
                            fontColor = COLORS.white,
                            maxLines = 1,
                        },
                    },
                },
                UI.Panel {
                    flexGrow = 1,
                    flexBasis = 0,
                    minHeight = 84,
                    padding = { 12, 14 },
                    gap = 6,
                    backgroundColor = COLORS.surfacePink,
                    borderColor = COLORS.primary,
                    borderWidth = 2,
                    borderRadius = 16,
                    children = {
                        UI.Label { text = "团风", fontSize = 11, fontWeight = "bold", fontColor = COLORS.primary },
                        UI.Label {
                            text = Catalogs.StyleLabel(ui.createStyle),
                            fontSize = 22,
                            fontWeight = "bold",
                            fontColor = COLORS.text,
                            maxLines = 1,
                        },
                    },
                },
            },
        })
        table.insert(kids, UI.Label {
            text = "成员与担当",
            fontSize = 12,
            fontWeight = "bold",
            fontColor = COLORS.text,
        })
        do
            local cards = {}
            for _, idolId in ipairs(ui.createMemberIds) do
                local idol = sim.state.idols[idolId]
                if idol then
                    table.insert(cards, IdolWidgets.IdolCard(ctx, {
                        idol = idol,
                        sim = sim,
                        trailing = Catalogs.RoleLabel(ui.createRoles[idolId]),
                    }))
                end
            end
            table.insert(kids, IdolWidgets.IdolCardGrid(ctx, cards, 3))
        end
    end

    return UI.ScrollView {
        flexGrow = 1,
        scrollY = true,
        gap = 8,
        minHeight = CreateWizardMinHeight(),
        children = kids,
    }
end

function M2Pages.OpenCreateWizard(ctx)
    M2Pages.ResetCreateWizard()
    local function open()
        ctx.OpenModal({
            key = "create_group",
            title = "组建新组合",
            modalSize = "fullscreen",
            modalMaxHeightRatio = 0.78,
            body = function() return M2Pages.BuildCreateWizardBody(ctx) end,
            footer = function(close)
                local leftText = ui.createStep == 1 and "取消" or "上一步"
                local rightText = ui.createStep == 3 and "确认组建" or "下一步"
                return UI_Footer(ctx, {
                    {
                        text = leftText,
                        variant = "secondary",
                        onClick = function()
                            if ui.createStep == 1 then
                                close()
                            else
                                ui.createStep = ui.createStep - 1
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            end
                        end,
                    },
                    {
                        text = rightText,
                        variant = "primary",
                        onClick = function()
                            if ui.createStep == 1 then
                                if #ui.createMemberIds < 1 then
                                    ctx.SetNotice("至少选择 1 名成员")
                                    return
                                end
                                if tostring(ui.createName):gsub("%s+", "") == "" then
                                    ctx.SetNotice("请填写团名")
                                    return
                                end
                                ui.createStep = 2
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            elseif ui.createStep == 2 then
                                local missing = MissingRoleNames(ctx.simulation)
                                if #missing > 0 then
                                    ctx.SetNotice("请为每位成员选择担当：" .. table.concat(missing, "、"))
                                    return
                                end
                                -- C 位必选：至少一名成员担任 center
                                local hasCenter = false
                                for _, idolId in ipairs(ui.createMemberIds) do
                                    if ui.createRoles[idolId] == "center" then
                                        hasCenter = true
                                        break
                                    end
                                end
                                if not hasCenter then
                                    ctx.SetNotice("必须选择一位偶像担任 C 位")
                                    return
                                end
                                ui.createStep = 3
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            else
                                if ui.createSubmitting then return end
                                ui.createSubmitting = true
                                local createdName = ui.createName
                                local function FinishCreate(ok, message)
                                    if not ui.createSubmitting and not ok then return end
                                    ui.createSubmitting = false
                                    if not ok then
                                        ctx.SetNotice(message or "组建失败，请重试")
                                        print("[GROUP] 确认组建失败：" .. tostring(message))
                                        return
                                    end
                                    print("[GROUP] 确认组建成功：" .. tostring(createdName))
                                    -- 用成功提示覆盖提交时的「正在组建组合…」，避免残留中间态飘字造成误解
                                    ctx.SetNotice("已创建组合：" .. tostring(createdName), "success")
                                    close()
                                    local groups = ctx.simulation:GetGroups()
                                    for _, g in ipairs(groups) do
                                        if g.name == createdName then
                                            ui.selectedGroupId = g.id
                                            ui.groupsView = "detail"
                                            break
                                        end
                                    end
                                    if #groups > 0 and not ui.selectedGroupId then
                                        ui.selectedGroupId = groups[#groups].id
                                        ui.groupsView = "detail"
                                    end
                                    if ctx.SelectPage then ctx.SelectPage("groups") end
                                end
                                local submitted, message = ctx.RunCommand("CreateGroup", {
                                    name = createdName,
                                    memberIds = ui.createMemberIds,
                                    groupStyle = ui.createStyle,
                                    roles = ui.createRoles,
                                }, FinishCreate)
                                if not submitted then
                                    FinishCreate(false, message)
                                    return
                                end
                                local online = ctx.companySessionOnline
                                if type(online) == "function" then online = online() end
                                if online then
                                    ctx.SetNotice("正在组建组合…")
                                end
                            end
                        end,
                    },
                })
            end,
        })
    end
    open()
end

-- ========== 发售专辑：选库存专辑（回归周期改到公开时选择） ==========

function M2Pages.BuildReleaseWizardBody(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local kids = {}
    local albums = sim.GetGroupAlbums and sim:GetGroupAlbums(ui.releaseGroupId, "library") or {}

    table.insert(kids, UI.Label { text = "选择要发售的专辑", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
    if #albums == 0 then
        table.insert(kids, UI.Label { text = "这个团还没有已制作好的专辑。", fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal" })
        table.insert(kids, GhostButton(UI, "去制作页制作专辑", function()
            if ctx.CloseModal then ctx.CloseModal() end
            if ctx.SelectPage then ctx.SelectPage("produce") end
        end))
    end
    for _, album in ipairs(albums) do
        local selected = ui.releaseAlbumId == album.id
        local aid = album.id
        local typeDef = Catalogs.ReleaseType(album.type)
        local titleSong = album.titleSongId and sim.state.songs[album.titleSongId]
        local trackCount = (album.titleSongId and 1 or 0) + #(album.bsideSongIds or {})
        -- 标题行：标题 + 选中徽标（单选，不做勾选框，避免误解为可多选）
        local headKids = {
            UI.Label {
                text = "《" .. (album.title or "未命名") .. "》",
                fontSize = 15, fontWeight = "bold", fontColor = COLORS.text,
                flexGrow = 1, flexShrink = 1, maxLines = 1,
            },
        }
        if selected then
            table.insert(headKids, Chip(UI, COLORS, "已选", true))
        end
        table.insert(kids, UI.Panel {
            padding = 12, gap = 8,
            borderRadius = 14,
            -- 弹窗底为纯白：未选中靠投影 + 圆角描边撑起卡片感，选中换浅粉底加深粉描边
            backgroundColor = selected and COLORS.surfacePink or COLORS.surface,
            borderColor = selected and COLORS.primary or COLORS.line,
            borderWidth = selected and 2 or 1,
            boxShadow = ctx.PANEL_SHADOW,
            onClick = function()
                ui.releaseAlbumId = aid
                ui.releaseType = album.type
                ui.releaseTitle = album.title
                ui.releaseTitleSongId = album.titleSongId
                ui.releaseBsides = album.bsideSongIds or {}
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
            children = {
                -- 条目结构与制作页「专辑」页签同构：标题行 / 类型·曲目数徽标行 / 主打行
                UI.Panel {
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 8,
                    children = headKids,
                },
                UI.Panel {
                    flexDirection = "row",
                    flexWrap = "wrap",
                    gap = 6,
                    children = {
                        Chip(UI, COLORS, (typeDef and typeDef.label) or album.type or "专辑", false),
                        Chip(UI, COLORS, tostring(trackCount) .. " 首", false),
                    },
                },
                UI.Label {
                    text = "主打  " .. (titleSong and titleSong.title or "未选主打"),
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1,
                },
            },
        })
    end
    return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = kids }
end

function M2Pages.OpenReleaseWizard(ctx, groupId, albumId)
    M2Pages.ResetReleaseWizard()
    ui.releaseGroupId = groupId
    local sim = ctx.simulation
    local group = GetGroup(sim, groupId)
    if group then ui.releaseParts = EqualParts(group.memberIds) end
    if albumId then
        local album = sim.state.albums[albumId]
        if album then
            ui.releaseAlbumId = album.id
            ui.releaseType = album.type
            ui.releaseTitle = album.title
            ui.releaseTitleSongId = album.titleSongId
            ui.releaseBsides = album.bsideSongIds or {}
        end
    else
        -- 未指定专辑时默认选中列表第一条（曲库按入库时间倒序，最上面 = 最新入库）
        local albums = sim.GetGroupAlbums and sim:GetGroupAlbums(groupId, "library") or {}
        local first = albums[1]
        if first then
            ui.releaseAlbumId = first.id
            ui.releaseType = first.type
            ui.releaseTitle = first.title
            ui.releaseTitleSongId = first.titleSongId
            ui.releaseBsides = first.bsideSongIds or {}
        end
    end
    ctx.OpenModal({
        key = "release_wizard",
        title = "发售专辑",
        -- 固定高度弹窗：总高约 57% 屏高（portrait fit，同回归档案/奖项殿堂机制），
        -- 内容不足时底部留白，内容多时卡片列表内部滚动
        modalFit = "portrait",
        modalHeightRatio = 0.57,
        body = function() return M2Pages.BuildReleaseWizardBody(ctx) end,
        footer = function(close)
            local submitting = false
            local UI, COLORS = ctx.UI, ctx.COLORS
            -- 消耗排：发行筹备费展示在确认按钮上方（与制作专辑弹窗的"制作花费"同款）
            local feeTypeDef = Catalogs.ReleaseType(ui.releaseType)
            local costRow = UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                justifyContent = "space-between",
                gap = 8,
                padding = { 8, 12 },
                backgroundColor = COLORS.disabled,
                borderRadius = 10,
                children = {
                    UI.Label {
                        text = "发行筹备费",
                        fontSize = 11, fontWeight = "bold", fontColor = COLORS.caption,
                    },
                    UI.Label {
                        text = ui.releaseAlbumId and FormatNumber(feeTypeDef and feeTypeDef.prepFee or 0) or "先选择专辑",
                        fontSize = 12, fontWeight = "bold", fontColor = COLORS.hero, maxLines = 1,
                    },
                },
            }
            -- 关闭走右上角 X，footer 只保留主操作按钮
            return UI.Panel {
                gap = 6,
                children = {
                    costRow,
                    UI_Footer(ctx, {
                        {
                            text = "确认发售筹备",
                            variant = "primary",
                            onClick = function()
                                if submitting then return end
                                if not ui.releaseAlbumId then
                                    ctx.SetNotice("请选择要发售的专辑")
                                    return
                                end
                                -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                                submitting = Shared.SubmitCommand(ctx, "StartAlbumRelease", {
                                    albumId = ui.releaseAlbumId,
                                    groupId = ui.releaseGroupId,
                                    parts = ui.releaseParts,
                                }, function(success)
                                    submitting = false
                                    if success then
                                        close()
                                        ui.groupsView = "detail"
                                        ui.selectedGroupId = ui.releaseGroupId
                                        if ctx.Rebuild then ctx.Rebuild() end
                                    end
                                end)
                            end,
                        },
                    }),
                },
            }
        end,
    })
end


end
