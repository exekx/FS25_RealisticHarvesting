-- EN: Onboarding tutorial triggers, cooldown state machine, and hint console commands.
-- UA: Тригери навчальних підказок, кулдауни та консольні команди тестування підказок.

function RHM_NotificationManager:consoleCommandShowHint(name)
    name = tostring(name or "welcome"):upper():gsub("%s+", "")
    if name == "" or name == "WELCOME" or name == "1" then
        local title = "REALISTIC HARVESTING"
        local msg = g_i18n:hasText("rhm_tut_welcome_msg") and g_i18n:getText("rhm_tut_welcome_msg") or
            "Harvesting speed is now dynamically controlled by crop density, engine power, and moisture. Press Right Shift + K to open " .. "the combine calibration terminal."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: WELCOME"
    elseif name == "OVERLOAD" or name == "2" then
        local title = g_i18n:hasText("rhm_tut_overload_title") and g_i18n:getText("rhm_tut_overload_title") or "ENGINE OVERLOAD"
        local msg = g_i18n:hasText("rhm_tut_overload_msg") and g_i18n:getText("rhm_tut_overload_msg") or
            "The combine is operating at peak capacity! The hydrostatic drive automatically slows down to protect the drum. " ..
            "Raise the cutter or reduce width to relieve pressure."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: OVERLOAD"
    elseif name == "LOSS" or name == "3" then
        local title = g_i18n:hasText("rhm_tut_loss_title") and g_i18n:getText("rhm_tut_loss_title") or "CROP LOSS"
        local msg = g_i18n:hasText("rhm_tut_loss_msg") and g_i18n:getText("rhm_tut_loss_msg") or
            "Excessive crop loss detected! Rotor speed, fan airflow, or sieve openings are misaligned for this crop. Press " .. "Right Shift + K to adjust your calibration settings."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: LOSS"
    elseif name == "MOISTURE" or name == "4" then
        local title = g_i18n:hasText("rhm_tut_moisture_title") and g_i18n:getText("rhm_tut_moisture_title") or "HIGH MOISTURE"
        local msg = g_i18n:hasText("rhm_tut_moisture_msg") and g_i18n:getText("rhm_tut_moisture_msg") or
            "Damp straw and grain require significantly more horsepower to thresh, reducing your harvesting speed and increasing " ..
            "loss risk. Harvest during dry conditions for optimal efficiency."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: MOISTURE"
    elseif name == "HEADLAND" or name == "5" then
        local title = g_i18n:hasText("rhm_tut_headland_title") and g_i18n:getText("rhm_tut_headland_title") or "WORKING SPEED MEMORY"
        local msg = g_i18n:hasText("rhm_tut_headland_msg") and g_i18n:getText("rhm_tut_headland_msg") or
            "The combine automatically remembers your cruising harvest speed across field turns. When lowering the header for " ..
            "the next row, it will smoothly accelerate back to this speed."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: HEADLAND"
    elseif name == "UPGRADE" or name == "UPGRADE_TIERS" or name == "6" then
        local title = g_i18n:hasText("rhm_tut_upgrade_title") and g_i18n:getText("rhm_tut_upgrade_title") or "UPGRADE PACKAGES"
        local msg = g_i18n:hasText("rhm_tut_upgrade_msg") and g_i18n:getText("rhm_tut_upgrade_msg") or
            "Harvester upgrade packages are available at the vehicle shop: Tier 2 (Loss Sensors), Tier 3 (Yield & Moisture " ..
            "Telemetry), and Tier 4 (Auto-Optimize Pro)."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: UPGRADE"
    elseif name == "HUD" or name == "HUD_DRAG" or name == "7" then
        local title = g_i18n:hasText("rhm_tut_hud_drag_title") and g_i18n:getText("rhm_tut_hud_drag_title") or "INTERACTIVE HUD"
        local msg = g_i18n:hasText("rhm_tut_hud_drag_msg") and g_i18n:getText("rhm_tut_hud_drag_msg") or
            "Press Middle Mouse Button (MMB) to unlock the cursor, then hold Left Mouse Button (LMB) to drag the HUD or snap it " .. "beneath the F1 menu and screen edges."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: HUD_DRAG"
    elseif name == "TRIP" or name == "TRIP_COUNTER" or name == "8" then
        local title = g_i18n:hasText("rhm_tut_trip_title") and g_i18n:getText("rhm_tut_trip_title") or "FIELD JOB COUNTER"
        local msg = g_i18n:hasText("rhm_tut_trip_msg") and g_i18n:getText("rhm_tut_trip_msg") or
            "Press Right Shift + J to view your field yield summary, financial loss analysis, and fleet status. To quickly reset the " ..
            "counter for a new field, hold Right Shift + R for 1 second in the cab!"
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: TRIP_COUNTER"
    elseif name == "CHOPPER" or name == "STRAW_CHOPPER" or name == "9" then
        local title = g_i18n:hasText("rhm_tut_chopper_title") and g_i18n:getText("rhm_tut_chopper_title") or "STRAW CHOPPER POWER"
        local msg = g_i18n:hasText("rhm_tut_chopper_msg") and g_i18n:getText("rhm_tut_chopper_msg") or
            "Chopping straw consumes an extra 15-20% of engine power compared to swathing. If you need more harvesting speed on " .. "dense crops, switch to laying a swath."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: STRAW_CHOPPER"
    elseif name == "CALIB_WARN" or name == "CALIBRATION_WARN" or name == "10" then
        local title = g_i18n:hasText("rhm_tut_calib_warn_title") and g_i18n:getText("rhm_tut_calib_warn_title") or "COMBINE CALIBRATION"
        local msg = string.format(g_i18n:hasText("rhm_tut_calib_warn_msg") and g_i18n:getText("rhm_tut_calib_warn_msg") or
            "The combine is not yet calibrated for %s! Operating with unadjusted clearance, rotor speed, or sieves causes extra " ..
            "engine load and severe grain losses. Press Right Shift + K to adjust your settings.", "WHEAT")
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: CALIBRATION_WARN"
    elseif name == "CALIB_OK" or name == "CALIBRATION_OK" or name == "11" then
        local title = g_i18n:hasText("rhm_tut_calib_ok_title") and g_i18n:getText("rhm_tut_calib_ok_title") or "OPTIMAL CALIBRATION VERIFIED"
        local msg = string.format(g_i18n:hasText("rhm_tut_calib_ok_msg") and g_i18n:getText("rhm_tut_calib_ok_msg") or
            "All combine threshing and cleaning mechanisms are calibrated within optimal tolerance for %s. Operating at maximum " .. "efficiency!", "WHEAT")
        self:showNotification(title, msg, 6000, false)
        return "Displayed hint: CALIBRATION_OK"
    elseif name == "WEED" or name == "WEED_LOAD" or name == "12" then
        local title = g_i18n:hasText("rhm_tut_weed_title") and g_i18n:getText("rhm_tut_weed_title") or "WEED RESISTANCE"
        local msg = g_i18n:hasText("rhm_tut_weed_msg") and g_i18n:getText("rhm_tut_weed_msg") or
            "Dense green weed patches under the cutterbar significantly increase cutting resistance and drum drag (+15-25% " ..
            "load). The speed controller slows down automatically to prevent intake clogging."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: WEED_RESISTANCE"
    elseif name == "SLOPE" or name == "SLOPE_LOSS" or name == "13" then
        local title = g_i18n:hasText("rhm_tut_slope_title") and g_i18n:getText("rhm_tut_slope_title") or "SLOPE CROP LOSS"
        local msg = g_i18n:hasText("rhm_tut_slope_msg") and g_i18n:getText("rhm_tut_slope_msg") or
            "Operating on hillside slopes tilts the cleaning shoe, causing grain to pool on one side of the chaffer and cascade " ..
            "out with the chaff. Reduce ground speed on cross-slopes to minimize losses."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: SLOPE_LOSS"
    elseif name == "WEAR" or name == "WEAR_LOSS" or name == "14" then
        local title = g_i18n:hasText("rhm_tut_wear_title") and g_i18n:getText("rhm_tut_wear_title") or "CUTTER & KNIFE WEAR"
        local msg = g_i18n:hasText("rhm_tut_wear_msg") and g_i18n:getText("rhm_tut_wear_msg") or
            "Worn cutterbar knife sections and dull threshing elements increase intake drag and cause grain shattering losses at " ..
            "the header. Service your machinery at the workshop to restore peak performance."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: WEAR_LOSS"
    elseif name == "CLOG" or name == "CLOGGING" or name == "15" then
        local title = g_i18n:hasText("rhm_tut_clog_title") and g_i18n:getText("rhm_tut_clog_title") or "FEEDER CLOGGING"
        local msg = g_i18n:hasText("rhm_tut_clog_msg") and g_i18n:getText("rhm_tut_clog_msg") or
            "Prolonged overload or wet/weedy crops can trigger the slip clutch or jam the feeder. Stop completely and hold Right Shift + B to reverse and clear it."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: CLOGGING_INTRO"
    elseif name == "QUALITY" or name == "GRAIN_QUALITY" or name == "16" then
        local title = g_i18n:hasText("rhm_tut_quality_title") and g_i18n:getText("rhm_tut_quality_title") or "GRAIN QUALITY & GRADING"
        local msg = g_i18n:hasText("rhm_tut_quality_msg") and g_i18n:getText("rhm_tut_quality_msg") or
            "Harvested grain, roots, and grapes/olives are tracked as Classes 1–4 (+5% / 0% / -8% / -16% at sale). Quality blends cleanly through trailers and silos."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: GRAIN_QUALITY"
    elseif name == "STRATEGIES" or name == "ASYM_STRATEGIES" or name == "17" then
        local title = g_i18n:hasText("rhm_tut_strategies_title") and g_i18n:getText("rhm_tut_strategies_title") or "COUPLED CALIBRATION & STRATEGIES"
        local msg = g_i18n:hasText("rhm_tut_strategies_msg") and g_i18n:getText("rhm_tut_strategies_msg") or
            "Rotor/concave and fan/sieve sliders interact: tighter threshing cuts loss but raises cracked grain; "
            .. "stronger airflow cleans trash but risks blow-over. Tier 3 shows +/- Advisor hints; "
            .. "Tier 4 adds Balanced, Quality, and Max Throughput strategies with Auto-Trim."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: ASYM_STRATEGIES"
    elseif name == "PROBE" or name == "HANDHELD_PROBE" or name == "18" then
        local title = g_i18n:hasText("rhm_tut_probe_title") and g_i18n:getText("rhm_tut_probe_title") or "MOISTURE & QUALITY PROBE"
        local msg = g_i18n:hasText("rhm_tut_probe_msg") and g_i18n:getText("rhm_tut_probe_msg") or
            "Hold Left Mouse Button to scan standing crops, combine hoppers, trailers, silos, soil, or windrows. The grain meter also reads Quality Class, Trash %, and Cracked % in storage."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: HANDHELD_PROBE"
    elseif name == "OVERDRY" or name == "OVERDRY_CROP" or name == "19" then
        local title = g_i18n:hasText("rhm_tut_overdry_title") and g_i18n:getText("rhm_tut_overdry_title") or "OVER-DRY CROP RISK"
        local msg = g_i18n:hasText("rhm_tut_overdry_msg") and g_i18n:getText("rhm_tut_overdry_msg") or
            "Crop moisture dropped below the safe drying floor! Over-dry kernels shatter and crack more easily. Lower rotor RPM or open the concave slightly in Shift+K."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: OVERDRY_CROP"
    elseif name == "STICKY_SOIL" or name == "STICKY" or name == "20" then
        local title = g_i18n:hasText("rhm_tut_sticky_soil_title") and g_i18n:getText("rhm_tut_sticky_soil_title") or "STICKY WET SOIL"
        local msg = g_i18n:hasText("rhm_tut_sticky_soil_msg") and g_i18n:getText("rhm_tut_sticky_soil_msg") or
            "Wet soil clings to tubers and roots, raising Dirt Tare % and dragging down Quality Class. Wait for drier soil or increase cleaning blower/roller speed."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: STICKY_SOIL"
    elseif name == "CONTRACT_TIER" or name == "CONTRACT" or name == "21" then
        local title = g_i18n:hasText("rhm_tut_contract_tier_title") and g_i18n:getText("rhm_tut_contract_tier_title") or "CONTRACT COMBINE PACKAGE"
        local msg = g_i18n:hasText("rhm_tut_contract_tier_msg") and g_i18n:getText("rhm_tut_contract_tier_msg") or
            "Borrowed contract combines spawn with their own electronics package (Tier 1–4). Contract grain is protected from elevator quality bonuses and penalties."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: CONTRACT_TIER"
    else
        return "Unknown hint name. Available: welcome, overload, loss, moisture, headland, upgrade, hud, trip, chopper, "
            .. "calib_warn, calib_ok, weed, slope, wear, clog, quality, strategies, probe, overdry, sticky_soil, contract_tier (or 1..21)"
    end
