--[[
  招聘制作班底冒烟测试：
  - StartStaffRecruit 生成 3 人候选池（不入编）
  - 员工姓名采用偶像式随机名（姓+名），不再是「某编曲」式职业名
  - HireStaff 按候选序号录用；候选池被消费后不可重复录用
  - 无候选序号时回退旧路径（直接随机招聘）
]]

function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local LocalCompanySession = require("IdolCompany.Session.LocalCompanySession")
        local Protocol = require("IdolCompany.Net.CompanyProtocol")
        local Schema = require("IdolCompany.Data.Schema")

        local profileStore = {
            LoadGameSave = function() return nil, "not_found" end,
            SaveGameSave = function(state) return true end,
        }
        local sim = SimulationFacade.New()
        local session = LocalCompanySession.New(sim, profileStore, {})
        session:LoadOrBootstrap()
        assert(sim.state and sim.state.version == Schema.STATE_VERSION, "bootstrapped")

        -- 开两档办公室，腾出两个工位：一次候选录用 + 一次旧路径随机录用
        sim.state.rooms.office.level = 3

        local staffBefore = 0
        for _ in pairs(sim.state.staff or {}) do staffBefore = staffBefore + 1 end
        assert(staffBefore >= 1, "new game starts with staff")

        -- 1. 打开招聘候选池
        local okStart, startMessage, pool = session:Execute("StartStaffRecruit", { channel = "normal" })
        assert(okStart, "start staff recruit: " .. tostring(startMessage))
        assert(type(pool) == "table" and type(pool.candidates) == "table", "pool returned")
        assert(#pool.candidates == 3, "pool has 3 candidates")
        assert(sim.state.staffHire and sim.state.staffHire.channel == "normal", "pool stored in state")

        -- 候选人仍不入编
        local staffAfterPool = 0
        for _ in pairs(sim.state.staff or {}) do staffAfterPool = staffAfterPool + 1 end
        assert(staffAfterPool == staffBefore, "candidates not hired into staff")

        -- 2. 姓名风格：偶像式随机名（姓+名单池），不带旧职业名后缀
        local OLD_SUFFIXES = { "制作", "编曲", "词场", "声景", "节拍" }
        for _, candidate in ipairs(pool.candidates) do
            assert(type(candidate.name) == "string" and candidate.name ~= "", "candidate has name")
            assert(candidate.job == "producer" or candidate.job == "composer" or candidate.job == "lyricist", "valid job")
            for _, suffix in ipairs(OLD_SUFFIXES) do
                assert(not string.find(candidate.name, suffix, 1, true), "no old-style suffix in " .. candidate.name)
            end
        end

        -- 3. 按候选录用：扣费、入编、清空候选池
        local cashBefore = sim.state.resources.cash
        local okHire, hireMessage, hired = session:Execute("HireStaff", { channel = "normal", candidateIndex = 1 })
        assert(okHire, "hire by candidate: " .. tostring(hireMessage))
        assert(type(hired) == "table" and hired.name ~= nil, "hired staff returned")
        assert(hired.name == pool.candidates[1].name, "hired the picked candidate")
        assert(sim.state.resources.cash == cashBefore - 2000, "normal recruit fee 2000 deducted")
        assert(sim.state.staff[hired.id] == hired, "hired staff in roster")
        assert(sim.state.staffHire == nil, "pool cleared after hire")

        -- 4. 候选池已消费，无法再按旧序号录用
        local okAgain, againMessage = session:Execute("HireStaff", { channel = "normal", candidateIndex = 1 })
        assert(not okAgain, "stale candidate rejected: " .. tostring(againMessage))
        assert(string.find(againMessage, "候选人已失效", 1, true), "stale message hints reopen, got: " .. tostring(againMessage))

        -- 5. 重新开池 + 旧路径（无候选序号）仍可随机招人
        local okStart2, startMessage2 = session:Execute("StartStaffRecruit", { channel = "advanced" })
        assert(okStart2, "start advanced recruit: " .. tostring(startMessage2))
        assert(sim.state.staffHire and #sim.state.staffHire.candidates == 3, "advanced pool generated")
        local cashBefore2 = sim.state.resources.cash
        local okLegacy, legacyMessage = session:Execute("HireStaff", { channel = "advanced" })
        assert(okLegacy, "legacy random hire: " .. tostring(legacyMessage))
        assert(sim.state.resources.cash == cashBefore2 - 5000, "advanced recruit fee 5000 deducted")
        assert(sim.state.staffHire == nil, "pool cleared after legacy hire")

        -- 6. 工位已满时，招聘被拦截并引导去「房间」页升级办公室
        local okFull, fullMessage = session:Execute("StartStaffRecruit", { channel = "normal" })
        assert(not okFull, "capacity full blocks recruit: " .. tostring(fullMessage))
        assert(string.find(fullMessage, "升级办公室", 1, true), "capacity message guides upgrade, got: " .. tostring(fullMessage))
        assert(string.find(fullMessage, "房间", 1, true), "capacity message points to rooms page, got: " .. tostring(fullMessage))

        -- 7. 无效渠道/序号被协议层拒绝
        local okBadChannel = session:CanExecute("StartStaffRecruit")
        assert(okBadChannel, "StartStaffRecruit registered")
        assert(Protocol.IsRemoteCommandAllowed("StartStaffRecruit"), "StartStaffRecruit remote allowed")
        assert(Protocol.IsRemoteCommandAllowed("HireStaff"), "HireStaff remote allowed")
        local packed, packMessage = Protocol.PackCommand("StartStaffRecruit", { channel = "advanced" })
        assert(type(packed) == "table" and packed.command == "StartStaffRecruit" and packed.params.channel == "advanced",
            "pack StartStaffRecruit: " .. tostring(packMessage))
        local packedHire, hirePackMessage = Protocol.PackCommand("HireStaff", { channel = "normal", candidateIndex = 3 })
        assert(type(packedHire) == "table" and packedHire.params.candidateIndex == 3,
            "pack HireStaff with candidateIndex: " .. tostring(hirePackMessage))
        local okBad, badMessage = session:Execute("StartStaffRecruit", { channel = "platinum" })
        assert(not okBad, "invalid channel rejected: " .. tostring(badMessage))
        local okBadIndex, badIndexMessage = session:Execute("HireStaff", { channel = "normal", candidateIndex = 0 })
        assert(not okBadIndex, "invalid candidate index rejected: " .. tostring(badIndexMessage))

        print("[STAFF RECRUIT SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[STAFF RECRUIT SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
