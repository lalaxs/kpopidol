local UI = require("urhox-libs/UI")
local AvatarPortrait = require("IdolCompany.AvatarPortrait")

local OnboardingUI = {}

-- 与 main.lua 主界面保持同一套 LUMEN 配色，避免引导页单独一套粉绿硬描边。
local COLORS = {
    primary = { 255, 90, 122, 255 },
    primaryHover = { 255, 120, 145, 255 },
    primaryPressed = { 230, 70, 105, 255 },
    dark = { 55, 48, 58, 255 },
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
}

local PANEL_SHADOW = { { x = 0, y = 6, blur = 16, color = { 40, 20, 40, 35 } } }
local SOFT_SHADOW = { { x = 0, y = 3, blur = 8, color = { 40, 20, 40, 28 } } }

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

local function BrandMark(text)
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

local function StepDots(activeIndex)
    local kids = {}
    for index = 1, 3 do
        local selected = index == activeIndex
        table.insert(kids, UI.Panel {
            width = selected and 22 or 8,
            height = 8,
            borderRadius = 4,
            backgroundColor = selected and COLORS.primary or COLORS.disabled,
        })
    end
    return UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        gap = 6,
        children = kids,
    }
end

local function Header(stepText, title, subtitle)
    local children = {
        BrandMark(stepText or "LUMEN 娱乐"),
        UI.Label {
            text = title,
            fontSize = 22,
            fontWeight = "bold",
            fontColor = COLORS.text,
            whiteSpace = "normal",
        },
    }
    if subtitle then
        table.insert(children, UI.Label {
            text = subtitle,
            fontSize = 12,
            fontColor = COLORS.caption,
            whiteSpace = "normal",
            lineHeight = 1.45,
        })
    end
    return UI.Panel { gap = 8, pointerEvents = "none", children = children }
end

local function Card(children, props)
    props = props or {}
    props.width = props.width or "100%"
    props.padding = props.padding or 18
    props.gap = props.gap or 12
    props.backgroundColor = props.backgroundColor or COLORS.surface
    props.borderColor = props.borderColor or COLORS.line
    props.borderWidth = props.borderWidth or 1
    props.borderRadius = props.borderRadius or 18
    props.boxShadow = props.boxShadow or PANEL_SHADOW
    props.children = children
    return UI.Panel(props)
end

local function InfoRow(label, value, tone)
    local valueColor = COLORS.text
    if tone == "mint" then
        valueColor = COLORS.mintText
    elseif tone == "lemon" then
        valueColor = COLORS.lemonText
    elseif tone == "muted" then
        valueColor = COLORS.caption
    end
    return UI.Panel {
        width = "100%",
        flexDirection = "row",
        justifyContent = "space-between",
        alignItems = "center",
        padding = { 10, 12 },
        borderRadius = 12,
        backgroundColor = COLORS.chip,
        children = {
            UI.Label { text = label, fontSize = 12, fontColor = COLORS.caption, maxLines = 1 },
            UI.Label {
                text = value,
                fontSize = 13,
                fontWeight = "bold",
                fontColor = valueColor,
                maxLines = 1,
                flexShrink = 1,
            },
        },
    }
end

local function Root(children, backgroundColor)
    return UI.Panel {
        width = "100%",
        height = "100%",
        backgroundColor = backgroundColor or COLORS.canvas,
        children = {
            UI.SafeAreaView {
                width = "100%",
                height = "100%",
                edges = { "top", "bottom" },
                padding = 16,
                justifyContent = "center",
                children = children,
            },
        },
    }
end

local function BuildButtonGrid(buttons, columns, gap, preserveColumns)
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

local function ChoiceChip(text, selected, onClick)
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

local function ColorSwatch(palette, selected, onClick)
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
                alignItems = "center",
                justifyContent = "center",
                children = {
                    UI.Label {
                        text = palette.name,
                        fontSize = 10,
                        fontWeight = "bold",
                        fontColor = COLORS.dark,
                        textAlign = "center",
                        maxLines = 1,
                    },
                },
            },
        },
    }
end

