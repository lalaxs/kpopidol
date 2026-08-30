--[[
  AdRewards.lua — 「看广告」通用流程（激励视频）
  加速弹窗「看广告立即完成」、资源弹窗「看广告获得资金/星光」共用：
    防连点锁 → 先关弹窗再播放（引擎内置 FakeAd 预览经 UI.PushOverlay 全屏渲染，
    层级低于 Modal，不关弹窗会遮不住，同 WelfareModal 处理）→ 结果分发。
  奖励发放一律由领域命令记账（WatchAdCompleteTask / WatchAdGainCash / WatchAdGainStarlight），
  仅在 sdk 完整观看成功后才提交；多人模式下由服务器权威执行。
  未完整观看 / 拒绝受理 / 无回调失败均不发奖励，只提示玩家稍后重试并恢复入口。

  广告券直通：PlayWithTicketCheck 在播放前检测广告券（state.adBonus.adTickets，
  福利中心每日/永久奖励获取）。持有 >0 张时先弹确认窗，玩家可消耗 1 张跳过广告
  直接获得奖励（UseAdTicket 命令，服务器权威），或选择正常看广告。
  注意：福利中心「看广告·进度+1」是攒福利进度而非获得奖励，不走本流程（不提供券跳过）。
]]

local Shared = require("IdolCompany.UI.Shared")

local ui = Shared.ui

-- 宿主注入的全局 SDK 桥（激励视频广告），见 engine-docs/recipes/sdk.md；
-- 不支持真实广告 SDK 的环境由引擎自动使用内置 FakeAd 预览。
---@diagnostic disable-next-line: undefined-global, assign-type-mismatch
---@type { ShowRewardVideoAd: fun(callback: fun(result: {success: boolean, msg: string, extra: string})): boolean }
local sdkBridge = sdk

local AdRewards = {}

--- 是否有广告正在播放（按钮文案切「播放中」时读取）。
function AdRewards.IsBusy()
    return ui.adWatchBusy == true
end

--- 矢量绘制「播放」三角（无 emoji，颜色随主题，不会出现系统 emoji 的固定配色）。
--- 原理：外层容器 overflow 裁剪；内接正方形旋转 45° 成菱形，仅露出朝右的四分之一象限，
--- 即得右指向的播放三角。triH 为三角高（px），宽自动为其一半。
---@param UI table urhox-libs/UI 命名空间
---@param color table RGBA 三角底色（一般取按钮文字色）
---@param triH number|nil 三角高度，默认 11
function AdRewards.PlayIcon(UI, color, triH)
    triH = math.max(8, tonumber(triH) or 11)
    local diagonal = triH
    local side = diagonal * 0.7071 -- 内接正方形边长：旋转后对角线 = triH
    return UI.Panel {
        width = diagonal / 2,
        height = diagonal,
        overflow = "hidden",
        flexShrink = 0,
        pointerEvents = "none", -- 不参与命中测试，保证点击落在父级 Button 上
        children = {
            UI.Panel {
                position = "absolute",
                width = side,
                height = side,
                left = -side / 2 - 0.1, -- 菱形中心贴容器左缘（微移 0.1 防顶点贴裁剪边出现锯齿线）
                top = diagonal / 2 - side / 2,
                rotate = 45,
                backgroundColor = color,
                pointerEvents = "none",
            },
        },
    }
end

