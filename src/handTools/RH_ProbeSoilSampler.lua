-- EN: Soil/windrow/bale/root-crop digging-drag sampling logic for Soil Moisture Probe.
-- UA: Логіка проб ґрунту, валків, тюків та коренеплодів для Щупа вологості ґрунту.

RH_ProbeSoilSampler = {}

local formatSiloVolume = RH_ProbeGrainSampler.formatSiloVolume
local resolveHitObject = RH_ProbeGrainSampler.resolveHitObject
local findActiveInfoTriggerSilo = RH_ProbeGrainSampler.findActiveInfoTriggerSilo
local collectPlaceableStorages = RH_ProbeGrainSampler.collectPlaceableStorages
local cloneReadingShallow = RH_ProbeGrainSampler.cloneReadingShallow

local function _u() return RH_HandToolMoistureMeter.UTIL end
local function getL10n(k, f) return _u().getL10n(k, f) end
local function isCutStubbleState(fd, gs) return _u().isCutStubbleState(fd, gs) end
local function isProbeableWindrowOrBaleFillType(cn, ib) return _u().isProbeableWindrowOrBaleFillType(cn, ib) end
local function resolveCropFillInfo(ft) return _u().resolveCropFillInfo(ft) end
local function resolveMachineTypeForCrop(cn, ms, ip) return _u().resolveMachineTypeForCrop(cn, ms, ip) end