local function BuildWelcome(controller)
    local children = {
        UI.Panel {
            width = "100%",
            padding = 18,
            gap = 8,
            borderRadius = 16,
            backgroundColor = COLORS.hero,
            children = {
                UI.Label { text = "LUMEN 娱乐", fontSize = 12, fontWeight = "bold", fontColor = COLORS.heroSub },
                UI.Label {
                    text = "开一家属于你的偶像经纪公司",
                    fontSize = 22,
                    fontWeight = "bold",
                    fontColor = COLORS.white,
                    whiteSpace = "normal",
                },
                UI.Label {
                    text = "先设计经纪人形象，再给公司起一个闪亮的名字。",
                    fontSize = 12,
                    fontColor = COLORS.heroSub,
                    whiteSpace = "normal",
                    lineHeight = 1.45,
                },
            },
        },
        UI.Panel {
            width = "100%",
            flexDirection = "row",
            gap = 8,
            children = {
                UI.Panel {
                    flexGrow = 1, flexBasis = 0, padding = { 10, 8 }, gap = 4,
                    borderRadius = 14, backgroundColor = COLORS.surfacePink,
                    alignItems = "center",
                    children = {
                        UI.Label { text = "01", fontSize = 11, fontWeight = "bold", fontColor = COLORS.primary },
                        UI.Label { text = "设计形象", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, textAlign = "center" },
                    },
                },
                UI.Panel {
                    flexGrow = 1, flexBasis = 0, padding = { 10, 8 }, gap = 4,
                    borderRadius = 14, backgroundColor = COLORS.chip,
                    alignItems = "center",
                    children = {
                        UI.Label { text = "02", fontSize = 11, fontWeight = "bold", fontColor = COLORS.mintText },
                        UI.Label { text = "填写姓名", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, textAlign = "center" },
                    },
                },
                UI.Panel {
                    flexGrow = 1, flexBasis = 0, padding = { 10, 8 }, gap = 4,
                    borderRadius = 14, backgroundColor = { 255, 246, 220, 255 },
                    alignItems = "center",
                    children = {
                        UI.Label { text = "03", fontSize = 11, fontWeight = "bold", fontColor = COLORS.lemonText },
                        UI.Label { text = "公司开业", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, textAlign = "center" },
                    },
                },
            },
        },
        UI.Label {
            text = "准备好后，就开始属于你的偶像经营之旅。",
            fontSize = 12,
            fontColor = COLORS.caption,
            textAlign = "center",
            whiteSpace = "normal",
        },
    }
    -- 本地档案损坏/读取失败时告知玩家，避免静默重置造成困惑
    if controller.loadWarning and controller.loadWarning ~= "" then
        table.insert(children, UI.Panel {
            width = "100%",
            padding = 12,
            gap = 4,
            borderRadius = 14,
            backgroundColor = COLORS.surfacePink,
            children = {
                UI.Label {
                    text = controller.loadWarning,
                    fontSize = 12,
                    fontColor = COLORS.coral,
                    whiteSpace = "normal",
                    lineHeight = 1.4,
                },
            },
        })
    end
    table.insert(children, UI.Button {
        text = "开始创建",
        variant = "primary",
        width = "100%",
        height = 52,
        fontSize = 15,
        onClick = function() controller:StartNew() end,
    })
    return Root({ Card(children, { gap = 16, padding = 18 }) })
end

