-- EN: Trip lifecycle, active combine harvest-tick accumulation, season-history merging,
--     trip resets, elevator quality deltas, and per-farm settings updates.
-- UA: Життєвий цикл рейсів, накопичення тіків врожаю, історія сезонів, скидання та елеваторні дельти.

RH_TripProcessor = {}

local function hasFarmManagementRights(farmId, user)
    return RH_FieldOwnership.hasFarmManagementRights(farmId, user)
end

function RHM_HarvestTracker:flushActiveCombineBuffers()
    if not g_currentMission or not g_currentMission:getIsServer() then return end
    local vehicles = (g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
        or (g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.getVehicles and g_currentMission.vehicleSystem:getVehicles())
        or g_currentMission.vehicles
    if not vehicles then return end

    for _, veh in pairs(vehicles) do
        if type(veh) == "table" and veh.spec_rhm_Combine then
            local spec = veh.spec_rhm_Combine
            local bufL = spec._trackerLitersBuffer or 0
            if bufL > 0.01 then
                local areaSqm = spec._trackerAreaBuffer or 0
                local areaHa = areaSqm / 10000.0
                local massKg = spec._trackerMassBuffer or 0
                local dtMs = spec._trackerDtBuffer or 0
                local fieldId = (areaSqm > 0.01 and spec._lastDetectedFieldId)
                             or spec._lastHarvestFieldId
                             or spec._lastDetectedFieldId
                             or 0
                local farmId = (veh.getOwnerFarmId and veh:getOwnerFarmId()) or 1
                local loadCalc = spec.loadCalculator
                local lossReasons = (loadCalc and loadCalc.getLossBreakdown) and loadCalc:getLossBreakdown() or nil
                local totalLossPct = (spec.data and spec.data.cropLoss) or 0
                local wearLossPct = (lossReasons and lossReasons.wearPct) or 0
                local physicalLossPct = math.max(0, totalLossPct - wearLossPct)
                local lostL = (spec._pendingLostLiters and spec._pendingLostLiters > 0) and spec._pendingLostLiters or (bufL * (physicalLossPct / 100.0))
                local speedKmh = (veh.getLastSpeed and veh:getLastSpeed()) or 0
                local loadRatio = (loadCalc and loadCalc.engineLoad) or 0

                spec._trackerLitersBuffer = 0
                spec._trackerMassBuffer = 0
                spec._trackerAreaBuffer = 0
                spec._trackerDtBuffer = 0
                spec._pendingLostLiters = 0

                self:onCombineHarvestTick(veh, farmId, bufL, massKg, areaHa, fieldId, totalLossPct, lossReasons, speedKmh, loadRatio, dtMs, lostL)
            end
        end
    end
end

---EN: Marks scanned field crop caches stale when in-game day or growth period advances.
---UA: Позначає кеш стану культур як застарілий при зміні ігрового дня або періоду росту.
function RHM_HarvestTracker:onWorldTimeChanged()
    for _, farm in pairs(self.farms or {}) do
        if farm.scannedFields then
            for _, sf in pairs(farm.scannedFields) do
                sf.lastScannedMs = 0
            end
        end
    end
end

---EN: Resolves a unique, persistent key for a combine machine instance
---UA: Визначає унікальний, постійний ключ для конкретного екземпляра комбайна
function RHM_HarvestTracker.getMachineKey(combine)
    if not combine then return "Harvester" end
    local spec = combine.spec_rhm_Combine
    if spec and spec.machineId and spec.machineId ~= "" and not spec.machineId:find("#%d+$") and not spec.machineId:find("_net%d+$") then
        return spec.machineId
    end

    local rawName = (combine.getFullName and combine:getFullName()) or (combine.getName and combine:getName()) or "Harvester"
    local cleanName = RHM_HarvestTracker.stripHelperSuffix(rawName)
    local baseKey = combine.configFileName or cleanName

    -- Primary: GIANTS Engine 10 native persistent uniqueId (from vehicles.xml)
    local uId = combine.uniqueId or (combine.rootVehicle and combine.rootVehicle.uniqueId)
    local machineKey = nil
    if uId and uId ~= "" then
        machineKey = string.format("%s_%s", baseKey, tostring(uId))
    else
        local license = (combine.getLicensePlateText and combine:getLicensePlateText()) or ""
        if license ~= "" then
            machineKey = string.format("%s_%s", baseKey, license)
        else
            -- Synchronized network object ID if vehicle is not yet registered in savegame
            local netId = (NetworkUtil and NetworkUtil.getObjectId and NetworkUtil.getObjectId(combine))
                       or (combine.rootVehicle and NetworkUtil and NetworkUtil.getObjectId and NetworkUtil.getObjectId(combine.rootVehicle))
                       or combine.id
            if netId and type(netId) == "number" and netId > 0 then
                machineKey = string.format("%s_net%d", baseKey, netId)
            else
                local idPart = tostring(combine.rootNode or "0")
                machineKey = string.format("%s#%s", baseKey, idPart)
            end
        end
    end

    if spec and not machineKey:find("#%d+$") and not machineKey:find("_net%d+$") then
        spec.machineId = machineKey
    end
    return machineKey
end

---EN: Returns the isolated trip odometer for a specific combine
---UA: Повертає ізольований одометр сесії для конкретного комбайна
function RHM_HarvestTracker:getCombineTrip(farmId, combine)
    if not combine then return nil end
    local farm = self:getFarmData(farmId or (combine.getOwnerFarmId and combine:getOwnerFarmId()) or 1)
    local machineKey = RHM_HarvestTracker.getMachineKey(combine)
    if farm and farm.combineTrips and farm.combineTrips[machineKey] then
        local mTrip = farm.combineTrips[machineKey]
        if combine.spec_rhm_Combine then
            combine.spec_rhm_Combine.trip = mTrip
        end
        return mTrip
    end
    if combine.spec_rhm_Combine and combine.spec_rhm_Combine.trip then
        return combine.spec_rhm_Combine.trip
    end
    return nil
end

---Creates a clean default data structure for a farm
function RHM_HarvestTracker:createDefaultFarmData()
    return {
        currentTrip = {
            fieldId = 0,
            cropName = "UNKNOWN",
            fillTypeIndex = FillType.UNKNOWN,
            harvestedLiters = 0,
            harvestedMassKg = 0,
            harvestedAreaHa = 0,
            lostLiters = 0,
            lossMoney = 0,
            fuelUsedL = 0,
            reasons = {
                speed = 0,
                settings = 0,
                moisture = 0,
                wear = 0,
                slope = 0
            },
            sessionDuration = 0,
            avgSpeedSum = 0,
            avgSpeedCount = 0,
            avgLoadSum = 0,
            avgLoadCount = 0,
            qualityImpSum = 0,
            qualityCrkSum = 0,
            qualityVolL = 0,
            qualityWetExSum = 0,
            efficiencyRank = RHM_HarvestTracker.RANK_A,
            isActive = false,
            lastMachineKey = nil
        },
        combineTrips = {},
        fleetStats = {},
        yearlyStats = {},
        seasonHistory = {},
        fieldHeatmaps = {},
        fieldClusters = {},
        fieldClusterMembers = {},
        scannedFields = {},
        farmSettings = {
            aiSpeedLimiter = true,
            aiMaxLossPct = 2.0,
            volunteerCrops = true,
            autoResetOnFieldChange = true,
            autoResetMode = 1
        }
    }
end

---Returns the farm data table for the given farmId, initializing if necessary
function RHM_HarvestTracker:getFarmData(farmId)
    local spectatorId = FarmManager and FarmManager.SPECTATOR_FARM_ID
    local isMP = (g_currentMission ~= nil and g_currentMission.missionDynamicInfo ~= nil and g_currentMission.missionDynamicInfo.isMultiplayer == true)
    if isMP and (farmId == 0 or (spectatorId ~= nil and farmId == spectatorId)) then
        if self._spectatorDummyFarm == nil then
            self._spectatorDummyFarm = self:createDefaultFarmData()
        end
        return self._spectatorDummyFarm
    end
    if farmId == nil or farmId == 0 or (spectatorId ~= nil and farmId == spectatorId) then
        farmId = 1
    end
    if not self.farms[farmId] then
        self.farms[farmId] = self:createDefaultFarmData()
    end
    return self.farms[farmId]
end

---Calculates efficiency scorecard grade from total loss percentage
function RHM_HarvestTracker.calculateEfficiencyRank(lossPct)
    if lossPct == nil then return RHM_HarvestTracker.RANK_A end
    if lossPct < RHM_HarvestTracker.THRESHOLD_RANK_A then
        return RHM_HarvestTracker.RANK_A
    elseif lossPct < RHM_HarvestTracker.THRESHOLD_RANK_B then
        return RHM_HarvestTracker.RANK_B
    elseif lossPct < RHM_HarvestTracker.THRESHOLD_RANK_C then
        return RHM_HarvestTracker.RANK_C
    else
        return RHM_HarvestTracker.RANK_D
    end
end

---Determines the dominant root cause of loss based on accumulated volumes
function RHM_HarvestTracker.getDominantLossFactor(reasons)
    if not reasons then return "speed" end
    local maxVal = reasons.speed or 0
    local dominant = "speed"

    if (reasons.settings or 0) > maxVal then
        maxVal = reasons.settings
        dominant = "settings"
    end
    if (reasons.moisture or 0) > maxVal then
        maxVal = reasons.moisture
        dominant = "moisture"
    end
    if (reasons.wear or 0) > maxVal then
        maxVal = reasons.wear
        dominant = "wear"
    end
    if (reasons.slope or 0) > maxVal then
        maxVal = reasons.slope
        dominant = "slope"
    end

    return dominant
end

---EN: Resolves the effective master field ID for any merged/clustered field
---UA: Повертає майстер-номер поля для будь-якого об'єднаного в кластер контуру

local function insertOrMergeSeasonHistory(farm, record)
    farm.seasonHistory = farm.seasonHistory or {}
    local isUnnamed = (record.machineName == nil or record.machineName == "")
    if isUnnamed then
        local cUp = string.upper(tostring(record.cropName or ""))
        for _, existing in ipairs(farm.seasonHistory) do
            local exUnnamed = (existing.machineName == nil or existing.machineName == "")
            if exUnnamed and existing.year == record.year and existing.fieldId == record.fieldId
               and string.upper(tostring(existing.cropName or "")) == cUp
               and (existing.isContract == true) == (record.isContract == true) then
                existing.harvested = (existing.harvested or 0) + (record.harvested or 0)
                existing.harvestedMassKg = (existing.harvestedMassKg or 0) + (record.harvestedMassKg or 0)
                existing.lost = (existing.lost or 0) + (record.lost or 0)
                existing.lossMoney = (existing.lossMoney or 0) + (record.lossMoney or 0)
                existing.fuelUsed = (existing.fuelUsed or 0) + (record.fuelUsed or 0)
                existing.areaHa = (existing.areaHa or 0) + (record.areaHa or 0)
                existing.sessionDuration = (existing.sessionDuration or 0) + (record.sessionDuration or 0)
                existing.qualityImpSum = (existing.qualityImpSum or 0) + (record.qualityImpSum or 0)
                existing.qualityCrkSum = (existing.qualityCrkSum or 0) + (record.qualityCrkSum or 0)
                existing.qualityVolL = (existing.qualityVolL or 0) + (record.qualityVolL or 0)
                existing.qualityWetExSum = (existing.qualityWetExSum or 0) + (record.qualityWetExSum or 0)
                local bio = (existing.harvested or 0) + (existing.lost or 0)
                local lPct = (bio > 0) and (((existing.lost or 0) / bio) * 100.0) or 0
                existing.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(lPct)
                return
            end
        end
    end
    table.insert(farm.seasonHistory, 1, record)
    if #farm.seasonHistory > 50 then
        table.remove(farm.seasonHistory)
    end
end

function RHM_HarvestTracker.compactUnnamedSeasonHistory(history)
    if not history or #history <= 1 then
        return history
    end
    local mergedUnnamed = {}
    local compacted = {}
    for _, rec in ipairs(history) do
        local isUnnamed = (rec.machineName == nil or rec.machineName == "")
        if not isUnnamed then
            table.insert(compacted, rec)
        else
            local cUp = string.upper(tostring(rec.cropName or "UNKNOWN"))
            local key = string.format("%d_%d_%s_%s", rec.year or 1, rec.fieldId or 0, cUp, (rec.isContract == true) and "1" or "0")
            local ex = mergedUnnamed[key]
            if not ex then
                mergedUnnamed[key] = rec
                table.insert(compacted, rec)
            else
                ex.harvested = (ex.harvested or 0) + (rec.harvested or 0)
                ex.harvestedMassKg = (ex.harvestedMassKg or 0) + (rec.harvestedMassKg or 0)
                ex.lost = (ex.lost or 0) + (rec.lost or 0)
                ex.lossMoney = (ex.lossMoney or 0) + (rec.lossMoney or 0)
                ex.fuelUsed = (ex.fuelUsed or 0) + (rec.fuelUsed or 0)
                ex.areaHa = (ex.areaHa or 0) + (rec.areaHa or 0)
                ex.sessionDuration = (ex.sessionDuration or 0) + (rec.sessionDuration or 0)
                ex.qualityImpSum = (ex.qualityImpSum or 0) + (rec.qualityImpSum or 0)
                ex.qualityCrkSum = (ex.qualityCrkSum or 0) + (rec.qualityCrkSum or 0)
                ex.qualityVolL = (ex.qualityVolL or 0) + (rec.qualityVolL or 0)
                ex.qualityWetExSum = (ex.qualityWetExSum or 0) + (rec.qualityWetExSum or 0)
                local bio = (ex.harvested or 0) + (ex.lost or 0)
                local lPct = (bio > 0) and (((ex.lost or 0) / bio) * 100.0) or 0
                ex.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(lPct)
            end
        end
    end
    while #history > 0 do
        table.remove(history)
    end
    for _, rec in ipairs(compacted) do
        table.insert(history, rec)
    end
    return history
end

---@param fieldId number
---@param farmId number
---@return boolean|nil isOwned (true=farm owns it, false=NPC/contract/other farm, nil=unknown)

function RHM_HarvestTracker:onCombineHarvestTick(combine, farmId, liters, massKg, areaHa, fieldId, totalLossPct, lossReasons, speedKmh, loadRatio, dt, lostLitersParam)
    if not g_currentMission:getIsServer() then return end
    if liters <= 0 then return end

    local farm = self:getFarmData(farmId)
    local machineKey = RHM_HarvestTracker.getMachineKey(combine)
    local trip = farm.currentTrip

    -- Maintain per-machine trip record
    farm.combineTrips = farm.combineTrips or {}
    if not farm.combineTrips[machineKey] then
        if trip and (trip.harvestedLiters or 0) > 0 and (trip.lastMachineKey == nil or trip.lastMachineKey == machineKey) then
            farm.combineTrips[machineKey] = {
                fieldId = trip.fieldId or 0,
                isContract = trip.isContract or false,
                cropName = trip.cropName or "--",
                fillTypeIndex = trip.fillTypeIndex or FillType.UNKNOWN,
                harvestedAreaHa = trip.harvestedAreaHa or 0,
                harvestedLiters = trip.harvestedLiters or 0,
                harvestedMassKg = trip.harvestedMassKg or 0,
                lostLiters = trip.lostLiters or 0,
                lossMoney = trip.lossMoney or 0,
                fuelUsedL = trip.fuelUsedL or 0,
                sessionDuration = trip.sessionDuration or 0,
                avgSpeedSum = trip.avgSpeedSum or 0,
                avgSpeedCount = trip.avgSpeedCount or 0,
                avgLoadSum = trip.avgLoadSum or 0,
                avgLoadCount = trip.avgLoadCount or 0,
                efficiencyRank = trip.efficiencyRank or RHM_HarvestTracker.RANK_A,
                reasons = {
                    speed = trip.reasons and trip.reasons.speed or 0,
                    settings = trip.reasons and trip.reasons.settings or 0,
                    moisture = trip.reasons and trip.reasons.moisture or 0,
                    wear = trip.reasons and trip.reasons.wear or 0,
                    slope = trip.reasons and trip.reasons.slope or 0
                },
                isActive = true
            }
        else
            farm.combineTrips[machineKey] = {
                fieldId = 0,
                isContract = false,
                cropName = "--",
                fillTypeIndex = FillType.UNKNOWN,
                harvestedAreaHa = 0,
                harvestedLiters = 0,
                harvestedMassKg = 0,
                lostLiters = 0,
                lossMoney = 0,
                fuelUsedL = 0,
                sessionDuration = 0,
                avgSpeedSum = 0,
                avgSpeedCount = 0,
                avgLoadSum = 0,
                avgLoadCount = 0,
                efficiencyRank = RHM_HarvestTracker.RANK_A,
                reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                isActive = true
            }
        end
    end
    local mTrip = farm.combineTrips[machineKey]
    if mTrip and not mTrip.reasons then
        mTrip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
    end
    if trip and not trip.reasons then
        trip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
    end

    -- Check if player is currently in this combine (supports local singleplayer & remote Dedicated Server clients)
    local isPlayerInThisCombine = false
    if combine.getIsEntered and combine:getIsEntered() then
        isPlayerInThisCombine = true
    elseif combine.rootVehicle and combine.rootVehicle.getIsEntered and combine.rootVehicle:getIsEntered() then
        isPlayerInThisCombine = true
    elseif combine.spec_enterable and combine.spec_enterable.isEntered then
        isPlayerInThisCombine = true
    elseif combine.getIsControlled and combine:getIsControlled() then
        isPlayerInThisCombine = true
    elseif combine.rootVehicle and combine.rootVehicle.getIsControlled and combine.rootVehicle:getIsControlled() then
        isPlayerInThisCombine = true
    elseif combine.getControllerName and combine:getControllerName() ~= "" then
        isPlayerInThisCombine = true
    elseif combine.spec_enterable and (combine.spec_enterable.playerStyle ~= nil or (combine.spec_enterable.controllerFarmId and combine.spec_enterable.controllerFarmId ~= 0)) then
        isPlayerInThisCombine = true
    end

    -- If player is sitting in this combine, or no master machine set yet, or same machine, update farm.currentTrip
    local updateFarmTrip = isPlayerInThisCombine or (trip.lastMachineKey == nil) or (trip.lastMachineKey == machineKey)

    -- Auto-reset: Check for automatic field or crop transition for THIS specific combine
    local autoResetMode = 1
    if g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.autoResetTripMode then
        autoResetMode = g_realisticHarvestManager.settings.autoResetTripMode
    elseif farm.farmSettings and farm.farmSettings.autoResetMode ~= nil then
        autoResetMode = farm.farmSettings.autoResetMode
    elseif farm.farmSettings and farm.farmSettings.autoResetOnFieldChange == false then
        autoResetMode = 3
    end

    -- Targeted server BFS scan of the active field being harvested right now
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    local activeComp = nil
    if scanner ~= nil and scanner.onCombineActiveAt ~= nil then
        local scanWx, scanWz = nil, nil
        if rhm_Combine and rhm_Combine.getAllAttachedCutters then
            local cutters = rhm_Combine.getAllAttachedCutters(combine, combine.spec_rhm_Combine and combine.spec_rhm_Combine._attachedCuttersBuffer)
            if cutters then
                for cutter, _ in pairs(cutters) do
                    if cutter.rootNode and (not cutter.getIsTurnedOn or cutter:getIsTurnedOn()) then
                        local cx, _, cz = getWorldTranslation(cutter.rootNode)
                        scanWx, scanWz = cx, cz
                        break
                    end
                end
            end
        end
        if not scanWx and combine and combine.rootNode then
            local cx, _, cz = getWorldTranslation(combine.rootNode)
            scanWx, scanWz = cx, cz
        end
        if scanWx ~= nil and scanWz ~= nil then
            local curFillType = (combine.spec_rhm_Combine and combine.spec_rhm_Combine.lastFillType) or FillType.UNKNOWN
            local preContract = (fieldId > 0) and RHM_HarvestTracker.isContractField(fieldId, farmId) or false
            activeComp = scanner:onCombineActiveAt(farmId, scanWx, scanWz, curFillType, preContract, combine)
            if activeComp ~= nil and activeComp.masterFieldId ~= nil and activeComp.masterFieldId ~= 0 then
                fieldId = activeComp.masterFieldId
            end
        end
    end

    if activeComp == nil and fieldId > 0 and RHM_HarvestTracker.isGhostNonFieldId(fieldId, farmId) then
        fieldId = 0
    end

    if mTrip then
        local currentMaster = self:getMasterFieldId(farmId, mTrip.fieldId)
        local newMaster = (fieldId ~= 0) and self:getMasterFieldId(farmId, fieldId) or 0

        -- If candidate fieldId already belongs to the same cluster master as the active trip,
        -- harmonize fieldId immediately without triggering a false field change
        if currentMaster ~= 0 and newMaster ~= 0 and currentMaster == newMaster then
            fieldId = currentMaster
            mTrip.fieldId = currentMaster
            if updateFarmTrip then
                trip.fieldId = currentMaster
            end
        elseif fieldId > 0 and activeComp == nil and mTrip._rhmLastProactiveCheckField ~= fieldId then
            mTrip._rhmLastProactiveCheckField = fieldId
            newMaster = self:getMasterFieldId(farmId, fieldId)
        end

        local currentFillType = (combine.spec_rhm_Combine and combine.spec_rhm_Combine.lastFillType) or FillType.UNKNOWN
        local cropChanged = (currentFillType ~= FillType.UNKNOWN 
                            and mTrip.fillTypeIndex ~= FillType.UNKNOWN 
                            and mTrip.fillTypeIndex ~= currentFillType 
                            and (mTrip.harvestedLiters or 0) > 50)
        currentMaster = self:getMasterFieldId(farmId, mTrip.fieldId)
        newMaster = (fieldId ~= 0) and self:getMasterFieldId(farmId, fieldId) or 0
        local fieldChanged = (newMaster ~= 0 and currentMaster ~= 0 and currentMaster ~= newMaster and ((mTrip.harvestedLiters or 0) > 50 or (mTrip.harvestedAreaHa or 0) > 0.01))

        local shouldReset = false

        if autoResetMode == 1 then -- Mode 1: Smart (Merged fields protected via graph clustering)
            if cropChanged then
                shouldReset = true
                rhm_log(string.format("[RHM_HarvestTracker] Crop changed during operation -> archiving session for Field %d", currentMaster))
            elseif fieldChanged then
                -- Check if newMaster is physically connected / adjacent to currentMaster
                local isConnected = self:areFieldsPhysicallyConnected(farmId, currentMaster, newMaster, true)

                if isConnected then
                    -- Merged fields: Continuous harvesting across boundaries
                    -- Automatically cluster these fields and run transitive BFS expansion
                    self:clusterFields(farmId, currentMaster, newMaster)
                    self:discoverAndClusterMergedFields(farmId, currentMaster, combine)
                    local unifiedMaster = self:getMasterFieldId(farmId, currentMaster)
                    fieldId = unifiedMaster
                    mTrip.fieldId = unifiedMaster
                    if updateFarmTrip then
                        trip.fieldId = unifiedMaster
                    end
                    shouldReset = false
                    rhm_log(string.format("[RHM_HarvestTracker] Harvest crossed boundary: connected Field %d merged under Master Field %d", newMaster, unifiedMaster))
                else
                    -- Wait for active initial BFS scan of this field before concluding it is disconnected
                    if scanner ~= nil and scanner.serverJobs ~= nil and scanner.serverJobs[farmId] ~= nil then
                        shouldReset = false
                    else
                        -- Distinct, separate, unconnected field across the map!
                        -- Archive previous session and start fresh trip for the new field
                        shouldReset = true
                        rhm_log(string.format("[RHM_HarvestTracker] Field change to separate unconnected Field %d (Previous: %d) -> archiving session", newMaster, currentMaster))
                    end
                end
            else
                -- Same master or single field: harmonize field IDs to cluster master
                if currentMaster > 0 then
                    fieldId = currentMaster
                    mTrip.fieldId = currentMaster
                    if updateFarmTrip then
                        trip.fieldId = currentMaster
                    end
                end
            end
        elseif autoResetMode == 2 then -- Mode 2: Crop Change Only
            if cropChanged then
                shouldReset = true
            elseif fieldId ~= 0 and mTrip.fieldId ~= fieldId then
                mTrip.fieldId = fieldId
                if updateFarmTrip then
                    trip.fieldId = fieldId
                end
            end
        elseif autoResetMode == 3 then -- Mode 3: Disabled (Manual Only)
            if fieldId ~= 0 and mTrip.fieldId ~= fieldId then
                mTrip.fieldId = fieldId
                if updateFarmTrip then
                    trip.fieldId = fieldId
                end
            end
        end

        if shouldReset then
            local record = self:archiveAndResetCombineTrip(farmId, machineKey, combine)
            if g_currentMission:getIsServer() and g_server then
                g_server:broadcastEvent(RHM_HarvestResetTripEvent.new(farmId, combine, type(record) == "table" and record or nil, machineKey), nil, nil, nil)
            end
            mTrip = farm.combineTrips[machineKey]
            trip = farm.currentTrip
        end
    end

    if updateFarmTrip then
        trip.lastMachineKey = machineKey
    end

    local isContract = RHM_HarvestTracker.isContractField(fieldId, farmId)
    if fieldId ~= 0 then
        if updateFarmTrip then
            trip.fieldId = fieldId
            trip.isContract = isContract
        end
        mTrip.fieldId = fieldId
        mTrip.isContract = isContract
    end

    -- Update crop type (never record utility liquids like DIESEL/DEF/WATER as harvested crop)
    local fillTypeIndex = combine.spec_rhm_Combine and combine.spec_rhm_Combine.lastFillType or FillType.UNKNOWN
    if fillTypeIndex ~= FillType.UNKNOWN then
        local desc = g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
        if desc and desc.name and not RHM_HarvestTracker.isNonCropUtilityName(desc.name) then
            if updateFarmTrip then
                trip.fillTypeIndex = fillTypeIndex
                trip.cropName = desc.name
            end
            mTrip.fillTypeIndex = fillTypeIndex
            mTrip.cropName = desc.name
        end
    end

    -- Compute authentic physical diesel fuel consumption from vehicle engine
    local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(combine)) or combine
    local fuelThisTick = 0
    local fuelUnitIndex = RHM_HarvestTracker.getFuelFillUnitIndex(carrier)

    if carrier and fuelUnitIndex and carrier.getFillUnitFillLevel then
        local currentFuel = carrier:getFillUnitFillLevel(fuelUnitIndex) or 0
        local lastFuel = carrier._rhmLastHarvestFuel
        if lastFuel ~= nil and currentFuel >= 0 then
            local diff = lastFuel - currentFuel
            -- Positive drop within realistic operating range for harvest interval (0.0001 to 5.0 L)
            if diff > 0.0001 and diff < 5.0 then
                fuelThisTick = diff
                carrier._rhmLastHarvestFuel = currentFuel
            elseif diff < -0.1 then
                -- Tank refueled during field operation
                carrier._rhmLastHarvestFuel = currentFuel
            end
        else
            carrier._rhmLastHarvestFuel = currentFuel
        end
    elseif carrier and carrier.spec_motorized and carrier.spec_motorized.lastFuelUsage
        and carrier.spec_motorized.lastFuelUsage > 0
        and carrier.spec_motorized.lastFuelUsage <= 600.0 then
        -- Secondary fallback only if tank fillUnit level is unavailable (reject engine 1-liter flush spikes)
        fuelThisTick = (carrier.spec_motorized.lastFuelUsage / 3600000.0) * dt
    end

    -- Accumulate harvest throughput, fuel, and volume-weighted crop quality
    local cSpec = combine and combine.spec_rhm_Combine
    local lcQual = cSpec and cSpec.loadCalculator
    local hasQual = (liters > 0 and ((lcQual ~= nil and lcQual.hasQualitySupport == true) or (cSpec ~= nil and cSpec.data ~= nil and cSpec.data.hasQualitySupport == true)))
    local curImp = hasQual and ((lcQual ~= nil and lcQual.hasQualitySupport and lcQual.impurityPct) or (cSpec and cSpec.data and cSpec.data.impurityPct) or 0) or 0
    local curCrk = hasQual and ((lcQual ~= nil and lcQual.hasQualitySupport and lcQual.crackedPct) or (cSpec and cSpec.data and cSpec.data.crackedPct) or 0) or 0
    local curWetEx = 0
    if hasQual then
        local mTypeQ = (cSpec and ((cSpec.combineMemory and cSpec.combineMemory.machineType) or cSpec.machineType)) or "grain"
        local isRootQ = (mTypeQ == "root") or ((cSpec and cSpec.data and cSpec.data.moistureMode) == "soil")
        local hasExtMoist = (RHM_MoistureAdapter and RHM_MoistureAdapter.hasExternalPricingProvider
            and RHM_MoistureAdapter.hasExternalPricingProvider()) or false
        local isMoistOn = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)
        if not (isRootQ or hasExtMoist or not isMoistOn) then
            local curM = (lcQual and lcQual.currentMoisture) or (cSpec and cSpec.data and cSpec.data.moisture) or 0
            local curLim = (lcQual and lcQual.currentMoistureLimit) or (cSpec and cSpec.data and cSpec.data.moistureLimit) or 14.5
            if curM > 0.1 and curM > curLim then
                curWetEx = curM - curLim
            end
        end
    end

    if updateFarmTrip then
        trip.harvestedLiters = trip.harvestedLiters + liters
        trip.harvestedMassKg = trip.harvestedMassKg + massKg
        trip.harvestedAreaHa = trip.harvestedAreaHa + areaHa
        trip.fuelUsedL = (trip.fuelUsedL or 0) + fuelThisTick
        trip.sessionDuration = trip.sessionDuration + (dt * 0.001)
        trip.isActive = true
        if hasQual then
            trip.qualityImpSum = (trip.qualityImpSum or 0) + curImp * liters
            trip.qualityCrkSum = (trip.qualityCrkSum or 0) + curCrk * liters
            trip.qualityVolL = (trip.qualityVolL or 0) + liters
            trip.qualityWetExSum = (trip.qualityWetExSum or 0) + curWetEx * liters
        end
    end

    mTrip.harvestedLiters = mTrip.harvestedLiters + liters
    mTrip.harvestedMassKg = mTrip.harvestedMassKg + massKg
    mTrip.harvestedAreaHa = mTrip.harvestedAreaHa + areaHa
    mTrip.fuelUsedL = (mTrip.fuelUsedL or 0) + fuelThisTick
    mTrip.sessionDuration = mTrip.sessionDuration + (dt * 0.001)
    mTrip.isActive = true
    if hasQual then
        mTrip.qualityImpSum = (mTrip.qualityImpSum or 0) + curImp * liters
        mTrip.qualityCrkSum = (mTrip.qualityCrkSum or 0) + curCrk * liters
        mTrip.qualityVolL = (mTrip.qualityVolL or 0) + liters
        mTrip.qualityWetExSum = (mTrip.qualityWetExSum or 0) + curWetEx * liters
    end

    if combine and combine.spec_rhm_Combine then
        combine.spec_rhm_Combine.trip = mTrip
        if rhm_Combine and rhm_Combine.raiseDataDirty then
            rhm_Combine.raiseDataDirty(combine)
        end
    end

    -- Calculate physical loss liters
    local wearLossPct = (lossReasons and lossReasons.wearPct) or 0
    local physicalLossPct = math.max(0, totalLossPct - wearLossPct)
    local lostLiters = lostLitersParam or (liters * (physicalLossPct / 100.0))
    if updateFarmTrip then
        trip.lostLiters = trip.lostLiters + lostLiters
    end
    mTrip.lostLiters = mTrip.lostLiters + lostLiters

    -- Calculate financial loss value using economy manager price
    local pricePerLiter = 0.35 -- standard baseline fallback
    if g_currentMission and g_currentMission.economyManager and fillTypeIndex ~= FillType.UNKNOWN then
        if g_currentMission.economyManager.getPricePerLiter then
            pricePerLiter = g_currentMission.economyManager:getPricePerLiter(fillTypeIndex) or pricePerLiter
        elseif g_currentMission.economyManager.getCostPerLiter then
            pricePerLiter = g_currentMission.economyManager:getCostPerLiter(fillTypeIndex) or pricePerLiter
        end
    end
    if pricePerLiter <= 0 and fillTypeIndex ~= FillType.UNKNOWN then
        local ft = g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
        if ft and ft.pricePerLiter and ft.pricePerLiter > 0 then
            pricePerLiter = ft.pricePerLiter
        end
    end
    local lossMoneyThisTick = (lostLiters * pricePerLiter)
    if updateFarmTrip then
        trip.lossMoney = trip.lossMoney + lossMoneyThisTick
    end
    mTrip.lossMoney = mTrip.lossMoney + lossMoneyThisTick

    -- Partition loss reasons proportionally (including calibration/settings)
    if lossReasons and lostLiters > 0 then
        if mTrip and not mTrip.reasons then
            mTrip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
        end
        if updateFarmTrip and trip and not trip.reasons then
            trip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
        end
        local sumPcts = (lossReasons.speedPct or 0) + (lossReasons.settingsPct or 0) + (lossReasons.moisturePct or 0) + (lossReasons.wearPct or 0) + (lossReasons.slopePct or 0)
        if sumPcts > 0.001 then
            local spdAdd = lostLiters * ((lossReasons.speedPct or 0) / sumPcts)
            local setAdd = lostLiters * ((lossReasons.settingsPct or 0) / sumPcts)
            local mstAdd = lostLiters * ((lossReasons.moisturePct or 0) / sumPcts)
            local wearAdd = lostLiters * ((lossReasons.wearPct or 0) / sumPcts)
            local slpAdd = lostLiters * ((lossReasons.slopePct or 0) / sumPcts)

            if updateFarmTrip then
                trip.reasons.speed = (trip.reasons.speed or 0) + spdAdd
                trip.reasons.settings = (trip.reasons.settings or 0) + setAdd
                trip.reasons.moisture = (trip.reasons.moisture or 0) + mstAdd
                trip.reasons.wear = (trip.reasons.wear or 0) + wearAdd
                trip.reasons.slope = (trip.reasons.slope or 0) + slpAdd
            end

            mTrip.reasons.speed = (mTrip.reasons.speed or 0) + spdAdd
            mTrip.reasons.settings = (mTrip.reasons.settings or 0) + setAdd
            mTrip.reasons.moisture = (mTrip.reasons.moisture or 0) + mstAdd
            mTrip.reasons.wear = (mTrip.reasons.wear or 0) + wearAdd
            mTrip.reasons.slope = (mTrip.reasons.slope or 0) + slpAdd
        else
            if updateFarmTrip then
                trip.reasons.speed = (trip.reasons.speed or 0) + lostLiters
            end
            mTrip.reasons.speed = (mTrip.reasons.speed or 0) + lostLiters
        end
    end

    -- Rolling averages for speed and load
    if speedKmh and speedKmh > 0.5 then
        if updateFarmTrip then
            trip.avgSpeedSum = trip.avgSpeedSum + speedKmh
            trip.avgSpeedCount = trip.avgSpeedCount + 1
        end
        mTrip.avgSpeedSum = mTrip.avgSpeedSum + speedKmh
        mTrip.avgSpeedCount = mTrip.avgSpeedCount + 1
    end
    if loadRatio and loadRatio > 0.05 then
        if updateFarmTrip then
            trip.avgLoadSum = trip.avgLoadSum + loadRatio
            trip.avgLoadCount = trip.avgLoadCount + 1
        end
        mTrip.avgLoadSum = mTrip.avgLoadSum + loadRatio
        mTrip.avgLoadCount = mTrip.avgLoadCount + 1
    end

    -- Update overall trip efficiency rank
    if updateFarmTrip then
        local totalBioVolume = trip.harvestedLiters + trip.lostLiters
        local overallLossPct = (totalBioVolume > 0) and ((trip.lostLiters / totalBioVolume) * 100.0) or 0
        trip.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(overallLossPct)
    end

    local mTotalBio = mTrip.harvestedLiters + mTrip.lostLiters
    local mLossPct = (mTotalBio > 0) and ((mTrip.lostLiters / mTotalBio) * 100.0) or 0
    mTrip.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(mLossPct)

    -- Mirror to combine instance directly if RHM-hooked
    if combine.spec_rhm_Combine then
        combine.spec_rhm_Combine.trip = mTrip
    end

    -- Update fleet statistics for this combine
    local isMission, isLeased = RHM_HarvestTracker.getVehicleRentalState(combine)
    local rawName = (combine.getFullName and combine:getFullName()) or (combine.getName and combine:getName()) or "Harvester"
    local cleanName = RHM_HarvestTracker.stripHelperSuffix(rawName)
    local machineKey = RHM_HarvestTracker.getMachineKey(combine)
    if not farm.fleetStats[machineKey] then
        farm.fleetStats[machineKey] = {
            name = cleanName,
            workSeconds = 0,
            totalHarvested = 0,
            totalLost = 0,
            isMission = isMission,
            isLeased = isLeased
        }
    end
    local fleetEntry = farm.fleetStats[machineKey]
    fleetEntry.name = cleanName
    if isMission then fleetEntry.isMission = true end
    if isLeased then fleetEntry.isLeased = true end
    fleetEntry.workSeconds = fleetEntry.workSeconds + (dt * 0.001)
    fleetEntry.totalHarvested = fleetEntry.totalHarvested + liters
    fleetEntry.totalLost = fleetEntry.totalLost + lostLiters

    -- Year-by-Year Season Aggregation (continuous tracking across game years)
    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end
    farm.yearlyStats = farm.yearlyStats or {}
    if not farm.yearlyStats[currentYear] then
        farm.yearlyStats[currentYear] = {
            year = currentYear,
            harvestedLiters = 0,
            harvestedMassKg = 0,
            harvestedAreaHa = 0,
            lostLiters = 0,
            lossMoney = 0,
            fuelUsedL = 0,
            sessionDuration = 0,
            avgSpeedSum = 0,
            avgSpeedCount = 0,
            avgLoadSum = 0,
            avgLoadCount = 0,
            fieldOperations = 0,
            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
            cropVolumes = {}
        }
    end
    local yStat = farm.yearlyStats[currentYear]
    yStat.harvestedLiters = yStat.harvestedLiters + liters
    yStat.harvestedMassKg = yStat.harvestedMassKg + massKg
    yStat.harvestedAreaHa = yStat.harvestedAreaHa + areaHa
    yStat.fuelUsedL = (yStat.fuelUsedL or 0) + fuelThisTick
    yStat.sessionDuration = yStat.sessionDuration + (dt * 0.001)
    yStat.lostLiters = yStat.lostLiters + lostLiters
    yStat.lossMoney = yStat.lossMoney + lossMoneyThisTick
    if hasQual then
        yStat.qualityImpSum = (yStat.qualityImpSum or 0) + curImp * liters
        yStat.qualityCrkSum = (yStat.qualityCrkSum or 0) + curCrk * liters
        yStat.qualityVolL = (yStat.qualityVolL or 0) + liters
        yStat.qualityWetExSum = (yStat.qualityWetExSum or 0) + curWetEx * liters
    end

    if speedKmh and speedKmh > 0.5 then
        yStat.avgSpeedSum = yStat.avgSpeedSum + speedKmh
        yStat.avgSpeedCount = yStat.avgSpeedCount + 1
    end
    if loadRatio and loadRatio > 0.05 then
        yStat.avgLoadSum = yStat.avgLoadSum + loadRatio
        yStat.avgLoadCount = yStat.avgLoadCount + 1
    end

    if lossReasons and lostLiters > 0 then
        local sumPcts = (lossReasons.speedPct or 0) + (lossReasons.settingsPct or 0) + (lossReasons.moisturePct or 0) + (lossReasons.wearPct or 0) + (lossReasons.slopePct or 0)
        if sumPcts > 0.001 then
            yStat.reasons.speed = (yStat.reasons.speed or 0) + (lostLiters * ((lossReasons.speedPct or 0) / sumPcts))
            yStat.reasons.settings = (yStat.reasons.settings or 0) + (lostLiters * ((lossReasons.settingsPct or 0) / sumPcts))
            yStat.reasons.moisture = (yStat.reasons.moisture or 0) + (lostLiters * ((lossReasons.moisturePct or 0) / sumPcts))
            yStat.reasons.wear = (yStat.reasons.wear or 0) + (lostLiters * ((lossReasons.wearPct or 0) / sumPcts))
            yStat.reasons.slope = (yStat.reasons.slope or 0) + (lostLiters * ((lossReasons.slopePct or 0) / sumPcts))
        else
            yStat.reasons.speed = (yStat.reasons.speed or 0) + lostLiters
        end
    end

    local mCrop = mTrip and mTrip.cropName
    local tCrop = trip and trip.cropName
    local activeCropName = (mCrop and mCrop ~= "" and mCrop ~= "--" and mCrop ~= "UNKNOWN" and mCrop)
        or (tCrop and tCrop ~= "" and tCrop ~= "--" and tCrop ~= "UNKNOWN" and tCrop)
        or mCrop or tCrop
    if activeCropName and activeCropName ~= "UNKNOWN" and activeCropName ~= "--" and activeCropName ~= ""
        and not RHM_HarvestTracker.isNonCropUtilityName(activeCropName) then
        yStat.cropVolumes = yStat.cropVolumes or {}
        yStat.cropVolumes[activeCropName] = (yStat.cropVolumes[activeCropName] or 0) + liters
    end

    -- Field-by-Field Farm Statistics Accumulation (parallel primary crop + strawStats)
    if fieldId ~= 0 then
        local isStrawTick = RHM_HarvestTracker.isStrawCropName(activeCropName)
        farm.fieldStats = farm.fieldStats or {}
        if not farm.fieldStats[fieldId] then
            farm.fieldStats[fieldId] = {
                fieldId = fieldId,
                harvestedLiters = 0,
                harvestedMassKg = 0,
                harvestedAreaHa = 0,
                lostLiters = 0,
                lossMoney = 0,
                fuelUsedL = 0,
                sessionDuration = 0,
                avgSpeedSum = 0,
                avgSpeedCount = 0,
                avgLoadSum = 0,
                avgLoadCount = 0,
                isContract = isContract,
                lastCrop = (not isStrawTick and activeCropName) or "--",
                lastCropName = (not isStrawTick and activeCropName) or "--",
                operationsCount = 0,
                lastYear = currentYear,
                reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                cropVolumes = {},
                strawStats = nil
            }
        else
            local fStat = farm.fieldStats[fieldId]
            local prevCrop = fStat.lastCrop or fStat.lastCropName or "--"
            local prevYear = fStat.lastYear or currentYear
            local isNewYear = (currentYear > prevYear)

            if isNewYear then
                if (fStat.harvestedAreaHa or 0) >= 0.04 or (fStat.harvestedLiters or 0) >= 250 then
                    local totalBio = (fStat.harvestedLiters or 0) + (fStat.lostLiters or 0)
                    local lossPct = (totalBio > 0) and (((fStat.lostLiters or 0) / totalBio) * 100.0) or 0
                    insertOrMergeSeasonHistory(farm, {
                        year = prevYear,
                        fieldId = fieldId,
                        isContract = (fStat.isContract == true) or isContract,
                        cropName = prevCrop,
                        harvested = fStat.harvestedLiters or 0,
                        harvestedMassKg = fStat.harvestedMassKg or 0,
                        lost = fStat.lostLiters or 0,
                        lossMoney = fStat.lossMoney or 0,
                        fuelUsed = fStat.fuelUsedL or 0,
                        sessionDuration = fStat.sessionDuration or 0,
                        areaHa = fStat.harvestedAreaHa or 0,
                        qualityImpSum = fStat.qualityImpSum or 0,
                        qualityCrkSum = fStat.qualityCrkSum or 0,
                        qualityVolL = fStat.qualityVolL or 0,
                        qualityWetExSum = fStat.qualityWetExSum or 0,
                        efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(lossPct),
                        dominantReason = RHM_HarvestTracker.getDominantLossFactor(fStat.reasons),
                        timestamp = (getDate and getDate("%Y-%m-%d %H:%M:%S")) or (g_currentMission and g_currentMission.time) or 0
                    })
                    self:getPendingFarmSync(farmId).seasonHistory = farm.seasonHistory
                end
                if fStat.strawStats and ((fStat.strawStats.harvestedAreaHa or 0) >= 0.04 or (fStat.strawStats.harvestedLiters or 0) >= 250) then
                    local ss = fStat.strawStats
                    local sBio = (ss.harvestedLiters or 0) + (ss.lostLiters or 0)
                    local sLossPct = (sBio > 0) and (((ss.lostLiters or 0) / sBio) * 100.0) or 0
                    insertOrMergeSeasonHistory(farm, {
                        year = prevYear,
                        fieldId = fieldId,
                        isContract = (fStat.isContract == true) or isContract,
                        cropName = "STRAW",
                        harvested = ss.harvestedLiters or 0,
                        harvestedMassKg = ss.harvestedMassKg or 0,
                        lost = ss.lostLiters or 0,
                        lossMoney = ss.lossMoney or 0,
                        fuelUsed = ss.fuelUsedL or 0,
                        sessionDuration = ss.sessionDuration or 0,
                        areaHa = ss.harvestedAreaHa or 0,
                        efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(sLossPct),
                        dominantReason = "speed",
                        timestamp = (getDate and getDate("%Y-%m-%d %H:%M:%S")) or (g_currentMission and g_currentMission.time) or 0
                    })
                    self:getPendingFarmSync(farmId).seasonHistory = farm.seasonHistory
                end
                fStat.harvestedLiters = 0
                fStat.harvestedMassKg = 0
                fStat.harvestedAreaHa = 0
                fStat.lostLiters = 0
                fStat.lossMoney = 0
                fStat.fuelUsedL = 0
                fStat.sessionDuration = 0
                fStat._lastDurationTimeMs = nil
                fStat.avgSpeedSum = 0
                fStat.avgSpeedCount = 0
                fStat.avgLoadSum = 0
                fStat.avgLoadCount = 0
                fStat.qualityImpSum = 0
                fStat.qualityCrkSum = 0
                fStat.qualityVolL = 0
                fStat.qualityWetExSum = 0
                fStat.isContract = isContract
                fStat.lastCrop = (not isStrawTick and activeCropName) or "--"
                fStat.lastCropName = fStat.lastCrop
                fStat.operationsCount = 0
                fStat.lastYear = currentYear
                fStat.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                fStat.cropVolumes = {}
                fStat.strawStats = nil
            elseif not isStrawTick then
                if RHM_HarvestTracker.isStrawCropName(prevCrop) then
                    -- Migrate legacy straw-only fStat into fStat.strawStats without overwriting grain crop
                    if (fStat.harvestedAreaHa or 0) > 0 or (fStat.harvestedLiters or 0) > 0 then
                        fStat.strawStats = fStat.strawStats or {
                            harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
                            lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0, operationsCount = 0
                        }
                        local ss = fStat.strawStats
                        ss.harvestedLiters = ss.harvestedLiters + (fStat.harvestedLiters or 0)
                        ss.harvestedMassKg = ss.harvestedMassKg + (fStat.harvestedMassKg or 0)
                        ss.harvestedAreaHa = ss.harvestedAreaHa + (fStat.harvestedAreaHa or 0)
                        ss.lostLiters = ss.lostLiters + (fStat.lostLiters or 0)
                        ss.lossMoney = ss.lossMoney + (fStat.lossMoney or 0)
                        ss.fuelUsedL = ss.fuelUsedL + (fStat.fuelUsedL or 0)
                        ss.sessionDuration = ss.sessionDuration + (fStat.sessionDuration or 0)
                        ss.operationsCount = ss.operationsCount + math.max(1, fStat.operationsCount or 1)
                    end
                    fStat.harvestedLiters = 0
                    fStat.harvestedMassKg = 0
                    fStat.harvestedAreaHa = 0
                    fStat.lostLiters = 0
                    fStat.lossMoney = 0
                    fStat.fuelUsedL = 0
                    fStat.sessionDuration = 0
                    fStat._lastDurationTimeMs = nil
                    fStat.qualityImpSum = 0
                    fStat.qualityCrkSum = 0
                    fStat.qualityVolL = 0
                    fStat.qualityWetExSum = 0
                    fStat.lastCrop = activeCropName or "--"
                    fStat.lastCropName = fStat.lastCrop
                    fStat.operationsCount = 0
                    fStat.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                    fStat.cropVolumes = {}
                else
                    local isNewCrop = (prevCrop ~= "--" and prevCrop ~= "UNKNOWN"
                        and activeCropName and activeCropName ~= "--" and activeCropName ~= "UNKNOWN" and prevCrop ~= activeCropName)
                    if isNewCrop then
                        local namedArchivedL = 0
                        local prevCropUp = string.upper(tostring(prevCrop))
                        local masterCheckFid = (fieldId > 0 and self.getMasterFieldId and self:getMasterFieldId(farmId, fieldId)) or fieldId
                        for _, histRec in ipairs(farm.seasonHistory or {}) do
                            if histRec.year == prevYear
                                and histRec.machineName ~= nil and histRec.machineName ~= ""
                                and string.upper(tostring(histRec.cropName or "")) == prevCropUp
                                and (histRec.isContract == true) == ((fStat.isContract == true) or isContract) then
                                local hMaster = (histRec.fieldId and histRec.fieldId > 0 and self.getMasterFieldId and self:getMasterFieldId(farmId, histRec.fieldId)) or (histRec.fieldId or 0)
                                if hMaster == masterCheckFid then
                                    namedArchivedL = namedArchivedL + (histRec.harvested or 0)
                                end
                            end
                        end
                        local shouldArchiveFStat = ((fStat.harvestedAreaHa or 0) >= 0.04 or (fStat.harvestedLiters or 0) >= 250)
                            and ((fStat.harvestedLiters or 0) > (namedArchivedL + 250))
                        if shouldArchiveFStat then
                            local totalBio = (fStat.harvestedLiters or 0) + (fStat.lostLiters or 0)
                            local lossPct = (totalBio > 0) and (((fStat.lostLiters or 0) / totalBio) * 100.0) or 0
                            insertOrMergeSeasonHistory(farm, {
                                year = prevYear,
                                fieldId = fieldId,
                                isContract = (fStat.isContract == true) or isContract,
                                cropName = prevCrop,
                                harvested = fStat.harvestedLiters or 0,
                                harvestedMassKg = fStat.harvestedMassKg or 0,
                                lost = fStat.lostLiters or 0,
                                lossMoney = fStat.lossMoney or 0,
                                fuelUsed = fStat.fuelUsedL or 0,
                                sessionDuration = fStat.sessionDuration or 0,
                                areaHa = fStat.harvestedAreaHa or 0,
                                qualityImpSum = fStat.qualityImpSum or 0,
                                qualityCrkSum = fStat.qualityCrkSum or 0,
                                qualityVolL = fStat.qualityVolL or 0,
                                qualityWetExSum = fStat.qualityWetExSum or 0,
                                efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(lossPct),
                                dominantReason = RHM_HarvestTracker.getDominantLossFactor(fStat.reasons),
                                timestamp = (getDate and getDate("%Y-%m-%d %H:%M:%S")) or (g_currentMission and g_currentMission.time) or 0
                            })
                            self:getPendingFarmSync(farmId).seasonHistory = farm.seasonHistory
                        end
                        fStat.harvestedLiters = 0
                        fStat.harvestedMassKg = 0
                        fStat.harvestedAreaHa = 0
                        fStat.lostLiters = 0
                        fStat.lossMoney = 0
                        fStat.fuelUsedL = 0
                        fStat.sessionDuration = 0
                        fStat._lastDurationTimeMs = nil
                        fStat.avgSpeedSum = 0
                        fStat.avgSpeedCount = 0
                        fStat.avgLoadSum = 0
                        fStat.avgLoadCount = 0
                        fStat.qualityImpSum = 0
                        fStat.qualityCrkSum = 0
                        fStat.qualityVolL = 0
                        fStat.qualityWetExSum = 0
                        fStat.isContract = isContract
                        fStat.lastCrop = activeCropName or "--"
                        fStat.lastCropName = fStat.lastCrop
                        fStat.operationsCount = 0
                        fStat.lastYear = currentYear
                        fStat.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                        fStat.cropVolumes = {}
                    end
                end
            end
        end

        local fStat = farm.fieldStats[fieldId]
        local dtMs = math.max(0, dt or 0)
        local nowMs = g_time or 0
        fStat.isContract = (fStat.isContract == true) or isContract
        fStat.lastYear = currentYear

        if isStrawTick then
            fStat.strawStats = fStat.strawStats or {
                harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
                lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0, operationsCount = 0
            }
            local ss = fStat.strawStats
            ss.harvestedLiters = (ss.harvestedLiters or 0) + liters
            ss.harvestedMassKg = (ss.harvestedMassKg or 0) + massKg
            ss.harvestedAreaHa = (ss.harvestedAreaHa or 0) + areaHa
            ss.fuelUsedL = (ss.fuelUsedL or 0) + fuelThisTick
            local strawDtMs = dtMs
            if nowMs > 0 then
                local lastMs = ss._lastDurationTimeMs
                if lastMs ~= nil and nowMs >= lastMs then
                    strawDtMs = math.min(dtMs, nowMs - lastMs)
                end
                if lastMs == nil or nowMs > lastMs then
                    ss._lastDurationTimeMs = nowMs
                end
            end
            ss.sessionDuration = (ss.sessionDuration or 0) + (strawDtMs * 0.001)
            ss.lostLiters = (ss.lostLiters or 0) + lostLiters
            ss.lossMoney = (ss.lossMoney or 0) + lossMoneyThisTick
        else
            fStat.harvestedLiters = (fStat.harvestedLiters or 0) + liters
            fStat.harvestedMassKg = (fStat.harvestedMassKg or 0) + massKg
            fStat.harvestedAreaHa = (fStat.harvestedAreaHa or 0) + areaHa
            fStat.fuelUsedL = (fStat.fuelUsedL or 0) + fuelThisTick
            local fieldDtMs = dtMs
            if nowMs > 0 then
                local lastMs = fStat._lastDurationTimeMs
                if lastMs ~= nil and nowMs >= lastMs then
                    fieldDtMs = math.min(dtMs, nowMs - lastMs)
                end
                if lastMs == nil or nowMs > lastMs then
                    fStat._lastDurationTimeMs = nowMs
                end
            end
            fStat.sessionDuration = (fStat.sessionDuration or 0) + (fieldDtMs * 0.001)
            fStat.lostLiters = (fStat.lostLiters or 0) + lostLiters
            fStat.lossMoney = (fStat.lossMoney or 0) + lossMoneyThisTick
            if hasQual then
                fStat.qualityImpSum = (fStat.qualityImpSum or 0) + curImp * liters
                fStat.qualityCrkSum = (fStat.qualityCrkSum or 0) + curCrk * liters
                fStat.qualityVolL = (fStat.qualityVolL or 0) + liters
                fStat.qualityWetExSum = (fStat.qualityWetExSum or 0) + curWetEx * liters
            end
            fStat.reasons = fStat.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
            if lossReasons and lostLiters > 0 then
                local sumPcts = (lossReasons.speedPct or 0) + (lossReasons.settingsPct or 0)
                    + (lossReasons.moisturePct or 0) + (lossReasons.wearPct or 0) + (lossReasons.slopePct or 0)
                if sumPcts > 0.001 then
                    fStat.reasons.speed = (fStat.reasons.speed or 0) + (lostLiters * ((lossReasons.speedPct or 0) / sumPcts))
                    fStat.reasons.settings = (fStat.reasons.settings or 0) + (lostLiters * ((lossReasons.settingsPct or 0) / sumPcts))
                    fStat.reasons.moisture = (fStat.reasons.moisture or 0) + (lostLiters * ((lossReasons.moisturePct or 0) / sumPcts))
                    fStat.reasons.wear = (fStat.reasons.wear or 0) + (lostLiters * ((lossReasons.wearPct or 0) / sumPcts))
                    fStat.reasons.slope = (fStat.reasons.slope or 0) + (lostLiters * ((lossReasons.slopePct or 0) / sumPcts))
                else
                    fStat.reasons.speed = (fStat.reasons.speed or 0) + lostLiters
                end
            end
            if activeCropName and activeCropName ~= "UNKNOWN" and activeCropName ~= "--" and activeCropName ~= ""
                and not RHM_HarvestTracker.isNonCropUtilityName(activeCropName) then
                fStat.lastCrop = activeCropName
                fStat.lastCropName = activeCropName
                fStat.cropVolumes = fStat.cropVolumes or {}
                fStat.cropVolumes[activeCropName] = (fStat.cropVolumes[activeCropName] or 0) + liters
            end
            if speedKmh and speedKmh > 0.5 then
                fStat.avgSpeedSum = (fStat.avgSpeedSum or 0) + speedKmh
                fStat.avgSpeedCount = (fStat.avgSpeedCount or 0) + 1
            end
            if loadRatio and loadRatio > 0.05 then
                fStat.avgLoadSum = (fStat.avgLoadSum or 0) + loadRatio
                fStat.avgLoadCount = (fStat.avgLoadCount or 0) + 1
            end
        end
    end

    -- Precision Telemetry Sampling for Yield & Loss Map (O(1) ring buffer per field)
    if fieldId > 0 and combine.rootNode then
        farm.fieldHeatmaps = farm.fieldHeatmaps or {}
        farm.fieldHeatmaps[fieldId] = farm.fieldHeatmaps[fieldId] or { points = {}, head = 1, maxPoints = 800, sampleTimer = 0 }
        local hm = farm.fieldHeatmaps[fieldId]
        hm.sampleTimer = (hm.sampleTimer or 0) + dt
        if hm.sampleTimer >= 1500 then
            hm.sampleTimer = 0
            local wx, _, wz = getWorldTranslation(combine.rootNode)
            local yld = (combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator and combine.spec_rhm_Combine.loadCalculator.currentYield) or 0
            hm.points[hm.head] = {
                x = math.floor(wx * 10) * 0.1,
                z = math.floor(wz * 10) * 0.1,
                yield = math.floor(yld * 10) * 0.1,
                loss = math.floor(totalLossPct * 10) * 0.1
            }
            hm.head = (hm.head % (hm.maxPoints or 800)) + 1
        end
    end

    local pending = self:getPendingFarmSync(farmId)
    pending.combineTrips[machineKey] = mTrip
    pending.fleetStats[machineKey] = fleetEntry
    pending.yearlyStats[currentYear] = yStat
    if fieldId ~= 0 then pending.fieldStats[fieldId] = farm.fieldStats[fieldId] end
    if updateFarmTrip then pending.currentTrip = trip end
