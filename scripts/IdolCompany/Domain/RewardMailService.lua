--[[
  RewardMailService — 奖励信箱（邮件式奖励发放与领取）
  用途：统一包装「每日登录 / 周评级结算 / 打歌舞台上榜」三类星光奖励。
  机制：三类奖励不再直接到账，而是各自生成一条待领取邮件（rewardMail.mails）。
       同一 dedupKey 只保留一封，避免同类奖励堆积；领取（Claim）后星光到账并移除邮件。
  入口：房间页「奖励」按钮仅存在未领取邮件时显示，点击打开信箱弹窗逐条领取。
  所有时间戳使用游戏内时间 state.now（结算管线内可得且确定性，供展示排序用）。
]]

local Shared = require("IdolCompany.Domain.Shared")

local RewardMailService = {}

local KIND_LOGIN = "login"
local KIND_RATING = "rating"
local KIND_SHOW = "show"
RewardMailService.KIND_LOGIN = KIND_LOGIN
RewardMailService.KIND_RATING = KIND_RATING
RewardMailService.KIND_SHOW = KIND_SHOW

-- 信箱容量护栏：满时淘汰最旧一封（按 seq），防止长期不领导致快照膨胀。
local MAIL_CAP = 30

--- 归一化：旧档缺 rewardMail 字段时补齐，保证任何入口读到的结构一致。
function RewardMailService.NormalizeState(state)
    if type(state) ~= "table" then return state end
    state.rewardMail = state.rewardMail or {}
    state.rewardMail.mails = state.rewardMail.mails or {}
    state.rewardMail.nextSeq = tonumber(state.rewardMail.nextSeq) or 1
    return state
end

local function TotalStarlight(mail)
    return math.max(0, math.floor(tonumber(mail and mail.amount) or 0))
end

--- 新增一封奖励邮件（内部）。同 dedupKey 已存在则刷新内容不重复生成；超容量淘汰最旧。
--- mail = { kind, dedupKey, amount, title, subtitle, timeLabel }
local function PushMail(state, mail)
    RewardMailService.NormalizeState(state)
    local mails = state.rewardMail.mails
    local amount = TotalStarlight(mail)
    if amount <= 0 then return nil end
    mail.amount = amount
    for i, existing in ipairs(mails) do
        if existing.dedupKey == mail.dedupKey then
            existing.kind = mail.kind
            existing.amount = amount
            existing.title = mail.title
            existing.subtitle = mail.subtitle
            existing.timeLabel = mail.timeLabel
            return existing
        end
    end
    local seq = state.rewardMail.nextSeq
    mail.id = "mail_" .. tostring(seq)
    mail.seq = seq
    state.rewardMail.nextSeq = seq + 1
    mail.createdAt = tonumber(state.now) or 0
    table.insert(mails, mail)
    while #mails > MAIL_CAP do
        -- 淘汰 seq 最小的旧邮件（信箱近似按时间追加，首元素即最旧）
        table.remove(mails, 1)
    end
    return mail
end

--- 未领取邮件数量与星光合计（入口角标用）。
function RewardMailService.GetPending(state)
    state = RewardMailService.NormalizeState(state)
    local count, total = 0, 0
    for _, mail in ipairs(state.rewardMail.mails) do
        count = count + 1
        total = total + TotalStarlight(mail)
    end
    return { count = count, total = total }
end

--- 每日登录奖励 → 信箱（替换 StarLightService.MaybeDailyLogin 的直接到账）。
--- 按现实日期判定（dedupKey 含日期，同一天只生成一封），返回值口径与旧接口一致。
function RewardMailService.OnDailyLogin(sim, amount, dayKey)
    local state = sim.state
    amount = math.max(1, math.floor(tonumber(amount) or 0))
    PushMail(state, {
        kind = KIND_LOGIN,
        dedupKey = "login:" .. tostring(dayKey or state.dayKey or ""),
        amount = amount,
        title = "每日登录奖励",
        subtitle = "今日上线的星光问候",
        timeLabel = tostring(dayKey or ""),
    })
    return { granted = true, amount = amount, balance = (state.resources or {}).starlight or 0 }
