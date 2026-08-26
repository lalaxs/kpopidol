--[[
  Domain shared helpers for IDOL LAB services.
]]

local MathUtil = require("IdolCompany.Core.MathUtil")
local Catalogs = require("IdolCompany.Data.Catalogs")

local Shared = {}

function Shared.Ok(message, result)
    return true, message or "ok", result
end

function Shared.Fail(message)
    return false, message or "失败"
end

--- 记录经营操作日志（仅归档历史，不再驱动任何 UI 显示；提示请走 FloatingNotice 飘字）。
function Shared.PushNotice(state, text)
    state.notices = state.notices or {}
    table.insert(state.notices, 1, {
        at = state.now,
        text = text,
    })
    while #state.notices > 30 do
        table.remove(state.notices)
    end
end

function Shared.SortedList(map, sortKey)
    local list = MathUtil.ListFromMap(map)
    table.sort(list, function(a, b)
        local ka = sortKey and a[sortKey] or a.id
        local kb = sortKey and b[sortKey] or b.id
        return tostring(ka) < tostring(kb)
    end)
    return list
end

function Shared.GetIdolList(state)
    -- 退圈成员（retired）不再出现在任何可控制列表
    local list = {}
    for _, idol in pairs(state.idols or {}) do
        if not (idol.status == "retired") then
            table.insert(list, idol)
        end
    end
    return Shared.SortedList(list, "name")
end

function Shared.GetGroupList(state)
    local seen, list = {}, {}
    for _, group in pairs(state.groups or {}) do
        if type(group) == "table" and group.id and not seen[group.id] then
            seen[group.id] = true
            table.insert(list, group)
        end
    end
    table.sort(list, function(a, b)
        return tostring(a.name or a.id) < tostring(b.name or b.id)
    end)
    return list
end

function Shared.GetSongList(state, filterState)
    local list = {}
    for _, song in pairs(state.songs) do
        if not filterState or song.state == filterState then
            table.insert(list, song)
        end
    end
    table.sort(list, function(a, b) return a.title < b.title end)
    return list
end

function Shared.GetAlbumList(state, filterState)
    local list = {}
    for _, album in pairs(state.albums or {}) do
        if not filterState or album.state == filterState then
            table.insert(list, album)
        end
    end
    table.sort(list, function(a, b)
        local ta = tonumber(a.createdAt) or 0
        local tb = tonumber(b.createdAt) or 0
        if ta == tb then return tostring(a.id) < tostring(b.id) end
        return ta > tb
    end)
    return list
end

function Shared.GetReleaseList(state)
    return Shared.SortedList(state.releases, "id")
end

function Shared.FindGenre(id)
    for _, tag in ipairs(Catalogs.GENRE_TAGS) do
        if tag.id == id then return tag end
    end
    return Catalogs.GENRE_TAGS[1]
end

function Shared.PartsSum(parts)
    local sum = 0
    for _, percent in pairs(parts or {}) do
        sum = sum + (tonumber(percent) or 0)
    end
    return sum
end

function Shared.EqualParts(memberIds)
    local parts = {}
    local n = #memberIds
    if n == 0 then return parts end
    local base = math.floor(100 / n)
    local remain = 100 - base * n
    for index, idolId in ipairs(memberIds) do
        parts[idolId] = base + (index <= remain and 1 or 0)
    end
    return parts
end

function Shared.PrepAverage(release)
    if not release or not release.prep then return 0 end
    return ((release.prep.vocal or 0) + (release.prep.dance or 0)) / 2
end

--- 单偶像粉丝构成补齐：casual/loyal 缺失时按现有个人粉按初始比例拆分，并同步个人粉总数。
function Shared.SyncIdolFanSplit(idol)
    if not idol then return end
    idol.casualFans = math.max(0, tonumber(idol.casualFans) or 0)
    idol.loyalFans = math.max(0, tonumber(idol.loyalFans) or 0)
    idol.haters = math.max(0, tonumber(idol.haters) or 0)
    if idol.casualFans == 0 and idol.loyalFans == 0 and (idol.personalFans or 0) > 0 then
        -- 旧档/手动改过总数：只有个人粉，按初始比例拆分
        local split = Catalogs.FAN_SPLIT.initial
        local loyal = MathUtil.Round((idol.personalFans or 0) * split.loyal)
        idol.loyalFans = loyal
        idol.casualFans = (idol.personalFans or 0) - loyal
    end
    idol.personalFans = (idol.casualFans or 0) + (idol.loyalFans or 0)
