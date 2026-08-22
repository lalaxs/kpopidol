local ProduceQueueModal = {}

function ProduceQueueModal.Open(M2Pages, ctx, deps)
    local UI, COLORS, sim = ctx.UI, ctx.COLORS, ctx.simulation
    ctx.OpenModal({
        key = "produce_queue",
        title = "制作队列",
        body = function()
            local rows = {}
            local list = deps.ProducingList(sim)
            if #list == 0 then
                table.insert(rows, UI.Label { text = "当前没有进行中的歌曲。", fontSize = 12, fontColor = COLORS.caption })
            end
            for _, song in ipairs(list) do
                local left = math.max(0, (song.produceEndsAt or sim.state.now) - sim.state.now)
                local tier = deps.Catalogs.PRODUCTION_TIERS[song.tier or 2]
                local total = (tier and tier.hours or 3) * deps.Time.HOUR
                local progress = 1
                if song.produceEndsAt and total > 0 then
                    progress = deps.MathUtil.Clamp(1 - left / total, 0, 1)
                end
                table.insert(rows, UI.Panel {
                    padding = 10, gap = 6,
                    backgroundColor = COLORS.surface, borderColor = COLORS.line, borderWidth = 1, borderRadius = 14,
                    children = {
                        UI.Panel {
                            flexDirection = "row", alignItems = "center", gap = 8,
                            children = {
                                UI.Label { text = song.title, flexGrow = 1, fontSize = 13, fontWeight = "bold", fontColor = COLORS.text, maxLines = 1 },
                                UI.Label { id = "produce_remain", text = deps.Time.FormatDuration(left), fontSize = 11, fontColor = COLORS.mintText },
                            },
                        },
                        deps.RatioBar(UI, COLORS, progress, { height = 10, fillColor = COLORS.teal, trackColor = { 210, 236, 230, 255 } }),
                    },
                })
            end
            return UI.ScrollView { flexGrow = 1, scrollY = true, gap = 8, children = rows }
        end,
        footer = function(close)
            return deps.UI_Footer(ctx, { { text = "关闭", variant = "secondary", onClick = close } })
        end,
    })
end

return ProduceQueueModal
