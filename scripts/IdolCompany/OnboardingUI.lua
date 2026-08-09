local UI = require("urhox-libs/UI")
local AvatarPortrait = require("IdolCompany.AvatarPortrait")

local OnboardingUI = {}

local COLORS = {
    primary = { 230, 113, 160, 255 },
    primaryPressed = { 194, 79, 126, 255 },
    dark = { 58, 56, 53, 255 },
    canvas = { 255, 239, 246, 255 },
    surface = { 255, 248, 251, 255 },
    surfacePink = { 246, 217, 229, 255 },
    mint = { 117, 205, 151, 255 },
    mintText = { 49, 93, 66, 255 },
    lemon = { 255, 202, 93, 255 },
    lemonText = { 117, 81, 29, 255 },
    coral = { 237, 137, 137, 255 },
    text = { 49, 46, 42, 255 },
    muted = { 92, 85, 73, 255 },
    caption = { 113, 102, 85, 255 },
}

local SHADOW = { { x = 3, y = 4, blur = 0, color = { 58, 56, 53, 110 } } }

local function Card(children, props)
    props = props or {}
    props.padding = props.padding or 16
    props.gap = props.gap or 10
    props.backgroundColor = props.backgroundColor or COLORS.surface
    props.borderColor = COLORS.dark
    props.borderWidth = 2
    props.boxShadow = SHADOW
    props.children = children
    return UI.Panel(props)
end

