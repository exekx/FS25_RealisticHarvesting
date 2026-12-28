-- EN: Field harvest progress, seasonal summaries, available years, and Shift+J getFarmFields aggregation.
-- UA: Прогрес збирання полів, сезонні підсумки, доступні роки та агрегація getFarmFields для Shift+J.

RH_FieldAnalytics = {}

function RH_HarvestTracker:getFieldCombinedHarvestedAreaHa(farmId, fieldId, cropName, fallbackAreaHa)
    local fId = farmId or 1
    local bestHa = fallbackAreaHa or 0
    local masterId = (fieldId ~= nil and fieldId > 0) and self:getMasterFieldId(fId, fieldId) or (fieldId or 0)
    if masterId == 0 then
        return bestHa
    end
    local farm = self:getFarmData(fId)
    if not farm then
        return bestHa
    end

    local wantStraw = RH_HarvestTracker.isStrawCropName(cropName)
    local wantCropUpper = nil
    if cropName and cropName ~= "" and cropName ~= "--" and cropName ~= "UNKNOWN" then
        wantCropUpper = string.upper(tostring(cropName))
    end

    if farm.combineTrips then
        local sumCombineHa = 0
        for _, mTrip in pairs(farm.combineTrips) do
            if mTrip and (mTrip.harvestedAreaHa or 0) > 0 then
                local rawFid = mTrip.masterFieldId or mTrip.fieldId or 0
                local mMaster = (rawFid > 0) and self:getMasterFieldId(fId, rawFid) or rawFid
                if mMaster == masterId and RH_HarvestTracker.isStrawCropName(mTrip.cropName) == wantStraw then
                    local matchesCrop = true
                    if (not wantStraw) and wantCropUpper ~= nil and mTrip.cropName and mTrip.cropName ~= "" and mTrip.cropName ~= "--" and mTrip.cropName ~= "UNKNOWN" then
                        matchesCrop = (string.upper(tostring(mTrip.cropName)) == wantCropUpper)
                    end
                    if matchesCrop then
                        sumCombineHa = sumCombineHa + (mTrip.harvestedAreaHa or 0)
                    end
                end
            end
        end
        if sumCombineHa > bestHa then
            bestHa = sumCombineHa
        end
    end

    if farm.fieldStats then
        local fsAreaSum = 0
        local function addFsArea(fs)
            if not fs then return end
            if wantStraw then
                if fs.strawStats and (fs.strawStats.harvestedAreaHa or 0) > 0 then
                    fsAreaSum = fsAreaSum + (fs.strawStats.harvestedAreaHa or 0)
                end
            elseif (fs.harvestedAreaHa or 0) > 0 then
                local fsCrop = fs.lastCropName or fs.lastCrop
                local matchesCrop = true
                if wantCropUpper ~= nil and fsCrop and fsCrop ~= "" and fsCrop ~= "--" and fsCrop ~= "UNKNOWN" then
                    matchesCrop = (string.upper(tostring(fsCrop)) == wantCropUpper)
                end
                if matchesCrop then
                    fsAreaSum = fsAreaSum + (fs.harvestedAreaHa or 0)
                end
            end
        end

        local cluster = (masterId > 0 and farm.fieldClusters and farm.fieldClusters[masterId]) or nil
        if cluster and cluster.members then
            for cId, _ in pairs(cluster.members) do
                addFsArea(farm.fieldStats[cId])
            end
        else
            addFsArea(farm.fieldStats[masterId])
        end
        if fsAreaSum > bestHa then
            bestHa = fsAreaSum
        end
    end

    return bestHa
end

