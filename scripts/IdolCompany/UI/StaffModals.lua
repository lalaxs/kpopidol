local StaffModals = {}

function StaffModals.OpenTrain(M2Pages, ctx, deps, staffId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    ctx.OpenModal(deps.StaffModalShell.Build(ctx, {
        key = "staff_train",
        title = "培训",
        body = function()
            local staff = sim.state.staff[staffId]
            if not staff then return UI.Label { text = "员工不存在", fontSize = 12, fontColor = COLORS.coral } end
            staff.attrs = deps.Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
            local need = deps.Schema.StaffExpToNext(staff.level or 1)
            local boost = deps.Catalogs.StaffBoostExp(staff.level or 1)
            local busy = deps.Schema.IsStaffBusy(staff, sim.state.now)
            local trainBtns = {}
            for _, kind in ipairs({ "melody", "lyric", "arrange" }) do
                local def = deps.Catalogs.STAFF_TRAINING[kind]
                table.insert(trainBtns, deps.ModalAction(UI, COLORS, def.label, {
                    inner = { string.format("%.0fh", def.hours) }, outer = { "花费" .. tostring(def.fee) },
                }, {
                    disabled = busy,
                    onClick = function()
                        if run("TrainStaff", { staffId = staffId, kind = kind }) and ctx.RefreshModal then ctx.RefreshModal() end
                    end,
                }))
            end
            return deps.StaffModalBody(UI, COLORS, {
                UI.Label { text = string.format("培训 | %s", staff.name), fontSize = 20, fontWeight = "bold", fontColor = COLORS.text },
                UI.Panel {
                    flexDirection = "row", alignItems = "center", gap = 10,
                    children = {
                        UI.Label { text = "等级" .. tostring(staff.level or 1), fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                        deps.TrackBar(UI, COLORS, staff.exp or 0, need, { height = 16 }),
                        UI.Label { text = string.format("%d/%d", deps.MathUtil.Round(staff.exp or 0), need), fontSize = 12, fontColor = COLORS.caption },
                    },
                },
                deps.AttrBar(UI, COLORS, "编曲", staff.attrs.arrange),
                deps.AttrBar(UI, COLORS, "旋律", staff.attrs.melody),
                deps.AttrBar(UI, COLORS, "歌词", staff.attrs.lyric),
                deps.ActionRow(UI, trainBtns),
                deps.ActionRow(UI, {
                    deps.ModalAction(UI, COLORS, "提升经验", {
                        inner = { "+" .. tostring(boost) }, outer = { "花费" .. deps.Catalogs.STAFF_TRAINING.exp.fee },
                    }, {
                        disabled = busy,
                        onClick = function()
                            if run("TrainStaff", { staffId = staffId, kind = "exp" }) and ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    }),
                    deps.ModalAction(UI, COLORS, "改变风格", {
                        outer = { "花费" .. deps.Catalogs.STAFF_TRAINING.restyle.fee },
                    }, {
                        disabled = busy,
                        onClick = function()
                            if run("TrainStaff", { staffId = staffId, kind = "restyle" }) and ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    }),
                }),
            })
        end,
    }))
end

function StaffModals.OpenProfile(M2Pages, ctx, deps, staffId)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    local run = ctx.RunCommand
    ctx.OpenModal(deps.StaffModalShell.Build(ctx, {
        key = "staff_profile",
        title = "制作人",
        body = function()
            local staff = sim.state.staff[staffId]
            if not staff then return UI.Label { text = "员工不存在", fontSize = 12, fontColor = COLORS.coral } end
            staff.attrs = deps.Schema.NormalizeStaffAttrs(staff.attrs, staff.job)
            local job = deps.Catalogs.STAFF_JOBS[staff.job]
            local need = deps.Schema.StaffExpToNext(staff.level or 1)
            local rate = deps.Schema.StaffInspirationPerHour(staff)
            local limit = deps.Schema.StaffDailyTagLimit(staff)
            local fireFee = deps.Schema.CalcFireFee(staff)
            local busy = deps.Schema.IsStaffBusy(staff, sim.state.now)
            local function StatCard(title, value)
                return UI.Panel {
                    flexGrow = 1, padding = { 12, 10 }, gap = 4, borderRadius = 14, backgroundColor = COLORS.disabled,
                    children = {
                        UI.Label { text = title, fontSize = 11, fontColor = COLORS.caption },
                        UI.Label { text = value, fontSize = 16, fontWeight = "bold", fontColor = COLORS.text },
                    },
                }
            end
            return deps.StaffModalBody(UI, COLORS, {
                UI.Panel {
                    flexDirection = "row", alignItems = "center",
                    children = {
                        UI.Panel {
                            flexGrow = 1, gap = 2,
                            children = {
                                UI.Label { text = staff.name, fontSize = 22, fontWeight = "bold", fontColor = COLORS.text },
                                UI.Label { text = job and job.label or staff.job, fontSize = 13, fontColor = COLORS.caption },
                            },
                        },
                        UI.Label { text = string.format("+%.1f灵感/h", rate), fontSize = 16, fontWeight = "bold", fontColor = COLORS.mintText },
                    },
                },
                UI.Panel {
                    flexDirection = "row", alignItems = "center", gap = 10,
                    children = {
                        UI.Label { text = "等级" .. tostring(staff.level or 1), fontSize = 14, fontWeight = "bold", fontColor = COLORS.text },
                        deps.TrackBar(UI, COLORS, staff.exp or 0, need, { height = 16 }),
                        UI.Label { text = string.format("%d/%d", deps.MathUtil.Round(staff.exp or 0), need), fontSize = 12, fontColor = COLORS.caption },
                    },
                },
                UI.Panel {
                    flexDirection = "row", gap = 8,
                    children = {
                        StatCard("灵感产出", string.format("+%.1f/h", rate)),
                        StatCard("日薪", deps.FormatNumber(staff.dailySalary)),
                        StatCard("状态", deps.StaffStatusLabel(staff, sim.state.now)),
                    },
                },
                UI.Panel {
                    padding = 12, borderRadius = 14, backgroundColor = COLORS.chip, alignItems = "center",
                    children = { UI.Label { text = deps.Catalogs.StyleLabel(staff.style) .. "风格加成", fontSize = 14, fontWeight = "bold", fontColor = COLORS.primaryPressed, textAlign = "center" } },
                },
                deps.AttrBar(UI, COLORS, "编曲", staff.attrs.arrange),
                deps.AttrBar(UI, COLORS, "旋律", staff.attrs.melody),
                deps.AttrBar(UI, COLORS, "歌词", staff.attrs.lyric),
                deps.ActionRow(UI, {
                    deps.ModalAction(UI, COLORS, "解雇", { outer = { "花费" .. deps.FormatNumber(fireFee) } }, {
                        disabled = busy,
                        onClick = function()
                            local function fire()
                                if run("FireStaff", { staffId = staffId }) then
                                    if ctx.CloseModal then ctx.CloseModal() end
                                    if ctx.Rebuild then ctx.Rebuild() end
                                end
                            end
                            if M2Pages.Confirm then
                                M2Pages.Confirm(ctx, "解雇 " .. staff.name, "将支付 7 日日薪补偿 " .. deps.FormatNumber(fireFee), "确认解雇", fire)
                            else fire() end
                        end,
                    }),
                    deps.ModalAction(UI, COLORS, "培训", nil, { onClick = function() StaffModals.OpenTrain(M2Pages, ctx, deps, staffId) end }),
                    deps.ModalAction(UI, COLORS, "发现词条", {
                        inner = { string.format("-%d灵感", deps.Catalogs.STAFF_TAG_COST or 5) },
                        outer = { string.format("今日%d/%d", staff.dailyTagUsed or 0, limit) },
                    }, {
                        disabled = busy or (staff.dailyTagUsed or 0) >= limit,
                        onClick = function()
                            if run("ProduceDailyTag", { staffId = staffId }) and ctx.RefreshModal then ctx.RefreshModal() end
                        end,
                    }),
                }),
            })
        end,
    }))
end

return StaffModals
