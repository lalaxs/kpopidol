-- 拆分自 Data/Schema.lua：状态归一化数据域（经 Schema 聚合导出）
local Schema = {}

local MathUtil = require("IdolCompany.Core.MathUtil")
local Time = require("IdolCompany.Core.Time")
local Catalogs = require("IdolCompany.Data.Catalogs")

function Schema.GetStudioCapacity(state)
    local rooms = state and state.rooms or {}
    local office = rooms.office or {}
    local level = tonumber(office.level) or 1
    local def = Catalogs.RoomLevelDef("office", level)
    local nextLevel = def.level + 1
    local nextFee = nil
    if nextLevel <= Catalogs.MaxRoomLevel("office") then
        nextFee = Catalogs.RoomLevelDef("office", nextLevel).fee
    end
    return {
        level = def.level,
        staffSlots = def.staffSlots,
        produceSlots = def.produceSlots,
        maxLevel = Catalogs.MaxRoomLevel("office"),
        nextFee = nextFee,
    }
end

--- 房间状态归一化：确保五个房间都有 level。
function Schema.NormalizeRooms(state)
    if not state then return end
    state.rooms = state.rooms or {}
    local defaults = {
        { key = "office", defaultLevel = 1 },
        { key = "practice", defaultLevel = 1 },
        { key = "studio", defaultLevel = 1 },
        { key = "lounge", defaultLevel = 1 },
        { key = "classroom", defaultLevel = 1 },
    }
    for _, entry in ipairs(defaults) do
        local room = state.rooms[entry.key]
        if type(room) ~= "table" then
            room = { id = entry.key }
            state.rooms[entry.key] = room
        end
        local level = tonumber(room.level)
        if not level then
            level = entry.defaultLevel
        end
        room.level = MathUtil.Clamp(math.floor(level), 1, Catalogs.MaxRoomLevel(entry.key))
        if type(room.decor) ~= "table" then
            room.decor = {}
        end
    end
    local practice = state.rooms.practice
    if type(practice.rooms) ~= "table" or #practice.rooms == 0 then
        practice.rooms = { { id = "practice_1", capacity = 6, teacherId = nil, decor = {} } }
    end
    local lounge = state.rooms.lounge
    if type(lounge.rooms) ~= "table" or #lounge.rooms == 0 then
        lounge.rooms = { { id = "lounge_1", capacity = 6, decor = lounge.decor or {} } }
        lounge.decor = {}
    end
    for _, room in ipairs(practice.rooms) do
        room.decor = type(room.decor) == "table" and room.decor or {}
    end
    for _, room in ipairs(lounge.rooms) do
        room.decor = type(room.decor) == "table" and room.decor or {}
    end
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
    -- 资质品质兜底：旧档/缺失时按 B 级回填，且 cap 不低于当前属性值（避免出现"超上限"）
    for _, idol in pairs(state.idols or {}) do
        if type(idol) == "table" then
            local q = idol.quality
            local level = q and q.level and Catalogs.QUALITIES[q.level] and q.level or "B"
            local caps = q and type(q.caps) == "table" and q.caps or Catalogs.RollCaps(level)
            for statId, value in pairs(idol.stats or {}) do
                caps[statId] = math.max(tonumber(caps[statId]) or 99, tonumber(value) or 1)
            end
            idol.quality = { level = level, caps = caps }
        end
    end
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
        group.trophyCounts = type(group.trophyCounts) == "table" and group.trophyCounts or {}
        -- 奖项殿堂：按节目聚合的生涯荣誉（旧档缺省时置空，全部从零累计）
        if type(group.trophyCounts.programs) ~= "table" then
            group.trophyCounts.programs = {}
        end
        for _, idolId in ipairs(group.memberIds) do
            local idol = state.idols and state.idols[idolId]
            if type(idol) == "table" then
                idol.groupId = group.id
            end
        end
    end
    -- 读档兜底：旧档可能遗留默认重名的无人空壳团（调试种子时期产物），按成员数/团粉保留最强一团，
    -- 其余无成员且无进行中发行的空壳清掉，避免选团页画出两张一样的卡。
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
    Schema.NormalizeAlbums(state)
    Schema.NormalizeSchedules(state)
    return state
end

--- 专辑归一化：旧档组装中的专辑缺少组盘进度三件套时补全。
--- assembleStartedAt / assembleTotalSeconds / assembleAcceleratedSeconds 缺失会导致
--- TaskProgress 用 nil startedAt(→0) 计算进度，把进度条错误顶满。
function Schema.NormalizeAlbums(state)
    if type(state) ~= "table" then return state end
    for _, album in pairs(state.albums or {}) do
        if album.state == "assembling" then
            local endsAt = tonumber(album.assembleEndsAt)
            if endsAt then
                local totalSeconds = tonumber(album.assembleTotalSeconds)
                if not totalSeconds or totalSeconds <= 0 then
                    totalSeconds = (tonumber(album.makeHours) or 0) * Time.HOUR
                end
                if totalSeconds <= 0 then
                    -- 完全未知时长：按 endsAt 与 startedAt/now 的差值反推
                    local ref = tonumber(album.assembleStartedAt) or tonumber(state.now) or 0
                    totalSeconds = math.max(1, endsAt - ref)
                end
                album.assembleTotalSeconds = totalSeconds
                album.assembleStartedAt = tonumber(album.assembleStartedAt) or (endsAt - totalSeconds)
                album.assembleAcceleratedSeconds = math.max(0, math.floor(tonumber(album.assembleAcceleratedSeconds) or 0))
            end
        end
    end
    return state
