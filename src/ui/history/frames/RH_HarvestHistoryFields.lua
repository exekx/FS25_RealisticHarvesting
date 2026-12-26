-- ============================================================================
-- RHM_HarvestHistoryFields.lua
-- Realistic Harvesting Mod - Farm Fields & In-Place Field Dossier Frame
-- ============================================================================
-- Technical architecture:
--   Inherits from GIANTS Engine 10 TabbedMenuFrameElement.
--   Provides dual filtering (Ownership + Crop/Harvest Status), compact 4-card
--   KPI strip, nested straw byproduct aggregation, and an in-place Field
--   Dossier drill-down with multi-crop cluster switching & operations log.
-- ============================================================================

RHM_HarvestHistoryFields = {}
local HarvestHistoryFields_mt = Class(RHM_HarvestHistoryFields, TabbedMenuFrameElement)

local COLOR_PROFIT  = RHM_UIColors.GREEN
local COLOR_WARN    = RHM_UIColors.ORANGE
local COLOR_NEUTRAL = RHM_UIColors.WHITE
local COLOR_DIM     = RHM_UIColors.GRAY
local COLOR_YELLOW  = RHM_UIColors.YELLOW
local COLOR_CYAN    = RHM_UIColors.CYAN

local FALLBACK_STRAW_CROPS = {
    WHEAT = true,
    BARLEY = true,
    OAT = true,
    RYE = true,
    TRITICALE = true,
    SPELT = true,
}

local safeL10n = RH_UIWidgets.tr
local formatMoneySigned = RHM_UnitConverter.formatMoneySigned
local formatDurationStr = RHM_UnitConverter.formatDurationStr

local function getFieldsHelper(name) return RHM_HarvestHistoryFields[name] end
local function formatCropDisplayName(...) return RHM_HarvestHistoryFields._formatCropDisplayName(...) end
local function mapStatusToFilterKey(...) return RHM_HarvestHistoryFields._mapStatusToFilterKey(...) end
local function sortFieldItems(...) return RHM_HarvestHistoryFields._sortFieldItems(...) end
local function resolveCropPricePerLiter(...) return RHM_HarvestHistoryFields._resolveCropPricePerLiter(...) end
local function resolveCropDensity(...) return RHM_HarvestHistoryFields._resolveCropDensity(...) end
local function isStrawRecordCrop(...) return RHM_HarvestHistoryFields._isStrawRecordCrop(...) end
local function isStrawProducingCrop(...) return RHM_HarvestHistoryFields._isStrawProducingCrop(...) end

local function applyPillStyle(btn, active, activeProf, inactiveProf, labelText)
    if not btn then return end
    if labelText and btn.setText then
        btn:setText(labelText)
    end
    local w = btn.size and btn.size[1] or nil
    local h = btn.size and btn.size[2] or nil
    if btn.applyProfile then
        btn:applyProfile(active and activeProf or inactiveProf)
    end
    if w and h and btn.setSize then
        btn:setSize(w, h)
    end
    if btn.setSelected then
        btn:setSelected(active)
    end
end

function RHM_HarvestHistoryFields.new(l18n)
    local self = TabbedMenuFrameElement.new(nil, HarvestHistoryFields_mt)
    self.l18n = l18n
    self.fieldsData = {}
    self.allCropItems = {}
    self.consolidatedFields = {}
    self.fieldsFilterMode = "all"
    self.statusFilterMode = "all"
    self.selectedIndex = 1
    self.lastClickedIndex = nil
    self.selectedSeasonIndex = nil
    self.seasonYearList = { "ALL" }
    self.isDetailMode = false
    self.detailFieldId = nil
    self.detailIsContract = nil
    self.detailFieldLabel = nil
    self.detailFieldRow = nil
    self.detailClusterCrops = {}
    self.detailActiveCropIdx = 0
    self.detailOpsFilterMode = "all"
    self.detailOpsData = {}
    return self
end

function RHM_HarvestHistoryFields:bindListElements()
    if self.fieldsTable then
        self.fieldsTable:setDataSource(self)
        self.fieldsTable:setDelegate(self)
    end
    if self.detailOpsTable then
        self.detailOpsTable:setDataSource(self)
        self.detailOpsTable:setDelegate(self)
    end
end

function RHM_HarvestHistoryFields:initialize()
    self:bindListElements()
