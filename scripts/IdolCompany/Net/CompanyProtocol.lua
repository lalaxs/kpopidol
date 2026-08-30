local CompanyProtocol = {}

CompanyProtocol.VERSION = 2
CompanyProtocol.SEASON_ID = "preseason_2"
-- 竞争池数量：全服共用一个池，保证玩家量小的测试期能互相看到对手；
-- 池号变更后旧档由服务器在加载时自动迁移到当前分配规则。
CompanyProtocol.COMPETITION_POOL_COUNT = 1
CompanyProtocol.EVENTS = {
    CLIENT_READY = "IdolCompanyClientReady",
    COMMAND_REQUEST = "IdolCompanyCommandRequest",
    COMMAND_RESPONSE = "IdolCompanyCommandResponse",
    COMMAND_RESULT_QUERY = "IdolCompanyCommandResultQuery",
    STATE_SNAPSHOT = "IdolCompanyStateSnapshot",
    -- 快照超过 WebSocket 单消息上限（65535 字节）时走分片通道：ChunkIndex/ChunkTotal/ChunkData
    STATE_SNAPSHOT_CHUNK = "IdolCompanyStateSnapshotChunk",
    SESSION_REPLACED = "IdolCompanySessionReplaced",
    SESSION_REPLACED_ACK = "IdolCompanySessionReplacedAck",
    -- 客户端 → 服务器：手动存档请求（立即持久化当前经营进度）
    SAVE_REQUEST = "IdolCompanySaveRequest",
    -- 服务器 → 客户端：云存档保存状态通知（手动存档回执 / autosave 兜底失败）
    SAVE_STATUS = "IdolCompanySaveStatus",
    -- 心跳保活：客户端每 30 秒发 PING、服务器立即回 PONG，
    -- 保证挂机（无任何操作/无状态推进）时连接上仍有双向流量，
    -- 避免 WebSocket 空闲连接被网关超时切断（挂机约 3 分钟必断线的根因）。
    HEARTBEAT_PING = "IdolCompanyHeartbeatPing",
    HEARTBEAT_PONG = "IdolCompanyHeartbeatPong",
}

CompanyProtocol.SERVER_EVENTS = {
    CompanyProtocol.EVENTS.CLIENT_READY,
    CompanyProtocol.EVENTS.COMMAND_REQUEST,
    CompanyProtocol.EVENTS.COMMAND_RESULT_QUERY,
    CompanyProtocol.EVENTS.SESSION_REPLACED_ACK,
    CompanyProtocol.EVENTS.SAVE_REQUEST,
    CompanyProtocol.EVENTS.HEARTBEAT_PING,
}

CompanyProtocol.CLIENT_EVENTS = {
    CompanyProtocol.EVENTS.COMMAND_RESPONSE,
    CompanyProtocol.EVENTS.STATE_SNAPSHOT,
    CompanyProtocol.EVENTS.STATE_SNAPSHOT_CHUNK,
    CompanyProtocol.EVENTS.SESSION_REPLACED,
    CompanyProtocol.EVENTS.SAVE_STATUS,
    CompanyProtocol.EVENTS.HEARTBEAT_PONG,
}

local MAX_ID_LENGTH = 80
local MAX_ARRAY_ITEMS = 8
local MAX_GROUP_MEMBERS = 5
local MAX_NAME_LENGTH = 40

CompanyProtocol.LIMITS = {
    maxRequestBytes = 16 * 1024,
    maxProfileBytes = 8 * 1024,
    maxRequestIdLength = 64,
}

local function BoundedString(value, maximum)
    if type(value) ~= "string" then return nil end
    local length = utf8.len(value)
    if not length or length > maximum then return nil end
    return value
end

local function IsSafeRequestId(requestId)
    local text = BoundedString(requestId, CompanyProtocol.LIMITS.maxRequestIdLength)
    return text ~= nil and text ~= "" and text:match("^[%w%-%._:]+$") ~= nil
end

local function TrimmedString(value, maximum)
    local text = BoundedString(value, maximum)
    if not text then return nil end
    return text:gsub("^%s+", ""):gsub("%s+$", "")
end

local function Id(value, label, required)
    if value == nil and not required then return true, nil end
    if type(value) == "number" then value = tostring(value) end
    if type(value) == "table" then
        value = value.id or value.staffId or value.idolId
        if type(value) == "number" then value = tostring(value) end
    end
    local text = BoundedString(value, MAX_ID_LENGTH)
    if not text or text == "" then return false, "缺少" .. (label or "ID") end
    return true, text
end

local function Number(value, label, minimum, maximum, required)
    if value == nil and not required then return true, nil end
    local number = tonumber(value)
    if not number or number < minimum or number > maximum then
        return false, (label or "数值") .. "无效"
    end
    return true, number
end

-- 练习/休息时长档位（小时）：10分/30分/1小时/2小时/4小时
local SUPPORTED_TRAIN_HOURS = { 1/6, 1/2, 1, 2, 4 }
local function IsSupportedHours(hours)
    local target = tonumber(hours)
    if not target then return false end
    for _, h in ipairs(SUPPORTED_TRAIN_HOURS) do
        if math.abs(h - target) < 1e-6 then return true end
    end
    return false
end

local function StringArray(value, label, minimum, maximum)
    if type(value) ~= "table" then return false, (label or "列表") .. "无效" end
    if #value < minimum or #value > maximum then return false, (label or "列表") .. "数量无效" end
    local out, seen = {}, {}
    for _, item in ipairs(value) do
        local ok, id = Id(item, label, true)
        if not ok then return false, id end
        if seen[id] then return false, (label or "列表") .. "不能重复" end
        seen[id] = true
        table.insert(out, id)
    end
    return true, out
end

local function Roles(value)
    if value == nil then return true, {} end
    if type(value) ~= "table" then return false, "担当配置无效" end
    local out, count = {}, 0
    for idolId, roleList in pairs(value) do
        count = count + 1
        if count > MAX_GROUP_MEMBERS then return false, "担当成员数量无效" end
        local ok, normalizedId = Id(idolId, "成员", true)
        if not ok then return false, normalizedId end
        if type(roleList) == "table" then
            roleList = roleList[1] or roleList.id or roleList.role
        end
        if type(roleList) ~= "string" then
            return false, "担当名称无效"
        end
        local name = BoundedString(roleList, 32)
        if not name or name == "" then return false, "担当名称无效" end
        out[normalizedId] = name
        out[tostring(normalizedId)] = name
    end
    return true, out
end

local function NormalizeEmpty(params)
    if params == nil or type(params) ~= "table" then return false, "参数格式错误" end
    return true, {}
end

