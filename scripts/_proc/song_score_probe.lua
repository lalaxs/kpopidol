-- 数值探针：验证歌曲制作 ScoreSongDims 的上限分布（离线一次性分析，不影响游戏）
function Start()
    local ok, err = pcall(function()
        local Tags = require("IdolCompany.Data.CatalogTags")
        math.randomseed(20260827)

        local DIM_KEYS = Tags.DIM_KEYS

        -- 复刻 ProductionService.StartSongProduction 的班底合成
        local function roleAttr(role)
            if role == "composer" then return "melody" end
            if role == "lyricist" then return "lyric" end
            return "arrange"
        end
        local STAFF_STYLE_BONUS = 0.12
        local JOB_BONUS = 0.18
        local function jobMul(job, role)
            local primary = ({ producer = "arrange", composer = "melody", lyricist = "lyric" })[job]
            return (primary == roleAttr(role)) and (1 + JOB_BONUS) or 1
        end
        local function styleMul(styleBiasStaff, songStyle)
            if styleBiasStaff and songStyle and styleBiasStaff == songStyle then return 1 + STAFF_STYLE_BONUS end
            return 1
        end

        -- 复刻 Catalogs 的四维打分入口（与引擎内 ScoreSongDims 一致）
        local function evaluate(opts)
            local scored = Tags.ScoreSongDims({
                genreId = opts.genreId, themeId = opts.themeId,
                moodId = opts.moodId, textureId = opts.textureId,
                tier = opts.tier,
                staff = {
                    melody = opts.melody or 0,
                    lyric = opts.lyric or 0,
                    arrange = opts.arrange or 0,
                    hook = ((opts.melody or 0) + (opts.lyric or 0) + (opts.arrange or 0)) / 3,
                },
                random = opts.random,
            })
            local d = scored.dims
            local mean = (d.melody + d.lyric + d.arrange + d.hook) / 4
            local spread = math.abs(d.melody - mean) + math.abs(d.lyric - mean)
                + math.abs(d.arrange - mean) + math.abs(d.hook - mean)
            local quality = mean - spread * 0.08
            local grade = quality >= 90 and "S" or quality >= 80 and "A"
                or quality >= 70 and "B" or quality >= 60 and "C"
                or quality >= 50 and "D" or "F"
            return d, quality, grade, scored.parts
        end

        local fmt = function(v) return string.format("%5.1f", v) end

        ------------------------------------------------------------------
        -- A. 无涌现基准（错开配方）：hiphop+cosmos+heal+piano（无任何配方命中）
        ------------------------------------------------------------------
        print("== A. 无涌现基准（不命中配方） ==")
        for _, staffSkill in ipairs({ 55, 70, 85, 99 }) do
            local mul = 1 + JOB_BONUS
            local craft = staffSkill * mul
            local d, q, g = evaluate({
                genreId = "hiphop", themeId = "cosmos", moodId = "heal", textureId = "piano",
                tier = 6, melody = craft, lyric = craft, arrange = craft, random = function() return 0 end,
            })
            print(string.format("staff=%d T6 无涌现: m%s l%s a%s h%s | quality=%.1f (%s)",
                staffSkill, fmt(d.melody), fmt(d.lyric), fmt(d.arrange), fmt(d.hook), q, g))
        end

        ------------------------------------------------------------------
        -- B. 命中高分配方 + 各档员工
        ------------------------------------------------------------------
        print("== B. 高分配方「安可烟火」bonus=19 rock+festival+epic+strings ==")
        for _, case in ipairs({ { t = 2, s = 55 }, { t = 2, s = 85 }, { t = 4, s = 70 }, { t = 6, s = 55 }, { t = 6, s = 70 }, { t = 6, s = 85 }, { t = 6, s = 99 } }) do
            local styleBonus = styleMul("cool", "cool") -- rock=cool epic=cool 双命中的理想态
            local craft = case.s * (1 + JOB_BONUS) * styleBonus
            local d, q, g = evaluate({
                genreId = "rock", themeId = "festival", moodId = "epic", textureId = "strings",
                tier = case.t, melody = craft, lyric = craft, arrange = craft, random = function() return 0 end,
            })
            print(string.format("staff=%d T%d: m%s l%s a%s h%s | quality=%.1f (%s)",
                case.s, case.t, fmt(d.melody), fmt(d.lyric), fmt(d.arrange), fmt(d.hook), q, g))
        end

        print("== B2. 高分配方「王座回响」bonus=18 pop+festival+epic+vocal_stack ==")
        local craft = 70 * (1 + JOB_BONUS)
        local d, q, g = evaluate({
            genreId = "pop", themeId = "festival", moodId = "epic", textureId = "vocal_stack",
            tier = 6, melody = craft, lyric = craft, arrange = craft, random = function() return 0 end,
        })
        print(string.format("staff=70 T6: m%s l%s a%s h%s | quality=%.1f (%s)", fmt(d.melody), fmt(d.lyric), fmt(d.arrange), fmt(d.hook), q, g))

        ------------------------------------------------------------------
        -- C. 中档配方（bonus≈12）随员工成长
        ------------------------------------------------------------------
        print("== C. 中档配方「汽水气泡」bonus=12 pop+summer+playful+synth ==")
        for _, s in ipairs({ 55, 70, 85, 99 }) do
            local c = s * (1 + JOB_BONUS)
            local dd, qq, gg = evaluate({
                genreId = "pop", themeId = "summer", moodId = "playful", textureId = "synth",
                tier = 6, melody = c, lyric = c, arrange = c, random = function() return 0 end,
            })
            print(string.format("staff=%d T6: m%s l%s a%s h%s | quality=%.1f (%s)", s, fmt(dd.melody), fmt(dd.lyric), fmt(dd.arrange), fmt(dd.hook), qq, gg))
        end

        ------------------------------------------------------------------
        -- D. 分层贡献拆解：安可烟火 + staff85 + T6
        ------------------------------------------------------------------
        print("== D. 分层贡献（staff85 T6 安可烟火） ==")
        local d4, _, _, parts = evaluate({
            genreId = "rock", themeId = "festival", moodId = "epic", textureId = "strings",
            tier = 6, melody = 85 * 1.18, lyric = 85 * 1.18, arrange = 85 * 1.18, random = function() return 0 end,
        })
        for _, key in ipairs(DIM_KEYS) do
            local total = parts.staff[key] + parts.tags[key] + parts.recipe[key] + parts.tier[key]
            print(string.format("%-7s staff=%5.1f(%2.0f%%) tags=%5.1f(%2.0f%%) recipe=%5.1f(%2.0f%%) tier=%4.1f(%2.0f%%) -> %3d%s",
                key, parts.staff[key], parts.staff[key] / total * 100,
                parts.tags[key], parts.tags[key] / total * 100,
                parts.recipe[key], parts.recipe[key] / total * 100,
                parts.tier[key], parts.tier[key] / total * 100,
                d4[key], total > 99 and " (撞顶截断" .. string.format("%.0f", total) .. ")" or ""))
        end

        ------------------------------------------------------------------
        -- E. 随机分布统计：同一高配班底在所有配方上的表现
        ------------------------------------------------------------------
        print("== E. 统计：staff=75 全固定班底, 所有配方对应最优四轴组合, T6, 200 组随机轴组合 ==")
        local crafts = 75 * (1 + JOB_BONUS)
        local bestQ, sumQ, cnt99, n = -999, 0, 0, 200
        local grades = {}
        for i = 1, n do
            local gd = Tags.GENRE_TAGS[math.random(#Tags.GENRE_TAGS)]
            local td = Tags.THEME_TAGS[math.random(#Tags.THEME_TAGS)]
            local md = Tags.MOOD_TAGS[math.random(#Tags.MOOD_TAGS)]
            local xd = Tags.TEXTURE_TAGS[math.random(#Tags.TEXTURE_TAGS)]
            local em = Tags.MatchEmergence(gd.id, td.id, md.id, xd.id)
            if em then
                local dd, qq, gg = evaluate({
                    genreId = gd.id, themeId = td.id, moodId = md.id, textureId = xd.id,
                    tier = 6, melody = crafts, lyric = crafts, arrange = crafts,
                })
                sumQ = sumQ + qq
                if qq > bestQ then bestQ = qq end
                if dd.melody >= 99 or dd.lyric >= 99 or dd.arrange >= 99 or dd.hook >= 99 then cnt99 = cnt99 + 1 end
                grades[gg] = (grades[gg] or 0) + 1
            else
                n = n - 1
            end
        end
        local gr = {}
        for gname, c in pairs(grades) do gr[#gr + 1] = gname .. "=" .. c end
        table.sort(gr)
        print(string.format("有涌现样本 %d 个 | 平均质量 %.1f 最高 %.1f | 任一维度撞顶99 比例 %.0f%% | 评级 %s",
            n, sumQ / math.max(n, 1), bestQ, cnt99 / math.max(n, 1) * 100, table.concat(gr, " ")))

        ------------------------------------------------------------------
        -- F/G. 调参对照（仅内存内修改，不影响真实配置）
        ------------------------------------------------------------------
        local function runStats(seed)
            local bestX, sumX, cntX, nx, gX = -999, 0, 0, 0, {}
            crafts = 75 * (1 + JOB_BONUS)
            math.randomseed(seed)
            for i = 1, 300 do
                local gd2 = Tags.GENRE_TAGS[math.random(#Tags.GENRE_TAGS)]
                local td2 = Tags.THEME_TAGS[math.random(#Tags.THEME_TAGS)]
                local md2 = Tags.MOOD_TAGS[math.random(#Tags.MOOD_TAGS)]
                local xd2 = Tags.TEXTURE_TAGS[math.random(#Tags.TEXTURE_TAGS)]
                if Tags.MatchEmergence(gd2.id, td2.id, md2.id, xd2.id) then
                    local dd2, qq2, gg2 = evaluate({
                        genreId = gd2.id, themeId = td2.id, moodId = md2.id, textureId = xd2.id,
                        tier = 6, melody = crafts, lyric = crafts, arrange = crafts,
                    })
                    sumX = sumX + qq2
                    if qq2 > bestX then bestX = qq2 end
                    if dd2.melody >= 99 or dd2.lyric >= 99 or dd2.arrange >= 99 or dd2.hook >= 99 then cntX = cntX + 1 end
                    gX[gg2] = (gX[gg2] or 0) + 1
                    nx = nx + 1
                end
            end
            local grX = {}
            for gname, c in pairs(gX) do grX[#grX + 1] = gname .. "=" .. c end
            table.sort(grX)
            print(string.format("   有涌现样本 %d | 平均 %.1f 最高 %.1f | 撞顶率 %.0f%% | %s",
                nx, sumX / math.max(nx, 1), bestX, cntX / math.max(nx, 1) * 100, table.concat(grX, " ")))
        end

        local function case(label, genreId, themeId, moodId, textureId, s, t)
            local c = s * (1 + JOB_BONUS)
            local dd, qq, gg = evaluate({
                genreId = genreId, themeId = themeId, moodId = moodId, textureId = textureId,
                tier = t, melody = c, lyric = c, arrange = c, random = function() return 0 end,
            })
            print(string.format("%s staff=%d T%d: m%s l%s a%s h%s | quality=%.1f (%s)",
                label, s, t, fmt(dd.melody), fmt(dd.lyric), fmt(dd.arrange), fmt(dd.hook), qq, gg))
        end

        print("== G. 当前线上参数下的阶梯（安可烟火 bonus=19） ==")
        case("新手·低档", "rock", "festival", "epic", "strings", 55, 2)
        case("中期·中档", "rock", "festival", "epic", "strings", 70, 4)
        case("后期·高档", "rock", "festival", "epic", "strings", 85, 6)
        case("毕业·顶配", "rock", "festival", "epic", "strings", 99, 6)
        runStats(777)

        ------------------------------------------------------------------
        -- H. 风格一致度对照：同班底(50)/T1/不命中配方，仅风格分散度不同
        ------------------------------------------------------------------
        print("== H. 风格一致度（staff50 T1） ==")
        local function showCoherence(label, genreId, themeId, moodId, textureId)
            local c = 50 * (1 + JOB_BONUS)
            local scored = Tags.ScoreSongDims({
                genreId = genreId, themeId = themeId, moodId = moodId, textureId = textureId,
                tier = 1,
                staff = { melody = c, lyric = c, arrange = c, hook = c },
                random = function() return 0 end,
            })
            local d = scored.dims
            local mean = (d.melody + d.lyric + d.arrange + d.hook) / 4
            local spread = math.abs(d.melody - mean) + math.abs(d.lyric - mean)
                + math.abs(d.arrange - mean) + math.abs(d.hook - mean)
            local quality = mean - spread * 0.08
            local grade = quality >= 90 and "S" or quality >= 80 and "A"
                or quality >= 70 and "B" or quality >= 60 and "C"
                or quality >= 50 and "D" or "F"
            print(string.format("%s | 多数票=%d 一致度=%.2f%s | m%s l%s a%s h%s | quality=%.1f (%s)",
                label, scored.coherenceVotes or 0, scored.coherence or 1,
                scored.emergence and (" 命中「" .. scored.emergence.name .. "」") or "",
                fmt(d.melody), fmt(d.lyric), fmt(d.arrange), fmt(d.hook), quality, grade))
        end
        showCoherence("三轴纯系(jazz+campus+sweet+piano)", "jazz", "campus", "sweet", "piano")
        showCoherence("两两打架(latin+summer+melancholy+synth)", "latin", "summer", "melancholy", "synth")
        showCoherence("全部打架(latin+summer+melancholy+guitar)", "latin", "summer", "melancholy", "guitar")
        showCoherence("全纯系且命中配方(pop+first_love+sweet+piano)", "pop", "first_love", "sweet", "piano")
    end)
    if not ok then log:Write(LOG_ERROR, "[song-score-probe] " .. tostring(err)) end
    engine:Exit()
end
