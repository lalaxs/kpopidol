-- 星光兑换逻辑验证（headless）：多份兑换 / 每日上限 / 资金不足 / 默认单份
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Catalogs = require("IdolCompany.Data.Catalogs")

        local ex = Catalogs.STARLIGHT.exchange
        local perUse = ex.perUse or 1
        local cashCost = ex.cashCost or 10000
        local dailyLimit = ex.dailyLimit or 2

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        assert(sim.state.resources.cash > 0, "启动资金应 > 0")

        -- 1) 单份兑换（兼容旧行为，无 count 参数）
        local before1 = sim.state.resources.starlight or 0
        local ok1, msg1, r1 = sim:ExchangeStarlight({})
        assert(ok1, "默认单份应成功：" .. tostring(msg1))
        assert(r1 and r1.gained == perUse, "单份获得星光应等于 perUse")
        assert(r1.balance == before1 + perUse, "兑换后余额应增加 perUse")
        assert(sim.state.starlight.exchangeCount == 1, "兑换次数应 +1（实际 " .. tostring(sim.state.starlight.exchangeCount) .. "）")

        -- 2) 多份兑换：count=2（先重置天数，剩余额度=2）
        sim.state.starlight.exchangeDay = nil
        sim.state.starlight.exchangeCount = 0
        local cashBefore = sim.state.resources.cash
        local ok2, msg2, r2 = sim:ExchangeStarlight({ count = 2 })
        assert(ok2, "多份兑换应成功：" .. tostring(msg2))
        assert(r2 and r2.gained == perUse * 2, "2 份应获得 " .. tostring(perUse * 2) .. " 星光（实际 " .. tostring(r2 and r2.gained) .. "）")
        assert(r2.cash == cashBefore - cashCost * 2, "资金应扣除 2 倍成本")
        assert(sim.state.starlight.exchangeCount == 2, "兑换次数应累计为 2（实际 " .. tostring(sim.state.starlight.exchangeCount) .. "）")

        -- 3) 剩余额度不足时应失败（已兑 2/2，再兑 1 份应拒绝）
        local ok3, msg3 = sim:ExchangeStarlight({ count = 1 })
        assert(not ok3, "超过每日上限应失败")
        assert(tostring(msg3):find("上限"), "错误信息应包含「上限」：" .. tostring(msg3))

        -- 4) 重置天数后无参默认兑 1 份
        sim.state.starlight.exchangeDay = nil
        sim.state.starlight.exchangeCount = 0
        local ok4, msg4, r4 = sim:ExchangeStarlight({})
        assert(ok4, "重置后默认单份应成功：" .. tostring(msg4))
        assert(sim.state.starlight.exchangeCount == 1, "无参数应只兑 1 份（实际 " .. tostring(sim.state.starlight.exchangeCount) .. "）")
        assert(r4 and r4.gained == perUse, "无参数获得应等于 perUse")

        -- 5) 资金不足应失败
        sim.state.resources.cash = 0
        sim.state.starlight.exchangeDay = nil
        sim.state.starlight.exchangeCount = 0
        local ok5, msg5 = sim:ExchangeStarlight({ count = 1 })
        assert(not ok5, "资金不足应失败")
        assert(tostring(msg5):find("资金不足"), "错误信息应包含「资金不足」：" .. tostring(msg5))

        -- 6) GetStarLightInfo 只读信息：汇率 + 每日上限 + 剩余额度
        sim.state.resources.cash = 999999
        sim.state.starlight.exchangeDay = nil
        sim.state.starlight.exchangeCount = 0
        local info = sim:GetStarLightInfo()
        assert(info.balance == sim.state.resources.starlight, "balance 应同步")
        assert(info.exchange.perUse == perUse, "perUse 配置读取错误")
        assert(info.exchange.cashCost == cashCost, "cashCost 配置读取错误")
        assert(info.exchange.dailyLimit == dailyLimit, "dailyLimit 配置读取错误")
        assert(info.exchange.remaining == dailyLimit, "剩余额度应为每日上限（实际 " .. tostring(info.exchange.remaining) .. "）")

        print(string.format("[V] 汇率 %d资金=%d星光 · 每日上限 %d · 余额 %d", cashCost, perUse, dailyLimit, info.balance))
        print("[V] ALL PASSED: star exchange multi-count")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
