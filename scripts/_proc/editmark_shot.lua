-- 独立截图脚本：验证 EditMark 铅笔图标与组合详情顶栏/Hero 布局（单机渲染，不连网）
local UI = require("urhox-libs/UI")

UI.Init({
    theme = "default-dark",
    scale = UI.Scale.DEFAULT,
    autoEvents = { input = true, update = true, render = true },
})

local EditMark = require("IdolCompany.UI.EditMark")

local COLORS = {
    hero = { 38, 44, 66, 255 },
    white = { 255, 255, 255, 255 },
    caption = { 150, 156, 170, 255 },
}

UI.SetRoot(UI.Panel {
    width = "100%", height = "100%",
    flexDirection = "column",
    padding = 16, gap = 12,
    children = {
        -- 顶栏：返回 + 回归锁定提示 + 置灰解散按钮
        UI.Panel {
            flexDirection = "row", gap = 8, alignItems = "center",
            children = {
                UI.Button {
                    text = "← 组合", variant = "secondary",
                    height = 36, fontSize = 12, width = 88,
                    borderWidth = 0, borderRadius = 12,
                },
                UI.Panel { flexGrow = 1 },
                UI.Label { text = "回归期间不可解散", fontSize = 11, fontColor = COLORS.caption },
                UI.Button {
                    text = "解散", variant = "secondary",
                    height = 36, fontSize = 12, width = 72,
                    borderWidth = 0, borderRadius = 12,
                    disabled = true,
                },
            },
        },
        -- Hero 面板：团名 + 铅笔改名按钮（与 GroupsPageDetail 结构一致）
        UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 12, padding = 16,
            backgroundColor = COLORS.hero, borderRadius = 20,
            children = {
                UI.Panel {
                    flexGrow = 1, gap = 10,
                    children = {
                        UI.Panel {
                            flexDirection = "row", alignItems = "center", gap = 8,
                            children = {
                                UI.Label {
                                    text = "星轨少女团", fontSize = 22, fontWeight = "bold",
                                    fontColor = COLORS.white, maxLines = 1, flexShrink = 1,
                                },
                                UI.Panel {
                                    width = 28, height = 28,
                                    alignItems = "center", justifyContent = "center",
                                    backgroundColor = { 255, 255, 255, 18 }, borderRadius = 10,
                                    children = { EditMark { width = 18, height = 18 } },
                                },
                            },
                        },
                        UI.Label { text = "女团 · 治愈系 · 已出道", fontSize = 12, fontColor = COLORS.caption },
                    },
                },
            },
        },
        -- 长团名 + 铅笔按钮（验证 flexShrink 收缩不挤掉按钮）
        UI.Panel {
            flexDirection = "row", alignItems = "center", gap = 12, padding = 16,
            backgroundColor = COLORS.hero, borderRadius = 20,
            children = {
                UI.Panel {
                    flexGrow = 1, gap = 10,
                    children = {
                        UI.Panel {
                            flexDirection = "row", alignItems = "center", gap = 8,
                            children = {
                                UI.Label {
                                    text = "超级无敌长长长长长长长长长长团名测试组合",
                                    fontSize = 22, fontWeight = "bold",
                                    fontColor = COLORS.white, maxLines = 1, flexShrink = 1,
                                },
                                UI.Panel {
                                    width = 28, height = 28,
                                    alignItems = "center", justifyContent = "center",
                                    backgroundColor = { 255, 255, 255, 18 }, borderRadius = 10,
                                    children = { EditMark { width = 18, height = 18 } },
                                },
                            },
                        },
                    },
                },
            },
        },
    },
})
