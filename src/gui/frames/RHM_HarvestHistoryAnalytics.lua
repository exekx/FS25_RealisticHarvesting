-- ============================================================================
-- RHM_HarvestHistoryAnalytics.lua
-- Realistic Harvesting Mod - Loss Root Cause & Scorecard Frame
-- ============================================================================

RHM_HarvestHistoryAnalytics = {}
local HarvestHistoryAnalytics_mt = Class(RHM_HarvestHistoryAnalytics, TabbedMenuFrameElement)

function RHM_HarvestHistoryAnalytics.new(l18n)
    local self = TabbedMenuFrameElement.new(nil, HarvestHistoryAnalytics_mt)
    self.l18n = l18n
    return self
end

function RHM_HarvestHistoryAnalytics:initialize()
end

function RHM_HarvestHistoryAnalytics:onGuiSetupFinished()
    RHM_HarvestHistoryAnalytics:superClass().onGuiSetupFinished(self)
end

function RHM_HarvestHistoryAnalytics:onFrameOpen()
    RHM_HarvestHistoryAnalytics:superClass().onFrameOpen(self)
    self.refreshTimer = 0
    self._lastDataVersion = -1
    self:updateData()
end

function RHM_HarvestHistoryAnalytics:onFrameClose()
    RHM_HarvestHistoryAnalytics:superClass().onFrameClose(self)
    self.refreshTimer = 0
end

function RHM_HarvestHistoryAnalytics:update(dt)
    RHM_HarvestHistoryAnalytics:superClass().update(self, dt)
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

function RHM_HarvestHistoryAnalytics:getActiveTrip()
    local farmId = (RHM_Api and RHM_Api.getActiveFarmId and RHM_Api.getActiveFarmId()) or 1

    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local farm = tracker and tracker:getFarmData(farmId)

    local activeCombine = RHM_HarvestTracker and RHM_HarvestTracker.findPlayerEnteredCombine and RHM_HarvestTracker.findPlayerEnteredCombine()
    if activeCombine then
        local vehFarmId = (activeCombine.getOwnerFarmId and activeCombine:getOwnerFarmId()) or farmId
        if vehFarmId and vehFarmId > 0 and vehFarmId ~= farmId then
            farmId = vehFarmId
            farm = tracker and tracker:getFarmData(farmId)
        end
        local trip = nil
        if activeCombine.spec_rhm_Combine and activeCombine.spec_rhm_Combine.trip then
            trip = activeCombine.spec_rhm_Combine.trip
        end
        if farm and farm.combineTrips then
            local machineKey = (RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey and RHM_HarvestTracker.getMachineKey(activeCombine)) or activeCombine.configFileName or "Harvester"
            if farm.combineTrips[machineKey] then
                trip = farm.combineTrips[machineKey]
            end
        end
        if trip then
            return trip
        end
    end

    if farm and farm.combineTrips then
        local agg = nil
        for _, mTrip in pairs(farm.combineTrips) do
            if mTrip.isActive or (mTrip.sessionDuration and mTrip.sessionDuration > 0) or (mTrip.harvestedLiters and mTrip.harvestedLiters > 0) then
                if not agg then
                    agg = {
                        harvestedLiters = 0,
                        lostLiters = 0,
                        lossMoney = 0,
                        sessionDuration = 0,
                        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                    }
                end
                agg.harvestedLiters = agg.harvestedLiters + (mTrip.harvestedLiters or 0)
                agg.lostLiters = agg.lostLiters + (mTrip.lostLiters or 0)
                agg.lossMoney = agg.lossMoney + (mTrip.lossMoney or 0)
                agg.sessionDuration = agg.sessionDuration + (mTrip.sessionDuration or 0)
                if mTrip.reasons then
                    agg.reasons.speed = agg.reasons.speed + (mTrip.reasons.speed or 0)
                    agg.reasons.settings = agg.reasons.settings + (mTrip.reasons.settings or 0)
                    agg.reasons.moisture = agg.reasons.moisture + (mTrip.reasons.moisture or 0)
                    agg.reasons.wear = agg.reasons.wear + (mTrip.reasons.wear or 0)
                    agg.reasons.slope = agg.reasons.slope + (mTrip.reasons.slope or 0)
                end
            end
        end
        if agg then
            local bio = (agg.harvestedLiters or 0) + (agg.lostLiters or 0)
            local lossPct = (bio > 0) and (((agg.lostLiters or 0) / bio) * 100.0) or 0
            agg.efficiencyRank = (RHM_HarvestTracker and RHM_HarvestTracker.calculateEfficiencyRank)
                and RHM_HarvestTracker.calculateEfficiencyRank(lossPct) or "A"
            return agg
        end
    end

    if farm and farm.currentTrip then
        return farm.currentTrip
    end

    return nil
end

