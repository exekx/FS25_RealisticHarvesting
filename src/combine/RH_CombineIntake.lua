-- EN: Crop intake, bunker fill scaling, discharge tracking, and crop-change hooks for rhm_Combine.
-- UA: Надходження врожаю, масштабування бункера, розвантаження та зміна культури для rhm_Combine.

rhm_Combine = rhm_Combine or {}

local NON_CROP_UTILITY_NAMES = {
    DIESEL = true,
    DEF = true,
    WATER = true,
    AIR = true,
    SILAGE_ADDITIVE = true,
    METHANE = true,
    ELECTRICCHARGE = true,
    GREASE = true,
}

function rhm_Combine.isNonCropUtilityFillType(fillTypeIndex)
    if fillTypeIndex == nil or (FillType ~= nil and fillTypeIndex == FillType.UNKNOWN) then
        return false
    end
    if FillType ~= nil then
        if fillTypeIndex == FillType.DIESEL or fillTypeIndex == FillType.DEF
            or fillTypeIndex == FillType.SILAGE_ADDITIVE or fillTypeIndex == FillType.WATER
            or fillTypeIndex == FillType.AIR or fillTypeIndex == FillType.METHANE
            or fillTypeIndex == FillType.ELECTRICCHARGE or fillTypeIndex == FillType.GREASE then
            return true
        end
    end
    if g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeNameByIndex ~= nil then
        local name = g_fillTypeManager:getFillTypeNameByIndex(fillTypeIndex)
        if type(name) == "string" and NON_CROP_UTILITY_NAMES[string.upper(name)] then
            return true
        end
    end
    return false
end

