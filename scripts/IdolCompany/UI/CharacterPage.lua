--[[
  CharacterPage — 形象编辑页

  CharacterPage.Build(ctx)：普通形象编辑内容（角色部件 → 头像 / 存档管理）
  CharacterPage.BuildAppearanceEdit(ctx)：编辑成员外形，排版与游戏开局捏脸界面保持一致
]]

local Shared = require("IdolCompany.UI.Shared")
local MainConstants = require("IdolCompany.UI.MainConstants")
local CharacterEditorModule = require("IdolCompany.CharacterEditor")
local AdRewards = require("IdolCompany.UI.AdRewards")

local TOPBAR_HEIGHT = MainConstants.TOPBAR_HEIGHT
local BOTTOM_NAV_HEIGHT = 60

-- 与捏脸界面（OnboardingUI）同一套视觉风格
local SOFT_SHADOW = { { x = 0, y = 3, blur = 8, color = { 40, 20, 40, 28 } } }

-- 各部位颜色对应到 appearance 的颜色字段（与捏脸界面一致）
local COLOR_FIELDS = {
    bangs = "hairColor",
    backHair = "hairColor",
    top = "topColor",
    bottom = "bottomColor",
    outfit = "outfitColor",
    hat = "hatColor",
    accessory = "accessoryColor",
    eyes = "eyeColor",
}

local function ColorEquals(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    return a[1] == b[1] and a[2] == b[2] and a[3] == b[3]
end

local function CurrentColor(current, categoryId)
    local field = COLOR_FIELDS[categoryId]
    return field and current[field] or nil
end

local function BrandMark(UI, COLORS, text)
    return UI.Panel {
        padding = { 4, 10 },
        borderRadius = 999,
        backgroundColor = COLORS.chip,
        children = {
            UI.Label {
                text = text or "LUMEN 娱乐",
                fontSize = 11,
                fontWeight = "bold",
                fontColor = COLORS.primary,
                maxLines = 1,
            },
        },
    }
end

local function BuildButtonGrid(UI, buttons, columns, gap, preserveColumns)
    local rows = {}
    for startIndex = 1, #buttons, columns do
        local rowChildren = {}
        for column = 0, columns - 1 do
            local button = buttons[startIndex + column]
            if button then
                table.insert(rowChildren, button)
            elseif preserveColumns then
                table.insert(rowChildren, UI.Panel {
                    flexGrow = 1, flexBasis = 0, pointerEvents = "none",
                })
            end
        end
        table.insert(rows, UI.Panel {
            width = "100%", flexDirection = "row", gap = gap, children = rowChildren,
        })
    end
    return rows
end

local function ChoiceChip(UI, COLORS, text, selected, onClick)
    return UI.Panel {
        flexGrow = 1,
        flexBasis = 0,
        height = 40,
        alignItems = "center",
        justifyContent = "center",
        padding = { 0, 6 },
        borderRadius = 14,
        backgroundColor = selected and COLORS.primary or COLORS.disabled,
        boxShadow = selected and SOFT_SHADOW or nil,
        onClick = onClick,
        children = {
            UI.Label {
                text = text,
                fontSize = 11,
                fontWeight = "bold",
                fontColor = selected and COLORS.white or COLORS.text,
                textAlign = "center",
                maxLines = 1,
            },
        },
    }
end

-- 颜色色卡：纯色块（不带文字），横向 1 排排列
local function ColorSwatch(UI, COLORS, palette, selected, onClick)
    return UI.Panel {
        flexGrow = 1,
        flexBasis = 0,
        height = 46,
        padding = 4,
        borderRadius = 14,
        backgroundColor = selected and COLORS.surfacePink or COLORS.disabled,
        borderWidth = selected and 2 or 1,
        borderColor = selected and COLORS.primary or COLORS.line,
        onClick = onClick,
        children = {
            UI.Panel {
                flexGrow = 1,
                borderRadius = 10,
                backgroundColor = palette.color,
            },
        },
    }
end

-- 锁定部位胶囊：灰底 + 锁图标，点击仅提示不可调整
-- 锁图标用纯 UI 组件绘制（拱形锁梁 + 锁体），不依赖 emoji 字体，保证任何环境可显示
local function LockIcon(UI, COLORS)
    return UI.Panel {
        flexDirection = "column",
        alignItems = "center",
        justifyContent = "flex-end",
        children = {
            UI.Panel {
                width = 9,
                height = 7,
                borderRadius = { 5, 5, 0, 0 },
                borderWidth = 2,
                borderColor = COLORS.caption,
                backgroundColor = { 0, 0, 0, 0 },
            },
            UI.Panel {
                width = 14,
                height = 10,
                borderRadius = 3,
                backgroundColor = COLORS.caption,
            },
        },
    }
end

local function LockedChip(UI, COLORS, text, onClick)
    return UI.Panel {
        flexGrow = 1,
        flexBasis = 0,
        height = 40,
        alignItems = "center",
        justifyContent = "center",
        padding = { 0, 6 },
        borderRadius = 14,
        backgroundColor = COLORS.disabled,
        onClick = onClick,
        children = {
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                justifyContent = "center",
                gap = 4,
                children = {
                    LockIcon(UI, COLORS),
                    UI.Label {
                        text = text,
                        fontSize = 11,
                        fontWeight = "bold",
                        fontColor = COLORS.caption,
                        maxLines = 1,
                    },
                },
            },
        },
    }
