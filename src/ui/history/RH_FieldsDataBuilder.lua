-- EN: Field row aggregation, straw nesting, ownership/live-state classification for RHM_HarvestHistoryFields.
-- UA: Агрегація рядків полів, соломи, власності та статусу врожаю для RHM_HarvestHistoryFields.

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

RHM_HarvestHistoryFields._formatCropDisplayName = formatCropDisplayName
RHM_HarvestHistoryFields._resolveCropPricePerLiter = resolveCropPricePerLiter
RHM_HarvestHistoryFields._resolveCropDensity = resolveCropDensity
RHM_HarvestHistoryFields._isStrawRecordCrop = isStrawRecordCrop
RHM_HarvestHistoryFields._isStrawProducingCrop = isStrawProducingCrop
RHM_HarvestHistoryFields._sortFieldItems = sortFieldItems
RHM_HarvestHistoryFields._mapStatusToFilterKey = mapStatusToFilterKey
RHM_HarvestHistoryFields._buildFieldBaseLabel = buildFieldBaseLabel
RHM_HarvestHistoryFields._buildTypeBadge = buildTypeBadge
RHM_HarvestHistoryFields._buildCombineDisplayNames = buildCombineDisplayNames
