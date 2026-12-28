-- EN: Grain/container/silo/bale/standing-crop sampling logic for Grain Moisture Meter.
-- UA: Логіка проб зерна, контейнерів, силосів, тюків та стоячої культури для Вологоміра зерна.

RH_ProbeGrainSampler = {}

local function _u() return RH_HandToolMoistureMeter.UTIL end
local function getL10n(k, f) return _u().getL10n(k, f) end
local function isCutStubbleState(fd, gs) return _u().isCutStubbleState(fd, gs) end
local function isProbeableWindrowOrBaleFillType(cn, ib) return _u().isProbeableWindrowOrBaleFillType(cn, ib) end
local function resolveCropFillInfo(ft) return _u().resolveCropFillInfo(ft) end
local function resolveMachineTypeForCrop(cn, ms, ip) return _u().resolveMachineTypeForCrop(cn, ms, ip) end

local SILO_EXCLUDED_FILLS = {
    DIESEL = true, DEF = true, AIR = true, ELECTRICCHARGE = true,
    STRAW = true, GRASS = true, GRASS_WINDROW = true, DRYGRASS = true, DRYGRASS_WINDROW = true,
    HAY = true, SILAGE = true, CHAFF = true, MANURE = true, LIQUIDMANURE = true, DIGESTATE = true,
    LIME = true, FERTILIZER = true, LIQUIDFERTILIZER = true, HERBICIDE = true, SEEDS = true,
    WATER = true, MILK = true, WOODCHIPS = true, FORAGE = true, FORAGE_MIXING = true,
    MINERAL_FEED = true, PIGFOOD = true, ROAD_SALT = true, SNOW = true, STONE = true,
}

local function formatSiloVolume(liters)
    local rounded = math.floor((tonumber(liters) or 0) + 0.5)
    if g_i18n ~= nil and g_i18n.formatVolume ~= nil then
        return g_i18n:formatVolume(rounded, 0)
    end
    return string.format("%d L", rounded)
end

local function resolveHitObject(hitObjId)
    if hitObjId == nil or hitObjId == 0 or g_currentMission == nil or g_currentMission.getNodeObject == nil then
        return nil
    end
    local node = hitObjId
    for _ = 1, 8 do
        local obj = g_currentMission:getNodeObject(node)
        if obj ~= nil then
            return obj
        end
        if getParent == nil or entityExists == nil or not entityExists(node) then
            break
        end
        node = getParent(node)
        if node == nil or node == 0 then
            break
        end
    end
    return nil
end

local function findActiveInfoTriggerSilo()
    local placeables = g_currentMission and g_currentMission.placeableSystem and g_currentMission.placeableSystem.placeables
    if placeables == nil then
        return nil
    end
    for _, p in ipairs(placeables) do
        if p ~= nil and p.spec_infoTrigger ~= nil and p.spec_infoTrigger.showInfo == true
            and (p.spec_silo ~= nil or p.spec_siloExtension ~= nil) then
            return p
        end
    end
    return nil
end

local function collectPlaceableStorages(placeable)
    local storages = {}
    local seen = {}
    local function addStorage(st)
        if st ~= nil and not seen[st] then
            seen[st] = true
            table.insert(storages, st)
        end
    end
    if placeable.spec_silo ~= nil then
        if placeable.spec_silo.storages ~= nil then
            for _, st in ipairs(placeable.spec_silo.storages) do
                addStorage(st)
            end
        end
        if placeable.spec_silo.loadingStation ~= nil and placeable.spec_silo.loadingStation.sourceStorages ~= nil then
            for _, st in pairs(placeable.spec_silo.loadingStation.sourceStorages) do
                addStorage(st)
            end
        end
    end
    if placeable.spec_siloExtension ~= nil and placeable.spec_siloExtension.storage ~= nil then
        addStorage(placeable.spec_siloExtension.storage)
    end
    return storages
end

