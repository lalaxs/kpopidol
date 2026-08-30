-- _proc/profile_tip_hit_probe.lua — 复现档案页「心情」感叹号点击无 tips 的问题：
--   真实构建 BuildProfileBody → UI.Layout() → 在感叹号中心模拟 PointerDown/Up，
--   打印 UI.FindWidgetAt 的实际命中者与各层布局矩形，定位点击链路断点。
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/profile_tip_hit_probe.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local LumenTheme = require("IdolCompany.UI.LumenTheme")
        local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local WeiboService = require("IdolCompany.Domain.WeiboService")

        print(string.format("[probe] screen %sx%s", tostring(UI.GetWidth and UI.GetWidth()), tostring(UI.GetHeight and UI.GetHeight())))
        local themeDef = LumenTheme.Create(UI)
        UI.Init({ theme = themeDef.theme, scale = UI.Scale.DEFAULT })

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local okGroup, gmsg = sim:DebugEnsureGroup({})
        assert(okGroup, "DebugEnsureGroup: " .. tostring(gmsg))
        local group = sim:GetGroups()[1]
        local idols = sim:GetIdols()
        assert(#idols >= 1, "has idols")
        local idol = idols[1]

        -- 直接注入一条个人趋势，保证感叹号出现
        WeiboService.SubmitEvent(sim, {
            text = idol.name .. "舞台圈粉", heat = 50, source = "idol_good",
            tone = "good", targetType = "idol", targetId = idol.id,
            memberName = idol.name, detail = "探针趋势正文。",
        })
        local trends = sim:GetIdolTrends(idol.id)
        print("[probe] idol trends = " .. #trends)
        assert(#trends >= 1, "trend should exist")

        -- 构建真实档案 body
        local clicked = false
        local ctx = {
            UI = UI,
            COLORS = themeDef.colors,
            PANEL_SHADOW = themeDef.panelShadow,
            simulation = sim,
            OpenModal = function(config) config = config end,
            SetNotice = function(text) print("[notice] " .. tostring(text)) end,
        }
        local body = IdolWidgets.BuildProfileBody(ctx, idol)
        assert(body, "profile body built")

        -- 找到感叹号徽章（含 onClick 的小 Panel）与其内部 "!" Label
        local badgePanel, badgeLabel
        local function walk(w)
            if not w then return end
            local props = w.props or {}
            if props.onClick and props.width == 15 and props.height == 15 and not badgePanel then
                badgePanel = w
            end
            if props.text == "!" and not badgeLabel then badgeLabel = w end
            for _, c in ipairs(w.children or {}) do walk(c) end
            if w.bodyChildren_ then for _, c in ipairs(w.bodyChildren_) do walk(c) end end
        end
        walk(body)
        print(string.format("[probe] badgePanel=%s badgeLabel=%s",
            tostring(badgePanel ~= nil), tostring(badgeLabel ~= nil)))
        assert(badgePanel and badgeLabel, "badge not found in tree")

        -- 劫持 onClick 观察是否触发
        local origOnClick = badgePanel.props.onClick
        badgePanel.props.onClick = function(self, event)
            clicked = true
            print("[probe] badge onClick FIRED")
            if origOnClick then return origOnClick(self, event) end
        end

        UI.SetRoot(body)
        UI.Layout()

        local function rect(name, w)
            local l = w and w:GetAbsoluteLayoutForHitTest() or nil
            if not l then print(string.format("[probe] %-14s nil", name)) return nil end
            print(string.format("[probe] %-14s x=%.1f y=%.1f w=%.1f h=%.1f", name, l.x, l.y, l.w, l.h))
            return l
        end

        local bl = rect("badgeLabel", badgeLabel)
        rect("badgePanel", badgePanel)
        -- 逐层向上打印容器矩形
        local p = badgePanel.parent
        local depth = 0
        while p and depth < 8 do
            rect("parent" .. depth, p)
            p = p.parent
            depth = depth + 1
        end

        if not bl or bl.w <= 0 or bl.h <= 0 then
            print("[probe] FAIL: badge layout invalid")
            engine:Exit()
            return
        end

        local cx, cy = bl.x + bl.w / 2, bl.y + bl.h / 2
        print(string.format("[probe] tap at (%.1f, %.1f)", cx, cy))

        local hit = UI.FindWidgetAt and UI.FindWidgetAt(cx, cy) or nil
        if hit then
            local hp = hit.props or {}
            print(string.format("[probe] FindWidgetAt -> %s text=%s hasOnClick=%s",
                tostring(hit.class and hit.class.name or hit.__name or "widget"),
                tostring(hp.text), tostring(hp.onClick ~= nil)))
        else
            print("[probe] FindWidgetAt -> nil")
        end

        -- 模拟点击（base px 坐标）
        UI.HandlePointerDown({ x = cx, y = cy, pointerId = 1 })
        UI.HandlePointerUp({ x = cx, y = cy, pointerId = 1 })

        print("[probe] clicked = " .. tostring(clicked))
        print("[probe] " .. (clicked and "PASS: onClick reachable" or "FAIL: onClick NOT reachable"))
    end)
    if not ok then
        print("[profile_tip_hit_probe] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
