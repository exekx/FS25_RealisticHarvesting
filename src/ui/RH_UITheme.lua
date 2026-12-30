-- EN: Shared Linear RGB overlay palette, sRGB text palette, and color conversion helpers for UI surfaces.
--     GIANTS Engine 10 overlays expect LINEAR RGB (sRGB ^ 2.2), while renderText handles gamma natively.
-- UA: Спільна палітра Linear RGB для оверлеїв, sRGB для тексту та конвертація кольорів інтерфейсу.
--     Оверлеї GIANTS Engine 10 очікують LINEAR RGB (sRGB ^ 2.2), тоді як renderText працює зі sRGB нативно.

RH_UITheme = {}

function RH_UITheme.lin(v)
    return math.pow(math.max(0, math.min(1, v)), 2.2)
end

function RH_UITheme.hexFill(r, g, b, a)
    return { RH_UITheme.lin(r / 255), RH_UITheme.lin(g / 255), RH_UITheme.lin(b / 255), a or 1.0 }
end

function RH_UITheme.resolveColorRGBA(color, defAlpha)
    if not color then
        return 1.0, 1.0, 1.0, defAlpha or 1.0
    end
    if type(color) == "table" then
        return color[1] or 1.0, color[2] or 1.0, color[3] or 1.0, color[4] or defAlpha or 1.0
    end
    return 1.0, 1.0, 1.0, defAlpha or 1.0
end

-- Matte charcoal Linear RGB palette calibrated directly to tablet_mini_chassis (#191919 interior).
-- ALL surface fills are opaque (alpha = 1.0) so inset borders never bleed inside cards.
local hexFill = RH_UITheme.hexFill
local lin = RH_UITheme.lin

RH_UITheme.FILL = {
    chassis       = hexFill(34,  34,  34,  1.00),
    chassisBrd    = hexFill(54,  54,  54,  1.00),
    screen        = hexFill(24,  24,  24,  1.00),
    cardBg        = hexFill(21,  21,  21,  1.00),
    cardInner     = hexFill(26,  26,  26,  1.00),
    cardBrd       = hexFill(41,  41,  41,  1.00),
    btnBg         = hexFill(30,  30,  30,  1.00),
    btnHover      = hexFill(42,  42,  42,  1.00),
    btnBrd        = hexFill(49,  49,  49,  1.00),
    btnHoverBrd   = hexFill(74,  74,  74,  1.00),
    btnDisabledBg = hexFill(22,  22,  22,  1.00),
    trackBg       = hexFill(16,  16,  16,  1.00),
    trackEmpty    = hexFill(33,  33,  33,  1.00),
    divider       = { 1.0, 1.0, 1.0, 0.08 },
    lime          = hexFill(134, 181, 0,   1.00),
    limeHover     = hexFill(156, 208, 0,   1.00),
    limeDarkBg    = hexFill(23,  33,  10,  1.00),
    limeDarkHover = hexFill(31,  46,  13,  1.00),
    limeDarkBrd   = hexFill(96,  134, 0,   1.00),
    sweetBand     = { lin(134 / 255), lin(181 / 255), 0.0, 0.25 },
    silverBg      = hexFill(217, 217, 217, 1.00),
    silverBrd     = hexFill(170, 170, 170, 1.00),
    thumbBg       = hexFill(217, 217, 217, 1.00),
    thumbBrd      = hexFill(34,  34,  34,  1.00),
    tickBrd       = hexFill(32,  32,  32,  1.00),
    amber         = hexFill(230, 162, 25,  1.00),
    amberBg       = hexFill(38,  26,  9,   1.00),
    amberHover    = hexFill(52,  35,  12,  1.00),
    amberBrd      = hexFill(156, 108, 18,  1.00),
    orange        = hexFill(250, 143, 41,  1.00),
    red           = hexFill(217, 56,  56,  1.00),
    redBg         = hexFill(44,  17,  17,  1.00),
    redHover      = hexFill(64,  24,  24,  1.00),
    redBrd        = hexFill(132, 42,  42,  1.00),
    closeBg       = hexFill(148, 36,  36,  1.00),
    closeHover    = hexFill(182, 46,  46,  1.00),
    cyan          = hexFill(76,  196, 248, 1.00),
    cyanBadgeBg   = hexFill(18,  30,  38,  1.00),
    ice           = hexFill(107, 223, 255, 1.00),
    graySeg       = hexFill(109, 124, 135, 1.00),
    dotOff        = hexFill(68,  68,  68,  1.00),
    iconWhite     = hexFill(240, 240, 240, 1.00),
    iconLight     = hexFill(225, 225, 225, 1.00),
    iconDim       = hexFill(128, 134, 140, 1.00),
    iconDark      = hexFill(16,  20,  14,  1.00),
    white         = { 1.0, 1.0, 1.0, 1.0 },
    hoverPillBg   = hexFill(34,  42,  24,  1.00),
}

-- Calibrated text colors (renderText handles gamma natively in FS25)
RH_UITheme.TXT = {
    white      = { 0.980, 0.980, 0.980, 1.00 },
    text       = { 0.880, 0.880, 0.880, 1.00 },
    dim        = { 0.650, 0.680, 0.720, 1.00 },
    muted      = { 0.490, 0.520, 0.560, 1.00 },
    darkTxt    = { 0.020, 0.020, 0.020, 1.00 },
    lime       = { 0.525, 0.710, 0.000, 1.00 },
    limeBright = { 0.635, 0.859, 0.000, 1.00 },
    amber      = { 0.902, 0.635, 0.098, 1.00 },
    orange     = { 0.980, 0.561, 0.161, 1.00 },
    red        = { 0.890, 0.300, 0.300, 1.00 },
    cyan       = { 0.420, 0.840, 1.000, 1.00 },
    ice        = { 0.520, 0.890, 1.000, 1.00 },
}

-- Pre-allocated utility colors (Linear RGB for overlays, zero per-frame allocations)
RH_UITheme.DOCK_FILL   = { lin(0.55), lin(0.95), lin(0.15), 0.16 }
RH_UITheme.DOCK_BORDER = { lin(0.55), lin(0.95), lin(0.15), 0.88 }
RH_UITheme.MODAL_SCRIM = { 0.0,  0.0,  0.0,  0.58 }
RH_UITheme.UNIT_UVS    = { 0, 0, 0, 1, 1, 0, 1, 1 }
