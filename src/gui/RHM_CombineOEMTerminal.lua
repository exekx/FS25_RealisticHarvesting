-- EN: Exact 4-tab OEM Combine Operator Terminal (802x640) matching the approved dark mockup:
--     Tab 1 HARVEST (ЖНИВА), Tab 2 SETTINGS (НАЛАШТ.), Tab 3 SYSTEMS (СИСТЕМИ), Tab 4 PROFILES (ПРОФІЛІ).
--     Uses opaque Linear RGB fills (zero border bleed), tablet_frame.dds outer chassis,
--     visible rhm_atlas.dds mechanical/tab icons, and Classic-grade draggable metallic sliders.
-- UA: Точний 4-вкладочний OEM-термінал комбайна (802x640) за затвердженим темним макетом:
--     1 ЖНИВА, 2 НАЛАШТ., 3 СИСТЕМИ, 4 ПРОФІЛІ.
--     Непрозорі Linear RGB заливки (без просвічування рамок), апаратний корпус tablet_frame.dds,
--     чіткі іконки rhm_atlas.dds та повноцінні перетягувані металеві повзунки.

RHM_CombineOEMTerminal = {}
RHM_CombineOEMTerminal.ART_W = 802
RHM_CombineOEMTerminal.ART_H = 640

local ART_W = 802
local ART_H = 640

-- GIANTS Engine 10 overlays expect LINEAR RGB (sRGB ^ 2.2), NOT raw sRGB!
local function lin(v)
    return math.pow(math.max(0, math.min(1, v)), 2.2)
end

local function hexFill(r, g, b, a)
    return { lin(r / 255), lin(g / 255), lin(b / 255), a or 1.0 }
end

-- ALL surface fills MUST be opaque (alpha = 1.0) so inset borders in drawCard NEVER bleed inside!
local C_FILL = {
    chassis      = hexFill(30,  30,  30,  1.00),
    chassisBrd   = hexFill(52,  52,  52,  1.00),
    screen       = hexFill(18,  18,  18,  1.00), -- #121212
    headerBg     = hexFill(14,  14,  14,  1.00), -- #0E0E0E
    dockBg       = hexFill(12,  12,  12,  1.00), -- #0C0C0C
    cardBg       = hexFill(14,  14,  14,  1.00), -- #0E0E0E exact deep black cards
    cardInner    = hexFill(20,  20,  20,  1.00), -- #141414
    cardBrd      = hexFill(42,  42,  42,  1.00), -- #2A2A2A crisp 1px border
    rowHover     = hexFill(24,  28,  19,  1.00),
    btnBg        = hexFill(24,  24,  24,  1.00), -- #181818
    btnHover     = hexFill(36,  36,  36,  1.00),
    btnBrd       = hexFill(50,  50,  50,  1.00), -- #323232
    trackBg      = hexFill(28,  28,  28,  1.00), -- #1C1C1C
    trackBrd     = hexFill(46,  46,  46,  1.00),
    divider      = { 1.0, 1.0, 1.0, 0.08 },
    lime         = hexFill(134, 181, 0,   1.00), -- #86B500
    limeHover    = hexFill(156, 208, 0,   1.00), -- #9CD000
    limeDarkBg   = hexFill(18,  28,  6,   1.00), -- #121C06 opaque dark forest green (zero neon bleed!)
    limeDarkBrd  = hexFill(96,  134, 0,   1.00),
    sweetBand    = { lin(134 / 255), lin(181 / 255), 0.0, 0.25 },
    silverBg     = hexFill(217, 217, 217, 1.00), -- #D9D9D9
    silverBrd    = hexFill(170, 170, 170, 1.00),
    thumbBg      = hexFill(217, 217, 217, 1.00),
    thumbBrd     = hexFill(34,  34,  34,  1.00),
    amber        = hexFill(230, 162, 25,  1.00), -- #E6A219
    amberBg      = hexFill(34,  22,  6,   1.00), -- opaque dark amber
    amberBrd     = hexFill(176, 120, 18,  1.00),
    orange       = hexFill(250, 143, 41,  1.00), -- #FA8F29
    red          = hexFill(217, 56,  56,  1.00), -- #D93838
    redBg        = hexFill(38,  13,  13,  1.00), -- opaque dark crimson
    redBrd       = hexFill(140, 42,  42,  1.00),
    closeBg      = hexFill(148, 36,  36,  1.00),
    closeHover   = hexFill(182, 46,  46,  1.00),
    cyan         = hexFill(76,  196, 248, 1.00), -- #4CC4F8
    ice          = hexFill(107, 223, 255, 1.00), -- #6BDFFF
    graySeg      = hexFill(109, 124, 135, 1.00),
    dotOff       = hexFill(68,  68,  68,  1.00),
    iconWhite    = { 0.94, 0.94, 0.94, 1.00 },
    iconLight    = hexFill(225, 225, 225, 1.00),
    iconDim      = hexFill(128, 134, 140, 1.00),
    iconDark     = hexFill(16,  20,  14,  1.00),
    white        = { 1.0, 1.0, 1.0, 1.0 },
}

-- Calibrated text colors (renderText handles gamma natively in FS25)
local C_TXT = {
    white        = { 0.980, 0.980, 0.980, 1.00 },
    text         = { 0.851, 0.851, 0.851, 1.00 },
    dim          = { 0.580, 0.610, 0.650, 1.00 },
    darkTxt      = { 0.050, 0.070, 0.050, 1.00 },
    lime         = { 0.525, 0.710, 0.000, 1.00 },
    limeBright   = { 0.635, 0.859, 0.000, 1.00 },
    amber        = { 0.902, 0.635, 0.098, 1.00 },
    orange       = { 0.980, 0.561, 0.161, 1.00 },
    red          = { 0.890, 0.300, 0.300, 1.00 },
    cyan         = { 0.350, 0.780, 0.980, 1.00 },
    ice          = { 0.500, 0.880, 1.000, 1.00 },
}

local function tr(key, fallback)
    if g_i18n and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback
end

local function oemRect(gui, x, y, w, h)
    local ui = gui.ui
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local bx = math.floor(ui.x * sw + 0.5) / sw
    local topY = math.floor((ui.y + ui.h) * sh + 0.5) / sh
    local rx = math.floor((bx + (x / ART_W) * ui.w) * sw + 0.5) / sw
    local ry = math.floor((topY - ((y + h) / ART_H) * ui.h) * sh + 0.5) / sh
    local rw = math.max(1 / sw, math.floor(((w / ART_W) * ui.w) * sw + 0.5) / sw)
    local rh = math.max(1 / sh, math.floor(((h / ART_H) * ui.h) * sh + 0.5) / sh)
    return rx, ry, rw, rh
end

-- Rounded 9-slice panel with opaque inset fill (zero wireframe corners, zero border bleed)
local function drawCard(gui, rx, ry, rw, rh, fillCol, brdCol, radiusPx, borderPx)
    local rad = radiusPx or 6
    if brdCol then
        local sw = g_screenWidth or 1920
        local sh = g_screenHeight or 1080
        local px = borderPx or 1
        local bx = px / sw
        local by = px / sh
        gui:drawPanelBackground(rx, ry, rw, rh, brdCol, rad)
        if fillCol and rw > bx * 2 and rh > by * 2 then
            gui:drawPanelBackground(rx + bx, ry + by, rw - bx * 2, rh - by * 2, fillCol, math.max(1, rad - px))
        end
    elseif fillCol then
        gui:drawPanelBackground(rx, ry, rw, rh, fillCol, rad)
    end
end

local function drawTextAt(x, y, size, str, color, align, bold)
    setTextAlignment(align or RenderText.ALIGN_LEFT)
    setTextBold(bold == true)
    local col = color or C_TXT.white
    setTextColor(col[1], col[2], col[3], col[4] or 1.0)
    renderText(x, y, size, tostring(str or ""))
end

-- Normalized height (fScale = gui.ui.h / ART_H = 1 / 1080; NEVER divide by sh!)
local function drawIconCentered(gui, name, cx, cy, szPx, color, fScale)
    if not (gui.iconUVs and gui.iconUVs[name] and gui.iconOverlay) then return end
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local h = szPx * fScale
    local w = h * (sh / sw)
    gui:drawAtlasIcon(name, cx - w * 0.5, cy - h * 0.5, h, color or C_FILL.iconWhite)
end

local function registerBtn(gui, x, y, w, h, cb)
    table.insert(gui.buttons, { x = x, y = y, w = w, h = h, callback = cb })
end

local function drawOemButton(gui, x, y, w, h, label, cb, bgCol, brdCol, txtCol, fontSizePx, fScale, hoverBg)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local fill = hov and (hoverBg or ((bgCol == C_FILL.lime) and C_FILL.limeHover or ((bgCol == C_FILL.closeBg) and C_FILL.closeHover or C_FILL.btnHover))) or (bgCol or C_FILL.btnBg)
    drawCard(gui, rx, ry, rw, rh, fill, brdCol or C_FILL.btnBrd, 5, 1)
    local fs = fontSizePx * fScale
    drawTextAt(rx + rw * 0.5, ry + (rh - fs * 0.72) * 0.5, fs, label, txtCol or C_TXT.white, RenderText.ALIGN_CENTER, true)
    registerBtn(gui, rx, ry, rw, rh, cb)
    return rx, ry, rw, rh
end

