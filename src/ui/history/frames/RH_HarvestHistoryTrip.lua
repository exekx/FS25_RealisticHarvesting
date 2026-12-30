-- ============================================================================
-- RH_HarvestHistoryTrip.lua
-- Realistic Harvesting Mod - Field Trip Odometer Tab Frame
-- ============================================================================

RH_HarvestHistoryTrip = {}
local HarvestHistoryTrip_mt = Class(RH_HarvestHistoryTrip, TabbedMenuFrameElement)

function RH_HarvestHistoryTrip.new(l18n)
    local self = TabbedMenuFrameElement.new(nil, HarvestHistoryTrip_mt)
    self.l18n = l18n
    return self
end

function RH_HarvestHistoryTrip:initialize()
end

function RH_HarvestHistoryTrip:onGuiSetupFinished()
    RH_HarvestHistoryTrip:superClass().onGuiSetupFinished(self)
    if self.resetButton then
        self.resetButton.target = self
        self.resetButton:setCallback("onClick", "onClickResetTrip", self)
        for _, child in ipairs(self.resetButton.elements or {}) do
            child.mouseEvent = function() return false end
            child.handleFocus = false
        end
    end
end

function RH_HarvestHistoryTrip:onFrameOpen()
    RH_HarvestHistoryTrip:superClass().onFrameOpen(self)
    self.refreshTimer = 0
    self._lastDataVersion = -1
    self:updateData()
end

function RH_HarvestHistoryTrip:onFrameClose()
    RH_HarvestHistoryTrip:superClass().onFrameClose(self)
    self.refreshTimer = 0
end

function RH_HarvestHistoryTrip:update(dt)
    RH_HarvestHistoryTrip:superClass().update(self, dt)
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local ver = (tracker and tracker.dataVersion) or 0
    if ver == (self._lastDataVersion or -1) then
        return
    end
    self.refreshTimer = (self.refreshTimer or 0) + dt
    if self.refreshTimer >= 500 then
        self.refreshTimer = 0
        self:updateData()
    end
end

function RH_HarvestHistoryTrip:getActiveTrip()
    return RH_TripResolver.getActiveTrip(self, false)
end

