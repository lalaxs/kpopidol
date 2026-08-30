-- 复现服务端报错：用内存 mock serverCloud 驱动 CompanyServer 的全部无保护热路径
-- 覆盖：GlobalHotBoard 全流程 / SimulationFacade Tick+存档往返 / Repository Save+Load / 离线趋势结算
-- 沙箱 Lua 无 debug 库，回退为仅返回错误消息
local debugLib = type(debug) == "table" and debug or {
    traceback = function(e) return tostring(e) end,
}

local passCount, failCount = 0, 0
local function Run(name, fn)
    local ok, err = xpcall(fn, function(e) return debugLib.traceback(e, 2) end)
    if ok then
        passCount = passCount + 1
        print("[PASS] " .. name)
    else
        failCount = failCount + 1
        print("[FAIL] " .. name .. "\n" .. tostring(err))
    end
end

-- ===== 内存版 serverCloud mock =====
local function NewMockCloud()
    local cloud = {
        scores = {},   -- [uid] = { key = value }
        iscores = {},  -- [uid] = { key = int }
        lists = {},    -- [uid] = { key = { {value=...}, ... } }
    }

    function cloud:Get(uid, key, events)
        local bucket = self.scores or cloud.scores
        bucket = cloud.scores[uid] or {}
        if events and events.ok then events.ok({ [key] = bucket[key] }) end
    end

    function cloud:Set(uid, key, value, events)
        cloud.scores[uid] = cloud.scores[uid] or {}
        cloud.scores[uid][key] = value
        if events and events.ok then events.ok() end
    end

    function cloud:SetInt(uid, key, value, events)
        cloud.iscores[uid] = cloud.iscores[uid] or {}
        cloud.iscores[uid][key] = value
        if events and events.ok then events.ok() end
    end

    function cloud:BatchGet(uid)
        local cloudRef = cloud
        local req = { keys = {}, players = {}, uid = uid }
        function req:Key(key) table.insert(self.keys, key) return self end
        function req:Player(pid) table.insert(self.players, pid) return self end
        function req:Fetch(events)
            if #self.players > 0 then
                local results = {}
                for _, pid in ipairs(self.players) do
                    table.insert(results, {
                        userId = pid,
                        score = cloudRef.scores[pid] or {},
                        iscore = cloudRef.iscores[pid] or {},
                    })
                end
                if events and events.ok then events.ok(results) end
            else
                local scores, iscores = {}, {}
                for _, key in ipairs(self.keys) do
                    scores[key] = (cloudRef.scores[self.uid] or {})[key]
                    iscores[key] = (cloudRef.iscores[self.uid] or {})[key]
                end
                if events and events.ok then events.ok(scores, iscores) end
            end
        end
        return req
    end

    function cloud:BatchCommit(_description)
        local tx = { ops = {} }
        function tx:ScoreSet(uid, key, value) table.insert(self.ops, { kind = "set", uid = uid, key = key, value = value }) end
        function tx:ScoreSetInt(uid, key, value) table.insert(self.ops, { kind = "setint", uid = uid, key = key, value = value }) end
        function tx:ScoreAddInt(uid, key, delta) table.insert(self.ops, { kind = "addint", uid = uid, key = key, value = delta }) end
        function tx:ListAdd(uid, key, value) table.insert(self.ops, { kind = "listadd", uid = uid, key = key, value = value }) end
        function tx:Commit(events)
            for _, op in ipairs(self.ops) do
                if op.kind == "set" then
                    cloud.scores[op.uid] = cloud.scores[op.uid] or {}
                    cloud.scores[op.uid][op.key] = op.value
                elseif op.kind == "setint" then
                    cloud.iscores[op.uid] = cloud.iscores[op.uid] or {}
                    cloud.iscores[op.uid][op.key] = op.value
                elseif op.kind == "addint" then
                    cloud.iscores[op.uid] = cloud.iscores[op.uid] or {}
                    cloud.iscores[op.uid][op.key] = (cloud.iscores[op.uid][op.key] or 0) + op.value
                elseif op.kind == "listadd" then
                    cloud.lists[op.uid] = cloud.lists[op.uid] or {}
                    cloud.lists[op.uid][op.key] = cloud.lists[op.uid][op.key] or {}
                    table.insert(cloud.lists[op.uid][op.key], { value = op.value })
                end
            end
            if events and events.ok then events.ok() end
        end
        return tx
    end

    function cloud:GetRankList(key, start, count, events)
        local list = {}
        for uid, iscore in pairs(cloud.iscores) do
            local score = iscore[key]
            if score and score > 0 then
                table.insert(list, { userId = uid, player = uid, iscore = { [key] = score } })
            end
        end
        table.sort(list, function(a, b) return a.iscore[key] > b.iscore[key] end)
        if events and events.ok then events.ok(list) end
    end

    local listTable = {}
    function listTable:Get(uid, key, events)
        local rows = (cloud.lists[uid] or {})[key] or {}
        if events and events.ok then events.ok(rows) end
    end
    cloud.list = listTable

    return cloud