end

-- Fleet cleanup must also run on dedicated servers, which have no Fleet menu.

function RHM_HarvestTracker:archiveTripToHistory(farmId)
    local farm = self:getFarmData(farmId)
    local trip = farm.currentTrip
    local record = nil

    local isGhostTrip = (trip.fieldId ~= nil and trip.fieldId > 0 and not trip.isContract and RHM_HarvestTracker.isGhostNonFieldId(trip.fieldId, farmId))
    if not isGhostTrip and ((trip.harvestedLiters or 0) >= 250 or (trip.harvestedAreaHa or 0) >= 0.04) then
        local currentYear = 1
        if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
            currentYear = g_currentMission.environment.currentYear
        end

        farm.yearlyStats = farm.yearlyStats or {}
        if not farm.yearlyStats[currentYear] then
            farm.yearlyStats[currentYear] = {
                year = currentYear,
                harvestedLiters = 0,
                harvestedMassKg = 0,
                harvestedAreaHa = 0,
                lostLiters = 0,
                lossMoney = 0,
                fuelUsedL = 0,
                sessionDuration = 0,
                avgSpeedSum = 0,
                avgSpeedCount = 0,
                avgLoadSum = 0,
                avgLoadCount = 0,
                fieldOperations = 0,
                reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                cropVolumes = {}
            }
        end
        farm.yearlyStats[currentYear].fieldOperations = (farm.yearlyStats[currentYear].fieldOperations or 0) + 1

        local totalBio = trip.harvestedLiters + trip.lostLiters
        local lossPct = (totalBio > 0) and ((trip.lostLiters / totalBio) * 100.0) or 0

        local fStat = trip.fieldId and trip.fieldId > 0 and farm.fieldStats and farm.fieldStats[trip.fieldId]
        local actualYear = (fStat and fStat.lastYear) or currentYear

        record = {
            year = actualYear,
            fieldId = trip.fieldId,
            isContract = (trip.isContract == true),
            cropName = trip.cropName,
            harvested = trip.harvestedLiters,
            harvestedMassKg = trip.harvestedMassKg or 0,
            lost = trip.lostLiters,
            lossMoney = trip.lossMoney,
            fuelUsed = trip.fuelUsedL or 0,
            sessionDuration = trip.sessionDuration or 0,
            areaHa = trip.harvestedAreaHa,
            qualityImpSum = trip.qualityImpSum or 0,
            qualityCrkSum = trip.qualityCrkSum or 0,
            qualityVolL = trip.qualityVolL or 0,
            qualityWetExSum = trip.qualityWetExSum or 0,
            efficiencyRank = trip.efficiencyRank,
            dominantReason = RHM_HarvestTracker.getDominantLossFactor(trip.reasons),
            timestamp = (getDate and getDate("%Y-%m-%d %H:%M:%S")) or (g_currentMission and g_currentMission.time) or 0
        }
        insertOrMergeSeasonHistory(farm, record)
    end

    -- Reset trip odometer
    farm.currentTrip = {
        fieldId = trip.fieldId,
        cropName = trip.cropName,
        fillTypeIndex = trip.fillTypeIndex,
        harvestedLiters = 0,
        harvestedMassKg = 0,
        harvestedAreaHa = 0,
        lostLiters = 0,
        lossMoney = 0,
        fuelUsedL = 0,
        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
        sessionDuration = 0,
        avgSpeedSum = 0,
        avgSpeedCount = 0,
        avgLoadSum = 0,
        avgLoadCount = 0,
        qualityImpSum = 0,
        qualityCrkSum = 0,
        qualityVolL = 0,
        qualityWetExSum = 0,
        efficiencyRank = RHM_HarvestTracker.RANK_A,
        isActive = false
    }
    local pending = self:getPendingFarmSync(farmId)
    pending.currentTrip = farm.currentTrip
    pending.seasonHistory = farm.seasonHistory
    if record then
        local year = (g_currentMission.environment and g_currentMission.environment.currentYear) or 1
        pending.yearlyStats[year] = farm.yearlyStats[year]
        if farm.fieldStats and farm.fieldStats[record.fieldId] then
            pending.fieldStats[record.fieldId] = farm.fieldStats[record.fieldId]
        end
    end
    return record or true