local function Header(step, title, subtitle)
    local children = {
        UI.Label { text = step or "LUMEN 娱乐", fontSize = 10, fontWeight = "bold", fontColor = COLORS.mintText },
        UI.Label { text = title, fontSize = 21, fontWeight = "bold", fontColor = COLORS.text, whiteSpace = "normal" },
    }
    if subtitle then
        table.insert(children, UI.Label { text = subtitle, fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" })
    end
    return UI.Panel { gap = 4, pointerEvents = "none", children = children }
end

local function Root(children, backgroundColor)
    return UI.Panel {
        width = "100%", height = "100%", padding = 14, justifyContent = "center",
        backgroundColor = backgroundColor or COLORS.canvas, children = children,
    }
end

local function BuildWelcome(controller)
    return Root({
        Card({
            UI.Label {
                text = "创建你的经纪人档案",
                fontSize = 26, fontWeight = "bold", fontColor = COLORS.text,
                textAlign = "center", whiteSpace = "normal",
            },
            UI.Label {
                text = "从设计自己的形象开始，创建专属经纪人档案，并为即将成立的娱乐公司命名。",
                fontSize = 15, fontColor = COLORS.muted,
                textAlign = "center", whiteSpace = "normal", lineHeight = 1.6,
            },
            UI.Label {
                text = "准备好后，就开始属于你的偶像经营之旅。",
                fontSize = 13, fontColor = COLORS.caption,
                textAlign = "center", whiteSpace = "normal",
            },
            UI.Panel {
                height = 72, justifyContent = "center", alignItems = "center",
                children = {
                    UI.Button {
                        text = "开始创建", variant = "primary",
                        width = 210, height = 54, fontSize = 14,
                        onClick = function() controller:StartNew() end,
                    },
                },
            },
        }, { gap = 16, padding = 22 }),
    })
end

local function BuildResume(controller)
    local draft = controller:GetDraft()
    local stepNames = { appearance = "经纪人捏脸", identity = "填写姓名", company = "公司命名", review = "最终确认" }
    return Root({
        Card({
            Header(nil, "欢迎回来", "检测到一份尚未完成的经纪人资料。"),
            UI.Panel { padding = 12, gap = 5, backgroundColor = COLORS.surfacePink, borderColor = COLORS.dark, borderWidth = 2, children = {
                UI.Label { text = "当前进度  ·  " .. (stepNames[draft.state] or "经纪人捏脸"), fontSize = 11, fontColor = COLORS.text },
                UI.Label { text = "经纪人  ·  " .. (draft.managerName ~= "" and draft.managerName or "尚未填写"), fontSize = 11, fontColor = COLORS.text },
                UI.Label { text = "公司  ·  " .. draft.companyName, fontSize = 11, fontColor = COLORS.text, whiteSpace = "normal" },
            } },
            UI.Button { text = "继续创建", variant = "primary", onClick = function() controller:Resume() end },
            UI.Button { text = "重新开始", variant = "danger", onClick = function() controller:DiscardAndRestart() end },
        }),
    })
end

local function BuildAppearance(controller)
    local editor = controller.characterEditor
    local categories = editor:GetCategories()
    local activeCategory = editor:GetCategory()
    local current = editor:GetCurrent()
    local activeOptions = categories[1].options
    for _, category in ipairs(categories) do
        if category.id == activeCategory then activeOptions = category.options break end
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

    local function GetOptionDisplayName(name)
        return tostring(name):gsub("^女偶像", ""):gsub("^男偶像", "")
    end

    local categoryButtons = {}
    for _, category in ipairs(categories) do
        if category.id ~= "gender" then
            table.insert(categoryButtons, UI.Button {
                text = category.label,
                variant = activeCategory == category.id and "primary" or "secondary",
                flexGrow = 1, flexBasis = 0, padding = 2, fontSize = 10, height = 42,
                onClick = function() controller:SetCategory(category.id) end,
            })
        end
    end

    local optionButtons = {}
    for _, option in ipairs(activeOptions) do
        if not option.gender or option.gender == current.gender then
            table.insert(optionButtons, UI.Button {
                text = GetOptionDisplayName(option.name),
                variant = current[activeCategory] == option.id and "primary" or "secondary",
                flexGrow = 1, flexBasis = 0, padding = 2, fontSize = 10, height = 42,
                onClick = function() controller:SetOption(option.id) end,
            })
        end
    end

    local colorButtons = {}
    for _, palette in ipairs(editor:GetPalette()) do
        table.insert(colorButtons, UI.Button {
            text = palette.name, flexGrow = 1, flexBasis = 0,
            height = 44, padding = 0, fontSize = 11,
            backgroundColor = palette.color, textColor = COLORS.dark,
            borderColor = COLORS.dark, borderWidth = 2,
            onClick = function() controller:SetColor(palette.color) end,
        })
    end

    local editorChildren = {
        UI.Panel { flexDirection = "row", gap = 8, children = {
            UI.Button {
                text = "女性", variant = current.gender == "female" and "primary" or "secondary",
                flexGrow = 1, flexBasis = 0, height = 46, fontSize = 12,
                onClick = function() controller:SetGender("female") end,
            },
            UI.Button {
                text = "男性", variant = current.gender == "male" and "primary" or "secondary",
                flexGrow = 1, flexBasis = 0, height = 46, fontSize = 12,
                onClick = function() controller:SetGender("male") end,
            },
        } },
        UI.Label { text = "选择部位", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
    }

    for _, row in ipairs(BuildButtonGrid(categoryButtons, 5, 4)) do
        table.insert(editorChildren, row)
    end
    table.insert(editorChildren, UI.Label {
        text = activeCategory == "skin" and "选择肤色" or "选择款式",
        fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
    })
    for _, row in ipairs(BuildButtonGrid(optionButtons, 5, 4, true)) do
        table.insert(editorChildren, row)
    end
    if activeCategory ~= "skin" then
        table.insert(editorChildren, UI.Label {
            text = "选择颜色", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text,
        })
        for _, row in ipairs(BuildButtonGrid(colorButtons, 3, 6)) do
            table.insert(editorChildren, row)
        end
    end

    local appearanceScrollView = UI.ScrollView {
        flexGrow = 1, flexBasis = 0, showScrollbar = true,
        gap = 8, paddingRight = 4, children = editorChildren,
        onScroll = function(_, _, scrollY)
            controller:SetAppearanceScrollY(scrollY)
        end,
    }
    appearanceScrollView.state.scrollY = controller:GetAppearanceScrollY()

    return UI.Panel {
        width = "100%", height = "100%", pointerEvents = "box-none",
        children = {
            UI.Panel {
                position = "absolute", top = 10, left = 12, right = 12,
                pointerEvents = "none", children = {
                    Header("步骤 1 / 3", "设计你的经纪人"),
                },
            },
            UI.Panel {
                position = "absolute", top = 88, left = 14,
                pointerEvents = "none", children = {
                    AvatarPortrait {
                        appearance = current, width = 58, height = 58,
                        maskColor = COLORS.canvas,
                    },
                },
            },
            UI.Panel {
                position = "absolute", left = 18, top = "38.2%",
                flexDirection = "row", gap = 6, children = {
                    UI.Button {
                        text = "随机形象", variant = "secondary",
                        width = 92, height = 34, padding = 4, fontSize = 10,
                        onClick = function() controller:RandomizeAppearance() end,
                    },
                    UI.Button {
                        text = "恢复默认", variant = "secondary",
                        width = 92, height = 34, padding = 4, fontSize = 10,
                        onClick = function() controller:ResetAppearance() end,
                    },
                },
            },
            UI.Panel {
                position = "absolute", left = 10, right = 10, top = "43%", bottom = 10,
                padding = 11, gap = 8, backgroundColor = COLORS.surface,
                borderColor = COLORS.dark, borderWidth = 2, boxShadow = SHADOW,
                overflow = "hidden", children = {
                    appearanceScrollView,
                    UI.Panel { flexDirection = "row", gap = 8, children = {
                        UI.Button {
                            text = "返回", variant = "secondary", width = 92, height = 46,
                            onClick = function() controller:DiscardAndRestart() end,
                        },
                        UI.Button {
                            text = "下一步", variant = "primary", flexGrow = 1, height = 46,
                            onClick = function() controller:GoTo("identity") end,
                        },
                    } },
                },
            },
        },
    }
end

local function BuildIdentity(controller)
    local draft = controller:GetDraft()
    local nameField = UI.TextField {
        value = draft.managerName, placeholder = "输入经纪人姓名", maxLength = 12,
        flexGrow = 1, flexBasis = 0, height = 44,
        onChange = function(_, value) controller:SetManagerName(value) end,
    }
    return Root({
        Card({
            Header("步骤 2 / 3", "你希望大家怎么称呼你？", "姓名会显示在个人资料和排行榜中。"),
            UI.Panel { alignItems = "center", children = {
                AvatarPortrait { appearance = controller.characterEditor:GetCurrent(), width = 92, height = 92, maskColor = COLORS.surface },
            } },
            UI.Label { text = "经纪人姓名", fontSize = 11, fontWeight = "bold", fontColor = COLORS.text },
            UI.Panel { flexDirection = "row", gap = 7, children = {
                nameField,
                UI.Button {
                    text = "随机", variant = "secondary", width = 82, height = 44,
                    onClick = function()
                        nameField:SetValue(controller:RandomizeManagerName())
                    end,
                },
            } },
            UI.Label { text = controller.managerNameError, minHeight = 16, fontSize = 9, fontColor = COLORS.coral, whiteSpace = "normal" },
            UI.Panel { flexDirection = "row", gap = 6, children = {
                UI.Button { text = "上一步", variant = "secondary", width = 84, onClick = function() controller:GoTo("appearance") end },
                UI.Button { text = "下一步：创建公司", variant = "primary", flexGrow = 1, onClick = function() controller:ConfirmManagerName(nameField:GetValue()) end },
            } },
        }),
    })
end

local function BuildCompany(controller)
    local draft = controller:GetDraft()
    local companyField = UI.TextField {
        value = draft.companyName, placeholder = "输入公司名称", maxLength = 16,
        flexGrow = 1, flexBasis = 0, height = 44,
        onChange = function(_, value) controller:SetCompanyName(value) end,
    }
    return Root({
        Card({
            Header("步骤 3 / 3", "为你的公司命名", "公司名会显示在大厅、作品资料和排行榜中。"),
            UI.Panel { padding = 12, backgroundColor = COLORS.mint, borderColor = COLORS.dark, borderWidth = 2, children = {
                UI.Label { text = "经纪人  ·  " .. draft.managerName, fontSize = 12, fontWeight = "bold", fontColor = COLORS.mintText },
            } },
            UI.Label { text = "公司名称", fontSize = 11, fontWeight = "bold", fontColor = COLORS.text },
            UI.Panel { flexDirection = "row", gap = 7, children = {
                companyField,
                UI.Button {
                    text = "随机", variant = "secondary", width = 82, height = 44,
                    onClick = function()
                        companyField:SetValue(controller:RandomizeCompanyName())
                    end,
                },
            } },
            UI.Label { text = controller.companyNameError, minHeight = 16, fontSize = 9, fontColor = COLORS.coral, whiteSpace = "normal" },
            UI.Panel { flexDirection = "row", gap = 6, children = {
                UI.Button { text = "上一步", variant = "secondary", width = 84, onClick = function() controller:GoTo("identity") end },
                UI.Button { text = "预览并确认", variant = "primary", flexGrow = 1, onClick = function() controller:ConfirmCompanyName(companyField:GetValue()) end },
            } },
        }),
    })
end

local function BuildReview(controller)
    local draft = controller:GetDraft()
    local infoFontSize = 13
    local infoColor = COLORS.text

    return Root({
        Card({
            Header("最终确认", "准备好开业了吗？", "经纪人形象将自动成为你的排行榜头像。"),
            UI.Panel {
                flexDirection = "row", alignItems = "center", gap = 14,
                padding = 14, backgroundColor = COLORS.lemon,
                borderColor = COLORS.dark, borderWidth = 2, children = {
                    AvatarPortrait {
                        appearance = controller.characterEditor:GetCurrent(),
                        width = 88, height = 88, maskColor = COLORS.lemon,
                    },
                    UI.Panel { flexGrow = 1, gap = 7, children = {
                        UI.Label {
                            text = "经纪人  ·  " .. draft.managerName,
                            fontSize = infoFontSize, fontWeight = "bold",
                            fontColor = infoColor, whiteSpace = "normal", textAlign = "left",
                        },
                        UI.Label {
                            text = "公司名称  ·  " .. draft.companyName,
                            fontSize = infoFontSize, fontWeight = "bold",
                            fontColor = infoColor, whiteSpace = "normal", textAlign = "left",
                        },
                        UI.Label {
                            text = "初始资金  ·  18 万",
                            fontSize = infoFontSize, fontWeight = "bold",
                            fontColor = infoColor, textAlign = "left",
                        },
                        UI.Label {
                            text = "初始成员  ·  0",
                            fontSize = infoFontSize, fontWeight = "bold",
                            fontColor = infoColor, textAlign = "left",
                        },
                    } },
                },
            },
            UI.Panel { width = "100%", flexDirection = "row", gap = 6, children = {
                UI.Button {
                    text = "修改形象", variant = "secondary",
                    flexGrow = 1, flexBasis = 0, height = 44, fontSize = 11,
                    onClick = function() controller:GoTo("appearance") end,
                },
                UI.Button {
                    text = "修改姓名", variant = "secondary",
                    flexGrow = 1, flexBasis = 0, height = 44, fontSize = 11,
                    onClick = function() controller:GoTo("identity") end,
                },
                UI.Button {
                    text = "修改公司名", variant = "secondary",
                    flexGrow = 1, flexBasis = 0, height = 44, fontSize = 11,
                    onClick = function() controller:GoTo("company") end,
                },
            } },
            UI.Panel { width = "100%", height = 76, alignItems = "center", justifyContent = "center", children = {
                UI.Button {
                    text = "确认开业", variant = "primary",
                    width = 220, height = 56, fontSize = 15,
                    onClick = function() controller:Commit() end,
                },
            } },
        }, { gap = 12, padding = 18 }),
    })
end

local function BuildError(controller)
    return Root({
        Card({
            Header(nil, "暂时无法保存资料", "你的捏脸和输入内容仍保留在创建草稿中。"),
            UI.Label { text = controller.errorMessage, fontSize = 10, fontColor = COLORS.coral, whiteSpace = "normal" },
            UI.Button { text = "重试保存", variant = "primary", onClick = function() controller:Commit() end },
            UI.Button { text = "返回检查", variant = "secondary", onClick = function() controller:GoTo("review") end },
        }),
    })
end

function OnboardingUI.Build(controller)
    if controller.state == "resume" then return BuildResume(controller) end
    if controller.state == "appearance" then return BuildAppearance(controller) end
    if controller.state == "identity" then return BuildIdentity(controller) end
    if controller.state == "company" then return BuildCompany(controller) end
    if controller.state == "review" or controller.state == "committing" then return BuildReview(controller) end
    if controller.state == "error" then return BuildError(controller) end
    return BuildWelcome(controller)
end

return OnboardingUI