end

--- 活动页节目表归一化：确保容器存在 + 补齐旧档缺失字段（programId / category / weekdays）。
--- 场次滚动重建（未来 N 天铺场、过期收尾）属于写行为，归 ShowService.BuildActivitySchedule，
--- 只在读档归一化 / 推进 / 报名时执行；这里只做无副作用的字段归一，
--- 保证读接口 ShowService.GetActivitySchedule 可以纯读。
function Schema.NormalizeActivityShows(state)
    if type(state) ~= "table" then return state end
    state.activityShows = type(state.activityShows) == "table" and state.activityShows or {}
    for _, show in ipairs(state.activityShows) do
        if type(show) == "table" then
            if not show.programId and show.defId then show.programId = show.defId end
            local def = show.programId and Catalogs.Program(show.programId) or nil
            if not show.category and def then show.category = def.category end
            if type(show.weekdays) ~= "table" then
                show.weekdays = def and (def.weekdays or (def.weekday and { def.weekday } or {})) or {}
            end
        end
    end
    return state
end

--- schedules 是数组（ipairs 遍历），加载时必须保持数组。
--- 兼容旧档：若某版本把 schedules 误存成 keyed map（key = schedule.id），这里转回数组。
function Schema.NormalizeSchedules(state)
    if type(state) ~= "table" then return state end
    local raw = state.schedules
    if type(raw) ~= "table" then
        state.schedules = {}
        return state
    end
    if raw[1] ~= nil then
        -- 已是数组：保持
        state.schedules = raw
        return state
    end
    -- 旧档误存为 keyed map：按开始时间排序转回数组
    local out = {}
    for _, schedule in pairs(raw) do
        if type(schedule) == "table" then
            table.insert(out, schedule)
        end
    end
    table.sort(out, function(a, b)
        return tonumber(a.startedAt or 0) < tonumber(b.startedAt or 0)
    end)
    state.schedules = out
    return state
end

-- 仅最近 N 条微博保留评论区（存档瘦身，更旧的清空，可按需确定性重建）
-- 打开任意帖子时 EnsurePostComments 会按帖子 id 用确定性随机源补齐，
-- 因此持久化窗口只需覆盖微博列表页常规展示范围即可。
local POST_COMMENTS_PERSIST = 30

--- 存档瘦身：仅最近 POST_COMMENTS_PERSIST 条微博保留评论区，更旧的清空。
-- 评论可由 EnsurePostComments 确定性重建，无需全量持久化。
-- 在保存前（ExportSaveData 深拷贝上）与读档时（NormalizeWeibo）调用。
---@param wb table? 微博状态（含 posts 数组，新的在前）
function Schema.TrimWeiboCommentsForSave(wb)
    local posts = wb and wb.posts
    if type(posts) ~= "table" then return end
    for index = POST_COMMENTS_PERSIST + 1, #posts do
        if type(posts[index]) == "table" then
            posts[index].comments = {}
        end
    end
end

--- 微博社区结构归一：兼容旧档（无 weibo 字段时补默认结构）
function Schema.NormalizeWeibo(state)
    if type(state) ~= "table" then return state end
    state.weibo = state.weibo or {}
    local wb = state.weibo
    wb.hot = wb.hot or {}
    wb.posts = wb.posts or {}
    wb._seq = tonumber(wb._seq) or 0
    wb._trendAcc = tonumber(wb._trendAcc) or 0
    wb._postAcc = tonumber(wb._postAcc) or 0
    wb.trendSettlementAt = tonumber(wb.trendSettlementAt) or tonumber(state.now) or 0
    -- 旧版本遗留字段：环境热搜已废弃，清除避免残留
    wb._hotSeq = nil
    wb._ambientAcc = nil
    wb._ambientIdx = nil
    for i = #wb.hot, 1, -1 do
        if wb.hot[i] and wb.hot[i].source == "ambient" then
            table.remove(wb.hot, i)
        end
    end
    -- 旧版本热度单位是「百」级（300~880），新版本为「万」级（30~170）：
    -- 加载旧档时按阈值缩放对齐，避免显示 400 万级别的夸张数值
    for _, item in ipairs(wb.hot) do
        if item and (tonumber(item.heat) or 0) > 200 then
            item.heat = math.max(1, math.floor((tonumber(item.heat) or 0) / 10))
        end
    end
    for _, post in ipairs(wb.posts or {}) do
        post.comments = post.comments or {}
        post.likes = tonumber(post.likes) or 0
        post.reposts = tonumber(post.reposts) or 0
    end
    -- 读档兜底：仅保留最近窗口的评论区，旧帖评论按需确定性重建（存档瘦身）
    Schema.TrimWeiboCommentsForSave(wb)
    return state
end


return Schema