end

---EN: Archives a specific combine's trip to season history and resets its odometer
---UA: Архівує сесію конкретного комбайна в історію сезону та скидає його одометр
function RHM_HarvestTracker:archiveAndResetCombineTrip(farmId, machineKey, combine)
    if not farmId or not machineKey then return false end
    local farm = self:getFarmData(farmId)
    local mTrip = farm.combineTrips and farm.combineTrips[machineKey]
    local record
    if not mTrip then return false end

    -- Archive only if there is meaningful harvest data (>= 250 L or >= 0.04 ha) on a real field/custom plot
    local isGhostTrip = (mTrip.fieldId ~= nil and mTrip.fieldId > 0 and not mTrip.isContract and RHM_HarvestTracker.isGhostNonFieldId(mTrip.fieldId, farmId))
    if not isGhostTrip and ((mTrip.harvestedLiters and mTrip.harvestedLiters >= 250) or (mTrip.harvestedAreaHa and mTrip.harvestedAreaHa >= 0.04)) then
        local currentYear = 1
        if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
            currentYear = g_currentMission.environment.currentYear
        end

        farm.yearlyStats = farm.yearlyStats or {}
        if not farm.yearlyStats[currentYear] then
            farm.yearlyStats[currentYear] = {
                year = currentYear,
                harvestedLiters = 0,
                harvestedMassKg = 0,
                harvestedAreaHa = 0,
                lostLiters = 0,
                lossMoney = 0,
                fuelUsedL = 0,
                sessionDuration = 0,
                avgSpeedSum = 0,
                avgSpeedCount = 0,
                avgLoadSum = 0,
                avgLoadCount = 0,
                fieldOperations = 0,
                reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                cropVolumes = {}
            }
        end
        farm.yearlyStats[currentYear].fieldOperations = (farm.yearlyStats[currentYear].fieldOperations or 0) + 1

        local totalBio = (mTrip.harvestedLiters or 0) + (mTrip.lostLiters or 0)
        local lossPct = (totalBio > 0) and (((mTrip.lostLiters or 0) / totalBio) * 100.0) or 0
        local fStat = mTrip.fieldId and mTrip.fieldId > 0 and farm.fieldStats and farm.fieldStats[mTrip.fieldId]
        local actualYear = (fStat and fStat.lastYear) or mTrip.lastYear or currentYear

        local fInfoArch = farm.fleetStats and farm.fleetStats[machineKey]
        local rawArchName = (fInfoArch and fInfoArch.name and fInfoArch.name ~= "" and fInfoArch.name)
            or (combine and ((combine.getFullName and combine:getFullName()) or (combine.getName and combine:getName())))
            or machineKey
        local cleanArchName = RHM_HarvestTracker.stripHelperSuffix(rawArchName)

        record = {
            year = actualYear,
            fieldId = mTrip.fieldId or 0,
            isContract = (mTrip.isContract == true),
            cropName = mTrip.cropName or "UNKNOWN",
            harvested = mTrip.harvestedLiters or 0,
            harvestedMassKg = mTrip.harvestedMassKg or 0,
            lost = mTrip.lostLiters or 0,
            lossMoney = mTrip.lossMoney or 0,
            fuelUsed = mTrip.fuelUsedL or 0,
            sessionDuration = mTrip.sessionDuration or 0,
            areaHa = mTrip.harvestedAreaHa or 0,
            qualityImpSum = mTrip.qualityImpSum or 0,
            qualityCrkSum = mTrip.qualityCrkSum or 0,
            qualityVolL = mTrip.qualityVolL or 0,
            qualityWetExSum = mTrip.qualityWetExSum or 0,
            efficiencyRank = mTrip.efficiencyRank or "A",
            dominantReason = RHM_HarvestTracker.getDominantLossFactor(mTrip.reasons),
            machineName = cleanArchName,
            machineKey = machineKey or "",
            timestamp = (getDate and getDate("%Y-%m-%d %H:%M:%S")) or (g_currentMission and g_currentMission.time) or 0
        }
        table.insert(farm.seasonHistory, 1, record)
        if #farm.seasonHistory > 50 then
            table.remove(farm.seasonHistory)
        end

        local targetFid = (mTrip.fieldId and mTrip.fieldId > 0 and self.getMasterFieldId and self:getMasterFieldId(farmId, mTrip.fieldId)) or mTrip.fieldId
        if targetFid and targetFid ~= 0 and farm.fieldStats and farm.fieldStats[targetFid] then
            local fStat = farm.fieldStats[targetFid]
            if RHM_HarvestTracker.isStrawCropName(mTrip.cropName) then
                if fStat.strawStats then
                    fStat.strawStats.operationsCount = (fStat.strawStats.operationsCount or 0) + 1
                end
            else
                fStat.operationsCount = (fStat.operationsCount or 0) + 1
            end
        end

        rhm_log(string.format("RHM [Tracker]: Auto-archived field session for %s: field=%d, contract=%s, crop=%s, harvest=%.0f L, area=%.2f ha",
            tostring(record.machineName), record.fieldId, tostring(record.isContract), tostring(record.cropName), record.harvested, record.areaHa))
    end

    self:markDataDirty()

    -- Reset per-machine trip record
    mTrip.harvestedLiters = 0
    mTrip.harvestedMassKg = 0
    mTrip.harvestedAreaHa = 0
    mTrip.lostLiters = 0
    mTrip.lossMoney = 0
    mTrip.fuelUsedL = 0
    mTrip.sessionDuration = 0
    mTrip.avgSpeedSum = 0
    mTrip.avgSpeedCount = 0
    mTrip.avgLoadSum = 0
    mTrip.avgLoadCount = 0
    mTrip.qualityImpSum = 0
    mTrip.qualityCrkSum = 0
    mTrip.qualityVolL = 0
    mTrip.qualityWetExSum = 0
    mTrip.efficiencyRank = RHM_HarvestTracker.RANK_A
    mTrip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
    mTrip.isActive = false
    mTrip.fieldId = 0
    mTrip.isContract = false
    mTrip.cropName = "--"
    mTrip.fillTypeIndex = FillType.UNKNOWN

    if combine and combine.spec_rhm_Combine then
        combine.spec_rhm_Combine.trip = mTrip
        combine.spec_rhm_Combine.fieldDepartureTimer = 0
        combine.spec_rhm_Combine._rhmTimeOutsideField = 0
        combine.spec_rhm_Combine._rhmTimeSinceLastHarvest = 0
        combine.spec_rhm_Combine._rhmCutterWasDisengaged = false
    end

    -- If farm.currentTrip belongs to this machine or this field operation, also reset farm.currentTrip
    if farm.currentTrip and (farm.currentTrip.lastMachineKey == nil or farm.currentTrip.lastMachineKey == machineKey) then
        farm.currentTrip.harvestedLiters = 0
        farm.currentTrip.harvestedMassKg = 0
        farm.currentTrip.harvestedAreaHa = 0
        farm.currentTrip.lostLiters = 0
        farm.currentTrip.lossMoney = 0
        farm.currentTrip.fuelUsedL = 0
        farm.currentTrip.sessionDuration = 0
        farm.currentTrip.avgSpeedSum = 0
        farm.currentTrip.avgSpeedCount = 0
        farm.currentTrip.avgLoadSum = 0
        farm.currentTrip.avgLoadCount = 0
        farm.currentTrip.qualityImpSum = 0
        farm.currentTrip.qualityCrkSum = 0
        farm.currentTrip.qualityVolL = 0
        farm.currentTrip.qualityWetExSum = 0
        farm.currentTrip.efficiencyRank = RHM_HarvestTracker.RANK_A
        farm.currentTrip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
        farm.currentTrip.isActive = false
        farm.currentTrip.fieldId = 0
        farm.currentTrip.isContract = false
        farm.currentTrip.cropName = "--"
        farm.currentTrip.fillTypeIndex = FillType.UNKNOWN
        farm.currentTrip.lastMachineKey = nil
    end

    local pending = self:getPendingFarmSync(farmId)
    pending.currentTrip = farm.currentTrip
    pending.seasonHistory = farm.seasonHistory
    if record then
        local year = (g_currentMission.environment and g_currentMission.environment.currentYear) or 1
        pending.yearlyStats[year] = farm.yearlyStats[year]
        if farm.fieldStats and farm.fieldStats[record.fieldId] then
            pending.fieldStats[record.fieldId] = farm.fieldStats[record.fieldId]
        end
    end
    pending.combineTrips[machineKey] = mTrip
    return record or true