---EN: Override for addFillUnitFillLevel — scales incoming yield directly at bunker entry and tracks harvested liters.
---    Physical losses (speed overload, improper calibration, moisture, slope) are subtracted on intake,
---    ensuring the grain tank fills cleanly to 100% capacity without post-tick negative deductions or packet jitter.
---UA: Перевизначення addFillUnitFillLevel — масштабує надходження врожаю на вході в бункер та відстежує літри.
---    Фізичні втрати (перевантаження, неточні налаштування, вологість, схил) віднімаються одразу при надходженні,
---    гарантуючи чисте наповнення бункера рівно до 100% без віднімання часток літра постфактум та мережевого тремтіння.
function rhm_Combine:addFillUnitFillLevel(superFunc, farmId, fillUnitIndex, fillLevelDelta, fillTypeIndex, toolType, fillPositionData, ...)
    local spec = self.spec_rhm_Combine
    local rawDelta = fillLevelDelta
    local lostDelta = 0
    local prevFill = 0
    if spec and fillUnitIndex and self.getFillUnitFillLevel then
        prevFill = math.max(0, self:getFillUnitFillLevel(fillUnitIndex) or 0)
    end

    local cSpec = self.spec_combine
    local isDelayedCombineDelivery = false
    if cSpec ~= nil and (cSpec.loadingDelay or 0) > 0
        and fillUnitIndex == cSpec.fillUnitIndex
        and toolType == ToolType.UNDEFINED
        and cSpec.lastCuttersAreaTime ~= nil
        and g_currentMission ~= nil then
        local delayWindow = math.max(cSpec.loadingDelay or 0, cSpec.unloadingDelay or 0) + 4000
        if (g_currentMission.time - cSpec.lastCuttersAreaTime) <= delayWindow then
            isDelayedCombineDelivery = true
        end
    end

    if spec and self.isServer and fillLevelDelta and type(fillLevelDelta) == "number" and fillLevelDelta > 0 then
        local isGrapeOrOlive = (spec.machineType == "grape" or spec.machineType == "olive"
            or (spec.combineMemory and (spec.combineMemory.machineType == "grape" or spec.combineMemory.machineType == "olive")))
        local isHarvestingActive = spec._isInsideAddCutterArea
            or isDelayedCombineDelivery
            or (spec.lastRawArea and spec.lastRawArea > 0)
            or (isGrapeOrOlive and self:getIsTurnedOn())

        if isHarvestingActive then
            local isMassiveTransfer = (fillLevelDelta > 500 and spec.combineMemory and spec.combineMemory.machineType == "cotton")
            local isForage = (spec.combineMemory and spec.combineMemory.machineType == "forage")

            local isLossEnabled = true
            if isMassiveTransfer or isForage then
                isLossEnabled = false
            elseif g_realisticHarvestManager and g_realisticHarvestManager.settings then
                if not g_realisticHarvestManager.settings.enableCropLoss or g_realisticHarvestManager.settings.difficultyLoss == 1 then
                    isLossEnabled = false
                end
            end

            if isLossEnabled then
                local lossRatio = spec.currentLossRatio or 0.0
                if lossRatio > 0.0001 then
                    lossRatio = math.min(0.50, lossRatio)
                    local cleanDelta = rawDelta * (1.0 - lossRatio)
                    lostDelta = rawDelta - cleanDelta
                    fillLevelDelta = cleanDelta
                    spec._pendingLostLiters = (spec._pendingLostLiters or 0) + lostDelta
                end
            end
        end
    end

    local r1, r2, r3, r4, r5, r6 = superFunc(self, farmId, fillUnitIndex, fillLevelDelta, fillTypeIndex, toolType, fillPositionData, ...)
    local actualAdded = r1 -- Base game returns actual delta as first arg

    local cSpecHopper = self.spec_combine
    local isHopperFU = (cSpecHopper == nil or cSpecHopper.fillUnitIndex == nil or fillUnitIndex == cSpecHopper.fillUnitIndex)
    if isHopperFU and rhm_Combine.isNonCropUtilityFillType(fillTypeIndex) then
        isHopperFU = false
    end

    if spec and isHopperFU and actualAdded and type(actualAdded) == "number" and actualAdded > 0 then
        local isGrapeOrOlive = (spec.machineType == "grape" or spec.machineType == "olive"
            or (spec.combineMemory and (spec.combineMemory.machineType == "grape" or spec.combineMemory.machineType == "olive")))
        local isHarvestingActive = spec._isInsideAddCutterArea
            or isDelayedCombineDelivery
            or (spec.lastRawArea and spec.lastRawArea > 0)
            or (isGrapeOrOlive and self:getIsTurnedOn())
        if isHarvestingActive then
            local isMassiveTransfer = (actualAdded > 500 and spec.combineMemory and spec.combineMemory.machineType == "cotton")
            if not isMassiveTransfer then
                spec.lastLiters = (spec.lastLiters or 0) + actualAdded
                spec.lastRawLiters = (spec.lastRawLiters or 0) + (actualAdded + lostDelta)

                if fillTypeIndex and fillTypeIndex ~= FillType.UNKNOWN then
                     spec.lastFillType = fillTypeIndex
                end
                if fillUnitIndex then
                    spec.lastFillUnitIndex = fillUnitIndex
                end
                local curM = spec.data and spec.data.moisture
                local curMode = spec.data and spec.data.moistureMode
                if curMode ~= "soil" and type(curM) == "number" and curM > 0 then
                    if spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0 and prevFill > 0.1 then
                        spec.tankMoisturePct = ((prevFill * spec.tankMoisturePct) + (actualAdded * curM)) / (prevFill + actualAdded)
                    else
                        spec.tankMoisturePct = curM
                    end
                end
                local lcQ = spec.loadCalculator
                local qmEnabled = (g_realisticHarvestManager == nil or g_realisticHarvestManager.settings == nil
                    or (g_realisticHarvestManager.settings.grainQualityMode or 3) > 1)
                local resolvedQMType = (RHM_GrainQualityManager and RHM_GrainQualityManager.resolveQualityMachineType and fillTypeIndex)
                    and RHM_GrainQualityManager.resolveQualityMachineType(fillTypeIndex) or nil
                if qmEnabled and resolvedQMType ~= nil then
                    if (not lcQ or not lcQ.hasQualitySupport) and spec.combineMemory and spec.combineMemory.currentCrop then
                        spec.combineMemory:checkSettingsForCrop(spec.combineMemory.currentCrop)
                    end
                    local curImp = (lcQ and lcQ.hasQualitySupport and lcQ.impurityPct)
                        or (spec.combineMemory and spec.combineMemory.hasQualitySupport and spec.combineMemory.instantImpurityPct)
                        or (spec.tankImpurityPct) or 2.5
                    local curCrk = (lcQ and lcQ.hasQualitySupport and lcQ.crackedPct)
                        or (spec.combineMemory and spec.combineMemory.hasQualitySupport and spec.combineMemory.instantCrackedPct)
                        or (spec.tankCrackedPct) or 2.8
                    if spec.tankImpurityPct ~= nil and prevFill > 0.1 then
                        spec.tankImpurityPct = ((prevFill * spec.tankImpurityPct) + (actualAdded * curImp)) / (prevFill + actualAdded)
                        spec.tankCrackedPct = ((prevFill * (spec.tankCrackedPct or curCrk)) + (actualAdded * curCrk)) / (prevFill + actualAdded)
                    else
                        spec.tankImpurityPct = curImp
                        spec.tankCrackedPct = curCrk
                    end
                    local isCont = (spec.trip and spec.trip.isContract == true) and 1.0 or 0.0
                    if spec.tankContractRatio ~= nil and prevFill > 0.1 then
                        spec.tankContractRatio = ((prevFill * spec.tankContractRatio) + (actualAdded * isCont)) / (prevFill + actualAdded)
                    else
                        spec.tankContractRatio = isCont
                    end
                end
            end
        end
    elseif spec and isHopperFU and actualAdded and type(actualAdded) == "number" and actualAdded < 0 then
        if fillUnitIndex and self.getFillUnitFillLevel then
            local rem = self:getFillUnitFillLevel(fillUnitIndex) or 0
            if rem <= 1.0 then
                spec.tankMoisturePct = nil
                spec.tankImpurityPct = nil
                spec.tankCrackedPct = nil
                spec.tankContractRatio = nil
                spec._rhmDormantIdle = false
                if rhm_Combine and rhm_Combine.raiseDataDirty then
                    rhm_Combine.raiseDataDirty(self)
                end
            end
        end
    end

    return r1, r2, r3, r4, r5, r6
