--[[
  ProduceWizard — 制作新曲三步向导（词条 / 班底 / 开制）
]]

local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Schema = require("IdolCompany.Data.Schema")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
local UILib = require("urhox-libs/UI")

local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local UI_Footer = Shared.UI_Footer
local TagChip = Shared.TagChip

local Wizard = {}

local STEPS = {
    { id = 1, title = "1 词条", sub = "曲风主题情绪质感" },
    { id = 2, title = "2 班底", sub = "制作人与创作者" },
    { id = 3, title = "3 开制", sub = "投入与预览" },
}

local JUMPS = {
    { id = "genre", label = "曲风", step = 1 },
    { id = "theme", label = "主题", step = 1 },
    { id = "mood", label = "情绪", step = 1 },
    { id = "texture", label = "质感", step = 1 },
    { id = "producer", label = "制作人", step = 2 },
    { id = "composer", label = "创作者·作曲", step = 2 },
    { id = "lyricist", label = "创作者·作词", step = 2 },
}

local AXIS_CATALOG = {
    genre = Catalogs.GENRE_TAGS,
    theme = Catalogs.THEME_TAGS,
    mood = Catalogs.MOOD_TAGS,
    texture = Catalogs.TEXTURE_TAGS,
}

local AXIS_TITLE = {
    genre = "曲风",
    theme = "主题",
    mood = "情绪",
    texture = "质感",
}

local AXIS_STATE = {
    genre = "prodGenreId",
    theme = "prodThemeId",
    mood = "prodMoodId",
    texture = "prodTextureId",
}

local function ModalScreenHeight()
    local screenH = (UILib.GetHeight and UILib.GetHeight()) or 800
    if type(screenH) ~= "number" or screenH < 200 then
        screenH = 800
    end
    return screenH
end

-- 介于半屏与铺满之间：比当前高一截，但不顶到标题栏。
-- 仅用于「选择制作人/创作者」子弹窗（md 尺寸）。
local function ModalBodyHeight()
    return math.max(380, math.min(560, math.floor(ModalScreenHeight() * 0.64)))
end

-- 制作向导滚动区可视高度：fullscreen 弹窗壳上限为 90% 屏高，
-- 从中扣除标题栏(48)/页脚(64)/内容内边距(18)/步骤头+摘要条+间距(~152)。
-- 直接用满 90% 上限（此前额外压低 20%，导致第 3 步曲名区被裁进滚动区）。
local WIZARD_VIEWPORT_CHROME = 282

local function WizardViewportHeight()
    local fill = math.floor(ModalScreenHeight() * 0.9) - WIZARD_VIEWPORT_CHROME
    return math.max(300, math.min(940, fill))
end

-- 当前向导的滚动区域实例，用于点击词条刷新内容后恢复滚动位置
local currentScroll_ = nil

local function EnableDragScroll(scroll)
    if not scroll then return scroll end
    function scroll:OnPanStart(event)
        if not self.props.scrollX and not self.props.scrollY then
            return false
        end
        if self.CancelSnap_ then self:CancelSnap_() end
        if UILib.CancelPointer then
            UILib.CancelPointer(event.pointerId, event.pointerType)
        end
        self.state.isDragging = true
        self.dragStartScrollX_ = self.state.scrollX
        self.dragStartScrollY_ = self.state.scrollY
        self.state.velocityX = 0
        self.state.velocityY = 0
        print("[PRODUCE] scroll drag start", event.pointerType, self.state.scrollY)
        return true
    end
    -- RefreshModal 会重建滚动区域，等布局完成后（contentHeight_ 有值）再恢复刷新前的滚动位置
    local origUpdate = scroll.Update
    function scroll:Update(dt)
        if origUpdate then origUpdate(self, dt) end
        if self.pendingRestoreY_ ~= nil and (self.contentHeight_ or 0) > 0 then
            local y = self.pendingRestoreY_
            self.pendingRestoreY_ = nil
            self:SetScroll(0, y)
        end
    end
    return scroll
end

local function FindTag(list, id)
    if not id then return nil end
    for _, item in ipairs(list or {}) do
        if item.id == id then return item end
    end
    return nil
end

local function FirstAvailableTagId(tags, axis)
    local bucket = tags and tags[axis]
    if type(bucket) ~= "table" then return nil end
    for _, item in ipairs(bucket) do
        if axis == "mood" or (item.count or 0) > 0 then
            return item.id
        end
    end
    return nil
end

local function TagName(axis, id)
    local def = FindTag(AXIS_CATALOG[axis], id)
    return def and def.name or nil
end

local function StaffByJob(sim, job)
    local list = {}
    for _, staff in pairs(sim.state.staff or {}) do
        if staff.job == job then table.insert(list, staff) end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function CreativeIdols(sim, excludeId)
    local list = {}
    for _, idol in pairs(sim.state.idols or {}) do
        local creative = idol.stats and idol.stats.creative or 0
        if creative >= 55 then
            table.insert(list, idol)
        end
    end
    table.sort(list, function(a, b)
        local ca = a.stats and a.stats.creative or 0
        local cb = b.stats and b.stats.creative or 0
        if ca == cb then return a.name < b.name end
        return ca > cb
    end)
    return list
end

local function SeatName(sim, kind, id)
    if not id then return nil end
    if kind == "idol" then
        local idol = sim.state.idols[id]
        return idol and idol.name or nil
    end
    local staff = sim.state.staff[id]
    return staff and staff.name or nil
end