end

function RHM_NotificationManager:consoleCommandResetHints()
    self.seenTutorials = {}
    RHM_NotificationManager.seenTutorials = self.seenTutorials
    self.cooldownTimer = 0
    if self.settings and self.settings.save then
        self.settings:save()
    end
    rhm_log("RHM [NotificationManager]: Reset all seen tutorials via console command")
    return "All tutorial hints have been reset and will trigger naturally again."
end

function RHM_NotificationManager.getIsCutterActive(combineVehicle)
    if not combineVehicle then return false end

    if rhm_Combine and rhm_Combine.getIsCutterWorking then
        return rhm_Combine.getIsCutterWorking(combineVehicle)
    end

    local spec_combine = combineVehicle.spec_combine
    if spec_combine and spec_combine.attachedCutters then
        for cutter, _ in pairs(spec_combine.attachedCutters) do
            if cutter.spec_cutter then
                local isLowered = (cutter.getIsLowered and cutter:getIsLowered(false))
                if cutter:getIsTurnedOn() and isLowered then
                    return true
                end
            end
        end
    end

    if combineVehicle.spec_cutter then
        local isLowered = (combineVehicle.getIsLowered and combineVehicle:getIsLowered(false))
        if combineVehicle:getIsTurnedOn() and isLowered then
            return true
        end
    end

    return false
