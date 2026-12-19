-- EN: Upgraded 4-tab Combine Terminal (802x603) built directly on the Classic Figma foundation
--     and native rendering methods of RHM_CombineCalibrationGUI.
--     Preserves 100% of Classic sprites, sliders, gauges, profile table, and Save Profile modal,
--     while adding dedicated Harvest Cockpit, 3-Layer Systems telemetry, Tier 4 Auto-Trim &
--     Active Anti-Slug controls, and Residue/Mode switching in the exact same visual language.
-- UA: Оновлений 4-вкладочний термінал комбайна (802x603), побудований безпосередньо на базі
--     класичного Figma-планшета та нативних методів RHM_CombineCalibrationGUI.
--     Зберігає 100% класичних спрайтів, повзунків, шкал, таблиці профілів і вікна збереження,
--     додаючи вкладки «ЖНИВА» і «СИСТЕМИ», перемикачі Auto-Trim / Anti-Slug і керування подрібнювачем.

RHM_CombineOEMTerminal = {}
RHM_CombineOEMTerminal.ART_W = 802
RHM_CombineOEMTerminal.ART_H = 603

-- Linear RGB colors matching Classic UI_CONFIG.colors (GIANTS Engine 10 overlays use linear RGB)
local C_FILL = {
    chassisBg     = { 0.0160, 0.0160, 0.0160, 1.00 }, -- #222222
    screenBg      = { 0.0097, 0.0097, 0.0097, 1.00 }, -- #191919
    cardBg        = { 0.0001, 0.0001, 0.0001, 0.34 }, -- Classic recessed dark glass
    cardHover     = { 0.0120, 0.0160, 0.0090, 0.60 },
    cardBrd       = { 0.0220, 0.0220, 0.0220, 1.00 }, -- Subtle #2C2C2C hairline
    trackBg       = { 0.0001, 0.0001, 0.0001, 0.48 },
    dialTrack     = { 0.1400, 0.1400, 0.1400, 0.35 },
    dialDisc      = { 0.0040, 0.0040, 0.0040, 0.88 },
    divider       = { 1.0000, 1.0000, 1.0000, 0.12 },
    lime          = { 0.2380, 0.4640, 0.0000, 1.00 }, -- Linear #86B500
    limeBright    = { 0.3620, 0.7150, 0.0000, 1.00 },
    limeDarkBg    = { 0.0080, 0.0160, 0.0040, 0.88 },
    amber         = { 0.7990, 0.3610, 0.0090, 1.00 }, -- Linear #E6A219
    orange        = { 0.9560, 0.2750, 0.0210, 1.00 }, -- Linear #FA8F29
    red           = { 0.6940, 0.0390, 0.0390, 1.00 }, -- Linear #D93838
    cyan          = { 0.0720, 0.5520, 0.9400, 1.00 }, -- Linear #4CC4F8
    ice           = { 0.1470, 0.7380, 1.0000, 1.00 }, -- Linear #6BDFFF
    graySeg       = { 0.1530, 0.2010, 0.2420, 1.00 },
    dotOff        = { 0.0650, 0.0650, 0.0650, 1.00 },
    iconLight     = { 0.6940, 0.6940, 0.6940, 1.00 }, -- Linear #D9D9D9
    iconDim       = { 0.2160, 0.2380, 0.2620, 1.00 },
    white         = { 1.0000, 1.0000, 1.0000, 1.00 },
    btnActionBg   = { 0.0001, 0.0001, 0.0001, 0.30 },
    btnActionBrd  = { 0.1330, 0.1330, 0.1330, 1.00 },
}

-- Calibrated text colors (renderText handles gamma natively in FS25)
local C_TXT = {
    white         = { 1.000, 1.000, 1.000, 1.00 },
    text          = { 0.851, 0.851, 0.851, 1.00 },
    dim           = { 0.650, 0.680, 0.720, 1.00 },
    darkTxt       = { 0.050, 0.070, 0.050, 1.00 },
    lime          = { 0.525, 0.710, 0.000, 1.00 },
    limeBright    = { 0.635, 0.859, 0.000, 1.00 },
    amber         = { 0.900, 0.640, 0.100, 1.00 },
    orange        = { 0.980, 0.561, 0.161, 1.00 },
    red           = { 0.850, 0.220, 0.220, 1.00 },
    cyan          = { 0.350, 0.780, 0.980, 1.00 },
    ice           = { 0.500, 0.880, 1.000, 1.00 },
}

local function tr(key, fallback)
    if g_i18n and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback
end

local function drawTextAt(x, y, size, str, color, align, bold)
    setTextAlignment(align or RenderText.ALIGN_LEFT)
    setTextBold(bold == true)
    local col = color or C_TXT.white
    setTextColor(col[1], col[2], col[3], col[4] or 1.0)
    renderText(x, y, size, tostring(str or ""))
end

-- Rounded 9-slice panel with optional inset rounded border (zero sharp wireframe corners)
local function drawCard(gui, rx, ry, rw, rh, fillCol, brdCol, radiusPx)
    local rad = radiusPx or 5
    if brdCol then
        local sw = g_screenWidth or 1920
        local sh = g_screenHeight or 1080
        local bx = 1 / sw
        local by = 1 / sh
        gui:drawPanelBackground(rx, ry, rw, rh, brdCol, rad)
        if fillCol and rw > bx * 2 and rh > by * 2 then
            gui:drawPanelBackground(rx + bx, ry + by, rw - bx * 2, rh - by * 2, fillCol, math.max(1, rad - 1))
        end
    elseif fillCol then
        gui:drawPanelBackground(rx, ry, rw, rh, fillCol, rad)
    end
end

local function drawIconCentered(gui, name, cx, cy, szPx, color, fScale)
    if not (gui.iconUVs and gui.iconUVs[name] and gui.iconOverlay) then return end
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local h = szPx * fScale
    local w = h * (sh / sw)
    gui:drawAtlasIcon(name, cx - w * 0.5, cy - h * 0.5, h, color or C_FILL.iconLight)
end