--- 「看广告」CTA 组合按钮：矢量播放三角 + 文案，颜色随变体（primary 白 / secondary 深）。
--- 用 children 组合替代纯 text 渲染，文字配色不随主题状态切换，因此禁用态在此手动降灰。
---@param ctx table 含 UI/COLORS 的上下文
---@param options table { text, variant, onClick, disabled, width, flexGrow, flexBasis,
---                        height, fontSize, borderWidth, padding }
function AdRewards.CtaButton(ctx, options)
    local UI, COLORS = ctx.UI, ctx.COLORS
    options = options or {}
    local variant = options.variant or "primary"
    local fontSize = options.fontSize or 14
    local idleColor = (variant == "primary")
        and (COLORS.white or { 255, 255, 255, 255 })
        or (COLORS.text or { 30, 30, 30, 255 })
    local textColor = options.disabled and (COLORS.caption or idleColor) or idleColor
    local props = {
        variant = variant,
        flexGrow = options.flexGrow,
        flexBasis = options.flexBasis,
        height = options.height or 44,
        fontSize = fontSize,
        disabled = options.disabled,
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "center",
        gap = 6,
        padding = options.padding,
        onClick = options.onClick,
        children = {
            AdRewards.PlayIcon(UI, textColor, math.floor(fontSize * 0.95 + 0.5)),
            UI.Label {
                text = options.text or "",
                fontSize = fontSize,
                fontColor = textColor,
                maxLines = 1,
                pointerEvents = "none", -- 点击穿透到 Button 本体
            },
        },
    }
    if options.width ~= nil then props.width = options.width end
    if options.borderWidth ~= nil then props.borderWidth = options.borderWidth end
    return UI.Button(props)
end

--- 播放一条激励视频并在结束后按结果执行（本模块内防重入：任意入口播放期间其他入口点击无效）。
--- options = {
---   ctx       = 必需，含 CloseModal / SetNotice 的 UI 上下文；
---   onSuccess = fun()：完整观看后调用（在此提交奖励命令）；
---   onFailure = fun(msg)：未完整观看 / 暂不可用后调用（默认提示已统一弹出，一般用于恢复入口）。
--- }
function AdRewards.Play(options)
    options = options or {}
    if ui.adWatchBusy then return end
    ui.adWatchBusy = true
    local ctx = options.ctx

    -- 一次性完成状态：正常回调 / 同步拒绝 / 异常回调共用，避免迟到回调重复发奖或卡锁
    local completed = false
    local function finish(result)
        if completed then return end
        completed = true
        ui.adWatchBusy = false
        if result and result.success == true then
            if options.onSuccess then options.onSuccess() end
            return
        end
        -- 失败不惩罚玩家：不发奖励、不动资源，仅给出可行动提示
        if ctx and ctx.SetNotice then ctx.SetNotice("广告未完整观看，请稍后重试") end
        if options.onFailure then
            local okCall, errCall = pcall(options.onFailure, result and result.msg or "广告暂不可用")
            if not okCall then print("[AdRewards] onFailure 异常：" .. tostring(errCall)) end
        end
    end

    -- 先关当前弹窗给 FakeAd 让出渲染层级；结束后由 onSuccess/onFailure 决定重开与否
    if ctx and ctx.CloseModal then ctx.CloseModal() end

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

--- 当前广告券数量（只读，随 GetAdRewardInfo 返回）。
function AdRewards.GetTicketCount(ctx)
    local sim = ctx and ctx.simulation
    if not sim or type(sim.GetAdRewardInfo) ~= "function" then return 0 end
    local ok, info = pcall(function() return sim:GetAdRewardInfo() end)
    if not ok or not info then return 0 end
    return math.max(0, math.floor(tonumber(info.adTickets) or 0))
end

