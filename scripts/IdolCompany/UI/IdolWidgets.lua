--[[
  统一偶像展示组件：
  - IdolCard：成员列表/选择入口
  - OpenIdolProfile：统一个人信息弹窗
]]

local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local CharacterEditor = require("IdolCompany.CharacterEditor")
local GenderMark = require("IdolCompany.UI.GenderMark")
local Time = require("IdolCompany.Core.Time")

local IdolWidgets = {}

local FormatNumber = Shared.FormatNumber

--- 偶像粉丝构成展示：路人/死忠；未同步拆分（候选阶段）时按初始比例估算
local function FanBreakdown(person)
    local casual, loyal = person.casualFans, person.loyalFans
    if casual == nil and loyal == nil then
        local total = math.max(0, tonumber(person.personalFans) or 0)
        loyal = math.floor(total * 0.3 + 0.5)
        casual = total - loyal
    end
    return casual or 0, loyal or 0
end
---@type fun(ctx: table, buttons: table)
local UI_Footer = Shared.UI_Footer
---@type fun(UI: table, COLORS: table, text: string, selected: boolean?)
local Chip = Shared.Chip

local function GenderLabel(gender)
    if gender == "M" or gender == "male" then return "男" end
    if gender == "F" or gender == "female" then return "女" end
    return tostring(gender or "-")
end

local function GenderBadge(person)
    return GenderMark {
        gender = person and person.gender,
        position = "absolute",
        left = 4,
        top = 4,
        width = 18,
        height = 18,
    }
end

local function AppearanceGender(gender)
    if gender == "M" or gender == "male" then return "male" end
    return "female"
end

local function StableAppearance(person)
    local identity = tostring(person.id or person.name or "练习生")
    local hash = 0
    for index = 1, #identity do
        hash = (hash * 31 + identity:byte(index)) % 2147483647
    end
    local function Pick(maximum)
        hash = (hash * 1103515245 + 12345) % 2147483647
        return hash % maximum + 1
    end
    return CharacterEditor.CreateRandomAppearance(person.name or "练习生", AppearanceGender(person.gender), Pick)
end

--- 确保偶像/候选人有可绘制形象；缺省时基于稳定身份生成，避免刷新后随机换脸。
function IdolWidgets.EnsureAppearance(person)
    if type(person) ~= "table" then
        return CharacterEditor.CreateDefaultAppearance("练习生")
    end
    if person.appearance then
        person.appearance = CharacterEditor.NormalizeAppearance(person.appearance)
        if person.name and (not person.appearance.name or person.appearance.name == "") then
            person.appearance.name = person.name
        end
        return person.appearance
    end
    local appearance = StableAppearance(person)
    person.appearance = appearance
    return appearance
end

function IdolWidgets.GroupName(sim, idol)
    if not idol or not idol.groupId or not sim then return "未入团" end
    local group = sim.state.groups[idol.groupId]
    return group and group.name or "未入团"
end

function IdolWidgets.StatusLabel(idol, sim)
    if sim and sim.GetIdolScheduleText then
        return sim:GetIdolScheduleText(idol)
    end
    local status = idol and idol.status or "idle"
    if status == "training" then return "练习中" end
    if status == "resting" then return "休息中" end
    if status == "producing" then return "制作中" end
    if status == "promoting" then return "活动中" end
    if status == "idle" then return "空闲" end
    return tostring(status)
end

