--[[
  SpeedUpModal.lua — 加速弹窗（加速券选择器）
  挂机任务（制作歌曲/制作专辑/房间训练/录音/拍摄MV）的「加速」按钮统一打开此弹窗：
  加速券以道具格子（图标 + 名字 + 数量）网格展示，点击累计选择，总时长允许超出剩余时间（超出部分不返还）。
]]

local Shared = require("IdolCompany.UI.Shared")
local Catalogs = require("IdolCompany.Data.Catalogs")
local Time = require("IdolCompany.Core.Time")
local MathUtil = require("IdolCompany.Core.MathUtil")

local ui = Shared.ui

---@param M2Pages table<string, function>
return function(M2Pages)
    local UI_Footer = Shared.UI_Footer

    -- 当前加速目标的只读进度信息（供弹窗主体与 main.RefreshModalLiveTexts 就地刷新）
    function M2Pages.GetSpeedUpProgress(ctx)
        local sim = ctx.simulation
        local target = ui.speedUpTarget
        if not target then return nil end
        local now = sim.state.now or 0
        local endsAt, totalSeconds, acceleratedSeconds, startedAt, title
        local id = target.id

        if target.type == "song_produce" then
            local song = sim.state.songs and sim.state.songs[id]
            if not song or song.state ~= "producing" or not song.produceEndsAt then return nil end
            endsAt = song.produceEndsAt
            local tier = Catalogs.PRODUCTION_TIERS[song.tier or 2]
            totalSeconds = song.produceTotalSeconds or ((tier and tier.hours or 3) * Time.HOUR)
            acceleratedSeconds = song.produceAcceleratedSeconds or 0
            startedAt = song.produceStartedAt or (endsAt - totalSeconds)
            title = "制作歌曲《" .. tostring(song.title or "未命名") .. "》"
        elseif target.type == "album_assemble" then
            local album = sim.state.albums and sim.state.albums[id]
            if not album or album.state ~= "assembling" or not album.assembleEndsAt then return nil end
            endsAt = album.assembleEndsAt
            totalSeconds = album.assembleTotalSeconds or math.max(1, (album.makeHours or 2) * Time.HOUR)
            acceleratedSeconds = album.assembleAcceleratedSeconds or 0
            startedAt = album.assembleStartedAt or (endsAt - totalSeconds)
            title = "制作专辑《" .. tostring(album.title or "未命名") .. "》"
        elseif target.type == "practice" then
            local schedule
            for _, s in ipairs(sim.state.schedules or {}) do
                if s.id == id then
                    schedule = s
                    break
                end
            end
            -- 同时支持房间训练与休息室休息
            if not schedule or (schedule.kind ~= "practice" and schedule.kind ~= "rest")
                or (tonumber(schedule.endsAt) or 0) <= now then
                return nil
            end
            endsAt = schedule.endsAt
            totalSeconds = schedule.totalSeconds or math.max(1, endsAt - (schedule.startedAt or now))
            acceleratedSeconds = schedule.acceleratedSeconds or 0
            startedAt = schedule.startedAt or (endsAt - totalSeconds)
            if schedule.kind == "rest" then
                title = "休息 · 恢复状态"
            else
                local practiceTarget = Catalogs.PRACTICE_TARGETS[schedule.target]
                title = "训练 · " .. ((practiceTarget and practiceTarget.label) or "练习")
            end
        elseif target.type == "recording" then
            local song = sim.state.songs and sim.state.songs[id]
            if not song or song.state ~= "recording" or not song.recordEndsAt then return nil end
            endsAt = song.recordEndsAt
            totalSeconds = song.recordTotalSeconds
                or ((song.recordStartedAt and math.max(1, song.recordEndsAt - song.recordStartedAt))
                    or (Catalogs.RECORDING.hours * Time.HOUR))
            acceleratedSeconds = song.recordAcceleratedSeconds or 0
            startedAt = song.recordStartedAt or (endsAt - totalSeconds)
            title = "录音《" .. tostring(song.title or "未命名") .. "》"
        elseif target.type == "mv_shooting" then
            local song = sim.state.songs and sim.state.songs[id]
            if not song or song.mvState ~= "shooting" or not song.mvEndsAt then return nil end
            endsAt = song.mvEndsAt
            totalSeconds = song.mvTotalSeconds
                or ((song.mvStartedAt and math.max(1, song.mvEndsAt - song.mvStartedAt))
                    or ((Catalogs.MV and Catalogs.MV.hours or 6) * Time.HOUR))
            acceleratedSeconds = song.mvAcceleratedSeconds or 0
            startedAt = song.mvStartedAt or (endsAt - totalSeconds)
            title = "拍摄 MV《" .. tostring(song.title or "未命名") .. "》"
        elseif target.type == "staff_train" then
            local staff = sim.state.staff and sim.state.staff[id]
            if not staff or not staff.trainEndsAt or (tonumber(staff.trainEndsAt) or 0) <= now then return nil end
            endsAt = staff.trainEndsAt
            local def = Catalogs.STAFF_TRAINING[staff.trainKind]
            totalSeconds = (def and def.hours or 2) * Time.HOUR
            acceleratedSeconds = staff.trainAcceleratedSeconds or 0
            startedAt = staff.trainStartedAt or (endsAt - totalSeconds)
            title = "培训 · " .. tostring(staff.name or "员工")
        elseif target.type == "room_upgrade" then
            local RoomService = require("IdolCompany.Domain.RoomService")
            local roomKey = RoomService.NormalizeRoomKey(id)
            local rooms = RoomService.NormalizeState(sim.state)
            local room = rooms and rooms[roomKey]
            if not room or not room.upgrade then return nil end
            local upgrade = room.upgrade
            if (tonumber(upgrade.endsAt) or 0) <= now then return nil end
            endsAt = upgrade.endsAt
            totalSeconds = upgrade.totalSeconds or math.max(1, endsAt - (upgrade.startedAt or now))
            acceleratedSeconds = upgrade.acceleratedSeconds or 0
            startedAt = upgrade.startedAt or (endsAt - totalSeconds)
            local info = RoomService.GetUpgradeInfo(sim, roomKey)
            title = string.format("升级%s · Lv.%d → Lv.%d",
                (info and info.label) or tostring(roomKey),
                RoomService.GetRoomLevel(sim.state, roomKey),
                upgrade.targetLevel)
        else
            return nil
        end

        local remain = math.max(0, endsAt - now)
        return {
            title = title,
            remaining = remain,
            total = totalSeconds,
            -- 进度 = 已消耗(含累计加速量) / 原始计划总时长
            progress = Shared.TaskProgress(startedAt, totalSeconds, acceleratedSeconds, now),
        }
    end

    -- 单选：一次只能选择一张加速券
    local function SelectedTotal()
        local def = ui.speedUpSelected and Catalogs.SPEED_UP_ITEMS[ui.speedUpSelected] or nil
        return def and def.seconds or 0
    end

    local function SelectedTexts()
        local def = ui.speedUpSelected and Catalogs.SPEED_UP_ITEMS[ui.speedUpSelected] or nil
        return def and string.format("%d分钟券", def.minutes) or ""
    end

    -- 加速券道具格子：固定尺寸（一排 4 个），券图标（上）+ 时长名（中，紧贴图标）
    -- 持有数量红点角标挂在格子右上角（无描边）；单选：点击选中 1 张，再点取消
    local function SpeedUpTile(ctx, UI, COLORS, def, owned, selected)
        local active = selected
        return UI.Panel {
            width = "23%",
            flexShrink = 0,
            height = 96,
            padding = { 6, 4 },
            gap = 5,
            alignItems = "center",
            justifyContent = "center",
            position = "relative",
            borderRadius = 14,
            borderWidth = active and 2 or 1,
            borderColor = active and COLORS.primary or COLORS.line,
            backgroundColor = active and (COLORS.chip or COLORS.surfacePink) or COLORS.surface,
            onClick = function()
                if ui.speedUpSelected == def.id then
                    ui.speedUpSelected = nil
                else
                    if owned <= 0 then
                        ctx.SetNotice("该加速券数量不足")
                        return
                    end
                    -- 允许券时长超出剩余时间：任务会立即完成，超出部分不返还
                    ui.speedUpSelected = def.id
                end
                if ctx.RefreshModal then ctx.RefreshModal() end
            end,
            children = {
                -- 持有数量：整个格子的右上角红点角标（无描边，0 张时也显示 0）
                UI.Badge {
                    content = owned,
                    variant = "error",
                    size = "sm",
                    position = "absolute",
                    right = -4,
                    top = -4,
                    borderWidth = 0,
                    showZero = true,
                },
                -- 券图标（上，放大）
                UI.Label {
                    text = def.icon or "🎟️",
                    fontSize = 32,
                    fontColor = COLORS.text,
                    textAlign = "center",
                    width = "100%",
                    maxLines = 1,
                },
                -- 时长名（紧贴图标下方，如「5分钟」）
                UI.Label {
                    text = string.format("%d分钟", def.minutes or 0),
                    fontSize = 13,
                    fontWeight = "bold",
                    fontColor = active and COLORS.primary or COLORS.text,
                    textAlign = "center",
                    width = "100%",
                    maxLines = 1,
                },
            },
        }
    end

    --- 打开加速弹窗：targetType 取值 song_produce / album_assemble / practice / recording / mv_shooting
    function M2Pages.OpenSpeedUp(ctx, targetType, targetId)
        local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
        local run = ctx.RunCommand
        ui.speedUpTarget = { type = targetType, id = targetId }
        ui.speedUpSelected = nil

        ctx.OpenModal({
            key = "speed_up",
            title = "加速",
            modalSize = "md",
            showCloseButton = false,
            body = function()
                local info = M2Pages.GetSpeedUpProgress(ctx)
                if not info then
                    return UI.Label {
                        text = "该任务已完成或不在进行中，无需加速。",
                        fontSize = 12, fontColor = COLORS.coral, whiteSpace = "normal",
                    }
                end
                local inventory = sim.GetSpeedUpInventory and sim:GetSpeedUpInventory() or {}
                local selectedTotal = SelectedTotal()
                local kids = {
                    -- 任务信息卡：任务名 + 剩余时间 + 进度条
                    UI.Panel {
                        padding = 12, gap = 8, borderRadius = 16,
                        backgroundColor = { 232, 226, 255, 255 },
                        children = {
                            UI.Label { text = info.title, fontSize = 13, fontWeight = "bold", fontColor = COLORS.lavenderText, maxLines = 1 },
                            UI.Label {
                                id = "speedup_remain",
                                text = "剩余 " .. Time.FormatDuration(info.remaining),
                                fontSize = 12, fontWeight = "bold", fontColor = COLORS.lavenderText,
                            },
                            UI.ProgressBar {
                                id = "speedup_bar",
                                value = info.progress, max = 1, height = 10,
                                variant = "primary", showLabel = false,
                                fillColor = COLORS.lavender, backgroundColor = COLORS.surface,
                                borderWidth = 0, borderRadius = 5,
                            },
                        },
                    },
                }

                -- 加速券道具：一排 4 个（固定尺寸，单选一张）
                local grid = {}
                for _, itemId in ipairs(Catalogs.SPEED_UP_ORDER) do
                    local def = Catalogs.SPEED_UP_ITEMS[itemId]
                    table.insert(grid, SpeedUpTile(ctx, UI, COLORS, def,
                        inventory[itemId] or 0,
                        ui.speedUpSelected == itemId))
                end
                table.insert(kids, UI.Panel {
                    flexDirection = "row",
                    gap = 6,
                    children = grid,
                })

                -- 已选汇总
                local summaryText
                if selectedTotal <= 0 then
                    summaryText = "尚未选择加速券"
                else
                    summaryText = "已选：" .. SelectedTexts() .. "（加速 " .. Time.FormatDuration(selectedTotal) .. "）"
                    if selectedTotal > info.remaining then
                        summaryText = summaryText .. " · 超出剩余时间，将立即完成，超出部分不返还"
                    end
                end
                table.insert(kids, UI.Label {
                    text = summaryText, fontSize = 12, fontWeight = "bold",
                    fontColor = selectedTotal > 0 and COLORS.mintText or COLORS.caption,
                    whiteSpace = "normal",
                })

                return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 10, children = kids }
            end,
            footer = function(close)
                local submitting = false
                -- 关闭走右上角 X，footer 只保留主操作按钮
                return UI_Footer(ctx, {
                    {
                        text = "使用加速券",
                        variant = "primary",
                        disabled = SelectedTotal() <= 0,
                        onClick = function()
                            if submitting then return end
                            local target = ui.speedUpTarget
                            if not target then return end
                            -- 单选：一次只用一张券
                            local items = {}
                            if ui.speedUpSelected then
                                items[ui.speedUpSelected] = 1
                            end
                            -- 在线模式：run 返回 true 仅代表已提交，须等真实结果（回调）后再关闭弹窗
                            submitting = Shared.SubmitCommand(ctx, "UseSpeedUpItems", {
                                targetType = target.type,
                                targetId = target.id,
                                items = items,
                            }, function(success)
                                submitting = false
                                if success then
                                    close()
                                    if ctx.Rebuild then ctx.Rebuild() end
                                end
                            end)
                        end,
                    },
                })
            end,
        })
    end
end
