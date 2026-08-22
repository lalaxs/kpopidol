local StaffModalShell = {}

function StaffModalShell.Build(ctx, extra)
    local config = {}
    for key, value in pairs(extra or {}) do config[key] = value end
    config.modalSize = config.modalSize or "fullscreen"
    config.contentPadding = config.contentPadding or { 12, 16, 20, 16 }
    config.contentGap = config.contentGap or 10
    config.footerPadding = config.footerPadding or { 0, 16, 16, 16 }
    config.headerHeight = config.headerHeight or 48
    config.titleTextColor = config.titleTextColor or ctx.COLORS.text
    config.closeIconColor = config.closeIconColor or ctx.COLORS.text
    config.headerBorderWidth = config.headerBorderWidth or 0
    config.contentBgColor = config.contentBgColor or ctx.COLORS.surface
    config.footerBorderWidth = config.footerBorderWidth or 0
    config.footer = config.footer or function() return nil end
    return config
end

return StaffModalShell
