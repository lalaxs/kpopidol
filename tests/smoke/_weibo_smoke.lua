-- 模拟微博社区 smoke：
-- 1) OnReleasePublished：出道/回归发帖 + 初始评论（成员好评/差评 + 歌曲反馈）+ 热搜
-- 2) OnShowSettled：舞台反馈评论 + 一位/封神/争议热搜
-- 3) AdvancePromotion / AdvanceAmbient：氛围评论 + 环境热搜
-- 4) OnReleaseEnded：销量热搜 + 收尾评论
-- 5) Schema.NormalizeWeibo：旧档兼容
function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local WeiboService = require("IdolCompany.Domain.WeiboService")
        local Schema = require("IdolCompany.Data.Schema")

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local grouped, groupMessage = sim:DebugEnsureGroup({})
        assert(grouped, "debug group: " .. tostring(groupMessage))
        local group = sim:GetGroups()[1]
        assert(group, "group")

        -- 造一张准备公开的回归（直接走领域服务，绕过筹备检查）
        local song = sim.state.songs[sim.state.songs and next(sim.state.songs) or nil]
        assert(song, "song")
        local memberIds = group.memberIds
        local parts = {}
        local base = math.floor(100 / #memberIds)
        for i, idolId in ipairs(memberIds) do
            parts[idolId] = base + (i <= 100 - base * #memberIds and 1 or 0)
        end
        local release = {
            id = "rel_weibo",
            groupId = group.id,
            albumId = nil,
            type = "single",
            title = "首张单曲",
            windowDays = 3,
            titleSongId = song.id,
            bsideSongIds = {},
            parts = parts,
            prep = { vocal = 100, dance = 100 },
            state = "published",
            kind = "debut",
            createdAt = sim.state.now,
            publishedAt = sim.state.now,
            windowEndsAt = sim.state.now + 3 * 86400,
            promo = {
                sales = { units = 0, revenue = 0 },
                stage = { sessions = 0, numberOnes = 0, fanGain = 0, heat = 0 },
                comments = {},
                memberReports = {},
            },
        }
        sim.state.releases[release.id] = release
        group.currentReleaseId = release.id
        group.debuted = true

        -- ===== 1. 出道发帖 =====
        local post = WeiboService.OnReleasePublished(sim, release)
        assert(post, "post created on debut")
        assert(post.kind == "debut", "post kind should be debut")
        assert(#post.comments > 0, "initial comments should exist, got " .. #post.comments)
        assert(post.groupName == group.name, "post group name")
        -- 正文末尾应带「#组合名#」话题标签（模拟真实微博）
        assert(string.find(post.text, "#" .. group.name .. "#") ~= nil,
            "post should have #group# topic: " .. tostring(post.text))

        local hasIdolComment = false
        local hasSongComment = false
        for _, c in ipairs(post.comments) do
            if c.topic == "idol" then hasIdolComment = true end
            if c.topic == "song" then hasSongComment = true end
        end
        assert(hasIdolComment, "initial comments should include idol feedback")
        assert(hasSongComment, "initial comments should include song feedback")

        -- 热搜应有出道话题
        local hot = WeiboService.GetHotSearch(sim)
        assert(#hot > 0, "hot search should not be empty")
        local foundDebut = false
        for _, item in ipairs(hot) do
            if item.source == "debut" then foundDebut = true end
        end
        assert(foundDebut, "hot search should include debut topic")
        -- 排序校验：rank 连续 1..n
        for i, item in ipairs(hot) do
            assert(item.rank == i, "hot search rank should be sequential")
        end

        -- ===== 2. 舞台结算（一位） =====
        local show = {
            id = "show_1",
            name = "音乐银行",
            category = "music_show",
            startAt = sim.state.now + 3600,
            status = "done",
            result = {
                score = 88,
                numberOne = true,
                members = {
                    { idolId = memberIds[1], name = sim.state.idols[memberIds[1]].name, part = 50, completion = 92, fanGain = 300 },
                    { idolId = memberIds[2], name = sim.state.idols[memberIds[2]].name, part = 50, completion = 41, fanGain = 50 },
                },
            },
        }
        WeiboService.OnShowSettled(sim, release, show)
        -- 舞台结算发布新的节目微博（#组合名# 话题），反馈评论挂在节目微博上
        local showPost = sim:GetWeiboPosts()[1]
        assert(showPost.kind == "show", "show settle should publish new post, got " .. tostring(showPost.kind))
        assert(string.find(showPost.text, "#" .. group.name .. "#") ~= nil,
            "show post should have #group# topic: " .. tostring(showPost.text))
        assert(#showPost.comments > 0, "show settled should add comments to show post")
        local hasStageComment = false
        local hasCriticIdol = false
        for _, c in ipairs(showPost.comments) do
            if c.topic == "stage" then hasStageComment = true end
            if c.topic == "idol" and c.tone == "critic" then hasCriticIdol = true end
        end
        assert(hasStageComment, "show settled should add stage comment")
        assert(hasCriticIdol, "low-completion member should be called out")
        hot = WeiboService.GetHotSearch(sim)
        local foundOne = false
        for _, item in ipairs(hot) do
            if item.source == "numberOne" then foundOne = true end
        end
        assert(foundOne, "numberOne should create hot search")

        -- ===== 3. 回归期推进 + 热搜热度衰减（评论保持固定，点赞随推进增长） =====
        local commentCount0 = #post.comments
        local likes0 = post.likes
        WeiboService.AdvancePromotion(sim, release, 12) -- 12 小时：点赞应增长
        assert(post.likes > likes0, "AdvancePromotion should grow likes, got " .. tostring(post.likes))
        assert(#post.comments == commentCount0, "comments should stay fixed, got " .. #post.comments)
        hot = WeiboService.GetHotSearch(sim)
        local ambientCount = 0
        for _, item in ipairs(hot) do
            if item.source == "ambient" then ambientCount = ambientCount + 1 end
        end
        assert(ambientCount == 0, "ambient hot search should be removed, got " .. ambientCount)
        -- 热度衰减：所有条目热度降低
        local hotBefore = {}
        for _, item in ipairs(hot) do hotBefore[item.id] = item.heat end
        WeiboService.DecayHot(sim, 24) -- 24 小时衰减
        hot = WeiboService.GetHotSearch(sim)
        for _, item in ipairs(hot) do
            assert(item.heat < (hotBefore[item.id] or 0), "heat should decay")
        end

        -- ===== 3b. 热搜共存：不同词条共存上榜，竞争体现在容量与热度 =====
        -- 已有本团 debut 词条（来自第 1 步），提交另一个团的同类事件 → 共存
        local wb = sim.state.weibo
        WeiboService.ApplyHotEntry(wb, {
            text = "路人团出道", heat = 99999, source = "debut",
            at = sim.state.now, groupId = "other_group", detail = "路人团出道，声势浩大。",
        })
        hot = WeiboService.GetHotSearch(sim)
        local debutCount = 0
        local foundOther = false
        for _, item in ipairs(hot) do
            if item.source == "debut" then
                debutCount = debutCount + 1
                if item.text == "路人团出道" then foundOther = true end
            end
        end
        assert(debutCount == 2, "同类不同词条应共存上榜, got " .. debutCount)
        assert(foundOther, "路人团出道应上榜（不顶替本团）")
        -- 热度太弱的事件不入榜（低于 HOT_MIN_HEAT）
        WeiboService.ApplyHotEntry(wb, {
            text = "弱团出道", heat = 1, source = "debut",
            at = sim.state.now, groupId = "weak_group",
        })
        hot = WeiboService.GetHotSearch(sim)
        for _, item in ipairs(hot) do
            assert(item.text ~= "弱团出道", "weak candidate should not be on board")
        end
        -- 同一事件重复触发：刷新热度（不新增词条）
        WeiboService.ApplyHotEntry(wb, {
            text = "路人团出道", heat = 120000, source = "debut",
            at = sim.state.now, groupId = "other_group",
        })
        hot = WeiboService.GetHotSearch(sim)
        local otherCount = 0
        for _, item in ipairs(hot) do
            if item.source == "debut" and item.text == "路人团出道" then
                otherCount = otherCount + 1
                assert(item.heat == 120000, "same event should refresh heat")
            end
        end
        assert(otherCount == 1, "same event should refresh in place, got " .. otherCount)
        -- 榜容量：塞满后热度最低者被挤出（容量 30）
        for i = 1, 40 do
            WeiboService.ApplyHotEntry(wb, {
                text = "测试词条" .. i, heat = 100 + i, source = "test_" .. (i % 3),
                at = sim.state.now,
            })
        end
        hot = WeiboService.GetHotSearch(sim)
        assert(#hot <= 30, "board capacity should cap at 30, got " .. #hot)

        -- ===== 3c. 签名稳定性：签名只含排序后的条目序列（热度等比衰减不改变相对顺序），
        -- 微衰减不触发重建；条目出榜才触发重建（防止趋势页闪烁） =====
        local function hotSignature()
            local parts = {}
            for _, item in ipairs(WeiboService.GetHotSearch(sim)) do
                table.insert(parts, "h:" .. tostring(item.id))
            end
            return table.concat(parts, "|")
        end
        local sig1 = hotSignature()
        WeiboService.DecayHot(sim, 0.5) -- 半小时微衰减：相对顺序不变，签名稳定
        local sig2 = hotSignature()
        assert(sig1 == sig2, "微小热度衰减不应改变签名，否则趋势页会闪烁")
        -- 推进 200 游戏小时后再衰减：条目进入尾声阶段快速过气出榜 → 签名变化
        sim.state.now = sim.state.now + 200 * 3600
        WeiboService.DecayHot(sim, 200)
        local sig3 = hotSignature()
        assert(sig1 ~= sig3, "条目出榜应改变签名（触发重建）")

        -- ===== 4. 回归结算（先清空榜单，避免容量测试的占位词条挤掉销量热搜） =====
        sim.state.weibo.hot = {}
        release.promo.sales.units = 900
        release.summary = {
            numberOnes = 1,
            endedAt = sim.state.now,
        }
        WeiboService.OnReleaseEnded(sim, release)
        hot = WeiboService.GetHotSearch(sim)
        local foundSales = false
        for _, item in ipairs(hot) do
            if item.source == "sales" then foundSales = true end
        end
        assert(foundSales, "high sales should create sales hot search")
        assert(#post.comments >= 1, "ended should add closing comment")

        -- ===== 5. 微博定位 + 容量 =====
        local byRelease = WeiboService.FindPostByRelease(sim, release.id)
        assert(byRelease == post, "FindPostByRelease should locate post")

        -- ===== 6. 旧档归一 =====
        local oldState = Schema.CreateEmptyState()
        oldState.weibo = nil
        local normalized = Schema.NormalizeWeibo(oldState)
        assert(normalized.weibo ~= nil, "NormalizeWeibo should init weibo")
        assert(normalized.weibo.hot ~= nil, "NormalizeWeibo should init hot")
        assert(normalized.weibo.posts ~= nil, "NormalizeWeibo should init posts")
        -- 旧档残留的环境热搜在归一化时被清除
        oldState.weibo.hot = {
            { id = "old_1", text = "练习生选秀决赛夜", heat = 800, source = "ambient" },
            { id = "old_2", text = "某团出道", heat = 900, source = "debut" },
        }
        Schema.NormalizeWeibo(oldState)
        local ambientLeft = 0
        for _, item in ipairs(oldState.weibo.hot) do
            if item.source == "ambient" then ambientLeft = ambientLeft + 1 end
        end
        assert(ambientLeft == 0, "legacy ambient entries should be purged")
        assert(#oldState.weibo.hot == 1, "event hot entry should survive")
        -- 旧版热度单位「百」级 → 缩放到新「万」级（900 → 90）
        assert(oldState.weibo.hot[1].heat == 90,
            "legacy heat should be scaled down to 万级, got " .. tostring(oldState.weibo.hot[1].heat))

        -- ===== 6b. 空讨论池回归：无 topicComments 的热搜点击时
        -- EnsureTopicThread 不能崩溃，且从通用评论池生成至少 10 条讨论
        local unknown = { id = "hot_unknown", text = "完全不存在的话题", source = "debut", detail = "某团出道" }
        local unknownThread = WeiboService.EnsureTopicThread(sim, unknown)
        assert(type(unknownThread) == "table", "unknown thread should be table")
        assert(#unknownThread >= 10, "thread should fall back to general pool with >=10, got " .. #unknownThread)
        -- EnsurePostComments：微博评论不足时补足到 10 条
        local post0 = WeiboService.FindPostByRelease(sim, release.id)
        assert(post0, "post exists")
        post0.comments = {}
        WeiboService.EnsurePostComments(sim, post0, 10)
        assert(#post0.comments >= 10, "post comments should be topped up to 10, got " .. #post0.comments)
        for _, c in ipairs(post0.comments) do
            assert(c.dislikes ~= nil, "comment should have dislikes")
            -- 评论点赞应随微博总赞缩放（中性场景约 3%~60%，放宽边界防浮点）
            assert(c.likes >= post0.likes * 0.02 and c.likes <= post0.likes * 0.65,
                "comment likes should scale with post likes, got " .. tostring(c.likes))
        end

        -- ===== 7. 回归发帖 =====
        local release2 = {
            id = "rel_weibo_2",
            groupId = group.id,
            type = "full",
            title = "二辑",
            titleSongId = song.id,
            bsideSongIds = {},
            parts = parts,
            state = "published",
            kind = "comeback",
            createdAt = sim.state.now,
            publishedAt = sim.state.now,
            windowEndsAt = sim.state.now + 5 * 86400,
            promo = { sales = { units = 0 }, stage = {} },
        }
        sim.state.releases[release2.id] = release2
        local post2 = WeiboService.OnReleasePublished(sim, release2)
        assert(post2.kind == "comeback", "second post should be comeback")
        hot = WeiboService.GetHotSearch(sim)
        local foundComeback = false
        for _, item in ipairs(hot) do
            if item.source == "comeback" then foundComeback = true end
        end
        assert(foundComeback, "comeback should create hot search")

        -- ===== 8. 多人共享热搜榜：多个玩家事件提交到同一张榜，竞争同一词位 =====
        local sharedBoard = { entries = {}, _seq = 0 }
        local simA = SimulationFacade.New()
        simA:SetHotSubmitter(function(_, candidate)
            return WeiboService.ApplyHotEntry(sharedBoard, candidate)
        end)
        local simB = SimulationFacade.New()
        simB:SetHotSubmitter(function(_, candidate)
            return WeiboService.ApplyHotEntry(sharedBoard, candidate)
        end)
        -- 玩家 A 出道
        simA:BootstrapNewGame({ debugSeed = true })
        simA:DebugEnsureGroup({})
        local groupA = simA:GetGroups()[1]
        groupA.name = "A团"
        local songA = simA.state.songs[next(simA.state.songs)]
        local releaseA = {
            id = "rel_a", groupId = groupA.id, type = "single", title = "A团首专",
            titleSongId = songA.id, bsideSongIds = {},
            parts = { [groupA.memberIds[1]] = 100 },
            state = "published", kind = "debut",
            createdAt = simA.state.now, publishedAt = simA.state.now,
            windowEndsAt = simA.state.now + 3 * 86400,
            promo = { sales = { units = 0 }, stage = {} },
        }
        simA.state.releases[releaseA.id] = releaseA
        WeiboService.OnReleasePublished(simA, releaseA)
        -- 玩家 A 的第二个团出道 → 与第一个团共存（同一玩家多团）
        local spareIds = {}
        for _, idol in ipairs(simA:GetIdols()) do
            if not idol.groupId then
                table.insert(spareIds, idol.id)
                if #spareIds >= 2 then break end
            end
        end
        assert(#spareIds >= 1, "A 应有空闲练习生建第二团")
        local spareRoles = {}
        local fallbackRoles2 = { "leader", "main_vocal", "main_dance", "center", "visual" }
        for i, idolId in ipairs(spareIds) do
            spareRoles[idolId] = fallbackRoles2[i] or "sub_vocal"
        end
        local okA2, msgA2, groupA2 = simA:CreateGroup({
            name = "A团2", memberIds = spareIds, roles = spareRoles,
        })
        assert(okA2, "create A second group: " .. tostring(msgA2))
        local releaseA2 = {
            id = "rel_a2", groupId = groupA2.id, type = "single", title = "A团2首专",
            titleSongId = songA.id, bsideSongIds = {},
            parts = { [groupA2.memberIds[1]] = 100 },
            state = "published", kind = "debut",
            createdAt = simA.state.now, publishedAt = simA.state.now,
            windowEndsAt = simA.state.now + 3 * 86400,
            promo = { sales = { units = 0 }, stage = {} },
        }
        simA.state.releases[releaseA2.id] = releaseA2
        WeiboService.OnReleasePublished(simA, releaseA2)
        -- 玩家 B 出道 → 与 A 的事件共存（不同玩家）
        simB:BootstrapNewGame({ debugSeed = true })
        simB:DebugEnsureGroup({})
        local groupB = simB:GetGroups()[1]
        groupB.name = "B团"
        local songB = simB.state.songs[next(simB.state.songs)]
        local releaseB = {
            id = "rel_b", groupId = groupB.id, type = "single", title = "B团首专",
            titleSongId = songB.id, bsideSongIds = {},
            parts = { [groupB.memberIds[1]] = 100 },
            state = "published", kind = "debut",
            createdAt = simB.state.now, publishedAt = simB.state.now,
            windowEndsAt = simB.state.now + 3 * 86400,
            promo = { sales = { units = 0 }, stage = {} },
        }
        simB.state.releases[releaseB.id] = releaseB
        WeiboService.OnReleasePublished(simB, releaseB)
        -- 共享榜上 A团/A团2/B团 的出道词条共存（3 条，互不顶替）
        local sharedDebutCount = 0
        for _, item in ipairs(sharedBoard.entries) do
            if item.source == "debut" then sharedDebutCount = sharedDebutCount + 1 end
        end
        assert(sharedDebutCount == 3, "同一玩家多团与不同玩家事件应共存, got " .. sharedDebutCount)
        -- 事件没有进玩家各自的本地榜（本地榜保持空，由服务端注入共享榜）
        assert(#simA.state.weibo.hot == 0, "simA local hot should stay empty when submitter attached")
        assert(#simB.state.weibo.hot == 0, "simB local hot should stay empty when submitter attached")
        -- 共享榜热度衰减后低热度条目出榜（推进 200 游戏小时，进入尾声阶段）
        simA.state.now = simA.state.now + 200 * 3600
        WeiboService.DecayBoard(sharedBoard, simA.state.now, 200)
        assert(#sharedBoard.entries == 0, "decay should drain board, got " .. #sharedBoard.entries)

        -- ===== 9. 个人趋势（单人热搜）：产生 + 效果结算（粉丝/心情） =====
        local sim2 = SimulationFacade.New()
        sim2:BootstrapNewGame({ debugSeed = true })
        sim2:DebugEnsureGroup({})
        local group2 = sim2:GetGroups()[1]
        local idolGood = sim2.state.idols[group2.memberIds[1]]
        local idolBad = sim2.state.idols[group2.memberIds[2]]
        local song2 = sim2.state.songs[next(sim2.state.songs)]
        local release2 = {
            id = "rel_person", groupId = group2.id, type = "single", title = "个人趋势专",
            titleSongId = song2.id, bsideSongIds = {},
            parts = { [group2.memberIds[1]] = 60, [group2.memberIds[2]] = 40 },
            state = "published", kind = "comeback",
            createdAt = sim2.state.now, publishedAt = sim2.state.now,
            windowEndsAt = sim2.state.now + 3 * 86400,
            promo = { sales = { units = 0 }, stage = {} },
        }
        sim2.state.releases[release2.id] = release2
        -- 提高两位成员关注度（粉丝+属性），确保过关注度门槛被讨论
        for _, mid in ipairs({ group2.memberIds[1], group2.memberIds[2] }) do
            local idol = sim2.state.idols[mid]
            idol.personalFans = 800
            idol.casualFans = 560
            idol.loyalFans = 240
            for key in pairs(idol.stats) do idol.stats[key] = 90 end
        end
        -- 舞台结算：完成度 92 → 好趋势；完成度 20（严重翻车）→ 坏趋势
        WeiboService.OnShowSettled(sim2, release2, {
            name = "音乐银行",
            category = "music_show",
            result = {
                score = 88,
                numberOne = true,
                members = {
                    { idolId = group2.memberIds[1], name = idolGood.name, part = 60, completion = 92 },
                    { idolId = group2.memberIds[2], name = idolBad.name, part = 40, completion = 20 },
                },
            },
        })
        local goodEntry, badEntry = nil, nil
        for _, item in ipairs(WeiboService.GetHotSearch(sim2)) do
            if item.source == "idol_good" then goodEntry = item end
            if item.source == "idol_bad" then badEntry = item end
        end
        assert(goodEntry and goodEntry.targetId == idolGood.id, "高完成度成员应产生好个人趋势")
        assert(badEntry and badEntry.targetId == idolBad.id, "表演差（翻车）的成员应产生坏个人趋势")
        -- 在榜个人趋势查询（心情变化来源，供档案弹窗感叹号 tips）
        local goodTrends = WeiboService.GetIdolTrends(sim2, idolGood.id)
        assert(#goodTrends >= 1, "idolGood 应有在榜好趋势")
        assert(goodTrends[1].moodPerTick == 0.3, "好趋势心情 +0.3/10分钟")
        local badTrends = WeiboService.GetIdolTrends(sim2, idolBad.id)
        assert(#badTrends >= 1, "idolBad 应有在榜坏趋势")
        assert(badTrends[1].moodPerTick == -0.6, "坏趋势心情 -0.6/10分钟")
        -- 表演越差讨论热度越高：严重翻车的坏趋势热度应高于好趋势
        assert(badEntry.heat > goodEntry.heat,
            "翻车趋势热度应高于好趋势, good=" .. goodEntry.heat .. " bad=" .. badEntry.heat)
        -- 关注度垫底的成员即使表现差也不会产生趋势（根本无人在意）
        local idolNobody = sim2.state.idols[group2.memberIds[3]]
        idolNobody.personalFans = 1
        for key in pairs(idolNobody.stats) do idolNobody.stats[key] = 30 end
        WeiboService.OnShowSettled(sim2, release2, {
            name = "更秀",
            category = "music_show",
            result = { score = 40, numberOne = false, members = {
                { idolId = idolNobody.id, name = idolNobody.name, part = 10, completion = 20 },
            } },
        })
        for _, item in ipairs(WeiboService.GetHotSearch(sim2)) do
            assert(item.targetId ~= idolNobody.id, "无人关注的成员不应产生趋势")
        end
        -- 无趋势的偶像查询应返回空
        local noneTrends = WeiboService.GetIdolTrends(sim2, idolNobody.id)
        assert(#noneTrends == 0, "无趋势的偶像查询应返回空")
        -- 效果结算：好趋势吸粉+心情；坏趋势掉粉+心情
        -- （debug seed 心情初始 100 已满，先降到 50 以便观察增减）
        idolGood.condition.mood = 50
        idolBad.condition.mood = 50
        local fansG = idolGood.personalFans
        local moodG = idolGood.condition.mood
        local fansB = idolBad.personalFans
        local moodB = idolBad.condition.mood
        WeiboService.SettleTrendEffects(sim2)
        assert(idolGood.personalFans > fansG, "好趋势应吸粉")
        assert(idolGood.condition.mood > moodG, "好趋势应提升心情")
        assert(idolBad.personalFans < fansB, "坏趋势应掉粉")
        assert(idolBad.condition.mood < moodB, "坏趋势应降低心情")
        -- 组合趋势：好趋势（一位）吸粉（临时只留好的组合事件，隔离只测团粉盘；
        -- 个人趋势与坏组合事件会拖累/抵消团粉）
        local hotOnly = {}
        local rest = {}
        for _, item in ipairs(sim2.state.weibo.hot or {}) do
            if item.targetType == "group" and item.tone == "good" then
                table.insert(hotOnly, item)
            else
                table.insert(rest, item)
            end
        end
        sim2.state.weibo.hot = hotOnly
        local groupFansBefore = group2.groupFans
        WeiboService.SettleTrendEffects(sim2)
        assert(group2.groupFans > groupFansBefore, "组合好趋势（一位）应吸粉")
        -- 恢复其余事件（后续 Tick 驱动断言依赖 idol_good 仍在榜）
        for _, item in ipairs(rest) do table.insert(sim2.state.weibo.hot, item) end
        -- Tick 驱动：10 分钟累计后自动结算（每 600 秒，idol_good 仍在榜）
        local fansAfterTick = idolGood.personalFans
        sim2:Tick(600)
        assert(idolGood.personalFans > fansAfterTick, "Tick 600 秒应自动结算趋势效果")
        -- 组合坏趋势（舞台争议）掉粉：清空榜单只留 stage_low，避免好趋势增益抵消
        sim2.state.weibo.hot = {}
        WeiboService.OnShowSettled(sim2, release2, {
            name = "名曲挑战",
            category = "variety",
            result = { score = 40, numberOne = false, members = {} },
        })
        local groupFansNow = group2.groupFans
        WeiboService.SettleTrendEffects(sim2)
        assert(group2.groupFans < groupFansNow, "组合坏趋势（舞台争议）应掉粉")

        -- ===== 10. 杂志拍摄结算：发布杂志新微博（#组合名# 话题）+ 杂志热搜 =====
        local ActivityService = require("IdolCompany.Domain.ActivityService")
        local magSched = {
            id = "mag_sched_1",
            activityId = "magazine",
            groupId = group2.id,
            idolIds = { group2.memberIds[1] },
            scope = "member",
            settled = false,
            startedAt = sim2.state.now - 3600,
            endsAt = sim2.state.now - 60,
        }
        table.insert(sim2.state.schedules, magSched)
        ActivityService.SettleActivity(sim2, magSched)
        local magPost = sim2:GetWeiboPosts()[1]
        assert(magPost.kind == "magazine", "magazine settle should publish new post, got " .. tostring(magPost.kind))
        assert(string.find(magPost.text, "#" .. group2.name .. "#") ~= nil,
            "magazine post should have #group# topic: " .. tostring(magPost.text))
        assert(#magPost.comments >= 1, "magazine post should have initial comment")
        local foundMagazineHot = false
        for _, item in ipairs(WeiboService.GetHotSearch(sim2)) do
            if item.source == "magazine" then foundMagazineHot = true end
        end
        assert(foundMagazineHot, "magazine settle should create hot search")

        -- ===== 11. 微博互动推进：点赞/转发随时间增长，评论保持固定 =====
        local growPost = sim2:GetWeiboPosts()[1]
        assert(growPost.kind == "magazine", "current top post should be magazine post")
        local gc0, gl0, gr0 = #growPost.comments, growPost.likes, growPost.reposts
        WeiboService.AdvancePosts(sim2, 8) -- 8 游戏小时结算一次
        assert(#growPost.comments == gc0, "comments should stay fixed, got " .. #growPost.comments)
        assert(growPost.likes > gl0, "likes should grow over time")
        assert(growPost.reposts > gr0, "reposts should grow over time")
        -- 回归微博（主线）点赞也增长
        local relPost = WeiboService.OnReleasePublished(sim2, release2)
        assert(relPost, "release post published")
        local rc0 = #relPost.comments
        WeiboService.AdvancePosts(sim2, 8)
        assert(#relPost.comments == rc0, "release post comments should stay fixed")
        -- Tick 驱动验证：推进 8 游戏小时自动结算互动
        local tickLikes = relPost.likes
        sim2:Tick(8 * 3600)
        assert(relPost.likes > tickLikes, "Tick 8h should drive post interactions")

        -- ===== 12. 微博不设实际上限：连续发布多条微博不被截断 =====
        for i = 1, 15 do
            local manyRelease = {
                id = "rel_many_" .. i, groupId = group2.id, type = "single", title = "连发微博" .. i,
                titleSongId = song2.id, bsideSongIds = {},
                parts = { [group2.memberIds[1]] = 100 },
                state = "published", kind = "comeback",
                createdAt = sim2.state.now, publishedAt = sim2.state.now,
                windowEndsAt = sim2.state.now + 86400,
                promo = { sales = { units = 0 }, stage = {} },
            }
            sim2.state.releases[manyRelease.id] = manyRelease
            WeiboService.OnReleasePublished(sim2, manyRelease)
        end
        local postCount = #sim2:GetWeiboPosts()
        assert(postCount > 12, "posts should not be capped at 12, got " .. postCount)

        print("[WEIBO] smoke 通过：发帖/评论/热搜共存/衰减/共享榜/个人趋势/节目微博/杂志微博/互动增长/微博无上限 全部正常")
    end)
    if not ok then
        print("[WEIBO] smoke 失败：" .. tostring(err))
        error(err)
    end
end
