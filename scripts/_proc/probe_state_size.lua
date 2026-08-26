-- 探查 ExportSaveData 体积构成：模拟典型游玩后测量各字段 JSON 大小
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Time = require("IdolCompany.Core.Time")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        sim:DebugEnsureGroup({})

        -- 模拟一段时间游玩：活动、制作、微博、练习
        for i = 1, 30 do
            local group = sim:GetGroups()[1]
            if group then
                sim:BookActivity({ groupId = group.id, activityId = "social", scope = "group" })
                local song = sim:GetIdleSongs()[1]
                if song then
                    sim:StartSongProduction({ songId = song.id, kind = "record", producer = "member" })
                end
            end
            sim:Tick(Time.HOUR * 2)
        end

        local data = sim:ExportSaveData()
        local full = cjson.encode(data)
        print(string.format("[P] 完整存档 JSON 大小: %d 字节 (%.1f KB)", #full, #full / 1024))

        local function SizeOf(name, value)
            if value == nil then return end
            local encoded = cjson.encode(value)
            print(string.format("[P]   %-24s %8d 字节 (%.1f KB)", name, #encoded, #encoded / 1024))
        end

        local topKeys = { "idols", "groups", "songs", "albums", "releases", "schedules",
            "notices", "weibo", "resources", "rooms", "staff", "decor", "production",
            "rankings", "stats", "log", "achievements", "economy", "collection", "growth" }
        for _, key in ipairs(topKeys) do
            SizeOf(key, data[key])
        end
        -- 微博细节
        if data.weibo then
            for _, sub in ipairs({ "posts", "comments", "hot", "history", "trends", "trend", "mentions" }) do
                if data.weibo[sub] ~= nil then
                    local encoded = cjson.encode(data.weibo[sub])
                    print(string.format("[P]   weibo.%-18s %8d 字节 (%.1f KB)", sub, #encoded, #encoded / 1024))
                end
            end
        end
        print("[P] DONE")
    end)
    if not ok then
        print("[P] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
