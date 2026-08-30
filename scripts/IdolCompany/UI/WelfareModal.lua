--[[
  WelfareModal.lua — 福利中心弹窗（看广告福利）
  入口：房间页左侧「福利」按钮（与右侧「报告」对称）。
  弹窗交互：仅右上角 × 与点击空白处关闭；高度拉高、内容固定不滚动。
  样式：不使用大色块卡片底图；任务条目黑色放大字体，任务信息在上、奖励在下；
       进度条加粗并用明显主题色。
  页签：每日 / 永久。
    每日页签：今日看广告进度（上限 7），档位 1/3/5/7 达标后可领取加速券/广告券奖励，按现实日期重置。
    永久页签：累计看广告数，节点 20/40/60/80/100 领取后永久生效：
      20 → 每日可领取 3 星光；40 → 每日赠送加速券 + 广告券（每日刷新）；60 → 资金获取 +10%；
      80 → 粉丝获取 +10%；100 → 每日福利全部档位默认解锁 + 一次性发放广告券×99。
  广告券（ad_ticket）：奖励型广告播放前可消耗 1 张直接跳过广告获得奖励（见 AdRewardService）。
  广告：sdk:ShowRewardVideoAd（激励视频），完整观看后 RecordWelfareAd 命令计数。
]]

local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local MathUtil = require("IdolCompany.Core.MathUtil")
local ui = Shared.ui

-- 宿主注入的全局 SDK 桥（激励视频广告），见 engine-docs/recipes/sdk.md
---@diagnostic disable-next-line: undefined-global, assign-type-mismatch
---@type { ShowRewardVideoAd: fun(callback: fun(result: {success: boolean, msg: string, extra: string})): boolean }
local sdkBridge = sdk

