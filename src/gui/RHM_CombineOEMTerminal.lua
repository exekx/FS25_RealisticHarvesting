-- EN: Unified fixed 802x640 OEM Combine Operator Terminal (4 non-repetitive tabs:
--     RUN, SETTINGS, SYSTEMS, PROFILES) supporting all 7 RHM machine categories,
--     Tier 1-4 progression, Tier 4 player Auto-Trim & Active Anti-Slug, and rhm_atlas.dds icons.
-- UA: Уніфікований фіксований OEM-термінал комбайна 802x640 (4 вкладки без дублювання:
--     ЖНИВА, НАЛАШТ., СИСТЕМИ, ПРОФІЛІ) з підтримкою всіх 7 категорій техніки,
--     прогресії Tier 1-4, перемикачів Auto-Trim / Anti-Slug і нативних іконок rhm_atlas.dds.

RHM_CombineOEMTerminal = {}
RHM_CombineOEMTerminal.ART_W = 802
RHM_CombineOEMTerminal.ART_H = 640

local ART_W = 802
local ART_H = 640

-- Shared OEM design tokens (exact FS25 / RHM dark slate + lime + silver value pill palette)
local C = {
    chassis      = {0.133, 0.133, 0.133, 0.96}, -- #222222
    chassisBrd   = {0.220, 0.220, 0.220, 0.95},
    screen       = {0.098, 0.098, 0.098, 0.98}, -- #191919
    headerBg     = {0.078, 0.078, 0.078, 1.00}, -- #141414
    dockBg       = {0.067, 0.067, 0.067, 1.00}, -- #111111
    cardBg       = {0.071, 0.071, 0.071, 0.98}, -- #121212
    cardBrd      = {0.161, 0.161, 0.161, 1.00}, -- #292929
    divider      = {0.153, 0.153, 0.153, 1.00}, -- #272727
    btnBg        = {0.118, 0.118, 0.118, 1.00}, -- #1E1E1E
    btnHover     = {0.175, 0.175, 0.175, 1.00},
    btnBrd       = {0.230, 0.230, 0.230, 1.00},
    lime         = {0.525, 0.710, 0.000, 1.00}, -- #86B500
    limeBright   = {0.635, 0.859, 0.000, 1.00}, -- #A2DB00
    limeDarkBg   = {0.110, 0.160, 0.030, 1.00},
    limeDarkBrd  = {0.350, 0.480, 0.000, 1.00},
    silverBg     = {0.851, 0.851, 0.851, 1.00}, -- #D9D9D9
    silverBrd    = {0.680, 0.680, 0.680, 1.00},
    silverTxt    = {0.067, 0.067, 0.067, 1.00}, -- #111111
    white        = {0.960, 0.960, 0.960, 1.00},
    text         = {0.850, 0.860, 0.870, 1.00},
    dim          = {0.580, 0.610, 0.640, 1.00},
    amber        = {0.902, 0.635, 0.098, 1.00}, -- #E6A219
    amberBg      = {0.160, 0.110, 0.030, 1.00},
    orange       = {0.980, 0.561, 0.161, 1.00}, -- #FA8F29
    red          = {0.851, 0.220, 0.220, 1.00}, -- #D93838
    redBg        = {0.180, 0.055, 0.055, 1.00},
    cyan         = {0.298, 0.769, 0.973, 1.00}, -- #4CC4F8
    ice          = {0.420, 0.875, 1.000, 1.00}, -- #6BDFFF
    trackBg      = {0.145, 0.145, 0.145, 1.00},
    graySeg      = {0.427, 0.486, 0.529, 1.00},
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

local function drawTextAt(x, y, size, str, color, align, bold)
    setTextAlignment(align or RenderText.ALIGN_LEFT)
    setTextBold(bold == true)
    local col = color or C.white
    setTextColor(col[1], col[2], col[3], col[4] or 1.0)
    renderText(x, y, size, tostring(str or ""))
end

local function drawIconCentered(gui, name, cx, cy, szPx, color, fScale)
    if not (gui.iconUVs and gui.iconUVs[name] and gui.iconOverlay) then return end
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local h = (szPx * fScale) / sh
    local w = h * (sh / sw)
    gui:drawAtlasIcon(name, cx - w * 0.5, cy - h * 0.5, h, color or C.white)
end

local function registerBtn(gui, x, y, w, h, cb)
    table.insert(gui.buttons, { x = x, y = y, w = w, h = h, callback = cb })
end

local function getMechIconName(machineType, param)
    if machineType == "grain" then
        if param == "feeder" or param == "concave" then return "mech_concave" end
        if param == "rotor" then return "tab_special" end
        if param == "fan" then return "mech_fan" end
        if param == "upperSieve" then return "mech_chaffer" end
        if param == "lowerSieve" then return "mech_sieve" end
    elseif machineType == "forage" then
        if param == "rotor" then return "tab_special" end
        if param == "feeder" then return "mech_feedrolls" end
        if param == "fan" then return "mech_fan" end
    elseif machineType == "root" or machineType == "cotton" or machineType == "grape" or machineType == "olive" then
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

local function getMoistureDisplay(spec, memory, machineType, isStrictTier, packageLevel)
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local enabled = not (settings and settings.enableMoisture == false)
    if not enabled then
        return false, 0, 14.5, 0, "grain", "optimal", tr("rhm_probe_disabled_badge", "OFF"), C.dim, "H2O"
    end
    if isStrictTier and (packageLevel or 1) < 3 then
        return false, 0, 14.5, 0, "grain", "optimal", "-- [T3]", C.dim, "H2O"
    end
    local d = spec and spec.data
    local val = (d and d.moisture) or 0
    local limit = (d and d.moistureLimit and d.moistureLimit > 0) and d.moistureLimit or 14.5
    local minDry = (d and d.moistureMinDry) or 0
    local mode = (d and d.moistureMode) or ((machineType == "root") and "soil" or "grain")
    local soilState = (d and d.soilState) or "optimal"
    local unit = (mode == "soil") and ((soilState == "frozen") and "ICE" or "SOIL") or "H2O"
    if val <= 0.1 then
        return true, 0, limit, minDry, mode, soilState, "-- " .. unit, C.dim, unit
    end
    local col = C.cyan
    local lbl = tr("rhm_oem_status_opt", "OPTIMAL")
    if mode == "soil" and soilState == "frozen" then
        col = C.ice
        lbl = tr("rhm_oem_status_frozen", "FROZEN")
    elseif mode == "soil" and val > limit + 6.0 then
        col = C.red
        lbl = tr("rhm_oem_status_mud", "MUD")
    elseif val > limit + 4.0 then
        col = C.red
        lbl = tr("rhm_oem_status_wet", "WET")
    elseif val > limit then
        col = C.amber
        lbl = (mode == "soil") and tr("rhm_oem_status_sticky", "STICKY") or tr("rhm_oem_status_damp", "DAMP")
    elseif minDry > 0 and val < minDry then
        col = C.orange
        lbl = (mode == "soil") and tr("rhm_oem_status_clods", "DRY CLODS") or tr("rhm_oem_status_dry", "OVER-DRY")
    end
    return true, val, limit, minDry, mode, soilState, lbl, col, unit
end

local function formatParamPhys(memory, machineType, param, val)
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
    local gradeCol = C.limeBright
    if total > 3.0 then
        grade = "D"; gradeCol = C.red
    elseif total > 1.5 then
        grade = "C"; gradeCol = C.orange
    elseif total > 0.6 then
        grade = "B"; gradeCol = C.amber
    end
    return isLossNA, effVal, calibLoss, moistureLoss, wearLoss, total, grade, gradeCol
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

local function drawOemButton(gui, x, y, w, h, label, cb, bgCol, brdCol, txtCol, fontSizePx, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local fill = hov and (bgCol == C.lime and C.limeBright or C.btnHover) or (bgCol or C.btnBg)
    gui:drawRoundedBox(rx, ry, rw, rh, fill, brdCol or C.btnBrd, 5)
    local fs = fontSizePx * fScale
    drawTextAt(rx + rw * 0.5, ry + (rh - fs * 0.72) * 0.5, fs, label, txtCol or C.white, RenderText.ALIGN_CENTER, true)
    registerBtn(gui, rx, ry, rw, rh, cb)
    return rx, ry, rw, rh
end

local function drawLockScreen(gui, title, desc, fScale)
    local bx, by, bw, bh = oemRect(gui, 14, 68, 774, 486)
    gui:drawRoundedBox(bx, by, bw, bh, C.cardBg, C.cardBrd, 6)
    drawIconCentered(gui, "tab_upgrades", bx + bw * 0.5, by + bh * 0.62, 54, C.lime, fScale)
    local tFs = 17 * fScale
    local dFs = 12 * fScale
    drawTextAt(bx + bw * 0.5, by + bh * 0.44, tFs, title, C.white, RenderText.ALIGN_CENTER, true)
    drawTextAt(bx + bw * 0.5, by + bh * 0.36, dFs, desc, C.dim, RenderText.ALIGN_CENTER, false)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- HEADER (y = 10, h = 48)
-- ──────────────────────────────────────────────────────────────────────────────
local function drawHeader(gui, spec, memory, packageLevel, fScale)
    local hx, hy, hw, hh = oemRect(gui, 10, 10, 782, 48)
    gui:drawRoundedBox(hx, hy, hw, hh, C.headerBg, C.cardBrd, 5)

    -- Left Lime Accent Bar
    local ax, ay, ah_w, ah_h = oemRect(gui, 20, 23, 4, 22)
    gui:drawRoundedBox(ax, ay, ah_w, ah_h, C.lime, nil, 2)

    -- Brand + Version Pill
    local fsTitle = 13.5 * fScale
    local tx, ty, _, th = oemRect(gui, 30, 10, 200, 48)
    drawTextAt(tx, ty + (th - fsTitle * 0.72) * 0.5, fsTitle, "REALISTIC HARVESTING", C.white, RenderText.ALIGN_LEFT, true)

    local verStr = "v" .. ((RHM_Api and RHM_Api.VERSION) or "1.6.5.5-beta-1")
    local vx, vy, vw, vh = oemRect(gui, 210, 23, 98, 22)
    gui:drawRoundedBox(vx, vy, vw, vh, C.limeDarkBg, C.limeDarkBrd, 4)
    local fsVer = 9.5 * fScale
    drawTextAt(vx + vw * 0.5, vy + (vh - fsVer * 0.72) * 0.5, fsVer, verStr, C.limeBright, RenderText.ALIGN_CENTER, true)

    -- Machine Name
    local vehName = (gui.activeVehicle and gui.activeVehicle.getFullName and gui.activeVehicle:getFullName()) or "COMBINE"
    if #vehName > 21 then vehName = string.sub(vehName, 1, 20) .. "." end
    local nx, ny, _, nh = oemRect(gui, 318, 10, 172, 48)
    drawTextAt(nx, ny + (nh - 11.0 * fScale * 0.72) * 0.5, 11.0 * fScale, string.upper(vehName), C.text, RenderText.ALIGN_LEFT, true)

    -- Clock & Ambient Temp
    local clockTempStr = getClockAndTempStr()
    local cx, cy, cw, ch = oemRect(gui, 494, 23, 92, 22)
    drawTextAt(cx + cw * 0.5, cy + (ch - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, clockTempStr, C.dim, RenderText.ALIGN_CENTER, true)

    -- Tier Pill
    local tCol = (packageLevel >= 4) and C.limeBright or ((packageLevel == 3) and C.cyan or ((packageLevel == 2) and C.amber or C.dim))
    local txp, typ, twp, thp = oemRect(gui, 594, 22, 64, 24)
    gui:drawRoundedBox(txp, typ, twp, thp, {0.06, 0.08, 0.04, 1.0}, tCol, 4)
    drawTextAt(txp + twp * 0.5, typ + (thp - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, string.format("TIER %d", packageLevel), tCol, RenderText.ALIGN_CENTER, true)

    -- Page Prev / Next / Close
    drawOemButton(gui, 668, 20, 32, 28, "<", function()
        gui.oemTab = ((gui.oemTab or 1) - 2) % 4 + 1
    end, C.btnBg, C.btnBrd, C.white, 13, fScale)
    drawOemButton(gui, 706, 20, 32, 28, ">", function()
        gui.oemTab = (gui.oemTab or 1) % 4 + 1
    end, C.btnBg, C.btnBrd, C.white, 13, fScale)
    drawOemButton(gui, 744, 20, 36, 28, "X", function()
        gui:close()
    end, C.redBg, C.red, C.white, 12, fScale)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 1: RUN (ЖНИВА)
-- ──────────────────────────────────────────────────────────────────────────────
local function drawRunTab(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, isStrictTier, fScale)
    local hasT3 = (not isStrictTier) or (packageLevel >= 3)
    local hasT2 = (not isStrictTier) or (packageLevel >= 2)
    local d = (spec and spec.data) or {}
    local v = gui.activeVehicle
    local lc = spec and spec.loadCalculator

    -- ── Left Top Card: Field, Header Width, HP, Crop Selector ──
    local lx1, ly1, lw1, lh1 = oemRect(gui, 14, 68, 381, 86)
    gui:drawRoundedBox(lx1, ly1, lw1, lh1, C.cardBg, C.cardBrd, 6)

    local trip = spec and spec.trip
    local fieldId = (trip and trip.fieldId) or 0
    local fieldLabel = (fieldId > 0) and string.format("%s #%d", tr("rhm_oem_field", "Field"), fieldId) or tr("rhm_oem_no_field", "Field --")
    local width = gui:getCutterWorkingWidth(v)
    local widthStr = (width > 0) and string.format("%.1fm", width) or "--"
    local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp) or (lc and lc.lastEffectiveHp) or 0
    local hpStr = (effHp > 0) and string.format("%.0f HP", effHp) or "--"

    drawTextAt(lx1 + lw1 * 0.04, ly1 + lh1 * 0.68, 11.5 * fScale, fieldLabel, C.limeBright, RenderText.ALIGN_LEFT, true)
    drawTextAt(lx1 + lw1 * 0.96, ly1 + lh1 * 0.68, 11.0 * fScale, widthStr .. "  |  " .. hpStr, C.dim, RenderText.ALIGN_RIGHT, true)

    drawTextAt(lx1 + lw1 * 0.04, ly1 + lh1 * 0.24, 11.0 * fScale, tr("rhm_oem_crop", "Crop"), C.dim, RenderText.ALIGN_LEFT, false)
    drawOemButton(gui, 178, 112, 30, 28, "<", function() gui:cycleCrop(-1) end, C.btnBg, C.btnBrd, C.white, 13, fScale)
    local cropName = (memory and memory.currentCrop) or "--"
    if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName and memory and memory.currentCrop then
        cropName = RHM_CombineSettingsDatabase:getCropDisplayName(memory.currentCrop)
    end
    local cbx, cby, cbw, cbh = oemRect(gui, 212, 112, 138, 28)
    gui:drawRoundedBox(cbx, cby, cbw, cbh, {0.05, 0.05, 0.05, 1.0}, C.cardBrd, 4)
    drawTextAt(cbx + cbw * 0.5, cby + (cbh - 11.5 * fScale * 0.72) * 0.5, 11.5 * fScale, cropName, C.white, RenderText.ALIGN_CENTER, true)
    drawOemButton(gui, 354, 112, 30, 28, ">", function() gui:cycleCrop(1) end, C.btnBg, C.btnBrd, C.white, 13, fScale)

    -- ── Left Bottom Card: Quick Settings Snapshot + Straw/Mode Strip ──
    local lx2, ly2, lw2, lh2 = oemRect(gui, 14, 166, 381, 388)
    gui:drawRoundedBox(lx2, ly2, lw2, lh2, C.cardBg, C.cardBrd, 6)

    drawTextAt(lx2 + lw2 * 0.04, ly2 + lh2 * 0.915, 10.5 * fScale, string.upper(tr("rhm_oem_quick_settings", "Current Settings")), C.dim, RenderText.ALIGN_LEFT, true)
    drawOemButton(gui, 300, 176, 84, 24, tr("rhm_oem_edit", "Edit >"), function() gui.oemTab = 2 end, C.limeDarkBg, C.limeDarkBrd, C.limeBright, 10.0, fScale)
    local divx, divy, divw, divh = oemRect(gui, 26, 206, 357, 1)
    gui:drawRect(divx, divy, divw, divh, C.divider)

    local nParams = #activeParams
    local rowStep = (nParams <= 3) and 82 or 54
    local rowStart = (nParams <= 3) and 222 or 218

    for idx, p in ipairs(activeParams) do
        local ryTop = rowStart + (idx - 1) * rowStep
        local val = (memory and memory.currentSettings and memory.currentSettings[p]) or 50
        local pKey = RHM_CombineSettingsDatabase:getParamLabel(machineType, p)
        local pLbl = tr(pKey, p)
        local physStr = formatParamPhys(memory, machineType, p, val)

        local hasDot = false
        local isOk = true
        local optDisp = nil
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

        local rx, ry, rw, rh = oemRect(gui, 26, ryTop, 357, (nParams <= 3) and 64 or 42)
        local icName = getMechIconName(machineType, p)
        drawIconCentered(gui, icName, rx + (18 / 357) * rw, ry + rh * 0.5, 22, C.text, fScale)
        if nParams <= 3 then
            drawTextAt(rx + (42 / 357) * rw, ry + rh * 0.56, 11.5 * fScale, pLbl, C.white, RenderText.ALIGN_LEFT, true)
            local subTxt = getParamShortSub(machineType, p)
            if optDisp ~= nil then
                subTxt = subTxt .. " · " .. tr("rhm_oem_target_short", "opt") .. " " .. formatParamPhys(memory, machineType, p, optDisp)
            end
            drawTextAt(rx + (42 / 357) * rw, ry + rh * 0.22, 9.5 * fScale, subTxt, C.dim, RenderText.ALIGN_LEFT, false)
        else
            drawTextAt(rx + (40 / 357) * rw, ry + (rh - 11.0 * fScale * 0.72) * 0.5, 11.0 * fScale, pLbl, C.white, RenderText.ALIGN_LEFT, true)
        end

        -- Silver value pill
        local pbx, pby, pbw, pbh = oemRect(gui, 268, ryTop + ((nParams <= 3) and 19 or 9), 94, 24)
        gui:drawRoundedBox(pbx, pby, pbw, pbh, C.silverBg, C.silverBrd, 4)
        drawTextAt(pbx + pbw * 0.5, pby + (pbh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, physStr, C.silverTxt, RenderText.ALIGN_CENTER, true)

        -- Status dot
        local dx, dy, dw, dh = oemRect(gui, 369, ryTop + ((nParams <= 3) and 26 or 16), 10, 10)
        gui:drawRoundedBox(dx, dy, dw, dh, hasDot and (isOk and C.lime or C.amber) or {0.32, 0.32, 0.32, 1.0}, nil, 5)
    end

    -- Bottom residue / machine mode strip
    local sdivx, sdivy, sdivw, sdivh = oemRect(gui, 26, 496, 357, 1)
    gui:drawRect(sdivx, sdivy, sdivw, sdivh, C.divider)
    local scx, scy, scw, sch = oemRect(gui, 26, 506, 357, 36)
    drawIconCentered(gui, (machineType == "grain") and "mech_chopper" or "tab_special", scx + (14 / 357) * scw, scy + sch * 0.5, 20, C.dim, fScale)

    if machineType == "grain" then
        drawTextAt(scx + (32 / 357) * scw, scy + (sch - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, tr("rhm_oem_straw", "Residue"), C.dim, RenderText.ALIGN_LEFT, true)
        local hasWindrow = getCropHasWindrow(memory, spec)
        local sc = v and v.spec_combine
        local isSwath = sc and (sc.isSwathActive == true)
        local chopHp = (lc and lc.lastPowerChopper) or 0
        if hasWindrow and v and v.setIsSwathActive then
            local btnLbl = isSwath and tr("rhm_oem_windrow", "WINDROW (0 HP)")
                or string.format("%s (+%.0f HP)", tr("rhm_oem_chopper", "CHOPPER"), chopHp)
            drawOemButton(gui, 198, 509, 185, 30, btnLbl, function()
                if gui.activeVehicle and gui.activeVehicle.setIsSwathActive then
                    gui.activeVehicle:setIsSwathActive(not (gui.activeVehicle.spec_combine and gui.activeVehicle.spec_combine.isSwathActive), false)
                end
            end, isSwath and C.btnBg or C.limeDarkBg, isSwath and C.btnBrd or C.lime, isSwath and C.white or C.limeBright, 10.0, fScale)
        else
            local badgeLbl = string.format("%s (+%.0f HP)", tr("rhm_oem_chopper", "CHOPPER"), chopHp)
            local bx, by, bw, bh = oemRect(gui, 198, 509, 185, 30)
            gui:drawRoundedBox(bx, by, bw, bh, C.btnBg, C.cardBrd, 4)
            drawTextAt(bx + bw * 0.5, by + (bh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, badgeLbl, C.text, RenderText.ALIGN_CENTER, true)
        end
    else
        drawTextAt(scx + (32 / 357) * scw, scy + (sch - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, getProcessLabel(machineType), C.dim, RenderText.ALIGN_LEFT, true)
        local _, mVal, _, _, _, _, mLbl, mCol = getMoistureDisplay(spec, memory, machineType, isStrictTier, packageLevel)
        local badgeTxt = (hasT3 and mVal > 0.1) and string.format("%s · %.1f%%", mLbl, mVal) or mLbl
        local bx, by, bw, bh = oemRect(gui, 198, 509, 185, 30)
        gui:drawRoundedBox(bx, by, bw, bh, C.btnBg, mCol, 4)
        drawTextAt(bx + bw * 0.5, by + (bh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, badgeTxt, mCol, RenderText.ALIGN_CENTER, true)
    end

    -- ── Right Top Card: Hero Telemetry ──
    local rx1, ry1, rw1, rh1 = oemRect(gui, 407, 68, 381, 166)
    gui:drawRoundedBox(rx1, ry1, rw1, rh1, C.cardBg, C.cardBrd, 6)

    local loadVal = (d.load) or (lc and lc.getEngineLoad and lc:getEngineLoad()) or 0
    local loadCol = (loadVal >= 98) and C.red or ((loadVal >= 90) and C.amber or C.lime)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.80, 10.0 * fScale, string.upper(tr("rhm_ui_card_engine_load", "ENGINE LOAD")), C.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.50, 32.0 * fScale, string.format("%.0f%%", loadVal), loadCol, RenderText.ALIGN_LEFT, true)

    local recSpd = (d.recommendedSpeed and d.recommendedSpeed > 0 and d.recommendedSpeed) or (lc and lc.speedLimit) or 0
    local vanSpd = (lc and (lc.vanillaWorkingSpeed or lc.genuineSpeedLimit)) or 10.0
    if vanSpd <= 0 then vanSpd = 10.0 end
    drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.77, 10.0 * fScale, tr("rhm_oem_speed_limit", "Limit / Vanilla"), C.dim, RenderText.ALIGN_RIGHT, false)
    local spdStr = (recSpd > 0 and recSpd < 100) and string.format("%.1f / %.0f", recSpd, vanSpd) or string.format("%.0f / %.0f", vanSpd, vanSpd)
    drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.54, 17.5 * fScale, spdStr, C.white, RenderText.ALIGN_RIGHT, true)

    -- Load bar
    local lbx, lby, lbw, lbh = oemRect(gui, 424, 162, 347, 11)
    gui:drawRoundedBox(lbx, lby, lbw, lbh, C.trackBg, nil, 5)
    local loadFillRatio = math.max(0, math.min(1, loadVal / 100))
    if loadFillRatio > 0.01 then
        gui:drawRoundedBox(lbx, lby, math.max(lbh, lbw * loadFillRatio), lbh, loadCol, nil, 5)
    end

    -- 3 sub-metrics
    local sdiv2x, sdiv2y, sdiv2w, sdiv2h = oemRect(gui, 424, 184, 347, 1)
    gui:drawRect(sdiv2x, sdiv2y, sdiv2w, sdiv2h, C.divider)

    local isLossNA, effVal, _, _, _, totalLoss, grade, gradeCol = computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local yieldStr = hasT3 and string.format("%.1f t/ha", d.yield or 0) or "-- [T3]"
    local flowStr = hasT3 and string.format("%.0f t/h", d.tonPerHour or 0) or "-- [T3]"
    if RHM_UnitConverter and hasT3 then
        local unitSys = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.unitSystem) or 1
        local yv, ys = RHM_UnitConverter.convertYield(d.yield or 0, unitSys, spec and spec.lastFruitType)
        local pv, ps = RHM_UnitConverter.convertProductivity(d.tonPerHour or 0, unitSys, spec and spec.lastFruitType, d.litersPerHour)
        yieldStr = string.format("%.1f %s", yv or 0, ys or "t/ha")
        flowStr = string.format("%.0f %s", pv or 0, ps or "t/h")
    end

    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.19, 9.5 * fScale, tr("rhm_hud_hdr_yield", "YIELD"), C.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.07, 12.0 * fScale, yieldStr, hasT3 and C.limeBright or C.dim, RenderText.ALIGN_LEFT, true)

    drawTextAt(rx1 + rw1 * 0.37, ry1 + rh1 * 0.19, 9.5 * fScale, tr("rhm_hud_hdr_throughput", "FLOW"), C.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(rx1 + rw1 * 0.37, ry1 + rh1 * 0.07, 12.0 * fScale, flowStr, hasT3 and C.white or C.dim, RenderText.ALIGN_LEFT, true)

    if isLossNA then
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.19, 9.5 * fScale, tr("rhm_oem_speed_eff", "SPEED EFF."), C.dim, RenderText.ALIGN_RIGHT, false)
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.07, 12.0 * fScale, string.format("%.1f%%", effVal), C.limeBright, RenderText.ALIGN_RIGHT, true)
    else
        local lossDisp = hasT2 and string.format("%.1f%% [%s]", totalLoss, grade) or "-- [T2]"
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.19, 9.5 * fScale, tr("rhm_hud_hdr_loss", "LOSS"), C.dim, RenderText.ALIGN_RIGHT, false)
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.07, 12.0 * fScale, lossDisp, hasT2 and gradeCol or C.dim, RenderText.ALIGN_RIGHT, true)
    end

    -- ── Right Bottom Card: Controls (Target Load, T4 Auto-Trim & Anti-Slug, Clog, Tank/Field) ──
    local rx2, ry2, rw2, rh2 = oemRect(gui, 407, 246, 381, 308)
    gui:drawRoundedBox(rx2, ry2, rw2, rh2, C.cardBg, C.cardBrd, 6)

    -- Target Engine Load (single owner!)
    local curTarget = (memory and memory.currentSettings and memory.currentSettings.targetEngineLoad) or 90
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.895, 10.5 * fScale, tr("rhm_target_load", "Target Engine Load"), C.text, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx2 + rw2 * 0.955, ry2 + rh2 * 0.895, 13.0 * fScale, string.format("%d%%", curTarget), C.limeBright, RenderText.ALIGN_RIGHT, true)

    drawOemButton(gui, 424, 286, 170, 32, "-", function()
        gui:stepParameter("targetEngineLoad", -1, true)
    end, C.btnBg, C.btnBrd, C.white, 17, fScale)
    drawOemButton(gui, 601, 286, 170, 32, "+", function()
        gui:stepParameter("targetEngineLoad", 1, true)
    end, C.btnBg, C.btnBrd, C.white, 17, fScale)

    -- Tier 4 Toggles: Auto-Trim & Active Anti-Slug
    local isT4 = (packageLevel >= 4)
    local trimOn = isT4 and memory and memory.playerAutoTrim == true
    local slugOn = isT4 and (memory == nil or memory.antiSlugEnabled ~= false)
    local trimLbl = tr("rhm_ui_auto_trim_label", "Auto-Trim") .. ": " .. (isT4 and (trimOn and "ON" or "OFF") or "T4")
    local slugLbl = tr("rhm_ui_anti_slug_label", "Anti-Slug") .. ": " .. (isT4 and (slugOn and "ON" or "OFF") or "T4")

    drawOemButton(gui, 424, 330, 170, 34, trimLbl, function()
        if isT4 and memory and memory.requestSetPlayerAutoTrim then
            memory:requestSetPlayerAutoTrim(not (memory.playerAutoTrim == true))
        end
    end, trimOn and C.limeDarkBg or C.btnBg, trimOn and C.lime or C.cardBrd, trimOn and C.limeBright or C.dim, 10.5, fScale)

    drawOemButton(gui, 601, 330, 170, 34, slugLbl, function()
        if isT4 and memory and memory.requestSetAntiSlug then
            memory:requestSetAntiSlug(not (memory.antiSlugEnabled ~= false))
        end
    end, slugOn and C.limeDarkBg or C.btnBg, slugOn and C.lime or C.cardBrd, slugOn and C.limeBright or C.dim, 10.5, fScale)

    -- Clogging Status & Reverse Action
    local cdivx, cdivy, cdivw, cdivh = oemRect(gui, 424, 380, 347, 1)
    gui:drawRect(cdivx, cdivy, cdivw, cdivh, C.divider)

    local clogLvl = (d.clogLevel) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogLevel) or 0
    local clogCol = (clogLvl >= 65) and C.red or ((clogLvl >= 35) and C.amber or C.lime)
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.495, 10.5 * fScale, string.upper(tr("rhm_oem_clogging", "CLOGGING")), C.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx2 + rw2 * 0.955, ry2 + rh2 * 0.495, 11.5 * fScale, string.format("%.0f%%", clogLvl), clogCol, RenderText.ALIGN_RIGHT, true)

    local cbx2, cby2, cbw2, cbh2 = oemRect(gui, 424, 412, 347, 10)
    gui:drawRoundedBox(cbx2, cby2, cbw2, cbh2, C.trackBg, nil, 5)
    if clogLvl > 0.5 then
        gui:drawRoundedBox(cbx2, cby2, math.max(cbh2, cbw2 * math.min(1, clogLvl / 100)), cbh2, clogCol, nil, 5)
    end

    local isReversing = d.isClogReversing == true
    local revLbl = isReversing and tr("rhm_oem_reversing", "REVERSING...") or tr("rhm_oem_reverse_btn", "Reverse Clear (RShift+B)")
    drawOemButton(gui, 424, 434, 347, 34, revLbl, function()
        if not gui.activeVehicle or not RHM_ClogActionEvent then return end
        local clogState = (d.clogState) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogState) or 0
        if clogLvl > 0.5 and clogState < 3 then
            local ev = RHM_ClogActionEvent.new(gui.activeVehicle, RHM_ClogActionEvent.ACTION_REVERSE_COMPLETE, false)
            if g_server then ev:run(nil) else g_client:getServerConnection():sendEvent(ev) end
        end
    end, (clogLvl >= 35) and C.amberBg or C.btnBg, (clogLvl >= 35) and C.amber or C.btnBrd, (clogLvl >= 35) and C.amber or C.text, 10.5, fScale)

    -- Bottom Tank/Field Strip + RShift+J jump
    local tdivx, tdivy, tdivw, tdivh = oemRect(gui, 424, 496, 347, 1)
    gui:drawRect(tdivx, tdivy, tdivw, tdivh, C.divider)

    local tankStr = ""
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
    local statusLine = string.format("%s  |  %.2f ha", tankStr, areaHa)
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.08, 10.5 * fScale, statusLine, C.text, RenderText.ALIGN_LEFT, true)

    drawOemButton(gui, 681, 507, 90, 32, "RShift+J", function()
        if g_realisticHarvestManager and g_realisticHarvestManager.showHarvestHistoryGUI then
            gui:close()
            g_realisticHarvestManager:showHarvestHistoryGUI(gui.activeVehicle)
        end
    end, C.limeDarkBg, C.limeDarkBrd, C.limeBright, 10.5, fScale)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 2: SETTINGS (НАЛАШТУВАННЯ)
