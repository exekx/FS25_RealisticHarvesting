-- EN: Shared OEM Combine Operator Terminal frame chrome, interactive controls, and telemetry helpers.
--     Tab body renderers live in src/ui/terminal/RH_CombineTerminalTabs.lua.
-- UA: Спільна оболонка OEM-терміналу комбайна, інтерактивні елементи та хелпери телеметрії.
--     Рендерери вкладок винесені у src/ui/terminal/RH_CombineTerminalTabs.lua.

RH_CombineTerminalView = {}
RH_CombineTerminalView.ART_W = 802
RH_CombineTerminalView.ART_H = 640

-- Backward-compatible global alias for callers referencing RH_CombineOEMTerminal
RH_CombineOEMTerminal = RH_CombineTerminalView

local ART_W = 802
local ART_H = 640

local C_FILL = RH_UITheme.FILL
local C_TXT = RH_UITheme.TXT
local tr = RH_UIWidgets.tr
local utf8Truncate = RH_UIWidgets.utf8Truncate
local utf8FitText = RH_UIWidgets.utf8FitText
local drawCard = RH_UIWidgets.drawCard
local drawCapsuleBar = RH_UIWidgets.drawCapsuleBar
local drawTextAt = RH_UIWidgets.drawTextAt

local function oemRect(gui, x, y, w, h)
    return RH_UIWidgets.oemRect(gui, x, y, w, h, ART_W, ART_H)
end

local function drawTickMarker(gui, centerX, barY, barH, fillCol, overArtPx)
    RH_UIWidgets.drawTickMarker(gui, centerX, barY, barH, fillCol, overArtPx, ART_W, ART_H)
end

local function drawDivider(gui, x, y, w)
    RH_UIWidgets.drawDivider(gui, x, y, w, ART_W, ART_H)
end

local function getFactoryBaseValue(memory, p, harvestContext)
    if not memory or not memory.currentCrop or not RH_CombineSettingsDatabase or not RH_CombineSettingsDatabase.getFactoryPresetForCrop then
        return nil
    end
    local factory = RH_CombineSettingsDatabase:getFactoryPresetForCrop(memory.currentCrop, harvestContext)
    if factory and factory[p] ~= nil then
        return factory[p]
    end
    return nil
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

-- Explicit hoverBg / hoverBrd / hoverTxt so every clickable button reacts cleanly on hover
local function drawOemButton(gui, x, y, w, h, label, cb, bgCol, brdCol, txtCol, fontSizePx, fScale, hoverBg, hoverBrd, hoverTxt, radPx)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local fill = hov and (hoverBg or C_FILL.btnHover) or (bgCol or C_FILL.btnBg)
    local brd = hov and (hoverBrd or brdCol or C_FILL.btnHoverBrd) or (brdCol or C_FILL.btnBrd)
    local fg = hov and (hoverTxt or txtCol or C_TXT.white) or (txtCol or C_TXT.white)
    drawCard(gui, rx, ry, rw, rh, fill, brd, radPx or 5, 1)
    local fs = fontSizePx * fScale
    drawTextAt(rx + rw * 0.5, ry + (rh - fs * 0.72) * 0.5, fs, label, fg, RenderText.ALIGN_CENTER, true)
    registerBtn(gui, rx, ry, rw, rh, cb)
    return rx, ry, rw, rh
end

