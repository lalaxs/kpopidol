-- 验证修复：
--  1) 日常活动重复报名不再提示"已有档期"（BookActivity 档期检查已移除）
--  2) 组合页点击组合进入详情不再报 Time.FormatHm nil（GroupsPageDetail require 已补齐）
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local LumenTheme = require("IdolCompany.UI.LumenTheme")
        local themeDef = LumenTheme.Create(UI)
        local COLORS = themeDef.colors
        local PANEL_SHADOW = themeDef.panelShadow

        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Time = require("IdolCompany.Core.Time")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")
        -- 日常活动参与门槛（minGroupFans）测试豁免：本探针测重复报名机制，不测门槛
        group.dedicatedFans = 100000

        -- ===== 验证 1：日常活动重复报名 =====
        local ok1, msg1 = sim:BookActivity({ groupId = group.id, activityId = "social", scope = "group" })
        assert(ok1, "第一次报名失败: " .. tostring(msg1))
        print("[V] 第一次报名成功: " .. tostring(msg1))
        assert(#(sim.state.schedules or {}) == 1, "第一次报名后应有 1 条活动档期")

        -- 成员正在活动进行中，立即重复报名同一活动（修复前会提示"已有档期"）
        local ok2, msg2 = sim:BookActivity({ groupId = group.id, activityId = "social", scope = "group" })
        assert(ok2, "重复报名被拦截（修复未生效）: " .. tostring(msg2))
        print("[V] 重复报名成功（不再提示已有档期）: " .. tostring(msg2))
        assert(#(sim.state.schedules or {}) == 2, "重复报名后应有 2 条活动档期")

        -- 个人 scope 重复报名也验证（magazine：member 活动，组合粉丝门槛 2000）
        local memberId = group.memberIds[1]
        local ok3, msg3 = sim:BookActivity({
            groupId = group.id, activityId = "magazine", scope = "member", idolIds = { memberId },
        })
        assert(ok3, "个人重复报名被拦截（修复未生效）: " .. tostring(msg3))
        print("[V] 个人重复报名成功: " .. tostring(msg3))

        -- ===== 验证 2：组合页详情构建（GroupsPageDetail） =====
        local Shared = require("IdolCompany.UI.Shared")
        local M2Pages = require("IdolCompany.UI.M2Pages")
        require("IdolCompany.UI.GroupsPage")(M2Pages)
        Shared.ui.groupsView = "detail"
        Shared.ui.selectedGroupId = group.id
        local ctx = {
            UI = UI,
            COLORS = COLORS,
            PANEL_SHADOW = PANEL_SHADOW,
            simulation = sim,
            Rebuild = function() end,
            OpenModal = function() end,
            CloseModal = function() end,
            RefreshModal = function() end,
            SetNotice = function() end,
            SelectPage = function() end,
        }
        local children = M2Pages.BuildGroups(ctx)
        assert(type(children) == "table", "BuildGroups 应返回 children 表")
        local hasRunning = false
        for _, row in ipairs(sim.state.schedules or {}) do
            if row.groupId == group.id and (row.endsAt or 0) > sim.state.now then
                hasRunning = true break
            end
        end
        assert(hasRunning, "应存在进行中通告")
        -- 进行中通告包含 Time.FormatHm 文案，能构建即代表不再报 nil
        print("[V] GroupsPageDetail 构建成功，children=" .. #children .. "（含进行中通告）")
        print("[V] ALL PASSED")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
