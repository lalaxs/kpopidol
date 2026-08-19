local Id = require("IdolCompany.Core.Id")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")
local CharacterEditor = require("IdolCompany.CharacterEditor")

local Schema = {}
Schema.STATE_VERSION = 2

local function Pick(list)
    return list[math.random(1, #list)]
end

local function RandomStyle()
    return Pick(Catalogs.STYLES).id
end

local function RandomPersonality()
    return Pick(Catalogs.PERSONALITIES).id
end

local function RollTraits(rareChance)
    local pool = { "stage_monster", "fragile", "everyman", "diehard" }
    local traits = {}
    local first = pool[math.random(1, #pool)]
    table.insert(traits, first)
    if math.random() < 0.35 then
        local second
        repeat
            second = pool[math.random(1, #pool)]
        until second ~= first
        table.insert(traits, second)
    end
    -- rareChance 影响是否倾向稀有特质（简化：高潜时替换第一个为稀有）
    if math.random() < (rareChance or 0.12) then
        traits[1] = math.random() < 0.5 and "stage_monster" or "diehard"
    end
    return traits
end

local function HasRareTrait(traits)
    for _, traitId in ipairs(traits or {}) do
        local def = Catalogs.TRAITS[traitId]
        if def and def.rare then return true end
    end
    return false
end

function Schema.CalcIdolSalary(stats, traits)
    local sum = 0
    local count = 0
    for _, value in pairs(stats) do
        sum = sum + value
        count = count + 1
    end
    local avg = count > 0 and (sum / count) or 50
    local rareMulSign = HasRareTrait(traits) and 1.35 or 1.0
    local rareMulSalary = HasRareTrait(traits) and 1.2 or 1.0
    local signingFee = MathUtil.Round((7000 + avg * 160) * rareMulSign / 100) * 100
    local dailySalary = MathUtil.Round((900 + avg * 28) * rareMulSalary / 50) * 50
    return signingFee, dailySalary, avg
end

--- 解雇补偿按七天日薪结算，统一向上取整到百位，避免 UI 与服务端计算不一致。
function Schema.CalcFireFee(person)
    local dailySalary = math.max(0, tonumber(person and person.dailySalary) or 0)
    return math.ceil(dailySalary * 7 / 100) * 100
end

function Schema.StatGrade(value)
    value = tonumber(value) or 0
    if value >= 90 then return "S"
    elseif value >= 80 then return "A"
    elseif value >= 70 then return "B"
    elseif value >= 60 then return "C"
    elseif value >= 50 then return "D"
    end
    return "F"
end

function Schema.StaffAttrValue(staff, attr)
    if not staff then return 0 end
    local attrs = staff.attrs or {}
    if attr == "arrange" then
        return tonumber(attrs.arrange or attrs.craft) or 0
    elseif attr == "melody" then
        return tonumber(attrs.melody or attrs.muse) or 0
    elseif attr == "lyric" then
        return tonumber(attrs.lyric or attrs.mastery) or 0
    end
    return tonumber(attrs[attr]) or 0
end

function Schema.NormalizeStaffAttrs(raw, job, opts)
    raw = raw or {}
    opts = opts or {}
    local jobDef = Catalogs.STAFF_JOBS[job]
    local primary = jobDef and jobDef.primaryAttr or "arrange"
    local function pick(attr, legacy)
        local value = raw[attr]
        if value == nil then value = raw[legacy] end
        return MathUtil.Clamp(tonumber(value) or 40, 1, 99)
    end
    local attrs = {
        arrange = pick("arrange", "craft"),
        melody = pick("melody", "muse"),
        lyric = pick("lyric", "mastery"),
    }
    -- 仅创建时抬主属性，避免培训副属性后被每帧冲掉
    if opts.ensurePrimary then
        local otherMax = 0
        for key, value in pairs(attrs) do
            if key ~= primary and value > otherMax then otherMax = value end
        end
        if attrs[primary] <= otherMax then
            attrs[primary] = MathUtil.Clamp(otherMax + 6, 1, 99)
        end
    end
    return attrs
end

function Schema.CalcStaffSalary(job, level, attrs)
    local base = Catalogs.STAFF_JOBS[job] and Catalogs.STAFF_JOBS[job].baseSalary or 10000
    attrs = attrs or {}
    local avg = ((attrs.arrange or 50) + (attrs.melody or 50) + (attrs.lyric or 50)) / 3
    return MathUtil.Round(base * (0.8 + (level or 1) * 0.07 + avg / 400))
end

function Schema.StaffExpToNext(level)
    return Catalogs.StaffExpToNext(level)
end

function Schema.StaffInspirationPerHour(staff)
    return Catalogs.StaffInspirationPerHour(staff and staff.level or 1)
end

function Schema.StaffDailyTagLimit(staff)
    return Catalogs.StaffDailyTagLimit(staff and staff.level or 1)
end

function Schema.ApplyStaffExp(staff, amount)
    if not staff then return 0 end
    local gained = math.max(0, MathUtil.Round(tonumber(amount) or 0))
    if gained <= 0 then return 0 end
    staff.exp = math.max(0, tonumber(staff.exp) or 0) + gained
    local maxLevel = Catalogs.STAFF_MAX_LEVEL or 20
    local leveled = 0
    while (staff.level or 1) < maxLevel do
        local need = Schema.StaffExpToNext(staff.level or 1)
        if (staff.exp or 0) < need then break end
        staff.exp = (staff.exp or 0) - need
        staff.level = (staff.level or 1) + 1
        leveled = leveled + 1
        staff.attrs = Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
        for _, key in ipairs({ "arrange", "melody", "lyric" }) do
            staff.attrs[key] = MathUtil.Clamp((staff.attrs[key] or 40) + 1, 1, 99)
        end
    end
    if (staff.level or 1) >= maxLevel then
        staff.level = maxLevel
        staff.exp = math.min(staff.exp or 0, Schema.StaffExpToNext(maxLevel) - 1)
    end
    staff.dailyTagLimit = Schema.StaffDailyTagLimit(staff)
    staff.dailySalary = Schema.CalcStaffSalary(staff.job, staff.level, staff.attrs)
    return gained
end

function Schema.IsStaffBusy(staff, now)
    if not staff then return false end
    if staff.busySongId then return true end
    local untilAt = tonumber(staff.trainEndsAt)
    return untilAt ~= nil and (tonumber(now) or 0) < untilAt
end

function Schema.StaffStatus(staff, now)
    if not staff then return "idle" end
    if staff.busySongId then return "producing" end
    local untilAt = tonumber(staff.trainEndsAt)
    if untilAt and (tonumber(now) or 0) < untilAt then return "training" end
    return "idle"
end

function Schema.GetStudioCapacity(state)
    local studio = state and state.studio or {}
    local def = Catalogs.StudioLevelDef(studio.level or 1)
    local nextDef = Catalogs.StudioLevelDef((def.level or 1) + 1)
    local nextFee = nil
    if nextDef and nextDef.level == (def.level or 1) + 1 then
        nextFee = nextDef.upgradeFee
    end
    return {
        level = def.level,
        staffSlots = def.staffSlots,
        produceSlots = def.produceSlots,
        maxLevel = Catalogs.MaxStudioLevel(),
        nextFee = nextFee,
    }
end

function Schema.CreateIdol(options)
    options = options or {}
    local boost = options.boost or 0
    local stats = {
        looks = MathUtil.Clamp(math.random(40, 70) + boost, 1, 99),
        vocal = MathUtil.Clamp(math.random(40, 70) + boost, 1, 99),
        dance = MathUtil.Clamp(math.random(40, 70) + boost, 1, 99),
        stage = MathUtil.Clamp(math.random(35, 65) + boost, 1, 99),
        rap = MathUtil.Clamp(math.random(30, 60) + boost, 1, 99),
        eq = MathUtil.Clamp(math.random(40, 70) + boost, 1, 99),
        iq = MathUtil.Clamp(math.random(40, 70) + boost, 1, 99),
        creative = MathUtil.Clamp(math.random(30, 60) + boost, 1, 99),
    }
    local traits = options.traits or RollTraits(options.rareChance or 0.12)
    local signingFee, dailySalary = Schema.CalcIdolSalary(stats, traits)
    local gender = options.gender or (math.random() < 0.55 and "F" or "M")
    local name = options.name or (Pick(Catalogs.LAST_NAMES) .. Pick(Catalogs.FIRST_NAMES))
    local appearanceGender = (gender == "M" or gender == "male") and "male" or "female"
    local appearance = options.appearance
        or CharacterEditor.CreateRandomAppearance(name, appearanceGender)
    if appearance then
        appearance = CharacterEditor.NormalizeAppearance(appearance)
        appearance.name = name
    end
    return {
        id = options.id or Id.Next("idol"),
        name = name,
        gender = gender,
        appearance = appearance,
        stats = stats,
        style = options.style or RandomStyle(),
        personality = options.personality or RandomPersonality(),
        traits = traits,
        condition = {
            health = options.health or math.random(72, 95),
            mood = options.mood or math.random(70, 92),
            stamina = options.stamina or math.random(65, 95),
            injuryUntil = nil,
        },
        personalFans = options.personalFans or math.random(20, 120),
        dailySalary = dailySalary,
        signingFeePaid = signingFee,
        groupId = nil,
        roomId = options.roomId or "office",
        debuted = false,
        status = "idle",
    }
end

function Schema.CreateStaff(job, options)
    options = options or {}
    if not Catalogs.STAFF_JOBS[job] then job = "composer" end
    local boost = (options.boost or 0) * 6
    local jobDef = Catalogs.STAFF_JOBS[job]
    local primary = jobDef and jobDef.primaryAttr or "arrange"
    local function roll(isPrimary)
        local lo = isPrimary and 48 or 32
        local hi = isPrimary and 72 or 56
        return MathUtil.Clamp(math.random(lo, hi) + boost, 20, 99)
    end
    local attrs = Schema.NormalizeStaffAttrs({
        arrange = roll(primary == "arrange"),
        melody = roll(primary == "melody"),
        lyric = roll(primary == "lyric"),
    }, job, { ensurePrimary = true })
    local level = options.level or 1
    local staff = {
        id = options.id or Id.Next("staff"),
        name = options.name or (Pick(Catalogs.LAST_NAMES) .. Pick({ "制作", "编曲", "词场", "声景", "节拍" })),
        job = job,
        style = options.style or RandomStyle(),
        attrs = attrs,
        level = level,
        exp = options.exp or 0,
        dailySalary = Schema.CalcStaffSalary(job, level, attrs),
        dailyTagUsed = 0,
        dailyTagLimit = Schema.StaffDailyTagLimit({ level = level }),
        busySongId = nil,
        trainKind = nil,
        trainEndsAt = nil,
    }
    return staff
end

function Schema.CreateSong(options)
    options = options or {}
    local genre = options.genre or Pick(Catalogs.GENRE_TAGS)
    local theme = options.theme or Pick(Catalogs.THEME_TAGS)
    local texture = options.texture or Pick(Catalogs.TEXTURE_TAGS)
    local mood = options.mood or Pick(Catalogs.MOOD_TAGS)
    local tier = options.tier or math.random(2, 4)
    local emergence = options.emergence
    if emergence == nil then
        emergence = Catalogs.MatchEmergence(genre.id, theme.id, mood.id, texture.id)
    end
    local dims = options.dims or {
        melody = MathUtil.Clamp(math.random(48, 78), 1, 99),
        lyric = MathUtil.Clamp(math.random(48, 78), 1, 99),
        arrange = MathUtil.Clamp(math.random(48, 78), 1, 99),
        hook = MathUtil.Clamp(math.random(48, 78), 1, 99),
    }
    local quality = (dims.melody + dims.lyric + dims.arrange + dims.hook) / 4
    local performance = {
        vocal = genre.vocal,
        dance = genre.dance,
        rap = genre.rap,
    }
    local title = options.title
    if emergence and emergence.name then
        title = emergence.name
    elseif not title or title == "" then
        title = Pick(Catalogs.SONG_TITLES)
    end
    return {
        id = options.id or Id.Next("song"),
        title = title,
        axes = {
            genreId = genre.id,
            themeId = theme.id,
            textureId = texture.id,
            moodId = mood.id,
        },
        emergenceName = emergence and emergence.name or nil,
        emergenceBonus = emergence and (emergence.bonus or 0) or 0,
        emergenceDims = emergence and emergence.dims or nil,
        tier = tier,
        credits = options.credits or {},
        dims = dims,
        quality = quality,
        grade = Schema.GradeFromQuality(quality),
        internalClass = Schema.ClassifySong(dims),
        performance = performance,
        state = options.state or "library_idle",
        ownerAlbumId = options.ownerAlbumId,
        ownerReleaseId = nil,
        createdAt = options.createdAt or Time.Now(),
        recordedAt = options.recordedAt or Time.Now(),
        produceEndsAt = nil,
        recordEndsAt = nil,
        hasMv = options.hasMv == true,
        mvState = options.mvState or (options.hasMv and "ready" or "none"),
        mvEndsAt = options.mvEndsAt,
        mvShotAt = options.mvShotAt,
    }
end

function Schema.CreateAlbum(options)
    options = options or {}
    local typeId = options.type or "single"
    local typeDef = Catalogs.ReleaseType(typeId)
    return {
        id = options.id or Id.Next("album"),
        groupId = options.groupId,
        type = typeDef and typeDef.id or "single",
        title = options.title or "未命名专辑",
        titleSongId = options.titleSongId,
        bsideSongIds = MathUtil.DeepCopy(options.bsideSongIds or {}),
        state = options.state or "library",
        releaseId = options.releaseId,
        makeFee = options.makeFee or (typeDef and typeDef.makeFee) or 0,
        makeHours = options.makeHours or (typeDef and typeDef.makeHours) or 0,
        assembleEndsAt = options.assembleEndsAt,
        createdAt = options.createdAt or Time.Now(),
    }
end

function Schema.GradeFromQuality(quality)
    quality = tonumber(quality) or 0
    if quality >= 90 then return "S"
    elseif quality >= 80 then return "A"
    elseif quality >= 70 then return "B"
    elseif quality >= 60 then return "C"
    elseif quality >= 50 then return "D"
    else return "E" end
end

function Schema.ClassifySong(dims)
    dims = dims or {}
    local melody = tonumber(dims.melody) or 50
    local lyric = tonumber(dims.lyric) or 50
    local arrange = tonumber(dims.arrange) or 50
    local hook = tonumber(dims.hook) or 50
    local mean = (melody + lyric + arrange + hook) / 4
    local spread = math.max(melody, lyric, arrange, hook) - math.min(melody, lyric, arrange, hook)
    local function high(value) return value >= 70 end
    local function mid(value) return value >= 52 and value < 70 end
    local function lead(value)
        return value >= mean + 8 and value >= 68
    end

    if mean < 48 then return "filler" end
    if spread >= 28 and mean < 62 then return "polar" end
    if mean >= 70 and spread <= 12 then return "balanced" end
    if high(hook) and high(arrange) and mid(melody) then return "danceHook" end
    if high(hook) and high(melody) then return "summerBop" end
    if high(lyric) and high(melody) and not high(hook) then return "tearjerker" end
    if high(arrange) and high(lyric) and hook < 62 then return "nicheArt" end
    if high(hook) and melody < 62 then return "earworm" end
    if high(melody) and hook < 62 then return "slowburn" end
    if lead(lyric) and lyric >= melody and lyric >= arrange and lyric >= hook then return "lyricLead" end
    if lead(arrange) and arrange >= melody and arrange >= lyric and arrange >= hook then return "arrangeLead" end
    return "solid"
end

function Schema.EmptyTagInventory()
    return {
        genre = {},
        theme = {},
        texture = {},
        mood = {},
    }
end

--- 向库存追加一条可消耗词条（曲风/主题/质感）
function Schema.AddConsumableTag(inventory, axis, tagDef)
    inventory = inventory or Schema.EmptyTagInventory()
    local bucket = inventory[axis]
    if type(bucket) ~= "table" then
        inventory[axis] = {}
        bucket = inventory[axis]
    end
    for _, item in ipairs(bucket) do
        if item.id == tagDef.id then
            item.count = (item.count or 0) + 1
            return item
        end
    end
    local entry = {
        id = tagDef.id,
        name = tagDef.name,
        rarity = tagDef.rarity or "normal",
        styleBias = tagDef.styleBias,
        count = 1,
    }
    table.insert(bucket, entry)
    return entry
end

--- 情绪词条：解锁即可反复选用，无品质档、无等级。
function Schema.EnsureMoodTag(inventory, moodDef)
    inventory = inventory or Schema.EmptyTagInventory()
    inventory.mood = inventory.mood or {}
    for _, item in ipairs(inventory.mood) do
        if item.id == moodDef.id then
            item.name = moodDef.name or item.name
            item.styleBias = moodDef.styleBias or item.styleBias
            item.unlocked = true
            item.level = nil
            item.exp = nil
            item.rarity = nil
            item.count = nil
            return item
        end
    end
    local entry = {
        id = moodDef.id,
        name = moodDef.name,
        styleBias = moodDef.styleBias,
        unlocked = true,
    }
    table.insert(inventory.mood, entry)
    return entry
end

function Schema.NormalizeTagInventory(inventory)
    local out = Schema.EmptyTagInventory()
    if type(inventory) ~= "table" then return out end
    for _, axis in ipairs({ "genre", "theme", "texture", "mood" }) do
        for _, item in ipairs(inventory[axis] or {}) do
            local def = Catalogs.FindTagDef(axis, item and item.id)
            if def then
                if axis == "mood" then
                    Schema.EnsureMoodTag(out, def)
                else
                    local entry = Schema.AddConsumableTag(out, axis, def)
                    entry.count = math.max(0, tonumber(item.count) or entry.count or 0)
                end
            end
        end
    end
    return out
end

function Schema.NormalizeGroupRoles(roles)
    local out = {}
    if type(roles) ~= "table" then return out end
    for idolId, role in pairs(roles) do
        local roleId = role
        if type(role) == "table" then
            roleId = role[1] or role.id or role.role
        end
        if type(roleId) == "string" and roleId ~= "" then
            out[tostring(idolId)] = roleId
        end
    end
    return out
end

local function NormalizeKeyedRecords(raw)
    local out = {}
    if type(raw) ~= "table" then return out end
    if raw[1] ~= nil then
        for _, item in ipairs(raw) do
            if type(item) == "table" and item.id then
                out[item.id] = item
            end
        end
        return out
    end
    for key, item in pairs(raw) do
        if type(item) == "table" then
            if not item.id then item.id = tostring(key) end
            out[item.id] = item
        end
    end
    return out
end

function Schema.KeyedRecordsToList(map)
    local list = {}
    if type(map) ~= "table" then return list end
    for _, item in pairs(map) do
        if type(item) == "table" then table.insert(list, item) end
    end
    table.sort(list, function(a, b)
        return tostring(a.id or "") < tostring(b.id or "")
    end)
    return list
end

function Schema.NormalizeIdols(state)
    if type(state) ~= "table" then return state end
    state.idols = NormalizeKeyedRecords(state.idols)
    return state
end

function Schema.NormalizeGroups(state)
    if type(state) ~= "table" then return state end
    local groups = NormalizeKeyedRecords(state.groups)
    for _, group in pairs(groups) do
        group.memberIds = group.memberIds or {}
        group.roles = Schema.NormalizeGroupRoles(group.roles)
        group.groupStyle = group.groupStyle or "pure"
        group.name = group.name or "未命名组合"
        group.groupFans = tonumber(group.groupFans) or 0
        group.fanHeat = tonumber(group.fanHeat) or 0
        group.activityCooldown = type(group.activityCooldown) == "table" and group.activityCooldown or {}
        group.debuted = group.debuted == true
        group.chemistry = tonumber(group.chemistry) or 0
        for _, idolId in ipairs(group.memberIds) do
            local idol = state.idols and state.idols[idolId]
            if type(idol) == "table" then
                idol.groupId = group.id
            end
        end
    end
    -- 调试种子默认团名相同，读档时清掉无人空壳，避免选团页画出两张一样的卡。
    local byName = {}
    for id, group in pairs(groups) do
        local key = tostring(group.name or "")
        byName[key] = byName[key] or {}
        table.insert(byName[key], group)
    end
    for _, bucket in pairs(byName) do
        if #bucket > 1 then
            table.sort(bucket, function(a, b)
                local ca, cb = #(a.memberIds or {}), #(b.memberIds or {})
                if ca ~= cb then return ca > cb end
                local fa, fb = tonumber(a.groupFans) or 0, tonumber(b.groupFans) or 0
                if fa ~= fb then return fa > fb end
                return tostring(a.id) < tostring(b.id)
            end)
            for i = 2, #bucket do
                local extra = bucket[i]
                if #(extra.memberIds or {}) == 0 and not extra.currentReleaseId then
                    groups[extra.id] = nil
                end
            end
        end
    end
    state.groups = groups
    return state
end

function Schema.NormalizeKeyedCollections(state)
    if type(state) ~= "table" then return state end
    Schema.NormalizeIdols(state)
    Schema.NormalizeGroups(state)
    state.staff = NormalizeKeyedRecords(state.staff)
    state.teachers = NormalizeKeyedRecords(state.teachers)
    state.songs = NormalizeKeyedRecords(state.songs)
    state.albums = NormalizeKeyedRecords(state.albums)
    state.releases = NormalizeKeyedRecords(state.releases)
    state.schedules = NormalizeKeyedRecords(state.schedules)
    return state
end

function Schema.NormalizeSongRecord(song)
    if type(song) ~= "table" then return song end
    song.axes = song.axes or {}
    local genre = Catalogs.FindTagDef("genre", song.axes.genreId) or Catalogs.GENRE_TAGS[1]
    local theme = Catalogs.FindTagDef("theme", song.axes.themeId) or Catalogs.THEME_TAGS[1]
    local texture = Catalogs.FindTagDef("texture", song.axes.textureId) or Catalogs.TEXTURE_TAGS[1]
    local mood = Catalogs.FindTagDef("mood", song.axes.moodId) or Catalogs.MOOD_TAGS[1]
    song.axes.genreId = genre.id
    song.axes.themeId = theme.id
    song.axes.textureId = texture.id
    song.axes.moodId = mood.id
    local emergence = Catalogs.MatchEmergence(genre.id, theme.id, mood.id, texture.id)
    song.emergenceName = emergence and emergence.name or nil
    song.emergenceBonus = emergence and (emergence.bonus or 0) or 0
    song.emergenceDims = emergence and emergence.dims or nil
    if emergence and emergence.name then
        song.title = emergence.name
    end
    song.internalClass = Schema.ClassifySong(song.dims)
    if song.hasMv == true or song.mvState == "ready" then
        song.hasMv = true
        song.mvState = "ready"
    elseif song.mvState == "shooting" then
        song.hasMv = false
        song.mvState = "shooting"
    else
        song.hasMv = false
        song.mvState = "none"
        song.mvEndsAt = nil
    end
    return song
end

function Schema.ConsumeTag(inventory, axis, tagId)
    local bucket = inventory and inventory[axis]
    if type(bucket) ~= "table" then return false end
    for _, item in ipairs(bucket) do
        if item.id == tagId and (item.count or 0) > 0 then
            item.count = item.count - 1
            return true
        end
    end
    return false
end

function Schema.FindTag(inventory, axis, tagId)
    local bucket = inventory and inventory[axis]
    if type(bucket) ~= "table" then return nil end
    for _, item in ipairs(bucket) do
        if item.id == tagId then return item end
    end
    return nil
end

function Schema.CreateEmptyState(options)
    options = options or {}
    local now = options.now or Time.Now()
    Id.Reset()
    return {
        version = Schema.STATE_VERSION,
        companyId = Id.Next("company"),
        name = options.name or "LUMEN 方块娱乐",
        createdAt = now,
        now = now,
        lastTickAt = now,
        dayKey = Time.DayKey(now),
        resources = {
            -- 正式开局：偏紧，避免开局躺赢
            cash = options.cash or 120000,
            fans = options.fans or 80,
            reputation = options.reputation or 12,
            inspiration = options.inspiration or 2,
        },
        rooms = {
            office = { id = "office" },
            practice = {
                rooms = {
                    { id = "practice_1", capacity = 6, teacherId = nil },
                },
            },
            studio = { id = "studio" },
            classroom = { id = "classroom" },
            lounge = { id = "lounge" },
        },
        studio = {
            level = 1,
        },
        idols = {},
        staff = {},
        teachers = {},
        groups = {},
        songs = {},
        albums = {},
        tags = Schema.EmptyTagInventory(),
        releases = {},
        schedules = {},
        audition = nil,
        rankings = {
            weeklyStage = 0,
            weekKey = Time.WeekKey(now),
            npc = {},
        },
        notices = {},
        flags = {
            debugSeed = options.debugSeed == true,
        },
        debugSpeed = 1,
        notice = options.notice or "公司已开业。请先招募练习生、组建组合。",
    }
end

--- 正式开局：2 练习生 + 1 制作人，无赠曲，逼走主链路
function Schema.CreateOfficialStartState(options)
    options = options or {}
    options.debugSeed = false
    options.cash = options.cash or 120000
    options.fans = options.fans or 80
    options.reputation = options.reputation or 12
    options.inspiration = options.inspiration or 2
    options.notice = "正式开局：资金偏紧。招募 → 建团 → 制作 → 准备发行 → 手动公开。"
    local state = Schema.CreateEmptyState(options)

    for i = 1, 2 do
        local idol = Schema.CreateIdol({
            boost = 0,
            rareChance = 0.1,
            gender = i == 1 and "F" or "M",
            roomId = "office",
        })
        state.idols[idol.id] = idol
    end
    local producer = Schema.CreateStaff("producer", { boost = 0 })
    state.staff[producer.id] = producer
    -- 少量普通词条起步；情绪只解锁，不养成
    for _, tag in ipairs({ Catalogs.GENRE_TAGS[1], Catalogs.GENRE_TAGS[2] }) do
        Schema.AddConsumableTag(state.tags, "genre", tag)
    end
    for _, tag in ipairs({ Catalogs.THEME_TAGS[1], Catalogs.THEME_TAGS[2] }) do
        Schema.AddConsumableTag(state.tags, "theme", tag)
    end
    for _, tag in ipairs({ Catalogs.TEXTURE_TAGS[1] }) do
        Schema.AddConsumableTag(state.tags, "texture", tag)
    end
    Schema.EnsureMoodTag(state.tags, Catalogs.MOOD_TAGS[1])
    Schema.EnsureMoodTag(state.tags, Catalogs.MOOD_TAGS[2])
    return state
end

function Schema.CreateDebugSeedState(options)
    options = options or {}
    options.debugSeed = true
    options.cash = options.cash or 280000
    options.fans = options.fans or 1200
    options.reputation = options.reputation or 35
    options.inspiration = options.inspiration or 5
    local state = Schema.CreateEmptyState(options)

    for i = 1, 6 do
        local idol = Schema.CreateIdol({
            boost = i <= 2 and 8 or 0,
            rareChance = 0.2,
            gender = i % 2 == 0 and "F" or "M",
            roomId = "office",
        })
        state.idols[idol.id] = idol
    end

    local jobs = { "producer", "composer", "lyricist" }
    for _, job in ipairs(jobs) do
        local staff = Schema.CreateStaff(job, { boost = 1 })
        state.staff[staff.id] = staff
    end

    for i = 1, 8 do
        local song = Schema.CreateSong({
            title = Catalogs.SONG_TITLES[((i - 1) % #Catalogs.SONG_TITLES) + 1],
            state = "library_idle",
            tier = 2 + (i % 3),
        })
        state.songs[song.id] = song
    end

    -- 预置词条：消耗轴给次数，情绪只解锁
    for _, tag in ipairs(Catalogs.GENRE_TAGS) do
        Schema.AddConsumableTag(state.tags, "genre", tag)
        Schema.AddConsumableTag(state.tags, "genre", tag)
    end
    for _, tag in ipairs(Catalogs.THEME_TAGS) do
        Schema.AddConsumableTag(state.tags, "theme", tag)
        Schema.AddConsumableTag(state.tags, "theme", tag)
    end
    for _, tag in ipairs(Catalogs.TEXTURE_TAGS) do
        Schema.AddConsumableTag(state.tags, "texture", tag)
        Schema.AddConsumableTag(state.tags, "texture", tag)
    end
    for _, tag in ipairs(Catalogs.MOOD_TAGS) do
        Schema.EnsureMoodTag(state.tags, tag)
    end

    state.studio = { level = 3 }
    state.notice = "调试种子已加载：6 名练习生、3 名制作员工、8 首空闲已录曲、词条库存。可制作新曲或制作专辑。"
    return state
end

function Schema.DetectForm(memberGenders)
    if #memberGenders <= 0 then return "solo" end
    if #memberGenders == 1 then return "solo" end
    local hasF, hasM = false, false
    for _, gender in ipairs(memberGenders) do
        if gender == "F" then hasF = true end
        if gender == "M" then hasM = true end
    end
    if hasF and hasM then return "mixed" end
    if hasF then return "girl" end
    return "boy"
end

return Schema
