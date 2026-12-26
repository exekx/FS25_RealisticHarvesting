-- EN: XML save/load persistence for realisticHarvestingData.xml (harvest tracker sections)
--     plus isolated legacy key/stats migrations.
-- UA: Збереження та завантаження XML для realisticHarvestingData.xml з ізольованими міграціями.

RH_HarvestPersistence = {}

function RHM_HarvestTracker:saveToXMLFile(xmlFile, rootKey)
    local farmIndex = 0
    for farmId, farm in pairs(self.farms) do
        local farmKey = string.format("%s.farm(%d)", rootKey, farmIndex)
        setXMLInt(xmlFile, farmKey .. "#farmId", farmId)

        -- Current Trip
        local trip = farm.currentTrip
        local tripKey = farmKey .. ".currentTrip"
        setXMLInt(xmlFile, tripKey .. "#fieldId", trip.fieldId or 0)
        setXMLString(xmlFile, tripKey .. "#cropName", trip.cropName or "UNKNOWN")
        setXMLInt(xmlFile, tripKey .. "#fillTypeIndex", trip.fillTypeIndex or FillType.UNKNOWN)
        setXMLFloat(xmlFile, tripKey .. "#harvested", trip.harvestedLiters or 0)
        setXMLFloat(xmlFile, tripKey .. "#harvestedMass", trip.harvestedMassKg or 0)
        setXMLFloat(xmlFile, tripKey .. "#harvestedArea", trip.harvestedAreaHa or 0)
        setXMLFloat(xmlFile, tripKey .. "#lost", trip.lostLiters or 0)
        setXMLFloat(xmlFile, tripKey .. "#lossMoney", trip.lossMoney or 0)
        setXMLFloat(xmlFile, tripKey .. "#fuelUsedL", trip.fuelUsedL or 0)
        setXMLFloat(xmlFile, tripKey .. "#duration", trip.sessionDuration or 0)
        setXMLFloat(xmlFile, tripKey .. "#avgSpeedSum", trip.avgSpeedSum or 0)
        setXMLInt(xmlFile, tripKey .. "#avgSpeedCount", trip.avgSpeedCount or 0)
        setXMLFloat(xmlFile, tripKey .. "#avgLoadSum", trip.avgLoadSum or 0)
        setXMLInt(xmlFile, tripKey .. "#avgLoadCount", trip.avgLoadCount or 0)
        setXMLFloat(xmlFile, tripKey .. "#qualityImpSum", trip.qualityImpSum or 0)
        setXMLFloat(xmlFile, tripKey .. "#qualityCrkSum", trip.qualityCrkSum or 0)
        setXMLFloat(xmlFile, tripKey .. "#qualityVolL", trip.qualityVolL or 0)
        setXMLFloat(xmlFile, tripKey .. "#qualityWetExSum", trip.qualityWetExSum or 0)
        setXMLString(xmlFile, tripKey .. "#efficiencyRank", trip.efficiencyRank or "A")
        setXMLBool(xmlFile, tripKey .. "#isActive", trip.isActive == true)
        setXMLBool(xmlFile, tripKey .. "#isContract", trip.isContract == true)
        if trip.lastMachineKey then
            setXMLString(xmlFile, tripKey .. "#lastMachineKey", trip.lastMachineKey)
        end

        local tReasons = trip.reasons or {}
        setXMLFloat(xmlFile, tripKey .. ".reasons#speed", tReasons.speed or 0)
        setXMLFloat(xmlFile, tripKey .. ".reasons#settings", tReasons.settings or 0)
        setXMLFloat(xmlFile, tripKey .. ".reasons#moisture", tReasons.moisture or 0)
        setXMLFloat(xmlFile, tripKey .. ".reasons#wear", tReasons.wear or 0)
        setXMLFloat(xmlFile, tripKey .. ".reasons#slope", tReasons.slope or 0)

        -- Per-Combine Trip Odometers
        local combineTripsKey = farmKey .. ".combineTrips"
        local cIdx = 0
        if farm.combineTrips then
            for machineKey, mTrip in pairs(farm.combineTrips) do
                local mKey = string.format("%s.combine(%d)", combineTripsKey, cIdx)
                setXMLString(xmlFile, mKey .. "#machineKey", machineKey)
                setXMLInt(xmlFile, mKey .. "#fieldId", mTrip.fieldId or 0)
                setXMLString(xmlFile, mKey .. "#cropName", mTrip.cropName or "--")
                setXMLInt(xmlFile, mKey .. "#fillTypeIndex", mTrip.fillTypeIndex or FillType.UNKNOWN)
                setXMLFloat(xmlFile, mKey .. "#harvested", mTrip.harvestedLiters or 0)
                setXMLFloat(xmlFile, mKey .. "#harvestedMass", mTrip.harvestedMassKg or 0)
                setXMLFloat(xmlFile, mKey .. "#harvestedArea", mTrip.harvestedAreaHa or 0)
                setXMLFloat(xmlFile, mKey .. "#lost", mTrip.lostLiters or 0)
                setXMLFloat(xmlFile, mKey .. "#lossMoney", mTrip.lossMoney or 0)
                setXMLFloat(xmlFile, mKey .. "#fuelUsedL", mTrip.fuelUsedL or 0)
                setXMLFloat(xmlFile, mKey .. "#duration", mTrip.sessionDuration or 0)
                setXMLFloat(xmlFile, mKey .. "#avgSpeedSum", mTrip.avgSpeedSum or 0)
                setXMLInt(xmlFile, mKey .. "#avgSpeedCount", mTrip.avgSpeedCount or 0)
                setXMLFloat(xmlFile, mKey .. "#avgLoadSum", mTrip.avgLoadSum or 0)
                setXMLInt(xmlFile, mKey .. "#avgLoadCount", mTrip.avgLoadCount or 0)
                setXMLFloat(xmlFile, mKey .. "#qualityImpSum", mTrip.qualityImpSum or 0)
                setXMLFloat(xmlFile, mKey .. "#qualityCrkSum", mTrip.qualityCrkSum or 0)
                setXMLFloat(xmlFile, mKey .. "#qualityVolL", mTrip.qualityVolL or 0)
                setXMLFloat(xmlFile, mKey .. "#qualityWetExSum", mTrip.qualityWetExSum or 0)
                setXMLString(xmlFile, mKey .. "#efficiencyRank", mTrip.efficiencyRank or "A")
                setXMLBool(xmlFile, mKey .. "#isActive", mTrip.isActive == true)
                setXMLBool(xmlFile, mKey .. "#isContract", mTrip.isContract == true)

                if mTrip.reasons then
                    setXMLFloat(xmlFile, mKey .. ".reasons#speed", mTrip.reasons.speed or 0)
                    setXMLFloat(xmlFile, mKey .. ".reasons#settings", mTrip.reasons.settings or 0)
                    setXMLFloat(xmlFile, mKey .. ".reasons#moisture", mTrip.reasons.moisture or 0)
                    setXMLFloat(xmlFile, mKey .. ".reasons#wear", mTrip.reasons.wear or 0)
                    setXMLFloat(xmlFile, mKey .. ".reasons#slope", mTrip.reasons.slope or 0)
                end
                cIdx = cIdx + 1
            end
        end

        -- Farm Settings
        local setKey = farmKey .. ".farmSettings"
        local fSettings = farm.farmSettings or {}
        setXMLBool(xmlFile, setKey .. "#aiSpeedLimiter", fSettings.aiSpeedLimiter == true)
        setXMLFloat(xmlFile, setKey .. "#aiMaxLossPct", fSettings.aiMaxLossPct or 2.0)
        setXMLBool(xmlFile, setKey .. "#volunteerCrops", fSettings.volunteerCrops == true)
        setXMLBool(xmlFile, setKey .. "#autoResetOnFieldChange", fSettings.autoResetOnFieldChange == true)
        setXMLInt(xmlFile, setKey .. "#autoResetMode", fSettings.autoResetMode or 1)

        -- Fleet Stats (exclude contract/mission and temporary leased combines)
        local fleetKey = farmKey .. ".fleetStats"
        local vIdx = 0
        for key, v in pairs(farm.fleetStats) do
            local isRented = v.isMission or v.isLeased or v.isRental or RHM_HarvestTracker.isMissionCombine(nil, v.name, key)
            if not isRented then
                local vKey = string.format("%s.vehicle(%d)", fleetKey, vIdx)
                setXMLString(xmlFile, vKey .. "#key", key)
                setXMLString(xmlFile, vKey .. "#name", v.name or "Harvester")
                setXMLFloat(xmlFile, vKey .. "#workHours", (v.workSeconds or 0) / 3600.0)
                setXMLFloat(xmlFile, vKey .. "#totalHarvested", v.totalHarvested or 0)
                setXMLFloat(xmlFile, vKey .. "#totalLost", v.totalLost or 0)
                vIdx = vIdx + 1
            end
        end

        -- Yearly Statistics (per-season continuous aggregate)
        local yearKey = farmKey .. ".yearlyStats"
        local yIdx = 0
        if farm.yearlyStats then
            for y, yStat in pairs(farm.yearlyStats) do
                local sKey = string.format("%s.season(%d)", yearKey, yIdx)
                setXMLInt(xmlFile, sKey .. "#year", yStat.year or y or 1)
                setXMLFloat(xmlFile, sKey .. "#harvested", yStat.harvestedLiters or 0)
                setXMLFloat(xmlFile, sKey .. "#harvestedMass", yStat.harvestedMassKg or 0)
                setXMLFloat(xmlFile, sKey .. "#harvestedArea", yStat.harvestedAreaHa or 0)
                setXMLFloat(xmlFile, sKey .. "#lost", yStat.lostLiters or 0)
                setXMLFloat(xmlFile, sKey .. "#lossMoney", yStat.lossMoney or 0)
                setXMLFloat(xmlFile, sKey .. "#fuelUsedL", yStat.fuelUsedL or 0)
                setXMLFloat(xmlFile, sKey .. "#duration", yStat.sessionDuration or 0)
                setXMLFloat(xmlFile, sKey .. "#avgSpeedSum", yStat.avgSpeedSum or 0)
                setXMLInt(xmlFile, sKey .. "#avgSpeedCount", yStat.avgSpeedCount or 0)
                setXMLFloat(xmlFile, sKey .. "#avgLoadSum", yStat.avgLoadSum or 0)
                setXMLInt(xmlFile, sKey .. "#avgLoadCount", yStat.avgLoadCount or 0)
                setXMLInt(xmlFile, sKey .. "#fieldOperations", yStat.fieldOperations or 0)
                setXMLFloat(xmlFile, sKey .. "#qualityImpSum", yStat.qualityImpSum or 0)
                setXMLFloat(xmlFile, sKey .. "#qualityCrkSum", yStat.qualityCrkSum or 0)
                setXMLFloat(xmlFile, sKey .. "#qualityVolL", yStat.qualityVolL or 0)
                setXMLFloat(xmlFile, sKey .. "#qualityWetExSum", yStat.qualityWetExSum or 0)
                setXMLFloat(xmlFile, sKey .. "#elevatorQualityDelta", yStat.elevatorQualityDelta or 0)
                setXMLInt(xmlFile, sKey .. "#gradedSalesCount", yStat.gradedSalesCount or 0)

                if yStat.reasons then
                    setXMLFloat(xmlFile, sKey .. ".reasons#speed", yStat.reasons.speed or 0)
                    setXMLFloat(xmlFile, sKey .. ".reasons#settings", yStat.reasons.settings or 0)
                    setXMLFloat(xmlFile, sKey .. ".reasons#moisture", yStat.reasons.moisture or 0)
                    setXMLFloat(xmlFile, sKey .. ".reasons#wear", yStat.reasons.wear or 0)
                    setXMLFloat(xmlFile, sKey .. ".reasons#slope", yStat.reasons.slope or 0)
                end

                if yStat.cropVolumes then
                    local cIdx = 0
                    for cName, cLit in pairs(yStat.cropVolumes) do
                        local cKey = string.format("%s.crops.crop(%d)", sKey, cIdx)
                        setXMLString(xmlFile, cKey .. "#name", cName)
                        setXMLFloat(xmlFile, cKey .. "#liters", cLit)
                        cIdx = cIdx + 1
                    end
                end
                yIdx = yIdx + 1
            end
        end

        -- Field Statistics (per-field cumulative)
        local fieldsKey = farmKey .. ".fieldStats"
        local fIdx = 0
        if farm.fieldStats then
            for fieldId, fStat in pairs(farm.fieldStats) do
                local fKey = string.format("%s.field(%d)", fieldsKey, fIdx)
                setXMLInt(xmlFile, fKey .. "#fieldId", fieldId or fStat.fieldId or 0)
                setXMLFloat(xmlFile, fKey .. "#harvested", fStat.harvestedLiters or 0)
                setXMLFloat(xmlFile, fKey .. "#harvestedMass", fStat.harvestedMassKg or 0)
                setXMLFloat(xmlFile, fKey .. "#harvestedArea", fStat.harvestedAreaHa or 0)
                setXMLFloat(xmlFile, fKey .. "#duration", fStat.sessionDuration or 0)
                setXMLFloat(xmlFile, fKey .. "#lost", fStat.lostLiters or 0)
                setXMLFloat(xmlFile, fKey .. "#lossMoney", fStat.lossMoney or 0)
                setXMLFloat(xmlFile, fKey .. "#fuelUsedL", fStat.fuelUsedL or 0)
                setXMLInt(xmlFile, fKey .. "#operationsCount", fStat.operationsCount or 0)
                setXMLBool(xmlFile, fKey .. "#isContract", fStat.isContract == true)
                setXMLString(xmlFile, fKey .. "#lastCropName", fStat.lastCropName or fStat.lastCrop or "--")
                setXMLFloat(xmlFile, fKey .. "#avgSpeedSum", fStat.avgSpeedSum or 0)
                setXMLInt(xmlFile, fKey .. "#avgSpeedCount", fStat.avgSpeedCount or 0)
                setXMLFloat(xmlFile, fKey .. "#avgLoadSum", fStat.avgLoadSum or 0)
                setXMLInt(xmlFile, fKey .. "#avgLoadCount", fStat.avgLoadCount or 0)
                setXMLInt(xmlFile, fKey .. "#lastYear", fStat.lastYear or 1)
                setXMLFloat(xmlFile, fKey .. "#qualityImpSum", fStat.qualityImpSum or 0)
                setXMLFloat(xmlFile, fKey .. "#qualityCrkSum", fStat.qualityCrkSum or 0)
                setXMLFloat(xmlFile, fKey .. "#qualityVolL", fStat.qualityVolL or 0)
                setXMLFloat(xmlFile, fKey .. "#qualityWetExSum", fStat.qualityWetExSum or 0)
                local r = fStat.reasons or {}
                setXMLFloat(xmlFile, fKey .. "#reasonSpeed", r.speed or 0)
                setXMLFloat(xmlFile, fKey .. "#reasonSettings", r.settings or 0)
                setXMLFloat(xmlFile, fKey .. "#reasonMoisture", r.moisture or 0)
                setXMLFloat(xmlFile, fKey .. "#reasonWear", r.wear or 0)
                setXMLFloat(xmlFile, fKey .. "#reasonSlope", r.slope or 0)
                if fStat.cropVolumes then
                    local cvIdx = 0
                    for cName, cLit in pairs(fStat.cropVolumes) do
                        local cKey = string.format("%s.crops.crop(%d)", fKey, cvIdx)
                        setXMLString(xmlFile, cKey .. "#name", cName)
                        setXMLFloat(xmlFile, cKey .. "#liters", cLit or 0)
                        cvIdx = cvIdx + 1
                    end
                end
                if fStat.strawStats and ((fStat.strawStats.harvestedLiters or 0) > 0 or (fStat.strawStats.harvestedAreaHa or 0) > 0) then
                    local ss = fStat.strawStats
                    local sPath = fKey .. ".straw"
                    setXMLFloat(xmlFile, sPath .. "#harvested", ss.harvestedLiters or 0)
                    setXMLFloat(xmlFile, sPath .. "#harvestedMass", ss.harvestedMassKg or 0)
                    setXMLFloat(xmlFile, sPath .. "#harvestedArea", ss.harvestedAreaHa or 0)
                    setXMLFloat(xmlFile, sPath .. "#lost", ss.lostLiters or 0)
                    setXMLFloat(xmlFile, sPath .. "#lossMoney", ss.lossMoney or 0)
                    setXMLFloat(xmlFile, sPath .. "#fuelUsedL", ss.fuelUsedL or 0)
                    setXMLFloat(xmlFile, sPath .. "#duration", ss.sessionDuration or 0)
                    setXMLInt(xmlFile, sPath .. "#operationsCount", ss.operationsCount or 0)
                end
                fIdx = fIdx + 1
            end
        end

        -- Season History (archive)
        local histKey = farmKey .. ".seasonHistory"
        for hIdx, entry in ipairs(farm.seasonHistory or {}) do
            local eKey = string.format("%s.entry(%d)", histKey, hIdx - 1)
            setXMLInt(xmlFile, eKey .. "#year", entry.year or 1)
            setXMLInt(xmlFile, eKey .. "#fieldId", entry.fieldId or 0)
            setXMLBool(xmlFile, eKey .. "#isContract", entry.isContract == true)
            setXMLString(xmlFile, eKey .. "#cropName", entry.cropName or "UNKNOWN")
            setXMLFloat(xmlFile, eKey .. "#harvested", entry.harvested or 0)
            setXMLFloat(xmlFile, eKey .. "#harvestedMass", entry.harvestedMassKg or 0)
            setXMLFloat(xmlFile, eKey .. "#lost", entry.lost or 0)
            setXMLFloat(xmlFile, eKey .. "#lossMoney", entry.lossMoney or 0)
            setXMLFloat(xmlFile, eKey .. "#fuelUsed", entry.fuelUsed or 0)
            setXMLFloat(xmlFile, eKey .. "#duration", entry.sessionDuration or 0)
            setXMLFloat(xmlFile, eKey .. "#areaHa", entry.areaHa or 0)
            setXMLFloat(xmlFile, eKey .. "#qualityImpSum", entry.qualityImpSum or 0)
            setXMLFloat(xmlFile, eKey .. "#qualityCrkSum", entry.qualityCrkSum or 0)
            setXMLFloat(xmlFile, eKey .. "#qualityVolL", entry.qualityVolL or 0)
            setXMLFloat(xmlFile, eKey .. "#qualityWetExSum", entry.qualityWetExSum or 0)
            setXMLString(xmlFile, eKey .. "#efficiencyRank", entry.efficiencyRank or "A")
            setXMLString(xmlFile, eKey .. "#dominantReason", entry.dominantReason or "speed")
            setXMLString(xmlFile, eKey .. "#machineName", entry.machineName or "")
            setXMLString(xmlFile, eKey .. "#machineKey", entry.machineKey or "")
        end

        -- Field Clusters (Merged fields persistence)
        local clusterKey = farmKey .. ".fieldClusters"
        local clIdx = 0
        if farm.fieldClusters then
            for masterId, cluster in pairs(farm.fieldClusters) do
                local cEntryKey = string.format("%s.cluster(%d)", clusterKey, clIdx)
                setXMLInt(xmlFile, cEntryKey .. "#masterId", masterId)
                if cluster.realAreaHa and cluster.realAreaHa > 0.01 then
                    setXMLFloat(xmlFile, cEntryKey .. "#realAreaHa", cluster.realAreaHa)
                end
                local mIdx = 0
                if cluster.members then
                    for memberId, _ in pairs(cluster.members) do
                        local mEntryKey = string.format("%s.member(%d)", cEntryKey, mIdx)
                        setXMLInt(xmlFile, mEntryKey .. "#fieldId", memberId)
                        mIdx = mIdx + 1
                    end
                end
                clIdx = clIdx + 1
            end
        end

        -- Scanned Fields (Ground-truth real area & per-crop standing area persistence)
        local scannedKey = farmKey .. ".scannedFields"
        local sfIdx = 0
        if farm.scannedFields then
            for masterId, sf in pairs(farm.scannedFields) do
                local sEntryKey = string.format("%s.field(%d)", scannedKey, sfIdx)
                setXMLInt(xmlFile, sEntryKey .. "#masterId", masterId)
                setXMLFloat(xmlFile, sEntryKey .. "#realAreaHa", sf.realAreaHa or 0)
                setXMLFloat(xmlFile, sEntryKey .. "#baseXmlAreaHa", sf.baseXmlAreaHa or 0)
                setXMLBool(xmlFile, sEntryKey .. "#isContract", sf.isContract == true)
                setXMLBool(xmlFile, sEntryKey .. "#isCustom", sf.isCustom == true)
                setXMLInt(xmlFile, sEntryKey .. "#scannedYear", sf.scannedYear or 1)
                setXMLInt(xmlFile, sEntryKey .. "#scannedDay", sf.scannedDay or 1)
                setXMLInt(xmlFile, sEntryKey .. "#scannedPeriod", sf.scannedPeriod or 1)
                local memStr = (sf.memberFieldIds and #sf.memberFieldIds > 0) and table.concat(sf.memberFieldIds, ",") or ""
                setXMLString(xmlFile, sEntryKey .. "#members", memStr)
                local cIdx = 0
                if sf.crops then
                    for cKey, cInfo in pairs(sf.crops) do
                        local cEntryKey = string.format("%s.crop(%d)", sEntryKey, cIdx)
                        setXMLString(xmlFile, cEntryKey .. "#key", cKey)
                        setXMLString(xmlFile, cEntryKey .. "#cropName", cInfo.cropName or cKey)
                        setXMLFloat(xmlFile, cEntryKey .. "#totalAreaHa", cInfo.totalAreaHa or 0)
                        setXMLFloat(xmlFile, cEntryKey .. "#remainingHa", cInfo.remainingHa or 0)
                        setXMLFloat(xmlFile, cEntryKey .. "#cutAreaHa", cInfo.cutAreaHa or 0)
                        setXMLString(xmlFile, cEntryKey .. "#stateKey", cInfo.stateKey or "growing")
                        cIdx = cIdx + 1
                    end
                end
                sfIdx = sfIdx + 1
            end
        end

        farmIndex = farmIndex + 1
    end
end

function RHM_HarvestTracker:loadFromXMLFile(xmlFile, rootKey)
    local env = g_currentMission and g_currentMission.environment
    local missionInfo = g_currentMission and g_currentMission.missionInfo
    local savedYear = getXMLInt(xmlFile, rootKey .. "#savedYear") or 0
    local savedPlayTime = getXMLFloat(xmlFile, rootKey .. "#savedPlayTime") or 0
    local curYear = (env and env.currentYear) or 0
    local curPlayTime = (missionInfo and missionInfo.playTime) or 0
    local isRollbackDetected = (savedPlayTime > 0 and curPlayTime > 0 and savedPlayTime > (curPlayTime + 2.0))
        or (savedYear > 0 and curYear > 0 and savedYear > curYear)
    self._lastLoadWasRollback = isRollbackDetected
    if isRollbackDetected then
        Logging.devWarning("RHM [LOAD]: Savegame epoch mismatch (savedPlayTime=%.1f > curPlayTime=%.1f or year %d > %d) -> marking field caches for terrain rescan.",
            savedPlayTime, curPlayTime, savedYear, curYear)
    end

    local farmIndex = 0
    while true do
        local farmKey = string.format("%s.farm(%d)", rootKey, farmIndex)
        if not hasXMLProperty(xmlFile, farmKey) then
            break
        end

        local farmId = getXMLInt(xmlFile, farmKey .. "#farmId") or 1
        local farm = self:getFarmData(farmId)

        -- Current Trip
        local tripKey = farmKey .. ".currentTrip"
        if hasXMLProperty(xmlFile, tripKey) then
            farm.currentTrip.fieldId = getXMLInt(xmlFile, tripKey .. "#fieldId") or 0
            farm.currentTrip.cropName = getXMLString(xmlFile, tripKey .. "#cropName") or "UNKNOWN"
            farm.currentTrip.fillTypeIndex = getXMLInt(xmlFile, tripKey .. "#fillTypeIndex") or FillType.UNKNOWN
            farm.currentTrip.harvestedLiters = getXMLFloat(xmlFile, tripKey .. "#harvested") or 0
            farm.currentTrip.harvestedMassKg = getXMLFloat(xmlFile, tripKey .. "#harvestedMass") or 0
            farm.currentTrip.harvestedAreaHa = getXMLFloat(xmlFile, tripKey .. "#harvestedArea") or 0
            farm.currentTrip.lostLiters = getXMLFloat(xmlFile, tripKey .. "#lost") or 0
            farm.currentTrip.lossMoney = getXMLFloat(xmlFile, tripKey .. "#lossMoney") or 0
            farm.currentTrip.fuelUsedL = getXMLFloat(xmlFile, tripKey .. "#fuelUsedL") or 0
            farm.currentTrip.sessionDuration = getXMLFloat(xmlFile, tripKey .. "#duration") or 0
            farm.currentTrip.avgSpeedSum = getXMLFloat(xmlFile, tripKey .. "#avgSpeedSum") or 0
            farm.currentTrip.avgSpeedCount = getXMLInt(xmlFile, tripKey .. "#avgSpeedCount") or 0
            farm.currentTrip.avgLoadSum = getXMLFloat(xmlFile, tripKey .. "#avgLoadSum") or 0
            farm.currentTrip.avgLoadCount = getXMLInt(xmlFile, tripKey .. "#avgLoadCount") or 0
            farm.currentTrip.qualityImpSum = getXMLFloat(xmlFile, tripKey .. "#qualityImpSum") or 0
            farm.currentTrip.qualityCrkSum = getXMLFloat(xmlFile, tripKey .. "#qualityCrkSum") or 0
            farm.currentTrip.qualityVolL = getXMLFloat(xmlFile, tripKey .. "#qualityVolL") or 0
            farm.currentTrip.qualityWetExSum = getXMLFloat(xmlFile, tripKey .. "#qualityWetExSum") or 0
            farm.currentTrip.efficiencyRank = getXMLString(xmlFile, tripKey .. "#efficiencyRank") or "A"
            farm.currentTrip.isActive = false
            farm.currentTrip.isContract = getXMLBool(xmlFile, tripKey .. "#isContract") or false
            farm.currentTrip.lastMachineKey = getXMLString(xmlFile, tripKey .. "#lastMachineKey")

            farm.currentTrip.reasons.speed = getXMLFloat(xmlFile, tripKey .. ".reasons#speed") or 0
            farm.currentTrip.reasons.settings = getXMLFloat(xmlFile, tripKey .. ".reasons#settings") or 0
            farm.currentTrip.reasons.moisture = getXMLFloat(xmlFile, tripKey .. ".reasons#moisture") or 0
            farm.currentTrip.reasons.wear = getXMLFloat(xmlFile, tripKey .. ".reasons#wear") or 0
            farm.currentTrip.reasons.slope = getXMLFloat(xmlFile, tripKey .. ".reasons#slope") or 0

            local totalBio = farm.currentTrip.harvestedLiters + farm.currentTrip.lostLiters
            local lossPct = (totalBio > 0) and ((farm.currentTrip.lostLiters / totalBio) * 100.0) or 0
            farm.currentTrip.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(lossPct)
        end

        -- Per-Combine Trip Odometers
        local combineTripsKey = farmKey .. ".combineTrips"
        farm.combineTrips = farm.combineTrips or {}
        local cIdx = 0
        while true do
            local mKey = string.format("%s.combine(%d)", combineTripsKey, cIdx)
            if not hasXMLProperty(xmlFile, mKey) then break end
            local machineKey = getXMLString(xmlFile, mKey .. "#machineKey")
            if machineKey and machineKey ~= "" then
                local mCrop = getXMLString(xmlFile, mKey .. "#cropName") or "--"
                local mHarvL = getXMLFloat(xmlFile, mKey .. "#harvested") or 0
                local mAreaHa = getXMLFloat(xmlFile, mKey .. "#harvestedArea") or 0
                local isEmptyNet = (machineKey:find("_net%d+$") ~= nil) and mHarvL <= 0.1 and mAreaHa <= 0.001
                if not isEmptyNet then
                    local mMassKg = getXMLFloat(xmlFile, mKey .. "#harvestedMass") or 0
                    if RHM_HarvestTracker.isStrawCropName(mCrop) then
                        mMassKg = RHM_HarvestTracker.sanitizeStrawMassKg(mHarvL, mMassKg, mCrop)
                    end
                    if RHM_HarvestTracker.isNonCropUtilityName(mCrop) then
                        mCrop = "--"
                    end
                    local mTrip = {
                        fieldId = getXMLInt(xmlFile, mKey .. "#fieldId") or 0,
                        cropName = mCrop,
                        fillTypeIndex = getXMLInt(xmlFile, mKey .. "#fillTypeIndex") or FillType.UNKNOWN,
                        harvestedLiters = mHarvL,
                        harvestedMassKg = mMassKg,
                        harvestedAreaHa = mAreaHa,
                        lostLiters = getXMLFloat(xmlFile, mKey .. "#lost") or 0,
                        lossMoney = getXMLFloat(xmlFile, mKey .. "#lossMoney") or 0,
                        fuelUsedL = getXMLFloat(xmlFile, mKey .. "#fuelUsedL") or 0,
                        sessionDuration = getXMLFloat(xmlFile, mKey .. "#duration") or 0,
                        avgSpeedSum = getXMLFloat(xmlFile, mKey .. "#avgSpeedSum") or 0,
                        avgSpeedCount = getXMLInt(xmlFile, mKey .. "#avgSpeedCount") or 0,
                        avgLoadSum = getXMLFloat(xmlFile, mKey .. "#avgLoadSum") or 0,
                        avgLoadCount = getXMLInt(xmlFile, mKey .. "#avgLoadCount") or 0,
                        qualityImpSum = getXMLFloat(xmlFile, mKey .. "#qualityImpSum") or 0,
                        qualityCrkSum = getXMLFloat(xmlFile, mKey .. "#qualityCrkSum") or 0,
                        qualityVolL = getXMLFloat(xmlFile, mKey .. "#qualityVolL") or 0,
                        qualityWetExSum = getXMLFloat(xmlFile, mKey .. "#qualityWetExSum") or 0,
                        efficiencyRank = getXMLString(xmlFile, mKey .. "#efficiencyRank") or "A",
                        isActive = false,
                        isContract = getXMLBool(xmlFile, mKey .. "#isContract") or false,
                        reasons = {
                            speed = getXMLFloat(xmlFile, mKey .. ".reasons#speed") or 0,
                            settings = getXMLFloat(xmlFile, mKey .. ".reasons#settings") or 0,
                            moisture = getXMLFloat(xmlFile, mKey .. ".reasons#moisture") or 0,
                            wear = getXMLFloat(xmlFile, mKey .. ".reasons#wear") or 0,
                            slope = getXMLFloat(xmlFile, mKey .. ".reasons#slope") or 0
                        }
                    }
                    farm.combineTrips[machineKey] = mTrip
                end
            end
            cIdx = cIdx + 1
        end

        -- Farm Settings
        local setKey = farmKey .. ".farmSettings"
        if hasXMLProperty(xmlFile, setKey) then
            local aiLim = getXMLBool(xmlFile, setKey .. "#aiSpeedLimiter")
            if aiLim ~= nil then farm.farmSettings.aiSpeedLimiter = aiLim end
            local aiLoss = getXMLFloat(xmlFile, setKey .. "#aiMaxLossPct")
            if aiLoss ~= nil then farm.farmSettings.aiMaxLossPct = aiLoss end
            local vol = getXMLBool(xmlFile, setKey .. "#volunteerCrops")
            if vol ~= nil then farm.farmSettings.volunteerCrops = vol end
            local autoRes = getXMLBool(xmlFile, setKey .. "#autoResetOnFieldChange")
            if autoRes ~= nil then farm.farmSettings.autoResetOnFieldChange = autoRes end
            local autoMode = getXMLInt(xmlFile, setKey .. "#autoResetMode")
            if autoMode ~= nil then
                farm.farmSettings.autoResetMode = autoMode
            elseif autoRes ~= nil then
                farm.farmSettings.autoResetMode = autoRes and 1 or 3
            end
        end

        -- Fleet Stats
        local fleetKey = farmKey .. ".fleetStats"
        local vIdx = 0
        while true do
            local vKey = string.format("%s.vehicle(%d)", fleetKey, vIdx)
            if not hasXMLProperty(xmlFile, vKey) then break end
            local key = getXMLString(xmlFile, vKey .. "#key") or ("v" .. vIdx)
            local name = getXMLString(xmlFile, vKey .. "#name") or "Harvester"
            local workHours = getXMLFloat(xmlFile, vKey .. "#workHours") or 0
            local totHarvest = getXMLFloat(xmlFile, vKey .. "#totalHarvested") or 0
            local totLost = getXMLFloat(xmlFile, vKey .. "#totalLost") or 0

            -- Skip contract / mission rental vehicles from savegame fleet
            if not RHM_HarvestTracker.isMissionCombine(nil, name, key) then
                farm.fleetStats[key] = {
                    name = name,
                    workSeconds = workHours * 3600.0,
                    totalHarvested = totHarvest,
                    totalLost = totLost
                }
            end
            vIdx = vIdx + 1
        end

        -- Yearly Statistics
        local yearKey = farmKey .. ".yearlyStats"
        local yIdx = 0
        farm.yearlyStats = farm.yearlyStats or {}
        while true do
            local sKey = string.format("%s.season(%d)", yearKey, yIdx)
            if not hasXMLProperty(xmlFile, sKey) then break end
            local y = getXMLInt(xmlFile, sKey .. "#year") or 1
            local stat = {
                year = y,
                harvestedLiters = getXMLFloat(xmlFile, sKey .. "#harvested") or 0,
                harvestedMassKg = getXMLFloat(xmlFile, sKey .. "#harvestedMass") or 0,
                harvestedAreaHa = getXMLFloat(xmlFile, sKey .. "#harvestedArea") or 0,
                lostLiters = getXMLFloat(xmlFile, sKey .. "#lost") or 0,
                lossMoney = getXMLFloat(xmlFile, sKey .. "#lossMoney") or 0,
                fuelUsedL = getXMLFloat(xmlFile, sKey .. "#fuelUsedL") or 0,
                sessionDuration = getXMLFloat(xmlFile, sKey .. "#duration") or 0,
                avgSpeedSum = getXMLFloat(xmlFile, sKey .. "#avgSpeedSum") or 0,
                avgSpeedCount = getXMLInt(xmlFile, sKey .. "#avgSpeedCount") or 0,
                avgLoadSum = getXMLFloat(xmlFile, sKey .. "#avgLoadSum") or 0,
                avgLoadCount = getXMLInt(xmlFile, sKey .. "#avgLoadCount") or 0,
                fieldOperations = getXMLInt(xmlFile, sKey .. "#fieldOperations") or 0,
                qualityImpSum = getXMLFloat(xmlFile, sKey .. "#qualityImpSum") or 0,
                qualityCrkSum = getXMLFloat(xmlFile, sKey .. "#qualityCrkSum") or 0,
                qualityVolL = getXMLFloat(xmlFile, sKey .. "#qualityVolL") or 0,
                qualityWetExSum = getXMLFloat(xmlFile, sKey .. "#qualityWetExSum") or 0,
                elevatorQualityDelta = getXMLFloat(xmlFile, sKey .. "#elevatorQualityDelta") or 0,
                gradedSalesCount = getXMLInt(xmlFile, sKey .. "#gradedSalesCount") or 0,
                reasons = {
                    speed = getXMLFloat(xmlFile, sKey .. ".reasons#speed") or 0,
                    settings = getXMLFloat(xmlFile, sKey .. ".reasons#settings") or 0,
                    moisture = getXMLFloat(xmlFile, sKey .. ".reasons#moisture") or 0,
                    wear = getXMLFloat(xmlFile, sKey .. ".reasons#wear") or 0,
                    slope = getXMLFloat(xmlFile, sKey .. ".reasons#slope") or 0
                },
                cropVolumes = {}
            }

            local cIdx = 0
            while true do
                local cKey = string.format("%s.crops.crop(%d)", sKey, cIdx)
                if not hasXMLProperty(xmlFile, cKey) then break end
                local cName = getXMLString(xmlFile, cKey .. "#name")
                local cLit = getXMLFloat(xmlFile, cKey .. "#liters") or 0
                if cName and cName ~= "" and not RHM_HarvestTracker.isNonCropUtilityName(cName) then
                    stat.cropVolumes[cName] = cLit
                end
                cIdx = cIdx + 1
            end

            farm.yearlyStats[y] = stat
            yIdx = yIdx + 1
        end

        -- Season History
        local histKey = farmKey .. ".seasonHistory"
        local hIdx = 0
        farm.seasonHistory = {}
        while true do
            local eKey = string.format("%s.entry(%d)", histKey, hIdx)
            if not hasXMLProperty(xmlFile, eKey) then break end
            local eCrop = getXMLString(xmlFile, eKey .. "#cropName") or "UNKNOWN"
            local eHarv = getXMLFloat(xmlFile, eKey .. "#harvested") or 0
            local eMass = getXMLFloat(xmlFile, eKey .. "#harvestedMass") or 0
            if RHM_HarvestTracker.isStrawCropName(eCrop) then
                eMass = RHM_HarvestTracker.sanitizeStrawMassKg(eHarv, eMass, eCrop)
            end
            table.insert(farm.seasonHistory, {
                year = getXMLInt(xmlFile, eKey .. "#year") or 1,
                fieldId = getXMLInt(xmlFile, eKey .. "#fieldId") or 0,
                isContract = getXMLBool(xmlFile, eKey .. "#isContract") or false,
                cropName = eCrop,
                harvested = eHarv,
                harvestedMassKg = eMass,
                lost = getXMLFloat(xmlFile, eKey .. "#lost") or 0,
                lossMoney = getXMLFloat(xmlFile, eKey .. "#lossMoney") or 0,
                fuelUsed = getXMLFloat(xmlFile, eKey .. "#fuelUsed") or 0,
                sessionDuration = getXMLFloat(xmlFile, eKey .. "#duration") or 0,
                areaHa = getXMLFloat(xmlFile, eKey .. "#areaHa") or 0,
                qualityImpSum = getXMLFloat(xmlFile, eKey .. "#qualityImpSum") or 0,
                qualityCrkSum = getXMLFloat(xmlFile, eKey .. "#qualityCrkSum") or 0,
                qualityVolL = getXMLFloat(xmlFile, eKey .. "#qualityVolL") or 0,
                qualityWetExSum = getXMLFloat(xmlFile, eKey .. "#qualityWetExSum") or 0,
                efficiencyRank = getXMLString(xmlFile, eKey .. "#efficiencyRank") or "A",
                dominantReason = getXMLString(xmlFile, eKey .. "#dominantReason") or "speed",
                machineName = RHM_HarvestTracker.stripHelperSuffix(getXMLString(xmlFile, eKey .. "#machineName") or ""),
                machineKey = getXMLString(xmlFile, eKey .. "#machineKey") or ""
            })
            hIdx = hIdx + 1
        end
        RHM_HarvestTracker.compactUnnamedSeasonHistory(farm.seasonHistory)

        -- Field Stats
        local fieldsKey = farmKey .. ".fieldStats"
        local fIdx = 0
        farm.fieldStats = farm.fieldStats or {}
        while true do
            local fKey = string.format("%s.field(%d)", fieldsKey, fIdx)
            if not hasXMLProperty(xmlFile, fKey) then break end
            local fId = getXMLInt(xmlFile, fKey .. "#fieldId") or 0
            if fId ~= 0 then
                farm.fieldStats[fId] = {
                    fieldId = fId,
                    harvestedLiters = getXMLFloat(xmlFile, fKey .. "#harvested") or 0,
                    harvestedMassKg = getXMLFloat(xmlFile, fKey .. "#harvestedMass") or 0,
                    harvestedAreaHa = getXMLFloat(xmlFile, fKey .. "#harvestedArea") or 0,
                    sessionDuration = getXMLFloat(xmlFile, fKey .. "#duration") or 0,
                    lostLiters = getXMLFloat(xmlFile, fKey .. "#lost") or 0,
                    lossMoney = getXMLFloat(xmlFile, fKey .. "#lossMoney") or 0,
                    fuelUsedL = getXMLFloat(xmlFile, fKey .. "#fuelUsedL") or 0,
                    operationsCount = getXMLInt(xmlFile, fKey .. "#operationsCount") or 0,
                    isContract = getXMLBool(xmlFile, fKey .. "#isContract") or false,
                    lastCropName = getXMLString(xmlFile, fKey .. "#lastCropName") or "--",
                    lastCrop = getXMLString(xmlFile, fKey .. "#lastCropName") or "--",
                    avgSpeedSum = getXMLFloat(xmlFile, fKey .. "#avgSpeedSum") or 0,
                    avgSpeedCount = getXMLInt(xmlFile, fKey .. "#avgSpeedCount") or 0,
                    avgLoadSum = getXMLFloat(xmlFile, fKey .. "#avgLoadSum") or 0,
                    avgLoadCount = getXMLInt(xmlFile, fKey .. "#avgLoadCount") or 0,
                    lastYear = getXMLInt(xmlFile, fKey .. "#lastYear") or 1,
                    qualityImpSum = getXMLFloat(xmlFile, fKey .. "#qualityImpSum") or 0,
                    qualityCrkSum = getXMLFloat(xmlFile, fKey .. "#qualityCrkSum") or 0,
                    qualityVolL = getXMLFloat(xmlFile, fKey .. "#qualityVolL") or 0,
                    qualityWetExSum = getXMLFloat(xmlFile, fKey .. "#qualityWetExSum") or 0,
                    reasons = {
                        speed = getXMLFloat(xmlFile, fKey .. "#reasonSpeed") or 0,
                        settings = getXMLFloat(xmlFile, fKey .. "#reasonSettings") or 0,
                        moisture = getXMLFloat(xmlFile, fKey .. "#reasonMoisture") or 0,
                        wear = getXMLFloat(xmlFile, fKey .. "#reasonWear") or 0,
                        slope = getXMLFloat(xmlFile, fKey .. "#reasonSlope") or 0
                    },
                    cropVolumes = {}
                }

                local cvIdx = 0
                while true do
                    local cKey = string.format("%s.crops.crop(%d)", fKey, cvIdx)
                    if not hasXMLProperty(xmlFile, cKey) then break end
                    local cName = getXMLString(xmlFile, cKey .. "#name")
                    local cLit = getXMLFloat(xmlFile, cKey .. "#liters") or 0
                    if cName and cName ~= "" and not RHM_HarvestTracker.isNonCropUtilityName(cName) then
                        farm.fieldStats[fId].cropVolumes[cName] = cLit
                    end
                    cvIdx = cvIdx + 1
                end

                local sPath = fKey .. ".straw"
                if hasXMLProperty(xmlFile, sPath) then
                    local sHarv = getXMLFloat(xmlFile, sPath .. "#harvested") or 0
                    local sMass = getXMLFloat(xmlFile, sPath .. "#harvestedMass") or 0
                    sMass = RHM_HarvestTracker.sanitizeStrawMassKg(sHarv, sMass, "STRAW")
                    farm.fieldStats[fId].strawStats = {
                        harvestedLiters = sHarv,
                        harvestedMassKg = sMass,
                        harvestedAreaHa = getXMLFloat(xmlFile, sPath .. "#harvestedArea") or 0,
                        lostLiters = getXMLFloat(xmlFile, sPath .. "#lost") or 0,
                        lossMoney = getXMLFloat(xmlFile, sPath .. "#lossMoney") or 0,
                        fuelUsedL = getXMLFloat(xmlFile, sPath .. "#fuelUsedL") or 0,
                        sessionDuration = getXMLFloat(xmlFile, sPath .. "#duration") or 0,
                        operationsCount = getXMLInt(xmlFile, sPath .. "#operationsCount") or 0,
                    }
                end
            end
            fIdx = fIdx + 1
        end

        -- Bootstrap fieldStats from seasonHistory if fieldStats was empty (backward compatibility)
        if next(farm.fieldStats) == nil and farm.seasonHistory and #farm.seasonHistory > 0 then
            for _, entry in ipairs(farm.seasonHistory) do
                local fId = entry.fieldId or 0
                if fId > 0 then
                    local isStrawEntry = RHM_HarvestTracker.isStrawCropName(entry.cropName)
                    local fStat = farm.fieldStats[fId]
                    if not fStat then
                        fStat = {
                            fieldId = fId,
                            harvestedLiters = 0,
                            harvestedMassKg = 0,
                            harvestedAreaHa = 0,
                            sessionDuration = 0,
                            lostLiters = 0,
                            lossMoney = 0,
                            fuelUsedL = 0,
                            operationsCount = 0,
                            isContract = (entry.isContract == true),
                            lastCropName = (not isStrawEntry and entry.cropName) or "--",
                            lastCrop = (not isStrawEntry and entry.cropName) or "--",
                            avgSpeedSum = 0,
                            avgSpeedCount = 0,
                            avgLoadSum = 0,
                            avgLoadCount = 0,
                            lastYear = entry.year or 1,
                            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                            cropVolumes = {}
                        }
                        farm.fieldStats[fId] = fStat
                    end
                    local entryDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter
                        and RHM_UnitConverter.getCropDensityTonsPerLiter(entry.cropName)) or (isStrawEntry and 0.00018 or 0.00075)
                    local entryMassKg = (entry.harvestedMassKg and entry.harvestedMassKg > 0) and entry.harvestedMassKg
                        or ((entry.harvested or 0) * entryDensity * 1000.0)
                    if isStrawEntry then
                        fStat.strawStats = fStat.strawStats or {
                            harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
                            lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0, operationsCount = 0
                        }
                        local ss = fStat.strawStats
                        ss.harvestedLiters = ss.harvestedLiters + (entry.harvested or 0)
                        ss.harvestedMassKg = ss.harvestedMassKg + entryMassKg
                        ss.harvestedAreaHa = ss.harvestedAreaHa + (entry.areaHa or 0)
                        ss.lostLiters = ss.lostLiters + (entry.lost or 0)
                        ss.lossMoney = ss.lossMoney + (entry.lossMoney or 0)
                        ss.fuelUsedL = ss.fuelUsedL + (entry.fuelUsed or 0)
                        ss.sessionDuration = ss.sessionDuration + (entry.sessionDuration or 0)
                        ss.operationsCount = ss.operationsCount + 1
                    else
                        fStat.harvestedLiters = fStat.harvestedLiters + (entry.harvested or 0)
                        fStat.harvestedMassKg = fStat.harvestedMassKg + entryMassKg
                        fStat.harvestedAreaHa = fStat.harvestedAreaHa + (entry.areaHa or 0)
                        fStat.lostLiters = fStat.lostLiters + (entry.lost or 0)
                        fStat.lossMoney = fStat.lossMoney + (entry.lossMoney or 0)
                        fStat.fuelUsedL = (fStat.fuelUsedL or 0) + (entry.fuelUsed or 0)
                        fStat.sessionDuration = (fStat.sessionDuration or 0) + (entry.sessionDuration or 0)
                        fStat.operationsCount = fStat.operationsCount + 1
                        fStat.reasons = fStat.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                        if entry.dominantReason and (entry.lost or 0) > 0 then
                            local dKey = entry.dominantReason
                            if fStat.reasons[dKey] ~= nil then
                                fStat.reasons[dKey] = fStat.reasons[dKey] + entry.lost
                            else
                                fStat.reasons.speed = fStat.reasons.speed + entry.lost
                            end
                        end
                        if entry.cropName and entry.cropName ~= "UNKNOWN" and entry.cropName ~= "--" then
                            fStat.lastCropName = entry.cropName
                            fStat.lastCrop = entry.cropName
                        end
                    end
                end
            end
        end

        -- Field Clusters
        local clusterKey = farmKey .. ".fieldClusters"
        local clIdx = 0
        farm.fieldClusters = farm.fieldClusters or {}
        farm.fieldClusterMembers = farm.fieldClusterMembers or {}
        while true do
            local cEntryKey = string.format("%s.cluster(%d)", clusterKey, clIdx)
            if not hasXMLProperty(xmlFile, cEntryKey) then break end
            local masterId = getXMLInt(xmlFile, cEntryKey .. "#masterId")
            if masterId and masterId > 0 then
                local realAreaHa = getXMLFloat(xmlFile, cEntryKey .. "#realAreaHa")
                local validMembers = { [masterId] = true }
                local mIdx = 0
                while true do
                    local mEntryKey = string.format("%s.member(%d)", cEntryKey, mIdx)
                    if not hasXMLProperty(xmlFile, mEntryKey) then break end
                    local memberId = getXMLInt(xmlFile, mEntryKey .. "#fieldId")
                    if memberId and memberId > 0 and memberId ~= masterId then
                        validMembers[memberId] = true
                    end
                    mIdx = mIdx + 1
                end
                local memberCount = 0
                for _ in pairs(validMembers) do
                    memberCount = memberCount + 1
                end
                if memberCount > 1 then
                    farm.fieldClusters[masterId] = { members = validMembers, realAreaHa = realAreaHa }
                    for memId, _ in pairs(validMembers) do
                        farm.fieldClusterMembers[memId] = masterId
                    end
                else
                    farm.fieldClusters[masterId] = nil
                    farm.fieldClusterMembers[masterId] = nil
                end
            end
            clIdx = clIdx + 1
        end

        -- Scanned Fields
        local scannedKey = farmKey .. ".scannedFields"
        local sfIdx = 0
        farm.scannedFields = farm.scannedFields or {}
        while true do
            local sEntryKey = string.format("%s.field(%d)", scannedKey, sfIdx)
            if not hasXMLProperty(xmlFile, sEntryKey) then break end
            local masterId = getXMLInt(xmlFile, sEntryKey .. "#masterId")
            if masterId and masterId ~= 0 then
                local membersStr = getXMLString(xmlFile, sEntryKey .. "#members") or ""
                local membersList = {}
                for numStr in string.gmatch(membersStr, "%d+") do
                    local n = tonumber(numStr)
                    if n and n > 0 then table.insert(membersList, n) end
                end
                local crops = {}
                local cIdx = 0
                while true do
                    local cEntryKey = string.format("%s.crop(%d)", sEntryKey, cIdx)
                    if not hasXMLProperty(xmlFile, cEntryKey) then break end
                    local cKey = getXMLString(xmlFile, cEntryKey .. "#key")
                    if cKey and cKey ~= "" then
                        crops[cKey] = {
                            cropName = getXMLString(xmlFile, cEntryKey .. "#cropName") or cKey,
                            totalAreaHa = getXMLFloat(xmlFile, cEntryKey .. "#totalAreaHa") or 0,
                            remainingHa = getXMLFloat(xmlFile, cEntryKey .. "#remainingHa") or 0,
                            cutAreaHa = getXMLFloat(xmlFile, cEntryKey .. "#cutAreaHa") or 0,
                            stateKey = getXMLString(xmlFile, cEntryKey .. "#stateKey") or "growing"
                        }
                    end
                    cIdx = cIdx + 1
                end
                farm.scannedFields[masterId] = {
                    masterFieldId = masterId,
                    memberFieldIds = membersList,
                    realAreaHa = getXMLFloat(xmlFile, sEntryKey .. "#realAreaHa") or 0,
                    baseXmlAreaHa = getXMLFloat(xmlFile, sEntryKey .. "#baseXmlAreaHa") or 0,
                    isContract = getXMLBool(xmlFile, sEntryKey .. "#isContract") == true,
                    isCustom = getXMLBool(xmlFile, sEntryKey .. "#isCustom") == true,
                    scannedYear = getXMLInt(xmlFile, sEntryKey .. "#scannedYear") or 0,
                    scannedDay = getXMLInt(xmlFile, sEntryKey .. "#scannedDay") or 0,
                    scannedPeriod = getXMLInt(xmlFile, sEntryKey .. "#scannedPeriod") or 0,
                    crops = crops,
                    lastScannedMs = 0
                }
            end
            sfIdx = sfIdx + 1
        end

        -- Auto-heal: Ensure unclustered fields have their metrics restored from seasonHistory
        if farm.seasonHistory and #farm.seasonHistory > 0 and farm.fieldStats then
            local needPrimaryHeal = {}
            local needStrawHeal = {}
            for fId, fStat in pairs(farm.fieldStats) do
                if fId > 0 and (not farm.fieldClusterMembers or not farm.fieldClusterMembers[fId]) then
                    if (fStat.harvestedLiters or 0) <= 0 and (fStat.harvestedAreaHa or 0) <= 0 then
                        needPrimaryHeal[fId] = true
                    end
                    if fStat.strawStats == nil then
                        needStrawHeal[fId] = true
                    end
                end
            end
            for _, entry in ipairs(farm.seasonHistory) do
                local fId = entry.fieldId or 0
                local fStat = (fId > 0) and farm.fieldStats[fId] or nil
                if fStat and (fStat.lastYear == nil or fStat.lastYear == 0 or (entry.year or fStat.lastYear) == fStat.lastYear) then
                    local isStrawEntry = RHM_HarvestTracker.isStrawCropName(entry.cropName)
                    local entryDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter
                        and RHM_UnitConverter.getCropDensityTonsPerLiter(entry.cropName)) or (isStrawEntry and 0.00018 or 0.00075)
                    local entryMassKg = (entry.harvestedMassKg and entry.harvestedMassKg > 0) and entry.harvestedMassKg
                        or ((entry.harvested or 0) * entryDensity * 1000.0)
                    if isStrawEntry and needStrawHeal[fId] then
                        fStat.strawStats = fStat.strawStats or {
                            harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
                            lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0, operationsCount = 0
                        }
                        local ss = fStat.strawStats
                        ss.harvestedLiters = ss.harvestedLiters + (entry.harvested or 0)
                        ss.harvestedMassKg = ss.harvestedMassKg + entryMassKg
                        ss.harvestedAreaHa = ss.harvestedAreaHa + (entry.areaHa or 0)
                        ss.lostLiters = ss.lostLiters + (entry.lost or 0)
                        ss.lossMoney = ss.lossMoney + (entry.lossMoney or 0)
                        ss.fuelUsedL = ss.fuelUsedL + (entry.fuelUsed or 0)
                        ss.sessionDuration = ss.sessionDuration + (entry.sessionDuration or 0)
                        ss.operationsCount = ss.operationsCount + 1
                    elseif (not isStrawEntry) and needPrimaryHeal[fId] then
                        local fsCrop = fStat.lastCropName or fStat.lastCrop
                        local cropOk = (fsCrop == nil or fsCrop == "" or fsCrop == "--" or fsCrop == "UNKNOWN")
                            or (entry.cropName == nil or entry.cropName == "" or entry.cropName == "--" or entry.cropName == "UNKNOWN")
                            or (string.upper(tostring(fsCrop)) == string.upper(tostring(entry.cropName)))
                        if cropOk then
                            fStat.harvestedLiters = (fStat.harvestedLiters or 0) + (entry.harvested or 0)
                            fStat.harvestedMassKg = (fStat.harvestedMassKg or 0) + entryMassKg
                            fStat.harvestedAreaHa = (fStat.harvestedAreaHa or 0) + (entry.areaHa or 0)
                            fStat.lostLiters = (fStat.lostLiters or 0) + (entry.lost or 0)
                            fStat.lossMoney = (fStat.lossMoney or 0) + (entry.lossMoney or 0)
                            fStat.fuelUsedL = (fStat.fuelUsedL or 0) + (entry.fuelUsed or 0)
                            fStat.sessionDuration = (fStat.sessionDuration or 0) + (entry.sessionDuration or 0)
                            fStat.operationsCount = (fStat.operationsCount or 0) + 1
                            if entry.cropName and entry.cropName ~= "UNKNOWN" and entry.cropName ~= "--" then
                                fStat.lastCropName = entry.cropName
                                fStat.lastCrop = entry.cropName
                            end
                        end
                    end
                end
            end
        end

        farmIndex = farmIndex + 1
    end

    -- Re-link existing vehicles on the map to their loaded persistent trip odometers (migrating legacy # / _net keys)
    if g_currentMission then
        local vehicles = (g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles) or g_currentMission.vehicles
        if vehicles then
            for _, vehicle in pairs(vehicles) do
                if vehicle and type(vehicle) == "table" and vehicle.spec_rhm_Combine then
                    local farmId = (vehicle.getOwnerFarmId and vehicle:getOwnerFarmId()) or 1
                    local farm = self:getFarmData(farmId)
                    if farm then
                        farm.combineTrips = farm.combineTrips or {}
                        local machineKey = (RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey and RHM_HarvestTracker.getMachineKey(vehicle)) or vehicle.configFileName or
                            (vehicle.getFullName and vehicle:getFullName()) or "Harvester"
                        local existingSpecTrip = vehicle.spec_rhm_Combine.trip
                        local specHasProgress = existingSpecTrip and ((existingSpecTrip.harvestedLiters or 0) > 10 or (existingSpecTrip.harvestedAreaHa or 0) > 0.01)

                        local mTrip = farm.combineTrips[machineKey]
                        if mTrip then
                            mTrip.isActive = false
                            if specHasProgress and (mTrip.harvestedLiters or 0) < (existingSpecTrip.harvestedLiters or 0) * 0.5 and (mTrip.harvestedAreaHa or 0) <= 0.01 then
                                farm.combineTrips[machineKey] = existingSpecTrip
                                mTrip = existingSpecTrip
                            else
                                vehicle.spec_rhm_Combine.trip = mTrip
                            end
                        else
                            -- Legacy migration check (handles plain baseKey, baseKey#nodeId, and baseKey_netN)
                            local foundLegacyKey = nil
                            if vehicle.configFileName and farm.combineTrips[vehicle.configFileName] then
                                foundLegacyKey = vehicle.configFileName
                            else
                                local baseKey = vehicle.configFileName or (vehicle.getFullName and vehicle:getFullName()) or ""
                                for k, _ in pairs(farm.combineTrips) do
                                    if k:sub(1, #baseKey + 1) == (baseKey .. "#") or k:sub(1, #baseKey + 4) == (baseKey .. "_net") then
                                        foundLegacyKey = k
                                        break
                                    end
                                end
                            end

                            if foundLegacyKey and farm.combineTrips[foundLegacyKey] then
                                rhm_log(string.format("[RHM_HarvestTracker] Migrated legacy trip key from '%s' to persistent key '%s'", tostring(foundLegacyKey), tostring(machineKey)))
                                farm.combineTrips[machineKey] = farm.combineTrips[foundLegacyKey]
                                farm.combineTrips[foundLegacyKey] = nil
                                farm.combineTrips[machineKey].isActive = false

                                if farm.fleetStats and farm.fleetStats[foundLegacyKey] then
                                    farm.fleetStats[machineKey] = farm.fleetStats[foundLegacyKey]
                                    farm.fleetStats[foundLegacyKey] = nil
                                end

                                if farm.currentTrip and farm.currentTrip.lastMachineKey == foundLegacyKey then
                                    farm.currentTrip.lastMachineKey = machineKey
                                end

                                mTrip = farm.combineTrips[machineKey]
                                vehicle.spec_rhm_Combine.trip = mTrip
                            elseif specHasProgress then
                                existingSpecTrip.isActive = false
                                farm.combineTrips[machineKey] = existingSpecTrip
                                mTrip = existingSpecTrip
                            elseif farm.currentTrip and (farm.currentTrip.harvestedLiters or 0) > 0 and (farm.currentTrip.lastMachineKey == nil or farm.currentTrip.lastMachineKey
                                == machineKey or (farm.currentTrip.lastMachineKey and (farm.currentTrip.lastMachineKey:find("#%d+$") or farm.currentTrip.lastMachineKey:find("_net%d+$")))) then
                                farm.combineTrips[machineKey] = {
                                    fieldId = farm.currentTrip.fieldId or 0,
                                    cropName = farm.currentTrip.cropName or "--",
                                    fillTypeIndex = farm.currentTrip.fillTypeIndex or FillType.UNKNOWN,
                                    harvestedAreaHa = farm.currentTrip.harvestedAreaHa or 0,
                                    harvestedLiters = farm.currentTrip.harvestedLiters or 0,
                                    harvestedMassKg = farm.currentTrip.harvestedMassKg or 0,
                                    lostLiters = farm.currentTrip.lostLiters or 0,
                                    lossMoney = farm.currentTrip.lossMoney or 0,
                                    fuelUsedL = farm.currentTrip.fuelUsedL or 0,
                                    sessionDuration = farm.currentTrip.sessionDuration or 0,
                                    avgSpeedSum = farm.currentTrip.avgSpeedSum or 0,
                                    avgSpeedCount = farm.currentTrip.avgSpeedCount or 0,
                                    avgLoadSum = farm.currentTrip.avgLoadSum or 0,
                                    avgLoadCount = farm.currentTrip.avgLoadCount or 0,
                                    efficiencyRank = farm.currentTrip.efficiencyRank or RHM_HarvestTracker.RANK_A,
                                    reasons = {
                                        speed = farm.currentTrip.reasons and farm.currentTrip.reasons.speed or 0,
                                        settings = farm.currentTrip.reasons and farm.currentTrip.reasons.settings or 0,
                                        moisture = farm.currentTrip.reasons and farm.currentTrip.reasons.moisture or 0,
                                        wear = farm.currentTrip.reasons and farm.currentTrip.reasons.wear or 0,
                                        slope = farm.currentTrip.reasons and farm.currentTrip.reasons.slope or 0
                                    },
                                    isActive = false
                                }
                                farm.currentTrip.lastMachineKey = machineKey
                                mTrip = farm.combineTrips[machineKey]
                                vehicle.spec_rhm_Combine.trip = mTrip
                            end
                        end

                        -- Guarantee farm.currentTrip and farm.fieldStats stay synchronized with restored machine trips
                        if mTrip and ((mTrip.harvestedLiters or 0) > 10 or (mTrip.harvestedAreaHa or 0) > 0.01) then
                            if farm.currentTrip and (farm.currentTrip.harvestedLiters or 0) <= 10 and (farm.currentTrip.harvestedAreaHa or 0) <= 0.01 then
                                farm.currentTrip.fieldId = mTrip.fieldId or 0
                                farm.currentTrip.cropName = mTrip.cropName or "--"
                                farm.currentTrip.fillTypeIndex = mTrip.fillTypeIndex or FillType.UNKNOWN
                                farm.currentTrip.harvestedAreaHa = mTrip.harvestedAreaHa or 0
                                farm.currentTrip.harvestedLiters = mTrip.harvestedLiters or 0
                                farm.currentTrip.harvestedMassKg = mTrip.harvestedMassKg or 0
                                farm.currentTrip.lostLiters = mTrip.lostLiters or 0
                                farm.currentTrip.lossMoney = mTrip.lossMoney or 0
                                farm.currentTrip.fuelUsedL = mTrip.fuelUsedL or 0
                                farm.currentTrip.sessionDuration = mTrip.sessionDuration or 0
                                farm.currentTrip.efficiencyRank = mTrip.efficiencyRank or RHM_HarvestTracker.RANK_A
                                farm.currentTrip.isContract = mTrip.isContract == true
                                farm.currentTrip.isActive = false
                                farm.currentTrip.lastMachineKey = machineKey
                            end
                            local mfId = ((mTrip.fieldId or 0) > 0) and self:getMasterFieldId(farmId, mTrip.fieldId) or (mTrip.fieldId or 0)
                            if mfId ~= 0 then
                                farm.fieldStats = farm.fieldStats or {}
                                local isStrawTrip = RHM_HarvestTracker.isStrawCropName(mTrip.cropName)
                                local fs = farm.fieldStats[mfId]
                                if not fs then
                                    fs = {
                                        fieldId = mfId,
                                        harvestedLiters = (not isStrawTrip and mTrip.harvestedLiters) or 0,
                                        harvestedMassKg = (not isStrawTrip and mTrip.harvestedMassKg) or 0,
                                        harvestedAreaHa = (not isStrawTrip and mTrip.harvestedAreaHa) or 0,
                                        sessionDuration = (not isStrawTrip and mTrip.sessionDuration) or 0,
                                        lostLiters = (not isStrawTrip and mTrip.lostLiters) or 0,
                                        lossMoney = (not isStrawTrip and mTrip.lossMoney) or 0,
                                        fuelUsedL = (not isStrawTrip and mTrip.fuelUsedL) or 0,
                                        operationsCount = isStrawTrip and 0 or 1,
                                        isContract = mTrip.isContract == true,
                                        lastCropName = (not isStrawTrip and mTrip.cropName) or "--",
                                        lastCrop = (not isStrawTrip and mTrip.cropName) or "--",
                                        lastYear = (curYear > 0 and curYear) or 1,
                                        reasons = (not isStrawTrip and mTrip.reasons and {
                                            speed = mTrip.reasons.speed or 0,
                                            settings = mTrip.reasons.settings or 0,
                                            moisture = mTrip.reasons.moisture or 0,
                                            wear = mTrip.reasons.wear or 0,
                                            slope = mTrip.reasons.slope or 0,
                                        }) or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                                        cropVolumes = {}
                                    }
                                    if (not isStrawTrip) and mTrip.cropName and mTrip.cropName ~= "--" and mTrip.cropName ~= "UNKNOWN" then
                                        fs.cropVolumes[mTrip.cropName] = mTrip.harvestedLiters or 0
                                    end
                                    farm.fieldStats[mfId] = fs
                                end
                                if isStrawTrip then
                                    local ss = fs.strawStats
                                    if ss == nil or ((ss.harvestedLiters or 0) <= 10 and (ss.harvestedAreaHa or 0) <= 0.01) then
                                        fs.strawStats = {
                                            harvestedLiters = mTrip.harvestedLiters or 0,
                                            harvestedMassKg = mTrip.harvestedMassKg or 0,
                                            harvestedAreaHa = mTrip.harvestedAreaHa or 0,
                                            lostLiters = mTrip.lostLiters or 0,
                                            lossMoney = mTrip.lossMoney or 0,
                                            fuelUsedL = mTrip.fuelUsedL or 0,
                                            sessionDuration = mTrip.sessionDuration or 0,
                                            operationsCount = (ss and (ss.operationsCount or 0) > 0) and ss.operationsCount or 1,
                                        }
                                    end
                                elseif (fs.harvestedLiters or 0) <= 10 and (fs.harvestedAreaHa or 0) <= 0.01 then
                                    fs.harvestedLiters = mTrip.harvestedLiters or 0
                                    fs.harvestedMassKg = mTrip.harvestedMassKg or 0
                                    fs.harvestedAreaHa = mTrip.harvestedAreaHa or 0
                                    fs.sessionDuration = mTrip.sessionDuration or 0
                                    fs.lostLiters = mTrip.lostLiters or 0
                                    fs.lossMoney = mTrip.lossMoney or 0
                                    fs.fuelUsedL = mTrip.fuelUsedL or 0
                                    if mTrip.cropName and mTrip.cropName ~= "--" and mTrip.cropName ~= "UNKNOWN" then
                                        fs.lastCropName = mTrip.cropName
                                        fs.lastCrop = mTrip.cropName
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
