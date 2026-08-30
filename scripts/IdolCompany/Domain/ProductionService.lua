--[[
  ProductionService — 做曲与 producing 到期
]]

local Schema = require("IdolCompany.Data.Schema")
local Catalogs = require("IdolCompany.Data.Catalogs")
local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Shared = require("IdolCompany.Domain.Shared")

local ProductionService = {}

local function CountProducing(state)
    local n = 0
    for _, song in pairs(state.songs) do
        if song.state == "producing" then n = n + 1 end
    end
    return n
end

local function RoleAttr(role)
    if role == "composer" then return "melody" end
    if role == "lyricist" then return "lyric" end
    return "arrange"
end

local function StyleMul(staff, songStyle)
    if not staff or not staff.style or not songStyle then return 1 end
    if staff.style == songStyle then return 1 + (Catalogs.STAFF_STYLE_BONUS or 0.12) end
    return 1
end

local function JobBonus(staff, role)
    local job = Catalogs.STAFF_JOBS[staff and staff.job]
    if not job then return 1 end
    if RoleAttr(role) == job.primaryAttr then return 1 + (job.bonus or 0.18) end
    return 1
end

local function ResolveIdolSeat(state, idolId)
    local idol = state.idols[idolId]
    if not idol then return nil end
    local creative = idol.stats and idol.stats.creative or 0
    if creative < 55 then return nil, "idol_creative" end
    local skill = MathUtil.Clamp(MathUtil.Round(creative * 0.9), 1, 99)
    return skill, "idol", idolId, idol
end

local function ResolveStaffSeat(state, staffId, attrName)
    local staff = state.staff[staffId]
    if not staff then return nil end
    staff.attrs = Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
    return Schema.StaffAttrValue(staff, attrName), "staff", staff.id, staff
end

local function ResolveSeat(state, ref, role, kindHint)
    local attrName = RoleAttr(role)
    local kind = kindHint
    local id = ref
    if type(ref) == "table" then
        kind = ref.type or ref.kind or kindHint
        id = ref.id or ref.staffId or ref.idolId
    end
    if kind == "idol" then
        return ResolveIdolSeat(state, id)
    end
    if kind == "staff" or type(id) == "string" then
        local skill, resolvedKind, resolvedId, obj = ResolveStaffSeat(state, id, attrName)
        if skill then return skill, resolvedKind, resolvedId, obj end
        if kind == "staff" then return nil end
        return ResolveIdolSeat(state, id)
    end
    return nil
end

local function ProduceCap(state)
    local cap = Schema.GetStudioCapacity(state)
    return cap.produceSlots or 1
end

local function TierDef(tier)
    for _, t in ipairs(Catalogs.PRODUCTION_TIERS) do
        if t.tier == tier then return t end
    end
    return nil
end

