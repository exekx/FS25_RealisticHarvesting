-- EN: Two-component physical power-balance engine: P_total = P_base + P_header(v) + P_process + P_chopper + P_soil + P_unload.
--     Provides shared moisture-drag calculation used identically by calculateEngineLoad and look-ahead prediction.
-- UA: Фізичний баланс потужностей комбайна та єдиний розрахунок вологого опору для навантаження й look-ahead.

RH_PowerBalance = {}

local MOISTURE_YELLOW_SPAN = 4.0
local isSurfaceVegetableOrCane = RH_MachineSpecResolver.isSurfaceVegetableOrCane
local resolveGrainChopperSpecHp = RH_MachineSpecResolver.resolveGrainChopperSpecHp

local function computeGrainMoistureDrag(excessPct)
    if excessPct <= 0.0 then
        return 0.0
    end
    local yellowPart = math.min(MOISTURE_YELLOW_SPAN, excessPct)
    local redPart = math.max(0.0, excessPct - MOISTURE_YELLOW_SPAN)
    return math.min(0.32, (yellowPart * 0.012) + (redPart * 0.024))
end


RH_PowerBalance.computeGrainMoistureDrag = computeGrainMoistureDrag

---EN: Shared 3-layer moisture/soil drag multiplier used by both calculateEngineLoad and predictLookAheadSpeed.
function RH_PowerBalance.computeMoistureDragFactor(
    calc, currentMoisture, moistureLimit, moistureMinDry,
    strawWetRatio, soilMoisturePct, moistureMode, machineType, cropUpper
)
    local factor = 1.0
    if machineType == "forage" then
        local excessDrag = 0.0
        if currentMoisture > moistureLimit then
            local rate = (moistureMode == "windrow") and 0.011 or 0.008
            excessDrag = (currentMoisture - moistureLimit) * rate
        end
        local dewDrag = 0.0
        if strawWetRatio > 0.35 then
            local dewNorm = math.min(1.0, (strawWetRatio - 0.35) / 0.65)
            dewDrag = dewNorm * ((moistureMode == "windrow") and 0.10 or 0.07)
        end
        local maxForageDrag = (moistureMode == "windrow") and 0.18 or 0.12
        factor = 1.0 + math.min(maxForageDrag, excessDrag + dewDrag)
        if moistureMinDry > 0 and currentMoisture > 0.1 and currentMoisture < moistureMinDry
            and (cropUpper == nil or cropUpper:find("POPLAR") == nil) then
            factor = math.max(0.96, factor - math.min(0.04, (moistureMinDry - currentMoisture) * 0.008))
        end
    elseif machineType == "root" then
        if moistureMode == "soil" then
            local refSoil = math.max(16.0, moistureLimit)
            if soilMoisturePct > refSoil then
                factor = 1.0 + math.min(0.22, (soilMoisturePct - refSoil) * 0.012)
            end
        elseif currentMoisture > moistureLimit then
            factor = 1.0 + math.min(0.25, (currentMoisture - moistureLimit) * 0.015)
        end
    else
        local grainDrag = computeGrainMoistureDrag(currentMoisture - moistureLimit)
        local dewMatDrag = 0.0
        if strawWetRatio > 0.35 then
            local dewNorm = math.min(1.0, (strawWetRatio - 0.35) / 0.65)
            local walkerBias = (calc.threshingType == "walker") and 0.06 or 0.035
            dewMatDrag = dewNorm * walkerBias
        end
        factor = 1.0 + grainDrag + dewMatDrag
        if moistureMinDry > 0 and currentMoisture > 0.1 and currentMoisture < moistureMinDry and strawWetRatio < 0.35 then
            factor = math.max(0.92, factor - math.min(0.08, (moistureMinDry - currentMoisture) * 0.02))
        end
    end
    return factor
end

