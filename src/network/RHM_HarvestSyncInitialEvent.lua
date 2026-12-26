-- ============================================================================
-- RHM_HarvestSyncInitialEvent.lua
-- Realistic Harvesting Mod - Initial Full Farm State Sync Event
-- ============================================================================
-- Technical architecture:
--   Transmits full farm telemetry data (currentTrip, fleetStats, seasonHistory,
--   farmSettings) to a client upon joining or farm switch.
--   Runs Server -> Client.
-- ============================================================================

RHM_HarvestSyncInitialEvent = {}
local HarvestSyncInitialEvent_mt = Class(RHM_HarvestSyncInitialEvent, Event)

InitEventClass(RHM_HarvestSyncInitialEvent, "RHM_HarvestSyncInitialEvent")

function RHM_HarvestSyncInitialEvent.emptyNew()
    return Event.new(HarvestSyncInitialEvent_mt)
end

function RHM_HarvestSyncInitialEvent.new(farmId, farmData)
    local self = RHM_HarvestSyncInitialEvent.emptyNew()
    self.farmId = farmId or 1
    self.farmData = farmData
    return self
end

function RHM_HarvestSyncInitialEvent:writeStream(streamId, connection)
    streamWriteUInt8(streamId, self.farmId)
    streamWriteBool(streamId, self.isDelta == true)

    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local farm = self.farmData or (tracker and tracker:getFarmData(self.farmId))
    if not farm then
        farm = tracker and tracker:createDefaultFarmData() or {}
    end

    -- Current Trip
    local hasTrip = farm.currentTrip ~= nil
    streamWriteBool(streamId, hasTrip)
    if hasTrip then
        local trip = farm.currentTrip
        streamWriteInt32(streamId, trip.fieldId or 0)
        streamWriteString(streamId, trip.cropName or "UNKNOWN")
        streamWriteInt32(streamId, trip.fillTypeIndex or FillType.UNKNOWN)
        streamWriteFloat32(streamId, trip.harvestedLiters or 0)
        streamWriteFloat32(streamId, trip.harvestedMassKg or 0)
        streamWriteFloat32(streamId, trip.harvestedAreaHa or 0)
        streamWriteFloat32(streamId, trip.lostLiters or 0)
        streamWriteFloat32(streamId, trip.lossMoney or 0)
        streamWriteFloat32(streamId, trip.fuelUsedL or 0)
        streamWriteFloat32(streamId, trip.sessionDuration or 0)
        streamWriteString(streamId, trip.efficiencyRank or "A")

        local reasons = trip.reasons or {}
        streamWriteFloat32(streamId, reasons.speed or 0)
        streamWriteFloat32(streamId, reasons.settings or 0)
        streamWriteFloat32(streamId, reasons.moisture or 0)
        streamWriteFloat32(streamId, reasons.wear or 0)
        streamWriteFloat32(streamId, reasons.slope or 0)

        streamWriteFloat32(streamId, trip.avgSpeedSum or 0)
        streamWriteUInt32(streamId, trip.avgSpeedCount or 0)
        streamWriteFloat32(streamId, trip.avgLoadSum or 0)
        streamWriteUInt32(streamId, trip.avgLoadCount or 0)
        streamWriteFloat32(streamId, trip.qualityImpSum or 0)
        streamWriteFloat32(streamId, trip.qualityCrkSum or 0)
        streamWriteFloat32(streamId, trip.qualityVolL or 0)
        streamWriteFloat32(streamId, trip.qualityWetExSum or 0)
        streamWriteBool(streamId, trip.isActive == true)
        streamWriteBool(streamId, trip.isContract == true)
        streamWriteString(streamId, trip.lastMachineKey or "")
    end

    -- Farm Settings
    streamWriteBool(streamId, farm.farmSettings ~= nil)
    if farm.farmSettings then
        local set = farm.farmSettings
        streamWriteBool(streamId, set.aiSpeedLimiter ~= false)
        streamWriteFloat32(streamId, set.aiMaxLossPct or 2.0)
        streamWriteBool(streamId, set.volunteerCrops ~= false)
        streamWriteBool(streamId, set.autoResetOnFieldChange ~= false)
        streamWriteUInt8(streamId, set.autoResetMode or (set.autoResetOnFieldChange ~= false and 1 or 3))
    end

    -- Fleet Stats count & entries (capped at 30, exclude contract/mission combines)
    local fleet = farm.fleetStats or {}
    local fleetList = {}
    for key, v in pairs(fleet) do
        table.insert(fleetList, { key = key, name = v.name or "Harvester", workSeconds = v.workSeconds or 0,
            totalHarvested = v.totalHarvested or 0, totalLost = v.totalLost or 0, isMission = v.isMission, isLeased = v.isLeased })
    end
    streamWriteBool(streamId, self.isDelta ~= true or farm.replaceFleetStats == true)
    streamWriteUInt16(streamId, #fleetList)
    for _, v in ipairs(fleetList) do
        streamWriteString(streamId, v.key)
        streamWriteString(streamId, v.name)
        streamWriteFloat32(streamId, v.workSeconds)
        streamWriteFloat32(streamId, v.totalHarvested)
        streamWriteFloat32(streamId, v.totalLost)
        streamWriteBool(streamId, v.isMission == true)
        streamWriteBool(streamId, v.isLeased == true)
    end

    -- Season History count & entries (capped at 20)
    streamWriteBool(streamId, farm.seasonHistory ~= nil)
    if farm.seasonHistory then
        local history = farm.seasonHistory
        local histCount = #history
        streamWriteUInt16(streamId, histCount)
        for i = 1, histCount do
            local h = history[i]
            streamWriteUInt16(streamId, h.year or 1)
            streamWriteInt32(streamId, h.fieldId or 0)
            streamWriteString(streamId, h.cropName or "UNKNOWN")
            streamWriteFloat32(streamId, h.harvested or 0)
            streamWriteFloat32(streamId, h.harvestedMassKg or 0)
            streamWriteFloat32(streamId, h.lost or 0)
            streamWriteFloat32(streamId, h.lossMoney or 0)
            streamWriteFloat32(streamId, h.areaHa or 0)
            streamWriteString(streamId, h.efficiencyRank or "A")
            streamWriteString(streamId, h.dominantReason or "speed")
            streamWriteBool(streamId, h.isContract == true)
            streamWriteFloat32(streamId, h.fuelUsed or 0)
            streamWriteFloat32(streamId, h.sessionDuration or 0)
            streamWriteString(streamId, h.machineName or "")
            streamWriteString(streamId, tostring(h.timestamp or ""))
            streamWriteFloat32(streamId, h.qualityImpSum or 0)
            streamWriteFloat32(streamId, h.qualityCrkSum or 0)
            streamWriteFloat32(streamId, h.qualityVolL or 0)
            streamWriteFloat32(streamId, h.qualityWetExSum or 0)
            streamWriteString(streamId, h.machineKey or "")
        end
    end

    -- Yearly Stats count & entries (capped at 20)
    local yearlyList = {}
    if farm.yearlyStats then
        for _, yStat in pairs(farm.yearlyStats) do
            table.insert(yearlyList, yStat)
        end
    end
    streamWriteUInt16(streamId, #yearlyList)
    for _, yStat in ipairs(yearlyList) do
        streamWriteUInt16(streamId, yStat.year or 1)
        streamWriteFloat32(streamId, yStat.harvestedLiters or 0)
        streamWriteFloat32(streamId, yStat.harvestedMassKg or 0)
        streamWriteFloat32(streamId, yStat.harvestedAreaHa or 0)
        streamWriteFloat32(streamId, yStat.lostLiters or 0)
        streamWriteFloat32(streamId, yStat.lossMoney or 0)
        streamWriteFloat32(streamId, yStat.sessionDuration or 0)
        streamWriteFloat32(streamId, yStat.avgSpeedSum or 0)
        streamWriteUInt32(streamId, yStat.avgSpeedCount or 0)
        streamWriteFloat32(streamId, yStat.avgLoadSum or 0)
        streamWriteUInt32(streamId, yStat.avgLoadCount or 0)
        streamWriteUInt16(streamId, yStat.fieldOperations or 0)
        RHM_HarvestSyncInitialEvent.writeStatDetails(streamId, yStat)
    end

    -- Combine Trips count & entries (capped at 20)
    local cList = {}
    if farm.combineTrips then
        for machineKey, mTrip in pairs(farm.combineTrips) do
            table.insert(cList, { machineKey = machineKey, trip = mTrip })
        end
    end
    streamWriteBool(streamId, self.isDelta ~= true or farm.replaceCombineTrips == true)
    streamWriteUInt16(streamId, #cList)
    for _, item in ipairs(cList) do
        local mTrip = item.trip
        streamWriteString(streamId, item.machineKey)
        streamWriteInt32(streamId, mTrip.fieldId or 0)
        streamWriteString(streamId, mTrip.cropName or "--")
        streamWriteInt32(streamId, mTrip.fillTypeIndex or FillType.UNKNOWN)
        streamWriteFloat32(streamId, mTrip.harvestedLiters or 0)
        streamWriteFloat32(streamId, mTrip.harvestedMassKg or 0)
        streamWriteFloat32(streamId, mTrip.harvestedAreaHa or 0)
        streamWriteFloat32(streamId, mTrip.lostLiters or 0)
        streamWriteFloat32(streamId, mTrip.lossMoney or 0)
        streamWriteFloat32(streamId, mTrip.fuelUsedL or 0)
        streamWriteFloat32(streamId, mTrip.sessionDuration or 0)
        streamWriteString(streamId, mTrip.efficiencyRank or "A")
        streamWriteFloat32(streamId, mTrip.avgSpeedSum or 0)
        streamWriteUInt32(streamId, mTrip.avgSpeedCount or 0)
        streamWriteFloat32(streamId, mTrip.avgLoadSum or 0)
        streamWriteUInt32(streamId, mTrip.avgLoadCount or 0)
        streamWriteFloat32(streamId, mTrip.qualityImpSum or 0)
        streamWriteFloat32(streamId, mTrip.qualityCrkSum or 0)
        streamWriteFloat32(streamId, mTrip.qualityVolL or 0)
        streamWriteFloat32(streamId, mTrip.qualityWetExSum or 0)
        local mReasons = mTrip.reasons or {}
        streamWriteFloat32(streamId, mReasons.speed or 0)
        streamWriteFloat32(streamId, mReasons.settings or 0)
        streamWriteFloat32(streamId, mReasons.moisture or 0)
        streamWriteFloat32(streamId, mReasons.wear or 0)
        streamWriteFloat32(streamId, mReasons.slope or 0)
        streamWriteBool(streamId, mTrip.isActive == true)
        streamWriteBool(streamId, mTrip.isContract == true)
    end

    -- Field Stats count & entries (capped at 50)
    local fList = {}
    if farm.fieldStats then
        for fId, fStat in pairs(farm.fieldStats) do
            table.insert(fList, fStat)
        end
    end
    streamWriteBool(streamId, self.isDelta ~= true or farm.replaceFieldStats == true)
    streamWriteUInt16(streamId, #fList)
    for _, fStat in ipairs(fList) do
        streamWriteInt32(streamId, fStat.fieldId or 0)
        streamWriteFloat32(streamId, fStat.harvestedLiters or 0)
        streamWriteFloat32(streamId, fStat.harvestedMassKg or 0)
        streamWriteFloat32(streamId, fStat.harvestedAreaHa or 0)
        streamWriteFloat32(streamId, fStat.lostLiters or 0)
        streamWriteFloat32(streamId, fStat.lossMoney or 0)
        streamWriteFloat32(streamId, fStat.fuelUsedL or 0)
        streamWriteFloat32(streamId, fStat.sessionDuration or 0)
        streamWriteUInt16(streamId, fStat.operationsCount or 0)
        streamWriteBool(streamId, fStat.isContract == true)
        streamWriteString(streamId, fStat.lastCropName or fStat.lastCrop or "--")
        streamWriteInt32(streamId, fStat.lastYear or 1)
        streamWriteFloat32(streamId, fStat.qualityImpSum or 0)
        streamWriteFloat32(streamId, fStat.qualityCrkSum or 0)
        streamWriteFloat32(streamId, fStat.qualityVolL or 0)
        streamWriteFloat32(streamId, fStat.qualityWetExSum or 0)
        RHM_HarvestSyncInitialEvent.writeCropVolumes(streamId, fStat.cropVolumes)
        local fReasons = fStat.reasons or {}
        streamWriteFloat32(streamId, fReasons.speed or 0)
        streamWriteFloat32(streamId, fReasons.settings or 0)
        streamWriteFloat32(streamId, fReasons.moisture or 0)
        streamWriteFloat32(streamId, fReasons.wear or 0)
        streamWriteFloat32(streamId, fReasons.slope or 0)
        local ss = fStat.strawStats
        streamWriteBool(streamId, ss ~= nil)
        if ss ~= nil then
            streamWriteFloat32(streamId, ss.harvestedLiters or 0)
            streamWriteFloat32(streamId, ss.harvestedMassKg or 0)
            streamWriteFloat32(streamId, ss.harvestedAreaHa or 0)
            streamWriteFloat32(streamId, ss.lostLiters or 0)
            streamWriteFloat32(streamId, ss.lossMoney or 0)
            streamWriteFloat32(streamId, ss.fuelUsedL or 0)
            streamWriteFloat32(streamId, ss.sessionDuration or 0)
            streamWriteUInt16(streamId, ss.operationsCount or 0)
        end
    end

    -- Field Clusters count & entries
    streamWriteBool(streamId, farm.fieldClusters ~= nil)
    if farm.fieldClusters then
        local clusterList = {}
        if farm.fieldClusters then
            for masterId, cluster in pairs(farm.fieldClusters) do
                local members = {}
                for memberId, _ in pairs(cluster.members or {}) do
                    table.insert(members, memberId)
                end
                table.insert(clusterList, { masterId = masterId, members = members, realAreaHa = cluster.realAreaHa or 0 })
            end
        end
        streamWriteUInt16(streamId, #clusterList)
        for _, c in ipairs(clusterList) do
            streamWriteInt32(streamId, c.masterId)
            streamWriteFloat32(streamId, c.realAreaHa or 0)
            streamWriteUInt16(streamId, #c.members)
            for _, mId in ipairs(c.members) do
                streamWriteInt32(streamId, mId)
            end
        end
    end

    -- Scanned Fields (ground-truth area & per-crop standing area)
    streamWriteBool(streamId, farm.scannedFields ~= nil)
    if farm.scannedFields then
        local sfList = {}
        for masterId, sf in pairs(farm.scannedFields) do
            if #sfList < 64 then
                table.insert(sfList, { masterId = masterId, sf = sf })
            end
        end
        streamWriteUInt16(streamId, #sfList)
        for _, entry in ipairs(sfList) do
            local sf = entry.sf
            streamWriteInt32(streamId, entry.masterId or 0)
            streamWriteFloat32(streamId, sf.realAreaHa or 0)
            streamWriteFloat32(streamId, sf.baseXmlAreaHa or 0)
            streamWriteBool(streamId, sf.isContract == true)
            streamWriteBool(streamId, sf.isCustom == true)
            streamWriteInt32(streamId, sf.scannedYear or 0)
            streamWriteInt32(streamId, sf.scannedDay or 0)
            streamWriteInt32(streamId, sf.scannedPeriod or 0)
            local members = sf.memberFieldIds or {}
            local mCount = math.min(#members, 32)
            streamWriteUInt8(streamId, mCount)
            for i = 1, mCount do
                streamWriteInt32(streamId, members[i] or 0)
            end
            local cropsArr = {}
            for cKey, cInfo in pairs(sf.crops or {}) do
                if #cropsArr < 12 then
                    table.insert(cropsArr, { key = cKey, info = cInfo })
                end
            end
            streamWriteUInt8(streamId, #cropsArr)
            for _, cItem in ipairs(cropsArr) do
                streamWriteString(streamId, cItem.key or "UNKNOWN")
                streamWriteString(streamId, cItem.info.cropName or cItem.key or "UNKNOWN")
                streamWriteFloat32(streamId, cItem.info.totalAreaHa or 0)
                streamWriteFloat32(streamId, cItem.info.remainingHa or 0)
                streamWriteFloat32(streamId, cItem.info.cutAreaHa or 0)
                streamWriteString(streamId, cItem.info.stateKey or "growing")
            end
        end
    end
end

function RHM_HarvestSyncInitialEvent:readStream(streamId, connection)
    self.farmId = streamReadUInt8(streamId)
    self.isDelta = streamReadBool(streamId)

    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local apply = connection ~= nil and connection:getIsServer() and tracker ~= nil
    local farm = apply and tracker:getFarmData(self.farmId) or RHM_HarvestTracker:createDefaultFarmData()

    -- Current Trip
    local hasTrip = streamReadBool(streamId)
    if hasTrip then
        local trip = farm.currentTrip
        trip.fieldId = streamReadInt32(streamId)
        trip.cropName = streamReadString(streamId)
        trip.fillTypeIndex = streamReadInt32(streamId)
        trip.harvestedLiters = streamReadFloat32(streamId)
        trip.harvestedMassKg = streamReadFloat32(streamId)
        trip.harvestedAreaHa = streamReadFloat32(streamId)
        trip.lostLiters = streamReadFloat32(streamId)
        trip.lossMoney = streamReadFloat32(streamId)
        trip.fuelUsedL = streamReadFloat32(streamId)
        trip.sessionDuration = streamReadFloat32(streamId)
        trip.efficiencyRank = streamReadString(streamId)

        trip.reasons = trip.reasons or {}
        trip.reasons.speed = streamReadFloat32(streamId)
        trip.reasons.settings = streamReadFloat32(streamId)
        trip.reasons.moisture = streamReadFloat32(streamId)
        trip.reasons.wear = streamReadFloat32(streamId)
        trip.reasons.slope = streamReadFloat32(streamId)

        trip.avgSpeedSum = streamReadFloat32(streamId)
        trip.avgSpeedCount = streamReadUInt32(streamId)
        trip.avgLoadSum = streamReadFloat32(streamId)
        trip.avgLoadCount = streamReadUInt32(streamId)
        trip.qualityImpSum = streamReadFloat32(streamId)
        trip.qualityCrkSum = streamReadFloat32(streamId)
        trip.qualityVolL = streamReadFloat32(streamId)
        trip.qualityWetExSum = streamReadFloat32(streamId)
        trip.isActive = streamReadBool(streamId)
        trip.isContract = streamReadBool(streamId)
        local lmk = streamReadString(streamId)
        trip.lastMachineKey = (lmk ~= nil and lmk ~= "" and lmk) or nil
    end

    -- Farm Settings
    if streamReadBool(streamId) then
        local set = farm.farmSettings
        set.aiSpeedLimiter = streamReadBool(streamId)
        set.aiMaxLossPct = streamReadFloat32(streamId)
        set.volunteerCrops = streamReadBool(streamId)
        set.autoResetOnFieldChange = streamReadBool(streamId)
        set.autoResetMode = streamReadUInt8(streamId)
    end

    -- Fleet Stats
    local replaceFleet = streamReadBool(streamId)
    local fleetCount = streamReadUInt16(streamId) or 0
    farm.fleetStats = replaceFleet and {} or (farm.fleetStats or {})
    for _ = 1, fleetCount do
        local key = streamReadString(streamId)
        local name = streamReadString(streamId)
        local workSeconds = streamReadFloat32(streamId)
        local totalHarvested = streamReadFloat32(streamId)
        local totalLost = streamReadFloat32(streamId)
        local isMission = streamReadBool(streamId)
        local isLeased = streamReadBool(streamId)
        if key ~= nil and key ~= "" then
            farm.fleetStats[key] = {
                name = name, workSeconds = workSeconds, totalHarvested = totalHarvested, totalLost = totalLost,
                isMission = isMission, isLeased = isLeased
            }
        end
    end

    -- Season History
    if streamReadBool(streamId) then
        local histCount = streamReadUInt16(streamId) or 0
        farm.seasonHistory = {}
        for _ = 1, histCount do
            table.insert(farm.seasonHistory, {
                year = streamReadUInt16(streamId),
                fieldId = streamReadInt32(streamId),
                cropName = streamReadString(streamId),
                harvested = streamReadFloat32(streamId),
                harvestedMassKg = streamReadFloat32(streamId),
                lost = streamReadFloat32(streamId),
                lossMoney = streamReadFloat32(streamId),
                areaHa = streamReadFloat32(streamId),
                efficiencyRank = streamReadString(streamId),
                dominantReason = streamReadString(streamId),
                isContract = streamReadBool(streamId),
                fuelUsed = streamReadFloat32(streamId),
                sessionDuration = streamReadFloat32(streamId),
                machineName = streamReadString(streamId),
                timestamp = streamReadString(streamId),
                qualityImpSum = streamReadFloat32(streamId) or 0,
                qualityCrkSum = streamReadFloat32(streamId) or 0,
                qualityVolL = streamReadFloat32(streamId) or 0,
                qualityWetExSum = streamReadFloat32(streamId) or 0,
                machineKey = streamReadString(streamId) or ""
            })
        end
    end

    -- Yearly Stats
    local yearlyCount = streamReadUInt16(streamId) or 0
    farm.yearlyStats = self.isDelta and (farm.yearlyStats or {}) or {}
    for _ = 1, yearlyCount do
        local y = streamReadUInt16(streamId)
        local yStat = {
            year = y or 0,
            harvestedLiters = streamReadFloat32(streamId) or 0,
            harvestedMassKg = streamReadFloat32(streamId) or 0,
            harvestedAreaHa = streamReadFloat32(streamId) or 0,
            lostLiters = streamReadFloat32(streamId) or 0,
            lossMoney = streamReadFloat32(streamId) or 0,
            sessionDuration = streamReadFloat32(streamId) or 0,
            avgSpeedSum = streamReadFloat32(streamId) or 0,
            avgSpeedCount = streamReadUInt32(streamId) or 0,
            avgLoadSum = streamReadFloat32(streamId) or 0,
            avgLoadCount = streamReadUInt32(streamId) or 0,
            fieldOperations = streamReadUInt16(streamId) or 0
        }
        RHM_HarvestSyncInitialEvent.readStatDetails(streamId, yStat)
        if y ~= nil then
            farm.yearlyStats[y] = yStat
        end
    end

    -- Combine Trips
    local replaceTrips = streamReadBool(streamId)
    local combineCount = streamReadUInt16(streamId) or 0
    farm.combineTrips = replaceTrips and {} or (farm.combineTrips or {})
    for _ = 1, combineCount do
        local machineKey = streamReadString(streamId)
        local mTrip = {
            fieldId = streamReadInt32(streamId),
            cropName = streamReadString(streamId),
            fillTypeIndex = streamReadInt32(streamId),
            harvestedLiters = streamReadFloat32(streamId),
            harvestedMassKg = streamReadFloat32(streamId),
            harvestedAreaHa = streamReadFloat32(streamId),
            lostLiters = streamReadFloat32(streamId),
            lossMoney = streamReadFloat32(streamId),
            fuelUsedL = streamReadFloat32(streamId),
            sessionDuration = streamReadFloat32(streamId),
            efficiencyRank = streamReadString(streamId),
            avgSpeedSum = streamReadFloat32(streamId),
            avgSpeedCount = streamReadUInt32(streamId),
            avgLoadSum = streamReadFloat32(streamId),
            avgLoadCount = streamReadUInt32(streamId),
            qualityImpSum = streamReadFloat32(streamId),
            qualityCrkSum = streamReadFloat32(streamId),
            qualityVolL = streamReadFloat32(streamId),
            qualityWetExSum = streamReadFloat32(streamId),
            reasons = {
                speed = streamReadFloat32(streamId),
                settings = streamReadFloat32(streamId),
                moisture = streamReadFloat32(streamId),
                wear = streamReadFloat32(streamId),
                slope = streamReadFloat32(streamId)
            },
            isActive = streamReadBool(streamId),
            isContract = streamReadBool(streamId)
        }
        if machineKey ~= nil and machineKey ~= "" then
            farm.combineTrips[machineKey] = mTrip
        end
    end

    -- Field Stats
    local replaceFields = streamReadBool(streamId)
    local fCount = streamReadUInt16(streamId) or 0
    farm.fieldStats = replaceFields and {} or (farm.fieldStats or {})
    for _ = 1, fCount do
        local fId = streamReadInt32(streamId)
        local fStat = {
            fieldId = fId or 0,
            harvestedLiters = streamReadFloat32(streamId) or 0,
            harvestedMassKg = streamReadFloat32(streamId) or 0,
            harvestedAreaHa = streamReadFloat32(streamId) or 0,
            lostLiters = streamReadFloat32(streamId) or 0,
            lossMoney = streamReadFloat32(streamId) or 0,
            fuelUsedL = streamReadFloat32(streamId) or 0,
            sessionDuration = streamReadFloat32(streamId) or 0,
            operationsCount = streamReadUInt16(streamId) or 0,
            isContract = streamReadBool(streamId) == true,
            lastCropName = streamReadString(streamId),
            lastYear = streamReadInt32(streamId) or 0,
            qualityImpSum = streamReadFloat32(streamId) or 0,
            qualityCrkSum = streamReadFloat32(streamId) or 0,
            qualityVolL = streamReadFloat32(streamId) or 0,
            qualityWetExSum = streamReadFloat32(streamId) or 0,
            avgSpeedSum = 0,
            avgSpeedCount = 0,
            avgLoadSum = 0,
            avgLoadCount = 0,
            cropVolumes = RHM_HarvestSyncInitialEvent.readCropVolumes(streamId),
            reasons = {
                speed = streamReadFloat32(streamId) or 0,
                settings = streamReadFloat32(streamId) or 0,
                moisture = streamReadFloat32(streamId) or 0,
                wear = streamReadFloat32(streamId) or 0,
                slope = streamReadFloat32(streamId) or 0
            }
        }
        if streamReadBool(streamId) then
            fStat.strawStats = {
                harvestedLiters = streamReadFloat32(streamId) or 0,
                harvestedMassKg = streamReadFloat32(streamId) or 0,
                harvestedAreaHa = streamReadFloat32(streamId) or 0,
                lostLiters = streamReadFloat32(streamId) or 0,
                lossMoney = streamReadFloat32(streamId) or 0,
                fuelUsedL = streamReadFloat32(streamId) or 0,
                sessionDuration = streamReadFloat32(streamId) or 0,
                operationsCount = streamReadUInt16(streamId) or 0
            }
        end
        fStat.lastCrop = fStat.lastCropName
        if fId ~= nil then
            farm.fieldStats[fId] = fStat
        end
    end

    -- Field Clusters
    if streamReadBool(streamId) then
        local clusterCount = streamReadUInt16(streamId) or 0
        farm.fieldClusters = {}
        farm.fieldClusterMembers = {}
        for _ = 1, clusterCount do
            local masterId = streamReadInt32(streamId)
            local realAreaHa = streamReadFloat32(streamId) or 0
            local memberCount = streamReadUInt16(streamId) or 0
            if masterId ~= nil then
                farm.fieldClusters[masterId] = { members = { [masterId] = true }, realAreaHa = realAreaHa }
                farm.fieldClusterMembers[masterId] = masterId
            end
            for _ = 1, memberCount do
                local mId = streamReadInt32(streamId)
                if masterId ~= nil and mId ~= nil then
                    farm.fieldClusters[masterId].members[mId] = true
                    farm.fieldClusterMembers[mId] = masterId
                end
            end
        end
    end

    -- Scanned Fields
    if streamReadBool(streamId) then
        if not self.isDelta then
            farm.scannedFields = {}
        else
            farm.scannedFields = farm.scannedFields or {}
        end
        local sfCount = streamReadUInt16(streamId) or 0
        for _ = 1, sfCount do
            local masterId = streamReadInt32(streamId)
            local realAreaHa = streamReadFloat32(streamId) or 0
            local baseXmlAreaHa = streamReadFloat32(streamId) or 0
            local isContract = streamReadBool(streamId) == true
            local isCustom = streamReadBool(streamId) == true
            local scannedYear = streamReadInt32(streamId) or 0
            local scannedDay = streamReadInt32(streamId) or 0
            local scannedPeriod = streamReadInt32(streamId) or 0
            local mCount = streamReadUInt8(streamId) or 0
            local members = {}
            for i = 1, mCount do
                members[i] = streamReadInt32(streamId) or 0
            end
            local cCount = streamReadUInt8(streamId) or 0
            local crops = {}
            for _ = 1, cCount do
                local cKey = streamReadString(streamId)
                local cName = streamReadString(streamId)
                local totHa = streamReadFloat32(streamId) or 0
                local remHa = streamReadFloat32(streamId) or 0
                local cutHa = streamReadFloat32(streamId) or 0
                local stKey = streamReadString(streamId)
                if cKey ~= nil and cKey ~= "" then
                    crops[cKey] = {
                        cropName = cName,
                        totalAreaHa = totHa,
                        remainingHa = remHa,
                        cutAreaHa = cutHa,
                        stateKey = stKey
                    }
                end
            end
            if masterId ~= nil and masterId ~= 0 then
                farm.scannedFields[masterId] = {
                    masterFieldId = masterId,
                    memberFieldIds = members,
                    realAreaHa = realAreaHa,
                    baseXmlAreaHa = baseXmlAreaHa,
                    isContract = isContract,
                    isCustom = isCustom,
                    scannedYear = scannedYear,
                    scannedDay = scannedDay,
                    scannedPeriod = scannedPeriod,
                    crops = crops,
                    lastScannedMs = g_time or 0
                }
            end
        end
    end

    -- Link client combine specs if vehicles already spawned
    if apply and g_currentMission then
        local vehicles = (g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles) or g_currentMission.vehicles
        if vehicles then
            for _, vehicle in pairs(vehicles) do
                if vehicle and type(vehicle) == "table" and vehicle.spec_rhm_Combine then
                    local vFarmId = (vehicle.getOwnerFarmId and vehicle:getOwnerFarmId()) or 1
                    if vFarmId == self.farmId and farm.combineTrips then
                        local machineKey = (RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey and RHM_HarvestTracker.getMachineKey(vehicle)) or vehicle.configFileName or
                            (vehicle.getFullName and vehicle:getFullName()) or "Harvester"
                        local mTrip = farm.combineTrips[machineKey]
                        if mTrip then
                            vehicle.spec_rhm_Combine.trip = mTrip
                        end
                    end
                end
            end
        end
    end

    if apply then self:run(connection) end
end

function RHM_HarvestSyncInitialEvent:run(connection)
    local mgr = g_realisticHarvestManager
    if mgr and mgr.harvestTracker and mgr.harvestTracker.markDataDirty then
        mgr.harvestTracker:markDataDirty()
    end
    -- Notify GUI of fresh initial state if open
    if mgr and mgr.harvestHistoryGUI and mgr.harvestHistoryGUI.isOpen then
        mgr.harvestHistoryGUI:refreshCurrentPage()
    end
end

function RHM_HarvestSyncInitialEvent.writeCropVolumes(streamId, volumes)
    local entries = {}
    for crop, liters in pairs(volumes or {}) do
        table.insert(entries, { crop = crop, liters = liters })
    end
    streamWriteUInt16(streamId, #entries)
    for _, entry in ipairs(entries) do
        streamWriteString(streamId, entry.crop)
        streamWriteFloat32(streamId, entry.liters)
    end
end

function RHM_HarvestSyncInitialEvent.readCropVolumes(streamId)
    local volumes = {}
    local count = streamReadUInt16(streamId) or 0
    for _ = 1, count do
        local crop = streamReadString(streamId)
        local liters = streamReadFloat32(streamId)
        if crop ~= nil and crop ~= "" then
            volumes[crop] = liters
        end
    end
    return volumes
end

function RHM_HarvestSyncInitialEvent.writeStatDetails(streamId, stat)
    local reasons = stat.reasons or {}
    for _, reason in ipairs({ "speed", "settings", "moisture", "wear", "slope" }) do
        streamWriteFloat32(streamId, reasons[reason] or 0)
    end
    streamWriteFloat32(streamId, stat.qualityImpSum or 0)
    streamWriteFloat32(streamId, stat.qualityCrkSum or 0)
    streamWriteFloat32(streamId, stat.qualityVolL or 0)
    streamWriteFloat32(streamId, stat.qualityWetExSum or 0)
    streamWriteFloat32(streamId, stat.elevatorQualityDelta or 0)
    streamWriteUInt16(streamId, math.max(0, math.floor(stat.gradedSalesCount or 0)))
    RHM_HarvestSyncInitialEvent.writeCropVolumes(streamId, stat.cropVolumes)
end

function RHM_HarvestSyncInitialEvent.readStatDetails(streamId, stat)
    stat.reasons = {}
    for _, reason in ipairs({ "speed", "settings", "moisture", "wear", "slope" }) do
        stat.reasons[reason] = streamReadFloat32(streamId)
    end
    stat.qualityImpSum = streamReadFloat32(streamId) or 0
    stat.qualityCrkSum = streamReadFloat32(streamId) or 0
    stat.qualityVolL = streamReadFloat32(streamId) or 0
    stat.qualityWetExSum = streamReadFloat32(streamId) or 0
    stat.elevatorQualityDelta = streamReadFloat32(streamId) or 0
    stat.gradedSalesCount = streamReadUInt16(streamId) or 0
    stat.cropVolumes = RHM_HarvestSyncInitialEvent.readCropVolumes(streamId)
end