local function drawStepGlyphBtn(gui, x, y, w, h, isPlus, cb, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local tex = (hov and gui.uiUVs and gui.uiUVs["btn_step_hover"]) and "btn_step_hover" or "btn_step"
    local gCol = hov and C_FILL.white or C_FILL.iconLight
    if gui.uiUVs and gui.uiUVs[tex] then
        gui:drawUITexture(tex, rx, ry, rw, rh, C_FILL.white)
    else
        drawCard(gui, rx, ry, rw, rh, hov and C_FILL.btnHover or C_FILL.btnBg, hov and C_FILL.btnHoverBrd or C_FILL.btnBrd, 5, 1)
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
        drawCard(gui, rx, ry, rw, rh, hov and C_FILL.btnHover or C_FILL.btnBg, hov and C_FILL.btnHoverBrd or C_FILL.btnBrd, 5, 1)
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

-- Interactive draggable metallic slider wired directly into gui.sliders (NO green zones; single neutral Base tick).
local function drawInteractiveSlider(gui, x, y, w, param, val, baseTickVal, advDir, fScale)
    local trackH = 10
    local thumbW = 10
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
        drawCapsuleBar(gui, tX, tY, tW, tH, C_FILL.trackBg, true, true)
    end

    local hasAdvice = (advDir ~= nil and advDir ~= 0)
    local fillPx = fillRatio * (w - 2)
    if fillPx >= 1.0 then
        local fx, fy, fw, fh = oemRect(gui, x + 1, y + 1, math.max(2, fillPx), 8)
        drawCapsuleBar(gui, fx, fy, fw, fh, (hasAdvice and not isLoad) and C_FILL.amber or C_FILL.lime, true, true)
    end

    -- Subtle single neutral Factory Base tick marker
    if (not isLoad) and baseTickVal ~= nil then
        local bR = math.max(0.02, math.min(0.98, baseTickVal / 100.0))
        drawTickMarker(gui, tX + bR * tW, tY, tH, C_FILL.iconDim, 3)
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

-- Canonical Separation-first order for Grain combines (Concave, Rotor, Fan, Upper Sieve, Lower Sieve)
local GRAIN_ORDER = { "feeder", "rotor", "fan", "upperSieve", "lowerSieve" }
local _reusablePresentParams = {}
local _reusableOrderedParams = {}
local function orderParamsForDisplay(machineType, activeParams)
    if machineType ~= "grain" or not activeParams then
        return activeParams
    end
    for k in pairs(_reusablePresentParams) do _reusablePresentParams[k] = nil end
    for i = #_reusableOrderedParams, 1, -1 do _reusableOrderedParams[i] = nil end
    for _, p in ipairs(activeParams) do
        _reusablePresentParams[p] = true
    end
    for _, p in ipairs(GRAIN_ORDER) do
        if _reusablePresentParams[p] then
            table.insert(_reusableOrderedParams, p)
            _reusablePresentParams[p] = nil
        end
    end
    for _, p in ipairs(activeParams) do
        if _reusablePresentParams[p] then
            table.insert(_reusableOrderedParams, p)
        end
    end
    return _reusableOrderedParams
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
        if param == "rotor" then return tr("rh_ui_sub_forage_drum", "Chopping Drum RPM") end
        if param == "feeder" then return tr("rh_ui_sub_forage_feeder", "Feed Rolls Velocity") end
        if param == "fan" then return tr("rh_ui_sub_forage_blower", "Accelerator RPM") end
    elseif machineType == "root" then
        if param == "rotor" then return tr("rh_ui_sub_root_roller", "Cleaning Roller RPM") end
        if param == "feeder" then return tr("rh_ui_sub_root_feeder", "Intake Web Speed") end
        if param == "fan" then return tr("rh_ui_sub_root_blower", "Cleaning Blower") end
    elseif machineType == "cotton" then
        if param == "rotor" then return tr("rh_ui_sub_cotton_spindle", "Spindle Drum RPM") end
        if param == "feeder" then return tr("rh_ui_sub_cotton_doffer", "Doffer Drum RPM") end
        if param == "fan" then return tr("rh_ui_sub_cotton_fan", "Air Duct Blower RPM") end
    elseif machineType == "grape" then
        if param == "rotor" then return tr("rh_ui_grape_shaker", "Shaker Rods") end
        if param == "feeder" then return tr("rh_ui_grape_conveyor", "Bucket Conveyor") end
        if param == "fan" then return tr("rh_ui_grape_fan", "Extractor Fans") end
    elseif machineType == "olive" then
        if param == "rotor" then return tr("rh_ui_olive_shaker", "Shaker Beaters") end
        if param == "feeder" then return tr("rh_ui_grape_conveyor", "Bucket Conveyor") end
        if param == "fan" then return tr("rh_ui_grape_fan", "Extractor Fans") end
    end
    return tr("rh_ui_sub_mechanical_calib", "Mechanical")
end

local function getProcessLabel(machineType)
    if machineType == "forage" then return tr("rh_oem_proc_forage", "Chopping") end
    if machineType == "root" then return tr("rh_oem_proc_root", "Separation") end
    if machineType == "cotton" then return tr("rh_oem_proc_cotton", "Spindles") end
    if machineType == "grape" then return tr("rh_oem_proc_grape", "Shaking") end
    if machineType == "olive" then return tr("rh_oem_proc_olive", "Beaters") end
    return tr("rh_oem_proc_grain", "Threshing")
end

local function getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local enabled = not (settings and settings.enableMoisture == false)
    if not enabled then
        return false, 0, 14.5, 0, "grain", "optimal", tr("rh_probe_disabled_badge", "OFF"), C_TXT.dim, C_FILL.iconDim, C_FILL.btnDisabledBg
    end
    if isStrictTier and (packageLevel or 1) < 3 then
        return false, 0, 14.5, 0, "grain", "optimal", "-- [T3]", C_TXT.dim, C_FILL.iconDim, C_FILL.btnDisabledBg
    end
    local d = spec and spec.data
    local val = (d and d.moisture) or 0
    local limit = (d and d.moistureLimit and d.moistureLimit > 0) and d.moistureLimit or 14.5
    local minDry = (d and d.moistureMinDry) or 0
    local mode = (d and d.moistureMode) or ((machineType == "root") and "soil" or "grain")
    local cropName = (spec and spec.combineMemory and spec.combineMemory.currentCrop) or nil
    if cropName ~= nil and cropName ~= "" then
        local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
        local prof = (mSys and mSys.resolveCropProfile) and mSys:resolveCropProfile(cropName, machineType, false) or nil
        if prof ~= nil then
            if (minDry <= 0.01 and (prof.minDry or 0) > 0.01) or (spec and spec._lastThresholdCrop ~= cropName) then
                local pLim = prof.limit or limit
                local pMinDry = prof.minDry or 0.0
                if RH_MoistureAdapter and RH_MoistureAdapter.getMoistureSourceMode and RH_MoistureAdapter.getMoistureSourceMode() == 2
                    and (prof.mode or mode) ~= "soil" and (prof.mode or mode) ~= "forage"
                    and RH_MoistureAdapter.getCropMoistureLimit then
                    local extLim = RH_MoistureAdapter.getCropMoistureLimit(cropName, nil, machineType, false)
                    if extLim ~= nil and extLim > 0 then
                        pLim = extLim
                        if pMinDry > 0 and pMinDry >= (extLim - 1.5) then
                            pMinDry = (extLim >= 6.5) and math.max(0.0, extLim - 2.5) or 0.0
                        end
                    end
                end
                limit = pLim
                minDry = pMinDry
                if prof.mode ~= nil then mode = prof.mode end
            end
        end
    end
    local soilState = (d and d.soilState) or "optimal"
    local unit = (mode == "soil") and ((soilState == "frozen") and "ICE" or "SOIL") or "H2O"
    if val <= 0.1 then
        return true, 0, limit, minDry, mode, soilState, "-- " .. unit, C_TXT.dim, C_FILL.iconDim, C_FILL.btnDisabledBg
    end
    local tCol, fCol, badgeBg = C_TXT.cyan, C_FILL.cyan, C_FILL.cyanBadgeBg
    local lbl = tr("rh_oem_status_opt", "OPTIMAL")
    if mode == "soil" and soilState == "frozen" then
        tCol, fCol, badgeBg = C_TXT.ice, C_FILL.ice, C_FILL.cyanBadgeBg
        lbl = tr("rh_oem_status_frozen", "FROZEN")
    elseif mode == "soil" and val > limit + 6.0 then
        tCol, fCol, badgeBg = C_TXT.red, C_FILL.red, C_FILL.redBg
        lbl = tr("rh_oem_status_mud", "MUD")
    elseif val > limit + 4.0 then
        tCol, fCol, badgeBg = C_TXT.red, C_FILL.red, C_FILL.redBg
        lbl = tr("rh_oem_status_wet", "WET")
    elseif val > limit then
        tCol, fCol, badgeBg = C_TXT.amber, C_FILL.amber, C_FILL.amberBg
        lbl = (mode == "soil") and tr("rh_oem_status_sticky", "STICKY") or tr("rh_oem_status_damp", "DAMP")
    elseif minDry > 0 and val < minDry then
        tCol, fCol, badgeBg = C_TXT.orange, C_FILL.orange, C_FILL.amberBg
        lbl = (mode == "soil") and tr("rh_oem_status_clods", "DRY CLODS") or tr("rh_oem_status_dry", "OVER-DRY")
    end
    return true, val, limit, minDry, mode, soilState, lbl, tCol, fCol, badgeBg
end

local function formatParamPhys(machineType, param, val)
    if param == "targetEngineLoad" then
        return string.format("%d%%", val or 90)
    end
    if RH_UnitConverter and RH_UnitConverter.formatSetting then
        return RH_UnitConverter.formatSetting(param, val or 50, machineType)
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
    if not fc then return tr("rh_oem_fc_unavailable", "No forecast data") end
    if fc.status == "OPTIMAL" then
        return tr("rh_oem_fc_optimal", "Ready to harvest")
    elseif fc.status == "RAINING" then
        return tr("rh_oem_fc_raining", "Raining now")
    elseif fc.status == "RAIN_SOON" and fc.nextRainInHours then
        return string.format("%s %.1f h", tr("rh_oem_fc_rain_in", "Rain in"), fc.nextRainInHours)
    elseif fc.status == "FROZEN" then
        if fc.hoursUntilDry then
            return string.format("%s ~%02d:%02d (%.1f h)", tr("rh_probe_fc_frozen", "Frozen - wait for thaw"),
                math.floor(fc.dryAtHour or 0), math.floor(((fc.dryAtHour or 0) % 1) * 60), fc.hoursUntilDry)
        end
        return tr("rh_probe_fc_frozen", "Frozen - wait for thaw")
    elseif fc.status == "OVERDRY" then
        if fc.hoursUntilDry then
            return string.format("%s ~%02d:%02d (%.1f h)", tr("rh_probe_fc_overdry", "Over-dry - wait for dew"),
                math.floor(fc.dryAtHour or 0), math.floor(((fc.dryAtHour or 0) % 1) * 60), fc.hoursUntilDry)
        end
        return tr("rh_probe_fc_overdry", "Over-dry - wait for dew")
    elseif fc.hoursUntilDry then
        return string.format("%s ~%02d:%02d (%.1f h)", tr("rh_probe_fc_safe_at", "Optimal at"),
            math.floor(fc.dryAtHour or 0), math.floor(((fc.dryAtHour or 0) % 1) * 60), fc.hoursUntilDry)
    end
    return tr("rh_oem_status_damp", "DAMP")
end

local function computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local isCropLossDisabled = (settings and settings.enableCropLoss == false)
    local isWearLossDisabled = (settings and settings.enableWearLoss == false)
    local diffLoss = (settings and settings.difficultyLoss) or 2
    local isArcadeLoss = (diffLoss == 1)
    local envLossMult = (diffLoss == 3) and 1.35 or 1.0
    local isLossNA = (machineType == "forage" or machineType == "cotton" or isCropLossDisabled)

    local effPenalty, lossPenalty = 0, 0
    if memory and memory.currentCrop then
        effPenalty, lossPenalty = memory:checkSettingsForCrop(memory.currentCrop, harvestContext)
    end
    if settings and settings.difficultyMotor == 1 then effPenalty = 0 end
    if isCropLossDisabled or isArcadeLoss then lossPenalty = 0 end
    local effVal = math.max(0, 100.0 - math.max(0, effPenalty))
    local calibLoss = math.min(30.0, math.max(0, lossPenalty) * (isArcadeLoss and 0 or envLossMult))
    local wearLoss = 0
    local moistureLoss = 0
    local loadLoss = 0
    local slopeLoss = 0
    if not isLossNA and spec and spec.loadCalculator and gui.activeVehicle then
        if (not isWearLossDisabled) and (not isArcadeLoss) then
            wearLoss = spec.loadCalculator:calculateWearLoss(gui.activeVehicle) or 0
        end
        if (not isArcadeLoss) and spec.loadCalculator.computeMoistureLossPct then
            local liveClogRisk = (memory and memory.settingsClogRisk) or 0.0
            moistureLoss = math.min(13.5, (spec.loadCalculator:computeMoistureLossPct(
                gui.activeVehicle, calibLoss, liveClogRisk, harvestContext) or 0) * envLossMult)
        end
    end
    if not isLossNA and not isArcadeLoss then
        local lc = spec and spec.loadCalculator
        local dSpec = spec and spec.data
        local isServer = (not gui.activeVehicle) or (gui.activeVehicle.isServer ~= false)
        if isServer and lc then
            loadLoss = math.max(0, lc.baseLoss or 0)
            slopeLoss = math.max(0, lc.slopeLoss or 0)
        elseif dSpec and (dSpec.cropLoss or 0) > 0.001 then
            loadLoss = math.max(0, (dSpec.cropLoss or 0) - (calibLoss + moistureLoss + wearLoss))
        end
    end
    local envLoss = moistureLoss + slopeLoss
    local total = isLossNA and 0 or math.min(50.0, calibLoss + loadLoss + envLoss + wearLoss)
    local grade = "A"
    local gradeTxt = C_TXT.limeBright
    if total > 3.0 then
        grade = "D"; gradeTxt = C_TXT.red
    elseif total > 1.5 then
        grade = "C"; gradeTxt = C_TXT.orange
    elseif total > 0.6 then
        grade = "B"; gradeTxt = C_TXT.amber
    end
    return isLossNA, effVal, calibLoss, envLoss, wearLoss, total, grade, gradeTxt, loadLoss, slopeLoss
end

local function drawLockScreen(gui, title, desc, fScale)
    local bx, by, bw, bh = oemRect(gui, 16, 68, 770, 484)
    drawCard(gui, bx, by, bw, bh, C_FILL.cardBg, nil, 6)
    drawIconCentered(gui, "tab_upgrades", bx + bw * 0.5, by + bh * 0.62, 54, C_FILL.lime, fScale)
    drawTextAt(bx + bw * 0.5, by + bh * 0.44, 17 * fScale, title, C_TXT.white, RenderText.ALIGN_CENTER, true)
    drawTextAt(bx + bw * 0.5, by + bh * 0.36, 12 * fScale, desc, C_TXT.dim, RenderText.ALIGN_CENTER, false)
end

-- Helper for toggle button with left label and crisp right status pill (supports live override text/colors)
local function drawToggleButton(gui, x, y, w, h, label, isEnabled, isOn, cb, fScale, pillTextOvr, pillBgOvr, pillBrdOvr, pillTxtOvr)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    if not isEnabled then
        drawCard(gui, rx, ry, rw, rh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
        drawTextAt(rx + rw * 0.06, ry + (rh - 10.2 * fScale * 0.72) * 0.5, 10.2 * fScale, label, C_TXT.muted, RenderText.ALIGN_LEFT, true)
        local offLbl = pillTextOvr or "T4"
        drawTextAt(rx + rw * 0.93, ry + (rh - 9.0 * fScale * 0.72) * 0.5, 9.0 * fScale, offLbl, C_TXT.muted, RenderText.ALIGN_RIGHT, true)
        return
    end

    local hov = gui:checkHover(rx, ry, rw, rh)
    drawCard(gui, rx, ry, rw, rh, hov and C_FILL.btnHover or C_FILL.btnBg, hov and C_FILL.btnHoverBrd or C_FILL.btnBrd, 5, 1)
    drawTextAt(rx + rw * 0.06, ry + (rh - 10.2 * fScale * 0.72) * 0.5, 10.2 * fScale, label, hov and C_TXT.white or C_TXT.text, RenderText.ALIGN_LEFT, true)

    local pillW = 42
    local pillH = 18
    local px, py, pw, ph = oemRect(gui, x + w - pillW - 7, y + (h - pillH) * 0.5, pillW, pillH)
    local pBg = pillBgOvr or (isOn and C_FILL.limeDarkBg or C_FILL.trackBg)
    local pBrd = pillBrdOvr or (isOn and C_FILL.limeDarkBrd or C_FILL.cardBrd)
    local pTxtCol = pillTxtOvr or (isOn and C_TXT.limeBright or C_TXT.dim)
    local pTxt = pillTextOvr or (isOn and "ON" or "OFF")
    drawCard(gui, px, py, pw, ph, pBg, pBrd, 4, 1)
    drawTextAt(px + pw * 0.5, py + (ph - 8.4 * fScale * 0.72) * 0.5, 8.4 * fScale, pTxt, pTxtCol, RenderText.ALIGN_CENTER, true)

    registerBtn(gui, rx, ry, rw, rh, cb)
end

-- Checks if Auto-Trim is actively converging toward the strategy target (respects +-2% deadband).
local function isAutoTrimAdjusting(memory, orderedParams, harvestContext)
    if not (memory and memory.playerAutoTrim == true) then
        return false
    end
    if memory.isAutoTrimAdjusting then
        return memory:isAutoTrimAdjusting(memory.currentCrop, harvestContext)
    end
    return false
end

-- ──────────────────────────────────────────────────────────────────────────────
-- HEADER (directly on tablet_mini_chassis #191919, zero outer box/border!)
-- ──────────────────────────────────────────────────────────────────────────────
local function drawHeader(gui, packageLevel, fScale)
    local nx0, ny0, nw0, nh0 = oemRect(gui, 22, 28, 8, 16)
    if gui.uiUVs and gui.uiUVs["category_notch"] then
        gui:drawUITexture("category_notch", nx0, ny0, nw0, nh0, C_FILL.white)
    else
        drawCard(gui, nx0, ny0, nw0, nh0, C_FILL.lime, nil, 3)
    end

    local fsTitle = 13.0 * fScale
    local tx, ty, _, th = oemRect(gui, 36, 14, 180, 44)
    drawTextAt(tx, ty + (th - fsTitle * 0.72) * 0.5, fsTitle, "REALISTIC HARVESTING", C_TXT.white, RenderText.ALIGN_LEFT, true)

    local verStr = "v" .. ((RH_Api and RH_Api.VERSION) or "dev")
    local vx, vy, vw, vh = oemRect(gui, 212, 25, 96, 22)
    drawCard(gui, vx, vy, vw, vh, C_FILL.limeDarkBg, nil, 4)
    drawTextAt(vx + vw * 0.5, vy + (vh - 9.2 * fScale * 0.72) * 0.5, 9.2 * fScale, verStr, C_TXT.limeBright, RenderText.ALIGN_CENTER, true)

    local sx0, sy0, sw0, sh0 = oemRect(gui, 316, 25, 1, 22)
    gui:drawRect(sx0, sy0, sw0, sh0, C_FILL.divider)

    local vehName = (gui.activeVehicle and gui.activeVehicle.getFullName and gui.activeVehicle:getFullName()) or "COMBINE"
    local nx, ny, nw, nh = oemRect(gui, 326, 14, 166, 44)
    drawTextAt(nx, ny + (nh - 11.0 * fScale * 0.72) * 0.5, 11.0 * fScale, utf8FitText(string.upper(vehName), nw, 11.0 * fScale, true), C_TXT.text, RenderText.ALIGN_LEFT, true)

    local clockTempStr = getClockAndTempStr()
    local cx, cy, cw, ch = oemRect(gui, 496, 25, 92, 22)
    drawTextAt(cx + cw * 0.5, cy + (ch - 9.6 * fScale * 0.72) * 0.5, 9.6 * fScale, clockTempStr, C_TXT.dim, RenderText.ALIGN_CENTER, true)

    local tTxt = (packageLevel >= 4) and C_TXT.limeBright or ((packageLevel == 3) and C_TXT.cyan or ((packageLevel == 2) and C_TXT.amber or C_TXT.dim))
    local tBg = (packageLevel >= 4) and C_FILL.limeDarkBg or ((packageLevel == 3) and C_FILL.cyanBadgeBg or ((packageLevel == 2) and C_FILL.amberBg or C_FILL.btnDisabledBg))
    local txp, typ, twp, thp = oemRect(gui, 594, 25, 62, 22)
    drawCard(gui, txp, typ, twp, thp, tBg, nil, 4)
    drawTextAt(txp + twp * 0.5, typ + (thp - 9.5 * fScale * 0.72) * 0.5, 9.5 * fScale, string.format("TIER %d", packageLevel), tTxt, RenderText.ALIGN_CENTER, true)

    -- Unstretched native Classic proportions: arrows 26x22, close 37x22
    drawArrowGlyphBtn(gui, 668, 25, 26, 22, false, function()
        gui.oemTab = ((gui.oemTab or 1) - 2) % 4 + 1
    end, fScale)
    drawArrowGlyphBtn(gui, 698, 25, 26, 22, true, function()
        gui.oemTab = (gui.oemTab or 1) % 4 + 1
    end, fScale)
    drawCloseBtn(gui, 738, 25, 37, 22, function()
        gui:close()
    end, fScale)

    drawDivider(gui, 18, 58, 766)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 1: HARVEST (ЖНИВА)

local function drawStepCard(gui, x, y, w, h, p, machineType, memory, harvestContext, advDir, fScale, isThree)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    if gui:checkHover(rx, ry, rw, rh) then
        gui.hoveredParameter = p
    end
    drawCard(gui, rx, ry, rw, rh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local val = (memory and memory.currentSettings and memory.currentSettings[p]) or 50
    local pKey = RH_CombineSettingsDatabase:getParamLabel(machineType, p)
    local pLbl = tr(pKey, p)
    local physStr = formatParamPhys(machineType, p, val)
    local baseVal = getFactoryBaseValue(memory, p, harvestContext)

    local titleMaxW = rw * (advDir ~= 0 and 0.72 or 0.80)
    drawTextAt(rx + rw * 0.06, ry + rh - 20 * fScale, 10.6 * fScale, utf8FitText(pLbl, titleMaxW, 10.6 * fScale, true), C_TXT.white, RenderText.ALIGN_LEFT, true)
    if isThree then
        drawTextAt(rx + rw * 0.06, ry + rh - 36 * fScale, 9.2 * fScale, utf8FitText(getParamShortSub(machineType, p), rw * 0.88, 9.2 * fScale, false), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    end

    -- Top-right sleek rounded Advisor pill (Tier 3+) or neutral dot
    if advDir ~= 0 then
        local ax, ay, aw, ah = oemRect(gui, x + w - 30, y + 9, 20, 18)
        local isUp = (advDir > 0)
        drawCard(gui, ax, ay, aw, ah, isUp and C_FILL.cyanBadgeBg or C_FILL.amberBg, isUp and C_FILL.cyan or C_FILL.amberBrd, 4, 1)
        drawTextAt(ax + aw * 0.5, ay + (ah - 11.5 * fScale * 0.72) * 0.5, 11.5 * fScale, isUp and "+" or "-", isUp and C_TXT.cyan or C_TXT.amber, RenderText.ALIGN_CENTER, true)
    else
        local dx, dy, dw, dh = oemRect(gui, x + w - 20, y + 12, 10, 10)
        drawCard(gui, dx, dy, dw, dh, C_FILL.dotOff, nil, 5)
    end

    local iconSz = isThree and 56 or 46
    local icCenterY = isThree and (ry + rh * 0.58) or (ry + rh * 0.60)
    drawIconCentered(gui, getMechIconName(machineType, p), rx + rw * 0.5, icCenterY, iconSz, C_FILL.iconLight, fScale)
    if isThree and baseVal ~= nil then
        local bStr = tr("rh_oem_base_tick", "Base") .. ": " .. formatParamPhys(machineType, p, baseVal)
        drawTextAt(rx + rw * 0.5, ry + rh * 0.36, 9.6 * fScale, bStr, C_TXT.dim, RenderText.ALIGN_CENTER, false)
    end

    local btnY = y + h - 72
    drawStepGlyphBtn(gui, x + 10, btnY, 30, 26, false, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter(p, -1, isFast)
    end, fScale)

    local vx, vy, vw, vh = oemRect(gui, x + 44, btnY, w - 88, 26)
    drawCard(gui, vx, vy, vw, vh, C_FILL.silverBg, C_FILL.silverBrd, 4, 1)
    drawTextAt(vx + vw * 0.5, vy + (vh - 11.8 * fScale * 0.72) * 0.5, 11.8 * fScale, physStr, C_TXT.darkTxt, RenderText.ALIGN_CENTER, true)

    drawStepGlyphBtn(gui, x + w - 40, btnY, 30, 26, true, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter(p, 1, isFast)
    end, fScale)

    drawInteractiveSlider(gui, x + 14, y + h - 28, w - 28, p, val, baseVal, advDir, fScale)
end

-- Rounded mini instrument row inside Left Monitor Card (ZERO sharp squares!)
local function drawInstrumentBarRow(gui, x, y, w, h, label, valueText, ratio, fillCol, valTxtCol, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    drawCard(gui, rx, ry, rw, rh, C_FILL.trackBg, C_FILL.cardBrd, 5, 1)
    drawTextAt(rx + rw * 0.05, ry + rh * 0.50, 9.8 * fScale, label, C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx + rw * 0.95, ry + rh * 0.50, 10.2 * fScale, valueText, valTxtCol, RenderText.ALIGN_RIGHT, true)
    local bx, by, bw, bh = oemRect(gui, x + 10, y + h - 9, w - 20, 5)
    drawCapsuleBar(gui, bx, by, bw, bh, C_FILL.trackEmpty, true, true)
    local r = math.max(0.0, math.min(1.0, ratio or 0.0))
    if r > 0.01 then
        drawCapsuleBar(gui, bx, by, math.max(bh * 0.9, bw * r), bh, fillCol, true, true)
    end
end

local function getMachineWearAndFuel(vehicle)
    local combineWearPct = 0
    local cutterWearPct = 0
    local fuelLh = 0
    if not vehicle then
        return combineWearPct, cutterWearPct, fuelLh
    end
    local providerWear = RH_Api.getProviderWearAmount(vehicle)
    if providerWear ~= nil then
        combineWearPct = providerWear * 100
    elseif vehicle.getDamageAmount then
        combineWearPct = (vehicle:getDamageAmount() or 0) * 100
    end
    if vehicle.spec_cutter and vehicle.getDamageAmount then
        cutterWearPct = math.max(cutterWearPct, (vehicle:getDamageAmount() or 0) * 100)
    end
    if vehicle.getAttachedImplements then
        local impls = vehicle:getAttachedImplements()
        if impls then
            for _, impl in ipairs(impls) do
                local obj = impl and impl.object
                if obj and obj.spec_cutter and obj.getDamageAmount then
                    cutterWearPct = math.max(cutterWearPct, (obj:getDamageAmount() or 0) * 100)
                end
            end
        end
    end
    local carrier = (vehicle.getRootVehicle and vehicle:getRootVehicle()) or vehicle.rootVehicle or vehicle
    if carrier and carrier.spec_motorized and carrier.spec_motorized.lastFuelUsage and carrier.spec_motorized.lastFuelUsage > 0 then
        fuelLh = carrier.spec_motorized.lastFuelUsage
    elseif vehicle.spec_rh_Combine and vehicle.spec_rh_Combine.data and (vehicle.spec_rh_Combine.data.fuelUsageLh or 0) > 0 then
        fuelLh = vehicle.spec_rh_Combine.data.fuelUsageLh
    end
    return combineWearPct, cutterWearPct, fuelLh
end

-- Computes physical max valid fuel burn rate (L/h) from vehicle consumer specs to reject
-- engine 1-liter flush frame spikes (100,000+ L/h) in Motorized:updateConsumers.
local function getMaxValidFuelLh(carrier)
    local bestUsage = 0
    local consumers = carrier and carrier.spec_motorized and carrier.spec_motorized.consumers
    if consumers then
        for _, c in pairs(consumers) do
            if c and c.permanentConsumption and (c.usage or 0) > bestUsage then
                local ft = c.fillType
                if ft == FillType.DIESEL or ft == FillType.ELECTRICCHARGE or ft == FillType.METHANE then
                    bestUsage = c.usage
                end
            end
        end
    end
    local ratedLh = bestUsage * 3600000.0
    return math.max(450.0, ratedLh * 4.5)
end

-- Realistic ECU-style fuel readout: spike-filtered EMA rolling average + 500 ms stepped digital update (zero allocations)
local function getSmoothedFuelLh(gui, vehicle, rawFuelLh)
    local raw = math.max(0, rawFuelLh or 0)
    local now = g_time or 0
    local carrier = (vehicle and ((vehicle.getRootVehicle and vehicle:getRootVehicle()) or vehicle.rootVehicle)) or vehicle
    local maxValidLh = getMaxValidFuelLh(carrier)

    -- Reject single-frame 1-liter flush spike from Motorized:updateConsumers
    if raw > maxValidLh then
        if gui._oemFuelVeh == vehicle and gui._oemFuelSmooth ~= nil then
            gui._oemFuelLastTime = now
            return gui._oemFuelDisp or gui._oemFuelSmooth
        end
        return 0
    end

    -- Reject single-frame 0 L/h dip when AI worker has helperBuyFuel enabled on the flush frame
    local isMotorRunning = (carrier ~= nil and carrier.getIsMotorStarted ~= nil and carrier:getIsMotorStarted() == true)
        or (carrier ~= nil and carrier.spec_motorized ~= nil and MotorState ~= nil and carrier.spec_motorized.motorState == MotorState.ON)
    if raw < 0.001
        and isMotorRunning
        and gui._oemFuelVeh == vehicle and (gui._oemFuelSmooth or 0) > 1.0 then
        gui._oemFuelLastTime = now
        return gui._oemFuelDisp or gui._oemFuelSmooth
    end

    if gui._oemFuelVeh ~= vehicle
        or gui._oemFuelLastTime == nil
        or (now - gui._oemFuelLastTime) > 5000
        or now < gui._oemFuelLastTime then
        gui._oemFuelVeh = vehicle
        gui._oemFuelSmooth = raw
        gui._oemFuelDisp = raw
        gui._oemFuelLastTime = now
        gui._oemFuelDispTime = now
        return raw
    end

    local dtSec = math.max(0, math.min(1.0, (now - gui._oemFuelLastTime) / 1000.0))
    gui._oemFuelLastTime = now

    local prev = gui._oemFuelSmooth or raw
    local tau = (raw < 0.05) and 0.35 or 2.5
    local alpha = 1.0 - math.exp(-dtSec / tau)
    local smooth = prev + (raw - prev) * alpha
    if raw < 0.05 and smooth < 0.15 then
        smooth = 0.0
    end
    gui._oemFuelSmooth = smooth

    local disp = gui._oemFuelDisp
    local dispAge = now - (gui._oemFuelDispTime or now)
    if disp == nil or dispAge >= 500
        or (smooth == 0.0 and disp > 0.0)
        or (disp == 0.0 and smooth >= 0.5) then
        gui._oemFuelDisp = smooth
        gui._oemFuelDispTime = now
        return smooth
    end
    return disp
end

local function drawMiniBar(gui, x, y, w, h, ratio, fillCol)
    local bx, by, bw, bh = oemRect(gui, x, y, w, h)
    drawCapsuleBar(gui, bx, by, bw, bh, C_FILL.trackBg, true, true)
    local r = math.max(0, math.min(1, ratio or 0))
    if r > 0.005 then
        drawCapsuleBar(gui, bx, by, bw * r, bh, fillCol, true, true)
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 3: SYSTEMS (СИСТЕМИ) — Machine-authentic sub-tiles, wear & live fuel

-- Export shared helpers for RH_CombineTerminalTabs and RH_CombineTerminalSaveModal
RH_CombineTerminalView.oemRect = oemRect
RH_CombineTerminalView.drawTickMarker = drawTickMarker
RH_CombineTerminalView.drawDivider = drawDivider
RH_CombineTerminalView.getFactoryBaseValue = getFactoryBaseValue
RH_CombineTerminalView.drawIconCentered = drawIconCentered
RH_CombineTerminalView.registerBtn = registerBtn
RH_CombineTerminalView.drawOemButton = drawOemButton
RH_CombineTerminalView.drawStepGlyphBtn = drawStepGlyphBtn
RH_CombineTerminalView.drawArrowGlyphBtn = drawArrowGlyphBtn
RH_CombineTerminalView.drawInteractiveSlider = drawInteractiveSlider
RH_CombineTerminalView.getMechIconName = getMechIconName
RH_CombineTerminalView.getParamShortSub = getParamShortSub
RH_CombineTerminalView.getProcessLabel = getProcessLabel
RH_CombineTerminalView.getMoistureDisplay = getMoistureDisplay
RH_CombineTerminalView.formatParamPhys = formatParamPhys
RH_CombineTerminalView.getClockAndTempStr = getClockAndTempStr
RH_CombineTerminalView.getCropHasWindrow = getCropHasWindrow
RH_CombineTerminalView.getCachedForecast = getCachedForecast
RH_CombineTerminalView.formatForecastText = formatForecastText
RH_CombineTerminalView.computeLossSummary = computeLossSummary
RH_CombineTerminalView.drawLockScreen = drawLockScreen
RH_CombineTerminalView.drawToggleButton = drawToggleButton
RH_CombineTerminalView.isAutoTrimAdjusting = isAutoTrimAdjusting
RH_CombineTerminalView.drawStepCard = drawStepCard
RH_CombineTerminalView.drawInstrumentBarRow = drawInstrumentBarRow
RH_CombineTerminalView.getMachineWearAndFuel = getMachineWearAndFuel
RH_CombineTerminalView.getMaxValidFuelLh = getMaxValidFuelLh
RH_CombineTerminalView.getSmoothedFuelLh = getSmoothedFuelLh
RH_CombineTerminalView.drawMiniBar = drawMiniBar

-- ──────────────────────────────────────────────────────────────────────────────
-- BOTTOM 4-TAB DOCK (directly on tablet_mini_chassis #191919, zero outer box!)
-- ──────────────────────────────────────────────────────────────────────────────
local DOCK_TABS = {
    { id = 1, icon = "tab_overview",    key = "rh_oem_tab_run",      def = "HARVEST" },
    { id = 2, icon = "tab_calibration", key = "rh_oem_tab_settings", def = "SETTINGS" },
    { id = 3, icon = "tab_moisture",    key = "rh_oem_tab_systems",  def = "SYSTEMS" },
    { id = 4, icon = "tab_trip",        key = "rh_oem_tab_profiles", def = "PROFILES" },
}

local function drawDock(gui, fScale)
    drawDivider(gui, 18, 560, 766)

    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local active = gui.oemTab or 1
    local btnW = 186
    local gap = 8
    local fs = 11.0 * fScale
    local iconSzPx = 20
    local iconW = (iconSzPx * fScale) * (sh / sw)
    local iconGap = 8 / sw

    for i, tab in ipairs(DOCK_TABS) do
        local bx = 17 + (i - 1) * (btnW + gap)
        local rx, ry, rw, rh = oemRect(gui, bx, 570, btnW, 44)
        local isAct = (active == tab.id)
        local hov = gui:checkHover(rx, ry, rw, rh)
        local fill = isAct and (hov and C_FILL.limeHover or C_FILL.lime) or (hov and C_FILL.btnHover or C_FILL.btnBg)
        local brd = isAct and (hov and C_FILL.limeHover or C_FILL.lime) or (hov and C_FILL.btnHoverBrd or C_FILL.btnBrd)
        local txtFg = isAct and C_TXT.darkTxt or (hov and C_TXT.white or C_TXT.text)
        local iconFg = isAct and C_FILL.iconDark or (hov and C_FILL.white or C_FILL.iconLight)

        drawCard(gui, rx, ry, rw, rh, fill, brd, 6, 1)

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
function RH_CombineTerminalView.draw(gui, spec, memory, activeParams, machineType, packageLevel, harvestContext)
    local fScale = gui.ui.h / ART_H
    local isStrictTier = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.tierProgressionMode == 2)
    local orderedParams = orderParamsForDisplay(machineType, activeParams)

    -- 1. Native Rugged Hardware Chassis (9-slice tablet_mini_chassis from rh_atlas.dds, #191919 interior)
    local chX, chY, chW, chH = oemRect(gui, 0, 0, ART_W, ART_H)
    local _, _, cW, cH = oemRect(gui, 0, 0, 12, 12)
    if not (gui.drawChassis9Slice and gui:drawChassis9Slice(chX, chY, chW, chH, cW, cH)) then
        drawCard(gui, chX, chY, chW, chH, C_FILL.chassis, C_FILL.chassisBrd, 10, 1)
        local scX, scY, scW, scH = oemRect(gui, 6, 6, ART_W - 12, ART_H - 12)
        drawCard(gui, scX, scY, scW, scH, C_FILL.screen, C_FILL.cardBrd, 8, 1)
    end

    -- 2. Borderless Header Bar
    drawHeader(gui, packageLevel, fScale)

    -- 3. Active Page Body (suppressed while Save Profile modal is open)
    if not gui.isSaveModalOpen then
        local tab = gui.oemTab or 1
        if tab == 1 then
            RH_CombineTerminalView.drawRunTab(gui, spec, memory, orderedParams, machineType, packageLevel, harvestContext, isStrictTier, fScale)
        elseif tab == 2 then
            RH_CombineTerminalView.drawSettingsTab(gui, spec, memory, orderedParams, machineType, packageLevel, harvestContext, isStrictTier, fScale)
        elseif tab == 3 then
            RH_CombineTerminalView.drawSystemsTab(gui, spec, memory, machineType, packageLevel, isStrictTier, fScale)
        else
            RH_CombineTerminalView.drawProfilesTab(gui, memory, machineType, packageLevel, isStrictTier, fScale)
        end
    end

    -- 4. Borderless Bottom 4-Tab Dock
    drawDock(gui, fScale)

    if gui and gui._resetTextState then
        gui:_resetTextState()
    end
end

rh_log("RH [UI]: [OK] RH_CombineTerminalView (802x640 OEM) loaded")