--- 统一成员卡片：全身立绘 + 名字 + 所属团体（禁止长条列表 / 圆形头像裁切）
--- opts:
---   idol / candidate  数据源
---   sim               可选，用于解析团名
---   selected          选中态
---   subtitle          覆盖副文案（默认：已签约显示团体名，候选人显示曲风）
---   trailing          附加文案（日薪 / 状态等，可选）
---   badge             角标（已签约/已选 等）
---   onClick
function IdolWidgets.IdolCard(ctx, opts)
    opts = opts or {}
    local UI, COLORS = ctx.UI, ctx.COLORS
    local CharacterFigure = ctx.CharacterFigure
    local AvatarPortrait = ctx.AvatarPortrait
    local person = opts.idol or opts.candidate
    if not person then
        return UI.Label { text = "成员缺失", fontSize = 11, fontColor = COLORS.coral }
    end

    local appearance = IdolWidgets.EnsureAppearance(person)
    local selected = opts.selected == true
    local selectedBg = COLORS.chipSelected or { 255, 150, 172, 255 }
    local selectedBorder = COLORS.primaryPressed or COLORS.primary
    local cardBackground = selected and selectedBg or COLORS.surface
    local cardBorder = selected and selectedBorder or COLORS.line
    local cardBorderWidth = selected and 2 or 1
    local name = person.name or "未命名"
    local styleText = Catalogs.StyleLabel(person.style)
    local groupName = IdolWidgets.GroupName(opts.sim or ctx.simulation, person)
    local line2 = opts.subtitle
    if not line2 then
        if opts.candidate then
            line2 = styleText
        else
            line2 = groupName
        end
    end
    local line3 = opts.trailing
    local badge = opts.badge

    -- 卡片保持高度，立绘与名字整体上移：立绘区只包住缩小形象
    local figureAreaHeight = tonumber(opts.figureAreaHeight) or 96
    local figureWidth = tonumber(opts.figureWidth) or 72
    local figureHeight = tonumber(opts.figureHeight) or 88
    local figure = CharacterFigure and CharacterFigure {
        appearance = appearance,
        width = figureWidth,
        height = figureHeight,
        actionId = "idle",
    } or (AvatarPortrait and AvatarPortrait {
        appearance = appearance,
        width = 36,
        height = 36,
        maskColor = cardBackground,
    } or UI.Panel {
        width = 36, height = 36,
        backgroundColor = COLORS.chip,
        borderRadius = 18,
    })

    local kids = {
        UI.Panel {
            width = "100%",
            height = figureAreaHeight,
            alignItems = "center",
            justifyContent = "flex-start",
            children = { figure },
        },
        UI.Label {
            text = name,
            fontSize = 14,
            fontWeight = "bold",
            fontColor = COLORS.text,
            textAlign = "center",
            maxLines = 1,
        },
        UI.Label {
            text = line2 or "未入团",
            fontSize = 11,
            fontWeight = "bold",
            fontColor = (line2 == "未入团" or line2 == "空闲") and COLORS.caption or COLORS.mintText,
            textAlign = "center",
            maxLines = 1,
        },
    }
    if line3 and line3 ~= "" then
        table.insert(kids, UI.Label {
            text = line3,
            fontSize = 9,
            fontColor = COLORS.caption,
            textAlign = "center",
            maxLines = 1,
        })
    end
    if badge and badge ~= "" then
        table.insert(kids, Chip(UI, COLORS, badge, selected))
    end
    table.insert(kids, GenderBadge(person))
    -- 资质线：卡片底部一条档位色横条（资质品质决定成长上限，不同档位不同颜色）
    local qualityColor = COLORS.line
    local qDef = Catalogs.Quality(person.quality and person.quality.level)
    if qDef then
        qualityColor = qDef.color
    end
    table.insert(kids, UI.Panel {
        position = "absolute",
        bottom = 6,
        left = 8,
        right = 8,
        height = 4,
        borderRadius = 4,
        backgroundColor = qualityColor,
    })

    return UI.Panel {
        id = opts.id,
        position = "relative",
        flexGrow = 1,
        flexBasis = 0,
        minHeight = figureAreaHeight + 72,
        padding = { 4, 4, 10, 4 },
        gap = 2,
        alignItems = "center",
        justifyContent = "flex-start",
        backgroundColor = cardBackground,
        borderColor = cardBorder,
        borderWidth = cardBorderWidth,
        borderRadius = 12,
        boxShadow = ctx.PANEL_SHADOW,
        onClick = opts.onClick,
        children = kids,
    }
end

