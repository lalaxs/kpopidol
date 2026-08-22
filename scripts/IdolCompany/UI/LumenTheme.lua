local LumenTheme = {}

function LumenTheme.Create(UI)
    local colors = {
        primary = { 255, 90, 122, 255 },
        primaryHover = { 255, 120, 145, 255 },
        primaryPressed = { 230, 70, 105, 255 },
        dark = { 55, 48, 58, 255 },
        darkPressed = { 35, 30, 40, 255 },
        canvas = { 248, 244, 248, 255 },
        surface = { 255, 255, 255, 255 },
        surfacePink = { 255, 236, 240, 255 },
        mint = { 64, 196, 168, 255 },
        mintText = { 24, 120, 100, 255 },
        lemon = { 255, 202, 93, 255 },
        lemonText = { 117, 81, 29, 255 },
        lavender = { 133, 158, 229, 255 },
        lavenderText = { 67, 78, 133, 255 },
        coral = { 255, 90, 122, 255 },
        text = { 48, 42, 52, 255 },
        muted = { 120, 112, 125, 255 },
        caption = { 140, 130, 145, 255 },
        line = { 230, 220, 228, 255 },
        disabled = { 236, 230, 236, 255 },
        white = { 255, 255, 255, 255 },
        hero = { 36, 28, 48, 255 },
        heroSub = { 190, 180, 200, 255 },
        chip = { 255, 240, 244, 255 },
        chipSelected = { 255, 150, 172, 255 },
        topbar = { 32, 24, 42, 255 },
        teal = { 48, 188, 168, 255 },
        tabIdle = { 255, 255, 255, 255 },
        tabSelected = { 36, 30, 40, 255 },
    }

    local theme = UI.Theme.ExtendTheme(UI.Theme.defaultTheme, {
        fonts = {
            { family = "sans", weights = {
                normal = "Fonts/AlimamaFangYuanTi-Regular.ttf",
                bold = "Fonts/AlimamaFangYuanTi-Regular.ttf",
            } },
        },
        colors = {
            primary = colors.primary,
            primaryHover = colors.primaryHover,
            primaryPressed = colors.primaryPressed,
            secondary = colors.surfacePink,
            secondaryHover = { 255, 220, 228, 255 },
            secondaryPressed = { 245, 200, 212, 255 },
            success = colors.mint,
            successHover = { 90, 210, 185, 255 },
            error = colors.coral,
            errorHover = { 255, 130, 150, 255 },
            warning = colors.lemon,
            background = colors.canvas,
            surface = colors.surface,
            surfaceHover = colors.surfacePink,
            text = colors.text,
            textSecondary = colors.muted,
            textDisabled = { 170, 160, 170, 255 },
            border = colors.line,
            borderFocus = colors.primary,
            disabled = colors.disabled,
            disabledText = { 170, 160, 170, 255 },
        },
        radius = { none = 0, sm = 10, md = 16, lg = 22, xl = 28, full = 999 },
        componentDefaults = { fontWeight = "bold" },
        components = {
            Button = {
                height = 44,
                fontSize = 12,
                borderRadius = 22,
                borderWidth = 0,
                borderColor = colors.line,
                boxShadow = false,
                hoverBoxShadow = false,
                pressedBoxShadow = false,
                transition = "backgroundColor 0.15s easeOut",
            },
        },
    })

    return {
        colors = colors,
        buttonShadow = { { x = 0, y = 3, blur = 8, color = { 40, 20, 40, 40 } } },
        panelShadow = { { x = 0, y = 6, blur = 16, color = { 40, 20, 40, 35 } } },
        modalShadow = { { x = 0, y = 10, blur = 28, color = { 40, 20, 40, 70 } } },
        theme = theme,
    }
end

return LumenTheme