local function cloneReadingShallow(src)
    local copy = {}
    for k, v in pairs(src) do
        if k ~= "siloPages" then
            copy[k] = v
        end
    end
    return copy
end

RH_ProbeGrainSampler.formatSiloVolume = formatSiloVolume
RH_ProbeGrainSampler.resolveHitObject = resolveHitObject
RH_ProbeGrainSampler.findActiveInfoTriggerSilo = findActiveInfoTriggerSilo
RH_ProbeGrainSampler.collectPlaceableStorages = collectPlaceableStorages
RH_ProbeGrainSampler.cloneReadingShallow = cloneReadingShallow

function RH_ProbeGrainSampler.sampleGrainTarget(spec, mSys, tx, ty, tz, hitObjId)
    local r = spec.reading
    r.mode = "grain"
    r.instrumentMode = "grain"
    r.valid = false
    r.isContainer = false
    r.isSilo = false
    r.isPersistent = false
    r.sampleTempC = nil
    r.siloPages = nil
    r.siloPageIdx = 1
    r.isExternalSource = false
    r.hasQuality = false
    r.impurityPct = 0.0
    r.crackedPct = 0.0
    r.grainGrade = 0
    r.qualityPriceMod = 0.0
    r.qualityMachineType = "grain"
    r.fieldId = (g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil)
        and (g_farmlandManager:getFarmlandIdAtWorldPosition(tx, tz) or 0) or 0

    local cropName = nil
    local cropTitle = nil
    local cropFillTypeIdx = nil
    local matchedFuIdx = 1
    local matchedBatch = nil
    local matchedCombineSpec = nil
    local fieldPrefixUpper = string.upper(getL10n("rh_probe_field_prefix", "Field"))
    local sourceTag = fieldPrefixUpper
    local isContainer = false
    local overrideMoisture = nil
    local usedExtObj = false
    local isExtSync = (RH_MoistureAdapter ~= nil and RH_MoistureAdapter.isUsingExternalProvider ~= nil and RH_MoistureAdapter.isUsingExternalProvider() == true)
    local qMgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager

    -- 1) Vehicle / Combine / Trailer
    if hitObjId ~= nil and hitObjId ~= 0 and g_currentMission ~= nil and g_currentMission.getNodeObject ~= nil then
        local obj = resolveHitObject(hitObjId)
        if obj == nil and (g_currentMission == nil or hitObjId ~= g_currentMission.terrainRootNode) then
            obj = findActiveInfoTriggerSilo()
        end
        if obj ~= nil and obj.spec_fillUnit ~= nil and obj.getFillUnits ~= nil then
            isContainer = true
            local isCombineObj = (obj.spec_rh_Combine ~= nil)
            sourceTag = isCombineObj
                and string.upper(getL10n("rh_probe_src_combine", "COMBINE"))
                or string.upper(getL10n("rh_probe_src_trailer", "TRAILER"))

            local fillUnits = obj:getFillUnits()
            if fillUnits ~= nil then
                for i = 1, #fillUnits do
                    local fu = fillUnits[i]
                    if fu ~= nil and fu.fillLevel ~= nil and fu.fillLevel > 1.0 and fu.fillType ~= nil and fu.fillType ~= FillType.UNKNOWN then
                        local fn, ft = resolveCropFillInfo(fu.fillType)
                        if fn ~= nil and fn ~= "DIESEL" and fn ~= "DEF" and fn ~= "AIR" and fn ~= "ELECTRICCHARGE" then
                            cropName = fn
                            cropTitle = ft
                            cropFillTypeIdx = fu.fillType
                            matchedFuIdx = i
                            if isCombineObj then
                                local cSpec = obj.spec_rh_Combine
                                matchedCombineSpec = cSpec
                                if isExtSync and RH_MoistureAdapter ~= nil and RH_MoistureAdapter.getObjectMoisture ~= nil then
                                    local extObj = RH_MoistureAdapter.getObjectMoisture(obj, fu.fillType, i)
                                    if extObj ~= nil and extObj > 0 then
                                        overrideMoisture = extObj
                                        usedExtObj = true
                                    end
                                end
                                if overrideMoisture == nil then
                                    if cSpec.tankMoisturePct ~= nil and cSpec.tankMoisturePct > 0 then
                                        overrideMoisture = cSpec.tankMoisturePct
                                    elseif cSpec.data ~= nil and cSpec.data.moisture ~= nil and cSpec.data.moisture > 0 then
                                        overrideMoisture = cSpec.data.moisture
                                    end
                                end
                            else
                                if qMgr ~= nil and qMgr.getVehicleBatchForObject ~= nil then
                                    matchedBatch = qMgr:getVehicleBatchForObject(obj, i)
                                    if matchedBatch == nil and qMgr.getFirstVehicleBatchForObject ~= nil then
                                        matchedBatch = qMgr:getFirstVehicleBatchForObject(obj)
                                    end
                                elseif qMgr ~= nil and obj.uniqueId ~= nil then
                                    matchedBatch = qMgr:getVehicleBatch(obj.uniqueId, i)
                                    if matchedBatch == nil then
                                        matchedBatch = qMgr:getFirstVehicleBatch(obj.uniqueId)
                                    end
                                end
                                if isExtSync and RH_MoistureAdapter ~= nil and RH_MoistureAdapter.getObjectMoisture ~= nil then
                                    local extObj = RH_MoistureAdapter.getObjectMoisture(obj, fu.fillType, i)
                                    if extObj ~= nil and extObj > 0 then
                                        overrideMoisture = extObj
                                        usedExtObj = true
                                    end
                                end
                                if overrideMoisture == nil and matchedBatch ~= nil and (matchedBatch.moisture or 0) > 0.1 then
                                    overrideMoisture = matchedBatch.moisture
                                end
                                if overrideMoisture == nil and mSys ~= nil then
                                    local storedM = nil
                                    if mSys.getContainerMoistureForVehicle ~= nil then
                                        storedM = mSys:getContainerMoistureForVehicle(obj)
                                    elseif mSys.getContainerMoisture ~= nil and obj.uniqueId ~= nil then
                                        storedM = mSys:getContainerMoisture(obj.uniqueId)
                                    end
                                    if storedM ~= nil and storedM > 0 then
                                        overrideMoisture = storedM
                                    end
                                end
                                if overrideMoisture == nil and obj.rhStoredMoisturePct ~= nil and obj.rhStoredMoisturePct > 0 then
                                    overrideMoisture = obj.rhStoredMoisturePct
                                end
                            end
                            break
                        end
                    end
                end
            end

            if cropName == nil then
                if not isCombineObj then
                    obj.rhStoredMoisturePct = nil
                    if mSys ~= nil then
                        if mSys.clearContainerMoistureForVehicle ~= nil then
                            mSys:clearContainerMoistureForVehicle(obj, g_server ~= nil)
                        elseif mSys.setContainerMoisture ~= nil and obj.uniqueId ~= nil then
                            mSys:setContainerMoisture(obj.uniqueId, nil, nil, g_server ~= nil, obj)
                        end
                    end
                end
                r.valid = false
                r.isContainer = true
                r.title = getL10n("rh_probe_empty_container", "Container is empty")
                r.sourceTag = sourceTag
                r.statusBadge = "--"
                r.primaryPct = 0.0
                r.limitPct = 14.5
                r.strawPct = 0.0
                r.trendPerHour = 0.0
                r.microText = "--"
                r.forecastText = getL10n("rh_probe_empty_hint", "No harvested grain inside to sample")
                r.adviceText = ""
                r.severity = 1
                return
            end

            if not isCombineObj and overrideMoisture == nil then
                local resolvedMType = (cropFillTypeIdx ~= nil and RH_GrainQualityManager and RH_GrainQualityManager.resolveQualityMachineType)
                    and RH_GrainQualityManager.resolveQualityMachineType(cropFillTypeIdx) or nil
                if resolvedMType == "root" then
                    r.valid = false
                    r.isContainer = true
                    r.title = cropTitle or cropName
                    r.sourceTag = sourceTag
                    r.statusBadge = "--"
                    r.primaryPct = 0.0
                    r.limitPct = 14.5
                    r.strawPct = 0.0
                    r.trendPerHour = 0.0
                    r.microText = "--"
                    r.forecastText = getL10n("rh_probe_err_use_soil_probe", "Root crop: use Soil Moisture Probe")
                    r.adviceText = ""
                    r.severity = 1
                    return
                elseif matchedBatch ~= nil then
                    if matchedBatch.moisture ~= nil and matchedBatch.moisture > 0.1 then
                        overrideMoisture = matchedBatch.moisture
                    else
                        overrideMoisture = nil
                    end
                else
                    r.valid = false
                    r.isContainer = true
                    r.title = cropTitle or cropName
                    r.sourceTag = sourceTag
                    r.statusBadge = "--"
                    r.primaryPct = 0.0
                    r.limitPct = 14.5
                    r.strawPct = 0.0
                    r.trendPerHour = 0.0
                    r.microText = "--"
                    r.forecastText = getL10n("rh_probe_no_stored_data", "No moisture record for this load")
                    r.adviceText = ""
                    r.severity = 1
                    return
                end
            end
        elseif obj ~= nil then
            local placeable = (obj.spec_silo ~= nil or obj.spec_siloExtension ~= nil) and obj or obj.placeable
            if placeable ~= nil and (placeable.spec_silo ~= nil or placeable.spec_siloExtension ~= nil) then
                isContainer = true
                local siloLabel = (placeable.getName and placeable:getName())
                    or (g_i18n and g_i18n:hasText("category_silos") and g_i18n:getText("category_silos"))
                    or "SILO"
                sourceTag = string.upper(tostring(siloLabel))

                local storages = collectPlaceableStorages(placeable)
                local byFt = {}
                for _, st in ipairs(storages) do
                    local levels = (st.getFillLevels ~= nil and st:getFillLevels()) or st.fillLevels
                    if levels ~= nil then
                        for ftIdx, lvl in pairs(levels) do
                            if lvl ~= nil and lvl > 1.0 and ftIdx ~= nil and ftIdx ~= FillType.UNKNOWN then
                                local fn, ft = resolveCropFillInfo(ftIdx)
                                if fn ~= nil and not SILO_EXCLUDED_FILLS[string.upper(fn)] then
                                    local b = nil
                                    if qMgr ~= nil then
                                        if qMgr.getStorageBatchForObject ~= nil then
                                            b = qMgr:getStorageBatchForObject(st, ftIdx)
                                        elseif qMgr.getStorageBatch ~= nil then
                                            local sKey = qMgr:resolveStorageKey(st)
                                            if sKey ~= nil then
                                                b = qMgr:getStorageBatch(sKey, ftIdx)
                                            end
                                        end
                                    end
                                    local rec = byFt[ftIdx]
                                    if rec == nil then
                                        rec = {
                                            ftIdx = ftIdx,
                                            cropName = fn,
                                            cropTitle = ft or fn,
                                            totalLiters = 0.0,
                                            batch = nil,
                                            mType = (RH_GrainQualityManager and RH_GrainQualityManager.resolveQualityMachineType)
                                                and RH_GrainQualityManager.resolveQualityMachineType(ftIdx) or "grain",
                                        }
                                        byFt[ftIdx] = rec
                                    end
                                    rec.totalLiters = rec.totalLiters + lvl
                                    if rec.batch == nil and b ~= nil then
                                        rec.batch = b
                                    end
                                end
                            end
                        end
                    end
                end

                local grainCandidates = {}
                local rootCandidates = {}
                for _, rec in pairs(byFt) do
                    if rec.mType == "root" then
                        table.insert(rootCandidates, rec)
                    else
                        table.insert(grainCandidates, rec)
                    end
                end

                if #grainCandidates == 0 then
                    if #rootCandidates > 0 then
                        table.sort(rootCandidates, function(a, b)
                            if a.totalLiters ~= b.totalLiters then return a.totalLiters > b.totalLiters end
                            return a.ftIdx < b.ftIdx
                        end)
                        local c0 = rootCandidates[1]
                        r.valid = false
                        r.isContainer = true
                        r.isSilo = true
                        r.isPersistent = true
                        r.title = string.format("%s (%s)", c0.cropTitle, formatSiloVolume(c0.totalLiters))
                        r.sourceTag = sourceTag
                        r.statusBadge = "--"
                        r.primaryPct = 0.0
                        r.limitPct = 22.0
                        r.strawPct = 0.0
                        r.trendPerHour = 0.0
                        r.microText = "--"
                        r.forecastText = getL10n("rh_probe_err_use_soil_probe", "Root crop: use Soil Moisture Probe")
                        r.adviceText = ""
                        r.severity = 1
                        return
                    end
                    r.valid = false
                    r.isContainer = true
                    r.isSilo = false
                    r.isPersistent = false
                    r.title = getL10n("rh_probe_empty_container", "Container is empty")
                    r.sourceTag = sourceTag
                    r.statusBadge = "--"
                    r.primaryPct = 0.0
                    r.limitPct = 14.5
                    r.strawPct = 0.0
                    r.trendPerHour = 0.0
                    r.microText = "--"
                    r.forecastText = getL10n("rh_probe_empty_hint", "No harvested grain inside to sample")
                    r.adviceText = ""
                    r.severity = 1
                    return
                end

                table.sort(grainCandidates, function(a, b)
                    if a.totalLiters ~= b.totalLiters then return a.totalLiters > b.totalLiters end
                    return a.ftIdx < b.ftIdx
                end)

                local pages = {}
                local hasExtMoist = (RH_MoistureAdapter ~= nil
                    and RH_MoistureAdapter.hasExternalPricingProvider ~= nil
                    and RH_MoistureAdapter.hasExternalPricingProvider())
                for _, c in ipairs(grainCandidates) do
                    local dispTitle = string.format("%s (%s)", c.cropTitle, formatSiloVolume(c.totalLiters))
                    r.hasQuality = false
                    r.impurityPct = 0.0
                    r.crackedPct = 0.0
                    r.grainGrade = 0
                    r.qualityPriceMod = 0.0
                    r.qualityMachineType = c.mType or "grain"
                    local extSiloM = nil
                    if isExtSync and RH_MoistureAdapter ~= nil and RH_MoistureAdapter.getObjectMoisture ~= nil then
                        local extObj = RH_MoistureAdapter.getObjectMoisture(placeable, c.ftIdx, nil)
                        if extObj ~= nil and extObj > 0 then
                            extSiloM = extObj
                        end
                    end
                    if c.batch ~= nil or extSiloM ~= nil then
                        local ovM = extSiloM
                            or ((c.batch ~= nil and c.batch.moisture ~= nil and c.batch.moisture > 0.1)
                                and c.batch.moisture or nil)
                        RH_ProbeGrainSampler.populateCropReading(
                            spec, mSys, tx, tz, c.cropName, dispTitle, c.ftIdx,
                            sourceTag, false, true, ovM, (extSiloM ~= nil), false
                        )
                        if r.valid == true and c.batch ~= nil and qMgr ~= nil and qMgr:getQualityMode() > 1 then
                            local qMType = c.batch.machineType or c.mType
                            if qMType ~= nil then
                                local imp = c.batch.impurity or 0.0
                                local crk = c.batch.cracked or 0.0
                                local grade, priceMod = RH_CombineMemory.computeCropQualityGrade(imp, crk, r.primaryPct, r.limitPct, hasExtMoist)
                                r.hasQuality = true
                                r.impurityPct = imp
                                r.crackedPct = crk
                                r.grainGrade = grade
                                r.qualityPriceMod = priceMod
                                r.qualityMachineType = qMType
                            end
                        end
                    else
                        r.valid = false
                        r.isContainer = true
                        r.isSilo = true
                        r.title = dispTitle
                        r.sourceTag = sourceTag
                        r.statusBadge = "--"
                        r.primaryPct = 0.0
                        r.limitPct = 14.5
                        r.strawPct = 0.0
                        r.trendPerHour = 0.0
                        r.microText = "--"
                        r.forecastText = getL10n("rh_probe_no_stored_data", "No moisture record for this load")
                        r.adviceText = ""
                        r.severity = 1
                    end
                    r.isSilo = true
                    table.insert(pages, cloneReadingShallow(r))
                end

                local firstPage = pages[1]
                for k, v in pairs(firstPage) do
                    r[k] = v
                end
                r.isSilo = true
                r.isPersistent = true
                r.siloPages = pages
                r.siloPageIdx = 1
                return
            end
        end
    end

    -- 2) Standing crop at world pos ONLY (strictly ignore harvested stubble / cutState)
    if cropName == nil and FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil then
        local fruitIdx, growthState = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(tx, tz)
        if fruitIdx ~= nil and fruitIdx ~= FruitType.UNKNOWN and g_fruitTypeManager ~= nil then
            local fruitDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIdx)
            if fruitDesc ~= nil and not isCutStubbleState(fruitDesc, growthState) then
                cropName = (fruitDesc.name ~= nil and fruitDesc.name ~= "") and fruitDesc.name
                    or (fruitDesc.fillType ~= nil and fruitDesc.fillType.name) or nil
                cropTitle = (fruitDesc.title ~= nil and fruitDesc.title ~= "") and fruitDesc.title
                    or (fruitDesc.fillType ~= nil and (fruitDesc.fillType.title or fruitDesc.fillType.name))
                    or cropName
                if fruitDesc.fillType ~= nil then
                    cropFillTypeIdx = fruitDesc.fillType.index
                end
                if cropName ~= nil then
                    sourceTag = (r.fieldId > 0) and string.format("%s #%d", fieldPrefixUpper, r.fieldId) or fieldPrefixUpper
                end
            end
        end
    end

    if cropName == nil then
        r.valid = false
        r.isContainer = false
        r.title = getL10n("rh_probe_no_crop", "No crop detected")
        r.sourceTag = "--"
        r.statusBadge = "--"
        r.primaryPct = 0.0
        r.limitPct = 14.5
        r.strawPct = 0.0
        r.trendPerHour = 0.0
        r.microText = "--"
        r.forecastText = getL10n("rh_probe_aim_crop", "Aim at standing crop, combine, or trailer")
        r.adviceText = ""
        r.severity = 0
        return
    end

    RH_ProbeGrainSampler.populateCropReading(
        spec, mSys, tx, tz, cropName, cropTitle, cropFillTypeIdx,
        sourceTag, false, isContainer, overrideMoisture,
        (isContainer and usedExtObj) or ((not isContainer) and isExtSync), false
    )

    -- Populate container crop quality metrics (Grain / Specialty) when tracking is enabled
    if r.valid == true and isContainer and qMgr ~= nil and qMgr:getQualityMode() > 1 then
        local qMType = RH_GrainQualityManager.resolveQualityMachineType(cropFillTypeIdx)
        if qMType ~= nil then
            local imp, crk = nil, nil
            if matchedCombineSpec ~= nil and (matchedCombineSpec.data == nil or matchedCombineSpec.data.hasQualitySupport ~= false) then
                imp = (matchedCombineSpec.tankImpurityPct ~= nil and matchedCombineSpec.tankImpurityPct)
                    or (matchedCombineSpec.data and matchedCombineSpec.data.impurityPct) or nil
                crk = (matchedCombineSpec.tankCrackedPct ~= nil and matchedCombineSpec.tankCrackedPct)
                    or (matchedCombineSpec.data and matchedCombineSpec.data.crackedPct) or nil
            elseif matchedBatch ~= nil then
                imp = matchedBatch.impurity or 0.0
                crk = matchedBatch.cracked or 0.0
                qMType = matchedBatch.machineType or qMType
            end
            if imp ~= nil and crk ~= nil then
                local hasExtMoist = (RH_MoistureAdapter ~= nil
                    and RH_MoistureAdapter.hasExternalPricingProvider ~= nil
                    and RH_MoistureAdapter.hasExternalPricingProvider())
                local grade, priceMod = RH_CombineMemory.computeCropQualityGrade(imp, crk, r.primaryPct, r.limitPct, hasExtMoist)
                r.hasQuality = true
                r.impurityPct = imp
                r.crackedPct = crk
                r.grainGrade = grade
                r.qualityPriceMod = priceMod
                r.qualityMachineType = qMType
            end
        end
    end