end

---EN: Returns list of available recorded years plus 'ALL' for multi-season navigation
---UA: Повертає список доступних років збору плюс 'ALL' для навігації по сезонах

function RHM_HarvestTracker:resetTrip(farmId, user)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return false
    end
    local farm = self:getFarmData(farmId)

    -- Check farm management rights
    if user and not hasFarmManagementRights(farmId, user) then
        return false
    end

    local record = self:archiveTripToHistory(farmId)

    if g_currentMission:getIsServer() and g_server then
        -- Broadcast reset confirmation to clients
        g_server:broadcastEvent(RHM_HarvestResetTripEvent.new(farmId, nil, type(record) == "table" and record or nil, farm.currentTrip and farm.currentTrip.lastMachineKey), nil, nil, nil)
    end
    return true
end

---EN: Resets trip odometer for a specific combine or entire farm
---UA: Скидає одометр сесії для конкретного комбайна або всієї ферми
function RHM_HarvestTracker:resetTripForMachineKey(farmId, machineKey, user)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return false
    end
    if user and not hasFarmManagementRights(farmId, user) then return false end
    local record = self:archiveAndResetCombineTrip(farmId, machineKey, nil)
    if record == false then return false end
    if g_server then
        g_server:broadcastEvent(RHM_HarvestResetTripEvent.new(farmId, machineKey, type(record) == "table" and record or nil), nil, nil, nil)
    end
    return true
