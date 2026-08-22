function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local gatewayMod = require("IdolCompany.Net.CompanyCommandGateway")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local gw = gatewayMod.New(sim)

        local function exec(cmd, payload)
            local okCmd, msg, result = gw:Execute(cmd, payload or {})
            assert(okCmd, cmd .. " failed: " .. tostring(msg))
            return result
        end

        -- 试镜：普通档 9 卡（开场费收星光，签约费仍为资金）
        sim.state.resources.starlight = 100 -- 测试用：直接给星光
        local cashBefore = sim.state.resources.cash
        exec("StartAudition", { tier = "normal" })
        local audition = sim:GetAudition()
        assert(audition and audition.active, "audition active")
        assert(#audition.cards == 9, "9 cards")
        assert(sim.state.resources.starlight == 100 - 1, "star fee deducted")
        assert(sim.state.resources.cash == cashBefore, "opening fee not charged in cash")

        -- 签约第 1 张
        local fee1 = audition.cards[1].signingFee
        local cash2 = sim.state.resources.cash
        exec("SignTrainee", { cardIndex = 1 })
        assert(audition.cards[1].signed, "card signed")
        assert(sim.state.resources.cash == cash2 - fee1, "signing fee")
        local idolCount = 0
        for _ in pairs(sim.state.idols) do idolCount = idolCount + 1 end
        assert(idolCount >= 7, "seed 6 + 1 signed") -- 6 seed + 1

        -- 再签一张
        exec("SignTrainee", { cardIndex = 2 })
        exec("EndAudition", {})
        assert(not sim.state.audition.active, "audition ended")

        -- 建团（用未入团新人）
        local freeIds = {}
        for _, idol in ipairs(sim:GetIdols()) do
            if not idol.groupId then table.insert(freeIds, idol.id) end
        end
        assert(#freeIds >= 1, "free idols")
        local take = {}
        for i = 1, math.min(3, #freeIds) do table.insert(take, freeIds[i]) end
        local roles = {}
        local fallbackRoles = { "leader", "main_vocal", "main_dance" }
        for i, idolId in ipairs(take) do
            roles[idolId] = fallbackRoles[i] or "visual"
        end
        exec("CreateGroup", {
            name = "M3 Test Group",
            memberIds = take,
            groupStyle = "cool",
            roles = roles,
        })
        local groups = sim:GetGroups()
        local found
        for _, g in ipairs(groups) do
            if g.name == "M3 Test Group" then found = g end
        end
        assert(found, "group created")
        assert(found.form ~= nil, "form set")

        -- 练习推筹备：先准备发行
        local idle = sim:GetIdleSongs()
        assert(#idle >= 1, "idle song")
        exec("CreateReleasePlan", {
            groupId = found.id,
            type = "single",
            title = "M3 Prep Song",
            windowDays = 3,
            titleSongId = idle[1].id,
            bsideSongIds = {},
        })
        local release = sim:GetActiveRelease(found.id)
        assert(release and release.state == "preparing", "preparing")

        exec("PlaceMembersInRoom", {
            groupId = found.id,
            roomId = "practice_1",
        })
        exec("StartPractice", {
            target = "prep_vocal",
            intensity = "hard",
            hours = 4,
            roomId = "practice_1",
        })
        -- 推进时间 4 小时
        sim.state.debugSpeed = 1
        sim:Tick(4 * 3600)
        release = sim.state.releases[release.id]
        assert((release.prep.vocal or 0) > 0, "vocal prep advanced: " .. tostring(release.prep.vocal))

        exec("StartPractice", {
            target = "prep_dance",
            intensity = "hard",
            hours = 4,
            roomId = "practice_1",
        })
        sim:Tick(4 * 3600)
        release = sim.state.releases[release.id]
        assert((release.prep.dance or 0) > 0, "dance prep advanced")

        -- 休息
        exec("StartRest", { hours = 1, groupId = found.id })
        sim:Tick(3600)

        -- 老师
        exec("HireTeacher", { subject = "vocal" })
        local teacherId
        for id in pairs(sim.state.teachers) do teacherId = id break end
        assert(teacherId, "teacher hired")
        exec("AssignTeacher", { teacherId = teacherId, practiceRoomId = "practice_1" })
        assert(sim.state.teachers[teacherId].practiceRoomId == "practice_1", "teacher assigned")

        -- 扩建
        local roomsBefore = #sim.state.rooms.practice.rooms
        exec("ExpandPracticeRoom", {})
        assert(#sim.state.rooms.practice.rooms == roomsBefore + 1, "room expanded")

        -- 解散（筹备中应失败）
        local okDisband, msg = gw:Execute("DisbandGroup", { groupId = found.id })
        assert(not okDisband, "should block disband during release")

        -- 取消发行后再解散
        exec("CancelReleasePlan", { releaseId = release.id })
        exec("DisbandGroup", { groupId = found.id })
        assert(sim.state.groups[found.id] == nil, "disbanded")

        print("[M3 SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[M3 SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