end

local CharacterPage = {}

-- 编辑成员外形会话：记录本次修改过的部位（用于换装收费），跨 rebuild 保留；
-- 切换编辑目标成员时自动重置
local appearanceEditSessionId_ = nil
local appearanceEditChanged_ = {}

-- 与捏脸界面一致：去掉「女偶像 / 男偶像」前缀，只展示款式名
local function GetOptionDisplayName(name)
    return tostring(name):gsub("^女偶像", ""):gsub("^男偶像", "")
end

--- 普通形象编辑内容（角色部件 → 头像 / 存档管理）
---@param ctx table
---@return table children 控件列表
function CharacterPage.Build(ctx)
    local UI = ctx.UI
    local COLORS = ctx.COLORS
    local editor = ctx.characterEditor
    local AvatarPortrait = ctx.AvatarPortrait
    local SetNotice = ctx.SetNotice
    local rebuild = ctx.Rebuild or function() end

    local function noticeAndRebuild(message)
        if message then SetNotice(message) end
        rebuild()
    end

    local categories = editor:GetCategories()
    local activeCategory = editor:GetCategory()
    local current = editor:GetCurrent()
    local activeAction = editor:GetAction()
    local activeOptions = categories[1].options
    for _, category in ipairs(categories) do
        if category.id == activeCategory then
            activeOptions = category.options
            break
        end
    end

    local visibleOptions = {}
    for _, option in ipairs(activeOptions) do
        if not option.gender or option.gender == current.gender then
            table.insert(visibleOptions, option)
        end
    end

    local children = {
        UI.Panel {
            flexDirection = "row",
            justifyContent = "space-between",
            alignItems = "center",
            children = {
                UI.Label {
                    text = "角色部件",
                    fontSize = 18,
                    fontWeight = "bold",
                    fontColor = COLORS.text,
                },
                UI.Label { text = current.name, fontSize = 11, fontColor = COLORS.mintText },
            },
        },
        UI.Panel {
            flexDirection = "row",
            gap = 5,
            children = {
                UI.Button {
                    text = "女偶像",
                    variant = current.gender == "female" and "primary" or "secondary",
                    flexGrow = 1,
                    height = 38,
                    onClick = function()
                        editor:SetGender("female")
                        rebuild()
                    end,
                },
                UI.Button {
                    text = "男偶像",
                    variant = current.gender == "male" and "primary" or "secondary",
                    flexGrow = 1,
                    height = 38,
                    onClick = function()
                        editor:SetGender("male")
                        rebuild()
                    end,
                },
            },
        },
        UI.Label { text = "统一动作形象", fontSize = 12, fontColor = COLORS.mintText },
        UI.Panel {
            flexDirection = "row",
            flexWrap = "wrap",
            gap = 5,
            children = (function()
                local result = {}
                for _, action in ipairs(editor:GetActions()) do
                    table.insert(result, UI.Button {
                        text = action.name,
                        variant = activeAction.id == action.id and "primary" or "secondary",
                        fontSize = 9,
                        height = 32,
                        onClick = function()
                            editor:SetAction(action.id)
                            noticeAndRebuild("已切换角色动作：" .. editor:GetAction().name .. "。")
                        end,
                    })
                end
                return result
            end)(),
        },
        UI.Panel {
            flexDirection = "row",
            flexWrap = "wrap",
            gap = 5,
            children = (function()
                local result = {}
                for _, category in ipairs(categories) do
                    if category.id ~= "gender" then
                        table.insert(result, UI.Button {
                            text = category.label,
                            variant = activeCategory == category.id and "primary" or "secondary",
                            fontSize = 9,
                            height = 32,
                            onClick = function()
                                editor:SetCategory(category.id)
                                rebuild()
                            end,
                        })
                    end
                end
                return result
            end)(),
        },
        UI.Panel {
            flexDirection = "row",
            flexWrap = "wrap",
            gap = 5,
            children = (function()
                local result = {}
                for _, option in ipairs(visibleOptions) do
                    table.insert(result, UI.Button {
                        text = option.name,
                        variant = current[activeCategory] == option.id and "primary" or "secondary",
                        fontSize = 10,
                        height = 34,
                        onClick = function()
                            editor:SetOption(option.id)
                            rebuild()
                        end,
                    })
                end
                return result
            end)(),
        },
        UI.Panel {
            flexDirection = "row",
            flexWrap = "wrap",
            gap = 7,
            children = (function()
                local result = {}
                for _, palette in ipairs(editor:GetPalette()) do
                    table.insert(result, UI.Button {
                        text = palette.name,
                        width = 56,
                        height = 30,
                        fontSize = 8,
                        padding = 0,
                        backgroundColor = palette.color,
                        textColor = { 45, 39, 61, 255 },
                        borderColor = COLORS.dark,
                        borderWidth = 2,
                        onClick = function()
                            editor:SetColor(palette.color)
                            rebuild()
                        end,
                    })
                end
                return result
            end)(),
        },
        UI.Panel {
            flexDirection = "row",
            gap = 5,
            children = {
                UI.Button {
                    text = "随机形象",
                    variant = "primary",
                    flexGrow = 1,
                    onClick = function()
                        editor:Randomize()
                        rebuild()
                    end,
                },
                UI.Button {
                    text = "重置",
                    variant = "secondary",
                    flexGrow = 1,
                    onClick = function()
                        editor:NewCharacter()
                        rebuild()
                    end,
                },
            },
        },
    }

    table.insert(children, UI.Panel {
        flexDirection = "row",
        gap = 5,
        alignItems = "center",
        children = {
            AvatarPortrait {
                appearance = editor:GetAvatar(),
                width = 64,
                height = 64,
                maskColor = COLORS.surface,
            },
            UI.Panel {
                flexGrow = 1,
                flexBasis = 0,
                gap = 3,
                children = {
                    UI.Label { text = "排行榜头像", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
                    UI.Button {
                        text = "将当前形象设为头像",
                        variant = "primary",
                        height = 34,
                        fontSize = 9,
                        onClick = function()
                            local ok = editor:SetCurrentAsAvatar()
                            noticeAndRebuild(ok and "已将当前形象设为排行榜头像。前往排行页查看效果。" or "头像保存失败，请稍后重试。")
                        end,
                    },
                },
            },
        },
    })
    table.insert(children, UI.TextField {
        value = current.name,
        placeholder = "输入形象名称",
        maxLength = 20,
        height = 38,
        fontSize = 11,
        onSubmit = function(_, value)
            local ok = editor:SaveCurrent(value)
            noticeAndRebuild(ok and "形象已保存到游戏内 JSON 存档。" or "形象保存失败，请稍后重试。")
        end,
    })
    table.insert(children, UI.Button {
        text = "保存到 JSON",
        variant = "success",
        onClick = function()
            local ok = editor:SaveCurrent(current.name)
            noticeAndRebuild(ok and "形象已保存到游戏内 JSON 存档。" or "形象保存失败，请稍后重试。")
        end,
    })

    for index, saved in ipairs(editor:GetSaved()) do
        table.insert(children, UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 5,
            children = {
                UI.Label { text = saved.name, fontSize = 10, flexGrow = 1, fontColor = COLORS.text },
                UI.Button {
                    text = "载入",
                    variant = "secondary",
                    width = 52,
                    height = 30,
                    fontSize = 9,
                    onClick = function()
                        if editor:LoadSaved(index) then
                            noticeAndRebuild("已载入保存的形象。")
                        end
                    end,
                },
                UI.Button {
                    text = "删除",
                    variant = "danger",
                    width = 52,
                    height = 30,
                    fontSize = 9,
                    onClick = function()
                        if editor:DeleteSaved(index) then
                            noticeAndRebuild("已删除保存的形象。")
                        end
                    end,
                },
            },
        })
    end

    return children