end

function RHM_HarvestHistoryFields:onGuiSetupFinished()
    RHM_HarvestHistoryFields:superClass().onGuiSetupFinished(self)
    self:bindListElements()
end

function RHM_HarvestHistoryFields:updateFilterUI(cntAll, cntOwned, cntContract)
    local mode = self.fieldsFilterMode or "all"
    local allTxt = safeL10n("rhm_filter_all", "All")
    local ownTxt = safeL10n("rhm_filter_owned", "Owned")
    local ctrTxt = safeL10n("rhm_filter_contracts", "Contracts")
    if cntAll ~= nil then
        allTxt = string.format("%s (%d)", allTxt, cntAll)
        ownTxt = string.format("%s (%d)", ownTxt, cntOwned or 0)
        ctrTxt = string.format("%s (%d)", ctrTxt, cntContract or 0)
    end

    applyPillStyle(self.btnFilterAll, mode == "all", "rhmPillFilterActive", "rhmPillFilter", allTxt)
    applyPillStyle(self.btnFilterOwned, mode == "owned", "rhmPillFilterActive", "rhmPillFilter", ownTxt)
    applyPillStyle(self.btnFilterContract, mode == "contract", "rhmPillFilterActive", "rhmPillFilter", ctrTxt)

    local sMode = self.statusFilterMode or "all"
    applyPillStyle(self.btnStatusAll, sMode == "all", "rhmPillFilterActive", "rhmPillFilter")
    applyPillStyle(self.btnStatusActive, sMode == "active", "rhmPillFilterActive", "rhmPillFilter")
    applyPillStyle(self.btnStatusReady, sMode == "ready", "rhmPillFilterActive", "rhmPillFilter")
    applyPillStyle(self.btnStatusGrowing, sMode == "growing", "rhmPillFilterActive", "rhmPillFilter")
    applyPillStyle(self.btnStatusHarvested, sMode == "harvested", "rhmPillFilterActive", "rhmPillFilter")
end

function RHM_HarvestHistoryFields:onClickFilterAll()
    if self.fieldsFilterMode == "all" then return end
    self.fieldsFilterMode = "all"
    self.selectedIndex = 1
    self.lastClickedIndex = nil
    self:updateData()
end

function RHM_HarvestHistoryFields:onClickFilterOwned()
    if self.fieldsFilterMode == "owned" then return end
    self.fieldsFilterMode = "owned"
    self.selectedIndex = 1
    self.lastClickedIndex = nil
    self:updateData()
end

function RHM_HarvestHistoryFields:onClickFilterContract()
    if self.fieldsFilterMode == "contract" then return end
    self.fieldsFilterMode = "contract"
    self.selectedIndex = 1
    self.lastClickedIndex = nil
    self:updateData()
end

function RHM_HarvestHistoryFields:setStatusFilter(mode)
    if self.statusFilterMode == mode then return end
    self.statusFilterMode = mode
    self.selectedIndex = 1
    self.lastClickedIndex = nil
    self:updateData()
end

function RHM_HarvestHistoryFields:onClickStatusAll()       self:setStatusFilter("all") end
function RHM_HarvestHistoryFields:onClickStatusActive()    self:setStatusFilter("active") end
function RHM_HarvestHistoryFields:onClickStatusReady()     self:setStatusFilter("ready") end
function RHM_HarvestHistoryFields:onClickStatusGrowing()   self:setStatusFilter("growing") end
function RHM_HarvestHistoryFields:onClickStatusHarvested() self:setStatusFilter("harvested") end

function RHM_HarvestHistoryFields:onFrameOpen()
    RHM_HarvestHistoryFields:superClass().onFrameOpen(self)
    self.selectedIndex = 1
    self.lastClickedIndex = nil
    self.isDetailMode = false
    self:applyViewVisibility()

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
        if farmId > 0 and scanner.ensureClientFarmOverview then
            scanner:ensureClientFarmOverview(farmId, false)
        end
        self._lastClientScanVersion = scanner.clientScanVersion or 0
    end
    self:updateData(false)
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
            self:updateData(true)
        end
    end
end

function RHM_HarvestHistoryFields:onFrameClose()
    self.isDetailMode = false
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
    self.lastClickedIndex = nil
    self:updateData(false)
end

