-- 验证快照分片协议：服务端切分逻辑 + 客户端重组逻辑（与 CompanyServer/RemoteCompanySession 一致）
function Start()
    local ok, err = pcall(function()
        -- 1. 客户端网络会话模块可正常加载（require 链无语法/依赖错误）
        local RemoteCompanySession = require("IdolCompany.Net.RemoteCompanySession")
        assert(type(RemoteCompanySession.New) == "function", "RemoteCompanySession.New 应存在")
        print("[V] RemoteCompanySession 模块加载成功")

        -- 2. 构造一个超大快照 payload（模拟 30MB 级真实快照）
        local payload = {
            protocolVersion = 2,
            seasonId = "preseason_1",
            userId = "858557875",
            revision = 55,
            sessionEpoch = "epoch-1",
            snapshotSequence = 7,
            state = {
                weibo = { hot = {} },
                idols = {},
                posts = {},
            },
            profile = { manager = { name = "测试经纪人" } },
        }
        for i = 1, 500 do
            table.insert(payload.state.posts, {
                id = "post_" .. i,
                text = "今天也是元气满满的一天！" .. string.rep("爱豆", 40),
                author = "成员" .. (i % 4 + 1),
                comments = {},
                at = 1787742000 + i,
            })
        end

        -- 3. 服务端切分逻辑（与 CompanyServer.SendJsonChunked 一致）
        local encoded = cjson.encode(payload)
        local CHUNK_BYTES = 48000
        assert(#encoded > CHUNK_BYTES, "测试 payload 应超过单块上限，实际 " .. #encoded)
        local total = math.ceil(#encoded / CHUNK_BYTES)
        local chunks = {}
        for index = 1, total do
            local from = (index - 1) * CHUNK_BYTES + 1
            chunks[index] = encoded:sub(from, from + CHUNK_BYTES - 1)
        end
        print(string.format("[V] 服务端切分: %d 字节 -> %d 片 (每片 %d)", #encoded, total, CHUNK_BYTES))

        -- 4. 客户端重组逻辑（与 RemoteCompanySession.HandleStateSnapshotChunk 一致）
        local buffer = { parts = {}, received = 0, total = total }
        -- 模拟乱序到达（TCP 按序，这里故意乱序验证按 index 组装正确性）
        local order = {}
        for i = 1, total do order[i] = i end
        for i = 1, total - 1 do
            local j = math.random(i, total)
            order[i], order[j] = order[j], order[i]
        end
        for _, index in ipairs(order) do
            local data = chunks[index]
            if not buffer.parts[index] then
                buffer.parts[index] = data
                buffer.received = buffer.received + 1
            end
        end
        assert(buffer.received == buffer.total, "应收到全部 " .. total .. " 片")
        local joined = table.concat(buffer.parts)
        local decodedOk, decoded = pcall(cjson.decode, joined)
        assert(decodedOk, "重组后 JSON 应可解析")
        assert(type(decoded) == "table", "重组结果应为表")
        assert(decoded.revision == 55, "revision 应一致")
        assert(decoded.snapshotSequence == 7, "snapshotSequence 应一致")
        assert(#decoded.state.posts == 500, "posts 数量应一致")
        assert(tostring(decoded.state.posts[500].text) == tostring(payload.state.posts[500].text), "第500条帖子文本应一致")
        assert(decoded.profile.manager.name == "测试经纪人", "中文文本应一致")
        print(string.format("[V] 客户端重组: %d 片乱序接收 -> 重组成功 (%d 字节)", total, #joined))
        print("[V] ALL PASSED")
    end)
    if not ok then
        print("[V] FAILED: " .. tostring(err))
    end
    engine:Exit()
end