-- 福利领取：scope = daily（每日档位，key 为档位数字）/ permanent（永久节点，key 为节点数字）/ daily_bonus（每日奖励，key 为 star|ticket）
local function NormalizeWelfareClaim(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local scope = BoundedString(params.scope, 16)
    if scope == "daily" or scope == "permanent" then
        local ok, value = Number(params.key, "福利档位", 1, 200, true)
        if not ok then return false, value end
        return true, { scope = scope, key = math.floor(value) }
    end
    if scope == "daily_bonus" then
        local kind = BoundedString(params.key, 16)
        if kind ~= "star" and kind ~= "ticket" then return false, "福利参数无效" end
        return true, { scope = scope, key = kind }
    end
    return false, "福利参数无效"
end

-- 奖励邮件领取：mailId 为信箱邮件 id（安全字符串，长度受限）
local function NormalizeRewardMailId(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local mailId = BoundedString(params.mailId, 48)
    if not mailId or mailId == "" then return false, "奖励参数无效" end
    return true, { mailId = mailId }
end

-- 资金兑换星光：count 一次兑换份数（1~20，服务端再校验每日剩余额度）
local function NormalizeExchangeStarlight(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local count = 1
    if params.count ~= nil then
        local ok, value = Number(params.count, "数量", 1, 20, true)
        if not ok then return false, value end
        count = math.floor(value)
    end
    return true, { count = count }
end

-- 热搜运营（加热/压热搜）：entryId 为榜单条目 id，具体花费/冷却由服务端按当前热度计算
local function NormalizeTrendOp(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local ok, entryId = Id(params.entryId, "热搜", true)
    if not ok then return false, entryId end
    return true, { entryId = entryId }
end

local function NormalizeBootstrap(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    return true, {}
end

local function NormalizeDebugGroup(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local out = {}
    if params.name ~= nil then
        local name = TrimmedString(params.name, 24)
        if not name or name == "" then return false, "团名无效" end
        out.name = name
    end
    if params.count ~= nil then
        local ok, count = Number(params.count, "成员数量", 1, MAX_GROUP_MEMBERS, true)
        if not ok then return false, count end
        out.count = math.floor(count)
    end
    if params.groupStyle ~= nil then
        local style = BoundedString(params.groupStyle, 16)
        if not style or style == "" then return false, "组合风格无效" end
        out.groupStyle = style
    end
    if params.force ~= nil then out.force = params.force == true end
    return true, out
end

local function NormalizeIdPayload(field, label)
    return function(params)
        if type(params) ~= "table" then return false, "参数格式错误" end
        local ok, value = Id(params[field], label, true)
        if not ok then return false, value end
        return true, { [field] = value }
    end
end

-- 活动页节目报名：activityShowId + groupId + songId（上场曲目）；回归日程仍使用 releaseId + showId
local function NormalizeShowBooking(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    if params.activityShowId ~= nil then
        local showOk, showId = Id(params.activityShowId, "节目", true)
        if not showOk then return false, showId end
        local groupOk, groupId = Id(params.groupId, "组合", true)
        if not groupOk then return false, groupId end
        local out = { activityShowId = showId, groupId = groupId }
        if params.memberIds ~= nil then
            local idsOk, ids = StringArray(params.memberIds, "成员", 1, MAX_GROUP_MEMBERS)
            if not idsOk then return false, ids end
            out.memberIds = ids
        end
        -- 上场曲目：digital 音源轴与结算的作品上下文依赖此字段（服务端校验归属）
        if params.songId ~= nil then
            local songOk, songValue = Id(params.songId, "曲目", true)
            if not songOk then return false, songValue end
            out.songId = songValue
        end
        return true, out
    end
    local releaseOk, releaseId = Id(params.releaseId, "发行计划", true)
    if not releaseOk then return false, releaseId end
    local showOk, showId = Id(params.showId, "节目", true)
    if not showOk then return false, showId end
    return true, { releaseId = releaseId, showId = showId }
end

local function NormalizeCreateGroup(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local name = TrimmedString(params.name, 24)
    if not name or name == "" then return false, "请填写团名" end
    local ok, memberIds = StringArray(params.memberIds, "成员", 1, MAX_GROUP_MEMBERS)
    if not ok then return false, memberIds end
    local rolesOk, roles = Roles(params.roles)
    if not rolesOk then return false, roles end
    for _, memberId in ipairs(memberIds) do
        local roleId = roles[memberId] or roles[tostring(memberId)]
        if type(roleId) ~= "string" or roleId == "" then
            return false, "每位成员必须选择担当"
        end
        roles[memberId] = roleId
        roles[tostring(memberId)] = roleId
    end
    local style = BoundedString(params.groupStyle or "", 16)
    if not style or style == "" then return false, "请选择组合风格" end
    return true, { name = name, memberIds = memberIds, groupStyle = style, roles = roles }
end

local function NormalizeRenameGroup(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local ok, groupId = Id(params.groupId, "组合", true)
    if not ok then return false, groupId end
    local name = TrimmedString(params.name, 24)
    if not name or name == "" then return false, "请填写团名" end
    return true, { groupId = groupId, name = name }
end

-- 成员改名：{ idolId, name }（名字上限与团名一致，重复/次数不足由领域层权威校验）
local function NormalizeRenameIdol(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local ok, idolId = Id(params.idolId, "成员", true)
    if not ok then return false, idolId end
    local name = TrimmedString(params.name, 24)
    if not name or name == "" then
        -- 超长（或非法 UTF-8）会在此处得到 nil：给出与空名不同的提示，避免误导
        if type(params.name) == "string" and params.name:match("%S") then
            return false, "名字最多 24 个字符"
        end
        return false, "请填写新名字"
    end
    return true, { idolId = idolId, name = name }
end

local function NormalizeSetGroupRoles(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local ok, groupId = Id(params.groupId, "组合", true)
    if not ok then return false, groupId end
    local rolesOk, roles = Roles(params.roles)
    if not rolesOk then return false, roles end
    return true, { groupId = groupId, roles = roles }
end

local function NormalizeMemberChange(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local ok, groupId = Id(params.groupId, "组合", true)
    if not ok then return false, groupId end
    local memberOk, idolId = Id(params.idolId, "成员", true)
    if not memberOk then return false, idolId end
    return true, { groupId = groupId, idolId = idolId }
end

local function NormalizeCard(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local ok, cardIndex = Number(params.cardIndex or params.index, "卡位", 1, 9, true)
    if not ok then return false, cardIndex end
    return true, { cardIndex = math.floor(cardIndex) }
end

local function NormalizeAudition(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local tier = params.tier
    -- 三档试镜：普通 / 高潜 / 星级（与 Catalogs.AUDITION 档位 id 保持一致）
    if tier ~= "normal" and tier ~= "high" and tier ~= "star" then return false, "试镜档位无效" end
    return true, { tier = tier }
end

local function NormalizeReleasePlan(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local groupOk, groupId = Id(params.groupId, "组合", true)
    if not groupOk then return false, groupId end
    local titleOk, titleSongId = Id(params.titleSongId, "主打", true)
    if not titleOk then return false, titleSongId end
    local typeName = BoundedString(params.type or "", 16)
    if typeName ~= "single" and typeName ~= "mini" and typeName ~= "full" then return false, "发行类型无效" end
    local title = TrimmedString(params.title or "", MAX_NAME_LENGTH)
    if params.title ~= nil and (not title or title == "") then return false, "发行名称无效" end
    local daysOk, windowDays = Number(params.windowDays, "回归期", 1, 7, true)
    if not daysOk or (windowDays ~= 1 and windowDays ~= 3 and windowDays ~= 5 and windowDays ~= 7) then
        return false, "回归期天数须为 1/3/5/7"
    end
    local bsideOk, bsideSongIds = StringArray(params.bsideSongIds or {}, "B-side", 0, MAX_ARRAY_ITEMS)
    if not bsideOk then return false, bsideSongIds end
    if #bsideSongIds > 0 then
        for _, songId in ipairs(bsideSongIds) do
            if songId == titleSongId then return false, "主打不能同时作为 B-side" end
        end
    end
    local parts = nil
    if params.parts ~= nil then
        if type(params.parts) ~= "table" or next(params.parts) == nil then return false, "Part 配置无效" end
        parts = {}
        local count, total = 0, 0
        for idolId, percent in pairs(params.parts) do
            count = count + 1
            if count > MAX_GROUP_MEMBERS then return false, "Part 成员数量无效" end
            local idolOk, normalizedId = Id(idolId, "成员", true)
            if not idolOk then return false, normalizedId end
            local percentOk, normalizedPercent = Number(percent, "Part", 0, 100, true)
            if not percentOk then return false, normalizedPercent end
            parts[normalizedId] = normalizedPercent
            total = total + normalizedPercent
        end
        if math.abs(total - 100) > 0.001 then return false, "Part 合计必须为 100%" end
    end
    return true, {
        groupId = groupId, type = typeName, title = title,
        windowDays = windowDays, titleSongId = titleSongId,
        bsideSongIds = bsideSongIds, parts = parts,
    }
end

local function NormalizeCreateAlbum(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local groupOk, groupId = Id(params.groupId, "组合", true)
    if not groupOk then return false, groupId end
    local titleOk, titleSongId = Id(params.titleSongId, "主打", true)
    if not titleOk then return false, titleSongId end
    local typeName = BoundedString(params.type or "", 16)
    if typeName ~= "single" and typeName ~= "mini" and typeName ~= "full" then return false, "专辑类型无效" end
    local tierName = BoundedString(params.tier or "standard", 16)
    if tierName ~= "standard" and tierName ~= "deluxe" and tierName ~= "premium" then return false, "专辑制作档位无效" end
    local title = TrimmedString(params.title or "", MAX_NAME_LENGTH)
    if params.title ~= nil and (not title or title == "") then return false, "专辑名称无效" end
    local bsideOk, bsideSongIds = StringArray(params.bsideSongIds or {}, "B-side", 0, MAX_ARRAY_ITEMS)
    if not bsideOk then return false, bsideSongIds end
    if #bsideSongIds > 0 then
        for _, songId in ipairs(bsideSongIds) do
            if songId == titleSongId then return false, "主打不能同时作为 B-side" end
        end
    end
    return true, {
        groupId = groupId,
        type = typeName,
        tier = tierName,
        title = title,
        titleSongId = titleSongId,
        bsideSongIds = bsideSongIds,
    }
end

local function NormalizeStartAlbumRelease(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local albumOk, albumId = Id(params.albumId, "专辑", true)
    if not albumOk then return false, albumId end
    local out = { albumId = albumId }
    if params.groupId ~= nil then
        local groupOk, groupId = Id(params.groupId, "组合", true)
        if not groupOk then return false, groupId end
        out.groupId = groupId
    end
    if params.windowDays ~= nil then
        local daysOk, windowDays = Number(params.windowDays, "回归期", 1, 7, true)
        if not daysOk or (windowDays ~= 1 and windowDays ~= 3 and windowDays ~= 5 and windowDays ~= 7) then
            return false, "回归期天数须为 1/3/5/7"
        end
        out.windowDays = windowDays
    end
    if params.parts ~= nil then
        if type(params.parts) ~= "table" or next(params.parts) == nil then return false, "Part 配置无效" end
        local parts, count, total = {}, 0, 0
        for idolId, percent in pairs(params.parts) do
            count = count + 1
            if count > MAX_GROUP_MEMBERS then return false, "Part 成员数量无效" end
            local idolOk, normalizedId = Id(idolId, "成员", true)
            if not idolOk then return false, normalizedId end
            local percentOk, normalizedPercent = Number(percent, "Part", 0, 100, true)
            if not percentOk then return false, normalizedPercent end
            parts[normalizedId] = normalizedPercent
            total = total + normalizedPercent
        end
        if math.abs(total - 100) > 0.001 then return false, "Part 合计必须为 100%" end
        out.parts = parts
    end
    return true, out
end

-- 公开：可在公开时指定回归周期（可选，1/3/5/7 天）
local function NormalizePublishRelease(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local releaseOk, releaseId = Id(params.releaseId, "发行计划", true)
    if not releaseOk then return false, releaseId end
    local out = { releaseId = releaseId }
    if params.windowDays ~= nil then
        local daysOk, windowDays = Number(params.windowDays, "回归期", 1, 7, true)
        if not daysOk or (windowDays ~= 1 and windowDays ~= 3 and windowDays ~= 5 and windowDays ~= 7) then
            return false, "回归期天数须为 1/3/5/7"
        end
        out.windowDays = windowDays
    end
    return true, out
end

local function NormalizePlaceMembers(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local roomOk, roomId = Id(params.roomId or "practice_1", "房间", true)
    if not roomOk then return false, roomId end
    local out = { roomId = roomId }
    -- 制作室子区域：录音棚 record / 摄影棚 mv（仅 studio 房间使用，非法值回退 record）
    if roomId == "studio" and params.studioZone ~= nil then
        out.studioZone = params.studioZone == "mv" and "mv" or "record"
    end
    if params.groupId ~= nil then
        local groupOk, groupId = Id(params.groupId, "组合", true)
        if not groupOk then return false, groupId end
        out.groupId = groupId
    elseif params.idolIds ~= nil then
        -- 上限 10 人：房间容量随等级提升（Lv.5 练习间 10 人）
        local idolsOk, idolIds = StringArray(params.idolIds, "成员", 0, 10)
        if not idolsOk then return false, idolIds end
        out.idolIds = idolIds
    else
        out.idolIds = {}
    end
    return true, out
end

local function NormalizePractice(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local target = BoundedString(params.target or "", 16)
    local roomOk, roomId = Id(params.roomId or "practice_1", "房间", true)
    if not roomOk then return false, roomId end
    local hoursOk, hours = Number(params.hours, "时长", 0.05, 8, true)
    if not hoursOk or not IsSupportedHours(hours) then
        return false, "练习时长须为 10分/30分/1小时/2小时/4小时"
    end
    if not target or target == "" then return false, "练习参数不完整" end
    -- 训练强度档位已取消；兼容旧客户端仍发送的 intensity 字段（直接忽略）
    local out = { target = target, roomId = roomId, hours = hours }
    if params.releaseId ~= nil then
        local releaseOk, releaseId = Id(params.releaseId, "专辑筹备", true)
        if not releaseOk then return false, releaseId end
        out.releaseId = releaseId
    end
    return true, out
end

local function NormalizeRest(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local out = {}
    if params.idolIds ~= nil then
        local idolsOk, idolIds = StringArray(params.idolIds, "成员", 1, MAX_GROUP_MEMBERS)
        if not idolsOk then return false, idolIds end
        out.idolIds = idolIds
    elseif params.groupId ~= nil then
        local groupOk, groupId = Id(params.groupId, "组合", true)
        if not groupOk then return false, groupId end
        out.groupId = groupId
    end
    local roomOk, roomId = Id(params.roomId or "lounge", "房间", true)
    if not roomOk then return false, roomId end
    local hoursOk, hours = Number(params.hours, "时长", 0.05, 8, true)
    if not hoursOk or not IsSupportedHours(hours) then
        return false, "休息时长须为 10分/30分/1小时/2小时/4小时"
    end
    out.roomId = roomId
    out.hours = hours
    local method = BoundedString(params.method or "stamina", 16)
    if method ~= "stamina" and method ~= "mood" and method ~= "health" then
        return false, "休息方式无效"
    end
    out.method = method
    return true, out
end

local function NormalizeTeacherAssignment(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local teacherOk, teacherId = Id(params.teacherId, "老师", true)
    if not teacherOk then return false, teacherId end
    local roomOk, practiceRoomId = Id(params.practiceRoomId, "练习室", true)
    if not roomOk then return false, practiceRoomId end
    return true, { teacherId = teacherId, practiceRoomId = practiceRoomId }
end

local function NormalizeStaffAssignment(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local staffOk, staffId = Id(params.staffId, "员工", true)
    if not staffOk then return false, staffId end
    return true, { staffId = staffId }
end

local function NormalizeStaffTrain(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local staffOk, staffId = Id(params.staffId, "员工", true)
    if not staffOk then return false, staffId end
    local kind = BoundedString(params.kind or params.attr or "", 16)
    if kind == "muse" then kind = "melody"
    elseif kind == "craft" then kind = "arrange"
    elseif kind == "mastery" then kind = "lyric" end
    if kind ~= "melody" and kind ~= "lyric" and kind ~= "arrange" and kind ~= "restyle" and kind ~= "exp" then
        return false, "培训项目无效"
    end
    return true, { staffId = staffId, kind = kind, attr = kind }
end

local function NormalizeHireChannel(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local channel = BoundedString(params.channel or "normal", 16)
    if channel == "internal" then channel = "normal"
    elseif channel == "magazine" or channel == "headhunt" then channel = "advanced" end
    if channel ~= "normal" and channel ~= "advanced" then return false, "招聘渠道无效" end
    return true, { channel = channel }
end

local function NormalizeHire(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local channel = BoundedString(params.channel or "normal", 16)
    if channel == "internal" then channel = "normal"
    elseif channel == "magazine" or channel == "headhunt" then channel = "advanced" end
    if channel ~= "normal" and channel ~= "advanced" then return false, "招聘渠道无效" end
    local out = { channel = channel }
    if params.job ~= nil then
        local job = BoundedString(params.job, 16)
        if job ~= "producer" and job ~= "composer" and job ~= "lyricist" then
            return false, "员工职位无效"
        end
        out.job = job
    end
    if params.candidateIndex ~= nil then
        local indexOk, index = Number(params.candidateIndex, "候选人序号", 1, 9, true)
        if not indexOk then return false, index end
        out.candidateIndex = math.floor(index)
    end
    return true, out
end

local function NormalizeHireTeacher(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local subject = BoundedString(params.subject or "", 16)
    if subject ~= "vocal" and subject ~= "dance" and subject ~= "stage" and subject ~= "rap" then return false, "老师科目无效" end
    return true, { subject = subject }
end

local function NormalizeSongProduction(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local tierOk, tier = Number(params.tier, "投入档", 1, 6, true)
    if not tierOk then return false, tier end
    local fields = { "genreId", "themeId", "textureId", "moodId", "producerId" }
    local out = { tier = math.floor(tier) }
    for _, field in ipairs(fields) do
        local ok, value = Id(params[field], field, true)
        if not ok then return false, value end
        out[field] = value
    end
    local composerSource = params.composerId
    if composerSource == nil and type(params.composerRef) == "table" then
        composerSource = params.composerRef.id
    elseif composerSource == nil then
        composerSource = params.composerRef
    end
    local lyricistSource = params.lyricistId
    if lyricistSource == nil and type(params.lyricistRef) == "table" then
        lyricistSource = params.lyricistRef.id
    elseif lyricistSource == nil then
        lyricistSource = params.lyricistRef
    end
    local composerOk, composerId = Id(composerSource, "作曲席", true)
    if not composerOk then return false, composerId end
    local lyricistOk, lyricistId = Id(lyricistSource, "作词席", true)
    if not lyricistOk then return false, lyricistId end
    out.composerId = composerId
    out.lyricistId = lyricistId
    if params.composerKind == "idol" or params.composerKind == "staff" then
        out.composerKind = params.composerKind
        out.composerRef = { type = params.composerKind, id = composerId }
    end
    if params.lyricistKind == "idol" or params.lyricistKind == "staff" then
        out.lyricistKind = params.lyricistKind
        out.lyricistRef = { type = params.lyricistKind, id = lyricistId }
    end
    if params.title ~= nil then
        local title = TrimmedString(params.title, MAX_NAME_LENGTH)
        if not title then return false, "曲名过长" end
        out.title = title
    end
    if params.preset ~= nil then
        local preset = BoundedString(params.preset, 16)
        if preset ~= "genre" and preset ~= "vocal" and preset ~= "dance" and preset ~= "rap" and preset ~= "balanced" then
            return false, "表演倾向无效"
        end
        out.preset = preset
    end
    return true, out
end

local function NormalizeDailyTag(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local ok, staffId = Id(params.staffId, "员工", true)
    if not ok then return false, staffId end
    local out = { staffId = staffId }
    if params.axis ~= nil then
        local axis = BoundedString(params.axis, 16)
        if axis ~= "genre" and axis ~= "theme" and axis ~= "texture" and axis ~= "mood" then return false, "词条类型无效" end
        out.axis = axis
    end
    return true, out
end

local function NormalizeDebugSpeed(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local ok, mul = Number(params.mul, "调试速度", 0.1, 120, true)
    if not ok then return false, mul end
    return true, { mul = mul }
end

local function NormalizeDebugPrep(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local ok, amount = Number(params.amount, "筹备增量", 1, 100, true)
    if not ok then return false, amount end
    return true, { amount = amount }
end

local function NormalizeDebugCash(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local out = {}
    if params.amount ~= nil then
        local ok, amount = Number(params.amount, "资金增量", 1, 1000000000, true)
        if not ok then return false, amount end
        out.amount = math.floor(amount)
    end
    if params.force ~= nil then out.force = params.force == true end
    return true, out
end

local function NormalizeDebugLevel(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local out = {}
    if params.level ~= nil then
        local ok, level = Number(params.level, "公司等级", 1, 30, true)
        if not ok then return false, level end
        out.level = math.floor(level)
    end
    if params.force ~= nil then out.force = params.force == true end
    return true, out
end

local function IsRoomId(roomId)
    return roomId == "office" or roomId == "practice" or roomId == "studio" or roomId == "lounge" or roomId == "classroom"
        or (type(roomId) == "string" and (roomId:find("^practice_") or roomId:find("^lounge_")))
end

local function NormalizePlaceDecor(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local roomId = type(params.roomId) == "string" and params.roomId or nil
    if not roomId or not IsRoomId(roomId) then return false, "房间无效" end
    local zone = type(params.zone) == "string" and params.zone or nil
    if not zone or (zone ~= "wallpaper" and zone ~= "floor" and zone ~= "wall" and zone ~= "floor_item") then return false, "区域无效" end
    local itemOk, itemId = Id(params.itemId, "装饰", true)
    if not itemOk then return false, itemId end
    local out = { roomId = roomId, zone = zone, itemId = itemId }
    -- 自由摆放（wall / floor_item）需要归一化坐标；墙纸/地面整面铺贴无需坐标
    if params.x ~= nil then
        local x = tonumber(params.x)
        if not x or x < 0 or x > 1 then return false, "位置无效" end
        out.x = x
    end
    if params.y ~= nil then
        local y = tonumber(params.y)
        if not y or y < 0 or y > 1 then return false, "位置无效" end
        out.y = y
    end
    return true, out
end

local function NormalizeRemoveDecor(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local roomId = type(params.roomId) == "string" and params.roomId or nil
    if not roomId or not IsRoomId(roomId) then return false, "房间无效" end
    local zone = type(params.zone) == "string" and params.zone or nil
    if not zone or (zone ~= "wallpaper" and zone ~= "floor" and zone ~= "wall" and zone ~= "floor_item") then return false, "区域无效" end
    local itemOk, itemId = Id(params.itemId, "装饰", true)
    if not itemOk then return false, itemId end
    return true, { roomId = roomId, zone = zone, itemId = itemId }
end

-- 加速/广告直通支持的任务类型（与 Domain/SpeedUpService.ResolveTarget 支持范围一致：
-- 含员工培训与房间升级，二者此前漏登记，在线提交会被误拒）
local SPEED_UP_TARGET_TYPES = {
    song_produce = true,
    album_assemble = true,
    practice = true,
    recording = true,
    mv_shooting = true,
    staff_train = true,
    room_upgrade = true,
}

local function NormalizeUseSpeedUpItems(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local targetType = BoundedString(params.targetType or "", 24)
    if not SPEED_UP_TARGET_TYPES[targetType] then return false, "加速目标无效" end
    local targetOk, targetId = Id(params.targetId, "目标", true)
    if not targetOk then return false, targetId end
    if type(params.items) ~= "table" or next(params.items) == nil then return false, "请选择加速券" end
    local items, count = {}, 0
    for itemId, number in pairs(params.items) do
        local itemName = BoundedString(itemId, 24)
        if not itemName or itemName == "" then return false, "加速券无效" end
        local countOk, value = Number(number, "数量", 1, 999, true)
        if not countOk then return false, value end
        if items[itemName] then return false, "加速券不能重复" end
        items[itemName] = math.floor(value)
        count = count + 1
        if count > 8 then return false, "加速券种类过多" end
    end
    return true, { targetType = targetType, targetId = targetId, items = items }
end

local function NormalizeDebugSpeedUpItems(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local countOk, count = Number(params.count or 10, "数量", 1, 999, true)
    if not countOk then return false, count end
    return true, { count = math.floor(count) }
end

local function NormalizeDebugDecorGift(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local countOk, count = Number(params.count or 1, "数量", 1, 99, true)
    if not countOk then return false, count end
    return true, { count = math.floor(count) }
end

-- 广告直通奖励：看广告立即完成挂机任务（目标格式同 UseSpeedUpItems，不带加速券）
local function NormalizeWatchAdCompleteTask(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local targetType = BoundedString(params.targetType or "", 24)
    if not SPEED_UP_TARGET_TYPES[targetType] then return false, "加速目标无效" end
    local targetOk, targetId = Id(params.targetId, "目标", true)
    if not targetOk then return false, targetId end
    return true, { targetType = targetType, targetId = targetId }
end

-- 广告券：消耗 1 张直接跳过广告获得奖励（speed 类目标格式同 WatchAdCompleteTask）
local AD_TICKET_KINDS = {
    speed = true,     -- 立即完成挂机任务
    cash = true,      -- 获得资金
    starlight = true, -- 获得星光
    cosmetic = true,  -- 解锁整容
    rename = true,    -- 获得改名次数
}

local function NormalizeUseAdTicket(params)
    if type(params) ~= "table" then return false, "参数格式错误" end
    local kind = BoundedString(params.kind or "", 16)
    if not AD_TICKET_KINDS[kind] then return false, "广告券奖励类型无效" end
    local out = { kind = kind }
    if kind == "speed" then
        local targetType = BoundedString(params.targetType or "", 24)
        if not SPEED_UP_TARGET_TYPES[targetType] then return false, "加速目标无效" end
        local targetOk, targetId = Id(params.targetId, "目标", true)
        if not targetOk then return false, targetId end
        out.targetType = targetType
        out.targetId = targetId
    end
    return true, out
end

-- 测试期开关：游戏正式运营前放行调试命令的在线提交（客户端与常驻服共用同一份协议表）。
-- 正式运营时改回 false：调试命令恢复仅本地可用，服务器会拒绝在线提交。
local DEBUG_COMMANDS_ONLINE = true

local COMMANDS = {
    -- 调试命令：测试期放行在线提交；正式运营时将 DEBUG_COMMANDS_ONLINE 改回 false，
    -- 调试命令恢复仅本地开发网关可用，正式服务器绝不接受客户端提交。
    BootstrapNewGame = { method = "BootstrapNewGame", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeBootstrap },
    SetDebugSpeed = { method = "SetDebugSpeed", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeDebugSpeed },
    DebugEnsureGroup = { method = "DebugEnsureGroup", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeDebugGroup },
    DebugAddPrep = { method = "DebugAddPrep", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeDebugPrep },
    DebugFinishAlbum = { method = "DebugFinishAlbum", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeEmpty },
    DebugSkipTraining = { method = "DebugSkipTraining", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeEmpty },
    DebugAddCash = { method = "DebugAddCash", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeDebugCash },
    DebugAddDecorGift = { method = "DebugAddDecorGift", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeDebugDecorGift },
    DebugFinishMusicVideo = { method = "DebugFinishMusicVideo", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeEmpty },
    DebugFinishSongProduction = { method = "DebugFinishSongProduction", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeEmpty },
    DebugSetCompanyLevel = { method = "DebugSetCompanyLevel", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeDebugLevel },
    DebugMaxEverything = { method = "DebugMaxEverything", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeEmpty },

    StartAudition = { method = "StartAudition", localAllowed = true, remoteAllowed = true, normalize = NormalizeAudition },
    SignTrainee = { method = "SignTrainee", localAllowed = true, remoteAllowed = true, normalize = NormalizeCard },
    EndAudition = { method = "EndAudition", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },
    ExchangeStarlight = { method = "ExchangeStarlight", localAllowed = true, remoteAllowed = true, normalize = NormalizeExchangeStarlight },
    -- 热搜运营：加热（提升热度）/ 压热搜（压低热度），均需花费资金，服务端校验冷却与余额
    BoostHotTopic = { method = "BoostHotTopic", localAllowed = true, remoteAllowed = true, normalize = NormalizeTrendOp },
    SuppressHotTopic = { method = "SuppressHotTopic", localAllowed = true, remoteAllowed = true, normalize = NormalizeTrendOp },
    UpdateIdolAppearance = { method = "UpdateIdolAppearance", localAllowed = true, remoteAllowed = true, normalize = function(params)
        if type(params) ~= "table" then return false, "参数格式错误" end
        local ok, idolId = Id(params.idolId, "成员", true)
        if not ok then return false, idolId end
        if type(params.appearance) ~= "table" then return false, "外形数据无效" end
        local count = 0
        for key, value in pairs(params.appearance) do
            if type(key) ~= "string" or #key > 32 then return false, "外形数据无效" end
            if type(value) ~= "string" and type(value) ~= "number" and type(value) ~= "table" then
                return false, "外形数据无效"
            end
            count = count + 1
            if count > 32 then return false, "外形数据过多" end
            if type(value) == "table" then
                local colorCount = 0
                for index, component in pairs(value) do
                    if type(index) ~= "number" or index < 1 or index > 4
                        or type(component) ~= "number" then
                        return false, "外形颜色数据无效"
                    end
                    colorCount = colorCount + 1
                end
                if colorCount > 4 then return false, "外形颜色数据无效" end
            end
        end
        -- changedCategories：本次修改过的部位（可选，用于换装收费）
        local changedCategories = nil
        if params.changedCategories ~= nil then
            if type(params.changedCategories) ~= "table" then return false, "更换部位数据无效" end
            changedCategories = {}
            for _, categoryId in ipairs(params.changedCategories) do
                if type(categoryId) ~= "string" or #categoryId > 32 then return false, "更换部位数据无效" end
                table.insert(changedCategories, categoryId)
            end
        end
        return true, { idolId = idolId, appearance = params.appearance, changedCategories = changedCategories }
    end },
    FireTrainee = { method = "FireTrainee", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("idolId", "成员") },

    CreateGroup = { method = "CreateGroup", localAllowed = true, remoteAllowed = true, normalize = NormalizeCreateGroup },
    RenameGroup = { method = "RenameGroup", localAllowed = true, remoteAllowed = true, normalize = NormalizeRenameGroup },
    SetGroupRoles = { method = "SetGroupRoles", localAllowed = true, remoteAllowed = true, normalize = NormalizeSetGroupRoles },
    AddGroupMember = { method = "AddGroupMember", localAllowed = true, remoteAllowed = true, normalize = NormalizeMemberChange },
    RemoveGroupMember = { method = "RemoveGroupMember", localAllowed = true, remoteAllowed = true, normalize = NormalizeMemberChange },
    DisbandGroup = { method = "DisbandGroup", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("groupId", "组合") },

    CreateAlbum = { method = "CreateAlbum", localAllowed = true, remoteAllowed = true, normalize = NormalizeCreateAlbum },
    ScrapAlbum = { method = "ScrapAlbum", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("albumId", "专辑") },
    StartAlbumRelease = { method = "StartAlbumRelease", localAllowed = true, remoteAllowed = true, normalize = NormalizeStartAlbumRelease },
    ResolveReleaseAlbum = { method = "ResolveReleaseAlbum", localAllowed = true, remoteAllowed = true, normalize = function(params)
        if type(params) ~= "table" then return false, "参数格式错误" end
        local release = params.release or params
        if type(release) ~= "table" then
            local ok, releaseId = Id(params.releaseId, "发行计划", true)
            if not ok then return false, releaseId end
            return true, { releaseId = releaseId }
        end
        local ok, releaseId = Id(release.id or params.releaseId, "发行计划", true)
        if not ok then return false, releaseId end
        return true, { releaseId = releaseId }
    end },
    CreateReleasePlan = { method = "CreateReleasePlan", localAllowed = true, remoteAllowed = true, normalize = NormalizeReleasePlan },
    CancelReleasePlan = { method = "CancelReleasePlan", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("releaseId", "发行计划") },
    PublishRelease = { method = "PublishRelease", localAllowed = true, remoteAllowed = true, normalize = NormalizePublishRelease },
    EndPromoWindow = { method = "EndPromoWindow", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("releaseId", "发行计划") },
    CloseRelease = { method = "CloseRelease", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("releaseId", "发行计划") },
    BookActivity = { method = "BookActivity", localAllowed = true, remoteAllowed = true, normalize = function(params)
        if type(params) ~= "table" then return false, "参数格式错误" end
        local groupOk, groupId = Id(params.groupId, "组合", true)
        if not groupOk then return false, groupId end
        local activity = BoundedString(params.activityId or "", 16)
        if not activity or activity == "" then return false, "活动无效" end
        local out = { groupId = groupId, activityId = activity }
        if params.scope == "group" or params.scope == "member" then out.scope = params.scope end
        if params.tierId ~= nil then
            local tier = BoundedString(params.tierId or "", 16)
            if not tier or tier == "" then return false, "档位无效" end
            out.tierId = tier
        end
        if params.idolIds ~= nil then
            local idolsOk, idolIds = StringArray(params.idolIds, "成员", 1, MAX_GROUP_MEMBERS)
            if not idolsOk then return false, idolIds end
            out.idolIds = idolIds
        end
        return true, out
    end },
    -- 回归期舞台节目表：报名 / 取消报名
    BookShow = { method = "BookShow", localAllowed = true, remoteAllowed = true, normalize = NormalizeShowBooking },
    CancelBooking = { method = "CancelBooking", localAllowed = true, remoteAllowed = true, normalize = NormalizeShowBooking },

    PlaceMembersInRoom = { method = "PlaceMembersInRoom", localAllowed = true, remoteAllowed = true, normalize = NormalizePlaceMembers },
    StartPractice = { method = "StartPractice", localAllowed = true, remoteAllowed = true, normalize = NormalizePractice },
    StartRest = { method = "StartRest", localAllowed = true, remoteAllowed = true, normalize = NormalizeRest },
    CancelSchedule = { method = "CancelSchedule", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("scheduleId", "日程") },
    ExpandPracticeRoom = { method = "ExpandPracticeRoom", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },
    ExpandLoungeRoom = { method = "ExpandLoungeRoom", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },
    UpgradeRoom = { method = "UpgradeRoom", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("roomId", "房间") },
    PlaceDecor = { method = "PlaceDecor", localAllowed = true, remoteAllowed = true, normalize = NormalizePlaceDecor },
    RemoveDecor = { method = "RemoveDecor", localAllowed = true, remoteAllowed = true, normalize = NormalizeRemoveDecor },
    ClaimDecorGift = { method = "ClaimDecorGift", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },
    HireTeacher = { method = "HireTeacher", localAllowed = true, remoteAllowed = true, normalize = NormalizeHireTeacher },
    AssignTeacher = { method = "AssignTeacher", localAllowed = true, remoteAllowed = true, normalize = NormalizeTeacherAssignment },

    StartStaffRecruit = { method = "StartStaffRecruit", localAllowed = true, remoteAllowed = true, normalize = NormalizeHireChannel },
    HireStaff = { method = "HireStaff", localAllowed = true, remoteAllowed = true, normalize = NormalizeHire },
    FireStaff = { method = "FireStaff", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("staffId", "员工") },
    UpgradeStudio = { method = "UpgradeStudio", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },
    SetStaffAssignment = { method = "SetStaffAssignment", localAllowed = true, remoteAllowed = true, normalize = NormalizeStaffAssignment },
    TrainStaff = { method = "TrainStaff", localAllowed = true, remoteAllowed = true, normalize = NormalizeStaffTrain },
    TrainStaffAttr = { method = "TrainStaffAttr", localAllowed = true, remoteAllowed = true, normalize = NormalizeStaffTrain },
    ProduceDailyTag = { method = "ProduceDailyTag", localAllowed = true, remoteAllowed = true, normalize = NormalizeDailyTag },
    UnlockMood = { method = "UnlockMood", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("moodId", "情绪") },
    StartSongProduction = { method = "StartSongProduction", localAllowed = true, remoteAllowed = true, normalize = NormalizeSongProduction },
    StartRecording = { method = "StartRecording", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("songId", "歌曲") },
    StartMusicVideo = { method = "StartMusicVideo", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("songId", "歌曲") },
    DeleteSong = { method = "DeleteSong", localAllowed = true, remoteAllowed = true, normalize = NormalizeIdPayload("songId", "歌曲") },

    -- 加速道具（加速券）：挂机任务加速 + 调试发放（不支持资金购买）
    UseSpeedUpItems = { method = "UseSpeedUpItems", localAllowed = true, remoteAllowed = true, normalize = NormalizeUseSpeedUpItems },
    DebugAddSpeedUpItems = { method = "DebugAddSpeedUpItems", localAllowed = true, remoteAllowed = DEBUG_COMMANDS_ONLINE, normalize = NormalizeDebugSpeedUpItems },

    -- 看广告福利：记录广告 + 领取奖励（每日档位 / 永久节点 / 每日星光或加速券）
    RecordWelfareAd = { method = "RecordWelfareAd", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },
    ClaimWelfareReward = { method = "ClaimWelfareReward", localAllowed = true, remoteAllowed = true, normalize = NormalizeWelfareClaim },

    -- 奖励信箱：逐封领取 / 一键领取全部（每日登录、周评级、打歌上榜奖励）
    ClaimRewardMail = { method = "ClaimRewardMail", localAllowed = true, remoteAllowed = true, normalize = NormalizeRewardMailId },
    ClaimAllRewardMails = { method = "ClaimAllRewardMails", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },

    -- 广告直通奖励（激励视频）：仅客户端 sdk 完整观看成功回调后提交，服务器/本地权威记账
    WatchAdCompleteTask = { method = "WatchAdCompleteTask", localAllowed = true, remoteAllowed = true, normalize = NormalizeWatchAdCompleteTask },
    WatchAdGainCash = { method = "WatchAdGainCash", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },
    WatchAdGainStarlight = { method = "WatchAdGainStarlight", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },
    WatchAdUnlockCosmetic = { method = "WatchAdUnlockCosmetic", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },
    WatchAdGainRenameCharge = { method = "WatchAdGainRenameCharge", localAllowed = true, remoteAllowed = true, normalize = NormalizeEmpty },
    RenameIdol = { method = "RenameIdol", localAllowed = true, remoteAllowed = true, normalize = NormalizeRenameIdol },
    UseAdTicket = { method = "UseAdTicket", localAllowed = true, remoteAllowed = true, normalize = NormalizeUseAdTicket },
}

function CompanyProtocol.IsValidRequestId(requestId)
    return IsSafeRequestId(requestId)
end

function CompanyProtocol.RegisterServerEvents()
    for _, eventName in ipairs(CompanyProtocol.SERVER_EVENTS) do
        network:RegisterRemoteEvent(eventName)
    end
end

function CompanyProtocol.RegisterClientEvents()
    for _, eventName in ipairs(CompanyProtocol.CLIENT_EVENTS) do
        network:RegisterRemoteEvent(eventName)
    end
end

function CompanyProtocol.GetCommandDefinition(command)
    return COMMANDS[command]
end

function CompanyProtocol.IsLocalCommandAllowed(command)
    local definition = COMMANDS[command]
    return definition ~= nil and definition.localAllowed == true
end

function CompanyProtocol.IsRemoteCommandAllowed(command)
    local definition = COMMANDS[command]
    return definition ~= nil and definition.remoteAllowed == true
end

-- 保留旧名称，语义明确为远程可提交命令。
function CompanyProtocol.IsCommandAllowed(command)
    return CompanyProtocol.IsRemoteCommandAllowed(command)
end

function CompanyProtocol.GetCommands(scope)
    local list = {}
    for command, definition in pairs(COMMANDS) do
        if scope == "local" and definition.localAllowed
            or scope == "remote" and definition.remoteAllowed
            or scope == nil then
            table.insert(list, command)
        end
    end
    table.sort(list)
    return list
end

function CompanyProtocol.NormalizeLocalCommand(command, params)
    local definition = COMMANDS[command]
    if not definition or not definition.localAllowed then return false, "未注册的本地经营命令。" end
    if type(params) ~= "table" then return false, "参数格式错误" end
    return definition.normalize(params)
end

function CompanyProtocol.PackCommand(command, params)
    if not CompanyProtocol.IsRemoteCommandAllowed(command) then
        return nil, "该经营命令不可在线提交。"
    end
    local ok, normalizedOrMessage = CompanyProtocol.NormalizeLocalCommand(command, params or {})
    if not ok then return nil, normalizedOrMessage end
    return {
        version = CompanyProtocol.VERSION,
        command = command,
        params = normalizedOrMessage,
    }
end

function CompanyProtocol.ValidateCommand(payload)
    if type(payload) ~= "table" or payload.version ~= CompanyProtocol.VERSION then
        return false, "命令协议版本不兼容。"
    end
    local command = payload.command
    local definition = COMMANDS[command]
    if not definition then return false, "未注册的经营命令。" end
    if not definition.remoteAllowed then return false, "该经营命令不可在线提交。" end
    if type(payload.params) ~= "table" then return false, "参数格式错误" end
    local ok, normalizedOrMessage = definition.normalize(payload.params)
    if not ok then return false, normalizedOrMessage end
    return true, command, { normalizedOrMessage }
end

function CompanyProtocol.SanitizeProfile(profile)
    local manager = type(profile) == "table" and profile.manager or nil
    local company = type(profile) == "table" and profile.company or nil
    local managerName = BoundedString(manager and manager.name, 12) or "经纪人"
    local companyName = BoundedString(company and company.name, 16) or "新星娱乐"
    -- 档标识：识别「清除存档重新开始」，服务器据此重置权威经营状态
    local rawProfileId = type(profile) == "table" and profile.profileId or nil
    local profileId = type(rawProfileId) == "string" and rawProfileId:sub(1, 64) or ""
    local appearance = {}
    local allowedAppearance = {
        "gender", "skin", "bangs", "backHair", "eyes", "top", "bottom", "outfit", "hat", "accessory",
        "hairColor", "eyeColor", "topColor", "bottomColor", "outfitColor", "hatColor", "accessoryColor",
    }
    local sourceAppearance = manager and type(manager.appearance) == "table" and manager.appearance or {}
    for _, key in ipairs(allowedAppearance) do
        local value = sourceAppearance[key]
        if type(value) == "table" then
            -- 颜色字段是 RGBA table（如 {255, 128, 64, 255}）：必须保留，cjson 会序列化为数组。
            -- 此前误用 BoundedString 把颜色表转成 nil，导致服务器回传的形象丢失全部颜色。
            local r, g, b = tonumber(value[1]), tonumber(value[2]), tonumber(value[3])
            if r ~= nil and g ~= nil and b ~= nil then
                appearance[key] = {
                    math.max(0, math.min(255, math.floor(r))),
                    math.max(0, math.min(255, math.floor(g))),
                    math.max(0, math.min(255, math.floor(b))),
                    math.max(0, math.min(255, math.floor(tonumber(value[4]) or 255))),
                }
            end
        else
            local s = BoundedString(value, 64)
            if s then appearance[key] = s end
        end
    end
    appearance.name = managerName
    return {
        profileId = profileId,
        manager = { name = managerName, appearance = appearance },
        company = { name = companyName },
        onboardingCompleted = true,
    }
end

--- 比较两份（已 SanitizeProfile 规范化的）档案的「玩家身份字段」是否不同。
--- 身份字段 = 经纪人名 / 公司名 / 形象外观。
--- 玩家只会在客户端编辑这些字段：服务器回连时据此判断是否以客户端档案为准，
--- 避免旧存档形象经快照回传后把房间里的经纪人刷成另一个外形。
function CompanyProtocol.ProfilesDiffer(oldProfile, newProfile)
    local function AppearanceFingerprint(profile)
        local manager = type(profile) == "table" and type(profile.manager) == "table" and profile.manager or nil
        if not manager then return "|" end
        local appearance = type(manager.appearance) == "table" and manager.appearance or {}
        local keys = {}
        for key in pairs(appearance) do table.insert(keys, key) end
        table.sort(keys)
        local parts = { tostring(manager.name or "") }
        for _, key in ipairs(keys) do
            local value = appearance[key]
            if type(value) == "table" then
                parts[#parts + 1] = key .. "=" .. string.format("%d,%d,%d,%d",
                    tonumber(value[1]) or 0, tonumber(value[2]) or 0,
                    tonumber(value[3]) or 0, tonumber(value[4]) or 255)
            else
                parts[#parts + 1] = key .. "=" .. tostring(value)
            end
        end
        return table.concat(parts, "|")
    end

    local function CompanyName(profile)
        return tostring(type(profile) == "table"
            and type(profile.company) == "table" and (profile.company.name or "") or "")
    end

    return CompanyName(oldProfile) ~= CompanyName(newProfile)
        or AppearanceFingerprint(oldProfile) ~= AppearanceFingerprint(newProfile)
end

return CompanyProtocol
