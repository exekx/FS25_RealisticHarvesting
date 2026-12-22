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

local function safeL10n(key, fallback)
    if g_i18n and g_i18n.hasText and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback or ""
end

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

local function formatMoneySigned(val)
    local v = tonumber(val) or 0
    if g_i18n and g_i18n.formatMoney then
        if v >= 0 then
            return "+" .. g_i18n:formatMoney(v, nil, true, true)
        end
        return "-" .. g_i18n:formatMoney(math.abs(v), nil, true, true)
    end
    return string.format("%s$%.0f", (v >= 0 and "+" or "-"), math.abs(v))
end

local function formatDurationStr(totalSecs)
    local s = math.floor(math.max(0, tonumber(totalSecs) or 0))
    local hrs = math.floor(s / 3600)
    local mins = math.floor((s % 3600) / 60)
    local secs = math.floor(s % 60)
    if hrs > 0 then
        return string.format("%02d:%02d:%02d", hrs, mins, secs)
    end
    return string.format("%02d:%02d", mins, secs)
end

local function formatCropDisplayName(cName)
    local disp = cName or "--"
    if disp == "" or disp == "--" or disp == "UNKNOWN" then
        return "--"
    end
    if g_fillTypeManager then
        local ft = g_fillTypeManager:getFillTypeByName(cName)
        if ft and ft.title and ft.title ~= "" then
            disp = ft.title
        end
    end
    if disp == cName and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName then
        disp = RHM_CombineSettingsDatabase:getCropDisplayName(cName)
    end
    if RHM_FieldScanner and RHM_FieldScanner.sanitizeCropTitle then
        disp = RHM_FieldScanner.sanitizeCropTitle(disp, cName)
    end
    return disp
end

local function resolveCropPricePerLiter(cName, isStraw)
    local fallback = isStraw and 0.055 or 0.35
    if not cName or cName == "--" or cName == "UNKNOWN" then
        return fallback
    end
    if g_currentMission and g_currentMission.economyManager and g_fillTypeManager then
        local ftIdx = g_fillTypeManager:getFillTypeIndexByName(cName)
        if (not ftIdx or ftIdx == FillType.UNKNOWN) and isStraw then
            ftIdx = FillType.STRAW
        end
        if ftIdx and ftIdx ~= FillType.UNKNOWN and g_currentMission.economyManager.getPricePerLiter then
            local p = g_currentMission.economyManager:getPricePerLiter(ftIdx)
            if p and p > 0.001 then
                return p
            end
        end
    end
    return fallback
end

local function resolveCropDensity(cName, isStraw)
    if RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter then
        local d = RHM_UnitConverter.getCropDensityTonsPerLiter(cName)
        if d and d > 0 then
            return d
        end
    end
    return isStraw and 0.00018 or 0.00075
end

local function resolveSafeMassKg(liters, savedMassKg, densityTonsPerL, isStraw)
    local l = liters or 0
    local m = savedMassKg or 0
    if isStraw and l > 0 and (m <= 0 or (m / l) > 0.25) then
        local d = (densityTonsPerL and densityTonsPerL > 0 and densityTonsPerL <= 0.00025) and densityTonsPerL or 0.00006
        return l * d * 1000.0
    end
    if m > 0 then
        return m
    end
    return l * (densityTonsPerL or 0.00075) * 1000.0
end

local function isStrawRecordCrop(cropName)
    if not cropName or cropName == "--" or cropName == "UNKNOWN" then
        return false
    end
    local u = string.upper(tostring(cropName))
    if u == "STRAW" or u == "STRAW_WINDROW" then
        return true
    end
    if string.find(u, "STRAW", 1, true) ~= nil then
        return true
    end
    return false
end

local function isStrawProducingCrop(cropName)
    if not cropName or cropName == "--" or cropName == "UNKNOWN" then
        return false
    end
    local u = string.upper(tostring(cropName))
    if string.find(u, "GRASS", 1, true) or string.find(u, "HAY", 1, true)
       or string.find(u, "ALFALFA", 1, true) or string.find(u, "CLOVER", 1, true)
       or string.find(u, "MEADOW", 1, true) then
        return false
    end
    if g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByName then
        local ft = g_fruitTypeManager:getFruitTypeByName(u) or g_fruitTypeManager:getFruitTypeByName(cropName)
        if ft ~= nil and ft.index ~= nil and g_fruitTypeManager.getWindrowFillTypeIndexByFruitTypeIndex and FillType then
            local windrowFtIdx = g_fruitTypeManager:getWindrowFillTypeIndexByFruitTypeIndex(ft.index)
            if windrowFtIdx == FillType.STRAW then
                return true
            end
            if windrowFtIdx ~= nil and windrowFtIdx ~= FillType.UNKNOWN and g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex then
                local wName = g_fillTypeManager:getFillTypeNameByIndex(windrowFtIdx)
                if type(wName) == "string" and string.find(string.upper(wName), "STRAW", 1, true) ~= nil then
                    return true
                end
            end
            return false
        end
    end
    return FALLBACK_STRAW_CROPS[u] == true
end

local function resolveFieldOwnership(fieldId, farmId, savedIsContract)
    local isNowContract = false
    if RHM_HarvestTracker and RHM_HarvestTracker.isContractField then
        isNowContract = (RHM_HarvestTracker.isContractField(fieldId, farmId) == true)
    end
    local ownedByFarm = nil
    if RHM_HarvestTracker and RHM_HarvestTracker.isFieldOwnedByFarm then
        ownedByFarm = RHM_HarvestTracker.isFieldOwnedByFarm(fieldId, farmId)
    end
    local isContract = isNowContract or (ownedByFarm == false) or (savedIsContract == true)
    local isOwned = (ownedByFarm == true) and (not isContract)
    return isOwned, isContract, isNowContract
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

local function classifyFieldRowStatus(hasNominal, displayCov, isScanned, remHa, isSigHarv, area, isContract, isActContract, liveState, isCurr)
    if not isCurr then
        if (not isContract) and hasNominal and displayCov >= 95.0 then
            return 100.0, string.format("%.0f%% [%s]", 100.0, safeL10n("rhm_status_completed", "Harvested")), "COMPLETED"
        end
        return displayCov, safeL10n("rhm_status_completed", "Harvested"), "COMPLETED"
    end

    if hasNominal and (displayCov >= 95.0 or (isScanned and remHa ~= nil and remHa <= 0.02 and isSigHarv)) then
        return 100.0, string.format("%.0f%% [%s]", 100.0, safeL10n("rhm_status_completed", "Harvested")), "COMPLETED"
    elseif isSigHarv and ((hasNominal and displayCov > 0.5) or area > 0.001) then
        local fmt = (hasNominal and displayCov > 0.5) and "%.0f%% [%s]" or "%.1f%% [%s]"
        if isContract and not isActContract then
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
        if isActContract then
            return 0, safeL10n("rhm_map_crop_state_ready", "Ready"), "READY"
        end
        return 0, safeL10n("rhm_status_ended", "Ended"), "ENDED"
    end
    return 0, safeL10n("rhm_map_crop_state_bare", "Tilled / Bare"), "BARE"
end

local function mapStatusToFilterKey(statusCode)
    if statusCode == "IN_PROGRESS" then
        return "active"
    elseif statusCode == "READY" or statusCode == "CONTRACT" then
        return "ready"
    elseif statusCode == "GROWING" or statusCode == "WITHERED" or statusCode == "BARE" or statusCode == "UNKNOWN" then
        return "growing"
    elseif statusCode == "COMPLETED" or statusCode == "ENDED" then
        return "harvested"
    end
    return "growing"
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

local function buildFieldBaseLabel(fieldId, isCustom, customIndex, clusterMembers)
    if isCustom then
        return string.format(safeL10n("rhm_map_field_custom_fmt", "Custom Field #%d"), customIndex or math.abs(fieldId or 1))
    end
    local lbl = string.format(safeL10n("rhm_field_format", "Field %d"), fieldId or 0)
    if clusterMembers and #clusterMembers > 1 then
        lbl = string.format("%s (%s)", lbl, table.concat(clusterMembers, ", "))
    end
    return lbl
end

local function buildTypeBadge(isContract, isActiveContract)
    if isContract then
        if isActiveContract then
            return safeL10n("rhm_fields_contract", "Contract"), COLOR_CYAN
        end
        return safeL10n("rhm_fields_contract_past", "Past Contract"), COLOR_DIM
    end
    return safeL10n("rhm_fields_owned", "Owned"), COLOR_NEUTRAL
end

local function addEmptyBucketOp(opsMap, masterFid, cropName, opEntry)
    local key = string.format("%d_%s", masterFid or 0, string.upper(tostring(cropName or "--")))
    opsMap[key] = opsMap[key] or {}
    table.insert(opsMap[key], opEntry)
end

local function accumulateStrawBucket(strawBuckets, masterFid, data)
    if not masterFid or masterFid == 0 then
        return
    end
    local b = strawBuckets[masterFid]
    if not b then
        b = {
            fieldId = masterFid,
            clusterMembers = data.clusterMembers,
            isCustom = data.isCustom == true,
            customIndex = data.customIndex or 0,
            isContract = data.isContract == true,
            isOwned = data.isOwned == true,
            strawLiters = 0,
            strawMassKg = 0,
            strawMassT = 0,
            strawAreaHa = 0,
            strawLostL = 0,
            strawLossMoney = 0,
            strawGrossRev = 0,
            strawFuelExp = 0,
            strawFuelUsedL = 0,
            strawDuration = 0,
            strawOpsCount = 0,
            strawIsActive = false,
            strawOps = {},
            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
        }
        strawBuckets[masterFid] = b
    end
    if data.clusterMembers and #data.clusterMembers > 1 then
        b.clusterMembers = data.clusterMembers
    end
    if data.isActive then
        b.strawIsActive = true
    end
    if data.opEntry then
        table.insert(b.strawOps, data.opEntry)
    end
    if data.replaceTotals then
        b.strawLiters = math.max(b.strawLiters, data.liters or 0)
        b.strawMassKg = math.max(b.strawMassKg, data.massKg or 0)
        b.strawMassT = math.max(b.strawMassT, data.tons or 0)
        b.strawAreaHa = math.max(b.strawAreaHa, data.areaHa or 0)
        b.strawLostL = math.max(b.strawLostL, data.lostL or 0)
        b.strawLossMoney = math.max(b.strawLossMoney, data.lossMoney or 0)
        b.strawGrossRev = math.max(b.strawGrossRev, data.grossRev or 0)
        b.strawFuelExp = math.max(b.strawFuelExp, data.fuelExp or 0)
        b.strawFuelUsedL = math.max(b.strawFuelUsedL, data.fuelUsedL or 0)
        b.strawDuration = math.max(b.strawDuration, data.duration or 0)
        b.strawOpsCount = math.max(b.strawOpsCount, data.opsCount or 0)
    else
        b.strawLiters = b.strawLiters + (data.liters or 0)
        b.strawMassKg = b.strawMassKg + (data.massKg or 0)
        b.strawMassT = b.strawMassT + (data.tons or 0)
        b.strawAreaHa = b.strawAreaHa + (data.areaHa or 0)
        b.strawLostL = b.strawLostL + (data.lostL or 0)
        b.strawLossMoney = b.strawLossMoney + (data.lossMoney or 0)
        b.strawGrossRev = b.strawGrossRev + (data.grossRev or 0)
        b.strawFuelExp = b.strawFuelExp + (data.fuelExp or 0)
        b.strawFuelUsedL = b.strawFuelUsedL + (data.fuelUsedL or 0)
        b.strawDuration = b.strawDuration + (data.duration or 0)
        b.strawOpsCount = b.strawOpsCount + (data.opsCount or 0)
        if data.reasons then
            b.reasons.speed = (b.reasons.speed or 0) + (data.reasons.speed or 0)
            b.reasons.settings = (b.reasons.settings or 0) + (data.reasons.settings or 0)
            b.reasons.moisture = (b.reasons.moisture or 0) + (data.reasons.moisture or 0)
            b.reasons.wear = (b.reasons.wear or 0) + (data.reasons.wear or 0)
            b.reasons.slope = (b.reasons.slope or 0) + (data.reasons.slope or 0)
        end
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

function RHM_HarvestHistoryFields:isDetailOpen()
    return self.isDetailMode == true
end

function RHM_HarvestHistoryFields:applyViewVisibility()
    if self.fieldsListPanel and self.fieldsListPanel.setVisible then
        self.fieldsListPanel:setVisible(not self.isDetailMode)
    end
    if self.fieldDetailPanel and self.fieldDetailPanel.setVisible then
        self.fieldDetailPanel:setVisible(self.isDetailMode)
    end
    local histGui = g_realisticHarvestManager and g_realisticHarvestManager.historyGUI
    if histGui and histGui.updateMenuButtonsForPage then
        histGui:updateMenuButtonsForPage(self)
    end
end

