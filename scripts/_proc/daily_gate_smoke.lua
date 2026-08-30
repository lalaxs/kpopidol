-- 日常活动报名弹窗回归 smoke（回归用例）：
-- 曾因 applyConfirmState 误用不存在的 DomainShared.CompanyFanRequirement（领域层只有
-- GroupFanRequirement / CheckGroupFanRequirement），点击组合卡/成员卡时报
-- attempt to call a nil value (field 'CompanyFanRequirement')。
-- 本脚本模拟 main.GetM2Context 的 ctx 形状（刻意不带 GetUIRoot：原位更新找不到控件时
-- 必须安全跳过），构建 OpenDailyBooking body 并直接触发 切换器/组合卡/成员卡 的 onClick，
-- 全链路跑通即证明修复有效。
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local M2Pages = require("IdolCompany.UI.M2Pages")
        local DomainShared = require("IdolCompany.Domain.Shared")

        UI.Init({
            theme = UI.Theme.ExtendTheme(UI.Theme.defaultTheme, {
                fonts = {
                    { family = "sans", weights = {
                        normal = "Fonts/AlimamaFangYuanTi-Regular.ttf",
                        bold = "Fonts/AlimamaFangYuanTi-Regular.ttf",
                    } },
                },
            }),
            scale = UI.Scale.DEFAULT,
        })

        local COLORS = {
            primary = { 255, 90, 122, 255 }, primaryPressed = { 230, 70, 105, 255 },
            canvas = { 248, 244, 248, 255 }, surface = { 255, 255, 255, 255 },
            mintText = { 24, 120, 100, 255 }, lemonText = { 117, 81, 29, 255 },
            coral = { 255, 90, 122, 255 }, text = { 48, 42, 52, 255 },
            muted = { 120, 112, 125, 255 }, caption = { 140, 130, 145, 255 },
            line = { 230, 220, 228, 255 }, disabled = { 236, 230, 236, 255 },
            white = { 255, 255, 255, 255 }, hero = { 36, 28, 48, 255 },
            heroSub = { 190, 180, 200, 255 }, chip = { 255, 240, 244, 255 },
            chipSelected = { 255, 214, 224, 255 }, topbar = { 32, 24, 42, 255 },
        }
        local PANEL_SHADOW = { { x = 0, y = 6, blur = 16, color = { 40, 20, 40, 35 } } }

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local grouped = sim:DebugEnsureGroup({})
        assert(grouped, "DebugEnsureGroup failed")

        -- 让组合进入回归期：成员区只对「正在回归」组合生成成员卡
        -- （新档无赠曲，直接造一首入库歌；制作费由调试资金覆盖）
        local Schema = require("IdolCompany.Data.Schema")
        local song = Schema.CreateSong({ title = "Gate Smoke Song", state = "library_idle" })
        sim.state.songs[song.id] = song
        sim:DebugAddCash({ amount = 100000 })
        local groups = sim:GetGroups()
        assert(#groups >= 1, "groups exist")
        local g = groups[1]
        sim:CreateReleasePlan({
            groupId = g.id, type = "single", title = "Gate Smoke",
            windowDays = 7, titleSongId = song.id, bsideSongIds = {},
        })
        sim:DebugAddPrep({ amount = 100 })
        local release = sim:GetActiveRelease(g.id)
        assert(release, "active release")
        sim:PublishRelease({ releaseId = release.id })

        -- 门槛函数存在性与 nil 安全（未选组合视为 0 粉）
        assert(type(DomainShared.GroupFanRequirement) == "function", "gate fn exists")
        local reqNil = DomainShared.GroupFanRequirement(nil, { minGroupFans = 100 })
        assert(reqNil.current == 0 and reqNil.required == 100 and reqNil.met == false,
            "GroupFanRequirement(nil) safe")

        local notices = {}
        local modalConfig
        local ctx = {
            UI = UI, COLORS = COLORS, PANEL_SHADOW = PANEL_SHADOW,
            simulation = sim,
            GetDisplayNow = function() return sim.state.now end,
            RunCommand = function() return true end,
            CanRunCommand = function() return false end,
            SetNotice = function(text) table.insert(notices, text) end,
            OpenModal = function(config) modalConfig = config end,
            CloseModal = function() modalConfig = nil end,
            RefreshModal = function() error("原位更新模式下不应整弹窗重建") end,
            Rebuild = function() end,
        }

        local function findByIdIn(widget, id)
            if not widget then return nil end
            if widget.props and widget.props.id == id then return widget end
            for _, child in ipairs(widget.children or {}) do
                local hit = findByIdIn(child, id)
                if hit then return hit end
            end
            return nil
        end
        local function findCard(body, id)
            local w = findByIdIn(body, id)
            assert(w, "widget not found: " .. id)
            return w
        end

        -- 1) teaser（scope=group）：组合卡 onClick 全链路（修复前在此崩溃）
        modalConfig = nil
        M2Pages.OpenDailyBooking(ctx, "teaser")
        assert(modalConfig and modalConfig.body, "OpenDailyBooking(teaser) configured")
        local body = modalConfig.body()
        assert(findByIdIn(body, "daily_groups_region"), "groups region built")
        assert(findByIdIn(body, "daily_members_region") == nil, "member region absent for group-only")
        local groupCard = findCard(body, "daily_group_card_" .. tostring(g.id))
        assert(type(groupCard.props.onClick) == "function", "group card clickable")
        groupCard.props.onClick()

        -- 2) social（scope=both）：切个人 → 成员卡选中/取消 → 切回整团
        modalConfig = nil
        M2Pages.OpenDailyBooking(ctx, "social")
        body = modalConfig.body()
        assert(findByIdIn(body, "daily_groups_region"), "groups region built for both")
        local membersRegion = findByIdIn(body, "daily_members_region")
        assert(membersRegion, "members region built for both")

        local memberTab = findCard(body, "daily_scope_tab_member")
        assert(type(memberTab.props.onClick) == "function", "member tab clickable")
        memberTab.props.onClick()

        local firstIdol = g.memberIds and g.memberIds[1]
        assert(firstIdol, "group has member")
        local memberCard = findCard(body, "daily_member_card_" .. tostring(firstIdol))
        memberCard.props.onClick()  -- 跨组合分支：选中
        local secondIdol = g.memberIds and g.memberIds[2]
        if secondIdol then
            findCard(body, "daily_member_card_" .. tostring(secondIdol)).props.onClick()  -- 同组合累加
        end
        memberCard.props.onClick()  -- 再点取消
        memberCard.props.onClick()  -- 再选中

        local groupTab = findCard(body, "daily_scope_tab_group")
        groupTab.props.onClick()    -- 切回整团（组合卡高亮按 bookGroupId 同步）
        findCard(body, "daily_group_card_" .. tostring(g.id)).props.onClick()

        print("[DAILY_GATE] smoke passed：切换器/组合卡/成员卡 onClick 全链路无报错")
    end)
    if not ok then
        print("[DAILY_GATE] smoke 失败：" .. tostring(err))
        error(err)
    end
end