end

--- 公司粉丝 = 所有签约偶像个人粉之和（公司不带独立粉丝池）。
--- resources.fans 是派生缓存值，个人粉变化后需调用本函数同步。
function Shared.SyncCompanyFans(sim)
    local state = sim and sim.state
    if not state then return 0 end
    state.resources = state.resources or {}
    local total = 0
    for _, idol in pairs(state.idols or {}) do
        Shared.SyncIdolFanSplit(idol)
        total = total + idol.personalFans
    end
    state.resources.fans = total
    return total
end

--- 公司粉丝门槛统一判定。领域服务调用时先同步派生缓存，UI 只读取当前快照。
function Shared.CompanyFanRequirement(sim, def, sync)
    local required = math.max(0, math.floor(tonumber(def and def.minCompanyFans) or 0))
    local current = 0
    if sim and sim.state then
        if sync then
            current = Shared.SyncCompanyFans(sim)
        else
            current = math.max(0, math.floor(tonumber(sim.state.resources and sim.state.resources.fans) or 0))
        end
    end
    return {
        current = current,
        required = required,
        met = current >= required,
    }
end

function Shared.CheckCompanyFanRequirement(sim, def)
    local requirement = Shared.CompanyFanRequirement(sim, def, true)
    if requirement.met then
        return true, requirement
    end
    return false, requirement, string.format("公司粉丝不足：当前 %d / 目标 %d",
        requirement.current, requirement.required)
end

--- 粉丝规模刻度：比例加粉绝对值 = 系数 × FanScale(基数粉丝)。
--- 对数缩放 —— 体量越大单次吸粉越多，但增长率递减，配合每日衰减形成自然平衡点，不会指数膨胀。
--- 基数传公司粉丝（组合收益）或个人粉（个人收益）。
function Shared.FanScale(baseFans)
    local base = (Catalogs.FAN_GROWTH and Catalogs.FAN_GROWTH.scaleBase) or 500000
    local f = math.max(0, tonumber(baseFans) or 0)
    return math.log(1 + f / base) * base
end

--- 给偶像加粉并按来源拆分路人/死忠，同步个人粉总数。
---@param splitKey string FAN_SPLIT 键（stage/sales/activity/trend/initial）
function Shared.AddIdolFans(idol, amount, splitKey)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    if not idol or amount <= 0 then return 0 end
    Shared.SyncIdolFanSplit(idol)
    local split = Catalogs.FAN_SPLIT[splitKey or "stage"] or Catalogs.FAN_SPLIT.stage
    local loyal = MathUtil.Round(amount * split.loyal)
    local casual = amount - loyal
    idol.casualFans = (idol.casualFans or 0) + casual
    idol.loyalFans = (idol.loyalFans or 0) + loyal
    idol.personalFans = (idol.casualFans or 0) + (idol.loyalFans or 0)
    return amount
end

--- 累积当日涨粉（打歌/销量/活动/热搜等入口调用），日切时归档进 dailyReports。
--- 供办公室「公司概况」昨日经营报告展示。source 建议用 FAN_SPLIT 同款键。
--- 保留浮点累计：单 tick 的涨粉可能 <1，先累计再在展示时取整，避免小量来源被截断丢失。
function Shared.TrackDayFanGain(state, amount, source)
    if not state or type(state) ~= "table" then return end
    amount = math.max(0, tonumber(amount) or 0)
    if amount <= 0 then return end
    state.dayStats = state.dayStats or { fanGain = 0, fanGainBySource = {} }
    state.dayStats.fanGain = (state.dayStats.fanGain or 0) + amount
    state.dayStats.fanGainBySource = state.dayStats.fanGainBySource or {}
    state.dayStats.fanGainBySource[source or "other"] = (state.dayStats.fanGainBySource[source or "other"] or 0) + amount
