-- ============================================================================
-- RH_HarvestHistoryAnalytics.lua
-- Realistic Harvesting Mod - Loss Root Cause & Scorecard Frame
-- ============================================================================

RH_HarvestHistoryAnalytics = {}
local HarvestHistoryAnalytics_mt = Class(RH_HarvestHistoryAnalytics, TabbedMenuFrameElement)

function RH_HarvestHistoryAnalytics.new(l18n)
    local self = TabbedMenuFrameElement.new(nil, HarvestHistoryAnalytics_mt)
    self.l18n = l18n
    return self
end

function RH_HarvestHistoryAnalytics:initialize()
end

function RH_HarvestHistoryAnalytics:onGuiSetupFinished()
    RH_HarvestHistoryAnalytics:superClass().onGuiSetupFinished(self)
end

function RH_HarvestHistoryAnalytics:onFrameOpen()
    RH_HarvestHistoryAnalytics:superClass().onFrameOpen(self)
    self.refreshTimer = 0
    self._lastDataVersion = -1
    self:updateData()
end

function RH_HarvestHistoryAnalytics:onFrameClose()
    RH_HarvestHistoryAnalytics:superClass().onFrameClose(self)
    self.refreshTimer = 0
end

function RH_HarvestHistoryAnalytics:update(dt)
    RH_HarvestHistoryAnalytics:superClass().update(self, dt)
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

function RH_HarvestHistoryAnalytics:getActiveTrip()
    local trip = RH_TripResolver.getActiveTrip(self, true)
    return trip
end