function RHM_HarvestHistoryFields:closeDetail()
    if not self.isDetailMode then
        return
    end
    self.isDetailMode = false
    self:applyViewVisibility()
    if self.fieldsTable and self.fieldsTable.setSelectedIndex and #self.fieldsData > 0 then
        local idx = math.min(self.selectedIndex or 1, #self.fieldsData)
        self.fieldsTable:setSelectedIndex(idx)
    end
end

function RHM_HarvestHistoryFields:onClickBackToList()
    self:closeDetail()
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

local function buildCombineDisplayNames(farm)
    local displayNames = {}
    if not (farm and farm.combineTrips) then
        return displayNames
    end
    local keys = {}
    for k, _ in pairs(farm.combineTrips) do
        table.insert(keys, k)
    end
    table.sort(keys)
    local modelCount = {}
    for _, k in ipairs(keys) do
        local fInfo = farm.fleetStats and farm.fleetStats[k]
        local rawBase = (fInfo and fInfo.name and fInfo.name ~= "" and fInfo.name) or k
        local baseName = (RHM_HarvestTracker and RHM_HarvestTracker.stripHelperSuffix)
            and RHM_HarvestTracker.stripHelperSuffix(rawBase) or rawBase
        modelCount[baseName] = (modelCount[baseName] or 0) + 1
        if modelCount[baseName] > 1 then
            displayNames[k] = string.format("%s #%d", baseName, modelCount[baseName])
        else
            displayNames[k] = baseName
        end
    end
    return displayNames
end

function RHM_HarvestHistoryFields:buildAllTimeItems(tracker, farmId, currentYear, sys, isLossEnabled)
    local farm = tracker:getFarmData(farmId)
    local fieldList = (tracker.getFarmFields and tracker:getFarmFields(farmId)) or {}
    local rawHistory = (farm and farm.seasonHistory) or {}
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner

    local opsByFieldCrop = {}
    local strawBuckets = {}

    for _, rec in ipairs(rawHistory) do
        if rec.fieldId and rec.fieldId ~= 0 then
            local mId = (rec.fieldId > 0 and tracker.getMasterFieldId and tracker:getMasterFieldId(farmId, rec.fieldId)) or rec.fieldId
            local cName = rec.cropName or "--"
            local isStraw = isStrawRecordCrop(cName)
            local harvL = rec.harvested or 0
            local lostL = isLossEnabled and (rec.lost or 0) or 0
            local cDen = resolveCropDensity(cName, isStraw)
            local harvMassKg = resolveSafeMassKg(harvL, rec.harvestedMassKg, cDen, isStraw)
            local harvT = harvMassKg * 0.001
            local rawRecName = (rec.machineName and rec.machineName ~= "") and rec.machineName or nil
            local cleanRecName = rawRecName and ((RHM_HarvestTracker and RHM_HarvestTracker.stripHelperSuffix) and RHM_HarvestTracker.stripHelperSuffix(rawRecName) or rawRecName) or nil
            local mLbl = cleanRecName
                or string.format("%s (%s)", formatCropDisplayName(cName), safeL10n("rhm_fields_op_archived", "Archived"))
            local opEntry = {
                isStraw = isStraw,
                isLive = false,
                hasMachineName = (cleanRecName ~= nil and cleanRecName ~= ""),
                machineKey = rec.machineKey or "",
                cropName = cName,
                cropDisplay = formatCropDisplayName(cName),
                typeLabel = isStraw and safeL10n("rhm_fields_op_straw", "Straw") or safeL10n("rhm_fields_op_harvest", "Harvest"),
                machine = mLbl,
                areaHa = rec.areaHa or 0,
                harvL = harvL,
                harvT = harvT,
                lostL = lostL,
                bioVol = harvL + lostL,
                rank = isLossEnabled and (rec.efficiencyRank or "A") or "A",
            }
            if isStraw then
                local price = resolveCropPricePerLiter(cName, true)
                local fuelUsed = rec.fuelUsed or rec.fuelUsedL or 0
                local _, isContract = resolveFieldOwnership(mId, farmId, rec.isContract == true)
                accumulateStrawBucket(strawBuckets, mId, {
                    isContract = isContract,
                    isOwned = not isContract,
                    liters = harvL,
                    massKg = harvMassKg,
                    tons = harvT,
                    areaHa = rec.areaHa or 0,
                    lostL = lostL,
                    lossMoney = isLossEnabled and (rec.lossMoney or 0) or 0,
                    grossRev = harvL * price,
                    fuelExp = (fuelUsed > 0 and fuelUsed or ((rec.areaHa or 0) * 18.0)) * 1.45,
                    fuelUsedL = fuelUsed,
                    duration = rec.sessionDuration or 0,
                    opsCount = 1,
                    opEntry = opEntry,
                })
            else
                addEmptyBucketOp(opsByFieldCrop, mId, cName, opEntry)
            end
        end
    end

    if farm and farm.combineTrips then
        local combineDisplayNames = buildCombineDisplayNames(farm)
        for machineKey, mTrip in pairs(farm.combineTrips) do
            if mTrip.fieldId and mTrip.fieldId ~= 0 and ((mTrip.harvestedLiters or 0) > 10 or (mTrip.harvestedAreaHa or 0) > 0.005) then
                local mId = (mTrip.fieldId > 0 and tracker.getMasterFieldId and tracker:getMasterFieldId(farmId, mTrip.fieldId)) or mTrip.fieldId
                local cName = mTrip.cropName or "--"
                local isStraw = isStrawRecordCrop(cName)
                local fInfo = farm.fleetStats and farm.fleetStats[machineKey]
                local mName = combineDisplayNames[machineKey] or (fInfo and fInfo.name) or machineKey
                local harvL = mTrip.harvestedLiters or 0
                local lostL = isLossEnabled and (mTrip.lostLiters or 0) or 0
                local cDen = resolveCropDensity(cName, isStraw)
                local harvT = resolveSafeMassKg(harvL, mTrip.harvestedMassKg, cDen, isStraw) * 0.001
                local opEntry = {
                    isStraw = isStraw,
                    isLive = false,
                    hasMachineName = true,
                    machineKey = machineKey or "",
                    cropName = cName,
                    cropDisplay = formatCropDisplayName(cName),
                    typeLabel = isStraw and safeL10n("rhm_fields_op_straw", "Straw") or safeL10n("rhm_fields_op_harvest", "Harvest"),
                    machine = mName,
                    areaHa = mTrip.harvestedAreaHa or 0,
                    harvL = harvL,
                    harvT = harvT,
                    lostL = lostL,
                    bioVol = harvL + lostL,
                    rank = isLossEnabled and (mTrip.efficiencyRank or "A") or "A",
                }
                if isStraw then
                    accumulateStrawBucket(strawBuckets, mId, {
                        isActive = false,
                        opEntry = opEntry,
                    })
                else
                    addEmptyBucketOp(opsByFieldCrop, mId, cName, opEntry)
                end
            end
        end
    end

    local fieldItems = {}
    for _, f in ipairs(fieldList) do
        local cName = f.lastCrop or "--"
        local isOwned, isContract, isActiveContract = resolveFieldOwnership(f.fieldId, farmId, f.isContract == true)
        local isStraw = isStrawRecordCrop(cName)
        local hArea = f.harvestedAreaHa or 0
        local harvL = f.harvestedLiters or 0
        local lostL = isLossEnabled and (f.lostLiters or 0) or 0
        local money = isLossEnabled and (f.lossMoney or 0) or 0
        local cDen = resolveCropDensity(cName, isStraw)
        local harvMassKg = resolveSafeMassKg(harvL, f.harvestedMassKg, cDen, isStraw)
        local harvT = harvMassKg * 0.001
        local price = resolveCropPricePerLiter(cName, isStraw)
        local grossRev = (f.grossRevenue and f.grossRevenue > 0) and f.grossRevenue or (harvL * price)
        local fuelUsed = f.fuelUsedL or (hArea * 18.0)
        local fuelExp = (f.fuelExpense and f.fuelExpense > 0) and f.fuelExpense or ((fuelUsed > 0 and fuelUsed or (hArea * 18.0)) * 1.45)

        if isStraw then
            accumulateStrawBucket(strawBuckets, f.fieldId, {
                clusterMembers = f.clusterMembers,
                isCustom = f.isCustom == true,
                customIndex = f.customIndex or 0,
                isContract = isContract,
                isOwned = isOwned,
                liters = harvL,
                massKg = harvMassKg,
                tons = harvT,
                areaHa = hArea,
                lostL = lostL,
                lossMoney = money,
                grossRev = grossRev,
                fuelExp = fuelExp,
                fuelUsedL = fuelUsed,
                duration = f.sessionDuration or 0,
                opsCount = math.max(1, f.operationsCount or 1),
                replaceTotals = true,
            })
        else
            local bioVol = harvL + lostL
            local lossPct = (bioVol > 0) and ((lostL / bioVol) * 100.0) or 0
            local rank = isLossEnabled and RHM_HarvestTracker.calculateEfficiencyRank(lossPct) or "A"
            local yieldTha = (hArea > 0.001) and (harvT / hArea) or 0

            local cov, cropAreaHa, remHa, realFieldAreaHa, isScanned = tracker:getFieldHarvestProgress(farmId, f.fieldId, cName, hArea)
            if (not cropAreaHa or cropAreaHa <= 0.001) and f.nominalAreaHa and f.nominalAreaHa > 0.001 then
                cropAreaHa = f.nominalAreaHa
            end
            if not realFieldAreaHa or realFieldAreaHa <= 0.001 then
                realFieldAreaHa = f.nominalAreaHa or cropAreaHa or 0
            end
            local hasNominal = (cropAreaHa and cropAreaHa > 0.001)
            local displayCov = math.min(100.0, cov or 0)
            local isSigHarv = (hArea >= 0.04) or (harvL >= 250)
            local comp = f.scannedComp or (scanner and scanner.getClientComponentByFieldId and scanner:getClientComponentByFieldId(farmId, f.fieldId))
            local liveState = resolveCropLiveState(comp, cName)
            local statusStr, statusCode
            displayCov, statusStr, statusCode = classifyFieldRowStatus(
                hasNominal, displayCov, isScanned == true, remHa, isSigHarv, hArea, isContract, isActiveContract, liveState, true)

            local cropDisplay = formatCropDisplayName(cName)
            local cropMargin = grossRev - fuelExp - money
            local dom = RHM_HarvestTracker.getDominantLossFactor(f.reasons)
            local rKey = "rhm_cause_" .. tostring(dom or "speed")
            local rSum = (f.reasons and ((f.reasons.speed or 0) + (f.reasons.settings or 0) + (f.reasons.moisture or 0) + (f.reasons.wear or 0) + (f.reasons.slope or 0))) or 0
            if (not isLossEnabled) or (lostL <= 0.001 and rSum <= 0.001) then
                rKey = "rhm_cause_none"
            end
            local typeLbl, typeCol = buildTypeBadge(isContract, isActiveContract)
            local opKey = string.format("%d_%s", f.fieldId or 0, string.upper(tostring(cName)))

            table.insert(fieldItems, {
                isOverview = false,
                fieldId = f.fieldId,
                isCustom = f.isCustom == true,
                customIndex = f.customIndex or 0,
                clusterMembers = f.clusterMembers,
                field = buildFieldBaseLabel(f.fieldId, f.isCustom == true, f.customIndex, f.clusterMembers),
                typeLabel = typeLbl,
                typeColor = typeCol,
                status = statusStr,
                statusCode = statusCode,
                statusFilterKey = mapStatusToFilterKey(statusCode),
                isOwned = isOwned,
                isContract = isContract,
                isActiveContract = isActiveContract,
                liveState = liveState,
                nominalAreaHa = cropAreaHa or f.nominalAreaHa or 0,
                realFieldAreaHa = realFieldAreaHa or f.nominalAreaHa or 0,
                progressPct = displayCov,
                harvestedAreaHa = hArea,
                area = RHM_UnitConverter.formatArea((cropAreaHa and cropAreaHa > 0 and cropAreaHa) or (f.nominalAreaHa and f.nominalAreaHa > 0 and f.nominalAreaHa) or hArea, sys),
                crop = cropDisplay,
                cropCellText = cropDisplay,
                rawCrop = cName,
                harvestedLiters = harvL,
                harvestedTons = harvT,
                harvested = (harvL > 0) and RHM_UnitConverter.formatMass(harvT, sys) or "--",
                yieldTha = yieldTha,
                yield = (yieldTha > 0) and RHM_UnitConverter.formatYield(yieldTha, sys) or "--",
                lostLiters = isLossEnabled and lostL or 0,
                lostTons = (isLossEnabled and lostL > 0) and (lostL * cDen) or 0,
                lossPct = isLossEnabled and lossPct or 0,
                loss = isLossEnabled and ((bioVol > 0) and string.format("%.2f%%", lossPct) or "--") or "OFF",
                cropNetMargin = cropMargin,
                rawMoney = cropMargin,
                money = formatMoneySigned(cropMargin),
                lossMoney = money,
                grossRevenue = grossRev,
                fuelExpense = fuelExp,
                fuelUsedL = fuelUsed,
                qualityImpSum = f.qualityImpSum or 0,
                qualityCrkSum = f.qualityCrkSum or 0,
                qualityVolL = f.qualityVolL or 0,
                qualityWetExSum = f.qualityWetExSum or 0,
                rank = rank,
                rankDisplay = ((bioVol > 0) or (not isLossEnabled)) and string.format("[%s]", rank) or "--",
                operationsCount = f.operationsCount or 1,
                sessionDuration = f.sessionDuration or 0,
                dominantCauseText = safeL10n(rKey, dom or "Speed"),
                reasons = f.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                opsLog = opsByFieldCrop[opKey] or {},
            })
        end

        local fStat = farm and farm.fieldStats and farm.fieldStats[f.fieldId]
        local ss = fStat and fStat.strawStats
        if ss and ((ss.harvestedLiters or 0) >= 250 or (ss.harvestedAreaHa or 0) >= 0.04) then
            local sL = ss.harvestedLiters or 0
            local sDen = resolveCropDensity("STRAW", true)
            local sMassKg = resolveSafeMassKg(sL, ss.harvestedMassKg, sDen, true)
            local sT = sMassKg * 0.001
            local sFuel = ss.fuelUsedL or ((ss.harvestedAreaHa or 0) * 18.0)
            local sPrice = resolveCropPricePerLiter("STRAW", true)
            accumulateStrawBucket(strawBuckets, f.fieldId, {
                clusterMembers = f.clusterMembers,
                isCustom = f.isCustom == true,
                customIndex = f.customIndex or 0,
                isContract = isContract,
                isOwned = isOwned,
                liters = sL,
                massKg = sMassKg,
                tons = sT,
                areaHa = ss.harvestedAreaHa or 0,
                lostL = isLossEnabled and (ss.lostLiters or 0) or 0,
                lossMoney = isLossEnabled and (ss.lossMoney or 0) or 0,
                grossRev = sL * sPrice,
                fuelExp = (sFuel > 0 and sFuel or ((ss.harvestedAreaHa or 0) * 18.0)) * 1.45,
                fuelUsedL = sFuel,
                duration = ss.sessionDuration or 0,
                opsCount = math.max(1, ss.operationsCount or 1),
                isActive = false,
                replaceTotals = true,
            })
        end
    end

    return fieldItems, strawBuckets
end

function RHM_HarvestHistoryFields:buildSeasonItems(tracker, farmId, numYear, currentYear, sys, isLossEnabled)
    local farm = tracker:getFarmData(farmId)
    local rawHistory = (farm and farm.seasonHistory) or {}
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

    local aggregatedMap = {}
    local groupOrder = {}
    local strawBuckets = {}
    local opsByGroup = {}

    -- 1. Aggregate archived trips from seasonHistory for this season,
    --    keeping named combine records and legacy unnamed fieldStats rollups strictly separate
    --    so they are never double-counted together on multi-crop merged fields.
    local namedAggMap = {}
    local unnamedAggMap = {}
    local namedOpsByGroup = {}
    local unnamedOpsByGroup = {}
    local histGroupOrder = {}
    local histGroupSeen = {}

    for _, rec in ipairs(rawHistory) do
        if rec.year == numYear and rec.fieldId and rec.fieldId ~= 0 then
            local fId = rec.fieldId
            local masterFid, liveMems = resolveLiveMasterAndMembers(fId)
            local cName = rec.cropName or "--"
            local isStraw = isStrawRecordCrop(cName)
            local isOwned, isContract = resolveFieldOwnership(masterFid, farmId, rec.isContract == true)
            local isGhost = (not isContract) and RHM_HarvestTracker and RHM_HarvestTracker.isGhostNonFieldId and RHM_HarvestTracker.isGhostNonFieldId(masterFid, farmId)
            if not isGhost then
                local area = rec.areaHa or 0
                local harvL = rec.harvested or 0
                local lostL = isLossEnabled and (rec.lost or 0) or 0
                local money = isLossEnabled and (rec.lossMoney or 0) or 0
                local cDen = resolveCropDensity(cName, isStraw)
                local harvMassKg = resolveSafeMassKg(harvL, rec.harvestedMassKg, cDen, isStraw)
                local harvT = harvMassKg * 0.001
                local fuelUsed = rec.fuelUsed or rec.fuelUsedL or 0
                local price = resolveCropPricePerLiter(cName, isStraw)
                local fieldGross = harvL * price
                local fieldFuel = (fuelUsed > 0 and fuelUsed or (area * 18.0)) * 1.45

                local rawRecName = (rec.machineName and rec.machineName ~= "") and rec.machineName or nil
                local cleanRecName = rawRecName and ((RHM_HarvestTracker and RHM_HarvestTracker.stripHelperSuffix) and RHM_HarvestTracker.stripHelperSuffix(rawRecName) or rawRecName) or nil
                local hasNamed = (cleanRecName ~= nil and cleanRecName ~= "")
                local mLbl = cleanRecName
                    or string.format("%s (%s)", formatCropDisplayName(cName), safeL10n("rhm_fields_op_archived", "Archived"))
                local opEntry = {
                    isStraw = isStraw,
                    isLive = false,
                    hasMachineName = hasNamed,
                    machineKey = rec.machineKey or "",
                    cropName = cName,
                    cropDisplay = formatCropDisplayName(cName),
                    typeLabel = isStraw and safeL10n("rhm_fields_op_straw", "Straw") or safeL10n("rhm_fields_op_harvest", "Harvest"),
                    machine = mLbl,
                    areaHa = area,
                    harvL = harvL,
                    harvT = harvT,
                    lostL = lostL,
                    bioVol = harvL + lostL,
                    rank = isLossEnabled and (rec.efficiencyRank or "A") or "A",
                }

                if isStraw then
                    accumulateStrawBucket(strawBuckets, masterFid, {
                        clusterMembers = liveMems,
                        isContract = isContract,
                        isOwned = isOwned,
                        liters = harvL,
                        massKg = harvMassKg,
                        tons = harvT,
                        areaHa = area,
                        lostL = lostL,
                        lossMoney = money,
                        grossRev = fieldGross,
                        fuelExp = fieldFuel,
                        fuelUsedL = fuelUsed,
                        duration = rec.sessionDuration or 0,
                        opsCount = 1,
                        opEntry = opEntry,
                    })
                else
                    local groupKey = string.format("%d_%s_%s", masterFid, string.upper(tostring(cName)), isContract and "1" or "0")
                    if not histGroupSeen[groupKey] then
                        histGroupSeen[groupKey] = true
                        table.insert(histGroupOrder, groupKey)
                    end
                    local targetMap = hasNamed and namedAggMap or unnamedAggMap
                    local targetOps = hasNamed and namedOpsByGroup or unnamedOpsByGroup
                    if not targetMap[groupKey] then
                        targetMap[groupKey] = {
                            fieldId = masterFid,
                            clusterMembers = liveMems,
                            cropName = cName,
                            isOwned = isOwned,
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
                            qualityImpSum = 0,
                            qualityCrkSum = 0,
                            qualityVolL = 0,
                            qualityWetExSum = 0,
                            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                        }
                    elseif liveMems and #liveMems > 1 then
                        targetMap[groupKey].clusterMembers = liveMems
                    end

                    local agg = targetMap[groupKey]
                    agg.harvestedLiters = agg.harvestedLiters + harvL
                    agg.harvestedMassKg = agg.harvestedMassKg + harvMassKg
                    agg.harvestedTons = agg.harvestedTons + harvT
                    agg.harvestedAreaHa = agg.harvestedAreaHa + area
                    agg.lostLiters = agg.lostLiters + lostL
                    agg.lossMoney = agg.lossMoney + money
                    agg.fuelUsedL = agg.fuelUsedL + fuelUsed
                    agg.grossRevenue = agg.grossRevenue + fieldGross
                    agg.fuelExpense = agg.fuelExpense + fieldFuel
                    agg.sessionDuration = agg.sessionDuration + (rec.sessionDuration or 0)
                    agg.operationsCount = agg.operationsCount + 1
                    agg.qualityImpSum = (agg.qualityImpSum or 0) + (rec.qualityImpSum or 0)
                    agg.qualityCrkSum = (agg.qualityCrkSum or 0) + (rec.qualityCrkSum or 0)
                    agg.qualityVolL = (agg.qualityVolL or 0) + (rec.qualityVolL or 0)
                    agg.qualityWetExSum = (agg.qualityWetExSum or 0) + (rec.qualityWetExSum or 0)

                    if rec.dominantReason then
                        local rk = tostring(rec.dominantReason)
                        if agg.reasons[rk] ~= nil then
                            agg.reasons[rk] = agg.reasons[rk] + lostL
                        else
                            agg.reasons.speed = agg.reasons.speed + lostL
                        end
                    end

                    targetOps[groupKey] = targetOps[groupKey] or {}
                    table.insert(targetOps[groupKey], opEntry)
                end
            end
        end
    end

    for _, groupKey in ipairs(histGroupOrder) do
        local nAgg = namedAggMap[groupKey]
        local uAgg = unnamedAggMap[groupKey]
        local chosen = nil
        if nAgg and uAgg then
            -- Never sum named combine archives with unnamed fieldStats rollups for the same field+crop.
            -- Prefer named records unless legacy unnamed data holds a strictly larger volume.
            if (uAgg.harvestedLiters or 0) > (nAgg.harvestedLiters or 0) then
                chosen = uAgg
            else
                chosen = nAgg
                chosen._fromNamedHistory = true
            end
        else
            chosen = nAgg or uAgg
            if chosen == nAgg and chosen ~= nil then
                chosen._fromNamedHistory = true
            end
        end
        if chosen then
            aggregatedMap[groupKey] = chosen
            table.insert(groupOrder, groupKey)
        end
        if namedOpsByGroup[groupKey] and #namedOpsByGroup[groupKey] > 0 then
            opsByGroup[groupKey] = namedOpsByGroup[groupKey]
        elseif unnamedOpsByGroup[groupKey] then
            opsByGroup[groupKey] = unnamedOpsByGroup[groupKey]
        end
    end

    -- 2. Merge active in-progress & cumulative stats from farm.fieldStats
    local function sumReasonValues(rTbl)
        if not rTbl then return 0 end
        return (rTbl.speed or 0) + (rTbl.settings or 0) + (rTbl.moisture or 0) + (rTbl.wear or 0) + (rTbl.slope or 0)
    end

    if numYear == currentYear and farm and farm.fieldStats then
        local fsGrouped = {}
        local fsOrder = {}
        local fsStrawGrouped = {}
        for fId, fStat in pairs(farm.fieldStats) do
            local statYear = fStat.lastYear or currentYear
            if statYear == numYear then
                local area = fStat.harvestedAreaHa or 0
                local harvL = fStat.harvestedLiters or 0
                local ss = fStat.strawStats
                local hasStrawSub = (ss ~= nil) and ((ss.harvestedAreaHa or 0) >= 0.04 or (ss.harvestedLiters or 0) >= 250)
                if area >= 0.04 or harvL >= 250 or hasStrawSub then
                    local masterFid, liveMems = resolveLiveMasterAndMembers(fId)
                    local isOwned, isContract = resolveFieldOwnership(masterFid, farmId, fStat.isContract == true)
                    local isGhost = (not isContract) and RHM_HarvestTracker and RHM_HarvestTracker.isGhostNonFieldId and RHM_HarvestTracker.isGhostNonFieldId(masterFid, farmId)
                    if not isGhost then
                        if hasStrawSub then
                            local sL = ss.harvestedLiters or 0
                            local sArea = ss.harvestedAreaHa or 0
                            local sLost = isLossEnabled and (ss.lostLiters or 0) or 0
                            local sMoney = isLossEnabled and (ss.lossMoney or 0) or 0
                            local sDen = resolveCropDensity("STRAW", true)
                            local sMassKg = resolveSafeMassKg(sL, ss.harvestedMassKg, sDen, true)
                            local sT = sMassKg * 0.001
                            local sFuel = ss.fuelUsedL or (sArea * 18.0)
                            local sPrice = resolveCropPricePerLiter("STRAW", true)
                            accumulateStrawBucket(fsStrawGrouped, masterFid, {
                                clusterMembers = liveMems,
                                isContract = isContract,
                                isOwned = isOwned,
                                liters = sL,
                                massKg = sMassKg,
                                tons = sT,
                                areaHa = sArea,
                                lostL = sLost,
                                lossMoney = sMoney,
                                grossRev = sL * sPrice,
                                fuelExp = (sFuel > 0 and sFuel or (sArea * 18.0)) * 1.45,
                                fuelUsedL = sFuel,
                                duration = ss.sessionDuration or 0,
                                opsCount = math.max(1, ss.operationsCount or 1),
                                isActive = false,
                            })
                        end
                        if area >= 0.04 or harvL >= 250 then
                            local cName = fStat.lastCropName or fStat.lastCrop or "--"
                            local isStraw = isStrawRecordCrop(cName)
                            local lostL = isLossEnabled and (fStat.lostLiters or 0) or 0
                            local money = isLossEnabled and (fStat.lossMoney or 0) or 0
                            local cDen = resolveCropDensity(cName, isStraw)
                            local harvMassKg = resolveSafeMassKg(harvL, fStat.harvestedMassKg, cDen, isStraw)
                            local harvT = harvMassKg * 0.001
                            local fuelUsed = fStat.fuelUsedL or (area * 18.0)
                            local price = resolveCropPricePerLiter(cName, isStraw)
                            local fieldGross = harvL * price
                            local fieldFuel = (fuelUsed > 0 and fuelUsed or (area * 18.0)) * 1.45

                            if isStraw then
                                accumulateStrawBucket(fsStrawGrouped, masterFid, {
                                    clusterMembers = liveMems,
                                    isContract = isContract,
                                    isOwned = isOwned,
                                    liters = harvL,
                                    massKg = harvMassKg,
                                    tons = harvT,
                                    areaHa = area,
                                    lostL = lostL,
                                    lossMoney = money,
                                    grossRev = fieldGross,
                                    fuelExp = fieldFuel,
                                    fuelUsedL = fuelUsed,
                                    duration = fStat.sessionDuration or 0,
                                    opsCount = math.max(1, fStat.operationsCount or 1),
                                    isActive = false,
                                    reasons = fStat.reasons,
                                })
                            else
                                local groupKey = string.format("%d_%s_%s", masterFid, string.upper(tostring(cName)), isContract and "1" or "0")
                                local isWorking = (farm.currentTrip and farm.currentTrip.fieldId == fId and farm.currentTrip.isActive)
                                local shouldInclude = (isOwned or isContract or isWorking or harvL > 50 or area > 0.05) and (harvL > 0 or area > 0 or isWorking)
                                local fsAgg = fsGrouped[groupKey]
                                if not fsAgg then
                                    fsAgg = {
                                        _fromFieldStats = true,
                                        _shouldInclude = shouldInclude,
                                        fieldId = masterFid,
                                        clusterMembers = liveMems,
                                        cropName = cName,
                                        isOwned = isOwned,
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
                                        qualityImpSum = 0,
                                        qualityCrkSum = 0,
                                        qualityVolL = 0,
                                        qualityWetExSum = 0,
                                        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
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
                                fsAgg.qualityImpSum = (fsAgg.qualityImpSum or 0) + (fStat.qualityImpSum or 0)
                                fsAgg.qualityCrkSum = (fsAgg.qualityCrkSum or 0) + (fStat.qualityCrkSum or 0)
                                fsAgg.qualityVolL = (fsAgg.qualityVolL or 0) + (fStat.qualityVolL or 0)
                                fsAgg.qualityWetExSum = (fsAgg.qualityWetExSum or 0) + (fStat.qualityWetExSum or 0)
                                if fStat.reasons then
                                    for rK, rV in pairs(fStat.reasons) do
                                        fsAgg.reasons[rK] = (fsAgg.reasons[rK] or 0) + (rV or 0)
                                    end
                                end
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
                agg.clusterMembers = fsAgg.clusterMembers or agg.clusterMembers
                if fsAgg.harvestedLiters > agg.harvestedLiters or fsAgg.harvestedAreaHa > agg.harvestedAreaHa then
                    agg._fromFieldStats = true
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
                    agg.qualityImpSum = fsAgg.qualityImpSum or agg.qualityImpSum or 0
                    agg.qualityCrkSum = fsAgg.qualityCrkSum or agg.qualityCrkSum or 0
                    agg.qualityVolL = fsAgg.qualityVolL or agg.qualityVolL or 0
                    agg.qualityWetExSum = fsAgg.qualityWetExSum or agg.qualityWetExSum or 0
                    agg.reasons = fsAgg.reasons
                else
                    agg.operationsCount = math.max(agg.operationsCount, fsAgg.operationsCount)
                    if (fsAgg.qualityVolL or 0) > (agg.qualityVolL or 0) then
                        agg.qualityImpSum = fsAgg.qualityImpSum or 0
                        agg.qualityCrkSum = fsAgg.qualityCrkSum or 0
                        agg.qualityVolL = fsAgg.qualityVolL or 0
                        agg.qualityWetExSum = fsAgg.qualityWetExSum or 0
                    end
                    if sumReasonValues(fsAgg.reasons) > 0 and fsAgg.harvestedLiters >= agg.harvestedLiters * 0.85 then
                        agg.reasons = fsAgg.reasons
                    end
                end
            elseif fsAgg._shouldInclude then
                aggregatedMap[groupKey] = fsAgg
                table.insert(groupOrder, groupKey)
            end
        end

        for mFid, sb in pairs(fsStrawGrouped) do
            accumulateStrawBucket(strawBuckets, mFid, {
                clusterMembers = sb.clusterMembers,
                isContract = sb.isContract,
                isOwned = sb.isOwned,
                liters = sb.strawLiters,
                massKg = sb.strawMassKg,
                tons = sb.strawMassT,
                areaHa = sb.strawAreaHa,
                lostL = sb.strawLostL,
                lossMoney = sb.strawLossMoney,
                grossRev = sb.strawGrossRev,
                fuelExp = sb.strawFuelExp,
                fuelUsedL = sb.strawFuelUsedL,
                duration = sb.strawDuration,
                opsCount = sb.strawOpsCount,
                isActive = sb.strawIsActive,
                reasons = sb.reasons,
                replaceTotals = true,
            })
        end
    end

    -- 2a. Attach machine trips for harvesting / straw pickup
    if numYear == currentYear and farm and farm.combineTrips then
        local combineDisplayNames = buildCombineDisplayNames(farm)
        local liveByGroup = {}
        local liveOrder = {}
        for machineKey, mTrip in pairs(farm.combineTrips) do
            if mTrip.fieldId and mTrip.fieldId ~= 0 and ((mTrip.harvestedLiters or 0) > 10 or (mTrip.harvestedAreaHa or 0) > 0.005) then
                local masterFid, liveMems = resolveLiveMasterAndMembers(mTrip.fieldId)
                local cName = mTrip.cropName or "--"
                local isStraw = isStrawRecordCrop(cName)
                local fInfo = farm.fleetStats and farm.fleetStats[machineKey]
                local mName = combineDisplayNames[machineKey] or (fInfo and fInfo.name) or machineKey
                local harvL = mTrip.harvestedLiters or 0
                local areaHa = mTrip.harvestedAreaHa or 0
                local lostL = isLossEnabled and (mTrip.lostLiters or 0) or 0
                local lossM = isLossEnabled and (mTrip.lossMoney or 0) or 0
                local cDen = resolveCropDensity(cName, isStraw)
                local harvMassKg = resolveSafeMassKg(harvL, mTrip.harvestedMassKg, cDen, isStraw)
                local harvT = harvMassKg * 0.001
                local fuelUsed = mTrip.fuelUsedL or (areaHa * 18.0)
                local price = resolveCropPricePerLiter(cName, isStraw)
                local opEntry = {
                    isStraw = isStraw,
                    isLive = false,
                    hasMachineName = true,
                    machineKey = machineKey or "",
                    cropName = cName,
                    cropDisplay = formatCropDisplayName(cName),
                    typeLabel = isStraw and safeL10n("rhm_fields_op_straw", "Straw") or safeL10n("rhm_fields_op_harvest", "Harvest"),
                    machine = mName,
                    areaHa = areaHa,
                    harvL = harvL,
                    harvT = harvT,
                    lostL = lostL,
                    bioVol = harvL + lostL,
                    rank = isLossEnabled and (mTrip.efficiencyRank or "A") or "A",
                }
                if isStraw then
                    accumulateStrawBucket(strawBuckets, masterFid, { isActive = false, opEntry = opEntry })
                else
                    local isOwned, isContract = resolveFieldOwnership(masterFid, farmId, mTrip.isContract == true)
                    local gk = string.format("%d_%s_%s", masterFid, string.upper(tostring(cName)), isContract and "1" or "0")
                    opsByGroup[gk] = opsByGroup[gk] or {}
                    table.insert(opsByGroup[gk], opEntry)

                    local liveAgg = liveByGroup[gk]
                    if not liveAgg then
                        liveAgg = {
                            _fromFieldStats = true,
                            fieldId = masterFid,
                            clusterMembers = liveMems,
                            cropName = cName,
                            isOwned = isOwned,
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
                            qualityImpSum = 0,
                            qualityCrkSum = 0,
                            qualityVolL = 0,
                            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                        }
                        liveByGroup[gk] = liveAgg
                        table.insert(liveOrder, gk)
                    end
                    liveAgg.harvestedLiters = liveAgg.harvestedLiters + harvL
                    liveAgg.harvestedMassKg = liveAgg.harvestedMassKg + harvMassKg
                    liveAgg.harvestedTons = liveAgg.harvestedTons + harvT
                    liveAgg.harvestedAreaHa = liveAgg.harvestedAreaHa + areaHa
                    liveAgg.lostLiters = liveAgg.lostLiters + lostL
                    liveAgg.lossMoney = liveAgg.lossMoney + lossM
                    liveAgg.fuelUsedL = liveAgg.fuelUsedL + fuelUsed
                    liveAgg.grossRevenue = liveAgg.grossRevenue + (harvL * price)
                    liveAgg.fuelExpense = liveAgg.fuelExpense + ((fuelUsed > 0 and fuelUsed or (areaHa * 18.0)) * 1.45)
                    liveAgg.sessionDuration = liveAgg.sessionDuration + (mTrip.sessionDuration or 0)
                    liveAgg.operationsCount = liveAgg.operationsCount + 1
                    liveAgg.qualityImpSum = (liveAgg.qualityImpSum or 0) + (mTrip.qualityImpSum or 0)
                    liveAgg.qualityCrkSum = (liveAgg.qualityCrkSum or 0) + (mTrip.qualityCrkSum or 0)
                    liveAgg.qualityVolL = (liveAgg.qualityVolL or 0) + (mTrip.qualityVolL or 0)
                    liveAgg.qualityWetExSum = (liveAgg.qualityWetExSum or 0) + (mTrip.qualityWetExSum or 0)
                    if mTrip.reasons then
                        for rK, rV in pairs(mTrip.reasons) do
                            liveAgg.reasons[rK] = (liveAgg.reasons[rK] or 0) + (rV or 0)
                        end
                    end
                end
            end
        end

        for _, gk in ipairs(liveOrder) do
            local live = liveByGroup[gk]
            local agg = aggregatedMap[gk]
            local nArch = namedAggMap[gk]
            -- Archived named seasonHistory records and active unarchived combineTrips are strictly disjoint
            -- (combineTrips is zeroed when archived into seasonHistory), so sum them before comparing against agg.
            local candidate = live
            if nArch ~= nil then
                local mergedReasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                for rK, rV in pairs(nArch.reasons or {}) do
                    mergedReasons[rK] = (mergedReasons[rK] or 0) + (rV or 0)
                end
                for rK, rV in pairs(live.reasons or {}) do
                    mergedReasons[rK] = (mergedReasons[rK] or 0) + (rV or 0)
                end
                candidate = {
                    fieldId = nArch.fieldId or live.fieldId,
                    clusterMembers = live.clusterMembers or nArch.clusterMembers,
                    cropName = nArch.cropName or live.cropName,
                    isOwned = live.isOwned,
                    isContract = live.isContract,
                    harvestedLiters = (nArch.harvestedLiters or 0) + (live.harvestedLiters or 0),
                    harvestedMassKg = (nArch.harvestedMassKg or 0) + (live.harvestedMassKg or 0),
                    harvestedTons = (nArch.harvestedTons or 0) + (live.harvestedTons or 0),
                    harvestedAreaHa = (nArch.harvestedAreaHa or 0) + (live.harvestedAreaHa or 0),
                    lostLiters = (nArch.lostLiters or 0) + (live.lostLiters or 0),
                    lossMoney = (nArch.lossMoney or 0) + (live.lossMoney or 0),
                    fuelUsedL = (nArch.fuelUsedL or 0) + (live.fuelUsedL or 0),
                    grossRevenue = (nArch.grossRevenue or 0) + (live.grossRevenue or 0),
                    fuelExpense = (nArch.fuelExpense or 0) + (live.fuelExpense or 0),
                    sessionDuration = (nArch.sessionDuration or 0) + (live.sessionDuration or 0),
                    operationsCount = (nArch.operationsCount or 0) + (live.operationsCount or 0),
                    qualityImpSum = (nArch.qualityImpSum or 0) + (live.qualityImpSum or 0),
                    qualityCrkSum = (nArch.qualityCrkSum or 0) + (live.qualityCrkSum or 0),
                    qualityVolL = (nArch.qualityVolL or 0) + (live.qualityVolL or 0),
                    qualityWetExSum = (nArch.qualityWetExSum or 0) + (live.qualityWetExSum or 0),
                    reasons = mergedReasons,
                }
            end
            if agg then
                if candidate.harvestedLiters > (agg.harvestedLiters or 0) or candidate.harvestedAreaHa > (agg.harvestedAreaHa or 0) then
                    agg._fromFieldStats = true
                    agg.clusterMembers = candidate.clusterMembers or agg.clusterMembers
                    agg.harvestedLiters = candidate.harvestedLiters
                    agg.harvestedMassKg = candidate.harvestedMassKg
                    agg.harvestedTons = candidate.harvestedTons
                    agg.harvestedAreaHa = candidate.harvestedAreaHa
                    agg.lostLiters = candidate.lostLiters
                    agg.lossMoney = candidate.lossMoney
                    agg.fuelUsedL = candidate.fuelUsedL
                    agg.grossRevenue = candidate.grossRevenue
                    agg.fuelExpense = candidate.fuelExpense
                    agg.sessionDuration = math.max(agg.sessionDuration or 0, candidate.sessionDuration)
                    agg.operationsCount = math.max(agg.operationsCount or 0, candidate.operationsCount)
                    if (candidate.qualityVolL or 0) > (agg.qualityVolL or 0) then
                        agg.qualityImpSum = candidate.qualityImpSum or 0
                        agg.qualityCrkSum = candidate.qualityCrkSum or 0
                        agg.qualityVolL = candidate.qualityVolL or 0
                        agg.qualityWetExSum = candidate.qualityWetExSum or 0
                    end
                    if sumReasonValues(candidate.reasons) > sumReasonValues(agg.reasons) then
                        agg.reasons = candidate.reasons
                    end
                else
                    agg.operationsCount = math.max(agg.operationsCount or 0, candidate.operationsCount)
                    if (candidate.qualityVolL or 0) > (agg.qualityVolL or 0) then
                        agg.qualityImpSum = candidate.qualityImpSum or 0
                        agg.qualityCrkSum = candidate.qualityCrkSum or 0
                        agg.qualityVolL = candidate.qualityVolL or 0
                        agg.qualityWetExSum = candidate.qualityWetExSum or 0
                    end
                end
            elseif candidate.harvestedLiters >= 250 or candidate.harvestedAreaHa >= 0.04 then
                aggregatedMap[gk] = candidate
                table.insert(groupOrder, gk)
            end
        end
    end

    -- 2b. Merge owned & active fields from getFarmFields for current season
    if numYear == currentYear and tracker and tracker.getFarmFields then
        local currentFarmFields = tracker:getFarmFields(farmId)
        local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
        if currentFarmFields then
            for _, f in ipairs(currentFarmFields) do
                local masterFid, liveMems, liveComp = resolveLiveMasterAndMembers(f.fieldId)
                local isOwned, isContract = resolveFieldOwnership(masterFid, farmId, f.isContract == true)
                local comp = f.scannedComp or liveComp or (scanner and scanner.getClientComponentByFieldId and scanner:getClientComponentByFieldId(farmId, masterFid))
                local addedCropRows = 0

                if comp and comp.crops and (isOwned or isContract) then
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
                                aggregatedMap[gk].isOwned = isOwned
                                aggregatedMap[gk].isContract = isContract
                            else
                                aggregatedMap[gk] = {
                                    _fromFieldStats = true,
                                    fieldId = masterFid,
                                    clusterMembers = liveMems or f.clusterMembers,
                                    isCustom = f.isCustom == true,
                                    customIndex = f.customIndex or (comp.customIndex or 0),
                                    cropName = cName,
                                    isOwned = isOwned,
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
                                    reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                                }
                                table.insert(groupOrder, gk)
                            end
                            addedCropRows = addedCropRows + 1
                        end
                    end
                end

                local cName = f.lastCrop or "--"
                local isStraw = isStrawRecordCrop(cName)
                local groupKey = string.format("%d_%s_%s", masterFid, string.upper(tostring(cName)), isContract and "1" or "0")

                if addedCropRows == 0 and (not isStraw) and not aggregatedMap[groupKey] then
                    local anyGroupMatch = false
                    for _, existing in pairs(aggregatedMap) do
                        if existing.fieldId == masterFid then
                            anyGroupMatch = true
                            break
                        end
                    end
                    if not anyGroupMatch and (isOwned or isContract) then
                        local area = f.harvestedAreaHa or 0
                        local harvL = f.harvestedLiters or 0
                        local lostL = isLossEnabled and (f.lostLiters or 0) or 0
                        local money = isLossEnabled and (f.lossMoney or 0) or 0
                        local cDen = resolveCropDensity(cName, false)
                        local harvMassKg = resolveSafeMassKg(harvL, f.harvestedMassKg, cDen, false)
                        local harvT = harvMassKg * 0.001
                        local fuelUsed = f.fuelUsedL or (area * 18.0)
                        local price = resolveCropPricePerLiter(cName, false)
                        aggregatedMap[groupKey] = {
                            _fromFieldStats = true,
                            fieldId = masterFid,
                            clusterMembers = liveMems or f.clusterMembers,
                            isCustom = f.isCustom == true,
                            customIndex = f.customIndex or 0,
                            cropName = cName,
                            isOwned = isOwned,
                            isContract = isContract,
                            harvestedLiters = harvL,
                            harvestedMassKg = harvMassKg,
                            qualityImpSum = f.qualityImpSum or 0,
                            qualityCrkSum = f.qualityCrkSum or 0,
                            qualityVolL = f.qualityVolL or 0,
                            qualityWetExSum = f.qualityWetExSum or 0,
                            harvestedTons = harvT,
                            harvestedAreaHa = area,
                            nominalAreaHa = f.nominalAreaHa or 0,
                            realFieldAreaHa = f.realFieldAreaHa or f.nominalAreaHa or 0,
                            lostLiters = lostL,
                            lossMoney = money,
                            fuelUsedL = fuelUsed,
                            grossRevenue = harvL * price,
                            fuelExpense = (fuelUsed > 0 and fuelUsed or (area * 18.0)) * 1.45,
                            sessionDuration = f.sessionDuration or 0,
                            operationsCount = (harvL > 0 or area > 0) and 1 or 0,
                            reasons = f.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                        }
                        table.insert(groupOrder, groupKey)
                    end
                end
            end
        end
    end

    -- 3. Construct formatted list items for each aggregated field & crop
    local sFieldItems = {}
    local sScanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    for _, groupKey in ipairs(groupOrder) do
        local agg = aggregatedMap[groupKey]
        if agg then
            local fId = agg.fieldId
            local cName = agg.cropName or "--"
            local isOwned, isContract, isActContract = resolveFieldOwnership(fId, farmId, agg.isContract == true)
            local area = agg.harvestedAreaHa
            local harvL = agg.harvestedLiters
            local lostL = agg.lostLiters
            local money = agg.lossMoney
            local harvT = agg.harvestedTons
            local yieldTha = (area > 0.001) and (harvT / area) or 0
            local bioVol = harvL + lostL
            local lossPct = (bioVol > 0) and ((lostL / bioVol) * 100.0) or 0
            local rk = isLossEnabled and RHM_HarvestTracker.calculateEfficiencyRank(lossPct) or "A"

            local masterId, members = resolveLiveMasterAndMembers(fId)
            if (not members or #members <= 1) and agg.clusterMembers and #agg.clusterMembers > 1 then
                members = agg.clusterMembers
            end
            local isCustom = (agg.isCustom == true) or (masterId < 0)
            local cov, nominalArea, remHa, realFieldAreaHa, isScanned = 0, (agg.nominalAreaHa or 0), nil, (agg.realFieldAreaHa or 0), false
            if tracker and tracker.getFieldHarvestProgress then
                cov, nominalArea, remHa, realFieldAreaHa, isScanned = tracker:getFieldHarvestProgress(farmId, masterId, cName, area)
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
            local isSigHarv = (area >= 0.04) or (harvL >= 250)
            local liveState = agg.liveState
            if liveState == nil and numYear == currentYear and sScanner and sScanner.getClientComponentByFieldId then
                liveState = resolveCropLiveState(sScanner:getClientComponentByFieldId(farmId, masterId), cName)
            end
            local statusStr, statusCode
            displayCov, statusStr, statusCode = classifyFieldRowStatus(
                hasNominal, displayCov, isScanned == true, remHa, isSigHarv, area, isContract, isActContract, liveState, (numYear == currentYear))

            local cropDisplay = formatCropDisplayName(cName)
            local cropMargin = agg.grossRevenue - agg.fuelExpense - money
            local dom = RHM_HarvestTracker.getDominantLossFactor(agg.reasons)
            local reasonKey = "rhm_cause_" .. tostring(dom or "speed")
            if (not isLossEnabled) or (lostL <= 0.001) then
                reasonKey = "rhm_cause_none"
            end
            local typeLbl, typeCol = buildTypeBadge(isContract, isActContract)

            table.insert(sFieldItems, {
                isOverview = false,
                fieldId = masterId,
                isCustom = isCustom,
                customIndex = agg.customIndex or 0,
                clusterMembers = members,
                field = buildFieldBaseLabel(masterId, isCustom, agg.customIndex, members),
                typeLabel = typeLbl,
                typeColor = typeCol,
                status = statusStr,
                statusCode = statusCode,
                statusFilterKey = mapStatusToFilterKey(statusCode),
                isOwned = isOwned,
                isContract = isContract,
                isActiveContract = isActContract,
                liveState = liveState,
                nominalAreaHa = nominalArea,
                realFieldAreaHa = realFieldAreaHa,
                progressPct = displayCov,
                harvestedAreaHa = area,
                area = RHM_UnitConverter.formatArea((nominalArea > 0 and nominalArea) or area, sys),
                crop = cropDisplay,
                cropCellText = cropDisplay,
                rawCrop = cName,
                harvestedLiters = harvL,
                harvestedTons = harvT,
                harvested = (harvL > 0) and RHM_UnitConverter.formatMass(harvT, sys) or "--",
                yieldTha = yieldTha,
                yield = (yieldTha > 0) and RHM_UnitConverter.formatYield(yieldTha, sys) or "--",
                lostLiters = isLossEnabled and lostL or 0,
                lostTons = (isLossEnabled and lostL > 0) and (lostL * resolveCropDensity(cName, false)) or 0,
                lossPct = isLossEnabled and lossPct or 0,
                loss = isLossEnabled and ((bioVol > 0) and string.format("%.2f%%", lossPct) or "--") or "OFF",
                cropNetMargin = cropMargin,
                rawMoney = cropMargin,
                money = formatMoneySigned(cropMargin),
                lossMoney = money,
                grossRevenue = agg.grossRevenue or 0,
                fuelExpense = agg.fuelExpense or 0,
                fuelUsedL = agg.fuelUsedL or 0,
                rank = rk,
                rankDisplay = ((bioVol > 0) or (not isLossEnabled)) and string.format("[%s]", rk) or "--",
                operationsCount = agg.operationsCount or 1,
                sessionDuration = agg.sessionDuration or 0,
                qualityImpSum = agg.qualityImpSum or 0,
                qualityCrkSum = agg.qualityCrkSum or 0,
                qualityVolL = agg.qualityVolL or 0,
                qualityWetExSum = agg.qualityWetExSum or 0,
                dominantCauseText = safeL10n(reasonKey, dom or "Speed"),
                reasons = agg.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                opsLog = opsByGroup[groupKey] or {},
            })
        end
    end

    return sFieldItems, strawBuckets
end

function RHM_HarvestHistoryFields:attachStrawAndFinalizeItems(items, strawBuckets, sys, isLossEnabled, isCurrentPeriod)
    local byField = {}
    for _, item in ipairs(items) do
        local fid = item.fieldId or 0
        byField[fid] = byField[fid] or {}
        table.insert(byField[fid], item)
    end

    -- Attach each field's straw bucket to its primary straw-producing crop (at most once per field)
    for fid, bucket in pairs(strawBuckets) do
        local group = byField[fid]
        local target = nil
        if group and #group > 0 then
            local bestScore = -1
            for _, candidate in ipairs(group) do
                local score = isStrawProducingCrop(candidate.rawCrop) and 1000000 or 0
                score = score + (candidate.harvestedTons or 0) + (candidate.harvestedAreaHa or 0) * 10
                if score > bestScore then
                    bestScore = score
                    target = candidate
                end
            end
        elseif (bucket.strawLiters or 0) > 50 or (bucket.strawAreaHa or 0) > 0.04 then
            local isContract = bucket.isContract == true
            local isOwned = bucket.isOwned == true and (not isContract)
            local typeLbl, typeCol = buildTypeBadge(isContract, false)
            local statusStr = safeL10n("rhm_status_completed", "Harvested")
            target = {
                isOverview = false,
                fieldId = fid,
                isCustom = bucket.isCustom == true,
                customIndex = bucket.customIndex or 0,
                clusterMembers = bucket.clusterMembers,
                field = buildFieldBaseLabel(fid, bucket.isCustom == true, bucket.customIndex, bucket.clusterMembers),
                typeLabel = typeLbl,
                typeColor = typeCol,
                status = statusStr,
                statusCode = "COMPLETED",
                statusFilterKey = "harvested",
                isOwned = isOwned,
                isContract = isContract,
                isActiveContract = false,
                nominalAreaHa = bucket.strawAreaHa or 0,
                realFieldAreaHa = bucket.strawAreaHa or 0,
                progressPct = 100.0,
                harvestedAreaHa = bucket.strawAreaHa or 0,
                area = RHM_UnitConverter.formatArea(bucket.strawAreaHa or 0, sys),
                crop = safeL10n("rhm_crop_straw_windrow", "Straw Windrow"),
                cropCellText = safeL10n("rhm_crop_straw_windrow", "Straw Windrow"),
                rawCrop = "STRAW",
                harvestedLiters = 0,
                harvestedTons = 0,
                harvested = "--",
                yieldTha = 0,
                yield = "--",
                lostLiters = 0,
                lostTons = 0,
                lossPct = 0,
                loss = "--",
                cropNetMargin = 0,
                rawMoney = 0,
                money = "$0",
                lossMoney = 0,
                grossRevenue = 0,
                fuelExpense = 0,
                fuelUsedL = 0,
                rank = "A",
                rankDisplay = "--",
                operationsCount = 0,
                sessionDuration = 0,
                dominantCauseText = safeL10n("rhm_cause_none", "Optimal Operation"),
                reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                opsLog = {},
            }
            table.insert(items, target)
        end

        if target then
            local strawMargin = (bucket.strawGrossRev or 0) - (bucket.strawFuelExp or 0) - (bucket.strawLossMoney or 0)
            local strawBio = (bucket.strawLiters or 0) + (bucket.strawLostL or 0)
            local strawLossPct = (isLossEnabled and strawBio > 0) and (((bucket.strawLostL or 0) / strawBio) * 100.0) or 0
            target.hasStrawData = true
            target.strawLiters = bucket.strawLiters or 0
            target.strawMassT = bucket.strawMassT or 0
            target.strawAreaHa = bucket.strawAreaHa or 0
            target.strawLostL = bucket.strawLostL or 0
            target.strawLossPct = strawLossPct
            target.strawGrossRevenue = bucket.strawGrossRev or 0
            target.strawFuelExpense = bucket.strawFuelExp or 0
            target.strawFuelUsedL = bucket.strawFuelUsedL or 0
            target.strawNetMargin = strawMargin
            target.strawOpsCount = bucket.strawOpsCount or #bucket.strawOps
            target.strawIsActive = bucket.strawIsActive == true
            target.strawOps = bucket.strawOps or {}

            if target.rawCrop ~= "STRAW" then
                local totalMargin = (target.cropNetMargin or 0) + strawMargin
                target.rawMoney = totalMargin
                target.money = formatMoneySigned(totalMargin)
                local massTxt = RHM_UnitConverter.formatMass(target.strawMassT, sys)
                local suffix = string.format(safeL10n("rhm_fields_straw_inline", "+Straw %s"), massTxt)
                target.cropCellText = string.format("%s (%s)", target.crop or "--", suffix)
            else
                target.rawMoney = strawMargin
                target.money = formatMoneySigned(strawMargin)
                target.harvested = (target.strawLiters > 0) and RHM_UnitConverter.formatMass(target.strawMassT, sys) or "--"
            end

            if bucket.strawOps and #bucket.strawOps > 0 then
                for _, op in ipairs(bucket.strawOps) do
                    table.insert(target.opsLog, op)
                end
            end
        end
    end

    -- Resolve straw state, synthesize fieldStats summary ops when history is absent, and key items
    for _, item in ipairs(items) do
        local producesStraw = isStrawProducingCrop(item.rawCrop) or item.rawCrop == "STRAW"
        item.producesStraw = producesStraw
        if item.hasStrawData then
            local nomArea = math.max(item.nominalAreaHa or 0, item.harvestedAreaHa or 0)
            local sCov = (nomArea > 0.01) and math.min(100.0, ((item.strawAreaHa or 0) / nomArea) * 100.0) or 100.0
            if item.strawIsActive or (isCurrentPeriod and item.statusCode == "IN_PROGRESS" and sCov < 95.0) then
                item.strawStateKey = "collecting"
                item.strawProgressPct = sCov
            else
                item.strawStateKey = "collected"
                item.strawProgressPct = math.max(sCov, 100.0)
            end
        elseif producesStraw then
            item.strawProgressPct = 0
            if item.statusCode == "COMPLETED" or item.statusCode == "ENDED" or item.statusCode == "IN_PROGRESS" then
                item.strawStateKey = "not_collected"
            else
                item.strawStateKey = "expected"
            end
        else
            item.strawStateKey = "none"
            item.strawProgressPct = 0
        end

        item.opsLog = item.opsLog or {}
        local hasHarvOp, hasStrawOp = false, false
        for _, op in ipairs(item.opsLog) do
            if op.isStraw then hasStrawOp = true else hasHarvOp = true end
        end
        if (not hasHarvOp) and item.rawCrop ~= "STRAW" and ((item.harvestedLiters or 0) > 50 or (item.harvestedAreaHa or 0) > 0.04) then
            local nOps = math.max(1, item.operationsCount or 1)
            table.insert(item.opsLog, {
                isStraw = false,
                isLive = false,
                cropName = item.rawCrop,
                cropDisplay = item.crop,
                typeLabel = safeL10n("rhm_fields_op_harvest", "Harvest"),
                machine = string.format("%s (%d %s)", item.crop or "--", nOps, safeL10n("rhm_ops_many", "harvests")),
                areaHa = item.harvestedAreaHa or 0,
                harvL = item.harvestedLiters or 0,
                harvT = item.harvestedTons or 0,
                lostL = item.lostLiters or 0,
                bioVol = (item.harvestedLiters or 0) + (item.lostLiters or 0),
                rank = item.rank or "A",
            })
        end
        if (not hasStrawOp) and item.hasStrawData and (item.strawLiters or 0) > 50 then
            local sOps = math.max(1, item.strawOpsCount or 1)
            local sLbl = safeL10n("rhm_fields_op_straw", "Straw")
            table.insert(item.opsLog, {
                isStraw = true,
                isLive = false,
                cropName = "STRAW",
                cropDisplay = sLbl,
                typeLabel = sLbl,
                machine = string.format("%s (%d %s)", sLbl, sOps, safeL10n("rhm_ops_many", "harvests")),
                areaHa = item.strawAreaHa or 0,
                harvL = item.strawLiters or 0,
                harvT = item.strawMassT or 0,
                lostL = item.strawLostL or 0,
                bioVol = (item.strawLiters or 0) + (item.strawLostL or 0),
                rank = isLossEnabled and RHM_HarvestTracker.calculateEfficiencyRank(item.strawLossPct or 0) or "A",
            })
        end

        item.detailKey = string.format("%d_%s_%s", item.fieldId or 0, string.upper(tostring(item.rawCrop or "--")), item.isContract and "1" or "0")
    end
end

local CONSOLIDATE_STATUS_PRIORITY = {
    IN_PROGRESS = 1,
    READY       = 2,
    CONTRACT    = 2,
    GROWING     = 3,
    WITHERED    = 4,
    COMPLETED   = 5,
    ENDED       = 6,
    BARE        = 7,
    UNKNOWN     = 8,
}

function RHM_HarvestHistoryFields:consolidateFieldRows(cropItems, sys, isLossEnabled, isCurrentPeriod)
    local groups = {}
    local groupOrder = {}
    for _, item in ipairs(cropItems or {}) do
        local fKey = string.format("%d_%s", item.fieldId or 0, item.isContract and "1" or "0")
        if not groups[fKey] then
            groups[fKey] = {}
            table.insert(groupOrder, fKey)
        end
        table.insert(groups[fKey], item)
    end

    local result = {}
    for _, fKey in ipairs(groupOrder) do
        local crops = groups[fKey]
        table.sort(crops, function(a, b)
            local pa = CONSOLIDATE_STATUS_PRIORITY[a.statusCode] or 8
            local pb = CONSOLIDATE_STATUS_PRIORITY[b.statusCode] or 8
            if pa ~= pb then
                return pa < pb
            end
            local aa = (a.nominalAreaHa or a.harvestedAreaHa or 0)
            local ab = (b.nominalAreaHa or b.harvestedAreaHa or 0)
            if math.abs(aa - ab) > 0.01 then
                return aa > ab
            end
            return (a.harvestedTons or 0) > (b.harvestedTons or 0)
        end)

        local primary = crops[1]
        if #crops == 1 then
            primary.fieldKey = fKey
            primary.cropItems = crops
            table.insert(result, primary)
        else
            local sumNomArea = 0
            local maxRealArea = primary.realFieldAreaHa or 0
            local sumHarvArea = 0
            local sumHarvL = 0
            local sumHarvT = 0
            local sumLostL = 0
            local sumLostT = 0
            local sumLossMoney = 0
            local sumGrossRev = 0
            local sumFuelExp = 0
            local sumFuelUsed = 0
            local sumDur = 0
            local sumOps = 0
            local sumCropMargin = 0
            local hasStraw = false
            local sumStrawL = 0
            local sumStrawMassT = 0
            local sumStrawArea = 0
            local sumStrawLostL = 0
            local sumStrawMargin = 0
            local sumStrawOps = 0
            local strawActive = false
            local sumReasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
            local mergedOps = {}
            local anyStrawCrop = false

            for _, c in ipairs(crops) do
                sumNomArea = sumNomArea + (c.nominalAreaHa or 0)
                if (c.realFieldAreaHa or 0) > maxRealArea then
                    maxRealArea = c.realFieldAreaHa or 0
                end
                sumHarvArea = sumHarvArea + (c.harvestedAreaHa or 0)
                sumHarvL = sumHarvL + (c.harvestedLiters or 0)
                sumHarvT = sumHarvT + (c.harvestedTons or 0)
                sumLostL = sumLostL + (c.lostLiters or 0)
                sumLostT = sumLostT + (c.lostTons or 0)
                sumLossMoney = sumLossMoney + (c.lossMoney or 0)
                sumGrossRev = sumGrossRev + (c.grossRevenue or 0)
                sumFuelExp = sumFuelExp + (c.fuelExpense or 0)
                sumFuelUsed = sumFuelUsed + (c.fuelUsedL or 0)
                sumDur = sumDur + (c.sessionDuration or 0)
                sumOps = sumOps + (c.operationsCount or 0)
                sumCropMargin = sumCropMargin + (c.cropNetMargin or 0)
                if c.producesStraw then
                    anyStrawCrop = true
                end
                if c.hasStrawData then
                    hasStraw = true
                    sumStrawL = sumStrawL + (c.strawLiters or 0)
                    sumStrawMassT = sumStrawMassT + (c.strawMassT or 0)
                    sumStrawArea = sumStrawArea + (c.strawAreaHa or 0)
                    sumStrawLostL = sumStrawLostL + (c.strawLostL or 0)
                    sumStrawMargin = sumStrawMargin + (c.strawNetMargin or 0)
                    sumStrawOps = sumStrawOps + (c.strawOpsCount or 0)
                    if c.strawIsActive then strawActive = true end
                end
                if c.reasons then
                    sumReasons.speed = sumReasons.speed + (c.reasons.speed or 0)
                    sumReasons.settings = sumReasons.settings + (c.reasons.settings or 0)
                    sumReasons.moisture = sumReasons.moisture + (c.reasons.moisture or 0)
                    sumReasons.wear = sumReasons.wear + (c.reasons.wear or 0)
                    sumReasons.slope = sumReasons.slope + (c.reasons.slope or 0)
                end
                for _, op in ipairs(c.opsLog or {}) do
                    table.insert(mergedOps, op)
                end
            end

            local displayNom = (maxRealArea > 0.01) and maxRealArea or sumNomArea
            local bioVol = sumHarvL + sumLostL
            local lossPct = (bioVol > 0) and ((sumLostL / bioVol) * 100.0) or 0
            local yieldTha = (sumHarvArea > 0.001) and (sumHarvT / sumHarvArea) or 0
            local rk = isLossEnabled and RHM_HarvestTracker.calculateEfficiencyRank(lossPct) or "A"
            local covPct = (displayNom > 0.01) and math.min(100.0, (sumHarvArea / displayNom) * 100.0) or (primary.progressPct or 0)
            local totalMargin = sumCropMargin + sumStrawMargin
            local dom = RHM_HarvestTracker.getDominantLossFactor(sumReasons)
            local rKey = ((not isLossEnabled) or (sumLostL <= 0.001)) and "rhm_cause_none" or ("rhm_cause_" .. tostring(dom or "speed"))

            local cropCell = string.format(safeL10n("rhm_fields_more_crops_fmt", "%s (+%d)"), primary.crop or "--", #crops - 1)
            if hasStraw and sumStrawMassT > 0.05 then
                local sMass = RHM_UnitConverter.formatMass(sumStrawMassT, sys)
                cropCell = string.format("%s, %s", cropCell, string.format(safeL10n("rhm_fields_straw_inline", "+Straw %s"), sMass))
            end

            local strawBio = sumStrawL + sumStrawLostL
            local strawLossPct = (isLossEnabled and strawBio > 0) and ((sumStrawLostL / strawBio) * 100.0) or 0
            local strawStateKey = "none"
            local strawProgPct = 0
            if hasStraw then
                strawProgPct = (displayNom > 0.01) and math.min(100.0, (sumStrawArea / displayNom) * 100.0) or 100.0
                if strawActive or (isCurrentPeriod and primary.statusCode == "IN_PROGRESS" and strawProgPct < 95.0) then
                    strawStateKey = "collecting"
                else
                    strawStateKey = "collected"
                    strawProgPct = math.max(strawProgPct, 100.0)
                end
            elseif anyStrawCrop then
                strawStateKey = (sumHarvArea > 0.04) and "not_collected" or "expected"
            end

            local sumQImp, sumQCrk, sumQVol, sumQWetEx = 0, 0, 0, 0
            for _, c in ipairs(crops) do
                sumQImp = sumQImp + (c.qualityImpSum or 0)
                sumQCrk = sumQCrk + (c.qualityCrkSum or 0)
                sumQVol = sumQVol + (c.qualityVolL or 0)
                sumQWetEx = sumQWetEx + (c.qualityWetExSum or 0)
            end
            table.insert(result, {
                isOverview = false,
                fieldKey = fKey,
                cropItems = crops,
                fieldId = primary.fieldId,
                isCustom = primary.isCustom,
                customIndex = primary.customIndex,
                clusterMembers = primary.clusterMembers,
                field = primary.field,
                typeLabel = primary.typeLabel,
                typeColor = primary.typeColor,
                status = primary.status,
                statusCode = primary.statusCode,
                statusFilterKey = primary.statusFilterKey,
                isOwned = primary.isOwned,
                isContract = primary.isContract,
                isActiveContract = primary.isActiveContract,
                liveState = primary.liveState,
                nominalAreaHa = displayNom,
                realFieldAreaHa = (maxRealArea > 0) and maxRealArea or displayNom,
                progressPct = covPct,
                harvestedAreaHa = sumHarvArea,
                area = RHM_UnitConverter.formatArea((maxRealArea > 0 and maxRealArea) or displayNom, sys),
                crop = safeL10n("rhm_fields_all_crops", "All Crops"),
                cropCellText = cropCell,
                rawCrop = "ALL",
                harvestedLiters = sumHarvL,
                harvestedTons = sumHarvT,
                harvested = (sumHarvL > 0) and RHM_UnitConverter.formatMass(sumHarvT, sys) or "--",
                yieldTha = yieldTha,
                yield = (yieldTha > 0) and RHM_UnitConverter.formatYield(yieldTha, sys) or "--",
                lostLiters = isLossEnabled and sumLostL or 0,
                lostTons = isLossEnabled and sumLostT or 0,
                lossPct = isLossEnabled and lossPct or 0,
                loss = isLossEnabled and ((bioVol > 0) and string.format("%.2f%%", lossPct) or "--") or "OFF",
                cropNetMargin = sumCropMargin,
                rawMoney = totalMargin,
                money = formatMoneySigned(totalMargin),
                lossMoney = sumLossMoney,
                grossRevenue = sumGrossRev,
                fuelExpense = sumFuelExp,
                fuelUsedL = sumFuelUsed,
                rank = rk,
                rankDisplay = ((bioVol > 0) or (not isLossEnabled)) and string.format("[%s]", rk) or "--",
                operationsCount = sumOps,
                sessionDuration = sumDur,
                qualityImpSum = sumQImp,
                qualityCrkSum = sumQCrk,
                qualityVolL = sumQVol,
                qualityWetExSum = sumQWetEx,
                dominantCauseText = safeL10n(rKey, dom or "Speed"),
                reasons = sumReasons,
                opsLog = mergedOps,
                hasStrawData = hasStraw,
                strawLiters = sumStrawL,
                strawMassT = sumStrawMassT,
                strawAreaHa = sumStrawArea,
                strawLostL = sumStrawLostL,
                strawLossPct = strawLossPct,
                strawNetMargin = sumStrawMargin,
                strawOpsCount = sumStrawOps,
                strawIsActive = strawActive,
                strawStateKey = strawStateKey,
                strawProgressPct = strawProgPct,
                producesStraw = anyStrawCrop,
            })
        end
    end
    return result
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

function RHM_HarvestHistoryFields:updateOpenDetailsButtonState()
    if self.btnOpenDetails and self.btnOpenDetails.setDisabled then
        local entry = self.fieldsData[self.selectedIndex]
        local canOpen = (entry ~= nil) and (not entry.isEmpty)
        self.btnOpenDetails:setDisabled(not canOpen)
    end
end

function RHM_HarvestHistoryFields:onClickOpenDetails()
    local entry = self.fieldsData[self.selectedIndex]
    if entry and not entry.isEmpty then
        self:openDetailForItem(entry)
    end
end

function RHM_HarvestHistoryFields:openDetailForItem(item, preserveScope)
    if not item or item.isEmpty then
        return
    end
    local prevCropRaw = preserveScope and self.detailClusterCrops and self.detailClusterCrops[self.detailActiveCropIdx]
        and self.detailClusterCrops[self.detailActiveCropIdx].rawCrop or nil
    local wasAllScope = preserveScope and (self.detailActiveCropIdx == 0)

    self.detailFieldRow = item
    self.detailFieldId = item.fieldId
    self.detailIsContract = item.isContract
    self.detailFieldLabel = item.field
    self.detailClusterCrops = item.cropItems or { item }

    if #self.detailClusterCrops > 1 then
        if wasAllScope or not preserveScope then
            self.detailActiveCropIdx = 0
        else
            self.detailActiveCropIdx = 0
            if prevCropRaw then
                for i, c in ipairs(self.detailClusterCrops) do
                    if c.rawCrop == prevCropRaw then
                        self.detailActiveCropIdx = i
                        break
                    end
                end
            end
        end
    else
        self.detailActiveCropIdx = 1
    end

    if not preserveScope then
        self.detailOpsFilterMode = "all"
    end

    self.isDetailMode = true
    self:applyViewVisibility()
    self:populateDetailView()
end

function RHM_HarvestHistoryFields:populateEmptySeasonDetail(sys, isLossEnabled)
    local placeholder = {
        fieldId = self.detailFieldId or 0,
        field = self.detailFieldLabel or buildFieldBaseLabel(self.detailFieldId or 0, (self.detailFieldId or 0) < 0),
        typeLabel = select(1, buildTypeBadge(self.detailIsContract == true, false)),
        typeColor = select(2, buildTypeBadge(self.detailIsContract == true, false)),
        status = safeL10n("rhm_fields_no_season_data", "No data in this season"),
        statusCode = "BARE",
        crop = safeL10n("rhm_fields_no_season_data", "No data in this season"),
        cropCellText = safeL10n("rhm_fields_no_season_data", "No data in this season"),
        nominalAreaHa = 0,
        realFieldAreaHa = 0,
        progressPct = 0,
        harvestedAreaHa = 0,
        harvestedLiters = 0,
        harvestedTons = 0,
        yield = "--",
        lostTons = 0,
        lossPct = 0,
        loss = isLossEnabled and "--" or "OFF",
        cropNetMargin = 0,
        strawNetMargin = 0,
        rawMoney = 0,
        money = "$0",
        rank = "A",
        rankDisplay = "--",
        sessionDuration = 0,
        fuelUsedL = 0,
        strawStateKey = "none",
        strawProgressPct = 0,
        hasStrawData = false,
        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
        opsLog = {},
    }
    self.detailFieldRow = placeholder
    self.detailClusterCrops = { placeholder }
    self.detailActiveCropIdx = 1
    self:populateDetailView()
end

function RHM_HarvestHistoryFields:onClickDetailAllCrops() self:selectDetailCrop(0) end
function RHM_HarvestHistoryFields:onClickDetailCrop1()    self:selectDetailCrop(1) end
function RHM_HarvestHistoryFields:onClickDetailCrop2()    self:selectDetailCrop(2) end
function RHM_HarvestHistoryFields:onClickDetailCrop3()    self:selectDetailCrop(3) end
function RHM_HarvestHistoryFields:onClickDetailCrop4()    self:selectDetailCrop(4) end

function RHM_HarvestHistoryFields:selectDetailCrop(idx)
    if not self.detailClusterCrops then
        return
    end
    if idx == 0 and #self.detailClusterCrops > 1 then
        self.detailActiveCropIdx = 0
        self:populateDetailView()
        return
    end
    if idx >= 1 and idx <= #self.detailClusterCrops then
        self.detailActiveCropIdx = idx
        self:populateDetailView()
    end
end

local function setBarWidthAndColor(fillElem, bgElem, ratio, color)
    if not fillElem or not bgElem or not bgElem.size then
        return
    end
    local clamped = math.max(0, math.min(1, ratio or 0))
    if clamped <= 0.001 then
        if fillElem.setVisible then
            fillElem:setVisible(false)
        end
        return
    end
    if fillElem.setVisible then
        fillElem:setVisible(true)
    end
    local bgW = bgElem.size[1] or (400 / 1920)
    fillElem:setSize(math.max(0.003, clamped * bgW), nil)
    if color and fillElem.setImageColor then
        fillElem:setImageColor(nil, color[1], color[2], color[3], color[4] or 1.0)
    end
end

function RHM_HarvestHistoryFields:populateDetailView()
    local crops = self.detailClusterCrops or {}
    local item
    if self.detailActiveCropIdx == 0 and #crops > 1 and self.detailFieldRow then
        item = self.detailFieldRow
    else
        item = crops[self.detailActiveCropIdx] or crops[1] or self.detailFieldRow
    end
    if not item then return end

    local sys = (RHM_UnitConverter and RHM_UnitConverter.getActiveSystem and RHM_UnitConverter.getActiveSystem()) or 1
    local isLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    -- Header Band
    if self.detailTitleText then
        self.detailTitleText:setText(string.format("%s  —  %s", item.field or "--", item.crop or "--"))
    end
    if self.detailTypeBadge then
        self.detailTypeBadge:setText(item.typeLabel or "--")
        RHM_UIColors.applyTextColor(self.detailTypeBadge, item.typeColor or COLOR_NEUTRAL)
    end
    if self.detailStatusBadge then
        self.detailStatusBadge:setText(item.status or "--")
        RHM_UIColors.applyTextColor(self.detailStatusBadge, RHM_UIColors.getStatusColor(item.statusCode))
    end
    if self.detailAreaBadge then
        local totalArea = (item.realFieldAreaHa and item.realFieldAreaHa > 0) and item.realFieldAreaHa or (item.nominalAreaHa or 0)
        self.detailAreaBadge:setText(RHM_UnitConverter.formatArea(totalArea, sys))
    end
    if self.detailSeasonText then
        self.detailSeasonText:setText(self.currentTitleStr or "--")
    end

    -- Multi-Crop Switcher Bar (All Crops + per-crop tabs)
    local cropBtns = { self.btnDetailCrop1, self.btnDetailCrop2, self.btnDetailCrop3, self.btnDetailCrop4 }
    local numCrops = #crops
    if numCrops > 1 then
        if self.detailSingleCropInfo and self.detailSingleCropInfo.setVisible then
            self.detailSingleCropInfo:setVisible(false)
        end
        if self.btnDetailAllCrops then
            if self.btnDetailAllCrops.setVisible then self.btnDetailAllCrops:setVisible(true) end
            applyPillStyle(self.btnDetailAllCrops, self.detailActiveCropIdx == 0, "rhmPillFilterActive", "rhmPillFilter",
                string.format("%s (%s)", safeL10n("rhm_fields_all_crops", "All Crops"), (self.detailFieldRow and self.detailFieldRow.area) or item.area or "--"))
        end
        for i, btn in ipairs(cropBtns) do
            if btn then
                local cItem = crops[i]
                if cItem then
                    if btn.setVisible then btn:setVisible(true) end
                    applyPillStyle(btn, i == self.detailActiveCropIdx, "rhmPillFilterActive", "rhmPillFilter",
                        string.format("%s (%s)", cItem.crop or "--", cItem.area or "--"))
                elseif btn.setVisible then
                    btn:setVisible(false)
                end
            end
        end
    else
        if self.btnDetailAllCrops and self.btnDetailAllCrops.setVisible then
            self.btnDetailAllCrops:setVisible(false)
        end
        for _, btn in ipairs(cropBtns) do
            if btn and btn.setVisible then btn:setVisible(false) end
        end
        if self.detailSingleCropInfo then
            if self.detailSingleCropInfo.setVisible then self.detailSingleCropInfo:setVisible(true) end
            self.detailSingleCropInfo:setText(string.format("%s  |  %s", item.cropCellText or item.crop or "--", item.status or "--"))
        end
    end

    -- ROW 1 CARD A: Main Harvest
    local nomHa = (item.rawCrop == "ALL" and item.realFieldAreaHa and item.realFieldAreaHa > 0.01)
        and item.realFieldAreaHa
        or ((item.nominalAreaHa and item.nominalAreaHa > 0.01) and item.nominalAreaHa or (item.harvestedAreaHa or 0))
    local harvHa = item.harvestedAreaHa or 0
    local covPct = math.max(0, math.min(100.0, item.progressPct or 0))
    if self.detailHarvCardTitle then
        self.detailHarvCardTitle:setText(string.format("%s  —  %s", safeL10n("rhm_card_field_yield", "PRODUCTION"), item.crop or "--"))
    end
    if self.detailHarvAreaVal then
        self.detailHarvAreaVal:setText(string.format("%s / %s",
            RHM_UnitConverter.formatArea(harvHa, sys), RHM_UnitConverter.formatArea(nomHa, sys)))
    end
    if self.detailHarvProgressVal then
        self.detailHarvProgressVal:setText(string.format("%.1f%%", covPct))
        RHM_UIColors.applyTextColor(self.detailHarvProgressVal, RHM_UIColors.getStatusColor(item.statusCode))
    end
    setBarWidthAndColor(self.detailHarvBarFill, self.detailHarvBarBg, covPct / 100.0, RHM_UIColors.getStatusColor(item.statusCode))
    if self.detailHarvMassVal then
        self.detailHarvMassVal:setText((item.harvestedTons and item.harvestedTons > 0) and RHM_UnitConverter.formatMass(item.harvestedTons, sys) or "--")
    end
    if self.detailHarvLitersVal then
        self.detailHarvLitersVal:setText((item.harvestedLiters and item.harvestedLiters > 0) and string.format("%.0f L", item.harvestedLiters) or "--")
    end
    if self.detailHarvYieldVal then
        self.detailHarvYieldVal:setText(item.yield or "--")
    end
    if self.detailHarvQualityVal then
        local rhmSettings = g_realisticHarvestManager and g_realisticHarvestManager.settings
        local qMode = (rhmSettings and rhmSettings.grainQualityMode) or 3
        local qVol = item.qualityVolL or 0
        if qMode <= 1 or qVol <= 0.1 then
            self.detailHarvQualityVal:setText("--")
            RHM_UIColors.applyTextColor(self.detailHarvQualityVal, COLOR_DIM)
        else
            local avgImp = (item.qualityImpSum or 0) / qVol
            local avgCrk = (item.qualityCrkSum or 0) / qVol
            local avgWetEx = (item.qualityWetExSum or 0) / qVol
            local grade = 2
            if RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
                local ignoreMoist = (avgWetEx <= 0.001)
                grade = RHM_CombineMemory.computeCropQualityGrade(avgImp, avgCrk, 14.5 + avgWetEx, 14.5, ignoreMoist)
            end
            local clsLbl = safeL10n("rhm_quality_class_" .. tostring(grade), "Class " .. tostring(grade))
            self.detailHarvQualityVal:setText(string.format("%s · %.1f%% / %.1f%%", clsLbl, avgImp, avgCrk))
            local qCol = RHM_UIColors.WHITE
            if grade == 1 then qCol = COLOR_PROFIT
            elseif grade == 3 then qCol = COLOR_YELLOW
            elseif grade == 4 then qCol = COLOR_WARN
            end
            RHM_UIColors.applyTextColor(self.detailHarvQualityVal, qCol)
        end
    end
    if self.detailHarvDurVal then
        self.detailHarvDurVal:setText(formatDurationStr(item.sessionDuration))
    end
    if self.detailHarvFuelVal then
        self.detailHarvFuelVal:setText(((item.fuelUsedL or 0) > 0) and string.format("%.1f L", item.fuelUsedL) or "--")
    end

    -- ROW 1 CARD B: Straw & Byproducts
    local sStateKey = item.strawStateKey or "none"
    local sLblKey = "rhm_fields_straw_state_" .. sStateKey
    local sStatusTxt = safeL10n(sLblKey, sStateKey)
    local sCol = COLOR_DIM
    if sStateKey == "collected" then
        sCol = COLOR_PROFIT
    elseif sStateKey == "collecting" then
        sCol = COLOR_YELLOW
    elseif sStateKey == "not_collected" then
        sCol = COLOR_WARN
    elseif sStateKey == "expected" then
        sCol = COLOR_CYAN
    end
    if self.detailStrawStatusVal then
        self.detailStrawStatusVal:setText(sStatusTxt)
        RHM_UIColors.applyTextColor(self.detailStrawStatusVal, sCol)
    end
    if self.detailStrawRevVal then
        local rev = item.strawNetMargin or 0
        self.detailStrawRevVal:setText(item.hasStrawData and formatMoneySigned(rev) or "--")
        RHM_UIColors.applyTextColor(self.detailStrawRevVal, item.hasStrawData and RHM_UIColors.getMoneyColor(rev) or COLOR_DIM)
    end
    setBarWidthAndColor(self.detailStrawBarFill, self.detailStrawBarBg, (item.strawProgressPct or 0) / 100.0, sCol)
    if self.detailStrawMassVal then
        self.detailStrawMassVal:setText((item.hasStrawData and (item.strawMassT or 0) > 0) and RHM_UnitConverter.formatMass(item.strawMassT, sys) or "--")
    end
    if self.detailStrawLitersVal then
        self.detailStrawLitersVal:setText((item.hasStrawData and (item.strawLiters or 0) > 0) and string.format("%.0f L", item.strawLiters) or "--")
    end
    if self.detailStrawAreaVal then
        self.detailStrawAreaVal:setText((item.hasStrawData and (item.strawAreaHa or 0) > 0) and RHM_UnitConverter.formatArea(item.strawAreaHa, sys) or "--")
    end
    if self.detailStrawLossVal then
        if item.hasStrawData and isLossEnabled then
            self.detailStrawLossVal:setText(string.format("%.2f%%", item.strawLossPct or 0))
            RHM_UIColors.applyTextColor(self.detailStrawLossVal, RHM_UIColors.getLossColor(item.strawLossPct))
        else
            self.detailStrawLossVal:setText("--")
            RHM_UIColors.applyTextColor(self.detailStrawLossVal, COLOR_DIM)
        end
    end
    if self.detailStrawOpsVal then
        self.detailStrawOpsVal:setText(item.hasStrawData and tostring(item.strawOpsCount or 1) or "0")
    end

    -- ROW 1 CARD C: Losses & Economics
    if self.detailLossRateVal then
        if isLossEnabled then
            self.detailLossRateVal:setText(item.loss or "0.00%")
            RHM_UIColors.applyTextColor(self.detailLossRateVal, RHM_UIColors.getLossColor(item.lossPct))
        else
            self.detailLossRateVal:setText("OFF")
            RHM_UIColors.applyTextColor(self.detailLossRateVal, COLOR_DIM)
        end
    end
    if self.detailLossMassSub then
        self.detailLossMassSub:setText(isLossEnabled and RHM_UnitConverter.formatMass(item.lostTons or 0, sys) or "--")
    end
    if self.detailNetMarginVal then
        self.detailNetMarginVal:setText(item.money or "$0")
        RHM_UIColors.applyTextColor(self.detailNetMarginVal, RHM_UIColors.getMoneyColor(item.rawMoney))
    end
    if self.detailMarginSplitSub then
        self.detailMarginSplitSub:setText(string.format(
            safeL10n("rhm_fields_margin_split", "Crop: %s  |  Straw: %s"),
            formatMoneySigned(item.cropNetMargin or 0), formatMoneySigned(item.strawNetMargin or 0)))
    end
    if self.detailRankVal then
        self.detailRankVal:setText(item.rankDisplay or "[A]")
        RHM_UIColors.applyTextColor(self.detailRankVal, RHM_UIColors.getRankColor(item.rank))
    end

    local r = item.reasons or {}
    local sp = isLossEnabled and (r.speed or 0) or 0
    local st = isLossEnabled and (r.settings or 0) or 0
    local mo = isLossEnabled and (r.moisture or 0) or 0
    local wr = isLossEnabled and (r.wear or 0) or 0
    local sl = isLossEnabled and (r.slope or 0) or 0
    local rTotal = sp + st + mo + wr + sl
    local function setCause(bgElem, fillElem, pctElem, val)
        local pct = (rTotal > 0.001) and ((val / rTotal) * 100.0) or 0
        if pctElem then pctElem:setText(string.format("%.0f%%", pct)) end
        local barRatio = (pct >= 0.5) and (pct / 100.0) or 0
        local barColor = (pct >= 0.5) and RHM_UIColors.getLossColor(pct * 0.04) or COLOR_DIM
        setBarWidthAndColor(fillElem, bgElem, barRatio, barColor)
    end
    setCause(self.detailCauseSpeedBg, self.detailCauseSpeedFill, self.detailCauseSpeedPct, sp)
    setCause(self.detailCauseSettingsBg, self.detailCauseSettingsFill, self.detailCauseSettingsPct, st)
    setCause(self.detailCauseMoistureBg, self.detailCauseMoistureFill, self.detailCauseMoisturePct, mo)
    setCause(self.detailCauseWearBg, self.detailCauseWearFill, self.detailCauseWearPct, wr)
    setCause(self.detailCauseSlopeBg, self.detailCauseSlopeFill, self.detailCauseSlopePct, sl)

    -- ROW 2 LEFT: Field / Cluster Composition
    local mems = item.clusterMembers
    if self.detailCompTypeVal then
        if item.isCustom then
            self.detailCompTypeVal:setText(safeL10n("rhm_fields_comp_custom", "Player-Plowed Plot"))
        elseif mems and #mems > 1 then
            self.detailCompTypeVal:setText(string.format(safeL10n("rhm_fields_comp_merged", "Merged Cluster (%d fields)"), #mems))
        else
            self.detailCompTypeVal:setText(safeL10n("rhm_fields_comp_single", "Single Parcel"))
        end
    end
    if self.detailCompMembersVal then
        if item.isCustom then
            self.detailCompMembersVal:setText(item.field or "--")
        elseif mems and #mems > 1 then
            local parts = {}
            for _, mId in ipairs(mems) do
                table.insert(parts, "#" .. tostring(mId))
            end
            self.detailCompMembersVal:setText(table.concat(parts, ", "))
        else
            self.detailCompMembersVal:setText("#" .. tostring(item.fieldId or 0))
        end
    end
    if self.detailCompAreaVal then
        local rArea = (item.realFieldAreaHa and item.realFieldAreaHa > 0) and item.realFieldAreaHa or (item.nominalAreaHa or 0)
        self.detailCompAreaVal:setText(RHM_UnitConverter.formatArea(rArea, sys))
    end
    if self.detailCompOwnerVal then
        self.detailCompOwnerVal:setText(item.typeLabel or "--")
        RHM_UIColors.applyTextColor(self.detailCompOwnerVal, item.typeColor or COLOR_NEUTRAL)
    end

    -- ROW 2 RIGHT: Operations Log with In-Dossier Type Filter
    local opsMode = self.detailOpsFilterMode or "all"
    applyPillStyle(self.btnOpsFilterAll, opsMode == "all", "rhmPillSmallActive", "rhmPillSmall")
    applyPillStyle(self.btnOpsFilterHarvest, opsMode == "harvest", "rhmPillSmallActive", "rhmPillSmall")
    applyPillStyle(self.btnOpsFilterStraw, opsMode == "straw", "rhmPillSmallActive", "rhmPillSmall")

    -- Deduplicate & merge repeated passes of the same combine per field+crop,
    -- stripping AI helper suffixes and hiding redundant unnamed archives when named passes exist.
    local compactOps = {}
    local groupedOps = {}
    local bucketHasNamed = {}
    local curTracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local curFarm = curTracker and curTracker.getFarmData and curTracker:getFarmData(self.activeFarmId or 1)
    local combineDisplayNames = curFarm and buildCombineDisplayNames(curFarm) or {}

    for _, op in ipairs(item.opsLog or {}) do
        if op.isLive or op.hasMachineName then
            local cUp = string.upper(tostring(op.cropName or op.cropDisplay or "--"))
            bucketHasNamed[string.format("%s_%s", (op.isStraw == true) and "S" or "H", cUp)] = true
        end
    end

    for _, op in ipairs(item.opsLog or {}) do
        local isStrawOp = (op.isStraw == true)
        local cUp = string.upper(tostring(op.cropName or op.cropDisplay or "--"))
        local bKey = string.format("%s_%s", isStrawOp and "S" or "H", cUp)
        local isNamed = (op.isLive or op.hasMachineName)
        if isNamed or not bucketHasNamed[bKey] then
            local mKey = op.machineKey
            local rawMachine = op.machine or "--"
            local cleanMachine = (RHM_HarvestTracker and RHM_HarvestTracker.stripHelperSuffix)
                and RHM_HarvestTracker.stripHelperSuffix(rawMachine) or rawMachine
            local displayMachine = (mKey and mKey ~= "" and combineDisplayNames[mKey]) or cleanMachine
            local gKey
            if isNamed then
                if mKey and mKey ~= "" then
                    gKey = string.format("%s_MK_%s", bKey, tostring(mKey))
                else
                    gKey = string.format("%s_NM_%s", bKey, string.upper(tostring(cleanMachine)))
                end
            else
                gKey = string.format("%s_AR", bKey)
            end

            local ex = groupedOps[gKey]
            if not ex then
                ex = {
                    isStraw = isStrawOp,
                    isLive = op.isLive == true,
                    hasMachineName = isNamed,
                    machineKey = mKey or "",
                    cropName = op.cropName,
                    cropDisplay = op.cropDisplay,
                    typeLabel = op.typeLabel,
                    machine = displayMachine,
                    areaHa = op.areaHa or 0,
                    harvL = op.harvL or 0,
                    harvT = op.harvT or 0,
                    lostL = op.lostL or 0,
                    bioVol = op.bioVol or ((op.harvL or 0) + (op.lostL or 0)),
                    rank = op.rank or "A",
                }
                groupedOps[gKey] = ex
                table.insert(compactOps, ex)
            else
                ex.isLive = ex.isLive or (op.isLive == true)
                ex.areaHa = ex.areaHa + (op.areaHa or 0)
                ex.harvL = ex.harvL + (op.harvL or 0)
                ex.harvT = ex.harvT + (op.harvT or 0)
                ex.lostL = ex.lostL + (op.lostL or 0)
                ex.bioVol = ex.bioVol + (op.bioVol or ((op.harvL or 0) + (op.lostL or 0)))
                local lp = (isLossEnabled and ex.bioVol > 0) and ((ex.lostL / ex.bioVol) * 100.0) or 0
                ex.rank = isLossEnabled and RHM_HarvestTracker.calculateEfficiencyRank(lp) or "A"
            end
        end
    end

    table.sort(compactOps, function(a, b)
        local la = a.isLive and 1 or (a.hasMachineName and 2 or 3)
        local lb = b.isLive and 1 or (b.hasMachineName and 2 or 3)
        if la ~= lb then
            return la < lb
        end
        if math.abs((a.harvL or 0) - (b.harvL or 0)) > 1 then
            return (a.harvL or 0) > (b.harvL or 0)
        end
        return (a.areaHa or 0) > (b.areaHa or 0)
    end)

    self.detailOpsData = {}
    for _, op in ipairs(compactOps) do
        local isStrawOp = (op.isStraw == true)
        local matchOps = (opsMode == "all") or (opsMode == "straw" and isStrawOp) or (opsMode == "harvest" and not isStrawOp)
        if matchOps then
            local bio = op.bioVol or ((op.harvL or 0) + (op.lostL or 0))
            local lPct = (isLossEnabled and bio > 0) and (((op.lostL or 0) / bio) * 100.0) or 0
            local typeLbl = op.typeLabel or "--"
            if op.cropDisplay and op.cropDisplay ~= "--" and #crops > 1 and not isStrawOp then
                typeLbl = op.cropDisplay
            end
            table.insert(self.detailOpsData, {
                isStraw = isStrawOp,
                isLive = op.isLive == true,
                typeLabel = typeLbl,
                machine = op.machine or "--",
                area = RHM_UnitConverter.formatArea(op.areaHa or 0, sys),
                harvest = ((op.harvL or 0) > 0) and string.format("%s (%.0f L)", RHM_UnitConverter.formatMass(op.harvT or 0, sys), op.harvL) or "--",
                loss = isLossEnabled and string.format("%.2f%%", lPct) or "OFF",
                lossPct = lPct,
                rank = string.format("[%s]", op.rank or "A"),
                rankRaw = op.rank or "A",
            })
        end
    end

    if self.detailOpsCountText then
        if opsMode ~= "all" and #compactOps > 0 then
            self.detailOpsCountText:setText(string.format("%d / %d %s", #self.detailOpsData, #compactOps, safeL10n("rhm_field_operations", "Operations")))
        else
            self.detailOpsCountText:setText(string.format("%d %s", #self.detailOpsData, safeL10n("rhm_field_operations", "Operations")))
        end
    end
    if self.detailOpsEmptyText then
        if #self.detailOpsData == 0 then
            self.detailOpsEmptyText:setText(safeL10n("rhm_fields_no_ops", "No recorded operations for this crop yet"))
            if self.detailOpsEmptyText.setVisible then self.detailOpsEmptyText:setVisible(true) end
        elseif self.detailOpsEmptyText.setVisible then
            self.detailOpsEmptyText:setVisible(false)
        end
    end
    if self.detailOpsTable then
        self.detailOpsTable:reloadData()
    end
end

-- ============================================================================
-- SmoothList DataSource & Delegate Callbacks (Handles BOTH fieldsTable & detailOpsTable)
-- ============================================================================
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