end

--- 扣减偶像粉丝（先扣路人，路人更容易流失），同步个人粉总数。
function Shared.RemoveIdolFans(idol, amount)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    if not idol or amount <= 0 then return end
    Shared.SyncIdolFanSplit(idol)
    local casual = math.max(0, tonumber(idol.casualFans) or 0)
    local loyal = math.max(0, tonumber(idol.loyalFans) or 0)
    local take = math.min(casual, amount)
    casual = casual - take
    amount = amount - take
    loyal = math.max(0, loyal - amount)
    idol.casualFans = casual
    idol.loyalFans = loyal
    idol.personalFans = casual + loyal
end

--- 组合路人粉合计（音源/趋势加成来源）
function Shared.GroupCasual(state, group)
    local total = 0
    for _, idolId in ipairs(group and group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then total = total + math.max(0, tonumber(idol.casualFans) or 0) end
    end
    return total
end

--- 组合死忠粉合计（销量加成来源）
function Shared.GroupLoyal(state, group)
    local total = 0
    for _, idolId in ipairs(group and group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then total = total + math.max(0, tonumber(idol.loyalFans) or 0) end
    end
    return total
end

--- 组合黑粉合计（压制粉丝增长与销量）
function Shared.GroupHaters(state, group)
    local total = 0
    for _, idolId in ipairs(group and group.memberIds or {}) do
        local idol = state.idols[idolId]
        if idol then total = total + math.max(0, tonumber(idol.haters) or 0) end
    end
    return total
end

--- 黑粉对粉丝增长的压制系数：黑粉 200 → ×0.5
function Shared.HaterGrowthFactor(haters)
    return 1 / (1 + math.max(0, tonumber(haters) or 0) / Catalogs.HATER.growthFactorAt)
end

--- 黑粉对销量的压制系数：最多 -20%
function Shared.HaterSalesFactor(haters)
    local cfg = Catalogs.HATER
    return 1 - math.min(cfg.salesPenaltyMax, math.max(0, tonumber(haters) or 0) / cfg.salesPenaltyAt)
end

--- 组合粉 = 成员个人粉之和 + 专属团粉盘（个人粉通常也关注团队，团粉必然大于任何单人）。
--- group.groupFans 是派生缓存值；专属团粉盘 / 个人粉变化后需调用本函数同步。
--- 旧档兼容：无专属团粉字段时，用「原团粉 - 成员个人粉之和」反推（下限 0）。
function Shared.SyncGroupFans(sim)
    local state = sim and sim.state
    if not state then return end
    for _, group in pairs(state.groups or {}) do
        local memberFans = 0
        for _, idolId in ipairs(group.memberIds or {}) do
            local idol = state.idols[idolId]
            if idol then memberFans = memberFans + math.max(0, tonumber(idol.personalFans) or 0) end
        end
        local stored = tonumber(group.groupFans) or 0
        if group.dedicatedFans == nil then
            group.dedicatedFans = math.max(0, stored - memberFans)
        end
        group.groupFans = memberFans + math.max(0, tonumber(group.dedicatedFans) or 0)
    end
end

local function SongIdsOfRelease(release)
    local ids = {}
    if release and release.titleSongId then
        table.insert(ids, release.titleSongId)
    end
    for _, songId in ipairs((release and release.bsideSongIds) or {}) do
        table.insert(ids, songId)
    end
    return ids
end

-- 已录音 = 存在 recordedAt；library_idle 是已录音空闲状态的唯一载体，兼容旧档缺失 recordedAt
local function SongRecorded(song)
    if not song then return false end
    if song.recordedAt then return true end
    return song.state == "library_idle"
end

local function SongHasMv(song)
    return song ~= nil and (song.hasMv == true or song.mvState == "ready")
end

function Shared.ReleaseChecklist(state, release)
    state = state or {}
    local vocal = release and tonumber(release.prep and release.prep.vocal) or 0
    local dance = release and tonumber(release.prep and release.prep.dance) or 0
    local required = {
        {
            id = "album",
            label = "选定专辑",
            ready = release ~= nil and (release.albumId ~= nil or release.titleSongId ~= nil),
        },
        {
            id = "title_mv",
            label = "主打已拍 MV",
            ready = false,
        },
        {
            id = "recorded",
            label = "曲目已录音",
            ready = false,
        },
    }
    local quality = {
        {
            id = "vocal",
            label = "演唱训练",
            value = vocal,
        },
        {
            id = "dance",
            label = "舞蹈筹备",
            value = dance,
        },
    }
    if not release then
        return {
            ready = false,
            items = required,
            required = required,
            quality = quality,
            missing = { "发行计划不存在" },
            vocal = 0,
            dance = 0,
        }
    end

    local titleSong = release.titleSongId and state.songs and state.songs[release.titleSongId] or nil
    required[2].ready = SongHasMv(titleSong)

    local allRecorded = true
    local songIds = SongIdsOfRelease(release)
    if #songIds == 0 then
        allRecorded = false
    end
    for _, songId in ipairs(songIds) do
        local song = state.songs and state.songs[songId]
        if not SongRecorded(song) then
            allRecorded = false
            break
        end
    end
    required[3].ready = allRecorded

    local missing = {}
    local readyCount = 0
    for _, item in ipairs(required) do
        if item.ready then
            readyCount = readyCount + 1
        else
            table.insert(missing, item.label)
        end
    end
    return {
        ready = #missing == 0,
        readyCount = readyCount,
        total = #required,
        items = required,
        required = required,
        quality = quality,
        missing = missing,
        titleHasMv = required[2].ready,
        allRecorded = allRecorded,
        vocal = vocal,
        dance = dance,
        vocalReady = vocal >= 100,
        danceReady = dance >= 100,
    }
end

function Shared.ReleaseReady(state, release)
    local checklist = Shared.ReleaseChecklist(state, release)
    return checklist.ready, checklist
end

function Shared.StyleFit(groupStyle, songStyleBias)
    if not groupStyle or not songStyleBias then return 0.7 end
    if groupStyle == songStyleBias then return 1.0 end
    return 0.75
end

function Shared.LooksEfficiency(looks)
    return 0.75 + (tonumber(looks) or 50) / 200
end

--- 天赋效果加法求和：把该成员所有天赋里 key 对应的效果值累加。
--- 倍率类效果用 TraitMul（1 + sum）取乘区；点数类效果（如 trendScore）直接取 sum。
function Shared.TraitSum(traits, key)
    local sum = 0
    for _, traitId in ipairs(traits or {}) do
        local def = Catalogs.TRAITS[traitId]
        if def and def.effects then
            sum = sum + (tonumber(def.effects[key]) or 0)
        end
    end
    return sum
end

--- 性格效果求和：性格与特质共用 effects 键（trendScore/snsMul/badTrendProb），
--- 用 TraitSum 取特质部分、本函数取性格部分，组合时相加（倍率再进 TraitMul）。
function Shared.PersonalitySum(personalityId, key)
    local def = Catalogs.Personality(personalityId)
    if def and def.effects then
        return tonumber(def.effects[key]) or 0
    end
    return 0
end

--- 天赋倍率：final = 1 + Σ effects[key]（加法乘区，防多标签相乘爆炸）
function Shared.TraitMul(traits, key)
    return 1 + Shared.TraitSum(traits, key)
end

--- 吸粉倍率：读天赋 effects 的 fanMul（路人缘 +8% / 死忠磁铁 +5% / 万人迷 +12% 等）
function Shared.TraitFanMul(traits)
    return Shared.TraitMul(traits, "fanMul")
end

function Shared.HasTrait(traits, id)
    for _, traitId in ipairs(traits or {}) do
        if traitId == id then return true end
    end
    return false
end

return Shared
