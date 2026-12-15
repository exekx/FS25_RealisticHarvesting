-- ============================================================================
-- RHM_HarvestHistoryFields.lua
-- Realistic Harvesting Mod - Farm Fields & Harvest by Field Overview Frame
-- ============================================================================
-- Technical architecture:
--   Inherits from GIANTS Engine 10 TabbedMenuFrameElement.
--   Displays comprehensive field-level production, yields, and losses across
--   all farm-owned land and completed contract operations.
--   Supports Season Navigation (< > buttons) for All-Time and per-season views.
--   Supports interactive table row selection: clicking any field updates cards
--   to that field's exact telemetry, metrics, and dominant root loss cause.
--   Applies dynamic context-sensitive coloring to money, losses, wear, and rank.
-- ============================================================================

RHM_HarvestHistoryFields = {}
local HarvestHistoryFields_mt = Class(RHM_HarvestHistoryFields, TabbedMenuFrameElement)

local COLOR_PROFIT   = RHM_UIColors.GREEN
local COLOR_WARN     = RHM_UIColors.ORANGE
local COLOR_NEUTRAL  = RHM_UIColors.WHITE
local COLOR_DIM      = RHM_UIColors.GRAY
local COLOR_YELLOW   = RHM_UIColors.YELLOW

local function getLossColor(lossPct)
    return RHM_UIColors.getLossColor(lossPct)
end

local function getMoneyColor(rawMoney)
    return RHM_UIColors.getMoneyColor(rawMoney)
end

local function getRankColor(rank)
    return RHM_UIColors.getRankColor(rank)
end

local function safeL10n(key, fallback)
    if g_i18n and g_i18n.hasText and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback or ""
end

local function resolveCropLiveState(comp, cropName)
    if comp == nil then
        return nil
    end
    local target = (cropName ~= nil and cropName ~= "" and cropName ~= "--" and cropName ~= "UNKNOWN")
        and string.upper(tostring(cropName)) or nil
    if comp.crops ~= nil then
        if target ~= nil then
            for _, cInfo in pairs(comp.crops) do
                local ck = cInfo.cropKey and string.upper(tostring(cInfo.cropKey)) or ""
                local cn = cInfo.cropName and string.upper(tostring(cInfo.cropName)) or ""
                if ck == target or cn == target then
                    return cInfo.stateKey
                end
            end
        else
            local bestArea = 0
            local bestState = nil
            for _, cInfo in pairs(comp.crops) do
                if (cInfo.totalAreaHa or 0) > bestArea then
                    bestArea = cInfo.totalAreaHa or 0
                    bestState = cInfo.stateKey
                end
            end
            if bestState ~= nil then
                return bestState
            end
        end
    end
    if target == nil and (comp.bareAreaHa or 0) > 0.05 then
        return "bare"
    end
    return nil
end

local function classifyFieldRowStatus(hasNominal, displayCov, isScanned, remHa, isSignificantHarvest, area, isContract, isActiveContract, liveState, isCurrentPeriod)
    if not isCurrentPeriod then
        if (not isContract) and hasNominal and displayCov >= 95.0 then
            return 100.0, string.format("%.0f%% [%s]", 100.0, safeL10n("rhm_status_completed", "Harvested")), "COMPLETED"
        end
        return displayCov, safeL10n("rhm_status_completed", "Harvested"), "COMPLETED"
    end

    if hasNominal and (displayCov >= 95.0 or (isScanned and remHa ~= nil and remHa <= 0.02 and isSignificantHarvest)) then
        return 100.0, string.format("%.0f%% [%s]", 100.0, safeL10n("rhm_status_completed", "Harvested")), "COMPLETED"
    elseif isSignificantHarvest and ((hasNominal and displayCov > 0.5) or area > 0.001) then
        local fmt = (hasNominal and displayCov > 0.5) and "%.0f%% [%s]" or "%.1f%% [%s]"
        if isContract and not isActiveContract then
            return displayCov, string.format(fmt, displayCov, safeL10n("rhm_status_ended", "Ended")), "ENDED"
        end
        return displayCov, string.format(fmt, displayCov, safeL10n("rhm_status_in_progress", "In Progress")), "IN_PROGRESS"
    end

    if liveState == "ready" then
        return 0, safeL10n("rhm_map_crop_state_ready", "Ready"), "READY"
    elseif liveState == "growing" then
        return 0, safeL10n("rhm_map_crop_state_growing", "Growing"), "GROWING"
    elseif liveState == "withered" then
        return 0, safeL10n("rhm_map_crop_state_withered", "Withered"), "WITHERED"
    elseif liveState == "bare" or liveState == "cut" then
        return 0, safeL10n("rhm_map_crop_state_bare", "Tilled / Bare"), "BARE"
    elseif isContract then
        if isActiveContract then
            return 0, safeL10n("rhm_map_crop_state_ready", "Ready"), "READY"
        end
        return 0, safeL10n("rhm_status_ended", "Ended"), "ENDED"
    end
    return 0, safeL10n("rhm_map_crop_state_bare", "Tilled / Bare"), "BARE"
end

local STATUS_SORT_PRIORITY = {
    IN_PROGRESS = 1,
    READY       = 2,
    CONTRACT    = 2,
    GROWING     = 3,
    BARE        = 4,
    WITHERED    = 4,
    OWNED       = 4,
    COMPLETED   = 5,
    ENDED       = 5,
}

local function sortFieldItems(items)
    table.sort(items, function(a, b)
        local pa = STATUS_SORT_PRIORITY[a.statusCode] or 4
        local pb = STATUS_SORT_PRIORITY[b.statusCode] or 4
        if pa ~= pb then
            return pa < pb
        end
        local ca = (a.isActiveContract == true) and 0 or 1
        local cb = (b.isActiveContract == true) and 0 or 1
        if ca ~= cb then
            return ca < cb
        end
        if (a.fieldId or 0) ~= (b.fieldId or 0) then
            return (a.fieldId or 0) < (b.fieldId or 0)
        end
        return tostring(a.crop) < tostring(b.crop)
    end)
end

function RHM_HarvestHistoryFields.new(l18n)
    local self = TabbedMenuFrameElement.new(nil, HarvestHistoryFields_mt)
    self.l18n = l18n
    self.fieldsData = {}
    self.fieldsFilterMode = "all" -- "all" (default), "owned", "contract"
    self.selectedIndex = 1
    self.selectedSeasonIndex = nil
    self.seasonYearList = { "ALL" }
    return self
end

function RHM_HarvestHistoryFields:initialize()
    if self.fieldsTable then
        self.fieldsTable:setDataSource(self)
        self.fieldsTable:setDelegate(self)
    end
end

function RHM_HarvestHistoryFields:onGuiSetupFinished()
    RHM_HarvestHistoryFields:superClass().onGuiSetupFinished(self)
    if self.fieldsTable then
        self.fieldsTable:setDataSource(self)
        self.fieldsTable:setDelegate(self)
    end
end

function RHM_HarvestHistoryFields:updateFilterUI()
    local mode = self.fieldsFilterMode or "all"
    if self.btnFilterAll and self.btnFilterAll.applyProfile then
        self.btnFilterAll:applyProfile(mode == "all" and "rhmSubTabFilterActive" or "rhmSubTabFilter")
        if self.btnFilterAll.setSelected then
            self.btnFilterAll:setSelected(mode == "all")
        end
    end
    if self.btnFilterOwned and self.btnFilterOwned.applyProfile then
        self.btnFilterOwned:applyProfile(mode == "owned" and "rhmSubTabFilterActive" or "rhmSubTabFilter")
        if self.btnFilterOwned.setSelected then
            self.btnFilterOwned:setSelected(mode == "owned")
        end
    end
    if self.btnFilterContract and self.btnFilterContract.applyProfile then
        self.btnFilterContract:applyProfile(mode == "contract" and "rhmSubTabFilterActive" or "rhmSubTabFilter")
        if self.btnFilterContract.setSelected then
            self.btnFilterContract:setSelected(mode == "contract")
        end
    end
end

function RHM_HarvestHistoryFields:onClickFilterAll()
    if self.fieldsFilterMode == "all" then return end
    self.fieldsFilterMode = "all"
    self.selectedIndex = 1
    self:updateFilterUI()
    self:updateData()
end

function RHM_HarvestHistoryFields:onClickFilterOwned()
    if self.fieldsFilterMode == "owned" then return end
    self.fieldsFilterMode = "owned"
    self.selectedIndex = 1
    self:updateFilterUI()
    self:updateData()
end

function RHM_HarvestHistoryFields:onClickFilterContract()
    if self.fieldsFilterMode == "contract" then return end
    self.fieldsFilterMode = "contract"
    self.selectedIndex = 1
    self:updateFilterUI()
    self:updateData()
end

function RHM_HarvestHistoryFields:onFrameOpen()
    RHM_HarvestHistoryFields:superClass().onFrameOpen(self)
    self.selectedIndex = 1
    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local farmId = self:getFarmId()
    self.seasonYearList = (tracker and tracker.getAvailableYears and tracker:getAvailableYears(farmId)) or { currentYear, "ALL" }
    self.selectedSeasonIndex = 1
    for idx, y in ipairs(self.seasonYearList) do
        if tonumber(y) == currentYear then
            self.selectedSeasonIndex = idx
            break
        end
    end
    self:updateFilterUI()
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil then
        if scanner.setForeground ~= nil then
            scanner:setForeground(true)
        end
        if scanner.ensureClientFarmOverview then
            scanner:ensureClientFarmOverview(farmId, false)
        end
        self._lastClientScanVersion = scanner.clientScanVersion or 0
    end
    self:updateData()
end

function RHM_HarvestHistoryFields:update(dt)
    RHM_HarvestHistoryFields:superClass().update(self, dt)
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil then
        if scanner.update then
            scanner:update(dt)
        end
        if (scanner.clientScanVersion or 0) ~= (self._lastClientScanVersion or 0) then
            self._lastClientScanVersion = scanner.clientScanVersion or 0
            self:updateData()
        end
    end
end

function RHM_HarvestHistoryFields:onFrameClose()
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil and scanner.setForeground ~= nil then
        scanner:setForeground(false)
    end
    RHM_HarvestHistoryFields:superClass().onFrameClose(self)
end

function RHM_HarvestHistoryFields:getFarmId()
    if RHM_Api and RHM_Api.getActiveFarmId then
        return RHM_Api.getActiveFarmId()
    end
    return 1
end


function RHM_HarvestHistoryFields:onClickPrevSeason()
    if not self.seasonYearList or #self.seasonYearList <= 1 then return end
    self.selectedSeasonIndex = self.selectedSeasonIndex - 1
    if self.selectedSeasonIndex < 1 then
        self.selectedSeasonIndex = #self.seasonYearList
    end
    self.selectedIndex = 1
    self:updateData()
end

function RHM_HarvestHistoryFields:onClickNextSeason()
    if not self.seasonYearList or #self.seasonYearList <= 1 then return end
    self.selectedSeasonIndex = self.selectedSeasonIndex + 1
    if self.selectedSeasonIndex > #self.seasonYearList then
        self.selectedSeasonIndex = 1
    end
    self.selectedIndex = 1
    self:updateData()
end