-- ──────────────────────────────────────────────────────────────────────────────
local function drawStepCard(gui, x, y, w, h, p, machineType, packageLevel, memory, cachedCropSettings, isThree, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    if gui:checkHover(rx, ry, rw, rh) then
        gui.hoveredParameter = p
    end
    gui:drawRoundedBox(rx, ry, rw, rh, C.cardBg, C.cardBrd, 6)

    local val = (memory and memory.currentSettings and memory.currentSettings[p]) or 50
    local pKey = RHM_CombineSettingsDatabase:getParamLabel(machineType, p)
    local pLbl = tr(pKey, p)
    local physStr = formatParamPhys(memory, machineType, p, val)

    local hasOpt = false
    local dispOpt, dispTol = 50, 5
    local isOk = true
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
    local col = hasOpt and (isOk and C.lime or C.amber) or C.dim

    -- Title & status dot
    drawTextAt(rx + rw * 0.06, ry + rh - 20 * fScale, 11.0 * fScale, pLbl, C.white, RenderText.ALIGN_LEFT, true)
    if isThree then
        drawTextAt(rx + rw * 0.06, ry + rh - 36 * fScale, 9.5 * fScale, getParamShortSub(machineType, p), C.dim, RenderText.ALIGN_LEFT, false)
    end
    local dx, dy, dw, dh = oemRect(gui, x + w - 20, y + 12, 10, 10)
    gui:drawRoundedBox(dx, dy, dw, dh, col, nil, 5)

    -- Bold mechanical silhouette icon
    local iconSz = isThree and 48 or 38
    local icCenterY = isThree and (ry + rh * 0.54) or (ry + rh * 0.56)
    drawIconCentered(gui, getMechIconName(machineType, p), rx + rw * 0.5, icCenterY, iconSz, C.silverBg, fScale)
    if isThree and hasOpt then
        local optStr = tr("rhm_oem_target_short", "Target") .. ": " .. formatParamPhys(memory, machineType, p, dispOpt)
        drawTextAt(rx + rw * 0.5, ry + rh * 0.34, 10.0 * fScale, optStr, C.limeBright, RenderText.ALIGN_CENTER, true)
    end

    -- Stepper row: [-]  [silver value]  [+]
    local btnY = y + h - 66
    local btnW = 34
    drawOemButton(gui, x + 10, btnY, btnW, 30, "-", function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter(p, -1, isFast)
    end, C.btnBg, C.btnBrd, C.white, 15, fScale)

    local vx, vy, vw, vh = oemRect(gui, x + 48, btnY, w - 96, 30)
    gui:drawRoundedBox(vx, vy, vw, vh, C.silverBg, C.silverBrd, 4)
    drawTextAt(vx + vw * 0.5, vy + (vh - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, physStr, C.silverTxt, RenderText.ALIGN_CENTER, true)

    drawOemButton(gui, x + w - 44, btnY, btnW, 30, "+", function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter(p, 1, isFast)
    end, C.btnBg, C.btnBrd, C.white, 15, fScale)

    -- Value bar + Tier-aware green sweet spot band
    local tx, ty, tw, th = oemRect(gui, x + 12, y + h - 22, w - 24, 9)
    gui:drawRoundedBox(tx, ty, tw, th, C.trackBg, nil, 4)
    if val > 0 then
        gui:drawRoundedBox(tx, ty, math.max(th, tw * math.min(1, val / 100)), th, col, nil, 4)
    end
    if hasOpt then
        local zMin = math.max(0, math.min(1, (dispOpt - dispTol) / 100))
        local zMax = math.max(0, math.min(1, (dispOpt + dispTol) / 100))
        local zx = tx + zMin * tw
        local zw = math.max(0.002, (zMax - zMin) * tw)
        gui:drawRoundedBox(zx, ty - 0.002, zw, th + 0.004, {0.525, 0.710, 0.0, 0.30}, C.lime, 2)
    end
end

local function drawSettingsTab(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, isStrictTier, fScale)
    local hasT2 = (not isStrictTier) or (packageLevel >= 2)
    local _, mVal, _, _, _, _, mLbl, mCol = getMoistureDisplay(spec, memory, machineType, isStrictTier, packageLevel)
    local _, tempC = getClockAndTempStr()
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local dewPct = math.floor(((spec and spec.data and spec.data.strawWetnessRatio) or (mSys and mSys.strawWetness) or 0) * 100 + 0.5)

    -- Top 3 Condition Pills (y = 68, h = 42)
    local p1x, p1y, p1w, p1h = oemRect(gui, 14, 68, 250, 42)
    gui:drawRoundedBox(p1x, p1y, p1w, p1h, C.cardBg, C.cardBrd, 5)
    local presetStr = (memory and memory.currentProfile and memory.currentProfile ~= "") and memory.currentProfile
        or ((memory and memory.hasManualTuning) and tr("rhm_oem_preset_custom", "Manual") or tr("rhm_oem_preset_factory", "Factory"))
    drawTextAt(p1x + p1w * 0.05, p1y + (p1h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, presetStr, C.white, RenderText.ALIGN_LEFT, true)
    drawOemButton(gui, 194, 77, 62, 24, tr("rhm_oem_change", "List"), function() gui.oemTab = 4 end, C.limeDarkBg, C.limeDarkBrd, C.limeBright, 9.5, fScale)

    local p2x, p2y, p2w, p2h = oemRect(gui, 276, 68, 250, 42)
    gui:drawRoundedBox(p2x, p2y, p2w, p2h, C.cardBg, C.cardBrd, 5)
    local c2Txt = (mVal > 0.1) and string.format("%s · %.1f%%", mLbl, mVal) or mLbl
    drawIconCentered(gui, "moisture", p2x + (20 / 250) * p2w, p2y + p2h * 0.5, 18, mCol, fScale)
    drawTextAt(p2x + (36 / 250) * p2w, p2y + (p2h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, c2Txt, mCol, RenderText.ALIGN_LEFT, true)

    local p3x, p3y, p3w, p3h = oemRect(gui, 538, 68, 250, 42)
    gui:drawRoundedBox(p3x, p3y, p3w, p3h, C.cardBg, C.cardBrd, 5)
    local sign = (tempC > 0) and "+" or ""
    local c3Txt = string.format("%s %d%% · %s%.0f°C", tr("rhm_oem_dew", "Dew"), dewPct, sign, tempC)
    drawIconCentered(gui, "tab_moisture", p3x + (20 / 250) * p3w, p3y + p3h * 0.5, 18, C.lime, fScale)
    drawTextAt(p3x + (36 / 250) * p3w, p3y + (p3h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, c3Txt, C.white, RenderText.ALIGN_LEFT, true)

    -- Left Loss Monitor Card (14, 122, 248, 432)
    local mx, my, mw, mh = oemRect(gui, 14, 122, 248, 432)
    gui:drawRoundedBox(mx, my, mw, mh, C.cardBg, C.cardBrd, 6)

    local isLossNA, effVal, calibLoss, moistLoss, wearLoss, totalLoss, grade, gradeCol = computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local monTitle = isLossNA and tr("rhm_oem_monitor_work", "Work Monitor") or tr("rhm_oem_monitor_loss", "Loss Monitor")
    drawTextAt(mx + mw * 0.5, my + mh * 0.87, 11.0 * fScale, string.upper(monTitle), C.dim, RenderText.ALIGN_CENTER, true)

    if isLossNA then
        drawTextAt(mx + mw * 0.5, my + mh * 0.65, 36.0 * fScale, "N/A", C.dim, RenderText.ALIGN_CENTER, true)
        drawTextAt(mx + mw * 0.5, my + mh * 0.56, 11.0 * fScale, string.format("%s %.1f%%", tr("rhm_oem_speed_eff", "Eff."), effVal), C.limeBright, RenderText.ALIGN_CENTER, true)
    elseif not hasT2 then
        drawTextAt(mx + mw * 0.5, my + mh * 0.65, 28.0 * fScale, "-- [T2]", C.dim, RenderText.ALIGN_CENTER, true)
        drawTextAt(mx + mw * 0.5, my + mh * 0.56, 10.0 * fScale, tr("rhm_oem_req_t2", "Requires Tier 2"), C.dim, RenderText.ALIGN_CENTER, false)
    else
        drawTextAt(mx + mw * 0.5, my + mh * 0.65, 36.0 * fScale, string.format("%.1f%%", totalLoss), gradeCol, RenderText.ALIGN_CENTER, true)
        local brk = string.format("%s %.1f%%  ·  %s %.1f%%  ·  %s %.1f%%",
            tr("rhm_oem_lbl_cal", "Cal"), calibLoss, tr("rhm_oem_lbl_env", "Env"), moistLoss, tr("rhm_oem_lbl_wear", "Wear"), wearLoss)
        drawTextAt(mx + mw * 0.5, my + mh * 0.56, 9.2 * fScale, brk, C.dim, RenderText.ALIGN_CENTER, false)
    end

    -- SEP / CLN pills
    local sepTxt, sepSev, clnTxt, clnSev = getDiagForTier(memory, harvestContext, packageLevel)
    local sepBg = (packageLevel < 2) and C.btnBg or ((sepSev == 0) and C.limeDarkBg or C.amberBg)
    local sepBrd = (packageLevel < 2) and C.cardBrd or ((sepSev == 0) and C.lime or C.amber)
    local sepCol = (packageLevel < 2) and C.dim or ((sepSev == 0) and C.limeBright or C.amber)
    local sx1, sy1, sw1, sh1 = oemRect(gui, 26, 336, 224, 34)
    gui:drawRoundedBox(sx1, sy1, sw1, sh1, sepBg, sepBrd, 4)
    local sepLabel = "SEP · " .. ((packageLevel < 2) and tr("rhm_oem_manual", "MANUAL") or (sepTxt or "OK"))
    drawTextAt(sx1 + sw1 * 0.5, sy1 + (sh1 - 9.2 * fScale * 0.72) * 0.5, 9.2 * fScale, sepLabel, sepCol, RenderText.ALIGN_CENTER, true)

    local clnBg = (packageLevel < 2) and C.btnBg or ((clnSev == 0) and C.limeDarkBg or C.amberBg)
    local clnBrd = (packageLevel < 2) and C.cardBrd or ((clnSev == 0) and C.lime or C.amber)
    local clnCol = (packageLevel < 2) and C.dim or ((clnSev == 0) and C.limeBright or C.amber)
    local sx2, sy2, sw2, sh2 = oemRect(gui, 26, 378, 224, 34)
    gui:drawRoundedBox(sx2, sy2, sw2, sh2, clnBg, clnBrd, 4)
    local clnLabel = "CLN · " .. ((packageLevel < 2) and tr("rhm_oem_manual", "MANUAL") or (clnTxt or "OK"))
    drawTextAt(sx2 + sw2 * 0.5, sy2 + (sh2 - 9.2 * fScale * 0.72) * 0.5, 9.2 * fScale, clnLabel, clnCol, RenderText.ALIGN_CENTER, true)

    -- Reset & Auto AI buttons
    drawOemButton(gui, 26, 502, 108, 36, tr("rhm_oem_reset", "Reset"), function()
        if memory and memory.requestResetSettings then memory:requestResetSettings() end
    end, C.redBg, C.red, C.white, 11.0, fScale)

    local isT4 = (packageLevel >= 4)
    drawOemButton(gui, 142, 502, 108, 36, isT4 and tr("rhm_ui_btn_ai_auto", "Auto-Tune") or tr("rhm_ui_btn_auto_locked", "AI [T4]"), function()
        if isT4 and memory and memory.requestAutoSettings then
            memory:requestAutoSettings()
        elseif RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
            RHM_NotificationManager.INSTANCE:showNotification("Realistic Harvesting", tr("rhm_msg_req_tier4", "Requires Tier 4"), 3500)
        end
    end, isT4 and C.lime or C.btnBg, isT4 and C.lime or C.cardBrd, isT4 and C.silverTxt or C.dim, 11.0, fScale)

    -- Right Stepper Cards Grid (274, 122, 514, 432)
    local nParams = #activeParams
    if nParams <= 3 then
        local cw = math.floor((514 - 20) / 3)
        for i, p in ipairs(activeParams) do
            drawStepCard(gui, 274 + (i - 1) * (cw + 10), 122, cw, 432, p, machineType, packageLevel, memory, cachedCropSettings, true, fScale)
        end
    else
        local cw2 = math.floor((514 - 10) / 2)
        for i = 1, 2 do
            if activeParams[i] then
                drawStepCard(gui, 274 + (i - 1) * (cw2 + 10), 122, cw2, 211, activeParams[i], machineType, packageLevel, memory, cachedCropSettings, false, fScale)
            end
        end
        local cw3 = math.floor((514 - 20) / 3)
        for i = 3, math.min(5, nParams) do
            drawStepCard(gui, 274 + (i - 3) * (cw3 + 10), 343, cw3, 211, activeParams[i], machineType, packageLevel, memory, cachedCropSettings, false, fScale)
        end
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 3: SYSTEMS (СИСТЕМИ)
-- ──────────────────────────────────────────────────────────────────────────────
local function drawSystemsTab(gui, spec, memory, machineType, packageLevel, isStrictTier, fScale)
    if isStrictTier and packageLevel < 3 then
        drawLockScreen(gui, tr("rhm_oem_lock_t3_title", "Telemetry Package Required (Tier 3)"),
            tr("rhm_oem_lock_t3_desc", "Upgrade this combine in the workshop to unlock 3-layer moisture, 18h forecast & power balance."), fScale)
        return
    end

    local d = (spec and spec.data) or {}
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local _, mVal, mLimit, mMinDry, mMode, _, mLbl, mCol = getMoistureDisplay(spec, memory, machineType, isStrictTier, packageLevel)

    -- Top Card: 3-Layer Moisture, Dryness/Frost & 18h Forecast (14, 68, 774, 248)
    local mx, my, mw, mh = oemRect(gui, 14, 68, 774, 248)
    gui:drawRoundedBox(mx, my, mw, mh, C.cardBg, C.cardBrd, 6)

    drawIconCentered(gui, "tab_moisture", mx + (24 / 774) * mw, my + mh - 24 * fScale, 20, C.lime, fScale)
    drawTextAt(mx + (42 / 774) * mw, my + mh - 28 * fScale, 11.5 * fScale, string.upper(tr("rhm_oem_moisture_3layer", "Moisture & Weather (3 Layers)")), C.white, RenderText.ALIGN_LEFT, true)

    local sbx, sby, sbw, sbh = oemRect(gui, 636, 78, 136, 26)
    gui:drawRoundedBox(sbx, sby, sbw, sbh, C.btnBg, mCol, 4)
    drawTextAt(sbx + sbw * 0.5, sby + (sbh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, mLbl, mCol, RenderText.ALIGN_CENTER, true)

    -- Two-sided Moisture Window Bar
    local minS = (mMode == "soil") and 10 or math.max(2, mMinDry - 4)
    local maxS = (mMode == "soil") and 38 or math.min(85, mLimit + 8)
    local span = math.max(1, maxS - minS)
    drawTextAt(mx + mw * 0.025, my + mh * 0.66, 10.0 * fScale, string.format("%s (%.0f..%.0f%%)", tr("rhm_oem_window", "Window"), minS, maxS), C.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(mx + mw * 0.975, my + mh * 0.66, 10.5 * fScale, string.format("%.1f%% (%.1f - %.1f%%)", mVal, mMinDry, mLimit), C.white, RenderText.ALIGN_RIGHT, true)

    local bx, by, bw, bh = oemRect(gui, 34, 152, 734, 14)
    gui:drawRoundedBox(bx, by, bw, bh, C.trackBg, nil, 6)
    if mVal > 0.1 then
        local fillR = math.max(0, math.min(1, (mVal - minS) / span))
        gui:drawRoundedBox(bx, by, math.max(bh, bw * fillR), bh, mCol, nil, 6)
    end
    if mMinDry > 0 then
        local tMin = math.max(0, math.min(1, (mMinDry - minS) / span))
        gui:drawRect(bx + tMin * bw - 0.001, by - 0.003, 0.0025, bh + 0.006, C.orange)
    end
    local tMax = math.max(0, math.min(1, (mLimit - minS) / span))
    gui:drawRect(bx + tMax * bw - 0.001, by - 0.003, 0.0025, bh + 0.006, C.white)

    -- 5 Telemetry Readouts
    local dewPct = math.floor(((d.strawWetnessRatio) or (mSys and mSys.strawWetness) or 0) * 100 + 0.5)
    local soilPct = (d.soilMoisturePct) or (mSys and (12.0 + (mSys.soilWetness or 0.25) * 26.0)) or 18.0
    local _, tempC = getClockAndTempStr()
    local dryIdx = (d.drynessIndex) or (mSys and mSys.drynessIndex) or 0
    local frostIdx = (d.soilFrost) or (mSys and mSys.soilFrost) or 0

    local cols = {
        { lbl = tr("rhm_oem_dew", "Dew"),     val = string.format("%d%%", dewPct),   col = C.white },
        { lbl = tr("rhm_oem_soil", "Soil"),   val = string.format("%.1f%%", soilPct), col = (frostIdx >= 0.28) and C.ice or C.cyan },
        { lbl = tr("rhm_oem_air", "Air"),     val = string.format("%s%.0f°C", tempC > 0 and "+" or "", tempC), col = C.white },
        { lbl = tr("rhm_oem_dry_idx", "Dry"), val = string.format("%.2f", dryIdx),   col = C.orange },
        { lbl = tr("rhm_oem_frost", "Frost"), val = string.format("%.2f", frostIdx), col = C.ice },
    }
    for i, item in ipairs(cols) do
        local cx = mx + mw * (0.04 + (i - 1) * 0.19)
        drawTextAt(cx, my + mh * 0.34, 9.5 * fScale, item.lbl, C.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(cx, my + mh * 0.20, 15.5 * fScale, item.val, item.col, RenderText.ALIGN_LEFT, true)
    end

    -- 18h Forecast line
    local fdivx, fdivy, fdivw, fdivh = oemRect(gui, 34, 272, 734, 1)
    gui:drawRect(fdivx, fdivy, fdivw, fdivh, C.divider)
    local fc = getCachedForecast(gui, gui.activeVehicle, memory and memory.currentCrop, machineType, d.isPickup, mVal, mLimit)
    drawTextAt(mx + mw * 0.025, my + mh * 0.06, 10.0 * fScale, tr("rhm_oem_forecast_18h", "18h Window Forecast"), C.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(mx + mw * 0.975, my + mh * 0.06, 10.5 * fScale, formatForecastText(fc), C.cyan, RenderText.ALIGN_RIGHT, true)

    -- Bottom Left Card: Power Balance (14, 330, 381, 224)
    local px, py, pw, ph = oemRect(gui, 14, 330, 381, 224)
    gui:drawRoundedBox(px, py, pw, ph, C.cardBg, C.cardBrd, 6)
    local lc = spec and spec.loadCalculator
    local pBase = (lc and lc.lastPowerBase) or 0
    local pHdr = (lc and lc.lastPowerHeader) or 0
    local pProc = (lc and lc.lastPowerProcess) or 0
    local pChop = (lc and lc.lastPowerChopper) or 0
    local pSoil = (lc and lc.lastPowerSoil) or 0
    local pTot = pBase + pHdr + pProc + pChop + pSoil
    local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp) or (lc and lc.lastEffectiveHp) or 1

    drawTextAt(px + pw * 0.045, py + ph * 0.85, 11.0 * fScale, string.upper(tr("rhm_oem_power_balance", "Power Balance")), C.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(px + pw * 0.955, py + ph * 0.85, 11.5 * fScale, string.format("%.0f / %.0f HP", pTot, effHp), C.white, RenderText.ALIGN_RIGHT, true)

    -- Stacked HP Bar
    local sbx2, sby2, sbw2, sbh2 = oemRect(gui, 30, 396, 349, 24)
    gui:drawRoundedBox(sbx2, sby2, sbw2, sbh2, C.trackBg, nil, 4)
    local denom = math.max(pTot, effHp, 1)
    local curX = sbx2
    local function drawSeg(hp, col)
        if hp <= 0.2 then return end
        local w = (hp / denom) * sbw2
        gui:drawRect(curX, sby2, w, sbh2, col)
        curX = curX + w
    end
    drawSeg(pBase, C.graySeg)
    drawSeg(pHdr, C.cyan)
    drawSeg(pProc, C.lime)
    drawSeg(pChop, C.amber)
    drawSeg(pSoil, C.orange)

    local legend = {
        { lbl = tr("rhm_oem_p_base", "Base"),      hp = pBase, col = C.graySeg },
        { lbl = tr("rhm_oem_p_hdr", "Header"),     hp = pHdr,  col = C.cyan },
        { lbl = getProcessLabel(machineType),      hp = pProc, col = C.lime },
        { lbl = tr("rhm_oem_chopper", "Chopper"),  hp = pChop, col = C.amber },
        { lbl = tr("rhm_oem_soil", "Soil"),        hp = pSoil, col = C.orange },
    }
    for i, seg in ipairs(legend) do
        local colIdx = (i - 1) % 2
        local rowIdx = math.floor((i - 1) / 2)
        local lx = px + pw * (0.045 + colIdx * 0.50)
        local ly = py + ph * (0.37 - rowIdx * 0.14)
        gui:drawRect(lx, ly + 0.002, 0.006, 0.011, seg.col)
        drawTextAt(lx + 0.010, ly, 10.0 * fScale, string.format("%s: %.0f HP", seg.lbl, seg.hp), C.text, RenderText.ALIGN_LEFT, false)
    end

    -- Bottom Right Card: Slope, Weeds & Wear (407, 330, 381, 224)
    local wx, wy, ww, wh = oemRect(gui, 407, 330, 381, 224)
    gui:drawRoundedBox(wx, wy, ww, wh, C.cardBg, C.cardBrd, 6)
    drawTextAt(wx + ww * 0.045, wy + wh * 0.85, 11.0 * fScale, string.upper(tr("rhm_oem_field_mech", "Slope, Weeds & Wear")), C.dim, RenderText.ALIGN_LEFT, true)
    if lc and lc.hasSlopeCompensation then
        drawTextAt(wx + ww * 0.955, wy + wh * 0.85, 10.0 * fScale, "AUTO-LEVEL", C.limeBright, RenderText.ALIGN_RIGHT, true)
    end

    local rollDeg = (lc and lc.smoothedBodyRollDeg) or 0
    local pitchDeg = (lc and lc.smoothedBodyPitchDeg) or 0
    local weedPct = ((d.weedRatio) or 0) * 100
    local cWearLoss = (lc and lc.cutterWearLoss) or 0
    local mWearLoss = (lc and lc.combineWearLoss) or 0
    local unitWearLbl = (machineType == "grain") and tr("rhm_oem_wear_thresher", "Thresher Wear") or tr("rhm_oem_wear_unit", "Unit Wear")

    drawTextAt(wx + ww * 0.045, wy + wh * 0.56, 9.5 * fScale, tr("rhm_oem_roll_pitch", "Roll / Pitch"), C.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(wx + ww * 0.045, wy + wh * 0.43, 15.0 * fScale, string.format("%.1f° / %.1f°", rollDeg, pitchDeg), C.white, RenderText.ALIGN_LEFT, true)

    drawTextAt(wx + ww * 0.54, wy + wh * 0.56, 9.5 * fScale, tr("rhm_hud_hdr_weed", "WEEDS"), C.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(wx + ww * 0.54, wy + wh * 0.43, 15.0 * fScale, string.format("%.1f%%", weedPct), (weedPct > 6) and C.amber or C.white, RenderText.ALIGN_LEFT, true)

    drawTextAt(wx + ww * 0.045, wy + wh * 0.24, 9.5 * fScale, tr("rhm_oem_wear_cutter", "Cutter Wear Loss"), C.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(wx + ww * 0.045, wy + wh * 0.11, 14.0 * fScale, string.format("+%.2f%%", cWearLoss), C.white, RenderText.ALIGN_LEFT, true)

    drawTextAt(wx + ww * 0.54, wy + wh * 0.24, 9.5 * fScale, unitWearLbl, C.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(wx + ww * 0.54, wy + wh * 0.11, 14.0 * fScale, string.format("+%.2f%%", mWearLoss), C.white, RenderText.ALIGN_LEFT, true)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 4: PROFILES (ПРОФІЛІ) — Internal scrolling inside fixed 492px body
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

    -- Top Filter + Save Bar (y = 68, h = 42)
    drawOemButton(gui, 14, 72, 110, 34, tr("rhm_oem_filter_all", "All Profiles"), function()
        gui.oemProfileFilter = 1
        gui.profileScrollOffset = 0
    end, (filterMode == 1) and C.lime or C.btnBg, (filterMode == 1) and C.lime or C.btnBrd, (filterMode == 1) and C.silverTxt or C.text, 10.5, fScale)

    drawOemButton(gui, 132, 72, 150, 34, tr("rhm_oem_filter_crop", "Current Crop"), function()
        gui.oemProfileFilter = 2
        gui.profileScrollOffset = 0
    end, (filterMode == 2) and C.lime or C.btnBg, (filterMode == 2) and C.lime or C.btnBrd, (filterMode == 2) and C.silverTxt or C.text, 10.5, fScale)

    drawOemButton(gui, 594, 72, 194, 34, "+ " .. tr("rhm_ui_btn_save_profile", "SAVE PROFILE"), function()
        gui:openSaveProfileDialog(memory)
    end, C.lime, C.lime, C.silverTxt, 10.5, fScale)

    -- Scrollable 2-Column List inside fixed box (14, 124, 774, 430)
    local lx, ly, lw, lh = oemRect(gui, 14, 124, 774, 430)
    gui:drawRoundedBox(lx, ly, lw, lh, C.cardBg, C.cardBrd, 6)

    if #profiles == 0 then
        drawTextAt(lx + lw * 0.5, ly + lh * 0.5, 12.5 * fScale, tr("rhm_oem_no_profiles", "No saved profiles yet."), C.dim, RenderText.ALIGN_CENTER, false)
        return
    end

    local cols = 2
    local visibleRows = 4
    local maxVisible = cols * visibleRows
    local totalRows = math.ceil(#profiles / cols)
    local maxOffset = math.max(0, totalRows - visibleRows)
    local scrollOff = math.max(0, math.min(maxOffset, gui.profileScrollOffset or 0))
    gui.profileScrollOffset = scrollOff

    local cardW = 360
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
        local py = 138 + rIdx * (cardH + gapY)
        local rx, ry, rw, rh = oemRect(gui, px, py, cardW, cardH)
        local isSel = (gui.selectedProfileIndex == i)
        gui:drawRoundedBox(rx, ry, rw, rh, isSel and C.limeDarkBg or {0.095, 0.095, 0.095, 1.0}, isSel and C.lime or C.cardBrd, 5)

        local pName = tostring(pr.name or pr.cropName or "Preset")
        if #pName > 26 then pName = string.sub(pName, 1, 25) .. "." end
        local cropDisp = tostring(pr.cropName or "")
        if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName and pr.cropName then
            cropDisp = RHM_CombineSettingsDatabase:getCropDisplayName(pr.cropName)
        end
        drawTextAt(rx + rw * 0.04, ry + rh * 0.68, 11.5 * fScale, pName, C.white, RenderText.ALIGN_LEFT, true)
        drawTextAt(rx + rw * 0.04, ry + rh * 0.42, 9.5 * fScale, cropDisp, C.limeBright, RenderText.ALIGN_LEFT, true)

        drawOemButton(gui, px + 14, py + 54, 102, 28, tr("rhm_oem_load", "Load"), function()
            gui.selectedProfileIndex = i
            if memory and memory.applySettingsProfile then
                memory:applySettingsProfile(pr.settings, pr.cropName)
            end
            if RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
                RHM_NotificationManager.INSTANCE:showNotification("Realistic Harvesting",
                    string.format(tr("rhm_msg_profile_loaded", "Loaded: %s"), tostring(pr.name or pr.cropName)), 3000)
            end
            gui.oemTab = 2
        end, C.limeDarkBg, C.lime, C.limeBright, 10.0, fScale)

        drawOemButton(gui, px + 124, py + 54, 108, 28, tr("rhm_oem_update", "Update"), function()
            if pm and memory and memory.saveCurrentProfileNamed then
                memory:saveCurrentProfileNamed(tostring(pr.name or pr.cropName), tostring(pr.cropName or memory.currentCrop))
            end
        end, C.btnBg, C.btnBrd, C.text, 10.0, fScale)

        drawOemButton(gui, px + 240, py + 54, 106, 28, tr("rhm_ui_profile_delete", "Delete"), function()
            if pm then
                pm:deleteNamedProfile(pr.id or i)
                if gui.selectedProfileIndex and gui.selectedProfileIndex > 1 then
                    gui.selectedProfileIndex = gui.selectedProfileIndex - 1
                end
            end
        end, C.redBg, C.red, C.white, 10.0, fScale)
    end

    -- Minimal vertical scrollbar if needed
    if maxOffset > 0 then
        local trX, trY, trW, trH = oemRect(gui, 772, 138, 8, 402)
        gui:drawRoundedBox(trX, trY, trW, trH, C.trackBg, nil, 4)
        local ratio = math.max(0.15, visibleRows / totalRows)
        local thH = trH * ratio
        local posRatio = scrollOff / maxOffset
        local thY = trY + (trH - thH) * (1.0 - posRatio)
        gui:drawRoundedBox(trX, thY, trW, thH, C.lime, nil, 4)
        gui.profileScrollbar = { x = trX, y = trY, w = trW, h = trH, thumbY = thY, thumbH = thH, maxOffset = maxOffset }
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- BOTTOM 4-TAB DOCK (y = 566, h = 58)
-- ──────────────────────────────────────────────────────────────────────────────
local DOCK_TABS = {
    { id = 1, icon = "tab_overview",    key = "rhm_oem_tab_run",      def = "HARVEST" },
    { id = 2, icon = "tab_calibration", key = "rhm_oem_tab_settings", def = "SETTINGS" },
    { id = 3, icon = "tab_moisture",    key = "rhm_oem_tab_systems",  def = "SYSTEMS" },
    { id = 4, icon = "tab_trip",        key = "rhm_oem_tab_profiles", def = "PROFILES" },
}

local function drawDock(gui, fScale)
    local dx, dy, dw, dh = oemRect(gui, 10, 566, 782, 62)
    gui:drawRoundedBox(dx, dy, dw, dh, C.dockBg, C.cardBrd, 5)

    local active = gui.oemTab or 1
    local btnW = 186
    local gap = 8
    for i, tab in ipairs(DOCK_TABS) do
        local bx = 18 + (i - 1) * (btnW + gap)
        local rx, ry, rw, rh = oemRect(gui, bx, 576, btnW, 42)
        local isAct = (active == tab.id)
        local hov = gui:checkHover(rx, ry, rw, rh)
        local fill = isAct and C.lime or (hov and C.btnHover or C.btnBg)
        local brd = isAct and C.lime or C.btnBrd
        local fg = isAct and C.silverTxt or C.text
        gui:drawRoundedBox(rx, ry, rw, rh, fill, brd, 5)
        drawIconCentered(gui, tab.icon, rx + rw * 0.24, ry + rh * 0.5, 20, fg, fScale)
        drawTextAt(rx + rw * 0.57, ry + (rh - 11.0 * fScale * 0.72) * 0.5, 11.0 * fScale, string.upper(tr(tab.key, tab.def)), fg, RenderText.ALIGN_CENTER, true)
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

    -- 1. Outer Fixed 802x640 Chassis & Screen
    local chX, chY, chW, chH = oemRect(gui, 0, 0, ART_W, ART_H)
    gui:drawRoundedBox(chX, chY, chW, chH, C.chassis, C.chassisBrd, 10)
    local scX, scY, scW, scH = oemRect(gui, 4, 4, ART_W - 8, ART_H - 8)
    gui:drawRoundedBox(scX, scY, scW, scH, C.screen, C.cardBrd, 8)

    -- 2. Fixed Header
    drawHeader(gui, spec, memory, packageLevel, fScale)

    -- 3. Active Page Body (suppressed when Save Profile modal is open so text never bleeds through)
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

rhm_log("RHM [UI]: [OK] RHM_CombineOEMTerminal (802x640 unified 4-tab) loaded")