function RH_HarvestHistoryTrip:updateData()
    local trackerRef = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    self._lastDataVersion = (trackerRef and trackerRef.dataVersion) or 0
    local trip, activeCombine, farmId = self:getActiveTrip()
    if not trip then return end

    -- Field & Crop
    local fieldId = trip.fieldId or 0
    local isAtYard = false
    if fieldId == 0 and activeCombine and activeCombine.rootNode then
        local wx, _, wz = getWorldTranslation(activeCombine.rootNode)
        local _, fId, fmlId = nil, 0, 0
        if RH_HarvestTracker and RH_HarvestTracker.getFieldAtWorldPosition then
            _, fId, fmlId = RH_HarvestTracker.getFieldAtWorldPosition(wx, wz, activeCombine)
        end
        if fId and fId ~= 0 then
            fieldId = fId
        elseif fmlId and fmlId > 0 and g_farmlandManager and g_farmlandManager.getFarmlandOwner then
            if g_farmlandManager:getFarmlandOwner(fmlId) == farmId then
                isAtYard = true
            end
        end
    end

    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local masterId = fieldId
    local clusterMembers = nil
    if fieldId > 0 and tracker then
        masterId = (tracker.getMasterFieldId and tracker:getMasterFieldId(farmId, fieldId)) or fieldId
        clusterMembers = (tracker.getClusterMembers and tracker:getClusterMembers(farmId, masterId)) or nil
    end

    local isContract = (trip.isContract == true)
    if not isContract and fieldId > 0 and RH_HarvestTracker and RH_HarvestTracker.isContractField then
        isContract = RH_HarvestTracker.isContractField(fieldId, farmId)
    end
    if not isContract and fieldId ~= 0 and RH_HarvestTracker and RH_HarvestTracker.isFieldOwnedByFarm then
        if RH_HarvestTracker.isFieldOwnedByFarm(fieldId, farmId) == false then
            isContract = true
        end
    end

    local contractTag = ""
    if isContract then
        local contractText = (g_i18n and g_i18n:hasText("rh_contract_tag")) and g_i18n:getText("rh_contract_tag") or "(Contract)"
        contractTag = " " .. contractText
    end

    local fieldStr = ""
    if fieldId > 0 then
        if clusterMembers and #clusterMembers > 1 then
            fieldStr = string.format("%d (%s)%s", masterId, table.concat(clusterMembers, ", "), contractTag)
        else
            fieldStr = tostring(fieldId) .. contractTag
        end
    elseif fieldId < 0 then
        local customFmt = (g_i18n and g_i18n:hasText("rh_map_field_custom_fmt") and g_i18n:getText("rh_map_field_custom_fmt")) or "Custom Field #%d"
        fieldStr = string.format(customFmt, math.abs(fieldId)) .. contractTag
    elseif isAtYard then
        fieldStr = (g_i18n and g_i18n:getText("rh_field_yard")) or "Yard / Base"
    else
        fieldStr = (g_i18n and g_i18n:getText("rh_trip_no_field")) or "--"
    end
    local cropStr = trip.cropName or "--"
    if cropStr == "UNKNOWN" or cropStr == "--" then
        if activeCombine then
            local fillTypeIdx = nil
            if activeCombine.spec_rh_Combine and activeCombine.spec_rh_Combine.lastFillType and activeCombine.spec_rh_Combine.lastFillType ~= FillType.UNKNOWN then
                fillTypeIdx = activeCombine.spec_rh_Combine.lastFillType
            elseif activeCombine.spec_combine and activeCombine.spec_combine.lastValidInputFruitType then
                local fruitIdx = activeCombine.spec_combine.lastValidInputFruitType
                if fruitIdx and fruitIdx ~= FruitType.UNKNOWN and g_fruitTypeManager and g_fruitTypeManager.getFillTypeIndexByFruitTypeIndex then
                    fillTypeIdx = g_fruitTypeManager:getFillTypeIndexByFruitTypeIndex(fruitIdx)
                end
            end
            if fillTypeIdx and fillTypeIdx ~= FillType.UNKNOWN and g_fillTypeManager then
                local ft = g_fillTypeManager:getFillTypeByIndex(fillTypeIdx)
                if ft and ft.title then cropStr = ft.title end
            end
        end
    end
    if trip.fillTypeIndex and trip.fillTypeIndex ~= FillType.UNKNOWN and g_fillTypeManager then
        local ft = g_fillTypeManager:getFillTypeByIndex(trip.fillTypeIndex)
        if ft and ft.title then cropStr = ft.title end
    end
    if self.fieldNumberText then
        self.fieldNumberText:setText(fieldStr)
    end
    if self.cropTypeText then self.cropTypeText:setText(cropStr) end

    -- Status Band & Header Summary Box
    if self.tripSummaryHeaderTitle then
        local fieldLabel = (g_i18n and g_i18n:hasText("rh_field_number")) and g_i18n:getText("rh_field_number") or "FIELD"
        local statusLabel = ""
        local hasCutterOn = false
        if activeCombine then
            local cutters = nil
            if RH_Combine and RH_Combine.getAllAttachedCutters then
                cutters = RH_Combine.getAllAttachedCutters(activeCombine)
            elseif activeCombine.spec_combine and activeCombine.spec_combine.attachedCutters then
                cutters = activeCombine.spec_combine.attachedCutters
            end
            if cutters then
                for cutter, _ in pairs(cutters) do
                    if cutter.getIsTurnedOn and cutter:getIsTurnedOn() then
                        hasCutterOn = true
                        break
                    end
                end
            end
            if not hasCutterOn and activeCombine.getAttachedImplements then
                for _, impl in pairs(activeCombine:getAttachedImplements()) do
                    if impl.object and impl.object.getIsTurnedOn and impl.object:getIsTurnedOn() and impl.object.spec_cutter then
                        hasCutterOn = true
                        break
                    end
                end
            end
        end

        local speedKmh = (activeCombine and activeCombine.getLastSpeed and activeCombine:getLastSpeed()) or 0
        local isCutting = (trip.isActive == true) or (hasCutterOn and speedKmh > 0.5)

        if isCutting then
            statusLabel = (g_i18n and g_i18n:hasText("rh_status_harvesting")) and g_i18n:getText("rh_status_harvesting") or "ACTIVE"
        elseif speedKmh > 0.5 then
            statusLabel = (g_i18n and g_i18n:hasText("rh_status_in_transit")) and g_i18n:getText("rh_status_in_transit") or "IN TRANSIT"
        elseif isAtYard then
            statusLabel = (g_i18n and g_i18n:hasText("rh_status_parked_yard")) and g_i18n:getText("rh_status_parked_yard") or "STOPPED"
        else
            statusLabel = (g_i18n and g_i18n:hasText("rh_status_on_field_stopped")) and g_i18n:getText("rh_status_on_field_stopped") or "STOPPED"
        end
        self.tripSummaryHeaderTitle:setText(string.format("%s: %s   |   %s   ·   %s", fieldLabel, fieldStr, cropStr, statusLabel))
    end

    local sys = (RH_UnitConverter and RH_UnitConverter.getActiveSystem and RH_UnitConverter.getActiveSystem()) or 1
    local isCropLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    -- Harvested Area & Volume
    local areaHa = trip.harvestedAreaHa or 0
    local harvestedL = trip.harvestedLiters or 0
    local cDensity = (RH_UnitConverter and RH_UnitConverter.getCropDensityTonsPerLiter and RH_UnitConverter.getCropDensityTonsPerLiter(trip.fillTypeIndex or trip.cropName)) or 0.00075
    local harvestedTons = (trip.harvestedMassKg and trip.harvestedMassKg > 0) and (trip.harvestedMassKg / 1000.0) or (harvestedL * cDensity)
    local nominalArea = (fieldId > 0 and RH_HarvestTracker and RH_HarvestTracker.getFieldNominalAreaHa and RH_HarvestTracker.getFieldNominalAreaHa(masterId, nil, nil, farmId, trip.cropName)) or 0
    local progressPct = (nominalArea > 0.01) and math.min(100.0, (areaHa / nominalArea) * 100.0) or 0
    if fieldId ~= 0 and tracker and tracker.getFieldHarvestProgress then
        local progressAreaHa = (tracker.getFieldCombinedHarvestedAreaHa and tracker:getFieldCombinedHarvestedAreaHa(farmId, masterId, trip.cropName, areaHa)) or areaHa
        local livePct, effArea = tracker:getFieldHarvestProgress(farmId, masterId, trip.cropName, progressAreaHa)
        if effArea and effArea > 0.01 then
            nominalArea = effArea
            progressPct = livePct or progressPct
        end
    end
    if self.harvestedAreaText then
        self.harvestedAreaText:setText(RH_UnitConverter.formatArea(areaHa, sys))
    end
    local durSec = trip.sessionDuration or 0
    local sessionRateHa = (durSec > 10 and areaHa > 0.005) and (areaHa / (durSec / 3600.0)) or 0
    local rateStr = ""
    if sessionRateHa > 0.05 then
        local rVal, rSuffix = RH_UnitConverter.convertArea(sessionRateHa, sys)
        rateStr = string.format(" · %.1f %s/h", rVal, rSuffix or "ha")
    end
    if self.harvestedAreaSubText then
        if nominalArea > 0.01 then
            local nominalLabel = (g_i18n and g_i18n:hasText("rh_fields_nominal_area")) and g_i18n:getText("rh_fields_nominal_area") or "Nominal Area"
            self.harvestedAreaSubText:setText(string.format("%s: %s (%.1f%%)%s", nominalLabel, RH_UnitConverter.formatArea(nominalArea, sys), progressPct, rateStr))
        else
            local detailAreaKey = "rh_detail_area"
            local areaDetailStr = (g_i18n and g_i18n:hasText(detailAreaKey)) and g_i18n:getText(detailAreaKey) or "effective harvested area"
            self.harvestedAreaSubText:setText(string.format("%s%s", areaDetailStr, rateStr))
        end
    end
    if self.harvestedVolumeText then
        self.harvestedVolumeText:setText(RH_UnitConverter.formatMass(harvestedTons, sys, trip.fillTypeIndex, harvestedL))
    end
    if self.harvestedVolumeSubText then
        local detailCleanKey = "rh_detail_clean_grain"
        local cleanGrainStr = (g_i18n and g_i18n:hasText(detailCleanKey)) and g_i18n:getText(detailCleanKey) or "clean grain"
        self.harvestedVolumeSubText:setText(string.format("%.0f L %s", harvestedL, cleanGrainStr))
    end

    -- Average Yield
    local avgYield = (areaHa > 0.01) and (harvestedTons / areaHa) or 0
    if self.avgYieldText then
        self.avgYieldText:setText(RH_UnitConverter.formatYield(avgYield, sys, trip.fillTypeIndex))
    end

    -- Losses & Finances
    local lostL = isCropLossEnabled and (trip.lostLiters or 0) or 0
    local lostTons = 0
    if isCropLossEnabled and trip.harvestedLiters and trip.harvestedLiters > 0 and harvestedTons > 0 then
        lostTons = (lostL / trip.harvestedLiters) * harvestedTons
    elseif isCropLossEnabled then
        lostTons = lostL * cDensity
    end
    local totalBio = harvestedL + lostL
    local lossPct = (isCropLossEnabled and totalBio > 0) and ((lostL / totalBio) * 100.0) or 0

    if self.lossVolumeText then
        if isCropLossEnabled then
            self.lossVolumeText:setText(RH_UnitConverter.formatMass(lostTons, sys, trip.fillTypeIndex, lostL))
            RH_UIColors.applyTextColor(self.lossVolumeText, RH_UIColors.getLossColor(lossPct))
        else
            self.lossVolumeText:setText("--")
            RH_UIColors.applyTextColor(self.lossVolumeText, RH_UIColors.GRAY)
        end
    end
    if self.lossVolumeSubText then
        if isCropLossEnabled then
            local detailLostKey = "rh_detail_lost_grain"
            local lostGrainStr = (g_i18n and g_i18n:hasText(detailLostKey)) and g_i18n:getText(detailLostKey) or "grain lost"
            self.lossVolumeSubText:setText(string.format("%.0f L %s", lostL, lostGrainStr))
        else
            self.lossVolumeSubText:setText(g_i18n:getText("rh_loss_disabled") or "Disabled")
        end
    end
    if self.lossPercentText then
        if isCropLossEnabled then
            self.lossPercentText:setText(string.format("%.2f%%", lossPct))
            RH_UIColors.applyTextColor(self.lossPercentText, RH_UIColors.getLossColor(lossPct))
        else
            self.lossPercentText:setText("OFF")
            RH_UIColors.applyTextColor(self.lossPercentText, RH_UIColors.GRAY)
        end
    end

    -- Loss Progress Bar (normalized width, untouched height)
    local lossBarCol = RH_UIColors.getLossColor(lossPct)
    if self.lossBarFill and self.lossBarBg and self.lossBarBg.size then
        local bgW = self.lossBarBg.size[1] or (308 / 1920)
        local lossRatio = isCropLossEnabled and math.min(1.0, math.max(0.0, lossPct / 5.0)) or 0
        local fillW = math.max(0.002, lossRatio * bgW)
        self.lossBarFill:setSize(fillW, nil)
        self.lossBarFill:setImageColor(nil, lossBarCol[1], lossBarCol[2], lossBarCol[3], lossBarCol[4] or 1.0)
    end

    local moneyVal = isCropLossEnabled and (trip.lossMoney or 0) or 0
    local moneyStr = "-$0"
    if g_i18n and g_i18n.formatMoney then
        moneyStr = "-" .. g_i18n:formatMoney(moneyVal, nil, true, true)
    else
        moneyStr = string.format("-$%.0f", moneyVal)
    end
    if self.lossMoneyText then
        self.lossMoneyText:setText(moneyStr)
        RH_UIColors.applyTextColor(self.lossMoneyText, moneyVal > 0 and RH_UIColors.RED or RH_UIColors.WHITE)
    end

    -- Efficiency Rank & Emblem
    local rank = isCropLossEnabled and (trip.efficiencyRank or "A") or "A"
    local rankCol = RH_UIColors.getRankColor(rank)
    if self.efficiencyRankBadge then
        self.efficiencyRankBadge:setText("[" .. rank .. "]")
        RH_UIColors.applyTextColor(self.efficiencyRankBadge, rankCol)
    end

    local rankKey = "rh_rank_desc_" .. string.lower(rank)
    local rankTitleKey = "rh_rank_title_" .. string.lower(rank)
    local rankTitle = (g_i18n and g_i18n:hasText(rankTitleKey)) and g_i18n:getText(rankTitleKey) or ("Rank " .. rank)
    local rankDesc = (g_i18n and g_i18n:hasText(rankKey)) and g_i18n:getText(rankKey) or ""
    if not isCropLossEnabled then
        rankDesc = (g_i18n and g_i18n:hasText("rh_loss_disabled_desc")) and g_i18n:getText("rh_loss_disabled_desc") or "Loss simulation is disabled in mod settings."
    end
    if self.efficiencyRankTitle then
        self.efficiencyRankTitle:setText(rankTitle)
        RH_UIColors.applyTextColor(self.efficiencyRankTitle, rankCol)
    end
    if self.efficiencyRankDesc then self.efficiencyRankDesc:setText(rankDesc) end

    -- Dominant Cause / Advice
    if self.dominantCauseText then
        local adviceKey = "rh_advice_perfect"
        if not isCropLossEnabled then
            adviceKey = "rh_cause_none"
        elseif lossPct >= 1.5 and trip.reasons then
            local r_reasons = trip.reasons
            local maxVal = math.max(r_reasons.speed or 0, r_reasons.settings or 0, r_reasons.moisture or 0, r_reasons.wear or 0, r_reasons.slope or 0)
            if maxVal > 0 then
                if maxVal == (r_reasons.speed or 0) then adviceKey = "rh_advice_speed"
                elseif maxVal == (r_reasons.settings or 0) then adviceKey = "rh_advice_settings"
                elseif maxVal == (r_reasons.moisture or 0) then adviceKey = "rh_advice_moisture"
                elseif maxVal == (r_reasons.wear or 0) then adviceKey = "rh_advice_wear"
                elseif maxVal == (r_reasons.slope or 0) then adviceKey = "rh_advice_slope"
                end
            end
        end
        local adviceStr = (g_i18n and g_i18n:hasText(adviceKey)) and g_i18n:getText(adviceKey) or ""
        self.dominantCauseText:setText(adviceStr)
    end

    -- Fuel Telemetry
    local fuelL = trip.fuelUsedL or 0
    if self.fuelUsedText then
        self.fuelUsedText:setText(string.format("%.1f L", fuelL))
    end
    if self.fuelRateText then
        local lPerHa = (areaHa > 0.01) and (fuelL / areaHa) or 0
        local lPerTon = (harvestedTons > 0.01) and (fuelL / harvestedTons) or 0
        self.fuelRateText:setText(string.format("%.1f L/ha · %.1f L/t", lPerHa, lPerTon))
    end

    -- Averages & Duration
    local avgSpeed = (trip.avgSpeedCount and trip.avgSpeedCount > 0) and (trip.avgSpeedSum / trip.avgSpeedCount) or 0
    local avgLoad = (trip.avgLoadCount and trip.avgLoadCount > 0) and ((trip.avgLoadSum / trip.avgLoadCount) * 100.0) or 0
    local durSec = trip.sessionDuration or 0
    local durHours = math.floor(durSec / 3600)
    local durMin = math.floor((durSec % 3600) / 60)
    local durSecRem = math.floor(durSec % 60)
    local durStr = (durHours > 0) and string.format("%02d:%02d:%02d", durHours, durMin, durSecRem) or string.format("%02d:%02d", durMin, durSecRem)

    local loadRatio = math.min(1.0, math.max(0.0, avgLoad / 100.0))
    local loadCol = RH_UIColors.getLoadColor(loadRatio)

    if self.avgSpeedText then
        self.avgSpeedText:setText(RH_UnitConverter.formatSpeed(avgSpeed, sys))
    end
    if self.avgLoadText then
        self.avgLoadText:setText(string.format("%.0f%%", avgLoad))
        RH_UIColors.applyTextColor(self.avgLoadText, loadCol)
    end
    local durElem = self.durationText or self.sessionDurationText
    if durElem then durElem:setText(durStr) end

    -- Engine Load Progress Bar (normalized width, untouched height)
    if self.loadBarFill and self.loadBarBg and self.loadBarBg.size then
        local bgW = self.loadBarBg.size[1] or (308 / 1920)
        local fillW = math.max(0.002, loadRatio * bgW)
        self.loadBarFill:setSize(fillW, nil)
        self.loadBarFill:setImageColor(nil, loadCol[1], loadCol[2], loadCol[3], loadCol[4] or 1.0)
    end

    -- Combine Model Name
    local modelName = (activeCombine and activeCombine.getName and activeCombine:getName())
                   or (activeCombine and activeCombine.getFullName and activeCombine:getFullName())
                   or "Harvester"
    if self.combineModelText then
        self.combineModelText:setText(modelName)
    end
    if self.tripSummaryHeaderMachine then
        self.tripSummaryHeaderMachine:setText(modelName)
    end

    -- Throughput
    local throughput = (durSec > 10) and (harvestedTons / (durSec / 3600.0)) or 0
    local liveTPH = (activeCombine and activeCombine.spec_rh_Combine and activeCombine.spec_rh_Combine.data and activeCombine.spec_rh_Combine.data.tonPerHour) or 0
    if self.avgThroughputText then
        local avgStr = RH_UnitConverter.formatProductivity(throughput, sys, trip.fillTypeIndex)
        if liveTPH > 0.1 then
            local liveStr = RH_UnitConverter.formatProductivity(liveTPH, sys, trip.fillTypeIndex)
            self.avgThroughputText:setText(string.format("%s (%s)", avgStr, liveStr))
        else
            self.avgThroughputText:setText(avgStr)
        end
    end

    -- Harvest Crop Quality Grade
    if self.tripQualityGradeText then
        local rhSettings = g_realisticHarvestManager and g_realisticHarvestManager.settings
        local qMode = (rhSettings and rhSettings.grainQualityMode) or 3
        local isStrictTierTrip = (not rhSettings) or (rhSettings.tierProgressionMode ~= 2)
        local pkgLvlTrip = (activeCombine and activeCombine.spec_rh_Combine and activeCombine.spec_rh_Combine.packageLevel) or 1
        local qVol = trip.qualityVolL or 0
        if qMode <= 1 then
            self.tripQualityGradeText:setText("OFF")
            if RH_UIColors and RH_UIColors.applyTextColor then
                RH_UIColors.applyTextColor(self.tripQualityGradeText, RH_UIColors.DIM or RH_UIColors.WHITE)
            end
        elseif isStrictTierTrip and pkgLvlTrip < 2 then
            self.tripQualityGradeText:setText("-- [T2]")
            if RH_UIColors and RH_UIColors.applyTextColor then
                RH_UIColors.applyTextColor(self.tripQualityGradeText, RH_UIColors.DIM or RH_UIColors.WHITE)
            end
        elseif qVol <= 0.1 then
            self.tripQualityGradeText:setText("--")
            if RH_UIColors and RH_UIColors.applyTextColor then
                RH_UIColors.applyTextColor(self.tripQualityGradeText, RH_UIColors.DIM or RH_UIColors.WHITE)
            end
        else
            local avgImp = (trip.qualityImpSum or 0) / qVol
            local avgCrk = (trip.qualityCrkSum or 0) / qVol
            local avgWetEx = (trip.qualityWetExSum or 0) / qVol
            local grade, pMod = 2, 0.0
            if RH_CombineMemory and RH_CombineMemory.computeCropQualityGrade then
                local ignoreMoist = (avgWetEx <= 0.001)
                grade, pMod = RH_CombineMemory.computeCropQualityGrade(avgImp, avgCrk, 14.5 + avgWetEx, 14.5, ignoreMoist)
            end
            local clsKey = "rh_quality_class_" .. tostring(grade)
            local clsLbl = (g_i18n and g_i18n:hasText(clsKey)) and g_i18n:getText(clsKey) or ("Class " .. tostring(grade))
            local ftResolve = trip.fillTypeIndex
            if (ftResolve == nil or ftResolve == 0 or ftResolve == FillType.UNKNOWN) and trip.cropName and g_fillTypeManager and g_fillTypeManager.getFillTypeIndexByName then
                ftResolve = g_fillTypeManager:getFillTypeIndexByName(string.upper(tostring(trip.cropName))) or ftResolve
            end
            local mType = (RH_GrainQualityManager and RH_GrainQualityManager.resolveQualityMachineType and RH_GrainQualityManager.resolveQualityMachineType(ftResolve)) or "grain"
            local impLbl, crkLbl = "Trash", "Cracked"
            if RH_GrainQualityManager and RH_GrainQualityManager.getQualityLabels then
                impLbl, crkLbl = RH_GrainQualityManager.getQualityLabels(mType)
            end
            local gradeDisp = clsLbl
            if qMode == 3 then
                local pctMod = math.floor(pMod * 100 + (pMod >= 0 and 0.5 or -0.5))
                if pctMod ~= 0 then
                    local sign = (pctMod > 0) and "+" or ""
                    gradeDisp = string.format("%s (%s%d%%)", clsLbl, sign, pctMod)
                end
            end
            self.tripQualityGradeText:setText(string.format("%s · %s %.1f%% · %s %.1f%%", gradeDisp, impLbl, avgImp, crkLbl, avgCrk))
            if RH_UIColors and RH_UIColors.applyTextColor then
                local gCol = RH_UIColors.WHITE
                if grade == 1 then gCol = RH_UIColors.GREEN
                elseif grade == 3 then gCol = RH_UIColors.YELLOW
                elseif grade == 4 then gCol = RH_UIColors.RED
                end
                RH_UIColors.applyTextColor(self.tripQualityGradeText, gCol)
            end
        end
    end

    -- Machine Wear
    local wearVal = RH_Api.getProviderWearAmount(activeCombine)
        or (activeCombine and activeCombine.getDamageAmount and activeCombine:getDamageAmount()) or 0
    local wearElem = self.wearDeltaText or self.machineWearText
    if wearElem then
        wearElem:setText(string.format("%.0f%%", wearVal * 100.0))
        RH_UIColors.applyTextColor(wearElem, RH_UIColors.getWearColor(wearVal))
    end

    -- Powertrain Status Guidance
    if self.powertrainStatusText then
        local msg = ""
        if avgLoad >= 98 then
            msg = (g_i18n and g_i18n:hasText("rh_tut_overload_msg")) and g_i18n:getText("rh_tut_overload_msg") or "Engine is operating near peak capacity."
        elseif lossPct >= 3.0 then
            msg = (g_i18n and g_i18n:hasText("rh_tut_loss_msg")) and g_i18n:getText("rh_tut_loss_msg") or "High crop loss detected behind sieves."
        elseif durSec < 15 then
            msg = (g_i18n and g_i18n:hasText("rh_tut_welcome_msg")) and g_i18n:getText("rh_tut_welcome_msg") or "Begin harvesting to collect trip telemetry."
        else
            msg = (g_i18n and g_i18n:hasText("rh_advice_perfect")) and g_i18n:getText("rh_advice_perfect") or "Harvesting efficiency is optimal."
        end
        self.powertrainStatusText:setText(msg)
    end

    -- Enable / disable Reset Trip button based on user permissions
    local canManage = true
    local localUserId = (g_localPlayer and g_localPlayer.userId)
        or (g_currentMission and g_currentMission.playerUserId)
        or (g_currentMission and g_currentMission.player and g_currentMission.player.userId)
    if g_currentMission and g_currentMission.missionDynamicInfo.isMultiplayer and localUserId and g_farmManager then
        local user = g_currentMission.userManager and g_currentMission.userManager:getUserByUserId(localUserId)
        local realFarm = g_farmManager:getFarmById(farmId)
        if realFarm and user then
            canManage = (activeCombine ~= nil)
                or (user.farmId and user.farmId == farmId)
                or (realFarm.ownerUserId == user.userId) 
                or (realFarm.isUserFarmManager and realFarm:isUserFarmManager(user.userId))
                or (realFarm.getIsUserFarmManager and realFarm:getIsUserFarmManager(user.userId))
                or (realFarm.isFarmManager and realFarm:isFarmManager(user.userId))
                or (realFarm.isUserPlayer and realFarm:isUserPlayer(user.userId))
                or g_currentMission:getIsServer()
        end
    end
    if self.resetButton then self.resetButton:setDisabled(not canManage) end
