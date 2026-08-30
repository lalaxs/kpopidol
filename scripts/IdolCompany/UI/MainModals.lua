-- 主界面弹窗（拆分自 main.lua，工厂注入共享依赖）
local Shared = require("IdolCompany.UI.Shared")
local MainConstants = require("IdolCompany.UI.MainConstants")
local DecorService = require("IdolCompany.Domain.DecorService")
local AvatarPortrait = require("IdolCompany.AvatarPortrait")
local PlayerProfile = require("IdolCompany.Persistence.PlayerProfile")
local AdRewards = require("IdolCompany.UI.AdRewards")

local MainModals = {}

--- 创建弹窗工厂。ctx: UI/COLORS/PANEL_SHADOW/GetSimulation/GetPlayerProfile/GetSessionReplacedMessage/
---     OpenModal/CloseModal/RefreshModal/RunCommand/EnableDragScroll/FormatNumber/RestartWithClearedSave
function MainModals.Create(ctx)
    local UI = ctx.UI
    local COLORS = ctx.COLORS
    local PANEL_SHADOW = ctx.PANEL_SHADOW
    local RESOURCE_DESCRIPTIONS = MainConstants.RESOURCE_DESCRIPTIONS
    local function GetSim() return ctx.GetSimulation() end
    local function GetProfile() return ctx.GetPlayerProfile() end