end

---EN: Main update tick for managing timer and cascading onboarding tutorials
function RHM_NotificationManager:update(dt, combineVehicle)
    -- Poll gamepad dismiss
    self:updateInput()

    -- 1. Advance active notification timer
    if self.activeNotification then
        self.activeNotification.timer = self.activeNotification.timer + dt
        if not self.activeNotification.isPersistent and self.activeNotification.timer >= self.activeNotification.durationMs then
            self:dismissNotification()
        end
        return
    end

    -- 2. Respect settings toggle
    if self.settings and self.settings.getEnableTutorials and not self.settings:getEnableTutorials() then
        return
    end

    -- 3. Decrement cooldown between tutorial hints
    if self.cooldownTimer > 0 then
        self.cooldownTimer = self.cooldownTimer - dt
        return
    end

    -- 4. Only evaluate triggers if player is controlling an active combine
    if not combineVehicle then return end
    local spec = combineVehicle.spec_rhm_Combine
    if not spec or not spec.data then
        return
    end

    local isCutterActive = RHM_NotificationManager.getIsCutterActive(combineVehicle)
    local speed = (combineVehicle.getLastSpeed and combineVehicle:getLastSpeed()) or 0
    local isHarvesting = isCutterActive and speed > 0.5
    local load = (spec.data and spec.data.load) or 0
    local cropLoss = (spec.data and spec.data.cropLoss) or 0
    local moisture = (spec.data and spec.data.moisture) or 0

    if isHarvesting then
        self.harvestActiveRunTime = self.harvestActiveRunTime + dt
        if spec.packageLevel == 1 then
            self.cumulativeTier1HarvestTime = self.cumulativeTier1HarvestTime + dt
        end
    else
        self.harvestActiveRunTime = math.max(0, self.harvestActiveRunTime - dt * 0.5)
    end

    -- =========================================================================
    -- CASCADING TUTORIAL TRIGGERS (Priority order, max 1 trigger per check)
    -- =========================================================================

    -- TRIGGER 1: First Harvest / Welcome (triggers upon boarding combine)
    if not self.seenTutorials["WELCOME"] then
        local title = "REALISTIC HARVESTING"
        local msg = g_i18n:hasText("rhm_tut_welcome_msg") and g_i18n:getText("rhm_tut_welcome_msg") or
            "Harvesting speed is now dynamically controlled by crop density, engine power, and moisture. Press Right Shift + K to open " .. "the combine calibration terminal."
        self:showNotification(title, msg, 0, true, "WELCOME")
        return
    end

    -- TRIGGER 1B: External Environmental Moisture Mod Detected while Built-in Mode is Active
    if not self.seenTutorials["EXT_MOISTURE_DETECTED"]
        and RHM_MoistureAdapter ~= nil
        and RHM_MoistureAdapter.getMoistureSourceMode ~= nil
        and RHM_MoistureAdapter.getMoistureSourceMode() == 1
        and RHM_MoistureAdapter.getProvider ~= nil
        and RHM_MoistureAdapter.getProvider() ~= nil then
        local title = (g_i18n and g_i18n:hasText("rhm_tut_ext_moisture_title")) and g_i18n:getText("rhm_tut_ext_moisture_title") or "EXTERNAL MOISTURE MOD DETECTED"
        local msg = (g_i18n and g_i18n:hasText("rhm_tut_ext_moisture_msg")) and g_i18n:getText("rhm_tut_ext_moisture_msg") or
            ("An external moisture mod is active in this savegame. Realistic Harvesting uses its own built-in moisture engine by default; "
            .. "to synchronize grain moisture readings with your external mod, switch Moisture Source to 'External Sync' in Game Settings.")
        self:showNotification(title, msg, 0, true, "EXT_MOISTURE_DETECTED")
        return
    end

    local isArcadeMotor = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.difficultyMotor == 1)
    local isArcadeLoss = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.difficultyLoss == 1)

    -- TRIGGER 2: Crop Settings Calibration Check (after 3.5s steady harvesting on active crop)
    local memory = spec.combineMemory
    local cropName = (memory and memory.currentCrop) or (spec.loadCalculator and spec.loadCalculator.currentCrop)
    if isHarvesting and self.harvestActiveRunTime >= 3500 and cropName and cropName ~= "" and cropName ~= "UNKNOWN" then
        local calTutKey = "CALIB_" .. tostring(cropName)
        if not self.seenTutorials[calTutKey] and memory then
            local _, _, warnings = memory:checkSettingsForCrop(cropName, nil, true)
            local isCalibrated = memory.calibratedCrops and memory.calibratedCrops[cropName]
            local cropTitle = (RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase:getCropTitle(cropName)) or cropName

            if (warnings and #warnings > 0) or not isCalibrated then
                local title = g_i18n:hasText("rhm_tut_calib_warn_title") and g_i18n:getText("rhm_tut_calib_warn_title") or "COMBINE CALIBRATION"
                local msg
                if warnings and #warnings > 0 then
                    local badParams = {}
                    local mTypeWarn = (spec and spec.machineType) or (spec and spec.combineMemory and spec.combineMemory.machineType) or "grain"
                    for _, w in ipairs(warnings) do
                        local pLabel = nil
                        if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getParamLabel then
                            pLabel = RHM_CombineSettingsDatabase:getParamLabel(mTypeWarn, w.param)
                        end
                        if not pLabel or pLabel == "" then
                            local pKey = "rhm_ui_" .. tostring(w.param)
                            if w.param == "concave" or w.param == "feeder" then pKey = "rhm_ui_feeder_speed"
                            elseif w.param == "rotor" then pKey = "rhm_ui_rotor_speed"
                            elseif w.param == "fan" then pKey = "rhm_ui_fan_speed"
                            elseif w.param == "upperSieve" then pKey = "rhm_ui_upper_sieve"
                            elseif w.param == "lowerSieve" then pKey = "rhm_ui_lower_sieve"
                            end
                            pLabel = (g_i18n:hasText(pKey) and g_i18n:getText(pKey)) or w.param
                        end
                        table.insert(badParams, pLabel)
                        if #badParams >= 2 then break end
                    end
                    local paramStr = table.concat(badParams, ", ")
                    local template = g_i18n:hasText("rhm_tut_calib_warn_params_msg") and g_i18n:getText("rhm_tut_calib_warn_params_msg") or
                        "Suboptimal settings detected for %s (%s out of tolerance)! Operating with misaligned components causes high power " ..
                        "drag and crop losses. Press Right Shift + K to calibrate."
                    msg = string.format(template, cropTitle, paramStr)
                else
                    local template = g_i18n:hasText("rhm_tut_calib_warn_msg") and g_i18n:getText("rhm_tut_calib_warn_msg") or
                        "The combine is not yet calibrated for %s! Operating with unadjusted clearance, rotor speed, or sieves causes extra " ..
                        "engine load and severe grain losses. Press Right Shift + K to adjust your settings."
                    msg = string.format(template, cropTitle)
                end
                self:showNotification(title, msg, 0, true, calTutKey)
                return
            else
                local title = g_i18n:hasText("rhm_tut_calib_ok_title") and g_i18n:getText("rhm_tut_calib_ok_title") or "OPTIMAL CALIBRATION VERIFIED"
                local template = g_i18n:hasText("rhm_tut_calib_ok_msg") and g_i18n:getText("rhm_tut_calib_ok_msg") or
                    "All combine threshing and cleaning mechanisms are calibrated within optimal tolerance for %s. Operating at maximum " .. "efficiency!"
                local msg = string.format(template, cropTitle)
                self:showNotification(title, msg, 6000, true, calTutKey)
                return
            end
        end
    end

    -- TRIGGER 3: Engine Overload (> 98%)
    if not isArcadeMotor and not self.seenTutorials["OVERLOAD"] and isHarvesting and load >= 98 then
        local title = g_i18n:hasText("rhm_tut_overload_title") and g_i18n:getText("rhm_tut_overload_title") or "ENGINE OVERLOAD"
        local msg = g_i18n:hasText("rhm_tut_overload_msg") and g_i18n:getText("rhm_tut_overload_msg") or
            "The combine is operating at peak capacity! The hydrostatic drive automatically slows down to protect the drum. In " ..
            "extreme overloads, the threshing unit may clog."
        self:showNotification(title, msg, 0, true, "OVERLOAD")
        return
    end

    -- TRIGGER 4: Excessive Crop Loss (> 1.5%)
    if not isArcadeLoss and not self.seenTutorials["LOSS"] and isHarvesting and cropLoss > 1.5 then
        local title = g_i18n:hasText("rhm_tut_loss_title") and g_i18n:getText("rhm_tut_loss_title") or "CROP LOSS"
        local msg = g_i18n:hasText("rhm_tut_loss_msg") and g_i18n:getText("rhm_tut_loss_msg") or
            "Excessive crop loss detected! Rotor speed, fan airflow, or sieve openings are misaligned for this crop. Press " .. "Right Shift + K to adjust your calibration settings."
        self:showNotification(title, msg, 0, true, "LOSS")
        return
    end

    -- TRIGGER 5: High Moisture / Muddy Soil (respects per-crop limits and enableMoisture)
    local isMoistureEnabled = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false)
    local weather = g_currentMission and g_currentMission.environment and g_currentMission.environment.weather
    local isRaining = weather and weather.getIsRaining
        and (not RHM_MoistureSystem or not RHM_MoistureSystem.isNativeWeatherReady or RHM_MoistureSystem.isNativeWeatherReady(weather))
        and weather:getIsRaining() or false
    local mType = spec.machineType or (spec.combineMemory and spec.combineMemory.machineType) or "grain"
    if isMoistureEnabled and mType ~= "forage" and mType ~= "cotton" and not self.seenTutorials["MOISTURE"] and isHarvesting then
        local mLimit = (spec.data and spec.data.moistureLimit) or 14.5
        local mMode = (spec.data and spec.data.moistureMode) or ((mType == "root") and "soil" or "grain")
        local strawRatio = (spec.data and spec.data.strawWetnessRatio) or 0.0
        local isHighMoisture = false
        if mMode == "soil" then
            isHighMoisture = (moisture > (mLimit + 1.5))
        else
            isHighMoisture = (moisture > (mLimit + 0.5)) or (strawRatio > 0.55) or isRaining
        end
        if isHighMoisture then
            local title = g_i18n:hasText("rhm_tut_moisture_title") and g_i18n:getText("rhm_tut_moisture_title") or "HIGH MOISTURE"
            local msg = g_i18n:hasText("rhm_tut_moisture_msg") and g_i18n:getText("rhm_tut_moisture_msg") or
                "Damp straw and grain require significantly more horsepower to thresh, reducing your harvesting speed and increasing " ..
                "loss risk. Harvest during dry conditions for optimal efficiency."
            self:showNotification(title, msg, 0, true, "MOISTURE")
            return
        end
    end

    -- TRIGGER 6: Weed Resistance (dense weed biomass >= 20%)
    local isWeedEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedLoad ~= false)
    local weedRatio = (spec.data and spec.data.weedRatio) or (spec.loadCalculator and spec.loadCalculator.currentWeedRatio) or 0
    if not isArcadeMotor and not self.seenTutorials["WEED_LOAD"] and isHarvesting and isWeedEnabled and weedRatio >= 0.20 then
        local title = g_i18n:hasText("rhm_tut_weed_title") and g_i18n:getText("rhm_tut_weed_title") or "WEED RESISTANCE"
        local msg = g_i18n:hasText("rhm_tut_weed_msg") and g_i18n:getText("rhm_tut_weed_msg") or
            "Dense green weed patches under the cutterbar significantly increase cutting resistance and drum drag (+15-25% " ..
            "load). The speed controller slows down automatically to prevent intake clogging."
        self:showNotification(title, msg, 0, true, "WEED_LOAD")
        return
    end

    -- TRIGGER 7: Slope Losses (> 7 deg lateral tilt)
    local isSlopeEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableSlopeLoss ~= false)
    local slopeAngle = spec.data.slopeAngle or (spec.loadCalculator and spec.loadCalculator.smoothedSlopeAngle) or 0
    if not isArcadeLoss and not self.seenTutorials["SLOPE_LOSS"] and isHarvesting and isSlopeEnabled and slopeAngle >= 7.0 then
        local title = g_i18n:hasText("rhm_tut_slope_title") and g_i18n:getText("rhm_tut_slope_title") or "SLOPE CROP LOSS"
        local msg = g_i18n:hasText("rhm_tut_slope_msg") and g_i18n:getText("rhm_tut_slope_msg") or
            "Operating on hillside slopes tilts the cleaning shoe, causing grain to pool on one side of the chaffer and cascade " ..
            "out with the chaff. Reduce ground speed on cross-slopes to minimize losses."
        self:showNotification(title, msg, 0, true, "SLOPE_LOSS")
        return
    end

    -- TRIGGER 8: Cutter & Knife Wear (wear loss >= 0.6% or cutter damage >= 40%)
    local isWearEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWearLoss ~= false)
    local wearLoss = spec.data.wearLoss or (spec.loadCalculator and spec.loadCalculator.wearLoss) or 0
    local cutterDamage = 0
    if combineVehicle.getAttachedImplements then
        for _, impl in pairs(combineVehicle:getAttachedImplements()) do
            if impl.object and impl.object.getDamageAmount then
                cutterDamage = math.max(cutterDamage, impl.object:getDamageAmount())
            end
        end
    end
    if not isArcadeLoss and not self.seenTutorials["WEAR_LOSS"] and isHarvesting and isWearEnabled and (wearLoss >= 0.6 or cutterDamage >= 0.40) then
        local title = g_i18n:hasText("rhm_tut_wear_title") and g_i18n:getText("rhm_tut_wear_title") or "CUTTER & KNIFE WEAR"
        local msg = g_i18n:hasText("rhm_tut_wear_msg") and g_i18n:getText("rhm_tut_wear_msg") or
            "Worn cutterbar knife sections and dull threshing elements increase intake drag and cause grain shattering losses at " ..
            "the header. Service your machinery at the workshop to restore peak performance."
        self:showNotification(title, msg, 0, true, "WEAR_LOSS")
        return
    end

    -- TRIGGER 9: Headland Turn Speed Memory (cutter raised after >= 8s harvest)
    if not self.seenTutorials["HEADLAND"] and not isCutterActive and self.harvestActiveRunTime >= 8000 then
        local title = g_i18n:hasText("rhm_tut_headland_title") and g_i18n:getText("rhm_tut_headland_title") or "WORKING SPEED MEMORY"
        local msg = g_i18n:hasText("rhm_tut_headland_msg") and g_i18n:getText("rhm_tut_headland_msg") or
            "The combine automatically remembers your cruising harvest speed across field turns. When lowering the header for " ..
            "the next row, it will smoothly accelerate back to this speed."
        self:showNotification(title, msg, 0, true, "HEADLAND")
        return
    end

    -- TRIGGER 10: Upgrade Tiers (2 cumulative minutes on Tier 1 combine)
    if not self.seenTutorials["UPGRADE_TIERS"] and spec.packageLevel == 1 and self.cumulativeTier1HarvestTime >= 120000 then
        local title = g_i18n:hasText("rhm_tut_upgrade_title") and g_i18n:getText("rhm_tut_upgrade_title") or "UPGRADE PACKAGES"
        local msg = g_i18n:hasText("rhm_tut_upgrade_msg") and g_i18n:getText("rhm_tut_upgrade_msg") or
            "Harvester upgrade packages are available at the vehicle shop: Tier 2 (Loss Sensors), Tier 3 (Yield & Moisture " ..
            "Telemetry), and Tier 4 (Auto-Optimize Pro)."
        self:showNotification(title, msg, 0, true, "UPGRADE_TIERS")
        return
    end

    -- TRIGGER 11: Interactive HUD Drag & Docking (after active harvesting run time >= 25s)
    if not self.seenTutorials["HUD_DRAG"] and self.harvestActiveRunTime >= 25000 then
        local title = g_i18n:hasText("rhm_tut_hud_drag_title") and g_i18n:getText("rhm_tut_hud_drag_title") or "INTERACTIVE HUD"
        local msg = g_i18n:hasText("rhm_tut_hud_drag_msg") and g_i18n:getText("rhm_tut_hud_drag_msg") or
            "Press Middle Mouse Button (MMB) to unlock the cursor, then hold Left Mouse Button (LMB) to drag the HUD or snap it " .. "beneath the F1 menu and screen edges."
        self:showNotification(title, msg, 0, true, "HUD_DRAG")
        return
    end

    -- TRIGGER 12: Field Job Counter & Quick Reset (accumulated area >= 0.15 ha)
    local tripArea = (spec.trip and spec.trip.harvestedAreaHa) or 0
    if not self.seenTutorials["TRIP_COUNTER"] and tripArea >= 0.15 then
        local title = g_i18n:hasText("rhm_tut_trip_title") and g_i18n:getText("rhm_tut_trip_title") or "FIELD JOB COUNTER"
        local msg = g_i18n:hasText("rhm_tut_trip_msg") and g_i18n:getText("rhm_tut_trip_msg") or
            "Press Right Shift + J to view your field yield summary, financial loss analysis, and fleet status. To quickly reset the " ..
            "counter for a new field, hold Right Shift + R for 1 second in the cab!"
        self:showNotification(title, msg, 0, true, "TRIP_COUNTER")
        return
    end

    -- TRIGGER 13: Straw Chopper Power Consumption (straw chopper active + high load >= 85%)
    local isChopperActive = (spec.data and spec.data.isStrawChopperActive) or (spec.loadCalculator and spec.loadCalculator.isStrawChopperActive) or false
    if not self.seenTutorials["STRAW_CHOPPER"] and isHarvesting and isChopperActive and load >= 85 then
        local title = g_i18n:hasText("rhm_tut_chopper_title") and g_i18n:getText("rhm_tut_chopper_title") or "STRAW CHOPPER POWER"
        local msg = g_i18n:hasText("rhm_tut_chopper_msg") and g_i18n:getText("rhm_tut_chopper_msg") or
            "Chopping straw consumes an extra 15-20% of engine power compared to swathing. If you need more harvesting speed on " .. "dense crops, switch to laying a swath."
        self:showNotification(title, msg, 0, true, "STRAW_CHOPPER")
        return
    end

    -- TRIGGER 14: Clogging & Feeder Slip Clutch Onboarding
    local clogState = (spec.data and spec.data.clogState) or 0
    if not self.seenTutorials["CLOGGING_INTRO"] and clogState >= 2 then
        local title = (g_i18n and g_i18n:hasText("rhm_tut_clog_title")) and g_i18n:getText("rhm_tut_clog_title") or "FEEDER CLOGGING"
        local msg = (g_i18n and g_i18n:hasText("rhm_tut_clog_msg")) and g_i18n:getText("rhm_tut_clog_msg") or
            "Prolonged overload or wet/weedy crops can trigger the slip clutch or jam the feeder. "
                .. "Stop completely and hold Right Shift + B to reverse and clear it "
                .. "(in Realistic mode, full jams must be cleared on foot near the header with Right Shift + C)."
        self:showNotification(title, msg, 0, true, "CLOGGING_INTRO")
        return
    end

    -- TRIGGER 15: Borrowed contract combine Tier 1-4 onboarding
    if not self.seenTutorials["CONTRACT_TIER"]
        and RHM_HarvestTracker and RHM_HarvestTracker.isMissionCombine
        and RHM_HarvestTracker.isMissionCombine(combineVehicle) then
        self:triggerEventTutorial(
            "CONTRACT_TIER",
            "rhm_tut_contract_tier_title", "CONTRACT COMBINE PACKAGE",
            "rhm_tut_contract_tier_msg",
            "Borrowed contract combines spawn with their own electronics package (Tier 1–4). Contract grain is protected from elevator quality bonuses and penalties.",
            0
        )
        return
    end

    -- TRIGGER 16: Grain Quality Classes & Elevator Grading onboarding
    local qMode = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.grainQualityMode) or 3
    if not self.seenTutorials["GRAIN_QUALITY"] and qMode >= 2
        and (mType == "grain" or mType == "root" or mType == "grape" or mType == "olive")
        and ((spec.trip and (spec.trip.harvestedLiters or 0) >= 500)
            or (spec.data and (spec.data.grainGrade or 0) >= 1 and isHarvesting and self.harvestActiveRunTime >= 8000)) then
        self:triggerEventTutorial(
            "GRAIN_QUALITY",
            "rhm_tut_quality_title", "GRAIN QUALITY & GRADING",
            "rhm_tut_quality_msg",
            "Harvested grain, roots, and grapes/olives are tracked as Classes 1–4 (+5% / 0% / -8% / -16% at sale). Quality blends cleanly through trailers and silos.",
            0
        )
        return
    end

    -- TRIGGER 17: Over-dry crop shattering/cracking risk (< minDry)
    local mMinDry = (spec.data and spec.data.moistureMinDry) or 0
    if isMoistureEnabled and mType == "grain" and not self.seenTutorials["OVERDRY_CROP"]
        and isHarvesting and moisture > 0.1 and mMinDry > 0 and moisture < (mMinDry - 0.3) then
        self:triggerEventTutorial(
            "OVERDRY_CROP",
            "rhm_tut_overdry_title", "OVER-DRY CROP RISK",
            "rhm_tut_overdry_msg",
            "Crop moisture dropped below the safe drying floor! Over-dry kernels shatter and crack more easily. Lower rotor RPM or open the concave slightly in Shift+K.",
            0
        )
        return
    end

    -- TRIGGER 18: Sticky/wet soil dirt tare warning for root crops
    local soilWetRatio = (spec.data and spec.data.soilWetnessRatio) or 0
    if isMoistureEnabled and mType == "root" and not self.seenTutorials["STICKY_SOIL"]
        and isHarvesting and soilWetRatio > 0.36 then
        self:triggerEventTutorial(
            "STICKY_SOIL",
            "rhm_tut_sticky_soil_title", "STICKY WET SOIL",
            "rhm_tut_sticky_soil_msg",
            "Wet soil clings to tubers and roots, raising Dirt Tare % and dragging down Quality Class. Wait for drier soil or increase cleaning blower/roller speed.",
            0
        )
        return
    end
end

---EN: Event-driven one-shot tutorial trigger usable outside the combine tick (probes, Shift+K, etc.).
---UA: Подієвий одноразовий тригер підказки, придатний поза тіком комбайна (щупи, Shift+K тощо).
function RHM_NotificationManager:triggerEventTutorial(tutKey, titleKey, titleFallback, msgKey, msgFallback, durationMs)
    if self.activeNotification ~= nil then
        return false
    end
    if self.settings and self.settings.getEnableTutorials and not self.settings:getEnableTutorials() then
        return false
    end
    if (self.cooldownTimer or 0) > 0 then
        return false
    end
    if self.seenTutorials and self.seenTutorials[tutKey] then
        return false
    end
    local title = (g_i18n and g_i18n:hasText(titleKey)) and g_i18n:getText(titleKey) or titleFallback
    local msg = (g_i18n and g_i18n:hasText(msgKey)) and g_i18n:getText(msgKey) or msgFallback
    self:showNotification(title, msg, durationMs or 0, true, tutKey)
    return true
end
