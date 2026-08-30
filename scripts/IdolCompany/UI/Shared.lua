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
    produceSeg = "team", -- team | tags | library | albums
    rankSeg = "stage", -- 活动页三页签：stage | variety | daily
    rankBoardSeg = "company", -- 办公室排行榜页签：company | groupHeat | fans
    musicChartSeg = "stark", -- 办公室音源榜平台页签：stark Mellow | wave Genius | echo Buzz
    musicChartTime = "realtime", -- 音源榜时间页签：realtime 实时 | daily 日榜 | weekly 周榜
    weiboSeg = "trend", -- trend | posts（网络社区页签）
    profileTab = "attrs", -- attrs | reviews（偶像档案页签：属性 | 评价）
    debugOpen = false,
    roomTab = "office",
    selectedPracticeRoomId = "practice_1",
    selectedLoungeRoomId = "lounge_1",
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
    assignHours = 1,
    assignMemberCards = {},
    assignReleaseId = nil,
    assignFocus = "people", -- people | purpose
    loungeRestHours = nil,
    loungeRestMethod = "stamina",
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
    bookActivityId = nil,
    bookActivityScope = nil,
    bookActivityIdolIds = {},
    bookGroupId = nil,
    bookShowProgramId = nil,
    bookShowGroupId = nil,
    bookShowAlbumId = nil,
    bookShowSongId = nil,
    bookShowScope = nil,
    bookShowMemberId = nil,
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
    -- 加速弹窗：目标与已选券（一次只能选择一张加速券，nil = 未选）
    speedUpTarget = nil,
    speedUpSelected = nil,
}

local ui = Shared.ui

function Shared.GetUI()
    return ui
end

--- 让 ScrollView 在非触摸输入（鼠标/笔）下也能拖动滚动。
--- 引擎默认 ScrollView:OnPanStart 只对 touch 指针生效，预览环境里拖不动导致底部内容看不到。
--- 多个榜单/页面弹窗共用（RankingBoard / MusicChartBoard / RankPage），统一定义于此。
function Shared.EnableDragScroll(scroll)
    if not scroll then return scroll end
    function scroll:OnPanStart(event)
        if not self.props.scrollX and not self.props.scrollY then
            return false
        end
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
        local dx = self.props.scrollX and -event.totalDeltaX or 0
        local dy = self.props.scrollY and -event.totalDeltaY or 0
        self:SetScroll(
            self.dragStartScrollX_ + dx,
            self.dragStartScrollY_ + dy
        )
        self.state.velocityX = -event.deltaX
        self.state.velocityY = -event.deltaY
    end
    function scroll:OnPanEnd(event)
        if not self.state.isDragging then return end
        self.state.isDragging = false
        self.state.velocityX = 0
        self.state.velocityY = 0
    end
    return scroll
end

function Shared.ResetCreateWizard()
    ui.createStep = 1
    ui.createMemberIds = {}
    -- 默认预填一个随机团名，玩家可不手动填写；也可在向导里点「随机生成」换名
    ui.createName = Catalogs.RandomGroupName()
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
    ui.albumTier = "standard"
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
    ui.assignHours = 1
    ui.assignMemberCards = {}
    ui.assignReleaseId = opts.releaseId
    ui.assignFocus = opts.focus or "people"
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

--- 页面显示时钟统一入口：显示时钟（快照基准 + 真实流逝外推）与服务端报名
--- 判定同相位，页面所有倒计时/开放日/报名窗判定都应经此取时刻。
--- ctx 缺 GetDisplayNow 时（异常装配路径）回退模拟器服务器时钟，
--- 页面不因缺字段而崩（同 ctx.Rebuild 等字段的防御口径）。
---@return number 当前游戏时刻（秒）
function Shared.DisplayNow(ctx, sim)
    if ctx and ctx.GetDisplayNow then return ctx.GetDisplayNow() end
    return (sim and sim.state and sim.state.now) or 0
end