local function OpenDecorBonusModal(roomId)
    local totals = DecorService.GetRoomBonuses(GetSim().state, roomId)
    local entries = DecorService.GetRoomDecorList(GetSim().state, roomId)
    local totalRows = {}
    local totalDefs = {
        { key = "train", label = "训练收益", suffix = "%" },
        { key = "teach", label = "教学收益", suffix = "%" },
        { key = "recover", label = "恢复效率", suffix = "%" },
        { key = "quality", label = "录音品质", suffix = "%" },
        { key = "inspiration", label = "灵感产出", suffix = "/小时" },
    }
    for _, def in ipairs(totalDefs) do
        local value = totals[def.key] or 0
        if value > 0 then
            local text
            if def.key == "inspiration" then
                text = string.format("%s  +%.1f%s", def.label, value, def.suffix)
            else
                text = string.format("%s  +%d%s", def.label, math.floor(value * 100 + 0.5), def.suffix)
            end
            table.insert(totalRows, UI.Panel {
                flexDirection = "row", alignItems = "center", justifyContent = "space-between",
                height = 40, padding = { 0, 10 },
                backgroundColor = COLORS.surface,
                borderColor = COLORS.line, borderWidth = 1,
                children = {
                    UI.Label { text = def.label, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                    UI.Label { text = text:match("%+.+$") or text, fontSize = 15, fontWeight = "bold", fontColor = COLORS.primary, maxLines = 1 },
                },
            })
        end
    end
    if #totalRows == 0 then
        table.insert(totalRows, UI.Label {
            text = "暂无装修增益", fontSize = 14, fontColor = COLORS.caption, textAlign = "center", width = "100%",
        })
    end

    local itemRows = {}
    for _, entry in ipairs(entries) do
        local item = entry.item
        local factor = item.roomFit == roomId and 1 or 0.5
        local bonus = item.bonus or {}
        local amount
        if bonus.kind == "inspiration" then
            amount = string.format("+%.1f 灵感产出/小时", (bonus.rate or 0) * factor)
        else
            amount = string.format("+%d%% %s", math.floor((bonus.pct or 0) * factor * 100 + 0.5),
                DecorService.BonusText(item):match("%% (.+)$") or "增益")
        end
        table.insert(itemRows, UI.Panel {
            flexDirection = "row", alignItems = "center", justifyContent = "space-between", gap = 10,
            height = 46, padding = { 0, 12 },
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1,
            children = {
                UI.Label {
                    text = item.label, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text,
                    flexGrow = 1, flexBasis = 0, flexShrink = 1, maxLines = 1,
                },
                UI.Label {
                    text = amount, fontSize = 14, fontWeight = "bold", fontColor = COLORS.mintText,
                    flexShrink = 0, maxLines = 1,
                },
            },
        })
    end

    local screenHeight = (UI.GetHeight and UI.GetHeight()) or 800
    local modalBodyHeight = math.max(320, math.floor(screenHeight * 0.82) - 92)
    ctx.OpenModal({
        key = "decor_bonus_" .. tostring(roomId),
        title = "装修增益",
        modalSize = "fullscreen",
        contentPadding = 16,
        contentGap = 0,
        body = function()
            return UI.Panel {
                width = "100%",
                height = modalBodyHeight,
                flexDirection = "column",
                children = {
                    UI.Label {
                        text = "总增益",
                        fontSize = 16,
                        fontWeight = "bold",
                        fontColor = COLORS.dark,
                        marginBottom = 8,
                    },
                    ctx.EnableDragScroll(UI.ScrollView {
                        width = "100%",
                        flexGrow = 1,
                        flexBasis = 0,
                        flexShrink = 1,
                        scrollX = false,
                        scrollY = true,
                        showScrollbar = true,
                        scrollbarInteractive = true,
                        bounces = true,
                        padding = { 0, 0, 8, 0 },
                        gap = 8,
                        children = (function()
                            local rows = {}
                            for _, row in ipairs(totalRows) do table.insert(rows, row) end
                            if #itemRows > 0 then
                                table.insert(rows, UI.Label {
                                    text = "装修明细",
                                    fontSize = 15,
                                    fontWeight = "bold",
                                    fontColor = COLORS.dark,
                                    marginTop = 8,
                                    marginBottom = 2,
                                })
                                for _, row in ipairs(itemRows) do table.insert(rows, row) end
                            end
                            return rows
                        end)(),
                    }),
                },
            }
        end,
    })
end

--- 装修礼包领取弹窗：展示随机下发的家具（或全部集齐后的资金兜底）
--- result: { kind = "decor", itemId, label, zone, roomFit } | { kind = "cash", amount }
local function OpenDecorGiftModal(result)
    result = result or {}
    local Catalogs = require("IdolCompany.Data.Catalogs")
    local DecorPreview = require("IdolCompany.UI.DecorPreview")
    local isDecor = result.kind == "decor"
    local item = isDecor and Catalogs.DecorItem(result.itemId) or nil
    if isDecor and not item then isDecor = false end
    local bonusText = item and DecorService.BonusText(item) or ""
    local zoneLabel = item and (DecorService.ZONE_LABELS[item.zone] or "") or ""
    local roomLabel = item and DecorService.RoomFitLabel(item) or ""

    local function Chip(text)
        return UI.Panel {
            flexDirection = "row", alignItems = "center",
            height = 26, padding = { 0, 12 },
            borderRadius = 999,
            backgroundColor = COLORS.surface,
            borderColor = COLORS.line, borderWidth = 1,
            children = {
                UI.Label { text = text, fontSize = 11, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
            },
        }
    end

    ctx.OpenModal({
        key = "decor_gift",
        title = "装修礼包",
        modalSize = "md",
        contentPadding = 20,
        body = function()
            if isDecor then
                return UI.Panel {
                    alignItems = "center",
                    gap = 12,
                    children = {
                        -- 家具预览图：与装修模式列表卡片同款程序化绘制
                        UI.Panel {
                            width = 116, height = 116,
                            borderRadius = 14,
                            backgroundColor = { 248, 246, 250, 255 },
                            borderColor = COLORS.line, borderWidth = 1,
                            overflow = "hidden",
                            children = {
                                DecorPreview({ itemId = item.id, width = "100%", height = "100%", padding = 10 }),
                            },
                        },
                        UI.Label { text = "经纪人送来了新家具", fontSize = 13, fontColor = COLORS.caption },
                        UI.Label {
                            text = item.label,
                            fontSize = 22, fontWeight = "bold", fontColor = COLORS.text,
                            textAlign = "center",
                        },
                        UI.Panel {
                            flexDirection = "row", alignItems = "center", justifyContent = "center",
                            gap = 8, flexWrap = "wrap",
                            children = {
                                Chip(zoneLabel),
                                Chip(roomLabel),
                                Chip(bonusText),
                            },
                        },
                        UI.Label {
                            text = "已放入仓库，可在" .. roomLabel .. "装修时布置",
                            fontSize = 12, fontColor = COLORS.caption, textAlign = "center",
                        },
                    },
                }
            end
            -- 家具已集齐：资金兜底
            local amount = math.max(0, math.floor(tonumber(result.amount) or 0))
            return UI.Panel {
                alignItems = "center",
                gap = 12,
                children = {
                    UI.Label { text = "💰", fontSize = 46 },
                    UI.Label { text = "家具已全部集齐", fontSize = 13, fontColor = COLORS.caption },
                    UI.Label {
                        text = "+" .. tostring(amount) .. " 资金",
                        fontSize = 24, fontWeight = "bold", fontColor = COLORS.primary,
                        textAlign = "center",
                    },
                    UI.Label {
                        text = "装修礼包转化为资金奖励，已存入公司账户",
                        fontSize = 12, fontColor = COLORS.caption, textAlign = "center",
                    },
                },
            }
        end,
        footer = function(close)
            return UI.Button {
                text = "太棒了",
                variant = "primary",
                width = "100%",
                height = 48,
                fontSize = 15,
                borderWidth = 0,
                onClick = close,
            }
        end,
    })
end

local function OpenResourceModal(resourceKey)
    local def = RESOURCE_DESCRIPTIONS[resourceKey] or RESOURCE_DESCRIPTIONS.cash

    local body = function()
        local resources = GetSim():GetResources() or {}
        local valueText = (resourceKey == "cash" and ctx.FormatNumber(resources.cash or 0))
            or (resourceKey == "fans" and ctx.FormatNumber(resources.fans or 0))
            or (resourceKey == "inspiration" and ctx.FormatNumber(resources.inspiration or 0))
            or ctx.FormatNumber(resources.starlight or 0)
        -- 获取途径：每个来源一行独立卡片（文本居中，无描边，中性灰底）
        local rows = {}
        for _, src in ipairs(def.sources or {}) do
            table.insert(rows, UI.Panel {
                padding = { 14, 16 },
                borderRadius = 16,
                backgroundColor = COLORS.disabled,
                children = {
                    UI.Label { text = src, fontSize = 15, fontColor = COLORS.text, textAlign = "center", maxLines = 1 },
                },
            })
        end

        return UI.Panel {
            gap = 14,
            children = {
                -- 信息卡：资源名（左）+ 当前值（右）+ 描述（白底 + 细边框 + 轻阴影）
                UI.Panel {
                    padding = 18,
                    gap = 10,
                    borderRadius = 18,
                    backgroundColor = COLORS.surface,
                    borderColor = COLORS.line,
                    borderWidth = 1,
                    boxShadow = PANEL_SHADOW,
                    children = {
                        UI.Panel {
                            flexDirection = "row",
                            alignItems = "center",
                            justifyContent = "space-between",
                            gap = 12,
                            children = {
                                UI.Label { text = def.title, fontSize = 18, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                                UI.Label { text = valueText, fontSize = 34, fontWeight = "bold", fontColor = COLORS.primary, maxLines = 1 },
                            },
                        },
                        UI.Panel { height = 1, backgroundColor = COLORS.line },
                        UI.Label { text = def.desc, fontSize = 12, fontColor = COLORS.muted, whiteSpace = "normal" },
                    },
                },
                UI.Label { text = "获取途径", fontSize = 15, fontWeight = "bold", fontColor = COLORS.text },
                table.unpack(rows),
            },
        }
    end

    -- 看广告获得资源（激励视频完整观看后由 WatchAdGain* 命令记账；弹窗在播放前已关，结束后按结果重开）
    -- rewardText 非空时成功后飘字提示具体收益
    local function SubmitWatchAdGain(command, rewardText, onDone)
        Shared.SubmitCommand(ctx, command, {}, function(success)
            if success and rewardText and ctx.SetNotice then
                ctx.SetNotice(rewardText, "success")
            end
            if onDone then onDone(success) end
        end)
    end

    local footer
    if resourceKey == "starlight" then
        footer = function(close)
                local info = GetSim():GetStarLightInfo() or {}
                local resourcesNow = GetSim():GetResources() or {}
                local exchange = info.exchange or {}
                local perUse = math.max(1, tonumber(exchange.perUse) or 1)
                local cashCost = math.max(1, tonumber(exchange.cashCost) or 10000)
                local remaining = math.max(0, tonumber(exchange.remaining) or 0)
                local cash = math.max(0, tonumber(resourcesNow.cash) or 0)
                local submitting = false
                local adSubmitting = false

                -- 看广告获得星光：播放前弹窗已由 AdRewards.Play 关闭，结束后统一重开展示新余额
                local function ReopenResource()
                    OpenResourceModal(resourceKey)
                end
                local adInfo = GetSim().GetAdRewardInfo and GetSim():GetAdRewardInfo() or nil
                local starGain = adInfo and math.max(1, tonumber(adInfo.starlightGain) or 3) or 3

            return UI.Panel {
                gap = 8,
                children = {
                    UI.Label {
                        text = string.format("消耗 %s 资金 = %d 星光（每日限5次）", ctx.FormatNumber(cashCost), perUse),
                        fontSize = 12,
                        fontWeight = "bold",
                        fontColor = COLORS.lemonText,
                        textAlign = "center",
                        width = "100%",
                        maxLines = 1,
                    },
                    UI.Button {
                        text = "兑换星光",
                        variant = "primary",
                        width = "100%",
                        height = 48,
                        fontSize = 15,
                        borderWidth = 0,
                        disabled = remaining <= 0 or cash < cashCost,
                        onClick = function()
                            if submitting then return end
                            submitting = Shared.SubmitCommand(ctx, "ExchangeStarlight", { count = 1 }, function(success)
                                submitting = false
                                if success then
                                    if ctx.RefreshModal then ctx.RefreshModal() end
                                end
                            end)
                        end,
                    },
                    AdRewards.CtaButton(ctx, {
                        text = AdRewards.IsBusy() and "广告播放中…" or string.format("看广告 · 星光 +%d", starGain),
                        variant = "primary",
                        width = "100%",
                        height = 44,
                        fontSize = 14,
                        borderWidth = 0,
                        disabled = adSubmitting,
                        onClick = function()
                            if adSubmitting then return end
                            adSubmitting = true
                            AdRewards.PlayWithTicketCheck({
                                ctx = ctx,
                                ticketKind = "starlight",
                                rewardText = string.format("星光 +%d", starGain),
                                onTicketUsed = function()
                                    adSubmitting = false
                                    if ctx.SetNotice then
                                        ctx.SetNotice(string.format("广告券奖励：星光 +%d", starGain), "success")
                                    end
                                    ReopenResource()
                                end,
                                onSuccess = function()
                                    SubmitWatchAdGain("WatchAdGainStarlight",
                                        string.format("看广告奖励：星光 +%d", starGain),
                                        ReopenResource)
                                end,
                                onFailure = function()
                                    adSubmitting = false
                                    ReopenResource()
                                end,
                            })
                        end,
                    }),
                },
            }
        end
    elseif resourceKey == "cash" then
        -- 资金弹窗：底部「看广告获得资金」直通入口（原弹窗无 footer，补充单一 CTA）
        footer = function(_close)
            local info = GetSim().GetAdRewardInfo and GetSim():GetAdRewardInfo() or nil
            local cashGain = info and math.max(1, tonumber(info.cashGain) or 10000) or 10000
            local adSubmitting = false

            local function ReopenResource()
                OpenResourceModal(resourceKey)
            end

            return UI.Panel {
                gap = 8,
                children = {
                    AdRewards.CtaButton(ctx, {
                        text = AdRewards.IsBusy() and "广告播放中…" or string.format("看广告 · 资金 +%s", ctx.FormatNumber(cashGain)),
                        variant = "primary",
                        width = "100%",
                        height = 48,
                        fontSize = 15,
                        borderWidth = 0,
                        disabled = adSubmitting,
                        onClick = function()
                            if adSubmitting then return end
                            adSubmitting = true
                            AdRewards.PlayWithTicketCheck({
                                ctx = ctx,
                                ticketKind = "cash",
                                rewardText = string.format("资金 +%s", ctx.FormatNumber(cashGain)),
                                onTicketUsed = function()
                                    adSubmitting = false
                                    if ctx.SetNotice then
                                        ctx.SetNotice(string.format("广告券奖励：资金 +%s", ctx.FormatNumber(cashGain)), "success")
                                    end
                                    ReopenResource()
                                end,
                                onSuccess = function()
                                    SubmitWatchAdGain("WatchAdGainCash",
                                        string.format("看广告奖励：资金 +%s", ctx.FormatNumber(cashGain)),
                                        ReopenResource)
                                end,
                                onFailure = function()
                                    adSubmitting = false
                                    ReopenResource()
                                end,
                            })
                        end,
                    }),
                },
            }
        end
    end

    ctx.OpenModal({
        key = "resource_" .. resourceKey,
        title = def.title,
        modalSize = "fullscreen",
        titleFontSize = 20,
        contentPadding = 20,
        contentGap = 12,
        body = body,
        footer = footer,
    })
end

local function BuildSessionReplacedUI()
    uiRoot_ = UI.Panel {
        width = "100%",
        height = "100%",
        backgroundColor = { 0, 0, 0, 255 },
        pointerEvents = "box-only",
        onPointerDown = function() end,
        onPointerUp = function() end,
        onClick = function() end,
        justifyContent = "center",
        alignItems = "center",
        padding = 32,
        children = {
            UI.Panel {
                width = "100%",
                maxWidth = 360,
                alignItems = "center",
                gap = 14,
                pointerEvents = "none",
                children = {
                    UI.Label {
                        text = "账号已在其他设备登录",
                        fontSize = 24,
                        fontWeight = "bold",
                        fontColor = { 255, 255, 255, 255 },
                        textAlign = "center",
                    },
                    UI.Label {
                        text = ctx.GetSessionReplacedMessage() or "当前会话已退出，无法继续进行游戏操作。",
                        fontSize = 15,
                        fontColor = { 210, 210, 210, 255 },
                        textAlign = "center",
                        whiteSpace = "normal",
                    },
                },
            },
        },
    }
    UI.SetRoot(uiRoot_, true)
end

local function OpenClearSaveConfirm()
    ctx.OpenModal({
        key = "clear_save_confirm",
        title = "清除存档",
        modalSize = "sm",
        showCloseButton = false,
        closeOnOverlay = false,
        body = function()
            return UI.Label {
                text = "是否确认清除存档？",
                fontSize = 14,
                fontWeight = "bold",
                fontColor = COLORS.text,
                whiteSpace = "normal",
            }
        end,
        footer = function(close)
            return UI.Panel {
                flexDirection = "row",
                gap = 10,
                children = {
                    UI.Button {
                        text = "取消",
                        variant = "secondary",
                        flexGrow = 1,
                        onClick = function() close() end,
                    },
                    UI.Button {
                        text = "确认清除",
                        variant = "error",
                        flexGrow = 1,
                        onClick = function()
                            close()
                            ctx.RestartWithClearedSave()
                        end,
                    },
                },
            }
        end,
    })
end

local function OpenSettingsPopup()
    local audioSettings = PlayerProfile.LoadAudioSettings()
    ctx.OpenModal({
        key = "settings",
        title = "音乐和音效",
        modalSize = "md",
        closeOnOverlay = false,
        body = function()
            return UI.Panel {
                gap = 18,
                children = {
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 12,
                        children = {
                            UI.Label { text = "音乐音量", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, width = 76 },
                            UI.Slider {
                                flexGrow = 1,
                                min = 0, max = 1, step = 0.01,
                                value = audioSettings.music,
                                onChange = function(_self, value)
                                    if audio then audio:SetMasterGain(SOUND_MASTER, value) end
                                    PlayerProfile.SaveAudioSettings({ music = value, sfx = audioSettings.sfx })
                                end,
                            },
                        },
                    },
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 12,
                        children = {
                            UI.Label { text = "音效音量", fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, flexShrink = 0, width = 76 },
                            UI.Slider {
                                flexGrow = 1,
                                min = 0, max = 1, step = 0.01,
                                value = audioSettings.sfx,
                                onChange = function(_self, value)
                                    if audio then audio:SetMasterGain(SOUND_EFFECT, value) end
                                    PlayerProfile.SaveAudioSettings({ music = audioSettings.music, sfx = value })
                                end,
                            },
                        },
                    },
                    UI.Panel {
                        gap = 8,
                        children = {
                            UI.Button {
                                text = "手动存档",
                                variant = "primary",
                                width = "100%",
                                height = 48,
                                fontSize = 15,
                                onClick = function()
                                    if ctx.SaveGameProgress then
                                        ctx.SaveGameProgress(true)
                                    end
                                end,
                            },
                            UI.Label {
                                text = "立即将当前经营进度上传到云端，应对异常情况。",
                                fontSize = 11,
                                fontColor = COLORS.caption,
                                whiteSpace = "normal",
                                lineHeight = 1.4,
                                textAlign = "center",
                            },
                        },
                    },
                    UI.Button {
                        text = "清除存档",
                        variant = "error",
                        width = "100%",
                        onClick = function()
                            ctx.CloseModal()
                            OpenClearSaveConfirm()
                        end,
                    },
                },
            }
        end,
    })
end

OpenProfilePopup = function()
    local manager = GetProfile() and GetProfile().manager
    local company = GetProfile() and GetProfile().company
    local managerName = (manager and manager.name) or "经纪人"
    local companyName = (company and company.name) or "事务所"
    local appearance = (manager and manager.appearance) or nil
    -- 公司等级/经验/评级
    local Catalogs = require("IdolCompany.Data.Catalogs")
    local growth = GetSim().GetCompanyGrowth and GetSim():GetCompanyGrowth() or nil
    local level = growth and growth.level or 1
    local isMax = growth and growth.isMax or false
    local expNow = growth and growth.exp or 0
    local expNext = growth and growth.expToNext or 0
    local ratingId = growth and growth.rating or "none"
    ---@type table|nil
    local ratingDef = (Catalogs.RatingDef and ratingId ~= "none") and Catalogs.RatingDef(ratingId) or nil

    -- 评级徽章：金/银/铜胶囊；未上榜为灰色
    local function ratingBadge()
        if ratingId == "none" or not ratingDef then
            return UI.Panel {
                flexDirection = "row", alignItems = "center",
                height = 28, padding = { 0, 14 },
                borderRadius = 999,
                backgroundColor = COLORS.disabled,
                children = {
                    UI.Label { text = "未上榜", fontSize = 12, fontWeight = "bold", fontColor = COLORS.caption, maxLines = 1 },
                },
            }
        end
        return UI.Panel {
            flexDirection = "row", alignItems = "center",
            height = 28, padding = { 0, 14 },
            borderRadius = 999,
            backgroundColor = ratingDef.color,
            children = {
                UI.Label { text = ratingDef.label, fontSize = 12, fontWeight = "bold", fontColor = { 60, 40, 20, 255 }, maxLines = 1 },
            },
        }
    end

    ctx.OpenModal({
        key = "profile",
        title = "档案",
        modalSize = "fullscreen",
        titleFontSize = 20,
        contentPadding = 20,
        body = function()
            return UI.Panel {
                gap = 14,
                children = {
                    -- 经纪人卡（白底 + 细边框 + 轻阴影，头像居中）
                    UI.Panel {
                        gap = 12,
                        padding = 22,
                        alignItems = "center",
                        borderRadius = 18,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line,
                        borderWidth = 1,
                        boxShadow = PANEL_SHADOW,
                        children = {
                            AvatarPortrait {
                                appearance = appearance,
                                width = 108, height = 108,
                                maskColor = COLORS.surface,
                            },
                            UI.Panel {
                                alignItems = "center",
                                gap = 4,
                                children = {
                                    UI.Label { text = managerName, fontSize = 20, fontWeight = "bold", fontColor = COLORS.text },
                                    UI.Label { text = companyName, fontSize = 13, fontColor = COLORS.muted },
                                },
                            },
                        },
                    },
                    -- 公司成长卡（白底：等级 / 经验条 / 本周评级）
                    UI.Panel {
                        gap = 10,
                        padding = 16,
                        borderRadius = 18,
                        backgroundColor = COLORS.surface,
                        borderColor = COLORS.line,
                        borderWidth = 1,
                        boxShadow = PANEL_SHADOW,
                        children = {
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 10,
                                children = {
                                    UI.Label { text = "公司等级", fontSize = 14, fontWeight = "bold", fontColor = COLORS.muted, maxLines = 1 },
                                    UI.Label { text = "Lv." .. tostring(level), fontSize = 18, fontWeight = "bold", fontColor = COLORS.primary, maxLines = 1 },
                                },
                            },
                            UI.Panel { height = 1, backgroundColor = COLORS.line },
                            -- 经验行（与公司等级同格式：标签左 / 数值右，下方进度条）
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 10,
                                children = {
                                    UI.Label { text = "经验", fontSize = 14, fontWeight = "bold", fontColor = COLORS.muted, maxLines = 1 },
                                    UI.Label {
                                        text = isMax and "已满级" or string.format("%d / %d", expNow, expNext),
                                        fontSize = 18, fontWeight = "bold", fontColor = COLORS.primary, maxLines = 1,
                                    },
                                },
                            },
                            -- 经验进度条（Panel 嵌套自绘：浅灰底可见 + 粉色填充）
                            UI.Panel {
                                width = "100%",
                                height = 10,
                                borderRadius = 5,
                                backgroundColor = COLORS.disabled,
                                overflow = "hidden",
                                children = (function()
                                    local pct = growth and growth.pct or 0
                                    local fill = {}
                                    if pct > 0.001 then
                                        table.insert(fill, UI.Panel {
                                            width = string.format("%d%%", math.floor(pct * 100)),
                                            height = "100%",
                                            borderRadius = 5,
                                            backgroundColor = COLORS.primary,
                                        })
                                    end
                                    return fill
                                end)(),
                            },
                            UI.Panel { height = 1, backgroundColor = COLORS.line },
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 10,
                                children = {
                                    UI.Label { text = "本周评级", fontSize = 14, fontWeight = "bold", fontColor = COLORS.muted, maxLines = 1 },
                                    ratingBadge(),
                                },
                            },
                        },
                    },
                },
            }
        end,
        footer = function(close)
            return UI.Button {
                text = "设置",
                variant = "primary",
                width = "100%",
                height = 48,
                fontSize = 15,
                borderWidth = 0,
                onClick = function()
                    close()
                    OpenSettingsPopup()
                end,
            }
        end,
    })
end

    local M = {}
    M.OpenDecorBonusModal = OpenDecorBonusModal
    M.OpenDecorGiftModal = OpenDecorGiftModal
    M.OpenResourceModal = OpenResourceModal
    M.BuildSessionReplacedUI = BuildSessionReplacedUI
    M.OpenClearSaveConfirm = OpenClearSaveConfirm
    M.OpenSettingsPopup = OpenSettingsPopup
    M.OpenProfilePopup = OpenProfilePopup
    return M
end

return MainModals