function RHM_LoadCalculator:update(vehicle, dt, mass)
    -- EN: Safety check for vehicle parameter
    -- UA: Перевірка безпеки для параметра vehicle
    if not vehicle then
        return
    end

    self.totalDistance = self.totalDistance + (vehicle.lastMovedDistance or 0)
    self.loadAccumulatedMass = (self.loadAccumulatedMass or 0) + (mass or 0)

    local hasCropFlow = (mass and mass > 0) or ((self.currentAvgMass or 0) > 0.05)
    if hasCropFlow then
        self.harvestActiveTime = (self.harvestActiveTime or 0) + dt
        self.idleHarvestTime = 0
    else
        self.idleHarvestTime = (self.idleHarvestTime or 0) + dt
        if self.idleHarvestTime > 3500 then
            -- Reset entry grace period after 3.5s of no crop intake (e.g. at field turns/headlands)
            self.harvestActiveTime = 0
            self.underloadTimer = 0
            self._inCropPass = false
            self._lastLookLogged = false
        end
    end

    -- EN: Balanced measurement window (800ms / 2.0m) adapts at low crawl speeds to density-map grid pitch
    -- UA: Збалансоване вікно вимірювання (800мс / 2.0м) адаптується на малих швидкостях до кроку сітки карти
    local targetInterval = self.avgTime or 800
    local targetDistance = self.distanceForMeasuring or 2.0
    if (self.harvestActiveTime or 0) < 1500 and (self.lastAvgMass or 0) < 0.1 then
        targetInterval = 350
        targetDistance = 0.8
    end

    local curSpeed = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or self.speedLimit or 5.5
    local sqmPerPixel = (g_currentMission and g_currentMission._rhmFruitPixelsToSqm)
        or (g_currentMission and type(g_currentMission.getFruitPixelsToSqm) == "function" and g_currentMission:getFruitPixelsToSqm())
        or 0.25
    local pixelPitch = math.max(0.5, math.min(2.0, math.sqrt(math.max(0.01, sqmPerPixel))))

    self.currentTime = self.currentTime + dt
    local readyToUpdate = false
    if (self.harvestActiveTime or 0) >= 1500 and curSpeed >= 0.4 and curSpeed < 5.0 and hasCropFlow then
        local minGridDist = math.max(1.1, pixelPitch * 1.5)
        readyToUpdate = (self.totalDistance > targetDistance)
            or (self.currentTime > targetInterval and (self.totalDistance >= minGridDist or self.currentTime >= 2200))
    else
        readyToUpdate = (self.currentTime > targetInterval or self.totalDistance > targetDistance)
    end

    if readyToUpdate then
        self.lastUpdateInterval = self.currentTime
        local _perfDiag = RHM_DiagnosticTool
        local _perfT0 = (_perfDiag and _perfDiag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil
        self:updateSettingsImpact() -- EN: Recalculate settings penalty / UA: Перераховання штрафу налаштувань
        self:calculateEngineLoad(vehicle)
        self:calculateSpeedLimit(vehicle)
        if _perfT0 ~= nil then
            _perfDiag.perfSample("loadCalc", (getTimeSec() - _perfT0) * 1000.0)
        end

        -- EN: Reset tick accumulators / UA: Скидаємо лічильники
        self.currentTime = 0
        self.loadAccumulatedMass = 0
        self.totalDistance = 0
    end
end

---EN: Calculates Engine Load using the physical power-balance model: P_total = P_base + P_header(v) + P_process.
---UA: Розраховує навантаження на двигун за фізичною моделлю балансу потужностей: P_total = P_base + P_header(v) + P_process.
function RHM_LoadCalculator:calculateEngineLoad(vehicle)
    if self.currentTime <= 0 then
        return
    end

    local spec_combine = vehicle.spec_combine
    local rhmSpec = vehicle.spec_rhm_Combine

    if not spec_combine then
        rhm_log("RHM [RHM_LoadCalculator]: WARNING - vehicle.spec_combine is nil, using fallback values")
        self.engineLoad = 0
        return
    end

    -- Keep currentCrop synchronized from combine memory
    if self.combineMemory and self.combineMemory.currentCrop then
        self.currentCrop = self.combineMemory.currentCrop
    end

    local machineType = (rhmSpec and rhmSpec.combineMemory) and rhmSpec.combineMemory.machineType or "grain"

    -- 1. HEADER INFO & POWER CONSUMPTION (PTO)
    local headerHp, maxWorkingSpeed, isCutterActive, isPickup, isForageCutter = self:getAttachedHeaderInfo(vehicle)
    self.headerHp = headerHp
    self.maxWorkingSpeed = maxWorkingSpeed
    self.isCutterActive = isCutterActive
    self.isPickup = isPickup
    self.isForageCutter = isForageCutter

    -- Resolve fruit type and fill type for processing energy lookup
    local inputFruitType = spec_combine.lastValidInputFruitType or 0
    local outputFillType = (rhmSpec and rhmSpec.lastFillType) or 0

    -- Fallback pickup detection: WINDROW, or fruitType 0 only when actively feeding non-root swath mass
    if not isPickup then
        local fruitTypeDesc = g_fruitTypeManager and g_fruitTypeManager:getFruitTypeByIndex(inputFruitType)
        local fruitName = (fruitTypeDesc and fruitTypeDesc.name and string.upper(fruitTypeDesc.name)) or ""
        local hasSwathFeed = (inputFruitType == 0 and machineType ~= "root" and outputFillType ~= 0
            and ((self.loadAccumulatedMass or 0) > 0 or (self.currentAvgMass or 0) > 0.05))
        if fruitName:find("WINDROW") or hasSwathFeed then
            isPickup = true
            self.isPickup = true
        end
    end

    -- 2. SPECIFIC PROCESSING ENERGY (HP per t/h)
    local eSpec = self:getCropSpecificEnergy(inputFruitType, outputFillType, machineType, isPickup, isForageCutter)
    self.lastSpecificEnergy = eSpec

    if self.lastCropType ~= inputFruitType then
        self.lastCropType = inputFruitType
        local mode = isPickup and "PICKUP" or (isForageCutter and "FORAGE_CUTTER" or "DIRECT_CUT")
        rhm_log(string.format("RHM [RHM_LoadCalculator]: RHM: [INPUT] %s (Fruit: %d, Fill: %d, E_spec: %.2f HP/(t/h), Header: %.1f HP)", 
            mode, inputFruitType, outputFillType, eSpec, headerHp))
    end

    -- 3. MOISTURE FACTOR (3-layer: grain/crop, surface dew/stalk wetness, topsoil moisture)
    local moistureFactor = 1.0
    local isMoistureEnabled = true
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isMoistureEnabled = (g_realisticHarvestManager.settings.enableMoisture ~= false)
    end
    local strawWetRatio = 0.0
    local soilMoisturePct = 18.0
    local moistureMinDry = 0.0
    local soilFrost = 0.0
    local soilTypeIdx = 0
    local moistureMode = (machineType == "root") and "soil" or ((machineType == "forage") and (isPickup and "windrow" or "forage") or "grain")
    local moistureLimit = 14.5

    if isMoistureEnabled and rhmSpec and rhmSpec.data then
        local d = rhmSpec.data
        local currentMoisture = d.moisture or self.currentMoisture or 0
        strawWetRatio = d.strawWetnessRatio or self.currentStrawWetnessRatio or 0.0
        soilMoisturePct = d.soilMoisturePct or self.currentSoilMoisturePct or 18.0
        moistureMinDry = d.moistureMinDry or self.currentMoistureMinDry or 0.0
        soilFrost = d.soilFrost or self.currentSoilFrost or 0.0
        soilTypeIdx = d.soilTypeIdx or self.currentSoilTypeIdx or 0
        moistureMode = d.moistureMode or self.currentMoistureMode or moistureMode
        moistureLimit = d.moistureLimit or self.currentMoistureLimit
            or (RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit
                and RHM_MoistureAdapter.getCropMoistureLimit(self.currentCrop, outputFillType, machineType, isPickup))
            or nil
        if not moistureLimit or moistureLimit <= 0 then
            moistureLimit = 14.5
            if RHM_CombineSettingsDatabase and self.currentCrop then
                local cropSettings = RHM_CombineSettingsDatabase:getSettingsForCrop(self.currentCrop)
                if cropSettings and cropSettings.moistureLimit then
                    moistureLimit = cropSettings.moistureLimit
                end
            end
        end

        local cropUpperM = (self.currentCrop and string.upper(self.currentCrop)) or ""
        moistureFactor = RH_PowerBalance.computeMoistureDragFactor(
            self, currentMoisture, moistureLimit, moistureMinDry,
            strawWetRatio, soilMoisturePct, moistureMode, machineType, cropUpperM
        )
    end

    -- 4. RAW THROUGHPUT RATE (kg/s and t/h)
    local safeTime = math.max(100, self.currentTime)
    local rawKgPerSec = (self.loadAccumulatedMass or 0) * (1000 / safeTime)
    local rawTph = rawKgPerSec * 3.6

    -- Mechanical drum / rotor flywheel inertia:
    -- Massive rotating assemblies (cylinder, rotor, beaters, chopper) store significant angular momentum.
    -- Asymmetric inertia: rising crop load accelerates drum demand (tau = 1.8s),
    -- while temporary drops/tramlines are cushioned by kinetic flywheel energy (tau = 2.4s).
    local dtSec = safeTime / 1000.0
    local tauInertia = ((self.currentAvgMass or 0) > 0 and rawKgPerSec < self.currentAvgMass) and 2.4 or 1.8
    local blend = 1.0 - math.exp(-dtSec / tauInertia)
    local avgMass = rawKgPerSec
    if self.currentAvgMass > 0 then
        avgMass = self.currentAvgMass + (rawKgPerSec - self.currentAvgMass) * blend
    else
        -- Field entry: Feederhouse filling ramp (don't shock drum with 100% of raw mass on tick 1)
        avgMass = rawKgPerSec * 0.40
    end

    -- Keep speed smoothed in phase with drum inertia so deceleration transients don't inflate instantKCrop
    local rawSpeed = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or self.speedLimit or 5.5
    local clampedSpeed = math.max(0.5, rawSpeed)
    if not self.smoothedSpeed or self.smoothedSpeed <= 0.1 then
        self.smoothedSpeed = clampedSpeed
    else
        self.smoothedSpeed = self.smoothedSpeed + (clampedSpeed - self.smoothedSpeed) * blend
    end

    -- Feederhouse transport delay: physical crop transit from cutter bar to threshing rotor takes ~2.0 seconds
    if (self.harvestActiveTime or 0) < 2000 then
        local t = math.min(1.0, math.max(0.0, (self.harvestActiveTime or 0) / 2000.0))
        local entryRamp = 0.15 + 0.85 * (t * t * (3.0 - 2.0 * t))
        avgMass = avgMass * entryRamp
    end

    self.lastAvgMass = self.currentAvgMass
    self.currentAvgMass = avgMass
    self.rawAvgMass = rawKgPerSec

    -- Track baseline steady-state field mass for surge reference
    local isEntryPhase = (self.harvestActiveTime or 0) < 2800
    if not isEntryPhase and (self.harvestActiveTime or 0) >= 2800 and (self.engineLoad or 0) >= 0.45 and avgMass > 0.3 then
        if not self.steadyFieldMass or self.steadyFieldMass < 0.2 then
            self.steadyFieldMass = avgMass
        else
            local steadyBlend = 1.0 - math.exp(-dtSec / 4.0)
            self.steadyFieldMass = self.steadyFieldMass + (avgMass - self.steadyFieldMass) * steadyBlend
        end
    end

    local avgTph = avgMass * 3.6

    -- 5. AVAILABLE ENGINE HORSEPOWER
    -- Keep real physical engine horsepower authentic across all difficulty levels;
    -- engine difficulty scales working load demand (demandScale) instead of inflating displayed HP.
    local engineHp = self:getEnginePowerHp(vehicle)
    local demandScale = self:getMotorDemandScale()
    local effectiveEngineHp = engineHp
    self.lastDemandScale = demandScale

    -- 6. POWER BREAKDOWN (P_base, P_header, P_process, P_chopper, P_forage, P_soil)
    local pBase = 0
    local pHeader = 0
    local pProcess = 0
    local pChopper = 0
    local pChopperRaw = 0
    local pForageFeed = 0
    local pForageDrum = 0
    local pForageBlower = 0
    local pSoil = 0
    local pProcessRaw = 0

    local isActivelyHarvesting = (avgTph > 0.05) or (rawTph > 0.05)
    self.isActivelyHarvesting = isActivelyHarvesting
    self.lastMoistureFactor = moistureFactor
    self.lastStrawHeaderMult = 1.0
    self.lastStrawChopperMult = 1.0
    self.lastWeedHeaderMult = 1.0
    self.lastWeedDrumMult = 1.0
    self.lastClogDragMult = 1.0
    self.lastWetSoilMult = 1.0
    self.lastRotorOverRevMult = 1.0

    if isCutterActive or isActivelyHarvesting then
        -- Base mechanical & driveline losses:
        -- Modern grain straw walker combines: ~8% (efficient belt/chain drives)
        -- Axial rotary combines: ~11% (heavy rotor mass, high inertia, bevel gearboxes)
        -- Hybrid combines (APS + rotors): ~9.5%
        -- Heavy hydrostatic root crop harvesters: ~10%
        -- High-inertia forage harvesters: ~9%
        if machineType == "root" then
            pBase = effectiveEngineHp * 0.10
        elseif machineType == "forage" then
            pBase = effectiveEngineHp * 0.09
        else
            pBase = effectiveEngineHp * 0.08
        end

        -- Header power consumption (scales with ground speed)
        if headerHp > 0 then
            local currentSpeed = (vehicle and vehicle.getLastSpeed and vehicle:getLastSpeed()) or self.speedLimit or 7.0
            local refSpeed = math.max(1.0, maxWorkingSpeed or 10.0)
            local speedRatio = math.min(1.0, math.max(0.0, currentSpeed / refSpeed))
            local dullCutterFactor = 1.0 + 0.15 * math.max(0.0, math.min(1.0, self.lastCutterDamage or 0))
            pHeader = headerHp * (0.20 + 0.80 * speedRatio) * dullCutterFactor

            -- Surface dew / wet stalk resistance at cutterbar: damp tough stems resist knife stroke (+0..14%)
            if isMoistureEnabled and machineType ~= "root" and strawWetRatio > 0.25 then
                local dewNorm = math.min(1.0, (strawWetRatio - 0.25) / 0.75)
                local strawHdrMult = 1.0 + (dewNorm * 0.14)
                self.lastStrawHeaderMult = strawHdrMult
                pHeader = pHeader * strawHdrMult
            end

            -- Weed resistance at cutterbar: heavy weeds resist knife stroke (+0..15%)
            local isWeedLoadEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedLoad ~= false)
            if isWeedLoadEnabled and self.currentWeedRatio and self.currentWeedRatio > 0.02 then
                local hdrWeedMult = 1.0 + math.min(0.15, self.currentWeedRatio * 0.15)
                self.lastWeedHeaderMult = hdrWeedMult
                pHeader = pHeader * hdrWeedMult
            end
        end
    end

    -- Straw chopper power consumption (grain combines with straw residue)
    -- When swath (windrow) is ACTIVE, straw bypasses chopper -> 0 HP.
    -- When swath is INACTIVE, chopper blades shred straw and spread it across working width.
    -- Calibrated to agricultural engineering test standards (DLG / ASABE EP496): ~1.10 - 1.40 HP per (t/h grain).
    local activeCropUpper = (self.currentCrop and string.upper(self.currentCrop)) or ""
    if activeCropUpper == "" or activeCropUpper == "UNKNOWN" then
        local ftIdx = spec_combine and spec_combine.lastValidInputFruitType
        if ftIdx and ftIdx ~= 0 and g_fruitTypeManager then
            local ftDesc = g_fruitTypeManager:getFruitTypeByIndex(ftIdx)
            if ftDesc and ftDesc.name then
                activeCropUpper = string.upper(ftDesc.name)
            end
        end
    end

    local isStrawChopperActive = false
    if machineType == "grain" and spec_combine then
        local hasChopper = false
        if spec_combine.chopper ~= nil and spec_combine.chopper.isAvailable == true then
            hasChopper = true
        elseif spec_combine.strawChopperNode ~= nil or spec_combine.strawChopperEffect ~= nil or spec_combine.strawChopperAnim ~= nil then
            hasChopper = true
        elseif spec_combine.strawEffects ~= nil and #spec_combine.strawEffects > 0 then
            hasChopper = true
        end

        local chopperSpecHp = resolveGrainChopperSpecHp(activeCropUpper, self.lastCropHasStraw == true)
        if hasChopper and spec_combine.isSwathActive == false and chopperSpecHp > 0.0 then
            isStrawChopperActive = true
        end

        if isStrawChopperActive then
            if isActivelyHarvesting then
                -- Wet / dew-soaked straw is tough and fibrous inside the straw chopper (+0..30% extra shredding load);
                -- switching to swath mode bypasses the chopper completely during morning dew.
                local chopperStrawMult = 1.0
                if isMoistureEnabled and strawWetRatio > 0.25 then
                    local dewNorm = math.min(1.0, (strawWetRatio - 0.25) / 0.75)
                    chopperStrawMult = 1.0 + (dewNorm * 0.30)
                end
                local chopperYieldScale = self.lastYieldFactor or 1.0
                self.lastStrawChopperMult = chopperStrawMult
                pChopper = avgTph * chopperSpecHp * chopperYieldScale * moistureFactor * chopperStrawMult
                pChopperRaw = rawTph * chopperSpecHp * chopperYieldScale * moistureFactor * chopperStrawMult
            elseif isCutterActive then
                -- Idle aerodynamic drag and drive friction of high-speed chopper rotor (~2500-3500 RPM)
                pChopper = math.max(1.5, effectiveEngineHp * 0.015)
            end
        end
    end
    self.isStrawChopperActive = isStrawChopperActive
    self.lastPowerChopper = pChopper

    if isActivelyHarvesting then
        -- Crop processing power: Threshing/chopping/cleaning scaled by settings efficiency and sieve throughput bonus
        local eff = math.max(0.25, self.settingsEfficiency or 1.0)
        local sieveBonusMult = 1.0 + math.max(0.0, self.sieveSpeedBonus or 0.0) * 0.01
        local pRotorExtra = 1.0

        -- For non-grain machines keep mild rotor over-rev scaling; grain over-rev HP is already modeled in settingsEfficiency.
        if machineType ~= "grain" and rhmSpec and rhmSpec.combineMemory and rhmSpec.combineMemory.currentSettings then
            local currentRotor = rhmSpec.combineMemory.currentSettings.rotor
            if currentRotor and currentRotor > 75 then
                local overRevRatio = math.min(1.0, (currentRotor - 75) / 25.0)
                pRotorExtra = 1.0 + (0.06 * overRevRatio)
            end
        end

        -- Weed resistance factor: succulent fibrous weeds wrap around drum and increase mechanical drag (up to +25%)
        local weedFactor = 1.0
        local isWeedLoadEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedLoad ~= false)
        if isWeedLoadEnabled and self.currentWeedRatio and self.currentWeedRatio > 0.02 then
            weedFactor = 1.0 + math.min(0.25, self.currentWeedRatio * 0.25)
        end
        self.lastWeedDrumMult = weedFactor
        self.lastRotorOverRevMult = pRotorExtra

        local processUnitHp = ((eSpec * moistureFactor * weedFactor) / (eff * sieveBonusMult)) * pRotorExtra
        local powerDemandFactor = RHM_Api and RHM_Api.getWearProviderValue and RHM_Api.getWearProviderValue("getPowerDemandFactor", vehicle)
        if powerDemandFactor ~= nil then
            processUnitHp = processUnitHp * math.max(1.0, powerDemandFactor)
        end
        pProcess = avgTph * processUnitHp
        pProcessRaw = rawTph * processUnitHp

        self.lastPowerProcessClean = pProcess

        -- Feederhouse & concave mat congestion drag: when clogging builds above 45%,
        -- compressed straw/weed wads rub against the rotor cage and feeder floor, adding up to +16% process power demand.
        local clogSpec = vehicle and vehicle.spec_rhm_Combine
        local activeClogLevel = (clogSpec and ((clogSpec.cloggingSystem and clogSpec.cloggingSystem.clogLevel) or (clogSpec.data and clogSpec.data.clogLevel))) or 0
        if activeClogLevel > 45.0 then
            local clogDragRatio = math.min(1.0, (activeClogLevel - 45.0) / 50.0)
            local clogDragMult = 1.0 + clogDragRatio * 0.16
            self.lastClogDragMult = clogDragMult
            pProcess = pProcess * clogDragMult
        end

        -- Forage harvester stage power decomposition (ASABE S497 / EP496):
        -- 1. Feed rolls (intake compression): ~18%
        -- 2. Chopping drum / cutterhead (shearing): ~62%
        -- 3. Discharge blower / accelerator (kinetic ejection): ~20%
        if machineType == "forage" or isForageCutter then
            pForageFeed = pProcess * 0.18
            pForageDrum = pProcess * 0.62
            pForageBlower = pProcess * 0.20

            -- Swath pickup mechanical bottleneck / choking detection:
            -- In heavy swaths, pickup auger & feed rolls have an intake capacity limit.
            -- When fresh mass exceeds nominal feed capacity, intake resistance rises sharply.
            if isPickup then
                local isDryWindrow = (self.currentCrop and (string.find(string.upper(self.currentCrop), "HAY") or string.find(string.upper(self.currentCrop), "STRAW") or
                    string.find(string.upper(self.currentCrop), "DRYGRASS")))
                local scaledPickupHp = effectiveEngineHp / math.max(0.1, demandScale)
                local pickupIntakeLimitTph = isDryWindrow and math.max(160.0, (scaledPickupHp * 0.24) + 40.0) or math.max(280.0, (scaledPickupHp * 0.40) + 60.0)
                if avgTph > pickupIntakeLimitTph then
                    local surgeRatio = (avgTph - pickupIntakeLimitTph) / pickupIntakeLimitTph
                    local feedChokePenalty = pForageFeed * math.min(1.8, surgeRatio * 2.5)
                    pForageFeed = pForageFeed + feedChokePenalty
                    pProcess = pProcess + feedChokePenalty
                end
            end
        end

        -- Root harvesters: subsurface share soil cutting resistance (ножі-лемеші під землею)
        -- Only for subterranean root crops (carrots, parsnips, potatoes, sugar beets, onions).
        -- Surface vegetables (green beans, peas, spinach) do not cut underground!
        local cropUpper = (self.currentCrop and string.upper(self.currentCrop)) or ""
        local fruitTypeIndex = vehicle.spec_combine and vehicle.spec_combine.lastValidInputFruitType
        if (not cropUpper or cropUpper == "" or cropUpper == "UNKNOWN") and fruitTypeIndex and fruitTypeIndex ~= 0 and g_fruitTypeManager then
            local fruitTypeDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitTypeIndex)
            if fruitTypeDesc and fruitTypeDesc.name then
                cropUpper = string.upper(fruitTypeDesc.name)
            end
        end

        local isSurfaceCrop = (moistureMode == "surface") or isSurfaceVegetableOrCane(cropUpper)
        if machineType == "root" and not isSurfaceCrop then
            local width = 0
            if vehicle.getWorkingWidth then
                local w = vehicle:getWorkingWidth()
                if w and w > 0 then width = w end
            end
            if width == 0 and vehicle.spec_cutter and vehicle.spec_cutter.workingWidth then
                width = vehicle.spec_cutter.workingWidth
            elseif width == 0 then
                local cutters = nil
                if rhm_Combine and rhm_Combine.getAllAttachedCutters then
                    cutters = rhm_Combine.getAllAttachedCutters(vehicle, vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine._attachedCuttersBuffer)
                elseif vehicle.spec_combine and vehicle.spec_combine.attachedCutters then
                    cutters = vehicle.spec_combine.attachedCutters
                end
                if cutters then
                    for cutter, _ in pairs(cutters) do
                        if cutter.getWorkingWidth then
                            local w = cutter:getWorkingWidth()
                            if w and w > 0 then width = w break end
                        end
                        if cutter.spec_cutter and cutter.spec_cutter.workingWidth then
                            width = cutter.spec_cutter.workingWidth
                            break
                        end
                    end
                end
            end
            if width == 0 then width = 3.0 end
            -- U-shaped topsoil share drag:
            --   wet mud (> limit): +0..35% adhesion drag
            --   dry hardpan (< minDry): +0..28% clod drag scaled by soil texture (0.45 sand .. 1.35 clay)
            --   frozen topsoil (soilFrost >= 0.25): +0..50% hard frost resistance
            local wetSoilFactor = 1.0
            local dryClodDrag = 0.0
            local frostDrag = 0.0
            if isMoistureEnabled and moistureMode == "soil" then
                local refSoil = math.max(16.0, moistureLimit or 22.0)
                local rawSoilWet = 0.0
                if soilMoisturePct > refSoil then
                    rawSoilWet = math.min(0.35, (soilMoisturePct - refSoil) * 0.025)
                end
                local minDrySoil = (moistureMinDry and moistureMinDry > 0) and moistureMinDry or 14.0
                if soilMoisturePct > 0.1 and soilMoisturePct < minDrySoil then
                    local clodFactor = (RHM_MoistureSystem and RHM_MoistureSystem.getSoilClodFactor and RHM_MoistureSystem.getSoilClodFactor(soilTypeIdx)) or 1.0
                    dryClodDrag = math.min(0.28, (minDrySoil - soilMoisturePct) * 0.045 * clodFactor)
                end
                if soilFrost >= 0.25 then
                    frostDrag = math.min(0.50, (soilFrost - 0.20) * 0.625)
                end
                local soilBaseExtra = math.max(rawSoilWet, dryClodDrag)
                if soilBaseExtra > 0.0 then
                    local calibRelief = math.max(0.0, 1.0 - math.min(1.0, (self.settingsClogRisk or 0.0) * 1.25))
                    wetSoilFactor = 1.0 + soilBaseExtra * (1.0 - calibRelief * 0.15)
                end
                wetSoilFactor = wetSoilFactor + frostDrag
            end
            self.lastDrySoilBoost = dryClodDrag
            self.lastFrostSoilBoost = frostDrag
            self.lastWetSoilMult = wetSoilFactor
            pSoil = width * 26.0 * wetSoilFactor -- ~26 HP/m dry baseline, scaling up in heavy wet, dry clod, or frozen soil
        end
    end

    local pUnload = self:calculateUnloadingPowerHp(vehicle, dtSec, machineType, effectiveEngineHp)

    if demandScale ~= 1.0 then
        pHeader = pHeader * demandScale
        pProcess = pProcess * demandScale
        pChopper = pChopper * demandScale
        pForageFeed = pForageFeed * demandScale
        pForageDrum = pForageDrum * demandScale
        pForageBlower = pForageBlower * demandScale
        pSoil = pSoil * demandScale
        pUnload = pUnload * demandScale
        if self.lastPowerProcessClean then
            self.lastPowerProcessClean = self.lastPowerProcessClean * demandScale
        end
    end

    local pTotal = 0
    if isActivelyHarvesting then
        pTotal = pBase + pHeader + pProcess + pChopper + pSoil + pUnload
    elseif isCutterActive then
        -- Running empty (cutter spinning, no crop intake)
        self.lastPowerProcessClean = 0
        pTotal = pBase + (pHeader * 0.25) + pChopper + pUnload
    else
        self.lastPowerProcessClean = 0
        pTotal = (pUnload > 0.1) and (pBase * 0.40 + pUnload) or 0
    end

    -- Store diagnostic telemetry
    -- EN: Stored before the Arcade mode leaves, so the power breakdown follows the harvest in every engine mode
    -- UA: Зберігаємо до виходу режиму Аркада, щоб розподіл потужності відповідав збиранню в будь-якому режимі двигуна
    self.lastPowerEngine = effectiveEngineHp
    self.lastPowerBase = pBase
    self.lastPowerHeader = pHeader
    self.lastPowerProcess = pProcess
    self.lastPowerChopper = pChopper
    self.lastPowerForageFeed = pForageFeed
    self.lastPowerForageDrum = pForageDrum
    self.lastPowerForageBlower = pForageBlower
    self.lastPowerSoil = pSoil
    self.lastPowerUnload = pUnload
    self.lastPowerTotal = pTotal
    self.lastEffectiveHp = effectiveEngineHp
    if isActivelyHarvesting then
        self.lastPowerCropRaw = (pProcessRaw + pChopperRaw) * demandScale
        self.lastRawTotalLoad = (pBase + pHeader + self.lastPowerCropRaw + pSoil + pUnload) / math.max(1.0, effectiveEngineHp)
    else
        self.lastPowerCropRaw = 0
        self.lastRawTotalLoad = pTotal / math.max(1.0, effectiveEngineHp)
    end

    -- 7. RESULTING ENGINE LOAD
    local isArcade = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isArcade = (g_realisticHarvestManager.settings.difficultyMotor == 1)
    end

    if isArcade then
        -- EN: In Arcade mode, engine load is completely removed (0.0%).
        -- UA: В режимі Аркада навантаження двигуна повністю прибране (0.0%).
        self.engineLoad = 0.0
        self.lastRawLoadRatio = 0.0
        self.engineLoadRate = 0.0
        return
    else
        local loadRatio = pTotal / math.max(1.0, effectiveEngineHp)
        self.lastRawLoadRatio = loadRatio

        -- Smooth engineLoad transitions and compute filtered dLoad/dt for lead-damped governor control
        if not isActivelyHarvesting and not isCutterActive and pUnload <= 0.1 then
            self.engineLoad = 0
            self.engineLoadRate = 0
        elseif self.engineLoad == 0 then
            self.engineLoad = math.min(0.60, loadRatio)
            self.engineLoadRate = self.engineLoad / math.max(0.10, dtSec)
        else
            -- Asymmetric governor & hydrostatic load smoothing:
            -- Load surges are absorbed smoothly by rotor inertia (tau = 1.20s),
            -- easing off is cushioned as kinetic energy dissipates (tau = 1.50s).
            local prevLoad = self.engineLoad
            local tauLoad = (loadRatio > prevLoad) and 1.20 or 1.50
            local loadBlend = 1.0 - math.exp(-dtSec / tauLoad)
            self.engineLoad = prevLoad + (loadRatio - prevLoad) * loadBlend
            local instRate = (self.engineLoad - prevLoad) / math.max(0.05, dtSec)
            local rateBlend = 1.0 - math.exp(-dtSec / 0.45)
            self.engineLoadRate = (self.engineLoadRate or instRate) + (instRate - (self.engineLoadRate or instRate)) * rateBlend
        end
    end

    -- Dispatch overload event to external API listeners if engine load reaches overload threshold (>= 100%)
    if self.engineLoad >= 1.0 and RHM_Api and RHM_Api.dispatch then
        local now = g_currentMission and g_currentMission.time or 0
        if not self._lastOverloadDispatchTime or (now - self._lastOverloadDispatchTime) > 3000 then
            self._lastOverloadDispatchTime = now
            RHM_Api.dispatch("onOverload", vehicle, self.engineLoad * 100, self.speedLimit)
        end
    end