function Shared.ResetBookShowWizard()
    ui.bookShowProgramId = nil
    ui.bookShowGroupId = nil
    ui.bookShowAlbumId = nil
    ui.bookShowSongId = nil
    ui.bookShowScope = nil
    ui.bookShowMemberId = nil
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

--- 主排行榜弹窗签名：周键 + 当前页签榜单的逐条 (名次:分数:名称)。
--- 挂机时稳定不变；服务器注入的 realPool 分数变化或自身经营分变化时改变，
--- 弹窗据此「数据变了才重建」，避免每秒定时整弹窗重建造成闪烁/丢滚动位置。
function Shared.RankingBoardSignature(rankings, seg)
    if type(rankings) ~= "table" then return "" end
    local board = seg == "groupHeat" and rankings.groupHeat
        or seg == "fans" and rankings.fans or rankings.company
    local parts = { tostring(rankings.weekKey or "") }
    for _, entry in ipairs(board or {}) do
        parts[#parts + 1] = tostring(entry.rank) .. ":" .. tostring(entry.score) .. ":" .. tostring(entry.name)
    end
    return table.concat(parts, "|")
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

--- 挂机任务进度：已消耗(含累计加速量) / 原始计划总时长。
--- startedAt 任务开始时间；totalSeconds 原始计划时长；acceleratedSeconds 累计加速秒数。
function Shared.TaskProgress(startedAt, totalSeconds, acceleratedSeconds, now)
    startedAt = tonumber(startedAt) or 0
    totalSeconds = tonumber(totalSeconds) or 0
    if totalSeconds <= 0 then return 1 end
    local elapsed = math.max(0, (tonumber(now) or 0) - startedAt + (tonumber(acceleratedSeconds) or 0))
    return MathUtil.Clamp(elapsed / totalSeconds, 0, 1)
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
                fontSize = 11,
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
    buttonRect = nil,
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
        -- 可选操作按钮（如未解锁情绪时的解锁入口）
        local action = def.action
        local actionH = action and 34 or 0
        local actionGap = action and 8 or 0
        local cardH = padY * 2 + titleH + bodyH + actionGap + actionH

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

        -- 操作按钮（可选）：绘制在卡片底部，点击走 def.action.onClick
        if action then
            local bx = x + padX
            local bw = contentW
            local by = y + padY + titleH + bodyH + actionGap
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, bx, by, bw, actionH, 12)
            nvgFillColor(nvg, action.disabled and nvgRGBA(120, 112, 125, 255) or nvgRGBA(255, 90, 122, 255))
            nvgFill(nvg)
            nvgFontFace(nvg, titleFont)
            nvgFontSize(nvg, Theme.FontSize(13))
            nvgTextAlign(nvg, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)
            nvgFillColor(nvg, nvgRGBA(255, 255, 255, 255))
            nvgText(nvg, bx + bw / 2, by + actionH / 2, action.label or "")
            tipState_.buttonRect = { x = bx, y = by, w = bw, h = actionH }
        else
            tipState_.buttonRect = nil
        end
    end

    function cls:HitTest(x, y)
        return tipState_.visible
    end

    function cls:OnPointerDown(event)
        -- 点击操作按钮：执行动作，不关闭 tips（动作内自行决定是否关闭）
        local r = tipState_.buttonRect
        if r then
            local px, py = event.x or 0, event.y or 0
            if px >= r.x and px <= r.x + r.w and py >= r.y and py <= r.y + r.h then
                local def = tipState_.def
                if def and def.action and def.action.onClick then
                    def.action.onClick()
                end
                return
            end
        end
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
    tipState_.buttonRect = nil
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
    tipState_.buttonRect = nil
end