---EN: Resolves the effective area & live harvest progress (%) for a field and optional crop, reconciling against live terrain state.
---UA: Визначає реальну площу поля, площу культури та точний % збору врожаю із звіркою за фактичним станом посівів на землі.
function RH_HarvestTracker:getFieldHarvestProgress(farmId, fieldId, cropName, harvestedAreaHa)
    local fId = farmId or 1
    local harvHa = harvestedAreaHa or 0
    local masterId = (fieldId ~= nil and fieldId > 0) and self:getMasterFieldId(fId, fieldId) or (fieldId or 0)
    local farm = self:getFarmData(fId)
    local serverScanned = (masterId ~= 0 and farm and farm.scannedFields and farm.scannedFields[masterId]) or nil
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    local clientComp = (masterId ~= 0 and scanner and scanner.getClientComponentByFieldId) and scanner:getClientComponentByFieldId(fId, masterId) or nil

    local env = g_currentMission and g_currentMission.environment
    local curYear = (env and env.currentYear) or 1
    local curDay = (env and env.currentDay) or 1
    local curPeriod = (env and env.currentPeriod) or 1
    local isServerFresh = serverScanned ~= nil
        and ((serverScanned.lastScannedMs or 0) > 0)
        and ((serverScanned.scannedYear or curYear) == curYear)
        and ((serverScanned.scannedDay or curDay) == curDay)
        and ((serverScanned.scannedPeriod or curPeriod) == curPeriod)

    local realFieldAreaHa = 0
    if isServerFresh and (serverScanned.realAreaHa or 0) > 0.01 then
        realFieldAreaHa = serverScanned.realAreaHa
    elseif clientComp and (clientComp.realAreaHa or 0) > 0.01 then
        realFieldAreaHa = clientComp.realAreaHa
    elseif serverScanned and (serverScanned.realAreaHa or 0) > 0.01 then
        realFieldAreaHa = serverScanned.realAreaHa
    elseif masterId > 0 then
        realFieldAreaHa = RH_HarvestTracker.getFieldNominalAreaHa(masterId, nil, nil, fId)
    end

    local cropKey = nil
    if cropName and cropName ~= "" and cropName ~= "--" and cropName ~= "UNKNOWN" then
        cropKey = string.upper(tostring(cropName))
    end

    local cropInfo = nil
    local fromServer = false
    if cropKey ~= nil then
        if isServerFresh and serverScanned.crops and serverScanned.crops[cropKey] then
            cropInfo = serverScanned.crops[cropKey]
            fromServer = true
        elseif clientComp and clientComp.crops and clientComp.crops[cropKey] then
            cropInfo = clientComp.crops[cropKey]
        elseif serverScanned and serverScanned.crops and serverScanned.crops[cropKey] then
            cropInfo = serverScanned.crops[cropKey]
            fromServer = true
        end
    end

    local isLiveScan = isServerFresh or (clientComp ~= nil)
    if not isLiveScan and serverScanned ~= nil and (not self._lastLoadWasRollback) then
        if serverScanned.scannedYear == curYear and serverScanned.scannedDay == curDay and serverScanned.scannedPeriod == curPeriod then
            isLiveScan = true
        end
    end

    if cropInfo ~= nil then
        local remHa = fromServer and (cropInfo.remainingHa or 0) or (cropInfo.harvestableAreaHa or cropInfo.remainingHa or 0)
        local cutHa = cropInfo.cutAreaHa or 0
        local totHa = cropInfo.totalAreaHa or 0

        -- When live terrain clearly exhibits harvested stubble alongside remaining standing crop,
        -- ground-truth physical area (cut / (cut + remaining)) matches the in-game map directly.
        if isLiveScan and cutHa >= 0.02 and (cutHa + remHa) > 0.05 and cropInfo.stateKey ~= "growing" then
            if remHa <= 0.02 then
                local effCropHa = math.max(totHa, cutHa, harvHa)
                if realFieldAreaHa > 0.01 and effCropHa > realFieldAreaHa then
                    effCropHa = realFieldAreaHa
                end
                return 100.0, effCropHa, 0.0, realFieldAreaHa, true
            else
                local physTotal = cutHa + remHa
        local effCropHa = math.max(totHa, physTotal, harvHa)
        if realFieldAreaHa > 0.01 and effCropHa > realFieldAreaHa then
            effCropHa = realFieldAreaHa
        end
        local pct = math.min(100.0, (cutHa / math.max(0.01, physTotal)) * 100.0)
        return pct, effCropHa, remHa, realFieldAreaHa, true
            end
        end

        -- Physical terrain sanity cap: protect against stale stats after crash/rollback or replanting
        local effectiveHarv = harvHa
        if isLiveScan and realFieldAreaHa > 0.1 and harvHa >= 0.04 then
            if remHa >= (realFieldAreaHa * 0.97) and cutHa < 0.05 and harvHa >= 0.25 then
                effectiveHarv = 0.0
            elseif remHa > 0.1 then
                local maxPhysicallyCutHa = math.max(0.0, realFieldAreaHa - remHa)
                if harvHa > (maxPhysicallyCutHa * 1.25 + 0.5) then
                    effectiveHarv = maxPhysicallyCutHa
                end
            end
        end

        if effectiveHarv >= 0.04 and remHa <= 0.02 and cropInfo.stateKey ~= "growing" then
            local effCropHa = math.max(totHa, effectiveHarv)
            if realFieldAreaHa > 0.01 and effCropHa > realFieldAreaHa then
                effCropHa = realFieldAreaHa
            end
            return 100.0, effCropHa, 0.0, realFieldAreaHa, true
        end

        local denom = effectiveHarv + remHa
        local effCropHa = math.max(totHa, denom)
        if realFieldAreaHa > 0.01 and effCropHa > realFieldAreaHa and remHa <= 0.05 then
            effCropHa = realFieldAreaHa
        end
        local pct = (denom > 0.001) and math.min(100.0, (effectiveHarv / denom) * 100.0) or 0.0
        return pct, effCropHa, remHa, realFieldAreaHa, true
    end

    local pct = (realFieldAreaHa > 0.001) and math.min(100.0, (harvHa / realFieldAreaHa) * 100.0) or 0.0
    local remFallback = math.max(0.0, realFieldAreaHa - harvHa)
    return pct, realFieldAreaHa, remFallback, realFieldAreaHa, (serverScanned ~= nil or clientComp ~= nil)
end

---EN: Evaluates whether two fields are physically connected / plowed together on the terrain.
---UA: Перевіряє, чи два поля фізично з'єднані (розорані разом) на карті.

function RH_HarvestTracker:getAvailableYears(farmId)
    local farm = self:getFarmData(farmId)
    local yearsMap = {}
    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end
    yearsMap[currentYear] = true

    if farm.yearlyStats then
        for y, _ in pairs(farm.yearlyStats) do
            if type(y) == "number" then
                yearsMap[y] = true
            end
        end
    end

    if farm.seasonHistory then
        for _, rec in ipairs(farm.seasonHistory) do
            if rec.year and type(rec.year) == "number" then
                yearsMap[rec.year] = true
            end
        end
    end

    local yearsList = {}
    for y, _ in pairs(yearsMap) do
        table.insert(yearsList, y)
    end
    table.sort(yearsList)

    -- Append ALL-TIME as the final aggregation option
    table.insert(yearsList, "ALL")
    return yearsList
end

