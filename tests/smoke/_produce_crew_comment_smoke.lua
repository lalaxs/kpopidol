-- 班底点评 smoke + 截图：制作向导第 2 步选中班底后，应出现「角色名 + 评论语」点评区块。
-- 覆盖：涌现命中情境（开局词条默认组合命中「应援色恋曲」）、员工风格对口补句、
-- 三席（制作人/作曲/作词）各一行评论；构建不报错 + 渲染截图人工复核。
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local Shared = require("IdolCompany.UI.Shared")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Schema = require("IdolCompany.Data.Schema")
        local Catalogs = require("IdolCompany.Data.Catalogs")
        local ProduceWizard = require("IdolCompany.UI.ProduceWizard")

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
            mint = { 214, 245, 232, 255 }, mintText = { 24, 120, 100, 255 },
            lemonText = { 117, 81, 29, 255 }, coral = { 255, 90, 122, 255 },
            text = { 48, 42, 52, 255 }, muted = { 120, 112, 125, 255 },
            caption = { 140, 130, 145, 255 }, line = { 230, 220, 228, 255 },
            disabled = { 236, 230, 236, 255 }, white = { 255, 255, 255, 255 },
            hero = { 36, 28, 48, 255 }, heroSub = { 190, 180, 200, 255 },
            chip = { 255, 240, 244, 255 }, chipSelected = { 255, 214, 224, 255 },
            topbar = { 32, 24, 42, 255 }, dark = { 36, 28, 48, 255 },
        }

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })

        -- 官方开局只有 1 制作人：补作曲/作词员工凑齐三席（正常经营里由招募获得）
        local composer = Schema.CreateStaff("composer", { boost = 0 })
        local lyricist = Schema.CreateStaff("lyricist", { boost = 0 })
        sim.state.staff[composer.id] = composer
        sim.state.staff[lyricist.id] = lyricist
        local producer = nil
        for _, staff in pairs(sim.state.staff) do
            if staff.job == "producer" then producer = staff break end
        end
        assert(producer, "producer should exist in official start")

        -- 直配三席并切到第 2 步（词条轴由 EnsureDefaults 自动选首个可用项）
        Shared.ui.prodStep = 2
        Shared.ui.prodProducerId = producer.id
        Shared.ui.prodComposerId = composer.id
        Shared.ui.prodComposerKind = "staff"
        Shared.ui.prodLyricistId = lyricist.id
        Shared.ui.prodLyricistKind = "staff"

        local notices = {}
        local modalConfig
        local ctx = {
            UI = UI, COLORS = COLORS,
            simulation = sim,
            RunCommand = function() return true end,
            CanRunCommand = function() return false end,
            SetNotice = function(text) table.insert(notices, text) end,
            OpenModal = function(config) modalConfig = config end,
            CloseModal = function() modalConfig = nil end,
            RefreshModal = function() end,
            Rebuild = function() end,
            SelectPage = function() end,
        }

        ProduceWizard.Open(ctx)
        assert(modalConfig and modalConfig.body, "wizard modal should open")

        -- 数据层自检：CrewSeatComment 应产出文案（三席同一词条组合）
        local axes = { Shared.ui.prodGenreId, Shared.ui.prodThemeId, Shared.ui.prodMoodId, Shared.ui.prodTextureId }
        assert(axes[1] and axes[2] and axes[3] and axes[4], "axes should be auto-picked")
        for _, job in ipairs({ "producer", "composer", "lyricist" }) do
            local line = Catalogs.CrewSeatComment(job, nil, axes[1], axes[2], axes[3], axes[4], "smoke")
            assert(type(line) == "string" and #line > 0, "crew comment for " .. job)
        end
        -- 确定性取样：同参数两次调用结果一致
        local a = Catalogs.CrewSeatComment("producer", producer.style, axes[1], axes[2], axes[3], axes[4], producer.id)
        local b = Catalogs.CrewSeatComment("producer", producer.style, axes[1], axes[2], axes[3], axes[4], producer.id)
        assert(a == b, "comment pick should be deterministic")
        print("[PRODUCE_CREW] producer comment: " .. tostring(a))

        -- 渲染：模态 body 是单个 Panel 控件。它的内层 ScrollView 是 flexBasis=0+flexGrow=1，
        -- 需要确定高度的父容器：用 row 容器让其交叉轴（高度）拉伸铺满，模拟真实模态的定高内容区。
        local bodyPanel = modalConfig.body()
        assert(bodyPanel ~= nil, "wizard body should build")
        UI.SetRoot(UI.Panel {
            width = "100%", height = "100%",
            backgroundColor = COLORS.canvas,
            padding = 16,
            children = {
                UI.Panel {
                    flexDirection = "row",
                    width = "100%", height = "100%",
                    children = { bodyPanel },
                },
            },
        }, true)
        print("[PRODUCE_CREW] 构建完成：班底点评区块已随第 2 步渲染，截图人工核对")
    end)
    if not ok then
        print("[PRODUCE_CREW] smoke 失败：" .. tostring(err))
        error(err)
    end
end