--- 带「广告券直通」检查的广告播放入口（奖励型广告统一走这里）：
---   持有广告券 >0 张 → 先弹确认窗：[使用广告券] 消耗 1 张直接发奖（UseAdTicket 命令）/ [看广告] 正常播放；
---   无券 → 直接 Play。确认窗关闭（×/空白）视为放弃，恢复原入口弹窗。
---@class AdRewardsPlayOptions
---@field ctx table 必需，含 OpenModal / CloseModal / RunCommand / SetNotice 的 UI 上下文
---@field ticketKind string "speed"|"cash"|"starlight"|"cosmetic"（UseAdTicket 的奖励类型）
---@field ticketTargetType string|nil speed 类目标类型（同 WatchAdCompleteTask）
---@field ticketTargetId string|nil speed 类目标 ID
---@field rewardText string|nil 确认窗中展示的奖励描述（如「立即完成《xxx》」/「星光 +3」）
---@field onTicketUsed fun()|nil 券结算成功后恢复（复位入口锁 + 刷新；成功飘字由领域层 notice 承担）
---@field onSuccess fun()|nil 同 Play：完整观看后调用（在此提交奖励命令）
---@field onFailure fun(msg: string)|nil 同 Play：未完整观看 / 放弃确认 / 券提交失败时恢复入口
---@param options AdRewardsPlayOptions
function AdRewards.PlayWithTicketCheck(options)
    options = options or {}
    local ctx = options.ctx
    local ticketCount = AdRewards.GetTicketCount(ctx)
    -- 无券或缺少弹窗宿主能力时退化为普通广告流程
    if ticketCount <= 0 or not ctx or type(ctx.OpenModal) ~= "function"
        or type(ctx.UI) ~= "table" or type(ctx.COLORS) ~= "table" then
        AdRewards.Play(options)
        return
    end

    local UI, COLORS = ctx.UI, ctx.COLORS
    -- 确认窗共享状态：settled=已按某条路径收尾（按钮回调与 onDismiss 互斥，避免双触发恢复逻辑）
    local confirmState = { submitting = false, settled = false }
    local function finishConfirm()
        confirmState.settled = true
        if ctx.SuppressModalDismiss then ctx.SuppressModalDismiss() end
    end

    ctx.OpenModal({
        key = "ad_ticket_confirm",
        title = "使用广告券",
        modalSize = "sm",
        showCloseButton = true,
        onDismiss = function()
            if confirmState.settled then return end
            confirmState.settled = true
            -- 玩家放弃确认：恢复原入口弹窗（无失败提示）
            if options.onFailure then
                pcall(options.onFailure, "cancelled")
            end
        end,
        body = function()
            return UI.Panel {
                gap = 10,
                children = {
                    UI.Label {
                        text = string.format("检测到广告券 ×%d", ticketCount),
                        fontSize = 15,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                    },
                    UI.Label {
                        text = "是否消耗 1 张广告券，跳过广告直接获得奖励？",
                        fontSize = 13,
                        fontColor = COLORS.muted or COLORS.caption,
                        whiteSpace = "normal",
                    },
                    UI.Label {
                        text = "本次奖励：" .. tostring(options.rewardText or "本次广告奖励"),
                        fontSize = 13,
                        fontWeight = "bold",
                        fontColor = COLORS.primary,
                        whiteSpace = "normal",
                    },
                },
            }
        end,
        footer = function(close)
            return UI.Panel {
                flexDirection = "row",
                gap = 8,
                children = {
                    UI.Button {
                        text = "看广告",
                        variant = "secondary",
                        flexGrow = 1,
                        height = 44,
                        fontSize = 13,
                        onClick = function()
                            if confirmState.settled then return end
                            finishConfirm()
                            close()
                            AdRewards.Play(options)
                        end,
                    },
                    UI.Button {
                        text = string.format("使用广告券（%d）", ticketCount),
                        variant = "primary",
                        flexGrow = 1,
                        height = 44,
                        fontSize = 13,
                        disabled = confirmState.submitting,
                        onClick = function()
                            if confirmState.submitting or confirmState.settled then return end
                            confirmState.submitting = true
                            Shared.SubmitCommand(ctx, "UseAdTicket", {
                                kind = options.ticketKind,
                                targetType = options.ticketTargetType,
                                targetId = options.ticketTargetId,
                            }, function(success)
                                confirmState.submitting = false
                                if confirmState.settled then return end
                                finishConfirm()
                                close()
                                if success then
                                    if options.onTicketUsed then pcall(options.onTicketUsed) end
                                else
                                    -- 失败原因已由会话层统一提示，这里恢复原入口
                                    if options.onFailure then
                                        pcall(options.onFailure, "广告券使用失败")
                                    end
                                end
                            end)
                        end,
                    },
                },
            }
        end,
    })
end

return AdRewards