local function EnsureDefaults(sim)
    local tags = sim.state.tags or {}
    ui.prodStep = ui.prodStep or 1
    -- 默认基础企划（T2）：高级制作应是玩家显式选择，而非默认体验（默认 T5 会让开局随手做歌就到 C）
    ui.prodTier = ui.prodTier or 2
    -- T5/T6 按公司等级解锁：会话内残留的选中档位若已被锁，回退基础档
    local curCompanyLevel = sim.state.company and sim.state.company.level or 1
    local curTierDef = Catalogs.PRODUCTION_TIERS[ui.prodTier]
    if curTierDef and (curTierDef.unlockLevel or 1) > curCompanyLevel then
        ui.prodTier = 2
    end
    ui.prodPreset = ui.prodPreset or "genre"
    ui.prodComposerKind = ui.prodComposerKind or "staff"
    ui.prodLyricistKind = ui.prodLyricistKind or "staff"
    -- 已选词条若已用尽/失效，自动回退到首个可用词条（未解锁情绪保持 nil）
    local function PickUsable(axis)
        local current = ui[AXIS_STATE[axis]]
        local item = current and Schema.FindTag(tags, axis, current)
        if item and (axis == "mood" or (item.count or 0) > 0) then
            return current
        end
        return FirstAvailableTagId(tags, axis)
    end
    ui.prodGenreId = PickUsable("genre")
    ui.prodThemeId = PickUsable("theme")
    ui.prodTextureId = PickUsable("texture")
    ui.prodMoodId = PickUsable("mood")
    if not ui.prodTitle or ui.prodTitle == "" then
        ui.prodTitle = Catalogs.SONG_TITLES[math.random(1, #Catalogs.SONG_TITLES)]
    end
end

local function JumpTo(axis)
    for _, jump in ipairs(JUMPS) do
        if jump.id == axis then
            ui.prodStep = jump.step
            ui.prodJump = axis
            return
        end
    end
end

local function ChipText(UI, COLORS, text, selected)
    return UI.Panel {
        height = 26,
        padding = { 0, 10 },
        justifyContent = "center",
        alignItems = "center",
        flexShrink = 0,
        borderRadius = 999,
        backgroundColor = { 255, 255, 255, 22 },
        children = {
            UI.Label {
                text = text,
                fontSize = 10,
                fontWeight = "bold",
                fontColor = selected and COLORS.white or { 220, 214, 226, 255 },
                maxLines = 1,
            },
        },
    }
end

local function WizardHeader(UI, COLORS, step, ctx)
    local tabs = {}
    for _, item in ipairs(STEPS) do
        local active = step == item.id
        table.insert(tabs, UI.Panel {
            flexGrow = 1,
            padding = { 8, 6 },
            gap = 2,
            alignItems = "center",
            borderRadius = 14,
            backgroundColor = active and COLORS.surface or { 246, 242, 246, 255 },
            borderColor = active and COLORS.line or { 0, 0, 0, 0 },
            borderWidth = active and 1 or 0,
            onClick = function()
                ui.prodStep = item.id
                if ctx and ctx.RefreshModal then ctx.RefreshModal() end
            end,
            children = {
                UI.Label {
                    text = item.title,
                    fontSize = 12,
                    fontWeight = "bold",
                    fontColor = active and COLORS.text or COLORS.caption,
                    textAlign = "center",
                },
                UI.Label {
                    text = item.sub,
                    fontSize = 9,
                    fontColor = COLORS.caption,
                    textAlign = "center",
                    maxLines = 1,
                },
            },
        })
    end
    return UI.Panel {
        gap = 8,
        children = {
            UI.Label { text = string.format("第 %d / 3 步", step), fontSize = 11, fontColor = COLORS.caption },
            UI.Panel { flexDirection = "row", gap = 8, children = tabs },
        },
    }
end

local function SummaryBar(UI, COLORS, sim)
    local chips = {}
    local function add(axis, id, extra)
        local name = TagName(axis, id)
        if not name then return end
        table.insert(chips, ChipText(UI, COLORS, extra and (extra .. " · " .. name) or name, ui.prodJump == axis))
    end
    add("genre", ui.prodGenreId)
    add("theme", ui.prodThemeId)
    add("mood", ui.prodMoodId)
    add("texture", ui.prodTextureId)
    local producerName = SeatName(sim, "staff", ui.prodProducerId)
    if producerName then table.insert(chips, ChipText(UI, COLORS, producerName, ui.prodJump == "producer")) end
    local composerName = SeatName(sim, ui.prodComposerKind, ui.prodComposerId)
    if composerName then table.insert(chips, ChipText(UI, COLORS, composerName, ui.prodJump == "composer")) end
    local lyricistName = SeatName(sim, ui.prodLyricistKind, ui.prodLyricistId)
    if lyricistName then table.insert(chips, ChipText(UI, COLORS, lyricistName, ui.prodJump == "lyricist")) end
    if #chips == 0 then
        for _, jump in ipairs(JUMPS) do
            table.insert(chips, ChipText(UI, COLORS, jump.label, ui.prodJump == jump.id or (not ui.prodJump and jump.id == "genre")))
        end
    end
    return UI.Panel {
        height = 46,
        padding = { 10, 10 },
        borderRadius = 16,
        backgroundColor = COLORS.hero,
        overflow = "hidden",
        children = {
            UI.ScrollView {
                flexGrow = 1,
                scrollX = true,
                scrollY = false,
                showScrollbar = false,
                children = {
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        flexWrap = "nowrap",
                        gap = 6,
                        children = chips,
                    },
                },
            },
        },
    }
end

local function AxisSection(UI, COLORS, sim, axis, ctx)
    -- 已拥有词条（NormalizeTagInventory 保证 count ≥ 0；mood 无次数概念）
    local owned = {}
    for _, item in ipairs((sim.state.tags and sim.state.tags[axis]) or {}) do
        owned[item.id] = item
    end
    local chips = {}
    local CHIP_H, CHIP_GAP, CHIP_PAD_X = 32, 8, 20
    local function ChipWidth(name, count, rare)
        local textW = 0
        local Theme = UILib.Theme
        local function measure(text, pt)
            text = text or ""
            local px = (Theme and Theme.FontSize) and Theme.FontSize(pt) or pt
            if UILib.MeasureTextWidth then
                local w = UILib.MeasureTextWidth(text, px)
                if w and w > 0 then return w end
            end
            local chars = 0
            for _ in string.gmatch(text, "[%z\1-\127\194-\244][\128-\191]*") do
                chars = chars + 1
            end
            return chars * pt
        end
        if rare then
            textW = textW + measure("稀", 8) + 4
        end
        textW = textW + measure(name or "", 12)
        if count then
            textW = textW + 4 + measure(tostring(count), 10)
        end
        return math.max(56, math.ceil(textW + CHIP_PAD_X))
    end
    for _, def in ipairs(AXIS_CATALOG[axis] or {}) do
        local item = owned[def.id]
        local locked = item == nil
        local exhausted = (not locked) and axis ~= "mood" and (item.count or 0) <= 0
        local selectable = not locked and not exhausted
        local selected = selectable and ui[AXIS_STATE[axis]] == def.id
        local chipName = locked and "未解锁" or def.name
        local chipCount = (not locked and axis ~= "mood") and item.count or nil

        -- 点击弹出的说明：未解锁 / 次数用尽给引导文案，可用词条展示词条说明
        local tipDef = def
        if locked then
            if axis == "mood" then
                local info = ctx.simulation and ctx.simulation.GetMoodUnlockInfo
                    and ctx.simulation:GetMoodUnlockInfo({ moodId = def.id }) or nil
                tipDef = {
                    name = def.name,
                    tip = string.format("公司等级达到 Lv.%d 后，消耗资金 ¥%s 解锁。",
                        def.unlockLevel or 1, FormatNumber(def.unlockFee or 0)),
                }
                -- 等级已达标：tips 内直接提供解锁按钮
                if info and info.levelOk and not info.unlocked then
                    tipDef.action = {
                        label = string.format("¥%s 解锁", FormatNumber(info.fee)),
                        disabled = not info.canAfford,
                        onClick = function()
                            if not info.canAfford then
                                if ctx.SetNotice then
                                    ctx.SetNotice(string.format("资金不足：解锁需 ¥%s", FormatNumber(info.fee)))
                                end
                                return
                            end
                            -- RunCommand 联机下异步返回，执行结果走 onCompleted 回调；
                            -- 命令响应先于状态快照，等本地状态同步后再刷新 modal
                            ctx.RunCommand("UnlockMood", { moodId = def.id }, function(ok, message)
                                if ok then
                                    Shared.HideTagTip()
                                    Shared.AfterCondition(function()
                                        local bucket = sim.state and sim.state.tags and sim.state.tags.mood
                                        if type(bucket) ~= "table" then return false end
                                        for _, item in ipairs(bucket) do
                                            if item.id == def.id then return true end
                                        end
                                        return false
                                    end, function()
                                        if ctx.RefreshModal then ctx.RefreshModal() end
                                    end, 2)
                                else
                                    if ctx.SetNotice then ctx.SetNotice(message or "解锁失败") end
                                end
                            end)
                        end,
                    }
                end
            else
                tipDef = { name = def.name, tip = "通过消耗灵感发现新词条" }
            end
        elseif exhausted then
            tipDef = {
                name = def.name,
                rarity = def.rarity,
                tip = "该词条次数已用尽，消耗灵感可再次发现。",
            }
        end

        local chip = TagChip(UI, COLORS, {
            id = def.id,
            name = chipName,
            count = chipCount,
            rarity = def.rarity or (item and item.rarity) or nil,
            tip = def.tip,
        }, {
            selected = selected,
            locked = locked,
            exhausted = exhausted,
            onClick = function(widget)
                local l = widget and widget:GetAbsoluteLayoutForHitTest()
                Shared.ShowTagTip(tipDef, l or nil)
                if locked or exhausted then return end
                ui[AXIS_STATE[axis]] = def.id
                ui.prodJump = axis
                -- 刷新会重建滚动区域，先记录当前位置，刷新后恢复
                if currentScroll_ and currentScroll_.state then
                    ui.prodScrollY = currentScroll_.state.scrollY or 0
                end
                if ctx and ctx.RefreshModal then ctx.RefreshModal() end
            end,
        })
        chip.props = chip.props or {}
        chip.props.width = ChipWidth(chipName, chipCount, (def.rarity or (item and item.rarity)) == "rare" and not locked)
        chip.props.flexShrink = 0
        chip.props.height = CHIP_H
        table.insert(chips, chip)
    end
    if #chips == 0 then
        table.insert(chips, UI.Label { text = "暂无库存，请先发现词条。", fontSize = 11, fontColor = COLORS.caption })
    end
    -- 按文字宽度自动排行，避免 3 列均分导致短词条很松、长词条提前换行。
    local rowWidth = math.max(220, math.floor(((UILib.GetWidth and UILib.GetWidth()) or 390) * 0.90) - 48)
    local rows, current, used = {}, {}, 0
    for _, chip in ipairs(chips) do
        local w = (chip.props and chip.props.width) or 80
        local nextUsed = (#current == 0) and w or (used + CHIP_GAP + w)
        if #current > 0 and nextUsed > rowWidth then
            table.insert(rows, UI.Panel {
                flexDirection = "row",
                flexWrap = "nowrap",
                alignItems = "center",
                gap = CHIP_GAP,
                height = CHIP_H,
                children = current,
            })
            current, used = { chip }, w
        else
            table.insert(current, chip)
            used = nextUsed
        end
    end
    if #current > 0 then
        table.insert(rows, UI.Panel {
            flexDirection = "row",
            flexWrap = "nowrap",
            alignItems = "center",
            gap = CHIP_GAP,
            height = CHIP_H,
            children = current,
        })
    end
    -- 选中词条不再在面板下方展示说明，点击词条会弹出 tips
    local kids = {
        UI.Label { text = AXIS_TITLE[axis], fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
        UI.Panel { gap = CHIP_GAP, children = rows },
    }
    return UI.Panel {
        padding = 12,
        gap = 8,
        borderRadius = 16,
        backgroundColor = COLORS.surface,
        borderColor = COLORS.line,
        borderWidth = 1,
        children = kids,
    }
end

local SEAT_CARD_HEIGHT = 168
local SEAT_CARD_BG = { 244, 240, 244, 255 }

local function EmptySeat(UI, COLORS, title, hint, onClick)
    return UI.Panel {
        flexGrow = 1,
        flexBasis = 0,
        height = SEAT_CARD_HEIGHT,
        padding = 12,
        gap = 8,
        alignItems = "center",
        justifyContent = "center",
        borderRadius = 16,
        backgroundColor = SEAT_CARD_BG,
        borderWidth = 0,
        onClick = onClick,
        children = {
            UI.Label { text = title, fontSize = 12, fontColor = COLORS.caption, textAlign = "center" },
            UI.Panel {
                width = 44, height = 44,
                borderRadius = 12,
                alignItems = "center",
                justifyContent = "center",
                backgroundColor = { 255, 255, 255, 180 },
                children = {
                    UI.Label { text = "+", fontSize = 22, fontColor = COLORS.caption },
                },
            },
            UI.Label { text = "点击选择", fontSize = 12, fontWeight = "bold", fontColor = COLORS.text },
            UI.Label { text = hint, fontSize = 10, fontColor = COLORS.caption, textAlign = "center", maxLines = 2 },
        },
    }
end

local function FilledSeat(UI, COLORS, title, person, jobLabel, onClick)
    return UI.Panel {
        flexGrow = 1,
        flexBasis = 0,
        height = SEAT_CARD_HEIGHT,
        padding = 12,
        gap = 6,
        alignItems = "center",
        justifyContent = "center",
        borderRadius = 16,
        backgroundColor = SEAT_CARD_BG,
        borderWidth = 0,
        onClick = onClick,
        children = {
            UI.Label { text = title, fontSize = 12, fontColor = COLORS.caption, textAlign = "center" },
            UI.Label { text = person.name, fontSize = 14, fontWeight = "bold", fontColor = COLORS.text, textAlign = "center", maxLines = 1 },
            UI.Label { text = jobLabel or "", fontSize = 10, fontColor = COLORS.mintText, textAlign = "center" },
        },
    }
end

local function TakenIdolId(role)
    if role == "composer" and ui.prodLyricistKind == "idol" then return ui.prodLyricistId end
    if role == "lyricist" and ui.prodComposerKind == "idol" then return ui.prodComposerId end
    return nil
end

local function AttrGrade(value)
    return Schema.StatGrade(value)
end

local function StaffChip(UI, COLORS, text, tone)
    local filled = tone == "style" or tone == "attr"
    local bg = COLORS.dark
    local fg = COLORS.white
    local border = COLORS.dark
    if tone == "style" then
        bg = COLORS.primary
        border = COLORS.primaryPressed
    elseif not filled then
        bg = COLORS.chip
        fg = COLORS.text
        border = COLORS.line
    end
    return UI.Panel {
        padding = { 4, 8 },
        backgroundColor = bg,
        borderColor = border,
        borderWidth = 1,
        borderRadius = 8,
        children = {
            UI.Label {
                text = text,
                fontSize = 11,
                fontWeight = "bold",
                fontColor = fg,
                maxLines = 1,
            },
        },
    }
end

local function PickCard(UI, COLORS, opts)
    opts = opts or {}
    local selected = opts.selected == true
    local disabled = opts.disabled == true
    local titleRow = {
        UI.Label {
            text = opts.title or "",
            fontSize = 14,
            fontWeight = "bold",
            fontColor = disabled and COLORS.caption or COLORS.text,
            maxLines = 1,
        },
    }
    if opts.badge then
        table.insert(titleRow, UI.Panel {
            padding = { 2, 8 },
            borderRadius = 999,
            backgroundColor = COLORS.primary,
            children = {
                UI.Label {
                    text = opts.badge,
                    fontSize = 10,
                    fontWeight = "bold",
                    fontColor = COLORS.white,
                    maxLines = 1,
                },
            },
        })
    end
    local infoKids = {
        UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 6,
            children = titleRow,
        },
    }
    if opts.chips then
        table.insert(infoKids, UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 6,
            children = opts.chips,
        })
    end
    for _, line in ipairs(opts.lines or {}) do
        table.insert(infoKids, UI.Label {
            text = line,
            fontSize = 11,
            fontColor = COLORS.caption,
            maxLines = 1,
        })
    end
    local row = {}
    if opts.portrait then
        table.insert(row, opts.portrait)
    end
    table.insert(row, UI.Panel {
        flexGrow = 1,
        flexBasis = 0,
        gap = 3,
        justifyContent = "center",
        children = infoKids,
    })
    return UI.Panel {
        width = "100%",
        minHeight = opts.portrait and 88 or 72,
        padding = { 10, 12 },
        flexDirection = "row",
        alignItems = "center",
        gap = 12,
        borderRadius = 14,
        backgroundColor = disabled and COLORS.disabled or (selected and COLORS.chip or { 248, 244, 248, 255 }),
        borderWidth = selected and 2 or 0,
        borderColor = selected and COLORS.primary or COLORS.line,
        onClick = disabled and nil or opts.onClick,
        children = row,
    }
end

local function OpenSeatPicker(ctx, role)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local staffJob = role == "producer" and "producer" or (role == "composer" and "composer" or "lyricist")
    local allowIdol = role ~= "producer"
    local title = role == "producer" and "选择制作人" or (role == "composer" and "选择创作者 · 作曲" or "选择创作者 · 作词")
    local draft = ui.prodSeatDraft or {}
    if draft.role ~= role then
        if role == "producer" then
            draft = { role = role, kind = "staff", id = ui.prodProducerId }
        elseif role == "composer" then
            draft = { role = role, kind = ui.prodComposerKind or "staff", id = ui.prodComposerId }
        else
            draft = { role = role, kind = ui.prodLyricistKind or "staff", id = ui.prodLyricistId }
        end
        ui.prodSeatDraft = draft
    end

    local function selectDraft(kind, id)
        ui.prodSeatDraft = { role = role, kind = kind, id = id }
        if ctx.RefreshModal then ctx.RefreshModal() end
    end

    local function confirmDraft(close)
        local picked = ui.prodSeatDraft
        if not picked or not picked.id then return end
        if role == "producer" then
            ui.prodProducerId = picked.id
        elseif role == "composer" then
            ui.prodComposerId = picked.id
            ui.prodComposerKind = picked.kind
        else
            ui.prodLyricistId = picked.id
            ui.prodLyricistKind = picked.kind
        end
        ui.prodSeatDraft = nil
        if close then close() end
        Wizard.Open(ctx)
    end

    ctx.OpenModal({
        key = "produce_seat_" .. role,
        title = title,
        modalSize = "md",
        body = function()
            draft = ui.prodSeatDraft or draft
            local kids = {
                UI.Label {
                    text = allowIdol and "先点选人员，再在下方确认。" or "制作人席仅限员工。先点选，再确认。",
                    fontSize = 11,
                    fontColor = COLORS.caption,
                    whiteSpace = "normal",
                },
            }
            table.insert(kids, UI.Label { text = "员工", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
            local staffList = StaffByJob(sim, staffJob)
            if #staffList == 0 then
                table.insert(kids, UI.Label { text = "没有对应职位的空闲员工。", fontSize = 11, fontColor = COLORS.caption })
            end
            for _, staff in ipairs(staffList) do
                local busy = Schema.IsStaffBusy(staff, sim.state.now)
                local attrKey = role == "composer" and "melody" or (role == "lyricist" and "lyric" or "arrange")
                staff.attrs = Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
                local selected = draft.kind == "staff" and draft.id == staff.id
                table.insert(kids, PickCard(UI, COLORS, {
                    title = staff.name,
                    badge = Catalogs.StyleLabel(staff.style),
                    lines = {
                        (Catalogs.STAFF_JOBS[staff.job] and Catalogs.STAFF_JOBS[staff.job].label or "员工")
                            .. " · Lv" .. tostring(staff.level or 1),
                    },
                    chips = {
                        StaffChip(UI, COLORS, string.format("编曲 %s", AttrGrade(staff.attrs.arrange)), "attr"),
                        StaffChip(UI, COLORS, string.format("旋律 %s", AttrGrade(staff.attrs.melody)), "attr"),
                        StaffChip(UI, COLORS, string.format("歌词 %s", AttrGrade(staff.attrs.lyric)), "attr"),
                    },
                    disabled = busy,
                    selected = selected,
                    onClick = function() selectDraft("staff", staff.id) end,
                }))
            end
            if allowIdol then
                table.insert(kids, UI.Label { text = "创作者 · 偶像", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text })
                local taken = TakenIdolId(role)
                local idols = CreativeIdols(sim)
                if #idols == 0 then
                    table.insert(kids, UI.Label { text = "没有创作≥55 的签约偶像。", fontSize = 11, fontColor = COLORS.caption })
                end
                for _, idol in ipairs(idols) do
                    local creative = MathUtil.Round(idol.stats and idol.stats.creative or 0)
                    local blocked = (taken and taken == idol.id) or idol.busySongId ~= nil
                    local selected = draft.kind == "idol" and draft.id == idol.id
                    local appearance = IdolWidgets.EnsureAppearance(idol)
                    local portrait = ctx.AvatarPortrait and ctx.AvatarPortrait {
                        appearance = appearance,
                        width = 64,
                        height = 64,
                        maskColor = blocked and COLORS.disabled or (selected and COLORS.chip or { 248, 244, 248, 255 }),
                    } or UI.Panel { width = 64, height = 64, borderRadius = 32, backgroundColor = COLORS.chip }
                    table.insert(kids, PickCard(UI, COLORS, {
                        title = idol.name,
                        lines = {
                            "创作 " .. tostring(creative),
                        },
                        portrait = portrait,
                        disabled = blocked,
                        selected = selected,
                        onClick = function() selectDraft("idol", idol.id) end,
                    }))
                end
            end
            return EnableDragScroll(UI.ScrollView {
                height = ModalBodyHeight(),
                flexGrow = 1,
                flexBasis = 0,
                scrollY = true,
                scrollX = false,
                showScrollbar = true,
                bounces = true,
                gap = 8,
                children = kids,
            })
        end,
        footer = function(close)
            return UI_Footer(ctx, {
                { text = "返回", variant = "secondary", onClick = function()
                    ui.prodSeatDraft = nil
                    close()
                    Wizard.Open(ctx)
                end },
                { text = "确认", variant = "primary", disabled = not (ui.prodSeatDraft and ui.prodSeatDraft.id), onClick = function()
                    confirmDraft(close)
                end },
            })
        end,
    })
end

local function RecommendCrew(sim)
    local function bestStaff(job)
        local picked, score = nil, -1
        for _, staff in ipairs(StaffByJob(sim, job)) do
            if not Schema.IsStaffBusy(staff, sim.state.now) then
                local value = Schema.StaffAttrValue(staff, job == "composer" and "melody" or (job == "lyricist" and "lyric" or "arrange"))
                if value > score then
                    picked, score = staff, value
                end
            end
        end
        return picked
    end
    local producer = bestStaff("producer")
    local composer = bestStaff("composer")
    local lyricist = bestStaff("lyricist")
    if producer then ui.prodProducerId = producer.id end
    if composer then
        ui.prodComposerId = composer.id
        ui.prodComposerKind = "staff"
    end
    if lyricist then
        ui.prodLyricistId = lyricist.id
        ui.prodLyricistKind = "staff"
    end
end

local function RandomTitle()
    ui.prodTitle = Catalogs.SONG_TITLES[math.random(1, #Catalogs.SONG_TITLES)]
end

local function PerformanceValues(sim)
    local genre = FindTag(Catalogs.GENRE_TAGS, ui.prodGenreId) or Catalogs.GENRE_TAGS[1]
    local preset = ui.prodPreset or "genre"
    if preset == "vocal" then return 70, 20, 10 end
    if preset == "dance" then return 25, 60, 15 end
    if preset == "rap" then return 20, 25, 55 end
    if preset == "balanced" then return 40, 35, 25 end
    return genre.vocal or 45, genre.dance or 35, genre.rap or 20
end

local function PerfBar(UI, COLORS, label, value)
    local progress = UI.ProgressBar {
        value = MathUtil.Clamp(value, 0, 100),
        max = 100,
        height = 10,
        flexGrow = 1,
        variant = "primary",
        showLabel = false,
        backgroundColor = COLORS.disabled,
        fillColor = COLORS.primary,
        borderWidth = 0,
        borderRadius = 999,
    }
    local percent = UI.Label {
        text = tostring(MathUtil.Round(value)) .. "%",
        fontSize = 11,
        fontColor = COLORS.caption,
        width = 36,
    }
    local bar = UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        children = {
            UI.Label { text = label, fontSize = 12, fontWeight = "bold", fontColor = COLORS.text, width = 22 },
            progress,
            percent,
        },
    }
    bar._progress = progress
    bar._percent = percent
    function bar:SetPerf(nextValue)
        nextValue = MathUtil.Clamp(nextValue, 0, 100)
        if self._progress then
            if self._progress.SetValue then
                self._progress:SetValue(nextValue)
            elseif self._progress.props then
                self._progress.props.value = nextValue
            end
        end
        if self._percent and self._percent.SetText then
            self._percent:SetText(tostring(MathUtil.Round(nextValue)) .. "%")
        end
    end
    return bar
end

local function BuildStepTags(UI, COLORS, sim, ctx)
    return {
        AxisSection(UI, COLORS, sim, "genre", ctx),
        AxisSection(UI, COLORS, sim, "theme", ctx),
        AxisSection(UI, COLORS, sim, "mood", ctx),
        AxisSection(UI, COLORS, sim, "texture", ctx),
    }
end

local function BuildStepCrew(UI, COLORS, sim, ctx)
    local producer = ui.prodProducerId and sim.state.staff[ui.prodProducerId]
    local composer = ui.prodComposerKind == "idol"
        and sim.state.idols[ui.prodComposerId]
        or sim.state.staff[ui.prodComposerId]
    local lyricist = ui.prodLyricistKind == "idol"
        and sim.state.idols[ui.prodLyricistId]
        or sim.state.staff[ui.prodLyricistId]

    -- 班底点评：选中班底对当前词条组合的搭配反馈。
    -- 单张底图卡承载全部条目；语气即信号（涌现=效果很好/未命中=一般般吧/打架=不太对劲）。
    -- 随向导在数据（座位/词条）变化时重建，无定时刷新；未选座位不显示。
    local commentRows = {}
    local function addCommentRow(person, job, staffStyle)
        if not person then return end
        local line = Catalogs.CrewSeatComment(job, staffStyle,
            ui.prodGenreId, ui.prodThemeId, ui.prodMoodId, ui.prodTextureId, person.id)
        if not line then return end
        table.insert(commentRows, UI.Panel {
            flexDirection = "row",
            gap = 4,
            alignItems = "flex-start",
            children = {
                UI.Label { text = person.name, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, maxLines = 1 },
                UI.Label { text = "：" .. line, fontSize = 13, fontColor = COLORS.text, whiteSpace = "normal", flexGrow = 1 },
            },
        })
    end
    addCommentRow(producer, "producer", producer and producer.style or nil)
    addCommentRow(composer, "composer", (composer and ui.prodComposerKind ~= "idol") and composer.style or nil)
    addCommentRow(lyricist, "lyricist", (lyricist and ui.prodLyricistKind ~= "idol") and lyricist.style or nil)

    local kids = {
        UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            children = {
                UI.Label { text = "班底配置", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text, flexGrow = 1 },
                UI.Button {
                    text = "推荐人员",
                    variant = "primary",
                    height = 32,
                    fontSize = 11,
                    width = 88,
                    borderWidth = 0,
                    borderRadius = 999,
                    backgroundColor = COLORS.mint,
                    onClick = function()
                        RecommendCrew(sim)
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                },
            },
        },
        UI.Panel {
            flexDirection = "row",
            gap = 8,
            children = {
                producer and FilledSeat(UI, COLORS, "制作人", producer, Catalogs.STAFF_JOBS.producer.label, function()
                    OpenSeatPicker(ctx, "producer")
                end) or EmptySeat(UI, COLORS, "制作人", "仅限员工", function()
                    OpenSeatPicker(ctx, "producer")
                end),
                composer and FilledSeat(UI, COLORS, "创作者 · 作曲", composer, ui.prodComposerKind == "idol" and ("创作 " .. tostring(MathUtil.Round(composer.stats and composer.stats.creative or 0))) or Catalogs.STAFF_JOBS.composer.label, function()
                    OpenSeatPicker(ctx, "composer")
                end) or EmptySeat(UI, COLORS, "创作者 · 作曲", "员工或创作≥55 偶像", function()
                    OpenSeatPicker(ctx, "composer")
                end),
                lyricist and FilledSeat(UI, COLORS, "创作者 · 作词", lyricist, ui.prodLyricistKind == "idol" and ("创作 " .. tostring(MathUtil.Round(lyricist.stats and lyricist.stats.creative or 0))) or Catalogs.STAFF_JOBS.lyricist.label, function()
                    OpenSeatPicker(ctx, "lyricist")
                end) or EmptySeat(UI, COLORS, "创作者 · 作词", "员工或创作≥55 偶像", function()
                    OpenSeatPicker(ctx, "lyricist")
                end),
            },
        },
    }
    if #commentRows > 0 then
        kids[#kids + 1] = UI.Label { text = "班底点评", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text }
        kids[#kids + 1] = UI.Panel {
            width = "100%",
            flexDirection = "column",
            padding = 12,
            gap = 8,
            borderRadius = 16,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line,
            borderWidth = 1,
            children = commentRows,
        }
    end
    return kids
end

local function PaintPreset(btn, selected, COLORS)
    if btn.SetVariant then
        btn:SetVariant(selected and "primary" or "secondary")
    elseif btn.SetBackgroundColor then
        btn:SetBackgroundColor(selected and COLORS.primary or COLORS.disabled)
    end
end

local function PaintTierCard(card, selected, COLORS)
    if card.SetBorderColor then
        card:SetBorderColor(selected and COLORS.primary or COLORS.line)
    end
    if card.SetBorderWidth then
        card:SetBorderWidth(selected and 2 or 1)
    end
end

local function BuildStepProduce(UI, COLORS, sim, ctx)
    local vocal, dance, rap = PerformanceValues(sim)
    local vocalBar = PerfBar(UI, COLORS, "唱", vocal)
    local danceBar = PerfBar(UI, COLORS, "跳", dance)
    local rapBar = PerfBar(UI, COLORS, "说", rap)
    local presetBtns = {}
    local function applyPreset(id)
        ui.prodPreset = id
        local v, d, r = PerformanceValues(sim)
        vocalBar:SetPerf(v)
        danceBar:SetPerf(d)
        rapBar:SetPerf(r)
        for _, item in ipairs(presetBtns) do
            PaintPreset(item.btn, item.id == id, COLORS)
        end
    end
    local presets = {}
    for _, preset in ipairs(Catalogs.PERFORMANCE_PRESETS) do
        local btn = UI.Button {
            text = preset.label,
            variant = ui.prodPreset == preset.id and "primary" or "secondary",
            height = 30,
            fontSize = 10,
            flexGrow = 1,
            borderWidth = 0,
            borderRadius = 999,
            onClick = function()
                applyPreset(preset.id)
            end,
        }
        table.insert(presetBtns, { id = preset.id, btn = btn })
        table.insert(presets, btn)
    end
    local tier = Catalogs.PRODUCTION_TIERS[ui.prodTier] or Catalogs.PRODUCTION_TIERS[5]
    local descTitle = UI.Label { text = tier.name, fontSize = 14, fontWeight = "bold", fontColor = COLORS.text }
    local descBody = UI.Label { text = tier.desc or "", fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal" }
    local feeLabel = UI.Label { text = "合计 ¥" .. FormatNumber(tier.fee), fontSize = 14, fontWeight = "bold", fontColor = COLORS.text, flexGrow = 1 }
    local hourLabel = UI.Label { text = "耗时 " .. Time.FormatHours(tier.hours), fontSize = 12, fontColor = COLORS.caption }
    local titleLabel = UI.Label { text = ui.prodTitle or "", fontSize = 14, fontColor = COLORS.text, maxLines = 1 }
    local tierCards = {}
    local function applyTier(tierId)
        ui.prodTier = tierId
        local nextTier = Catalogs.PRODUCTION_TIERS[tierId] or Catalogs.PRODUCTION_TIERS[5]
        if descTitle.SetText then descTitle:SetText(nextTier.name) end
        if descBody.SetText then descBody:SetText(nextTier.desc or "") end
        if feeLabel.SetText then feeLabel:SetText("合计 ¥" .. FormatNumber(nextTier.fee)) end
        if hourLabel.SetText then hourLabel:SetText("耗时 " .. Time.FormatHours(nextTier.hours)) end
        for _, item in ipairs(tierCards) do
            PaintTierCard(item.card, item.tier == tierId, COLORS)
        end
    end
    local cards = {}
    local companyLevel = sim.state.company and sim.state.company.level or 1
    for _, def in ipairs(Catalogs.PRODUCTION_TIERS) do
        local locked = (def.unlockLevel or 1) > companyLevel
        local card = UI.Panel {
            width = "31%",
            minHeight = 70,
            padding = 8,
            gap = 2,
            alignItems = "center",
            justifyContent = "center",
            borderRadius = 16,
            backgroundColor = COLORS.surface,
            borderColor = ui.prodTier == def.tier and COLORS.primary or COLORS.line,
            borderWidth = ui.prodTier == def.tier and 2 or 1,
            onClick = function()
                if locked then
                    if ctx.SetNotice then
                        ctx.SetNotice(string.format("「%s」需公司等级 Lv.%d（当前 Lv.%d）",
                            def.name, def.unlockLevel, companyLevel))
                    end
                    return
                end
                applyTier(def.tier)
            end,
            children = {
                UI.Label { text = "Lv." .. tostring(def.tier), fontSize = 10, fontColor = COLORS.caption },
                UI.Label { text = def.name, fontSize = 13, fontWeight = "bold", fontColor = locked and COLORS.caption or COLORS.text, textAlign = "center" },
                locked
                    and UI.Label { text = "公司 Lv." .. tostring(def.unlockLevel) .. " 解锁", fontSize = 10, fontColor = COLORS.caption }
                    or UI.Label { text = "¥" .. FormatNumber(def.fee), fontSize = 12, fontColor = COLORS.primaryPressed },
            },
        }
        table.insert(tierCards, { tier = def.tier, card = card })
        table.insert(cards, card)
    end
    local rows = {}
    for i = 1, #cards, 3 do
        table.insert(rows, UI.Panel {
            flexDirection = "row",
            gap = 8,
            children = { cards[i], cards[i + 1], cards[i + 2] },
        })
    end
    local body = {
        UI.Label { text = "表演结构", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
        vocalBar,
        danceBar,
        rapBar,
        UI.Panel { flexDirection = "row", gap = 6, children = presets },
        UI.Label { text = "制作规格", fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
    }
    for _, row in ipairs(rows) do
        table.insert(body, row)
    end
    table.insert(body, UI.Panel {
        padding = 10,
        gap = 3,
        borderRadius = 14,
        backgroundColor = { 248, 244, 248, 255 },
        children = {
            descTitle,
            descBody,
            UI.Panel { flexDirection = "row", children = { feeLabel, hourLabel } },
        },
    })
    table.insert(body, UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        children = {
            UI.Label { text = "曲名", fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
            UI.Panel {
                flexGrow = 1,
                height = 40,
                padding = { 0, 12 },
                justifyContent = "center",
                borderRadius = 14,
                backgroundColor = { 248, 244, 248, 255 },
                children = { titleLabel },
            },
            UI.Button {
                text = "随机",
                variant = "secondary",
                width = 72,
                height = 40,
                fontSize = 12,
                borderRadius = 14,
                onClick = function()
                    RandomTitle()
                    if titleLabel.SetText then titleLabel:SetText(ui.prodTitle or "") end
                end,
            },
        },
    })
    return body
end

local function CanGoNext(sim)
    if ui.prodStep == 1 then
        return ui.prodGenreId and ui.prodThemeId and ui.prodMoodId and ui.prodTextureId
    end
    if ui.prodStep == 2 then
        return ui.prodProducerId and ui.prodComposerId and ui.prodLyricistId
    end
    return ui.prodTier and ui.prodTitle and ui.prodTitle ~= ""
end

function Wizard.Open(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    EnsureDefaults(sim)
    ctx.OpenModal({
        key = "produce_wizard",
        title = "制作新曲",
        modalSize = "fullscreen",
        contentPadding = { 10, 12, 8, 12 },
        contentGap = 10,
        headerHeight = 48,
        headerBorderWidth = 0,
        footerBorderWidth = 0,
        titleTextColor = COLORS.text,
        closeIconColor = COLORS.text,
        body = function()
            local stepKids = ui.prodStep == 1 and BuildStepTags(UI, COLORS, sim, ctx)
                or ui.prodStep == 2 and BuildStepCrew(UI, COLORS, sim, ctx)
                or BuildStepProduce(UI, COLORS, sim, ctx)
            if ui.prodError and ui.prodError ~= "" then
                table.insert(stepKids, UI.Label {
                    text = ui.prodError,
                    fontSize = 12,
                    fontColor = COLORS.coral,
                    whiteSpace = "normal",
                })
            end
            local viewport = WizardViewportHeight()
            print("[PRODUCE] wizard viewport", viewport, "step", ui.prodStep)
            local scroll = EnableDragScroll(UI.ScrollView {
                height = viewport,
                flexGrow = 1,
                flexBasis = 0,
                scrollY = true,
                scrollX = false,
                showScrollbar = true,
                bounces = true,
                gap = 8,
                padding = { 0, 0, 16, 0 },
                children = stepKids,
            })
            currentScroll_ = scroll
            -- 词条选择后刷新会重建滚动区域，把之前记录的滚动位置带到新实例上
            if ui.prodScrollY ~= nil then
                scroll.pendingRestoreY_ = ui.prodScrollY
                ui.prodScrollY = nil
            end
            return UI.Panel {
                gap = 10,
                children = {
                    WizardHeader(UI, COLORS, ui.prodStep or 1, ctx),
                    SummaryBar(UI, COLORS, sim),
                    scroll,
                },
            }
        end,
        footer = function(close)
            local submitting = false
            local buttons = {}
            if ui.prodStep == 1 then
                table.insert(buttons, { text = "取消", variant = "secondary", onClick = close })
                table.insert(buttons, {
                    text = "下一步",
                    variant = "primary",
                    disabled = not CanGoNext(sim),
                    onClick = function()
                        if CanGoNext(sim) then
                            ui.prodStep = 2
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end
                    end,
                })
            elseif ui.prodStep == 2 then
                table.insert(buttons, {
                    text = "上一步",
                    variant = "secondary",
                    onClick = function()
                        ui.prodStep = 1
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                })
                table.insert(buttons, {
                    text = "下一步",
                    variant = "primary",
                    disabled = not CanGoNext(sim),
                    onClick = function()
                        if CanGoNext(sim) then
                            ui.prodStep = 3
                            if ctx.RefreshModal then ctx.RefreshModal() end
                        end
                    end,
                })
            else
                table.insert(buttons, {
                    text = "上一步",
                    variant = "secondary",
                    onClick = function()
                        ui.prodStep = 2
                        if ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                })
                table.insert(buttons, {
                    text = "投入并开制",
                    variant = "primary",
                    disabled = not CanGoNext(sim),
                    onClick = function()
                        if submitting then return end
                        print("[PRODUCE] 投入并开制", ui.prodProducerId, ui.prodComposerKind, ui.prodComposerId, ui.prodLyricistKind, ui.prodLyricistId, ui.prodTitle)
                        ui.prodError = nil
                        if not CanGoNext(sim) then
                            ui.prodError = "请先配齐班底和曲名"
                            if ctx.SetNotice then ctx.SetNotice(ui.prodError) end
                            if ctx.RefreshModal then ctx.RefreshModal() end
                            return
                        end
                        local composerKind = ui.prodComposerKind or "staff"
                        local lyricistKind = ui.prodLyricistKind or "staff"
                        -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                        submitting = Shared.SubmitCommand(ctx, "StartSongProduction", {
                            tier = ui.prodTier,
                            genreId = ui.prodGenreId,
                            themeId = ui.prodThemeId,
                            textureId = ui.prodTextureId,
                            moodId = ui.prodMoodId,
                            producerId = ui.prodProducerId,
                            composerId = ui.prodComposerId,
                            composerKind = composerKind,
                            composerRef = { type = composerKind, id = ui.prodComposerId },
                            lyricistId = ui.prodLyricistId,
                            lyricistKind = lyricistKind,
                            lyricistRef = { type = lyricistKind, id = ui.prodLyricistId },
                            title = ui.prodTitle,
                            preset = ui.prodPreset or "genre",
                        }, function(success, message)
                            submitting = false
                            print("[PRODUCE] 开制结果", success, message)
                            if success then
                                ui.prodError = nil
                                close()
                                ui.produceSeg = "library"
                                ui.prodStep = 1
                                if ctx.Rebuild then ctx.Rebuild() end
                            else
                                ui.prodError = message or "开制失败"
                                if ctx.RefreshModal then ctx.RefreshModal() end
                            end
                        end)
                    end,
                })
            end
            return UI_Footer(ctx, buttons)
        end,
    })
end

return Wizard
