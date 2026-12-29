-- EN: 4-tab body renderers (Harvest, Settings, Systems, Profiles) for RH_CombineTerminalView.
-- UA: Рендерери 4 вкладок (Жнива, Налаштування, Системи, Профілі) для RH_CombineTerminalView.

local C_FILL = RH_UITheme.FILL
local C_TXT = RH_UITheme.TXT
local tr = RH_UIWidgets.tr
local utf8FitText = RH_UIWidgets.utf8FitText
local drawCard = RH_UIWidgets.drawCard
local drawCapsuleBar = RH_UIWidgets.drawCapsuleBar
local drawTextAt = RH_UIWidgets.drawTextAt

local oemRect = RH_CombineTerminalView.oemRect
local drawTickMarker = RH_CombineTerminalView.drawTickMarker
local drawDivider = RH_CombineTerminalView.drawDivider
local getFactoryBaseValue = RH_CombineTerminalView.getFactoryBaseValue
local drawIconCentered = RH_CombineTerminalView.drawIconCentered
local registerBtn = RH_CombineTerminalView.registerBtn
local drawOemButton = RH_CombineTerminalView.drawOemButton
local drawStepGlyphBtn = RH_CombineTerminalView.drawStepGlyphBtn
local drawArrowGlyphBtn = RH_CombineTerminalView.drawArrowGlyphBtn
local drawInteractiveSlider = RH_CombineTerminalView.drawInteractiveSlider
local getMechIconName = RH_CombineTerminalView.getMechIconName
local getParamShortSub = RH_CombineTerminalView.getParamShortSub
local getProcessLabel = RH_CombineTerminalView.getProcessLabel
local getMoistureDisplay = RH_CombineTerminalView.getMoistureDisplay
local formatParamPhys = RH_CombineTerminalView.formatParamPhys
local getClockAndTempStr = RH_CombineTerminalView.getClockAndTempStr
local getCropHasWindrow = RH_CombineTerminalView.getCropHasWindrow
local getCachedForecast = RH_CombineTerminalView.getCachedForecast
local formatForecastText = RH_CombineTerminalView.formatForecastText
local computeLossSummary = RH_CombineTerminalView.computeLossSummary
local drawLockScreen = RH_CombineTerminalView.drawLockScreen
local drawToggleButton = RH_CombineTerminalView.drawToggleButton
local isAutoTrimAdjusting = RH_CombineTerminalView.isAutoTrimAdjusting
local drawStepCard = RH_CombineTerminalView.drawStepCard
local drawInstrumentBarRow = RH_CombineTerminalView.drawInstrumentBarRow
local getMachineWearAndFuel = RH_CombineTerminalView.getMachineWearAndFuel
local getMaxValidFuelLh = RH_CombineTerminalView.getMaxValidFuelLh
local getSmoothedFuelLh = RH_CombineTerminalView.getSmoothedFuelLh
local drawMiniBar = RH_CombineTerminalView.drawMiniBar
local EMPTY_TABLE = {}

