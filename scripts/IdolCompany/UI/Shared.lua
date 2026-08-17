--[[
  UI shared state & widgets for IDOL LAB pages
]]

local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")

local Shared = {}

-- 跨帧 UI 状态（Build 会重建控件树，状态放这里）
Shared.ui = {
    groupsView = "list", -- list | detail
    selectedGroupId = nil,
    produceSeg = "library", -- team | tags | library
    rankSeg = "fans", -- fans | stage | promo
    debugOpen = false,
    roomTab = "office",
    selectedPracticeRoomId = "practice_1",
    showWeekday = nil, -- 0-6 or nil=all
    createStep = 1,
    createMemberIds = {},
    createName = "",
    createStyle = "pure",
    createRoles = {},
    releaseStep = 1,
    releaseGroupId = nil,
    releaseType = "single",
    releaseTitleSongId = nil,
    releaseBsides = {},
    releaseParts = {},
    releaseTitle = "",
    releaseWindowDays = 3,
    toast = nil,
    toastUntil = 0,
    prodStep = 1,
    prodJump = nil,
    prodTitle = "",
    prodPreset = "genre",
    prodComposerKind = "staff",
    prodLyricistKind = "staff",
}

local ui = Shared.ui

function Shared.GetUI()
    return ui
end

function Shared.ResetCreateWizard()
    ui.createStep = 1
    ui.createMemberIds = {}
    ui.createName = ""
    ui.createStyle = "pure"
    ui.createRoles = {}
end

function Shared.ResetReleaseWizard()
    ui.releaseStep = 1
    ui.releaseGroupId = nil
    ui.releaseType = "single"
    ui.releaseTitleSongId = nil
    ui.releaseBsides = {}
    ui.releaseParts = {}
    ui.releaseTitle = ""
    ui.releaseWindowDays = 3
end

function Shared.FormatNumber(value)
    value = tonumber(value) or 0
    local abs = math.abs(value)
    if abs >= 10000 then return string.format("%.1f万", value / 10000) end
    return tostring(MathUtil.Round(value))
end

function Shared.FormLabel(form)
    if form == "solo" then return "Solo"
    elseif form == "girl" then return "女团"
    elseif form == "boy" then return "男团"
    elseif form == "mixed" then return "混团"
    end
    return tostring(form or "")
end

function Shared.PrepAvg(release)
    if not release or not release.prep then return 0 end
    return ((release.prep.vocal or 0) + (release.prep.dance or 0)) / 2
end

function Shared.TraitText(traits)
    local labels = {}
    for _, id in ipairs(traits or {}) do
        table.insert(labels, Catalogs.TraitLabel(id))
    end
    return #labels > 0 and table.concat(labels, "、") or "无"
end

function Shared.PersonalityText(person)
    if type(person) == "string" then
        return Catalogs.PersonalityLabel(person)
    end
    return Catalogs.PersonalityLabel(person and person.personality)
end

function Shared.EqualParts(memberIds)
    local parts = {}
    local n = #memberIds
    if n == 0 then return parts end
    local base = math.floor(100 / n)
    local remain = 100 - base * n
    for index, idolId in ipairs(memberIds) do
        parts[idolId] = base + (index <= remain and 1 or 0)
    end
    return parts
end

function Shared.PartsSum(parts)
    local sum = 0
    for _, v in pairs(parts or {}) do sum = sum + (tonumber(v) or 0) end
    return sum
end

--- 一体式分段页签：浅色底槽 + 选中项深色圆角块
function Shared.SegmentedTabs(UI, COLORS, items, currentId, onChange)
    local kids = {}
    for _, item in ipairs(items or {}) do
        local selected = currentId == item.id
        local id = item.id
        table.insert(kids, UI.Panel {
            flexGrow = 1,
            flexBasis = 0,
            height = 36,
            alignItems = "center",
            justifyContent = "center",
            backgroundColor = selected and (COLORS.tabSelected or COLORS.hero) or { 0, 0, 0, 0 },
            borderRadius = 18,
            onClick = function()
                if onChange then onChange(id) end
            end,
            children = {
                UI.Label {
                    text = item.label,
                    fontSize = 13,
                    fontWeight = "bold",
                    fontColor = selected and COLORS.white or COLORS.text,
                    textAlign = "center",
                    maxLines = 1,
                },
            },
        })
    end
    return UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        padding = 4,
        gap = 0,
        backgroundColor = COLORS.disabled,
        borderColor = COLORS.line,
        borderWidth = 1,
        borderRadius = 22,
        children = kids,
    }
end

function Shared.Chip(UI, COLORS, text, selected)
    return UI.Panel {
        padding = { 4, 8 },
        backgroundColor = selected and COLORS.primary or COLORS.chip,
        borderColor = selected and COLORS.primaryPressed or COLORS.line,
        borderWidth = 1,
        children = {
            UI.Label {
                text = text,
                fontSize = 9,
                fontWeight = "bold",
                fontColor = selected and COLORS.white or COLORS.text,
                maxLines = 1,
            },
        },
    }
end

