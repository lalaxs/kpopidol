function Start()
    local ok, err = pcall(function()
        local SimulationFacade = require("IdolCompany.Domain.SimulationFacade")
        local Catalogs = require("IdolCompany.Data.Catalogs")
        local Schema = require("IdolCompany.Data.Schema")
        local gatewayMod = require("IdolCompany.Net.CompanyCommandGateway")
        local sim = SimulationFacade.New()
        sim:BootstrapNewGame({ debugSeed = true })
        local gw = gatewayMod.New(sim)

        local function exec(cmd, payload)
            local okCmd, msg, result = gw:Execute(cmd, payload or {})
            assert(okCmd, cmd .. " failed: " .. tostring(msg))
            return result
        end

        -- 工位已满时先解雇再招，验证招聘渠道
        local n0 = 0
        for _ in pairs(sim.state.staff) do n0 = n0 + 1 end
        local spareId
        for id, s in pairs(sim.state.staff) do
            if s.job == "composer" then spareId = id break end
        end
        if n0 >= 3 and spareId then
            exec("FireStaff", { staffId = spareId })
            n0 = n0 - 1
        end
        exec("HireStaff", { channel = "normal" })
        -- 指定再招一名作曲家，保证三席齐全
        local hasComposer = false
        for _, s in pairs(sim.state.staff) do
            if s.job == "composer" then hasComposer = true end
        end
        if not hasComposer then
            local extraId
            local producerCount, lyricCount = 0, 0
            for id, s in pairs(sim.state.staff) do
                if s.job == "producer" then
                    producerCount = producerCount + 1
                    if producerCount > 1 then extraId = id end
                elseif s.job == "lyricist" then
                    lyricCount = lyricCount + 1
                    if lyricCount > 1 then extraId = id end
                end
            end
            if extraId then exec("FireStaff", { staffId = extraId }) end
            local hired = exec("HireStaff", { channel = "advanced", job = "composer" })
            assert(hired and hired.job == "composer", "hired composer")
        end
        local n1 = 0
        for _ in pairs(sim.state.staff) do n1 = n1 + 1 end
        assert(n1 >= 3, "staff hired")

        -- 找制作人/作曲/作词
        local producerId, composerId, lyricistId
        for id, s in pairs(sim.state.staff) do
            if s.job == "producer" and not producerId then producerId = id end
            if s.job == "composer" and not composerId then composerId = id end
            if s.job == "lyricist" and not lyricistId then lyricistId = id end
        end
        assert(producerId and composerId and lyricistId, "need 3 roles")

        -- 攒一点灵感（空闲按等级产出）
        sim:Tick(3600 * 3)
        assert((sim.state.resources.inspiration or 0) > 5, "inspiration grew")

        -- 发现词条
        local inspBefore = sim.state.resources.inspiration
        exec("ProduceDailyTag", { staffId = composerId, axis = "genre" })
        assert(sim.state.resources.inspiration == math.floor(inspBefore + 0.5) - 5, "tag costs 5 insp")

        -- 情绪只解锁、不可养成
        local mood = sim.state.tags.mood[1]
        assert(mood, "mood tag")
        assert(mood.level == nil and mood.exp == nil, "mood has no level")
        assert(#Catalogs.GENRE_TAGS == 10 and #Catalogs.THEME_TAGS == 15, "tag pool size")
        assert(#Catalogs.MOOD_TAGS == 14 and #Catalogs.TEXTURE_TAGS == 6, "mood/texture pool size")
        assert(#Catalogs.EMERGENCE_RECIPES == 59, "emergence recipe count")
        local desk = Catalogs.MatchEmergence("pop", "first_love", "sweet", "piano")
        assert(desk and desk.name == "课桌情书" and desk.bonus == 14, "desk letter recipe")
        assert(desk.dims and desk.dims.lyric > desk.dims.arrange, "desk letter leans lyric")
        local campus = Catalogs.MatchEmergence("pop", "campus", "heal", "piano")
        assert(campus and campus.name == "课桌情书", "wider desk letter net")
        local cheer = Catalogs.MatchEmergence("pop", "first_love", "sweet", "vocal_stack")
        assert(cheer and cheer.name == "应援色恋曲" and cheer.bonus == 15, "cheer recipe wins on texture")
        local finale = Catalogs.MatchEmergence("rock", "festival", "epic", "strings")
        assert(finale and finale.name == "安可烟火" and finale.bonus == 19, "encore fireworks")
        local loveBias = Catalogs.TagDimBias(Catalogs.FindTagDef("theme", "first_love"))
        local breakupBias = Catalogs.TagDimBias(Catalogs.FindTagDef("theme", "breakup"))
        assert(loveBias.lyric == breakupBias.lyric, "themes differ by shape not power")
        assert(loveBias.hook > breakupBias.hook and breakupBias.arrange > loveBias.arrange, "first love vs breakup split")
        local jazzBias = Catalogs.TagDimBias(Catalogs.FindTagDef("genre", "jazz"))
        assert(jazzBias.arrange == 4 and jazzBias.melody == 3, "rare only nudges existing dims")
        local scored = Catalogs.ScoreSongDims({
            genreId = "pop",
            themeId = "first_love",
            moodId = "sweet",
            textureId = "piano",
            tier = 2,
            staff = { melody = 60, lyric = 60, arrange = 60, hook = 60 },
            random = function() return 0 end,
        })
        assert(scored.dims.lyric > scored.dims.arrange, "tags plus emergence sculpt lyric over arrange")
        assert(scored.parts and scored.parts.staff.lyric > scored.parts.tier.lyric, "staff outweighs tier")
        local staffOnly = Catalogs.ScoreSongDims({
            genreId = "pop",
            themeId = "first_love",
            moodId = "sweet",
            textureId = "piano",
            tier = 2,
            staff = { melody = 90, lyric = 90, arrange = 90, hook = 90 },
            random = function() return 0 end,
        })
        local staffDelta = staffOnly.dims.lyric - scored.dims.lyric
        assert(staffDelta >= 10 and staffDelta <= 14, "staff is the competence floor")
        local noRecipe = Catalogs.ScoreSongDims({
            genreId = "hiphop",
            themeId = "summer",
            moodId = "melancholy",
            textureId = "piano",
            tier = 2,
            staff = { melody = 60, lyric = 60, arrange = 60, hook = 60 },
            random = function() return 0 end,
        })
        assert(not noRecipe.emergence, "mismatched axes skip emergence")
        assert(scored.dims.lyric > noRecipe.dims.lyric, "emergence is extra not required")
        assert(Schema.ClassifySong({ melody = 80, lyric = 80, arrange = 80, hook = 80 }) == "balanced", "balanced class")
        assert(Schema.ClassifySong({ melody = 40, lyric = 40, arrange = 40, hook = 40 }) == "filler", "filler class")
        assert(Schema.ClassifySong({ melody = 60, lyric = 78, arrange = 60, hook = 60 }) == "lyricLead", "lyric lead class")

        -- 取可用词条
        local function pick(axis)
            for _, item in ipairs(sim.state.tags[axis] or {}) do
                if axis == "mood" or (item.count or 0) > 0 then return item.id end
            end
            return nil
        end
        local genreId = pick("genre")
        local themeId = pick("theme")
        local textureId = pick("texture")
        local moodId = pick("mood")
        assert(genreId and themeId and textureId and moodId, "tags ready")

        local songsBefore = 0
        for _ in pairs(sim.state.songs) do songsBefore = songsBefore + 1 end

        local song = exec("StartSongProduction", {
            tier = 2,
            genreId = genreId,
            themeId = themeId,
            textureId = textureId,
            moodId = moodId,
            producerId = producerId,
            composerId = composerId,
            lyricistId = lyricistId,
            title = "M4 Smoke Track",
        })
        assert(song and song.state == "producing", "producing")
        assert(sim.state.staff[producerId].busySongId == song.id, "producer busy")

        -- 同时第二首
        local g2, t2, x2 = pick("genre"), pick("theme"), pick("texture")
        -- 可能词条被消耗，再补
        if not g2 then
            exec("ProduceDailyTag", { staffId = composerId, axis = "genre" })
            g2 = pick("genre")
        end
        -- 推进完成第一首
        sim:Tick(3.5 * 3600)
        local s1 = sim.state.songs[song.id]
        assert(s1.state == "demo_ready", "demo ready got " .. tostring(s1.state))
        assert(sim.state.staff[producerId].busySongId == nil, "producer freed")

        -- 录音
        exec("StartRecording", { songId = song.id })
        assert(sim.state.songs[song.id].state == "recording", "recording")
        sim:Tick(4 * 3600)
        assert(sim.state.songs[song.id].state == "library_idle", "library idle")
        assert(sim.state.songs[song.id].dims.arrange >= s1.dims.arrange, "arrange buff")

        -- 即时培训经验
        exec("TrainStaff", { staffId = composerId, kind = "exp" })

        print("[M4 SMOKE] ALL PASSED")
    end)
    if not ok then
        print("[M4 SMOKE] FAILED: " .. tostring(err))
        log:Write(LOG_ERROR, tostring(err))
    end
    engine:Exit()
end