function ProductionService.StartSongProduction(sim, payload)
    payload = payload or {}
    local cap = ProduceCap(sim.state)
    if CountProducing(sim.state) >= cap then
        return Shared.Fail(string.format("同时制作最多 %d 首", cap))
    end

    local tier = tonumber(payload.tier) or 2
    local tierInfo = TierDef(tier)
    if not tierInfo then return Shared.Fail("未知投入档位") end
    -- 公司等级门槛：豪华企划(T5)/殿堂工程(T6)需等级达标，防止开局砸钱直接买评级
    local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
    local companyLevel = CompanyGrowthService.NormalizeState(sim).level
    if (tierInfo.unlockLevel or 1) > companyLevel then
        return Shared.Fail(string.format("「%s」需公司等级 Lv.%d（当前 Lv.%d），提升公司等级后解锁",
            tierInfo.name, tierInfo.unlockLevel, companyLevel))
    end
    if sim.state.resources.cash < tierInfo.fee then
        return Shared.Fail("资金不足，制作费 " .. tostring(tierInfo.fee))
    end

    local genreId = payload.genreId
    local themeId = payload.themeId
    local textureId = payload.textureId
    local moodId = payload.moodId
    if not genreId or not themeId or not textureId or not moodId then
        return Shared.Fail("请选择曲风/主题/质感/情绪四轴词条")
    end

    -- 消耗词条（情绪不耗次数）
    local genreTag = Schema.FindTag(sim.state.tags, "genre", genreId)
    local themeTag = Schema.FindTag(sim.state.tags, "theme", themeId)
    local textureTag = Schema.FindTag(sim.state.tags, "texture", textureId)
    local moodTag = Schema.FindTag(sim.state.tags, "mood", moodId)
    if not genreTag or (genreTag.count or 0) < 1 then return Shared.Fail("曲风词条不足") end
    if not themeTag or (themeTag.count or 0) < 1 then return Shared.Fail("主题词条不足") end
    if not textureTag or (textureTag.count or 0) < 1 then return Shared.Fail("质感词条不足") end
    if not moodTag then
        local moodDef = Catalogs.FindTagDef("mood", moodId)
        local moodName = moodDef and moodDef.name or "该情绪"
        return Shared.Fail(string.format("情绪【%s】未解锁，需公司等级达标后花资金解锁", moodName))
    end

    local producer = sim.state.staff[payload.producerId]
    if not producer or producer.job ~= "producer" then
        return Shared.Fail("制作人席必须是制作人员工")
    end
    producer.attrs = Schema.NormalizeStaffAttrs(producer.attrs, producer.job)
    if Schema.IsStaffBusy(producer, sim.state.now) then
        return Shared.Fail("制作人正在制作或培训中")
    end

    -- 作曲席：员工旋律或创作达标偶像
    local composerRef = payload.composerRef
    if type(composerRef) ~= "table" and payload.composerId then
        composerRef = { type = payload.composerKind or "staff", id = payload.composerId }
    end
    local composerCraft, composerKind, composerId, composerObj = ResolveSeat(sim.state, composerRef or payload.composerId, "composer", payload.composerKind)
    if not composerCraft then
        if composerKind == "idol_creative" then return Shared.Fail("偶像创作需 ≥55 才能顶作曲席") end
        return Shared.Fail("请指定作曲席（员工或创作≥55 偶像）")
    end
    local lyricistRef = payload.lyricistRef
    if type(lyricistRef) ~= "table" and payload.lyricistId then
        lyricistRef = { type = payload.lyricistKind or "staff", id = payload.lyricistId }
    end
    local lyricCraft, lyricKind, lyricId, lyricObj = ResolveSeat(sim.state, lyricistRef or payload.lyricistId, "lyricist", payload.lyricistKind)
    if not lyricCraft then
        if lyricKind == "idol_creative" then return Shared.Fail("偶像创作需 ≥55 才能顶作词席") end
        return Shared.Fail("请指定作词席（员工或创作≥55 偶像）")
    end
    if composerKind == "staff" and composerObj and Schema.IsStaffBusy(composerObj, sim.state.now) then
        return Shared.Fail("作曲员工忙碌中")
    end
    if lyricKind == "staff" and lyricObj and Schema.IsStaffBusy(lyricObj, sim.state.now) then
        return Shared.Fail("作词员工忙碌中")
    end
    if composerKind == "idol" and composerObj and composerObj.busySongId then
        return Shared.Fail("该偶像已在其他歌曲的创作者席")
    end
    if lyricKind == "idol" and lyricObj and lyricObj.busySongId then
        return Shared.Fail("该偶像已在其他歌曲的创作者席")
    end
    if composerKind == "idol" and lyricKind == "idol" and composerId == lyricId then
        return Shared.Fail("同一偶像不能同时占作曲和作词席")
    end

    -- 扣费 & 耗词条
    sim.state.resources.cash = sim.state.resources.cash - tierInfo.fee
    Schema.ConsumeTag(sim.state.tags, "genre", genreId)
    Schema.ConsumeTag(sim.state.tags, "theme", themeId)
    Schema.ConsumeTag(sim.state.tags, "texture", textureId)

    local genreDef = Catalogs.FindTagDef("genre", genreId) or Catalogs.GENRE_TAGS[1]
    local themeDef = Catalogs.FindTagDef("theme", themeId) or themeTag
    local textureDef = Catalogs.FindTagDef("texture", textureId) or textureTag
    local moodDef = Catalogs.FindTagDef("mood", moodId) or moodTag

    local songStyle = genreDef.styleBias
    local producerCraft = Schema.StaffAttrValue(producer, "arrange")
    local melodyScore = composerCraft * JobBonus(composerKind == "staff" and composerObj or nil, "composer") * StyleMul(composerKind == "staff" and composerObj or nil, songStyle)
    local lyricScore = lyricCraft * JobBonus(lyricKind == "staff" and lyricObj or nil, "lyricist") * StyleMul(lyricKind == "staff" and lyricObj or nil, songStyle)
    local arrangeScore = producerCraft * JobBonus(producer, "producer") * StyleMul(producer, songStyle)
    local scored = Catalogs.ScoreSongDims({
        genreId = genreId,
        themeId = themeId,
        moodId = moodId,
        textureId = textureId,
        tier = tier,
        staff = {
            melody = melodyScore,
            lyric = lyricScore,
            arrange = arrangeScore,
            hook = (melodyScore + lyricScore + arrangeScore) / 3,
        },
    })
    local emergence = scored.emergence
    local recipeBonus = emergence and (emergence.bonus or 0) or 0
    local dims = scored.dims
    local melody = dims.melody or 0
    local lyric = dims.lyric or 0
    local arrange = dims.arrange or 0
    local hook = dims.hook or 0
    local mean = (melody + lyric + arrange + hook) / 4
    local spread = math.abs(melody - mean) + math.abs(lyric - mean) + math.abs(arrange - mean) + math.abs(hook - mean)
    local quality = mean - spread * 0.08
    local function MixPerf(vocal, dance, rap)
        return { vocal = vocal, dance = dance, rap = rap }
    end
    local preset = payload.preset or "genre"
    local performance = MixPerf(genreDef.vocal or 45, genreDef.dance or 35, genreDef.rap or 20)
    if preset == "vocal" then
        performance = MixPerf(70, 20, 10)
    elseif preset == "dance" then
        performance = MixPerf(25, 60, 15)
    elseif preset == "rap" then
        performance = MixPerf(20, 25, 55)
    elseif preset == "balanced" then
        performance = MixPerf(40, 35, 25)
    end

    local song = Schema.CreateSong({
        title = payload.title,
        genre = genreDef,
        theme = themeDef,
        texture = textureDef,
        mood = moodDef,
        emergence = emergence,
        tier = tier,
        dims = dims,
        state = "producing",
        credits = {
            producerStaffId = producer.id,
            composerId = composerId,
            composerKind = composerKind,
            lyricistId = lyricId,
            lyricistKind = lyricKind,
        },
    })
    song.quality = quality
    song.grade = Schema.GradeFromQuality(quality)
    song.internalClass = Schema.ClassifySong(dims)
    song.performance = performance
    song.axes = {
        genreId = genreId,
        themeId = themeId,
        textureId = textureId,
        moodId = moodId,
    }
    song.emergenceName = emergence and emergence.name or nil
    song.emergenceBonus = recipeBonus
    song.emergenceDims = emergence and emergence.dims or nil
    song.produceEndsAt = sim.state.now + tierInfo.hours * Time.HOUR
    song.produceStartedAt = sim.state.now
    song.produceTotalSeconds = tierInfo.hours * Time.HOUR
    song.produceAcceleratedSeconds = 0
    song.recordedAt = nil

    producer.busySongId = song.id
    if composerKind == "staff" and composerObj then
        composerObj.busySongId = song.id
    end
    if lyricKind == "staff" and lyricObj and lyricObj.id ~= (composerObj and composerObj.id) then
        lyricObj.busySongId = song.id
    end
    if composerKind == "idol" then
        local idol = sim.state.idols[composerId]
        if idol then idol.busySongId = song.id end
    end
    if lyricKind == "idol" then
        local idol = sim.state.idols[lyricId]
        if idol then idol.busySongId = song.id end
    end

    sim.state.songs[song.id] = song
    if emergence then
        Shared.PushNotice(sim.state, string.format("开始制作《%s》· 涌现「%s」· %s · 预计 %s", song.title, emergence.name, tierInfo.name, Time.FormatHours(tierInfo.hours)))
    else
        Shared.PushNotice(sim.state, string.format("开始制作《%s》· %s · 预计 %s", song.title, tierInfo.name, Time.FormatHours(tierInfo.hours)))
    end
    sim:_SyncLegacyViews()
    return Shared.Ok("制作已开始", song)