end

---EN: Returns engine power demand scale derived from motor difficulty setting.
---UA: Повертає коефіцієнт масштабування потреби потужності відповідно до складності двигуна.
function RHM_LoadCalculator:getMotorDemandScale()
    local powerBoost = 0
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        powerBoost = g_realisticHarvestManager.settings:getPowerBoost()
    end
    local boostFactor = 1.0 + 0.01 * powerBoost
    return 1.0 / math.max(0.1, boostFactor)
end

---EN: Calculates smoothed mechanical power draw (HP) from an active unloading auger or conveyor (excludes forage harvesters).
---UA: Розраховує згладжений механічний відбір потужності (к.с.) активним вивантажувальним шнеком або транспортером (крім кормозбиральних).
function RHM_LoadCalculator:calculateUnloadingPowerHp(vehicle, dtSec, machineType, effectiveEngineHp)
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local enabled = (settings == nil) or (settings.enableUnloadingLoad ~= false)
    local targetHp = 0.0

    if enabled
        and machineType ~= "forage"
        and vehicle ~= nil
        and Dischargeable ~= nil
        and vehicle.spec_dischargeable ~= nil
        and vehicle.getDischargeState ~= nil then
        local dState = vehicle:getDischargeState()
        if dState ~= nil and dState ~= Dischargeable.DISCHARGE_STATE_OFF then
            local dNode = vehicle.spec_dischargeable.currentDischargeNode
            local fillUnitIdx = dNode and dNode.fillUnitIndex
            local fillLvl = 1.0
            if fillUnitIdx and vehicle.getFillUnitFillLevel then
                fillLvl = vehicle:getFillUnitFillLevel(fillUnitIdx) or 0
            end
            if fillLvl > 0.5 then
                local emptySpeedLps = (dNode and dNode.emptySpeed and dNode.emptySpeed > 0) and (dNode.emptySpeed * 1000.0) or 100.0
                emptySpeedLps = math.max(25.0, math.min(350.0, emptySpeedLps))

                local densityMult = 1.0
                if fillUnitIdx and vehicle.getFillUnitFillType and g_fillTypeManager and g_fillTypeManager.getFillTypeByIndex then
                    local ftIdx = vehicle:getFillUnitFillType(fillUnitIdx)
                    if ftIdx and ftIdx > 0 then
                        local ft = g_fillTypeManager:getFillTypeByIndex(ftIdx)
                        if ft and ft.massPerLiter and ft.massPerLiter > 0 then
                            densityMult = math.max(0.65, math.min(1.25, (ft.massPerLiter * 1000.0) / 0.75))
                        end
                    end
                end

                local moistMult = 1.0
                if machineType ~= "root" and (self.currentMoisture or 0) > 15.0 then
                    moistMult = 1.0 + math.min(0.20, (self.currentMoisture - 15.0) * 0.02)
                end

                local hpPerLps = (machineType == "root") and 0.20 or 0.34
                local maxHp = math.max(1.0, effectiveEngineHp or 400.0) * 0.22
                targetHp = math.min(maxHp, emptySpeedLps * hpPerLps * densityMult * moistMult)
            end
        end
    end

    local prev = self.smoothedUnloadPowerHp or 0.0
    local dtClamped = math.max(0.0, math.min(1.5, dtSec or 0.05))
    local tau = (targetHp > prev) and 0.80 or 0.60
    local blend = 1.0 - math.exp(-dtClamped / tau)
    local cur = prev + (targetHp - prev) * blend
    if targetHp <= 0.01 and cur < 0.2 then
        cur = 0.0
    end
    self.smoothedUnloadPowerHp = cur
    return cur
end

---EN: Records discrete governor transition events into the pre-allocated 6-entry circular trace buffer.

function RHM_LoadCalculator:getEngineLoad()
    local isArcade = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isArcade = (g_realisticHarvestManager.settings.difficultyMotor == 1)
    end
    if isArcade then
        return 0.0
    end
    return self.engineLoad * 100
end

---EN: Returns calculated speed limit target / UA: Повертає остаточний ліміт швидкості