local function BuildAppearance(controller)
    local editor = controller.characterEditor
    local categories = editor:GetCategories()
    local activeCategory = editor:GetCategory()
    local current = editor:GetCurrent()
    local activeOptions = categories[1].options
    for _, category in ipairs(categories) do
        if category.id == activeCategory then
            activeOptions = category.options
            break
        end
    end

    local function GetOptionDisplayName(name)
        return tostring(name):gsub("^女偶像", ""):gsub("^男偶像", "")
    end

    local categoryButtons = {}
    for _, category in ipairs(categories) do
        if category.id ~= "gender" then
            local categoryId = category.id
            table.insert(categoryButtons, ChoiceChip(
                category.label,
                activeCategory == categoryId,
                function() controller:SetCategory(categoryId) end
            ))
        end
    end

    local optionButtons = {}
    for _, option in ipairs(activeOptions) do
        if not option.gender or option.gender == current.gender then
            local optionId = option.id
            table.insert(optionButtons, ChoiceChip(
                GetOptionDisplayName(option.name),
                current[activeCategory] == optionId,
                function() controller:SetOption(optionId) end
            ))
        end
    end

    local colorButtons = {}
    local selectedColor = CurrentColor(current, activeCategory)
    for _, palette in ipairs(editor:GetPalette()) do
        local color = palette.color
        table.insert(colorButtons, ColorSwatch(
            palette,
            ColorEquals(selectedColor, color),
            function() controller:SetColor(color) end
        ))
    end

    local editorChildren = {
        UI.Panel {
            flexDirection = "row",
            gap = 8,
            children = {
                ChoiceChip("女性", current.gender == "female", function() controller:SetGender("female") end),
                ChoiceChip("男性", current.gender == "male", function() controller:SetGender("male") end),
            },
        },
        UI.Label { text = "选择部位", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text },
    }

    for _, row in ipairs(BuildButtonGrid(categoryButtons, 5, 6)) do
        table.insert(editorChildren, row)
    end
    table.insert(editorChildren, UI.Label {
        text = activeCategory == "skin" and "选择肤色" or "选择款式",
        fontSize = 13,
        fontWeight = "bold",
        fontColor = COLORS.text,
    })
    for _, row in ipairs(BuildButtonGrid(optionButtons, 4, 6, true)) do
        table.insert(editorChildren, row)
    end
    if activeCategory ~= "skin" then
        table.insert(editorChildren, UI.Label {
            text = "选择颜色",
            fontSize = 13,
            fontWeight = "bold",
            fontColor = COLORS.text,
        })
        for _, row in ipairs(BuildButtonGrid(colorButtons, 3, 6)) do
            table.insert(editorChildren, row)
        end
    end

    local appearanceScrollView = UI.ScrollView {
        flexGrow = 1,
        flexBasis = 0,
        showScrollbar = true,
        gap = 8,
        paddingRight = 4,
        children = editorChildren,
        onScroll = function(_, _, scrollY)
            controller:SetAppearanceScrollY(scrollY)
        end,
    }
    appearanceScrollView.state.scrollY = controller:GetAppearanceScrollY()

    return UI.Panel {
        width = "100%",
        height = "100%",
        backgroundColor = { 0, 0, 0, 0 },
        pointerEvents = "box-none",
        children = {
            UI.Panel {
                position = "absolute",
                top = 12,
                left = 14,
                right = 14,
                pointerEvents = "none",
                children = {
                    UI.Panel {
                        gap = 6,
                        children = {
                            BrandMark("步骤 1 / 3"),
                            UI.Label {
                                text = "设计你的经纪人",
                                fontSize = 22,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                            },
                            StepDots(1),
                        },
                    },
                },
            },
            UI.Panel {
                position = "absolute",
                left = 16,
                top = "37.4%",
                flexDirection = "row",
                gap = 8,
                children = {
                    UI.Button {
                        text = "随机形象",
                        variant = "secondary",
                        width = 104,
                        height = 36,
                        fontSize = 11,
                        onClick = function() controller:RandomizeAppearance() end,
                    },
                    UI.Button {
                        text = "恢复默认",
                        variant = "secondary",
                        width = 104,
                        height = 36,
                        fontSize = 11,
                        onClick = function() controller:ResetAppearance() end,
                    },
                },
            },
            UI.Panel {
                position = "absolute",
                left = 12,
                right = 12,
                top = "43%",
                bottom = 12,
                padding = 12,
                gap = 10,
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line,
                borderWidth = 1,
                borderRadius = 20,
                boxShadow = PANEL_SHADOW,
                overflow = "hidden",
                children = {
                    appearanceScrollView,
                    UI.Panel {
                        flexDirection = "row",
                        gap = 8,
                        children = {
                            UI.Button {
                                text = "返回",
                                variant = "secondary",
                                width = 96,
                                height = 48,
                                onClick = function() controller:DiscardAndRestart() end,
                            },
                            UI.Button {
                                text = "下一步",
                                variant = "primary",
                                flexGrow = 1,
                                height = 48,
                                onClick = function() controller:GoTo("identity") end,
                            },
                        },
                    },
                },
            },
        },
    }
end