end

function RH_HarvestHistoryTrip:onClickResetTrip()
    local trip, activeCombine, farmId = self:getActiveTrip()

    local isMultiplayer = g_currentMission and g_currentMission.missionDynamicInfo.isMultiplayer
    local isDedicatedClient = isMultiplayer and not g_currentMission:getIsServer()

    local machineKey = (activeCombine and RH_HarvestTracker and RH_HarvestTracker.getMachineKey and RH_HarvestTracker.getMachineKey(activeCombine)) or (trip and trip.lastMachineKey) or ""

    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    if isDedicatedClient and g_client and g_client:getServerConnection() then
        g_client:getServerConnection():sendEvent(RH_HarvestResetTripEvent.new(farmId, activeCombine, nil, machineKey))
    else
        if tracker then
            if activeCombine then
                tracker:resetTripForCombine(farmId, activeCombine, nil)
            elseif machineKey ~= "" then
                tracker:resetTripForMachineKey(farmId, machineKey, nil)
            else
                tracker:resetTrip(farmId, nil)
            end
        end
    end

    -- 3. Clear visual selected state from button
    if self.resetButton and self.resetButton.setSelected then
        self.resetButton:setSelected(false)
    end

    -- 4. Force immediate redraw of frame
    self._lastDataVersion = -1
    self:updateData()
end