end

---EN: Transfers weighted-average grain tank moisture onto target trailers during unloading.
---UA: Передає зважену середню вологість зерна з бункера на причіп під час вивантаження.
function rhm_Combine:dischargeToObject(superFunc, dischargeNode, emptyLiters, object, targetFillUnitIndex)
    local spec = self.spec_rhm_Combine
    local prevTargetFill = 0
    if object ~= nil and targetFillUnitIndex ~= nil and object.getFillUnitFillLevel ~= nil then
        prevTargetFill = math.max(0, object:getFillUnitFillLevel(targetFillUnitIndex) or 0)
    end

    local srcMoisture = nil
    local mMode = spec ~= nil and spec.data ~= nil and spec.data.moistureMode or "grain"
    if spec ~= nil and mMode ~= "soil" then
        if spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0 then
            srcMoisture = spec.tankMoisturePct
        elseif spec.data ~= nil and spec.data.moisture ~= nil and spec.data.moisture > 0 then
            srcMoisture = spec.data.moisture
        end
    end

    local dischargedLiters = superFunc(self, dischargeNode, emptyLiters, object, targetFillUnitIndex)
    local transferred = math.abs(dischargedLiters or 0)

    if self.isServer and object ~= nil and type(object.isa) == "function" and Vehicle ~= nil and object:isa(Vehicle)
        and transferred > 0.01 and srcMoisture ~= nil and srcMoisture > 0 then
        local ms = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
        local oldM = object.rhmStoredMoisturePct
        if (oldM == nil or oldM <= 0) and ms ~= nil and ms.getContainerMoisture ~= nil and object.uniqueId ~= nil then
            oldM = ms:getContainerMoisture(object.uniqueId)
        end
        local newM = srcMoisture
        if oldM ~= nil and oldM > 0 and prevTargetFill > 1.0 then
            newM = ((prevTargetFill * oldM) + (transferred * srcMoisture)) / (prevTargetFill + transferred)
        end
        object.rhmStoredMoisturePct = newM
        object.rhmStoredMoistureFillUnit = targetFillUnitIndex

        local targetFt = spec.lastFillType or 0
        if targetFillUnitIndex ~= nil and object.getFillUnitFillType ~= nil then
            local ft = object:getFillUnitFillType(targetFillUnitIndex)
            if ft ~= nil and ft ~= FillType.UNKNOWN and ft > 0 then
                targetFt = ft
            end
        end

        if ms ~= nil and ms.setContainerMoisture ~= nil and type(object.uniqueId) == "string" and object.uniqueId ~= "" then
            local now = (g_currentMission and g_currentMission.time) or g_time or 0
            local lastSyncVal = object._rhmLastMoistSyncVal
            local lastSyncTime = object._rhmLastMoistSyncTime or 0
            local shouldBroadcast = (g_server ~= nil) and (
                lastSyncVal == nil
                or math.abs(newM - lastSyncVal) >= 0.25
                or (now - lastSyncTime) >= 1500
            )
            ms:setContainerMoisture(object.uniqueId, newM, targetFt, shouldBroadcast, object)
            if shouldBroadcast then
                object._rhmLastMoistSyncVal = newM
                object._rhmLastMoistSyncTime = now
            end
        end
    end

    return dischargedLiters
