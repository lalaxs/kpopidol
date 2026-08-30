-- 数值探针：开局班底 + 开局词条池下 F 档可达性（tierPerLevel=2.5 校准后）
function Start()
    local ok, err = pcall(function()
        local Tags = require("IdolCompany.Data.CatalogTags")
        math.randomseed(20260830)

        local function grade(q)
            return q >= 90 and "S" or q >= 80 and "A" or q >= 70 and "B"
                or q >= 60 and "C" or q >= 50 and "D" or "F"
        end

        -- 与 ProductionService.StartSongProduction 同构：craft 已含职位加成后传入
        local function evaluate(genreId, themeId, moodId, textureId, crafts, tier, samples)
            local minQ, maxQ, sumQ = 999, -999, 0
            local emName = "-"
            for _ = 1, samples do
                local scored = Tags.ScoreSongDims({
                    genreId = genreId, themeId = themeId, moodId = moodId, textureId = textureId,
                    tier = tier,
                    staff = {
                        melody = crafts.melody, lyric = crafts.lyric, arrange = crafts.arrange,
                        hook = (crafts.melody + crafts.lyric + crafts.arrange) / 3,
                    },
                })
                local d = scored.dims
                local mean = (d.melody + d.lyric + d.arrange + d.hook) / 4
                local spread = math.abs(d.melody - mean) + math.abs(d.lyric - mean)
                    + math.abs(d.arrange - mean) + math.abs(d.hook - mean)
                local q = mean - spread * 0.08
                minQ, maxQ = math.min(minQ, q), math.max(maxQ, q)
                sumQ = sumQ + q
                if scored.emergence then emName = scored.emergence.name end
            end
            return minQ, sumQ / samples, maxQ, emName
        end

        -- 开局词条池：曲风 pop/dance × 主题 first_love/summer × 情绪 sweet/fiery × 质感 synth
        local combos = {}
        for _, g in ipairs({ "pop", "dance" }) do
            for _, t in ipairs({ "first_love", "summer" }) do
                for _, m in ipairs({ "sweet", "fiery" }) do
                    combos[#combos + 1] = { g, t, m, "synth" }
                end
            end
        end

        -- 开局班底：制作人/作曲/作词主属性 roll 48~72，craft = 属性 ×1.18（本职 ×0.4 进分）
        local crews = {
            { label = "开局班底·最低 roll(48)", crafts = { melody = 48 * 1.18, lyric = 48 * 1.18, arrange = 48 * 1.18 } },
            { label = "开局班底·均值(60)",      crafts = { melody = 60 * 1.18, lyric = 60 * 1.18, arrange = 60 * 1.18 } },
            { label = "开局班底·最高 roll(72)", crafts = { melody = 72 * 1.18, lyric = 72 * 1.18, arrange = 72 * 1.18 } },
        }

        local SAMPLES = 30
        for _, crew in ipairs(crews) do
            print("== " .. crew.label .. " ==")
            for _, tier in ipairs({ 1, 2 }) do
                for _, c in ipairs(combos) do
                    local minQ, avgQ, maxQ, em = evaluate(c[1], c[2], c[3], c[4], crew.crafts, tier, SAMPLES)
                    print(string.format("  %s+%s+%s T%d: %.1f~%.1f (均%.1f) %s%s",
                        c[1], c[2], c[3], tier, minQ, maxQ, avgQ, grade(avgQ),
                        em ~= "-" and (" 「" .. em .. "」") or ""))
                end
            end
        end

        -- 极端差配：错席班底（作词家顶作曲席，非主属性 32~56 均值 44，无职位加成）+ 全打架 + T1
        print("== 极端差配：错席班底(44/44/56.6) + 全打架 latin+summer+melancholy+guitar T1 ==")
        local minQ, avgQ, maxQ = evaluate("latin", "summer", "melancholy", "guitar",
            { melody = 44, lyric = 44, arrange = 48 * 1.18 }, 1, SAMPLES)
        print(string.format("  %.1f~%.1f (均%.1f) %s", minQ, maxQ, avgQ, grade(avgQ)))
    end)
    if not ok then log:Write(LOG_ERROR, "[opening-floor-probe] " .. tostring(err)) end
    engine:Exit()
end