end

function RHM_HarvestTracker:resetTripForCombine(farmId, combine, user)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return false
    end
    if user and not hasFarmManagementRights(farmId, user) then
        return false
    end
    if combine then
        local machineKey = RHM_HarvestTracker.getMachineKey(combine)
        local record = self:archiveAndResetCombineTrip(farmId, machineKey, combine)
        if g_currentMission:getIsServer() and g_server then
            g_server:broadcastEvent(RHM_HarvestResetTripEvent.new(farmId, combine, type(record) == "table" and record or nil, machineKey), nil, nil, nil)
        end
        return true
    end
    return self:resetTrip(farmId, user)
end

---EN: Records elevator grading bonus/deduction delta onto the current year's farm statistics.
---UA: Записує надбавку або утримання елеватора за якість у річну статистику ферми.
function RHM_HarvestTracker:recordElevatorQualityDelta(farmId, deltaMoney, grade, liters)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return
    end
    local farm = self:getFarmData(farmId)
    if farm == nil then
        return
    end
    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end
    farm.yearlyStats = farm.yearlyStats or {}
    local yStat = farm.yearlyStats[currentYear]
    if yStat == nil then
        yStat = {
            year = currentYear,
            harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
            lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0,
            avgSpeedSum = 0, avgSpeedCount = 0, avgLoadSum = 0, avgLoadCount = 0,
            fieldOperations = 0,
            qualityImpSum = 0, qualityCrkSum = 0, qualityVolL = 0, qualityWetExSum = 0,
            elevatorQualityDelta = 0, gradedSalesCount = 0,
            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
            cropVolumes = {}
        }
        farm.yearlyStats[currentYear] = yStat
    end
    yStat.elevatorQualityDelta = (yStat.elevatorQualityDelta or 0) + (deltaMoney or 0)
    yStat.gradedSalesCount = (yStat.gradedSalesCount or 0) + 1
    self:getPendingFarmSync(farmId).yearlyStats[currentYear] = yStat
    self:markDataDirty()