function RHM_HarvestHistoryFields:onClickNextSeason()
    if not self.seasonYearList or #self.seasonYearList <= 1 then return end
    self.selectedSeasonIndex = self.selectedSeasonIndex + 1
    if self.selectedSeasonIndex > #self.seasonYearList then
        self.selectedSeasonIndex = 1
    end
    self.selectedIndex = 1
    self.lastClickedIndex = nil
    self:updateData(false)
end

function RHM_HarvestHistoryFields:updateKpiCards(filteredItems, totalOwnedAreaFallback, totalOwnedCountFallback, sys, isLossEnabled, numYear, currentYear, isAllTime)
    local fNominalArea = 0
    local fHarvestedArea = 0
    local fHarvestL = 0
    local fHarvestTons = 0
    local fStrawTons = 0
    local fStrawMargin = 0
    local fLostL = 0
    local fLostTons = 0
    local fTotalMargin = 0
    local fReasonSums = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
    local fCropTotals = {}
    local seenNominal = {}
    local activeCount = 0
    local readyCount = 0
    local growingCount = 0
    local harvestedCount = 0
    local bestYield = 0
    local bestYieldField = "--"

    for _, item in ipairs(filteredItems) do
        if item.fieldId and not seenNominal[item.fieldId] then
            seenNominal[item.fieldId] = true
            fNominalArea = fNominalArea + (item.realFieldAreaHa or item.nominalAreaHa or 0)
        end
        fHarvestedArea = fHarvestedArea + (item.harvestedAreaHa or 0)
        fHarvestL = fHarvestL + (item.harvestedLiters or 0)
        fHarvestTons = fHarvestTons + (item.harvestedTons or 0)
        fStrawTons = fStrawTons + (item.strawMassT or 0)
        fStrawMargin = fStrawMargin + (item.strawNetMargin or 0)
        fLostL = fLostL + (item.lostLiters or 0)
        fLostTons = fLostTons + (item.lostTons or 0)
        fTotalMargin = fTotalMargin + (item.rawMoney or 0)

        if item.statusFilterKey == "active" then
            activeCount = activeCount + 1
        elseif item.statusFilterKey == "ready" then
            readyCount = readyCount + 1
        elseif item.statusFilterKey == "growing" then
            growingCount = growingCount + 1
        elseif item.statusFilterKey == "harvested" then
            harvestedCount = harvestedCount + 1
        end

        if (item.yieldTha or 0) > bestYield and (item.harvestedAreaHa or 0) >= 0.05 then
            bestYield = item.yieldTha
            bestYieldField = item.field or "--"
        end
        if item.crop and item.crop ~= "--" and (item.harvestedLiters or 0) > 0 then
            fCropTotals[item.crop] = (fCropTotals[item.crop] or 0) + item.harvestedLiters
        end
        if item.reasons then
            fReasonSums.speed = fReasonSums.speed + (item.reasons.speed or 0)
            fReasonSums.settings = fReasonSums.settings + (item.reasons.settings or 0)
            fReasonSums.moisture = fReasonSums.moisture + (item.reasons.moisture or 0)
            fReasonSums.wear = fReasonSums.wear + (item.reasons.wear or 0)
            fReasonSums.slope = fReasonSums.slope + (item.reasons.slope or 0)
        end
    end

    if (not isAllTime) and numYear == currentYear and totalOwnedAreaFallback > 0 then
        if self.fieldsFilterMode == "owned" or self.fieldsFilterMode == "all" then
            fNominalArea = math.max(fNominalArea, totalOwnedAreaFallback)
        end
    end

    local topCrop = "--"
    local topVol = 0
    for c, v in pairs(fCropTotals) do
        if v > topVol then
            topVol = v
            topCrop = c
        end
    end

    local bioTotal = fHarvestL + fLostL
    local lossPct = (isLossEnabled and bioTotal > 0) and ((fLostL / bioTotal) * 100.0) or 0
    local overallYield = (fHarvestedArea > 0.001) and (fHarvestTons / fHarvestedArea) or 0
    local overallRank = isLossEnabled and RHM_HarvestTracker.calculateEfficiencyRank(lossPct) or "A"

    local domFactor = RHM_HarvestTracker.getDominantLossFactor(fReasonSums)
    local rKey = "rhm_cause_" .. tostring(domFactor or "speed")
    if (not isLossEnabled) or (fLostL <= 0.001) then
        rKey = "rhm_cause_none"
    end
    local domText = safeL10n(rKey, domFactor or "Speed")

    -- KPI 1: Area
    local pctArea = (fNominalArea > 0.01) and math.min(100.0, (fHarvestedArea / fNominalArea) * 100.0) or 0
    if self.kpi1Value then self.kpi1Value:setText(RHM_UnitConverter.formatArea(fHarvestedArea, sys)) end
    if self.kpi1Sub then
        self.kpi1Sub:setText(string.format("%s / %s (%.0f%%)",
            RHM_UnitConverter.formatArea(fHarvestedArea, sys),
            RHM_UnitConverter.formatArea(math.max(fNominalArea, fHarvestedArea), sys), pctArea))
    end

    -- KPI 2: Clean Harvest
    if self.kpi2Value then self.kpi2Value:setText(RHM_UnitConverter.formatMass(fHarvestTons, sys)) end
    if self.kpi2Sub then
        local yStr = (overallYield > 0) and RHM_UnitConverter.formatYield(overallYield, sys) or "--"
        if fStrawTons > 0.05 then
            local sMass = RHM_UnitConverter.formatMass(fStrawTons, sys)
            self.kpi2Sub:setText(string.format("%s  |  %s", yStr, string.format(safeL10n("rhm_fields_straw_inline", "+Straw %s"), sMass)))
        else
            self.kpi2Sub:setText(string.format("%s  |  %s", yStr, topCrop))
        end
    end

    -- KPI 3: Losses & Grade
    if self.kpi3Value then
        if isLossEnabled then
            self.kpi3Value:setText(string.format("%.2f%%  [%s]", lossPct, overallRank))
            RHM_UIColors.applyTextColor(self.kpi3Value, RHM_UIColors.getLossColor(lossPct))
        else
            self.kpi3Value:setText("OFF  [A]")
            RHM_UIColors.applyTextColor(self.kpi3Value, COLOR_DIM)
        end
    end
    if self.kpi3Sub then
        if isLossEnabled then
            self.kpi3Sub:setText(string.format("%s  |  %s", RHM_UnitConverter.formatMass(fLostTons, sys), domText))
        else
            self.kpi3Sub:setText(safeL10n("rhm_loss_disabled", "Simulation Disabled"))
        end
    end

    -- KPI 4: Net Margin
    if self.kpi4Value then
        self.kpi4Value:setText(formatMoneySigned(fTotalMargin))
        RHM_UIColors.applyTextColor(self.kpi4Value, RHM_UIColors.getMoneyColor(fTotalMargin))
    end
    if self.kpi4Sub then
        if math.abs(fStrawMargin) >= 1 then
            self.kpi4Sub:setText(string.format("%s: %s", safeL10n("rhm_fields_straw_badge_collected", "Straw"), formatMoneySigned(fStrawMargin)))
        else
            local parts = {}
            if activeCount > 0 then table.insert(parts, string.format("%d %s", activeCount, safeL10n("rhm_status_in_progress", "In Progress"))) end
            if readyCount > 0 then table.insert(parts, string.format("%d %s", readyCount, safeL10n("rhm_map_crop_state_ready", "Ready"))) end
            if growingCount > 0 then table.insert(parts, string.format("%d %s", growingCount, safeL10n("rhm_map_crop_state_growing", "Growing"))) end
            if harvestedCount > 0 then table.insert(parts, string.format("%d %s", harvestedCount, safeL10n("rhm_status_completed", "Harvested"))) end
            self.kpi4Sub:setText((#parts > 0) and table.concat(parts, " | ") or string.format("0 %s", safeL10n("rhm_col_field", "Fields")))
        end
    end

    if self.fieldsSummaryTitle then
        self.fieldsSummaryTitle:setText(self.currentTitleStr or "--")
    end
    if self.fieldsSummaryCountText then
        self.fieldsSummaryCountText:setText(string.format("%d %s  |  %s",
            #filteredItems, safeL10n("rhm_col_field", "Fields"),
            RHM_UnitConverter.formatArea(math.max(fNominalArea, fHarvestedArea), sys)))
    end

    if (not isAllTime) and RHM_DiagnosticTool and RHM_DiagnosticTool.logFieldsRender then
        RHM_DiagnosticTool:logFieldsRender(numYear, filteredItems, fHarvestedArea, fHarvestTons, fTotalMargin, topCrop, bestYieldField)
    end
end

function RHM_HarvestHistoryFields:updateData(preserveDetail)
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
    local numYear = tonumber(selectedYear) or currentYear

    if isAllTime then
        self.currentTitleStr = string.format("[%d/%d]  %s", self.selectedSeasonIndex, #self.seasonYearList,
            safeL10n("rhm_season_all_time", "All Seasons (All-Time)"))
    else
        local suffix = (numYear == currentYear) and (" " .. safeL10n("rhm_season_current_suffix", "[Current]")) or ""
        local sName = string.format(safeL10n("rhm_season_format", "Season %d (Year %d)"), numYear, numYear)
        self.currentTitleStr = string.format("[%d/%d]  %s%s", self.selectedSeasonIndex, #self.seasonYearList, sName, suffix)
    end

    local items, strawBuckets
    if isAllTime then
        items, strawBuckets = self:buildAllTimeItems(tracker, farmId, currentYear, sys, isLossEnabled)
    else
        items, strawBuckets = self:buildSeasonItems(tracker, farmId, numYear, currentYear, sys, isLossEnabled)
    end

    self:attachStrawAndFinalizeItems(items, strawBuckets, sys, isLossEnabled, isAllTime or (numYear == currentYear))
    self.allCropItems = items

    local consolidated = self:consolidateFieldRows(items, sys, isLossEnabled, isAllTime or (numYear == currentYear))
    sortFieldItems(consolidated)
    self.consolidatedFields = consolidated

    -- Compute farm total owned nominal area fallback for active season KPI 1
    local farmTotalOwnedArea = 0
    local farmTotalOwnedCount = 0
    if (not isAllTime) and numYear == currentYear and tracker.getFarmFields then
        local allFields = tracker:getFarmFields(farmId) or {}
        local seenOwn = {}
        for _, f in ipairs(allFields) do
            if f.isOwned and not f.isContract then
                local mId = (f.fieldId and f.fieldId > 0 and tracker.getMasterFieldId and tracker:getMasterFieldId(farmId, f.fieldId)) or f.fieldId
                if mId and not seenOwn[mId] then
                    seenOwn[mId] = true
                    farmTotalOwnedCount = farmTotalOwnedCount + 1
                    farmTotalOwnedArea = farmTotalOwnedArea + (f.realFieldAreaHa or f.realAreaHa or f.nominalAreaHa or 0)
                end
            end
        end
    end

    -- Count ownership buckets across unique consolidated field rows matching active status filter
    local cntAll, cntOwned, cntContract = 0, 0, 0
    local sMode = self.statusFilterMode or "all"
    for _, row in ipairs(consolidated) do
        local sMatch = (sMode == "all") or (row.statusFilterKey == sMode)
        if sMatch then
            cntAll = cntAll + 1
            if row.isContract then
                cntContract = cntContract + 1
            elseif row.isOwned then
                cntOwned = cntOwned + 1
            end
        end
    end
    self:updateFilterUI(cntAll, cntOwned, cntContract)

    -- Apply dual filter (Ownership + Status)
    local oMode = self.fieldsFilterMode or "all"
    local filteredItems = {}
    for _, row in ipairs(consolidated) do
        local ownMatch = true
        if oMode == "owned" then
            ownMatch = (row.isOwned == true) and (not row.isContract)
        elseif oMode == "contract" then
            ownMatch = (row.isContract == true)
        end
        local statusMatch = (sMode == "all") or (row.statusFilterKey == sMode)
        if ownMatch and statusMatch then
            table.insert(filteredItems, row)
        end
    end

    self:updateKpiCards(filteredItems, farmTotalOwnedArea, farmTotalOwnedCount, sys, isLossEnabled, numYear, currentYear, isAllTime)

    self.fieldsData = {}
    for _, row in ipairs(filteredItems) do
        table.insert(self.fieldsData, row)
    end
    if #self.fieldsData == 0 then
        table.insert(self.fieldsData, {
            isEmpty = true,
            field = "--",
            typeLabel = "--",
            typeColor = COLOR_DIM,
            status = "--",
            statusCode = "BARE",
            area = "--",
            crop = safeL10n("rhm_fields_no_data", "No Fields Recorded"),
            cropCellText = safeL10n("rhm_fields_no_data", "No Fields Recorded"),
            harvested = "--",
            yield = "--",
            loss = "--",
            money = "--",
            rank = "--",
            rankDisplay = "--",
        })
    end

    self.selectedIndex = math.min(self.selectedIndex or 1, #self.fieldsData)
    self:updateOpenDetailsButtonState()

    if self.fieldsTable then
        self.fieldsTable:reloadData()
        if self.fieldsTable.setSelectedIndex then
            self.fieldsTable:setSelectedIndex(self.selectedIndex)
        end
    end

    if self.isDetailMode then
        if preserveDetail and self.detailFieldId ~= nil then
            local found = nil
            for _, row in ipairs(consolidated) do
                if row.fieldId == self.detailFieldId and (row.isContract == self.detailIsContract) then
                    found = row
                    break
                end
            end
            if not found then
                for _, row in ipairs(consolidated) do
                    if row.fieldId == self.detailFieldId then
                        found = row
                        break
                    end
                end
            end
            if found then
                self:openDetailForItem(found, true)
            else
                self:populateEmptySeasonDetail(sys, isLossEnabled)
            end
        else
            self:closeDetail()
        end
    end

    if t0 ~= nil then
        diag.perfSample("fieldsGui", (getTimeSec() - t0) * 1000.0)
    end
end

function RHM_HarvestHistoryFields:getNumberOfSections(list)
    return 1
end

function RHM_HarvestHistoryFields:getNumberOfItemsInSection(list, section)
    if list == self.detailOpsTable then
        return #self.detailOpsData
    end
    return #self.fieldsData
end

function RHM_HarvestHistoryFields:getTitleForSectionHeader(list, section)
    return ""
end

function RHM_HarvestHistoryFields:onClickListItem(list, section, index, cell)
    if list == self.detailOpsTable then
        return
    end
    local idx = index
    if not idx and type(section) == "number" then idx = section end
    if not idx and type(list) == "number" then idx = list end
    if idx and idx >= 1 and idx <= #self.fieldsData then
        local wasSame = (self.lastClickedIndex == idx) and (self.selectedIndex == idx)
        self.selectedIndex = idx
        self.lastClickedIndex = idx
        self:updateOpenDetailsButtonState()
        if wasSame and not self.fieldsData[idx].isEmpty then
            self:openDetailForItem(self.fieldsData[idx])
        end
    end
end

function RHM_HarvestHistoryFields:onListSelectionChanged(list, section, index)
    if list == self.detailOpsTable then
        return
    end
    local idx = index
    if not idx and type(section) == "number" then idx = section end
    if not idx and type(list) == "number" then idx = list end
    if idx and idx >= 1 and idx <= #self.fieldsData then
        self.selectedIndex = idx
        self:updateOpenDetailsButtonState()
    end
end

function RHM_HarvestHistoryFields:populateCellForItemInSection(list, section, index, cell)
    if list == self.detailOpsTable then
        local op = self.detailOpsData[index]
        if not op then return end
        local tElem = cell:getDescendantByName("opType")
        if tElem and tElem.setText then
            tElem:setText(op.typeLabel or "--")
            local tCol = op.isStraw and COLOR_CYAN or COLOR_PROFIT
            RHM_UIColors.applyTextColor(tElem, tCol)
        end
        local mElem = cell:getDescendantByName("opMachine")
        if mElem and mElem.setText then mElem:setText(op.machine or "--") end
        local aElem = cell:getDescendantByName("opArea")
        if aElem and aElem.setText then aElem:setText(op.area or "--") end
        local hElem = cell:getDescendantByName("opHarvest")
        if hElem and hElem.setText then hElem:setText(op.harvest or "--") end
        local lElem = cell:getDescendantByName("opLoss")
        if lElem and lElem.setText then
            lElem:setText(op.loss or "--")
            RHM_UIColors.applyTextColor(lElem, RHM_UIColors.getLossColor(op.lossPct))
        end
        local rElem = cell:getDescendantByName("opRank")
        if rElem and rElem.setText then
            rElem:setText(op.rank or "--")
            RHM_UIColors.applyTextColor(rElem, RHM_UIColors.getRankColor(op.rankRaw))
        end
        return
    end

    local item = self.fieldsData[index]
    if not item then return end

    local fElem = cell:getDescendantByName("colField")
    if fElem and fElem.setText then
        fElem:setText(item.field or "--")
    end

    local tElem = cell:getDescendantByName("colType")
    if tElem and tElem.setText then
        tElem:setText(item.typeLabel or "--")
        RHM_UIColors.applyTextColor(tElem, item.typeColor or COLOR_NEUTRAL)
    end

    local sElem = cell:getDescendantByName("colStatus")
    if sElem and sElem.setText then
        sElem:setText(item.status or "--")
        RHM_UIColors.applyTextColor(sElem, RHM_UIColors.getStatusColor(item.statusCode))
    end

    local aElem = cell:getDescendantByName("colArea")
    if aElem and aElem.setText then aElem:setText(item.area or "--") end

    local cElem = cell:getDescendantByName("colCrop")
    if cElem and cElem.setText then cElem:setText(item.cropCellText or item.crop or "--") end

    local hElem = cell:getDescendantByName("colHarvested")
    if hElem and hElem.setText then hElem:setText(item.harvested or "--") end

    local yElem = cell:getDescendantByName("colYield")
    if yElem and yElem.setText then yElem:setText(item.yield or "--") end

    local lElem = cell:getDescendantByName("colLoss")
    if lElem and lElem.setText then
        lElem:setText(item.loss or "--")
        RHM_UIColors.applyTextColor(lElem, item.isEmpty and COLOR_DIM or RHM_UIColors.getLossColor(item.lossPct))
    end

    local mElem = cell:getDescendantByName("colMoney")
    if mElem and mElem.setText then
        mElem:setText(item.money or "--")
        RHM_UIColors.applyTextColor(mElem, item.isEmpty and COLOR_DIM or RHM_UIColors.getMoneyColor(item.rawMoney))
    end

    local rElem = cell:getDescendantByName("colRank")
    if rElem and rElem.setText then
        rElem:setText(item.rankDisplay or item.rank or "--")
        RHM_UIColors.applyTextColor(rElem, item.isEmpty and COLOR_DIM or RHM_UIColors.getRankColor(item.rank))
    end
end

-- Dossier XML callbacks (delegating into RH_FieldsDossierView)
function RHM_HarvestHistoryFields:onClickBackToList()
    self:closeDetail()
end

function RHM_HarvestHistoryFields:onClickDetailPrevSeason()
    if not self.seasonYearList or #self.seasonYearList <= 1 then return end
    self.selectedSeasonIndex = self.selectedSeasonIndex - 1
    if self.selectedSeasonIndex < 1 then
        self.selectedSeasonIndex = #self.seasonYearList
    end
    self:updateData(true)
end

function RHM_HarvestHistoryFields:onClickDetailNextSeason()
    if not self.seasonYearList or #self.seasonYearList <= 1 then return end
    self.selectedSeasonIndex = self.selectedSeasonIndex + 1
    if self.selectedSeasonIndex > #self.seasonYearList then
        self.selectedSeasonIndex = 1
    end
    self:updateData(true)
end

function RHM_HarvestHistoryFields:onClickOpsFilterAll()
    if self.detailOpsFilterMode == "all" then return end
    self.detailOpsFilterMode = "all"
    self:populateDetailView()
end

function RHM_HarvestHistoryFields:onClickOpsFilterHarvest()
    if self.detailOpsFilterMode == "harvest" then return end
    self.detailOpsFilterMode = "harvest"
    self:populateDetailView()
end

function RHM_HarvestHistoryFields:onClickOpsFilterStraw()
    if self.detailOpsFilterMode == "straw" then return end
    self.detailOpsFilterMode = "straw"
    self:populateDetailView()
end

function RHM_HarvestHistoryFields:onClickOpenDetails()
    local entry = self.fieldsData[self.selectedIndex]
    if entry and not entry.isEmpty then
        self:openDetailForItem(entry)
    end
end

function RHM_HarvestHistoryFields:onClickDetailAllCrops() self:selectDetailCrop(0) end
function RHM_HarvestHistoryFields:onClickDetailCrop1()    self:selectDetailCrop(1) end
function RHM_HarvestHistoryFields:onClickDetailCrop2()    self:selectDetailCrop(2) end
function RHM_HarvestHistoryFields:onClickDetailCrop3()    self:selectDetailCrop(3) end
function RHM_HarvestHistoryFields:onClickDetailCrop4()    self:selectDetailCrop(4) end
