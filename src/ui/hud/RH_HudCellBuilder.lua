-- EN: Active cell telemetry builder (Compact 4-Cell / Yield Monitor 8-Cell) for RHMDraggableHUD.
--     Attaches RHMDraggableHUD:buildActiveCells directly to preserve integrity baseline references.
-- UA: Побудовник активних комірок телеметрії (4/8 клітинок) для RHMDraggableHUD.
--     Додає RHMDraggableHUD:buildActiveCells напряму зі збереженням базової цілісності.

function RHMDraggableHUD:buildActiveCells()
    local cells = {}
    local hudStyle = (self.settings and self.settings.hudStyle) or 2
    local unitSystem = (RHM_UnitConverter and RHM_UnitConverter.getActiveSystem and RHM_UnitConverter.getActiveSystem()) or (self.settings and self.settings.unitSystem) or 1
    local fruitType = nil
    if self.vehicle and self.vehicle.spec_combine then
        fruitType = self.vehicle.spec_combine.lastValidInputFruitType
    end

    local machineType = nil
    local packageLevel = 1
    if self.vehicle and self.vehicle.spec_rhm_Combine then
        machineType = self.vehicle.spec_rhm_Combine.machineType
        packageLevel = self.vehicle.spec_rhm_Combine.packageLevel or 1
    end
    local isStrictTier = (not self.settings) or (self.settings.tierProgressionMode ~= 2)
    local hasEarlyClog = (not isStrictTier) or (packageLevel >= 2)
    local hasTelemetryT3 = (not isStrictTier) or (packageLevel >= 3)

    local farmId = (self.vehicle and self.vehicle.getOwnerFarmId and self.vehicle:getOwnerFarmId()) or 1
    local trip = (self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.trip)
    local hasTripData = trip and ((trip.harvestedLiters or 0) > 0 or (trip.harvestedAreaHa or 0) > 0.001 or (trip.sessionDuration or 0) > 0)
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local machineKey = self.vehicle and RHM_HarvestTracker.getMachineKey(self.vehicle)
    if (not hasTripData) and tracker and self.vehicle then
        local farm = tracker:getFarmData(farmId)
        local mTrip = nil
        if farm and farm.combineTrips then
            mTrip = farm.combineTrips[machineKey]
        end
        if mTrip then
            trip = mTrip
        elseif self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.trip then
            trip = self.vehicle.spec_rhm_Combine.trip
        elseif farm and farm.currentTrip and (machineKey ~= nil and farm.currentTrip.lastMachineKey == machineKey) then
            trip = farm.currentTrip
        end
        if trip and self.vehicle and self.vehicle.spec_rhm_Combine then
            self.vehicle.spec_rhm_Combine.trip = trip
        end
    end

    local rhm_getLocalizedUnit = RHM_UnitConverter.getLocalizedUnit

    local function rhm_getText(key, fallback)
        if key and g_i18n and g_i18n:hasText(key) then
            return g_i18n:getText(key)
        end
        return fallback or ""
    end

    local tripRank = nil
    local tripRankColor = nil
    local tripLossSubStr = nil
    local tripHarvestSubStr = nil
    local tripAreaSubStr = nil
    local tripAreaHa = (trip and trip.harvestedAreaHa) or 0
    local tripLiters = (trip and trip.harvestedLiters) or 0
    local tripMassKg = (trip and trip.harvestedMassKg) or (tripLiters * 0.75)
    local tripTons = tripMassKg * 0.001
    local tripDuration = (trip and trip.sessionDuration) or 0

    if trip and tripLiters > 0 then
        local rk = trip.efficiencyRank or "A"
        tripRank = rk
        tripRankColor = (RHM_UIColors and RHM_UIColors.getRankColor and RHM_UIColors.getRankColor(rk)) or {0.61, 0.85, 0.15, 1.0}

        local totalBio = tripLiters + (trip.lostLiters or 0)
        local tripLossPct = (totalBio > 0) and (((trip.lostLiters or 0) / totalBio) * 100.0) or 0
        tripLossSubStr = string.format("[%s] %.1f%%", rk, tripLossPct)

        if RHM_UnitConverter and RHM_UnitConverter.convertMass then
            local val, suffix = RHM_UnitConverter.convertMass(tripTons, unitSystem, fruitType, tripLiters)
            local locSuffix = rhm_getLocalizedUnit(suffix)
            if suffix == "bu" then
                tripHarvestSubStr = string.format("%.0f %s", val, locSuffix)
            else
                tripHarvestSubStr = string.format("%.1f %s", val, locSuffix)
            end
        else
            tripHarvestSubStr = string.format("%.1f %s", tripTons, rhm_getLocalizedUnit("t"))
        end

        if tripAreaHa > 0.005 then
            if RHM_UnitConverter and RHM_UnitConverter.convertArea then
                local val, suffix = RHM_UnitConverter.convertArea(tripAreaHa, unitSystem)
                local locSuffix = rhm_getLocalizedUnit(suffix)
                tripAreaSubStr = string.format("%.1f %s", val, locSuffix)
            else
                tripAreaSubStr = string.format("%.1f %s", tripAreaHa, rhm_getLocalizedUnit("ha"))
            end
        end
    end

    local grayCol = (RHM_UIColors and RHM_UIColors.GRAY) or {0.65, 0.68, 0.72, 1.0}
    local d = self.displayData or self.data

    -- ── 1. Cell 1: Engine Load (% <-> HP) ───────────────────────────
    if self.settings.showLoad == false then
        table.insert(cells, {
            iconName = "load",
            headerStr = rhm_getText("rhm_hud_hdr_load", "LOAD"),
            numStr = "--",
            unitStr = "OFF",
            color = grayCol
        })
    else
        local loadVal = d.load or 0
        local loadColor, indColor = self:getLoadColors(loadVal)
        local cState = d.clogState or 0
        local cLevel = d.clogLevel or 0
        local isClogRev = (d.isClogReversing or 0) > 0
        local clogBadge = nil
        local clogBadgeColor = nil
        local clogSubStr = nil

        if isClogRev and cLevel > 0 then
            local revTxt = rhm_getText("rhm_hud_clog_rev", "REV")
            clogBadge = string.format("%s %.0f%%", revTxt, cLevel)
            clogBadgeColor = {0.98, 0.80, 0.20, 1.0}
            clogSubStr = clogBadge
        elseif cState == 3 then
            clogBadge = rhm_getText("rhm_hud_clog_jam", "JAMMED")
            clogBadgeColor = {0.96, 0.24, 0.24, 1.0}
            loadColor = clogBadgeColor
            indColor = clogBadgeColor
            clogSubStr = clogBadge
        elseif cState == 2 then
            local blinkOn = ((math.floor((g_time or 0) / 350)) % 2) == 0
            local slipTxt = rhm_getText("rhm_hud_clog_slip", "SLIP")
            clogBadge = string.format("%s %.0f%%", slipTxt, cLevel)
            clogBadgeColor = blinkOn and {0.98, 0.35, 0.20, 1.0} or {0.98, 0.75, 0.18, 1.0}
            loadColor = clogBadgeColor
            indColor = clogBadgeColor
            clogSubStr = clogBadge
        elseif (cState == 1 or cLevel >= 15) and hasEarlyClog then
            local slugTxt = rhm_getText("rhm_hud_clog_slug", "CLOG")
            clogBadge = string.format("%s %.0f%%", slugTxt, cLevel)
            clogBadgeColor = {0.98, 0.72, 0.18, 1.0}
            clogSubStr = clogBadge
        end

        local mode1 = self.displayModes.cell1 or "load"
        if mode1 == "loadHp" then
            local calc = self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.loadCalculator
            local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp) or (calc and calc.lastEffectiveHp)
                or (calc and calc:getEnginePowerHp(self.vehicle)) or 0
            local locHp = rhm_getLocalizedUnit("HP")
            if effHp > 10 then
                local curHp = (loadVal / 100.0) * effHp
                table.insert(cells, {
                    iconName = "load",
                    headerStr = rhm_getText("rhm_hud_hdr_power", "POWER"),
                    headerBadge = clogBadge,
                    headerBadgeColor = clogBadgeColor,
                    numStr = string.format("%.0f", curHp),
                    unitStr = locHp,
                    subStr = clogSubStr or string.format("/ %.0f max", effHp),
                    subColor = clogBadgeColor or grayCol,
                    color = loadColor,
                    indicatorColor = indColor
                })
            else
                table.insert(cells, {
                    iconName = "load",
                    headerStr = rhm_getText("rhm_hud_hdr_load", "LOAD"),
                    headerBadge = clogBadge,
                    headerBadgeColor = clogBadgeColor,
                    numStr = string.format("%.0f%%", loadVal),
                    unitStr = "",
                    subStr = clogSubStr,
                    subColor = clogBadgeColor,
                    color = loadColor,
                    indicatorColor = indColor
                })
            end
        else
            table.insert(cells, {
                iconName = "load",
                headerStr = rhm_getText("rhm_hud_hdr_load", "LOAD"),
                headerBadge = clogBadge,
                headerBadgeColor = clogBadgeColor,
                numStr = string.format("%.0f%%", loadVal),
                unitStr = "",
                subStr = clogSubStr,
                subColor = clogBadgeColor,
                color = loadColor,
                indicatorColor = indColor
            })
        end
    end

    -- ── 2. Cell 2: Speed OR Crop Loss ──────────────────────────────
    local isCropLossEnabled = (self.settings and self.settings.enableCropLoss ~= false)
    local hasLossSensor = ((not isStrictTier) or (packageLevel >= 2)) and (machineType ~= "forage" and machineType ~= "cotton")
    local canShowLoss = hasLossSensor and isCropLossEnabled and (self.settings and self.settings.showCropLoss ~= false)

    local canShowSpeed = (not self.settings) or (self.settings.showSpeed ~= false)
    local mode2 = self.displayModes.cell2 or "loss"
    if mode2 == "loss" and not canShowLoss then
        mode2 = "speed"
    elseif mode2 ~= "loss" and mode2 ~= "speed" then
        mode2 = canShowLoss and "loss" or "speed"
    end

    if mode2 == "loss" then
        local lossVal = d.cropLoss or 0
        local lossStr = (lossVal > 0.05) and string.format("%.1f%%", lossVal) or "0.0%"
        local lossColor, indColor = self:getLossColors(lossVal)
        table.insert(cells, {
            iconName = "loss",
            headerStr = rhm_getText("rhm_hud_hdr_loss", "LOSS"),
            headerBadge = tripRank and string.format("[%s]", tripRank) or nil,
            headerBadgeColor = tripRankColor,
            numStr = lossStr,
            unitStr = "",
            subStr = tripLossSubStr,
            rankColor = tripRankColor,
            color = lossColor,
            indicatorColor = indColor
        })
    elseif not canShowSpeed then
        table.insert(cells, {
            iconName = "speed",
            headerStr = rhm_getText("rhm_hud_hdr_speed", "SPEED"),
            numStr = "--",
            unitStr = "OFF",
            color = grayCol
        })
    else
        local curSpeed = d.speed or 0
        local targetSpeed = (d.recommendedSpeed and d.recommendedSpeed > 0) and d.recommendedSpeed or (d.targetSpeed or 0)
        local dispSpeed = curSpeed
        local speedUnit = "km/h"
        if RHM_UnitConverter then
            dispSpeed, speedUnit = RHM_UnitConverter.convertSpeed(curSpeed, unitSystem)
        end
        local locSpeedUnit = rhm_getLocalizedUnit(speedUnit)
        local unitText = locSpeedUnit
        local subText = nil
        local targetBadge = nil
        if targetSpeed and targetSpeed > 0.5 then
            local dispTarget = targetSpeed
            if RHM_UnitConverter then
                dispTarget = RHM_UnitConverter.convertSpeed(targetSpeed, unitSystem)
            end
            subText = string.format("-> %.1f %s", dispTarget, locSpeedUnit)
            targetBadge = string.format("-> %.1f", dispTarget)
        end
        table.insert(cells, {
            iconName = "speed",
            headerStr = rhm_getText("rhm_hud_hdr_speed", "SPEED"),
            headerBadge = targetBadge,
            headerBadgeColor = grayCol,
            numStr = string.format("%.1f", dispSpeed),
            unitStr = unitText,
            subStr = subText,
            subColor = grayCol,
            color = {0.98, 0.98, 0.98, 1.0}
        })
    end

    -- ── 3. Cell 3: Moisture (Compact: Moisture <-> Weed; Expanded: Moisture)
    local isWeedLoadEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedLoad ~= false)
    local areWeedsInGame = (g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.weedsEnabled ~= false)
    local canShowWeeds = isWeedLoadEnabled and areWeedsInGame and (self.settings and self.settings.showWeeds ~= false)
    local canShowMoisture = (self.settings and self.settings.showMoisture ~= false and self.settings.enableMoisture ~= false)

    if hudStyle == 1 then
        -- Compact Mode: Cell 3 toggles between moisture and weed
        local mode3 = self.displayModes.cell3 or "moisture"
        if mode3 == "weed" and not canShowWeeds then
            mode3 = "moisture"
        elseif mode3 == "moisture" and not canShowMoisture then
            mode3 = canShowWeeds and "weed" or "moisture"
        end

        if not hasTelemetryT3 then
            local hdrKey = (mode3 == "weed") and "rhm_hud_hdr_weed" or "rhm_hud_hdr_moisture"
            local hdrDef = (mode3 == "weed") and "WEED" or "MOISTURE"
            table.insert(cells, {
                iconName = (mode3 == "weed") and "weed" or "moisture",
                headerStr = rhm_getText(hdrKey, hdrDef),
                numStr = "--",
                unitStr = "[T3]",
                color = grayCol
            })
        elseif mode3 == "weed" then
            local wVal = (d.weedRatio or 0) * 100
            local valStr = (wVal <= 0.05) and "0.0%" or string.format("%.1f%%", wVal)
            local whiteCol = (RHM_UIColors and RHM_UIColors.WHITE) or {1.0, 1.0, 1.0, 1.0}
            local greenCol = (RHM_UIColors and RHM_UIColors.GREEN) or {0.61, 0.85, 0.15, 1.0}
            local yellowCol = (RHM_UIColors and RHM_UIColors.YELLOW) or {0.95, 0.85, 0.12, 1.0}
            local redCol = (RHM_UIColors and RHM_UIColors.RED) or {0.96, 0.22, 0.20, 1.0}

            local textColor = whiteCol
            local indColor = greenCol
            if wVal > 20 then
                textColor = redCol
                indColor = redCol
            elseif wVal > 5 then
                textColor = whiteCol
                indColor = yellowCol
            end
            table.insert(cells, {
                iconName = "weed",
                headerStr = rhm_getText("rhm_hud_hdr_weed", "WEED"),
                numStr = valStr,
                unitStr = "",
                color = textColor,
                indicatorColor = indColor
            })
        elseif not canShowMoisture then
            table.insert(cells, {
                iconName = "moisture",
                headerStr = rhm_getText("rhm_hud_hdr_moisture", "MOISTURE"),
                numStr = "--",
                unitStr = "OFF",
                color = grayCol
            })
        else
            local vData = self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.data
            local mVal = d.moisture or 0
            local mLimit = (vData and vData.moistureLimit and vData.moistureLimit > 0) and vData.moistureLimit or 14.5
            local mMinDry = (vData and vData.moistureMinDry) or 0.0
            local mMode = (vData and vData.moistureMode) or "grain"
            local soilState = (vData and vData.soilState) or "optimal"
            local strawRatio = (vData and vData.strawWetnessRatio) or 0.0
            local valStr = (mVal <= 0.1) and "--" or string.format("%.1f%%", mVal)
            local mUnit = ""
            local mColor = {0.98, 0.98, 0.98, 1.0}
            local indColor = nil
            if mVal > 0.1 then
                if mMode == "soil" then
                    if soilState == "frozen" then
                        mUnit = "ICE"
                        mColor = {0.50, 0.88, 1.0, 1.0}
                        indColor = {0.42, 0.86, 1.0, 0.95}
                    elseif mVal > (mLimit + 6.0) then
                        mUnit = "SOIL"
                        mColor = {0.95, 0.28, 0.28, 1.0}
                        indColor = {0.95, 0.28, 0.28, 1.0}
                    elseif mVal > mLimit then
                        mUnit = "SOIL"
                        mColor = {0.98, 0.75, 0.20, 1.0}
                        indColor = {0.95, 0.80, 0.20, 0.95}
                    elseif mMinDry > 0 and mVal < mMinDry then
                        mUnit = "SOIL"
                        mColor = {0.98, 0.56, 0.16, 1.0}
                        indColor = {0.98, 0.56, 0.16, 0.95}
                    else
                        mUnit = "SOIL"
                        mColor = {0.45, 0.80, 0.98, 1.0}
                        indColor = {0.35, 0.75, 0.98, 0.95}
                    end
                else
                    if mVal > (mLimit + 4.0) then
                        mColor = {0.95, 0.28, 0.28, 1.0}
                        indColor = {0.95, 0.28, 0.28, 1.0}
                    elseif mVal > mLimit or strawRatio >= 0.45 then
                        mColor = {0.98, 0.75, 0.20, 1.0}
                        indColor = {0.95, 0.80, 0.20, 0.95}
                    elseif mMinDry > 0 and mVal < mMinDry then
                        mUnit = "DRY"
                        mColor = {0.98, 0.56, 0.16, 1.0}
                        indColor = {0.98, 0.56, 0.16, 0.95}
                    else
                        mColor = {0.45, 0.80, 0.98, 1.0}
                        indColor = {0.35, 0.75, 0.98, 0.95}
                    end
                end
            end
            table.insert(cells, {
                iconName = "moisture",
                headerStr = rhm_getText("rhm_hud_hdr_moisture", "MOISTURE"),
                numStr = valStr,
                unitStr = mUnit,
                color = mColor,
                indicatorColor = indColor
            })
        end

    else
        -- Expanded Mode: Cell 3 is Dedicated Moisture
        if not canShowMoisture then
            table.insert(cells, {
                iconName = "moisture",
                headerStr = rhm_getText("rhm_hud_hdr_moisture", "MOISTURE"),
                numStr = "--",
                unitStr = "OFF",
                color = grayCol
            })
        elseif not hasTelemetryT3 then
            table.insert(cells, {
                iconName = "moisture",
                headerStr = rhm_getText("rhm_hud_hdr_moisture", "MOISTURE"),
                numStr = "--",
                unitStr = "[T3]",
                color = grayCol
            })
        else
            local vData = self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.data
            local mVal = d.moisture or 0
            local mLimit = (vData and vData.moistureLimit and vData.moistureLimit > 0) and vData.moistureLimit or 14.5
            local mMinDry = (vData and vData.moistureMinDry) or 0.0
            local mMode = (vData and vData.moistureMode) or "grain"
            local soilState = (vData and vData.soilState) or "optimal"
            local strawRatio = (vData and vData.strawWetnessRatio) or 0.0
            local valStr = (mVal <= 0.1) and "--" or string.format("%.1f%%", mVal)
            local mUnit = ""
            local mColor = {0.98, 0.98, 0.98, 1.0}
            local indColor = nil
            local statusStr = ""
            if mVal > 0.1 then
                if mMode == "soil" then
                    if soilState == "frozen" then
                        mUnit = "ICE"
                        mColor = {0.50, 0.88, 1.0, 1.0}
                        indColor = {0.42, 0.86, 1.0, 0.95}
                        statusStr = "FROZEN"
                    elseif mVal > (mLimit + 6.0) then
                        mUnit = "SOIL"
                        mColor = {0.95, 0.28, 0.28, 1.0}
                        indColor = {0.95, 0.28, 0.28, 1.0}
                        statusStr = "MUD"
                    elseif mVal > mLimit then
                        mUnit = "SOIL"
                        mColor = {0.98, 0.75, 0.20, 1.0}
                        indColor = {0.95, 0.80, 0.20, 0.95}
                        statusStr = "STICKY"
                    elseif mMinDry > 0 and mVal < mMinDry then
                        mUnit = "SOIL"
                        mColor = {0.98, 0.56, 0.16, 1.0}
                        indColor = {0.98, 0.56, 0.16, 0.95}
                        statusStr = "DRY"
                    else
                        mUnit = "SOIL"
                        mColor = {0.45, 0.80, 0.98, 1.0}
                        indColor = {0.35, 0.75, 0.98, 0.95}
                        statusStr = "OPT"
                    end
                else
                    if mVal > (mLimit + 4.0) then
                        mColor = {0.95, 0.28, 0.28, 1.0}
                        indColor = {0.95, 0.28, 0.28, 1.0}
                        statusStr = "WET"
                    elseif mVal > mLimit then
                        mColor = {0.98, 0.75, 0.20, 1.0}
                        indColor = {0.95, 0.80, 0.20, 0.95}
                        statusStr = "DAMP"
                    elseif strawRatio >= 0.45 then
                        mColor = {0.98, 0.75, 0.20, 1.0}
                        indColor = {0.95, 0.80, 0.20, 0.95}
                        statusStr = "DEW"
                    elseif mMinDry > 0 and mVal < mMinDry then
                        mColor = {0.98, 0.56, 0.16, 1.0}
                        indColor = {0.98, 0.56, 0.16, 0.95}
                        statusStr = "DRY"
                    else
                        mColor = {0.45, 0.80, 0.98, 1.0}
                        indColor = {0.35, 0.75, 0.98, 0.95}
                        statusStr = "OPT"
                    end
                end
            end
            local isStatusMode = (self.displayModes.cell3 == "moistureStatus" and mVal > 0.1)
            local badgeStr = isStatusMode and string.format("[%s]", statusStr) or nil
            table.insert(cells, {
                iconName = "moisture",
                headerStr = rhm_getText("rhm_hud_hdr_moisture", "MOISTURE"),
                headerBadge = badgeStr,
                headerBadgeColor = mColor,
                numStr = valStr,
                unitStr = mUnit,
                subStr = badgeStr,
                subColor = mColor,
                color = mColor,
                indicatorColor = indColor
            })

        end
    end

    -- ── 4. Cell 4: Compact Mode: Production; Expanded Mode: Weeds ───
    if hudStyle == 1 then
        -- Compact Mode: Cycle Yield <-> Throughput <-> Work Rate
        local mode4 = self.displayModes.cell4 or "yield"
        if mode4 == "hectaresPerHour" then
            local haVal = d.hectaresPerHour or 0
            local dispArea = haVal
            local areaUnit = "ha/h"
            if RHM_UnitConverter and RHM_UnitConverter.convertArea then
                local areaVal, areaSuffix = RHM_UnitConverter.convertArea(haVal, unitSystem)
                dispArea = areaVal
                areaUnit = areaSuffix .. "/h"
            end
            local isStationary = (d.speed or 0) < 0.5
            local valStr = (isStationary or dispArea <= 0.05) and "0.0" or string.format("%.1f", dispArea)
            local locAreaUnit = rhm_getLocalizedUnit(areaUnit)
            table.insert(cells, {
                iconName = "area_rate",
                headerStr = rhm_getText("rhm_hud_hdr_area_rate", "WORK RATE"),
                headerBadge = "[LIVE]",
                headerBadgeColor = {0.35, 0.75, 0.98, 0.95},
                numStr = valStr,
                unitStr = locAreaUnit,
                subStr = "[LIVE]",
                subColor = {0.35, 0.75, 0.98, 0.95},
                color = {0.98, 0.98, 0.98, 1.0}
            })
        elseif mode4 == "avgHectaresPerHour" then
            local avgHa = 0
            if tripAreaHa > 0.005 and tripDuration > 10 then
                avgHa = tripAreaHa / (tripDuration / 3600.0)
            end
            local dispAvg = avgHa
            local areaUnit = "ha/h"
            if RHM_UnitConverter and RHM_UnitConverter.convertArea then
                local areaVal, areaSuffix = RHM_UnitConverter.convertArea(avgHa, unitSystem)
                dispAvg = areaVal
                areaUnit = areaSuffix .. "/h"
            end
            local valStr = (avgHa <= 0.05) and "0.0" or string.format("%.1f", dispAvg)
            local locAreaUnit = rhm_getLocalizedUnit(areaUnit)
            table.insert(cells, {
                iconName = "area_rate",
                headerStr = rhm_getText("rhm_hud_hdr_area_rate", "WORK RATE"),
                headerBadge = "[AVG]",
                headerBadgeColor = {0.95, 0.85, 0.12, 1.0},
                numStr = valStr,
                unitStr = locAreaUnit,
                subStr = "[AVG]",
                subColor = {0.95, 0.85, 0.12, 1.0},
                color = {0.98, 0.98, 0.98, 1.0}
            })
        elseif mode4 == "tonPerHour" then
            if not hasTelemetryT3 then
                table.insert(cells, {
                    iconName = "productivity",
                    headerStr = rhm_getText("rhm_hud_hdr_throughput", "THROUGHPUT"),
                    numStr = "--",
                    unitStr = "[T3]",
                    color = grayCol
                })
            else
                local prodVal = d.tonPerHour or 0
                local isStationary = (d.speed or 0) < 0.5
                local valStr, suffixStr
                if RHM_UnitConverter and RHM_UnitConverter.convertProductivity then
                    local val, suffix = RHM_UnitConverter.convertProductivity(prodVal, unitSystem, fruitType, d.litersPerHour)
                    valStr = (isStationary or prodVal <= 0.05) and "0.0" or string.format("%.1f", val)
                    suffixStr = suffix or "t/h"
                else
                    valStr = (isStationary or prodVal <= 0.05) and "0.0" or string.format("%.1f", prodVal)
                    suffixStr = "t/h"
                end
                local locProdUnit = rhm_getLocalizedUnit(suffixStr)
                table.insert(cells, {
                    iconName = "productivity",
                    headerStr = rhm_getText("rhm_hud_hdr_throughput", "THROUGHPUT"),
                    numStr = valStr,
                    unitStr = locProdUnit,
                    subStr = tripHarvestSubStr,
                    color = {0.98, 0.98, 0.98, 1.0}
                })
            end
        else
            if not hasTelemetryT3 then
                table.insert(cells, {
                    iconName = "yield",
                    headerStr = rhm_getText("rhm_hud_hdr_yield", "YIELD"),
                    numStr = "--",
                    unitStr = "[T3]",
                    color = grayCol
                })
            else
                local yieldVal = d.yield or 0
                local valStr, suffixStr
                if RHM_UnitConverter and RHM_UnitConverter.convertYield then
                    local val, suffix = RHM_UnitConverter.convertYield(yieldVal, unitSystem, fruitType)
                    valStr = string.format("%.1f", val)
                    suffixStr = suffix or "t/ha"
                else
                    valStr = string.format("%.1f", yieldVal)
                    suffixStr = "t/ha"
                end
                local locYieldUnit = rhm_getLocalizedUnit(suffixStr)
                table.insert(cells, {
                    iconName = "yield",
                    headerStr = rhm_getText("rhm_hud_hdr_yield", "YIELD"),
                    numStr = valStr,
                    unitStr = locYieldUnit,
                    subStr = tripHarvestSubStr,
                    color = {0.98, 0.98, 0.98, 1.0}
                })
            end
        end

    else
        -- Expanded Mode: Cell 4 is Dedicated Weeds
        if not canShowWeeds then
            table.insert(cells, {
                iconName = "weed",
                headerStr = rhm_getText("rhm_hud_hdr_weed", "WEED"),
                numStr = "--",
                unitStr = "OFF",
                color = grayCol
            })
        elseif not hasTelemetryT3 then
            table.insert(cells, {
                iconName = "weed",
                headerStr = rhm_getText("rhm_hud_hdr_weed", "WEED"),
                numStr = "--",
                unitStr = "[T3]",
                color = grayCol
            })
        else
            local wVal = (d.weedRatio or 0) * 100
            local whiteCol = (RHM_UIColors and RHM_UIColors.WHITE) or {1.0, 1.0, 1.0, 1.0}
            local greenCol = (RHM_UIColors and RHM_UIColors.GREEN) or {0.61, 0.85, 0.15, 1.0}
            local yellowCol = (RHM_UIColors and RHM_UIColors.YELLOW) or {0.95, 0.85, 0.12, 1.0}
            local redCol = (RHM_UIColors and RHM_UIColors.RED) or {0.96, 0.22, 0.20, 1.0}

            local textColor = whiteCol
            local indColor = greenCol
            if wVal > 20 then
                textColor = redCol
                indColor = redCol
            elseif wVal > 5 then
                textColor = whiteCol
                indColor = yellowCol
            end

            local isDrag = (self.displayModes.cell4_weed == "weedDrag")
            local headerTitle = isDrag and rhm_getText("rhm_hud_hdr_weed_drag", "WEED DRAG") or rhm_getText("rhm_hud_hdr_weed", "WEED")
            local valStr
            local subStr = nil
            if isDrag then
                local dragPct = math.min(25.0, (d.weedRatio or 0) * 25.0)
                valStr = string.format("+%.1f%%", dragPct)
                subStr = "[DRAG]"
            else
                valStr = (wVal <= 0.05) and "0.0%" or string.format("%.1f%%", wVal)
            end

            table.insert(cells, {
                iconName = "weed",
                headerStr = headerTitle,
                headerBadge = isDrag and "[DRAG]" or nil,
                headerBadgeColor = textColor,
                numStr = valStr,
                unitStr = "",
                subStr = subStr,
                subColor = textColor,
                color = textColor,
                indicatorColor = indColor
            })
        end
    end

    -- ── If Compact Mode, we're done with 4 cells! ────────────────────
    if hudStyle == 1 then
        return cells
    end

    -- ══════════════════════════════════════════════════════════════════
    -- ── EXPANDED MODE: ROW 2 (CELLS 5 to 8) ──────────────────────────
    -- ══════════════════════════════════════════════════════════════════

    -- ── 5. Cell 5: Flow Rate / Caudal (kg/s <-> t/h) ────────────────
    if self.settings.showProductivity == false then
        table.insert(cells, {
            iconName = "productivity",
            headerStr = rhm_getText("rhm_hud_hdr_productivity", "FLOW RATE"),
            numStr = "--",
            unitStr = "OFF",
            color = grayCol
        })
    elseif not hasTelemetryT3 then
        table.insert(cells, {
            iconName = "productivity",
            headerStr = rhm_getText("rhm_hud_hdr_productivity", "FLOW RATE"),
            numStr = "--",
            unitStr = "[T3]",
            color = grayCol
        })
    else
        local tph = d.tonPerHour or 0
        local isStationary = (d.speed or 0) < 0.5
        local mode5 = self.displayModes.cell5 or "flowRate"

        if mode5 == "tonPerHour" then
            local val, suffix = RHM_UnitConverter.convertProductivity(tph, unitSystem, fruitType, d.litersPerHour)
            local valStr = (isStationary or tph <= 0.05) and "0.0" or string.format("%.1f", val)
            local unitLabel = rhm_getLocalizedUnit(suffix or "t/h")
            table.insert(cells, {
                iconName = "productivity",
                headerStr = rhm_getText("rhm_hud_hdr_throughput", "THROUGHPUT"),
                numStr = valStr,
                unitStr = unitLabel,
                color = {0.98, 0.98, 0.98, 1.0}
            })
        else
            local val, suffix = RHM_UnitConverter.convertFlowRate(tph, unitSystem, fruitType, d.litersPerHour)
            local valStr = (isStationary or tph <= 0.05) and "0.0" or string.format("%.1f", val)
            local unitLabel = rhm_getLocalizedUnit(suffix or "kg/s")
            table.insert(cells, {
                iconName = "productivity",
                headerStr = rhm_getText("rhm_hud_hdr_productivity", "FLOW RATE"),
                numStr = valStr,
                unitStr = unitLabel,
                color = {0.98, 0.98, 0.98, 1.0}
            })
        end
    end

    -- ── 6. Cell 6: Yield (Instantaneous <-> Session Average) ────────
    if self.settings.showYield == false then
        table.insert(cells, {
            iconName = "yield",
            headerStr = rhm_getText("rhm_hud_hdr_yield", "YIELD"),
            numStr = "--",
            unitStr = "OFF",
            color = grayCol
        })
    elseif not hasTelemetryT3 then
        table.insert(cells, {
            iconName = "yield",
            headerStr = rhm_getText("rhm_hud_hdr_yield", "YIELD"),
            numStr = "--",
            unitStr = "[T3]",
            color = grayCol
        })
    else
        local mode6 = self.displayModes.cell6 or "yield"
        if mode6 == "avgYield" then
            local sessionAvgYieldTha = (tripAreaHa > 0.005 and tripMassKg > 0) and ((tripMassKg * 0.001) / tripAreaHa) or 0
            local _, sampleSuffix = RHM_UnitConverter.convertYield(1.0, unitSystem, fruitType)
            local locYieldUnit = rhm_getLocalizedUnit(sampleSuffix or "t/ha")
            if sessionAvgYieldTha > 0.05 then
                local val, _ = RHM_UnitConverter.convertYield(sessionAvgYieldTha, unitSystem, fruitType)
                local valStr = string.format("%.1f", val)
                table.insert(cells, {
                    iconName = "yield",
                    headerStr = rhm_getText("rhm_hud_hdr_avg_yield", "AVG YIELD"),
                    headerBadge = "[AVG]",
                    headerBadgeColor = tripRankColor or grayCol,
                    numStr = valStr,
                    unitStr = locYieldUnit,
                    subStr = "[AVG]",
                    subColor = tripRankColor or {0.95, 0.85, 0.12, 1.0},
                    rankColor = tripRankColor,
                    color = {0.98, 0.98, 0.98, 1.0}
                })
            else
                table.insert(cells, {
                    iconName = "yield",
                    headerStr = rhm_getText("rhm_hud_hdr_avg_yield", "AVG YIELD"),
                    headerBadge = "[AVG]",
                    headerBadgeColor = grayCol,
                    numStr = "--",
                    unitStr = locYieldUnit,
                    subStr = "[AVG]",
                    subColor = grayCol,
                    color = grayCol
                })
            end
        else
            local yieldVal = d.yield or 0
            local val, suffix = RHM_UnitConverter.convertYield(yieldVal, unitSystem, fruitType)
            local valStr = string.format("%.1f", val)
            local unitLabel = rhm_getLocalizedUnit(suffix or "t/ha")
            table.insert(cells, {
                iconName = "yield",
                headerStr = rhm_getText("rhm_hud_hdr_yield", "YIELD"),
                numStr = valStr,
                unitStr = unitLabel,
                color = {0.98, 0.98, 0.98, 1.0}
            })
        end
    end

    -- ── 7. Cell 7: Area & Work Rate (Session Area <-> Live Rate <-> Avg Rate) ──────
    local mode7 = self.displayModes.cell7 or "area"
    if mode7 == "workRate" then
        local haVal = d.hectaresPerHour or 0
        local dispArea, areaSuffix = RHM_UnitConverter.convertArea(haVal, unitSystem)
        local isStationary = (d.speed or 0) < 0.5
        local valStr = (isStationary or haVal <= 0.05) and "0.0" or string.format("%.1f", dispArea)
        local unitLabel = rhm_getLocalizedUnit((areaSuffix or "ha") .. "/h")
        table.insert(cells, {
            iconName = "area_rate",
            headerStr = rhm_getText("rhm_hud_hdr_area_rate", "WORK RATE"),
            headerBadge = "[LIVE]",
            headerBadgeColor = {0.35, 0.75, 0.98, 0.95},
            numStr = valStr,
            unitStr = unitLabel,
            subStr = "[LIVE]",
            subColor = {0.35, 0.75, 0.98, 0.95},
            color = {0.98, 0.98, 0.98, 1.0}
        })
    elseif mode7 == "avgWorkRate" then
        local avgHa = 0
        if tripAreaHa > 0.005 and tripDuration > 10 then
            avgHa = tripAreaHa / (tripDuration / 3600.0)
        end
        local dispAvg, areaSuffix = RHM_UnitConverter.convertArea(avgHa, unitSystem)
        local valStr = (avgHa <= 0.05) and "0.0" or string.format("%.1f", dispAvg)
        local unitLabel = rhm_getLocalizedUnit((areaSuffix or "ha") .. "/h")
        table.insert(cells, {
            iconName = "area_rate",
            headerStr = rhm_getText("rhm_hud_hdr_area_rate", "WORK RATE"),
            headerBadge = "[AVG]",
            headerBadgeColor = {0.95, 0.85, 0.12, 1.0},
            numStr = valStr,
            unitStr = unitLabel,
            subStr = "[AVG]",
            subColor = {0.95, 0.85, 0.12, 1.0},
            color = {0.98, 0.98, 0.98, 1.0}
        })
    else
        local val, suffix = RHM_UnitConverter.convertArea(tripAreaHa, unitSystem)
        local locSuffix = rhm_getLocalizedUnit(suffix or "ha")
        local valStr = (tripAreaHa > 0.005) and string.format("%.1f", val) or "0.0"

        local badgePct = nil
        local fid = (trip and (trip.masterFieldId or trip.fieldId)) or 0
        local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
        if fid ~= 0 and tracker and tracker.getFieldHarvestProgress and tripAreaHa > 0.005 then
            local progressAreaHa = (tracker.getFieldCombinedHarvestedAreaHa and tracker:getFieldCombinedHarvestedAreaHa(farmId, fid, trip and trip.cropName, tripAreaHa)) or tripAreaHa
            local pct, effArea = tracker:getFieldHarvestProgress(farmId, fid, trip and trip.cropName, progressAreaHa)
            if effArea and effArea > 0.05 then
                badgePct = string.format("(%.0f%%)", math.min(100.0, pct or 0))
            end
        elseif fid > 0 and RHM_HarvestTracker and RHM_HarvestTracker.getFieldNominalAreaHa then
            local nomHa = RHM_HarvestTracker.getFieldNominalAreaHa(fid, nil, nil, farmId, trip and trip.cropName)
            if nomHa and nomHa > 0.05 and tripAreaHa > 0.005 then
                local pct = math.min(100.0, (tripAreaHa / nomHa) * 100.0)
                badgePct = string.format("(%.0f%%)", pct)
            end
        end

        table.insert(cells, {
            iconName = "field",
            headerStr = rhm_getText("rhm_hud_hdr_field", "AREA"),
            headerBadge = badgePct,
            headerBadgeColor = grayCol,
            numStr = valStr,
            unitStr = locSuffix,
            subStr = badgePct,
            subColor = grayCol,
            color = {0.98, 0.98, 0.98, 1.0}
        })
    end

    -- ── 8. Cell 8: Clean Harvested Mass (t <-> Volume kL <-> Time) ──
    local mode8 = self.displayModes.cell8 or "mass"
    if mode8 == "volume" then
        local valStr = ""
        local unitLabel = ""
        if tripLiters >= 1000 then
            valStr = string.format("%.1f", tripLiters / 1000)
            unitLabel = rhm_getLocalizedUnit("kL")
        else
            valStr = string.format("%.0f", tripLiters)
            unitLabel = rhm_getLocalizedUnit("L")
        end
        table.insert(cells, {
            iconName = "trip",
            headerStr = rhm_getText("rhm_hud_hdr_volume", "VOLUME"),
            numStr = valStr,
            unitStr = unitLabel,
            color = {0.98, 0.98, 0.98, 1.0}
        })
    elseif mode8 == "time" then
        local valStr = ""
        local unitLabel = ""
        if tripDuration >= 3600 then
            local hrs = math.floor(tripDuration / 3600)
            local mins = math.floor((tripDuration % 3600) / 60)
            valStr = string.format("%d:%02d", hrs, mins)
            unitLabel = rhm_getLocalizedUnit("h")
        else
            local mins = math.floor(tripDuration / 60)
            local secs = math.floor(tripDuration % 60)
            valStr = string.format("%02d:%02d", mins, secs)
            unitLabel = rhm_getLocalizedUnit("min")
        end
        table.insert(cells, {
            iconName = "history",
            headerStr = rhm_getText("rhm_hud_hdr_history", "WORK TIME"),
            numStr = valStr,
            unitStr = unitLabel,
            color = {0.98, 0.98, 0.98, 1.0}
        })
    else
        local val, suffix = RHM_UnitConverter.convertMass(tripTons, unitSystem, fruitType, tripLiters)
        local locSuffix = rhm_getLocalizedUnit(suffix or "t")
        local valStr = (tripTons > 0.01) and ((suffix == "bu") and string.format("%.0f", val) or string.format("%.1f", val)) or "0.0"
        table.insert(cells, {
            iconName = "trip",
            headerStr = rhm_getText("rhm_hud_hdr_trip", "TOTAL MASS"),
            numStr = valStr,
            unitStr = locSuffix,
            color = {0.98, 0.98, 0.98, 1.0}
        })
    end

    return cells
end
