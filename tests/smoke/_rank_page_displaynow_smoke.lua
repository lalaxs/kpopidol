-- 活动页 ctx 完整性 smoke（回归用例）：
-- 曾因 GetM2Context 缺少 GetDisplayNow 字段，点击底部导航「活动」页时
-- M2Pages.BuildRank → ctx.GetDisplayNow() 报 attempt to call a nil value。
-- 本脚本模拟 main.GetM2Context 的 ctx 形状，逐页签构建活动页并打开
-- 节目详情弹窗（body/footer 均调用 ctx.GetDisplayNow），确认不再报错。
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local M2Pages = require("IdolCompany.UI.M2Pages")
        local Catalogs = require("IdolCompany.Data.Catalogs")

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
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))

        local notices = {}
        local modalConfig
        -- 字段形状对齐 main.GetM2Context()（修复后必须包含 GetDisplayNow）
        local ctx = {
            UI = UI, COLORS = COLORS, PANEL_SHADOW = PANEL_SHADOW,
            simulation = sim,
            GetDisplayNow = function() return sim.state.now end,
            RunCommand = function() return true end,
            CanRunCommand = function() return false end,
            SetNotice = function(text) table.insert(notices, text) end,
            OpenModal = function(config) modalConfig = config end,
            CloseModal = function() modalConfig = nil end,
            RefreshModal = function() end,
            Rebuild = function() end,
            SelectPage = function() end,
        }

        -- 1) 三个页签全部可构建（stage 路径覆盖 ctx.GetDisplayNow）
        local segNames = { "stage", "variety", "daily" }
        for _, seg in ipairs(segNames) do
            local Shared = require("IdolCompany.UI.Shared")
            Shared.ui.rankSeg = seg
            local kids = M2Pages.BuildRank(ctx)
            assert(type(kids) == "table" and #kids > 0, "BuildRank(" .. seg .. ") should return children")
        end
        local tabs = M2Pages.RankSegmentTabs(ctx)
        assert(tabs ~= nil, "RankSegmentTabs should build")

        -- 2) 打歌节目详情弹窗：body + footer 都会调用 ctx.GetDisplayNow()
        local stageEvent = nil
        for _, def in ipairs(Catalogs.AllPrograms()) do
            if def.category == "music_show" then stageEvent = def break end
        end
        assert(stageEvent, "stage program exists")
        modalConfig = nil
        M2Pages.OpenShowBooking(ctx, stageEvent)
        assert(modalConfig and modalConfig.body, "OpenShowBooking should configure modal")
        assert(type(modalConfig.body()) == "table", "booking body should build")
        if modalConfig.footer then
            assert(type(modalConfig.footer(function() end)) == "table", "booking footer should build")
        end

        -- 3) 日常活动报名弹窗（body 内 startAt = ctx.GetDisplayNow()）
        modalConfig = nil
        M2Pages.OpenDailyBooking(ctx, "teaser")
        assert(modalConfig and modalConfig.body, "OpenDailyBooking should configure modal")
        assert(type(modalConfig.body()) == "table", "daily body should build")

        -- 3b) 兜底回归：ctx 完全缺 GetDisplayNow 时 Shared.DisplayNow 应回退
        --     服务器时钟，页面构建不崩（纵深防御，见 UI/Shared.DisplayNow）
        local ctxBare = {}
        for k, v in pairs(ctx) do ctxBare[k] = v end
        ctxBare.GetDisplayNow = nil
        local Shared = require("IdolCompany.UI.Shared")
        Shared.ui.rankSeg = "stage"
        local bareKids = M2Pages.BuildRank(ctxBare)
        assert(type(bareKids) == "table" and #bareKids > 0, "BuildRank(bare ctx) should fall back")
        Shared.ui.rankSeg = "stage"

        -- 4) 整页渲染
        local kids = M2Pages.BuildRank(ctx)
        UI.SetRoot(UI.Panel {
            width = "100%", height = "100%", backgroundColor = COLORS.canvas,
            children = { UI.ScrollView { flexGrow = 1, scrollY = true, gap = 10, children = kids } },
        }, true)
        print("[RANK_CTX] 构建完成：三页签 + 节目详情 + 日常活动弹窗均未报错")
    end)
    if not ok then
        print("[RANK_CTX] smoke 失败：" .. tostring(err))
        error(err)
    end
end