function RH_CombineTerminalView.drawRunTab(gui, spec, memory, orderedParams, machineType, packageLevel, harvestContext, isStrictTier, fScale)
    local hasT3 = (not isStrictTier) or (packageLevel >= 3)
    local hasT2 = (not isStrictTier) or (packageLevel >= 2)
    local d = (spec and spec.data) or EMPTY_TABLE
    local v = gui.activeVehicle
    local lc = spec and spec.loadCalculator
    local trip = spec and spec.trip

    -- Left Top Card: Field, Width, HP, Crop Selector (16, 68, 379, 86)
    local lx1, ly1, lw1, lh1 = oemRect(gui, 16, 68, 379, 86)
    drawCard(gui, lx1, ly1, lw1, lh1, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local fieldId = (trip and trip.fieldId) or 0
    local fieldLabel = (fieldId > 0) and string.format("%s #%d", tr("rh_oem_field", "Field"), fieldId) or tr("rh_oem_no_field", "Field --")
    local width = gui:getCutterWorkingWidth(v)
    local widthStr = (width > 0) and string.format("%.1fm", width) or "--"
    local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp)
        or (lc and lc.lastEffectiveHp and lc.lastEffectiveHp > 0 and lc.lastEffectiveHp)
        or (lc and lc.getEnginePowerHp and v and lc:getEnginePowerHp(v)) or 0
    local hpStr = (effHp > 0) and string.format("%.0f HP", effHp) or "--"

    drawTextAt(lx1 + lw1 * 0.045, ly1 + lh1 * 0.68, 11.5 * fScale, fieldLabel, C_TXT.limeBright, RenderText.ALIGN_LEFT, true)
    drawTextAt(lx1 + lw1 * 0.955, ly1 + lh1 * 0.68, 10.5 * fScale, widthStr .. " · " .. hpStr, C_TXT.dim, RenderText.ALIGN_RIGHT, true)

    drawTextAt(lx1 + lw1 * 0.045, ly1 + lh1 * 0.25, 10.5 * fScale, tr("rh_oem_crop", "Crop"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawArrowGlyphBtn(gui, 184, 116, 26, 22, false, function() gui:cycleCrop(-1) end, fScale)
    local cropName = (memory and memory.currentCrop) or "--"
    if RH_CombineSettingsDatabase and RH_CombineSettingsDatabase.getCropDisplayName and memory and memory.currentCrop then
        cropName = RH_CombineSettingsDatabase:getCropDisplayName(memory.currentCrop)
    end
    local cbx, cby, cbw, cbh = oemRect(gui, 214, 114, 138, 26)
    drawCard(gui, cbx, cby, cbw, cbh, C_FILL.btnBg, nil, 5)
    drawTextAt(cbx + cbw * 0.5, cby + (cbh - 11.2 * fScale * 0.72) * 0.5, 11.2 * fScale, cropName, C_TXT.white, RenderText.ALIGN_CENTER, true)
    drawArrowGlyphBtn(gui, 356, 116, 26, 22, true, function() gui:cycleCrop(1) end, fScale)

    -- Left Bottom Card: Pure Read-Only Settings Snapshot + Residue Strip (16, 164, 379, 388)
    local lx2, ly2, lw2, lh2 = oemRect(gui, 16, 164, 379, 388)
    drawCard(gui, lx2, ly2, lw2, lh2, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    drawTextAt(lx2 + lw2 * 0.045, ly2 + lh2 * 0.918, 10.2 * fScale, string.upper(tr("rh_oem_quick_settings", "CURRENT SETTINGS")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    do
        local ex, ey, ew, eh = oemRect(gui, 302, 173, 80, 22)
        local hov = gui:checkHover(ex, ey, ew, eh)
        if hov then
            drawCard(gui, ex, ey, ew, eh, C_FILL.hoverPillBg, nil, 4)
        end
        drawTextAt(ex + ew * 0.5, ey + (eh - 10.2 * fScale * 0.72) * 0.5, 10.2 * fScale, tr("rh_oem_edit", "Edit >"), hov and C_TXT.white or C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
        registerBtn(gui, ex, ey, ew, eh, function() gui.oemTab = 2 end)
    end

    local divx, divy, divw, divh = oemRect(gui, 28, 203, 355, 1)
    gui:drawRect(divx, divy, divw, divh, C_FILL.divider)

    local nParams = #orderedParams
    local rowStep = (nParams <= 3) and 82 or 52
    local rowStart = (nParams <= 3) and 220 or 216
    local showAdvisorTab1 = ((not isStrictTier) or (packageLevel >= 3)) and (memory ~= nil and memory.computeAdvisorHints ~= nil)
    local advTab1 = showAdvisorTab1 and memory:computeAdvisorHints(memory.currentCrop, harvestContext) or nil

    for idx, p in ipairs(orderedParams) do
        local ryTop = rowStart + (idx - 1) * rowStep
        local val = (memory and memory.currentSettings and memory.currentSettings[p]) or 50
        local pKey = RH_CombineSettingsDatabase:getParamLabel(machineType, p)
        local pLbl = tr(pKey, p)
        local physStr = formatParamPhys(machineType, p, val)
        local advDir = (advTab1 and advTab1.dirs and advTab1.dirs[p]) or 0

        -- Pure read-only telemetry row (NO hover highlight, NO click action)
        local rowH = (nParams <= 3) and 64 or 42
        local rx, ry, rw, rh = oemRect(gui, 26, ryTop, 359, rowH)

        drawIconCentered(gui, getMechIconName(machineType, p), rx + (20 / 359) * rw, ry + rh * 0.5, 22, C_FILL.iconLight, fScale)
        if nParams <= 3 then
            drawTextAt(rx + (44 / 359) * rw, ry + rh * 0.56, 11.5 * fScale, pLbl, C_TXT.white, RenderText.ALIGN_LEFT, true)
            local subTxt = getParamShortSub(machineType, p)
            drawTextAt(rx + (44 / 359) * rw, ry + rh * 0.22, 9.5 * fScale, subTxt, C_TXT.dim, RenderText.ALIGN_LEFT, false)
        else
            drawTextAt(rx + (44 / 359) * rw, ry + (rh - 11.0 * fScale * 0.72) * 0.5, 11.0 * fScale, pLbl, C_TXT.text, RenderText.ALIGN_LEFT, true)
        end

        local pbx, pby, pbw, pbh = oemRect(gui, 264, ryTop + ((nParams <= 3) and 20 or 9), 90, 24)
        drawCard(gui, pbx, pby, pbw, pbh, C_FILL.silverBg, C_FILL.silverBrd, 4, 1)
        drawTextAt(pbx + pbw * 0.5, pby + (pbh - 11.8 * fScale * 0.72) * 0.5, 11.8 * fScale, physStr, C_TXT.darkTxt, RenderText.ALIGN_CENTER, true)

        if advDir ~= 0 then
            local ax, ay, aw, ah = oemRect(gui, 361, ryTop + ((nParams <= 3) and 23 or 12), 18, 18)
            drawCard(gui, ax, ay, aw, ah, (advDir > 0) and C_FILL.cyanBadgeBg or C_FILL.amberBg, (advDir > 0) and C_FILL.cyan or C_FILL.amberBrd, 4, 1)
            drawTextAt(ax + aw * 0.5, ay + (ah - 11.5 * fScale * 0.72) * 0.5, 11.5 * fScale, (advDir > 0) and "+" or "-", (advDir > 0) and C_TXT.cyan or C_TXT.amber, RenderText.ALIGN_CENTER, true)
        else
            local dx, dy, dw, dh = oemRect(gui, 365, ryTop + ((nParams <= 3) and 27 or 16), 10, 10)
            drawCard(gui, dx, dy, dw, dh, showAdvisorTab1 and C_FILL.lime or C_FILL.dotOff, nil, 5)
        end
    end

    -- Bottom residue / mode strip
    local sdivx, sdivy, sdivw, sdivh = oemRect(gui, 28, 492, 355, 1)
    gui:drawRect(sdivx, sdivy, sdivw, sdivh, C_FILL.divider)
    local scx, scy, scw, sch = oemRect(gui, 28, 504, 355, 36)
    drawIconCentered(gui, (machineType == "grain") and "mech_chopper" or "tab_special", scx + (14 / 355) * scw, scy + sch * 0.5, 20, C_FILL.iconLight, fScale)

    if machineType == "grain" then
        drawTextAt(scx + (32 / 355) * scw, scy + (sch - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, tr("rh_oem_straw", "Residue"), C_TXT.dim, RenderText.ALIGN_LEFT, true)
        local hasWindrow = getCropHasWindrow(memory, spec)
        local sc = v and v.spec_combine
        local isSwath = sc and (sc.isSwathActive == true)
        local chopHp = (d.chopperPowerHp and d.chopperPowerHp > 0 and d.chopperPowerHp) or (lc and lc.lastPowerChopper) or 0
        if hasWindrow and v and v.setIsSwathActive then
            local btnLbl = isSwath and tr("rh_oem_windrow", "WINDROW (0 HP)")
                or string.format("%s (+%.0f HP)", tr("rh_oem_chopper", "CHOPPER"), chopHp)
            drawOemButton(gui, 198, 507, 184, 30, btnLbl, function()
                if gui.activeVehicle and gui.activeVehicle.setIsSwathActive then
                    gui.activeVehicle:setIsSwathActive(not (gui.activeVehicle.spec_combine and gui.activeVehicle.spec_combine.isSwathActive), false)
                end
            end, C_FILL.btnBg, C_FILL.btnBrd, isSwath and C_TXT.text or C_TXT.limeBright, 10.0, fScale,
                isSwath and C_FILL.btnHover or C_FILL.limeDarkHover, isSwath and C_FILL.btnHoverBrd or C_FILL.limeDarkBrd, C_TXT.white)
        else
            -- Non-windrow crop (e.g., buckwheat, corn, canola): flat read-only readout, NOT a button
            local bx, by, bw, bh = oemRect(gui, 198, 507, 184, 30)
            drawCard(gui, bx, by, bw, bh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
            local badgeLbl = string.format("%s (+%.0f HP)", tr("rh_oem_chopper", "CHOPPER"), chopHp)
            drawTextAt(bx + bw * 0.5, by + (bh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, badgeLbl, C_TXT.dim, RenderText.ALIGN_CENTER, true)
        end
    else
        drawTextAt(scx + (32 / 355) * scw, scy + (sch - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, getProcessLabel(machineType), C_TXT.dim, RenderText.ALIGN_LEFT, true)
        local _, mVal, _, _, _, _, mLbl, mTxtCol, _, mBadgeBg = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
        local bx, by, bw, bh = oemRect(gui, 198, 507, 184, 30)
        drawCard(gui, bx, by, bw, bh, mBadgeBg, nil, 5)
        local badgeTxt = (hasT3 and mVal > 0.1) and string.format("%s · %.1f%%", mLbl, mVal) or mLbl
        drawTextAt(bx + bw * 0.5, by + (bh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, badgeTxt, mTxtCol, RenderText.ALIGN_CENTER, true)
    end

    -- Right Top Card: Engine Load + Limit/Vanilla + Borderless Load Bar + 3 Sub-metrics (407, 68, 379, 164)
    local rx1, ry1, rw1, rh1 = oemRect(gui, 407, 68, 379, 164)
    drawCard(gui, rx1, ry1, rw1, rh1, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local loadVal = (d.load) or (lc and lc.getEngineLoad and lc:getEngineLoad()) or 0
    local loadTxtCol = (loadVal >= 98) and C_TXT.red or ((loadVal >= 90) and C_TXT.amber or C_TXT.limeBright)
    local loadFillCol = (loadVal >= 98) and C_FILL.red or ((loadVal >= 90) and C_FILL.amber or C_FILL.lime)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.80, 10.0 * fScale, string.upper(tr("rh_ui_card_engine_load", "ENGINE LOAD")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.48, 36.0 * fScale, string.format("%.0f%%", loadVal), loadTxtCol, RenderText.ALIGN_LEFT, true)

    local recSpd = (d.recommendedSpeed and d.recommendedSpeed > 0 and d.recommendedSpeed) or (lc and lc.speedLimit) or 0
    local vanSpd = (lc and ((lc.vanillaWorkingSpeed and lc.vanillaWorkingSpeed > 0 and lc.vanillaWorkingSpeed) or (lc.genuineSpeedLimit and lc.genuineSpeedLimit > 0 and lc.genuineSpeedLimit))) or 0
    if vanSpd <= 0 and lc and lc.getAttachedHeaderInfo and v then
        local _, hSpd = lc:getAttachedHeaderInfo(v)
        vanSpd = hSpd or 0
    end
    if vanSpd <= 0 then vanSpd = 10.0 end
    drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.80, 10.0 * fScale, tr("rh_oem_speed_limit", "Speed / Max"), C_TXT.dim, RenderText.ALIGN_RIGHT, false)
    local spdStr = (recSpd > 0 and recSpd < 100) and string.format("%.1f / %.0f", recSpd, vanSpd) or string.format("%.0f / %.0f", vanSpd, vanSpd)
    drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.54, 19.0 * fScale, spdStr, C_TXT.white, RenderText.ALIGN_RIGHT, true)

    local lbx, lby, lbw, lbh = oemRect(gui, 424, 158, 345, 10)
    drawCapsuleBar(gui, lbx, lby, lbw, lbh, C_FILL.trackEmpty, true, true)
    local loadFillRatio = math.max(0, math.min(1, loadVal / 100))
    if loadFillRatio > 0.005 then
        drawCapsuleBar(gui, lbx, lby, lbw * loadFillRatio, lbh, loadFillCol, true, true)
    end

    local sdiv2x, sdiv2y, sdiv2w, sdiv2h = oemRect(gui, 424, 180, 345, 1)
    gui:drawRect(sdiv2x, sdiv2y, sdiv2w, sdiv2h, C_FILL.divider)

    local isLossNA, effVal, _, _, _, totalLoss, grade, gradeTxt = computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local yieldStr = hasT3 and string.format("%.1f t/ha", d.yield or 0) or "-- [T3]"
    local flowStr = hasT3 and string.format("%.0f t/h", d.tonPerHour or 0) or "-- [T3]"
    if RH_UnitConverter and hasT3 then
        local unitSys = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.unitSystem) or 1
        local yv, ys = RH_UnitConverter.convertYield(d.yield or 0, unitSys, spec and spec.lastFruitType)
        local pv, ps = RH_UnitConverter.convertProductivity(d.tonPerHour or 0, unitSys, spec and spec.lastFruitType, d.litersPerHour)
        yieldStr = string.format("%.1f %s", yv or 0, ys or "t/ha")
        flowStr = string.format("%.0f %s", pv or 0, ps or "t/h")
    end

    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rh_hud_hdr_yield", "YIELD"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.07, 13.0 * fScale, yieldStr, hasT3 and C_TXT.limeBright or C_TXT.dim, RenderText.ALIGN_LEFT, true)

    drawTextAt(rx1 + rw1 * 0.37, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rh_hud_hdr_throughput", "FLOW"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(rx1 + rw1 * 0.37, ry1 + rh1 * 0.07, 13.0 * fScale, flowStr, hasT3 and C_TXT.white or C_TXT.dim, RenderText.ALIGN_LEFT, true)

    if isLossNA then
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rh_oem_speed_eff", "SPEED EFF."), C_TXT.dim, RenderText.ALIGN_RIGHT, false)
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.07, 13.0 * fScale, string.format("%.1f%%", effVal), C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)
    else
        local lossDisp = hasT2 and string.format("%.1f%% [%s]", totalLoss, grade) or "-- [T2]"
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rh_hud_hdr_loss", "LOSS"), C_TXT.dim, RenderText.ALIGN_RIGHT, false)
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.07, 13.0 * fScale, lossDisp, hasT2 and gradeTxt or C_TXT.dim, RenderText.ALIGN_RIGHT, true)
    end

    -- Right Bottom Card: Controls (407, 242, 379, 310)
    local rx2, ry2, rw2, rh2 = oemRect(gui, 407, 242, 379, 310)
    drawCard(gui, rx2, ry2, rw2, rh2, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local curTarget = (memory and memory.currentSettings and memory.currentSettings.targetEngineLoad) or 90
    local tlHitX, tlHitY, tlHitW, tlHitH = oemRect(gui, 419, 272, 355, 34)
    if gui:checkHover(tlHitX, tlHitY, tlHitW, tlHitH) then
        gui.hoveredParameter = "targetEngineLoad"
    end
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.91, 10.5 * fScale, tr("rh_target_load", "Target Engine Load"), C_TXT.text, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx2 + rw2 * 0.955, ry2 + rh2 * 0.91, 13.0 * fScale, string.format("%d%%", curTarget), C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)

    drawStepGlyphBtn(gui, 422, 276, 30, 24, false, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter("targetEngineLoad", -1, isFast)
    end, fScale)
    drawInteractiveSlider(gui, 462, 283, 268, "targetEngineLoad", curTarget, nil, 0, fScale)
    drawStepGlyphBtn(gui, 740, 276, 30, 24, true, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter("targetEngineLoad", 1, isFast)
    end, fScale)

    -- Honest Tier 4 toggles w/ live active-state pills (TRIM / -X% / disabled when clogging OFF)
    local isT4 = (packageLevel >= 4)
    local trimOn = isT4 and memory and memory.playerAutoTrim == true
    local trimActive = trimOn and isAutoTrimAdjusting(memory, orderedParams, harvestContext)
    local clogLvl = (d.clogLevel) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogLevel) or 0
    local clogState = (d.clogState) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogState) or 0
    local rhSettings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local cloggingEnabled = (rhSettings == nil) or ((rhSettings.cloggingMode or 2) > 1)
    local slugOn = isT4 and cloggingEnabled and memory ~= nil and memory.antiSlugEnabled == true
    local antiActive, _, _, antiReliefPct = false, 0, 1, 0
    if slugOn and lc and lc.getAntiSlugRelief then
        antiActive, _, _, antiReliefPct = lc:getAntiSlugRelief(gui.activeVehicle)
    end

    drawToggleButton(gui, 422, 308, 170, 28, tr("rh_ui_auto_trim_label", "Auto-Trim"), isT4, trimOn, function()
        if memory and memory.requestSetPlayerAutoTrim then
            memory:requestSetPlayerAutoTrim(not (memory.playerAutoTrim == true))
        end
    end, fScale,
        trimActive and "TRIM" or (trimOn and "OK" or nil),
        trimActive and C_FILL.amberBg or nil,
        trimActive and C_FILL.amberBrd or nil,
        trimActive and C_TXT.amber or nil)

    drawToggleButton(gui, 600, 308, 170, 28, tr("rh_ui_anti_slug_label", "Anti-Slug"), isT4 and cloggingEnabled, slugOn, function()
        if memory and memory.requestSetAntiSlug then
            memory:requestSetAntiSlug(not (memory.antiSlugEnabled == true))
        end
    end, fScale,
        (not cloggingEnabled and isT4) and "OFF" or (antiActive and string.format("-%d%%", antiReliefPct) or nil),
        antiActive and C_FILL.amberBg or nil,
        antiActive and C_FILL.amberBrd or nil,
        antiActive and C_TXT.amber or nil)

    -- Tier 4 Harvest Strategy 3-way selector (y = 342, h = 24)
    if isT4 then
        local curStrat = (memory and memory.harvestStrategy) or 1
        local stratLbls = {
            tr("rh_strategy_balanced", "Balanced"),
            tr("rh_strategy_purity", "Quality"),
            tr("rh_strategy_throughput", "Max Output"),
        }
        for sIdx = 1, 3 do
            local sx = 422 + (sIdx - 1) * 118
            local isSel = (curStrat == sIdx)
            local _, _, btnWNorm = oemRect(gui, sx, 342, 102, 24)
            local lbl = utf8FitText(stratLbls[sIdx], btnWNorm, 9.2 * fScale, true)
            drawOemButton(gui, sx, 342, 112, 24, lbl, function()
                if memory and memory.requestSetHarvestStrategy then
                    memory:requestSetHarvestStrategy(sIdx)
                end
            end,
                isSel and C_FILL.limeDarkBg or C_FILL.btnBg,
                isSel and C_FILL.limeDarkBrd or C_FILL.btnBrd,
                isSel and C_TXT.limeBright or C_TXT.dim,
                9.2, fScale,
                isSel and C_FILL.limeDarkHover or C_FILL.btnHover,
                isSel and C_FILL.limeDarkBrd or C_FILL.btnHoverBrd,
                C_TXT.white, 4)
        end
    else
        local sx, sy, sw, sh = oemRect(gui, 422, 342, 348, 24)
        drawCard(gui, sx, sy, sw, sh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 4, 1)
        drawTextAt(sx + sw * 0.5, sy + (sh - 9.0 * fScale * 0.72) * 0.5, 9.0 * fScale,
            tr("rh_strategy_label", "Strategy") .. " · [T4]", C_TXT.muted, RenderText.ALIGN_CENTER, true)
    end

    -- Clogging section
    local cdivx, cdivy, cdivw, cdivh = oemRect(gui, 422, 374, 348, 1)
    gui:drawRect(cdivx, cdivy, cdivw, cdivh, C_FILL.divider)

    local clogTxtCol = (clogLvl >= 65) and C_TXT.red or ((clogLvl >= 35) and C_TXT.amber or C_TXT.limeBright)
    local clogFillCol = (clogLvl >= 65) and C_FILL.red or ((clogLvl >= 35) and C_FILL.amber or C_FILL.lime)
    local clogTitle = string.upper(tr("rh_oem_clogging", "CLOGGING"))
    if antiActive and antiReliefPct > 0 then
        clogTitle = string.format("%s · ANTI-SLUG -%d%%", clogTitle, antiReliefPct)
    elseif clogLvl >= 35 and d.clogCause and RH_CloggingSystem and RH_CloggingSystem.getCauseText then
        local causeStr = RH_CloggingSystem.getCauseText(d.clogCause)
        if causeStr and causeStr ~= "" then
            clogTitle = clogTitle .. " · " .. causeStr
        end
    end
    clogTitle = utf8FitText(clogTitle, rw2 * 0.78, 10.0 * fScale, true)
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.50, 10.0 * fScale, clogTitle, antiActive and C_TXT.amber or C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx2 + rw2 * 0.955, ry2 + rh2 * 0.50, 11.5 * fScale, string.format("%.0f%%", clogLvl), clogTxtCol, RenderText.ALIGN_RIGHT, true)

    local cbx2, cby2, cbw2, cbh2 = oemRect(gui, 422, 410, 348, 10)
    drawCapsuleBar(gui, cbx2, cby2, cbw2, cbh2, C_FILL.trackEmpty, true, true)
    if clogLvl > 0.5 then
        drawCapsuleBar(gui, cbx2, cby2, cbw2 * math.min(1, clogLvl / 100), cbh2, clogFillCol, true, true)
    end

    local clogMode = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.cloggingMode) or 2
    local canReverse = (clogLvl > 0.5) and (clogState < 3 or clogMode ~= 3)
    local isReversing = d.isClogReversing == true
    local revLbl = isReversing and tr("rh_oem_reversing", "REVERSING...") or tr("rh_oem_reverse_btn", "Reverse Clear (RShift+B)")
    if canReverse then
        local isWarn = (clogLvl >= 35)
        drawOemButton(gui, 422, 432, 348, 34, revLbl, function()
            if not gui.activeVehicle or not RH_ClogActionEvent then return end
            local canRev = (RH_Combine and RH_Combine.canReverseFeederMotion and RH_Combine.canReverseFeederMotion(gui.activeVehicle))
                or (((gui.activeVehicle.getLastSpeed and gui.activeVehicle:getLastSpeed()) or 0) < 1.2)
            if not canRev then return end
            local ev = RH_ClogActionEvent.new(gui.activeVehicle, RH_ClogActionEvent.ACTION_SET_REVERSING, not isReversing)
            if g_server then
                ev:run(nil)
            elseif g_client and g_client:getServerConnection() then
                g_client:getServerConnection():sendEvent(ev)
            end
        end, isWarn and C_FILL.amberBg or C_FILL.btnBg, isWarn and C_FILL.amberBrd or C_FILL.btnBrd, isWarn and C_TXT.amber or C_TXT.text, 10.5, fScale,
            isWarn and C_FILL.amberHover or C_FILL.btnHover, isWarn and C_FILL.amber or C_FILL.btnHoverBrd, C_TXT.white)
    else
        -- Flat disabled non-clickable box when feeder is clean or completely jammed
        local rvx, rvy, rvw, rvh = oemRect(gui, 422, 432, 348, 34)
        drawCard(gui, rvx, rvy, rvw, rvh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
        drawTextAt(rvx + rvw * 0.5, rvy + (rvh - 10.2 * fScale * 0.72) * 0.5, 10.2 * fScale, revLbl, C_TXT.muted, RenderText.ALIGN_CENTER, true)
    end

    -- Bottom Tank/Field + neutral dark RShift+J button (brightens olive on hover)
    local tdivx, tdivy, tdivw, tdivh = oemRect(gui, 422, 492, 348, 1)
    gui:drawRect(tdivx, tdivy, tdivw, tdivh, C_FILL.divider)

    local tankStr
    if machineType == "forage" then
        tankStr = tr("rh_oem_trailer_direct", "Direct trailer discharge")
    else
        local fillIdx = (v and v.spec_combine and v.spec_combine.fillUnitIndex) or 1
        local cap = (v and v.getFillUnitCapacity and v:getFillUnitCapacity(fillIdx)) or 0
        local lvl = (v and v.getFillUnitFillLevel and v:getFillUnitFillLevel(fillIdx)) or 0
        if cap > 0 then
            local pct = math.floor((lvl / cap) * 100 + 0.5)
            local lbl = (machineType == "cotton") and tr("rh_oem_bale", "Bale") or tr("rh_oem_tank", "Tank")
            tankStr = string.format("%s %d%%", lbl, pct)
        else
            tankStr = tr("rh_oem_tank_na", "No hopper")
        end
    end
    local areaHa = (trip and trip.harvestedAreaHa) or 0
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.09, 10.5 * fScale, string.format("%s · %.2f ha", tankStr, areaHa), C_TXT.text, RenderText.ALIGN_LEFT, true)

    drawOemButton(gui, 680, 506, 90, 30, "RShift+J", function()
        if g_realisticHarvestManager and g_realisticHarvestManager.showHarvestHistoryGUI then
            gui:close()
            g_realisticHarvestManager:showHarvestHistoryGUI(gui.activeVehicle)
        end
    end, C_FILL.btnBg, C_FILL.btnBrd, C_TXT.limeBright, 10.2, fScale, C_FILL.limeDarkHover, C_FILL.limeDarkBrd, C_TXT.white)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 2: SETTINGS (НАЛАШТ.)
-- ──────────────────────────────────────────────────────────────────────────────

function RH_CombineTerminalView.drawSettingsTab(gui, spec, memory, orderedParams, machineType, packageLevel, harvestContext, isStrictTier, fScale)
    local hasT2 = (not isStrictTier) or (packageLevel >= 2)
    local hasT3 = (not isStrictTier) or (packageLevel >= 3)
    local isT4 = (packageLevel >= 4)
    local adv = (hasT3 and memory and memory.computeAdvisorHints) and memory:computeAdvisorHints(memory.currentCrop, harvestContext) or nil

    local _, mVal, _, _, _, _, mLbl, mTxtCol, mFillCol = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
    local _, tempC = getClockAndTempStr()
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local dewPct = math.floor(((spec and spec.data and spec.data.strawWetnessRatio) or (mSys and mSys.strawWetness) or 0) * 100 + 0.5)

    -- Top 3 Condition Pills (y = 68, h = 38)
    local p1x, p1y, p1w, p1h = oemRect(gui, 16, 68, 250, 38)
    drawCard(gui, p1x, p1y, p1w, p1h, C_FILL.cardBg, C_FILL.cardBrd, 5, 1)
    local presetStr = (memory and memory.currentProfile and memory.currentProfile ~= "") and memory.currentProfile
        or ((memory and memory.hasManualTuning) and tr("rh_oem_preset_custom", "Manual") or tr("rh_oem_preset_factory", "Factory"))
    drawTextAt(p1x + p1w * 0.05, p1y + (p1h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, utf8FitText(presetStr, p1w * 0.62, 10.5 * fScale, true), C_TXT.white, RenderText.ALIGN_LEFT, true)
    do
        local cx1, cy1, cw1, ch1 = oemRect(gui, 188, 76, 70, 22)
        local hov = gui:checkHover(cx1, cy1, cw1, ch1)
        if hov then
            drawCard(gui, cx1, cy1, cw1, ch1, C_FILL.hoverPillBg, nil, 4)
        end
        drawTextAt(cx1 + cw1 * 0.5, cy1 + (ch1 - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, tr("rh_oem_change", "Change"), hov and C_TXT.white or C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
        registerBtn(gui, cx1, cy1, cw1, ch1, function() gui.oemTab = 4 end)
    end

    local p2x, p2y, p2w, p2h = oemRect(gui, 276, 68, 250, 38)
    drawCard(gui, p2x, p2y, p2w, p2h, C_FILL.cardBg, C_FILL.cardBrd, 5, 1)
    local c2Txt = (mVal > 0.1) and string.format("%s · %.1f%%", mLbl, mVal) or mLbl
    drawIconCentered(gui, "moisture", p2x + (20 / 250) * p2w, p2y + p2h * 0.5, 18, mFillCol, fScale)
    drawTextAt(p2x + (36 / 250) * p2w, p2y + (p2h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, utf8FitText(c2Txt, p2w * 0.80, 10.5 * fScale, true), mTxtCol, RenderText.ALIGN_LEFT, true)

    local p3x, p3y, p3w, p3h = oemRect(gui, 536, 68, 250, 38)
    drawCard(gui, p3x, p3y, p3w, p3h, C_FILL.cardBg, C_FILL.cardBrd, 5, 1)
    local sign = (tempC > 0) and "+" or ""
    local c3Txt = string.format("%s %d%% · %s%.0f°C", tr("rh_oem_dew", "Dew"), dewPct, sign, tempC)
    drawIconCentered(gui, "tab_moisture", p3x + (20 / 250) * p3w, p3y + p3h * 0.5, 18, C_FILL.lime, fScale)
    drawTextAt(p3x + (36 / 250) * p3w, p3y + (p3h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, c3Txt, C_TXT.white, RenderText.ALIGN_LEFT, true)

    -- Left Instrument Monitor Card (16, 116, 246, 436) — rounded cards & capsule bars only
    local mx, my, mw, mh = oemRect(gui, 16, 116, 246, 436)
    drawCard(gui, mx, my, mw, mh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local dSpec = (spec and spec.data) or {}
    local isLossNA, effVal, calibLoss, envLoss, wearLoss, totalLoss, _, gradeTxt, loadLoss, slopeLoss = computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local monTitle = isLossNA and tr("rh_oem_monitor_work", "Work Monitor") or tr("rh_oem_monitor_loss", "Loss Monitor")
    drawTextAt(mx + mw * 0.5, my + mh * 0.935, 10.2 * fScale, string.upper(monTitle), C_TXT.dim, RenderText.ALIGN_CENTER, true)

    if isLossNA then
        drawTextAt(mx + mw * 0.5, my + mh * 0.835, 32.0 * fScale, string.format("%.0f%%", effVal), C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
        drawTextAt(mx + mw * 0.5, my + mh * 0.772, 9.6 * fScale, tr("rh_oem_speed_eff", "Throughput Eff."), C_TXT.dim, RenderText.ALIGN_CENTER, false)
    elseif not hasT2 then
        drawTextAt(mx + mw * 0.5, my + mh * 0.835, 24.0 * fScale, "-- [T2]", C_TXT.dim, RenderText.ALIGN_CENTER, true)
        drawTextAt(mx + mw * 0.5, my + mh * 0.772, 9.4 * fScale, tr("rh_oem_req_t2", "Requires Tier 2"), C_TXT.dim, RenderText.ALIGN_CENTER, false)
    else
        drawTextAt(mx + mw * 0.5, my + mh * 0.835, 32.0 * fScale, string.format("%.1f%%", totalLoss), gradeTxt, RenderText.ALIGN_CENTER, true)
        local brk
        local brkFont = 9.4 * fScale
        if (loadLoss or 0) >= 0.05 then
            if (wearLoss or 0) >= 0.05 then
                brkFont = 8.5 * fScale
                brk = string.format("%s %.1f · %s %.1f · %s %.1f · %s %.1f",
                    tr("rh_oem_lbl_cal", "Cal"), calibLoss,
                    tr("rh_oem_lbl_load", "Load"), loadLoss,
                    tr("rh_oem_lbl_env", "Env"), envLoss,
                    tr("rh_oem_lbl_wear", "Wear"), wearLoss)
            else
                brkFont = 9.2 * fScale
                brk = string.format("%s %.1f · %s %.1f · %s %.1f",
                    tr("rh_oem_lbl_cal", "Cal"), calibLoss,
                    tr("rh_oem_lbl_load", "Load"), loadLoss,
                    tr("rh_oem_lbl_env", "Env"), envLoss)
            end
        else
            brk = string.format("%s %.1f · %s %.1f · %s %.1f",
                tr("rh_oem_lbl_cal", "Cal"), calibLoss, tr("rh_oem_lbl_env", "Env"), envLoss, tr("rh_oem_lbl_wear", "Wear"), wearLoss)
        end
        drawTextAt(mx + mw * 0.5, my + mh * 0.772, brkFont, utf8FitText(brk, mw * 0.92, brkFont, false), C_TXT.dim, RenderText.ALIGN_CENTER, false)
    end

    -- 3 Rounded Capsule Monitor Bars (SEP / CLN / TAILINGS or EFF.)
    local sepVal = (not isLossNA) and ((memory and memory.sepLossPct) or dSpec.sepLossPct or 0.0) or 0.0
    local clnVal = (not isLossNA) and ((memory and memory.clnLossPct) or dSpec.clnLossPct or 0.0) or 0.0
    if not isLossNA then
        sepVal = sepVal + (loadLoss or 0) * 0.65 + (slopeLoss or 0) * 0.30
        clnVal = clnVal + (loadLoss or 0) * 0.35 + (slopeLoss or 0) * 0.70
    end
    local tailVal = (dSpec.tailingsRatio) or (memory and memory.tailingsRatio) or 0.0

    local function lossColor(v)
        if v >= 1.5 then return C_FILL.red, C_TXT.red
        elseif v >= 0.45 then return C_FILL.amber, C_TXT.amber
        end
        return C_FILL.lime, C_TXT.limeBright
    end
    local sepFill, sepTxt = lossColor(sepVal)
    local clnFill, clnTxt = lossColor(clnVal)
    local tailFill = (tailVal >= 58) and C_FILL.red or ((tailVal >= 28) and C_FILL.amber or C_FILL.lime)
    local tailTxt = (tailVal >= 58) and C_TXT.red or ((tailVal >= 28) and C_TXT.amber or C_TXT.limeBright)

    local sepLbl = tr("rh_oem_sep_label", "Separation")
    local clnLbl = tr("rh_oem_cln_label", "Cleaning")
    local tailLbl = tr("rh_quality_tailings_short", "Tailings")
    local effLbl = tr("rh_oem_speed_eff", "Throughput Eff.")

    if hasT2 then
        drawInstrumentBarRow(gui, 28, 230, 222, 32, sepLbl, string.format("%.2f%%", sepVal), sepVal / 3.0, sepFill, sepTxt, fScale)
        drawInstrumentBarRow(gui, 28, 268, 222, 32, clnLbl, string.format("%.2f%%", clnVal), clnVal / 3.0, clnFill, clnTxt, fScale)
        if machineType == "grain" then
            drawInstrumentBarRow(gui, 28, 306, 222, 32, tailLbl,
                string.format("%.0f%%", tailVal), tailVal / 100.0, tailFill, tailTxt, fScale)
        else
            drawInstrumentBarRow(gui, 28, 306, 222, 32, effLbl,
                string.format("%.0f%%", effVal), effVal / 100.0, C_FILL.lime, C_TXT.limeBright, fScale)
        end
    else
        drawInstrumentBarRow(gui, 28, 230, 222, 32, sepLbl, "-- [T2]", 0.0, C_FILL.dotOff, C_TXT.dim, fScale)
        drawInstrumentBarRow(gui, 28, 268, 222, 32, clnLbl, "-- [T2]", 0.0, C_FILL.dotOff, C_TXT.dim, fScale)
        if machineType == "grain" then
            drawInstrumentBarRow(gui, 28, 306, 222, 32, tailLbl, "-- [T2]", 0.0, C_FILL.dotOff, C_TXT.dim, fScale)
        else
            drawInstrumentBarRow(gui, 28, 306, 222, 32, effLbl, "-- [T2]", 0.0, C_FILL.dotOff, C_TXT.dim, fScale)
        end
    end

    -- Rounded Bunker Quality Card (y = 344, h = 62) — stays visible when idle on grain/supported crops
    local rhSets = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local qMode = (rhSets and rhSets.grainQualityMode) or 3
    local qSupported = (dSpec.hasQualitySupport == true) or (machineType == "grain")
        or (RH_GrainQualityManager and RH_GrainQualityManager.isCropQualitySupported and memory and memory.currentCrop and RH_GrainQualityManager.isCropQualitySupported(memory.currentCrop))
    if qMode > 1 and qSupported then
        local qx, qy, qw, qh = oemRect(gui, 28, 344, 222, 62)
        if not hasT2 then
            drawCard(gui, qx, qy, qw, qh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
            drawTextAt(qx + qw * 0.5, qy + (qh - 9.6 * fScale * 0.72) * 0.5, 9.6 * fScale,
                string.upper(tr("rh_quality_grade_title", "QUALITY")) .. " · -- [T2]", C_TXT.dim, RenderText.ALIGN_CENTER, true)
        else
            drawCard(gui, qx, qy, qw, qh, C_FILL.cardInner, C_FILL.cardBrd, 5, 1)
            local hasBunker = (RH_Combine and RH_Combine.hasBunkerCrop and gui.activeVehicle and RH_Combine.hasBunkerCrop(gui.activeVehicle)) == true
            local useBunker = hasBunker and ((dSpec.grainGrade or 0) >= 1)
            local impVal = useBunker and (dSpec.impurityPct or 0.0) or ((memory and memory.instantImpurityPct) or dSpec.impurityPct or 0.0)
            local crkVal = useBunker and (dSpec.crackedPct or 0.0) or ((memory and memory.instantCrackedPct) or dSpec.crackedPct or 0.0)
            local rawGrade = useBunker and dSpec.grainGrade or ((memory and memory.instantGrainGrade) or dSpec.grainGrade)
            local gIdx = math.max(1, math.min(4, math.floor((rawGrade and rawGrade >= 1) and rawGrade or 2)))

            local isRootQ = (machineType == "root" or dSpec.moistureMode == "soil")
            local hasExtMoist = (RH_MoistureAdapter and RH_MoistureAdapter.hasExternalPricingProvider
                and RH_MoistureAdapter.hasExternalPricingProvider()) or false
            local isMoistOn = not (rhSets and rhSets.enableMoisture == false)
            local ignoreMoist = isRootQ or hasExtMoist or (not isMoistOn)
            local isMoistCapped = false
            if (not ignoreMoist) and RH_CombineMemory and RH_CombineMemory.computeCropQualityGrade then
                local dryGrade = RH_CombineMemory.computeCropQualityGrade(impVal, crkVal, 0.0, (dSpec.moistureLimit or 14.5), true)
                if gIdx > dryGrade then
                    isMoistCapped = true
                end
            end

            local gCol = (gIdx == 1) and C_TXT.limeBright or ((gIdx == 3) and C_TXT.amber or ((gIdx == 4) and C_TXT.red or C_TXT.white))
            local classStr = tr("rh_quality_class_" .. tostring(gIdx), "Class " .. tostring(gIdx))
            local rightBadge = classStr
            if qMode == 3 then
                if gIdx == 1 then
                    rightBadge = string.format("%s (+5%% $)", classStr)
                elseif gIdx == 3 then
                    rightBadge = string.format("%s (-8%% $)", classStr)
                elseif gIdx == 4 then
                    rightBadge = string.format("%s (-16%% $)", classStr)
                end
            end
            drawTextAt(qx + qw * 0.05, qy + qh * 0.65, 9.2 * fScale, string.upper(tr("rh_quality_grade_title", "QUALITY")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
            drawTextAt(qx + qw * 0.95, qy + qh * 0.65, 9.8 * fScale, rightBadge, gCol, RenderText.ALIGN_RIGHT, true)

            local impLbl, crkLbl
            if RH_GrainQualityManager and RH_GrainQualityManager.getQualityLabels then
                impLbl, crkLbl = RH_GrainQualityManager.getQualityLabels(machineType)
            else
                impLbl = tr("rh_quality_impurity_short", "Trash")
                crkLbl = tr("rh_quality_cracked_short", "Cracked")
            end
            local line2 = string.format("%s %.1f%% · %s %.1f%%", impLbl, impVal, crkLbl, crkVal)
            if isMoistCapped then
                line2 = string.format("%s · %s", line2, tr("rh_oem_wet_cap", "Wet!"))
            end
            local line2Col = isMoistCapped and C_TXT.amber or C_TXT.text
            drawTextAt(qx + qw * 0.5, qy + qh * 0.24, 9.6 * fScale, utf8FitText(line2, qw * 0.92, 9.6 * fScale, false), line2Col, RenderText.ALIGN_CENTER, false)
        end
    end

    -- Advisor / Sensor Hint Pill (y = 414, h = 42)
    local hpx, hpy, hpw, hph = oemRect(gui, 28, 414, 222, 42)
    if hasT3 and adv then
        local hasHint = (adv.topCount or 0) > 0
        drawCard(gui, hpx, hpy, hpw, hph, hasHint and C_FILL.cyanBadgeBg or C_FILL.limeDarkBg, hasHint and C_FILL.cyan or C_FILL.limeDarkBrd, 5, 1)
        local advMsg = tr(adv.msgKey or "rh_adv_optimal", adv.msgFallback or "Balanced")
        drawTextAt(hpx + hpw * 0.5, hpy + (hph - 9.8 * fScale * 0.72) * 0.5, 9.8 * fScale,
            utf8FitText(advMsg, hpw * 0.92, 9.8 * fScale, true), hasHint and C_TXT.cyan or C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
    else
        drawCard(gui, hpx, hpy, hpw, hph, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
        local hintStr = hasT2 and tr("rh_oem_advisor_t3", "Live Advisor [T3]") or tr("rh_oem_manual", "MANUAL · Factory Base")
        drawTextAt(hpx + hpw * 0.5, hpy + (hph - 9.6 * fScale * 0.72) * 0.5, 9.6 * fScale, utf8FitText(hintStr, hpw * 0.92, 9.6 * fScale, true), C_TXT.dim, RenderText.ALIGN_CENTER, true)
    end

    -- Live clickable Auto-Trim pill on Tier 4 (y = 462, h = 30)
    if isT4 then
        local trimOn = (memory and memory.playerAutoTrim == true)
        local trimActive = trimOn and isAutoTrimAdjusting(memory, orderedParams, harvestContext)
        local atLabel = trimOn and (trimActive and "AUTO-TRIM · TRIM" or "AUTO-TRIM · OK") or "AUTO-TRIM · OFF"
        local atBg = trimOn and (trimActive and C_FILL.amberBg or C_FILL.limeDarkBg) or C_FILL.btnBg
        local atBrd = trimOn and (trimActive and C_FILL.amberBrd or C_FILL.limeDarkBrd) or C_FILL.btnBrd
        local atTxt = trimOn and (trimActive and C_TXT.amber or C_TXT.limeBright) or C_TXT.dim
        drawOemButton(gui, 28, 462, 222, 30, atLabel, function()
            if memory and memory.requestSetPlayerAutoTrim then
                memory:requestSetPlayerAutoTrim(not (memory.playerAutoTrim == true))
            end
        end, atBg, atBrd, atTxt, 10.0, fScale, C_FILL.btnHover, C_FILL.lime, C_TXT.white, 5)
    end

    -- Unstretched procedural Factory Reset & Auto AI buttons (radius=6, crisp hover)
    drawOemButton(gui, 28, 502, 107, 36, tr("rh_ui_btn_factory", "Factory"), function()
        if memory and memory.requestResetSettings then memory:requestResetSettings() end
    end, C_FILL.btnBg, C_FILL.btnBrd, C_TXT.white, 10.8, fScale, C_FILL.btnHover, C_FILL.btnHoverBrd, C_TXT.white, 6)

    if isT4 then
        drawOemButton(gui, 143, 502, 107, 36, tr("rh_ui_btn_ai_auto", "Auto-Tune"), function()
            if memory and memory.requestAutoSettings then memory:requestAutoSettings() end
        end, C_FILL.lime, C_FILL.lime, C_TXT.darkTxt, 10.8, fScale, C_FILL.limeHover, C_FILL.limeHover, C_TXT.darkTxt, 6)
    else
        local bx, by, bw, bh = oemRect(gui, 143, 502, 107, 36)
        drawCard(gui, bx, by, bw, bh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 6, 1)
        drawTextAt(bx + bw * 0.5, by + (bh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, tr("rh_ui_btn_auto_locked", "AI [T4]"), C_TXT.muted, RenderText.ALIGN_CENTER, true)
    end

    -- Right Parameter Cards Grid (274, 116, 512, 436)
    local nParams = #orderedParams
    if nParams <= 3 then
        for i, p in ipairs(orderedParams) do
            local advDir = (adv and adv.dirs and adv.dirs[p]) or 0
            drawStepCard(gui, 274 + (i - 1) * 174, 116, 164, 436, p, machineType, memory, harvestContext, advDir, fScale, true)
        end
    else
        for i = 1, 2 do
            if orderedParams[i] then
                local p = orderedParams[i]
                local advDir = (adv and adv.dirs and adv.dirs[p]) or 0
                drawStepCard(gui, 274 + (i - 1) * 261, 116, 251, 213, p, machineType, memory, harvestContext, advDir, fScale, false)
            end
        end
        for i = 3, math.min(5, nParams) do
            local p = orderedParams[i]
            local advDir = (adv and adv.dirs and adv.dirs[p]) or 0
            drawStepCard(gui, 274 + (i - 3) * 174, 339, 164, 213, p, machineType, memory, harvestContext, advDir, fScale, false)
        end
    end
end

-- Reads real FS25 damage percentages and live motorized fuel consumption

function RH_CombineTerminalView.drawSystemsTab(gui, spec, memory, machineType, packageLevel, isStrictTier, fScale)
    if isStrictTier and packageLevel < 3 then
        drawLockScreen(gui, tr("rh_oem_lock_t3_title", "Telemetry Package Required (Tier 3)"),
            tr("rh_oem_lock_t3_desc", "Upgrade this combine in the workshop to unlock 3-layer moisture, 18h forecast & power balance."), fScale)
        return
    end

    local d = (spec and spec.data) or EMPTY_TABLE
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local isRoot = (machineType == "root")
    local _, mVal, mLimit, mMinDry, mMode, _, mLbl, mTxtCol, mFillCol, mBadgeBg = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)

    -- ── Top Card: Moisture & Weather (16, 68, 770, 238) ──
    local mx, my, mw, mh = oemRect(gui, 16, 68, 770, 238)
    drawCard(gui, mx, my, mw, mh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local hx, hy, _, hh = oemRect(gui, 34, 78, 500, 24)
    local iconUnit = fScale * ((g_screenHeight or 1080) / (g_screenWidth or 1920))
    drawIconCentered(gui, "tab_moisture", hx + 10 * iconUnit, hy + hh * 0.5, 20, C_FILL.lime, fScale)
    drawTextAt(hx + 28 * iconUnit, hy + (hh - 11.2 * fScale * 0.72) * 0.5, 11.2 * fScale, string.upper(tr("rh_oem_moisture_3layer", "MOISTURE & WEATHER")), C_TXT.white, RenderText.ALIGN_LEFT, true)

    -- Soft borderless status info badge
    local sbx, sby, sbw, sbh = oemRect(gui, 634, 78, 134, 24)
    drawCard(gui, sbx, sby, sbw, sbh, mBadgeBg, nil, 5)
    drawTextAt(sbx + sbw * 0.5, sby + (sbh - 9.6 * fScale * 0.72) * 0.5, 9.6 * fScale, mLbl, mTxtCol, RenderText.ALIGN_CENTER, true)

    -- Two-sided Moisture Window Bar w/ sweetBand shading
    local minS = (mMode == "soil") and 10 or math.max(2, mMinDry - 4)
    local maxS = (mMode == "soil") and 38 or math.min(85, mLimit + 8)
    local span = math.max(1, maxS - minS)
    local wlx, wly, wlw, wlh = oemRect(gui, 34, 112, 734, 16)
    drawTextAt(wlx, wly + (wlh - 9.8 * fScale * 0.72) * 0.5, 9.8 * fScale, tr("rh_oem_window", "Moisture Scale"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    local optShort = tr("rh_oem_opt_short", "Opt.")
    local curStr = (mVal > 0.1) and string.format("%.1f%%", mVal) or "--"
    local winRngStr = (mMinDry > 0.01)
        and string.format("%s · %s %.1f–%.1f%%", curStr, optShort, mMinDry, mLimit)
        or string.format("%s · %s <= %.1f%%", curStr, optShort, mLimit)
    drawTextAt(wlx + wlw, wly + (wlh - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, winRngStr, C_TXT.white, RenderText.ALIGN_RIGHT, true)

    local bx, by, bw, bh = oemRect(gui, 34, 134, 734, 12)
    drawCapsuleBar(gui, bx, by, bw, bh, C_FILL.trackEmpty, true, true)
    local tMax = math.max(0, math.min(1, (mLimit - minS) / span))
    local tMin = (mMinDry > 0) and math.max(0, math.min(1, (mMinDry - minS) / span)) or 0
    if tMax > tMin then
        drawCapsuleBar(gui, bx + tMin * bw, by, (tMax - tMin) * bw, bh, C_FILL.sweetBand, tMin <= 0.01, tMax >= 0.99)
    end
    if mVal > 0.1 then
        local fillR = math.max(0, math.min(1, (mVal - minS) / span))
        if fillR > 0.005 then
            drawCapsuleBar(gui, bx, by, bw * fillR, bh, mFillCol, true, true)
        end
    end
    if mMinDry > 0 then
        drawTickMarker(gui, bx + tMin * bw, by, bh, C_FILL.orange, 3)
    end
    drawTickMarker(gui, bx + tMax * bw, by, bh, C_FILL.white, 3)

    -- 4 Machine-Authentic Recessed Metric Sub-Tiles (176x88, gap 10)
    local dewPct = math.floor(((d.strawWetnessRatio) or (mSys and mSys.strawWetness) or 0) * 100 + 0.5)
    local soilPct = (d.soilMoisturePct) or (mSys and (12.0 + (mSys.soilWetness or 0.25) * 26.0)) or 18.0
    local _, tempC = getClockAndTempStr()
    local dryIdx = (d.drynessIndex) or (mSys and mSys.drynessIndex) or 0
    local frostIdx = (d.soilFrost) or (mSys and mSys.soilFrost) or 0
    local tempRatio = (tempC + 5) / 43.0
    local tempCol = (tempC <= 2) and C_FILL.ice or ((tempC >= 28) and C_FILL.orange or C_FILL.lime)

    local tiles
    if isRoot then
        tiles = {
            { lbl = tr("rh_oem_soil", "Soil"),   val = string.format("%.1f%%", soilPct),
              txtCol = (frostIdx >= 0.28) and C_TXT.ice or C_TXT.cyan, barR = (soilPct - 10) / 28,
              barCol = (frostIdx >= 0.28) and C_FILL.ice or C_FILL.cyan, icon = "moisture" },
            { lbl = tr("rh_oem_frost", "Frost"), val = string.format("%d%%", math.floor(math.max(0, math.min(1, frostIdx)) * 100 + 0.5)),
              txtCol = (frostIdx >= 0.28) and C_TXT.ice or C_TXT.text, barR = frostIdx, barCol = C_FILL.ice, icon = nil },
            { lbl = tr("rh_oem_dew", "Dew"),     val = string.format("%d%%", dewPct),    txtCol = C_TXT.white, barR = dewPct / 100, barCol = C_FILL.cyan, icon = "tab_moisture" },
            { lbl = tr("rh_oem_air", "Air"),     val = string.format("%s%.0f°C", tempC > 0 and "+" or "", tempC), txtCol = C_TXT.white, barR = tempRatio, barCol = tempCol, icon = nil },
        }
    else
        local moistMax = math.max(25, mLimit * 1.5)
        tiles = {
            { lbl = tr("rh_hud_hdr_moisture", "MOISTURE"), val = (mVal > 0.1) and string.format("%.1f%%", mVal) or "--",
              txtCol = mTxtCol, barR = (mVal > 0.1) and (mVal / moistMax) or 0, barCol = mFillCol, icon = "moisture" },
            { lbl = tr("rh_oem_dew", "Dew"),     val = string.format("%d%%", dewPct),   txtCol = C_TXT.white, barR = dewPct / 100, barCol = C_FILL.cyan, icon = "tab_moisture" },
            { lbl = tr("rh_oem_air", "Air"),     val = string.format("%s%.0f°C", tempC > 0 and "+" or "", tempC), txtCol = C_TXT.white, barR = tempRatio, barCol = tempCol, icon = nil },
            { lbl = tr("rh_oem_dry_idx", "Dryness"), val = string.format("%d%%", math.floor(math.max(0, math.min(1, dryIdx)) * 100 + 0.5)),
              txtCol = (dryIdx > 0.15) and C_TXT.orange or C_TXT.text, barR = dryIdx, barCol = C_FILL.orange, icon = nil },
        }
    end

    for i, item in ipairs(tiles) do
        local txArt = 34 + (i - 1) * 186
        local tx, ty, tw, th = oemRect(gui, txArt, 160, 176, 88)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        local lblOff = 14
        if item.icon then
            drawIconCentered(gui, item.icon, tx + (20 / 176) * tw, ty + th * 0.77, 15, item.barCol, fScale)
            lblOff = 34
        end
        drawTextAt(tx + (lblOff / 176) * tw, ty + th * 0.71, 9.6 * fScale, item.lbl, C_TXT.dim, RenderText.ALIGN_LEFT, true)
        drawTextAt(tx + (14 / 176) * tw, ty + th * 0.36, 19.0 * fScale, item.val, item.txtCol, RenderText.ALIGN_LEFT, true)
        drawMiniBar(gui, txArt + 14, 228, 148, 6, item.barR, item.barCol)
    end

    -- Bottom Forecast Recessed Bar (34, 260, 734, 34)
    local fbx, fby, fbw, fbh = oemRect(gui, 34, 260, 734, 34)
    drawCard(gui, fbx, fby, fbw, fbh, C_FILL.cardInner, nil, 5)
    local fc = getCachedForecast(gui, gui.activeVehicle, memory and memory.currentCrop, machineType, d.isPickup, mVal, mLimit)
    drawTextAt(fbx + (14 / 734) * fbw, fby + (fbh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, tr("rh_oem_forecast_18h", "18h Window Forecast"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(fbx + fbw - (14 / 734) * fbw, fby + (fbh - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, formatForecastText(fc), C_TXT.cyan, RenderText.ALIGN_RIGHT, true)

    -- ── Bottom Left Card: Power Balance & Fuel (16, 318, 379, 234) ──
    local px, py, pw, ph = oemRect(gui, 16, 318, 379, 234)
    drawCard(gui, px, py, pw, ph, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)
    local lc = spec and spec.loadCalculator
    local pBase = (d.powerBaseHp and d.powerBaseHp > 0 and d.powerBaseHp) or (lc and lc.lastPowerBase) or 0
    local pHdr = (d.powerHeaderHp and d.powerHeaderHp > 0 and d.powerHeaderHp) or (lc and lc.lastPowerHeader) or 0
    local pProc = (d.powerProcessHp and d.powerProcessHp > 0 and d.powerProcessHp) or (lc and lc.lastPowerProcess) or 0
    local pChop = (d.chopperPowerHp and d.chopperPowerHp > 0 and d.chopperPowerHp) or (lc and lc.lastPowerChopper) or 0
    local pSoil = (d.powerSoilHp and d.powerSoilHp > 0 and d.powerSoilHp) or (lc and lc.lastPowerSoil) or 0
    local pTot = pBase + pHdr + pProc + pChop + pSoil
    local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp)
        or (lc and lc.lastEffectiveHp and lc.lastEffectiveHp > 0 and lc.lastEffectiveHp)
        or (lc and lc.getEnginePowerHp and gui.activeVehicle and lc:getEnginePowerHp(gui.activeVehicle)) or 1
    local combineWearPct, cutterWearPct, fuelLh = getMachineWearAndFuel(gui.activeVehicle)
    fuelLh = getSmoothedFuelLh(gui, gui.activeVehicle, fuelLh)

    local phx, phy, phw, phh = oemRect(gui, 30, 330, 349, 20)
    drawIconCentered(gui, "load", phx + (10 * fScale) * ((g_screenHeight or 1080) / (g_screenWidth or 1920)), phy + phh * 0.5, 16, C_FILL.lime, fScale)
    drawTextAt(phx + (26 * fScale) * ((g_screenHeight or 1080) / (g_screenWidth or 1920)),
        phy + (phh - 10.8 * fScale * 0.72) * 0.5, 10.8 * fScale,
        string.upper(tr("rh_oem_power_balance", "POWER BALANCE")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(phx + phw, phy + (phh - 11.2 * fScale * 0.72) * 0.5, 11.2 * fScale, string.format("%.0f / %.0f HP", pTot, effHp), C_TXT.white, RenderText.ALIGN_RIGHT, true)

    -- Thick 20px stacked HP capsule bar + targetEngineLoad tick (visible empty track even at 0 HP)
    local sbx2, sby2, sbw2, sbh2 = oemRect(gui, 30, 362, 349, 20)
    drawCapsuleBar(gui, sbx2, sby2, sbw2, sbh2, C_FILL.trackEmpty, true, true)
    local denom = math.max(pTot, effHp, 1)
    local swPx = g_screenWidth or 1920
    local barStartPx = math.floor(sbx2 * swPx + 0.5)
    local barWidthPx = math.max(1, math.floor(sbw2 * swPx + 0.5))
    local firstSeg, lastSeg = 0, 0
    if pBase > 0.2 then if firstSeg == 0 then firstSeg = 1 end lastSeg = 1 end
    if pHdr  > 0.2 then if firstSeg == 0 then firstSeg = 2 end lastSeg = 2 end
    if pProc > 0.2 then if firstSeg == 0 then firstSeg = 3 end lastSeg = 3 end
    if pChop > 0.2 then if firstSeg == 0 then firstSeg = 4 end lastSeg = 4 end
    if pSoil > 0.2 then if firstSeg == 0 then firstSeg = 5 end lastSeg = 5 end

    local curHp = 0
    local prevEndPx = barStartPx
    local function drawSeg(idx, hp, col)
        if hp <= 0.2 then return end
        curHp = curHp + hp
        local endPx = barStartPx + math.min(barWidthPx, math.floor((curHp / denom) * barWidthPx + 0.5))
        local segWpx = endPx - prevEndPx
        if segWpx >= 1 then
            drawCapsuleBar(gui, prevEndPx / swPx, sby2, segWpx / swPx, sbh2, col, idx == firstSeg, idx == lastSeg)
            prevEndPx = endPx
        end
    end
    drawSeg(1, pBase, C_FILL.graySeg)
    drawSeg(2, pHdr,  C_FILL.cyan)
    drawSeg(3, pProc, C_FILL.lime)
    drawSeg(4, pChop, C_FILL.amber)
    drawSeg(5, pSoil, C_FILL.orange)

    local targetLoad = (memory and memory.currentSettings and memory.currentSettings.targetEngineLoad) or 90
    local tgtRatio = math.max(0, math.min(1, ((targetLoad / 100) * effHp) / denom))
    drawTickMarker(gui, sbx2 + tgtRatio * sbw2, sby2, sbh2, C_FILL.white, 3)

    -- Machine-Specific 2x2 Mini-Tiles (NEVER show Soil: 0 HP on grain combines!)
    local pTiles = {
        { lbl = tr("rh_oem_p_base", "Base"),   hp = pBase, col = C_FILL.graySeg },
        { lbl = tr("rh_oem_p_hdr", "Header"),  hp = pHdr,  col = C_FILL.cyan },
        { lbl = getProcessLabel(machineType),   hp = pProc, col = C_FILL.lime },
    }
    if machineType == "grain" or pChop > 0.1 then
        table.insert(pTiles, { lbl = tr("rh_oem_chopper", "Chopper"), hp = pChop, col = C_FILL.amber })
    elseif isRoot or pSoil > 0.1 then
        table.insert(pTiles, { lbl = tr("rh_oem_soil", "Soil"), hp = pSoil, col = C_FILL.orange })
    end

    for i, item in ipairs(pTiles) do
        local colIdx = (i - 1) % 2
        local rowIdx = math.floor((i - 1) / 2)
        local txArt = 30 + colIdx * 180
        local tyArt = 394 + rowIdx * 58
        local tx, ty, tw, th = oemRect(gui, txArt, tyArt, 169, 48)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        local ax, ay, aw, ah = oemRect(gui, txArt + 7, tyArt + 9, 3, 30)
        gui:drawRect(ax, ay, aw, ah, item.col)
        local share = (pTot > 0.1) and math.floor((item.hp / pTot) * 100 + 0.5) or 0
        drawTextAt(tx + (18 / 169) * tw, ty + th * 0.62, 9.2 * fScale, item.lbl, C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(tx + tw - (10 / 169) * tw, ty + th * 0.62, 9.0 * fScale, string.format("%d%%", share), C_TXT.muted, RenderText.ALIGN_RIGHT, true)
        drawTextAt(tx + (18 / 169) * tw, ty + th * 0.20, 12.8 * fScale, string.format("%.0f HP", item.hp), C_TXT.white, RenderText.ALIGN_LEFT, true)
    end

    -- Bottom Live Fuel Consumption row
    local fdivx, fdivy, fdivw, fdivh = oemRect(gui, 30, 508, 349, 1)
    gui:drawRect(fdivx, fdivy, fdivw, fdivh, C_FILL.divider)
    local flx, fly, flw, flh = oemRect(gui, 30, 514, 349, 28)
    drawTextAt(flx, fly + (flh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, tr("rh_fuel_consumption", "Fuel Consumption"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(flx + flw, fly + (flh - 11.5 * fScale * 0.72) * 0.5, 11.5 * fScale, string.format("%.1f l/h", fuelLh), C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)

    -- ── Bottom Right Card: Slope, Weeds & Wear (407, 318, 379, 234) ──
    local wx, wy, ww, wh = oemRect(gui, 407, 318, 379, 234)
    drawCard(gui, wx, wy, ww, wh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local whx, why, whw, whh = oemRect(gui, 421, 330, 349, 20)
    drawIconCentered(gui, "weed", whx + (10 * fScale) * ((g_screenHeight or 1080) / (g_screenWidth or 1920)), why + whh * 0.5, 16, C_FILL.lime, fScale)
    drawTextAt(whx + (26 * fScale) * ((g_screenHeight or 1080) / (g_screenWidth or 1920)),
        why + (whh - 10.8 * fScale * 0.72) * 0.5, 10.8 * fScale,
        string.upper(tr("rh_oem_field_mech", "SLOPE, WEEDS & WEAR")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    if (lc and lc.hasSlopeCompensation) or (gui.activeVehicle and gui.activeVehicle.spec_slopeCompensation ~= nil) then
        local alx, aly, alw, alh = oemRect(gui, 682, 329, 88, 20)
        drawCard(gui, alx, aly, alw, alh, C_FILL.limeDarkBg, nil, 4)
        drawTextAt(alx + alw * 0.5, aly + (alh - 8.8 * fScale * 0.72) * 0.5, 8.8 * fScale, "AUTO-LEVEL", C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
    end

    local rollDeg = (d.bodyRollDeg ~= nil and d.bodyRollDeg ~= 0 and d.bodyRollDeg) or (lc and lc.smoothedBodyRollDeg) or 0
    local pitchDeg = (d.bodyPitchDeg ~= nil and d.bodyPitchDeg ~= 0 and d.bodyPitchDeg) or (lc and lc.smoothedBodyPitchDeg) or 0
    local weedPct = ((d.weedRatio) or 0) * 100
    if lc and lc.calculateWearLoss and gui.activeVehicle and ((not gui.activeVehicle.isServer) or ((lc.cutterWearLoss or 0) == 0 and (lc.combineWearLoss or 0) == 0)) then
        lc:calculateWearLoss(gui.activeVehicle)
    end
    local cWearLoss = (lc and lc.cutterWearLoss) or 0
    local mWearLoss = (lc and lc.combineWearLoss) or 0
    local unitWearLbl = (machineType == "grain") and tr("rh_oem_wear_thresher", "Thresher Wear") or tr("rh_oem_wear_unit", "Unit Wear")

    local function wearBarCol(pct)
        if pct >= 55 then return C_FILL.red end
        if pct >= 25 then return C_FILL.amber end
        return C_FILL.lime
    end

    -- Tile 1: Roll / Pitch with center-zero tilt bar (-15..+15°)
    do
        local txArt, tyArt = 421, 364
        local tx, ty, tw, th = oemRect(gui, txArt, tyArt, 169, 82)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale, tr("rh_oem_roll_pitch", "Roll / Pitch"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.38, 15.5 * fScale, string.format("%.1f° / %.1f°", rollDeg, pitchDeg), C_TXT.white, RenderText.ALIGN_LEFT, true)
        local tbx, tby, tbw, tbh = oemRect(gui, txArt + 12, tyArt + 64, 145, 6)
        drawCapsuleBar(gui, tbx, tby, tbw, tbh, C_FILL.trackBg, true, true)
        local centerR = 0.5 + math.max(-0.5, math.min(0.5, rollDeg / 30.0))
        local fillCol = (math.abs(rollDeg) >= 8) and C_FILL.amber or C_FILL.cyan
        local x0 = math.min(0.5, centerR)
        local x1 = math.max(0.5, centerR)
        if (x1 - x0) > 0.01 then
            drawCapsuleBar(gui, tbx + x0 * tbw, tby, (x1 - x0) * tbw, tbh, fillCol, true, true)
        end
        drawTickMarker(gui, tbx + tbw * 0.5, tby, tbh, C_FILL.iconLight, 2)
    end

    -- Tile 2: Weeds with density bar (0..50%)
    do
        local txArt, tyArt = 601, 364
        local tx, ty, tw, th = oemRect(gui, txArt, tyArt, 169, 82)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale, tr("rh_hud_hdr_weed", "WEEDS"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.38, 15.5 * fScale, string.format("%.1f%%", weedPct), (weedPct > 6) and C_TXT.amber or C_TXT.white, RenderText.ALIGN_LEFT, true)
        drawMiniBar(gui, txArt + 12, tyArt + 64, 145, 6, weedPct / 50.0, (weedPct > 15) and C_FILL.red or ((weedPct > 6) and C_FILL.amber or C_FILL.lime))
    end

    -- Tile 3: Cutter Wear (real damage % top-right + loss % middle + bar)
    do
        local txArt, tyArt = 421, 456
        local tx, ty, tw, th = oemRect(gui, txArt, tyArt, 169, 82)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale, tr("rh_oem_wear_cutter", "Cutter Wear"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(tx + tw - (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale, string.format("%.0f%%", cutterWearPct), (cutterWearPct >= 25) and C_TXT.amber or C_TXT.muted, RenderText.ALIGN_RIGHT, true)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.38, 15.5 * fScale, string.format("+%.2f%%", cWearLoss), C_TXT.white, RenderText.ALIGN_LEFT, true)
        drawMiniBar(gui, txArt + 12, tyArt + 64, 145, 6, cutterWearPct / 100.0, wearBarCol(cutterWearPct))
    end

    -- Tile 4: Thresher / Unit Wear (real damage % top-right + loss % middle + bar)
    do
        local txArt, tyArt = 601, 456
        local tx, ty, tw, th = oemRect(gui, txArt, tyArt, 169, 82)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale, unitWearLbl, C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(tx + tw - (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale,
            string.format("%.0f%%", combineWearPct), (combineWearPct >= 25) and C_TXT.amber or C_TXT.muted, RenderText.ALIGN_RIGHT, true)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.38, 15.5 * fScale, string.format("+%.2f%%", mWearLoss), C_TXT.white, RenderText.ALIGN_LEFT, true)
        drawMiniBar(gui, txArt + 12, tyArt + 64, 145, 6, combineWearPct / 100.0, wearBarCol(combineWearPct))
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 4: PROFILES (ПРОФІЛІ)
-- ──────────────────────────────────────────────────────────────────────────────

function RH_CombineTerminalView.drawProfilesTab(gui, memory, machineType, packageLevel, isStrictTier, fScale)
    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    local filterMode = gui.oemProfileFilter or 1
    local curCrop = memory and memory.currentCrop
    local cropFilter = (filterMode == 2 and curCrop) and curCrop or nil
    local profiles = EMPTY_TABLE
    if pm and pm.getDisplayProfiles then
        profiles = pm:getDisplayProfiles(cropFilter, machineType, gui.activeVehicle) or EMPTY_TABLE
    elseif pm and pm.getNamedProfiles then
        profiles = pm:getNamedProfiles(cropFilter) or EMPTY_TABLE
    end

    drawOemButton(gui, 16, 68, 122, 32, tr("rh_oem_filter_all", "All Profiles"), function()
        gui.oemProfileFilter = 1
        gui.profileScrollOffset = 0
        gui.selectedProfileIndex = 1
    end, (filterMode == 1) and C_FILL.lime or C_FILL.btnBg, (filterMode == 1) and C_FILL.lime or C_FILL.btnBrd, (filterMode == 1) and C_TXT.darkTxt or C_TXT.text, 10.5, fScale,
        (filterMode == 1) and C_FILL.limeHover or C_FILL.btnHover, (filterMode == 1) and C_FILL.limeHover or C_FILL.btnHoverBrd, (filterMode == 1) and C_TXT.darkTxt or C_TXT.white)

    drawOemButton(gui, 146, 68, 152, 32, tr("rh_oem_filter_crop", "Current Crop"), function()
        gui.oemProfileFilter = 2
        gui.profileScrollOffset = 0
        gui.selectedProfileIndex = 1
    end, (filterMode == 2) and C_FILL.lime or C_FILL.btnBg, (filterMode == 2) and C_FILL.lime or C_FILL.btnBrd, (filterMode == 2) and C_TXT.darkTxt or C_TXT.text, 10.5, fScale,
        (filterMode == 2) and C_FILL.limeHover or C_FILL.btnHover, (filterMode == 2) and C_FILL.limeHover or C_FILL.btnHoverBrd, (filterMode == 2) and C_TXT.darkTxt or C_TXT.white)

    if (not isStrictTier) or packageLevel >= 2 then
        drawOemButton(gui, 592, 68, 194, 32, "+ " .. tr("rh_ui_btn_save_profile", "SAVE PROFILE"), function()
            gui:openSaveProfileDialog(memory)
        end, C_FILL.lime, C_FILL.lime, C_TXT.darkTxt, 10.5, fScale, C_FILL.limeHover, C_FILL.limeHover, C_TXT.darkTxt)
    else
        local sx, sy, sw, sh = oemRect(gui, 592, 68, 194, 32)
        drawCard(gui, sx, sy, sw, sh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
        drawTextAt(sx + sw * 0.5, sy + (sh - 9.4 * fScale * 0.72) * 0.5, 9.4 * fScale, tr("rh_ui_btn_save_locked", "SAVE [T2]"), C_TXT.muted, RenderText.ALIGN_CENTER, true)
    end

    -- Clean borderless container (no triple-nested boxes!)
    local lx, ly, lw, lh = oemRect(gui, 16, 110, 770, 442)
    drawCard(gui, lx, ly, lw, lh, C_FILL.cardBg, nil, 6)

    if #profiles == 0 then
        drawIconCentered(gui, "tab_trip", lx + lw * 0.5, ly + lh * 0.57, 44, C_FILL.iconDim, fScale)
        drawTextAt(lx + lw * 0.5, ly + lh * 0.44, 12.5 * fScale, tr("rh_oem_no_profiles", "No saved profiles yet."), C_TXT.dim, RenderText.ALIGN_CENTER, false)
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
        local py = 124 + rIdx * (cardH + gapY)
        local rx, ry, rw, rh = oemRect(gui, px, py, cardW, cardH)
        local isSel = (gui.selectedProfileIndex == i)
        local cardHov = gui:checkHover(rx, ry, rw, rh)
        local cBg = isSel and (cardHov and C_FILL.limeDarkHover or C_FILL.limeDarkBg) or (cardHov and C_FILL.btnHover or C_FILL.cardInner)
        local cBrd = isSel and C_FILL.limeDarkBrd or (cardHov and C_FILL.btnHoverBrd or C_FILL.cardBrd)
        drawCard(gui, rx, ry, rw, rh, cBg, cBrd, 6, 1)

        local pName = tostring(pr.name or pr.cropName or "Preset")
        local isFactory = (pr.isFactory == true)
        local cropDisp = tostring(pr.cropName or "")
        if RH_CombineSettingsDatabase and RH_CombineSettingsDatabase.getCropDisplayName and pr.cropName then
            cropDisp = RH_CombineSettingsDatabase:getCropDisplayName(pr.cropName)
        end
        drawTextAt(rx + rw * 0.04, ry + rh * 0.70, 11.2 * fScale, utf8FitText(pName, rw * 0.62, 11.2 * fScale, true), C_TXT.white, RenderText.ALIGN_LEFT, true)

        local bx0, by0, bw0, bh0 = oemRect(gui, px + 246, py + 12, 100, 20)
        drawCard(gui, bx0, by0, bw0, bh0, isFactory and C_FILL.cyanBadgeBg or (isSel and C_FILL.limeDarkBg or C_FILL.btnBg), nil, 4)
        local badgeTxt = isFactory and tr("rh_oem_badge_factory", "FACTORY") or cropDisp
        drawTextAt(bx0 + bw0 * 0.5, by0 + (bh0 - 9.6 * fScale * 0.72) * 0.5, 9.6 * fScale,
            utf8FitText(badgeTxt, bw0 * 0.90, 9.6 * fScale, true),
            isFactory and C_TXT.cyan or (isSel and C_TXT.limeBright or C_TXT.text), RenderText.ALIGN_CENTER, true)

        local s = pr.settings or EMPTY_TABLE
        local pMType = pr.machineType or machineType or "grain"
        local sumStr = string.format("%s · %s · %s",
            formatParamPhys(pMType, "rotor", s.rotor or 50),
            formatParamPhys(pMType, "feeder", s.feeder or 50),
            formatParamPhys(pMType, "fan", s.fan or 50))
        drawTextAt(rx + rw * 0.04, ry + rh * 0.44, 10.2 * fScale, utf8FitText(sumStr, rw * 0.92, 10.2 * fScale, false), C_TXT.dim, RenderText.ALIGN_LEFT, false)

        drawOemButton(gui, px + 12, py + 54, isFactory and 334 or 102, 28, tr("rh_oem_load", "Load"), function()
            gui.selectedProfileIndex = i
            if memory and memory.applySettingsProfile then
                memory:applySettingsProfile(pr.settings, pr.cropName)
            end
            if RH_NotificationManager and RH_NotificationManager.INSTANCE then
                RH_NotificationManager.INSTANCE:showNotification("Realistic Harvesting",
                    string.format(tr("rh_msg_profile_loaded", "Loaded: %s"), tostring(pr.name or pr.cropName)), 3000)
            end
            gui.oemTab = 2
        end, C_FILL.btnBg, C_FILL.btnBrd, C_TXT.white, 10.0, fScale, C_FILL.limeDarkHover, C_FILL.lime, C_TXT.limeBright)

        if not isFactory then
            drawOemButton(gui, px + 122, py + 54, 110, 28, tr("rh_oem_update", "Update"), function()
                if pm and memory and memory.saveCurrentProfileNamed then
                    memory:saveCurrentProfileNamed(tostring(pr.name or pr.cropName), tostring(pr.cropName or memory.currentCrop))
                end
            end, C_FILL.btnBg, C_FILL.btnBrd, C_TXT.text, 10.0, fScale, C_FILL.btnHover, C_FILL.btnHoverBrd, C_TXT.white)

            drawOemButton(gui, px + 240, py + 54, 106, 28, tr("rh_ui_profile_delete", "Delete"), function()
                if pm and pr.id ~= nil then
                    pm:deleteNamedProfile(pr.id)
                    if gui.selectedProfileIndex and gui.selectedProfileIndex > 1 then
                        gui.selectedProfileIndex = gui.selectedProfileIndex - 1
                    end
                end
            end, C_FILL.redBg, C_FILL.redBrd, C_TXT.white, 10.0, fScale, C_FILL.redHover, C_FILL.red, C_TXT.white)
        end

        -- Card selection click (registered AFTER inner buttons so buttons keep priority)
        registerBtn(gui, rx, ry, rw, rh, function()
            gui.selectedProfileIndex = i
        end)
    end

    if maxOffset > 0 then
        local trX, trY, trW, trH = oemRect(gui, 770, 124, 8, 414)
        drawCard(gui, trX, trY, trW, trH, C_FILL.trackBg, nil, 4)
        local ratio = math.max(0.15, visibleRows / totalRows)
        local thH = trH * ratio
        local posRatio = scrollOff / maxOffset
        local thY = trY + (trH - thH) * (1.0 - posRatio)
        drawCard(gui, trX, thY, trW, thH, C_FILL.lime, nil, 4)
        gui.profileScrollbar = { x = trX, y = trY, w = trW, h = trH, thumbY = thY, thumbH = thH, maxOffset = maxOffset }
    end
end