--- 将 IdolCard 列表排成网格（默认 3 列）
--- cards: IdolCard widget 数组
function IdolWidgets.IdolCardGrid(ctx, cards, columns)
    local UI = ctx.UI
    columns = columns or 3
    if type(cards) ~= "table" or #cards == 0 then
        return UI.Panel { children = {} }
    end
    local rows = {}
    local row = {}
    for index, card in ipairs(cards) do
        table.insert(row, card)
        if #row == columns or index == #cards then
            -- 末行不足时用空位撑齐，保持等宽
            while #row < columns do
                table.insert(row, UI.Panel { flexGrow = 1, flexBasis = 0 })
            end
            table.insert(rows, UI.Panel {
                flexDirection = "row",
                gap = 6,
                children = row,
            })
            row = {}
        end
    end
    return UI.Panel {
        gap = 6,
        children = rows,
    }
end

local Schema = require("IdolCompany.Data.Schema")

local PROFILE_STATS = {
    { id = "looks", label = "外貌", desc = "造型与上镜表现。影响杂志拍摄等造型活动、综艺/电台表现，也影响舞台吸粉。" },
    { id = "vocal", label = "演唱", desc = "唱功。打歌舞台的主唱表现核心，也占综艺/电台一定权重。" },
    { id = "dance", label = "舞蹈", desc = "舞技。舞蹈曲目的完成度基础，综艺/电台占比较小。" },
    { id = "stage", label = "台风", desc = "舞台气场。打歌完成度权重最高（45%），也影响预告片、见面会等活动检定。" },
    { id = "rap", label = "说唱", desc = "说唱。嘻哈曲目与说唱向舞台的表现属性。" },
    { id = "eq", label = "情商", desc = "情商。综艺/电台临场表现的重要属性，也影响社交更新等日常活动。" },
    { id = "iq", label = "智商", desc = "文化知识。综艺/电台接梗、点歌知识的来源。" },
    { id = "creative", label = "创作", desc = "创作力。综艺即兴与创作向表现的属性。" },
}

local PROFILE_CONDITIONS = {
    { id = "health", label = "健康", variant = "success" },
    { id = "mood", label = "心情", variant = "primary" },
    { id = "stamina", label = "体力", variant = "warning" },
}

local function StatInt(value)
    return math.floor(tonumber(value) or 0)
end

local GRADE_COLORS = {
    S = { 255, 90, 122, 255 },
    A = { 245, 158, 11, 255 },
    B = { 64, 196, 168, 255 },
    C = { 133, 158, 229, 255 },
    D = { 120, 112, 125, 255 },
    F = { 55, 48, 58, 255 },
}

