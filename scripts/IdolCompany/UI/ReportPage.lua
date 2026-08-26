--[[
  ReportPage.lua — registers into M2Pages table
]]

return function(M2Pages)
local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local ui = Shared.ui
local FormatNumber = Shared.FormatNumber
local FormLabel = Shared.FormLabel
local PrepAvg = Shared.PrepAvg
local TraitText = Shared.TraitText
local EqualParts = Shared.EqualParts
local PartsSum = Shared.PartsSum
local Chip = Shared.Chip
local Hero = Shared.Hero
local CtaButton = Shared.CtaButton
local GhostButton = Shared.GhostButton
local ProgressRow = Shared.ProgressRow
local UI_Footer = Shared.UI_Footer
local GetGroup = Shared.GetGroup
local MemberNames = Shared.MemberNames
local ReleaseStatusChip = Shared.ReleaseStatusChip

function M2Pages.BuildReport(ctx)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    local report = sim:GetReport()
    local items = report.items or {}
    local summary = report.summary or {}
    local badges = sim:GetHudBadges()
    local contention = sim:GetContentionStatus()
    -- 公司等级 / 本周评级摘要
    local growth = sim.GetCompanyGrowth and sim:GetCompanyGrowth() or nil
    local rating = sim.GetCompanyRating and sim:GetCompanyRating() or nil
    local ratingDef = rating and rating.ratingDef or nil

    local children = {
        UI.Panel {
            padding = 12, gap = 6,
            backgroundColor = COLORS.hero, borderRadius = 16,
            children = {
                UI.Label {
                    text = string.format("回归期 %d · 筹备 %d · 待录 demo %d",
                        summary.activePromo or 0, summary.activePrep or 0,
                        badges.demoReady or 0),
                    fontSize = 12, fontWeight = "bold", fontColor = COLORS.white, whiteSpace = "normal",
                },
                UI.Label {
                    text = string.format("组合 %d · 日薪 %s · 资金 %s",
                        summary.groupCount or 0,
                        FormatNumber(summary.dailyPayroll or 0),
                        FormatNumber(summary.cash or 0)),
                    fontSize = 11, fontColor = COLORS.heroSub, whiteSpace = "normal",
                },
                growth and UI.Label {
                    text = string.format("公司 Lv.%d · 本周评级【%s】%s",
                        growth.level or 1,
                        ratingDef and ratingDef.label or "铜牌公司",
                        (rating and rating.history and #rating.history > 0)
                            and string.format(" · 周评分 %s", FormatNumber(rating.weeklyScore or 0)) or ""),
                    fontSize = 11, fontWeight = "bold",
                    fontColor = ratingDef and ratingDef.color or COLORS.heroSub,
                    whiteSpace = "normal",
                } or nil,
                UI.Label {
                    text = contention.message or "",
                    fontSize = 11, fontColor = (contention.pressure or 0) >= 2 and COLORS.primary or COLORS.mint,
                    whiteSpace = "normal",
                },
            },
        },
    }

    if #items == 0 then
        table.insert(children, UI.Label { text = "暂无进行中的筹备/回归。", fontSize = 12, fontColor = COLORS.caption })
    else
        for _, item in ipairs(items) do
            if item.preparing then
                table.insert(children, UI.Panel {
                    padding = 12, gap = 6,
                    backgroundColor = COLORS.surface, borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                    children = {
                        UI.Label {
                            text = "筹备中 · 《" .. item.title .. "》" .. (item.groupName ~= "" and (" · " .. item.groupName) or ""),
                            fontSize = 13, fontWeight = "bold", fontColor = COLORS.lemonText, whiteSpace = "normal",
                        },
                        UI.Label {
                            text = string.format("唱 %.0f · 舞 %.0f · 主打 MV", item.prepVocal or 0, item.prepDance or 0),
                            fontSize = 11, fontColor = COLORS.text,
                        },
                        GhostButton(UI, "打开组合详情", function()
                            ui.selectedGroupId = item.groupId
                            ui.groupsView = "detail"
                            if ctx.SelectPage then ctx.SelectPage("groups") end
                        end),
                    },
                })
            else
                table.insert(children, UI.Panel {
                    padding = 12, gap = 6,
                    backgroundColor = COLORS.surface, borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                    children = {
                        UI.Label {
                            text = (item.endingSoon and "将结束 · " or "回归期 · ") .. "《" .. item.title .. "》"
                                .. (item.groupName ~= "" and (" · " .. item.groupName) or ""),
                            fontSize = 13, fontWeight = "bold", fontColor = COLORS.primaryPressed, whiteSpace = "normal",
                        },
                        UI.Label {
                            text = "销量 " .. FormatNumber(item.sales) .. " · 收入 " .. FormatNumber(item.revenue),
                            fontSize = 11, fontColor = COLORS.text, whiteSpace = "normal",
                        },
                        UI.Label {
                            id = "report_remain_" .. tostring(item.releaseId or item.title or ""),
                            text = string.format("回归中 · 剩余 %s",
                                Time.FormatDuration(item.remainSeconds or 0)),
                            fontSize = 10, fontColor = COLORS.caption, whiteSpace = "normal",
                        },
                        -- 回归期节目表（打歌/综艺/电台）：待办 / 已报名 / 下一档
                        UI.Label {
                            text = string.format("舞台轨  打歌 %d · 一位 %d · 待办 %d · 已报名 %d",
                                item.sessions or 0, item.numberOnes or 0,
                                item.pendingShows or 0, item.bookedShows or 0),
                            fontSize = 10, fontColor = COLORS.text, whiteSpace = "normal",
                        },
                        item.nextShowName and UI.Label {
                            text = "下一档：" .. item.nextShowName
                                .. (item.nextShowAt and (" · " .. Time.FormatClock(item.nextShowAt)) or ""),
                            fontSize = 10, fontColor = COLORS.mintText, whiteSpace = "normal",
                        } or nil,
                        UI.Panel {
                            flexDirection = "row", gap = 6,
                            children = {
                                GhostButton(UI, "去活动页", function()
                                    if ctx.SelectPage then ctx.SelectPage("rank") end
                                end),
                            },
                        },
                    },
                })
            end
        end
    end

    -- 回归档案已下线：历次发行结算报告不再展示（数据保留，排行榜/评级仍依赖 summary）

    -- 调试入口：测试期本地与联机会话均可执行
    table.insert(children, UI.Label { text = " ", fontSize = 8 })
        table.insert(children, GhostButton(UI, ui.debugOpen and "收起调试" or "调试入口", function()
            ui.debugOpen = not ui.debugOpen
            if ctx.Rebuild then ctx.Rebuild() end
        end))
        if ui.debugOpen then
            table.insert(children, UI.Panel {
                padding = 10, gap = 6,
                backgroundColor = { 40, 40, 40, 255 },
                borderColor = COLORS.line, borderWidth = 1, borderRadius = 12,
                children = {
                    UI.Label { text = "DEBUG · 测试期可用", fontSize = 10, fontColor = COLORS.primary },
                    UI.Button { text = "一键满级", variant = "primary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugMaxEverything", {}) end },
                    UI.Button { text = "一键建团", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugEnsureGroup", {}) end },
                    UI.Button { text = "筹备 +40", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugAddPrep", { amount = 40 }) end },
                    UI.Button { text = "完成专辑制作", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugFinishAlbum", {}) end },
                    UI.Button { text = "完成MV拍摄", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugFinishMusicVideo", {}) end },
                    UI.Button { text = "跳过歌曲制作", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugFinishSongProduction", {}) end },
                    UI.Button { text = "跳过训练", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugSkipTraining", {}) end },
                    UI.Button { text = "资金 +100万", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugAddCash", { amount = 1000000 }) end },
                    UI.Button { text = "装修礼包 +1", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugAddDecorGift", { count = 1 }) end },
                    UI.Button { text = "加速券 +999", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("DebugAddSpeedUpItems", { count = 999 }) end },
                    UI.Button { text = "倍速 ×60", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("SetDebugSpeed", { mul = 60 }) end },
                    UI.Button { text = "恢复 1×", variant = "secondary", height = 36, fontSize = 11, borderWidth = 0, onClick = function() run("SetDebugSpeed", { mul = 1 }) end },
                },
            })
        end
    return children
end

end
