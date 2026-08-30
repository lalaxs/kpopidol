-- _proc/profile_reviews_probe.lua — 验证档案页「属性/评价」双页签与评价评论生成：
--   1. body 构建包含页签行（属性/评价），默认属性页签（含资质/属性格）
--   2. 点击「评价」→ 触发 RefreshModal → 重建后展示粉丝构成 + 评论流
--   3. 评论内容基于性格/属性/粉丝结构；同签名生成稳定；属性变化后评论跟随
--   4. 零粉丝偶像显示空状态
-- 运行：<项目根>/.cli/UrhoXRuntime _proc/profile_reviews_probe.lua -tapcode_dir=<项目根> -tool_mode
function Start()
    local ok, err = pcall(function()
        local UI = require("urhox-libs/UI")
        local LumenTheme = require("IdolCompany.UI.LumenTheme")
        local IdolWidgets = require("IdolCompany.UI.IdolWidgets")
        local ProfileReviews = require("IdolCompany.UI.ProfileReviews")
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")

        local themeDef = LumenTheme.Create(UI)
        UI.Init({ theme = themeDef.theme, scale = UI.Scale.DEFAULT })

        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({})
        local okGroup, gmsg = sim:DebugEnsureGroup({})
        assert(okGroup, "DebugEnsureGroup: " .. tostring(gmsg))
        local idol = sim:GetIdols()[1]
        assert(idol, "has idol")

        -- 固定养成画像：唱功最强 / 舞蹈最弱 / 温柔 / 有黑粉盘 / 女团（欧尼称呼）
        idol.gender = "F"
        idol.personality = "gentle"
        idol.stats = idol.stats or {}
        idol.stats.vocal, idol.stats.dance, idol.stats.stage = 88, 42, 70
        idol.stats.rap, idol.stats.looks, idol.stats.iq, idol.stats.creative = 55, 76, 60, 52
        idol.stats.eq = 60
        idol.personalFans, idol.loyalFans, idol.casualFans, idol.haters = 12000, 3600, 8400, 260

        local refreshCount = 0
        local ctx = {
            UI = UI,
            COLORS = themeDef.colors,
            PANEL_SHADOW = themeDef.panelShadow,
            simulation = sim,
            OpenModal = function(config) config = config end,
            CloseModal = function() end,
            RefreshModal = function() refreshCount = refreshCount + 1 end,
            SetNotice = function(text) print("[notice] " .. tostring(text)) end,
        }

        -- 收集树内文本
        local function collectTexts(widget, out)
            out = out or {}
            if not widget then return out end
            local text = widget.props and widget.props.text
            if type(text) == "string" then table.insert(out, text) end
            for _, child in ipairs(widget.children or {}) do collectTexts(child, out) end
            if widget.bodyChildren_ then for _, c in ipairs(widget.bodyChildren_) do collectTexts(c, out) end end
            return out
        end

        -- 1. 默认属性页签
        Shared_ui_check = require("IdolCompany.UI.Shared")
        Shared_ui_check.ui.profileTab = "attrs"
        local body = IdolWidgets.BuildProfileBody(ctx, idol)
        local texts = collectTexts(body)
        local function has(t, x)
            for _, v in ipairs(t) do if v == x then return true end end
            return false
        end
        assert(has(texts, "属性") and has(texts, "评价"), "tabs should exist")
        assert(has(texts, "演唱") and has(texts, "资质上限") == false and has(texts, "外貌"), "attrs content should show stats")
        assert(has(texts, "健康") and has(texts, "心情"), "attrs tab shows header info")
        print("[probe] 1. attrs tab default OK")

        -- 2. 点击「评价」页签 → RefreshModal 触发
        local found = nil
        local function findChip(widget)
            if not widget or found then return end
            local props = widget.props or {}
            if props.onClick then
                local kids = widget.children or {}
                if #kids == 1 and kids[1].props and kids[1].props.text == "评价" then
                    found = widget
                    return
                end
            end
            for _, child in ipairs(widget.children or {}) do findChip(child) end
            if widget.bodyChildren_ then for _, c in ipairs(widget.bodyChildren_) do findChip(c) end end
        end
        findChip(body)
        assert(found, "reviews tab chip found")
        found.props.onClick()
        assert(refreshCount == 1, "RefreshModal should fire, got " .. refreshCount)
        assert(Shared_ui_check.ui.profileTab == "reviews", "tab state updated")
        print("[probe] 2. tab switch triggers RefreshModal OK")

        -- 3. 重建后为评价内容：仅页签 + 粉丝数量 + 评论流（不展示偶像信息头）
        body = IdolWidgets.BuildProfileBody(ctx, idol)
        texts = collectTexts(body)
        assert(has(texts, "粉丝") and has(texts, "路人") and has(texts, "死忠") and has(texts, "黑粉"),
            "fan counts summary should exist")
        assert(not has(texts, "健康") and not has(texts, "心情") and not has(texts, "日薪"),
            "reviews tab should hide idol header info")
        local roleMarkCount = 0
        for _, v in ipairs(texts) do
            if v == "死忠" or v == "路人" or v == "黑粉" then roleMarkCount = roleMarkCount + 1 end
        end
        assert(roleMarkCount == 3, "role labels only in summary row, got " .. roleMarkCount)
        local preview = ProfileReviews.Generate(idol)
        assert(#preview == 6, "12000 fans should yield 6 comments, got " .. #preview)
        local AFFECTION = { "欧尼", "姐姐", "欧巴", "哥哥" }
        local MEDIA_WORDS = { "直拍", "综艺", "生图", "开麦", "音源", "逐帧", "切片", "杂志" }
        for _, c in ipairs(preview) do
            assert(has(texts, c.text), "comment text rendered: " .. tostring(c.text))
            assert(not c.text:find("{", 1, true), "placeholder must be resolved: " .. tostring(c.text))
            for _, word in ipairs(MEDIA_WORDS) do
                assert(not c.text:find(word, 1, true),
                    "comment should not mention media objects: " .. tostring(c.text))
            end
            -- 黑粉不用任何爱称
            if c.role == "hater" then
                for _, term in ipairs(AFFECTION) do
                    assert(not c.text:find(term, 1, true),
                        "hater should not use affectionate terms: " .. tostring(c.text))
                end
            end
        end
        local likeLabelCount = 0
        for _, v in ipairs(texts) do
            if type(v) == "string" and v:find("^赞 ") then likeLabelCount = likeLabelCount + 1 end
        end
        assert(likeLabelCount == 0, "likes should not be displayed")
        print("[probe] 3. reviews panel OK (comments=" .. #preview .. ", no role marks/likes in rows)")

        -- 4. 评论生成：内容基于画像，同签名稳定，属性变化后跟随
        local c1 = ProfileReviews.Generate(idol)
        local c2 = ProfileReviews.Generate(idol)
        print("[probe] ----- 样例评论（" .. idol.name .. " gentle 唱88/舞42 黑粉260）-----")
        for i, c in ipairs(c1) do
            print(string.format("[probe] #%d [%s] %s (赞%s/踩%s): %s",
                i, tostring(c.role), tostring(c.author), tostring(c.likes), tostring(c.dislikes), tostring(c.text)))
        end
        assert(#c1 == #c2 and #c1 == 6, "stable comment count, got " .. #c1)
        -- 本批次文案不重复
        local seenTexts = {}
        for _, c in ipairs(c1) do
            assert(not seenTexts[c.text], "duplicate comment text: " .. c.text)
            seenTexts[c.text] = true
        end
        -- 名字昵称变体：小x / xx（x=名字末字）
        local lastName = ""
        for _, code in utf8.codes(idol.name) do lastName = utf8.char(code) end
        local NICK_TERMS = { idol.name, "小" .. lastName, lastName .. lastName }
        for i = 1, #c1 do
            assert(c1[i].text == c2[i].text and c1[i].author == c2[i].author, "same signature -> same comments")
            local addressed = c1[i].text:find("欧尼", 1, true) or c1[i].text:find("姐姐", 1, true)
                or c1[i].text:find("你", 1, true)
            for _, term in ipairs(NICK_TERMS) do
                if c1[i].text:find(term, 1, true) then addressed = true end
            end
            assert(addressed, "text should address the idol: " .. c1[i].text)
        end
        local fanCount, passerbyCount, haterCount = 0, 0, 0
        for _, c in ipairs(c1) do
            if c.role == "fan" then fanCount = fanCount + 1
            elseif c.role == "passerby" then passerbyCount = passerbyCount + 1
            else haterCount = haterCount + 1 end
        end
        assert(fanCount == 2, "2 loyal fans comments, got " .. fanCount)
        assert(haterCount == 2, "6 slots with haters>0 should give 2 hater comments, got " .. haterCount)
        -- 唱功 88 最强 → 死忠评语来自 statStrong.vocal 池；舞蹈 42 最弱 → 黑评来自 statWeak.dance 池
        local praiseVocal, mockDance = false, false
        local Catalogs = require("IdolCompany.Data.Catalogs")
        local function matchesPool(text, pool, terms)
            -- 称呼按角色池随机，对比时穷举所有变体
            for _, poolText in ipairs(pool) do
                for _, term in ipairs(terms) do
                    if text == poolText:gsub("{chengwei}", term):gsub("{name}", idol.name) then
                        return true
                    end
                end
            end
            return false
        end
        local vocalPool = Catalogs.WEIBO_PROFILE_REVIEWS.loyal.statStrong.vocal
        local dancePool = Catalogs.WEIBO_PROFILE_REVIEWS.hater.statWeak.dance
        for _, c in ipairs(c1) do
            if c.role == "fan" and matchesPool(c.text, vocalPool,
                { "欧尼", "姐姐", idol.name, "小" .. lastName, lastName .. lastName }) then
                praiseVocal = true
            end
            if c.role == "hater" and matchesPool(c.text, dancePool, { idol.name, "你" }) then
                mockDance = true
            end
        end
        assert(praiseVocal, "best stat (vocal) should be praised somewhere")
        assert(mockDance, "worst stat (dance) should be mocked by hater")
        -- 属性变化 → 签名变化 → 评论刷新
        idol.stats.vocal, idol.stats.dance = 60, 85
        local c3 = ProfileReviews.Generate(idol)
        assert(c3[1].text ~= c1[1].text or #c3 ~= #c1 or c3[#c3].text ~= c1[#c1].text, "stat change should refresh comments")
        idol.stats.vocal, idol.stats.dance = 88, 42
        ProfileReviews.Generate(idol)
        print("[probe] 4. generation rules OK (fan=" .. fanCount .. " passerby=" .. passerbyCount .. " hater=" .. haterCount .. ")")

        -- 4b. 评价数量随粉丝量：未到 1000 → 暂无留言；1000 起 1 条，每 +2000→+1 条，封顶 6 条
        local fanCases = {
            { fans = 500, want = 0 }, { fans = 1000, want = 1 }, { fans = 2900, want = 1 },
            { fans = 3000, want = 2 }, { fans = 5000, want = 3 }, { fans = 9000, want = 5 },
            { fans = 11000, want = 6 }, { fans = 50000, want = 6 },
        }
        for _, case in ipairs(fanCases) do
            idol.personalFans = case.fans
            local list = ProfileReviews.Generate(idol)
            assert(#list == case.want,
                string.format("fans=%d should give %d comments, got %d", case.fans, case.want, #list))
            if case.want == 0 then
                local emptyPanel = ProfileReviews.BuildPanel(UI, themeDef.colors, idol)
                assert(has(collectTexts(emptyPanel), "暂无粉丝留言"),
                    "below 1000 fans should show 暂无粉丝留言")
            end
        end
        idol.personalFans = 12000
        ProfileReviews.Generate(idol)
        print("[probe] 4b. fan-count scaling OK (0/1/1/2/3/5/6/6)")

        -- 4d. 创作路线门槛：非创作路线（无文艺气质且创作 <80）不评「创作」维度
        idol.traits = { "diligent" }
        idol.stats.creative = 30  -- 创作垫底，但非创作路线 → 不会被嘲写词/自作曲
        local noCreative = ProfileReviews.Generate(idol)
        local creativePraisePool = Catalogs.WEIBO_PROFILE_REVIEWS.loyal.statStrong.creative
        for _, c in ipairs(noCreative) do
            assert(not matchesPool(c.text, creativePraisePool,
                { "欧尼", "姐姐", idol.name, "小" .. lastName, lastName .. lastName }),
                "non-creative idol should not get creative praise: " .. tostring(c.text))
            assert(not c.text:find("自作曲", 1, true) and not c.text:find("原创", 1, true)
                and not c.text:find("创作", 1, true),
                "non-creative idol should not be teased about creation: " .. tostring(c.text))
        end
        -- 创作路线（文艺气质 + 创作最高）→ 会被聊创作
        idol.traits = { "lyric_soul" }
        idol.stats.creative = 92
        idol.stats.vocal = 60  -- 让创作成为最强属性
        local creativeIdolList = ProfileReviews.Generate(idol)
        local hasCreative = false
        for _, c in ipairs(creativeIdolList) do
            if matchesPool(c.text, creativePraisePool,
                { "欧尼", "姐姐", idol.name, "小" .. lastName, lastName .. lastName }) then
                hasCreative = true
            end
        end
        assert(hasCreative, "creative-route idol should get creative praise")
        -- 恢复画像
        idol.traits = {}
        idol.stats.creative, idol.stats.vocal = 52, 88
        ProfileReviews.Generate(idol)
        print("[probe] 4d. creative-route gating OK")

        -- 4c. 跨天是「整批替换」不是「追加」：模拟日期推进，条数不变、内容换新
        local realDate = os.date
        os.date = function(fmt) return realDate(fmt, 1756684800) end -- 固定为某天 A
        local dayA = ProfileReviews.Generate(idol)
        os.date = function(fmt) return realDate(fmt, 1756771200) end -- 次日 B
        local dayB = ProfileReviews.Generate(idol)
        os.date = realDate
        assert(#dayA == #dayB and #dayA == 6,
            string.format("next day should REPLACE (same count), got %d -> %d", #dayA, #dayB))
        local sameAsA = 0
        for _, a in ipairs(dayA) do
            for _, b in ipairs(dayB) do
                if a.text == b.text then sameAsA = sameAsA + 1 end
            end
        end
        assert(sameAsA < #dayA, "next day should refresh content, not keep identical batch")
        ProfileReviews.Generate(idol) -- 恢复真实日期下的缓存
        print(string.format("[probe] 4c. daily replace OK (day A/B both %d 条, 重合 %d 条)", #dayA, sameAsA))

        -- 打印样例供人工核对文案
        print("[probe] ----- 样例评论（" .. idol.name .. " gentle 唱88/舞42 黑粉260）-----")
        for _, c in ipairs(c1) do
            print(string.format("[probe] [%s] %s (赞%s/踩%s): %s",
                tostring(c.role), tostring(c.author), tostring(c.likes), tostring(c.dislikes), tostring(c.text)))
        end

        -- 5. 零粉丝空状态：显示「暂无粉丝留言」
        local rookie = {
            id = "rookie_probe", name = "新人探针", personality = "steady",
            personalFans = 0, loyalFans = nil, casualFans = nil, haters = 0,
            stats = { vocal = 50, dance = 50, stage = 50, rap = 50, looks = 50, iq = 50, creative = 50 },
        }
        assert(#ProfileReviews.Generate(rookie) == 0, "0 fans -> empty comments")
        local rookiePanel = ProfileReviews.BuildPanel(UI, themeDef.colors, rookie)
        local rookieTexts = collectTexts(rookiePanel)
        assert(has(rookieTexts, "暂无粉丝留言"), "empty state text should exist")
        -- 空状态水平垂直居中：UI.SetRoot + Layout 后量测标签位置
        UI.SetRoot(rookiePanel)
        UI.Layout()
        local emptyLabel
        local function findLabel(w)
            if not w or emptyLabel then return end
            if w.props and w.props.text == "暂无粉丝留言" then emptyLabel = w return end
            for _, child in ipairs(w.children or {}) do findLabel(child) end
            if w.bodyChildren_ then for _, c in ipairs(w.bodyChildren_) do findLabel(c) end end
            if w.contentContainer_ then findLabel(w.contentContainer_) end
        end
        findLabel(rookiePanel)
        assert(emptyLabel, "empty label found")
        local el = emptyLabel:GetAbsoluteLayoutForHitTest()
        local pr = rookiePanel:GetAbsoluteLayoutForHitTest()
        local cxOffset = math.abs((el.x + el.w / 2) - (pr.x + pr.w / 2))
        assert(cxOffset < 30, string.format("empty label should be h-centered, offset=%.0f", cxOffset))
        assert(el.y > pr.y + pr.h * 0.25 and el.y + el.h < pr.y + pr.h * 0.9,
            string.format("empty label should be v-centered, label y=%.0f panel h=%.0f", el.y, pr.h))
        print(string.format("[probe] empty state centered OK (label y=%.0f, panel h=%.0f)", el.y, pr.h))
        print("[probe] 5. empty state OK")

        print("[profile_reviews_probe] ALL PASS")
    end)
    if not ok then
        print("[profile_reviews_probe] FAIL: " .. tostring(err))
    end
    engine:Exit()
end