end

-- EN: Windrow pickup vs direct rotary/forage cutter — FS often reports GRASS_WINDROW fruit/fill even when
--     using a direct-cut header, which broke load factors (windrow is tuned separately from standing grass).
-- UA: Підбирач валка vs прямий рез — гра може давати GRASS_WINDROW і для стоячої трави.
function rhm_Combine.getForageFeedMode(vehicle)
    if not vehicle or not vehicle.getAttachedImplements then
        return "unknown"
    end
    local hasPickup = false
    local hasForageCutter = false
    for _, implement in pairs(vehicle:getAttachedImplements()) do
        local o = implement.object
        if o then
            local storeItem = g_storeManager:getItemByXMLFilename(o.configFileName)
            local cat = (storeItem and storeItem.categoryName and storeItem.categoryName:lower()) or ""
            if o.spec_forageHarvesterCutter ~= nil or o.spec_forageCutter ~= nil or cat == "forageharvestercutters" then
                hasForageCutter = true
            end
            if o.spec_pickup ~= nil or cat == "pickups" or cat == "slasher" then
                local isVegetableHarvester = false
                if cat == "vegetableharvesters" or cat == "vegetablevehicles"
                    or cat == "onionharvesters" or cat == "rootcropharvesters" then
                    isVegetableHarvester = true
                end
                if not isVegetableHarvester and o.spec_fillUnit then
                    for _, fillUnit in ipairs(o.spec_fillUnit.fillUnits or {}) do
                        if fillUnit.supportedFillTypes then
                            for fillTypeIndex, _ in pairs(fillUnit.supportedFillTypes) do
                                local ft = g_fillTypeManager and g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
                                if ft and ft.name then
                                    local ftName = string.upper(ft.name)
                                    if ftName == "ONION" or ftName == "ONION_DIRTY" or ftName == "CARROT" or ftName == "BEETROOT"
                                        or ftName == "PARSNIP" or ftName == "POTATO" then
                                        isVegetableHarvester = true
                                        break
                                    end
                                end
                            end
                        end
                        if isVegetableHarvester then break end
                    end
                end
                if not isVegetableHarvester then
                    local xml = string.lower(o.configFileName or "")
                    if xml:find("onion") or xml:find("carrot") or xml:find("beetroot") or xml:find("parsnip")
                        or xml:find("ur_") or xml:find("umr_") or xml:find("keiler") then
                        isVegetableHarvester = true
                    end
                end
                if not isVegetableHarvester then
                    hasPickup = true
                end
            end
        end
    end
    if hasPickup then
        return "pickup"
    end
    if hasForageCutter then
        return "direct"
    end
    -- EN: Some mod/vanilla headers only expose spec_cutter (no spec_forageHarvesterCutter).
    if vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.combineMemory
        and vehicle.spec_rhm_Combine.combineMemory.machineType == "forage" then
        for _, implement in pairs(vehicle:getAttachedImplements()) do
            local o = implement.object
            if o and o.spec_cutter and not o.spec_pickup then
                return "direct"
            end
        end
    end
    return "unknown"
end