-- Authentic Figma hardware step button ([−] / [+])
local function drawStepGlyphBtn(gui, x, y, w, h, isPlus, cb, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local tex = (hov and gui.uiUVs and gui.uiUVs["btn_step_hover"]) and "btn_step_hover" or "btn_step"
    local gCol = hov and C_FILL.white or C_FILL.iconLight
    if gui.uiUVs and gui.uiUVs[tex] then
        gui:drawUITexture(tex, rx, ry, rw, rh, C_FILL.white)
    else
        drawCard(gui, rx, ry, rw, rh, hov and C_FILL.btnHover or C_FILL.btnBg, C_FILL.btnBrd, 5, 1)
    end
    local gKey = isPlus and "glyph_plus" or "glyph_minus"
    if gui.uiUVs and gui.uiUVs[gKey] then
        local gHpx = isPlus and 9 or 3
        local gx, gy, gw, gh = oemRect(gui, x + (w - 9) * 0.5, y + (h - gHpx) * 0.5, 9, gHpx)
        gui:drawUITexture(gKey, gx, gy, gw, gh, gCol)
    else
        local fs = 14.0 * fScale
        drawTextAt(rx + rw * 0.5, ry + (rh - fs * 0.72) * 0.5, fs, isPlus and "+" or "-", hov and C_TXT.white or C_TXT.text, RenderText.ALIGN_CENTER, true)
    end
    registerBtn(gui, rx, ry, rw, rh, cb)
end

-- Authentic Figma arrow button (< / >)
local function drawArrowGlyphBtn(gui, x, y, w, h, isRight, cb, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local baseKey = isRight and "btn_arrow_right" or "btn_arrow_left"
    local hovKey = baseKey .. "_hover"
    local tex = (hov and gui.uiUVs and gui.uiUVs[hovKey]) and hovKey or baseKey
    local gCol = hov and C_FILL.white or C_FILL.iconLight
    if gui.uiUVs and gui.uiUVs[tex] then
        gui:drawUITexture(tex, rx, ry, rw, rh, C_FILL.white)
    else
        drawCard(gui, rx, ry, rw, rh, hov and C_FILL.btnHover or C_FILL.btnBg, C_FILL.btnBrd, 5, 1)
    end
    local gKey = isRight and "glyph_arrow_right" or "glyph_arrow_left"
    if gui.uiUVs and gui.uiUVs[gKey] then
        local gx, gy, gw, gh = oemRect(gui, x + (w - 9) * 0.5, y + (h - 9) * 0.5, 9, 9)
        gui:drawUITexture(gKey, gx, gy, gw, gh, gCol)
    else
        local fs = 12.5 * fScale
        drawTextAt(rx + rw * 0.5, ry + (rh - fs * 0.72) * 0.5, fs, isRight and ">" or "<", hov and C_TXT.white or C_TXT.text, RenderText.ALIGN_CENTER, true)
    end
    registerBtn(gui, rx, ry, rw, rh, cb)
end

-- Authentic Figma crimson Close [X] button
local function drawCloseBtn(gui, x, y, w, h, cb, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local tex = (hov and gui.uiUVs and gui.uiUVs["btn_close_hover"]) and "btn_close_hover" or "btn_close"
    if gui.uiUVs and gui.uiUVs[tex] then
        gui:drawUITexture(tex, rx, ry, rw, rh, C_FILL.white)
    else
        drawCard(gui, rx, ry, rw, rh, hov and C_FILL.closeHover or C_FILL.closeBg, C_FILL.redBrd, 5, 1)
    end
    if gui.uiUVs and gui.uiUVs["glyph_close"] then
        local gx, gy, gw, gh = oemRect(gui, x + (w - 8) * 0.5, y + (h - 8) * 0.5, 8, 8)
        gui:drawUITexture("glyph_close", gx, gy, gw, gh, C_FILL.white)
    else
        local fs = 11.5 * fScale
        drawTextAt(rx + rw * 0.5, ry + (rh - fs * 0.72) * 0.5, fs, "X", C_TXT.white, RenderText.ALIGN_CENTER, true)
    end
    registerBtn(gui, rx, ry, rw, rh, cb)
end

-- Interactive draggable metallic slider wired directly into gui.sliders (LMB drag + click + wheel)
local function drawInteractiveSlider(gui, x, y, w, param, val, hasOpt, dispOpt, dispTol, isOk, fScale)
    local trackH = 10
    local thumbW = 15
    local thumbH = 20
    local isLoad = (param == "targetEngineLoad")

    local tX, tY, tW, tH = oemRect(gui, x, y, w, trackH)
    local isDraggingThis = (gui.draggingSlider ~= nil and gui.draggingSlider.param == param)
    local fillRatio
    if isDraggingThis and gui.draggingSliderRatio ~= nil then
        fillRatio = gui.draggingSliderRatio
    else
        fillRatio = isLoad and ((val - 70) / 30.0) or (val / 100.0)
    end
    fillRatio = math.max(0.0, math.min(1.0, fillRatio))

    local thLeftArt = x + (fillRatio * w) - (thumbW * 0.5)
    local thTopArt = y + (trackH - thumbH) * 0.5
    local thX, thY, thW, thH = oemRect(gui, thLeftArt, thTopArt, thumbW, thumbH)

    local isSliderActive = isDraggingThis
        or gui:checkHover(tX, tY - 0.005, tW, tH + 0.010)
        or gui:checkHover(thX, thY, thW, thH)

    local trackTex = (isSliderActive and gui.uiUVs and gui.uiUVs["slider_track_std_hover"]) and "slider_track_std_hover" or "slider_track_std"
    if gui.uiUVs and gui.uiUVs[trackTex] then
        gui:drawUITexture(trackTex, tX, tY, tW, tH, C_FILL.white)
    else
        drawCard(gui, tX, tY, tW, tH, C_FILL.trackBg, C_FILL.trackBrd, 4, 1)
    end

    local optMinR, optMaxR = nil, nil
    if hasOpt and dispOpt ~= nil then
        local tol = dispTol or 5
        local optR = isLoad and ((dispOpt - 70) / 30.0) or (dispOpt / 100.0)
        local tolR = isLoad and (tol / 30.0) or (tol / 100.0)
        optMinR = math.max(0.0, math.min(1.0, optR - tolR))
        optMaxR = math.max(0.0, math.min(1.0, optR + tolR))
        gui:drawRect(tX + optMinR * tW, tY, math.max(0.002, (optMaxR - optMinR) * tW), tH, C_FILL.sweetBand)
    end

    local fillPx = fillRatio * (w - 2)
    if fillPx >= 1.0 then
        local useAtlasLime = (isLoad or (not hasOpt) or isOk)
            and gui.uiUVs and gui.uiUVs["slider_fill_cap"] and gui.uiUVs["slider_fill_body"]
        if useAtlasLime then
            local capWpx = math.min(4.0, fillPx)
            local cx, cy, cw, ch = oemRect(gui, x + 1, y + 1, capWpx, 8)
            gui:drawUITexture("slider_fill_cap", cx, cy, cw, ch, C_FILL.white)
            if fillPx > 4.0 then
                local bx, by, bw, bh = oemRect(gui, x + 5, y + 1, fillPx - 4.0, 8)
                gui:drawUITexture("slider_fill_body", bx, by, bw, bh, C_FILL.white)
            end
        else
            local fx, fy, fw, fh = oemRect(gui, x + 1, y + 1, math.max(2, fillPx), 8)
            drawCard(gui, fx, fy, fw, fh, (hasOpt and not isOk) and C_FILL.amber or C_FILL.lime, nil, 3)
        end
    end

    if optMinR and optMaxR then
        local tkMinX, tkY, tkW, tkH = oemRect(gui, x + optMinR * w - 2, y - 3, 4, 16)
        local tkMaxX, _, _, _ = oemRect(gui, x + optMaxR * w - 2, y - 3, 4, 16)
        if gui.uiUVs and gui.uiUVs["slider_tick"] then
            gui:drawUITexture("slider_tick", tkMinX, tkY, tkW, tkH, C_FILL.white)
            if math.abs(optMaxR - optMinR) > 0.005 then
                gui:drawUITexture("slider_tick", tkMaxX, tkY, tkW, tkH, C_FILL.white)
            end
        else
            gui:drawRect(tkMinX, tkY, tkW, tkH, C_FILL.lime)
            if math.abs(optMaxR - optMinR) > 0.005 then
                gui:drawRect(tkMaxX, tkY, tkW, tkH, C_FILL.lime)
            end
        end
    end

    local thumbTex = (isSliderActive and gui.uiUVs and gui.uiUVs["slider_thumb_hover"]) and "slider_thumb_hover" or "slider_thumb"
    if gui.uiUVs and gui.uiUVs[thumbTex] then
        gui:drawUITexture(thumbTex, thX, thY, thW, thH, C_FILL.white)
    else
        drawCard(gui, thX, thY, thW, thH, isSliderActive and C_FILL.white or C_FILL.thumbBg, C_FILL.thumbBrd, 4, 1)
    end

    if isDraggingThis then
        gui.draggingSlider.trackX = tX
        gui.draggingSlider.trackW = tW
    end
    table.insert(gui.sliders, {
        x = tX - thW * 0.5,
        y = thY - 0.004,
        w = tW + thW,
        h = thH + 0.008,
        trackX = tX,
        trackW = tW,
        param = param,
    })
end

local function getMechIconName(machineType, param)
    if machineType == "grain" then
        if param == "feeder" or param == "concave" then return "mech_concave" end
        if param == "rotor" then return "tab_special" end
        if param == "fan" then return "mech_fan" end
        if param == "upperSieve" then return "mech_chaffer" end
        if param == "lowerSieve" then return "mech_sieve" end
    elseif machineType == "forage" or machineType == "root" or machineType == "cotton" or machineType == "grape" or machineType == "olive" then
        if param == "rotor" then return "tab_special" end
        if param == "feeder" then return "mech_feedrolls" end
        if param == "fan" then return "mech_fan" end
    end
    return "tab_special"
end

local function getParamShortSub(machineType, param)
    if machineType == "forage" then
        if param == "rotor" then return tr("rhm_ui_sub_forage_drum", "Chopping Drum RPM") end
        if param == "feeder" then return tr("rhm_ui_sub_forage_feeder", "Feed Rolls Velocity") end
        if param == "fan" then return tr("rhm_ui_sub_forage_blower", "Accelerator RPM") end
    elseif machineType == "root" then
        if param == "rotor" then return tr("rhm_ui_sub_root_roller", "Cleaning Roller RPM") end
        if param == "feeder" then return tr("rhm_ui_sub_root_feeder", "Intake Web Speed") end
        if param == "fan" then return tr("rhm_ui_sub_root_blower", "Cleaning Blower") end
    elseif machineType == "cotton" then
        if param == "rotor" then return tr("rhm_ui_picker_speed", "Spindle Speed") end
        if param == "feeder" then return tr("rhm_ui_feeder_speed", "Intake") end
        if param == "fan" then return tr("rhm_ui_fan_speed", "Air System") end
    elseif machineType == "grape" then
        if param == "rotor" then return tr("rhm_ui_grape_shaker", "Shaker Rods") end
        if param == "feeder" then return tr("rhm_ui_grape_conveyor", "Bucket Conveyor") end
        if param == "fan" then return tr("rhm_ui_grape_fan", "Extractor Fans") end
    elseif machineType == "olive" then
        if param == "rotor" then return tr("rhm_ui_olive_shaker", "Shaker Beaters") end
        if param == "feeder" then return tr("rhm_ui_grape_conveyor", "Bucket Conveyor") end
        if param == "fan" then return tr("rhm_ui_grape_fan", "Extractor Fans") end
    end
    return tr("rhm_ui_sub_mechanical_calib", "Mechanical")
end

local function getProcessLabel(machineType)
    if machineType == "forage" then return tr("rhm_oem_proc_forage", "Chopping") end
    if machineType == "root" then return tr("rhm_oem_proc_root", "Separation") end
    if machineType == "cotton" then return tr("rhm_oem_proc_cotton", "Spindles") end
    if machineType == "grape" then return tr("rhm_oem_proc_grape", "Shaking") end
    if machineType == "olive" then return tr("rhm_oem_proc_olive", "Beaters") end
    return tr("rhm_oem_proc_grain", "Threshing")
end

local function getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local enabled = not (settings and settings.enableMoisture == false)
    if not enabled then
        return false, 0, 14.5, 0, "grain", "optimal", tr("rhm_probe_disabled_badge", "OFF"), C_TXT.dim, C_FILL.iconDim
    end
    if isStrictTier and (packageLevel or 1) < 3 then
        return false, 0, 14.5, 0, "grain", "optimal", "-- [T3]", C_TXT.dim, C_FILL.iconDim
    end
    local d = spec and spec.data
    local val = (d and d.moisture) or 0
    local limit = (d and d.moistureLimit and d.moistureLimit > 0) and d.moistureLimit or 14.5
    local minDry = (d and d.moistureMinDry) or 0
    local mode = (d and d.moistureMode) or ((machineType == "root") and "soil" or "grain")
    local soilState = (d and d.soilState) or "optimal"
    local unit = (mode == "soil") and ((soilState == "frozen") and "ICE" or "SOIL") or "H2O"
    if val <= 0.1 then
        return true, 0, limit, minDry, mode, soilState, "-- " .. unit, C_TXT.dim, C_FILL.iconDim
    end
    local tCol, fCol = C_TXT.cyan, C_FILL.cyan
    local lbl = tr("rhm_oem_status_opt", "OPTIMAL")
    if mode == "soil" and soilState == "frozen" then
        tCol, fCol = C_TXT.ice, C_FILL.ice
        lbl = tr("rhm_oem_status_frozen", "FROZEN")
    elseif mode == "soil" and val > limit + 6.0 then
        tCol, fCol = C_TXT.red, C_FILL.red
        lbl = tr("rhm_oem_status_mud", "MUD")
    elseif val > limit + 4.0 then
        tCol, fCol = C_TXT.red, C_FILL.red
        lbl = tr("rhm_oem_status_wet", "WET")
    elseif val > limit then
        tCol, fCol = C_TXT.amber, C_FILL.amber
        lbl = (mode == "soil") and tr("rhm_oem_status_sticky", "STICKY") or tr("rhm_oem_status_damp", "DAMP")
    elseif minDry > 0 and val < minDry then
        tCol, fCol = C_TXT.orange, C_FILL.orange
        lbl = (mode == "soil") and tr("rhm_oem_status_clods", "DRY CLODS") or tr("rhm_oem_status_dry", "OVER-DRY")
    end
    return true, val, limit, minDry, mode, soilState, lbl, tCol, fCol
end

local function formatParamPhys(machineType, param, val)
    if param == "targetEngineLoad" then
        return string.format("%d%%", val or 90)
    end
    if RHM_UnitConverter and RHM_UnitConverter.formatSetting then
        return RHM_UnitConverter.formatSetting(param, val or 50, machineType)
    end
    return string.format("%d%%", val or 50)
end

local function getClockAndTempStr()
    local clockStr = "--:--"
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.dayTime then
        local totalMin = math.floor((g_currentMission.environment.dayTime / 60000) + 0.5) % 1440
        local hh = math.floor(totalMin / 60)
        local mm = totalMin % 60
        clockStr = string.format("%02d:%02d", hh, mm)
    end
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local tempC = (mSys and mSys.lastTempC) or nil
    if tempC ~= nil then
        local sign = (tempC > 0) and "+" or ""
        return string.format("%s · %s%.0f°C", clockStr, sign, tempC), tempC
    end
    return clockStr, 18.0
end

local function getCropHasWindrow(memory, spec)
    local crop = memory and memory.currentCrop
    if not crop or not g_fruitTypeManager then return false end
    local ft = g_fruitTypeManager:getFruitTypeByName(crop)
    if not ft and spec and spec.lastFruitType and g_fruitTypeManager.getFruitTypeByIndex then
        ft = g_fruitTypeManager:getFruitTypeByIndex(spec.lastFruitType)
    end
    return ft ~= nil and ft.hasWindrow == true
end

local function getCachedForecast(gui, vehicle, cropName, machineType, isPickup, curPct, limitPct)
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    if not (mSys and mSys.getHarvestWindowForecast and vehicle) then return nil end
    local now = g_time or 0
    local key = tostring(cropName or "") .. ":" .. tostring(machineType or "") .. ":" .. (isPickup and "1" or "0")
    if gui._oemForecastCache and gui._oemForecastKey == key and (now - (gui._oemForecastTime or 0)) < 2500 then
        return gui._oemForecastCache
    end
    local vx, _, vz = 0, 0, 0
    if vehicle.rootNode and getWorldTranslation then
        vx, _, vz = getWorldTranslation(vehicle.rootNode)
    end
    gui._oemForecastCache = mSys:getHarvestWindowForecast(vx, vz, cropName, machineType, isPickup, curPct, limitPct)
    gui._oemForecastKey = key
    gui._oemForecastTime = now
    return gui._oemForecastCache
end

local function formatForecastText(fc)
    if not fc then return tr("rhm_oem_fc_unavailable", "No forecast data") end
    if fc.status == "OPTIMAL" then
        return tr("rhm_oem_fc_optimal", "Ready to harvest")
    elseif fc.status == "RAINING" then
        return tr("rhm_oem_fc_raining", "Raining now")
    elseif fc.status == "RAIN_SOON" and fc.nextRainInHours then
        return string.format("%s %.1f h", tr("rhm_oem_fc_rain_in", "Rain in"), fc.nextRainInHours)
    elseif fc.status == "FROZEN" then
        if fc.hoursUntilDry then
            return string.format("%s ~%02d:%02d (%.1f h)", tr("rhm_probe_fc_frozen", "Frozen - wait for thaw"),
                math.floor(fc.dryAtHour or 0), math.floor(((fc.dryAtHour or 0) % 1) * 60), fc.hoursUntilDry)
        end
        return tr("rhm_probe_fc_frozen", "Frozen - wait for thaw")
    elseif fc.status == "OVERDRY" then
        if fc.hoursUntilDry then
            return string.format("%s ~%02d:%02d (%.1f h)", tr("rhm_probe_fc_overdry", "Over-dry - wait for dew"),
                math.floor(fc.dryAtHour or 0), math.floor(((fc.dryAtHour or 0) % 1) * 60), fc.hoursUntilDry)
        end
        return tr("rhm_probe_fc_overdry", "Over-dry - wait for dew")
    elseif fc.hoursUntilDry then
        return string.format("%s ~%02d:%02d (%.1f h)", tr("rhm_probe_fc_safe_at", "Optimal at"),
            math.floor(fc.dryAtHour or 0), math.floor(((fc.dryAtHour or 0) % 1) * 60), fc.hoursUntilDry)
    end
    return tr("rhm_oem_status_damp", "DAMP")
end

local function computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local isLossNA = (machineType == "forage" or machineType == "cotton")
    local effPenalty, lossPenalty = 0, 0
    if memory and memory.currentCrop then
        effPenalty, lossPenalty = memory:checkSettingsForCrop(memory.currentCrop, harvestContext)
    end
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if settings and settings.difficultyMotor == 1 then effPenalty = 0 end
    if settings and settings.difficultyLoss == 1 then lossPenalty = 0 end
    local effVal = math.max(0, 100.0 - math.max(0, effPenalty))
    local calibLoss = math.max(0, lossPenalty)
    local wearLoss = 0
    local moistureLoss = 0
    if not isLossNA and spec and spec.loadCalculator and gui.activeVehicle then
        wearLoss = spec.loadCalculator:calculateWearLoss(gui.activeVehicle) or 0
        if spec.loadCalculator.computeMoistureLossPct then
            local liveClogRisk = (memory and memory.settingsClogRisk) or 0.0
            moistureLoss = spec.loadCalculator:computeMoistureLossPct(
                gui.activeVehicle, calibLoss, liveClogRisk, harvestContext) or 0
        end
    end
    local total = isLossNA and 0 or (calibLoss + wearLoss + moistureLoss)
    local grade = "A"
    local gradeTxt = C_TXT.limeBright
    if total > 3.0 then
        grade = "D"; gradeTxt = C_TXT.red
    elseif total > 1.5 then
        grade = "C"; gradeTxt = C_TXT.orange
    elseif total > 0.6 then
        grade = "B"; gradeTxt = C_TXT.amber
    end
    return isLossNA, effVal, calibLoss, moistureLoss, wearLoss, total, grade, gradeTxt
end

local function getDiagForTier(memory, harvestContext, packageLevel)
    local diag = (memory and memory.getSubsystemDiagnostics and memory:getSubsystemDiagnostics(memory.currentCrop, harvestContext)) or nil
    if not diag or (packageLevel or 1) < 2 then
        return nil, 0, nil, 0
    end
    if (packageLevel or 1) >= 3 then
        return diag.sepStatus, diag.sepSeverity or 0, diag.clnStatus, diag.clnSeverity or 0
    end
    local sSev = diag.sepSeverity or 0
    local cSev = diag.clnSeverity or 0
    local sTxt = (sSev > 0) and tr("rhm_diag_sep_warn_t2", "CHECK SEPARATION") or diag.sepStatus
    local cTxt = (cSev > 0) and tr("rhm_diag_cln_warn_t2", "CHECK CLEANING") or diag.clnStatus
    return sTxt, sSev, cTxt, cSev
end

local function drawLockScreen(gui, title, desc, fScale)
    local bx, by, bw, bh = oemRect(gui, 16, 66, 770, 490)
    drawCard(gui, bx, by, bw, bh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)
    drawIconCentered(gui, "tab_upgrades", bx + bw * 0.5, by + bh * 0.62, 54, C_FILL.lime, fScale)
    drawTextAt(bx + bw * 0.5, by + bh * 0.44, 17 * fScale, title, C_TXT.white, RenderText.ALIGN_CENTER, true)
    drawTextAt(bx + bw * 0.5, by + bh * 0.36, 12 * fScale, desc, C_TXT.dim, RenderText.ALIGN_CENTER, false)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- HEADER (x = 16..786, y = 14, h = 44) — Exact Mockup Top Bar
-- ──────────────────────────────────────────────────────────────────────────────
local function drawHeader(gui, packageLevel, fScale)
    local hx, hy, hw, hh = oemRect(gui, 16, 14, 770, 44)
    drawCard(gui, hx, hy, hw, hh, C_FILL.headerBg, C_FILL.cardBrd, 6, 1)

    local nx0, ny0, nw0, nh0 = oemRect(gui, 24, 28, 8, 16)
    if gui.uiUVs and gui.uiUVs["category_notch"] then
        gui:drawUITexture("category_notch", nx0, ny0, nw0, nh0, C_FILL.white)
    else
        drawCard(gui, nx0, ny0, nw0, nh0, C_FILL.lime, nil, 3)
    end

    local fsTitle = 13.0 * fScale
    local tx, ty, _, th = oemRect(gui, 38, 14, 180, 44)
    drawTextAt(tx, ty + (th - fsTitle * 0.72) * 0.5, fsTitle, "REALISTIC HARVESTING", C_TXT.white, RenderText.ALIGN_LEFT, true)

    local verStr = "v" .. ((RHM_Api and RHM_Api.VERSION) or "1.6.5.5-beta-1")
    local vx, vy, vw, vh = oemRect(gui, 214, 25, 96, 22)
    drawCard(gui, vx, vy, vw, vh, C_FILL.limeDarkBg, C_FILL.limeDarkBrd, 4, 1)
    drawTextAt(vx + vw * 0.5, vy + (vh - 9.2 * fScale * 0.72) * 0.5, 9.2 * fScale, verStr, C_TXT.limeBright, RenderText.ALIGN_CENTER, true)

    local sx0, sy0, sw0, sh0 = oemRect(gui, 318, 25, 1, 22)
    gui:drawRect(sx0, sy0, sw0, sh0, C_FILL.divider)

    local vehName = (gui.activeVehicle and gui.activeVehicle.getFullName and gui.activeVehicle:getFullName()) or "COMBINE"
    if #vehName > 20 then vehName = string.sub(vehName, 1, 19) .. "." end
    local nx, ny, _, nh = oemRect(gui, 327, 14, 160, 44)
    drawTextAt(nx, ny + (nh - 11.0 * fScale * 0.72) * 0.5, 11.0 * fScale, string.upper(vehName), C_TXT.text, RenderText.ALIGN_LEFT, true)

    local clockTempStr = getClockAndTempStr()
    local cx, cy, cw, ch = oemRect(gui, 492, 25, 94, 22)
    drawTextAt(cx + cw * 0.5, cy + (ch - 9.8 * fScale * 0.72) * 0.5, 9.8 * fScale, clockTempStr, C_TXT.dim, RenderText.ALIGN_CENTER, true)

    local tTxt = (packageLevel >= 4) and C_TXT.limeBright or ((packageLevel == 3) and C_TXT.cyan or ((packageLevel == 2) and C_TXT.amber or C_TXT.dim))
    local tBrd = (packageLevel >= 4) and C_FILL.lime or ((packageLevel == 3) and C_FILL.cyan or ((packageLevel == 2) and C_FILL.amber or C_FILL.btnBrd))
    local tBg = (packageLevel >= 4) and C_FILL.limeDarkBg or C_FILL.btnBg
    local txp, typ, twp, thp = oemRect(gui, 592, 24, 62, 24)
    drawCard(gui, txp, typ, twp, thp, tBg, tBrd, 4, 1)
    drawTextAt(txp + twp * 0.5, typ + (thp - 9.8 * fScale * 0.72) * 0.5, 9.8 * fScale, string.format("TIER %d", packageLevel), tTxt, RenderText.ALIGN_CENTER, true)

    drawArrowGlyphBtn(gui, 664, 24, 28, 24, false, function()
        gui.oemTab = ((gui.oemTab or 1) - 2) % 4 + 1
    end, fScale)
    drawArrowGlyphBtn(gui, 696, 24, 28, 24, true, function()
        gui.oemTab = (gui.oemTab or 1) % 4 + 1
    end, fScale)
    drawCloseBtn(gui, 732, 24, 42, 24, function()
        gui:close()
    end, fScale)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 1: HARVEST (ЖНИВА) — Exact Approved Mockup Image 6
-- ──────────────────────────────────────────────────────────────────────────────
local function drawRunTab(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, isStrictTier, fScale)
    local hasT3 = (not isStrictTier) or (packageLevel >= 3)
    local hasT2 = (not isStrictTier) or (packageLevel >= 2)
    local d = (spec and spec.data) or {}
    local v = gui.activeVehicle
    local lc = spec and spec.loadCalculator
    local trip = spec and spec.trip

    -- Left Top Card: Field, Width, HP, Crop Selector (16, 66, 379, 86)
    local lx1, ly1, lw1, lh1 = oemRect(gui, 16, 66, 379, 86)
    drawCard(gui, lx1, ly1, lw1, lh1, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local fieldId = (trip and trip.fieldId) or 0
    local fieldLabel = (fieldId > 0) and string.format("%s #%d", tr("rhm_oem_field", "Field"), fieldId) or tr("rhm_oem_no_field", "Field --")
    local width = gui:getCutterWorkingWidth(v)
    local widthStr = (width > 0) and string.format("%.1fm", width) or "--"
    local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp) or (lc and lc.lastEffectiveHp) or 0
    local hpStr = (effHp > 0) and string.format("%.0f HP", effHp) or "--"

    drawTextAt(lx1 + lw1 * 0.04, ly1 + lh1 * 0.68, 11.5 * fScale, fieldLabel, C_TXT.limeBright, RenderText.ALIGN_LEFT, true)
    drawTextAt(lx1 + lw1 * 0.96, ly1 + lh1 * 0.68, 10.5 * fScale, widthStr .. " · " .. hpStr, C_TXT.dim, RenderText.ALIGN_RIGHT, true)

    drawTextAt(lx1 + lw1 * 0.04, ly1 + lh1 * 0.24, 10.5 * fScale, tr("rhm_oem_crop", "Crop"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawArrowGlyphBtn(gui, 182, 111, 28, 28, false, function() gui:cycleCrop(-1) end, fScale)
    local cropName = (memory and memory.currentCrop) or "--"
    if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName and memory and memory.currentCrop then
        cropName = RHM_CombineSettingsDatabase:getCropDisplayName(memory.currentCrop)
    end
    local cbx, cby, cbw, cbh = oemRect(gui, 214, 111, 138, 28)
    drawCard(gui, cbx, cby, cbw, cbh, C_FILL.btnBg, C_FILL.cardBrd, 5, 1)
    drawTextAt(cbx + cbw * 0.5, cby + (cbh - 11.5 * fScale * 0.72) * 0.5, 11.5 * fScale, cropName, C_TXT.white, RenderText.ALIGN_CENTER, true)
    drawArrowGlyphBtn(gui, 356, 111, 28, 28, true, function() gui:cycleCrop(1) end, fScale)

    -- Left Bottom Card: Current Settings Snapshot + Residue Strip (16, 162, 379, 394)
    local lx2, ly2, lw2, lh2 = oemRect(gui, 16, 162, 379, 394)
    drawCard(gui, lx2, ly2, lw2, lh2, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    drawTextAt(lx2 + lw2 * 0.045, ly2 + lh2 * 0.915, 10.5 * fScale, string.upper(tr("rhm_oem_quick_settings", "CURRENT SETTINGS")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    local ex, ey, ew, eh = oemRect(gui, 300, 174, 82, 22)
    drawTextAt(ex + ew, ey + (eh - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, tr("rhm_oem_edit", "Edit >"), C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)
    registerBtn(gui, ex, ey, ew, eh, function() gui.oemTab = 2 end)

    local divx, divy, divw, divh = oemRect(gui, 28, 204, 355, 1)
    gui:drawRect(divx, divy, divw, divh, C_FILL.divider)

    local nParams = #activeParams
    local rowStep = (nParams <= 3) and 82 or 52
    local rowStart = (nParams <= 3) and 220 or 218

    for idx, p in ipairs(activeParams) do
        local ryTop = rowStart + (idx - 1) * rowStep
        local val = (memory and memory.currentSettings and memory.currentSettings[p]) or 50
        local pKey = RHM_CombineSettingsDatabase:getParamLabel(machineType, p)
        local pLbl = tr(pKey, p)
        local physStr = formatParamPhys(machineType, p, val)

        local hasDot, isOk, optDisp = false, true, nil
        if cachedCropSettings and cachedCropSettings[p] ~= nil and memory and memory.getDisplayOptimalForTier then
            local pSet = cachedCropSettings[p]
            local exOpt = (type(pSet) == "table") and (tonumber(pSet.optimal) or 50) or (tonumber(pSet) or 50)
            local exTol = (type(pSet) == "table") and (tonumber(pSet.tolerance) or 5) or 5
            local dOpt, dTol = memory:getDisplayOptimalForTier(memory.currentCrop, p, packageLevel, exOpt, exTol)
            if dOpt ~= nil then
                hasDot = true
                optDisp = dOpt
                isOk = math.abs(val - dOpt) <= (dTol or 5)
            end
        end

        local rowH = (nParams <= 3) and 64 or 42
        local rx, ry, rw, rh = oemRect(gui, 26, ryTop, 359, rowH)
        if gui:checkHover(rx, ry, rw, rh) then
            drawCard(gui, rx, ry, rw, rh, C_FILL.rowHover, nil, 5)
        end
        registerBtn(gui, rx, ry, rw, rh, function() gui.oemTab = 2 end)

        drawIconCentered(gui, getMechIconName(machineType, p), rx + (20 / 359) * rw, ry + rh * 0.5, 22, C_FILL.iconLight, fScale)
        if nParams <= 3 then
            drawTextAt(rx + (44 / 359) * rw, ry + rh * 0.56, 11.5 * fScale, pLbl, C_TXT.white, RenderText.ALIGN_LEFT, true)
            local subTxt = getParamShortSub(machineType, p)
            if optDisp ~= nil then
                subTxt = subTxt .. " · " .. tr("rhm_oem_target_short", "opt") .. " " .. formatParamPhys(machineType, p, optDisp)
            end
            drawTextAt(rx + (44 / 359) * rw, ry + rh * 0.22, 9.5 * fScale, subTxt, C_TXT.dim, RenderText.ALIGN_LEFT, false)
        else
            drawTextAt(rx + (44 / 359) * rw, ry + (rh - 11.0 * fScale * 0.72) * 0.5, 11.0 * fScale, pLbl, C_TXT.white, RenderText.ALIGN_LEFT, true)
        end

        local pbx, pby, pbw, pbh = oemRect(gui, 268, ryTop + ((nParams <= 3) and 20 or 9), 92, 24)
        drawCard(gui, pbx, pby, pbw, pbh, C_FILL.silverBg, C_FILL.silverBrd, 4, 1)
        drawTextAt(pbx + pbw * 0.5, pby + (pbh - 10.2 * fScale * 0.72) * 0.5, 10.2 * fScale, physStr, C_TXT.darkTxt, RenderText.ALIGN_CENTER, true)

        local dx, dy, dw, dh = oemRect(gui, 368, ryTop + ((nParams <= 3) and 27 or 16), 10, 10)
        drawCard(gui, dx, dy, dw, dh, hasDot and (isOk and C_FILL.lime or C_FILL.amber) or C_FILL.dotOff, nil, 5)
    end

    -- Bottom residue / mode strip
    local sdivx, sdivy, sdivw, sdivh = oemRect(gui, 28, 496, 355, 1)
    gui:drawRect(sdivx, sdivy, sdivw, sdivh, C_FILL.divider)
    local scx, scy, scw, sch = oemRect(gui, 28, 508, 355, 36)
    drawIconCentered(gui, (machineType == "grain") and "mech_chopper" or "tab_special", scx + (14 / 355) * scw, scy + sch * 0.5, 20, C_FILL.iconLight, fScale)

    if machineType == "grain" then
        drawTextAt(scx + (32 / 355) * scw, scy + (sch - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, tr("rhm_oem_straw", "Residue"), C_TXT.dim, RenderText.ALIGN_LEFT, true)
        local hasWindrow = getCropHasWindrow(memory, spec)
        local sc = v and v.spec_combine
        local isSwath = sc and (sc.isSwathActive == true)
        local chopHp = (lc and lc.lastPowerChopper) or 0
        if hasWindrow and v and v.setIsSwathActive then
            local btnLbl = isSwath and tr("rhm_oem_windrow", "WINDROW (0 HP)")
                or string.format("%s (+%.0f HP)", tr("rhm_oem_chopper", "CHOPPER"), chopHp)
            drawOemButton(gui, 198, 511, 184, 30, btnLbl, function()
                if gui.activeVehicle and gui.activeVehicle.setIsSwathActive then
                    gui.activeVehicle:setIsSwathActive(not (gui.activeVehicle.spec_combine and gui.activeVehicle.spec_combine.isSwathActive), false)
                end
            end, isSwath and C_FILL.btnBg or C_FILL.limeDarkBg, isSwath and C_FILL.btnBrd or C_FILL.lime, isSwath and C_TXT.white or C_TXT.limeBright, 10.0, fScale)
        else
            local bx, by, bw, bh = oemRect(gui, 198, 511, 184, 30)
            drawCard(gui, bx, by, bw, bh, C_FILL.limeDarkBg, C_FILL.limeDarkBrd, 5, 1)
            local badgeLbl = string.format("%s (+%.0f HP)", tr("rhm_oem_chopper", "CHOPPER"), chopHp)
            drawTextAt(bx + bw * 0.5, by + (bh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, badgeLbl, C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
        end
    else
        drawTextAt(scx + (32 / 355) * scw, scy + (sch - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, getProcessLabel(machineType), C_TXT.dim, RenderText.ALIGN_LEFT, true)
        local _, mVal, _, _, _, _, mLbl, mTxtCol, mFillCol = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
        local bx, by, bw, bh = oemRect(gui, 198, 511, 184, 30)
        drawCard(gui, bx, by, bw, bh, C_FILL.btnBg, mFillCol, 5, 1)
        local badgeTxt = (hasT3 and mVal > 0.1) and string.format("%s · %.1f%%", mLbl, mVal) or mLbl
        drawTextAt(bx + bw * 0.5, by + (bh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, badgeTxt, mTxtCol, RenderText.ALIGN_CENTER, true)
    end

    -- Right Top Card: Hero Engine Load + Limit/Vanilla + Load Bar + 3 Sub-metrics (407, 66, 379, 166)
    local rx1, ry1, rw1, rh1 = oemRect(gui, 407, 66, 379, 166)
    drawCard(gui, rx1, ry1, rw1, rh1, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local loadVal = (d.load) or (lc and lc.getEngineLoad and lc:getEngineLoad()) or 0
    local loadTxtCol = (loadVal >= 98) and C_TXT.red or ((loadVal >= 90) and C_TXT.amber or C_TXT.limeBright)
    local loadFillCol = (loadVal >= 98) and C_FILL.red or ((loadVal >= 90) and C_FILL.amber or C_FILL.lime)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.80, 10.0 * fScale, string.upper(tr("rhm_ui_card_engine_load", "ENGINE LOAD")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.48, 36.0 * fScale, string.format("%.0f%%", loadVal), loadTxtCol, RenderText.ALIGN_LEFT, true)

    local recSpd = (d.recommendedSpeed and d.recommendedSpeed > 0 and d.recommendedSpeed) or (lc and lc.speedLimit) or 0
    local vanSpd = (lc and (lc.vanillaWorkingSpeed or lc.genuineSpeedLimit)) or 10.0
    if vanSpd <= 0 then vanSpd = 10.0 end
    drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.80, 10.0 * fScale, tr("rhm_oem_speed_limit", "Limit / Vanilla"), C_TXT.dim, RenderText.ALIGN_RIGHT, false)
    local spdStr = (recSpd > 0 and recSpd < 100) and string.format("%.1f / %.0f", recSpd, vanSpd) or string.format("%.0f / %.0f", vanSpd, vanSpd)
    drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.54, 19.0 * fScale, spdStr, C_TXT.white, RenderText.ALIGN_RIGHT, true)

    local lbx, lby, lbw, lbh = oemRect(gui, 424, 158, 345, 11)
    drawCard(gui, lbx, lby, lbw, lbh, C_FILL.trackBg, C_FILL.trackBrd, 4, 1)
    local loadFillRatio = math.max(0, math.min(1, loadVal / 100))
    if loadFillRatio > 0.01 then
        drawCard(gui, lbx, lby, math.max(lbh, lbw * loadFillRatio), lbh, loadFillCol, nil, 4)
    end

    local sdiv2x, sdiv2y, sdiv2w, sdiv2h = oemRect(gui, 424, 180, 345, 1)
    gui:drawRect(sdiv2x, sdiv2y, sdiv2w, sdiv2h, C_FILL.divider)

    local isLossNA, effVal, _, _, _, totalLoss, grade, gradeTxt = computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local yieldStr = hasT3 and string.format("%.1f t/ha", d.yield or 0) or "-- [T3]"
    local flowStr = hasT3 and string.format("%.0f t/h", d.tonPerHour or 0) or "-- [T3]"
    if RHM_UnitConverter and hasT3 then
        local unitSys = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.unitSystem) or 1
        local yv, ys = RHM_UnitConverter.convertYield(d.yield or 0, unitSys, spec and spec.lastFruitType)
        local pv, ps = RHM_UnitConverter.convertProductivity(d.tonPerHour or 0, unitSys, spec and spec.lastFruitType, d.litersPerHour)
        yieldStr = string.format("%.1f %s", yv or 0, ys or "t/ha")
        flowStr = string.format("%.0f %s", pv or 0, ps or "t/h")
    end

    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rhm_hud_hdr_yield", "YIELD"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.07, 13.0 * fScale, yieldStr, hasT3 and C_TXT.limeBright or C_TXT.dim, RenderText.ALIGN_LEFT, true)

    drawTextAt(rx1 + rw1 * 0.37, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rhm_hud_hdr_throughput", "FLOW"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(rx1 + rw1 * 0.37, ry1 + rh1 * 0.07, 13.0 * fScale, flowStr, hasT3 and C_TXT.white or C_TXT.dim, RenderText.ALIGN_LEFT, true)

    if isLossNA then
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rhm_oem_speed_eff", "SPEED EFF."), C_TXT.dim, RenderText.ALIGN_RIGHT, false)
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.07, 13.0 * fScale, string.format("%.1f%%", effVal), C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)
    else
        local lossDisp = hasT2 and string.format("%.1f%% [%s]", totalLoss, grade) or "-- [T2]"
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rhm_hud_hdr_loss", "LOSS"), C_TXT.dim, RenderText.ALIGN_RIGHT, false)
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.07, 13.0 * fScale, lossDisp, hasT2 and gradeTxt or C_TXT.dim, RenderText.ALIGN_RIGHT, true)
    end

    -- Right Bottom Card: Target Load Slider, Opaque T4 Toggles, Clog Bar & Reverse, Tank/Field (407, 242, 379, 314)
    local rx2, ry2, rw2, rh2 = oemRect(gui, 407, 242, 379, 314)
    drawCard(gui, rx2, ry2, rw2, rh2, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local curTarget = (memory and memory.currentSettings and memory.currentSettings.targetEngineLoad) or 90
    local tlHitX, tlHitY, tlHitW, tlHitH = oemRect(gui, 419, 276, 355, 36)
    if gui:checkHover(tlHitX, tlHitY, tlHitW, tlHitH) then
        gui.hoveredParameter = "targetEngineLoad"
    end
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.90, 10.5 * fScale, tr("rhm_target_load", "Target Engine Load"), C_TXT.text, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx2 + rw2 * 0.955, ry2 + rh2 * 0.90, 13.0 * fScale, string.format("%d%%", curTarget), C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)

    drawStepGlyphBtn(gui, 422, 282, 30, 24, false, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter("targetEngineLoad", -1, isFast)
    end, fScale)
    drawInteractiveSlider(gui, 462, 289, 268, "targetEngineLoad", curTarget, false, nil, nil, true, fScale)
    drawStepGlyphBtn(gui, 740, 282, 30, 24, true, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter("targetEngineLoad", 1, isFast)
    end, fScale)

    -- Opaque dark forest-green T4 toggles (zero neon border bleed!)
    local isT4 = (packageLevel >= 4)
    local trimOn = isT4 and memory and memory.playerAutoTrim == true
    local slugOn = isT4 and (memory == nil or memory.antiSlugEnabled ~= false)
    local trimLbl = tr("rhm_ui_auto_trim_label", "Auto-Trim") .. ": " .. (isT4 and (trimOn and "ON" or "OFF") or "T4")
    local slugLbl = tr("rhm_ui_anti_slug_label", "Anti-Slug") .. ": " .. (isT4 and (slugOn and "ON" or "OFF") or "T4")

    drawOemButton(gui, 422, 324, 170, 34, trimLbl, function()
        if isT4 and memory and memory.requestSetPlayerAutoTrim then
            memory:requestSetPlayerAutoTrim(not (memory.playerAutoTrim == true))
        end
    end, trimOn and C_FILL.limeDarkBg or C_FILL.btnBg, trimOn and C_FILL.lime or C_FILL.cardBrd, trimOn and C_TXT.limeBright or C_TXT.dim, 10.5, fScale)

    drawOemButton(gui, 600, 324, 170, 34, slugLbl, function()
        if isT4 and memory and memory.requestSetAntiSlug then
            memory:requestSetAntiSlug(not (memory.antiSlugEnabled ~= false))
        end
    end, slugOn and C_FILL.limeDarkBg or C_FILL.btnBg, slugOn and C_FILL.lime or C_FILL.cardBrd, slugOn and C_TXT.limeBright or C_TXT.dim, 10.5, fScale)

    -- Clogging section
    local cdivx, cdivy, cdivw, cdivh = oemRect(gui, 422, 374, 348, 1)
    gui:drawRect(cdivx, cdivy, cdivw, cdivh, C_FILL.divider)

    local clogLvl = (d.clogLevel) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogLevel) or 0
    local clogTxtCol = (clogLvl >= 65) and C_TXT.red or ((clogLvl >= 35) and C_TXT.amber or C_TXT.limeBright)
    local clogFillCol = (clogLvl >= 65) and C_FILL.red or ((clogLvl >= 35) and C_FILL.amber or C_FILL.lime)
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.50, 10.2 * fScale, string.upper(tr("rhm_oem_clogging", "CLOGGING")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx2 + rw2 * 0.955, ry2 + rh2 * 0.50, 11.5 * fScale, string.format("%.0f%%", clogLvl), clogTxtCol, RenderText.ALIGN_RIGHT, true)

    local cbx2, cby2, cbw2, cbh2 = oemRect(gui, 422, 410, 348, 10)
    drawCard(gui, cbx2, cby2, cbw2, cbh2, C_FILL.trackBg, C_FILL.trackBrd, 4, 1)
    if clogLvl > 0.5 then
        drawCard(gui, cbx2, cby2, math.max(cbh2, cbw2 * math.min(1, clogLvl / 100)), cbh2, clogFillCol, nil, 4)
    end

    local isReversing = d.isClogReversing == true
    local revLbl = isReversing and tr("rhm_oem_reversing", "REVERSING...") or tr("rhm_oem_reverse_btn", "Reverse Clear (RShift+B)")
    drawOemButton(gui, 422, 432, 348, 34, revLbl, function()
        if not gui.activeVehicle or not RHM_ClogActionEvent then return end
        local clogState = (d.clogState) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogState) or 0
        if clogLvl > 0.5 and clogState < 3 then
            local ev = RHM_ClogActionEvent.new(gui.activeVehicle, RHM_ClogActionEvent.ACTION_REVERSE_COMPLETE, false)
            if g_server then ev:run(nil) else g_client:getServerConnection():sendEvent(ev) end
        end
    end, (clogLvl >= 35) and C_FILL.amberBg or C_FILL.btnBg, (clogLvl >= 35) and C_FILL.amberBrd or C_FILL.btnBrd, (clogLvl >= 35) and C_TXT.amber or C_TXT.text, 10.5, fScale)

    -- Bottom Tank/Field + RShift+J
    local tdivx, tdivy, tdivw, tdivh = oemRect(gui, 422, 498, 348, 1)
    gui:drawRect(tdivx, tdivy, tdivw, tdivh, C_FILL.divider)

    local tankStr
    if machineType == "forage" then
        tankStr = tr("rhm_oem_trailer_direct", "Direct trailer discharge")
    else
        local fillIdx = (v and v.spec_combine and v.spec_combine.fillUnitIndex) or 1
        local cap = (v and v.getFillUnitCapacity and v:getFillUnitCapacity(fillIdx)) or 0
        local lvl = (v and v.getFillUnitFillLevel and v:getFillUnitFillLevel(fillIdx)) or 0
        if cap > 0 then
            local pct = math.floor((lvl / cap) * 100 + 0.5)
            local lbl = (machineType == "cotton") and tr("rhm_oem_bale", "Bale") or tr("rhm_oem_tank", "Tank")
            tankStr = string.format("%s %d%%", lbl, pct)
        else
            tankStr = tr("rhm_oem_tank_na", "No hopper")
        end
    end
    local areaHa = (trip and trip.harvestedAreaHa) or 0
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.08, 10.5 * fScale, string.format("%s · %.2f ha", tankStr, areaHa), C_TXT.text, RenderText.ALIGN_LEFT, true)

    drawOemButton(gui, 680, 510, 90, 32, "RShift+J", function()
        if g_realisticHarvestManager and g_realisticHarvestManager.showHarvestHistoryGUI then
            gui:close()
            g_realisticHarvestManager:showHarvestHistoryGUI(gui.activeVehicle)
        end
    end, C_FILL.limeDarkBg, C_FILL.limeDarkBrd, C_TXT.limeBright, 10.5, fScale)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 2: SETTINGS (НАЛАШТ.) — Exact Approved Mockup Image 7
-- ──────────────────────────────────────────────────────────────────────────────
local function drawStepCard(gui, x, y, w, h, p, machineType, packageLevel, memory, cachedCropSettings, isThree, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    if gui:checkHover(rx, ry, rw, rh) then
        gui.hoveredParameter = p
    end
    drawCard(gui, rx, ry, rw, rh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local val = (memory and memory.currentSettings and memory.currentSettings[p]) or 50
    local pKey = RHM_CombineSettingsDatabase:getParamLabel(machineType, p)
    local pLbl = tr(pKey, p)
    local physStr = formatParamPhys(machineType, p, val)

    local hasOpt, dispOpt, dispTol, isOk = false, 50, 5, true
    if cachedCropSettings and cachedCropSettings[p] ~= nil and memory and memory.getDisplayOptimalForTier then
        local pSet = cachedCropSettings[p]
        local exOpt = (type(pSet) == "table") and (tonumber(pSet.optimal) or 50) or (tonumber(pSet) or 50)
        local exTol = (type(pSet) == "table") and (tonumber(pSet.tolerance) or 5) or 5
        local dOpt, dTol = memory:getDisplayOptimalForTier(memory.currentCrop, p, packageLevel, exOpt, exTol)
        if dOpt ~= nil then
            hasOpt = true
            dispOpt = dOpt
            dispTol = dTol or 5
            isOk = math.abs(val - dispOpt) <= dispTol
        end
    end
    local dotCol = hasOpt and (isOk and C_FILL.lime or C_FILL.amber) or C_FILL.dotOff

    drawTextAt(rx + rw * 0.06, ry + rh - 20 * fScale, 11.0 * fScale, pLbl, C_TXT.white, RenderText.ALIGN_LEFT, true)
    if isThree then
        drawTextAt(rx + rw * 0.06, ry + rh - 36 * fScale, 9.5 * fScale, getParamShortSub(machineType, p), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    end
    local dx, dy, dw, dh = oemRect(gui, x + w - 20, y + 12, 10, 10)
    drawCard(gui, dx, dy, dw, dh, dotCol, nil, 5)

    -- Bold white mechanical silhouette icon (exact mockup focal point!)
    local iconSz = isThree and 56 or 46
    local icCenterY = isThree and (ry + rh * 0.58) or (ry + rh * 0.60)
    drawIconCentered(gui, getMechIconName(machineType, p), rx + rw * 0.5, icCenterY, iconSz, C_FILL.iconLight, fScale)
    if isThree and hasOpt then
        local optStr = tr("rhm_oem_target_short", "Target") .. ": " .. formatParamPhys(machineType, p, dispOpt)
        drawTextAt(rx + rw * 0.5, ry + rh * 0.36, 10.0 * fScale, optStr, C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
    end

    -- Stepper row: [−]  [#D9D9D9 silver value]  [+]
    local btnY = y + h - 72
    drawStepGlyphBtn(gui, x + 10, btnY, 30, 26, false, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter(p, -1, isFast)
    end, fScale)

    local vx, vy, vw, vh = oemRect(gui, x + 44, btnY, w - 88, 26)
    drawCard(gui, vx, vy, vw, vh, C_FILL.silverBg, C_FILL.silverBrd, 4, 1)
    drawTextAt(vx + vw * 0.5, vy + (vh - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, physStr, C_TXT.darkTxt, RenderText.ALIGN_CENTER, true)

    drawStepGlyphBtn(gui, x + w - 40, btnY, 30, 26, true, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter(p, 1, isFast)
    end, fScale)

    -- Interactive draggable metallic slider w/ sweet-spot ticks
    drawInteractiveSlider(gui, x + 14, y + h - 28, w - 28, p, val, hasOpt, dispOpt, dispTol, isOk, fScale)
end

local function drawSettingsTab(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, isStrictTier, fScale)
    local hasT2 = (not isStrictTier) or (packageLevel >= 2)
    local _, mVal, _, _, _, _, mLbl, mTxtCol, mFillCol = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
    local _, tempC = getClockAndTempStr()
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local dewPct = math.floor(((spec and spec.data and spec.data.strawWetnessRatio) or (mSys and mSys.strawWetness) or 0) * 100 + 0.5)

    -- Top 3 Condition Pills (y = 66, h = 40)
    local p1x, p1y, p1w, p1h = oemRect(gui, 16, 66, 250, 40)
    drawCard(gui, p1x, p1y, p1w, p1h, C_FILL.cardBg, C_FILL.cardBrd, 5, 1)
    local presetStr = (memory and memory.currentProfile and memory.currentProfile ~= "") and memory.currentProfile
        or ((memory and memory.hasManualTuning) and tr("rhm_oem_preset_custom", "Manual") or tr("rhm_oem_preset_factory", "Factory"))
    drawTextAt(p1x + p1w * 0.05, p1y + (p1h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, presetStr, C_TXT.white, RenderText.ALIGN_LEFT, true)
    local cx1, cy1, cw1, ch1 = oemRect(gui, 198, 76, 60, 20)
    drawTextAt(cx1 + cw1, cy1 + (ch1 - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, tr("rhm_oem_change", "Change"), C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)
    registerBtn(gui, cx1, cy1, cw1, ch1, function() gui.oemTab = 4 end)

    local p2x, p2y, p2w, p2h = oemRect(gui, 276, 66, 250, 40)
    drawCard(gui, p2x, p2y, p2w, p2h, C_FILL.cardBg, C_FILL.cardBrd, 5, 1)
    local c2Txt = (mVal > 0.1) and string.format("%s · %.1f%%", mLbl, mVal) or mLbl
    drawIconCentered(gui, "moisture", p2x + (20 / 250) * p2w, p2y + p2h * 0.5, 18, mFillCol, fScale)
    drawTextAt(p2x + (36 / 250) * p2w, p2y + (p2h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, c2Txt, mTxtCol, RenderText.ALIGN_LEFT, true)

    local p3x, p3y, p3w, p3h = oemRect(gui, 536, 66, 250, 40)
    drawCard(gui, p3x, p3y, p3w, p3h, C_FILL.cardBg, C_FILL.cardBrd, 5, 1)
    local sign = (tempC > 0) and "+" or ""
    local c3Txt = string.format("%s %d%% · %s%.0f°C", tr("rhm_oem_dew", "Dew"), dewPct, sign, tempC)
    drawIconCentered(gui, "tab_moisture", p3x + (20 / 250) * p3w, p3y + p3h * 0.5, 18, C_FILL.lime, fScale)
    drawTextAt(p3x + (36 / 250) * p3w, p3y + (p3h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, c3Txt, C_TXT.white, RenderText.ALIGN_LEFT, true)

    -- Left Loss Monitor Card (16, 116, 246, 440)
    local mx, my, mw, mh = oemRect(gui, 16, 116, 246, 440)
    drawCard(gui, mx, my, mw, mh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local isLossNA, effVal, calibLoss, moistLoss, wearLoss, totalLoss, _, gradeTxt = computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local monTitle = isLossNA and tr("rhm_oem_monitor_work", "Work Monitor") or tr("rhm_oem_monitor_loss", "Loss Monitor")
    drawTextAt(mx + mw * 0.5, my + mh * 0.78, 10.5 * fScale, string.upper(monTitle), C_TXT.dim, RenderText.ALIGN_CENTER, true)

    if isLossNA then
        drawTextAt(mx + mw * 0.5, my + mh * 0.63, 38.0 * fScale, "N/A", C_TXT.dim, RenderText.ALIGN_CENTER, true)
        drawTextAt(mx + mw * 0.5, my + mh * 0.55, 11.0 * fScale, string.format("%s %.1f%%", tr("rhm_oem_speed_eff", "Eff."), effVal), C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
    elseif not hasT2 then
        drawTextAt(mx + mw * 0.5, my + mh * 0.63, 28.0 * fScale, "-- [T2]", C_TXT.dim, RenderText.ALIGN_CENTER, true)
        drawTextAt(mx + mw * 0.5, my + mh * 0.55, 9.8 * fScale, tr("rhm_oem_req_t2", "Requires Tier 2"), C_TXT.dim, RenderText.ALIGN_CENTER, false)
    else
        drawTextAt(mx + mw * 0.5, my + mh * 0.63, 40.0 * fScale, string.format("%.1f%%", totalLoss), gradeTxt, RenderText.ALIGN_CENTER, true)
        local brk = string.format("%s %.1f%% · %s %.1f%% · %s %.1f%%",
            tr("rhm_oem_lbl_cal", "Cal"), calibLoss, tr("rhm_oem_lbl_env", "Env"), moistLoss, tr("rhm_oem_lbl_wear", "Wear"), wearLoss)
        drawTextAt(mx + mw * 0.5, my + mh * 0.55, 9.0 * fScale, brk, C_TXT.dim, RenderText.ALIGN_CENTER, false)
    end

    -- Opaque SEP / CLN diagnostic banners (stacked full width so long text never clips!)
    local sepTxt, sepSev, clnTxt, clnSev = getDiagForTier(memory, harvestContext, packageLevel)
    local sepBg = (packageLevel < 2) and C_FILL.btnBg or ((sepSev == 0) and C_FILL.limeDarkBg or C_FILL.amberBg)
    local sepBrd = (packageLevel < 2) and C_FILL.cardBrd or ((sepSev == 0) and C_FILL.limeDarkBrd or C_FILL.amberBrd)
    local sepCol = (packageLevel < 2) and C_TXT.dim or ((sepSev == 0) and C_TXT.limeBright or C_TXT.amber)
    local sx1, sy1, sw1, sh1 = oemRect(gui, 28, 336, 222, 34)
    drawCard(gui, sx1, sy1, sw1, sh1, sepBg, sepBrd, 5, 1)
    drawTextAt(sx1 + sw1 * 0.5, sy1 + (sh1 - 9.0 * fScale * 0.72) * 0.5, 9.0 * fScale,
        "SEP · " .. ((packageLevel < 2) and tr("rhm_oem_manual", "MANUAL") or (sepTxt or "OK")), sepCol, RenderText.ALIGN_CENTER, true)

    local clnBg = (packageLevel < 2) and C_FILL.btnBg or ((clnSev == 0) and C_FILL.limeDarkBg or C_FILL.amberBg)
    local clnBrd = (packageLevel < 2) and C_FILL.cardBrd or ((clnSev == 0) and C_FILL.limeDarkBrd or C_FILL.amberBrd)
    local clnCol = (packageLevel < 2) and C_TXT.dim or ((clnSev == 0) and C_TXT.limeBright or C_TXT.amber)
    local sx2, sy2, sw2, sh2 = oemRect(gui, 28, 378, 222, 34)
    drawCard(gui, sx2, sy2, sw2, sh2, clnBg, clnBrd, 5, 1)
    drawTextAt(sx2 + sw2 * 0.5, sy2 + (sh2 - 9.0 * fScale * 0.72) * 0.5, 9.0 * fScale,
        "CLN · " .. ((packageLevel < 2) and tr("rhm_oem_manual", "MANUAL") or (clnTxt or "OK")), clnCol, RenderText.ALIGN_CENTER, true)

    -- Reset & Auto AI footer buttons (opaque dark crimson & bright lime!)
    do
        local bx, by, bw, bh = oemRect(gui, 28, 504, 107, 36)
        local hov = gui:checkHover(bx, by, bw, bh)
        local tex = (hov and gui.uiUVs and gui.uiUVs["btn_footer_reset_hover"]) and "btn_footer_reset_hover" or "btn_footer_reset"
        if gui.uiUVs and gui.uiUVs[tex] then
            gui:drawUITexture(tex, bx, by, bw, bh, C_FILL.white)
        else
            drawCard(gui, bx, by, bw, bh, hov and C_FILL.closeHover or C_FILL.redBg, C_FILL.redBrd, 5, 1)
        end
        drawTextAt(bx + bw * 0.5, by + (bh - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, tr("rhm_oem_reset", "Reset"), C_TXT.white, RenderText.ALIGN_CENTER, true)
        registerBtn(gui, bx, by, bw, bh, function()
            if memory and memory.requestResetSettings then memory:requestResetSettings() end
        end)
    end

    do
        local isT4 = (packageLevel >= 4)
        local bx, by, bw, bh = oemRect(gui, 143, 504, 107, 36)
        local hov = gui:checkHover(bx, by, bw, bh)
        if isT4 then
            local tex = (hov and gui.uiUVs and gui.uiUVs["btn_footer_ai_hover"]) and "btn_footer_ai_hover" or "btn_footer_ai"
            if gui.uiUVs and gui.uiUVs[tex] then
                gui:drawUITexture(tex, bx, by, bw, bh, C_FILL.white)
            else
                drawCard(gui, bx, by, bw, bh, hov and C_FILL.limeHover or C_FILL.lime, C_FILL.lime, 5, 1)
            end
            drawTextAt(bx + bw * 0.5, by + (bh - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, tr("rhm_ui_btn_ai_auto", "Auto-Tune"), C_TXT.darkTxt, RenderText.ALIGN_CENTER, true)
        else
            drawCard(gui, bx, by, bw, bh, hov and C_FILL.btnHover or C_FILL.btnBg, C_FILL.cardBrd, 5, 1)
            drawTextAt(bx + bw * 0.5, by + (bh - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, tr("rhm_ui_btn_auto_locked", "AI [T4]"), C_TXT.dim, RenderText.ALIGN_CENTER, true)
        end
        registerBtn(gui, bx, by, bw, bh, function()
            if isT4 and memory and memory.requestAutoSettings then
                memory:requestAutoSettings()
            elseif RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
                RHM_NotificationManager.INSTANCE:showNotification("Realistic Harvesting", tr("rhm_msg_req_tier4", "Requires Tier 4"), 3500)
            end
        end)
    end

    -- Right Parameter Cards Grid (274, 116, 512, 440)
    local nParams = #activeParams
    if nParams <= 3 then
        for i, p in ipairs(activeParams) do
            drawStepCard(gui, 274 + (i - 1) * 174, 116, 164, 440, p, machineType, packageLevel, memory, cachedCropSettings, true, fScale)
        end
    else
        for i = 1, 2 do
            if activeParams[i] then
                drawStepCard(gui, 274 + (i - 1) * 261, 116, 251, 215, activeParams[i], machineType, packageLevel, memory, cachedCropSettings, false, fScale)
            end
        end
        for i = 3, math.min(5, nParams) do
            drawStepCard(gui, 274 + (i - 3) * 174, 341, 164, 215, activeParams[i], machineType, packageLevel, memory, cachedCropSettings, false, fScale)
        end
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 3: SYSTEMS (СИСТЕМИ) — Exact Approved Mockup Image 8
-- ──────────────────────────────────────────────────────────────────────────────
local function drawSystemsTab(gui, spec, memory, machineType, packageLevel, isStrictTier, fScale)
    if isStrictTier and packageLevel < 3 then
        drawLockScreen(gui, tr("rhm_oem_lock_t3_title", "Telemetry Package Required (Tier 3)"),
            tr("rhm_oem_lock_t3_desc", "Upgrade this combine in the workshop to unlock 3-layer moisture, 18h forecast & power balance."), fScale)
        return
    end

    local d = (spec and spec.data) or {}
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local _, mVal, mLimit, mMinDry, mMode, _, mLbl, mTxtCol, mFillCol = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)

    -- Top Card: 3-Layer Moisture & Weather (16, 66, 770, 244)
    local mx, my, mw, mh = oemRect(gui, 16, 66, 770, 244)
    drawCard(gui, mx, my, mw, mh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    drawIconCentered(gui, "tab_moisture", mx + (24 / 770) * mw, my + mh - 24 * fScale, 20, C_FILL.lime, fScale)
    drawTextAt(mx + (42 / 770) * mw, my + mh - 28 * fScale, 11.2 * fScale, string.upper(tr("rhm_oem_moisture_3layer", "MOISTURE & WEATHER (3 LAYERS)")), C_TXT.white, RenderText.ALIGN_LEFT, true)

    local sbx, sby, sbw, sbh = oemRect(gui, 636, 76, 134, 26)
    drawCard(gui, sbx, sby, sbw, sbh, C_FILL.btnBg, mFillCol, 4, 1)
    drawTextAt(sbx + sbw * 0.5, sby + (sbh - 9.8 * fScale * 0.72) * 0.5, 9.8 * fScale, mLbl, mTxtCol, RenderText.ALIGN_CENTER, true)

    local minS = (mMode == "soil") and 10 or math.max(2, mMinDry - 4)
    local maxS = (mMode == "soil") and 38 or math.min(85, mLimit + 8)
    local span = math.max(1, maxS - minS)
    drawTextAt(mx + mw * 0.025, my + mh * 0.66, 9.8 * fScale, string.format("%s (%.0f..%.0f%%)", tr("rhm_oem_window", "Window"), minS, maxS), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(mx + mw * 0.975, my + mh * 0.66, 10.5 * fScale, string.format("%.1f%% (%.1f - %.1f%%)", mVal, mMinDry, mLimit), C_TXT.white, RenderText.ALIGN_RIGHT, true)

    local bx, by, bw, bh = oemRect(gui, 34, 150, 734, 12)
    drawCard(gui, bx, by, bw, bh, C_FILL.trackBg, C_FILL.trackBrd, 5, 1)
    if mVal > 0.1 then
        local fillR = math.max(0, math.min(1, (mVal - minS) / span))
        drawCard(gui, bx, by, math.max(bh, bw * fillR), bh, mFillCol, nil, 5)
    end
    local tickW = 2 / (g_screenWidth or 1920)
    if mMinDry > 0 then
        local tMin = math.max(0, math.min(1, (mMinDry - minS) / span))
        gui:drawRect(bx + tMin * bw - tickW * 0.5, by - 0.003, tickW, bh + 0.006, C_FILL.orange)
    end
    local tMax = math.max(0, math.min(1, (mLimit - minS) / span))
    gui:drawRect(bx + tMax * bw - tickW * 0.5, by - 0.003, tickW, bh + 0.006, C_FILL.white)

    local dewPct = math.floor(((d.strawWetnessRatio) or (mSys and mSys.strawWetness) or 0) * 100 + 0.5)
    local soilPct = (d.soilMoisturePct) or (mSys and (12.0 + (mSys.soilWetness or 0.25) * 26.0)) or 18.0
    local _, tempC = getClockAndTempStr()
    local dryIdx = (d.drynessIndex) or (mSys and mSys.drynessIndex) or 0
    local frostIdx = (d.soilFrost) or (mSys and mSys.soilFrost) or 0

    local cols = {
        { lbl = tr("rhm_oem_dew", "Dew"),     val = string.format("%d%%", dewPct),   col = C_TXT.white },
        { lbl = tr("rhm_oem_soil", "Soil"),   val = string.format("%.1f%%", soilPct), col = (frostIdx >= 0.28) and C_TXT.ice or C_TXT.cyan },
        { lbl = tr("rhm_oem_air", "Air"),     val = string.format("%s%.0f°C", tempC > 0 and "+" or "", tempC), col = C_TXT.white },
        { lbl = tr("rhm_oem_dry_idx", "Dry"), val = string.format("%.2f", dryIdx),   col = C_TXT.orange },
        { lbl = tr("rhm_oem_frost", "Frost"), val = string.format("%.2f", frostIdx), col = C_TXT.ice },
    }
    for i, item in ipairs(cols) do
        local cx = mx + mw * (0.04 + (i - 1) * 0.19)
        drawTextAt(cx, my + mh * 0.34, 9.5 * fScale, item.lbl, C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(cx, my + mh * 0.20, 16.0 * fScale, item.val, item.col, RenderText.ALIGN_LEFT, true)
    end

    local fdivx, fdivy, fdivw, fdivh = oemRect(gui, 34, 268, 734, 1)
    gui:drawRect(fdivx, fdivy, fdivw, fdivh, C_FILL.divider)
    local fc = getCachedForecast(gui, gui.activeVehicle, memory and memory.currentCrop, machineType, d.isPickup, mVal, mLimit)
    drawTextAt(mx + mw * 0.025, my + mh * 0.065, 10.0 * fScale, tr("rhm_oem_forecast_18h", "18h Window Forecast"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(mx + mw * 0.975, my + mh * 0.065, 10.5 * fScale, formatForecastText(fc), C_TXT.cyan, RenderText.ALIGN_RIGHT, true)

    -- Bottom Left Card: Power Balance (16, 322, 379, 234)
    local px, py, pw, ph = oemRect(gui, 16, 322, 379, 234)
    drawCard(gui, px, py, pw, ph, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)
    local lc = spec and spec.loadCalculator
    local pBase = (lc and lc.lastPowerBase) or 0
    local pHdr = (lc and lc.lastPowerHeader) or 0
    local pProc = (lc and lc.lastPowerProcess) or 0
    local pChop = (lc and lc.lastPowerChopper) or 0
    local pSoil = (lc and lc.lastPowerSoil) or 0
    local pTot = pBase + pHdr + pProc + pChop + pSoil
    local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp) or (lc and lc.lastEffectiveHp) or 1

    drawTextAt(px + pw * 0.045, py + ph * 0.85, 11.0 * fScale, string.upper(tr("rhm_oem_power_balance", "POWER BALANCE")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(px + pw * 0.955, py + ph * 0.85, 11.5 * fScale, string.format("%.0f / %.0f HP", pTot, effHp), C_TXT.white, RenderText.ALIGN_RIGHT, true)

    local sbx2, sby2, sbw2, sbh2 = oemRect(gui, 30, 392, 349, 22)
    drawCard(gui, sbx2, sby2, sbw2, sbh2, C_FILL.trackBg, C_FILL.trackBrd, 4, 1)
    local denom = math.max(pTot, effHp, 1)
    local curX = sbx2
    local function drawSeg(hp, col)
        if hp <= 0.2 then return end
        local w = (hp / denom) * sbw2
        gui:drawRect(curX, sby2, w, sbh2, col)
        curX = curX + w
    end
    drawSeg(pBase, C_FILL.graySeg)
    drawSeg(pHdr, C_FILL.cyan)
    drawSeg(pProc, C_FILL.lime)
    drawSeg(pChop, C_FILL.amber)
    drawSeg(pSoil, C_FILL.orange)

    local legend = {
        { lbl = tr("rhm_oem_p_base", "Base"),      hp = pBase, col = C_FILL.graySeg },
        { lbl = tr("rhm_oem_p_hdr", "Header"),     hp = pHdr,  col = C_FILL.cyan },
        { lbl = getProcessLabel(machineType),      hp = pProc, col = C_FILL.lime },
        { lbl = tr("rhm_oem_chopper", "Chopper"),  hp = pChop, col = C_FILL.amber },
        { lbl = tr("rhm_oem_soil", "Soil"),        hp = pSoil, col = C_FILL.orange },
    }
    for i, seg in ipairs(legend) do
        local colIdx = (i - 1) % 2
        local rowIdx = math.floor((i - 1) / 2)
        local lx = px + pw * (0.045 + colIdx * 0.50)
        local ly = py + ph * (0.37 - rowIdx * 0.14)
        gui:drawRect(lx, ly + 0.002, 0.006, 0.011, seg.col)
        drawTextAt(lx + 0.010, ly, 10.0 * fScale, string.format("%s: %.0f HP", seg.lbl, seg.hp), C_TXT.text, RenderText.ALIGN_LEFT, false)
    end

    -- Bottom Right Card: Slope, Weeds & Wear (407, 322, 379, 234)
    local wx, wy, ww, wh = oemRect(gui, 407, 322, 379, 234)
    drawCard(gui, wx, wy, ww, wh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)
    drawTextAt(wx + ww * 0.045, wy + wh * 0.85, 11.0 * fScale, string.upper(tr("rhm_oem_field_mech", "SLOPE, WEEDS & WEAR")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    if lc and lc.hasSlopeCompensation then
        drawTextAt(wx + ww * 0.955, wy + wh * 0.85, 10.0 * fScale, "AUTO-LEVEL", C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)
    end

    local rollDeg = (lc and lc.smoothedBodyRollDeg) or 0
    local pitchDeg = (lc and lc.smoothedBodyPitchDeg) or 0
    local weedPct = ((d.weedRatio) or 0) * 100
    local cWearLoss = (lc and lc.cutterWearLoss) or 0
    local mWearLoss = (lc and lc.combineWearLoss) or 0
    local unitWearLbl = (machineType == "grain") and tr("rhm_oem_wear_thresher", "Thresher Wear") or tr("rhm_oem_wear_unit", "Unit Wear")

    drawTextAt(wx + ww * 0.045, wy + wh * 0.56, 9.5 * fScale, tr("rhm_oem_roll_pitch", "Roll / Pitch"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(wx + ww * 0.045, wy + wh * 0.43, 15.5 * fScale, string.format("%.1f° / %.1f°", rollDeg, pitchDeg), C_TXT.white, RenderText.ALIGN_LEFT, true)

    drawTextAt(wx + ww * 0.54, wy + wh * 0.56, 9.5 * fScale, tr("rhm_hud_hdr_weed", "WEEDS"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(wx + ww * 0.54, wy + wh * 0.43, 15.5 * fScale, string.format("%.1f%%", weedPct), (weedPct > 6) and C_TXT.amber or C_TXT.white, RenderText.ALIGN_LEFT, true)

    drawTextAt(wx + ww * 0.045, wy + wh * 0.24, 9.5 * fScale, tr("rhm_oem_wear_cutter", "Cutter Wear Loss"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(wx + ww * 0.045, wy + wh * 0.11, 14.5 * fScale, string.format("+%.2f%%", cWearLoss), C_TXT.white, RenderText.ALIGN_LEFT, true)

    drawTextAt(wx + ww * 0.54, wy + wh * 0.24, 9.5 * fScale, unitWearLbl, C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(wx + ww * 0.54, wy + wh * 0.11, 14.5 * fScale, string.format("+%.2f%%", mWearLoss), C_TXT.white, RenderText.ALIGN_LEFT, true)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 4: PROFILES (ПРОФІЛІ) — Exact Approved Mockup Image 9
-- ──────────────────────────────────────────────────────────────────────────────
local function drawProfilesTab(gui, memory, packageLevel, isStrictTier, fScale)
    if isStrictTier and packageLevel < 2 then
        drawLockScreen(gui, tr("rhm_oem_lock_t2_title", "Sensors Package Required (Tier 2)"),
            tr("rhm_oem_lock_t2_desc", "Upgrade this combine in the workshop to save and load crop calibration profiles."), fScale)
        return
    end

    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    local allProfiles = (pm and pm.getNamedProfiles and pm:getNamedProfiles()) or {}
    local filterMode = gui.oemProfileFilter or 1
    local curCrop = memory and memory.currentCrop

    local profiles = {}
    for _, pr in ipairs(allProfiles) do
        if filterMode == 1 or (curCrop and pr.cropName == curCrop) then
            table.insert(profiles, pr)
        end
    end

    drawOemButton(gui, 16, 68, 118, 34, tr("rhm_oem_filter_all", "All Profiles"), function()
        gui.oemProfileFilter = 1
        gui.profileScrollOffset = 0
    end, (filterMode == 1) and C_FILL.lime or C_FILL.btnBg, (filterMode == 1) and C_FILL.lime or C_FILL.btnBrd, (filterMode == 1) and C_TXT.darkTxt or C_TXT.text, 10.5, fScale)

    drawOemButton(gui, 142, 68, 152, 34, tr("rhm_oem_filter_crop", "Current Crop"), function()
        gui.oemProfileFilter = 2
        gui.profileScrollOffset = 0
    end, (filterMode == 2) and C_FILL.lime or C_FILL.btnBg, (filterMode == 2) and C_FILL.lime or C_FILL.btnBrd, (filterMode == 2) and C_TXT.darkTxt or C_TXT.text, 10.5, fScale)

    drawOemButton(gui, 592, 68, 194, 34, "+ " .. tr("rhm_ui_btn_save_profile", "SAVE PROFILE"), function()
        gui:openSaveProfileDialog(memory)
    end, C_FILL.lime, C_FILL.lime, C_TXT.darkTxt, 10.5, fScale)

    local lx, ly, lw, lh = oemRect(gui, 16, 112, 770, 444)
    drawCard(gui, lx, ly, lw, lh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    if #profiles == 0 then
        drawIconCentered(gui, "tab_trip", lx + lw * 0.5, ly + lh * 0.57, 44, C_FILL.iconDim, fScale)
        drawTextAt(lx + lw * 0.5, ly + lh * 0.44, 12.5 * fScale, tr("rhm_oem_no_profiles", "No saved profiles yet."), C_TXT.dim, RenderText.ALIGN_CENTER, false)
        return
    end

    local cols = 2
    local visibleRows = 4
    local maxVisible = cols * visibleRows
    local totalRows = math.ceil(#profiles / cols)
    local maxOffset = math.max(0, totalRows - visibleRows)
    local scrollOff = math.max(0, math.min(maxOffset, gui.profileScrollOffset or 0))
    gui.profileScrollOffset = scrollOff

    local cardW = 358
    local cardH = 92
    local gapX = 14
    local gapY = 12
    local startIdx = scrollOff * cols + 1
    local endIdx = math.min(#profiles, startIdx + maxVisible - 1)

    for i = startIdx, endIdx do
        local pr = profiles[i]
        local localSlot = i - startIdx
        local cIdx = localSlot % cols
        local rIdx = math.floor(localSlot / cols)
        local px = 28 + cIdx * (cardW + gapX)
        local py = 126 + rIdx * (cardH + gapY)
        local rx, ry, rw, rh = oemRect(gui, px, py, cardW, cardH)
        local isSel = (gui.selectedProfileIndex == i)
        drawCard(gui, rx, ry, rw, rh, isSel and C_FILL.limeDarkBg or C_FILL.cardInner, isSel and C_FILL.lime or C_FILL.cardBrd, 6, 1)

        local pName = tostring(pr.name or pr.cropName or "Preset")
        if #pName > 24 then pName = string.sub(pName, 1, 23) .. "." end
        local cropDisp = tostring(pr.cropName or "")
        if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName and pr.cropName then
            cropDisp = RHM_CombineSettingsDatabase:getCropDisplayName(pr.cropName)
        end
        drawTextAt(rx + rw * 0.04, ry + rh * 0.70, 11.5 * fScale, pName, C_TXT.white, RenderText.ALIGN_LEFT, true)

        local bx0, by0, bw0, bh0 = oemRect(gui, px + 246, py + 12, 100, 20)
        drawCard(gui, bx0, by0, bw0, bh0, isSel and C_FILL.limeDarkBg or C_FILL.btnBg, isSel and C_FILL.limeDarkBrd or C_FILL.cardBrd, 4, 1)
        drawTextAt(bx0 + bw0 * 0.5, by0 + (bh0 - 9.0 * fScale * 0.72) * 0.5, 9.0 * fScale, cropDisp, isSel and C_TXT.limeBright or C_TXT.text, RenderText.ALIGN_CENTER, true)

        local s = pr.settings or {}
        local sumStr = string.format("%s · %s · %d%%",
            formatParamPhys("grain", "rotor", s.rotor or 50),
            formatParamPhys("grain", "fan", s.fan or 50),
            s.targetEngineLoad or 90)
        drawTextAt(rx + rw * 0.04, ry + rh * 0.44, 9.2 * fScale, sumStr, C_TXT.dim, RenderText.ALIGN_LEFT, false)

        drawOemButton(gui, px + 12, py + 54, 102, 28, tr("rhm_oem_load", "Load"), function()
            gui.selectedProfileIndex = i
            if memory and memory.applySettingsProfile then
                memory:applySettingsProfile(pr.settings, pr.cropName)
            end
            if RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
                RHM_NotificationManager.INSTANCE:showNotification("Realistic Harvesting",
                    string.format(tr("rhm_msg_profile_loaded", "Loaded: %s"), tostring(pr.name or pr.cropName)), 3000)
            end
            gui.oemTab = 2
        end, C_FILL.limeDarkBg, C_FILL.lime, C_TXT.limeBright, 10.0, fScale)

        drawOemButton(gui, px + 122, py + 54, 110, 28, tr("rhm_oem_update", "Update"), function()
            if pm and memory and memory.saveCurrentProfileNamed then
                memory:saveCurrentProfileNamed(tostring(pr.name or pr.cropName), tostring(pr.cropName or memory.currentCrop))
            end
        end, C_FILL.btnBg, C_FILL.btnBrd, C_TXT.text, 10.0, fScale)

        drawOemButton(gui, px + 240, py + 54, 106, 28, tr("rhm_ui_profile_delete", "Delete"), function()
            if pm then
                pm:deleteNamedProfile(pr.id or i)
                if gui.selectedProfileIndex and gui.selectedProfileIndex > 1 then
                    gui.selectedProfileIndex = gui.selectedProfileIndex - 1
                end
            end
        end, C_FILL.redBg, C_FILL.redBrd, C_TXT.white, 10.0, fScale)
    end

    if maxOffset > 0 then
        local trX, trY, trW, trH = oemRect(gui, 770, 126, 8, 416)
        drawCard(gui, trX, trY, trW, trH, C_FILL.trackBg, nil, 4)
        local ratio = math.max(0.15, visibleRows / totalRows)
        local thH = trH * ratio
        local posRatio = scrollOff / maxOffset
        local thY = trY + (trH - thH) * (1.0 - posRatio)
        drawCard(gui, trX, thY, trW, thH, C_FILL.lime, nil, 4)
        gui.profileScrollbar = { x = trX, y = trY, w = trW, h = trH, thumbY = thY, thumbH = thH, maxOffset = maxOffset }
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- BOTTOM 4-TAB DOCK (x = 16..786, y = 566, h = 56) — Exact Mockup Images 6-9
-- ──────────────────────────────────────────────────────────────────────────────
local DOCK_TABS = {
    { id = 1, icon = "tab_overview",    key = "rhm_oem_tab_run",      def = "HARVEST" },
    { id = 2, icon = "tab_calibration", key = "rhm_oem_tab_settings", def = "SETTINGS" },
    { id = 3, icon = "tab_moisture",    key = "rhm_oem_tab_systems",  def = "SYSTEMS" },
    { id = 4, icon = "tab_trip",        key = "rhm_oem_tab_profiles", def = "PROFILES" },
}

local function drawDock(gui, fScale)
    local dx, dy, dw, dh = oemRect(gui, 16, 566, 770, 56)
    drawCard(gui, dx, dy, dw, dh, C_FILL.dockBg, C_FILL.cardBrd, 6, 1)

    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local active = gui.oemTab or 1
    local btnW = 184
    local gap = 8
    local fs = 11.0 * fScale
    local iconSzPx = 20
    local iconW = (iconSzPx * fScale) * (sh / sw)
    local iconGap = 8 / sw

    for i, tab in ipairs(DOCK_TABS) do
        local bx = 21 + (i - 1) * (btnW + gap)
        local rx, ry, rw, rh = oemRect(gui, bx, 573, btnW, 42)
        local isAct = (active == tab.id)
        local hov = gui:checkHover(rx, ry, rw, rh)
        local fill = isAct and C_FILL.lime or (hov and C_FILL.btnHover or C_FILL.btnBg)
        local brd = isAct and C_FILL.lime or C_FILL.btnBrd
        local txtFg = isAct and C_TXT.darkTxt or C_TXT.text
        local iconFg = isAct and C_FILL.iconDark or C_FILL.iconLight

        drawCard(gui, rx, ry, rw, rh, fill, brd, 5, 1)

        local label = string.upper(tr(tab.key, tab.def))
        setTextBold(true)
        local textW = getTextWidth(fs, label)
        local totalW = iconW + iconGap + textW
        local startX = rx + (rw - totalW) * 0.5

        drawIconCentered(gui, tab.icon, startX + iconW * 0.5, ry + rh * 0.5, iconSzPx, iconFg, fScale)
        drawTextAt(startX + iconW + iconGap, ry + (rh - fs * 0.72) * 0.5, fs, label, txtFg, RenderText.ALIGN_LEFT, true)

        registerBtn(gui, rx, ry, rw, rh, function()
            gui.oemTab = tab.id
        end)
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- PUBLIC ENTRY POINT
-- ──────────────────────────────────────────────────────────────────────────────
function RHM_CombineOEMTerminal.draw(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, theme)
    local fScale = gui.ui.h / ART_H
    local isStrictTier = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.tierProgressionMode == 2)

    -- 1. Outer Hardware Frame (tablet_frame.dds) + solid dark screen inset
    local chX, chY, chW, chH = oemRect(gui, 0, 0, ART_W, ART_H)
    if gui.frameOverlay then
        gui.frameOverlay:setPosition(chX, chY)
        gui.frameOverlay:setDimension(chW, chH)
        gui.frameOverlay:setUVs({0, 0, 0, 1, 1, 0, 1, 1})
        gui.frameOverlay:setColor(1, 1, 1, 1)
        gui.frameOverlay:render()
    else
        drawCard(gui, chX, chY, chW, chH, C_FILL.chassis, C_FILL.chassisBrd, 10, 1)
        local scX, scY, scW, scH = oemRect(gui, 6, 6, ART_W - 12, ART_H - 12)
        drawCard(gui, scX, scY, scW, scH, C_FILL.screen, C_FILL.cardBrd, 8, 1)
    end

    -- 2. Header Bar
    drawHeader(gui, packageLevel, fScale)

    -- 3. Active Page Body (suppressed while Save Profile modal is open)
    if not gui.isSaveModalOpen then
        local tab = gui.oemTab or 1
        if tab == 1 then
            drawRunTab(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, isStrictTier, fScale)
        elseif tab == 2 then
            drawSettingsTab(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, isStrictTier, fScale)
        elseif tab == 3 then
            drawSystemsTab(gui, spec, memory, machineType, packageLevel, isStrictTier, fScale)
        else
            drawProfilesTab(gui, memory, packageLevel, isStrictTier, fScale)
        end
    end

    -- 4. Fixed Bottom 4-Tab Dock
    drawDock(gui, fScale)
end

rhm_log("RHM [UI]: [OK] RHM_CombineOEMTerminal (802x640 exact 4-tab mockup) loaded")