local function ProfileStatTag(UI, COLORS, def, value, cap)
    local statValue = StatInt(value)
    local capInt = StatInt(cap)
    local grade = Schema.StatGrade(statValue)
    -- 点击属性弹出说明 tips，正文追加资质上限
    local tip = def.desc or ""
    if capInt > 0 then
        tip = tip .. "\n\n资质上限：" .. tostring(capInt)
    end
    return UI.Panel {
        width = "23.5%",
        minHeight = 48,
        position = "relative",
        padding = { 7, 5, 5, 5 },
        justifyContent = "center",
        alignItems = "flex-start",
        backgroundColor = COLORS.surfacePink,
        borderRadius = 12,
        onClick = tip ~= "" and function(self)
            -- 点击属性弹出说明 tips
            local layout = self and self:GetAbsoluteLayoutForHitTest() or nil
            Shared.ShowTagTip({ name = def.label, tip = tip }, layout or nil)
        end or nil,
        children = {
            UI.Panel {
                position = "relative",
                left = 12,
                flexDirection = "row",
                alignItems = "baseline",
                gap = 8,
                children = {
                    UI.Label { text = def.label, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                    UI.Label { text = tostring(statValue), fontSize = 14, fontWeight = "bold", fontColor = COLORS.dark, maxLines = 1 },
                },
            },
            UI.Panel {
                position = "absolute",
                top = -5,
                right = -3,
                width = 26,
                height = 26,
                justifyContent = "center",
                alignItems = "center",
                borderRadius = 13,
                backgroundColor = GRADE_COLORS[grade] or COLORS.primary,
                children = {
                    UI.Label { text = grade, fontSize = 15, fontWeight = "bold", fontColor = COLORS.white, textAlign = "center" },
                },
            },
        },
    }
end

local function ProfileConditionSummary(UI, COLORS, def, value, tipInfo)
    local progress = math.max(0, math.min(100, tonumber(value) or 0))
    local kids = {
        UI.Label { text = def.label, fontSize = 10, fontWeight = "bold", fontColor = COLORS.heroSub, maxLines = 1 },
        UI.Label { text = string.format("%.0f", progress), fontSize = 14, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
    }
    -- 心情受在榜热搜影响时：右侧红点感叹号，点击弹出说明 tips
    if tipInfo and tipInfo.tip and tipInfo.tip ~= "" then
        table.insert(kids, UI.Panel {
            width = 15,
            height = 15,
            borderRadius = 8,
            flexShrink = 0,
            alignItems = "center",
            justifyContent = "center",
            backgroundColor = COLORS.coral,
            onClick = function(self)
                local layout = self and self:GetAbsoluteLayoutForHitTest() or nil
                Shared.ShowTagTip(tipInfo, layout or nil)
            end,
            children = {
                UI.Label {
                    text = "!",
                    fontSize = 10,
                    fontWeight = "bold",
                    fontColor = COLORS.white,
                    textAlign = "center",
                    maxLines = 1,
                },
            },
        })
    end
    return UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        gap = 4,
        padding = { 3, 6 },
        borderRadius = 10,
        backgroundColor = COLORS.topbar,
        children = kids,
    }
end

local function FeatureTag(UI, COLORS, text, kind, tipInfo, colors)
    local isPersonality = kind == "personality"
    local bg = colors and colors.bg or (isPersonality and { 220, 246, 240, 255 } or COLORS.chip)
    local fg = colors and colors.fg or (isPersonality and COLORS.mintText or COLORS.lavenderText)
    return UI.Panel {
        padding = { 6, 12 },
        borderRadius = 999,
        backgroundColor = bg,
        onClick = tipInfo and function(self)
            -- 点击性格/特性标签弹出说明 tips
            local layout = self and self:GetAbsoluteLayoutForHitTest() or nil
            Shared.ShowTagTip(tipInfo, layout or nil)
        end or nil,
        children = {
            UI.Label {
                text = text,
                fontSize = 12,
                fontWeight = "bold",
                fontColor = fg,
                maxLines = 1,
            },
        },
    }
end

local function TraitsBlock(UI, COLORS, person)
    local tags = {}
    -- 资质品质标签（决定成长上限，放最前；按档位配色）
    local qDef = Catalogs.Quality(person.quality and person.quality.level)
    if qDef then
        table.insert(tags, FeatureTag(UI, COLORS, qDef.label, "quality",
            {
                name = qDef.label,
                tip = qDef.desc or "",
                quality = qDef.rank,
            },
            { bg = qDef.color, fg = { 255, 255, 255, 255 } }))
    end
    local pDef = Catalogs.Personality(person.personality)
    table.insert(tags, FeatureTag(UI, COLORS, Catalogs.PersonalityLabel(person.personality), "personality",
        pDef and pDef.desc ~= "" and {
            name = pDef.label,
            tip = pDef.desc or "",
        } or nil))
    for _, traitId in ipairs(person.traits or {}) do
        local tDef = Catalogs.Trait(traitId)
        table.insert(tags, FeatureTag(UI, COLORS, Catalogs.TraitLabel(traitId), "trait",
            tDef and tDef.desc ~= "" and {
                name = tDef.label,
                tip = tDef.desc or "",
                rarity = tDef.rare and "rare" or nil,
            } or nil))
    end
    return UI.Panel {
        flexDirection = "row",
        flexWrap = "wrap",
        justifyContent = "center",
        gap = 6,
        children = tags,
    }
end

function IdolWidgets.BuildProfileBody(ctx, person, extra)
    extra = extra or {}
    local UI, COLORS = ctx.UI, ctx.COLORS
    local CharacterFigure = ctx.CharacterFigure
    local AvatarPortrait = ctx.AvatarPortrait
    local sim = ctx.simulation
    if not person then
        return UI.Label { text = "成员不存在", fontSize = 12, fontColor = COLORS.coral }
    end

    -- 在榜个人趋势（心情变化来源）：有趋势时心情右侧出现红点感叹号，点击弹出 tips
    local trendTipInfo = nil
    if not extra.isCandidate and person.id then
        local trends = sim.GetIdolTrends and sim:GetIdolTrends(person.id) or {}
        if #trends > 0 then
            local lines = {}
            local net = 0
            for _, trend in ipairs(trends) do
                local per = trend.moodPerTick or 0
                net = net + per
                local sign = per >= 0 and "+" or ""
                lines[#lines + 1] = string.format("「%s」%s%.1f / 10分钟",
                    tostring(trend.text or ""), sign, per)
            end
            if #trends > 1 then
                local netSign = net >= 0 and "+" or ""
                lines[#lines + 1] = string.format("合计 %s%.1f / 10分钟", netSign, net)
            end
            trendTipInfo = {
                name = "心情变化",
                tip = table.concat(lines, "\n"),
            }
        end
    end

    local appearance = IdolWidgets.EnsureAppearance(person)
    local groupName = extra.groupName
    if not groupName and not extra.isCandidate then
        groupName = IdolWidgets.GroupName(sim, person)
    end
    local displayName = person.name or "未命名"
    if groupName and groupName ~= "未入团" then
        displayName = displayName .. "（" .. groupName .. "）"
    end
    local dailySalary = extra.dailySalary or person.dailySalary or 0

    local figure = CharacterFigure and CharacterFigure {
        appearance = appearance,
        width = 134,
        height = 180,
        actionId = "idle",
    } or (AvatarPortrait and AvatarPortrait {
        appearance = appearance,
        width = 103,
        height = 103,
    } or UI.Panel {
        width = 103, height = 103,
        backgroundColor = COLORS.chip,
        borderRadius = 52,
    })

    local statTags = {}
    for _, def in ipairs(PROFILE_STATS) do
        table.insert(statTags, ProfileStatTag(UI, COLORS, def, person.stats and person.stats[def.id], Schema.StatCap(person, def.id)))
    end

    local kids = {
        UI.Panel {
            position = "relative",
            minHeight = 238,
            padding = { 8, 10 },
            children = {
                UI.Panel {
                    position = "absolute",
                    top = 10,
                    left = 10,
                    right = 10,
                    flexDirection = "row",
                    justifyContent = "space-between",
                    alignItems = "flex-start",
                    children = {
                        UI.Panel {
                            gap = 5,
                            children = (function()
                                local result = {}
                                for _, def in ipairs(PROFILE_CONDITIONS) do
                                    local tipInfo = def.id == "mood" and trendTipInfo or nil
                                    table.insert(result, ProfileConditionSummary(UI, COLORS, def, person.condition and person.condition[def.id], tipInfo))
                                end
                                return result
                            end)(),
                        },
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 4,
                            padding = { 3, 6 },
                            borderRadius = 10,
                            backgroundColor = COLORS.mint,
                            children = {
                                UI.Label { text = "日薪", fontSize = 10, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
                                UI.Label { text = FormatNumber(dailySalary), fontSize = 14, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
                            },
                        },
                    },
                },
                UI.Panel {
                    alignItems = "center",
                    justifyContent = "center",
                    marginTop = 48,
                    gap = 3,
                    children = {
                        figure,
                        UI.Label {
                            text = displayName,
                            fontSize = 18,
                            fontWeight = "bold",
                            fontColor = COLORS.dark,
                            textAlign = "center",
                            maxLines = 1,
                        },
                        UI.Label {
                            text = FormatNumber(person.personalFans) .. " 粉丝",
                            fontSize = 15,
                            fontWeight = "bold",
                            fontColor = COLORS.mintText,
                            textAlign = "center",
                            pointerEvents = "auto", -- 标签默认不接收点击，粉丝数需可点
                            onClick = function(self)
                                -- 点击粉丝数弹出 tips：只显示粉丝构成数据（无标题、放大字号）
                                local casual, loyal = FanBreakdown(person)
                                local tipInfo = {
                                    noTitle = true,
                                    fontSize = 13,
                                    tip = string.format("路人 %s · 死忠 %s · 黑粉 %s",
                                        FormatNumber(casual), FormatNumber(loyal), FormatNumber(person.haters or 0)),
                                }
                                local layout = self and self:GetAbsoluteLayoutForHitTest() or nil
                                Shared.ShowTagTip(tipInfo, layout or nil)
                            end,
                        },
                        extra.isCandidate and UI.Panel { height = 0 } or UI.Label {
                            text = IdolWidgets.StatusLabel(person, sim),
                            fontSize = 11,
                            fontColor = COLORS.caption,
                            textAlign = "center",
                        },
                    },
                },
            },
        },
        TraitsBlock(UI, COLORS, person),
        UI.Panel {
            flexDirection = "row",
            flexWrap = "wrap",
            justifyContent = "space-between",
            gap = 7,
            children = statTags,
        },
    }

    local physicalHeight = graphics:GetHeight()
    local dpr = graphics:GetDPR()
    local logicalHeight = physicalHeight / dpr
    local profileContentHeight = math.max(420, math.floor(logicalHeight * 0.85 - 132))

    return UI.Panel {
        minHeight = profileContentHeight,
        flexDirection = "column",
        children = {
            UI.ScrollView {
                flexGrow = 1,
                flexBasis = 0,
                scrollY = true,
                gap = 16,
                padding = { 4, 2, 8, 2 },
                children = kids,
            },
        },
    }
end

--- 已签约偶像档案
function IdolWidgets.OpenIdolProfile(ctx, idolId)
    if not ctx.OpenModal then return end
    local sim = ctx.simulation
    local idol = sim and sim.state.idols[idolId]
    if not idol then
        if ctx.SetNotice then ctx.SetNotice("成员不存在") end
        return
    end

    local function fire()
        local latest = sim.state.idols[idolId]
        if not latest then
            if ctx.SetNotice then ctx.SetNotice("成员不存在") end
            return
        end
        local fireFee = Schema.CalcFireFee(latest)
        local submitting = false
        IdolWidgets.Confirm(
            ctx,
            "解雇 " .. (latest.name or ""),
            "确认解雇该练习生？将支付解雇补偿 " .. FormatNumber(fireFee) .. "，此操作不可撤销。",
            "确认解雇",
            function()
                if submitting then return end
                -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                submitting = Shared.SubmitCommand(ctx, "FireTrainee", { idolId = idolId }, function(success)
                    submitting = false
                    if success and ctx.CloseModal then ctx.CloseModal() end
                    if success and ctx.Rebuild then ctx.Rebuild() end
                end)
            end
        )
    end

    local function editAppearance()
        if ctx.BeginIdolAppearanceEdit then
            ctx.BeginIdolAppearanceEdit(idolId)
        end
    end

    local function profileAction(label, detail, variant, onClick)
        local actionColors = ctx.COLORS
        local isDanger = variant == "danger"
        local children = {
            ctx.UI.Label { text = label, fontSize = 12, fontWeight = "bold", fontColor = actionColors.white, textAlign = "center" },
        }
        if detail and detail ~= "" then
            table.insert(children, ctx.UI.Label {
                text = detail,
                fontSize = 9,
                fontColor = isDanger and actionColors.white or { 235, 255, 250, 255 },
                textAlign = "center",
            })
        end
        return ctx.UI.Panel {
            flexGrow = 1,
            minHeight = 56,
            padding = { 7, 10 },
            gap = 1,
            justifyContent = "center",
            alignItems = "center",
            borderRadius = 16,
            backgroundColor = isDanger and actionColors.coral or actionColors.mint,
            boxShadow = { { x = 0, y = 3, blur = 7, color = { 40, 20, 40, 32 } } },
            onClick = onClick,
            children = children,
        }
    end

    local modalColors = ctx.COLORS
    ctx.OpenModal({
        key = "idol_profile",
        title = "档案",
        modalSize = "fullscreen",
        contentPadding = { 8, 8, 8, 8 },
        contentGap = 10,
        footerPadding = { 8, 8, 8, 8 },
        headerHeight = 48,
        titleTextColor = modalColors.text,
        closeIconColor = modalColors.text,
        headerBorderWidth = 0,
        contentBgColor = modalColors.surface,
        footerBorderWidth = 0,
        body = function()
            local latest = sim.state.idols[idolId]
            return IdolWidgets.BuildProfileBody(ctx, latest)
        end,
        -- 关闭只用右上角 X，footer 仅放业务动作，禁止双关闭
        footer = function(close)
            local latest = sim.state.idols[idolId]
            local fireFee = Schema.CalcFireFee(latest)
            return ctx.UI.Panel {
                flexDirection = "row",
                gap = 8,
                padding = { 8, 0 },
                children = {
                    profileAction("改变外形", nil, "secondary", editAppearance),
                    profileAction("解雇", "补偿 " .. FormatNumber(fireFee), "danger", fire),
                },
            }
        end,
    })
end

--- 试镜候选人档案（footer 含签约）
function IdolWidgets.OpenCandidateProfile(ctx, card)
    if not ctx.OpenModal or not card or not card.candidate then return end
    local c = card.candidate
    local idx = card.index
    local modalColors = ctx.COLORS
    ctx.OpenModal({
        key = "audition_card",
        title = "档案",
        modalSize = "fullscreen",
        contentPadding = { 8, 8, 8, 8 },
        contentGap = 10,
        footerPadding = { 8, 8, 8, 8 },
        headerHeight = 48,
        headerBgColor = modalColors.surface,
        titleTextColor = modalColors.text,
        closeIconColor = modalColors.text,
        headerBorderWidth = 0,
        contentBgColor = modalColors.surface,
        footerBorderWidth = 0,
        body = function()
            return IdolWidgets.BuildProfileBody(ctx, c, {
                isCandidate = true,
                signingFee = card.signingFee,
                dailySalary = card.dailySalary,
            })
        end,
        footer = function(close)
            local submitting = false
            local signingFee = card.signingFee or c.signingFeePaid or 0
            return ctx.UI.Panel {
                padding = { 8, 0 },
                children = {
                    ctx.UI.Panel {
                        width = "100%",
                        height = 54,
                        justifyContent = "center",
                        alignItems = "center",
                        gap = 1,
                        borderRadius = 16,
                        backgroundColor = modalColors.primary,
                        onClick = function()
                            if submitting then return end
                            -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                            submitting = Shared.SubmitCommand(ctx, "SignTrainee", { cardIndex = idx }, function(success)
                                submitting = false
                                if success then close() end
                            end)
                        end,
                        children = {
                            ctx.UI.Label { text = "签约", fontSize = 12, fontWeight = "bold", fontColor = modalColors.white, textAlign = "center" },
                            ctx.UI.Label { text = FormatNumber(signingFee), fontSize = 10, fontWeight = "bold", fontColor = modalColors.white, textAlign = "center" },
                        },
                    },
                },
            }
        end,
    })
end

--- 确认弹窗：subtitle 作说明，body 不再重复
function IdolWidgets.Confirm(ctx, title, message, confirmText, onConfirm)
    if not ctx.OpenModal then return end
    ctx.OpenModal({
        key = "confirm",
        title = title,
        subtitle = message,
        body = function()
            return ctx.UI.Panel { height = 4 }
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "再想想", variant = "secondary", onClick = close },
                {
                    text = confirmText or "确认",
                    variant = "primary",
                    onClick = function()
                        close()
                        if onConfirm then onConfirm() end
                    end,
                },
            })
        end,
    })