end

--- 周评级结算奖励 → 信箱。ratingLabel 为中文档名（金/银/铜），amount<=0 时不生成。
function RewardMailService.OnWeeklyRating(sim, rating, ratingLabel, amount)
    local state = sim.state
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return 0 end
    local dayKey = tostring(state.dayKey or state.now or "")
    PushMail(state, {
        kind = KIND_RATING,
        dedupKey = "rating:" .. dayKey,
        amount = amount,
        title = "周评级奖励 · " .. tostring(ratingLabel or rating or ""),
        subtitle = "公司本周经营评级结算",
        timeLabel = dayKey,
    })
    return amount
end

--- 打歌舞台上榜奖励 → 信箱。showKey 用场次 id 保证一场一封；amount<=0（未进奖励区间）不生成。
function RewardMailService.OnShowRank(sim, showKey, showName, rank, amount)
    local state = sim.state
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return 0 end
    PushMail(state, {
        kind = KIND_SHOW,
        dedupKey = "show:" .. tostring(showKey or ""),
        amount = amount,
        title = "打歌上榜奖励",
        subtitle = string.format("《%s》第 %d 名", tostring(showName or "打歌舞台"), math.floor(tonumber(rank) or 0)),
        timeLabel = "",
    })
    return amount
end

--- 领取一封邮件：星光到账并移除。找不到返回失败。
function RewardMailService.Claim(sim, mailId)
    local state = RewardMailService.NormalizeState(sim.state)
    local mails = state.rewardMail.mails
    if type(mailId) ~= "string" then
        return Shared.Fail("奖励参数无效")
    end
    for i, mail in ipairs(mails) do
        if mail.id == mailId then
            table.remove(mails, i)
            local amount = TotalStarlight(mail)
            state.resources = state.resources or {}
            state.resources.starlight = (tonumber(state.resources.starlight) or 0) + amount
            if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
            return Shared.Ok(string.format("已领取「%s」：星光 +%d", mail.title or "奖励", amount), {
                balance = state.resources.starlight,
                remaining = #mails,
            })
        end
    end
    return Shared.Fail("该奖励已不存在，请刷新后重试")
end

--- 一键领取全部：到账后清空信箱。
function RewardMailService.ClaimAll(sim)
    local state = RewardMailService.NormalizeState(sim.state)
    local mails = state.rewardMail.mails
    if #mails <= 0 then
        return Shared.Fail("暂无待领取的奖励")
    end
    local total = 0
    for _, mail in ipairs(mails) do
        total = total + TotalStarlight(mail)
    end
    state.rewardMail.mails = {}
    state.resources = state.resources or {}
    state.resources.starlight = (tonumber(state.resources.starlight) or 0) + total
    if sim._SyncLegacyViews then sim:_SyncLegacyViews() end
    return Shared.Ok(string.format("已领取全部奖励：星光 +%d", total), {
        gained = total,
        balance = state.resources.starlight,
    })
end

--- 信箱列表（弹窗展示用）：拷贝一份按生成顺序返回，避免 UI 持有权威引用。
function RewardMailService.GetInfo(sim)
    local state = RewardMailService.NormalizeState(sim.state)
    local list = {}
    for _, mail in ipairs(state.rewardMail.mails) do
        table.insert(list, {
            id = mail.id,
            kind = mail.kind,
            amount = TotalStarlight(mail),
            title = mail.title,
            subtitle = mail.subtitle,
            timeLabel = mail.timeLabel,
        })
    end
    local pending = RewardMailService.GetPending(state)
    return {
        mails = list,
        claimable = pending.count,
        total = pending.total,
        balance = (state.resources or {}).starlight or 0,
    }
end

return RewardMailService