end

-- ===== 环境准备 =====
local cloud = NewMockCloud()
_G.serverCloud = cloud
_G.network = nil -- 本探针不调用 CompanyServer.Start，无需远程事件注册

local CompanyProtocol = require("IdolCompany.Net.CompanyProtocol")
local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
local ServerCompanyRepository = require("IdolCompany.Persistence.ServerCompanyRepository")
local GlobalHotBoard = require("IdolCompany.Net.GlobalHotBoard")
local WeiboService = require("IdolCompany.Domain.WeiboService")

local TEST_UID = 27097
local profile = {
    profileId = "probe-profile-1",
    manager = { name = "探针", appearance = { gender = "female" } },
    company = { name = "探针娱乐" },
}

-- ===== 1. GlobalHotBoard 全流程 =====
Run("GlobalHotBoard EnsureReady->Submit->TrySync->WriteSnapshot", function()
    local board = GlobalHotBoard.New(cloud)
    board:EnsureReady(os.time(), function() end)
    local sim = SimulationFacade.New()
    sim:SetOwnerId(TEST_UID)
    sim:BootstrapNewGame({})
    local item = board:Submit(sim, {
        eventId = "probe_event_1",
        eventKey = "probe_event_1",
        ownerId = tostring(TEST_UID),
        source = "release",
        kind = "song_hot",
        text = "探针热搜事件",
        heat = 500,
        at = os.time(),
        tone = "positive",
    })
    assert(item ~= nil, "Submit 应返回条目")
    board:TrySync(sim)
    board:TrySync(sim) -- 第二次应在节流窗口内直接返回
    local entries = board:GetEntries()
    assert(type(entries) == "table", "GetEntries 应返回表")
    local interval = board:GetEntriesForInterval(TEST_UID, os.time() - 3600, os.time() + 60)
    assert(type(interval) == "table", "GetEntriesForInterval 应返回表")
    board:WriteSnapshot()
end)