function RHM_HarvestHistoryAnalytics:updateData()
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    self._lastDataVersion = (tracker and tracker.dataVersion) or 0
    local trip = self:getActiveTrip()

    local isLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    if trip then
        local r = trip.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
    local totalLost = isLossEnabled and (trip.lostLiters or 0) or 0
    local sumReasons = (r.speed or 0) + (r.settings or 0) + (r.moisture or 0) + (r.wear or 0) + (r.slope or 0)
    if sumReasons <= 0.001 then sumReasons = 1.0 end

    local speedPct = isLossEnabled and math.min(100, ((r.speed or 0) / sumReasons) * 100.0) or 0
    local settingsPct = isLossEnabled and math.min(100, ((r.settings or 0) / sumReasons) * 100.0) or 0
    local moisturePct = isLossEnabled and math.min(100, ((r.moisture or 0) / sumReasons) * 100.0) or 0
    local wearPct = isLossEnabled and math.min(100, ((r.wear or 0) / sumReasons) * 100.0) or 0
    local slopePct = isLossEnabled and math.min(100, ((r.slope or 0) / sumReasons) * 100.0) or 0

    -- Update Values & Subtexts
    local speedL = isLossEnabled and (r.speed or 0) or 0
    local settingsL = isLossEnabled and (r.settings or 0) or 0
    local moistL = isLossEnabled and (r.moisture or 0) or 0
    local wearL = isLossEnabled and (r.wear or 0) or 0
    local slopeL = isLossEnabled and (r.slope or 0) or 0

    if self.speedValText then self.speedValText:setText(string.format("%.1f%% (%.0f L)", speedPct, speedL)) end
    if self.settingsValText then self.settingsValText:setText(string.format("%.1f%% (%.0f L)", settingsPct, settingsL)) end
    if self.moistureValText then self.moistureValText:setText(string.format("%.1f%% (%.0f L)", moisturePct, moistL)) end
    if self.wearValText then self.wearValText:setText(string.format("%.1f%% (%.0f L)", wearPct, wearL)) end
    if self.slopeValText then self.slopeValText:setText(string.format("%.1f%% (%.0f L)", slopePct, slopeL)) end

    -- Update Progress Bar widths and colors (proportional to background size)
    local function updateCauseRow(valText, fillElem, bgElem, pct)
        if fillElem and bgElem and bgElem.size then
            local bgW = bgElem.size[1] or (640 / 1920)
            local fillW = math.max(0.005, (pct / 100.0) * bgW)
            fillElem:setSize(fillW, nil)
            local col = RHM_UIColors.getLossColor(pct * 0.04)
            fillElem:setImageColor(nil, col[1], col[2], col[3], col[4] or 1.0)
            if valText then
                RHM_UIColors.applyTextColor(valText, pct > 0.05 and col or RHM_UIColors.WHITE)
            end
        end
    end
    updateCauseRow(self.speedValText, self.speedBarFill, self.speedBarBg, speedPct)
    updateCauseRow(self.settingsValText, self.settingsBarFill, self.settingsBarBg, settingsPct)
    updateCauseRow(self.moistureValText, self.moistureBarFill, self.moistureBarBg, moisturePct)
    updateCauseRow(self.wearValText, self.wearBarFill, self.wearBarBg, wearPct)
    updateCauseRow(self.slopeValText, self.slopeBarFill, self.slopeBarBg, slopePct)

    -- Scorecard Badge
    local rank = isLossEnabled and (trip.efficiencyRank or "A") or "A"
    local rankCol = RHM_UIColors and RHM_UIColors.getRankColor and RHM_UIColors.getRankColor(rank) or {0.61, 0.85, 0.15, 1.0}
    if self.rankBadgeText then
        self.rankBadgeText:setText("[" .. rank .. "]")
        if RHM_UIColors and RHM_UIColors.applyTextColor then
            RHM_UIColors.applyTextColor(self.rankBadgeText, rankCol)
        elseif self.rankBadgeText.setTextColor then
            self.rankBadgeText:setTextColor(rankCol[1], rankCol[2], rankCol[3], rankCol[4] or 1.0)
        end
    end

    local rankTitleKey = "rhm_rank_title_" .. string.lower(rank)
    local rankDescKey = "rhm_rank_desc_" .. string.lower(rank)
    if self.rankTitleText and g_i18n and g_i18n:hasText(rankTitleKey) then
        self.rankTitleText:setText(g_i18n:getText(rankTitleKey))
    end
    if self.rankDescText and g_i18n then
        if not isLossEnabled then
            local desc = g_i18n:hasText("rhm_loss_disabled_desc") and g_i18n:getText("rhm_loss_disabled_desc") or "Loss simulation is disabled in mod settings."
            self.rankDescText:setText(desc)
        elseif g_i18n:hasText(rankDescKey) then
            self.rankDescText:setText(g_i18n:getText(rankDescKey))
        end
    end

    -- Contextual Guidance
    local adviceKey = "rhm_advice_perfect"
    if not isLossEnabled then
        adviceKey = "rhm_cause_none"
    else
        local dominant = RHM_HarvestTracker.getDominantLossFactor(r)
        adviceKey = "rhm_advice_" .. dominant
        if totalLost < 5 then
            adviceKey = "rhm_advice_perfect"
        end
    end
    if self.adviceText and g_i18n and g_i18n:hasText(adviceKey) then
        self.adviceText:setText(g_i18n:getText(adviceKey))
    end
    end -- if trip

    -- Seasonal Crop Quality & Elevator Impact Summary (always runs even without active trip)
    local farmId = (RHM_Api and RHM_Api.getActiveFarmId and RHM_Api.getActiveFarmId()) or 1
    local farm = tracker and tracker:getFarmData(farmId)
    local curYear = (g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear) or 1
    local yStat = farm and farm.yearlyStats and farm.yearlyStats[curYear] or nil
    local rhmSettings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local qMode = (rhmSettings and rhmSettings.grainQualityMode) or 3

    if self.analyticsQualityGradeText then
        local qVol = (yStat and yStat.qualityVolL) or 0
        if qMode <= 1 or qVol <= 0.1 then
            self.analyticsQualityGradeText:setText((qMode <= 1) and "OFF" or "--")
            if RHM_UIColors and RHM_UIColors.applyTextColor then
                RHM_UIColors.applyTextColor(self.analyticsQualityGradeText, RHM_UIColors.DIM or RHM_UIColors.WHITE)
            end
            if self.analyticsQualityBreakdownText then
                self.analyticsQualityBreakdownText:setText("--")
            end
        else
            local avgImp = (yStat.qualityImpSum or 0) / qVol
            local avgCrk = (yStat.qualityCrkSum or 0) / qVol
            local avgWetEx = (yStat.qualityWetExSum or 0) / qVol
            local grade, pMod = 2, 0.0
            if RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
                local ignoreMoist = (avgWetEx <= 0.001)
                grade, pMod = RHM_CombineMemory.computeCropQualityGrade(avgImp, avgCrk, 14.5 + avgWetEx, 14.5, ignoreMoist)
            end
            local clsKey = "rhm_quality_class_" .. tostring(grade)
            local clsLbl = (g_i18n and g_i18n:hasText(clsKey)) and g_i18n:getText(clsKey) or ("Class " .. tostring(grade))
            local pctMod = math.floor(pMod * 100 + (pMod >= 0 and 0.5 or -0.5))
            if pctMod ~= 0 then
                local sign = (pctMod > 0) and "+" or ""
                self.analyticsQualityGradeText:setText(string.format("%s (%s%d%%)", clsLbl, sign, pctMod))
            else
                self.analyticsQualityGradeText:setText(clsLbl)
            end
            if RHM_UIColors and RHM_UIColors.applyTextColor then
                local gCol = RHM_UIColors.WHITE
                if grade == 1 then gCol = RHM_UIColors.GREEN
                elseif grade == 3 then gCol = RHM_UIColors.YELLOW
                elseif grade == 4 then gCol = RHM_UIColors.RED
                end
                RHM_UIColors.applyTextColor(self.analyticsQualityGradeText, gCol)
            end
            if self.analyticsQualityBreakdownText then
                local impLbl = (g_i18n and g_i18n:hasText("rhm_quality_impurity_short")) and g_i18n:getText("rhm_quality_impurity_short") or "Trash"
                local crkLbl = (g_i18n and g_i18n:hasText("rhm_quality_cracked_short")) and g_i18n:getText("rhm_quality_cracked_short") or "Cracked"
                self.analyticsQualityBreakdownText:setText(string.format("%s %.1f%% · %s %.1f%%", impLbl, avgImp, crkLbl, avgCrk))
            end
        end
    end

    if self.analyticsElevatorDeltaText then
        if qMode <= 2 then
            self.analyticsElevatorDeltaText:setText("--")
            if RHM_UIColors and RHM_UIColors.applyTextColor then
                RHM_UIColors.applyTextColor(self.analyticsElevatorDeltaText, RHM_UIColors.DIM or RHM_UIColors.WHITE)
            end
            if self.analyticsElevatorSubText then
                self.analyticsElevatorSubText:setText((qMode == 2) and "Analytics Only" or "OFF")
            end
        else
            local delta = (yStat and yStat.elevatorQualityDelta) or 0
            local count = (yStat and yStat.gradedSalesCount) or 0
            local absDelta = math.abs(delta)
            local fmtMoney = (g_i18n and g_i18n.formatMoney) and g_i18n:formatMoney(absDelta, 0, true, false) or string.format("%.0f", absDelta)
            local signStr = (delta > 0.5) and "+" or ((delta < -0.5) and "-" or "")
            self.analyticsElevatorDeltaText:setText(signStr .. fmtMoney)
            if RHM_UIColors and RHM_UIColors.applyTextColor then
                local dCol = (delta > 0.5) and RHM_UIColors.GREEN or ((delta < -0.5) and RHM_UIColors.RED or RHM_UIColors.WHITE)
                RHM_UIColors.applyTextColor(self.analyticsElevatorDeltaText, dCol)
            end
            if self.analyticsElevatorSubText then
                local fmt = (g_i18n and g_i18n:hasText("rhm_quality_graded_sales")) and g_i18n:getText("rhm_quality_graded_sales") or "%d graded deliveries"
                self.analyticsElevatorSubText:setText(string.format(fmt, count))
            end
        end
    end
end
