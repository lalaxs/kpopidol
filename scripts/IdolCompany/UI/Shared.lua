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
    produceSeg = "library", -- team | tags | library | albums
    rankSeg = "stage", -- stage | variety | daily（活动页：舞台 / 综艺 / 日常活动）
    rankBoardSeg = "company", -- 办公室排行榜页签：company | groupHeat | fans
    musicChartSeg = "stark", -- 办公室音源榜平台页签：stark Mellow | wave Genius | echo Buzz
    musicChartTime = "realtime", -- 音源榜时间页签：realtime 实时 | daily 日榜 | weekly 周榜
    weiboSeg = "trend", -- trend | posts（网络社区页签）
    debugOpen = false,
    roomTab = "office",
    selectedPracticeRoomId = "practice_1",
    studioSubTab = "record", -- record | mv（制作室子页签：录音棚 / 摄影棚）
    studioRecordGroupId = nil,
    studioRecordSongId = nil,
    studioMvGroupId = nil,
    studioMvSongId = nil,
    assignStep = 1,
    assignMode = "member", -- member | group
    assignRoomId = "practice_1",
    assignIdolIds = {},
    assignGroupId = nil,
    assignTarget = "vocal",
    assignIntensity = "normal",
    assignHours = 2,
    assignMemberCards = {},
    assignReleaseId = nil,
    assignFocus = "people", -- people | purpose
    showWeekday = nil, -- 0-6 or nil=all
    createStep = 1,
    createMemberIds = {},
    createName = "",
    createStyle = "pure",
    createRoles = {},
    createMemberCards = {},
    createRoleDropdowns = {},
    createMemberHint = nil,
    createSubmitting = false,
    albumStep = 1,
    albumGroupId = nil,
    albumType = "single",
    albumTitleSongId = nil,
    albumBsides = {},
    albumTitle = "",
    albumPickSlot = nil,
    albumPickSongId = nil,
    releaseStep = 1,
    releaseGroupId = nil,
    releaseAlbumId = nil,
    releaseType = "single",
    releaseTitleSongId = nil,
    releaseBsides = {},
    releaseParts = {},
    releaseTitle = "",
    releaseWindowDays = 3,
    scheduleWeekOffset = 0,
    bookActivityId = nil,
    bookActivityScope = nil,
    bookActivityIdolIds = {},
    bookGroupId = nil,
    bookShowProgramId = nil,
    bookShowGroupId = nil,
    bookShowAlbumId = nil,
    bookShowSongId = nil,
    bookShowScope = nil, -- 综艺单人可选：group 整团 | member 单人
    bookShowMemberId = nil,
    bookWeekday = nil,
    bookSlotId = nil,
    toast = nil,
    toastUntil = 0,
    prodStep = 1,
    prodJump = nil,
    prodTitle = "",
    staffRecruitIndex = nil,
    staffRecruitError = nil,
    staffRecruitPool = nil,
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
    ui.createMemberCards = {}
    ui.createRoleDropdowns = {}
    ui.createMemberHint = nil
    ui.createSubmitting = false
end

function Shared.ResetAlbumWizard()
    ui.albumStep = 1
    ui.albumGroupId = nil
    ui.albumType = "single"
    ui.albumTitleSongId = nil
    ui.albumBsides = {}
    ui.albumTitle = ""
    ui.albumPickSlot = nil
    ui.albumPickSongId = nil
end

function Shared.ResetAssignWizard(opts)
    opts = opts or {}
    ui.assignStep = 1
    ui.assignMode = opts.mode or (opts.wholeGroup and "group" or "member")
    ui.assignRoomId = opts.roomId or "practice_1"
    ui.assignIdolIds = {}
    ui.assignGroupId = opts.groupId
    ui.assignTarget = opts.defaultTarget or "vocal"
    ui.assignIntensity = "normal"
    ui.assignHours = 2
    ui.assignMemberCards = {}
    ui.assignReleaseId = opts.releaseId
    ui.assignFocus = opts.focus or "people"
end

function Shared.ResetBookShowWizard()
    ui.bookShowProgramId = nil
    ui.bookShowGroupId = nil
    ui.bookShowAlbumId = nil
    ui.bookShowSongId = nil
    ui.bookShowScope = nil
    ui.bookShowMemberId = nil
end

function Shared.ResetReleaseWizard()
    ui.releaseStep = 1
    ui.releaseGroupId = nil
    ui.releaseAlbumId = nil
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

function Shared.SongHasMv(song)
    return song ~= nil and (song.hasMv == true or song.mvState == "ready")
end