function RH_ProbeSoilSampler.sampleSoilTarget(spec, mSys, tx, ty, tz, hitObjId)
    local r = spec.reading
    r.instrumentMode = "soil"
    r.isSilo = false
    r.isPersistent = false
    r.sampleTempC = nil
    r.siloPages = nil
    r.siloPageIdx = 1
    r.hasQuality = false
    r.impurityPct = 0.0
    r.crackedPct = 0.0
    r.grainGrade = 0
    r.qualityPriceMod = 0.0
    r.qualityMachineType = "root"
    r.fieldId = (g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil)
        and (g_farmlandManager:getFarmlandIdAtWorldPosition(tx, tz) or 0) or 0

    local isExtSync = (RH_MoistureAdapter ~= nil and RH_MoistureAdapter.isUsingExternalProvider ~= nil
        and RH_MoistureAdapter.isUsingExternalProvider() == true)

    -- 0) Root crop harvester or trailer carrying a tracked root-crop batch (Dirt Tare / Bruised / Grade)
    local qMgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
    if hitObjId ~= nil and hitObjId ~= 0 and g_currentMission ~= nil and g_currentMission.getNodeObject ~= nil
        and qMgr ~= nil and qMgr:getQualityMode() > 1 then
        local obj = resolveHitObject(hitObjId)
        if obj == nil and hitObjId ~= nil and hitObjId ~= 0
            and (g_currentMission == nil or hitObjId ~= g_currentMission.terrainRootNode) then
            obj = findActiveInfoTriggerSilo()
        end
        if obj ~= nil and obj.spec_fillUnit ~= nil and obj.getFillUnits ~= nil then
            local fillUnits = obj:getFillUnits()
            if fillUnits ~= nil then
                local isCombineObj = (obj.spec_rh_Combine ~= nil)
                for i = 1, #fillUnits do
                    local fu = fillUnits[i]
                    if fu ~= nil and fu.fillLevel ~= nil and fu.fillLevel > 1.0 and fu.fillType ~= nil and fu.fillType ~= FillType.UNKNOWN then
                        local qMType = RH_GrainQualityManager.resolveQualityMachineType(fu.fillType)
                        if qMType == "root" then
                            local fn, ft = resolveCropFillInfo(fu.fillType)
                            local imp, crk, moist = nil, nil, nil
                            if isCombineObj then
                                local cSpec = obj.spec_rh_Combine
                                if cSpec.data == nil or cSpec.data.hasQualitySupport ~= false then
                                    imp = (cSpec.tankImpurityPct ~= nil and cSpec.tankImpurityPct)
                                        or (cSpec.data and cSpec.data.impurityPct) or 0.0
                                    crk = (cSpec.tankCrackedPct ~= nil and cSpec.tankCrackedPct)
                                        or (cSpec.data and cSpec.data.crackedPct) or 0.0
                                    moist = (cSpec.tankMoisturePct ~= nil and cSpec.tankMoisturePct > 0.1) and cSpec.tankMoisturePct
                                        or (cSpec.data and cSpec.data.moisture) or 19.0
                                end
                            else
                                local batch = (qMgr.getVehicleBatchForObject ~= nil)
                                    and (qMgr:getVehicleBatchForObject(obj, i) or qMgr:getFirstVehicleBatchForObject(obj))
                                    or (obj.uniqueId ~= nil and (qMgr:getVehicleBatch(obj.uniqueId, i) or qMgr:getFirstVehicleBatch(obj.uniqueId)))
                                    or nil
                                if batch ~= nil and batch.machineType == "root" then
                                    imp = batch.impurity or 0.0
                                    crk = batch.cracked or 0.0
                                    moist = (batch.moisture and batch.moisture > 0.1) and batch.moisture or 19.0
                                end
                            end
                            if imp ~= nil and crk ~= nil then
                                local sample = (mSys ~= nil) and mSys:sampleInto(spec._sample, tx, tz, fn, "root", false) or nil
                                local limitPct = (sample and sample.moistureLimitPct) or 22.0
                                local minDryPct = (sample and sample.moistureMinDryPct) or 14.0
                                local grade, priceMod = RH_CombineMemory.computeCropQualityGrade(imp, crk, 0.0, limitPct, true)
                                r.mode = "grain"
                                r.valid = true
                                r.isContainer = true
                                r.isExternalSource = false
                                r.title = ft or fn or "Root Crop"
                                r.sourceTag = isCombineObj
                                    and string.upper(getL10n("rh_probe_src_combine", "COMBINE"))
                                    or string.upper(getL10n("rh_probe_src_trailer", "TRAILER"))
                                r.primaryLabel = getL10n("rh_probe_unit_soil", "SOIL MOISTURE")
                                r.primaryPct = moist
                                r.limitPct = limitPct
                                r.minDryPct = minDryPct
                                r.hasQuality = true
                                r.impurityPct = imp
                                r.crackedPct = crk
                                r.grainGrade = grade
                                r.qualityPriceMod = priceMod
                                r.qualityMachineType = "root"
                                r.trendPerHour = 0.0
                                r.microText = "--"
                                r.forecastText = "--"
                                if grade == 1 or grade == 2 then
                                    r.statusBadge = getL10n("rh_quality_class_" .. tostring(grade), "Class " .. tostring(grade))
                                    r.adviceText = getL10n("rh_probe_adv_root_ok", "Clean load within standard limits")
                                    r.severity = 0
                                else
                                    r.statusBadge = getL10n("rh_quality_class_" .. tostring(grade), "Class " .. tostring(grade))
                                    if (imp or 0) > (crk or 0) + 0.6 then
                                        r.adviceText = getL10n("rh_probe_adv_root_dirt", "High dirt tare: raise cleaner fan / rollers")
                                    elseif (crk or 0) > (imp or 0) + 0.6 then
                                        r.adviceText = getL10n("rh_probe_adv_root_bruise", "High bruising: reduce roller speed")
                                    else
                                        r.adviceText = getL10n("rh_probe_adv_root_mixed", "Check cleaner airflow and roller speed")
                                    end
                                    r.severity = (grade == 3) and 2 or 3
                                end
                                return
                            else
                                r.valid = false
                                r.isContainer = true
                                r.title = ft or fn or "Root Crop"
                                r.sourceTag = isCombineObj
                                    and string.upper(getL10n("rh_probe_src_combine", "COMBINE"))
                                    or string.upper(getL10n("rh_probe_src_trailer", "TRAILER"))
                                r.statusBadge = "--"
                                r.primaryPct = 0.0
                                r.limitPct = 22.0
                                r.trendPerHour = 0.0
                                r.microText = "--"
                                r.forecastText = getL10n("rh_probe_no_stored_data", "No quality record for this load")
                                r.adviceText = ""
                                r.severity = 1
                                return
                            end
                        end
                    end
                end
            end
        elseif obj ~= nil then
            local placeable = (obj.spec_silo ~= nil or obj.spec_siloExtension ~= nil) and obj or obj.placeable
            if placeable ~= nil and (placeable.spec_silo ~= nil or placeable.spec_siloExtension ~= nil) then
                local storages = collectPlaceableStorages(placeable)
                local siloLabel = (placeable.getName and placeable:getName())
                    or (g_i18n and g_i18n:hasText("category_silos") and g_i18n:getText("category_silos"))
                    or "SILO"
                local sourceTag = string.upper(tostring(siloLabel))
                local byFt = {}
                for _, st in ipairs(storages) do
                    local levels = (st.getFillLevels ~= nil and st:getFillLevels()) or st.fillLevels
                    if levels ~= nil then
                        for ftIdx, lvl in pairs(levels) do
                            if lvl ~= nil and lvl > 1.0 and ftIdx ~= nil and ftIdx ~= FillType.UNKNOWN then
                                local qMType = RH_GrainQualityManager.resolveQualityMachineType(ftIdx)
                                if qMType == "root" then
                                    local b = nil
                                    if qMgr.getStorageBatchForObject ~= nil then
                                        b = qMgr:getStorageBatchForObject(st, ftIdx)
                                    else
                                        local sKey = qMgr:resolveStorageKey(st)
                                        b = (sKey ~= nil and qMgr.getStorageBatch ~= nil) and qMgr:getStorageBatch(sKey, ftIdx) or nil
                                    end
                                    local rec = byFt[ftIdx]
                                    if rec == nil then
                                        local fn, ft = resolveCropFillInfo(ftIdx)
                                        rec = {
                                            ftIdx = ftIdx,
                                            cropName = fn,
                                            cropTitle = ft or fn or "Root Crop",
                                            totalLiters = 0.0,
                                            batch = nil,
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
                local rootCandidates = {}
                for _, rec in pairs(byFt) do
                    table.insert(rootCandidates, rec)
                end
                if #rootCandidates > 0 then
                    table.sort(rootCandidates, function(a, b)
                        if a.totalLiters ~= b.totalLiters then return a.totalLiters > b.totalLiters end
                        return a.ftIdx < b.ftIdx
                    end)
                    local pages = {}
                    for _, c in ipairs(rootCandidates) do
                        local dispTitle = string.format("%s (%s)", c.cropTitle, formatSiloVolume(c.totalLiters))
                        local sample = (mSys ~= nil) and mSys:sampleInto(spec._sample, tx, tz, c.cropName, "root", false) or nil
                        local limitPct = (sample and sample.moistureLimitPct) or 22.0
                        local minDryPct = (sample and sample.moistureMinDryPct) or 14.0
                        if c.batch ~= nil then
                            local imp = c.batch.impurity or 0.0
                            local crk = c.batch.cracked or 0.0
                            local moist = (c.batch.moisture and c.batch.moisture > 0.1) and c.batch.moisture or 19.0
                            local grade, priceMod = RH_CombineMemory.computeCropQualityGrade(imp, crk, 0.0, limitPct, true)
                            r.mode = "grain"
                            r.valid = true
                            r.isContainer = true
                            r.isExternalSource = false
                            r.title = dispTitle
                            r.sourceTag = sourceTag
                            r.primaryLabel = getL10n("rh_probe_unit_soil", "SOIL MOISTURE")
                            r.primaryPct = moist
                            r.limitPct = limitPct
                            r.minDryPct = minDryPct
                            r.hasQuality = true
                            r.impurityPct = imp
                            r.crackedPct = crk
                            r.grainGrade = grade
                            r.qualityPriceMod = priceMod
                            r.qualityMachineType = "root"
                            r.trendPerHour = 0.0
                            r.microText = "--"
                            r.forecastText = "--"
                            r.statusBadge = getL10n("rh_quality_class_" .. tostring(grade), "Class " .. tostring(grade))
                            if grade == 1 or grade == 2 then
                                r.adviceText = getL10n("rh_probe_adv_root_ok", "Clean load within standard limits")
                                r.severity = 0
                            else
                                if imp > crk + 0.6 then
                                    r.adviceText = getL10n("rh_probe_adv_root_dirt", "High dirt tare: raise cleaner fan / rollers")
                                elseif crk > imp + 0.6 then
                                    r.adviceText = getL10n("rh_probe_adv_root_bruise", "High bruising: reduce roller speed")
                                else
                                    r.adviceText = getL10n("rh_probe_adv_root_mixed", "Check cleaner airflow and roller speed")
                                end
                                r.severity = (grade == 3) and 2 or 3
                            end
                        else
                            r.valid = false
                            r.isContainer = true
                            r.hasQuality = false
                            r.title = dispTitle
                            r.sourceTag = sourceTag
                            r.statusBadge = "--"
                            r.primaryPct = 0.0
                            r.limitPct = limitPct
                            r.trendPerHour = 0.0
                            r.microText = "--"
                            r.forecastText = getL10n("rh_probe_no_stored_data", "No quality record for this load")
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
    end

    -- 1) Spear probe in a Bale (straw / hay / grass silage bales)
    if hitObjId ~= nil and hitObjId ~= 0 and g_currentMission ~= nil and g_currentMission.getNodeObject ~= nil then
        local obj = g_currentMission:getNodeObject(hitObjId)
        if obj ~= nil and obj.spec_fillUnit == nil and obj.getFillType ~= nil then
            local ftIdx = obj:getFillType()
            local fn, ft = resolveCropFillInfo(ftIdx)
            if fn ~= nil and isProbeableWindrowOrBaleFillType(fn, true) then
                local overrideMoisture = nil
                if isExtSync and RH_MoistureAdapter ~= nil and RH_MoistureAdapter.getObjectMoisture ~= nil then
                    local extObj = RH_MoistureAdapter.getObjectMoisture(obj, ftIdx)
                    if extObj ~= nil and extObj > 0 then
                        overrideMoisture = extObj
                    end
                end
                local baleTag = string.upper(getL10n("rh_probe_src_bale", "BALE"))
                if RH_ProbeGrainSampler.populateCropReading(
                    spec, mSys, tx, tz, fn, ft, ftIdx,
                    baleTag, true, true, overrideMoisture, isExtSync, true
                ) then
                    return
                end
            end
        end
    end

    -- 2) Spear probe in a ground Windrow / Swath (straw, grass, hay, swath cereals)
    if DensityMapHeightUtil ~= nil and DensityMapHeightUtil.getFillTypeAtLine ~= nil then
        local ftIdx = DensityMapHeightUtil.getFillTypeAtLine(tx, ty + 0.6, tz, tx, ty - 0.6, tz, 0.35)
        if ftIdx ~= nil and ftIdx ~= FillType.UNKNOWN then
            local fn, ft = resolveCropFillInfo(ftIdx)
            if fn ~= nil and isProbeableWindrowOrBaleFillType(fn, false) then
                local windrowTag = string.upper(getL10n("rh_probe_src_windrow", "WINDROW"))
                if RH_ProbeGrainSampler.populateCropReading(
                    spec, mSys, tx, tz, fn, ft, ftIdx,
                    windrowTag, true, false, nil, isExtSync, true
                ) then
                    return
                end
            end
        end
    end

    -- 3) Topsoil moisture measurement
    r.mode = "soil"
    r.valid = true
    r.isContainer = false
    r.isExternalSource = false
    r.primaryLabel = getL10n("rh_probe_unit_soil", "SOIL MOISTURE")

    -- Use the actual root crop standing at (tx, tz) if present (so Potato shows 20%, Sugarbeet 22%, Onion 18.5%)
    local soilRefCrop = "SUGARBEET"
    if FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil and g_fruitTypeManager ~= nil then
        local fruitIdx = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(tx, tz)
        if fruitIdx ~= nil and fruitIdx ~= FruitType.UNKNOWN then
            local fruitDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIdx)
            local fName = fruitDesc and ((fruitDesc.name ~= nil and fruitDesc.name ~= "" and fruitDesc.name)
                or (fruitDesc.fillType ~= nil and fruitDesc.fillType.name)) or nil
            if fName ~= nil and mSys ~= nil and mSys.resolveCropProfile ~= nil then
                local fProf = mSys:resolveCropProfile(fName, "root", false)
                if fProf ~= nil and fProf.mode == RH_MoistureSystem.MODE_SOIL then
                    soilRefCrop = fName
                end
            end
        end
    end

    local sample = nil
    if mSys ~= nil then
        sample = mSys:sampleInto(spec._sample, tx, tz, soilRefCrop, "root", false)
    end

    local weather = g_currentMission and g_currentMission.environment and g_currentMission.environment.weather
    local weatherReady = weather ~= nil and weather.getCurrentTemperature ~= nil
        and RH_MoistureSystem ~= nil and RH_MoistureSystem.isNativeWeatherReady ~= nil
        and RH_MoistureSystem.isNativeWeatherReady(weather)
    local ambientC = (sample and sample.ambientTempC)
        or (mSys and mSys.lastTempC)
        or (weatherReady and weather:getCurrentTemperature())
        or 16.0
    local soilPct = (sample and sample.soilMoisturePct) or 19.0
    local limitPct = (sample and sample.moistureLimitPct) or 22.0
    local minDryPct = (sample and sample.moistureMinDryPct) or 14.0
    local soilFrost = (sample and sample.soilFrost) or 0.0
    local soilState = (sample and sample.soilState) or "optimal"
    local soilTempC = ambientC
    if soilState == "frozen" then
        soilTempC = math.min(-0.5, ambientC)
    elseif soilFrost >= 0.25 then
        soilTempC = math.min(0.0, ambientC)
    elseif ambientC > 12.0 then
        soilTempC = ambientC - 2.5
    end
    r.sampleTempC = soilTempC
    local soilTypeIdx = (sample and sample.soilTypeIdx) or 0
    local clodFactor = (RH_MoistureSystem and RH_MoistureSystem.getSoilClodFactor and RH_MoistureSystem.getSoilClodFactor(soilTypeIdx)) or 1.0
    local wetDragPct = math.min(35.0, math.max(0.0, soilPct - limitPct) * 2.5)
    local dryDragPct = (minDryPct > 0.0 and soilPct < minDryPct) and math.min(28.0, (minDryPct - soilPct) * 4.5 * clodFactor) or 0.0
    local frostDragPct = (soilFrost >= 0.25) and math.min(50.0, (soilFrost - 0.20) * 62.5) or 0.0
    -- Matches RH_LoadCalculator pSoil U-shaped share drag + frost resistance 1:1
    local dragPct = math.max(wetDragPct, dryDragPct) + frostDragPct

    local fieldPrefixUpper = string.upper(getL10n("rh_probe_field_prefix", "Field"))
    r.soilTypeText = getL10n(_u().SOIL_TYPE_LABELS[soilTypeIdx] or "rh_probe_soiltype_loam", "Loam")
    r.title = (r.fieldId > 0)
        and string.format("%s #%d (%s)", getL10n("rh_probe_field_prefix", "Field"), r.fieldId, r.soilTypeText)
        or string.format("%s (%s)", getL10n("rh_probe_topsoil", "Topsoil"), r.soilTypeText)
    r.sourceTag = (r.fieldId > 0) and string.format("%s #%d", fieldPrefixUpper, r.fieldId) or string.upper(getL10n("rh_probe_badge_soil", "SOIL"))
    r.primaryPct = soilPct
    r.limitPct = limitPct
    r.minDryPct = minDryPct
    r.soilFrost = soilFrost
    r.strawPct = (sample and sample.strawWetnessPct) or 0.0
    r.soilPct = soilPct
    r.soilState = soilState
    r.soilStateText = string.upper(soilState)
    r.dragPct = dragPct
    r.trendPerHour = (sample and sample.trendPerHour) or 0.0
    r.isRaining = (sample and sample.isRaining) == true

    local mTag = (sample and sample.microTag) or "open"
    r.microText = getL10n(_u().MICRO_TAG_L10N[mTag] or "rh_probe_micro_open", mTag)
    r.forecastText = ""

    if soilState == "frozen" then
        r.adviceText = getL10n("rh_probe_soil_frozen", "Frozen ground! High share drag & severe root damage risk")
        r.statusBadge = getL10n("rh_probe_badge_frozen", "FROZEN")
        r.severity = 4
    elseif soilState == "muddy" or soilPct > 30.0 then
        r.adviceText = getL10n("rh_probe_soil_muddy", "Muddy! High share drag & mud clog risk")
        r.statusBadge = getL10n("rh_probe_badge_muddy", "MUDDY")
        r.severity = 3
    elseif soilState == "sticky" or soilPct > limitPct then
        r.adviceText = getL10n("rh_probe_soil_sticky", "Sticky soil - open root cleaner turbines")
        r.statusBadge = getL10n("rh_probe_badge_sticky", "STICKY")
        r.severity = 2
    elseif soilState == "dry" and minDryPct > 0.0 and soilPct < minDryPct then
        r.adviceText = getL10n("rh_probe_soil_overdry", "Baked dry ground — hard clods increase drag & root breakage")
        r.statusBadge = getL10n("rh_probe_badge_dry", "DRY")
        r.severity = 1
    elseif soilState == "dry" then
        r.adviceText = getL10n("rh_probe_soil_dry", "Dry firm ground - easy digging")
        r.statusBadge = getL10n("rh_probe_badge_dry", "DRY")
        r.severity = 0
    else
        r.adviceText = getL10n("rh_probe_soil_optimal", "Optimal soil moisture for root harvest")
        r.statusBadge = getL10n("rh_probe_badge_optimal", "OPTIMAL")
        r.severity = 0
    end
end

-- ----------------------------------------------------------------------------
-- LIVE 3D BACKLIT LCD DISPLAY (RIGID SCENEGRAPH 7-SEGMENT MESHES, ZERO LAG)
-- ----------------------------------------------------------------------------

-- Standard 7-segment truth tables: a(1), b(2), c(3), d(4), e(5), f(6), g(7)
