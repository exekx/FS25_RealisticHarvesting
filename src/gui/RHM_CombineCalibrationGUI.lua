-- EN: Tactile in-cab field terminal for combine harvester calibration (CEBIS / CommandCenter / AFS Pro style).
--     Features:
--       - High-tech rugged tablet chassis with corner allen fasteners and smoked semi-transparent glass.
--       - Dynamic manufacturer styling (Claas CEBIS, John Deere CommandCenter, Case IH AFS Pro, New Holland IntelliView, FendtONE).
--       - 4 Progressive Tiers (Tier 1 Retro Amber, Tier 2 Slate Cyan, Tier 3 Full Telemetry, Tier 4 Opti-Harvest AI Flagship).
--       - Live telemetry dials row (Engine Load %, Speed Efficiency %, Predicted Loss %) with clean automotive gauge dials.
--       - 2 Primary views: [CALIBRATION] (interactive sliders & dials) and [PROFILES] (custom named presets).
--       - Recessed slider tracks with glowing sweet-spot zones, brushed metallic thumbs, physical readout boxes, and status pills.
--       - Fixed-height chassis with permanent 4-button quick action footer: [FACTORY RESET], [LOAD PRESET], [SAVE PROFILE], [AI AUTO-CALIBRATION].
--       - Magnetic docking system matching RHM Draggable HUD: docks below top-right clock bar with glowing green slot placeholder.
-- UA: Тактильний польовий термінал у кабіні для калібрування комбайна (у стилі CEBIS / CommandCenter / AFS Pro).
--     Особливості:
--       - Захищений планшетний корпус із кутовими кріпленнями та димчастим напівпрозорим склом.
--       - Динамічна стилізація під бренди (Claas CEBIS, John Deere CommandCenter, Case IH AFS Pro, New Holland IntelliView, FendtONE).
--       - 4 прогресивних рівня (Тір 1 Ретро-бурштин, Тір 2 Цифровий сталевий, Тір 3 Телеметрія, Тір 4 Флагман Opti-Harvest AI).
--       - Рядок живої телеметрії з симетричними круглими шкалами та цифровими показниками без зайвого шуму.
--       - 2 основні режими: [НАЛАШТУВАННЯ] (інтерактивні повзунки та датчики) і [ПРОФІЛІ] (збережені набори налаштувань).
--       - Поглиблені треки слайдерів зі sweet-spot зонами, металевими бігунками, цифровими блоками та статус-пігулками.
--       - Стабільна фіксована висота корпусу з постійним 4-кнопковим футером швидких дій.
--       - Магнітне прилипання до верхнього правого кута під годинником із пульсуючим силуетом слота.

RHMCombineCalibrationGUI = {}
local CombineCalibrationGUI_mt = Class(RHMCombineCalibrationGUI)

local BRAND_CONFIGS = {
    CLAAS          = { brandTitle = "CLAAS",           terminalName = "CEBIS TOUCH" },
    JOHNDEERE      = { brandTitle = "JOHN DEERE",      terminalName = "COMMANDCENTER 4600" },
    CASEIH         = { brandTitle = "CASE IH",         terminalName = "AFS PRO 1200" },
    NEWHOLLAND     = { brandTitle = "NEW HOLLAND",     terminalName = "INTELLIVIEW IV" },
    FENDT          = { brandTitle = "FENDT",           terminalName = "FENDTONE TERMINAL" },
    MASSEYFERGUSON = { brandTitle = "MASSEY FERGUSON", terminalName = "DATATRONIC 5" },
    DEUTZFAHR      = { brandTitle = "DEUTZ-FAHR",      terminalName = "IMONITOR 3" },
    ROSTSELMASH    = { brandTitle = "ROSTSELMASH",     terminalName = "ADVISER III" },
    ROPA           = { brandTitle = "ROPA",            terminalName = "TOP-TOUCH TERMINAL" },
    GRIMME         = { brandTitle = "GRIMME",          terminalName = "CCI 1200 TERMINAL" },
    HOLMER         = { brandTitle = "HOLMER",          terminalName = "EASYTOUCH TERMINAL" },
    DEFAULT        = { brandTitle = "COMBINE",         terminalName = "FIELD OPERATOR TERMINAL" }
}

local function getCombineBrandConfig(v)
    if not v then return BRAND_CONFIGS.DEFAULT end
    local brandIndex = v.brand or (v.getBrand and v:getBrand())
    local brandName = nil
    if brandIndex and g_brandManager and g_brandManager.getBrandByIndex then
        local b = g_brandManager:getBrandByIndex(brandIndex)
        brandName = b and (b.name or b.title)
    end
    if not brandName and v.getFullName then
        brandName = v:getFullName()
    elseif not brandName and v.getName then
        brandName = v:getName()
    end
    local upper = string.upper(brandName or "")
    if string.find(upper, "CLAAS") then return BRAND_CONFIGS.CLAAS end
    if string.find(upper, "DEERE") then return BRAND_CONFIGS.JOHNDEERE end
    if string.find(upper, "CASE") then return BRAND_CONFIGS.CASEIH end
    if string.find(upper, "NEW HOLLAND") or string.find(upper, "NEWHOLLAND") then return BRAND_CONFIGS.NEWHOLLAND end
    if string.find(upper, "FENDT") then return BRAND_CONFIGS.FENDT end
    if string.find(upper, "MASSEY") or string.find(upper, "FERGUSON") then return BRAND_CONFIGS.MASSEYFERGUSON end
    if string.find(upper, "DEUTZ") then return BRAND_CONFIGS.DEUTZFAHR end
    if string.find(upper, "ROSTSEL") then return BRAND_CONFIGS.ROSTSELMASH end
    if string.find(upper, "ROPA") then return BRAND_CONFIGS.ROPA end
    if string.find(upper, "GRIMME") then return BRAND_CONFIGS.GRIMME end
    if string.find(upper, "HOLMER") then return BRAND_CONFIGS.HOLMER end
    return BRAND_CONFIGS.DEFAULT
end