-- EN: Override for addCutterArea — intercepts the raw (pixel-count) cutting area per tick.
--     Converts pixels to square meters using g_currentMission:getFruitPixelsToSqm().
--     Also captures fallback liters from the return value for forage harvesters without hoppers.
-- UA: Перевизначення addCutterArea — перехоплює сиру (піксельну) площу зрізу за тік.
--     Перетворює пікселі в квадратні метри з допомогою g_currentMission:getFruitPixelsToSqm().
--     Також зберігає запасні літри з поверненого значення для форажних комбайнів без бункера.
function rhm_Combine:addCutterArea(superFunc, ...)
    local area, _, inputFruitType, outputFillType = ...

    local spec = self.spec_rhm_Combine
    if spec then
        spec._isInsideAddCutterArea = true
    end
    local r1, r2, r3, r4, r5, r6, r7, r8, r9, r10 = superFunc(self, ...)
    if spec then
        spec._isInsideAddCutterArea = false
    end
    local retLiters = r1

    if not spec or not spec.loadCalculator then
        return r1, r2, r3, r4, r5, r6, r7, r8, r9, r10
    end

    -- EN: Convert 'area' (pixel-count) to real square metres using the mission's pixel-to-sqm ratio.
    --     Calculates physical cut area independently of environmental display scaling.
    -- UA: Конвертуємо 'area' (кількість пікселів) у реальні квадратні метри використовуючи коефіцієнт місії.
    --     Розраховує фізичну площу зрізу незалежно від масштабування інтерфейсу карти.
    -- EN: Pixel→m² factor is constant per mission; avoid calling native every harvest slice.
    -- UA: Коефіцієнт піксель→м² сталий для місії; не тягнемо натив на кожен зріз.
    local sqmMultiplier = 1.0
    local mission = g_currentMission
    if mission and type(mission.getFruitPixelsToSqm) == "function" then
        local cached = mission._rhmFruitPixelsToSqm
        if cached == nil then
            cached = mission:getFruitPixelsToSqm()
            mission._rhmFruitPixelsToSqm = cached
        end
        sqmMultiplier = cached or 1.0
    end

    local areaForYield = area * sqmMultiplier

    -- EN: Accumulate area for RHM_LoadCalculator and yield monitor separately.
    -- UA: Накопичуємо площу окремо для RHM_LoadCalculator і монітора врожайності.
    spec.lastArea = (spec.lastArea or 0) + areaForYield
    spec.lastRawArea = (spec.lastRawArea or 0) + areaForYield

    -- EN: Save fallback liters from the return value for forage harvesters without hoppers.
    --     If there's a hopper, addFillUnitFillLevel will capture precise liters instead.
    -- UA: Зберігаємо запасні літри з поверненого значення для форажних комбайнів без бункера.
    --     Якщо бункер є, addFillUnitFillLevel перехопить точні літри натомість.
    if (retLiters or 0) > 0 then
        spec._fallbackLiters = (spec._fallbackLiters or 0) + retLiters
    end

    -- EN: Store crop type and handle change
    -- UA: Зберігаємо тип культури та обробляємо зміну
    if outputFillType and outputFillType ~= FillType.UNKNOWN then
        spec.lastFillType = outputFillType

        -- === YIELD CALCULATION REMOVED ===
        -- Reason: Calculating yield per-slice (addCutterArea) is statistically wrong because
        -- it treats small slices (partial overlap) equally to large slices in the moving average buffer.
        -- We now rely on 'onUpdateTick' which aggregates Total Mass / Total Area for the frame,
        -- providing a mathematically correct weighted average.

        -- if (retLiters or 0) > 0 and areaForYield > 0.001 then
        --    ...
        -- end

        -- EN: Detect forage harvester feed mode (pickup vs direct cutter)
        -- UA: Визначаємо режим подачі форажного комбайна (підбирач чи прямий різ)
        local feedMode = rhm_Combine.getForageFeedMode(self)
        local isPickup = (feedMode == "pickup")

        -- EN: Determine crop name from RHM_CombineSettingsDatabase — full table including
        --     grain, roots (POTATO/ONION/CARROT), vegetables (SPINACH/GREENBEAN), and forage outputs.
        --     If harvesting windrows/straw or using a pickup header, never let ground fruit (e.g. underlying alfalfa)
        --     override the actual material collected.
        -- UA: Визначаємо назву культури через RHM_CombineSettingsDatabase.
        --     Якщо підбираємо валки/солому або жатка є підбирачем, ґрунтова культура під валком
        --     (напр. люцерна чи бур'ян) ніколи не повинна підміняти реальну зібрану солому.
        local effectiveInputFruitType = inputFruitType
        if isPickup or (outputFillType and (outputFillType == FillType.STRAW or outputFillType == FillType.GRASS_WINDROW or outputFillType == FillType.DRYGRASS_WINDROW)) then
            effectiveInputFruitType = nil
        end

        local cropName = RHM_CombineSettingsDatabase:getCropNameFromFillType(outputFillType, effectiveInputFruitType)

        -- EN: Forage harvester guard: Forage harvesters chop biomass and NEVER harvest grain MAIZE or grain CORN.
        -- UA: Захист для силосозбиральних комбайнів: вони рубають біомасу і НІКОЛИ не збирають зернову кукурудзу (MAIZE/CORN).
        local machineType = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
        if machineType == "forage" and (cropName == "MAIZE" or cropName == "CORN") then
            cropName = "MAIZE_FORAGE"
        end

        -- EN: CHAFF and SILAGE map to MAIZE_FORAGE in the DB — correct for corn silage but WRONG for
        --     direct grass/meadow silage (same output fill types in FS). That used factor ~0.30 and felt like
        --     unlimited speed (~15 km/h). Disambiguate using the combine's INPUT fruit from the cutter.
        -- UA: CHAFF/SILAGE у БД → MAIZE_FORAGE (кукурудза), але пряме косіння трави теж дає CHAFF — інакше фактор 0.3 і «літак».
        if cropName == "MAIZE_FORAGE" and effectiveInputFruitType and effectiveInputFruitType ~= FillType.UNKNOWN and effectiveInputFruitType ~= 0 then
            local inName = nil
            if g_fruitTypeManager then
                local fDesc = g_fruitTypeManager:getFruitTypeByIndex(effectiveInputFruitType)
                if fDesc and fDesc.name then
                    inName = string.upper(fDesc.name)
                end
            end
            if inName then
                if inName == "DRYGRASS" then
                    cropName = "DRYGRASS"
                elseif inName:find("WINDROW") then
                    if inName:find("DRY") then
                        cropName = "DRYGRASS_WINDROW"
                    else
                        cropName = "GRASS_WINDROW"
                    end
                elseif inName == "GRASS" or inName == "MEADOW" or inName == "TALLGRASS" or inName == "ALFALFA" or inName == "CLOVER" then
                    cropName = "GRASS"
                end
            else
                local alt = RHM_CombineSettingsDatabase:getCropNameFromFillType(effectiveInputFruitType)
                if alt == "GRASS" or alt == "DRYGRASS" or alt == "GRASS_WINDROW" or alt == "DRYGRASS_WINDROW" then
                    cropName = alt
                end
            end
        end

        -- EN: Fallback for forage harvesters: they output CHAFF but inputFruitType=MAIZE.
        --     getCropNameFromFillType(CHAFF) returns "MAIZE_FORAGE" usually, but try effectiveInputFruitType if not.
        -- UA: Резервний варіант для форажних комбайнів: вони виводять CHAFF але inputFruitType=MAIZE.
        --     getCropNameFromFillType(CHAFF) зазвичай повертає "MAIZE_FORAGE", але спробуємо effectiveInputFruitType якщо ні.
        if not cropName and effectiveInputFruitType and effectiveInputFruitType ~= FillType.UNKNOWN then
            cropName = RHM_CombineSettingsDatabase:getCropNameFromFillType(effectiveInputFruitType)
        end

        -- EN: Forage harvester feed mode disambiguation.
        --     FS25 reports outputFillType=GRASS_WINDROW for BOTH direct-cut grass AND pickup windrows.
        --     The key difference: direct-cut always has inputFruitType (e.g. GRASS), pickups have inputFruitType=nil.
        --     getForageFeedMode() can fail when pickup lacks spec_pickup, so we use inputFruitType as primary signal.
        -- UA: Визначення режиму подачі форажного комбайна.
        --     FS25 дає outputFillType=GRASS_WINDROW і для прямого різу трави, і для підбору валків.
        --     Ключова різниця: прямий різ завжди має inputFruitType (напр. GRASS), підбирач має inputFruitType=nil.
        --     getForageFeedMode() може помилитись коли підбирач не має spec_pickup, тому inputFruitType — головний сигнал.
        if cropName and spec.combineMemory and spec.combineMemory.machineType == "forage" then
            if cropName == "MAIZE" or cropName == "CORN" then
                cropName = "MAIZE_FORAGE"
            end
            local isPickupMode = isPickup or (effectiveInputFruitType == nil or effectiveInputFruitType == 0)

            if not isPickupMode then
                -- EN: Direct cut: force WINDROW → standing crop name so the heavier factor applies.
                --     FS25 often tags output as GRASS_WINDROW even for standing grass.
                -- UA: Прямий різ: примусово WINDROW → стояча культура для важчого коефіцієнта.
                if cropName == "GRASS_WINDROW" then
                    cropName = "GRASS"
                elseif cropName == "DRYGRASS_WINDROW" then
                    cropName = "DRYGRASS"
                end
            end
            -- EN: Pickup mode: cropName from getCropNameFromFillType(GRASS_WINDROW) is already correct
            --     ("GRASS_WINDROW" with factor 0.380, or "STRAW_WINDROW"). Do NOT override it.
            -- UA: Підбирач: cropName з getCropNameFromFillType вже правильний. НЕ перезаписуємо.
        end

        -- EN: HOPPER GROUND TRUTH:
        --     In FS25, a combine hopper can only hold ONE fill type at a time.
        --     If the hopper already contains grain (e.g. > 50 L of Sorghum), that is the authoritative
        --     crop being harvested. A momentary brush of a wide header against weeds or an adjacent field
        --     (e.g. brushing Field 28 Flax while harvesting Field 26 Sorghum) must NEVER override the active crop.
        --     Forage harvesters have no grain hopper (spec_combine.fillUnitIndex == nil), so never fall back to unit 1 (diesel tank).
        -- UA: БЕЗУМОВНА ІСТИНА БУНКЕРА:
        --     У FS25 бункер комбайна може містити лише один тип врожаю.
        --     Якщо в бункері вже є зерно (> 50 л), це авторитетна культура збирання.
        --     Випадковий дотик краю широкої жатки до бур'янів чи сусіднього поля
        --     НІКОЛИ не повинен підміняти активну культуру.
        local fillUnitIndex = (self.spec_combine and self.spec_combine.fillUnitIndex) or nil
        local tankFillType = nil
        local tankFillLevel = 0
        if fillUnitIndex ~= nil and machineType ~= "forage" then
            tankFillType = self:getFillUnitFillType(fillUnitIndex)
            tankFillLevel = self:getFillUnitFillLevel(fillUnitIndex) or 0
            if (tankFillType == nil or tankFillType == FillType.UNKNOWN) and self.getFillUnitLastValidFillType then
                tankFillType = self:getFillUnitLastValidFillType(fillUnitIndex)
            end
            if tankFillType ~= nil and rhm_Combine.isNonCropUtilityFillType(tankFillType) then
                tankFillType = nil
                tankFillLevel = 0
            end
        end

        local tankCropName = nil
        if tankFillLevel > 50 and tankFillType and tankFillType ~= FillType.UNKNOWN then
            tankCropName = RHM_CombineSettingsDatabase:getCropNameFromFillType(tankFillType)
            if machineType == "forage" and (tankCropName == "MAIZE" or tankCropName == "CORN") then
                tankCropName = "MAIZE_FORAGE"
            end
        end

        if tankCropName then
            cropName = tankCropName
        end

        if cropName then
            -- EN: Update current crop in RHM_LoadCalculator.
            -- UA: Оновлюємо поточну культуру в RHM_LoadCalculator.
            spec.loadCalculator.currentCrop = cropName
            spec._lastHarvestTime = g_currentMission.time

            -- EN: Detect crop change with 2-second debounce to avoid thrash when header
            --     partially overlaps two crop types and flips between them each tick.
            -- UA: Визначаємо зміну культури з 2-секундним захистом від дребезгу щоб уникнути
            --     переключення коли жатка частково перекриває два типи культур і перемикає між ними кожен тік.
            local memory = spec.combineMemory or rhm_Combine.getOrInitCombineMemory(self)
            if memory and cropName ~= memory.currentCrop then
                if tankCropName then
                    -- EN: Hopper has grain -> instant authoritative switch without debounce delay!
                    -- UA: У бункері є зерно -> миттєве авторитетне перемикання без затримки дребезгу!
                    spec._pendingCrop = nil
                    rhm_log(string.format("RHM [Combine]: RHM: [CROP] Hopper contains %d L of %s -> instant sync active crop", math.floor(tankFillLevel), tankCropName))
                    rhm_Combine.onCropTypeChanged(self, tankCropName)
                else
                    -- EN: Empty hopper (or forage machine) -> 2-second debounce to prevent bouncing at borders
                    -- UA: Порожній бункер (або силосний комбайн) -> 2-секундний захист від перемикань на межах
                    local now = g_currentMission.time
                    spec._lastCropSwitchTime = spec._lastCropSwitchTime or 0

                    if spec._pendingCrop ~= cropName then
                        -- EN: New crop candidate detected / UA: Виявлено нового кандидата
                        spec._pendingCrop = cropName
                        spec._lastCropSwitchTime = now
                    elseif (now - spec._lastCropSwitchTime) >= 2000 then
                        -- EN: Confirmed after 2 seconds / UA: Підтверджено після 2 секунд
                        spec._pendingCrop = nil
                        rhm_log(string.format("RHM [Combine]: RHM: [CROP] Detected crop: %s", cropName))
                        rhm_Combine.onCropTypeChanged(self, cropName)
                    end
                end
            else
                -- EN: Same crop, cancel any staged switch.
                -- UA: Та сама культура, скасовуємо заплановане перемикання.
                spec._pendingCrop = nil
            end
        end
    else
        -- EN: Only reset pending crop if harvesting has completely stopped for > 1500 ms.
        --     Do NOT reset on a single empty slice or micro-gap between plants!
        -- UA: Скидаємо плановану культуру тільки якщо збирання повністю припинилося на > 1500 мс.
        --     НЕ скидаємо на окремому порожньому зрізі чи мікро-паузі між стеблами!
        if g_currentMission and spec._lastHarvestTime and (g_currentMission.time - spec._lastHarvestTime > 1500) then
            spec._pendingCrop = nil
        end
    end

    -- DEBUG: Uncomment to see values in console
    -- if (retLiters or 0) > 0 and areaForYield > 0 then
    --    local areaHa = areaForYield / 10000
    --    local yieldL_Ha = retLiters / areaHa
    --    RHM_Debug.log("Combine", string.format("RHM YIELD DEBUG: Liters=%.2f, Area=%.4f m2, Yield=%.0f L/ha", 
    --        retLiters, areaForYield, yieldL_Ha))
    -- end

    return r1, r2, r3, r4, r5, r6, r7, r8, r9, r10
end

-- EN: Called when the detected crop type changes. Delegates to RHM_CombineMemory:switchCrop which
--     updates the active crop and triggers network sync without altering physical settings.
--     Does NOT set currentCrop directly — switchCrop handles all state transitions.
-- UA: Викликається при зміні визначеного типу культури. Делегує до RHM_CombineMemory:switchCrop який
--     оновлює активну культуру та запускає мережеву синхронізацію без зміни фізичних налаштувань.
--     НЕ встановлює currentCrop напряму — switchCrop обробляє всі переходи стану.
function rhm_Combine:onCropTypeChanged(newCropName)
    local spec = self.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return
    end

    -- EN: Delegate to switchCrop — updates currentCrop without changing settings.
    -- UA: Делегуємо до switchCrop — оновлює currentCrop без зміни налаштувань.
    spec.combineMemory:switchCrop(newCropName)

    spec._rhmLastValidYield = 0
    if spec.loadCalculator then
        spec.loadCalculator.lastValidYield = 0
        spec.loadCalculator.currentCrop = newCropName
        local canonical = newCropName and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName and
            RHM_CombineSettingsDatabase:getCanonicalCropName(newCropName) or newCropName
        local remembered = spec.loadCalculator.cropHarvestingSpeeds and (spec.loadCalculator.cropHarvestingSpeeds[canonical] or spec.loadCalculator.cropHarvestingSpeeds[newCropName])
        remembered = remembered or spec.loadCalculator.lastHarvestingSpeed or (spec.loadCalculator.speedLimit and spec.loadCalculator.speedLimit > 5.5 and spec.loadCalculator.speedLimit)
        if remembered and remembered > 0 then
            spec.loadCalculator.lastHarvestingSpeed = remembered
            spec.loadCalculator.speedLimit = remembered
            if spec.loadCalculator.cropHarvestingSpeeds then
                spec.loadCalculator.cropHarvestingSpeeds[canonical] = remembered
                spec.loadCalculator.cropHarvestingSpeeds[newCropName] = remembered
            end
        else
            local defaultEntry = 5.5
            if spec.loadCalculator.vanillaWorkingSpeed and spec.loadCalculator.vanillaWorkingSpeed < defaultEntry then
                defaultEntry = spec.loadCalculator.vanillaWorkingSpeed
            end
            if not spec.loadCalculator.speedLimit or spec.loadCalculator.speedLimit <= 0 then
                spec.loadCalculator.speedLimit = defaultEntry
            end
        end
    end

    -- EN: If an automated worker or helper is driving, auto-tune settings for this crop by tier
    -- UA: Якщо керує наймит або автоматичний помічник, автоматично калібруємо налаштування за рівнем обладнання
    if self.isServer and rhm_Combine.isAiWorkerActive(self) then
        spec._lastAiTunedCrop = newCropName
        spec.combineMemory:applyAiWorkerTuning(newCropName)
    end

    -- EN: Sync crop change and settings to clients in multiplayer.
    -- UA: Синхронізуємо зміну культури та налаштувань для клієнтів у мультиплеєрі.
    if self.isServer then
        rhm_Combine.raiseSettingsDirty(self)
    end
end