--- 制作歌曲词条胶囊：稀有浅紫底 + 「稀」标 + 名称 + 数量
function Shared.TagChip(UI, COLORS, item, opts)
    opts = opts or {}
    local count = item and item.count
    local rare = item and item.rarity == "rare"
    local selected = opts.selected == true
    local bg = COLORS.disabled
    if selected then
        bg = COLORS.hero
    elseif rare then
        bg = { 232, 226, 255, 255 }
    end
    return UI.Panel {
        height = 32,
        padding = { 0, 10 },
        justifyContent = "center",
        alignItems = "center",
        flexShrink = 0,
        borderRadius = 999,
        backgroundColor = bg,
        onClick = opts.onClick,
        children = {
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                gap = 4,
                children = {
                    UI.Label {
                        text = rare and "稀" or "",
                        fontSize = 8,
                        fontColor = selected and COLORS.white or COLORS.lavenderText,
                    },
                    UI.Label {
                        text = (item and item.name) or "",
                        fontSize = 12,
                        fontWeight = "bold",
                        fontColor = selected and COLORS.white or COLORS.text,
                        maxLines = 1,
                    },
                    UI.Label {
                        text = count and tostring(count) or "",
                        fontSize = 10,
                        fontColor = selected and { 220, 214, 226, 255 } or COLORS.caption,
                        maxLines = 1,
                    },
                },
            },
        },
    }
end

function Shared.TagChipRow(UI, chips)
    return UI.Panel {
        flexDirection = "row",
        flexWrap = "wrap",
        alignItems = "flex-start",
        alignContent = "flex-start",
        gap = 8,
        children = chips,
    }
end

function Shared.Hero(UI, COLORS, PANEL_SHADOW, title, subtitle, ctaText, onCta)
    local kids = {
        UI.Label { text = title, fontSize = 18, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
    }
    if subtitle and subtitle ~= "" then
        table.insert(kids, UI.Label { text = subtitle, fontSize = 10, fontColor = COLORS.heroSub, whiteSpace = "normal" })
    end
    if ctaText and onCta then
        table.insert(kids, UI.Button {
            text = ctaText,
            variant = "primary",
            height = 44,
            fontSize = 12,
            onClick = onCta,
        })
    end
    return UI.Panel {
        padding = 14,
        gap = 8,
        backgroundColor = COLORS.hero,
        borderColor = COLORS.line,
        borderWidth = 1,
        boxShadow = PANEL_SHADOW,
        children = kids,
    }
end

function Shared.CtaButton(UI, text, onClick, disabled)
    return UI.Button {
        text = text,
        variant = "primary",
        height = 48,
        fontSize = 13,
        disabled = disabled == true,
        onClick = onClick,
    }
end

function Shared.GhostButton(UI, text, onClick, disabled)
    return UI.Button {
        text = text,
        variant = "secondary",
        height = 40,
        fontSize = 11,
        disabled = disabled == true,
        onClick = onClick,
    }
end

function Shared.SectionLead(UI, COLORS, title, lead)
    return UI.Panel {
        gap = 2,
        children = {
            UI.Label { text = title, fontSize = 18, fontWeight = "bold", fontColor = COLORS.text },
            UI.Label { text = lead, fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal" },
        },
    }
end

function Shared.ProgressRow(UI, COLORS, label, value)
    value = MathUtil.Clamp(tonumber(value) or 0, 0, 100)
    return UI.Panel {
        gap = 4,
        children = {
            UI.Label { text = label .. "  " .. string.format("%.0f%%", value), fontSize = 11, fontWeight = "bold", fontColor = COLORS.text },
            UI.ProgressBar {
                value = value / 100,
                max = 1,
                height = 12,
                variant = "primary",
                showLabel = false,
                backgroundColor = COLORS.disabled,
                borderColor = COLORS.line,
                borderWidth = 1,
            },
        },
    }
end

function Shared.UI_Footer(ctx, buttons)
    local UI = ctx.UI
    local kids = {}
    for _, btn in ipairs(buttons or {}) do
        table.insert(kids, UI.Button {
            text = btn.text,
            variant = btn.variant or "secondary",
            flexGrow = 1,
            height = 44,
            fontSize = 12,
            disabled = btn.disabled == true,
            onClick = btn.onClick,
        })
    end
    return UI.Panel {
        flexDirection = "row",
        gap = 8,
        padding = { 8, 0 },
        children = kids,
    }
end

function Shared.GetGroup(sim, groupId)
    return groupId and sim.state.groups[groupId] or nil
end

function Shared.MemberNames(sim, group)
    local names = {}
    for _, idolId in ipairs(group.memberIds or {}) do
        local idol = sim.state.idols[idolId]
        if idol then table.insert(names, idol.name) end
    end
    return names
end

function Shared.ReleaseStatusChip(release, group)
    if not release then
        return group.debuted and "可回归" or "可出道"
    end
    if release.state == "preparing" then return "发行筹备"
    elseif release.state == "published" then return "宣发中"
    elseif release.state == "ended" then return "已结算"
    end
    return release.state or ""
end


return Shared