end

--- 编辑成员外形：排版与游戏开局捏脸界面（OnboardingUI BuildAppearance）保持一致。
--- 角色预览由底层 NanoVG 绘制，本函数返回完整页面（含绝对定位组件）。
---@param ctx table
---@return table UI.Panel 完整页面
function CharacterPage.BuildAppearanceEdit(ctx)
    local UI = ctx.UI
    local COLORS = ctx.COLORS
    local editor = ctx.characterEditor
    local rebuild = ctx.Rebuild or function() end
    local editedIdol = ctx.editedIdol
    if not editedIdol then return {} end

    -- 切换编辑目标成员时重置换装计费会话
    if appearanceEditSessionId_ ~= editedIdol.id then
        appearanceEditSessionId_ = editedIdol.id
        appearanceEditChanged_ = {}
    end

    -- 换装价格表与费用计算（服务端扣费以此为权威）
    local appearancePrices = CharacterEditorModule.GetAppearanceEditPrices()
    local function computeAppearanceCost()
        local total = 0
        for categoryId in pairs(appearanceEditChanged_) do
            total = total + (appearancePrices[categoryId] or 0)
        end
        return total
    end
    local totalCost = computeAppearanceCost()
    local currentCash = ctx.simulation and ctx.simulation:GetResources() and ctx.simulation:GetResources().cash or 0
    local canAfford = totalCost <= (tonumber(currentCash) or 0)

    -- 编辑成员外形：默认仅可调整上衣 / 下装 / 服装套装 / 帽子 / 饰品；
    -- 肤色/刘海/后发/眼睛需看广告「解锁整容」后开放编辑（一次性，永久生效）
    local EDITABLE_CATEGORIES = { "top", "bottom", "outfit", "hat", "accessory" }
    local LOCKED_CATEGORIES = {
        skin = true,
        bangs = true,
        backHair = true,
        eyes = true,
    }
    -- 解锁态：服务端 adBonus.cosmeticUnlocked（看广告完整观看后由命令置位，多人权威）
    local adRewardInfo = ctx.simulation.GetAdRewardInfo and ctx.simulation:GetAdRewardInfo() or nil
    local cosmeticUnlocked = (adRewardInfo and adRewardInfo.cosmeticUnlocked == true) or false

    --- 分类是否锁定：默认固定的四类在「解锁整容」后变为可选
    local function IsCategoryLocked(categoryId)
        return LOCKED_CATEGORIES[categoryId] == true and not cosmeticUnlocked
    end

    local categories = editor:GetCategories()
    local activeCategory = editor:GetCategory()
    -- 若当前停留的分类已被锁定且未解锁整容，回退到第一个可编辑分类
    if IsCategoryLocked(activeCategory) then
        activeCategory = EDITABLE_CATEGORIES[1]
        editor:SetCategory(activeCategory)
    end
    local current = editor:GetCurrent()

    local activeOptions = categories[1].options
    for _, category in ipairs(categories) do
        if category.id == activeCategory then
            activeOptions = category.options
            break
        end
    end

    -- 选择部位（5 列）：未解锁时锁定分类只读展示（带锁），解锁整容后全部可选
    local categoryButtons = {}
    for _, category in ipairs(categories) do
        if category.id ~= "gender" then
            local categoryId = category.id
            if IsCategoryLocked(categoryId) then
                local label = category.label
                table.insert(categoryButtons, LockedChip(UI, COLORS, category.label, function()
                    if ctx.SetNotice then
                        ctx.SetNotice("「" .. label .. "」为固定外形，可通过「解锁整容」（看广告）开启调整。")
                    end
                end))
            else
                table.insert(categoryButtons, ChoiceChip(UI, COLORS, category.label, activeCategory == categoryId, function()
                    editor:SetCategory(categoryId)
                    rebuild()
                end))
            end
        end
    end

    -- 选择款式 / 肤色（4 列）
    local optionButtons = {}
    for _, option in ipairs(activeOptions) do
        if not option.gender or option.gender == current.gender then
            local optionId = option.id
            local categoryId = activeCategory
            table.insert(optionButtons, ChoiceChip(UI, COLORS, GetOptionDisplayName(option.name),
                current[activeCategory] == optionId,
                function()
                    -- 实际更换了款式才计入换装费用
                    if current[categoryId] ~= optionId then
                        appearanceEditChanged_[categoryId] = true
                    end
                    editor:SetOption(optionId)
                    rebuild()
                end))
        end
    end

    -- 选择颜色（3 列色卡）
    local colorButtons = {}
    local selectedColor = CurrentColor(current, activeCategory)
    for _, palette in ipairs(editor:GetPalette()) do
        local color = palette.color
        local categoryId = activeCategory
        table.insert(colorButtons, ColorSwatch(UI, COLORS, palette, ColorEquals(selectedColor, color), function()
            -- 实际更换了颜色才计入换装费用
            if not ColorEquals(CurrentColor(current, categoryId), color) then
                appearanceEditChanged_[categoryId] = true
            end
            editor:SetColor(color)
            rebuild()
        end))
    end

    local editorChildren = {
        UI.Label { text = "选择部位", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
    }
    for _, row in ipairs(BuildButtonGrid(UI, categoryButtons, 5, 6)) do
        table.insert(editorChildren, row)
    end
    table.insert(editorChildren, UI.Label {
        text = "选择款式",
        fontSize = 13,
        fontWeight = "bold",
        fontColor = COLORS.text,
    })
    for _, row in ipairs(BuildButtonGrid(UI, optionButtons, 4, 6, true)) do
        table.insert(editorChildren, row)
    end
    table.insert(editorChildren, UI.Label {
        text = "选择颜色",
        fontSize = 13,
        fontWeight = "bold",
        fontColor = COLORS.text,
    })
    table.insert(editorChildren, UI.Panel {
        flexDirection = "row",
        gap = 6,
        children = colorButtons,
    })

    local appearanceScrollView = UI.ScrollView {
        flexGrow = 1,
        flexBasis = 0,
        showScrollbar = true,
        gap = 8,
        paddingRight = 4,
        children = editorChildren,
    }

    -- 应用到成员：在线模式 run 返回 true 仅代表已提交，须等真实结果（回调）后再退出编辑
    local submitting = false
    -- 「解锁整容」命令提交期锁（广告播放期由 ui.adWatchBusy 共享锁管理）
    local surgerySubmitting = false
    local function applyAppearance()
        if submitting then return end
        -- 资金不足时不提交（服务端仍会二次校验）
        if totalCost > 0 and not canAfford then
            if ctx.SetNotice then
                ctx.SetNotice("资金不足，更换外形需 " .. tostring(totalCost) .. "。")
            end
            return
        end
        local changedList = {}
        for categoryId in pairs(appearanceEditChanged_) do
            table.insert(changedList, categoryId)
        end
        submitting = Shared.SubmitCommand(ctx, "UpdateIdolAppearance", {
            idolId = editedIdol.id,
            appearance = editor:GetCurrentCopy(),
            changedCategories = changedList,
        }, function(success)
            submitting = false
            if success and ctx.FinishIdolAppearanceEdit then
                appearanceEditChanged_ = {}
                appearanceEditSessionId_ = nil
                ctx.FinishIdolAppearanceEdit()
            elseif success then
                appearanceEditChanged_ = {}
                if ctx.SetNotice then
                    ctx.SetNotice("已应用 " .. tostring(editedIdol.name) .. " 的新外形。")
                end
                rebuild()
            end
        end)
    end

    return UI.Panel {
        position = "absolute", left = 0, right = 0, top = 0, bottom = 0,
        pointerEvents = "box-none",
        children = {
            -- 顶部：品牌标记 + 成员名（与捏脸界面「步骤 1/3 + 设计你的经纪人」同结构）
            UI.Panel {
                position = "absolute",
                top = TOPBAR_HEIGHT + 12,
                left = 14,
                right = 14,
                pointerEvents = "none",
                children = {
                    UI.Panel {
                        gap = 6,
                        children = {
                            BrandMark(UI, COLORS, "编辑成员外形"),
                            UI.Label {
                                text = editedIdol.name,
                                fontSize = 18,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                                maxLines = 1,
                            },
                        },
                    },
                },
            },
            -- 预览下方：恢复默认 + 解锁整容（编辑成员外形禁用随机形象，仅保留恢复）
            -- 「解锁整容」未解锁时显示；看广告完整观看后由 WatchAdUnlockCosmetic 命令永久解锁
            UI.Panel {
                position = "absolute",
                left = 16,
                top = "37.4%",
                flexDirection = "row",
                gap = 8,
                pointerEvents = "auto",
                children = {
                    UI.Button {
                        text = "恢复默认",
                        variant = "secondary",
                        width = 104,
                        height = 36,
                        fontSize = 11,
                        onClick = function()
                            appearanceEditChanged_ = {}
                            if editedIdol.appearance then
                                editor:SetCurrent(editedIdol.appearance)
                                editor:SetCurrentName(editedIdol.name)
                            else
                                editor:NewCharacter()
                            end
                            rebuild()
                        end,
                    },
                    not cosmeticUnlocked and AdRewards.CtaButton(ctx, {
                        text = AdRewards.IsBusy() and "广告播放中…" or "解锁整容",
                        variant = "primary",
                        width = 104,
                        height = 36,
                        fontSize = 11,
                        borderWidth = 0,
                        disabled = surgerySubmitting,
                        onClick = function()
                            if surgerySubmitting then return end
                            surgerySubmitting = true
                            AdRewards.PlayWithTicketCheck({
                                ctx = ctx,
                                ticketKind = "cosmetic",
                                rewardText = "解锁整容（肤色 / 刘海 / 后发 / 眼睛可编辑）",
                                onTicketUsed = function()
                                    surgerySubmitting = false
                                    if ctx.SetNotice then
                                        -- 成功飘字：明确告知解锁后可调整的部位
                                        ctx.SetNotice("已用广告券解锁整容：肤色 / 刘海 / 后发 / 眼睛等部位可自由调整", "success")
                                    end
                                    -- 券已解锁：确认弹窗已关，整页重建后锁分类变为可选
                                    rebuild()
                                end,
                                onSuccess = function()
                                    Shared.SubmitCommand(ctx, "WatchAdUnlockCosmetic", {}, function(success)
                                        surgerySubmitting = false
                                        if success and ctx.SetNotice then
                                            -- 成功飘字：明确告知解锁后可调整的部位
                                            ctx.SetNotice("解锁整容成功：肤色 / 刘海 / 后发 / 眼睛等部位可自由调整", "success")
                                        end
                                        -- 整页重建：成功后锁分类变为可选，失败原因由会话层提示
                                        rebuild()
                                    end)
                                end,
                                onFailure = function()
                                    surgerySubmitting = false
                                    rebuild()
                                end,
                            })
                        end,
                    }) or nil,
                },
            },
            -- 底部卡片：部位 / 款式 / 颜色选择 + 操作按钮（与捏脸界面一致，底部导航上方）
            UI.Panel {
                position = "absolute",
                left = 12,
                right = 12,
                top = "43%",
                bottom = BOTTOM_NAV_HEIGHT + 12,
                padding = 12,
                gap = 10,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line,
                borderWidth = 1,
                borderRadius = 20,
                boxShadow = ctx.PANEL_SHADOW,
                overflow = "hidden",
                pointerEvents = "auto",
                children = {
                    appearanceScrollView,
                    -- 换装费用：在「应用到成员」上方展示本次花费
                    UI.Panel {
                        flexDirection = "row",
                        justifyContent = "space-between",
                        alignItems = "center",
                        padding = { 0, 4 },
                        children = {
                            UI.Label {
                                text = "本次更换费用",
                                fontSize = 11,
                                fontColor = COLORS.caption,
                            },
                            UI.Label {
                                id = "appearance_cost",
                                text = totalCost > 0
                                    and (Shared.FormatNumber(totalCost) .. " 资金")
                                    or "无需费用",
                                fontSize = 13,
                                fontWeight = "bold",
                                fontColor = (totalCost > 0 and not canAfford) and COLORS.coral or COLORS.mintText,
                                maxLines = 1,
                            },
                        },
                    },
                    UI.Panel {
                        flexDirection = "row",
                        gap = 8,
                        children = {
                            UI.Button {
                                text = "取消编辑",
                                variant = "secondary",
                                width = 96,
                                height = 48,
                                onClick = function()
                                    appearanceEditChanged_ = {}
                                    appearanceEditSessionId_ = nil
                                    if ctx.FinishIdolAppearanceEdit then ctx.FinishIdolAppearanceEdit() end
                                end,
                            },
                            UI.Button {
                                text = "应用到成员",
                                variant = "primary",
                                flexGrow = 1,
                                height = 48,
                                disabled = totalCost > 0 and not canAfford,
                                onClick = applyAppearance,
                            },
                        },
                    },
                },
            },
        },
    }
end

return CharacterPage