-- ===== 2. SimulationFacade 完整生命周期（含跨天 Tick + 存档往返）=====
Run("SimulationFacade Bootstrap->Tick(跨天)->Export->cjson->Import->Tick", function()
    local sim = SimulationFacade.New()
    sim:SetOwnerId(TEST_UID)
    sim:SetPlayerProfile(profile)
    sim:BootstrapNewGame({})
    sim:MaybeDailyLogin()
    -- 快进 3 个游戏日（覆盖日切换/日程/推广/微博结算等全部 Tick 分支）
    for _ = 1, 3 * 24 * 60 do
        sim:Tick(60) -- 每次推进 60 秒
    end
    local data = sim:ExportSaveData()
    local encoded = cjson.encode(data)
    assert(type(encoded) == "string" and #encoded > 0, "存档应可 JSON 编码")
    local roundtrip = cjson.decode(encoded)
    local sim2 = SimulationFacade.New()
    local ok, message = sim2:ImportSaveData(roundtrip)
    assert(ok, "ImportSaveData 应成功: " .. tostring(message))
    for _ = 1, 24 * 60 do
        sim2:Tick(60)
    end
    local data2 = sim2:ExportSaveData()
    cjson.encode(data2)
end)

-- ===== 3. Repository Save/Load 往返 =====
Run("ServerCompanyRepository Save->Load->ValidateLoadedState", function()
    local repo = ServerCompanyRepository.New(cloud)
    local sim = SimulationFacade.New()
    sim:SetOwnerId(TEST_UID)
    sim:SetPlayerProfile(profile)
    sim:BootstrapNewGame({})
    sim:MaybeDailyLogin()
    local state = {
        schemaVersion = CompanyProtocol.VERSION,
        profile = profile,
        competitionPoolId = "pool_01",
        lastServerTime = os.time(),
        simulation = sim:ExportSaveData(),
        commandResults = {},
        persistence = {
            revision = 1,
            expectedPreviousRevision = 0,
            instanceId = "probe-instance",
            sessionEpoch = "probe-epoch",
            savedAt = os.time(),
        },
    }
    local saved = false
    repo:Save(TEST_UID, state, 1, CompanyProtocol.SEASON_ID, 100, {
        managerName = "探针", companyName = "探针娱乐", competitionPoolId = "pool_01",
    }, {
        ok = function() saved = true end,
        error = function(code, reason) error("Save 失败 code=" .. tostring(code) .. " reason=" .. tostring(reason)) end,
    })
    assert(saved, "Save 应回调 ok")
    local loaded = false
    repo:Load(TEST_UID, {
        ok = function(loadState, revision)
            loaded = true
            assert(type(loadState) == "table", "读回应为表")
            local valid, message = repo:ValidateLoadedState(loadState, revision)
            assert(valid, "ValidateLoadedState 应通过: " .. tostring(message))
        end,
        error = function(code, reason) error("Load 失败 code=" .. tostring(code) .. " reason=" .. tostring(reason)) end,
    })
    assert(loaded, "Load 应回调 ok")
end)

-- ===== 4. 离线趋势结算（LoadSession 中的 SettleOfflineTrendEffects 路径）=====
Run("WeiboService.SettleTrendEffects offline settlement", function()
    local sim = SimulationFacade.New()
    sim:SetOwnerId(TEST_UID)
    sim:SetPlayerProfile(profile)
    sim:BootstrapNewGame({})
    sim.state.now = os.time() - 4 * 3600
    local entries = {
        {
            eventKey = "probe_settle_1",
            ownerId = tostring(TEST_UID),
            text = "结算探针事件",
            tone = "positive",
            heat = 300,
            at = sim.state.now - 1800,
            activeSince = sim.state.now - 1800,
            enteredAt = sim.state.now - 1800,
        },
    }
    local from = sim.state.now - 3600
    local to = sim.state.now + 3600
    local cursor = from
    while cursor + 600 <= to do
        local tickAt = cursor + 600
        sim.state.now = tickAt
        sim.state.weibo._trendAcc = 0
        sim:SetOwnerId(TEST_UID)
        WeiboService.SettleTrendEffects(sim, entries, cursor, tickAt)
        cursor = tickAt
    end
end)

-- ===== 5. 全部远程命令经 ValidateCommand 后调用 facade =====
Run("All remote commands execute via facade", function()
    local commands = CompanyProtocol.GetCommands("remote")
    print("  [info] remote command count = " .. tostring(#commands))
    local sim = SimulationFacade.New()
    sim:SetOwnerId(TEST_UID)
    sim:SetPlayerProfile(profile)
    sim:BootstrapNewGame({})
    sim:MaybeDailyLogin()
    local minimalPayloads = {
        default = {},
        BootstrapNewGame = {},
        SetDebugSpeed = { speed = 1 },
        DebugEnsureGroup = { style = "idol" },
        DebugAddPrep = { kind = "vocal", amount = 10 },
        DebugAddCash = { amount = 1000 },
        DebugAddDecorGift = { giftId = "gift_1", amount = 1 },
        DebugSetCompanyLevel = { level = 2 },
        DebugAddSpeedUpItems = { songTicket = 1 },
        ExchangeStarlight = { count = 1 },
        UseSpeedUpItems = { taskId = "none" },
        ClaimWelfareReward = { nodeId = "daily_1" },
        ClaimRewardMail = { mailId = "mail_1" },
        WatchAdCompleteTask = { taskId = "task_1" },
        UseAdTicket = { ticketType = "cash" },
        DeleteSong = { songId = "song_1" },
        CreateAlbum = { groupId = "group_1", songIds = {} },
        ScrapAlbum = { albumId = "album_1" },
        ResolveReleaseAlbum = { groupId = "group_1" },
        StartAlbumRelease = { groupId = "group_1", albumId = "album_1" },
        RenameGroup = { groupId = "group_1", name = "新名" },
        SetGroupRoles = { groupId = "group_1", roles = {} },
        AddGroupMember = { groupId = "group_1", idolId = "idol_1" },
        RemoveGroupMember = { groupId = "group_1", idolId = "idol_1" },
        DisbandGroup = { groupId = "group_1" },
        CreateReleasePlan = {},
        CancelReleasePlan = {},
        StartAudition = {},
        SignTrainee = { traineeId = "trainee_1" },
        EndAudition = {},
        UpdateIdolAppearance = { idolId = "idol_1" },
        FireTrainee = { idolId = "idol_1" },
        CreateGroup = { name = "新团", memberIds = {} },
    }
    for _, command in ipairs(commands) do
        local payload = minimalPayloads[command] or minimalPayloads.default
        local packedOk = CompanyProtocol.PackCommand(command, payload)
        if packedOk then
            local valid, commandOrMessage, arguments = CompanyProtocol.ValidateCommand(packedOk)
            if valid then
                local method = sim[commandOrMessage]
                assert(type(method) == "function", "命令方法缺失: " .. tostring(commandOrMessage))
                local ok, err = pcall(function()
                    return method(sim, table.unpack(arguments))
                end)
                if not ok then
                    error("命令执行异常 [" .. commandOrMessage .. "]: " .. tostring(err))
                end
            end
        end
    end
end)

print(string.format("\n[RESULT] pass=%d fail=%d", passCount, failCount))
if failCount > 0 then
    log:Write(LOG_ERROR, "[server_repro] 有 " .. failCount .. " 项复现失败，见上方 FAIL 明细")
else
    print("[RESULT] ALL PASSED — 服务端依赖链未复现异常")
end
engine:Exit()