end

function RH_ProbeGrainSampler.populateCropReading(
    spec, mSys, tx, tz, cropName, cropTitle, cropFillTypeIdx,
    sourceTag, isPickup, isContainer, overrideMoisture, isExtSync, allowSoilFallback
)
    local r = spec.reading
    if cropTitle == nil and g_fillTypeManager ~= nil then
        local ft = g_fillTypeManager:getFillTypeByName(cropName)
        cropTitle = (ft ~= nil and ft.title) or cropName
    end

    local machineType = resolveMachineTypeForCrop(cropName, mSys, isPickup)
    local sample = nil

    if RH_MoistureAdapter ~= nil and RH_MoistureAdapter.samplePositionInto ~= nil then
        sample = RH_MoistureAdapter.samplePositionInto(spec._sample, tx, tz, cropName, machineType, isPickup, cropFillTypeIdx)
    elseif mSys ~= nil then
        sample = mSys:sampleInto(spec._sample, tx, tz, cropName, machineType, isPickup)
    end

    local mMode = sample and sample.moistureMode or RH_MoistureSystem.MODE_GRAIN
    local isSoilCrop = (mMode == RH_MoistureSystem.MODE_SOIL)

    -- Subterranean root crops cannot be measured in a grain cup:
    -- Grain Moisture Meter directs to Soil Probe; Soil Moisture Probe falls through cleanly to soil sampling.
    if isSoilCrop then
        if allowSoilFallback then
            return false
        end
        r.mode = "grain"
        r.instrumentMode = spec.mode
        r.valid = false
        r.isContainer = isContainer
        r.title = cropTitle or cropName
        r.sourceTag = sourceTag
        r.statusBadge = getL10n("rh_probe_badge_soil_only", "SOIL ONLY")
        r.primaryPct = 0.0
        r.limitPct = 0.0
        r.strawPct = 0.0
        r.trendPerHour = 0.0
        r.microText = "--"
        r.forecastText = getL10n("rh_probe_use_soil_probe", "Root crop: check with Soil Probe")
        r.adviceText = ""
        r.severity = 1
        return true
    end

    local validOverride = (type(overrideMoisture) == "number" and overrideMoisture > 0.1)
    local primaryPct = (validOverride and overrideMoisture) or (sample and sample.primaryMoisturePct) or 13.5
    local limitPct = (sample and sample.moistureLimitPct) or 14.5
    local minDryPct = (sample and sample.moistureMinDryPct) or 0.0
    local strawPct = (sample and sample.strawWetnessPct) or 0.0
    local strawRatio = (sample and sample.strawWetnessRatio) or 0.0
    local usedExternal = (sample ~= nil and sample.source == "external") or (isExtSync and validOverride)
    local weather = g_currentMission and g_currentMission.environment and g_currentMission.environment.weather
    local weatherReady = weather ~= nil and weather.getCurrentTemperature ~= nil
        and RH_MoistureSystem ~= nil and RH_MoistureSystem.isNativeWeatherReady ~= nil
        and RH_MoistureSystem.isNativeWeatherReady(weather)
    local tempC = (sample and sample.ambientTempC)
        or (mSys and mSys.lastTempC)
        or (weatherReady and weather:getCurrentTemperature())
        or 18.0

    r.mode = "grain"
    r.instrumentMode = spec.mode
    r.valid = true
    r.isContainer = isContainer
    r.isExternalSource = usedExternal
    r.sampleTempC = tempC
    r.title = cropTitle or cropName
    r.sourceTag = usedExternal and (sourceTag .. " | EXT") or sourceTag
    r.primaryPct = primaryPct
    r.limitPct = limitPct
    r.minDryPct = minDryPct
    r.soilFrost = (sample and sample.soilFrost) or 0.0
    if isContainer and spec.mode == "soil" then
        r.primaryLabel = getL10n("rh_probe_unit_bale", "BALE MOISTURE")
    elseif mMode == RH_MoistureSystem.MODE_WINDROW then
        r.primaryLabel = getL10n("rh_probe_unit_windrow", "WINDROW MOISTURE")
    elseif mMode == RH_MoistureSystem.MODE_FORAGE then
        r.primaryLabel = getL10n("rh_probe_unit_forage", "FORAGE MOISTURE")
    elseif mMode == RH_MoistureSystem.MODE_SURFACE then
        r.primaryLabel = getL10n("rh_probe_unit_crop", "CROP MOISTURE")
    else
        r.primaryLabel = getL10n("rh_probe_unit_grain", "GRAIN MOISTURE")
    end
    r.strawPct = strawPct
    if strawRatio > 0.60 then
        r.strawText = string.format("%.0f%% (%s)", strawPct, getL10n("rh_probe_dew_heavy", "Heavy Dew"))
    elseif strawRatio > 0.30 then
        r.strawText = string.format("%.0f%% (%s)", strawPct, getL10n("rh_probe_dew_damp", "Damp"))
    else
        r.strawText = string.format("%.0f%% (%s)", strawPct, getL10n("rh_probe_dew_dry", "Dry"))
    end
    r.soilPct = (sample and sample.soilMoisturePct) or 18.0
    r.trendPerHour = (sample and sample.trendPerHour) or 0.0
    r.isRaining = (sample and sample.isRaining) == true

    local mTag = (sample and sample.microTag) or "open"
    r.microText = getL10n(_u().MICRO_TAG_L10N[mTag] or "rh_probe_micro_open", mTag)
    r.forecastText = ""

    local excess = primaryPct - limitPct
    if excess > 4.0 then
        r.adviceText = getL10n("rh_probe_adv_wait", "Too wet - wait for drying window")
        r.statusBadge = getL10n("rh_probe_badge_too_wet", "TOO WET")
        r.severity = 3
    elseif excess > 0.5 then
        r.adviceText = getL10n("rh_probe_adv_tune", "Damp - tune Green Zone / slow down")
        r.statusBadge = getL10n("rh_probe_badge_damp", "DAMP")
        r.severity = 2
    elseif minDryPct > 0.0 and primaryPct < minDryPct then
        r.adviceText = getL10n("rh_probe_adv_overdry", "Over-dry! Shatter & cracking risk — lower rotor/fan or harvest with dew")
        r.statusBadge = getL10n("rh_probe_badge_overdry", "OVER-DRY")
        r.severity = (primaryPct < (minDryPct - 1.5)) and 2 or 1
    elseif (not isContainer) and strawRatio > 0.55 then
        r.adviceText = getL10n("rh_probe_adv_dew", "Heavy dew on straw - avoid chopping")
        r.statusBadge = getL10n("rh_probe_badge_heavy_dew", "HEAVY DEW")
        r.severity = 1
    else
        r.adviceText = getL10n("rh_probe_adv_optimal", "Optimal harvest moisture")
        r.statusBadge = getL10n("rh_probe_badge_optimal", "OPTIMAL")
        r.severity = 0
    end
    return true
end

