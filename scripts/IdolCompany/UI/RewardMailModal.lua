--[[
  RewardMailModal.lua — 奖励领取弹窗（邮件式奖励领取）
  入口：房间页左侧「福利」按钮下方的「奖励」按钮（仅有待领取时显示，按钮右上角红点提醒）。
  来源：每日登录 / 周评级结算 / 打歌舞台上榜 三类星光奖励（见 RewardMailService）。
  交互：弹窗内逐条列出奖励条目（每条独立底板），逐封「领取」或多封时「全部领取」；
       领取后星光到账并移除条目。
  样式：沿用福利中心无大色块底图、主题色区分状态的写法。
  关闭：右上角 × + 点击遮罩（浏览型弹窗）。
]]

local Shared = require("IdolCompany.UI.Shared")
local ui = Shared.ui

---@param M2Pages table<string, function>
return function(M2Pages)
    -- 领取流程锁：防连点重复提交（跨弹窗刷新保留）
    ui.rewardMailClaimBusy = false

    -- 三类邮件的类型标签与强调色（kind → 文案 / 颜色键）
    local KIND_LABEL = {
        login = "每日登录",
        rating = "周评级",
        show = "打歌上榜",
    }

    --- 待领取邮件数（房间页入口按钮角标用）
    function M2Pages.GetRewardMailClaimable(ctx)
        local sim = ctx and ctx.simulation
        if not sim or not sim.GetRewardMailPending then return 0 end
        local ok, pending = pcall(function() return sim:GetRewardMailPending() end)
        if not ok or not pending then return 0 end
        return pending.count or 0
    end

    --- 领取单封邮件（成功后刷新弹窗并补飘字；失败提示由会话层统一弹出）
    local function ClaimMail(ctx, mailId)
        if ui.rewardMailClaimBusy then return end
        ui.rewardMailClaimBusy = true
        Shared.SubmitCommand(ctx, "ClaimRewardMail", { mailId = mailId }, function(success, message)
            ui.rewardMailClaimBusy = false
            if success and (ctx.companySessionOnline and ctx.companySessionOnline()) and ctx.SetNotice then
                ctx.SetNotice((message and message ~= "") and message or "领取成功", "success")
            end
            if ctx.RefreshModal then ctx.RefreshModal() end
        end)
    end

    --- 一键领取全部（成功后刷新弹窗至空状态，房间页红点随之消失）
    local function ClaimAll(ctx)
        if ui.rewardMailClaimBusy then return end
        ui.rewardMailClaimBusy = true
        Shared.SubmitCommand(ctx, "ClaimAllRewardMails", {}, function(success, message)
            ui.rewardMailClaimBusy = false
            if success and ctx.SetNotice then
                ctx.SetNotice((message and message ~= "") and message or "领取成功", "success")
            end
            if ctx.RefreshModal then ctx.RefreshModal() end
        end)
    end

    --- 单封邮件条目：类型徽标 + 标题 + 副标题 + 星光数额 + 领取按钮
    local function MailRow(ctx, mail)
        local UI, COLORS = ctx.UI, ctx.COLORS
        -- 徽标底色/文字色：登录=主题粉，评级=柠檬金，上榜=薄荷绿
        local kindBg, kindFg
        if mail.kind == "rating" then
            kindBg, kindFg = COLORS.lemon, COLORS.lemonText
        elseif mail.kind == "show" then
            kindBg, kindFg = COLORS.mint, COLORS.surface
        else
            kindBg, kindFg = COLORS.primary, COLORS.white
        end
        return UI.Panel {
            width = "100%",
            flexDirection = "row",
            alignItems = "center",
            gap = 10,
            padding = { 12, 12 },
            borderRadius = 16,
            backgroundColor = COLORS.surfacePink,
            children = {
                -- 类型徽标
                UI.Panel {
                    height = 26, padding = { 0, 10 },
                    borderRadius = 999, flexShrink = 0,
                    alignItems = "center", justifyContent = "center",
                    backgroundColor = kindBg,
                    children = {
                        UI.Label {
                            text = KIND_LABEL[mail.kind] or "奖励",
                            fontSize = 11, fontWeight = "bold",
                            fontColor = kindFg,
                            maxLines = 1,
                        },
                    },
                },
                -- 标题（上）+ 副标题（下）
                UI.Panel {
                    flexGrow = 1, flexBasis = 0, gap = 3,
                    children = {
                        UI.Panel {
                            flexDirection = "row", alignItems = "center", gap = 6,
                            children = {
                                UI.Label {
                                    text = mail.title or "奖励",
                                    fontSize = 14, fontWeight = "bold",
                                    fontColor = COLORS.text, maxLines = 1, flexShrink = 1,
                                },
                                -- 星光数额：用「星光」文字而非 ✦ 符号（MiSans 无 U+2726 字形，会渲染成方块）
                                UI.Label {
                                    text = "星光 +" .. tostring(mail.amount or 0),
                                    fontSize = 13, fontWeight = "bold",
                                    fontColor = COLORS.lemonText, maxLines = 1, flexShrink = 0,
                                },
                            },
                        },
                        UI.Label {
                            text = mail.subtitle or "",
                            fontSize = 12,
                            fontColor = COLORS.caption,
                            maxLines = 1,
                        },
                    },
                },
                -- 领取按钮
                UI.Button {
                    text = "领取",
                    variant = "primary",
                    height = 34, padding = { 0, 18 },
                    fontSize = 13, fontWeight = "bold",
                    borderRadius = 999, borderWidth = 0, flexShrink = 0,
                    disabled = ui.rewardMailClaimBusy,
                    onClick = function() ClaimMail(ctx, mail.id) end,
                },
            },
        }
    end

    --- 打开奖励领取弹窗
    function M2Pages.OpenRewardMailModal(ctx)
        local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
        local screenH = (UI.GetHeight and UI.GetHeight()) or 800
        local bodyMinH = math.floor(screenH * 0.42)
        ctx.OpenModal({
            key = "reward_mail",
            title = "奖励领取",
            modalSize = "fullscreen",
            showCloseButton = true,
            body = function()
                local info = sim.GetRewardMailInfo and sim:GetRewardMailInfo() or nil
                if not info then
                    return UI.Label { text = "奖励数据加载中…", fontSize = 12, fontColor = COLORS.caption }
                end
                local mails = info.mails or {}

                -- 空状态
                if #mails <= 0 then
                    return UI.Panel {
                        flexGrow = 1, minHeight = bodyMinH,
                        justifyContent = "center", alignItems = "center",
                        children = {
                            UI.Label { text = "暂无待领取奖励", fontSize = 14, fontColor = COLORS.caption },
                        },
                    }
                end

                local kids = {}
                -- 全部领取（多于 1 封时提供，右对齐；不展示统计文案，直接列条目）
                if #mails > 1 then
                    table.insert(kids, UI.Panel {
                        flexDirection = "row", justifyContent = "flex-end",
                        width = "100%",
                        children = {
                            UI.Button {
                                text = "全部领取",
                                variant = "primary",
                                height = 34, padding = { 0, 18 },
                                fontSize = 13, fontWeight = "bold",
                                borderRadius = 999, borderWidth = 0,
                                disabled = ui.rewardMailClaimBusy,
                                onClick = function() ClaimAll(ctx) end,
                            },
                        },
                    })
                end
                for _, mail in ipairs(mails) do
                    table.insert(kids, MailRow(ctx, mail))
                end

                return UI.Panel {
                    flexGrow = 1, minHeight = bodyMinH, gap = 10,
                    children = kids,
                }
            end,
        })
    end
end
