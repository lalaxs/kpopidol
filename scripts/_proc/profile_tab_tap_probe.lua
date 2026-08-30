-- _proc/profile_tab_tap_probe.lua — 全链路验证档案页签真实点击：
--   BuildProfileBody 作为 root（与真机弹窗内容同一棵树）→ UI.Layout() →
--   在「评价」胶囊中心模拟 PointerDown/Up（走 UI 真实命中链路，非直接调 onClick）→
--   RefreshModal 桩重建 body → 断言评价内容出现；再点「属性」切回。
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/profile_tab_tap_probe.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local LumenTheme = require("IdolCompany.UI.LumenTheme")
        local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
        local Shared = require("IdolCompany.UI.Shared")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")

        local themeDef = LumenTheme.Create(UI)
        UI.Init({ theme = themeDef.theme, scale = UI.Scale.DEFAULT })

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local okGroup, gmsg = sim:DebugEnsureGroup({})
        assert(okGroup, "DebugEnsureGroup: " .. tostring(gmsg))
        local idol = sim:GetIdols()[1]
        idol.gender = "F"
        idol.personality = "gentle"
        idol.stats = idol.stats or {}
        idol.stats.vocal, idol.stats.dance = 88, 42
        idol.personalFans, idol.loyalFans, idol.haters = 12000, 3600, 260

        local function collectTexts(widget, out)
            out = out or {}
            if not widget then return out end
            local text = widget.props and widget.props.text
            if type(text) == "string" then table.insert(out, text) end
            for _, child in ipairs(widget.children or {}) do collectTexts(child, out) end
            if widget.bodyChildren_ then for _, c in ipairs(widget.bodyChildren_) do collectTexts(c, out) end end
            if widget.contentContainer_ then collectTexts(widget.contentContainer_, out) end
            return out
        end

        local function has(t, x)
            for _, v in ipairs(t) do if v == x then return true end end
            return false
        end

        local function findChip(root, target)
            local found
            local function walk(w)
                if not w or found then return end
                local props = w.props or {}
                if props.onClick then
                    local kids = w.children or {}
                    if #kids == 1 and kids[1].props and kids[1].props.text == target then
                        found = w
                        return
                    end
                end
                for _, child in ipairs(w.children or {}) do walk(child) end
                if w.bodyChildren_ then for _, c in ipairs(w.bodyChildren_) do walk(c) end end
                if w.contentContainer_ then walk(w.contentContainer_) end
            end
            walk(root)
            return found
        end

        local refreshCount = 0
        local ctx = {
            UI = UI,
            COLORS = themeDef.colors,
            PANEL_SHADOW = themeDef.panelShadow,
            simulation = sim,
            OpenModal = function(config) config = config end,
            CloseModal = function() end,
            RefreshModal = function() refreshCount = refreshCount + 1 end,
            SetNotice = function(text) print("[notice] " .. tostring(text)) end,
        }

        local function buildBody()
            Shared.ui.profileTab = Shared.ui.profileTab or "attrs"
            return IdolWidgets.BuildProfileBody(ctx, idol)
        end

        -- 1. 默认属性页签，页签行在最顶部（kids 第一个）
        Shared.ui.profileTab = "attrs"
        local body = buildBody()
        UI.SetRoot(body)
        UI.Layout()
        for _ = 1, 3 do UI.Update(0.016) end
        UI.Layout()
        local texts = collectTexts(body)
        assert(has(texts, "属性") and has(texts, "评价"), "tabs exist")
        print("[probe] 1. default attrs tab OK")

        -- 2. 真实指针点击「评价」
        local chip = findChip(body, "评价")
        assert(chip, "reviews chip found")
        local l = chip:GetAbsoluteLayoutForHitTest()
        print(string.format("[probe] 评价 chip rect x=%.0f y=%.0f w=%.0f h=%.0f", l.x, l.y, l.w, l.h))
        assert(l.w == l.w and l.h == l.h and l.w > 0 and l.h > 0, "chip layout valid")
        local cx, cy = l.x + l.w / 2, l.y + l.h / 2
        local hit = UI.FindWidgetAt(cx, cy)
        assert(hit, "tap point hits a widget")
        UI.HandlePointerDown({ x = cx, y = cy, pointerId = 1 })
        UI.HandlePointerUp({ x = cx, y = cy, pointerId = 1 })
        assert(Shared.ui.profileTab == "reviews", "tab state switched by real tap")
        assert(refreshCount == 1, "RefreshModal fired, got " .. refreshCount)
        print("[probe] 2. real tap on 评价 -> state+RefreshModal OK")

        -- 3. 重建后的 body 展示评价内容（模拟 ModalController:Refresh 的 body() 重执行）
        body = buildBody()
        UI.SetRoot(body)
        UI.Layout()
        texts = collectTexts(body)
        assert(has(texts, "粉丝") and has(texts, "路人") and has(texts, "死忠") and has(texts, "黑粉"), "fan summary visible")
        assert(not has(texts, "健康") and not has(texts, "心情") and not has(texts, "日薪"),
            "reviews tab should hide idol header info")
        local ProfileReviews = require("IdolCompany.UI.ProfileReviews")
        local preview = ProfileReviews.Generate(idol)
        assert(#preview >= 5, "comments generated")
        for _, c in ipairs(preview) do
            assert(has(texts, c.text), "comment rendered: " .. tostring(c.text))
        end
        print("[probe] 3. rebuilt body shows reviews (rows=" .. #preview .. ")")

        -- 4. 点「属性」切回
        body = buildBody()
        UI.SetRoot(body)
        UI.Layout()
        chip = findChip(body, "属性")
        assert(chip, "attrs chip found")
        local l2 = chip:GetAbsoluteLayoutForHitTest()
        UI.HandlePointerDown({ x = l2.x + l2.w / 2, y = l2.y + l2.h / 2, pointerId = 2 })
        UI.HandlePointerUp({ x = l2.x + l2.w / 2, y = l2.y + l2.h / 2, pointerId = 2 })
        assert(Shared.ui.profileTab == "attrs", "switch back by real tap")
        print("[probe] 4. switch back to attrs OK")

        -- 5. 页签位于顶部：页签行应贴近弹窗内容顶端
        body = buildBody()
        UI.SetRoot(body)
        UI.Layout()
        chip = findChip(body, "评价")
        local tabRect = chip:GetAbsoluteLayoutForHitTest()
        assert(tabRect.y == tabRect.y and tabRect.y < 100,
            string.format("tabs should be at top, got y=%.0f", tabRect.y))
        print(string.format("[probe] 5. tabs on top OK (tab.y=%.0f)", tabRect.y))

        -- 6. 弹窗高度恒定：属性/评价两个页签下 body 根面板高度一致（固定高度，不随内容伸缩）
        local function bodyHeight()
            local b = buildBody()
            UI.SetRoot(b)
            UI.Layout()
            for _ = 1, 2 do UI.Update(0.016) end
            UI.Layout()
            local r = b:GetAbsoluteLayoutForHitTest()
            return r.h
        end
        Shared.ui.profileTab = "attrs"
        local hAttrs = bodyHeight()
        Shared.ui.profileTab = "reviews"
        local hReviews = bodyHeight()
        Shared.ui.profileTab = "attrs"
        assert(hAttrs == hReviews and hAttrs == hAttrs,
            string.format("modal height should be constant: attrs=%.1f reviews=%.1f", hAttrs, hReviews))
        print(string.format("[probe] 6. constant height OK (%.0f == %.0f)", hAttrs, hReviews))

        print("[profile_tab_tap_probe] ALL PASS")
    end)
    if not ok then
        print("[profile_tab_tap_probe] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
