--[[
  CharacterPage — 形象编辑页
]]

local CharacterPage = {}

---@param ctx table
function CharacterPage.Build(ctx)
    local UI = ctx.UI
    local COLORS = ctx.COLORS
    local editor = ctx.characterEditor
    local AvatarPortrait = ctx.AvatarPortrait
    local SetNotice = ctx.SetNotice
    local rebuild = ctx.Rebuild or function() end
    local editedIdol = ctx.editedIdol
    local isIdolAppearanceEdit = editedIdol ~= nil
    if isIdolAppearanceEdit then
        local currentIdol = ctx.simulation and ctx.simulation.state.idols[editedIdol.id]
        if currentIdol ~= editedIdol then
            editedIdol = currentIdol
        end
        isIdolAppearanceEdit = editedIdol ~= nil
    end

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
                    text = isIdolAppearanceEdit and "编辑成员外形" or "角色部件",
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
                        if isIdolAppearanceEdit and editedIdol.appearance then
                            editor:SetCurrent(editedIdol.appearance)
                            editor:SetCurrentName(editedIdol.name)
                        else
                            editor:NewCharacter()
                        end
                        rebuild()
                    end,
                },
            },
        },
    }

    if isIdolAppearanceEdit then
        table.insert(children, UI.Button {
            text = "应用到成员",
            variant = "success",
            onClick = function()
                local ok = ctx.RunCommand and ctx.RunCommand("UpdateIdolAppearance", {
                    idolId = editedIdol.id,
                    appearance = editor:GetCurrentCopy(),
                })
                if ok and ctx.FinishIdolAppearanceEdit then
                    ctx.FinishIdolAppearanceEdit()
                elseif ok then
                    noticeAndRebuild("已应用 " .. tostring(editedIdol.name) .. " 的新外形。")
                end
            end,
        })
        table.insert(children, UI.Button {
            text = "取消编辑",
            variant = "secondary",
            onClick = function()
                if ctx.FinishIdolAppearanceEdit then ctx.FinishIdolAppearanceEdit() end
            end,
        })
        return children
    end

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

return CharacterPage