local function BuildIdentity(controller)
    local draft = controller:GetDraft()
    local nameField = UI.TextField {
        value = draft.managerName,
        placeholder = "输入经纪人姓名",
        maxLength = 12,
        flexGrow = 1,
        flexBasis = 0,
        height = 48,
        borderRadius = 14,
        onChange = function(_, value) controller:SetManagerName(value) end,
    }
    return Root({
        Card({
            Header("步骤 2 / 3", "你希望大家怎么称呼你？", "姓名会显示在个人资料和排行榜中。"),
            StepDots(2),
            UI.Panel {
                alignItems = "center",
                gap = 8,
                children = {
                    UI.Panel {
                        width = 104,
                        height = 104,
                        borderRadius = 52,
                        backgroundColor = COLORS.surfacePink,
                        alignItems = "center",
                        justifyContent = "center",
                        children = {
                            AvatarPortrait {
                                appearance = controller.characterEditor:GetCurrent(),
                                width = 88,
                                height = 88,
                                maskColor = COLORS.surfacePink,
                            },
                        },
                    },
                    UI.Label {
                        text = "经纪人形象预览",
                        fontSize = 11,
                        fontColor = COLORS.caption,
                    },
                },
            },
            UI.Label { text = "经纪人姓名", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
            UI.Panel {
                flexDirection = "row",
                gap = 8,
                children = {
                    nameField,
                    UI.Button {
                        text = "随机",
                        variant = "secondary",
                        width = 84,
                        height = 48,
                        onClick = function()
                            nameField:SetValue(controller:RandomizeManagerName())
                        end,
                    },
                },
            },
            UI.Label {
                text = controller.managerNameError,
                minHeight = 16,
                fontSize = 11,
                fontColor = COLORS.coral,
                whiteSpace = "normal",
            },
            UI.Panel {
                flexDirection = "row",
                gap = 8,
                children = {
                    UI.Button {
                        text = "上一步",
                        variant = "secondary",
                        width = 96,
                        height = 48,
                        onClick = function() controller:GoTo("appearance") end,
                    },
                    UI.Button {
                        text = "下一步：创建公司",
                        variant = "primary",
                        flexGrow = 1,
                        height = 48,
                        onClick = function() controller:ConfirmManagerName(nameField:GetValue()) end,
                    },
                },
            },
        }),
    })
end

local function BuildCompany(controller)
    local draft = controller:GetDraft()
    local companyField = UI.TextField {
        value = draft.companyName,
        placeholder = "输入公司名称",
        maxLength = 16,
        flexGrow = 1,
        flexBasis = 0,
        height = 48,
        borderRadius = 14,
        onChange = function(_, value) controller:SetCompanyName(value) end,
    }
    return Root({
        Card({
            Header("步骤 3 / 3", "为你的公司命名", "公司名会显示在大厅、作品资料和排行榜中。"),
            StepDots(3),
            UI.Panel {
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 12,
                padding = 12,
                borderRadius = 16,
                backgroundColor = { 220, 246, 240, 255 },
                children = {
                    AvatarPortrait {
                        appearance = controller.characterEditor:GetCurrent(),
                        width = 56,
                        height = 56,
                        maskColor = { 220, 246, 240, 255 },
                    },
                    UI.Panel {
                        flexGrow = 1,
                        gap = 3,
                        children = {
                            UI.Label { text = "经纪人", fontSize = 11, fontColor = COLORS.mintText },
                            UI.Label {
                                text = draft.managerName,
                                fontSize = 16,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                                maxLines = 1,
                            },
                        },
                    },
                },
            },
            UI.Label { text = "公司名称", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
            UI.Panel {
                flexDirection = "row",
                gap = 8,
                children = {
                    companyField,
                    UI.Button {
                        text = "随机",
                        variant = "secondary",
                        width = 84,
                        height = 48,
                        onClick = function()
                            companyField:SetValue(controller:RandomizeCompanyName())
                        end,
                    },
                },
            },
            UI.Label {
                text = controller.companyNameError,
                minHeight = 16,
                fontSize = 11,
                fontColor = COLORS.coral,
                whiteSpace = "normal",
            },
            UI.Panel {
                flexDirection = "row",
                gap = 8,
                children = {
                    UI.Button {
                        text = "上一步",
                        variant = "secondary",
                        width = 96,
                        height = 48,
                        onClick = function() controller:GoTo("identity") end,
                    },
                    UI.Button {
                        text = "预览并确认",
                        variant = "primary",
                        flexGrow = 1,
                        height = 48,
                        onClick = function() controller:ConfirmCompanyName(companyField:GetValue()) end,
                    },
                },
            },
        }),
    })
end

local function BuildReview(controller)
    local draft = controller:GetDraft()
    return Root({
        Card({
            Header("最终确认", "准备好开业了吗？", "经纪人形象将自动成为你的排行榜头像。"),
            UI.Panel {
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 14,
                padding = 14,
                borderRadius = 16,
                backgroundColor = COLORS.hero,
                children = {
                    UI.Panel {
                        width = 96,
                        height = 96,
                        borderRadius = 48,
                        backgroundColor = { 255, 255, 255, 18 },
                        alignItems = "center",
                        justifyContent = "center",
                        children = {
                            AvatarPortrait {
                                appearance = controller.characterEditor:GetCurrent(),
                                width = 84,
                                height = 84,
                                maskColor = COLORS.hero,
                            },
                        },
                    },
                    UI.Panel {
                        flexGrow = 1,
                        gap = 6,
                        children = {
                            UI.Label { text = "即将开业", fontSize = 11, fontColor = COLORS.heroSub },
                            UI.Label {
                                text = draft.companyName,
                                fontSize = 18,
                                fontWeight = "bold",
                                fontColor = COLORS.white,
                                whiteSpace = "normal",
                            },
                            UI.Label {
                                text = "经纪人  ·  " .. draft.managerName,
                                fontSize = 12,
                                fontColor = COLORS.heroSub,
                                maxLines = 1,
                            },
                        },
                    },
                },
            },
            InfoRow("初始资金", "18 万", "lemon"),
            InfoRow("初始成员", "0 人", "muted"),
            UI.Panel {
                width = "100%",
                flexDirection = "row",
                gap = 8,
                children = {
                    UI.Button {
                        text = "改形象",
                        variant = "secondary",
                        flexGrow = 1,
                        flexBasis = 0,
                        height = 44,
                        fontSize = 12,
                        onClick = function() controller:GoTo("appearance") end,
                    },
                    UI.Button {
                        text = "改姓名",
                        variant = "secondary",
                        flexGrow = 1,
                        flexBasis = 0,
                        height = 44,
                        fontSize = 12,
                        onClick = function() controller:GoTo("identity") end,
                    },
                    UI.Button {
                        text = "改公司名",
                        variant = "secondary",
                        flexGrow = 1,
                        flexBasis = 0,
                        height = 44,
                        fontSize = 12,
                        onClick = function() controller:GoTo("company") end,
                    },
                },
            },
            UI.Button {
                text = "确认开业",
                variant = "primary",
                width = "100%",
                height = 54,
                fontSize = 16,
                onClick = function() controller:Commit() end,
            },
        }, { gap = 12, padding = 18 }),
    })
end

local function BuildError(controller)
    return Root({
        Card({
            Header("暂时无法保存资料", "先别关掉", "确认开业后才会写入存档，请重试保存。"),
            UI.Panel {
                width = "100%",
                padding = 12,
                borderRadius = 14,
                backgroundColor = COLORS.surfacePink,
                children = {
                    UI.Label {
                        text = controller.errorMessage,
                        fontSize = 12,
                        fontColor = COLORS.coral,
                        whiteSpace = "normal",
                    },
                },
            },
            UI.Button {
                text = "重试保存",
                variant = "primary",
                height = 48,
                onClick = function() controller:Commit() end,
            },
            UI.Button {
                text = "返回检查",
                variant = "secondary",
                height = 44,
                onClick = function() controller:GoTo("review") end,
            },
        }),
    })
end

function OnboardingUI.Build(controller)
    if controller.state == "appearance" then return BuildAppearance(controller) end
    if controller.state == "identity" then return BuildIdentity(controller) end
    if controller.state == "company" then return BuildCompany(controller) end
    if controller.state == "review" or controller.state == "committing" then return BuildReview(controller) end
    if controller.state == "error" then return BuildError(controller) end
    return BuildWelcome(controller)
end

return OnboardingUI