---@param M2Pages table<string, function>
return function(M2Pages)
    local SegmentedTabs = Shared.SegmentedTabs

    -- 福利弹窗页签：daily（每日）/ permanent（永久）
    ui.welfareTab = ui.welfareTab or "daily"

    -- 广告流程锁：防连点 / 重复回调重复发奖（跨弹窗刷新保留）
    ui.welfareAdBusy = false
    -- 领取流程锁：防连点重复提交（跨弹窗刷新保留；回调由会话层保证触发）
    ui.welfareClaimBusy = false

    --- 可领取角标数（房间页入口按钮用）
    function M2Pages.GetWelfareClaimable(ctx)
        local sim = ctx and ctx.simulation
        if not sim or not sim.GetWelfareInfo then return 0 end
        local ok, info = pcall(function() return sim:GetWelfareInfo() end)
        if not ok or not info then return 0 end
        return info.claimable or 0
    end

    --- 看广告并记录进度（完整观看 → RecordWelfareAd 命令 → 刷新弹窗）
    --- 播放广告前先关闭福利弹窗：模拟广告（FakeAd）经 UI.PushOverlay 全屏渲染，
    --- 层级低于 Modal（QueueOverlay），不关闭弹窗会遮不住广告；结束后重新打开弹窗。
    local function WatchWelfareAd(ctx)
        if ui.welfareAdBusy then return end
        ui.welfareAdBusy = true
        if ctx.CloseModal then ctx.CloseModal() end
        local completed = false
        local function reopen()
            if M2Pages.OpenWelfareModal then
                M2Pages.OpenWelfareModal(ctx)
            end
        end
        local function finish(result)
            if completed then return end
            completed = true
            ui.welfareAdBusy = false
            if result and result.success == true then
                Shared.SubmitCommand(ctx, "RecordWelfareAd", {}, function(success)
                    reopen()
                end)
            else
                if ctx.SetNotice then
                    ctx.SetNotice("广告未完整观看，请稍后重试")
                end
                reopen()
            end
        end
        if not sdkBridge or type(sdkBridge.ShowRewardVideoAd) ~= "function" then
            finish({ success = false, msg = "广告暂不可用" })
            return
        end
        local accepted = sdkBridge:ShowRewardVideoAd(function(result)
            finish(result)
        end)
        if accepted == false then
            finish({ success = false, msg = "广告暂不可用" })
        end
    end

    --- 领取奖励（防连点；成功后刷新弹窗并飘字）：
    --- 本地模式会话层 Execute 已自动飘字（领域成功 message 含奖励明细），
    --- 在线模式真实 message 随 COMMAND_RESPONSE 异步返回，此处补成功飘字。
    local function ClaimWelfare(ctx, scope, key)
        if ui.welfareClaimBusy then return end
        ui.welfareClaimBusy = true
        Shared.SubmitCommand(ctx, "ClaimWelfareReward", { scope = scope, key = key }, function(success, message)
            ui.welfareClaimBusy = false
            if success then
                if (ctx.companySessionOnline and ctx.companySessionOnline()) and ctx.SetNotice then
                    ctx.SetNotice((message and message ~= "") and message or "领取成功", "success")
                end
            end
            -- 失败提示由会话层统一弹出（本地 SetNotice / 在线 command_rejected）；刷新对齐权威状态
            if ctx.RefreshModal then ctx.RefreshModal() end
        end)
    end

    --- 任务条目标签（无描边，用主题色区分三态）：
    --- 已领取 → mint 绿；可领取 → primary 粉；未完成 → disabled 灰
    local function RewardStatus(ctx, state, onClick)
        local UI, COLORS = ctx.UI, ctx.COLORS
        if state == "claimed" then
            return UI.Panel {
                flexDirection = "row", alignItems = "center",
                height = 36, padding = { 0, 14 },
                borderRadius = 999, flexShrink = 0,
                backgroundColor = COLORS.mint,
                children = {
                    UI.Label { text = "已领取", fontSize = 12, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
                },
            }
        end
        if state == "locked" then
            return UI.Panel {
                flexDirection = "row", alignItems = "center",
                height = 36, padding = { 0, 14 },
                borderRadius = 999, flexShrink = 0,
                backgroundColor = COLORS.disabled,
                children = {
                    UI.Label { text = "未完成", fontSize = 12, fontWeight = "bold", fontColor = COLORS.caption, maxLines = 1 },
                },
            }
        end
        return UI.Button {
            text = "领取",
            variant = "primary",
            height = 36,
            padding = { 0, 20 },
            fontSize = 13,
            fontWeight = "bold",
            borderRadius = 999,
            borderWidth = 0,
            flexShrink = 0,
            onClick = onClick,
        }
    end

    --- 带节点刻度的加粗进度条：轨道 + 填充 + 节点刻度线（无描边）
    --- @param nodes number[] 节点值列表（如 {1,3,5,7}）
    local function NodeProgressBar(ctx, value, max, nodes, fillColor)
        local UI, COLORS = ctx.UI, ctx.COLORS
        max = math.max(1, tonumber(max) or 1)
        local pct = MathUtil.Clamp((tonumber(value) or 0) / max, 0, 1)
        local kids = {
            -- 填充层
            UI.Panel {
                position = "absolute", left = 0, top = 0, bottom = 0,
                width = string.format("%.1f%%", pct * 100),
                borderRadius = 8,
                backgroundColor = fillColor,
            },
        }
        -- 节点刻度线（细竖线，未达节点处也有轮廓，便于预判节点位置）
        for _, node in ipairs(nodes or {}) do
            local npct = MathUtil.Clamp((tonumber(node) or 0) / max, 0, 1)
            table.insert(kids, UI.Panel {
                position = "absolute",
                left = string.format("%.1f%%", npct * 100),
                top = 2, bottom = 2,
                width = 2,
                borderRadius = 1,
                backgroundColor = { 255, 255, 255, 235 },
            })
        end
        return UI.Panel {
            position = "relative",
            width = "100%", height = 16,
            borderRadius = 8,
            backgroundColor = COLORS.disabled,
            overflow = "hidden",
            children = kids,
        }
    end

    --- 任务条目（无描边、无大色块底图）：
    --- 左侧纵向布局 —— 任务信息在上（黑色放大）、奖励信息在下（主题色）；
    --- 右侧领取状态（未完成 / 领取 / 已领取）
    local function RewardRow(ctx, mainText, rewardText, rewardColor, state, onClick)
        local UI, COLORS = ctx.UI, ctx.COLORS
        local claimed = state == "claimed"
        local ready = state == "ready"
        return UI.Panel {
            width = "100%",
            flexDirection = "row",
            alignItems = "center",
            gap = 10,
            padding = { 10, 12 },
            borderRadius = 16,
            backgroundColor = claimed and COLORS.disabled or (ready and COLORS.chip or COLORS.surface),
            children = {
                -- 左侧：任务信息（上）+ 奖励信息（下）
                UI.Panel {
                    flexGrow = 1, flexBasis = 0,
                    gap = 3,
                    children = {
                        UI.Label {
                            text = mainText,
                            fontSize = 14, fontWeight = "bold",
                            fontColor = COLORS.text,
                            maxLines = 1,
                        },
                        UI.Label {
                            text = rewardText,
                            fontSize = 12, fontWeight = "bold",
                            fontColor = claimed and COLORS.caption or (rewardColor or COLORS.primary),
                            maxLines = 1,
                        },
                    },
                },
                RewardStatus(ctx, state, onClick),
            },
        }
    end

    --- 每日页签：今日进度 + 档位列表（无大色块底图）
    local function BuildDailyTab(ctx, info)
        local UI, COLORS = ctx.UI, ctx.COLORS
        local daily = info.daily
        local fullUnlocked = daily.fullUnlocked

        -- 看广告按钮（主色粉按钮，满档后禁用）
        local adButton = UI.Button {
            text = ui.welfareAdBusy and "广告播放中…" or (fullUnlocked and "已解锁全部档位" or "看广告 · 进度 +1"),
            variant = "primary",
            height = 44,
            width = "100%",
            fontSize = 14,
            fontWeight = "bold",
            borderRadius = 12,
            borderWidth = 0,
            disabled = ui.welfareAdBusy or fullUnlocked,
            onClick = function() WatchWelfareAd(ctx) end,
        }

        -- 档位条目（右侧三态：未完成 / 领取 / 已领取）
        local tierRows = {}
        for _, tier in ipairs(daily.tiers) do
            local state = tier.claimed and "claimed" or (tier.reached and "ready" or "locked")
            -- 档位进度以该档位为目标（如「观看 1 个广告」→ 0/1），封顶避免满解锁时超出
            local progressText = string.format("%d/%d", math.min(daily.count, tier.count), tier.count)
            table.insert(tierRows, RewardRow(
                ctx,
                string.format("观看 %d 个广告（%s）", tier.count, progressText),
                "奖励 · " .. tostring(tier.label),
                COLORS.primary,
                state,
                function() ClaimWelfare(ctx, "daily", tier.count) end
            ))
        end

        return UI.Panel {
            width = "100%",
            gap = 10,
            children = {
                -- 进度行：标签 + 数值（标题已由页签承担，不重复）
                UI.Panel {
                    flexDirection = "row", alignItems = "center", justifyContent = "space-between",
                    children = {
                        UI.Label { text = "今日进度", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                        UI.Label {
                            text = fullUnlocked and "已解锁全部档位" or string.format("%d/%d", daily.count, daily.max),
                            fontSize = 15, fontWeight = "bold",
                            fontColor = fullUnlocked and COLORS.mintText or COLORS.primary,
                            maxLines = 1,
                        },
                    },
                },
                -- 每日进度条（粉色加粗 + 节点刻度 1/3/5/7）
                NodeProgressBar(ctx, daily.count, daily.max, { 1, 3, 5, 7 }, COLORS.primary),
                UI.Label {
                    text = fullUnlocked
                        and "永久福利已解锁全部每日档位，无需看广告即可领取。"
                        or "每天看满 7 个广告，可领取多档加速券奖励。",
                    fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                },
                adButton,
                UI.Panel { gap = 8, children = tierRows },
            },
        }
    end

    --- 永久页签：累计进度 + 节点列表 + 已生效加成（无大色块底图）
    local function BuildPermanentTab(ctx, info)
        local UI, COLORS = ctx.UI, ctx.COLORS
        local AdRewardService = require("IdolCompany.Domain.AdRewardService")
        local permanent = info.permanent
        local nodeRows = {}
        for _, node in ipairs(permanent.nodes) do
            local state = node.claimed and "claimed" or (node.reached and "ready" or "locked")
            -- 节点附带一次性道具（如节点 40/100 的广告券）拼到奖励文案
            local rewardText = tostring(node.label)
            if node.items and next(node.items) ~= nil then
                local extra = {}
                for itemId, count in pairs(node.items) do
                    if itemId == AdRewardService.TICKET_ITEM then
                        table.insert(extra, string.format("广告券×%d", count))
                    else
                        local itemDef = Catalogs.SPEED_UP_ITEMS[itemId]
                        table.insert(extra, string.format("%s×%d", (itemDef and itemDef.label) or tostring(itemId), count))
                    end
                end
                rewardText = rewardText .. "（" .. table.concat(extra, "、") .. "）"
            end
            table.insert(nodeRows, RewardRow(
                ctx,
                string.format("累计 %d 次广告", node.node),
                "奖励 · " .. rewardText,
                COLORS.mintText,
                state,
                function() ClaimWelfare(ctx, "permanent", node.node) end
            ))
        end

        -- 已生效加成摘要（60/80/100 生效后展示）
        local effects = {}
        if info.cashMul > 1 then table.insert(effects, "资金获取 +10%") end
        if info.fanMul > 1 then table.insert(effects, "粉丝获取 +10%") end
        if info.daily.fullUnlocked then table.insert(effects, "每日档位全解锁") end

        return UI.Panel {
            width = "100%",
            gap = 10,
            children = {
                -- 进度行：标签 + 数值
                UI.Panel {
                    flexDirection = "row", alignItems = "center", justifyContent = "space-between",
                    children = {
                        UI.Label { text = "累计进度", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                        UI.Label {
                            text = string.format("%d 次", permanent.total),
                            fontSize = 15, fontWeight = "bold", fontColor = COLORS.mintText,
                            maxLines = 1,
                        },
                    },
                },
                -- 永久进度条（青绿加粗 + 节点刻度 20/40/60/80/100）
                NodeProgressBar(ctx, permanent.total, 100, { 20, 40, 60, 80, 100 }, COLORS.mint),
                UI.Label {
                    text = "看广告次数永久累计，达成节点领取后长期生效。",
                    fontSize = 11, fontColor = COLORS.caption, whiteSpace = "normal",
                },
                UI.Panel { gap = 8, children = nodeRows },
                -- 已生效加成摘要
                #effects > 0 and UI.Panel {
                    width = "100%",
                    flexDirection = "row", flexWrap = "wrap",
                    gap = 6,
                    children = (function()
                        local kids = {}
                        for _, text in ipairs(effects) do
                            table.insert(kids, UI.Panel {
                                flexDirection = "row", alignItems = "center",
                                height = 28, padding = { 0, 12 },
                                borderRadius = 999,
                                backgroundColor = COLORS.mint,
                                children = {
                                    UI.Label { text = text, fontSize = 12, fontWeight = "bold", fontColor = COLORS.white, maxLines = 1 },
                                },
                            })
                        end
                        return kids
                    end)(),
                } or nil,
            },
        }
    end

    --- 每日页签：永久节点带来的每日领取区（20 星光 / 40 加速券 + 广告券，无大色块底图）
    local function BuildDailyBonusCard(ctx, info)
        local UI, COLORS = ctx.UI, ctx.COLORS
        local bonus = info.dailyBonus
        if not bonus.star.unlocked and not bonus.ticket.unlocked then return nil end

        local children = {
            UI.Label {
                text = "永久节点 · 每日奖励",
                fontSize = 13, fontWeight = "bold", fontColor = COLORS.text,
            },
        }

        if bonus.star.unlocked then
            local state = bonus.star.claimedToday and "claimed" or "ready"
            local starDaily = math.max(1, math.floor(tonumber(Catalogs.WELFARE.starDaily) or 3))
            table.insert(children, RewardRow(
                ctx,
                "每日星光",
                string.format("奖励 · 星光 ×%d", starDaily),
                COLORS.mintText,
                state,
                function() ClaimWelfare(ctx, "daily_bonus", "star") end
            ))
        end
        if bonus.ticket.unlocked then
            local state = bonus.ticket.claimedToday and "claimed" or "ready"
            local AdRewardService = require("IdolCompany.Domain.AdRewardService")
            local ticketDefs = {}
            for itemId, count in pairs(Catalogs.WELFARE.ticketDaily or {}) do
                if itemId == AdRewardService.TICKET_ITEM then
                    table.insert(ticketDefs, string.format("广告券×%d", count))
                else
                    local itemDef = Catalogs.SPEED_UP_ITEMS[itemId]
                    table.insert(ticketDefs, string.format("%s×%d", (itemDef and itemDef.label) or tostring(itemId), count))
                end
            end
            table.insert(children, RewardRow(
                ctx,
                "每日加速券 + 广告券",
                "奖励 · " .. table.concat(ticketDefs, "、"),
                COLORS.mintText,
                state,
                function() ClaimWelfare(ctx, "daily_bonus", "ticket") end
            ))
        end
        return UI.Panel {
            width = "100%",
            gap = 8,
            children = children,
        }
    end

    --- 打开福利弹窗（仅右上角 × / 点击空白处关闭；接近全屏高度、切换页签不拉伸）
    function M2Pages.OpenWelfareModal(ctx)
        local UI, COLORS = ctx.UI, ctx.COLORS
        local sim = ctx.simulation
        -- 说明：不能用 modalFit="portrait" + modalHeightRatio —— 该模式下 ModalController 会把
        -- size_ 覆盖为表，SIZE_PRESETS 查询落到 md 预设（maxHeight=600）导致弹窗高度被截断。
        -- 改用 fullscreen 预设（maxHeight=90% 屏高）+ 内容区 minHeight 撑高到适中高度（约 60% 屏）。
        local screenH = (UI.GetHeight and UI.GetHeight()) or 800
        local bodyMinH = math.floor(screenH * 0.5)
        ctx.OpenModal({
            key = "welfare",
            title = "福利中心",
            subtitle = "每日看广告积累进度，解锁加速券与永久加成。",
            modalSize = "fullscreen",
            showCloseButton = true,
            body = function()
                local info = sim.GetWelfareInfo and sim:GetWelfareInfo() or nil
                if not info then
                    return UI.Label { text = "福利数据加载中…", fontSize = 12, fontColor = COLORS.caption }
                end
                -- 页签状态校验 + 页签切换行
                if ui.welfareTab ~= "daily" and ui.welfareTab ~= "permanent" then
                    ui.welfareTab = "daily"
                end
                local tabRow = SegmentedTabs(UI, COLORS, {
                    { id = "daily", label = "每日" },
                    { id = "permanent", label = "永久" },
                }, ui.welfareTab, function(seg)
                    if ui.welfareTab == seg then return end
                    ui.welfareTab = seg
                    if ctx.RefreshModal then ctx.RefreshModal() end
                end)

                -- 固定高度布局：内容区撑满弹窗，不滚动（内容量可控）
                local kids = { tabRow }
                if ui.welfareTab == "permanent" then
                    table.insert(kids, BuildPermanentTab(ctx, info))
                else
                    table.insert(kids, BuildDailyTab(ctx, info))
                    local bonus = BuildDailyBonusCard(ctx, info)
                    if bonus then table.insert(kids, bonus) end
                end
                return UI.Panel {
                    flexGrow = 1,
                    minHeight = bodyMinH,
                    gap = 12,
                    children = kids,
                }
            end,
        })
    end
end