function RHM_HarvestHistoryFields:updateData()
    local farmId = self:getFarmId()
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    if not tracker then return end

    local diag = RHM_DiagnosticTool
    local t0 = (diag and diag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil

    local sys = (RHM_UnitConverter and RHM_UnitConverter.getActiveSystem and RHM_UnitConverter.getActiveSystem()) or 1
    local isLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end

    self.seasonYearList = (tracker.getAvailableYears and tracker:getAvailableYears(farmId)) or { currentYear, "ALL" }

    if self.selectedSeasonIndex == nil or self.selectedSeasonIndex < 1 or self.selectedSeasonIndex > #self.seasonYearList then
        self.selectedSeasonIndex = 1
        for idx, y in ipairs(self.seasonYearList) do
            if tonumber(y) == currentYear then
                self.selectedSeasonIndex = idx
                break
            end
        end
    end

    local selectedYear = self.seasonYearList[self.selectedSeasonIndex]
    local isAllTime = (selectedYear == "ALL")
    self.fieldsData = {}

    local titleStr = ""
    if isAllTime then
        titleStr = string.format("[%d/%d]  %s", self.selectedSeasonIndex, #self.seasonYearList, safeL10n("rhm_season_all_time", "All Seasons (All-Time)"))
    else
        local suffix = (tonumber(selectedYear) == currentYear) and (" " .. safeL10n("rhm_season_current_suffix", "[Current]")) or ""
        local sName = string.format(safeL10n("rhm_season_format", "Season %d (Year %d)"), tonumber(selectedYear), tonumber(selectedYear))
        titleStr = string.format("[%d/%d]  %s%s", self.selectedSeasonIndex, #self.seasonYearList, sName, suffix)
    end
    self.currentTitleStr = titleStr

    if isAllTime then
        -- ====================================================================
        -- ALL-TIME VIEW (Aggregated farm-owned fields & all-time history)
        -- ====================================================================
        local fieldList = tracker:getFarmFields(farmId)
        local totalOwnedCount = 0
        local totalContractCount = 0
        local totalNominalArea = 0
        local totalHarvestedArea = 0
        local totalHarvestL = 0
        local totalLostL = 0
        local totalMoney = 0
        local totalWorkSecs = 0

        local cropTotals = {}
        local bestYield = 0

        local reasonSums = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
        local totalGrossRev = 0
        local totalFuelExp = 0
        local fieldItems = {}
        local allScanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner

        for _, f in ipairs(fieldList) do
            if f.isOwned then
                totalOwnedCount = totalOwnedCount + 1
                totalNominalArea = totalNominalArea + (f.nominalAreaHa or 0)
            elseif f.isContract then
                totalContractCount = totalContractCount + 1
            end

            local hArea = f.harvestedAreaHa or 0
            local harvL = f.harvestedLiters or 0
            local lostL = f.lostLiters or 0
            local money = f.lossMoney or 0
            local cropDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(f.lastCrop or f.cropType)) or 0.00075
            local harvT = (f.harvestedMassKg and f.harvestedMassKg > 0) and (f.harvestedMassKg * 0.001) or (harvL * cropDensity)

            totalHarvestedArea = totalHarvestedArea + hArea
            totalHarvestL = totalHarvestL + harvL
            totalLostL = totalLostL + lostL
            totalMoney = totalMoney + money
            totalWorkSecs = totalWorkSecs + (f.sessionDuration or 0)

            totalGrossRev = totalGrossRev + (f.grossRevenue or 0)
            totalFuelExp = totalFuelExp + (f.fuelExpense or 0)

            if f.reasons then
                reasonSums.speed = reasonSums.speed + (f.reasons.speed or 0)
                reasonSums.settings = (reasonSums.settings or 0) + (f.reasons.settings or 0)
                reasonSums.moisture = reasonSums.moisture + (f.reasons.moisture or 0)
                reasonSums.wear = reasonSums.wear + (f.reasons.wear or 0)
                reasonSums.slope = reasonSums.slope + (f.reasons.slope or 0)
            end

            local yieldTha = (hArea > 0.001) and (harvT / hArea) or 0
            if yieldTha > bestYield and hArea >= 0.05 then
                bestYield = yieldTha
            end

            if f.cropVolumes then
                for cName, cLiters in pairs(f.cropVolumes) do
                    cropTotals[cName] = (cropTotals[cName] or 0) + cLiters
                end
            elseif f.lastCrop and f.lastCrop ~= "--" and harvL > 0 then
                cropTotals[f.lastCrop] = (cropTotals[f.lastCrop] or 0) + harvL
            end

            local bioVol = harvL + lostL
            local lossPct = (bioVol > 0) and ((lostL / bioVol) * 100.0) or 0
            local rank = RHM_HarvestTracker.calculateEfficiencyRank(lossPct)

            local isActiveContract = (f.isContract == true) and (RHM_HarvestTracker.isContractField(f.fieldId, farmId) == true)
            local fieldName
            if f.isCustom then
                fieldName = string.format(safeL10n("rhm_map_field_custom_fmt", "Custom Field #%d"), f.customIndex or math.abs(f.fieldId or 1))
            else
                fieldName = string.format(safeL10n("rhm_field_format", "Field %d"), f.fieldId)
                if f.clusterMembers and #f.clusterMembers > 1 then
                    local memberListStr = table.concat(f.clusterMembers, ", ")
                    fieldName = string.format("%s (%s)", fieldName, memberListStr)
                end
            end
            if f.isContract then
                local cTag = isActiveContract
                    and safeL10n("rhm_map_field_cat_contract", "Active Contract")
                    or safeL10n("rhm_fields_contract_past", "Past Contract")
                fieldName = fieldName .. " [" .. cTag .. "]"
            end

            local cov, cropAreaHa, remHa, realFieldAreaHa, isScanned = tracker:getFieldHarvestProgress(farmId, f.fieldId, f.lastCrop, hArea)
            if (not cropAreaHa or cropAreaHa <= 0.001) and f.nominalAreaHa and f.nominalAreaHa > 0.001 then
                cropAreaHa = f.nominalAreaHa
            end
            if not realFieldAreaHa or realFieldAreaHa <= 0.001 then
                realFieldAreaHa = f.nominalAreaHa or cropAreaHa or 0
            end
            local hasNominal = (cropAreaHa and cropAreaHa > 0.001)
            local displayCov = math.min(100.0, cov or 0)
            local isSignificantHarvest = ((hArea or 0) >= 0.04) or ((harvL or 0) >= 250)
            local allComp = f.scannedComp or (allScanner and allScanner.getClientComponentByFieldId and allScanner:getClientComponentByFieldId(farmId, f.fieldId))
            local liveState = resolveCropLiveState(allComp, f.lastCrop)
            local statusStr, statusCode
            displayCov, statusStr, statusCode = classifyFieldRowStatus(
                hasNominal, displayCov, isScanned == true, remHa, isSignificantHarvest, hArea, f.isContract == true, isActiveContract, liveState, true)

            local cropDisplay = f.lastCrop or "--"
            if g_fillTypeManager and cropDisplay ~= "--" and cropDisplay ~= "UNKNOWN" then
                local ft = g_fillTypeManager:getFillTypeByName(cropDisplay)
                if ft and ft.title and ft.title ~= "" then
                    cropDisplay = ft.title
                end
            end
            if RHM_FieldScanner and RHM_FieldScanner.sanitizeCropTitle then
                cropDisplay = RHM_FieldScanner.sanitizeCropTitle(cropDisplay, f.lastCrop)
            end

            local netMarg = f.netMargin or ((f.grossRevenue or 0) - (f.fuelExpense or 0) - money)
            local moneyStr = "$0"
            if g_i18n and g_i18n.formatMoney then
                if netMarg >= 0 then
                    moneyStr = "+" .. g_i18n:formatMoney(netMarg, nil, true, true)
                else
                    moneyStr = "-" .. g_i18n:formatMoney(math.abs(netMarg), nil, true, true)
                end
            else
                moneyStr = string.format("%s$%.0f", (netMarg >= 0 and "+" or "-"), math.abs(netMarg))
            end

            local fieldDominant = RHM_HarvestTracker.getDominantLossFactor(f.reasons)
            local fieldReasonKey = "rhm_cause_" .. tostring(fieldDominant or "speed")
            local sumReasons = (f.reasons and (f.reasons.speed + (f.reasons.settings or 0) + f.reasons.moisture + f.reasons.wear + f.reasons.slope)) or 0
            if (not isLossEnabled) or (lostL <= 0.001 and sumReasons <= 0.001) then
                fieldReasonKey = "rhm_cause_none"
            end
            local fieldDominantText = (g_i18n and g_i18n:hasText(fieldReasonKey) and g_i18n:getText(fieldReasonKey)) or fieldDominant or "Speed"

            table.insert(fieldItems, {
                isOverview = false,
                fieldId = f.fieldId,
                isCustom = f.isCustom == true,
                customIndex = f.customIndex or 0,
                clusterMembers = f.clusterMembers,
                field = fieldName,
                status = statusStr,
                statusCode = statusCode,
                isOwned = f.isOwned,
                isContract = f.isContract,
                isActiveContract = isActiveContract,
                liveState = liveState,
                nominalAreaHa = cropAreaHa or f.nominalAreaHa or 0,
                realFieldAreaHa = realFieldAreaHa or f.nominalAreaHa or 0,
                progressPct = displayCov,
                harvestedAreaHa = hArea,
                area = RHM_UnitConverter.formatArea((cropAreaHa and cropAreaHa > 0 and cropAreaHa) or (f.nominalAreaHa and f.nominalAreaHa > 0 and f.nominalAreaHa) or hArea, sys),
                crop = cropDisplay,
                harvestedLiters = harvL,
                harvestedTons = harvT,
                harvested = (harvL > 0) and string.format("%s (%.0f L)", RHM_UnitConverter.formatMass(harvT, sys), harvL) or "--",
                yieldTha = yieldTha,
                yield = (yieldTha > 0) and RHM_UnitConverter.formatYield(yieldTha, sys) or "--",
                lostLiters = isLossEnabled and lostL or 0,
                lostTons = (isLossEnabled and lostL > 0) and (lostL * cropDensity) or 0,
                lossPct = isLossEnabled and lossPct or 0,
                loss = isLossEnabled and ((bioVol > 0) and string.format("%.2f%%", lossPct) or "--") or "OFF",
                money = moneyStr,
                rawMoney = netMarg,
                lossMoney = money,
                grossRevenue = f.grossRevenue or 0,
                fuelExpense = f.fuelExpense or 0,
                fuelUsedL = f.fuelUsedL or 0,
                rank = isLossEnabled and rank or "A",
                rankDisplay = isLossEnabled and ((bioVol > 0) and string.format("[%s]", rank) or "--") or "[A]",
                operationsCount = f.operationsCount or 1,
                sessionDuration = f.sessionDuration or 0,
                dominantCauseText = fieldDominantText,
                reasons = f.reasons or {}
            })
        end

        sortFieldItems(fieldItems)

        local filteredItems = {}
        local fNominalArea = 0
        local fHarvestedArea = 0
        local fHarvestL = 0
        local fHarvestTons = 0
        local fLostL = 0
        local fLostTons = 0
        local fMoney = 0
        local fGrossRev = 0
        local fFuelExp = 0
        local fWorkSecs = 0
        local fBestYield = 0
        local fBestYieldField = "--"
        local fCropTotals = {}
        local fReasonSums = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }

        local seenAllTimeNominal = {}
        for _, item in ipairs(fieldItems) do
            local match = true
            if self.fieldsFilterMode == "owned" then
                match = (item.isOwned == true) or (not item.isContract)
            elseif self.fieldsFilterMode == "contract" then
                match = (item.isContract == true)
            end
            if match then
                table.insert(filteredItems, item)
                if item.fieldId and not seenAllTimeNominal[item.fieldId] then
                    seenAllTimeNominal[item.fieldId] = true
                    fNominalArea = fNominalArea + (item.realFieldAreaHa or item.nominalAreaHa or 0)
                end
                fHarvestedArea = fHarvestedArea + (item.harvestedAreaHa or 0)
                fHarvestL = fHarvestL + (item.harvestedLiters or 0)
                fHarvestTons = fHarvestTons + (item.harvestedTons or 0)
                fLostL = fLostL + (item.lostLiters or 0)
                fLostTons = fLostTons + (item.lostTons or 0)
                fMoney = fMoney + (item.lossMoney or 0)
                fGrossRev = fGrossRev + (item.grossRevenue or 0)
                fFuelExp = fFuelExp + (item.fuelExpense or 0)
                fWorkSecs = fWorkSecs + (item.sessionDuration or 0)
                if (item.yieldTha or 0) > fBestYield and (item.harvestedAreaHa or 0) >= 0.05 then
                    fBestYield = item.yieldTha
                    local bestLbl = item.isCustom and (item.field or string.format(safeL10n("rhm_map_field_custom_fmt", "Custom Field #%d"), item.customIndex or math.abs(item.fieldId or 1)))
                        or string.format("Field %d", item.fieldId or 0)
                    fBestYieldField = string.format("%s (%.1f t/ha)", bestLbl, item.yieldTha)
                end
                if item.crop and item.crop ~= "--" and (item.harvestedLiters or 0) > 0 then
                    fCropTotals[item.crop] = (fCropTotals[item.crop] or 0) + item.harvestedLiters
                end
                if item.reasons then
                    fReasonSums.speed = fReasonSums.speed + (item.reasons.speed or 0)
                    fReasonSums.settings = (fReasonSums.settings or 0) + (item.reasons.settings or 0)
                    fReasonSums.moisture = fReasonSums.moisture + (item.reasons.moisture or 0)
                    fReasonSums.wear = fReasonSums.wear + (item.reasons.wear or 0)
                    fReasonSums.slope = fReasonSums.slope + (item.reasons.slope or 0)
                end
            end
        end

        local topCropName = "--"
        local topCropVol = 0
        for cName, cVol in pairs(fCropTotals) do
            if cVol > topCropVol then
                topCropVol = cVol
                topCropName = cName
            end
        end
        if g_fillTypeManager and topCropName ~= "--" then
            local ft = g_fillTypeManager:getFillTypeByName(topCropName)
            if ft and ft.title and ft.title ~= "" then
                topCropName = ft.title
            end
        end

        local totalBioAll = fHarvestL + fLostL
        local overallLossPct = (isLossEnabled and totalBioAll > 0) and ((fLostL / totalBioAll) * 100.0) or 0
        local overallHarvestTons = (fHarvestTons > 0 and fHarvestTons) or (fHarvestL * 0.00075)
        local overallLostTons = isLossEnabled and ((fLostTons > 0 and fLostTons) or (fLostL * 0.00075)) or 0
        local overallYield = (fHarvestedArea > 0.001) and (overallHarvestTons / fHarvestedArea) or 0
        local overallRank = isLossEnabled and RHM_HarvestTracker.calculateEfficiencyRank(overallLossPct) or "A"

        local totalNetMargin = fGrossRev - fFuelExp - (isLossEnabled and fMoney or 0)
        local totalMoneyStr = "$0"
        if g_i18n and g_i18n.formatMoney then
            if totalNetMargin >= 0 then
                totalMoneyStr = "+" .. g_i18n:formatMoney(totalNetMargin, nil, true, true)
            else
                totalMoneyStr = "-" .. g_i18n:formatMoney(math.abs(totalNetMargin), nil, true, true)
            end
        else
            totalMoneyStr = string.format("%s$%.0f", (totalNetMargin >= 0 and "+" or "-"), math.abs(totalNetMargin))
        end

        local farmDominantFactor = RHM_HarvestTracker.getDominantLossFactor(fReasonSums)
        local farmReasonKey = "rhm_cause_" .. tostring(farmDominantFactor or "speed")
        if (not isLossEnabled) or ((fLostL <= 0.001) and (fReasonSums.speed + (fReasonSums.settings or 0) + fReasonSums.moisture + fReasonSums.wear + fReasonSums.slope <= 0.001)) then
            farmReasonKey = "rhm_cause_none"
        end
        local farmDominantText = (g_i18n and g_i18n:hasText(farmReasonKey) and g_i18n:getText(farmReasonKey)) or farmDominantFactor or "Speed"

        local effectiveArea = (fNominalArea > 0 and fNominalArea) or fHarvestedArea
        local overviewTitle = safeL10n("rhm_fields_all_overview", "[*] Farm Overview")
        local overviewStatus = string.format("%d %s", #filteredItems, safeL10n("rhm_col_field", "Fields"))
        local headerCountStr = ""

        if self.fieldsFilterMode == "owned" then
            overviewTitle = "[*] " .. safeL10n("rhm_filter_owned", "Owned Fields")
            overviewStatus = string.format("%d %s", #filteredItems, safeL10n("rhm_fields_owned", "Owned"))
            headerCountStr = string.format("%d %s  |  %s", #filteredItems, safeL10n("rhm_filter_owned", "Owned"), RHM_UnitConverter.formatArea(effectiveArea, sys))
        elseif self.fieldsFilterMode == "contract" then
            overviewTitle = "[*] " .. safeL10n("rhm_filter_contracts", "Contracts")
            overviewStatus = string.format("%d %s", #filteredItems, safeL10n("rhm_fields_contract", "Contract"))
            headerCountStr = string.format("%d %s  |  %s", #filteredItems, safeL10n("rhm_filter_contracts", "Contracts"), RHM_UnitConverter.formatArea(effectiveArea, sys))
        else
            headerCountStr = string.format("%d %s (%d %s | %d %s)  |  %s", #filteredItems, safeL10n("rhm_col_field", "Fields"), totalOwnedCount, safeL10n("rhm_fields_owned",
                "Owned"), totalContractCount, safeL10n("rhm_fields_contract", "Contract"), RHM_UnitConverter.formatArea(effectiveArea, sys))
        end

        local overviewItem = {
            isOverview = true,
            field = overviewTitle,
            status = overviewStatus,
            statusCode = "OVERVIEW",
            area = RHM_UnitConverter.formatArea(effectiveArea, sys),
            crop = topCropName,
            harvested = (fHarvestL > 0) and RHM_UnitConverter.formatMass(overallHarvestTons, sys) or "--",
            yield = (overallYield > 0) and RHM_UnitConverter.formatYield(overallYield, sys) or "--",
            loss = isLossEnabled and ((totalBioAll > 0) and string.format("%.2f%%", overallLossPct) or "--") or "OFF",
            money = totalMoneyStr,
            rawMoney = totalNetMargin,
            grossRevenue = fGrossRev,
            fuelExpense = fFuelExp,
            netMargin = totalNetMargin,
            rank = isLossEnabled and ((totalBioAll > 0) and string.format("[%s]", overallRank) or "--") or "[A]",
            rankDisplay = isLossEnabled and ((totalBioAll > 0) and string.format("[%s]", overallRank) or "--") or "[A]",
            totalFieldsCount = #filteredItems,
            totalOwnedCount = (self.fieldsFilterMode == "contract" and 0) or (self.fieldsFilterMode == "owned" and #filteredItems) or totalOwnedCount,
            totalContractCount = (self.fieldsFilterMode == "owned" and 0) or (self.fieldsFilterMode == "contract" and #filteredItems) or totalContractCount,
            totalNominalArea = fNominalArea,
            totalHarvestedArea = fHarvestedArea,
            covPct = (fNominalArea > 0.001) and ((fHarvestedArea / fNominalArea) * 100.0) or 0,
            overallHarvestTons = overallHarvestTons,
            overallYield = overallYield,
            bestYieldField = fBestYieldField,
            topCropName = topCropName,
            totalWorkSecs = fWorkSecs,
            overallLostTons = overallLostTons,
            overallLossPct = overallLossPct,
            totalMoneyStr = totalMoneyStr,
            overallRank = overallRank,
            dominantCauseText = farmDominantText,
            customHeaderCount = headerCountStr
        }

        table.insert(self.fieldsData, overviewItem)
        for _, item in ipairs(filteredItems) do
            table.insert(self.fieldsData, item)
        end
    else
        -- ====================================================================
        -- SPECIFIC SEASON VIEW (Filtered field records for the chosen season)
        -- ====================================================================
        local farm = tracker:getFarmData(farmId)
        local rawHistory = (farm and farm.seasonHistory) or {}
        local numYear = tonumber(selectedYear) or 1
        local summary = tracker.getSeasonSummary and tracker:getSeasonSummary(farmId, numYear)
        local liveScanner = (numYear == currentYear) and g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner or nil

        local function resolveLiveMasterAndMembers(fid)
            local mId = (fid and fid > 0 and tracker and tracker.getMasterFieldId and tracker:getMasterFieldId(farmId, fid)) or fid
            local mems = (mId and mId > 0 and tracker and tracker.getClusterMembers and tracker:getClusterMembers(farmId, mId)) or nil
            if numYear == currentYear and fid and fid > 0 and liveScanner ~= nil and liveScanner.hasClientScan and liveScanner:hasClientScan() and liveScanner.clientFarmId == farmId then
                local comp = (liveScanner.getClientComponentByFieldId and (liveScanner:getClientComponentByFieldId(farmId, fid) or liveScanner:getClientComponentByFieldId(farmId, mId))) or nil
                if comp ~= nil and not comp.isCustom and comp.memberFieldIds ~= nil and #comp.memberFieldIds > 0 then
                    local liveMembers = {}
                    local inLive = {}
                    for _, lmId in ipairs(comp.memberFieldIds) do
                        if lmId > 0 and not inLive[lmId] then
                            inLive[lmId] = true
                            table.insert(liveMembers, lmId)
                        end
                    end
                    table.sort(liveMembers)
                    if #liveMembers > 0 then
                        local registeredMaster = nil
                        if farm and farm.fieldClusters then
                            for _, lmId in ipairs(liveMembers) do
                                if farm.fieldClusters[lmId] ~= nil then
                                    registeredMaster = lmId
                                    break
                                end
                            end
                        end
                        local effMaster = registeredMaster or (((comp.masterFieldId or 0) > 0) and comp.masterFieldId) or liveMembers[1]
                        return effMaster, liveMembers, comp
                    end
                end
            end
            return mId, mems, nil
        end

        local sFieldItems = {}
        local sOwnedCount = 0
        local sContractCount = 0

        local aggregatedMap = {}
        local groupOrder = {}

        -- 1. Aggregate archived trips from seasonHistory for this season
        for _, rec in ipairs(rawHistory) do
            if rec.year == numYear and rec.fieldId and rec.fieldId ~= 0 then
                local fId = rec.fieldId
                local masterFid, liveMems = resolveLiveMasterAndMembers(fId)
                local cName = rec.cropName or "--"
                local isContract = (rec.isContract == true)
                local isGhost = (not isContract) and RHM_HarvestTracker and RHM_HarvestTracker.isGhostNonFieldId and RHM_HarvestTracker.isGhostNonFieldId(masterFid, farmId)
                if not isGhost then
                local groupKey = string.format("%d_%s_%s", masterFid, string.upper(tostring(cName)), isContract and "1" or "0")

                local area = rec.areaHa or 0
                local harvL = rec.harvested or 0
                local lostL = isLossEnabled and (rec.lost or 0) or 0
                local money = isLossEnabled and (rec.lossMoney or 0) or 0
                local cDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(cName)) or 0.00075
                local harvT = (rec.harvestedMassKg and rec.harvestedMassKg > 0) and (rec.harvestedMassKg * 0.001) or (harvL * cDensity)
                local fuelUsed = rec.fuelUsed or (rec.fuelUsedL or 0)

                local pricePerLiter = 0.35
                if g_currentMission and g_currentMission.economyManager and cName ~= "--" and g_fillTypeManager then
                    local ftIdx = g_fillTypeManager:getFillTypeIndexByName(cName)
                    if ftIdx and ftIdx ~= FillType.UNKNOWN and g_currentMission.economyManager.getPricePerLiter then
                        pricePerLiter = g_currentMission.economyManager:getPricePerLiter(ftIdx) or pricePerLiter
                    end
                end

                local fieldGross = harvL * pricePerLiter
                local fieldFuel = (fuelUsed > 0 and fuelUsed or (area * 18.0)) * 1.45

                if not aggregatedMap[groupKey] then
                    aggregatedMap[groupKey] = {
                        fieldId = masterFid,
                        clusterMembers = liveMems,
                        cropName = cName,
                        isContract = isContract,
                        harvestedLiters = 0,
                        harvestedMassKg = 0,
                        harvestedTons = 0,
                        harvestedAreaHa = 0,
                        lostLiters = 0,
                        lossMoney = 0,
                        fuelUsedL = 0,
                        grossRevenue = 0,
                        fuelExpense = 0,
                        sessionDuration = 0,
                        operationsCount = 0,
                        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                    }
                    table.insert(groupOrder, groupKey)
                elseif liveMems and #liveMems > 1 then
                    aggregatedMap[groupKey].clusterMembers = liveMems
                end

                local agg = aggregatedMap[groupKey]
                agg.harvestedLiters = agg.harvestedLiters + harvL
                agg.harvestedMassKg = agg.harvestedMassKg + ((rec.harvestedMassKg and rec.harvestedMassKg > 0) and rec.harvestedMassKg or (harvT * 1000.0))
                agg.harvestedTons = agg.harvestedTons + harvT
                agg.harvestedAreaHa = agg.harvestedAreaHa + area
                agg.lostLiters = agg.lostLiters + lostL
                agg.lossMoney = agg.lossMoney + money
                agg.fuelUsedL = agg.fuelUsedL + fuelUsed
                agg.grossRevenue = agg.grossRevenue + fieldGross
                agg.fuelExpense = agg.fuelExpense + fieldFuel
                agg.sessionDuration = agg.sessionDuration + (rec.sessionDuration or 0)
                agg.operationsCount = agg.operationsCount + 1

                if rec.dominantReason then
                    local rk = tostring(rec.dominantReason)
                    if agg.reasons[rk] ~= nil then
                        agg.reasons[rk] = agg.reasons[rk] + lostL
                    else
                        agg.reasons.speed = agg.reasons.speed + lostL
                    end
                end
                end
            end
        end

        -- 2. Pre-aggregate active in-progress fields & cumulative stats from farm.fieldStats by resolved groupKey, then merge into aggregatedMap
        if numYear == currentYear and farm and farm.fieldStats then
            local fsGrouped = {}
            local fsOrder = {}
            for fId, fStat in pairs(farm.fieldStats) do
                local statYear = fStat.lastYear or currentYear
                if statYear == numYear then
                    local area = fStat.harvestedAreaHa or 0
                    local harvL = fStat.harvestedLiters or 0
                    local isSignificant = (area >= 0.04) or (harvL >= 250)
                    if isSignificant then
                        local masterFid, liveMems = resolveLiveMasterAndMembers(fId)
                        local cName = fStat.lastCropName or fStat.lastCrop or "--"
                        local isContract = (fStat.isContract == true) or RHM_HarvestTracker.isContractField(masterFid, farmId)
                        local isGhost = (not isContract) and RHM_HarvestTracker and RHM_HarvestTracker.isGhostNonFieldId and RHM_HarvestTracker.isGhostNonFieldId(masterFid, farmId)
                        if not isGhost then
                        local groupKey = string.format("%d_%s_%s", masterFid, string.upper(tostring(cName)), isContract and "1" or "0")
                        local lostL = isLossEnabled and (fStat.lostLiters or 0) or 0
                        local money = isLossEnabled and (fStat.lossMoney or 0) or 0
                        local cDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(cName)) or 0.00075
                        local harvT = (fStat.harvestedMassKg and fStat.harvestedMassKg > 0) and (fStat.harvestedMassKg * 0.001) or (harvL * cDensity)
                        local harvMassKg = (fStat.harvestedMassKg and fStat.harvestedMassKg > 0) and fStat.harvestedMassKg or (harvT * 1000.0)
                        local fuelUsed = fStat.fuelUsedL or (area * 18.0)

                        local pricePerLiter = 0.35
                        if g_currentMission and g_currentMission.economyManager and cName ~= "--" and g_fillTypeManager then
                            local ftIdx = g_fillTypeManager:getFillTypeIndexByName(cName)
                            if ftIdx and ftIdx ~= FillType.UNKNOWN and g_currentMission.economyManager.getPricePerLiter then
                                pricePerLiter = g_currentMission.economyManager:getPricePerLiter(ftIdx) or pricePerLiter
                            end
                        end
                        local fieldGross = harvL * pricePerLiter
                        local fieldFuel = (fuelUsed > 0 and fuelUsed or (area * 18.0)) * 1.45

                        local isActivelyWorking = (farm.currentTrip and farm.currentTrip.fieldId == fId and farm.currentTrip.isActive)
                        local isOwned = not isContract
                        if g_fieldManager and g_fieldManager.getFieldById and g_farmlandManager and g_farmlandManager.getFarmlandOwner then
                            local fObj = g_fieldManager:getFieldById(fId)
                            local fmlId = (fObj and fObj.getFarmland and fObj:getFarmland() and fObj:getFarmland().id) or (fObj and fObj.farmlandId) or fId
                            if fmlId and fmlId > 0 then
                                local owner = g_farmlandManager:getFarmlandOwner(fmlId)
                                if owner and owner ~= 0 then
                                    isOwned = (owner == farmId)
                                end
                            end
                        end

                        local shouldInclude = (isOwned or isContract or isActivelyWorking or harvL > 50 or area > 0.05)
                                              and (harvL > 0 or area > 0 or isActivelyWorking)

                        local fsAgg = fsGrouped[groupKey]
                        if not fsAgg then
                            fsAgg = {
                                _fromFieldStats = true,
                                _shouldInclude = shouldInclude,
                                fieldId = masterFid,
                                clusterMembers = liveMems,
                                cropName = cName,
                                isContract = isContract,
                                harvestedLiters = 0,
                                harvestedMassKg = 0,
                                harvestedTons = 0,
                                harvestedAreaHa = 0,
                                lostLiters = 0,
                                lossMoney = 0,
                                fuelUsedL = 0,
                                grossRevenue = 0,
                                fuelExpense = 0,
                                sessionDuration = 0,
                                operationsCount = 0,
                                reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                            }
                            fsGrouped[groupKey] = fsAgg
                            table.insert(fsOrder, groupKey)
                        elseif shouldInclude then
                            fsAgg._shouldInclude = true
                        end
                        if liveMems and #liveMems > 1 then
                            fsAgg.clusterMembers = liveMems
                        end
                        fsAgg.harvestedLiters = fsAgg.harvestedLiters + harvL
                        fsAgg.harvestedMassKg = fsAgg.harvestedMassKg + harvMassKg
                        fsAgg.harvestedTons = fsAgg.harvestedTons + harvT
                        fsAgg.harvestedAreaHa = fsAgg.harvestedAreaHa + area
                        fsAgg.lostLiters = fsAgg.lostLiters + lostL
                        fsAgg.lossMoney = fsAgg.lossMoney + money
                        fsAgg.fuelUsedL = fsAgg.fuelUsedL + fuelUsed
                        fsAgg.grossRevenue = fsAgg.grossRevenue + fieldGross
                        fsAgg.fuelExpense = fsAgg.fuelExpense + fieldFuel
                        fsAgg.sessionDuration = fsAgg.sessionDuration + (fStat.sessionDuration or 0)
                        fsAgg.operationsCount = fsAgg.operationsCount + math.max(1, fStat.operationsCount or 0)
                        if fStat.reasons then
                            for rK, rV in pairs(fStat.reasons) do
                                fsAgg.reasons[rK] = (fsAgg.reasons[rK] or 0) + (rV or 0)
                            end
                        end
                        end
                    end
                end
            end

            for _, groupKey in ipairs(fsOrder) do
                local fsAgg = fsGrouped[groupKey]
                if aggregatedMap[groupKey] then
                    local agg = aggregatedMap[groupKey]
                    agg._fromFieldStats = true
                    agg.clusterMembers = fsAgg.clusterMembers or agg.clusterMembers
                    if fsAgg.harvestedLiters > agg.harvestedLiters or fsAgg.harvestedAreaHa > agg.harvestedAreaHa then
                        agg.harvestedLiters = fsAgg.harvestedLiters
                        agg.harvestedMassKg = fsAgg.harvestedMassKg
                        agg.harvestedTons = fsAgg.harvestedTons
                        agg.harvestedAreaHa = fsAgg.harvestedAreaHa
                        agg.lostLiters = fsAgg.lostLiters
                        agg.lossMoney = fsAgg.lossMoney
                        agg.fuelUsedL = fsAgg.fuelUsedL
                        agg.grossRevenue = fsAgg.grossRevenue
                        agg.fuelExpense = fsAgg.fuelExpense
                        agg.sessionDuration = math.max(agg.sessionDuration, fsAgg.sessionDuration)
                        agg.operationsCount = math.max(agg.operationsCount, fsAgg.operationsCount)
                        agg.reasons = fsAgg.reasons
                    else
                        agg.operationsCount = math.max(agg.operationsCount, fsAgg.operationsCount)
                    end
                elseif fsAgg._shouldInclude then
                    aggregatedMap[groupKey] = fsAgg
                    table.insert(groupOrder, groupKey)
                end
            end
        end

        -- 2b. Merge owned & active fields from getFarmFields for current season (including unharvested split crops & custom fields)
        if numYear == currentYear and tracker and tracker.getFarmFields then
            local currentFarmFields = tracker:getFarmFields(farmId)
            local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
            if currentFarmFields then
                for _, f in ipairs(currentFarmFields) do
                    local masterFid, liveMems, liveComp = resolveLiveMasterAndMembers(f.fieldId)
                    local isContract = (f.isContract == true)
                    local comp = f.scannedComp or liveComp or (scanner and scanner.getClientComponentByFieldId and scanner:getClientComponentByFieldId(farmId, masterFid))
                    local addedCropRows = 0

                    if comp and comp.crops and (f.isOwned or f.isContract) then
                        local maxCropArea = 0
                        for _, cInfo in pairs(comp.crops) do
                            if (cInfo.stateKey == "ready" or cInfo.stateKey == "growing") and (cInfo.totalAreaHa or 0) > maxCropArea then
                                maxCropArea = cInfo.totalAreaHa or 0
                            end
                        end
                        for _, cInfo in pairs(comp.crops) do
                            local cName = cInfo.cropName or cInfo.cropKey or "--"
                            local gk = string.format("%d_%s_%s", masterFid, string.upper(tostring(cName)), isContract and "1" or "0")
                            local isLargest = (maxCropArea > 0 and math.abs((cInfo.totalAreaHa or 0) - maxCropArea) < 0.001)
                            local isPatchSignificant = (RHM_FieldScanner and RHM_FieldScanner.isSignificantCropPatch)
                                and RHM_FieldScanner.isSignificantCropPatch(cInfo.totalAreaHa, comp.realAreaHa, isLargest)
                                or ((cInfo.totalAreaHa or 0) >= 0.05)
                            if (cInfo.stateKey == "ready" or cInfo.stateKey == "growing") and (aggregatedMap[gk] ~= nil or isPatchSignificant) then
                                if aggregatedMap[gk] then
                                    aggregatedMap[gk].nominalAreaHa = cInfo.totalAreaHa or aggregatedMap[gk].nominalAreaHa
                                    aggregatedMap[gk].realFieldAreaHa = comp.realAreaHa or aggregatedMap[gk].realFieldAreaHa
                                    aggregatedMap[gk].clusterMembers = liveMems or f.clusterMembers or aggregatedMap[gk].clusterMembers
                                    aggregatedMap[gk].liveState = cInfo.stateKey
                                else
                                    aggregatedMap[gk] = {
                                        _fromFieldStats = true,
                                        fieldId = masterFid,
                                        clusterMembers = liveMems or f.clusterMembers,
                                        isCustom = f.isCustom == true,
                                        customIndex = f.customIndex or (comp.customIndex or 0),
                                        cropName = cName,
                                        isContract = isContract,
                                        liveState = cInfo.stateKey,
                                        harvestedLiters = 0,
                                        harvestedMassKg = 0,
                                        harvestedTons = 0,
                                        harvestedAreaHa = 0,
                                        nominalAreaHa = cInfo.totalAreaHa or f.nominalAreaHa or 0,
                                        realFieldAreaHa = comp.realAreaHa or f.nominalAreaHa or 0,
                                        lostLiters = 0,
                                        lossMoney = 0,
                                        fuelUsedL = 0,
                                        grossRevenue = 0,
                                        fuelExpense = 0,
                                        sessionDuration = 0,
                                        operationsCount = 0,
                                        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                                    }
                                    table.insert(groupOrder, gk)
                                end
                                addedCropRows = addedCropRows + 1
                            end
                        end
                    end

                    local cName = f.lastCrop or "--"
                    local groupKey = string.format("%d_%s_%s", masterFid, string.upper(tostring(cName)), isContract and "1" or "0")

                    if addedCropRows == 0 and not aggregatedMap[groupKey] then
                        local anyGroupMatch = false
                        for _, existing in pairs(aggregatedMap) do
                            if existing.fieldId == masterFid then
                                anyGroupMatch = true
                                break
                            end
                        end
                        if not anyGroupMatch and (f.isOwned or f.isContract) then
                            local area = f.harvestedAreaHa or 0
                            local harvL = f.harvestedLiters or 0
                            local lostL = isLossEnabled and (f.lostLiters or 0) or 0
                            local money = isLossEnabled and (f.lossMoney or 0) or 0
                            local cDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(cName)) or 0.00075
                            local harvT = (f.harvestedMassKg and f.harvestedMassKg > 0) and (f.harvestedMassKg * 0.001) or (harvL * cDensity)
                            local fuelUsed = f.fuelUsedL or (area * 18.0)

                            local pricePerLiter = 0.35
                            if g_currentMission and g_currentMission.economyManager and cName ~= "--" and g_fillTypeManager then
                                local ftIdx = g_fillTypeManager:getFillTypeIndexByName(cName)
                                if ftIdx and ftIdx ~= FillType.UNKNOWN and g_currentMission.economyManager.getPricePerLiter then
                                    pricePerLiter = g_currentMission.economyManager:getPricePerLiter(ftIdx) or pricePerLiter
                                end
                            end
                            local fieldGross = harvL * pricePerLiter
                            local fieldFuel = (fuelUsed > 0 and fuelUsed or (area * 18.0)) * 1.45

                            aggregatedMap[groupKey] = {
                                _fromFieldStats = true,
                                fieldId = masterFid,
                                clusterMembers = liveMems or f.clusterMembers,
                                isCustom = f.isCustom == true,
                                customIndex = f.customIndex or 0,
                                cropName = cName,
                                isContract = isContract,
                                harvestedLiters = harvL,
                                harvestedMassKg = (f.harvestedMassKg and f.harvestedMassKg > 0) and f.harvestedMassKg or (harvT * 1000.0),
                                harvestedTons = harvT,
                                harvestedAreaHa = area,
                                nominalAreaHa = f.nominalAreaHa or 0,
                                realFieldAreaHa = f.realFieldAreaHa or f.nominalAreaHa or 0,
                                lostLiters = lostL,
                                lossMoney = money,
                                fuelUsedL = fuelUsed,
                                grossRevenue = fieldGross,
                                fuelExpense = fieldFuel,
                                sessionDuration = f.sessionDuration or 0,
                                operationsCount = (harvL > 0 or area > 0) and 1 or 0,
                                reasons = f.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                            }
                            table.insert(groupOrder, groupKey)
                        end
                    end
                end
            end
        end

        -- 3. Construct formatted list items for each aggregated field & crop
        local seenUniqueFields = {}
        local sScanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
        for _, groupKey in ipairs(groupOrder) do
            local agg = aggregatedMap[groupKey]
            if agg then
                local fId = agg.fieldId
                local cName = agg.cropName or "--"
                local isContract = agg.isContract
                local isActiveContract = (numYear == currentYear) and isContract and (RHM_HarvestTracker.isContractField(fId, farmId) == true)
                local area = agg.harvestedAreaHa
                local harvL = agg.harvestedLiters
                local lostL = agg.lostLiters
                local money = agg.lossMoney
                local harvT = agg.harvestedTons
                local yieldTha = (area > 0.001) and (harvT / area) or 0

                local bioVol = harvL + lostL
                local lossPct = (bioVol > 0) and ((lostL / bioVol) * 100.0) or 0
                local rk = RHM_HarvestTracker.calculateEfficiencyRank(lossPct)

                local masterId, members = resolveLiveMasterAndMembers(fId)
                if isActiveContract == false and (numYear == currentYear) and isContract and (masterId ~= fId) then
                    isActiveContract = (RHM_HarvestTracker.isContractField(masterId, farmId) == true)
                end
                if (not members or #members <= 1) and agg.clusterMembers and #agg.clusterMembers > 1 then
                    members = agg.clusterMembers
                end
                local isCustom = (agg.isCustom == true) or (masterId < 0)
                local fieldLabel
                if isCustom then
                    fieldLabel = string.format(safeL10n("rhm_map_field_custom_fmt", "Custom Field #%d"), agg.customIndex or math.abs(masterId))
                else
                    fieldLabel = string.format(safeL10n("rhm_field_format", "Field %d"), masterId)
                    if members and #members > 1 then
                        local memberListStr = table.concat(members, ", ")
                        fieldLabel = string.format("%s (%s)", fieldLabel, memberListStr)
                    end
                end
                if isContract then
                    local cTag = isActiveContract
                        and safeL10n("rhm_map_field_cat_contract", "Active Contract")
                        or safeL10n("rhm_fields_contract_past", "Past Contract")
                    fieldLabel = fieldLabel .. " [" .. cTag .. "]"
                end

                local cropDisplay = cName
                if g_fillTypeManager and cName ~= "--" and cName ~= "UNKNOWN" then
                    local ft = g_fillTypeManager:getFillTypeByName(cName)
                    if ft and ft.title and ft.title ~= "" then
                        cropDisplay = ft.title
                    end
                end
                if cropDisplay == cName and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName then
                    cropDisplay = RHM_CombineSettingsDatabase:getCropDisplayName(cName)
                end
                if RHM_FieldScanner and RHM_FieldScanner.sanitizeCropTitle then
                    cropDisplay = RHM_FieldScanner.sanitizeCropTitle(cropDisplay, cName)
                end

                local netMarg = agg.grossRevenue - agg.fuelExpense - money
                local moneyStr = "$0"
                if g_i18n and g_i18n.formatMoney then
                    if netMarg >= 0 then
                        moneyStr = "+" .. g_i18n:formatMoney(netMarg, nil, true, true)
                    else
                        moneyStr = "-" .. g_i18n:formatMoney(math.abs(netMarg), nil, true, true)
                    end
                else
                    moneyStr = string.format("%s$%.0f", (netMarg >= 0 and "+" or "-"), math.abs(netMarg))
                end

                local dominantFactor = RHM_HarvestTracker.getDominantLossFactor(agg.reasons)
                local reasonKey = "rhm_cause_" .. tostring(dominantFactor or "speed")
                if (not isLossEnabled) or (lostL <= 0.001) then
                    reasonKey = "rhm_cause_none"
                end
                local dominantText = (g_i18n and g_i18n:hasText(reasonKey) and g_i18n:getText(reasonKey)) or dominantFactor or "Speed"

                local cov, nominalArea, remHa, realFieldAreaHa, isScanned = 0, (agg.nominalAreaHa or 0), nil, (agg.realFieldAreaHa or 0), false
                if tracker and tracker.getFieldHarvestProgress then
                    cov, nominalArea, remHa, realFieldAreaHa, isScanned = tracker:getFieldHarvestProgress(farmId, masterId, cName, area)
                else
                    nominalArea = (RHM_HarvestTracker and RHM_HarvestTracker.getFieldNominalAreaHa and RHM_HarvestTracker.getFieldNominalAreaHa(masterId, nil, nil, farmId, cName)) or area
                    realFieldAreaHa = nominalArea
                end
                if (not nominalArea or nominalArea <= 0.001) and agg.nominalAreaHa and agg.nominalAreaHa > 0.001 then
                    nominalArea = agg.nominalAreaHa
                end
                if not nominalArea or nominalArea <= 0.001 then
                    nominalArea = area
                end
                if not realFieldAreaHa or realFieldAreaHa <= 0.001 then
                    realFieldAreaHa = agg.realFieldAreaHa or nominalArea
                end

                local hasNominal = (nominalArea and nominalArea > 0.001)
                if not isScanned and hasNominal then
                    cov = (area / nominalArea) * 100.0
                end
                local displayCov = math.min(100.0, cov or 0)
                local isSignificantHarvest = (area >= 0.04) or (harvL >= 250)
                local liveState = agg.liveState
                if liveState == nil and numYear == currentYear and sScanner and sScanner.getClientComponentByFieldId then
                    liveState = resolveCropLiveState(sScanner:getClientComponentByFieldId(farmId, masterId), cName)
                end
                local statusStr, statusCode
                displayCov, statusStr, statusCode = classifyFieldRowStatus(
                    hasNominal, displayCov, isScanned == true, remHa, isSignificantHarvest, area, isContract == true, isActiveContract, liveState, (numYear == currentYear))

                if not seenUniqueFields[masterId] then
                    seenUniqueFields[masterId] = true
                    if isContract then
                        sContractCount = sContractCount + 1
                    else
                        sOwnedCount = sOwnedCount + 1
                    end
                end

                table.insert(sFieldItems, {
                    isOverview = false,
                    fieldId = masterId,
                    isCustom = isCustom,
                    customIndex = agg.customIndex or 0,
                    clusterMembers = members,
                    field = fieldLabel,
                    status = statusStr,
                    statusCode = statusCode,
                    isOwned = not isContract,
                    isContract = isContract,
                    isActiveContract = isActiveContract,
                    liveState = liveState,
                    nominalAreaHa = nominalArea,
                    realFieldAreaHa = realFieldAreaHa,
                    progressPct = displayCov,
                    harvestedAreaHa = area,
                    area = RHM_UnitConverter.formatArea((nominalArea > 0 and nominalArea) or area, sys),
                    crop = cropDisplay,
                    rawCrop = cName,
                    harvestedLiters = harvL,
                    harvestedTons = harvT,
                    harvested = (harvL > 0) and string.format("%s (%.0f L)", RHM_UnitConverter.formatMass(harvT, sys), harvL) or "--",
                    yieldTha = yieldTha,
                    yield = (yieldTha > 0) and RHM_UnitConverter.formatYield(yieldTha, sys) or "--",
                    lostLiters = isLossEnabled and lostL or 0,
                    lostTons = (isLossEnabled and lostL > 0) and (lostL * (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and
                        RHM_UnitConverter.getCropDensityTonsPerLiter(cName) or 0.00075)) or 0,
                    lossPct = isLossEnabled and lossPct or 0,
                    loss = isLossEnabled and ((bioVol > 0) and string.format("%.2f%%", lossPct) or "--") or "OFF",
                    money = moneyStr,
                    rawMoney = netMarg,
                    lossMoney = money,
                    grossRevenue = agg.grossRevenue or 0,
                    fuelExpense = agg.fuelExpense or 0,
                    fuelUsedL = agg.fuelUsedL or 0,
                    rank = rk,
                    rankDisplay = string.format("[%s]", rk),
                    operationsCount = agg.operationsCount or 1,
                    sessionDuration = agg.sessionDuration or 0,
                    dominantCauseText = dominantText,
                    reasons = agg.reasons
                })
            end
        end

        sortFieldItems(sFieldItems)

        local farmAllFields = (tracker.getFarmFields and tracker:getFarmFields(farmId)) or {}
        local farmTotalOwnedCount = 0
        local farmTotalOwnedArea = 0
        local seenOwnedMasters = {}
        for _, f in ipairs(farmAllFields) do
            if f.isOwned then
                local mId = resolveLiveMasterAndMembers(f.fieldId)
                if not seenOwnedMasters[mId] then
                    seenOwnedMasters[mId] = true
                    farmTotalOwnedCount = farmTotalOwnedCount + 1
                    farmTotalOwnedArea = farmTotalOwnedArea + (f.realFieldAreaHa or f.realAreaHa or f.nominalAreaHa or 0)
                end
            end
        end

        local filteredItems = {}
        local fNominalArea = 0
        local fHarvestedArea = 0
        local fHarvestL = 0
        local fHarvTons = 0
        local fLostL = 0
        local fLostTons = 0
        local fMoney = 0
        local fGrossRev = 0
        local fFuelExp = 0
        local fWorkSecs = 0
        local fBestYield = 0
        local fBestField = "--"
        local fCropTotals = {}
        local seenNominalFields = {}

        for _, item in ipairs(sFieldItems) do
            local match = true
            if self.fieldsFilterMode == "owned" then
                match = (item.isOwned == true) or (not item.isContract)
            elseif self.fieldsFilterMode == "contract" then
                match = (item.isContract == true)
            end
            if match then
                table.insert(filteredItems, item)
                if item.fieldId and not seenNominalFields[item.fieldId] then
                    seenNominalFields[item.fieldId] = true
                    fNominalArea = fNominalArea + (item.realFieldAreaHa or item.nominalAreaHa or 0)
                end
                fHarvestedArea = fHarvestedArea + (item.harvestedAreaHa or 0)
                fHarvestL = fHarvestL + (item.harvestedLiters or 0)
                fHarvTons = fHarvTons + (item.harvestedTons or 0)
                fLostL = fLostL + (item.lostLiters or 0)
                fLostTons = fLostTons + (item.lostTons or 0)
                fMoney = fMoney + (item.lossMoney or 0)
                fGrossRev = fGrossRev + (item.grossRevenue or 0)
                fFuelExp = fFuelExp + (item.fuelExpense or 0)
                fWorkSecs = fWorkSecs + (item.sessionDuration or 0)
                if (item.yieldTha or 0) > fBestYield and (item.harvestedAreaHa or 0) >= 0.05 then
                    fBestYield = item.yieldTha
                    local bestLbl = item.isCustom and (item.field or string.format(safeL10n("rhm_map_field_custom_fmt", "Custom Field #%d"), item.customIndex or math.abs(item.fieldId or 1)))
                        or string.format("Field %d", item.fieldId or 0)
                    fBestField = string.format("%s (%.1f t/ha)", bestLbl, item.yieldTha)
                end
                if item.crop and item.crop ~= "--" and (item.harvestedLiters or 0) > 0 then
                    fCropTotals[item.crop] = (fCropTotals[item.crop] or 0) + item.harvestedLiters
                end
            end
        end

        local topCropName = "--"
        local topCropVol = 0
        for cName, cVol in pairs(fCropTotals) do
            if cVol > topCropVol then
                topCropVol = cVol
                topCropName = cName
            end
        end
        if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName and topCropName ~= "--" then
            topCropName = RHM_CombineSettingsDatabase:getCropDisplayName(topCropName)
        end

        local fTotalBio = fHarvestL + fLostL
        local fOverallLossPct = (isLossEnabled and fTotalBio > 0) and ((fLostL / fTotalBio) * 100.0) or 0
        local fOverallHarvTons = (fHarvTons > 0 and fHarvTons) or (fHarvestL * 0.00075)
        local fOverallLostTons = isLossEnabled and ((fLostTons > 0 and fLostTons) or (fLostL * 0.00075)) or 0
        local fOverallYield = (fHarvestedArea > 0.001) and (fOverallHarvTons / fHarvestedArea) or 0
        local fOverallRank = isLossEnabled and RHM_HarvestTracker.calculateEfficiencyRank(fOverallLossPct) or "A"

        local fNetMargin = fGrossRev - fFuelExp - (isLossEnabled and fMoney or 0)
        local sMoneyStr = "$0"
        if g_i18n and g_i18n.formatMoney then
            if fNetMargin >= 0 then
                sMoneyStr = "+" .. g_i18n:formatMoney(fNetMargin, nil, true, true)
            else
                sMoneyStr = "-" .. g_i18n:formatMoney(math.abs(fNetMargin), nil, true, true)
            end
        else
            sMoneyStr = string.format("%s$%.0f", (fNetMargin >= 0 and "+" or "-"), math.abs(fNetMargin))
        end

        local seasonDominant = (summary and summary.dominantReason) or "speed"
        local sReasonKey = "rhm_cause_" .. tostring(seasonDominant)
        if (not isLossEnabled) or (fLostL <= 0.001) then
            sReasonKey = "rhm_cause_none"
        end
        local sDominantText = (g_i18n and g_i18n:hasText(sReasonKey) and g_i18n:getText(sReasonKey)) or seasonDominant

        local totalFarmNominalArea = fNominalArea
        local totalFarmOwnedCount = sOwnedCount
        if numYear == currentYear and farmTotalOwnedArea > 0 then
            if self.fieldsFilterMode == "owned" or self.fieldsFilterMode == "all" then
                totalFarmNominalArea = math.max(fNominalArea, farmTotalOwnedArea)
                totalFarmOwnedCount = math.max(sOwnedCount, farmTotalOwnedCount)
            end
        end

        local effectiveArea = (totalFarmNominalArea > 0 and totalFarmNominalArea) or fHarvestedArea
        local overviewTitle = string.format("[*] Season %d Overview", numYear)
        local overviewStatus = string.format("%d %s", #filteredItems, safeL10n("rhm_col_field", "Fields"))
        local headerCountStr = ""

        if self.fieldsFilterMode == "owned" then
            overviewTitle = string.format("[*] S%d %s", numYear, safeL10n("rhm_filter_owned", "Owned Fields"))
            overviewStatus = string.format("%d %s", #filteredItems, safeL10n("rhm_fields_owned", "Owned"))
            headerCountStr = string.format("%d %s  |  %s", #filteredItems, safeL10n("rhm_filter_owned", "Owned"), RHM_UnitConverter.formatArea(effectiveArea, sys))
        elseif self.fieldsFilterMode == "contract" then
            overviewTitle = string.format("[*] S%d %s", numYear, safeL10n("rhm_filter_contracts", "Contracts"))
            overviewStatus = string.format("%d %s", #filteredItems, safeL10n("rhm_fields_contract", "Contract"))
            headerCountStr = string.format("%d %s  |  %s", #filteredItems, safeL10n("rhm_filter_contracts", "Contracts"), RHM_UnitConverter.formatArea(effectiveArea, sys))
        else
            headerCountStr = string.format("%d %s (%d %s | %d %s)  |  %s", #filteredItems, safeL10n("rhm_col_field", "Fields"), totalFarmOwnedCount, safeL10n("rhm_fields_owned",
                "Owned"), sContractCount, safeL10n("rhm_fields_contract", "Contract"), RHM_UnitConverter.formatArea(effectiveArea, sys))
        end

        local covPct = (totalFarmNominalArea > 0.001) and ((fHarvestedArea / totalFarmNominalArea) * 100.0) or 0
        if numYear < currentYear and fHarvestedArea >= (totalFarmNominalArea * 0.95) then
            covPct = 100.0
        end

        local seasonOverviewItem = {
            isOverview = true,
            field = overviewTitle,
            status = overviewStatus,
            statusCode = "OVERVIEW",
            area = RHM_UnitConverter.formatArea(effectiveArea, sys),
            crop = topCropName,
            harvested = (fHarvestL > 0) and RHM_UnitConverter.formatMass(fOverallHarvTons, sys) or "--",
            yield = (fOverallYield > 0) and RHM_UnitConverter.formatYield(fOverallYield, sys) or "--",
            loss = isLossEnabled and ((fTotalBio > 0) and string.format("%.2f%%", fOverallLossPct) or "--") or "OFF",
            money = sMoneyStr,
            rawMoney = fNetMargin,
            grossRevenue = fGrossRev,
            fuelExpense = fFuelExp,
            netMargin = fNetMargin,
            rank = string.format("[%s]", fOverallRank),
            rankDisplay = string.format("[%s]", fOverallRank),
            totalFieldsCount = #filteredItems,
            totalOwnedCount = (self.fieldsFilterMode == "contract" and 0) or totalFarmOwnedCount,
            totalContractCount = (self.fieldsFilterMode == "owned" and 0) or (self.fieldsFilterMode == "contract" and #filteredItems) or sContractCount,
            totalNominalArea = totalFarmNominalArea,
            totalHarvestedArea = fHarvestedArea,
            covPct = covPct,
            overallHarvestTons = fOverallHarvTons,
            overallYield = fOverallYield,
            bestYieldField = fBestField,
            topCropName = topCropName,
            totalWorkSecs = (fWorkSecs > 0 and fWorkSecs) or ((summary and summary.sessionDuration) or 0),
            overallLostTons = fOverallLostTons,
            overallLossPct = fOverallLossPct,
            totalMoneyStr = sMoneyStr,
            overallRank = fOverallRank,
            dominantCauseText = sDominantText,
            customHeaderCount = headerCountStr
        }

        table.insert(self.fieldsData, seasonOverviewItem)
        for _, item in ipairs(filteredItems) do
            table.insert(self.fieldsData, item)
        end

        if RHM_DiagnosticTool and RHM_DiagnosticTool.logFieldsRender then
            RHM_DiagnosticTool:logFieldsRender(numYear, filteredItems, fHarvestedArea, fOverallHarvTons, fNetMargin, topCropName, fBestField)
        end
    end

    if #self.fieldsData == 1 then
        table.insert(self.fieldsData, {
            isOverview = false,
            field = "--",
            status = "--",
            area = "--",
            crop = safeL10n("rhm_fields_no_data", "No Field Operations Recorded"),
            harvested = "--",
            yield = "--",
            loss = "--",
            money = "--",
            rank = "--",
            rankDisplay = "--"
        })
    end

    self.selectedIndex = self.selectedIndex or 1
    if self.selectedIndex > #self.fieldsData then
        self.selectedIndex = 1
    end

    self:updateSelectedCardData()

    if self.fieldsTable then
        self.fieldsTable:reloadData()
        if self.fieldsTable.setSelectedIndex then
            self.fieldsTable:setSelectedIndex(self.selectedIndex)
        end
    end

    if t0 ~= nil then
        diag.perfSample("fieldsGui", (getTimeSec() - t0) * 1000.0)
    end
end

function RHM_HarvestHistoryFields:updateSelectedCardData()
    local entry = self.fieldsData[self.selectedIndex] or self.fieldsData[1]
    if not entry then return end

    local sys = (RHM_UnitConverter and RHM_UnitConverter.getActiveSystem and RHM_UnitConverter.getActiveSystem()) or 1
    local isLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    if entry.isOverview then
        -- --------------------------------------------------------------------
        -- OVERVIEW CARDS (Season Total or Farm-Wide Total)
        -- --------------------------------------------------------------------
        if self.fieldsSummaryTitle then
            self.fieldsSummaryTitle:setText(self.currentTitleStr or g_i18n:getText("rhm_tab_fields") or "FARM FIELDS OVERVIEW")
        end
        if self.fieldsSummaryCountText then
            local countStr = entry.customHeaderCount or string.format("%d %s  |  %s", entry.totalFieldsCount or 0, g_i18n:getText("rhm_col_field") or "Fields",
                RHM_UnitConverter.formatArea(entry.totalNominalArea or entry.totalHarvestedArea or 0, sys))
            self.fieldsSummaryCountText:setText(countStr)
        end

        -- CARD 1: Farmland & Progress
        if self.fieldSummaryCard1Title then self.fieldSummaryCard1Title:setText(safeL10n("rhm_card_field_land", "FARMLAND & PROGRESS")) end
        if self.fieldSummaryLabel1_1 then self.fieldSummaryLabel1_1:setText(safeL10n("rhm_fields_total_owned", "Owned Fields")) end
        if self.fieldSummaryOwnedCount then self.fieldSummaryOwnedCount:setText(tostring(entry.totalOwnedCount or 0)) end
        if self.fieldSummaryLabel1_2 then self.fieldSummaryLabel1_2:setText(safeL10n("rhm_col_area", "Total Area")) end
        if self.fieldSummaryTotalArea then self.fieldSummaryTotalArea:setText(RHM_UnitConverter.formatArea(entry.totalNominalArea or 0, sys)) end
        if self.fieldSummaryLabel1_3 then self.fieldSummaryLabel1_3:setText(safeL10n("rhm_hist_total_area", "Harvested Area")) end
        if self.fieldSummaryHarvestedArea then self.fieldSummaryHarvestedArea:setText(RHM_UnitConverter.formatArea(entry.totalHarvestedArea or 0, sys)) end
        if self.fieldSummaryLabel1_4 then self.fieldSummaryLabel1_4:setText(safeL10n("rhm_contract_tag", "Contract")) end
        if self.fieldSummaryContractCount then
            self.fieldSummaryContractCount:setText(tostring(entry.totalContractCount or 0))
            RHM_UIColors.applyTextColor(self.fieldSummaryContractCount, COLOR_NEUTRAL)
        end
        if self.fieldSummaryLabel1_5 then self.fieldSummaryLabel1_5:setText(safeL10n("rhm_field_progress", "Harvest Progress")) end
        if self.fieldSummaryProgressText then
            local displayCov = math.min(100.0, entry.covPct or 0)
            local isDone = (displayCov >= 95.0)
            local statusTxt = isDone and safeL10n("rhm_status_completed", "Completed") or safeL10n("rhm_status_in_progress", "In Progress")
            self.fieldSummaryProgressText:setText(string.format("%.1f%% [%s]", displayCov, statusTxt))
            if self.fieldSummaryProgressText.setTextColor then
                if isDone then
                    self.fieldSummaryProgressText:setTextColor(COLOR_PROFIT[1], COLOR_PROFIT[2], COLOR_PROFIT[3], 1.0)
                elseif displayCov > 0.5 then
                    self.fieldSummaryProgressText:setTextColor(COLOR_YELLOW[1], COLOR_YELLOW[2], COLOR_YELLOW[3], 1.0)
                else
                    self.fieldSummaryProgressText:setTextColor(COLOR_NEUTRAL[1], COLOR_NEUTRAL[2], COLOR_NEUTRAL[3], 1.0)
                end
            end
        end

        -- CARD 2: Production & Yield
        if self.fieldSummaryCard2Title then self.fieldSummaryCard2Title:setText(safeL10n("rhm_card_field_yield", "PRODUCTION & YIELD")) end
        if self.fieldSummaryLabel2_1 then self.fieldSummaryLabel2_1:setText(safeL10n("rhm_clean_harvest", "Clean Harvest")) end
        if self.fieldSummaryTotalHarvest then self.fieldSummaryTotalHarvest:setText(RHM_UnitConverter.formatMass(entry.overallHarvestTons or 0, sys)) end
        if self.fieldSummaryLabel2_2 then self.fieldSummaryLabel2_2:setText(safeL10n("rhm_average_yield", "Average Yield")) end
        if self.fieldSummaryAvgYield then self.fieldSummaryAvgYield:setText(RHM_UnitConverter.formatYield(entry.overallYield or 0, sys)) end
        if self.fieldSummaryLabel2_3 then self.fieldSummaryLabel2_3:setText(safeL10n("rhm_fields_best_yield", "Best Field")) end
        if self.fieldSummaryBestField then self.fieldSummaryBestField:setText(entry.bestYieldField or "--") end
        if self.fieldSummaryLabel2_4 then self.fieldSummaryLabel2_4:setText(safeL10n("rhm_kpi_crop", "Dominant Crop")) end
        if self.fieldSummaryTopCrop then self.fieldSummaryTopCrop:setText(entry.topCropName or "--") end
        if self.fieldSummaryLabel2_5 then self.fieldSummaryLabel2_5:setText(safeL10n("rhm_session_duration", "Session Duration")) end
        local totalSecs = math.floor(entry.totalWorkSecs or 0)
        local hrs = math.floor(totalSecs / 3600)
        local mins = math.floor((totalSecs % 3600) / 60)
        local secs = math.floor(totalSecs % 60)
        local durStr = (hrs > 0) and string.format("%02d:%02d:%02d", hrs, mins, secs) or string.format("%02d:%02d min", mins, secs)
        if self.fieldSummaryWorkDuration then
            self.fieldSummaryWorkDuration:setText(durStr)
        end

    else

        -- --------------------------------------------------------------------
        -- FIELD-SPECIFIC CARDS (Selected field breakdown)
        -- --------------------------------------------------------------------
        if self.fieldsSummaryTitle then
            self.fieldsSummaryTitle:setText(self.currentTitleStr or "--")
        end
        if self.fieldsSummaryCountText then
            local subText = string.format("%s  |  %s", entry.field or "--", entry.status or "--")
            self.fieldsSummaryCountText:setText(subText)
        end

        -- CARD 1: Field Land & Status
        if self.fieldSummaryCard1Title then
            local cardTitle = string.format("%s  |  %s", entry.field or "FIELD", entry.crop or "--")
            self.fieldSummaryCard1Title:setText(cardTitle)
        end
        if self.fieldSummaryLabel1_1 then self.fieldSummaryLabel1_1:setText(safeL10n("rhm_col_field", "Field Number")) end
        if self.fieldSummaryOwnedCount then
            local fieldNumStr = tostring(entry.fieldId or entry.field or "--")
            if entry.isCustom then
                fieldNumStr = entry.field or string.format(safeL10n("rhm_map_field_custom_fmt", "Custom Field #%d"), entry.customIndex or math.abs(entry.fieldId or 1))
            elseif entry.clusterMembers and #entry.clusterMembers > 1 then
                fieldNumStr = string.format("%d (%s)", entry.fieldId, table.concat(entry.clusterMembers, ", "))
            end
            self.fieldSummaryOwnedCount:setText(fieldNumStr)
        end
        if self.fieldSummaryLabel1_2 then self.fieldSummaryLabel1_2:setText(safeL10n("rhm_fields_nominal_area", "Nominal Area")) end
        if self.fieldSummaryTotalArea then
            local cropAreaStr = RHM_UnitConverter.formatArea(entry.nominalAreaHa or 0, sys)
            if (entry.realFieldAreaHa or 0) > (entry.nominalAreaHa or 0) + 0.15 and RHM_UnitConverter.convertArea then
                local cVal, suffix = RHM_UnitConverter.convertArea(entry.nominalAreaHa or 0, sys)
                local rVal = RHM_UnitConverter.convertArea(entry.realFieldAreaHa or 0, sys)
                self.fieldSummaryTotalArea:setText(string.format("%.1f / %.1f %s", cVal, rVal, suffix))
            elseif (entry.realFieldAreaHa or 0) > (entry.nominalAreaHa or 0) + 0.15 then
                self.fieldSummaryTotalArea:setText(string.format("%s / %s", cropAreaStr, RHM_UnitConverter.formatArea(entry.realFieldAreaHa, sys)))
            else
                self.fieldSummaryTotalArea:setText(cropAreaStr)
            end
        end
        if self.fieldSummaryLabel1_3 then self.fieldSummaryLabel1_3:setText(safeL10n("rhm_fields_harvested_area", "Harvested Area")) end
        if self.fieldSummaryHarvestedArea then self.fieldSummaryHarvestedArea:setText(RHM_UnitConverter.formatArea(entry.harvestedAreaHa or 0, sys)) end
        if self.fieldSummaryLabel1_4 then self.fieldSummaryLabel1_4:setText(safeL10n("rhm_fields_total_owned", "Ownership")) end
        if self.fieldSummaryContractCount then
            if entry.isContract then
                if entry.isActiveContract then
                    self.fieldSummaryContractCount:setText(safeL10n("rhm_map_field_cat_contract", "Active Contract"))
                    RHM_UIColors.applyTextColor(self.fieldSummaryContractCount, RHM_UIColors.CYAN)
                else
                    self.fieldSummaryContractCount:setText(safeL10n("rhm_fields_contract_past", "Past Contract"))
                    RHM_UIColors.applyTextColor(self.fieldSummaryContractCount, COLOR_DIM)
                end
            else
                self.fieldSummaryContractCount:setText(safeL10n("rhm_fields_owned", "Owned"))
                RHM_UIColors.applyTextColor(self.fieldSummaryContractCount, COLOR_NEUTRAL)
            end
        end
        if self.fieldSummaryLabel1_5 then self.fieldSummaryLabel1_5:setText(safeL10n("rhm_field_progress", "Harvest Progress")) end
        if self.fieldSummaryProgressText then
            local displayPct = entry.progressPct
            if displayPct == nil then
                local cov = (entry.nominalAreaHa and entry.nominalAreaHa > 0.001) and (((entry.harvestedAreaHa or 0) / entry.nominalAreaHa) * 100.0) or 0
                displayPct = math.min(100.0, cov)
            end
            local sc = entry.statusCode or "OWNED"
            local txt, col
            if sc == "COMPLETED" then
                txt = string.format("%.1f%% [%s]", displayPct, safeL10n("rhm_status_completed", "Harvested"))
                col = COLOR_PROFIT
            elseif sc == "IN_PROGRESS" then
                txt = string.format("%.1f%% [%s]", displayPct, safeL10n("rhm_status_in_progress", "In Progress"))
                col = COLOR_YELLOW
            elseif sc == "ENDED" then
                txt = string.format("%.1f%% [%s]", displayPct, safeL10n("rhm_status_ended", "Ended"))
                col = COLOR_DIM
            elseif sc == "READY" then
                txt = string.format("0.0%% [%s]", safeL10n("rhm_map_crop_state_ready", "Ready"))
                col = RHM_UIColors.ORANGE
            elseif sc == "GROWING" then
                txt = safeL10n("rhm_map_crop_state_growing", "Growing")
                col = RHM_UIColors.CYAN
            elseif sc == "WITHERED" then
                txt = safeL10n("rhm_map_crop_state_withered", "Withered")
                col = RHM_UIColors.RED
            elseif sc == "BARE" then
                txt = safeL10n("rhm_map_crop_state_bare", "Tilled / Bare")
                col = COLOR_DIM
            else
                txt = entry.status or "--"
                col = RHM_UIColors.getStatusColor(sc)
            end
            self.fieldSummaryProgressText:setText(txt)
            RHM_UIColors.applyTextColor(self.fieldSummaryProgressText, col)
        end

        -- CARD 2: Field Production & Yield
        if self.fieldSummaryCard2Title then self.fieldSummaryCard2Title:setText(g_i18n:getText("rhm_card_field_yield") or "PRODUCTION & YIELD") end
        if self.fieldSummaryLabel2_1 then self.fieldSummaryLabel2_1:setText(g_i18n:getText("rhm_clean_harvest") or "Clean Harvest") end
        if self.fieldSummaryTotalHarvest then
            self.fieldSummaryTotalHarvest:setText((entry.harvestedTons and entry.harvestedTons > 0 and RHM_UnitConverter.formatMass(entry.harvestedTons, sys)) or "--")
        end
        if self.fieldSummaryLabel2_2 then self.fieldSummaryLabel2_2:setText(g_i18n:getText("rhm_col_yield") or "Average Yield") end
        if self.fieldSummaryAvgYield then
            self.fieldSummaryAvgYield:setText((entry.yieldTha and entry.yieldTha > 0 and RHM_UnitConverter.formatYield(entry.yieldTha, sys)) or "--")
        end
        if self.fieldSummaryLabel2_3 then self.fieldSummaryLabel2_3:setText(g_i18n:getText("rhm_field_operations") or "Operations") end
        local ops = entry.operationsCount or 0
        if ops <= 0 and ((entry.harvestedLiters and entry.harvestedLiters > 50) or (entry.harvestedAreaHa and entry.harvestedAreaHa > 0.01)) then
            ops = 1
        end

        local opsText = "--"
        if ops > 0 then
            local suffix = "ops"
            local mod10 = ops % 10
            local mod100 = ops % 100
            if mod10 == 1 and mod100 ~= 11 then
                suffix = (g_i18n and g_i18n:hasText("rhm_ops_one") and g_i18n:getText("rhm_ops_one")) or "ops"
            elseif mod10 >= 2 and mod10 <= 4 and (mod100 < 10 or mod100 >= 20) then
                suffix = (g_i18n and g_i18n:hasText("rhm_ops_few") and g_i18n:getText("rhm_ops_few")) or "ops"
            else
                suffix = (g_i18n and g_i18n:hasText("rhm_ops_many") and g_i18n:getText("rhm_ops_many")) or "ops"
            end
            opsText = string.format("%d %s", ops, suffix)
        end
        if self.fieldSummaryBestField then
            self.fieldSummaryBestField:setText(opsText)
        end
        if self.fieldSummaryLabel2_4 then self.fieldSummaryLabel2_4:setText(g_i18n:getText("rhm_kpi_crop") or "Crop") end
        if self.fieldSummaryTopCrop then self.fieldSummaryTopCrop:setText(entry.crop or "--") end
        if self.fieldSummaryLabel2_5 then self.fieldSummaryLabel2_5:setText(g_i18n:getText("rhm_session_duration") or "Field Duration") end
        local totalSecs = math.floor(entry.sessionDuration or 0)
        local hrs = math.floor(totalSecs / 3600)
        local mins = math.floor((totalSecs % 3600) / 60)
        local secs = math.floor(totalSecs % 60)
        local durStr = (hrs > 0) and string.format("%02d:%02d:%02d", hrs, mins, secs) or string.format("%02d:%02d min", mins, secs)
        if self.fieldSummaryWorkDuration then
            self.fieldSummaryWorkDuration:setText(durStr)
        end

    end

    -- CARD 3: Losses & Economic Ledger (Unified for both overview and field-specific views)
    local cardLostTons = entry.lostTons or entry.overallLostTons or 0
    local cardLossPct = entry.lossPct or entry.overallLossPct or 0
    local cardRank = entry.rank or entry.overallRank or "A"

    if self.fieldSummaryCard3Title then self.fieldSummaryCard3Title:setText(g_i18n:getText("rhm_card_field_losses") or "LOSSES & QUALITY") end
    if self.fieldSummaryLabel3_1 then self.fieldSummaryLabel3_1:setText(g_i18n:getText("rhm_loss_volume") or "Loss Volume") end
    if self.fieldSummaryTotalLost then
        if isLossEnabled then
            self.fieldSummaryTotalLost:setText(RHM_UnitConverter.formatMass(cardLostTons, sys))
            if self.fieldSummaryTotalLost.setTextColor then
                local col = getLossColor(cardLossPct)
                self.fieldSummaryTotalLost:setTextColor(col[1], col[2], col[3], col[4])
            end
        else
            self.fieldSummaryTotalLost:setText("--")
            if self.fieldSummaryTotalLost.setTextColor then
                self.fieldSummaryTotalLost:setTextColor(COLOR_DIM[1], COLOR_DIM[2], COLOR_DIM[3], 1.0)
            end
        end
    end
    if self.fieldSummaryLabel3_2 then self.fieldSummaryLabel3_2:setText(g_i18n:getText("rhm_loss_share") or "Loss Share") end
    if self.fieldSummaryAvgLossPct then
        if isLossEnabled then
            self.fieldSummaryAvgLossPct:setText(string.format("%.2f%%", cardLossPct))
            if self.fieldSummaryAvgLossPct.setTextColor then
                local col = getLossColor(cardLossPct)
                self.fieldSummaryAvgLossPct:setTextColor(col[1], col[2], col[3], col[4])
            end
        else
            self.fieldSummaryAvgLossPct:setText("OFF")
            if self.fieldSummaryAvgLossPct.setTextColor then
                self.fieldSummaryAvgLossPct:setTextColor(COLOR_DIM[1], COLOR_DIM[2], COLOR_DIM[3], 1.0)
            end
        end
    end
    if self.fieldSummaryLabel3_3 then self.fieldSummaryLabel3_3:setText(safeL10n("rhm_net_margin", "Net Operating Margin")) end
    if self.fieldSummaryTotalMoney then
        self.fieldSummaryTotalMoney:setText(entry.money or "$0")
        if self.fieldSummaryTotalMoney.setTextColor then
            local col = getMoneyColor(entry.rawMoney)
            self.fieldSummaryTotalMoney:setTextColor(col[1], col[2], col[3], col[4])
        end
    end
    if self.fieldSummaryLabel3_4 then self.fieldSummaryLabel3_4:setText(g_i18n:getText("rhm_efficiency_index") or "Efficiency Class") end
    if self.fieldSummaryEfficiencyRank then
        local rk = isLossEnabled and cardRank or "A"
        local cleanR = tostring(rk):gsub("%[", ""):gsub("%]", "")
        self.fieldSummaryEfficiencyRank:setText(string.format("[%s]", cleanR))
        if self.fieldSummaryEfficiencyRank.setTextColor then
            local col = getRankColor(cleanR)
            self.fieldSummaryEfficiencyRank:setTextColor(col[1], col[2], col[3], col[4])
        end
    end
    if self.fieldSummaryLabel3_5 then self.fieldSummaryLabel3_5:setText(g_i18n:getText("rhm_causes_title") or "Crop Loss Cause") end
    if self.fieldSummaryDominantCause then
        local causeTxt = entry.dominantCauseText or "--"
        self.fieldSummaryDominantCause:setText(causeTxt)
        if self.fieldSummaryDominantCause.setTextColor then
            if causeTxt == "--" or causeTxt == "None" or not isLossEnabled then
                self.fieldSummaryDominantCause:setTextColor(COLOR_DIM[1], COLOR_DIM[2], COLOR_DIM[3], 1.0)
            else
                self.fieldSummaryDominantCause:setTextColor(COLOR_WARN[1], COLOR_WARN[2], COLOR_WARN[3], 1.0)
            end
        end
    end
end


-- ============================================================================
-- SmoothList DataSource & Delegate Callbacks
-- ============================================================================
function RHM_HarvestHistoryFields:getNumberOfSections()
    return 1
end

function RHM_HarvestHistoryFields:getNumberOfItemsInSection(list, section)
    return #self.fieldsData
end

function RHM_HarvestHistoryFields:getTitleForSectionHeader(list, section)
    return ""
end

function RHM_HarvestHistoryFields:onClickListItem(list, section, index, cell)
    local idx = index
    if not idx and type(section) == "number" then idx = section end
    if not idx and type(list) == "number" then idx = list end
    if idx and idx >= 1 and idx <= #self.fieldsData then
        self.selectedIndex = idx
        self:updateSelectedCardData()
    end
end

function RHM_HarvestHistoryFields:onListSelectionChanged(list, section, index)
    local idx = index
    if not idx and type(section) == "number" then idx = section end
    if not idx and type(list) == "number" then idx = list end
    if idx and idx >= 1 and idx <= #self.fieldsData then
        self.selectedIndex = idx
        self:updateSelectedCardData()
    end
end

function RHM_HarvestHistoryFields:populateCellForItemInSection(list, section, index, cell)
    local item = self.fieldsData[index]
    if not item then return end

    local fElem = cell:getDescendantByName("colField")
    if fElem and fElem.setText then
        fElem:setText(item.field or "--")
    end

    local sElem = cell:getDescendantByName("colStatus")
    if sElem and sElem.setText then
        sElem:setText(item.status or "--")
        RHM_UIColors.applyTextColor(sElem, RHM_UIColors.getStatusColor(item.statusCode))
    end

    local aElem = cell:getDescendantByName("colArea")
    if aElem and aElem.setText then aElem:setText(item.area or "--") end

    local cElem = cell:getDescendantByName("colCrop")
    if cElem and cElem.setText then cElem:setText(item.crop or "--") end

    local hElem = cell:getDescendantByName("colHarvested")
    if hElem and hElem.setText then hElem:setText(item.harvested or "--") end

    local yElem = cell:getDescendantByName("colYield")
    if yElem and yElem.setText then yElem:setText(item.yield or "--") end

    local lElem = cell:getDescendantByName("colLoss")
    if lElem and lElem.setText then
        lElem:setText(item.loss or "--")
        if lElem.setTextColor then
            local col = getLossColor(item.lossPct)
            lElem:setTextColor(col[1], col[2], col[3], col[4])
        end
    end

    local mElem = cell:getDescendantByName("colMoney")
    if mElem and mElem.setText then
        mElem:setText(item.money or "--")
        if mElem.setTextColor then
            local col = getMoneyColor(item.rawMoney)
            mElem:setTextColor(col[1], col[2], col[3], col[4])
        end
    end

    local rElem = cell:getDescendantByName("colRank")
    if rElem and rElem.setText then
        rElem:setText(item.rankDisplay or item.rank or "--")
        if rElem.setTextColor then
            local col = getRankColor(item.rank)
            rElem:setTextColor(col[1], col[2], col[3], col[4])
        end
    end
end
