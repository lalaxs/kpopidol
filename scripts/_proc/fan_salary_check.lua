-- 巨星身价回归验证：偶像日薪随个人粉上涨（dailySalary = baseSalary + fanBonus）。
-- 覆盖：新签偶像基数一致 / 少量粉丝近似无加成 / 大量粉丝显著涨薪 /
--       老存档（无 baseSalary）惰性迁移 / retired 日薪冻结 / 日切涨薪通知 /
--       音源收入（粉丝拉动播放 → 播放变现）。
function Start()
    local ok, err = pcall(function()
        local Schema = require("IdolCompany.Data.Schema")
        local Catalogs = require("IdolCompany.Data.Catalogs")
        local CompanyService = require("IdolCompany.Domain.CompanyService")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local MusicChartService = require("IdolCompany.Domain.MusicChartService")
        local Time = require("IdolCompany.Core.Time")

        local cfg = Catalogs.SALARY_FAN
        assert(cfg and cfg.coef and cfg.base, "SALARY_FAN config missing")

        -- 1. 新签偶像：baseSalary 与 dailySalary 一致
        local idol = Schema.CreateIdol({ name = "测试星" })
        assert(idol.baseSalary == idol.dailySalary,
            "fresh idol baseSalary should equal dailySalary")

        -- 2. 少量粉丝（<100）：加成不足一档取整，日薪基本不动
        idol.personalFans = 80
        local _, lowSalary = Schema.ApplyIdolFanSalary(idol)
        assert(math.abs(lowSalary - idol.baseSalary) <= 50,
            "low fans should barely change salary, got " .. tostring(lowSalary))

        -- 3. 百万个人粉：显著涨薪
        idol.personalFans = 1000000
        local _, highSalary = Schema.ApplyIdolFanSalary(idol)
        assert(highSalary >= idol.baseSalary + 1000,
            "1M fans should raise salary by >=1000, got +" .. tostring(highSalary - idol.baseSalary))

        -- 4. 老存档惰性迁移：无 baseSalary 时以现 dailySalary 为基数
        local legacy = { dailySalary = 2000, personalFans = 500000, status = "idle" }
        local oldSalary, newSalary = Schema.ApplyIdolFanSalary(legacy)
        assert(legacy.baseSalary == 2000, "legacy idol should migrate baseSalary=2000")
        assert(newSalary > oldSalary, "legacy idol with 500k fans should get a raise")
        print(string.format("[fan_salary] legacy: %d -> %d (500k fans)",
            math.floor(oldSalary), math.floor(newSalary)))

        -- 5. retired：日薪冻结不变
        local retired = { dailySalary = 1500, baseSalary = 1500, personalFans = 9999999, status = "retired" }
        Schema.ApplyIdolFanSalary(retired)
        assert(retired.dailySalary == 1500, "retired idol salary should stay frozen")

        -- 6. 日切集成：涨薪通知推送
        local sim = SimulationFacade.New()
        local target
        for _, one in pairs(sim.state.idols) do
            if one.status ~= "retired" then target = one break end
        end
        assert(target, "new game should have at least one idol")
        local before = target.dailySalary
        target.personalFans = 5000000
        CompanyService.DayRollover(sim, "2099-01-02")
        assert(target.dailySalary > before, "DayRollover should raise salary for 5M-fan idol")
        local notified = false
        for _, notice in ipairs(sim.state.notices or {}) do
            if string.find(notice.text or "", "日薪随粉丝", 1, true) then notified = true break end
        end
        assert(notified, "DayRollover should push a fan-salary notice")
        print(string.format("[fan_salary] DayRollover: %s %d -> %d, notice pushed",
            target.name, math.floor(before), math.floor(target.dailySalary)))

        -- 7. 音源收入：路人粉拉动播放量 → 播放变现（粉丝越多收入越高）
        local songId, groupId, releaseId = "song_t1", "group_t1", "rel_t1"
        sim.state.songs[songId] = {
            id = songId, title = "测试曲", quality = 80, dims = { hook = 60 }, state = "released",
        }
        local memberIds = {}
        for id in pairs(sim.state.idols) do table.insert(memberIds, id) end
        sim.state.groups[groupId] = {
            id = groupId, name = "测试团", memberIds = memberIds, groupFans = 0, status = "idle",
        }
        for _, one in pairs(sim.state.idols) do
            one.casualFans = (one.casualFans or 0) + 300000
            one.personalFans = (one.casualFans or 0) + (one.loyalFans or 0)
        end
        sim.state.releases[releaseId] = {
            id = releaseId, title = "测试专辑", titleSongId = songId, groupId = groupId,
            publishedAt = sim.state.now - Time.HOUR,
            windowEndsAt = sim.state.now + 7 * Time.DAY,
            promo = { sales = { units = 0, revenue = 0 } },
        }
        local cashBefore = sim.state.resources.cash
        local streamGain = MusicChartService.SettleDailyRevenue(sim)
        assert(streamGain >= 5000,
            "release with ~600k casual fans should earn >=5000 stream revenue, got " .. tostring(streamGain))
        assert(sim.state.resources.cash == cashBefore + streamGain,
            "stream revenue should be added to cash")
        assert((sim.state.releases[releaseId].promo.sales.streamRevenue or 0) == streamGain,
            "cumulative streamRevenue should be recorded on release")
        print(string.format("[fan_salary] stream revenue: %d (cash %d -> %d)",
            math.floor(streamGain), math.floor(cashBefore), math.floor(sim.state.resources.cash)))

        -- 8. 粉丝见面会：低粉亏（门票 < 报名费 2000），高粉赚
        -- 见面会收入吃「组合粉」口径：先把成员个人粉清零，组合粉完全由 dedicatedFans 控制
        local ActivityService = require("IdolCompany.Domain.ActivityService")
        local DomainShared = require("IdolCompany.Domain.Shared")
        local savedFans = {}
        for _, id in ipairs(memberIds) do
            local one = sim.state.idols[id]
            savedFans[id] = { casual = one.casualFans or 0, loyal = one.loyalFans or 0 }
            one.casualFans, one.loyalFans, one.personalFans = 0, 0, 0
        end
        local function setGroupFans(target)
            local memberFans = 0
            for _, id in ipairs(memberIds) do
                local one = sim.state.idols[id]
                if one then memberFans = memberFans + (one.personalFans or 0) end
            end
            sim.state.groups[groupId].dedicatedFans = math.max(0, target - memberFans)
            DomainShared.SyncGroupFans(sim)
        end
        setGroupFans(10000)
        local cashA = sim.state.resources.cash
        ActivityService.SettleActivity(sim, {
            activityId = "fansign", groupId = groupId, idolIds = memberIds, scope = "group",
        })
        local lowGain = sim.state.resources.cash - cashA
        assert(lowGain < 2000,
            "fansign at 10k group fans should earn less than the 2000 fee, got " .. tostring(lowGain))
        print(string.format("[fan_salary] fansign @10k fans: +%d (< 2000 fee = loss)", math.floor(lowGain)))

        setGroupFans(1000000)
        local cashB = sim.state.resources.cash
        ActivityService.SettleActivity(sim, {
            activityId = "fansign", groupId = groupId, idolIds = memberIds, scope = "group",
        })
        local highGain = sim.state.resources.cash - cashB
        assert(highGain > 2000,
            "fansign at 1M group fans should out-earn the 2000 fee, got " .. tostring(highGain))
        print(string.format("[fan_salary] fansign @1M fans: +%d (> 2000 fee = profit)", math.floor(highGain)))

        -- 9. 综艺出场费：收视人次变现（吃公司粉乘区），result.appearanceFee 与入账一致
        for _, id in ipairs(memberIds) do
            local one = sim.state.idols[id]
            one.casualFans = savedFans[id].casual
            one.loyalFans = savedFans[id].loyal
            one.personalFans = one.casualFans + one.loyalFans
        end
        DomainShared.SyncCompanyFans(sim)
        local ShowService = require("IdolCompany.Domain.ShowService")
        local varietyShow = {
            id = "show_t1", defId = "variety_test", name = "测试综艺",
            category = "variety", difficulty = 1, startAt = sim.state.now,
        }
        local cashC = sim.state.resources.cash
        ShowService.SettleShow(sim, sim.state.releases[releaseId], varietyShow)
        local feeGain = sim.state.resources.cash - cashC
        assert(feeGain > 0, "variety settle should pay appearance fee, got " .. tostring(feeGain))
        assert((varietyShow.result.appearanceFee or 0) == feeGain,
            "result.appearanceFee should equal cash delta")
        local feeNotified = false
        for _, notice in ipairs(sim.state.notices or {}) do
            if string.find(notice.text or "", "出场费", 1, true) then feeNotified = true break end
        end
        assert(feeNotified, "variety settle notice should mention appearance fee")
        print(string.format("[fan_salary] variety appearance fee: +%d", math.floor(feeGain)))

        print("[fan_salary] ALL PASSED")
    end)
    if not ok then
        print("[fan_salary] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