end

---Updates farm settings
function RHM_HarvestTracker:updateFarmSettings(farmId, newSettings, user)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID)
        or newSettings == nil then
        return false
    end
    local farm = self:getFarmData(farmId)

    if user and not hasFarmManagementRights(farmId, user) then
        return false
    end

    if newSettings.aiSpeedLimiter ~= nil then farm.farmSettings.aiSpeedLimiter = newSettings.aiSpeedLimiter end
    if newSettings.aiMaxLossPct ~= nil then farm.farmSettings.aiMaxLossPct = newSettings.aiMaxLossPct end
    if newSettings.volunteerCrops ~= nil then farm.farmSettings.volunteerCrops = newSettings.volunteerCrops end
    if newSettings.autoResetMode ~= nil then
        farm.farmSettings.autoResetMode = newSettings.autoResetMode
        farm.farmSettings.autoResetOnFieldChange = (newSettings.autoResetMode ~= 3)
    elseif newSettings.autoResetOnFieldChange ~= nil then
        farm.farmSettings.autoResetOnFieldChange = newSettings.autoResetOnFieldChange
        farm.farmSettings.autoResetMode = newSettings.autoResetOnFieldChange and 1 or 3
    end

    if g_currentMission:getIsServer() and g_server then
        g_server:broadcastEvent(RHM_HarvestFarmSettingsEvent.new(farmId, farm.farmSettings), nil, nil, nil)
    end
    return true
end

---Broadcasts updated trip stats to all connected clients