local function drawDivider(gui, fX, fY, fW)
    local lX, lY, lW, lH = gui:figmaToScreen(fX, fY, fW, 2)
    if gui.uiUVs and gui.uiUVs["category_line"] then
        gui:drawUITexture("category_line", lX, lY, lW, lH, C_FILL.white)
    else
        gui:drawRect(lX, lY, lW, lH, C_FILL.divider)
    end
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
        return false, 0, 14.5, 0, "grain", "optimal", tr("rhm_probe_disabled_badge", "OFF"), C_TXT.dim, C_FILL.iconDim, "profile_badge_unsel"
    end
    if isStrictTier and (packageLevel or 1) < 3 then
        return false, 0, 14.5, 0, "grain", "optimal", "-- [T3]", C_TXT.dim, C_FILL.iconDim, "profile_badge_unsel"
    end
    local d = spec and spec.data
    local val = (d and d.moisture) or 0
    local limit = (d and d.moistureLimit and d.moistureLimit > 0) and d.moistureLimit or 14.5
    local minDry = (d and d.moistureMinDry) or 0
    local mode = (d and d.moistureMode) or ((machineType == "root") and "soil" or "grain")
    local soilState = (d and d.soilState) or "optimal"
    local unit = (mode == "soil") and ((soilState == "frozen") and "ICE" or "SOIL") or "H2O"
    if val <= 0.1 then
        return true, 0, limit, minDry, mode, soilState, "-- " .. unit, C_TXT.dim, C_FILL.iconDim, "profile_badge_unsel"
    end
    local tCol, fCol, pillTex = C_TXT.cyan, C_FILL.cyan, "pill_status_optimal"
    local lbl = tr("rhm_oem_status_opt", "OPTIMAL")
    if mode == "soil" and soilState == "frozen" then
        tCol, fCol, pillTex = C_TXT.ice, C_FILL.ice, "pill_status_warning"
        lbl = tr("rhm_oem_status_frozen", "FROZEN")
    elseif mode == "soil" and val > limit + 6.0 then
        tCol, fCol, pillTex = C_TXT.red, C_FILL.red, "pill_status_alert"
        lbl = tr("rhm_oem_status_mud", "MUD")
    elseif val > limit + 4.0 then
        tCol, fCol, pillTex = C_TXT.red, C_FILL.red, "pill_status_alert"
        lbl = tr("rhm_oem_status_wet", "WET")
    elseif val > limit then
        tCol, fCol, pillTex = C_TXT.amber, C_FILL.amber, "pill_status_warning"
        lbl = (mode == "soil") and tr("rhm_oem_status_sticky", "STICKY") or tr("rhm_oem_status_damp", "DAMP")
    elseif minDry > 0 and val < minDry then
        tCol, fCol, pillTex = C_TXT.orange, C_FILL.orange, "pill_status_warning"
        lbl = (mode == "soil") and tr("rhm_oem_status_clods", "DRY CLODS") or tr("rhm_oem_status_dry", "OVER-DRY")
    end
    return true, val, limit, minDry, mode, soilState, lbl, tCol, fCol, pillTex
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
        return string.format("%s | %s%.0f°C", clockStr, sign, tempC), tempC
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

-- ──────────────────────────────────────────────────────────────────────────────
-- SHARED CHROME: 4-TAB BAR (Classic sprites) + LIVE CLOG RISK STRIP
-- ──────────────────────────────────────────────────────────────────────────────
local NAV_TABS = {
    { id = 1, key = "rhm_oem_tab_settings", def = "SETTINGS" },
    { id = 2, key = "rhm_oem_tab_run",      def = "HARVEST" },
    { id = 3, key = "rhm_oem_tab_systems",  def = "SYSTEMS" },
    { id = 4, key = "rhm_oem_tab_profiles", def = "PROFILES" },
}

