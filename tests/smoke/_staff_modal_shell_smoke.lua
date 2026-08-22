--[[
  员工弹窗依赖回归测试：
  修复 ProducePage 中 `StaffModalShell` 被局部函数遮蔽导致
  `deps.StaffModalShell.Build` 对函数取索引崩溃的问题。
]]

function Start()
    local ok, err = pcall(function()
        -- 1. StaffModalShell 模块必须暴露 Build
        local StaffModalShell = require("IdolCompany.UI.StaffModalShell")
        assert(type(StaffModalShell.Build) == "function", "StaffModalShell.Build exists")

        -- 2. ProducePage 模块可正常加载（此前因遮蔽/依赖问题可能运行时崩溃）
        local M2Pages = {}
        local ProducePage = require("IdolCompany.UI.ProducePage")
        ProducePage(M2Pages)
        assert(type(M2Pages.OpenStaffProfile) == "function", "OpenStaffProfile registered")
        assert(type(M2Pages.OpenStaffTrain) == "function", "OpenStaffTrain registered")

        -- 3. 模拟 StaffModals.OpenProfile 的调用链：deps.StaffModalShell.Build(ctx, config)
        local StaffModals = require("IdolCompany.UI.StaffModals")
        local deps = { StaffModalShell = StaffModalShell }
        local ctx = { COLORS = { text = {}, surface = {} } }
        local config = deps.StaffModalShell.Build(ctx, { key = "staff_profile", title = "制作人" })
        assert(type(config) == "table", "build returns config table")
        assert(config.key == "staff_profile", "config merged")
        assert(type(StaffModals.OpenProfile) == "function", "OpenProfile callable")

        print("[STAFF MODAL SHELL SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[STAFF MODAL SHELL SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