function RH_HarvestHistoryAnalytics:updateData()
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
            local col = RH_UIColors.getLossColor(pct * 0.04)
            fillElem:setImageColor(nil, col[1], col[2], col[3], col[4] or 1.0)
            if valText then
                RH_UIColors.applyTextColor(valText, pct > 0.05 and col or RH_UIColors.WHITE)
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
    local rankCol = RH_UIColors and RH_UIColors.getRankColor and RH_UIColors.getRankColor(rank) or {0.61, 0.85, 0.15, 1.0}
    if self.rankBadgeText then
        self.rankBadgeText:setText("[" .. rank .. "]")
        if RH_UIColors and RH_UIColors.applyTextColor then
            RH_UIColors.applyTextColor(self.rankBadgeText, rankCol)
        elseif self.rankBadgeText.setTextColor then
            self.rankBadgeText:setTextColor(rankCol[1], rankCol[2], rankCol[3], rankCol[4] or 1.0)
        end
    end

    local rankTitleKey = "rh_rank_title_" .. string.lower(rank)
    local rankDescKey = "rh_rank_desc_" .. string.lower(rank)
    if self.rankTitleText and g_i18n and g_i18n:hasText(rankTitleKey) then
        self.rankTitleText:setText(g_i18n:getText(rankTitleKey))
    end
    if self.rankDescText and g_i18n then
        if not isLossEnabled then
            local desc = g_i18n:hasText("rh_loss_disabled_desc") and g_i18n:getText("rh_loss_disabled_desc") or "Loss simulation is disabled in mod settings."
            self.rankDescText:setText(desc)
        elseif g_i18n:hasText(rankDescKey) then
            self.rankDescText:setText(g_i18n:getText(rankDescKey))
        end
    end

    -- Contextual Guidance
    local adviceKey = "rh_advice_perfect"
    if not isLossEnabled then
        adviceKey = "rh_cause_none"
    else
        local dominant = RH_HarvestTracker.getDominantLossFactor(r)
        adviceKey = "rh_advice_" .. dominant
        if totalLost < 5 then
            adviceKey = "rh_advice_perfect"
        end
    end
    if self.adviceText and g_i18n and g_i18n:hasText(adviceKey) then
        self.adviceText:setText(g_i18n:getText(adviceKey))
    end
    end -- if trip

    -- Seasonal Crop Quality & Elevator Impact Summary (always runs even without active trip)
    local farmId = (RH_Api and RH_Api.getActiveFarmId and RH_Api.getActiveFarmId()) or 1
    local farm = tracker and tracker:getFarmData(farmId)
    local curYear = (g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear) or 1
    local yStat = farm and farm.yearlyStats and farm.yearlyStats[curYear] or nil
    local rhSettings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local qMode = (rhSettings and rhSettings.grainQualityMode) or 3

    if self.analyticsQualityGradeText then
        local qVol = (yStat and yStat.qualityVolL) or 0
        if qMode <= 1 or qVol <= 0.1 then
            self.analyticsQualityGradeText:setText((qMode <= 1) and "OFF" or "--")
            if RH_UIColors and RH_UIColors.applyTextColor then
                RH_UIColors.applyTextColor(self.analyticsQualityGradeText, RH_UIColors.DIM or RH_UIColors.WHITE)
            end
            if self.analyticsQualityBreakdownText then
                self.analyticsQualityBreakdownText:setText("--")
            end
        else
            local avgImp = (yStat.qualityImpSum or 0) / qVol
            local avgCrk = (yStat.qualityCrkSum or 0) / qVol
            local avgWetEx = (yStat.qualityWetExSum or 0) / qVol
            local grade, pMod = 2, 0.0
            if RH_CombineMemory and RH_CombineMemory.computeCropQualityGrade then
                local ignoreMoist = (avgWetEx <= 0.001)
                grade, pMod = RH_CombineMemory.computeCropQualityGrade(avgImp, avgCrk, 14.5 + avgWetEx, 14.5, ignoreMoist)
            end
            local clsKey = "rh_quality_class_" .. tostring(grade)
            local clsLbl = (g_i18n and g_i18n:hasText(clsKey)) and g_i18n:getText(clsKey) or ("Class " .. tostring(grade))
            local pctMod = math.floor(pMod * 100 + (pMod >= 0 and 0.5 or -0.5))
            if pctMod ~= 0 then
                local sign = (pctMod > 0) and "+" or ""
                self.analyticsQualityGradeText:setText(string.format("%s (%s%d%%)", clsLbl, sign, pctMod))
            else
                self.analyticsQualityGradeText:setText(clsLbl)
            end
            if RH_UIColors and RH_UIColors.applyTextColor then
                local gCol = RH_UIColors.WHITE
                if grade == 1 then gCol = RH_UIColors.GREEN
                elseif grade == 3 then gCol = RH_UIColors.YELLOW
                elseif grade == 4 then gCol = RH_UIColors.RED
                end
                RH_UIColors.applyTextColor(self.analyticsQualityGradeText, gCol)
            end
            if self.analyticsQualityBreakdownText then
                local impLbl = (g_i18n and g_i18n:hasText("rh_quality_impurity_short")) and g_i18n:getText("rh_quality_impurity_short") or "Trash"
                local crkLbl = (g_i18n and g_i18n:hasText("rh_quality_cracked_short")) and g_i18n:getText("rh_quality_cracked_short") or "Cracked"
                self.analyticsQualityBreakdownText:setText(string.format("%s %.1f%% · %s %.1f%%", impLbl, avgImp, crkLbl, avgCrk))
            end
        end
    end

    if self.analyticsElevatorDeltaText then
        if qMode <= 2 then
            self.analyticsElevatorDeltaText:setText("--")
            if RH_UIColors and RH_UIColors.applyTextColor then
                RH_UIColors.applyTextColor(self.analyticsElevatorDeltaText, RH_UIColors.DIM or RH_UIColors.WHITE)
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
            if RH_UIColors and RH_UIColors.applyTextColor then
                local dCol = (delta > 0.5) and RH_UIColors.GREEN or ((delta < -0.5) and RH_UIColors.RED or RH_UIColors.WHITE)
                RH_UIColors.applyTextColor(self.analyticsElevatorDeltaText, dCol)
            end
            if self.analyticsElevatorSubText then
                local fmt = (g_i18n and g_i18n:hasText("rh_quality_graded_sales")) and g_i18n:getText("rh_quality_graded_sales") or "%d graded deliveries"
                self.analyticsElevatorSubText:setText(string.format(fmt, count))
            end
        end
    end
end