end


function IdolWidgets.GroupCenterIdol(sim, group)
    if not sim or not group then return nil end
    local roles = group.roles or {}
    for _, idolId in ipairs(group.memberIds or {}) do
        local role = roles[idolId] or roles[tostring(idolId)]
        if role == "center" then
            return sim.state.idols[idolId]
        end
    end
    local firstId = group.memberIds and group.memberIds[1]
    return firstId and sim.state.idols[firstId] or nil
end

function IdolWidgets.GroupStatusText(sim, group, release)
    release = release or (sim and sim.GetActiveRelease and sim:GetActiveRelease(group.id)) or nil
    if release then
        if release.state == "preparing" then
            return string.format("发行筹备 %.0f%%", Shared.PrepAvg(release))
        elseif release.state == "published" then
            local remain = math.max(0, (release.windowEndsAt or sim.state.now) - sim.state.now)
            return "回归期 · 剩 " .. Time.FormatDuration(remain)
        end
    end
    return Shared.ReleaseStatusChip(release, group)
end

--- 与组合主界面列表同一套卡片：左文案 + 右侧 C 位立绘
function IdolWidgets.GroupCard(ctx, opts)
    opts = opts or {}
    local UI, COLORS = ctx.UI, ctx.COLORS
    local sim = opts.sim or ctx.simulation
    local group = opts.group
    if not group then
        return UI.Label { text = "组合缺失", fontSize = 11, fontColor = COLORS.coral }
    end
    local release = opts.release
    if release == nil and sim and sim.GetActiveRelease then
        release = sim:GetActiveRelease(group.id)
    end
    local selected = opts.selected == true
    -- 忙碌态（如成员已占用另一棚）：置灰、状态行显示 busyText、点击不响应
    local busyText = opts.busyText
    local statusText = busyText or IdolWidgets.GroupStatusText(sim, group, release)
    local statusActive = release ~= nil
    local centerIdol = IdolWidgets.GroupCenterIdol(sim, group)
    local figure = nil
    if centerIdol and ctx.CharacterFigure then
        figure = ctx.CharacterFigure {
            appearance = IdolWidgets.EnsureAppearance(centerIdol),
            width = 72,
            height = 96,
            actionId = "idle",
            pointerEvents = "none",
        }
    end
    return UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        padding = { 14, 16 },
        gap = 12,
        backgroundColor = busyText and COLORS.disabled
            or (selected and (COLORS.chipSelected or { 255, 150, 172, 255 }) or COLORS.surface),
        borderColor = busyText and COLORS.coral
            or (selected and (COLORS.primaryPressed or COLORS.primary) or COLORS.line),
        borderWidth = (selected or busyText) and 2 or 1,
        borderRadius = 16,
        boxShadow = ctx.PANEL_SHADOW,
        onClick = busyText and nil or opts.onClick,
        children = {
            UI.Panel {
                flexGrow = 1,
                gap = 8,
                children = {
                    UI.Label {
                        text = group.name,
                        fontSize = 18,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                        maxLines = 1,
                    },
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 6,
                        children = {
                            UI.Label {
                                id = "group_card_status_" .. tostring(group.id),
                                text = statusText,
                                fontSize = 11,
                                fontWeight = "bold",
                                fontColor = busyText and COLORS.coral
                                    or (statusActive and COLORS.primaryPressed or COLORS.caption),
                            },
                        },
                    },
                    UI.Panel {
                        flexDirection = "row",
                        flexWrap = "wrap",
                        gap = 6,
                        children = {
                            Chip(UI, COLORS, Shared.FormLabel(group.form), false),
                            Chip(UI, COLORS, Catalogs.StyleLabel(group.groupStyle), false),
                            Chip(UI, COLORS, tostring(#(group.memberIds or {})) .. " 人", false),
                        },
                    },
                    UI.Label {
                        id = "group_card_fans_" .. tostring(group.id),
                        text = "粉丝  " .. FormatNumber(group.groupFans),
                        fontSize = 13,
                        fontWeight = "bold",
                        fontColor = COLORS.mintText,
                    },
                },
            },
            UI.Panel {
                width = 76,
                height = 100,
                alignItems = "center",
                justifyContent = "flex-end",
                pointerEvents = "none",
                children = figure and { figure } or {},
            },
        },
    }
end


return IdolWidgets