---EN: Returns comprehensive aggregate telemetry and financial summary for a specific year or all seasons
---UA: Повертає повний підсумок телеметрії, площ, намолоту та фінансів для обраного року або за весь час
function RH_HarvestTracker:getSeasonSummary(farmId, targetYear)
    local farm = self:getFarmData(farmId)
    local isAllTime = (targetYear == "ALL" or targetYear == nil)

    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end

    local summary = {
        year = targetYear or "ALL",
        isAllTime = isAllTime,
        isCurrent = (not isAllTime and tonumber(targetYear) == currentYear),
        harvestedLiters = 0,
        harvestedMassKg = 0,
        harvestedAreaHa = 0,
        lostLiters = 0,
        lossMoney = 0,
        sessionDuration = 0,
        avgSpeedSum = 0,
        avgSpeedCount = 0,
        avgLoadSum = 0,
        avgLoadCount = 0,
        fieldOperations = 0,
        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
        cropVolumes = {}
    }

    local function mergeStat(stat)
        if not stat then return end
        summary.harvestedLiters = summary.harvestedLiters + (stat.harvestedLiters or 0)
        local statMass = stat.harvestedMassKg
        if (not statMass or statMass <= 0) and (stat.harvestedLiters or 0) > 0 then
            local fallbackDensity = 0.00075
            if stat.cropVolumes then
                local topVol = 0
                for cName, vol in pairs(stat.cropVolumes) do
                    if vol > topVol and RH_UnitConverter and RH_UnitConverter.getCropDensityTonsPerLiter then
                        topVol = vol
                        fallbackDensity = RH_UnitConverter.getCropDensityTonsPerLiter(cName)
                    end
                end
            end
            statMass = (stat.harvestedLiters or 0) * fallbackDensity * 1000.0
        end
        summary.harvestedMassKg = summary.harvestedMassKg + (statMass or 0)
        summary.harvestedAreaHa = summary.harvestedAreaHa + (stat.harvestedAreaHa or 0)
        summary.lostLiters = summary.lostLiters + (stat.lostLiters or 0)
        summary.lossMoney = summary.lossMoney + (stat.lossMoney or 0)
        summary.sessionDuration = summary.sessionDuration + (stat.sessionDuration or 0)
        summary.avgSpeedSum = summary.avgSpeedSum + (stat.avgSpeedSum or 0)
        summary.avgSpeedCount = summary.avgSpeedCount + (stat.avgSpeedCount or 0)
        summary.avgLoadSum = summary.avgLoadSum + (stat.avgLoadSum or 0)
        summary.avgLoadCount = summary.avgLoadCount + (stat.avgLoadCount or 0)
        summary.fieldOperations = summary.fieldOperations + (stat.fieldOperations or 0)

        if stat.reasons then
            summary.reasons.speed = summary.reasons.speed + (stat.reasons.speed or 0)
            summary.reasons.settings = summary.reasons.settings + (stat.reasons.settings or 0)
            summary.reasons.moisture = summary.reasons.moisture + (stat.reasons.moisture or 0)
            summary.reasons.wear = summary.reasons.wear + (stat.reasons.wear or 0)
            summary.reasons.slope = summary.reasons.slope + (stat.reasons.slope or 0)
        end

        if stat.cropVolumes then
            for cName, vol in pairs(stat.cropVolumes) do
                summary.cropVolumes[cName] = (summary.cropVolumes[cName] or 0) + vol
            end
        end
    end

    if isAllTime then
        if farm.yearlyStats then
            for _, stat in pairs(farm.yearlyStats) do
                mergeStat(stat)
            end
        end

        -- Legacy savegame bootstrap: if yearlyStats was empty, extract totals from seasonHistory
        if summary.harvestedLiters <= 0 and farm.seasonHistory and #farm.seasonHistory > 0 then
            for _, rec in ipairs(farm.seasonHistory) do
                local recDensity = (RH_UnitConverter and RH_UnitConverter.getCropDensityTonsPerLiter and RH_UnitConverter.getCropDensityTonsPerLiter(rec.cropName)) or 0.00075
                summary.harvestedLiters = summary.harvestedLiters + (rec.harvested or 0)
                summary.harvestedMassKg = summary.harvestedMassKg + ((rec.harvestedMassKg and rec.harvestedMassKg > 0) and rec.harvestedMassKg or ((rec.harvested or 0) * recDensity * 1000.0))
                summary.harvestedAreaHa = summary.harvestedAreaHa + (rec.areaHa or 0)
                summary.lostLiters = summary.lostLiters + (rec.lost or 0)
                summary.lossMoney = summary.lossMoney + (rec.lossMoney or 0)
                summary.fieldOperations = summary.fieldOperations + 1
                if rec.cropName and rec.cropName ~= "UNKNOWN" and rec.cropName ~= "--" then
                    summary.cropVolumes[rec.cropName] = (summary.cropVolumes[rec.cropName] or 0) + (rec.harvested or 0)
                end
            end
        end
    else
        local y = tonumber(targetYear) or 1
        if farm.yearlyStats and farm.yearlyStats[y] then
            mergeStat(farm.yearlyStats[y])
        end

        -- Legacy bootstrap or operation count verification from seasonHistory
        if farm.seasonHistory then
            local count = 0
            for _, rec in ipairs(farm.seasonHistory) do
                if rec.year == y then
                    count = count + 1
                    if not farm.yearlyStats or not farm.yearlyStats[y] then
                        local recDensity = (RH_UnitConverter and RH_UnitConverter.getCropDensityTonsPerLiter and RH_UnitConverter.getCropDensityTonsPerLiter(rec.cropName)) or 0.00075
                        summary.harvestedLiters = summary.harvestedLiters + (rec.harvested or 0)
                        summary.harvestedMassKg = summary.harvestedMassKg + ((rec.harvestedMassKg and rec.harvestedMassKg > 0) and rec.harvestedMassKg or ((rec.harvested or 0) * recDensity * 1000.0))
                        summary.harvestedAreaHa = summary.harvestedAreaHa + (rec.areaHa or 0)
                        summary.lostLiters = summary.lostLiters + (rec.lost or 0)
                        summary.lossMoney = summary.lossMoney + (rec.lossMoney or 0)
                        if rec.cropName and rec.cropName ~= "UNKNOWN" and rec.cropName ~= "--" then
                            summary.cropVolumes[rec.cropName] = (summary.cropVolumes[rec.cropName] or 0) + (rec.harvested or 0)
                        end
                    end
                end
            end
            if summary.fieldOperations == 0 or count > summary.fieldOperations then
                summary.fieldOperations = count
            end
        end
    end

    -- Derived calculated values
    local domDensity = 0.00075
    if RH_UnitConverter and RH_UnitConverter.getCropDensityTonsPerLiter and summary.cropVolumes then
        local topVol = 0
        for cName, vol in pairs(summary.cropVolumes) do
            if vol > topVol then
                topVol = vol
                domDensity = RH_UnitConverter.getCropDensityTonsPerLiter(cName)
            end
        end
    end

    summary.harvestedTons = (summary.harvestedMassKg or 0) * 0.001
    if summary.harvestedTons <= 0 and summary.harvestedLiters > 0 then
        summary.harvestedTons = summary.harvestedLiters * domDensity
    end

    summary.lostTons = (summary.lostLiters or 0) * domDensity
    summary.avgYield = (summary.harvestedAreaHa > 0.01) and (summary.harvestedTons / summary.harvestedAreaHa) or 0

    local workHours = (summary.sessionDuration or 0) / 3600.0
    summary.throughput = (workHours > 0.01) and (summary.harvestedTons / workHours) or 0

    local totalBio = summary.harvestedLiters + summary.lostLiters
    summary.lossPct = (totalBio > 0) and ((summary.lostLiters / totalBio) * 100.0) or 0

    summary.efficiencyRank = RH_HarvestTracker.calculateEfficiencyRank(summary.lossPct)
    summary.dominantReason = RH_HarvestTracker.getDominantLossFactor(summary.reasons)

    summary.avgSpeed = (summary.avgSpeedCount > 0) and (summary.avgSpeedSum / summary.avgSpeedCount) or 0
    summary.avgLoad = (summary.avgLoadCount > 0) and ((summary.avgLoadSum / summary.avgLoadCount) * 100.0) or 0

    -- Sort top crops by harvested volume
    local sortedCrops = {}
    for cName, vol in pairs(summary.cropVolumes) do
        table.insert(sortedCrops, { name = cName, liters = vol })
    end
    table.sort(sortedCrops, function(a, b) return a.liters > b.liters end)

    local cropTitles = {}
    for i = 1, math.min(#sortedCrops, 3) do
        local cName = sortedCrops[i].name
        local title = cName
        if g_fillTypeManager then
            local ft = g_fillTypeManager:getFillTypeByName(cName)
            if ft and ft.title and ft.title ~= "" then
                title = ft.title
            end
        end
        table.insert(cropTitles, title)
    end
    summary.topCropsText = (#cropTitles > 0) and table.concat(cropTitles, ", ") or "--"

    return summary
end

---EN: Resolves raw individual field nominal area in hectares (single parcel)
---UA: Визначає сиру площу однієї окремої ділянки в гектарах

function RH_HarvestTracker:getFarmFields(farmId)
    if farmId == nil then
        farmId = (RH_Api and RH_Api.getActiveFarmId and RH_Api.getActiveFarmId()) or 0
    end
    if farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return {}
    end
    local farm = self:getFarmData(farmId)
    local result = {}
    local seen = {}

    -- 1. Query owned farmlands from FarmlandManager
    local ownedFarmlands = {}
    if g_farmlandManager then
        if g_farmlandManager.getOwnedFarmlandIdsByFarmId then
            local ids = g_farmlandManager:getOwnedFarmlandIdsByFarmId(farmId)
            if ids then
                for _, id in pairs(ids) do
                    if type(id) == "number" and id > 0 then
                        ownedFarmlands[id] = true
                    end
                end
            end
        end
        if g_farmlandManager.farmlands then
            for fmlId, fml in pairs(g_farmlandManager.farmlands) do
                local owner = fml.ownerFarmId
                if (not owner or owner == 0) and g_farmlandManager.getFarmlandOwner then
                    owner = g_farmlandManager:getFarmlandOwner(fmlId)
                end
                if owner == farmId then
                    ownedFarmlands[fmlId] = true
                end
            end
        end
        if next(ownedFarmlands) == nil and g_farmlandManager.getFarmlandOwner then
            for fmlId = 1, 255 do
                if g_farmlandManager:getFarmlandOwner(fmlId) == farmId then
                    ownedFarmlands[fmlId] = true
                end
            end
        end
    end

    -- Helper to resolve farmland ID for any field object
    local resolveFarmlandId = RH_HarvestTracker.resolveFarmlandId

    -- Helper to calculate nominal area in hectares
    local function resolveFieldAreaHa(field, fmlId)
        return RH_HarvestTracker.getSingleFieldNominalAreaHa(nil, field, fmlId)
    end

    -- 2. Query fields from game engine FieldManager
    local fieldList = nil
    if g_fieldManager then
        if g_fieldManager.getFields then
            fieldList = g_fieldManager:getFields()
        end
        if not fieldList or (type(fieldList) == "table" and next(fieldList) == nil) then
            fieldList = g_fieldManager.fields or g_fieldManager.fieldList or g_fieldManager.idToField
        end
        if not fieldList or (type(fieldList) == "table" and next(fieldList) == nil) then
            if g_fieldManager.getFieldById then
                fieldList = {}
                for id = 1, 255 do
                    local f = g_fieldManager:getFieldById(id)
                    if f then
                        table.insert(fieldList, f)
                    end
                end
            end
        end
    end

    if fieldList then
        for _, field in pairs(fieldList) do
            local fid = (field.getId and field:getId()) or field.fieldId or field.id
            if fid and fid > 0 then
                local fmlId = resolveFarmlandId(field)
                local isOwned = (fmlId > 0 and ownedFarmlands[fmlId] == true)
                             or (fmlId > 0 and g_farmlandManager and g_farmlandManager.getFarmlandOwner and g_farmlandManager:getFarmlandOwner(fmlId) == farmId)

                if isOwned then
                    seen[fid] = true
                    local areaHa = resolveFieldAreaHa(field, fmlId)
                    local fStat = farm.fieldStats and farm.fieldStats[fid]

                    local totalHArea = (fStat and fStat.harvestedAreaHa) or 0
                    local totalHLiters = (fStat and fStat.harvestedLiters) or 0
                    local totalHMass = (fStat and fStat.harvestedMassKg) or 0
                    local totalLostL = (fStat and fStat.lostLiters) or 0
                    local totalMoney = (fStat and fStat.lossMoney) or 0
                    local totalDuration = (fStat and fStat.sessionDuration) or 0

                    -- Merge live active trip if currently harvesting this field
                    local curTrip = farm.currentTrip
                    if not fStat or ((fStat.harvestedLiters or 0) <= 0 and (fStat.harvestedAreaHa or 0) <= 0) then
                        if curTrip and (curTrip.fieldId == fid or (self.getMasterFieldId and self:getMasterFieldId(farmId, curTrip.fieldId) == fid)) then
                            totalHArea = curTrip.harvestedAreaHa or 0
                            totalHLiters = curTrip.harvestedLiters or 0
                            totalHMass = curTrip.harvestedMassKg or 0
                            totalLostL = curTrip.lostLiters or 0
                            totalMoney = curTrip.lossMoney or 0
                            totalDuration = curTrip.sessionDuration or 0
                        end
                    end

                    -- EN: Filter out stray boundary clips (< 0.04 ha AND < 250 L) so headland turns never fabricate false harvest sessions
                    -- UA: Відсікаємо випадкові зачіпання меж (< 0.04 га ТА < 250 л) щоб розвороти не створювали хибних записів
                    local isSignificantHarvest = (totalHArea >= 0.04) or (totalHLiters >= 250)
                    if not isSignificantHarvest then
                        totalHArea = 0
                        totalHLiters = 0
                        totalHMass = 0
                        totalLostL = 0
                        totalMoney = 0
                        totalDuration = 0
                    end

                    local cropName = (isSignificantHarvest and fStat and (fStat.lastCropName or fStat.lastCrop)) or "--"
                    if (cropName == "--" or cropName == "UNKNOWN") and isSignificantHarvest and curTrip and (curTrip.fieldId == fid or (self.getMasterFieldId and self:getMasterFieldId(farmId,
                        curTrip.fieldId) == fid)) and curTrip.cropName and curTrip.cropName ~= "--" and curTrip.cropName ~= "UNKNOWN" then
                        cropName = curTrip.cropName
                    end

                    local fReasons = (fStat and fStat.reasons) or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                    local ops = (fStat and fStat.operationsCount) or 0
                    if ops == 0 and (totalHLiters > 50 or totalHArea > 0.01) then
                        ops = 1
                    end

                    table.insert(result, {
                        fieldId = fid,
                        isOwned = true,
                        isContract = false,
                        nominalAreaHa = areaHa,
                        harvestedAreaHa = totalHArea,
                        harvestedLiters = totalHLiters,
                        harvestedMassKg = totalHMass,
                        lostLiters = totalLostL,
                        lossMoney = totalMoney,
                        fuelUsedL = (fStat and fStat.fuelUsedL) or 0,
                        sessionDuration = totalDuration,
                        qualityImpSum = (fStat and fStat.qualityImpSum) or 0,
                        qualityCrkSum = (fStat and fStat.qualityCrkSum) or 0,
                        qualityVolL = (fStat and fStat.qualityVolL) or 0,
                        qualityWetExSum = (fStat and fStat.qualityWetExSum) or 0,
                        lastCrop = cropName,
                        cropVolumes = (fStat and fStat.cropVolumes) or {},
                        operationsCount = ops,
                        lastYear = (fStat and fStat.lastYear) or 1,
                        reasons = fReasons
                    })
                end
            end
        end
    end

    -- 3. Any owned farmland that wasn't matched to an engine field object (e.g. bought parcels, custom plots)
    for fmlId, _ in pairs(ownedFarmlands) do
        local fmlObj = g_farmlandManager and ((g_farmlandManager.getFarmlandById and g_farmlandManager:getFarmlandById(fmlId))
                    or (g_farmlandManager.farmlands and g_farmlandManager.farmlands[fmlId]))
        if not seen[fmlId] and not (fmlObj ~= nil and fmlObj.showOnFarmlandsScreen == false) then
            local fStat = farm.fieldStats and farm.fieldStats[fmlId]
            local totalHLiters = (fStat and fStat.harvestedLiters) or 0
            local totalHArea = (fStat and fStat.harvestedAreaHa) or 0
            local totalHMass = (fStat and fStat.harvestedMassKg) or 0
            local totalLostL = (fStat and fStat.lostLiters) or 0
            local totalMoney = (fStat and fStat.lossMoney) or 0
            local totalDuration = (fStat and fStat.sessionDuration) or 0

            local curTrip = farm.currentTrip
            if not fStat or ((fStat.harvestedLiters or 0) <= 0 and (fStat.harvestedAreaHa or 0) <= 0) then
                if curTrip and (curTrip.fieldId == fmlId or (self.getMasterFieldId and self:getMasterFieldId(farmId, curTrip.fieldId) == fmlId)) then
                    totalHArea = curTrip.harvestedAreaHa or 0
                    totalHLiters = curTrip.harvestedLiters or 0
                    totalHMass = curTrip.harvestedMassKg or 0
                    totalLostL = curTrip.lostLiters or 0
                    totalMoney = curTrip.lossMoney or 0
                    totalDuration = curTrip.sessionDuration or 0
                end
            end

            -- Filter out stray boundary clips on unmapped farmlands
            local isSignificantHarvest = (totalHArea >= 0.04) or (totalHLiters >= 250)
            if not isSignificantHarvest then
                totalHArea = 0
                totalHLiters = 0
                totalHMass = 0
                totalLostL = 0
                totalMoney = 0
                totalDuration = 0
            end

            -- Include if parcel belongs to an active cluster, or player actively harvested a custom plot on this parcel!
            local isClustered = (farm.fieldClusterMembers and farm.fieldClusterMembers[fmlId] ~= nil) or (farm.fieldClusters and farm.fieldClusters[fmlId] ~= nil)
            if isClustered or isSignificantHarvest then
                seen[fmlId] = true
                local areaHa = resolveFieldAreaHa(nil, fmlId)

                local cropName = (isSignificantHarvest and fStat and (fStat.lastCropName or fStat.lastCrop)) or "--"
                if cropName == "--" and isSignificantHarvest and farm.currentTrip and farm.currentTrip.fieldId == fmlId and farm.currentTrip.cropName and farm.currentTrip.cropName ~= "--" and
                    farm.currentTrip.cropName ~= "UNKNOWN" then
                    cropName = farm.currentTrip.cropName
                end

                local fReasons = (fStat and fStat.reasons) or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                local ops = (fStat and fStat.operationsCount) or 0
                if ops == 0 and (totalHLiters > 50 or totalHArea > 0.01) then
                    ops = 1
                end

                table.insert(result, {
                    fieldId = fmlId,
                    isOwned = true,
                    isContract = false,
                    nominalAreaHa = areaHa,
                    harvestedAreaHa = totalHArea,
                    harvestedLiters = totalHLiters,
                    harvestedMassKg = totalHMass,
                    lostLiters = totalLostL,
                    lossMoney = totalMoney,
                    fuelUsedL = (fStat and fStat.fuelUsedL) or 0,
                    sessionDuration = totalDuration,
                    qualityImpSum = (fStat and fStat.qualityImpSum) or 0,
                    qualityCrkSum = (fStat and fStat.qualityCrkSum) or 0,
                    qualityVolL = (fStat and fStat.qualityVolL) or 0,
                    qualityWetExSum = (fStat and fStat.qualityWetExSum) or 0,
                    lastCrop = cropName,
                    cropVolumes = (fStat and fStat.cropVolumes) or {},
                    operationsCount = ops,
                    lastYear = (fStat and fStat.lastYear) or 1,
                    reasons = fReasons
                })
            end
        end
    end

    -- 4. Add recorded fields from fieldStats that are contract missions or recorded external field operations
    if farm.fieldStats then
        local toRemove = nil
        for fid, fStat in pairs(farm.fieldStats) do
            if not seen[fid] then
                local totalHLiters = (fStat.harvestedLiters or 0)
                local totalHArea = (fStat.harvestedAreaHa or 0)
                local totalHMass = (fStat.harvestedMassKg or 0)
                local totalLostL = (fStat.lostLiters or 0)
                local totalMoney = (fStat.lossMoney or 0)
                local totalDuration = (fStat.sessionDuration or 0)
                local ownedByFarm = RH_HarvestTracker.isFieldOwnedByFarm(fid, farmId)
                local isNowContract = RH_HarvestTracker.isContractField(fid, farmId)
                local isContract = (fStat.isContract == true) or isNowContract or (ownedByFarm == false)
                local isOwned = (ownedByFarm == true) and (not isContract)
                local isGhost = (not isContract) and RH_HarvestTracker.isGhostNonFieldId(fid, farmId)

                -- Filter out non-field road/verge ghosts and stray accidental cuts (< 0.04 ha AND < 250 L)
                local hasStrawSig = fStat.strawStats and ((fStat.strawStats.harvestedAreaHa or 0) >= 0.04 or (fStat.strawStats.harvestedLiters or 0) >= 250)
                if not isGhost and (isContract or totalHArea >= 0.04 or totalHLiters >= 250 or hasStrawSig) then
                    seen[fid] = true

                    local cropName = (fStat.lastCropName or fStat.lastCrop) or "--"
                    if cropName == "--" and farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.cropName and farm.currentTrip.cropName ~= "--" and
                        farm.currentTrip.cropName ~= "UNKNOWN" then
                        cropName = farm.currentTrip.cropName
                    end

                    local fReasons = fStat.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }

                    -- Resolve authentic nominal area for contract/external field from fieldManager!
                    local areaHa = 0
                    if g_fieldManager and g_fieldManager.getFieldById then
                        local fObj = g_fieldManager:getFieldById(fid)
                        if fObj then
                            areaHa = resolveFieldAreaHa(fObj, nil)
                        end
                    end
                    if areaHa <= 0 then
                        areaHa = fStat.harvestedAreaHa or 0
                    end

                    local ops = fStat.operationsCount or 0
                    if ops == 0 and (totalHLiters > 50 or totalHArea > 0.01) then
                        ops = 1
                    end

                    table.insert(result, {
                        fieldId = fid,
                        isOwned = isOwned,
                        isContract = isContract,
                        nominalAreaHa = areaHa,
                        harvestedAreaHa = totalHArea,
                        harvestedLiters = totalHLiters,
                        harvestedMassKg = totalHMass,
                        lostLiters = totalLostL,
                        lossMoney = totalMoney,
                        fuelUsedL = fStat.fuelUsedL or 0,
                        sessionDuration = totalDuration,
                        qualityImpSum = fStat.qualityImpSum or 0,
                        qualityCrkSum = fStat.qualityCrkSum or 0,
                        qualityVolL = fStat.qualityVolL or 0,
                        qualityWetExSum = fStat.qualityWetExSum or 0,
                        lastCrop = cropName,
                        cropVolumes = fStat.cropVolumes or {},
                        operationsCount = ops,
                        lastYear = fStat.lastYear or 1,
                        reasons = fReasons
                    })
                else
                    toRemove = toRemove or {}
                    table.insert(toRemove, fid)
                end
            end
        end
        if toRemove then
            for _, fid in ipairs(toRemove) do
                farm.fieldStats[fid] = nil
            end
        end
    end

    -- 5. Add active running contract fields from missionManager if any
    local mm = g_missionManager or (g_currentMission and g_currentMission.missionManager)
    local missions = nil
    if mm then
        if mm.getActiveMissions then
            missions = mm:getActiveMissions()
        elseif mm.getMissions then
            missions = mm:getMissions()
        elseif mm.missions then
            missions = mm.missions
        end
    end
    if missions then
        for _, mission in pairs(missions) do
            local status = mission and mission.status
            local isRunning = (MissionStatus ~= nil and status == MissionStatus.RUNNING) or (status == 2)
            if mission and isRunning and mission.farmId == farmId then
                local fid = (mission.field and ((mission.field.getId and mission.field:getId()) or mission.field.fieldId or mission.field.id)) or mission.fieldId or 0
                if fid > 0 and not seen[fid] then
                    seen[fid] = true
                    local liveHarvL = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.harvestedLiters) or 0
                    local liveHarvMass = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.harvestedMassKg) or 0
                    local liveAreaHa = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.harvestedAreaHa) or 0
                    local liveLostL = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.lostLiters) or 0
                    local liveMoney = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.lossMoney) or 0
                    local liveDuration = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.sessionDuration) or 0

                    local cropName = "--"
                    if mission.fillType and g_fillTypeManager then
                        local ft = g_fillTypeManager:getFillTypeByIndex(mission.fillType)
                        if ft and ft.name then cropName = ft.name end
                    end
                    if cropName == "--" and mission.fruitType and g_fruitTypeManager and g_fruitTypeManager.getFillTypeIndexByFruitTypeIndex and g_fillTypeManager then
                        local ftIdx = g_fruitTypeManager:getFillTypeIndexByFruitTypeIndex(mission.fruitType)
                        local ft = ftIdx and g_fillTypeManager:getFillTypeByIndex(ftIdx)
                        if ft and ft.name then cropName = ft.name end
                    end
                    if cropName == "--" and farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.cropName and farm.currentTrip.cropName ~= "--" and
                        farm.currentTrip.cropName ~= "UNKNOWN" then
                        cropName = farm.currentTrip.cropName
                    end

                    local curTrip = (farm.currentTrip and farm.currentTrip.fieldId == fid) and farm.currentTrip or nil
                    local liveReasons = curTrip and curTrip.reasons or nil
                    local fReasons = {
                        speed = (liveReasons and liveReasons.speed) or 0,
                        settings = (liveReasons and liveReasons.settings) or 0,
                        moisture = (liveReasons and liveReasons.moisture) or 0,
                        wear = (liveReasons and liveReasons.wear) or 0,
                        slope = (liveReasons and liveReasons.slope) or 0
                    }

                    table.insert(result, {
                        fieldId = fid,
                        isOwned = false,
                        isContract = true,
                        nominalAreaHa = (mission.field and resolveFieldAreaHa(mission.field, fid)) or 0,
                        harvestedAreaHa = liveAreaHa,
                        harvestedLiters = liveHarvL,
                        harvestedMassKg = liveHarvMass,
                        lostLiters = liveLostL,
                        lossMoney = liveMoney,
                        fuelUsedL = (curTrip and curTrip.fuelUsedL) or 0,
                        sessionDuration = liveDuration,
                        qualityImpSum = (curTrip and curTrip.qualityImpSum) or 0,
                        qualityCrkSum = (curTrip and curTrip.qualityCrkSum) or 0,
                        qualityVolL = (curTrip and curTrip.qualityVolL) or 0,
                        qualityWetExSum = (curTrip and curTrip.qualityWetExSum) or 0,
                        lastCrop = cropName,
                        cropVolumes = {},
                        operationsCount = (liveHarvL > 0 and 1) or 0,
                        lastYear = 1,
                        reasons = fReasons
                    })
                end
            end
        end
    end

    -- 6. Consolidate merged/clustered fields into unified master entries
    if farm.fieldClusterMembers and next(farm.fieldClusterMembers) ~= nil then
        local masterMap = {}
        local nonClusterResult = {}
        local clusterChildMap = {}

        for _, entry in ipairs(result) do
            local fid = entry.fieldId
            local masterId = farm.fieldClusterMembers[fid]
            if not masterId or masterId == fid then
                masterMap[fid] = entry
                table.insert(nonClusterResult, entry)
            else
                clusterChildMap[masterId] = clusterChildMap[masterId] or {}
                table.insert(clusterChildMap[masterId], entry)
            end
        end

        for masterId, children in pairs(clusterChildMap) do
            local master = masterMap[masterId]
            if not master and #children > 0 then
                -- Master was not directly in result, promote first child as master representative
                master = children[1]
                master.fieldId = masterId
                masterMap[masterId] = master
                table.insert(nonClusterResult, master)
                table.remove(children, 1)
            end

            if master then
                master.clusterMembers = master.clusterMembers or { masterId }
                local memberSet = {}
                for _, m in ipairs(master.clusterMembers) do memberSet[m] = true end

                for _, child in ipairs(children) do
                    if not memberSet[child.fieldId] then
                        table.insert(master.clusterMembers, child.fieldId)
                        memberSet[child.fieldId] = true
                    end
                    master.nominalAreaHa = (master.nominalAreaHa or 0) + (child.nominalAreaHa or 0)
                    master.harvestedAreaHa = (master.harvestedAreaHa or 0) + (child.harvestedAreaHa or 0)
                    master.harvestedLiters = (master.harvestedLiters or 0) + (child.harvestedLiters or 0)
                    master.harvestedMassKg = (master.harvestedMassKg or 0) + (child.harvestedMassKg or 0)
                    master.lostLiters = (master.lostLiters or 0) + (child.lostLiters or 0)
                    master.lossMoney = (master.lossMoney or 0) + (child.lossMoney or 0)
                    master.fuelUsedL = (master.fuelUsedL or 0) + (child.fuelUsedL or 0)
                    master.sessionDuration = (master.sessionDuration or 0) + (child.sessionDuration or 0)
                    master.qualityImpSum = (master.qualityImpSum or 0) + (child.qualityImpSum or 0)
                    master.qualityCrkSum = (master.qualityCrkSum or 0) + (child.qualityCrkSum or 0)
                    master.qualityVolL = (master.qualityVolL or 0) + (child.qualityVolL or 0)
                    master.qualityWetExSum = (master.qualityWetExSum or 0) + (child.qualityWetExSum or 0)
                    master.operationsCount = math.max(master.operationsCount or 0, child.operationsCount or 0)
                    if (not master.lastCrop or master.lastCrop == "--") and child.lastCrop and child.lastCrop ~= "--" then
                        master.lastCrop = child.lastCrop
                    end
                    if child.reasons then
                        master.reasons = master.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                        for rK, rV in pairs(child.reasons) do
                            master.reasons[rK] = (master.reasons[rK] or 0) + (rV or 0)
                        end
                    end
                end

                -- Ensure all registered cluster members from farm.fieldClusters are accounted for
                if farm.fieldClusters and farm.fieldClusters[masterId] and farm.fieldClusters[masterId].members then
                    for cId, _ in pairs(farm.fieldClusters[masterId].members) do
                        if not memberSet[cId] then
                            table.insert(master.clusterMembers, cId)
                            memberSet[cId] = true
                            local extraArea = resolveFieldAreaHa(nil, cId)
                            master.nominalAreaHa = (master.nominalAreaHa or 0) + extraArea
                        end
                    end
                end

                table.sort(master.clusterMembers)
            else
                for _, child in ipairs(children) do
                    table.insert(nonClusterResult, child)
                end
            end
        end
        result = nonClusterResult
    end

    -- 6b. Consolidate any client-scanned or server-scanned merged clusters (even before harvest starts)
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    local clientComps = (scanner and scanner.hasClientScan and scanner:hasClientScan() and scanner.clientFarmId == farmId and scanner.clientFarmComponents) or nil
    if clientComps ~= nil then
        local byFid = {}
        for _, entry in ipairs(result) do
            byFid[entry.fieldId] = entry
        end
        local consolidated = {}
        local consumed = {}
        for _, comp in ipairs(clientComps) do
            if comp.isCustom then
                -- Custom player-created plowed plot with no map XML field ID
                local existingCustom = byFid[comp.masterFieldId]
                if existingCustom then
                    consumed[comp.masterFieldId] = true
                    existingCustom.isCustom = true
                    existingCustom.customIndex = comp.customIndex or existingCustom.customIndex or 1
                    existingCustom.nominalAreaHa = comp.realAreaHa or existingCustom.nominalAreaHa or 0
                    existingCustom.realAreaHa = comp.realAreaHa or existingCustom.realAreaHa or 0
                    existingCustom.scannedComp = comp
                    table.insert(consolidated, existingCustom)
                else
                    local topCrop, topCells = "--", -1
                    for _, cInfo in pairs(comp.crops or {}) do
                        if (cInfo.totalCells or 0) > topCells then
                            topCells = cInfo.totalCells or 0
                            topCrop = cInfo.cropName or cInfo.cropKey or "--"
                        end
                    end
                    local cIdx = comp.customIndex or 1
                    table.insert(consolidated, {
                        fieldId = comp.masterFieldId,
                        isCustom = true,
                        customIndex = cIdx,
                        isOwned = true,
                        isContract = false,
                        nominalAreaHa = comp.realAreaHa or 0,
                        realAreaHa = comp.realAreaHa or 0,
                        harvestedAreaHa = 0,
                        harvestedLiters = 0,
                        harvestedMassKg = 0,
                        lostLiters = 0,
                        lossMoney = 0,
                        fuelUsedL = 0,
                        sessionDuration = 0,
                        lastCrop = topCrop,
                        cropVolumes = {},
                        operationsCount = 0,
                        lastYear = 1,
                        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                        scannedComp = comp
                    })
                end
            elseif comp.memberFieldIds and #comp.memberFieldIds > 0 then
                local mId = comp.masterFieldId
                local master = byFid[mId]
                if not master then
                    for _, memId in ipairs(comp.memberFieldIds) do
                        if byFid[memId] then
                            master = byFid[memId]
                            master.fieldId = mId
                            break
                        end
                    end
                end
                if master then
                    master.clusterMembers = {}
                    for _, memId in ipairs(comp.memberFieldIds) do
                        table.insert(master.clusterMembers, memId)
                        if memId ~= master.fieldId and byFid[memId] and not consumed[memId] then
                            local child = byFid[memId]
                            consumed[memId] = true
                            master.harvestedAreaHa = (master.harvestedAreaHa or 0) + (child.harvestedAreaHa or 0)
                            master.harvestedLiters = (master.harvestedLiters or 0) + (child.harvestedLiters or 0)
                            master.harvestedMassKg = (master.harvestedMassKg or 0) + (child.harvestedMassKg or 0)
                            master.qualityImpSum = (master.qualityImpSum or 0) + (child.qualityImpSum or 0)
                            master.qualityCrkSum = (master.qualityCrkSum or 0) + (child.qualityCrkSum or 0)
                            master.qualityVolL = (master.qualityVolL or 0) + (child.qualityVolL or 0)
                            master.qualityWetExSum = (master.qualityWetExSum or 0) + (child.qualityWetExSum or 0)
                            master.lostLiters = (master.lostLiters or 0) + (child.lostLiters or 0)
                            master.lossMoney = (master.lossMoney or 0) + (child.lossMoney or 0)
                            master.fuelUsedL = (master.fuelUsedL or 0) + (child.fuelUsedL or 0)
                            master.sessionDuration = (master.sessionDuration or 0) + (child.sessionDuration or 0)
                            master.operationsCount = math.max(master.operationsCount or 0, child.operationsCount or 0)
                            if (not master.lastCrop or master.lastCrop == "--") and child.lastCrop and child.lastCrop ~= "--" then
                                master.lastCrop = child.lastCrop
                            end
                        end
                    end
                    consumed[master.fieldId] = true
                    master.nominalAreaHa = comp.realAreaHa or master.nominalAreaHa
                    master.realAreaHa = comp.realAreaHa or master.nominalAreaHa
                    master.scannedComp = comp
                    table.sort(master.clusterMembers)
                    table.insert(consolidated, master)
                else
                    -- Synthesize active scanned field (e.g., running contract field) directly from ground-truth scanner
                    local topCrop, topCells = "--", -1
                    for _, cInfo in pairs(comp.crops or {}) do
                        if (cInfo.totalCells or 0) > topCells then
                            topCells = cInfo.totalCells or 0
                            topCrop = cInfo.cropName or cInfo.cropKey or "--"
                        end
                    end
                    local membersCopy = {}
                    for _, memId in ipairs(comp.memberFieldIds) do
                        table.insert(membersCopy, memId)
                        consumed[memId] = true
                    end
                    table.sort(membersCopy)
                    consumed[mId] = true
                    table.insert(consolidated, {
                        fieldId = mId,
                        isOwned = not comp.isContract,
                        isContract = (comp.isContract == true),
                        nominalAreaHa = comp.realAreaHa or 0,
                        realAreaHa = comp.realAreaHa or 0,
                        harvestedAreaHa = 0,
                        harvestedLiters = 0,
                        harvestedMassKg = 0,
                        lostLiters = 0,
                        lossMoney = 0,
                        fuelUsedL = 0,
                        sessionDuration = 0,
                        lastCrop = topCrop,
                        cropVolumes = {},
                        operationsCount = 0,
                        lastYear = 1,
                        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                        clusterMembers = membersCopy,
                        scannedComp = comp
                    })
                end
            end
        end
        for _, entry in ipairs(result) do
            if not consumed[entry.fieldId] then
                table.insert(consolidated, entry)
            end
        end
        result = consolidated
    end

    -- 7. Override nominalAreaHa with scanned realAreaHa when available, and compute financial ledger
    for _, f in ipairs(result) do
        local sf = (farm.scannedFields and farm.scannedFields[f.fieldId])
        if sf and (sf.realAreaHa or 0) > 0.01 then
            f.nominalAreaHa = sf.realAreaHa
            f.realAreaHa = sf.realAreaHa
        elseif farm.fieldClusters and farm.fieldClusters[f.fieldId] and (farm.fieldClusters[f.fieldId].realAreaHa or 0) > 0.01 then
            f.nominalAreaHa = farm.fieldClusters[f.fieldId].realAreaHa
            f.realAreaHa = farm.fieldClusters[f.fieldId].realAreaHa
        end
        local pricePerLiter = 0.35
        if g_currentMission and g_currentMission.economyManager and f.lastCrop and f.lastCrop ~= "--" then
            local ftIdx = g_fillTypeManager and g_fillTypeManager:getFillTypeIndexByName(f.lastCrop)
            if ftIdx and ftIdx ~= FillType.UNKNOWN then
                if g_currentMission.economyManager.getPricePerLiter then
                    pricePerLiter = g_currentMission.economyManager:getPricePerLiter(ftIdx) or pricePerLiter
                end
            end
        end
        f.grossRevenue = (f.harvestedLiters or 0) * pricePerLiter
        f.fuelExpense = (f.fuelUsedL or 0) * 1.45 -- Realistic diesel benchmark ~ $1.45/L
        f.netMargin = f.grossRevenue - f.fuelExpense - (f.lossMoney or 0)
    end

    table.sort(result, function(a, b) return (a.fieldId or 0) < (b.fieldId or 0) end)
    return result
end

---Requests a reset of current trip measurements