-- 已录音 = 存在 recordedAt；library_idle 是已录音空闲状态的唯一载体，兼容旧档缺失 recordedAt
function Shared.SongIsRecorded(song)
    if not song then return false end
    if song.recordedAt then return true end
    return song.state == "library_idle"
end

-- 录音状态标签：已录音 / 录音中·倒计时 / 未录音（返回 文本, 颜色）
function Shared.SongRecordTag(song, now, COLORS)
    if not song then return "曲目缺失", COLORS.coral end
    if Shared.SongIsRecorded(song) then return "已录音", COLORS.mintText end
    if song.state == "recording" and song.recordEndsAt then
        local remain = math.max(0, song.recordEndsAt - now)
        return "录音中 · 剩 " .. Time.FormatDuration(remain), COLORS.hero
    end
    return "未录音", COLORS.coral
end

-- MV 状态标签：MV 已拍 / 拍摄中·倒计时 / 未拍 MV（返回 文本, 颜色）
function Shared.SongMvTag(song, now, COLORS)
    if not song then return "曲目缺失", COLORS.coral end
    if song.hasMv == true or song.mvState == "ready" then return "MV 已拍", COLORS.mintText end
    if song.mvState == "shooting" and song.mvEndsAt then
        local remain = math.max(0, song.mvEndsAt - now)
        return "拍摄中 · 剩 " .. Time.FormatDuration(remain), COLORS.hero
    end
    return "未拍 MV", COLORS.coral
end

function Shared.SongMvLabel(song)
    if not song then return "未拍 MV" end
    if song.hasMv == true or song.mvState == "ready" then return "MV 已就绪" end
    if song.mvState == "shooting" then return "MV 拍摄中" end
    return "未拍 MV"
end

function Shared.ReleaseChecklist(state, release)
    local DomainShared = require("IdolCompany.Domain.Shared")
    return DomainShared.ReleaseChecklist(state, release)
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
            pointerEvents = "auto",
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

-- ============================================================================
-- TagTip：词条说明弹层（移动端交互：点击词条出现，点击任意处关闭）
-- 通过 overlay 栈推到最顶，可覆盖在 Modal 之上
-- ============================================================================
local tipState_ = {
    visible = false,
    def = nil,
    anchor = nil,
    widget = nil,
}
local TipUI_ = nil
local TipWidgetClass_ = nil

local function TipGetUI()
    if not TipUI_ then
        TipUI_ = require("urhox-libs/UI/Core/UI")
    end
    return TipUI_
end