end


function ProductionService.AdvanceProducing(sim)
    local state = sim.state
    for _, song in pairs(state.songs) do
        if song.state == "producing" and song.produceEndsAt and state.now >= song.produceEndsAt then
            song.state = "demo_ready"
            song.produceEndsAt = nil
            local function freeStaff(staffId)
                if staffId and state.staff[staffId] and state.staff[staffId].busySongId == song.id then
                    state.staff[staffId].busySongId = nil
                end
            end
            local function freeIdol(idolId, kind)
                if kind == "idol" and idolId and state.idols[idolId] and state.idols[idolId].busySongId == song.id then
                    state.idols[idolId].busySongId = nil
                end
            end
            if song.credits then
                local rewarded = {}
                local function rewardStaff(staffId)
                    if not staffId or rewarded[staffId] then return end
                    local staff = state.staff[staffId]
                    if staff then
                        Schema.ApplyStaffExp(staff, Catalogs.STAFF_SONG_EXP or 80)
                        rewarded[staffId] = true
                    end
                end
                freeStaff(song.credits.producerStaffId)
                freeStaff(song.credits.composerKind == "staff" and song.credits.composerId or nil)
                freeStaff(song.credits.lyricistKind == "staff" and song.credits.lyricistId or nil)
                rewardStaff(song.credits.producerStaffId)
                if song.credits.composerKind == "staff" then rewardStaff(song.credits.composerId) end
                if song.credits.lyricistKind == "staff" then rewardStaff(song.credits.lyricistId) end
                freeIdol(song.credits.composerId, song.credits.composerKind)
                freeIdol(song.credits.lyricistId, song.credits.lyricistKind)
            end
            Shared.PushNotice(state, "成曲揭晓：" .. song.title .. "（" .. song.grade .. "）进入 demo 就绪，请去录音棚录音。")
            -- 公司经验：制作完成一首歌
            local CompanyGrowthService = require("IdolCompany.Domain.CompanyGrowthService")
            CompanyGrowthService.AddExp(sim, Catalogs.COMPANY_EXP_SOURCES.song_produced or 40,
                "制作歌曲《" .. tostring(song.title or "未命名") .. "》")
        end
    end
end

return ProductionService