local function drawFourTabBar(gui, fScale)
    local active = gui.oemTab or 1
    local tabW = 118
    local tabH = 28
    local gap = 6
    local startX = 20

    for i, tab in ipairs(NAV_TABS) do
        local fX = startX + (i - 1) * (tabW + gap)
        local tX, tY, tW, tH = gui:figmaToScreen(fX, 54, tabW, tabH)
        local isAct = (active == tab.id)
        local hov = gui:checkHover(tX, tY, tW, tH)

        local texKey
        local txtCol
        if isAct then
            texKey = (hov and gui.uiUVs and gui.uiUVs["tab_active_hover"]) and "tab_active_hover" or "tab_active"
            txtCol = C_TXT.darkTxt
        else
            texKey = (hov and gui.uiUVs and gui.uiUVs["tab_inactive_hover"]) and "tab_inactive_hover" or "tab_inactive"
            txtCol = hov and C_TXT.white or C_TXT.text
        end

        if gui.uiUVs and gui.uiUVs[texKey] then
            gui:drawUITexture(texKey, tX, tY, tW, tH, C_FILL.white)
        else
            drawCard(gui, tX, tY, tW, tH, isAct and C_FILL.lime or C_FILL.cardBg, isAct and C_FILL.lime or C_FILL.cardBrd, 5)
        end

        local label = string.upper(tr(tab.key, tab.def))
        local fs = 10.5 * fScale
        drawTextAt(tX + tW * 0.5, tY + (tH - fs * 0.72) * 0.5, fs, label, txtCol, RenderText.ALIGN_CENTER, true)

        table.insert(gui.buttons, {
            x = tX, y = tY, w = tW, h = tH,
            callback = function()
                gui.oemTab = tab.id
                if tab.id == 4 then
                    gui.activeTab = 2
                else
                    gui.activeTab = 1
                end
            end
        })
    end

    if gui.drawClogRiskStrip then
        gui:drawClogRiskStrip(516)
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- SHARED TOP TELEMETRY ROW (y = 84, h = 52)
-- Uses Classic gui:drawTelemetryCards directly on Tier 3+ or Free Telemetry mode;
-- on strict Tier 1-2 draws 3 matching card_telemetry slots with zero empty gap.
-- ──────────────────────────────────────────────────────────────────────────────
local function drawTopTelemetryRow(gui, spec, memory, harvestContext, machineType, theme, packageLevel, isStrictTier, fScale)
    if theme.hasLiveCards or (not isStrictTier) then
        gui:drawTelemetryCards(spec, memory, harvestContext, machineType, theme)
        return
    end

    local loadVal = (spec and spec.data and spec.data.load)
        or (spec and spec.loadCalculator and spec.loadCalculator.getEngineLoad and spec.loadCalculator:getEngineLoad())
        or 0
    local loadFill = (loadVal > 95) and C_FILL.red or ((loadVal > 80) and C_FILL.amber or C_FILL.lime)
    local loadTxt = (loadVal > 95) and C_TXT.red or ((loadVal > 80) and C_TXT.amber or C_TXT.limeBright)

    local slots = {
        { fX = 19,  title = tr("rhm_ui_card_engine_load", "ENGINE LOAD"), val = string.format("%.0f%%", loadVal), ratio = math.max(0, math.min(1, loadVal / 100)), col = loadFill, txtCol = loadTxt, icon = "load" },
        { fX = 275, title = tr("rhm_ui_card_speed_efficiency", "SPEED EFFICIENCY"), val = "-- [T3]", ratio = 0, col = C_FILL.iconDim, txtCol = C_TXT.dim, icon = "speed" },
        { fX = 531, title = tr("rhm_ui_card_predicted_loss", "PREDICTED LOSS"), val = "-- [T2]", ratio = 0, col = C_FILL.iconDim, txtCol = C_TXT.dim, icon = "loss" },
    }
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local aspect = sw / sh

    for _, c in ipairs(slots) do
        local cX, cY, cW, cH = gui:figmaToScreen(c.fX, 84, 251, 52)
        if gui.uiUVs and gui.uiUVs["card_telemetry"] then
            gui:drawUITexture("card_telemetry", cX, cY, cW, cH, C_FILL.white)
        else
            drawCard(gui, cX, cY, cW, cH, C_FILL.cardBg, C_FILL.cardBrd, 5)
        end
        local ringH = cH * 0.76
        local ringW = ringH / aspect
        local dialCX = cX + ringW * 0.5 + (8.0 / 802.0) * gui.ui.w
        local dialCY = cY + cH * 0.50
        if gui.drawProgressRing then
            gui:drawProgressRing(dialCX, dialCY, ringW, ringH, c.ratio, c.col, C_FILL.dialTrack, C_FILL.dialDisc)
        end
        drawIconCentered(gui, c.icon, dialCX, dialCY, 16, c.col, fScale)
        local textX = dialCX + ringW * 0.5 + (8.0 / 802.0) * gui.ui.w
        drawTextAt(textX, cY + cH * 0.58, 10.5 * fScale, c.title, C_TXT.dim, RenderText.ALIGN_LEFT, true)
        drawTextAt(textX, cY + cH * 0.18, 15.0 * fScale, c.val, c.txtCol, RenderText.ALIGN_LEFT, true)
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- SHARED 3-CARD AUTOMATION & RESIDUE STRIP (Auto-Trim, Anti-Slug, Chopper/Mode)
-- ──────────────────────────────────────────────────────────────────────────────
local function drawAutomationStrip(gui, fY, fH, spec, memory, machineType, packageLevel, isStrictTier, fScale)
    local isT4 = (packageLevel >= 4)
    local cardW = 248
    local gap = 9
    local v = gui.activeVehicle
    local lc = spec and spec.loadCalculator

    -- Card 1: Tier 4 Auto-Trim
    do
        local trimOn = isT4 and memory and memory.playerAutoTrim == true
        local cx, cy, cw, ch = gui:figmaToScreen(20, fY, cardW, fH)
        local hov = isT4 and gui:checkHover(cx, cy, cw, ch)
        drawCard(gui, cx, cy, cw, ch, hov and C_FILL.cardHover or C_FILL.cardBg, trimOn and C_FILL.lime or C_FILL.cardBrd, 5)
        drawTextAt(cx + cw * 0.05, cy + (ch - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, tr("rhm_ui_auto_trim_label", "Auto-Trim"), isT4 and C_TXT.white or C_TXT.dim, RenderText.ALIGN_LEFT, true)

        local px, py, pw, ph = gui:figmaToScreen(20 + cardW - 87, fY + (fH - 21) * 0.5, 79, 21)
        local pTex = trimOn and "pill_status_optimal" or "profile_badge_unsel"
        local pLbl = isT4 and (trimOn and "ON" or "OFF") or "T4"
        local pTxt = trimOn and C_TXT.limeBright or C_TXT.dim
        if gui.uiUVs and gui.uiUVs[pTex] then
            gui:drawUITexture(pTex, px, py, pw, ph, C_FILL.white)
        end
        drawTextAt(px + pw * 0.5, py + (ph - 9.5 * fScale * 0.72) * 0.5, 9.5 * fScale, pLbl, pTxt, RenderText.ALIGN_CENTER, true)

        if isT4 and memory and memory.requestSetPlayerAutoTrim then
            table.insert(gui.buttons, {
                x = cx, y = cy, w = cw, h = ch,
                callback = function()
                    memory:requestSetPlayerAutoTrim(not (memory.playerAutoTrim == true))
                end
            })
        end
    end

    -- Card 2: Tier 4 Active Anti-Slug
    do
        local slugOn = isT4 and (memory == nil or memory.antiSlugEnabled ~= false)
        local cx, cy, cw, ch = gui:figmaToScreen(20 + cardW + gap, fY, cardW, fH)
        local hov = isT4 and gui:checkHover(cx, cy, cw, ch)
        drawCard(gui, cx, cy, cw, ch, hov and C_FILL.cardHover or C_FILL.cardBg, slugOn and C_FILL.lime or C_FILL.cardBrd, 5)
        drawTextAt(cx + cw * 0.05, cy + (ch - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, tr("rhm_ui_anti_slug_label", "Anti-Slug"), isT4 and C_TXT.white or C_TXT.dim, RenderText.ALIGN_LEFT, true)

        local px, py, pw, ph = gui:figmaToScreen(20 + cardW + gap + cardW - 87, fY + (fH - 21) * 0.5, 79, 21)
        local pTex = slugOn and "pill_status_optimal" or "profile_badge_unsel"
        local pLbl = isT4 and (slugOn and "ON" or "OFF") or "T4"
        local pTxt = slugOn and C_TXT.limeBright or C_TXT.dim
        if gui.uiUVs and gui.uiUVs[pTex] then
            gui:drawUITexture(pTex, px, py, pw, ph, C_FILL.white)
        end
        drawTextAt(px + pw * 0.5, py + (ph - 9.5 * fScale * 0.72) * 0.5, 9.5 * fScale, pLbl, pTxt, RenderText.ALIGN_CENTER, true)

        if isT4 and memory and memory.requestSetAntiSlug then
            table.insert(gui.buttons, {
                x = cx, y = cy, w = cw, h = ch,
                callback = function()
                    memory:requestSetAntiSlug(not (memory.antiSlugEnabled ~= false))
                end
            })
        end
    end

    -- Card 3: Residue / Straw Chopper (grain) or Process + Moisture Status (other machine types)
    do
        local c3X = 20 + (cardW + gap) * 2
        local cx, cy, cw, ch = gui:figmaToScreen(c3X, fY, cardW, fH)
        local icName = (machineType == "grain") and "mech_chopper" or "tab_special"

        if machineType == "grain" then
            local hasWindrow = getCropHasWindrow(memory, spec)
            local sc = v and v.spec_combine
            local isSwath = sc and (sc.isSwathActive == true)
            local chopHp = (lc and lc.lastPowerChopper) or 0
            local canToggle = hasWindrow and v and v.setIsSwathActive
            local hov = canToggle and gui:checkHover(cx, cy, cw, ch)
            drawCard(gui, cx, cy, cw, ch, hov and C_FILL.cardHover or C_FILL.cardBg, (canToggle and not isSwath) and C_FILL.lime or C_FILL.cardBrd, 5)
            drawIconCentered(gui, icName, cx + (18 / cardW) * cw, cy + ch * 0.5, 18, C_FILL.iconLight, fScale)
            local lbl = isSwath and tr("rhm_oem_windrow", "WINDROW") or string.format("%s +%.0fHP", tr("rhm_oem_chopper", "CHOPPER"), chopHp)
            drawTextAt(cx + (34 / cardW) * cw, cy + (ch - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, tr("rhm_oem_straw", "Residue"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
            drawTextAt(cx + cw * 0.96, cy + (ch - 9.5 * fScale * 0.72) * 0.5, 9.5 * fScale, lbl, isSwath and C_TXT.text or C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)

            if canToggle then
                table.insert(gui.buttons, {
                    x = cx, y = cy, w = cw, h = ch,
                    callback = function()
                        if gui.activeVehicle and gui.activeVehicle.setIsSwathActive then
                            gui.activeVehicle:setIsSwathActive(not (gui.activeVehicle.spec_combine and gui.activeVehicle.spec_combine.isSwathActive), false)
                        end
                    end
                })
            end
        else
            local _, mVal, _, _, _, _, mLbl, mTxtCol, _, pTex = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
            drawCard(gui, cx, cy, cw, ch, C_FILL.cardBg, C_FILL.cardBrd, 5)
            drawIconCentered(gui, icName, cx + (18 / cardW) * cw, cy + ch * 0.5, 18, C_FILL.iconLight, fScale)
            drawTextAt(cx + (34 / cardW) * cw, cy + (ch - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, getProcessLabel(machineType), C_TXT.white, RenderText.ALIGN_LEFT, true)
            local px, py, pw, ph = gui:figmaToScreen(c3X + cardW - 87, fY + (fH - 21) * 0.5, 79, 21)
            if gui.uiUVs and gui.uiUVs[pTex] then
                gui:drawUITexture(pTex, px, py, pw, ph, C_FILL.white)
            end
            local bTxt = (mVal > 0.1) and string.format("%.1f%%", mVal) or mLbl
            drawTextAt(px + pw * 0.5, py + (ph - 9.2 * fScale * 0.72) * 0.5, 9.2 * fScale, bTxt, mTxtCol, RenderText.ALIGN_CENTER, true)
        end
    end
end

local function drawLockScreen(gui, title, desc, fScale)
    local bx, by, bw, bh = gui:figmaToScreen(20, 92, 762, 406)
    drawCard(gui, bx, by, bw, bh, C_FILL.cardBg, C_FILL.cardBrd, 6)
    drawIconCentered(gui, "tab_upgrades", bx + bw * 0.5, by + bh * 0.62, 54, C_FILL.lime, fScale)
    drawTextAt(bx + bw * 0.5, by + bh * 0.44, 16.0 * fScale, title, C_TXT.white, RenderText.ALIGN_CENTER, true)
    drawTextAt(bx + bw * 0.5, by + bh * 0.36, 11.5 * fScale, desc, C_TXT.dim, RenderText.ALIGN_CENTER, false)
    drawDivider(gui, 24, 507, 753)
    local bX, bY, bW, bH = gui:figmaToScreen(19, 517, 184, 34)
    local backTxt = (g_i18n and g_i18n:hasText("button_back")) and string.upper(g_i18n:getText("button_back")) or "BACK"
    gui:drawButton(bX, bY, bW, bH, backTxt, function()
        gui.oemTab = 1
        gui.activeTab = 1
    end, C_FILL.btnActionBg, C_FILL.btnActionBrd, true, 12.0 * fScale, C_TXT.text, 5, "btn_footer_action")
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 2: HARVEST (ЖНИВА) — Live Field Cockpit in Classic Figma Visual Style
-- ──────────────────────────────────────────────────────────────────────────────
local function drawHarvestTab(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, theme, isStrictTier, fScale)
    local hasT3 = (not isStrictTier) or (packageLevel >= 3)
    local d = (spec and spec.data) or {}
    local v = gui.activeVehicle
    local lc = spec and spec.loadCalculator
    local trip = spec and spec.trip

    -- Section 1: Field & Live Output (4 equal cards)
    gui:drawCategoryHeader(142, "FIELD & OUTPUT", "rhm_oem_field")

    local fieldId = (trip and trip.fieldId) or 0
    local fieldLabel = (fieldId > 0) and string.format("%s #%d", tr("rhm_oem_field", "Field"), fieldId) or tr("rhm_oem_no_field", "Field --")
    local areaHa = (trip and trip.harvestedAreaHa) or 0
    local tankStr
    if machineType == "forage" then
        tankStr = tr("rhm_oem_trailer_direct", "Direct trailer")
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

    local recSpd = (d.recommendedSpeed and d.recommendedSpeed > 0 and d.recommendedSpeed) or (lc and lc.speedLimit) or 0
    local vanSpd = (lc and (lc.vanillaWorkingSpeed or lc.genuineSpeedLimit)) or 10.0
    if vanSpd <= 0 then vanSpd = 10.0 end
    local spdStr = (recSpd > 0 and recSpd < 100) and string.format("%.1f / %.0f", recSpd, vanSpd) or string.format("%.0f / %.0f", vanSpd, vanSpd)

    local yieldStr = hasT3 and string.format("%.1f t/ha", d.yield or 0) or "-- [T3]"
    local flowStr = hasT3 and string.format("%.0f t/h", d.tonPerHour or 0) or "-- [T3]"
    if RHM_UnitConverter and hasT3 then
        local unitSys = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.unitSystem) or 1
        local yv, ys = RHM_UnitConverter.convertYield(d.yield or 0, unitSys, spec and spec.lastFruitType)
        local pv, ps = RHM_UnitConverter.convertProductivity(d.tonPerHour or 0, unitSys, spec and spec.lastFruitType, d.litersPerHour)
        yieldStr = string.format("%.1f %s", yv or 0, ys or "t/ha")
        flowStr = string.format("%.0f %s", pv or 0, ps or "t/h")
    end

    local kpis = {
        { lbl = fieldLabel, val = string.format("%.2f ha", areaHa), sub = tankStr, col = C_TXT.limeBright, icon = "field" },
        { lbl = tr("rhm_oem_speed_limit", "Limit / Vanilla"), val = spdStr, sub = "km/h", col = C_TXT.white, icon = "speed" },
        { lbl = tr("rhm_hud_hdr_yield", "YIELD"), val = yieldStr, sub = tr("rhm_oem_live", "Live"), col = hasT3 and C_TXT.limeBright or C_TXT.dim, icon = "yield" },
        { lbl = tr("rhm_hud_hdr_throughput", "FLOW"), val = flowStr, sub = tr("rhm_oem_live", "Live"), col = hasT3 and C_TXT.white or C_TXT.dim, icon = "throughput" },
    }
    for i, item in ipairs(kpis) do
        local cx, cy, cw, ch = gui:figmaToScreen(20 + (i - 1) * (184 + 9), 166, 184, 62)
        drawCard(gui, cx, cy, cw, ch, C_FILL.cardBg, C_FILL.cardBrd, 5)
        drawIconCentered(gui, item.icon, cx + (18 / 184) * cw, cy + ch * 0.72, 16, C_FILL.iconLight, fScale)
        drawTextAt(cx + (34 / 184) * cw, cy + ch * 0.66, 9.5 * fScale, item.lbl, C_TXT.dim, RenderText.ALIGN_LEFT, true)
        drawTextAt(cx + cw * 0.06, cy + ch * 0.25, 16.0 * fScale, item.val, item.col, RenderText.ALIGN_LEFT, true)
        drawTextAt(cx + cw * 0.94, cy + ch * 0.25, 9.5 * fScale, item.sub, C_TXT.dim, RenderText.ALIGN_RIGHT, false)
    end

    -- Section 2: Automation & Controls (reuses Classic draggable Target Engine Load slider!)
    gui:drawCategoryHeader(240, "AUTOMATION & CONTROLS", "rhm_oem_quick_settings")
    local loadLabel = tr("rhm_target_load", "Target Engine Load")
    gui:drawParameterRowFigma(266, "targetEngineLoad", loadLabel, memory, machineType, packageLevel, cachedCropSettings, theme, true)
    drawAutomationStrip(gui, 302, 42, spec, memory, machineType, packageLevel, isStrictTier, fScale)

    -- Section 3: Feeder & Clogging + Mechanical Snapshot
    gui:drawCategoryHeader(358, "FEEDER & CLOGGING", "rhm_oem_clogging")
    local clogLvl = (d.clogLevel) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogLevel) or 0
    local clogState = (d.clogState) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogState) or 0
    local clogCause = (d.clogCause) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogCause) or 0
    local clogCol = (clogLvl >= 65) and C_FILL.red or ((clogLvl >= 35) and C_FILL.amber or C_FILL.lime)
    local clogTxt = (clogLvl >= 65) and C_TXT.red or ((clogLvl >= 35) and C_TXT.amber or C_TXT.limeBright)

    local rx, ry, rw, rh = gui:figmaToScreen(20, 384, 762, 44)
    if gui.uiUVs and gui.uiUVs["profile_row_unsel"] then
        gui:drawUITexture("profile_row_unsel", rx, ry, rw, rh, C_FILL.white)
    else
        drawCard(gui, rx, ry, rw, rh, C_FILL.cardBg, C_FILL.cardBrd, 5)
    end
    local causeStr = (RHM_CloggingSystem and RHM_CloggingSystem.getCauseText and clogLvl >= 15) and RHM_CloggingSystem.getCauseText(clogCause) or ""
    local cTitle = string.format("%s: %.0f%%%s", tr("rhm_oem_clogging", "CLOGGING"), clogLvl, (causeStr ~= "") and (" · " .. causeStr) or "")
    drawTextAt(rx + (14 / 762) * rw, ry + rh * 0.56, 10.5 * fScale, cTitle, clogTxt, RenderText.ALIGN_LEFT, true)

    local bx, by, bw, bh = gui:figmaToScreen(34, 412, 522, 8)
    drawCard(gui, bx, by, bw, bh, C_FILL.trackBg, nil, 4)
    if clogLvl > 0.5 then
        drawCard(gui, bx, by, math.max(bh, bw * math.min(1, clogLvl / 100)), bh, clogCol, nil, 4)
    end

    local isReversing = d.isClogReversing == true
    local revLbl = isReversing and tr("rhm_oem_reversing", "REVERSING...") or tr("rhm_oem_reverse_btn", "Reverse Clear (RShift+B)")
    local rvX, rvY, rvW, rvH = gui:figmaToScreen(574, 391, 198, 30)
    local revTex = (clogLvl >= 35) and "btn_footer_reset" or "btn_footer_action"
    gui:drawButton(rvX, rvY, rvW, rvH, revLbl, function()
        if not gui.activeVehicle or not RHM_ClogActionEvent then return end
        if clogLvl > 0.5 and clogState < 3 then
            local ev = RHM_ClogActionEvent.new(gui.activeVehicle, RHM_ClogActionEvent.ACTION_REVERSE_COMPLETE, false)
            if g_server then ev:run(nil) else g_client:getServerConnection():sendEvent(ev) end
        end
    end, C_FILL.btnActionBg, C_FILL.btnActionBrd, true, 10.0 * fScale, (clogLvl >= 35) and C_TXT.white or C_TXT.text, 5, revTex)

    -- Compact Mechanical Snapshot Strip (clicking any tile jumps to SETTINGS tab)
    local nParams = #activeParams
    if nParams > 0 then
        local gap = 9
        local tileW = math.floor((762 - (nParams - 1) * gap) / nParams)
        for i, p in ipairs(activeParams) do
            local tFX = 20 + (i - 1) * (tileW + gap)
            local tx, ty, tw, th = gui:figmaToScreen(tFX, 438, tileW, 58)
            local hov = gui:checkHover(tx, ty, tw, th)
            local val = (memory and memory.currentSettings and memory.currentSettings[p]) or 50
            local hasDot, isOk = false, true
            if cachedCropSettings and cachedCropSettings[p] ~= nil and memory and memory.getDisplayOptimalForTier then
                local pSet = cachedCropSettings[p]
                local exOpt = (type(pSet) == "table") and (tonumber(pSet.optimal) or 50) or (tonumber(pSet) or 50)
                local exTol = (type(pSet) == "table") and (tonumber(pSet.tolerance) or 5) or 5
                local dOpt, dTol = memory:getDisplayOptimalForTier(memory.currentCrop, p, packageLevel, exOpt, exTol)
                if dOpt ~= nil then
                    hasDot = true
                    isOk = math.abs(val - dOpt) <= (dTol or 5)
                end
            end
            local dCol = hasDot and (isOk and C_FILL.lime or C_FILL.amber) or C_FILL.dotOff
            drawCard(gui, tx, ty, tw, th, hov and C_FILL.cardHover or C_FILL.cardBg, C_FILL.cardBrd, 5)
            drawIconCentered(gui, getMechIconName(machineType, p), tx + (20 / tileW) * tw, ty + th * 0.62, 18, C_FILL.iconLight, fScale)
            local dx, dy, dw, dh = gui:figmaToScreen(tFX + tileW - 18, 446, 8, 8)
            drawCard(gui, dx, dy, dw, dh, dCol, nil, 4)
            local pKey = RHM_CombineSettingsDatabase:getParamLabel(machineType, p)
            local pShort = tr(pKey, p)
            if #pShort > 16 then pShort = string.sub(pShort, 1, 15) .. "." end
            drawTextAt(tx + tw * 0.08, ty + th * 0.16, 11.5 * fScale, formatParamPhys(machineType, p, val), C_TXT.white, RenderText.ALIGN_LEFT, true)
            drawTextAt(tx + (34 / tileW) * tw, ty + th * 0.56, 8.8 * fScale, pShort, C_TXT.dim, RenderText.ALIGN_LEFT, false)
            table.insert(gui.buttons, {
                x = tx, y = ty, w = tw, h = th,
                callback = function()
                    gui.oemTab = 1
                    gui.activeTab = 1
                end
            })
        end
    end

    -- Classic-Aligned Footer (19/184, 209/184, 399/184, 594/188)
    drawDivider(gui, 24, 507, 753)
    local b1x, b1y, b1w, b1h = gui:figmaToScreen(19, 517, 184, 34)
    gui:drawButton(b1x, b1y, b1w, b1h, string.upper(tr("rhm_oem_tab_settings", "SETTINGS")), function()
        gui.oemTab = 1; gui.activeTab = 1
    end, C_FILL.btnActionBg, C_FILL.btnActionBrd, true, 12.0 * fScale, C_TXT.text, 5, "btn_footer_action")

    local b2x, b2y, b2w, b2h = gui:figmaToScreen(209, 517, 184, 34)
    gui:drawButton(b2x, b2y, b2w, b2h, string.upper(tr("rhm_oem_tab_systems", "SYSTEMS")), function()
        gui.oemTab = 3; gui.activeTab = 1
    end, C_FILL.btnActionBg, C_FILL.btnActionBrd, true, 12.0 * fScale, C_TXT.text, 5, "btn_footer_action")

    local b3x, b3y, b3w, b3h = gui:figmaToScreen(399, 517, 184, 34)
    gui:drawButton(b3x, b3y, b3w, b3h, "RSHIFT+J", function()
        if g_realisticHarvestManager and g_realisticHarvestManager.showHarvestHistoryGUI then
            gui:close()
            g_realisticHarvestManager:showHarvestHistoryGUI(gui.activeVehicle)
        end
    end, C_FILL.btnActionBg, C_FILL.btnActionBrd, true, 12.0 * fScale, C_TXT.text, 5, "btn_footer_action")

    local b4x, b4y, b4w, b4h = gui:figmaToScreen(594, 517, 188, 34)
    if packageLevel >= 4 then
        gui:drawButton(b4x, b4y, b4w, b4h, string.upper(tr("rhm_ui_btn_ai_auto", "AUTO-TUNE")), function()
            if memory and memory.requestAutoSettings then memory:requestAutoSettings() end
        end, C_FILL.lime, C_FILL.lime, true, 12.0 * fScale, C_TXT.darkTxt, 5, "btn_footer_ai")
    else
        gui:drawButton(b4x, b4y, b4w, b4h, string.upper(tr("rhm_ui_btn_auto_locked", "AI LOCKED")), function()
            if RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
                RHM_NotificationManager.INSTANCE:showNotification("Realistic Harvesting", tr("rhm_msg_req_tier4", "Requires Auto-Optimize Pro (Tier 4)"), 4000)
            end
        end, C_FILL.btnActionBg, C_FILL.btnActionBrd, true, 11.0 * fScale, C_TXT.dim, 5, "btn_footer_action")
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 3: SYSTEMS (СИСТЕМИ) — 3-Layer Moisture, 18h Forecast, Power & Mechanics
-- ──────────────────────────────────────────────────────────────────────────────
local function drawSystemsTab(gui, spec, memory, machineType, packageLevel, isStrictTier, fScale)
    if isStrictTier and packageLevel < 3 then
        drawLockScreen(gui, tr("rhm_oem_lock_t3_title", "Telemetry Package Required (Tier 3)"),
            tr("rhm_oem_lock_t3_desc", "Upgrade this combine in the workshop to unlock 3-layer moisture, 18h forecast & power balance."), fScale)
        return
    end

    local d = (spec and spec.data) or {}
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local _, mVal, mLimit, mMinDry, mMode, _, mLbl, mTxtCol, mFillCol, pTex = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
    local clockTempStr, tempC = getClockAndTempStr()

    -- Section 1: 3-Layer Moisture, Dryness/Frost & 18h Forecast
    gui:drawCategoryHeader(88, "MOISTURE & WEATHER (3 LAYERS)", "rhm_oem_moisture_3layer")
    local clkX, clkY, _, clkH = gui:figmaToScreen(695, 83, 100, 18)
    drawTextAt(clkX, clkY + (clkH - 9.5 * fScale * 0.72) * 0.5, 9.5 * fScale, clockTempStr, C_TXT.dim, RenderText.ALIGN_RIGHT, true)
    local spX, spY, spW, spH = gui:figmaToScreen(703, 82, 79, 21)
    if gui.uiUVs and gui.uiUVs[pTex] then
        gui:drawUITexture(pTex, spX, spY, spW, spH, C_FILL.white)
    end
    drawTextAt(spX + spW * 0.5, spY + (spH - 9.2 * fScale * 0.72) * 0.5, 9.2 * fScale, mLbl, mTxtCol, RenderText.ALIGN_CENTER, true)

    local mx, my, mw, mh = gui:figmaToScreen(20, 114, 762, 132)
    drawCard(gui, mx, my, mw, mh, C_FILL.cardBg, C_FILL.cardBrd, 5)

    local minS = (mMode == "soil") and 10 or math.max(2, mMinDry - 4)
    local maxS = (mMode == "soil") and 38 or math.min(85, mLimit + 8)
    local span = math.max(1, maxS - minS)
    drawTextAt(mx + mw * 0.02, my + mh * 0.80, 9.8 * fScale, string.format("%s (%.0f..%.0f%%)", tr("rhm_oem_window", "Window"), minS, maxS), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(mx + mw * 0.98, my + mh * 0.80, 10.5 * fScale, string.format("%.1f%% (%.1f - %.1f%%)", mVal, mMinDry, mLimit), C_TXT.white, RenderText.ALIGN_RIGHT, true)

    local bx, by, bw, bh = gui:figmaToScreen(34, 144, 734, 10)
    drawCard(gui, bx, by, bw, bh, C_FILL.trackBg, C_FILL.cardBrd, 4)
    if mVal > 0.1 then
        local fillR = math.max(0, math.min(1, (mVal - minS) / span))
        drawCard(gui, bx, by, math.max(bh, bw * fillR), bh, mFillCol, nil, 4)
    end
    local tickW = 2 / (g_screenWidth or 1920)
    if mMinDry > 0 then
        local tMin = math.max(0, math.min(1, (mMinDry - minS) / span))
        gui:drawRect(bx + tMin * bw - tickW * 0.5, by - 0.0025, tickW, bh + 0.005, C_FILL.orange)
    end
    local tMax = math.max(0, math.min(1, (mLimit - minS) / span))
    gui:drawRect(bx + tMax * bw - tickW * 0.5, by - 0.0025, tickW, bh + 0.005, C_FILL.white)

    local dewPct = math.floor(((d.strawWetnessRatio) or (mSys and mSys.strawWetness) or 0) * 100 + 0.5)
    local soilPct = (d.soilMoisturePct) or (mSys and (12.0 + (mSys.soilWetness or 0.25) * 26.0)) or 18.0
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
        local cx = mx + mw * (0.04 + (i - 1) * 0.195)
        drawTextAt(cx, my + mh * 0.49, 9.2 * fScale, item.lbl, C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(cx, my + mh * 0.30, 15.0 * fScale, item.val, item.col, RenderText.ALIGN_LEFT, true)
    end

    local fdx, fdy, fdw, fdh = gui:figmaToScreen(34, 214, 734, 1)
    gui:drawRect(fdx, fdy, fdw, fdh, C_FILL.divider)
    local fc = getCachedForecast(gui, gui.activeVehicle, memory and memory.currentCrop, machineType, d.isPickup, mVal, mLimit)
    drawTextAt(mx + mw * 0.02, my + mh * 0.085, 9.8 * fScale, tr("rhm_oem_forecast_18h", "18h Window Forecast"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(mx + mw * 0.98, my + mh * 0.085, 10.2 * fScale, formatForecastText(fc), C_TXT.cyan, RenderText.ALIGN_RIGHT, true)

    -- Section 2: Power Balance
    local lc = spec and spec.loadCalculator
    local pBase = (lc and lc.lastPowerBase) or 0
    local pHdr = (lc and lc.lastPowerHeader) or 0
    local pProc = (lc and lc.lastPowerProcess) or 0
    local pChop = (lc and lc.lastPowerChopper) or 0
    local pSoil = (lc and lc.lastPowerSoil) or 0
    local pTot = pBase + pHdr + pProc + pChop + pSoil
    local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp) or (lc and lc.lastEffectiveHp) or 1

    gui:drawCategoryHeader(260, "POWER BALANCE", "rhm_oem_power_balance", string.format("%.0f / %.0f HP", pTot, effHp), 0)
    local px, py, pw, ph = gui:figmaToScreen(20, 286, 762, 66)
    drawCard(gui, px, py, pw, ph, C_FILL.cardBg, C_FILL.cardBrd, 5)

    local sbx, sby, sbw, sbh = gui:figmaToScreen(34, 298, 734, 18)
    drawCard(gui, sbx, sby, sbw, sbh, C_FILL.trackBg, C_FILL.cardBrd, 4)
    local denom = math.max(pTot, effHp, 1)
    local curX = sbx
    local function drawSeg(hp, col)
        if hp <= 0.2 then return end
        local w = (hp / denom) * sbw
        gui:drawRect(curX, sby, w, sbh, col)
        curX = curX + w
    end
    drawSeg(pBase, C_FILL.graySeg)
    drawSeg(pHdr, C_FILL.cyan)
    drawSeg(pProc, C_FILL.lime)
    drawSeg(pChop, C_FILL.amber)
    drawSeg(pSoil, C_FILL.orange)

    local legend = {
        { lbl = tr("rhm_oem_p_base", "Base"),     hp = pBase, col = C_FILL.graySeg },
        { lbl = tr("rhm_oem_p_hdr", "Header"),    hp = pHdr,  col = C_FILL.cyan },
        { lbl = getProcessLabel(machineType),     hp = pProc, col = C_FILL.lime },
        { lbl = tr("rhm_oem_chopper", "Chopper"), hp = pChop, col = C_FILL.amber },
        { lbl = tr("rhm_oem_soil", "Soil"),       hp = pSoil, col = C_FILL.orange },
    }
    for i, seg in ipairs(legend) do
        local lx = px + pw * (0.02 + (i - 1) * 0.195)
        local ly = py + ph * 0.20
        gui:drawRect(lx, ly + 0.001, 0.006, 0.010, seg.col)
        drawTextAt(lx + 0.010, ly, 9.5 * fScale, string.format("%s: %.0f HP", seg.lbl, seg.hp), C_TXT.text, RenderText.ALIGN_LEFT, false)
    end

    -- Section 3: Slope, Weeds & Wear (4 cards)
    local autoLbl = (lc and lc.hasSlopeCompensation) and "AUTO-LEVEL" or nil
    gui:drawCategoryHeader(366, "SLOPE, WEEDS & WEAR", "rhm_oem_field_mech", autoLbl, 0)

    local rollDeg = (lc and lc.smoothedBodyRollDeg) or 0
    local pitchDeg = (lc and lc.smoothedBodyPitchDeg) or 0
    local weedPct = ((d.weedRatio) or 0) * 100
    local cWearLoss = (lc and lc.cutterWearLoss) or 0
    local mWearLoss = (lc and lc.combineWearLoss) or 0
    local unitWearLbl = (machineType == "grain") and tr("rhm_oem_wear_thresher", "Thresher Wear") or tr("rhm_oem_wear_unit", "Unit Wear")

    local cards = {
        { lbl = tr("rhm_oem_roll_pitch", "Roll / Pitch"), val = string.format("%.1f° / %.1f°", rollDeg, pitchDeg), col = C_TXT.white, icon = "speed" },
        { lbl = tr("rhm_hud_hdr_weed", "WEEDS"), val = string.format("%.1f%%", weedPct), col = (weedPct > 6) and C_TXT.amber or C_TXT.white, icon = "weed" },
        { lbl = tr("rhm_oem_wear_cutter", "Cutter Wear Loss"), val = string.format("+%.2f%%", cWearLoss), col = C_TXT.white, icon = "mech_chaffer" },
        { lbl = unitWearLbl, val = string.format("+%.2f%%", mWearLoss), col = C_TXT.white, icon = "tab_special" },
    }
    for i, item in ipairs(cards) do
        local cx, cy, cw, ch = gui:figmaToScreen(20 + (i - 1) * (184 + 9), 392, 184, 98)
        drawCard(gui, cx, cy, cw, ch, C_FILL.cardBg, C_FILL.cardBrd, 5)
        drawIconCentered(gui, item.icon, cx + (20 / 184) * cw, cy + ch * 0.74, 20, C_FILL.iconLight, fScale)
        drawTextAt(cx + cw * 0.08, cy + ch * 0.44, 9.5 * fScale, item.lbl, C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(cx + cw * 0.08, cy + ch * 0.16, 16.5 * fScale, item.val, item.col, RenderText.ALIGN_LEFT, true)
    end

    -- Classic-Aligned Footer
    drawDivider(gui, 24, 507, 753)
    local b1x, b1y, b1w, b1h = gui:figmaToScreen(19, 517, 184, 34)
    gui:drawButton(b1x, b1y, b1w, b1h, string.upper(tr("rhm_oem_tab_settings", "SETTINGS")), function()
        gui.oemTab = 1; gui.activeTab = 1
    end, C_FILL.btnActionBg, C_FILL.btnActionBrd, true, 12.0 * fScale, C_TXT.text, 5, "btn_footer_action")

    local b2x, b2y, b2w, b2h = gui:figmaToScreen(209, 517, 184, 34)
    gui:drawButton(b2x, b2y, b2w, b2h, string.upper(tr("rhm_oem_tab_run", "HARVEST")), function()
        gui.oemTab = 2; gui.activeTab = 1
    end, C_FILL.btnActionBg, C_FILL.btnActionBrd, true, 12.0 * fScale, C_TXT.text, 5, "btn_footer_action")

    local b3x, b3y, b3w, b3h = gui:figmaToScreen(399, 517, 184, 34)
    gui:drawButton(b3x, b3y, b3w, b3h, string.upper(tr("rhm_oem_tab_profiles", "PROFILES")), function()
        gui.oemTab = 4; gui.activeTab = 2
    end, C_FILL.btnActionBg, C_FILL.btnActionBrd, true, 12.0 * fScale, C_TXT.text, 5, "btn_footer_action")

    local b4x, b4y, b4w, b4h = gui:figmaToScreen(594, 517, 188, 34)
    gui:drawButton(b4x, b4y, b4w, b4h, "RSHIFT+J", function()
        if g_realisticHarvestManager and g_realisticHarvestManager.showHarvestHistoryGUI then
            gui:close()
            g_realisticHarvestManager:showHarvestHistoryGUI(gui.activeVehicle)
        end
    end, C_FILL.btnActionBg, C_FILL.btnActionBrd, true, 12.0 * fScale, C_TXT.text, 5, "btn_footer_action")
end

-- ──────────────────────────────────────────────────────────────────────────────
-- PUBLIC ENTRY POINT
-- ──────────────────────────────────────────────────────────────────────────────
function RHM_CombineOEMTerminal.draw(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, theme)
    local fScale = gui.ui.h / ART_H
    local isStrictTier = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.tierProgressionMode == 2)

    -- 1. Exact 1:1 Classic Rugged Hardware Frame (tablet_frame.dds, 802x603)
    local chX, chY, chW, chH = gui:figmaToScreen(0, 0, ART_W, ART_H, true)
    if gui.frameOverlay then
        gui.frameOverlay:setPosition(chX, chY)
        gui.frameOverlay:setDimension(chW, chH)
        gui.frameOverlay:setUVs({0, 0, 0, 1, 1, 0, 1, 1})
        gui.frameOverlay:setColor(1, 1, 1, 1)
        gui.frameOverlay:render()
    else
        drawCard(gui, chX, chY, chW, chH, C_FILL.chassisBg, nil, 10)
        local scX, scY, scW, scH = gui:figmaToScreen(10, 10, ART_W - 20, ART_H - 20, true)
        drawCard(gui, scX, scY, scW, scH, C_FILL.screenBg, nil, 10)
    end

    -- 2. Exact Classic Header (brand strip, vehicle name, terminal subtitle, <Crop>, H2O, HP, Width, Tier, [X])
    gui:drawHeader(spec, memory, theme, packageLevel)

    -- 3. 4-Tab Bar (Classic tab_active / tab_inactive slices) + Shared Live Clog Risk Strip
    drawFourTabBar(gui, fScale)

    -- 4. Active Tab Body (suppressed while Save Profile modal is open so text never bleeds through)
    local tab = gui.oemTab or 1
    if tab == 1 then
        drawTopTelemetryRow(gui, spec, memory, harvestContext, machineType, theme, packageLevel, isStrictTier, fScale)
        if not gui.isSaveModalOpen then
            gui:drawAllTab(spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, theme)
            drawAutomationStrip(gui, 452, 42, spec, memory, machineType, packageLevel, isStrictTier, fScale)
            drawDivider(gui, 24, 507, 753)
            gui:drawActionFooter(memory, theme, packageLevel)
        end
    elseif tab == 2 then
        drawTopTelemetryRow(gui, spec, memory, harvestContext, machineType, theme, packageLevel, isStrictTier, fScale)
        if not gui.isSaveModalOpen then
            drawHarvestTab(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, theme, isStrictTier, fScale)
        end
    elseif tab == 3 then
        if not gui.isSaveModalOpen then
            drawSystemsTab(gui, spec, memory, machineType, packageLevel, isStrictTier, fScale)
        end
    else
        if isStrictTier and packageLevel < 2 then
            drawLockScreen(gui, tr("rhm_oem_lock_t2_title", "Sensors Package Required (Tier 2)"),
                tr("rhm_oem_lock_t2_desc", "Upgrade this combine in the workshop to save and load crop calibration profiles."), fScale)
        elseif not gui.isSaveModalOpen then
            gui:drawProfilesTab(memory, theme, packageLevel)
        end
    end
end

rhm_log("RHM [UI]: [OK] RHM_CombineOEMTerminal (802x603 upgraded 4-tab Classic base) loaded")