--- 轮询等待 check() 条件满足后执行 callback；默认最多 timeout 秒后兜底执行。
--- 用途：联机模式下经营命令的响应（COMMAND_RESPONSE）先于状态快照（STATE_SNAPSHOT）
--- 到达，此时本地 simulation 还是旧状态。解锁/修改类操作成功后应先等快照应用到本地，
--- 再刷新界面，否则会读到旧状态。
---@param check fun(): boolean
---@param callback function
---@param timeout? number 秒（默认 2）
function Shared.AfterCondition(check, callback, timeout)
    if type(check) ~= "function" then return end
    timeout = timeout or 2
    if check() then
        if callback then callback() end
        return
    end
    -- 用独立 LuaScriptObject 承载 Update 订阅，退订不会影响其他模块的全局订阅
    -- （全局 UnsubscribeFromEvent 无按回调句柄退订的签名，直接全局退订会误伤其它 Update 订阅者）
    local node = Node()
    local scriptObject = node:CreateScriptObject("LuaScriptObject")
    local elapsed = 0
    scriptObject:SubscribeToEvent("Update", function(self, eventType, eventData)
        elapsed = elapsed + (eventData:GetFloat("TimeStep") or 0)
        if check() or elapsed >= timeout then
            scriptObject:UnsubscribeFromEvent("Update")
            node:Remove()
            if callback then callback() end
        end
    end)
end

--- 制作歌曲词条胶囊：稀有浅紫底 + 「稀」标 + 名称 + 数量。
--- locked=未解锁（灰底占位，显示「未解锁」）；exhausted=次数用尽（较深灰底）。
function Shared.TagChip(UI, COLORS, item, opts)
    opts = opts or {}
    local count = item and item.count
    local rare = item and item.rarity == "rare"
    local selected = opts.selected == true
    local locked = opts.locked == true
    local exhausted = opts.exhausted == true
    local bg = COLORS.disabled
    local nameFg = COLORS.text
    local countFg = COLORS.caption
    local rareFg = COLORS.lavenderText
    if locked then
        bg = { 226, 220, 228, 255 }
        nameFg = COLORS.caption
    elseif exhausted then
        bg = { 202, 196, 206, 255 }
        nameFg = { 112, 106, 120, 255 }
        countFg = { 126, 120, 132, 255 }
    elseif selected then
        bg = COLORS.hero
        nameFg = COLORS.white
        countFg = { 220, 214, 226, 255 }
        rareFg = COLORS.white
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
                        text = rare and not locked and "稀" or "",
                        fontSize = 8,
                        fontColor = rareFg,
                    },
                    UI.Label {
                        text = (item and item.name) or "",
                        fontSize = 12,
                        fontWeight = "bold",
                        fontColor = nameFg,
                        maxLines = 1,
                    },
                    UI.Label {
                        text = count and tostring(count) or "",
                        fontSize = 10,
                        fontColor = countFg,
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
        -- btn.node：调用方自建的完整按钮（如图标组合按钮），按同规格加入行内
        if btn.node ~= nil then
            table.insert(kids, btn.node)
        else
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

--- 提交经营命令并在「真实结果」返回后回调。
--- 本地模式：命令同步执行，回调同步触发；
--- 在线模式：命令异步提交（返回 true 仅代表已提交），回调在服务器 COMMAND_RESPONSE 到达后触发。
--- 失败提示由会话层统一弹出（本地 SetNotice / 在线 command_rejected），回调内无需重复提示。
--- @param ctx table ctx（须含 RunCommand / SetNotice）
--- @param command string 经营命令名
--- @param payload table|nil 命令参数
--- @param onResult function|nil 回调 (success:boolean, message:string, result:table|nil)
--- @return boolean 是否成功提交（在线模式不代表执行成功）
function Shared.SubmitCommand(ctx, command, payload, onResult)
    if not ctx or type(ctx.RunCommand) ~= "function" then return false end
    return ctx.RunCommand(command, payload or {}, function(success, message, result)
        if onResult then
            local okCall, errCall = pcall(onResult, success == true, message, result)
            if not okCall then
                print("[SubmitCommand] 回调异常 " .. tostring(command) .. "：" .. tostring(errCall))
            end
        end
    end) == true
end

return Shared