-- EN: Centralized Design System & Layout Configuration (colors, opacities, dimensions, and paddings).
-- UA: Централізована система дизайну та конфігурації макета (кольори, прозорість, розміри та відступи).
local UI_CONFIG = {
    -- 1. Color Palette & Opacities (Figma 5-Color System: #020202, #222222, #86B500, #D9D9D9, #FFFFFF)
    colors = {
        -- Base Chassis & Screen Panels
        chassisBg        = { 0.0160, 0.0160, 0.0160, 1.00 }, -- Exact sRGB #222222 (100% Solid Opaque Chassis, blocks 3D world)
        screenBg         = { 0.0097, 0.0097, 0.0097, 1.00 }, -- Exact sRGB #191919 (100% Solid Opaque Screen Display)
        screenBorder     = nil,                               -- Clean contour without unwanted outer glow

        -- Highlight Accent (#86B500 Lime Green)
        accent           = { 0.525, 0.710, 0.000, 1.00 },    -- Vibrant sRGB #86B500 Primary highlight lime green
        accentDarkText   = { 0.050, 0.070, 0.050, 1.00 },    -- Contrast dark text on lime/light surfaces (#0D120D)

        -- Horizontal Navigation Tabs (SETTINGS vs PROFILES)
        tabActiveBg      = { 0.525, 0.710, 0.000, 1.00 },    -- Vibrant #86B500 Solid Lime for Active Tab
        tabActiveBrd     = { 0.525, 0.710, 0.000, 1.00 },    -- #86B500 Border
        tabActiveText    = { 0.050, 0.070, 0.050, 1.00 },    -- Bold Dark Text for Active Tab (#0D120D)
        tabInactiveBg    = { 0.0001, 0.0001, 0.0001, 0.30 }, -- Linear rgba(2, 2, 2, 0.30)
        tabInactiveBrd   = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 2px Solid Border
        tabInactiveText  = { 0.851, 0.851, 0.851, 1.00 },    -- #D9D9D9 Light Grey Inactive Text

        -- Telemetry Cards (3x Live Gauges: Engine Load %, Speed Efficiency %, Predicted Loss %)
        cardBg           = { 0.0001, 0.0001, 0.0001, 0.30 }, -- Linear rgba(2, 2, 2, 0.30)
        cardBorder       = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 2px Solid Border
        cardTitleText    = { 0.650, 0.680, 0.720, 1.00 },    -- Muted Grey Card Title

        -- Parameter Rows & Sliders
        trackGroove      = { 0.0001, 0.0001, 0.0001, 0.30 }, -- Recessed Groove: Linear rgba(2, 2, 2, 0.30)
        trackBorder      = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 2px Solid Border
        trackFill        = { 0.525, 0.710, 0.000, 1.00 },    -- #86B500 Solid Lime Fill
        thumbBg          = { 0.851, 0.851, 0.851, 1.00 },    -- #D9D9D9 Metallic Thumb Handle
        thumbBorder      = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 2px Solid Border
        thumbGrip        = { 0.050, 0.070, 0.050, 0.85 },    -- Dark Ticks on Thumb
        btnStepBg        = { 0.0001, 0.0001, 0.0001, 0.30 }, -- Micro-Step [-] / [+] Button
        btnStepBorder    = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 2px Solid Border
        btnStepText      = { 0.851, 0.851, 0.851, 1.00 },    -- #D9D9D9 Step Symbols

        -- Status Pills (79 x 21 px: OPTIMAL, LOW, HIGH)
        statusOptimalBg  = { 0.008, 0.016, 0.008, 0.85 },    -- Dark Greenish Card
        statusOptimalBrd = { 0.525, 0.710, 0.000, 1.00 },    -- #86B500 Lime Border
        statusOptimalTxt = { 0.525, 0.710, 0.000, 1.00 },    -- #86B500 Lime Text
        statusWarningBg  = { 0.025, 0.016, 0.005, 0.85 },    -- Dark Amber Card
        statusWarningBrd = { 0.900, 0.640, 0.100, 1.00 },    -- #E6A219 Amber Border
        statusWarningTxt = { 0.900, 0.640, 0.100, 1.00 },    -- #E6A219 Amber Text
        statusAlertBg    = { 0.030, 0.008, 0.008, 0.85 },    -- Dark Red Card
        statusAlertBrd   = { 0.850, 0.220, 0.220, 1.00 },    -- #D93838 Red Border
        statusAlertTxt   = { 0.850, 0.220, 0.220, 1.00 },    -- #D93838 Red Text

        -- Physical Readout Value Boxes (110 x 21 px)
        pillValueBg      = { 0.851, 0.851, 0.851, 1.00 },    -- #D9D9D9 Solid Light Grey
        pillValueBorder  = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 2px Solid Border
        pillValueText    = { 0.050, 0.070, 0.050, 1.00 },    -- Bold Dark Text (#0D120D)

        -- Top Header Elements
        versionPillBg    = { 0.010, 0.022, 0.004, 0.94 },
        versionPillText  = { 0.620, 0.940, 0.120, 1.00 },
        cropSelectorBg   = { 0.0001, 0.0001, 0.0001, 0.30 }, -- Linear rgba(2, 2, 2, 0.30)
        cropSelectorBrd  = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 2px Solid Border
        cropSelectorText = { 1.000, 1.000, 1.000, 1.00 },    -- Crisp Pure White Text (#FFFFFF)
        tierBadgeBg      = { 0.008, 0.016, 0.008, 0.85 },    -- Dark Forest Green
        tierBadgeBrd     = { 0.525, 0.710, 0.000, 1.00 },    -- #86B500 Lime Border
        tierBadgeText    = { 0.525, 0.710, 0.000, 1.00 },    -- #86B500 Lime Text
        infoPillBg       = { 0.0001, 0.0001, 0.0001, 0.30 }, -- Linear rgba(2, 2, 2, 0.30)
        infoPillBorder   = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 2px Solid Border
        btnCloseBg       = { 0.600, 0.150, 0.150, 0.95 },    -- Crimson Red (#992626)
        btnCloseBorder   = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 2px Solid Border

        -- Footer Action Buttons
        btnActionBg      = { 0.0001, 0.0001, 0.0001, 0.30 }, -- Linear rgba(2, 2, 2, 0.30)
        btnActionBorder  = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 2px Solid Border
        btnActionText    = { 0.851, 0.851, 0.851, 1.00 },    -- #D9D9D9
        btnResetBg       = { 0.180, 0.060, 0.060, 0.92 },    -- Dark Crimson #2E0F0F
        btnResetBorder   = { 0.400, 0.130, 0.130, 0.80 },    -- Muted Red #662222
        btnResetText     = { 0.890, 0.690, 0.690, 1.00 },    -- Soft Red #E3B0B0
        btnDeleteBg      = { 0.180, 0.060, 0.060, 0.92 },
        btnDeleteBorder  = { 0.400, 0.130, 0.130, 0.80 },
        btnDeleteText    = { 0.890, 0.690, 0.690, 1.00 },

        -- Section Dividers & General
        categoryNotch    = { 0.525, 0.710, 0.000, 1.00 },    -- #86B500 Lime Vertical Notch
        categoryNotchBrd = { 0.133, 0.133, 0.133, 1.00 },    -- #222222 Notch Contour
        dividerLine      = { 1.000, 1.000, 1.000, 0.15 },    -- Soft White Divider Line
        textWhite        = { 1.000, 1.000, 1.000, 1.00 },    -- Pure White (#FFFFFF)
        textDim          = { 0.650, 0.680, 0.720, 1.00 },    -- Secondary Dim Grey
    },

    -- 2. Dimensions & Spacings (Figma 802 x 603 Reference Scale w/ Top Brand Strip)
    layout = {
        artboardW        = 802,
        artboardH        = 603,
        topBarShift      = 30,
        topBarY          = 14,
        topBarH          = 24,
        brandBarX        = 19,
        brandBarW        = 721,
        chassisRadius    = 10,
        screenRadius     = 10,
        bezelPad         = 10,

        -- Header (H = 21, Top = 20 shifted +30 -> 50; right edge flush at 783)
        headerY          = 20,
        headerH          = 21,
        cropPrevX        = 202,
        cropPrevW        = 25,
        cropMidX         = 229,
        cropMidW         = 128,
        cropNextX        = 359,
        cropNextW        = 25,
        moistureX        = 391,
        moistureW        = 96,
        engineHpX        = 493,
        engineHpW        = 88,
        cutterWidthX     = 587,
        cutterWidthW     = 78,
        tierBadgeX       = 671,
        tierBadgeW       = 112,
        closeBtnX        = 746,
        closeBtnY        = 15,
        closeBtnW        = 37,
        closeBtnH        = 22,

        -- Tabs (Y = 54, H = 28, W = 171)
        tabY             = 54,
        tabH             = 28,
        tabW             = 171,
        tabGap           = 10,

        -- Telemetry Cards (Y = 84, H = 52, W = 251)
        cardY            = 84,
        cardH            = 52,
        card1X           = 19,
        card2X           = 275,
        card3X           = 531,
        cardW            = 251,

        -- Category Sections & Dividers
        notchW           = 8,
        notchH           = 16,
        notchRadius      = 4,
        dividerX         = 25,
        dividerW         = 753,
        dividerH         = 2,
        sec1NotchY       = 138,
        sec1LineY        = 154,
        sec2NotchY       = 237,
        sec2LineY        = 253,
        sec3NotchY       = 378,
        sec3LineY        = 394,
        categoryGap      = 31,

        -- Parameter Rows
        rowPitch         = 41,

        -- Row Controls
        btnMinusX        = 224,
        btnStepW         = 33,
        btnStepH         = 21,
        trackX           = 260,
        trackH           = 10,
        trackStdW        = 278,
        trackWideW       = 361,
        thumbW           = 10,
        thumbH           = 20,
        btnPlusStdX      = 541,
        btnPlusWideX     = 624,
        statusPillX      = 582,
        statusPillW      = 79,
        statusPillH      = 21,
        valueBoxX        = 668,
        valueBoxW        = 110,
        valueBoxH        = 21,

        -- Footer (Y = 517, H = 34)
        footerY          = 517,
        footerH          = 34,
        footerBtn1X      = 19,
        footerBtn1W      = 184,
        footerBtn2X      = 209,
        footerBtn2W      = 184,
        footerBtn3X      = 399,
        footerBtn3W      = 184,
        footerBtn4X      = 594,
        footerBtn4W      = 188,
        footerLoadX      = 403,
        footerLoadW      = 380,
    }
}

function UI_CONFIG.applyNativePalette()
    local function parseNativeColor(val, fallback)
        if type(val) == "table" then
            if val[1] ~= nil and type(val[1]) == "number" then
                return { val[1], val[2] or val[1], val[3] or val[1], val[4] or 1.0 }
            elseif val.r ~= nil then
                return { val.r, val.g, val.b, val.a or 1.0 }
            end
        elseif type(val) == "string" then
            local p = {}
            for n in string.gmatch(val, "%S+") do
                local num = tonumber(n)
                if num then
                    table.insert(p, num)
                end
            end
            if #p == 3 then
                return { p[1], p[2], p[3], 1.0 }
            elseif #p >= 4 then
                return { p[1], p[2], p[3], p[4] }
            end
        end
        return fallback
    end

    local rawGreen   = (HUD and HUD.COLOR and HUD.COLOR.ACTIVE)
    local rawRed     = (WarningDisplay and (WarningDisplay.ALERT_RED or (WarningDisplay.COLOR and WarningDisplay.COLOR.ALERT_RED)))
    local rawYellow  = (HUD and HUD.COLOR and HUD.COLOR.AVAILABLE)
    local rawOrange  = (SpeedMeterDisplay and (SpeedMeterDisplay.CRITICAL_RED or (SpeedMeterDisplay.COLOR and SpeedMeterDisplay.COLOR.CRITICAL_RED)))
    local rawWhite   = (HUD and HUD.COLOR and HUD.COLOR.DEFAULT)
    local rawLightBg = (g_gui and g_gui.presets and (g_gui.presets["fs25_colorGrey"] or g_gui.presets["colorGrey"]))
    local rawDarkBg  = (HUD and HUD.COLOR and HUD.COLOR.FRAME_BACKGROUND)
    local rawBlue    = (SpeedMeterDisplay and (SpeedMeterDisplay.DEF_BLUE or (SpeedMeterDisplay.COLOR and SpeedMeterDisplay.COLOR.DEF_BLUE)))
    local rawGray    = (g_gui and g_gui.presets and (g_gui.presets["colorDescription"] or g_gui.presets["fs25_colorDescription"])) or (HUD and HUD.COLOR and HUD.COLOR.INACTIVE)

    local green   = parseNativeColor(rawGreen,   {0.24, 0.46, 0.00, 1.00})
    local red     = parseNativeColor(rawRed,     {0.7796, 0.0578, 0.0612, 1.00})
    local yellow  = parseNativeColor(rawYellow,  {1.00, 0.43, 0.00, 1.00})
    local orange  = parseNativeColor(rawOrange,  {1.00, 0.12, 0.00, 1.00})
    local white   = parseNativeColor(rawWhite,   {1.00, 1.00, 1.00, 1.00})
    local lightBg = parseNativeColor(rawLightBg, {0.0160, 0.0160, 0.0160, 1.00})
    local darkBg  = parseNativeColor(rawDarkBg,  {0.0097, 0.0097, 0.0097, 1.00})
    local blue    = parseNativeColor(rawBlue,    {0.01, 0.43, 0.64, 1.00})
    local gray    = parseNativeColor(rawGray,    {0.40, 0.49, 0.51, 1.00})

    local c = UI_CONFIG.colors
    c.chassisBg        = { 0.0160, 0.0160, 0.0160, 1.00 }
    c.screenBg         = { 0.0097, 0.0097, 0.0097, 1.00 }
    c.accent           = green
    c.tabActiveBg      = green
    c.tabActiveBrd     = green
    c.tabActiveText    = { 0.05, 0.07, 0.05, 1.00 }
    c.tabInactiveBg    = { darkBg[1], darkBg[2], darkBg[3], 0.30 }
    c.tabInactiveBrd   = lightBg
    c.tabInactiveText  = white

    c.cardBg           = { darkBg[1], darkBg[2], darkBg[3], 0.30 }
    c.cardBorder       = lightBg
    c.cardTitleText    = gray

    c.trackGroove      = { darkBg[1], darkBg[2], darkBg[3], 0.30 }
    c.trackBorder      = lightBg
    c.trackFill        = green
    c.thumbBg          = white
    c.thumbBorder      = lightBg
    c.thumbGrip        = gray

    c.btnStepBg        = { darkBg[1], darkBg[2], darkBg[3], 0.30 }
    c.btnStepBorder    = lightBg
    c.btnStepText      = white

    c.statusOptimalBg  = { green[1] * 0.15, green[2] * 0.15, green[3] * 0.15, 0.85 }
    c.statusOptimalBrd = green
    c.statusOptimalTxt = green

    c.statusWarningBg  = { yellow[1] * 0.15, yellow[2] * 0.15, yellow[3] * 0.15, 0.85 }
    c.statusWarningBrd = yellow
    c.statusWarningTxt = yellow

    c.statusAlertBg    = { red[1] * 0.15, red[2] * 0.15, red[3] * 0.15, 0.85 }
    c.statusAlertBrd   = red
    c.statusAlertTxt   = red

    c.pillValueBg      = white
    c.pillValueBorder  = lightBg
    c.pillValueText    = { 0.05, 0.07, 0.05, 1.00 }

    c.cropSelectorBg   = { darkBg[1], darkBg[2], darkBg[3], 0.30 }
    c.cropSelectorBrd  = lightBg
    c.cropSelectorText = white

    c.tierBadgeBg      = { green[1] * 0.15, green[2] * 0.15, green[3] * 0.15, 0.85 }
    c.tierBadgeBrd     = green
    c.tierBadgeText    = green

    c.infoPillBg       = { darkBg[1], darkBg[2], darkBg[3], 0.30 }
    c.infoPillBorder   = lightBg
    c.infoPillBlue     = blue

    c.btnCloseBg       = red
    c.btnCloseBorder   = lightBg

    c.btnActionBg      = { darkBg[1], darkBg[2], darkBg[3], 0.30 }
    c.btnActionBorder  = lightBg
    c.btnActionText    = white

    c.btnResetBg       = { red[1] * 0.25, red[2] * 0.08, red[3] * 0.08, 0.90 }
    c.btnResetBorder   = { red[1] * 0.50, red[2] * 0.15, red[3] * 0.15, 0.80 }
    c.btnResetText     = white

    c.btnDeleteBg      = { red[1] * 0.25, red[2] * 0.08, red[3] * 0.08, 0.90 }
    c.btnDeleteBorder  = { red[1] * 0.50, red[2] * 0.15, red[3] * 0.15, 0.80 }
    c.btnDeleteText    = white

    c.categoryNotch    = green
    c.categoryNotchBrd = lightBg
    c.dividerLine      = { white[1], white[2], white[3], 0.15 }
    c.textWhite        = white
    c.textDim          = gray

    -- Direct Native Color Bindings
    c.activeGreen      = green
    c.alertRed         = red
    c.availableYellow  = yellow
    c.criticalOrange   = orange
    c.defaultWhite     = white
    c.presetGrey       = lightBg
    c.frameDark        = darkBg
    c.defBlue          = blue
    c.inactiveGray     = gray
end

local function resolveColorRGBA(color, defAlpha)
    if not color then return 1.0, 1.0, 1.0, defAlpha or 1.0 end
    if type(color) == "table" then
        return color[1] or 0.0, color[2] or 0.0, color[3] or 0.0, color[4] or defAlpha or 1.0
    elseif type(color) == "string" then
        if color:sub(1, 1) == "#" and (#color == 7 or #color == 9) then
            local r = tonumber(color:sub(2, 3), 16) or 255
            local g = tonumber(color:sub(4, 5), 16) or 255
            local b = tonumber(color:sub(6, 7), 16) or 255
            local a = (#color == 9) and (tonumber(color:sub(8, 9), 16) or 255) / 255 or (defAlpha or 1.0)
            return r / 255, g / 255, b / 255, a
        end
        local p = {}
        for n in string.gmatch(color, "%S+") do
            table.insert(p, tonumber(n) or 0.0)
        end
        if #p >= 3 then
            return p[1] or 0.0, p[2] or 0.0, p[3] or 0.0, p[4] or defAlpha or 1.0
        end
    end
    return 1.0, 1.0, 1.0, defAlpha or 1.0
end

local function safeSetTextColor(color, defAlpha)
    local r, g, b, a = resolveColorRGBA(color, defAlpha or 1.0)
    setTextColor(r, g, b, a)
end

local TIER_THEMES = {
    [1] = {
        name         = "tier1_mechanical",
        bg           = UI_CONFIG.colors.screenBg,
        chassis      = UI_CONFIG.colors.chassisBg,
        outerBorder  = nil,
        accent       = UI_CONFIG.colors.accent,
        accentGlow   = {0.525, 0.710, 0.000, 0.35},
        text         = UI_CONFIG.colors.textWhite,
        textDim      = UI_CONFIG.colors.textDim,
        cardBg       = UI_CONFIG.colors.cardBg,
        cardBorder   = UI_CONFIG.colors.cardBorder,
        trackGroove  = UI_CONFIG.colors.trackGroove,
        trackFill    = UI_CONFIG.colors.trackFill,
        trackThumb   = UI_CONFIG.colors.thumbBg,
        hasSweetSpot = false,
        hasLiveCards = false,
        hasAiAuto    = false,
        badgeKey     = "rhm_ui_tier1_manual",
        defaultBadge = "TIER 1 - MECHANICAL",
    },
    [2] = {
        name         = "tier2_sensors",
        bg           = UI_CONFIG.colors.screenBg,
        chassis      = UI_CONFIG.colors.chassisBg,
        outerBorder  = nil,
        accent       = UI_CONFIG.colors.accent,
        accentGlow   = {0.525, 0.710, 0.000, 0.35},
        text         = UI_CONFIG.colors.textWhite,
        textDim      = UI_CONFIG.colors.textDim,
        cardBg       = UI_CONFIG.colors.cardBg,
        cardBorder   = UI_CONFIG.colors.cardBorder,
        trackGroove  = UI_CONFIG.colors.trackGroove,
        trackFill    = UI_CONFIG.colors.trackFill,
        trackThumb   = UI_CONFIG.colors.thumbBg,
        hasSweetSpot = false,
        hasLiveCards = true,
        hasAiAuto    = false,
        badgeKey     = "rhm_ui_tier2_sensors",
        defaultBadge = "TIER 2 - SENSORS",
    },
    [3] = {
        name         = "tier3_telemetry",
        bg           = UI_CONFIG.colors.screenBg,
        chassis      = UI_CONFIG.colors.chassisBg,
        outerBorder  = nil,
        accent       = UI_CONFIG.colors.accent,
        accentGlow   = {0.525, 0.710, 0.000, 0.35},
        text         = UI_CONFIG.colors.textWhite,
        textDim      = UI_CONFIG.colors.textDim,
        cardBg       = UI_CONFIG.colors.cardBg,
        cardBorder   = UI_CONFIG.colors.cardBorder,
        trackGroove  = UI_CONFIG.colors.trackGroove,
        trackFill    = UI_CONFIG.colors.trackFill,
        trackThumb   = UI_CONFIG.colors.thumbBg,
        hasSweetSpot = true,
        hasLiveCards = true,
        hasAiAuto    = false,
        badgeKey     = "rhm_ui_tier3_monitor",
        defaultBadge = "TIER 3 - TELEMETRY",
    },
    [4] = {
        name         = "tier4_ai_opti",
        bg           = UI_CONFIG.colors.screenBg,
        chassis      = UI_CONFIG.colors.chassisBg,
        outerBorder  = nil,
        accent       = UI_CONFIG.colors.accent,
        accentGlow   = {0.525, 0.710, 0.000, 0.35},
        text         = UI_CONFIG.colors.textWhite,
        textDim      = UI_CONFIG.colors.textDim,
        cardBg       = UI_CONFIG.colors.cardBg,
        cardBorder   = UI_CONFIG.colors.cardBorder,
        trackGroove  = UI_CONFIG.colors.trackGroove,
        trackFill    = UI_CONFIG.colors.trackFill,
        trackThumb   = UI_CONFIG.colors.thumbBg,
        hasSweetSpot = true,
        hasLiveCards = true,
        hasAiAuto    = true,
        badgeKey     = "rhm_ui_tier4_opti",
        defaultBadge = "TIER 4 - AI OPTI",
    }
}

local function getEffectiveTheme(packageLevel, vehicle)
    local level = math.min(4, math.max(1, packageLevel or 1))
    local baseTheme = TIER_THEMES[level] or TIER_THEMES[3]
    local brandCfg = getCombineBrandConfig(vehicle)

    local theme = {}
    for k, v in pairs(baseTheme) do theme[k] = v end

    theme.brandCfg = brandCfg
    local defaultTerminal = (g_i18n and g_i18n:hasText("rhm_ui_terminal_default")) and g_i18n:getText("rhm_ui_terminal_default") or "FIELD OPERATOR TERMINAL"
    theme.terminalName = (brandCfg == BRAND_CONFIGS.DEFAULT) and defaultTerminal or (brandCfg.terminalName or defaultTerminal)

    if not theme.badgeLabel or theme._lastLang ~= (g_i18n and g_i18n.currentLanguage) then
        theme.badgeLabel = (g_i18n and g_i18n:hasText(theme.badgeKey)) and g_i18n:getText(theme.badgeKey) or theme.defaultBadge
        theme._lastLang = g_i18n and g_i18n.currentLanguage
    end

    return theme
end

local function getVehicleRoot(v)
    if not v then return nil end
    return (v.getRootVehicle and v:getRootVehicle()) or v.rootVehicle or v
end

local function renderPanelSlice(overlay, sx, sy, sw, sh, uvs)
    if sw <= 0 or sh <= 0 or not uvs then return end
    overlay:setPosition(sx, sy)
    overlay:setDimension(sw, sh)
    overlay:setUVs(uvs)
    overlay:render()
end

function RHMCombineCalibrationGUI.new(modDirectory)
    local self = setmetatable({}, CombineCalibrationGUI_mt)
    self.modDirectory = modDirectory
    self.isOpen = false
    self.isCursorActive = false

    -- Active category tab (1 = ALL, 2 = THRESHING, 3 = CLEANING, 4 = POWER, 5 = PROFILES)
    self.activeTab = 1

    -- In-cab rugged tactile field terminal layout (Fixed 802 x 601 artboard scale)
    self.ui = {
        x = 0.56, y = 0.35,
        w = 0.424, h = UI_CONFIG.layout.artboardH / 1080.0,
        margin       = 0.008,
        headerHeight = 0.040,
        tabHeight    = 0.024,
        statsHeight  = 0.046,
        lineHeight   = 0.038,
        sectionGap   = 0.016,
        fontSize     = 0.0125,
        titleSize    = 0.0145,
        sectionSize  = 0.0115,
        statusSize   = 0.0095,
        buttonW      = 0.017,
        buttonH      = 0.017,
        bezelSide    = 0.0055,
        bezelBottom  = 0.0065,
        bezelTop     = 0.0065,
    }

    self.activeVehicle = nil
    self.hoveredElement = nil
    self.mouseX = 0
    self.mouseY = 0
    self.hoveredParameter = nil
    self.draggingSlider = nil
    self.draggingSliderRatio = nil
    self.profileScrollbar = nil
    self.isDraggingProfileScroll = false
    self.profileScrollGrabOffsetY = 0

    self.savedCameraRotatableInfo = {}
    self.savedCameraZoomInfo = {}

    self.lastScrollTimeStamp = 0
    self.scrollDelayMs = 100

    self.buttons = {}
    self.sliders = {}

    -- Dragging & Magnetic Snapping System
    self.isDraggingTablet = false
    self.dragOffsetTabletX = 0
    self.dragOffsetTabletY = 0
    self.hasCustomPosition = false
    self.isNearDock = false

    -- Live Rolling Telemetry History (8 samples for authentic curves)
    self.telemetryHistory = {
        load           = {0.15, 0.25, 0.40, 0.60, 0.72, 0.80, 0.84, 0.88},
        eff            = {0.92, 0.94, 0.95, 0.96, 0.97, 0.98, 0.98, 0.99},
        loss           = {0.05, 0.04, 0.03, 0.02, 0.02, 0.01, 0.01, 0.00},
        lastSampleTime = 0,
    }

    -- Pixel overlay for pure solid rendering (identical to native engine graph_pixel.dds)
    self.overlay = Overlay.new("dataS/menu/base/graph_pixel.png", 0, 0, 1, 1)
    self.overlay:setUVs({0, 0, 0, 1, 1, 0, 1, 1})

    local panelTexturePath = Utils.getFilename("textures/rhm_atlas.png", self.modDirectory)
    self.roundedOverlay = Overlay.new(panelTexturePath, 0, 0, 1, 1)

    local pxUVs = {
        topLeft     = {  0, 384,  5,  5 },
        top         = {  5, 384, 54,  5 },
        topRight    = { 59, 384,  5,  5 },
        left        = {  0, 389,  5, 54 },
        center      = {  5, 389, 54, 54 },
        right       = { 59, 389,  5, 54 },
        bottomLeft  = {  0, 443,  5,  5 },
        bottom      = {  5, 443, 54,  5 },
        bottomRight = { 59, 443,  5,  5 }
    }
    self.roundedUVs = {}
    for key, coords in pairs(pxUVs) do
        self.roundedUVs[key] = GuiUtils.getUVs(coords, {1024, 1024})
    end

    -- Icon Atlas Overlays (from rhm_atlas.dds)
    self.iconOverlay = Overlay.new(panelTexturePath, 0, 0, 1, 1)
    local iconDefs = {
        load            = {0,   256, 64, 64},
        speed           = {320, 256, 64, 64},
        loss            = {256, 256, 64, 64},
        moisture        = {192, 256, 64, 64},
        yield           = {64,  256, 64, 64},
        throughput      = {128, 256, 64, 64},
        weed            = {384, 256, 64, 64},
        area_rate       = {448, 256, 62, 64},
        reset           = {576, 320, 64, 64},
        combine         = {704, 320, 64, 64},
        field           = {64,  320, 64, 64},
        mech_concave    = {578, 256, 62, 64},
        mech_fan        = {640, 256, 64, 64},
        mech_chaffer    = {704, 256, 64, 64},
        mech_sieve      = {768, 256, 64, 64},
        mech_feedrolls  = {832, 256, 64, 64},
        mech_chopper    = {896, 256, 64, 64},
        tab_overview    = {0,   0,   128, 128},
        tab_calibration = {256, 0,   128, 128},
        tab_trip        = {384, 0,   128, 128},
        tab_upgrades    = {640, 0,   128, 128},
        tab_moisture    = {896, 0,   128, 128},
        tab_special     = {0,   128, 128, 128},
    }
    self.iconUVs = {}
    for name, coords in pairs(iconDefs) do
        self.iconUVs[name] = GuiUtils.getUVs(coords, {1024, 1024})
    end

    -- Dedicated Calibration Tablet & Telemetry UI Atlas Slices (from textures/rhm_atlas.dds, 1024x1024)
    self.atlasOverlay = Overlay.new(panelTexturePath, 0, 0, 1, 1)

    -- EN: White sprites and high-contrast indicators for dynamic tinting via overlay:setColor.
    -- UA: Білі спрайти та висококонтрастні індикатори для динамічного тонування через overlay:setColor.
    local uiSlices = {
        dial_disc               = {   2, 450, 124, 124 },
        dial_segment            = { 136, 452,  48, 120 },
        card_telemetry          = { 192, 448, 251,  52 },
        tab_active              = { 456, 448, 171,  28 },
        tab_inactive            = { 636, 448, 171,  28 },
        btn_close               = { 816, 448,  37,  21 },
        tier_badge              = { 864, 448, 106,  21 },
        tab_active_hover        = { 456, 488, 171,  28 },
        tab_inactive_hover      = { 636, 488, 171,  28 },
        btn_close_hover         = { 816, 488,  37,  21 },
        btn_footer_reset        = {   4, 580, 184,  34 },
        btn_footer_action       = { 196, 580, 184,  34 },
        btn_footer_ai           = { 388, 580, 188,  34 },
        pill_crop               = { 584, 580, 117,  21 },
        pill_moisture           = { 708, 580,  90,  21 },
        pill_hp                 = { 808, 580,  84,  21 },
        pill_width              = { 900, 580,  75,  21 },
        slider_track_std        = {   4, 624, 278,  10 },
        slider_track_wide       = { 292, 624, 361,  10 },
        slider_thumb            = { 664, 624,  10,  20 },
        slider_tick             = { 688, 624,   4,  16 },
        btn_step                = { 700, 624,  33,  21 },
        glyph_minus             = { 744, 624,   9,   3 },
        glyph_plus              = { 760, 624,   9,   9 },
        btn_arrow_left          = { 776, 624,  25,  21 },
        btn_arrow_right         = { 808, 624,  25,  21 },
        glyph_arrow_left        = { 840, 624,   9,   9 },
        glyph_arrow_right       = { 856, 624,   9,   9 },
        category_notch          = { 872, 624,   8,  16 },
        glyph_close             = { 888, 624,   8,   8 },
        slider_fill_cap         = { 904, 624,   4,   8 },
        slider_fill_body        = { 916, 624,   8,   8 },
        category_line           = {   4, 656, 753,   2 },
        pill_status_optimal     = {   4, 668,  79,  21 },
        pill_status_warning     = {  92, 668,  79,  21 },
        pill_status_alert       = { 180, 668,  79,  21 },
        pill_value              = { 268, 668, 110,  21 },
        profile_badge_sel       = { 388, 668,  89,  21 },
        profile_badge_unsel     = { 488, 668,  89,  21 },
        btn_step_hover          = { 588, 668,  33,  21 },
        btn_arrow_left_hover    = { 632, 668,  25,  21 },
        btn_arrow_right_hover   = { 668, 668,  25,  21 },
        slider_thumb_hover      = { 704, 668,  10,  20 },
        btn_footer_reset_hover  = {   4, 700, 184,  34 },
        btn_footer_action_hover = { 196, 700, 184,  34 },
        btn_footer_ai_hover     = { 388, 700, 188,  34 },
        btn_footer_load         = { 584, 700, 380,  34 },
        btn_footer_load_hover   = {   4, 744, 380,  34 },
        slider_track_std_hover  = { 396, 744, 278,  10 },
        slider_track_wide_hover = { 396, 764, 361,  10 },
        profile_table_header    = {   4, 784, 763,  21 },
        profile_row_sel         = {   4, 812, 764,  46 },
        profile_row_unsel       = {   4, 864, 764,  46 },
        profile_row_hover       = {   4, 916, 764,  46 },
        profile_row_sel_hover   = {   4, 968, 764,  46 },
        chassis_tl              = { 780, 784,  12,  12 },
        chassis_t               = { 792, 784,  40,  12 },
        chassis_tr              = { 832, 784,  12,  12 },
        chassis_l               = { 780, 796,  12,  40 },
        chassis_c               = { 792, 796,  40,  40 },
        chassis_r               = { 832, 796,  12,  40 },
        chassis_bl              = { 780, 836,  12,  12 },
        chassis_b               = { 792, 836,  40,  12 },
        chassis_br              = { 832, 836,  12,  12 },
        clear_icon_slot         = { 860, 784,  44,  44 },
    }
    self.uiUVs = {}
    for name, coords in pairs(uiSlices) do
        self.uiUVs[name] = GuiUtils.getUVs(coords, {1024, 1024})
    end

    self.showColorSwatches = false
    self.oemTab = 1
    self.oemProfileFilter = 1
    self._oemForecastCache = nil
    self._oemForecastTime = 0
    self._oemForecastKey = ""
    UI_CONFIG.applyNativePalette()

    return self
end

function RHMCombineCalibrationGUI:delete()
    if self.overlay then
        self.overlay:delete()
        self.overlay = nil
    end
    if self.roundedOverlay then
        self.roundedOverlay:delete()
        self.roundedOverlay = nil
    end
    if self.iconOverlay then
        self.iconOverlay:delete()
        self.iconOverlay = nil
    end
    if self.atlasOverlay then
        self.atlasOverlay:delete()
        self.atlasOverlay = nil
    end
    self.roundedUVs = nil
    self.iconUVs = nil
    self.uiUVs = nil
end

---EN: Renders the 9-slice rugged tablet chassis from rhm_atlas.dds (exact corner proportions without stretching).
---UA: Малює 9-slice корпус планшета з rhm_atlas.dds (чіткі кути без розтягування).
function RHMCombineCalibrationGUI:drawChassis9Slice(x, y, w, h, cW, cH)
    if not (self.uiUVs and self.uiUVs["chassis_tl"]) then
        return false
    end
    local midW = math.max(0, w - cW * 2)
    local midH = math.max(0, h - cH * 2)

    self:drawUITexture("chassis_bl", x, y, cW, cH)
    self:drawUITexture("chassis_b",  x + cW, y, midW, cH)
    self:drawUITexture("chassis_br", x + cW + midW, y, cW, cH)

    self:drawUITexture("chassis_l",  x, y + cH, cW, midH)
    self:drawUITexture("chassis_c",  x + cW, y + cH, midW, midH)
    self:drawUITexture("chassis_r",  x + cW + midW, y + cH, cW, midH)

    self:drawUITexture("chassis_tl", x, y + cH + midH, cW, cH)
    self:drawUITexture("chassis_t",  x + cW, y + cH + midH, midW, cH)
    self:drawUITexture("chassis_tr", x + cW + midW, y + cH + midH, cW, cH)
    return true
end

---EN: Converts Figma absolute pixel coordinates to pixel-snapped normalized screen coordinates.
---    Applies topBarShift vertically unless noTopShift is true (used for outer chassis, top brand bar, and raised [X]).
---UA: Переводить пікселі макета у прив'язані до сітки нормалізовані координати екрана.
function RHMCombineCalibrationGUI:figmaToScreen(fX, fY, fW, fH, noTopShift)
    local ui = self.ui
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local artW = UI_CONFIG.layout.artboardW
    local artH = self._oemModalMap and 640 or UI_CONFIG.layout.artboardH
    local shiftedY = (noTopShift or self._oemModalMap) and fY or (fY + UI_CONFIG.layout.topBarShift)
    local baseX = math.floor(ui.x * screenW + 0.5) / screenW
    local baseTopY = math.floor((ui.y + ui.h) * screenH + 0.5) / screenH
    local rawX = baseX + (fX / artW) * ui.w
    local rawW = (fW / artW) * ui.w
    local rawH = (fH / artH) * ui.h
    local rawY = baseTopY - ((shiftedY + fH) / artH) * ui.h
    local x = math.floor(rawX * screenW + 0.5) / screenW
    local y = math.floor(rawY * screenH + 0.5) / screenH
    local w = math.max(1 / screenW, math.floor(rawW * screenW + 0.5) / screenW)
    local h = math.max(1 / screenH, math.floor(rawH * screenH + 0.5) / screenH)
    return x, y, w, h
end

---EN: Renders a dedicated UI texture overlay from rhm_atlas.dds with pixel-snapped bounds and optional color tint.
---UA: Малює текстурний оверлей інтерфейсу з rhm_atlas.dds із прив'язкою до пікселів та можливим тонуванням кольором.
function RHMCombineCalibrationGUI:drawUITexture(keyOrOverlay, x, y, w, h, color)
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local px = math.floor(x * screenW + 0.5) / screenW
    local py = math.floor(y * screenH + 0.5) / screenH
    local pw = math.max(1 / screenW, math.floor(w * screenW + 0.5) / screenW)
    local ph = math.max(1 / screenH, math.floor(h * screenH + 0.5) / screenH)

    local uvs = nil
    if type(keyOrOverlay) == "string" then
        uvs = self.uiUVs and self.uiUVs[keyOrOverlay]
    elseif type(keyOrOverlay) == "table" and keyOrOverlay.render then
        keyOrOverlay:setPosition(px, py)
        keyOrOverlay:setDimension(pw, ph)
        if color then
            local r, g, b, a = resolveColorRGBA(color, 1.0)
            keyOrOverlay:setColor(r, g, b, a)
        else
            keyOrOverlay:setColor(1, 1, 1, 1)
        end
        keyOrOverlay:render()
        return
    end

    if uvs and self.atlasOverlay then
        self.atlasOverlay:setPosition(px, py)
        self.atlasOverlay:setDimension(pw, ph)
        self.atlasOverlay:setUVs(uvs)
        self.atlasOverlay:setRotation(0, 0, 0)
        if color then
            local r, g, b, a = resolveColorRGBA(color, 1.0)
            self.atlasOverlay:setColor(r, g, b, a)
        else
            self.atlasOverlay:setColor(1, 1, 1, 1)
        end
        self.atlasOverlay:render()
    end
end

---EN: Returns the canonical dock slot coordinates beneath the top-right clock bar, snapped to physical screen pixels.
---UA: Повертає координати слота прикріплення під годинником, прив'язані до пікселів.
function RHMCombineCalibrationGUI:getDockedPosition()
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local rawX = 1.0 - self.ui.w - 0.016
    local rawY = math.max(0.04, 0.880 - self.ui.h)
    local dockX = math.floor(rawX * screenW + 0.5) / screenW
    local dockY = math.floor(rawY * screenH + 0.5) / screenH
    return dockX, dockY, self.ui.w, self.ui.h
end

function RHMCombineCalibrationGUI:toggle(vehicle)
    if self.isOpen then
        local currentRoot = getVehicleRoot(self.activeVehicle)
        local newRoot = getVehicleRoot(vehicle)
        self:close()
        if currentRoot ~= nil and newRoot ~= nil and currentRoot ~= newRoot then
            self:open(vehicle)
        end
    else
        self:open(vehicle)
    end
end

function RHMCombineCalibrationGUI:open(vehicle)
    if self.isOpen then return end

    local cv = nil
    if g_realisticHarvestManager and g_realisticHarvestManager.getControlledVehicle then
        cv = g_realisticHarvestManager:getControlledVehicle()
    end
    if not cv then
        if g_localPlayer and g_localPlayer.getCurrentVehicle then
            cv = g_localPlayer:getCurrentVehicle()
        elseif g_currentMission then
            if g_currentMission.getControlledVehicle then
                cv = g_currentMission:getControlledVehicle()
            elseif g_currentMission.controlledVehicle then
                cv = g_currentMission.controlledVehicle
            end
        end
    end

    local callerVehicle = vehicle or cv
    if cv then
        local cvRoot = getVehicleRoot(cv)
        local callerRoot = getVehicleRoot(callerVehicle)
        if not callerRoot or callerRoot ~= cvRoot then
            callerVehicle = cv
        end
    end

    local combineVehicle = callerVehicle
    if combineVehicle and not (combineVehicle.spec_rhm_Combine and combineVehicle.spec_rhm_Combine.isRhmCombine == true) then
        local found = RHM_Api and RHM_Api.findCombine and RHM_Api.findCombine(combineVehicle)
        if found and found.spec_rhm_Combine and found.spec_rhm_Combine.isRhmCombine == true then
            combineVehicle = found
        else
            rhm_log("RHM [UI]: [GUI] No combine with spec_rhm_Combine found in vehicle hierarchy")
            return
        end
    end

    if not combineVehicle or not (combineVehicle.spec_rhm_Combine and combineVehicle.spec_rhm_Combine.isRhmCombine == true) then
        return
    end

    self.isOpen = true

    local cSpec = combineVehicle.spec_rhm_Combine
    if cSpec and (cSpec.packageLevel or 1) >= 3 then
        local nm = g_realisticHarvestManager and g_realisticHarvestManager.notificationManager
        if nm ~= nil and nm.triggerEventTutorial ~= nil then
            nm:triggerEventTutorial(
                "ASYM_STRATEGIES",
                "rhm_tut_strategies_title", "COUPLED CALIBRATION & STRATEGIES",
                "rhm_tut_strategies_msg",
                "Rotor/concave and fan/sieve sliders interact: tighter threshing cuts loss but increases cracked grain; "
                .. "stronger airflow cleans trash but risks blow-over. Tier 3 shows +/- Advisor hints; "
                .. "Tier 4 adds Balanced, Quality, and Max Throughput strategies with Auto-Trim.",
                0
            )
        end
    end

    -- Sync artboard dimensions before docking so frame-1 position & snap slot match exactly
    local aspect = (g_screenWidth or 1920) / (g_screenHeight or 1080)
    self.ui.h = UI_CONFIG.layout.artboardH / 1080.0
    self.ui.w = (UI_CONFIG.layout.artboardW / 1080.0) / aspect
    if not self.hasCustomPosition then
        local dockX, dockY = self:getDockedPosition()
        self.ui.x = dockX
        self.ui.y = dockY
    end

    if RHM_ModCompatibility and RHM_ModCompatibility.onCalibrationGUIOpened then
        RHM_ModCompatibility.onCalibrationGUIOpened()
    end

    g_inputBinding:setShowMouseCursor(true)
    self.isCursorActive = true

    local camTarget = (cv and cv.spec_enterable and cv)
                   or (callerVehicle and callerVehicle.spec_enterable and callerVehicle)
                   or (combineVehicle and combineVehicle.spec_enterable and combineVehicle)

    if camTarget and camTarget.spec_enterable then
        RHMInputUtil.setCameraRotation(camTarget, false, self.savedCameraRotatableInfo)
        RHMInputUtil.setCameraZoom(camTarget, false, self.savedCameraZoomInfo)
    end

    self.activeVehicle = combineVehicle
    self.controllerVehicle = cv or callerVehicle or combineVehicle

    -- Validate active crop on the combine
    if combineVehicle and combineVehicle.spec_rhm_Combine and combineVehicle.spec_rhm_Combine.combineMemory then
        local mem = combineVehicle.spec_rhm_Combine.combineMemory
        local mType = combineVehicle.spec_rhm_Combine.machineType or "grain"
        local mapCrops = RHM_CombineSettingsDatabase:getCropNamesForMachineType(mType, combineVehicle)

        local isValidCrop = false
        local canonicalCurrent = RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName and RHM_CombineSettingsDatabase:getCanonicalCropName(mem.currentCrop)
        if mem.currentCrop and mapCrops then
            for _, c in ipairs(mapCrops) do
                if c == mem.currentCrop or (canonicalCurrent and c == canonicalCurrent) then
                    if mem.currentCrop ~= c then
                        mem:switchCrop(c)
                    end
                    isValidCrop = true
                    break
                end
            end
            if not isValidCrop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.cropAliases then
                local alias = RHM_CombineSettingsDatabase.cropAliases[mem.currentCrop]
                if alias then
                    local canonicalAlias = RHM_CombineSettingsDatabase:getCanonicalCropName(alias)
                    for _, c in ipairs(mapCrops) do
                        if c == alias or (canonicalAlias and c == canonicalAlias) then
                            mem:switchCrop(c)
                            isValidCrop = true
                            break
                        end
                    end
                end
            end
        end

        if not isValidCrop and mapCrops and #mapCrops > 0 then
            local defaultCrop = mapCrops[1]
            local preferred = (mType == "grain" and "WHEAT")
                           or (mType == "root" and "POTATO")
                           or (mType == "forage" and "MAIZE_FORAGE")
                           or (mType == "cotton" and "COTTON")
                           or (mType == "grape" and "GRAPE")
                           or (mType == "olive" and "OLIVE")
            if preferred then
                for _, c in ipairs(mapCrops) do
                    if c == preferred then
                        defaultCrop = preferred
                        break
                    end
                end
            end
            if mem.currentCrop ~= defaultCrop then
                mem:switchCrop(defaultCrop)
            end
            if combineVehicle.spec_rhm_Combine.loadCalculator then
                combineVehicle.spec_rhm_Combine.loadCalculator.currentCrop = defaultCrop
            end
        end
    end
end

function RHMCombineCalibrationGUI:close()
    if not self.isOpen then return end
    if self.isSaveModalOpen then
        self:closeSaveProfileModal()
    end
    self.isOpen = false
    self.isCursorActive = false
    self.draggingSlider = nil
    self.draggingSliderRatio = nil
    self.profileScrollbar = nil
    self.isDraggingProfileScroll = false
    self.profileScrollGrabOffsetY = 0
    self.isDraggingTablet = false
    self.isNearDock = false

    if RHM_ModCompatibility and RHM_ModCompatibility.onCalibrationGUIClosed then
        RHM_ModCompatibility.onCalibrationGUIClosed()
    end

    local vehicle = self.controllerVehicle or (g_realisticHarvestManager and g_realisticHarvestManager:getControlledVehicle()) or self.activeVehicle
    local restoreTarget = (vehicle and vehicle.spec_enterable and vehicle)
                       or (self.activeVehicle and self.activeVehicle.spec_enterable and self.activeVehicle)

    local otherSystemOwnsCursor = false
    if CpHud and CpHud.isHudActive then
        otherSystemOwnsCursor = true
    end
    if AutoDrive and AutoDrive.isEditorModeEnabled and AutoDrive:isEditorModeEnabled() then
        otherSystemOwnsCursor = true
    end
    if VehicleMouseCursor and VehicleMouseCursor._cursorOwned then
        otherSystemOwnsCursor = true
    end

    if not otherSystemOwnsCursor then
        g_inputBinding:setShowMouseCursor(false)
    end

    if restoreTarget and restoreTarget.spec_enterable then
        RHMInputUtil.setCameraRotation(restoreTarget, true, self.savedCameraRotatableInfo)
        RHMInputUtil.setCameraZoom(restoreTarget, true, self.savedCameraZoomInfo)
    end

    self.savedCameraRotatableInfo = {}
    self.savedCameraZoomInfo = {}
    self.activeVehicle = nil
    self.controllerVehicle = nil
    self.hoveredElement = nil
    self.hoveredParameter = nil
end

function RHMCombineCalibrationGUI:cycleCrop(direction)
    local spec = self.activeVehicle and self.activeVehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then return end

    local machineType = spec.machineType or "grain"
    local crops = RHM_CombineSettingsDatabase:getCropNamesForMachineType(machineType, self.activeVehicle)
    if not crops or #crops == 0 then return end

    local current = spec.combineMemory.currentCrop
    local canonicalCurrent = RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName
        and RHM_CombineSettingsDatabase:getCanonicalCropName(current)
    local index = 1

    if current then
        for i, name in ipairs(crops) do
            if name == current or (canonicalCurrent and name == canonicalCurrent) then
                index = i
                break
            end
        end
        if index == 1 and crops[1] ~= current and (not canonicalCurrent or crops[1] ~= canonicalCurrent)
            and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.cropAliases then
            local alias = RHM_CombineSettingsDatabase.cropAliases[current]
            if alias then
                local canonicalAlias = RHM_CombineSettingsDatabase:getCanonicalCropName(alias)
                for i, name in ipairs(crops) do
                    if name == alias or (canonicalAlias and name == canonicalAlias) then
                        index = i
                        break
                    end
                end
            end
        end
        index = index + direction
    else
        index = (direction > 0) and 1 or #crops
    end

    if index > #crops then index = 1 end
    if index < 1 then index = #crops end

    local newCrop = crops[index]
    spec.combineMemory:switchCrop(newCrop)
end

function RHMCombineCalibrationGUI:update(dt)
    if not self.isOpen then return end

    -- Keep mouse cursor explicitly visible while calibration GUI is open
    if g_inputBinding and g_inputBinding.setShowMouseCursor then
        g_inputBinding:setShowMouseCursor(true)
    end

    -- Keep camera rotation and translation blocked while GUI is open
    local vehicle = self.controllerVehicle or (g_realisticHarvestManager and g_realisticHarvestManager:getControlledVehicle()) or self.activeVehicle
    local camTarget = (vehicle and vehicle.spec_enterable and vehicle)
                   or (self.activeVehicle and self.activeVehicle.spec_enterable and self.activeVehicle)
    if camTarget and camTarget.spec_enterable and camTarget.spec_enterable.cameras then
        for _, camera in pairs(camTarget.spec_enterable.cameras) do
            camera.isRotatable = false
            camera.allowTranslation = false
        end
    end

    -- Suppress IC active controller while calibration GUI is open
    if g_currentMission and g_currentMission.interactiveControl then
        if g_currentMission.interactiveControl.activeController ~= nil then
            if type(g_currentMission.interactiveControl.setActiveInteractiveController) == "function" then
                g_currentMission.interactiveControl:setActiveInteractiveController(nil)
            end
        end
    end

    -- Keep VMC cursor overlay suppressed while calibration GUI is open
    if VehicleMouseCursor ~= nil and VehicleMouseCursor._cursorGui ~= nil then
        if VehicleMouseCursor._cursorGui.isOpen then
            VehicleMouseCursor._cursorGui.isOpen = false
        end
        VehicleMouseCursor._cursorOwned = false
    end

    if not self.activeVehicle or self.activeVehicle.isDeleted then
        self:close()
        return
    end

    local cv = nil
    if g_realisticHarvestManager and g_realisticHarvestManager.getControlledVehicle then
        cv = g_realisticHarvestManager:getControlledVehicle()
    end
    if not cv then
        if g_localPlayer and g_localPlayer.getCurrentVehicle then
            cv = g_localPlayer:getCurrentVehicle()
        elseif g_currentMission then
            if g_currentMission.getControlledVehicle then
                cv = g_currentMission:getControlledVehicle()
            elseif g_currentMission.controlledVehicle then
                cv = g_currentMission.controlledVehicle
            end
        end
    end

    -- Strict validation: player must remain inside the active combine's vehicle hierarchy
    local isEntered = false
    if cv and self.activeVehicle then
        local cvRoot = getVehicleRoot(cv)
        local activeRoot = getVehicleRoot(self.activeVehicle)
        if cvRoot == activeRoot then
            isEntered = true
        else
            local combineInCv = RHM_Api and RHM_Api.findCombine and RHM_Api.findCombine(cv)
            if combineInCv and combineInCv == self.activeVehicle then
                isEntered = true
            end
        end
    end

    if not isEntered then
        self:close()
        return
    end

    if self.draggingSlider and Input and Input.isMouseButtonPressed and not Input.isMouseButtonPressed(Input.MOUSE_BUTTON_LEFT) then
        self.draggingSlider = nil
        self.draggingSliderRatio = nil
    end

    if self.isDraggingProfileScroll and Input and Input.isMouseButtonPressed and not Input.isMouseButtonPressed(Input.MOUSE_BUTTON_LEFT) then
        self.isDraggingProfileScroll = false
        self.profileScrollGrabOffsetY = 0
    end

    if self.isDraggingTablet and Input and Input.isMouseButtonPressed and not Input.isMouseButtonPressed(Input.MOUSE_BUTTON_LEFT) then
        self.isDraggingTablet = false
        if self.hasMovedTablet then
            if self.isNearDock then
                local dockX, dockY = self:getDockedPosition()
                self.ui.x = dockX
                self.ui.y = dockY
                self.hasCustomPosition = false
            else
                self.hasCustomPosition = true
            end
        end
        self.isNearDock = false
    end

    -- Sample authentic rolling telemetry for live curve graphs every 400ms
    local now = g_time or 0
    if now - (self.telemetryHistory.lastSampleTime or 0) >= 400 then
        self.telemetryHistory.lastSampleTime = now
        local spec = self.activeVehicle.spec_rhm_Combine
        local currentLoad = 0
        if spec then
            currentLoad = (spec.data and spec.data.load)
                or (spec.loadCalculator and spec.loadCalculator.getEngineLoad and spec.loadCalculator:getEngineLoad())
                or ((spec.loadCalculator and spec.loadCalculator.engineLoad or 0) * 100)
        end
        local lRatio = math.max(0.05, math.min(1.0, currentLoad / 100.0))
        table.remove(self.telemetryHistory.load, 1)
        table.insert(self.telemetryHistory.load, lRatio)

        local effVal = 0.98
        local lossVal = 0.005
        local mem = spec and spec.combineMemory
        if mem and mem.currentCrop then
            local harvestCtx = self:getHarvestContext(spec.machineType)
            local effP, lossP = mem:checkSettingsForCrop(mem.currentCrop, harvestCtx)
            effVal = math.max(0.10, math.min(1.0, (100.0 - (effP or 0)) / 100.0))
            lossVal = math.max(0.02, math.min(1.0, ((lossP or 0) + 0.1) / 3.0))
        end
        table.remove(self.telemetryHistory.eff, 1)
        table.insert(self.telemetryHistory.eff, effVal)

        table.remove(self.telemetryHistory.loss, 1)
        table.insert(self.telemetryHistory.loss, lossVal)
    end
end

---EN: Draws magnetic green glowing docking silhouette showing target attachment edge.
---UA: Малює зелену пульсуючу рамку магнітного слота в області прикріплення меню.
function RHMCombineCalibrationGUI:drawDockSnapPlaceholder(dockX, dockY, dockW, dockH)
    if not self.roundedOverlay or not self.roundedUVs then return end

    local padX = 0.003
    local padY = 0.003
    local slotX = dockX - padX
    local slotY = dockY - padY
    local slotW = dockW + (padX * 2)
    local slotH = (dockH or self.ui.h) + (padY * 2)

    local greenBase = {0.61, 0.85, 0.15, 1.0}
    local pulse = 0.85 + 0.15 * math.sin((g_time or 0) * 0.008)
    local r = greenBase[1] * pulse
    local g = greenBase[2] * pulse
    local b = greenBase[3] * pulse

    -- Outer rounded outline in magnetic glowing green
    self:drawPanelBackground(slotX, slotY, slotW, slotH, {r, g, b, 0.85}, 8)

    -- Inner cutout for glowing border effect
    local thickness = 0.0015
    local inX = slotX + thickness
    local inY = slotY + thickness
    local inW = slotW - (thickness * 2)
    local inH = slotH - (thickness * 2)
    self:drawPanelBackground(inX, inY, inW, inH, {0.04, 0.08, 0.02, 0.50}, 7)
end

---EN: Draws an industrial corner allen fastener/bolt.
---UA: Малює шестигранний металевий болт кріплення на кутах корпусу.
function RHMCombineCalibrationGUI:drawAtlasIcon(name, x, y, size, color)
    local uvs = self.iconUVs and self.iconUVs[name]
    if not uvs or not self.iconOverlay then return end
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local aspect = screenW / screenH
    local w = size / aspect
    local h = size
    local r, g, b, a = resolveColorRGBA(color, 1.0)
    self.iconOverlay:setPosition(x, y)
    self.iconOverlay:setDimension(w, h)
    self.iconOverlay:setUVs(uvs)
    self.iconOverlay:setColor(r, g, b, a or 1.0)
    self.iconOverlay:render()
end

---EN: Probes GIANTS Engine 10 native GUI color presets and HUD color tables.
---UA: Досліджує системні пресети кольорів GUI та HUD базової гри GIANTS Engine 10.
function RHMCombineCalibrationGUI:inspectNativeColors()
    if self.cachedNativeColors then return self.cachedNativeColors end

    local colors = {}
    local seen = {}

    local function parseColor(val)
        if type(val) == "table" then
            if val[1] ~= nil and type(val[1]) == "number" then
                return { val[1], val[2] or val[1], val[3] or val[1], val[4] or 1.0 }
            elseif val.r ~= nil then
                return { val.r, val.g, val.b, val.a or 1.0 }
            end
        elseif type(val) == "string" then
            if string.find(val, "px") or string.find(val, "pt") then return nil end
            local p = {}
            for n in string.gmatch(val, "%S+") do
                local num = tonumber(n)
                if not num or num < 0 or num > 1.05 then
                    return nil
                end
                table.insert(p, num)
            end
            if #p == 3 then
                return { p[1], p[2], p[3], 1.0 }
            elseif #p == 4 then
                return { p[1], p[2], p[3], p[4] }
            end
        end
        return nil
    end

    local function addColor(name, raw, source)
        if not name or seen[name] then return end
        local c = parseColor(raw)
        if c then
            seen[name] = true
            table.insert(colors, { name = name, color = c, source = source })
        end
    end

    -- 1. Official FS25 Engine HUD warning, danger & alert colors
    addColor("WarningDisplay.ALERT_RED", { 0.7796, 0.0578, 0.0612, 1.00 }, "WarningDisplay.lua")
    addColor("SpeedMeter.CRITICAL_RED", { 1.0000, 0.1233, 0.0000, 1.00 }, "SpeedMeterDisplay.lua")
    addColor("SpeedMeter.WARNING_ORANGE", { 1.0000, 0.4287, 0.0006, 1.00 }, "SpeedMeterDisplay.lua")
    addColor("SpeedMeter.DEF_BLUE", { 0.0097, 0.4287, 0.6445, 1.00 }, "SpeedMeterDisplay.lua")

    -- 2. Probe HUD.COLOR (Standard GIANTS Engine HUD table)
    if HUD and HUD.COLOR and type(HUD.COLOR) == "table" then
        for name, raw in pairs(HUD.COLOR) do
            addColor("HUD." .. tostring(name), raw, "HUD.COLOR")
        end
    end

    -- 3. Probe g_gui.presets (The master table of all $preset_ definitions in FS25!)
    if g_gui and g_gui.presets and type(g_gui.presets) == "table" then
        for name, raw in pairs(g_gui.presets) do
            local sName = tostring(name)
            local lower = string.lower(sName)
            if string.find(lower, "color") or string.find(lower, "red") or string.find(lower, "green")
               or string.find(lower, "orange") or string.find(lower, "yellow") or string.find(lower, "blue")
               or string.find(lower, "white") or string.find(lower, "black") or string.find(lower, "grey")
               or string.find(lower, "gray") or string.find(lower, "dark") or string.find(lower, "light")
               or string.find(lower, "highlight") or string.find(lower, "disabled") then
                addColor("preset_" .. sName, raw, "g_gui.presets")
            end
        end
    end

    -- 4. Probe known FS25 GUI profiles
    local knownProfiles = {
        "button", "baseReference", "header", "rhmListItem", "rhmRowCellCenter", "rhmCardSurface"
    }
    if g_gui and g_gui.getProfile then
        for _, pName in ipairs(knownProfiles) do
            local p = g_gui:getProfile(pName)
            if p and type(p) == "table" then
                if p.imageColor then addColor(pName .. ".imageColor", p.imageColor, "profile") end
                if p.textColor then addColor(pName .. ".textColor", p.textColor, "profile") end
                if p.color then addColor(pName .. ".color", p.color, "profile") end
                if p.textSelectedColor then addColor(pName .. ".textSelectedColor", p.textSelectedColor, "profile") end
                if p.imageSelectedColor then addColor(pName .. ".imageSelectedColor", p.imageSelectedColor, "profile") end
            end
        end
    end

    -- Log all to log.txt for complete transparent analysis
    if not self._nativeColorsLogged then
        self._nativeColorsLogged = true
        rhm_log(string.format("RHM [NativeColors]: Probed %d native game colors from engine:", #colors))
        for _, item in ipairs(colors) do
            local r, g, b, a = item.color[1], item.color[2], item.color[3], item.color[4]
            local hexR = math.floor(math.max(0, math.min(1, r)) * 255 + 0.5)
            local hexG = math.floor(math.max(0, math.min(1, g)) * 255 + 0.5)
            local hexB = math.floor(math.max(0, math.min(1, b)) * 255 + 0.5)
            rhm_log(string.format("  - %-32s = RGBA(%.4f, %.4f, %.4f, %.4f)  #%02X%02X%02X  [%s]",
                item.name, r, g, b, a, hexR, hexG, hexB, item.source or "engine"))
        end
    end

    self.cachedNativeColors = colors
    return colors
end

---EN: Renders live test squares on screen with colors probed directly from the base game.
---UA: Малює на екрані тестові кольорові квадрати з кольорами, взятими напряму з базової гри.
function RHMCombineCalibrationGUI:drawNativeColorSwatches()
    if not self.showColorSwatches then return end

    local colors = self:inspectNativeColors()
    if not colors or #colors == 0 then return end

    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local aspect = screenW / screenH

    -- 2-Column layout to display up to 26 colors simultaneously
    local numItems = #colors
    local itemsPerCol = math.min(13, math.ceil(numItems / 2))
    local colW = 0.170
    local panelW = (numItems > 13) and (colW * 2 + 0.024) or (colW + 0.016)
    local itemH = 0.023
    local headerH = 0.038
    local panelH = headerH + (itemsPerCol * itemH) + 0.012
    local panelX = 0.016
    local panelY = math.max(0.04, 0.880 - panelH)

    -- Semi-transparent dark container panel
    self:drawRect(panelX, panelY, panelW, panelH, {0.012, 0.012, 0.012, 0.94})
    self:drawBorder(panelX, panelY, panelW, panelH, {0.30, 0.30, 0.30, 1.0}, 1)

    -- Header title
    local fScale = self.ui.h / UI_CONFIG.layout.artboardH
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    safeSetTextColor(UI_CONFIG.colors.accent)
    local titleSize = 10.5 * fScale
    renderText(panelX + 0.008, panelY + panelH - 0.020, titleSize, "FS25 NATIVE ENGINE COLORS")

    -- Close [X] button for the swatch panel
    local closeX = panelX + panelW - 0.022
    local closeY = panelY + panelH - 0.024
    local closeW = 0.016
    local closeH = 0.016
    self:drawRect(closeX, closeY, closeW, closeH, {0.35, 0.10, 0.10, 0.85})
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextColor(1, 1, 1, 1)
    renderText(closeX + closeW * 0.5, closeY + (closeH - 9.0 * fScale * 0.72) * 0.5, 9.0 * fScale, "X")
    table.insert(self.buttons, {
        x = closeX, y = closeY, w = closeW, h = closeH,
        callback = function() self.showColorSwatches = false end
    })

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(false)
    safeSetTextColor(UI_CONFIG.colors.textDim)
    local subSize = 8.0 * fScale
    renderText(panelX + 0.008, panelY + panelH - 0.032, subSize, string.format("Live engine probe: %d colors discovered (Red, Orange, Lime, Blue, Grayscale)", numItems))

    -- Horizontal line under title
    self:drawRect(panelX + 0.008, panelY + panelH - 0.036, panelW - 0.016, 1 / screenH, {0.35, 0.35, 0.35, 0.60})

    -- Render swatch items across 1 or 2 columns
    for idx, item in ipairs(colors) do
        if idx <= itemsPerCol * 2 then
            local col = (idx <= itemsPerCol) and 1 or 2
            local row = (col == 1) and (idx - 1) or (idx - itemsPerCol - 1)

            local c = item.color
            local sqSize = itemH * 0.72
            local sqW = sqSize / aspect
            local colStartX = (col == 1) and (panelX + 0.008) or (panelX + colW + 0.016)
            local itemY = panelY + panelH - 0.040 - (row + 1) * itemH
            local sqX = colStartX
            local sqY = itemY + (itemH - sqSize) * 0.5

            -- Filled color square
            self:drawRect(sqX, sqY, sqW, sqSize, c)
            -- Outline around square so dark/black swatches don't disappear
            self:drawBorder(sqX, sqY, sqW, sqSize, {0.55, 0.55, 0.55, 0.85}, 1)

            -- Text label next to square
            local labelX = sqX + sqW + 0.005
            local hexR = math.floor(math.max(0, math.min(1, c[1])) * 255 + 0.5)
            local hexG = math.floor(math.max(0, math.min(1, c[2])) * 255 + 0.5)
            local hexB = math.floor(math.max(0, math.min(1, c[3])) * 255 + 0.5)
            local hexStr = string.format("#%02X%02X%02X", hexR, hexG, hexB)

            -- Shorten display name for compact view
            local shortName = item.name
            if string.len(shortName) > 22 then
                shortName = string.sub(shortName, 1, 20) .. ".."
            end

            setTextBold(true)
            setTextColor(1.0, 1.0, 1.0, 0.95)
            renderText(labelX, sqY + sqSize * 0.48, 8.0 * fScale, shortName)

            setTextBold(false)
            setTextColor(0.70, 0.74, 0.78, 0.85)
            renderText(labelX, sqY, 7.0 * fScale, string.format("%s (%.2f, %.2f, %.2f)", hexStr, c[1], c[2], c[3]))
        end
    end

    self:_resetTextState()
end

function RHMCombineCalibrationGUI:draw()
    if not self.isOpen then return end
    if not (g_currentMission and g_currentMission.hud) then return end

    self:_resetTextState()

    self.buttons = {}
    self.sliders = {}
    self.hoveredParameter = nil
    self.profileScrollbar = nil

    UI_CONFIG.applyNativePalette()

    local ui = self.ui
    local spec = self.activeVehicle and self.activeVehicle.spec_rhm_Combine
    local memory = spec and spec.combineMemory
    if not memory and self.activeVehicle and rhm_Combine and rhm_Combine.getOrInitCombineMemory then
        memory = rhm_Combine.getOrInitCombineMemory(self.activeVehicle)
    end

    local machineType = spec and (spec.machineType or (memory and memory.machineType)) or "grain"
    local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(machineType)
    local packageLevel = (spec and spec.packageLevel) or 1
    local theme = getEffectiveTheme(packageLevel, self.activeVehicle)
    local harvestContext = self:getHarvestContext(machineType)
    local cachedCropSettings = (RHM_CombineSettingsDatabase and memory and memory.currentCrop)
        and RHM_CombineSettingsDatabase:getSettingsForCrop(memory.currentCrop, harvestContext)
        or nil

    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local aspect = screenW / screenH

    local activeArtH = (RHM_CombineOEMTerminal and RHM_CombineOEMTerminal.ART_H) or UI_CONFIG.layout.artboardH

    -- Unified 4-tab OEM Terminal dimensions (802 x 640 fixed)
    ui.h = activeArtH / 1080.0
    ui.w = (UI_CONFIG.layout.artboardW / 1080.0) / aspect

    -- Docked canonical position calculation
    local dockX, dockY, dockW, _ = self:getDockedPosition()
    if not self.hasCustomPosition and not self.isDraggingTablet then
        ui.x = dockX
        ui.y = dockY
    end

    -- If currently dragging near docking zone: show magnetic green slot placeholder!
    if self.isDraggingTablet and self.isNearDock then
        self:drawDockSnapPlaceholder(dockX, dockY, dockW, ui.h)
    end

    if RHM_CombineOEMTerminal ~= nil then
        RHM_CombineOEMTerminal.draw(self, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, theme)
    end

    -- Scroll Wheel Handling
    if self.lastScrollTimeStamp + self.scrollDelayMs < g_time then
        local mx, my = self.mouseX, self.mouseY
        if (not mx or not my or (mx == 0 and my == 0)) and g_lastMousePosX and g_lastMousePosY then
            mx, my = g_lastMousePosX, g_lastMousePosY
        end
        if mx and my and mx >= ui.x and mx <= ui.x + ui.w and my >= ui.y and my <= ui.y + ui.h then
            if Input.isMouseButtonPressed(Input.MOUSE_BUTTON_WHEEL_UP) then
                self.lastScrollTimeStamp = g_time
                self:handleWheelScroll(1, mx, my)
            elseif Input.isMouseButtonPressed(Input.MOUSE_BUTTON_WHEEL_DOWN) then
                self.lastScrollTimeStamp = g_time
                self:handleWheelScroll(-1, mx, my)
            end
        end
    end

    -- 6. Live Native Game Colors Swatch Panel (interactive engine probe)
    if self.showColorSwatches then
        self:drawNativeColorSwatches()
    end

    -- 7. Modal Overlay for Custom Named Profile Saving
    if self.isSaveModalOpen then
        self._oemModalMap = true
        self:drawSaveProfileModal(spec, memory, ui.h / activeArtH)
        self._oemModalMap = false
    end

    self:_resetTextState()
end

---EN: Robust detection of attached cutter working width across FS25 engine hierarchies.
---UA: Надійне визначення робочої ширини під'єднаної жатки у FS25.
function RHMCombineCalibrationGUI:getCutterWorkingWidth(v)
    if not v then return 0 end
    local w = 0

    -- 1. Try public API first
    if RHM_Api and RHM_Api.getWorkingWidth then
        local rawW = RHM_Api.getWorkingWidth(v)
        if rawW and tonumber(rawW) and tonumber(rawW) > 0 then
            w = math.max(w, tonumber(rawW))
        end
    end

    -- 2. Try loadCalculator lastHeaderWidth
    local spec = v.spec_rhm_Combine
    if w == 0 and spec and spec.loadCalculator and spec.loadCalculator.lastHeaderWidth and spec.loadCalculator.lastHeaderWidth > 0 then
        w = math.max(w, spec.loadCalculator.lastHeaderWidth)
    end

    -- 3. Check attached cutters and implements hierarchy recursively
    local candidates = {}
    local visited = {}
    local function collectImplements(veh)
        if not veh or visited[veh] then return end
        visited[veh] = true
        table.insert(candidates, veh)
        if veh.getAttachedImplements then
            for _, impl in pairs(veh:getAttachedImplements()) do
                if impl.object then
                    collectImplements(impl.object)
                end
            end
        end
    end

    if rhm_Combine and rhm_Combine.getAllAttachedCutters then
        local cutters = rhm_Combine.getAllAttachedCutters(v)
        for c, _ in pairs(cutters) do
            collectImplements(c)
        end
    end
    collectImplements(v)

    for _, obj in ipairs(candidates) do
        -- Direct getWorkingWidth
        if obj.getWorkingWidth then
            local raw = obj:getWorkingWidth()
            if raw and tonumber(raw) and tonumber(raw) > 0 then w = math.max(w, tonumber(raw)) end
        end
        if obj.spec_cutter and obj.spec_cutter.workingWidth and obj.spec_cutter.workingWidth > 0 then
            w = math.max(w, obj.spec_cutter.workingWidth)
        end
        if obj.spec_cutter and obj.spec_cutter.cutterWorkWidth and obj.spec_cutter.cutterWorkWidth > 0 then
            w = math.max(w, obj.spec_cutter.cutterWorkWidth)
        end
        -- AI markers (distance between left and right marker nodes)
        if obj.getAIMarkers then
            local mLeft, mRight = obj:getAIMarkers()
            if mLeft and mRight and MathUtil and getWorldTranslation then
                local x1, _, z1 = getWorldTranslation(mLeft)
                local x2, _, z2 = getWorldTranslation(mRight)
                local markerDist = MathUtil.vector2Length(x2 - x1, z2 - z1)
                if markerDist and markerDist > 0 then
                    w = math.max(w, markerDist)
                end
            end
        end
        -- Work Areas
        if obj.spec_workArea and obj.spec_workArea.workAreas and MathUtil and getWorldTranslation then
            for _, wa in pairs(obj.spec_workArea.workAreas) do
                if wa.start and wa.width then
                    local sx, _, sz = getWorldTranslation(wa.start)
                    local wx, _, wz = getWorldTranslation(wa.width)
                    local areaWidth = MathUtil.vector2Length(wx - sx, wz - sz)
                    if areaWidth and areaWidth > 0 then w = math.max(w, areaWidth) end
                end
            end
        end
        -- StoreManager item specs
        if obj.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename then
            local item = g_storeManager:getItemByXMLFilename(obj.configFileName)
            if item and item.specs and item.specs.workingWidth then
                local num = tonumber(string.match(tostring(item.specs.workingWidth), "%d+%.?%d*"))
                if num and num > 0 then w = math.max(w, num) end
            end
        end
        -- StoreData xml File
        if obj.xmlFile and obj.xmlFile.getValue then
            local rawXML = obj.xmlFile:getValue("vehicle.storeData.specs.workingWidth")
            if rawXML then
                local num = tonumber(string.match(tostring(rawXML), "%d+%.?%d*"))
                if num and num > 0 then w = math.max(w, num) end
            end
        end
    end

    return w
end

---EN: Draws the top header bar with model title, brand terminal name, environmental pills, tier badge, and exit [X].
---UA: Малює верхній заголовок із назвою моделі, маркуванням терміналу, пігулками характеристик, рівнем та [X].
function RHMCombineCalibrationGUI:openSaveProfileDialog(memory)
    if not memory then return end
    local cropName = memory.currentCrop or "WHEAT"
    local cropTitle = cropName
    if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName then
        cropTitle = RHM_CombineSettingsDatabase:getCropDisplayName(cropName)
    end

    local v = self.activeVehicle
    local spec = v and v.spec_rhm_Combine
    local isMoistureEnabled = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false)
    local moist = isMoistureEnabled and ((spec and spec.data and spec.data.moisture) or 0) or 0
    if isMoistureEnabled and moist <= 0 and RHM_MoistureAdapter and RHM_MoistureAdapter.getStandingCropMoisture then
        local fillType = (spec and spec.lastFillType) or cropName
        moist = RHM_MoistureAdapter.getStandingCropMoisture(v, fillType) or 0
    end
    local mLimit = (spec and spec.data and spec.data.moistureLimit) or 14.0
    local mMode = (spec and spec.data and spec.data.moistureMode) or "grain"
    if (not mLimit or mLimit <= 0) and RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit then
        mLimit = RHM_MoistureAdapter.getCropMoistureLimit(cropName, spec and spec.lastFillType, spec and spec.machineType, spec and spec.data and spec.data.isPickup) or 14.0
    end

    local condTag = ""
    if moist > (mLimit + 1.5) then
        condTag = (mMode == "soil") and string.format("Mud %.0f%%", moist) or string.format("Wet %.0f%%", moist)
    elseif moist > 0 then
        condTag = string.format("Dry %.0f%%", moist)
    end

    local defaultName = tostring(cropTitle or cropName)
    if condTag ~= "" then
        defaultName = string.format("%s - %s", defaultName, condTag)
    end

    self.saveModalCropName = cropName
    self.saveModalCropTitle = tostring(cropTitle or cropName)
    self.saveModalText = defaultName
    self.isSaveModalOpen = true
    self.saveModalCursorTimer = 0

    if g_inputBinding and g_inputBinding.setContext then
        g_inputBinding:setContext("RHM_PROFILE_INPUT", true, false)
        self._hasProfileInputContext = true
    end
end

function RHMCombineCalibrationGUI:closeSaveProfileModal()
    if not self.isSaveModalOpen then return end
    self.isSaveModalOpen = false
    if self._hasProfileInputContext and g_inputBinding and g_inputBinding.revertContext then
        g_inputBinding:revertContext(false)
    end
    self._hasProfileInputContext = false
end

function RHMCombineCalibrationGUI:confirmSaveProfileModal(memory)
    memory = memory or (self.activeVehicle and self.activeVehicle.spec_rhm_Combine and self.activeVehicle.spec_rhm_Combine.combineMemory)
    if not memory then
        self:closeSaveProfileModal()
        return
    end
    local cropName = self.saveModalCropName or memory.currentCrop or "WHEAT"
    local rawText = tostring(self.saveModalText or ""):match("^%s*(.-)%s*$")
    if not rawText or rawText == "" then
        rawText = tostring(self.saveModalCropTitle or cropName)
    end

    if memory.saveCurrentProfileNamed then
        memory:saveCurrentProfileNamed(rawText, cropName)
    elseif memory.saveCurrentProfile then
        memory:saveCurrentProfile(cropName)
    end

    self:closeSaveProfileModal()
    local msg = string.format((g_i18n and g_i18n:hasText("rhm_msg_profile_saved") and g_i18n:getText("rhm_msg_profile_saved")) or "Profile saved: %s", rawText)
    if RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
        RHM_NotificationManager.INSTANCE:showNotification("Realistic Harvesting", msg, 4000)
    end
end

function RHMCombineCalibrationGUI:appendSaveModalTag(tagStr)
    if not tagStr or tagStr == "" then return end
    local cur = tostring(self.saveModalText or ""):match("^%s*(.-)%s*$") or ""
    if cur == "" then
        self.saveModalText = tagStr
    elseif not string.find(string.upper(cur), string.upper(tagStr), 1, true) then
        local candidate = cur .. " - " .. tagStr
        local maxLen = 38
        local len = (utf8Strlen and utf8Strlen(candidate)) or string.len(candidate)
        if len <= maxLen then
            self.saveModalText = candidate
        end
    end
end

function RHMCombineCalibrationGUI:drawSaveProfileModal(spec, memory, fScale)
    local ui = self.ui
    fScale = fScale or (ui.h / UI_CONFIG.layout.artboardH)

    -- Discard underlying tablet buttons/sliders while modal is active so clicks only hit modal controls
    self.buttons = {}
    self.sliders = {}

    -- Modal card in 802x573 artboard coordinates (540 x 252, centered cleanly below the 3 telemetry cards)
    local mFX, mFY, mFW, mFH = 131, 184, 540, 252
    local mX, mY, mW, mH = self:figmaToScreen(mFX, mFY, mFW, mFH)

    -- 1. Render 9-slice rugged tablet mini-chassis from rhm_atlas.dds (exact 12px bezel corners without stretching)
    local _, _, cW, cH = self:figmaToScreen(0, 0, 12, 12)
    if not self:drawChassis9Slice(mX, mY, mW, mH, cW, cH) then
        self:drawRoundedBox(mX, mY, mW, mH, UI_CONFIG.colors.chassisBg, UI_CONFIG.colors.cardBorder, 8, 2)
    end

    -- 2. Section Header: green category_notch (8x16) + Bold Title + Crop tier_badge (106x21) + category_line (2px)
    local nX, nY, nW, nH = self:figmaToScreen(mFX + 24, mFY + 22, UI_CONFIG.layout.notchW, UI_CONFIG.layout.notchH)
    if self.uiUVs and self.uiUVs["category_notch"] then
        self:drawUITexture("category_notch", nX, nY, nW, nH)
    end

    local titleStr = (g_i18n and g_i18n:hasText("rhm_ui_btn_save_profile")) and string.upper(g_i18n:getText("rhm_ui_btn_save_profile")) or "SAVE PROFILE"
    local hX, hY, _, hH = self:figmaToScreen(mFX + 38, mFY + 22, 300, 16)
    local hFont = 12.0 * fScale
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    safeSetTextColor(UI_CONFIG.colors.textWhite)
    renderText(hX, hY + (hH - hFont * 0.72) * 0.5, hFont, titleStr)

    -- Crop badge on top-right of modal header using native 106x21 tier_badge slice
    local cropBadge = string.upper(tostring(self.saveModalCropTitle or (memory and memory.currentCrop) or "CROP"))
    local bX, bY, bW, bH = self:figmaToScreen(mFX + mFW - 24 - 106, mFY + 19, 106, 21)
    if self.uiUVs and self.uiUVs["tier_badge"] then
        self:drawUITexture("tier_badge", bX, bY, bW, bH)
    end
    local bFont = 9.5 * fScale
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    safeSetTextColor(UI_CONFIG.colors.tierBadgeText)
    renderText(bX + bW * 0.5, bY + (bH - bFont * 0.72) * 0.5, bFont, cropBadge)

    -- Native category divider line
    local dlX, dlY, dlW, dlH = self:figmaToScreen(mFX + 24, mFY + 47, mFW - 48, 2)
    if self.uiUVs and self.uiUVs["category_line"] then
        self:drawUITexture("category_line", dlX, dlY, dlW, dlH)
    else
        self:drawRect(dlX, dlY, dlW, dlH, UI_CONFIG.colors.dividerLine)
    end

    -- 3. Text Input Box using native profile_row_unsel (46px height) + left green active indicator bar
    local inX, inY, inW, inH = self:figmaToScreen(mFX + 24, mFY + 60, mFW - 48, 42)
    if self.uiUVs and self.uiUVs["profile_row_unsel"] then
        self:drawUITexture("profile_row_unsel", inX, inY, inW, inH)
    else
        self:drawRoundedBox(inX, inY, inW, inH, UI_CONFIG.colors.cardBg, UI_CONFIG.colors.cardBorder, 5, 2)
    end
    local barX, barY, barW, barH = self:figmaToScreen(mFX + 32, mFY + 70, 4, 22)
    if self.uiUVs and self.uiUVs["slider_tick"] then
        self:drawUITexture("slider_tick", barX, barY, barW, barH, UI_CONFIG.colors.accent)
    end

    self.saveModalCursorTimer = ((self.saveModalCursorTimer or 0) + 16) % 1000
    local cursorChar = (self.saveModalCursorTimer < 520) and "|" or ""
    local shownText = tostring(self.saveModalText or "") .. cursorChar

    local txtX, _, _, _ = self:figmaToScreen(mFX + 46, mFY + 60, mFW - 140, 42)
    local inFont = 13.5 * fScale
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    safeSetTextColor(UI_CONFIG.colors.textWhite)
    renderText(txtX, inY + (inH - inFont * 0.72) * 0.5, inFont, shownText)

    -- [CLEAR] pill inside the right edge of the input box (native 79x21 pill_status_alert)
    local clrX, clrY, clrW, clrH = self:figmaToScreen(mFX + mFW - 24 - 88, mFY + 70, 79, 21)
    self:drawButton(clrX, clrY, clrW, clrH, "CLEAR", function()
        self.saveModalText = tostring(self.saveModalCropTitle or "")
    end, UI_CONFIG.colors.statusAlertBg, UI_CONFIG.colors.statusAlertBrd, true, 9.0 * fScale, UI_CONFIG.colors.statusAlertTxt, 4, "pill_status_alert")

    -- 4. Quick Context Tag Chips Row: 5 exact 89x21 native profile_badge_unsel pills (zero distortion!)
    local v = self.activeVehicle
    local moist = (spec and spec.data and spec.data.moisture) or 0
    local wetTag = (moist > 0) and string.format("Wet %.0f%%", moist) or "Wet"
    local dryTag = (moist > 0) and string.format("Dry %.0f%%", moist) or "Dry"
    local vehName = (v and v.getName and v:getName()) or "Combine"
    if utf8Strlen and utf8Substr and utf8Strlen(vehName) > 11 then
        vehName = utf8Substr(vehName, 0, 11)
    elseif string.len(vehName) > 11 then
        vehName = string.sub(vehName, 1, 11)
    end
    local fieldId = (spec and spec.trip and spec.trip.fieldId and spec.trip.fieldId > 0 and spec.trip.fieldId)
        or (spec and spec._lastDetectedFieldId and spec._lastDetectedFieldId > 0 and spec._lastDetectedFieldId)
        or 0
    local fieldTag = (fieldId > 0) and string.format("Field %d", fieldId) or "Field 1"
    local loadVal = (memory and memory.currentSettings and memory.currentSettings.targetEngineLoad) or 90
    local loadTag = string.format("Load %d%%", loadVal)

    local chips = {
        { label = "+ " .. dryTag,   action = function() self:appendSaveModalTag(dryTag) end },
        { label = "+ " .. wetTag,   action = function() self:appendSaveModalTag(wetTag) end },
        { label = "+ " .. vehName,  action = function() self:appendSaveModalTag(vehName) end },
        { label = "+ " .. fieldTag, action = function() self:appendSaveModalTag(fieldTag) end },
        { label = "+ " .. loadTag,  action = function() self:appendSaveModalTag(loadTag) end },
    }

    local chipY = mFY + 116
    local chipW = 89 -- Exact 1:1 width of profile_badge_unsel (89x21)
    local chipH = 21 -- Exact 1:1 height of profile_badge_unsel (89x21)
    local chipGap = 11 -- 5 * 89 + 4 * 11 = 445 + 44 = 489px (matches mFW - 48 = 492px!)
    for idx, ch in ipairs(chips) do
        local cFX = mFX + 25 + (idx - 1) * (chipW + chipGap)
        local cX, cY, cW, cH = self:figmaToScreen(cFX, chipY, chipW, chipH)
        local isChipHov = self:checkHover(cX, cY, cW, cH)
        local chipTex = isChipHov and "pill_status_optimal" or "profile_badge_unsel"
        local chipTxtCol = isChipHov and UI_CONFIG.colors.statusOptimalTxt or UI_CONFIG.colors.tabInactiveText
        self:drawButton(cX, cY, cW, cH, ch.label, ch.action,
            UI_CONFIG.colors.cardBg, UI_CONFIG.colors.cardBorder, true, 9.0 * fScale, chipTxtCol, 4, chipTex)
    end

    -- 5. Subtle keyboard hint text & bottom divider line
    local _, hintY, _, _ = self:figmaToScreen(mFX + 24, mFY + 154, mFW - 48, 16)
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(false)
    safeSetTextColor(UI_CONFIG.colors.textDim)
    renderText(mX + mW * 0.5, hintY, 9.5 * fScale, "Type custom name on keyboard or click quick tags above  |  Enter = Save  |  Esc = Cancel")

    local flX, flY, flW, flH = self:figmaToScreen(mFX + 24, mFY + 182, mFW - 48, 2)
    if self.uiUVs and self.uiUVs["category_line"] then
        self:drawUITexture("category_line", flX, flY, flW, flH)
    end

    -- 6. Modal Footer Buttons: exact 1:1 native 184x34 btn_footer_action and 188x34 btn_footer_ai!
    local btnCancelTxt = (g_i18n and g_i18n:hasText("button_cancel") and string.upper(g_i18n:getText("button_cancel"))) or "CANCEL"
    local btnSaveTxt = (g_i18n and g_i18n:hasText("rhm_ui_btn_save_profile") and string.upper(g_i18n:getText("rhm_ui_btn_save_profile"))) or "SAVE PROFILE"

    local cBtnX, cBtnY, cBtnW, cBtnH = self:figmaToScreen(mFX + 74, mFY + 196, 184, 34)
    self:drawButton(cBtnX, cBtnY, cBtnW, cBtnH, btnCancelTxt, function()
        self:closeSaveProfileModal()
    end, UI_CONFIG.colors.btnActionBg, UI_CONFIG.colors.btnActionBorder, true, 12.0 * fScale, UI_CONFIG.colors.btnActionText, 5, "btn_footer_action")

    local sBtnX, sBtnY, sBtnW, sBtnH = self:figmaToScreen(mFX + 278, mFY + 196, 188, 34)
    self:drawButton(sBtnX, sBtnY, sBtnW, sBtnH, btnSaveTxt, function()
        self:confirmSaveProfileModal(memory)
    end, UI_CONFIG.colors.tabActiveBg, UI_CONFIG.colors.tabActiveBrd, true, 12.0 * fScale, {0.05, 0.07, 0.05, 1.0}, 5, "btn_footer_ai")
end

function RHMCombineCalibrationGUI:keyEvent(unicode, sym, modifier, isDown)
    if not self.isOpen or not self.isSaveModalOpen then
        return false
    end
    if not isDown then
        return true
    end

    if sym == Input.KEY_esc then
        self:closeSaveProfileModal()
        return true
    elseif sym == Input.KEY_return or sym == Input.KEY_KP_enter then
        self:confirmSaveProfileModal()
        return true
    elseif sym == Input.KEY_backspace then
        local cur = tostring(self.saveModalText or "")
        local len = (utf8Strlen and utf8Strlen(cur)) or string.len(cur)
        if len > 0 then
            if utf8Substr then
                self.saveModalText = utf8Substr(cur, 0, len - 1)
            else
                self.saveModalText = string.sub(cur, 1, len - 1)
            end
        end
        return true
    elseif unicode and unicode >= 32 and unicode ~= 127 then
        local cur = tostring(self.saveModalText or "")
        local len = (utf8Strlen and utf8Strlen(cur)) or string.len(cur)
        if len < 38 then
            local ch = (unicodeToUtf8 and unicodeToUtf8(unicode)) or (unicode < 128 and string.char(unicode)) or ""
            if ch ~= "" then
                self.saveModalText = cur .. ch
            end
        end
        return true
    end

    return true
end

---EN: Draws the 4-button quick action footer: [RESET], [LOAD], [SAVE], [AI AUTO].
---UA: Малює 4 кнопки швидких дій у футері: [СКИДАННЯ], [ЗАВАНТАЖИТИ], [ЗБЕРЕГТИ], [AI АВТО].
function RHMCombineCalibrationGUI:drawPanelBackground(x, y, w, h, color, cornerSizePx)
    if not self.roundedOverlay or not self.roundedUVs then
        self:drawRect(x, y, w, h, color)
        return
    end

    local r, g, b, a = resolveColorRGBA(color, 0.85)

    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local snappedX = math.floor(x * screenW + 0.5) / screenW
    local snappedY = math.floor(y * screenH + 0.5) / screenH
    local snappedW = math.max(math.floor(w * screenW + 0.5) / screenW, 1 / screenW)
    local snappedH = math.max(math.floor(h * screenH + 0.5) / screenH, 1 / screenH)

    local cornerPx = cornerSizePx or 5
    local cornerW = math.min(math.floor((cornerPx / screenW) * screenW + 0.5) / screenW, snappedW * 0.5)
    local cornerH = math.min(math.floor((cornerPx / screenH) * screenH + 0.5) / screenH, snappedH * 0.5)

    local leftX = snappedX
    local centerX = snappedX + cornerW
    local rightX = snappedX + snappedW - cornerW
    local bottomY = snappedY
    local centerY = snappedY + cornerH
    local topY = snappedY + snappedH - cornerH
    local centerW = math.max(rightX - centerX, 0)
    local centerH = math.max(topY - centerY, 0)

    local overlay = self.roundedOverlay
    overlay:setColor(r, g, b, a)

    local uvs = self.roundedUVs
    renderPanelSlice(overlay, leftX, bottomY, cornerW, cornerH, uvs.bottomLeft)
    renderPanelSlice(overlay, centerX, bottomY, centerW, cornerH, uvs.bottom)
    renderPanelSlice(overlay, rightX, bottomY, cornerW, cornerH, uvs.bottomRight)

    renderPanelSlice(overlay, leftX, centerY, cornerW, centerH, uvs.left)
    renderPanelSlice(overlay, centerX, centerY, centerW, centerH, uvs.center)
    renderPanelSlice(overlay, rightX, centerY, cornerW, centerH, uvs.right)

    renderPanelSlice(overlay, leftX, topY, cornerW, cornerH, uvs.topLeft)
    renderPanelSlice(overlay, centerX, topY, centerW, cornerH, uvs.top)
    renderPanelSlice(overlay, rightX, topY, cornerW, cornerH, uvs.topRight)
end

function RHMCombineCalibrationGUI:drawRoundedBox(x, y, w, h, fillCol, borderCol, cornerPx, borderThicknessPx)
    cornerPx = cornerPx or 4
    if fillCol then
        self:drawPanelBackground(x, y, w, h, fillCol, cornerPx)
    end
    if borderCol then
        self:drawBorder(x, y, w, h, borderCol, borderThicknessPx or 1)
    end
end

function RHMCombineCalibrationGUI:drawRect(x, y, w, h, color)
    if not self.overlay or not color then return end
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local px = math.floor(x * screenW + 0.5) / screenW
    local py = math.floor(y * screenH + 0.5) / screenH
    local pw = math.max(math.floor(w * screenW + 0.5) / screenW, 1 / screenW)
    local ph = math.max(math.floor(h * screenH + 0.5) / screenH, 1 / screenH)

    local r, g, b, a = resolveColorRGBA(color, 1.0)
    self.overlay:setPosition(px, py)
    self.overlay:setDimension(pw, ph)
    self.overlay:setUVs({0, 0, 0, 1, 1, 0, 1, 1})
    self.overlay:setColor(r, g, b, a or 1.0)
    self.overlay:render()
end

function RHMCombineCalibrationGUI:drawBorder(x, y, w, h, color, thicknessPx)
    if not self.overlay or not color then return end
    local r, g, b, a = resolveColorRGBA(color, 1.0)
    if (a or 1.0) <= 0.001 then return end

    thicknessPx = thicknessPx or 1
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local px = math.floor(x * screenW + 0.5) / screenW
    local py = math.floor(y * screenH + 0.5) / screenH
    local pw = math.max(math.floor(w * screenW + 0.5) / screenW, 1 / screenW)
    local ph = math.max(math.floor(h * screenH + 0.5) / screenH, 1 / screenH)
    local tW = thicknessPx / screenW
    local tH = thicknessPx / screenH

    self.overlay:setUVs({0, 0, 0, 1, 1, 0, 1, 1})
    self.overlay:setColor(r, g, b, a or 1.0)

    -- Bottom
    self.overlay:setPosition(px, py)
    self.overlay:setDimension(pw, tH)
    self.overlay:render()

    -- Top
    self.overlay:setPosition(px, py + ph - tH)
    self.overlay:setDimension(pw, tH)
    self.overlay:render()

    -- Left
    self.overlay:setPosition(px, py + tH)
    self.overlay:setDimension(tW, ph - 2 * tH)
    self.overlay:render()

    -- Right
    self.overlay:setPosition(px + pw - tW, py + tH)
    self.overlay:setDimension(tW, ph - 2 * tH)
    self.overlay:render()
end

function RHMCombineCalibrationGUI:drawButton(x, y, w, h, text, callback, colorOverride, borderOverride, textBold, fontSize, textColorOverride, cornerPx, textureKey)
    local isHovered = self:checkHover(x, y, w, h)
    local bgColor = colorOverride or {0.065, 0.075, 0.085, 0.95}
    local borderColor = borderOverride or {1.0, 1.0, 1.0, 0.12}

    if isHovered then
        bgColor = {
            math.min(1.0, bgColor[1] * 1.35),
            math.min(1.0, bgColor[2] * 1.35),
            math.min(1.0, bgColor[3] * 1.35),
            math.min(1.0, (bgColor[4] or 0.95) * 1.05)
        }
        borderColor = {1.0, 1.0, 1.0, 0.45}
    end

    if textureKey and self.uiUVs and self.uiUVs[textureKey] then
        local hoverKey = textureKey .. "_hover"
        if isHovered and self.uiUVs[hoverKey] then
            self:drawUITexture(hoverKey, x, y, w, h, {1.0, 1.0, 1.0, 1.0})
        elseif isHovered then
            self:drawUITexture(textureKey, x, y, w, h, {1.15, 1.15, 1.15, 1.0})
        else
            self:drawUITexture(textureKey, x, y, w, h, {1.0, 1.0, 1.0, 1.0})
        end
    else
        self:drawRoundedBox(x, y, w, h, bgColor, borderColor, cornerPx or 4)
    end

    if text and text ~= "" then
        setTextAlignment(RenderText.ALIGN_CENTER)
        setTextBold(textBold ~= false)

        local fgColor = textColorOverride
        if isHovered and fgColor then
            local lum = (fgColor[1] * 0.299) + (fgColor[2] * 0.587) + (fgColor[3] * 0.114)
            if lum > 0.35 then
                fgColor = UI_CONFIG.colors.textWhite
            end
        elseif not fgColor then
            local lum = (bgColor[1] * 0.299) + (bgColor[2] * 0.587) + (bgColor[3] * 0.114)
            if lum > 0.40 then
                fgColor = isHovered and {0.0, 0.0, 0.0, 1.0} or {0.05, 0.07, 0.05, 1.0}
            else
                fgColor = isHovered and {1.0, 1.0, 1.0, 1.0} or {0.92, 0.94, 0.96, 1.0}
            end
        end
        safeSetTextColor(fgColor)

        local btnFontSize = fontSize or self.ui.fontSize
        if getTextWidth and text and text ~= "X" and text ~= "+" and text ~= "-" and text ~= "<" and text ~= ">" then
            local tw = getTextWidth(btnFontSize, text)
            if tw and tw > (w - 0.006) and tw > 0 and w > 0.01 then
                btnFontSize = btnFontSize * ((w - 0.006) / tw)
            end
        end
        renderText(x + w * 0.5, y + (h - btnFontSize * 0.72) * 0.5, btnFontSize, text)
        setTextBold(false)
    end

    table.insert(self.buttons, {x=x, y=y, w=w, h=h, callback=callback})
end

function RHMCombineCalibrationGUI:_resetTextState()
    setTextBold(false)
    setTextColor(1, 1, 1, 1)
    setTextAlignment(RenderText.ALIGN_LEFT)
    if setTextVerticalAlignment ~= nil and RenderText ~= nil and RenderText.VERTICAL_ALIGN_BASELINE ~= nil then
        setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_BASELINE)
    end
    if setTextWrapWidth ~= nil then
        setTextWrapWidth(0)
    end
    if setTextLineHeightScale ~= nil and RenderText ~= nil and RenderText.DEFAULT_LINE_HEIGHT_SCALE ~= nil then
        setTextLineHeightScale(RenderText.DEFAULT_LINE_HEIGHT_SCALE)
    end
    if setTextLineBounds ~= nil then
        setTextLineBounds(0, 0)
    end
    if setTextFirstLineIndentation ~= nil then
        setTextFirstLineIndentation(0)
    end
    if setTextClipArea ~= nil then
        setTextClipArea(0, 0, 1, 1)
    end
end

function RHMCombineCalibrationGUI:checkHover(x, y, w, h)
    local mx, my = self.mouseX, self.mouseY
    if (not mx or not my or (mx == 0 and my == 0)) and g_lastMousePosX and g_lastMousePosY then
        mx, my = g_lastMousePosX, g_lastMousePosY
    end
    if not mx or not my then return false end
    return mx >= x and mx <= x + w and my >= y and my <= y + h
end

function RHMCombineCalibrationGUI:stepParameter(param, direction, isFast)
    local spec = self.activeVehicle and self.activeVehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory or not param then return end

    local memory = spec.combineMemory
    local val = memory.currentSettings[param] or 0
    local machineType = spec.machineType or "grain"

    if param == "targetEngineLoad" then
        local step = isFast and 10 or 5
        local snapped = math.floor((val / step) + 0.5) * step
        local newLoad
        if math.abs(val - snapped) > 0.01 then
            if direction > 0 then
                newLoad = math.ceil(val / step) * step
            else
                newLoad = math.floor(val / step) * step
            end
        else
            newLoad = snapped + (direction * step)
        end
        newLoad = math.max(70, math.min(100, newLoad))
        memory:updateSetting(param, newLoad)
        return
    end

    if RHM_UnitConverter and RHM_UnitConverter.percentToPhysical and RHM_UnitConverter.getPhysicalRange then
        local physVal = RHM_UnitConverter.percentToPhysical(param, val, machineType)
        local range = RHM_UnitConverter.getPhysicalRange(param, machineType)
        if range then
            local stepValue = (range.step or ((range.unit == "RPM") and 10 or 1.0)) * (isFast and 5 or 1)
            local targetPhysVal = physVal

            local snapped = math.floor((physVal / stepValue) + 0.5) * stepValue
            if math.abs(physVal - snapped) > 0.01 then
                if direction > 0 then
                    targetPhysVal = math.ceil(physVal / stepValue) * stepValue
                else
                    targetPhysVal = math.floor(physVal / stepValue) * stepValue
                end
            else
                targetPhysVal = snapped + (stepValue * direction)
            end

            local targetPercent = RHM_UnitConverter.physicalToPercent(param, targetPhysVal, machineType)
            if math.abs(targetPercent - val) < 0.5 then
                targetPercent = val + (direction * (isFast and 5 or 1))
            end
            memory:updateSetting(param, math.max(0, math.min(100, math.floor(targetPercent + 0.5))))
            return
        end
    end

    memory:updateSetting(param, math.max(0, math.min(100, val + (direction * (isFast and 5 or 1)))))
end

function RHMCombineCalibrationGUI:updateSliderFromMouse(slider, posX)
    if not slider or not posX then return end
    local param = slider.param
    local spec = self.activeVehicle and self.activeVehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then return end

    local trackX = slider.trackX or slider.x
    local trackW = slider.trackW or slider.w
    if not trackX or not trackW or trackW <= 0 then return end

    local ratio = math.max(0.0, math.min(1.0, (posX - trackX) / trackW))
    self.draggingSliderRatio = ratio

    if param == "targetEngineLoad" then
        local percent = math.max(70, math.min(100, math.floor(70 + (ratio * 30.0) + 0.5)))
        if spec.combineMemory.currentSettings[param] ~= percent then
            spec.combineMemory:updateSetting(param, percent)
        end
        return
    end

    local percent = math.max(0, math.min(100, math.floor(ratio * 100.0 + 0.5)))
    if spec.combineMemory.currentSettings[param] ~= percent then
        spec.combineMemory:updateSetting(param, percent)
    end
end

function RHMCombineCalibrationGUI:scrollProfilesList(deltaRows)
    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    local mem = self.activeVehicle and self.activeVehicle.spec_rhm_Combine and self.activeVehicle.spec_rhm_Combine.combineMemory
    local mTypeScroll = (mem and mem.machineType) or "grain"
    local filterMode = self.oemProfileFilter or 1
    local curCrop = mem and mem.currentCrop
    local cropFilter = (filterMode == 2 and curCrop) and curCrop or nil
    local list = (pm and pm.getDisplayProfiles and pm:getDisplayProfiles(cropFilter, mTypeScroll, self.activeVehicle))
        or (pm and pm.getNamedProfiles and pm:getNamedProfiles(cropFilter)) or {}
    local totalRows = math.ceil(#list / 2)
    local maxOffset = math.max(0, totalRows - 4)
    local cur = self.profileScrollOffset or 0
    self.profileScrollOffset = math.max(0, math.min(maxOffset, cur + (deltaRows or 0)))
end

function RHMCombineCalibrationGUI:updateProfileScrollFromMouse(posY)
    local sb = self.profileScrollbar
    if not sb or not posY or (sb.maxOffset or 0) <= 0 then return end
    local usableBottom = sb.y + (sb.thumbH * 0.5)
    local usableTop = (sb.y + sb.h) - (sb.thumbH * 0.5)
    local span = usableTop - usableBottom
    local ratioFromTop
    if span <= 0.0001 then
        ratioFromTop = 0.0
    else
        ratioFromTop = math.max(0.0, math.min(1.0, (usableTop - posY) / span))
    end
    self.profileScrollOffset = math.max(0, math.min(sb.maxOffset, math.floor(ratioFromTop * sb.maxOffset + 0.5)))
end

function RHMCombineCalibrationGUI:mouseEvent(posX, posY, isDown, isUp, button)
    if not self.isOpen then return end

    self.mouseX = posX
    self.mouseY = posY

    local isLMB = (button == 1) or (Input and button == Input.MOUSE_BUTTON_LEFT)
    local insideGUI = posX >= self.ui.x and posX <= self.ui.x + self.ui.w and
                      posY >= self.ui.y and posY <= self.ui.y + self.ui.h

    -- Profiles Vertical Scrollbar Dragging
    if self.isDraggingProfileScroll then
        if isUp then
            self.isDraggingProfileScroll = false
            self.profileScrollGrabOffsetY = 0
            return true
        else
            self:updateProfileScrollFromMouse(posY - (self.profileScrollGrabOffsetY or 0))
            return true
        end
    end

    -- Slider Dragging
    if self.draggingSlider then
        if isUp then
            self.draggingSlider = nil
            self.draggingSliderRatio = nil
            return true
        else
            self:updateSliderFromMouse(self.draggingSlider, posX)
            return true
        end
    end

    -- Window Dragging & Magnetic Snapping Detection (identical smooth delta model to RHMDraggableHUD)
    if self.isDraggingTablet and not isUp then
        local dx = posX - (self.dragStartX or posX)
        local dy = posY - (self.dragStartY or posY)
        if math.abs(dx) > 0.002 or math.abs(dy) > 0.002 then
            self.hasMovedTablet = true
        end

        if self.hasMovedTablet then
            local rawX = (self.dragInitialTabletX or self.ui.x) + dx
            local rawY = (self.dragInitialTabletY or self.ui.y) + dy
            local screenMargin = 0.003
            rawX = math.max(screenMargin, math.min(1.0 - self.ui.w - screenMargin, rawX))
            rawY = math.max(screenMargin, math.min(1.0 - self.ui.h - screenMargin, rawY))

            local dockX, dockY = self:getDockedPosition()
            local snapRadiusX = 0.045
            local snapRadiusY = 0.045
            if math.abs(rawX - dockX) <= snapRadiusX and math.abs(rawY - dockY) <= snapRadiusY then
                self.isNearDock = true
            else
                self.isNearDock = false
            end

            self.ui.x = rawX
            self.ui.y = rawY
            self.hasCustomPosition = true
        end
        return true
    end

    if self.isDraggingTablet and isUp then
        self.isDraggingTablet = false
        if self.hasMovedTablet then
            if self.isNearDock then
                local dockX, dockY = self:getDockedPosition()
                self.ui.x = dockX
                self.ui.y = dockY
                self.hasCustomPosition = false
            else
                self.hasCustomPosition = true
            end
        end
        self.isNearDock = false
        return true
    end

    local isWheel = button == Input.MOUSE_BUTTON_WHEEL_UP or button == Input.MOUSE_BUTTON_WHEEL_DOWN
    if isWheel and insideGUI then
        if isDown then
            local wheelUp = button == Input.MOUSE_BUTTON_WHEEL_UP
            local delta = wheelUp and 1 or -1
            local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
            self.lastScrollTimeStamp = g_time
            if self.oemTab == 4 and not self.isSaveModalOpen then
                local step = isFast and 3 or 1
                self:scrollProfilesList(wheelUp and -step or step)
            elseif self.hoveredParameter then
                self:stepParameter(self.hoveredParameter, delta, isFast)
            end
        end
        return true
    end

    if isDown and isLMB then
        -- Check Profiles vertical scrollbar track/thumb click
        local sb = self.profileScrollbar
        local isProfTabActive = (self.oemTab == 4)
        if sb and isProfTabActive and not self.isSaveModalOpen and
           posX >= sb.x and posX <= (sb.x + sb.w) and
           posY >= sb.y and posY <= (sb.y + sb.h) then
            self.isDraggingProfileScroll = true
            if posY >= sb.thumbY and posY <= (sb.thumbY + sb.thumbH) then
                self.profileScrollGrabOffsetY = posY - (sb.thumbY + sb.thumbH * 0.5)
            else
                self.profileScrollGrabOffsetY = 0
                self:updateProfileScrollFromMouse(posY)
            end
            return true
        end

        -- Check slider clicks
        if self.sliders then
            for _, slider in ipairs(self.sliders) do
                if posX >= slider.x and posX <= (slider.x + slider.w) and
                   posY >= slider.y and posY <= (slider.y + slider.h) then
                    self.draggingSlider = slider
                    self:updateSliderFromMouse(slider, posX)
                    return true
                end
            end
        end

        -- Check button clicks
        for _, btn in ipairs(self.buttons) do
            if posX >= btn.x and posX <= btn.x + btn.w and posY >= btn.y and posY <= btn.y + btn.h then
                if btn.callback then
                    btn.callback()
                end
                return true
            end
        end

        -- Dragging tablet by clicking anywhere on the tablet surface outside interactive controls
        if insideGUI then
            self.isDraggingTablet = true
            self.dragStartX = posX
            self.dragStartY = posY
            self.dragInitialTabletX = self.ui.x
            self.dragInitialTabletY = self.ui.y
            self.hasMovedTablet = false
            self.isNearDock = false
            return true
        end
    end

    if insideGUI then
        return true
    end

    -- Allow dragging and clicking small HUD even while calibration tablet is open
    if g_realisticHarvestManager and g_realisticHarvestManager.hud then
        local hud = g_realisticHarvestManager.hud
        if hud.isDragging or (hud.isMouseOver and hud:isMouseOver(posX, posY)) then
            return false
        end
    end

    if isDown or isUp then
        return true
    end
end

function RHMCombineCalibrationGUI:handleWheelScroll(direction, posX, posY)
    local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
    if self.oemTab == 4 and not self.isSaveModalOpen then
        local step = isFast and 3 or 1
        self:scrollProfilesList((direction > 0) and -step or step)
        return
    end
    if not self.hoveredParameter then return end
    self:stepParameter(self.hoveredParameter, direction, isFast)
end

function RHMCombineCalibrationGUI:getHarvestContext(machineType)
    local dayTimeHours, isRaining = 12.0, false
    if RHM_MoistureAdapter and RHM_MoistureAdapter.getEnvironmentContext then
        dayTimeHours, isRaining = RHM_MoistureAdapter.getEnvironmentContext()
    end

    self._cachedHarvestContext = self._cachedHarvestContext or {}
    local ctx = self._cachedHarvestContext
    local isMoistureEnabled = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false)
    if self.activeVehicle and self.activeVehicle.spec_rhm_Combine then
        local rhmSpec = self.activeVehicle.spec_rhm_Combine
        local m = isMoistureEnabled and ((rhmSpec.data and rhmSpec.data.moisture) or 0) or 0
        local mLimit = rhmSpec.data and rhmSpec.data.moistureLimit
        local mMode = isMoistureEnabled and (rhmSpec.data and rhmSpec.data.moistureMode) or nil
        local hasMeasured = isMoistureEnabled and m > 0.1
        local strawRatio = hasMeasured and (rhmSpec.data and rhmSpec.data.strawWetnessRatio) or nil
        local soilPct = hasMeasured and (rhmSpec.data and rhmSpec.data.soilMoisturePct) or 0
        if not hasMeasured then
            m = 0
        end

        ctx.machineType = machineType or rhmSpec.machineType or "grain"
        ctx.moisture = m
        ctx.moistureLimit = mLimit
        ctx.moistureMinDry = hasMeasured and (rhmSpec.data and rhmSpec.data.moistureMinDry) or nil
        ctx.dryLossRate = hasMeasured and (rhmSpec.data and rhmSpec.data.dryLossRate) or nil
        ctx.soilFrost = isMoistureEnabled and (rhmSpec.data and rhmSpec.data.soilFrost) or nil
        ctx.soilTypeIdx = (rhmSpec.data and rhmSpec.data.soilTypeIdx) or nil
        ctx.moistureMode = mMode
        ctx.strawWetnessRatio = strawRatio
        ctx.soilMoisturePct = soilPct
        ctx.weedRatio = (rhmSpec.data and rhmSpec.data.weedRatio) or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.currentWeedRatio) or 0
        local liveYield = (rhmSpec.data and rhmSpec.data.yield) or 0
        if liveYield > 0.1 then
            rhmSpec._rhmLastValidYield = liveYield
            ctx.yield = liveYield
        else
            ctx.yield = (rhmSpec._rhmLastValidYield and rhmSpec._rhmLastValidYield > 0.1 and rhmSpec._rhmLastValidYield)
                or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.lastValidYield and rhmSpec.loadCalculator.lastValidYield > 0.1 and rhmSpec.loadCalculator.lastValidYield)
                or 0
        end
        ctx.isPickup = (rhmSpec.data and rhmSpec.data.isPickup) or false
        ctx.fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex)
        ctx.fruitType = rhmSpec.lastFruitType
        ctx.dayTime = dayTimeHours
        ctx.isRaining = isRaining
        return ctx
    end
    ctx.machineType = machineType or "grain"
    ctx.moisture = 0
    ctx.moistureLimit = nil
    ctx.moistureMinDry = nil
    ctx.dryLossRate = nil
    ctx.soilFrost = nil
    ctx.soilTypeIdx = nil
    ctx.moistureMode = nil
    ctx.strawWetnessRatio = nil
    ctx.soilMoisturePct = nil
    ctx.weedRatio = 0
    ctx.yield = 0
    ctx.isPickup = false
    ctx.fillType = nil
    ctx.fruitType = nil
    ctx.dayTime = dayTimeHours
    ctx.isRaining = isRaining
    return ctx
end

rhm_log("RHM [UI]: [OK] RHMCombineCalibrationGUI (Tactile Field Terminal) loaded")

return RHMCombineCalibrationGUI