local function TipGetClass()
    if TipWidgetClass_ then return TipWidgetClass_ end
    local Widget = require("urhox-libs/UI/Core/Widget")
    local Theme = require("urhox-libs/UI/Core/Theme")
    ---@class TagTipWidget : Widget
    local cls = Widget:Extend("TagTipWidget")

    function cls:Init(props)
        props = props or {}
        Widget.Init(self, props)
    end

    function cls:Render(nvg)
        if not tipState_.visible or not tipState_.def then return end
        local UI = TipGetUI()
        UI.QueueOverlay(function(overlayNvg)
            cls:RenderTip(overlayNvg)
        end)
    end

    function cls:RenderTip(nvg)
        local UI = TipGetUI()
        local screenW = UI.GetWidth() or 390
        local screenH = UI.GetHeight() or 800
        local def = tipState_.def
        local anchor = tipState_.anchor

        local margin = 12
        local padX, padY = 14, 12
        local cardW = math.min(280, screenW - margin * 2)
        local contentW = cardW - padX * 2

        local titleFont = Theme.FontFace(nil, "bold")
        local titleSize = Theme.FontSize(14)
        local bodyFont = Theme.FontFace(nil, "normal")
        -- noTitle 隐藏标题行；fontSize 覆盖正文字号（粉丝构成等纯数据 tips 放大）
        local showTitle = def.noTitle ~= true and def.name ~= nil and def.name ~= ""
        local bodySize = def.fontSize or Theme.FontSize(11)

        -- 正文自动换行测量
        nvgFontFace(nvg, bodyFont)
        nvgFontSize(nvg, bodySize)
        nvgTextAlign(nvg, NVG_ALIGN_LEFT + NVG_ALIGN_TOP)
        local tb = nvgTextBoxBounds(nvg, 0, 0, contentW, def.tip)
        local bodyH = tb and (tb[4] - tb[2]) or bodySize
        local titleH = showTitle and (titleSize + 8) or 0
        local cardH = padY * 2 + titleH + bodyH

        -- 定位：优先标签上方，放不下翻到下方；无锚点时底部居中兜底
        local gap = 10
        local x, y
        if anchor and anchor.w and anchor.w > 0 then
            local anchorCX = anchor.x + anchor.w / 2
            local aboveY = anchor.y - cardH - gap
            local belowY = anchor.y + anchor.h + gap
            if aboveY >= margin then
                y = aboveY
            elseif belowY + cardH <= screenH - margin then
                y = belowY
            elseif anchor.y - margin >= screenH - margin - (anchor.y + anchor.h) then
                y = math.max(margin, aboveY)
            else
                y = math.min(screenH - margin - cardH, belowY)
            end
            x = math.max(margin, math.min(screenW - cardW - margin, anchorCX - cardW / 2))
        else
            x = margin
            y = math.max(8, screenH - cardH - margin)
        end

        -- 阴影
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y + 2, cardW, cardH, 16)
        nvgFillColor(nvg, nvgRGBA(0, 0, 0, 70))
        nvgFill(nvg)

        -- 卡片背景
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, x, y, cardW, cardH, 16)
        nvgFillColor(nvg, nvgRGBA(38, 34, 50, 255))
        nvgFill(nvg)

        -- 标题行：稀有标记 + 词条名（noTitle 时跳过）
        local tx = x + padX
        local ty = y + padY
        if showTitle then
            nvgFontFace(nvg, titleFont)
            nvgFontSize(nvg, titleSize)
            nvgTextAlign(nvg, NVG_ALIGN_LEFT + NVG_ALIGN_TOP)
            if def.rarity == "rare" then
                nvgFillColor(nvg, nvgRGBA(205, 195, 255, 255))
                nvgText(nvg, tx, ty, "稀 ")
                local bw = nvgTextBounds(nvg, 0, 0, "稀 ")
                tx = tx + (bw or 24)
            end
            nvgFillColor(nvg, nvgRGBA(255, 255, 255, 255))
            nvgText(nvg, tx, ty, def.name or "")
        end

        -- 正文
        nvgFontFace(nvg, bodyFont)
        nvgFontSize(nvg, bodySize)
        nvgFillColor(nvg, nvgRGBA(228, 224, 238, 255))
        nvgTextBox(nvg, x + padX, y + padY + titleH, contentW, def.tip, nil)
    end

    function cls:HitTest(x, y)
        return tipState_.visible
    end

    function cls:OnPointerDown(event)
        -- 关闭弹层后把本次点击重新分发给下层 widget，保证其它交互照常响应
        Shared.HideTagTip()
        local UI = TipGetUI()
        local scale = UI.GetScale() or 1
        -- 复用原 PointerEvent 对象（保留 IsPrimaryAction 等方法），
        -- 只把坐标恢复为屏幕像素，供 HandlePointerDown 重新换算后分发
        local ev = event or {}
        ev.x = (ev.x or 0) * scale
        ev.y = (ev.y or 0) * scale
        UI.HandlePointerDown(ev)
    end

    TipWidgetClass_ = cls
    return cls
end

--- 点击词条时在标签附近弹出说明弹层；再次点击任意处关闭。
--- anchor 为被点击标签的屏幕坐标 { x, y, w, h }（base pixels）。
function Shared.ShowTagTip(def, anchor)
    if not def or not def.tip or def.tip == "" then
        Shared.HideTagTip()
        return
    end
    tipState_.def = def
    tipState_.anchor = anchor
    if tipState_.visible then return end
    local UI = TipGetUI()
    local cls = TipGetClass()
    if not tipState_.widget then
        tipState_.widget = cls()
    end
    tipState_.visible = true
    local root = UI.GetRoot()
    local w = tipState_.widget
    if root then
        -- SetRoot 换根后旧 parent 已不在渲染树，先解除再挂到当前根
        if w.parent and w.parent ~= root then
            w.parent:RemoveChild(w)
        end
        if not w.parent then
            root:AddChild(w)
        end
    end
    UI.PushOverlay(w)
end

function Shared.HideTagTip()
    if not tipState_.visible then return end
    tipState_.visible = false
    local UI = TipGetUI()
    local w = tipState_.widget
    if w then
        if w.parent then w.parent:RemoveChild(w) end
        UI.PopOverlay(w)
    end
    tipState_.def = nil
    tipState_.anchor = nil
end

--- 制作歌曲词条胶囊：稀有浅紫底 + 「稀」标 + 名称 + 数量。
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
    elseif release.state == "published" then return "回归期"
    elseif release.state == "ended" then return "已结算"
    end
    return release.state or ""
end


return Shared
