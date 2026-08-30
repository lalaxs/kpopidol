-- _proc/tag_daily_reset_check.lua — 验证制作员工每日词条次数（dailyTagUsed）的跨天重置：
--   1. 当日达到上限后 ProduceDailyTag 被拦截
--   2. 正常在线跨天（Tick 跨过 UTC+8 午夜）→ DayRollover 重置 → 次日可再次产出
--   3. 离线补跑（重登一次性 Tick 8h，CompanyServer 重登路径）跨天 → 重置
--   4. 跳天自愈（补跑被 OFFLINE_CAP 钳制后 state.now 被 raw 赋值对齐现实时间，
--      下一 tick 的 dayKey 对比兜底触发日切）→ 重置
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/tag_daily_reset_check.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Schema = require("IdolCompany.Data.Schema")
        local Catalogs = require("IdolCompany.Data.Catalogs")
        local Time = require("IdolCompany.Core.Time")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})

        -- 注入一名制作员工并保证灵感充足
        local staff = Schema.CreateStaff("composer", { name = "探针员工" })
        sim.state.staff[staff.id] = staff
        sim.state.resources.inspiration = math.max(sim.state.resources.inspiration or 0, 1000)
        local limit = Schema.StaffDailyTagLimit(staff)
        assert(limit > 0, "dailyTagLimit should be > 0")
        local cost = Catalogs.STAFF_TAG_COST or 5

        local function used() return sim.state.staff[staff.id].dailyTagUsed or 0 end

        -- 1) 当日上限拦截
        sim.state.staff[staff.id].dailyTagUsed = limit
        local blocked, blockedMsg = sim:ProduceDailyTag({ staffId = staff.id })
        assert(not blocked, "at-limit ProduceDailyTag should fail")
        assert(tostring(blockedMsg):find("已用完", 1, true), "expect 已用完, got " .. tostring(blockedMsg))
        print("[tag_reset] 1. at-limit blocked OK (limit=" .. tostring(limit) .. ")")

        -- 2) 正常在线跨天：今天 23:00 → Tick 2h 跨过午夜
        local dayStart = Time.DayStart(sim.state.now)
        local at2300 = dayStart + 23 * Time.HOUR
        sim.state.now = at2300
        sim.state.lastTickAt = at2300
        sim.state.dayKey = Time.DayKey(at2300)
        sim.state.staff[staff.id].dailyTagUsed = limit
        sim:Tick(2 * Time.HOUR)
        assert(sim.state.dayKey == Time.DayKey(sim.state.now), "dayKey should follow now")
        assert(sim.state.dayKey ~= Time.DayKey(at2300), "should have crossed midnight")
        assert(used() == 0, "dailyTagUsed should reset after midnight, got " .. tostring(used()))
        local got, gotMsg = sim:ProduceDailyTag({ staffId = staff.id })
        assert(got, "ProduceDailyTag after rollover should succeed: " .. tostring(gotMsg))
        assert(used() == 1, "after one produce, used should be 1, got " .. tostring(used()))
        print("[tag_reset] 2. normal midnight rollover OK (dayKey=" .. tostring(sim.state.dayKey) .. ")")

        -- 3) 离线补跑跨天：重登路径一次性 Tick 8h（20:00 → 次日 04:00）
        local base = Time.DayStart(sim.state.now) + 20 * Time.HOUR
        sim.state.now = base
        sim.state.lastTickAt = base
        sim.state.dayKey = Time.DayKey(base)
        sim.state.staff[staff.id].dailyTagUsed = limit
        sim:Tick(8 * Time.HOUR)
        assert(sim.state.dayKey ~= Time.DayKey(base), "8h catch-up from 20:00 should cross midnight")
        assert(used() == 0, "dailyTagUsed should reset via offline catch-up, got " .. tostring(used()))
        print("[tag_reset] 3. offline catch-up rollover OK (dayKey=" .. tostring(sim.state.dayKey) .. ")")

        -- 4) 跳天自愈：补跑被 OFFLINE_CAP 钳制后，CompanyServer 把 state.now 直接对齐现实时间；
        --    下一 tick 的 dayKey 对比应兜底触发日切并重置
        base = Time.DayStart(sim.state.now) + 10 * Time.HOUR
        sim.state.now = base
        sim.state.lastTickAt = base
        sim.state.dayKey = Time.DayKey(base)
        sim.state.staff[staff.id].dailyTagUsed = limit
        local jumped = base + 30 * Time.HOUR  -- 直接 +30h（模拟 raw 对齐赋值，不走 Tick）
        sim.state.now = jumped
        sim.state.lastTickAt = jumped
        sim:Tick(1)  -- 整 1 秒推进，触发 _Advance 的 dayKey 检查
        assert(Time.DayKey(sim.state.now) ~= Time.DayKey(base), "sim now should be on a later day")
        assert(used() == 0, "dailyTagUsed should self-heal reset on next tick after time jump, got " .. tostring(used()))
        sim.state.resources.inspiration = math.max(sim.state.resources.inspiration or 0, cost)
        local got2, got2Msg = sim:ProduceDailyTag({ staffId = staff.id })
        assert(got2, "ProduceDailyTag after jump-heal should succeed: " .. tostring(got2Msg))
        print("[tag_reset] 4. time-jump self-heal rollover OK (dayKey=" .. tostring(sim.state.dayKey) .. ")")

        print("[tag_reset] ALL PASSED")
    end)
    if not ok then
        print("[tag_reset] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
