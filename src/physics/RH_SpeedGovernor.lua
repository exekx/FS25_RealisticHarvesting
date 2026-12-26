-- EN: Predictive Lead-Damped PI speed governor with optional Tier-Based accuracy (Mode 2),
--     FSDensityMapUtil look-ahead, Tier 4 Anti-Slug, clogging clamp, and 6-slot trace ring.
--     Legacy Classic dual-loop governor (mode 3) removed cleanly.
-- UA: Прогнозований PI-регулятор швидкості (Адаптивний / За рівнем електроніки) з look-ahead та Anti-Slug.

RH_SpeedGovernor = {}

local isSurfaceVegetableOrCane = RH_MachineSpecResolver.isSurfaceVegetableOrCane
local resolveGrainChopperSpecHp = RH_MachineSpecResolver.resolveGrainChopperSpecHp
local resolveMachineNominalHpPerTph = RH_MachineSpecResolver.resolveMachineNominalHpPerTph
local computeMoistureDragFactor = RH_PowerBalance.computeMoistureDragFactor

function RHM_LoadCalculator:pushGovTrace(tag, speedKmh, speedLim, loadPct, vTarget, note)
    if not self.govTrace then
        return
    end
    local size = self.govTraceSize or 6
    self.govTraceHead = ((self.govTraceHead or 0) % size) + 1
    self.govTraceCount = math.min(size, (self.govTraceCount or 0) + 1)
    local tSec = ((g_currentMission and g_currentMission.time) or 0) * 0.001
    local extra = (note and note ~= "") and (" " .. tostring(note)) or ""
    self.govTrace[self.govTraceHead] = string.format(
        "t=%.1fs %-6s Spd=%.1f Lim=%.1f vTgt=%.1f Load=%.0f%%%s",
        tSec, tostring(tag), tonumber(speedKmh) or 0, tonumber(speedLim) or 0,
        tonumber(vTarget) or 0, tonumber(loadPct) or 0, extra
    )
end

---EN: Writes chronological governor trace lines into outList (newest last).
---UA: Записує хронологічний список подій регулятора у outList (найновіші в кінці).
function RHM_LoadCalculator:getGovTraceLines(outList, maxLines)
    local count = self.govTraceCount or 0
    if count == 0 or not self.govTrace then
        return outList
    end
    local size = self.govTraceSize or 6
    local head = self.govTraceHead or 0
    local want = math.min(count, maxLines or count)
    local startOffset = count - want
    for i = startOffset, count - 1 do
        local idx = ((head - count + i) % size) + 1
        local entry = self.govTrace[idx]
        if entry and entry ~= "" then
            table.insert(outList, entry)
        end
    end
    return outList
end

---EN: Zero-allocation Tier 4 Active Anti-Slug relief calculator.
---    Returns (isActive, targetLoadDrop, speedMult, reliefPct) across 20%..99.9% clog buildup.
---UA: Розрахунок активного захисту Anti-Slug для Tier 4 без алокацій таблиць.
function RHM_LoadCalculator:getAntiSlugRelief(vehicle)
    local rhmSpec = vehicle and vehicle.spec_rhm_Combine
    if not (rhmSpec and rhmSpec.cloggingSystem) then
        return false, 0.0, 1.0, 0
    end
    local pkgLvl = rhmSpec.packageLevel or 1
    if pkgLvl < 4 then
        return false, 0.0, 1.0, 0
    end
    if rhmSpec.combineMemory == nil or rhmSpec.combineMemory.antiSlugEnabled ~= true then
        return false, 0.0, 1.0, 0
    end
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if settings ~= nil and (settings.cloggingMode or 2) <= 1 then
        return false, 0.0, 1.0, 0
    end
    local clogLvl = rhmSpec.cloggingSystem.clogLevel or 0.0
    if clogLvl < 20.0 or clogLvl >= 100.0 then
        return false, 0.0, 1.0, 0
    end
    local speedMult, loadDrop
    if clogLvl <= 65.0 then
        local t1 = (clogLvl - 20.0) / 45.0
        speedMult = 0.94 - (t1 * 0.29)   -- 0.94 -> 0.65
        loadDrop  = 0.06 + (t1 * 0.14)   -- 0.06 -> 0.20
    else
        local t2 = math.min(1.0, (clogLvl - 65.0) / 34.0)
        speedMult = 0.65 - (t2 * 0.25)   -- 0.65 -> 0.40
        loadDrop  = 0.20 + (t2 * 0.08)   -- 0.20 -> 0.28
    end
    local reliefPct = math.floor((1.0 - speedMult) * 100.0 + 0.5)
    return true, loadDrop, speedMult, reliefPct
end

---EN: Computes target engine load fraction, applying preventive relief in dense weeds and Tier 4 Anti-Slug.
---UA: Обчислює цільове навантаження двигуна з профілактичним зниженням у густих бур'янах та при Anti-Slug.
function RHM_LoadCalculator:getEffectiveTargetLoad(vehicle)
    local baseTargetLoad = 0.90
    if self.combineMemory and self.combineMemory.currentSettings and self.combineMemory.currentSettings.targetEngineLoad then
        baseTargetLoad = self.combineMemory.currentSettings.targetEngineLoad / 100.0
    end
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local isWeedLoad = (not settings) or (settings.enableWeedLoad ~= false)
    local isWeedSlowdown = (not settings) or (settings.enableWeedSlowdown ~= false)
    local wRatio = self.currentWeedRatio or 0
    if isWeedLoad and isWeedSlowdown and wRatio > 0.10 then
        local wFactor = math.min(1.0, (wRatio - 0.10) / 0.90)
        baseTargetLoad = math.max(0.58, baseTargetLoad - (wFactor * 0.14))
    end
    local veh = vehicle or (self.combineMemory and self.combineMemory.combine)
    local rhmSpecT = veh and veh.spec_rhm_Combine
    if rhmSpecT and (rhmSpecT.packageLevel or 1) >= 4 and self.combineMemory then
        local strat = self.combineMemory.harvestStrategy or 1
        if strat == 2 then
            baseTargetLoad = math.max(0.70, baseTargetLoad - 0.04)
        elseif strat == 3 then
            baseTargetLoad = math.min(0.96, baseTargetLoad + 0.04)
        end
    end
    local antiOn, loadDrop = self:getAntiSlugRelief(veh)
    if antiOn and loadDrop > 0 then
        baseTargetLoad = math.max(0.55, baseTargetLoad - loadDrop)
    end
    return baseTargetLoad
end

---EN: Applies clogging speed multiplier cap or full stop to self.speedLimit.
---    Returns true when a hard stop (<= 0.01) or active slowdown (< 0.99) was applied.
---UA: Застосовує обмеження швидкості або зупинку від системи забивання до self.speedLimit.
function RHM_LoadCalculator:applyClogSpeedLimit(vehicle, maxAllowedSpeed, isAiWorker)
    self.lastAntiSlugActive = false
    self.lastAntiSlugReliefPct = 0
    if isAiWorker then
        return false
    end
    local rhmSpec = vehicle and vehicle.spec_rhm_Combine
    if not (rhmSpec and rhmSpec.cloggingSystem) then
        return false
    end
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local clogAutoSlow = (not settings) or (settings.clogAutoSlowdown ~= false)
    local clogMult = rhmSpec.cloggingSystem:getSpeedMultiplier(false, clogAutoSlow)
    if clogMult <= 0.01 then
        self.speedLimit = 0.001
        return true
    end

    local applied = false
    local baseMax = maxAllowedSpeed or self.genuineSpeedLimit or self.maxWorkingSpeed or self.speedLimit or 10.0
    if baseMax <= 0 then baseMax = 10.0 end

    if clogMult < 0.99 then
        local capSpeed = math.max(1.2, baseMax * clogMult)
        if self.speedLimit and self.speedLimit ~= math.huge then
            self.speedLimit = math.min(self.speedLimit, capSpeed)
        else
            self.speedLimit = capSpeed
        end
        applied = true
    end

    -- Tier 4 Active Anti-Slug: throttle relative to REAL working speed across 20%..99.9% clog buildup
    local antiOn, _, antiSpeedMult, reliefPct = self:getAntiSlugRelief(vehicle)
    if antiOn then
        local refSpeed = (self.lastHarvestingSpeed and self.lastHarvestingSpeed > 2.0) and math.min(baseMax, self.lastHarvestingSpeed) or baseMax
        local capAntiSlug = math.max(1.5, refSpeed * antiSpeedMult)
        if self.speedLimit and self.speedLimit ~= math.huge then
            self.speedLimit = math.min(self.speedLimit, capAntiSlug)
        else
            self.speedLimit = capAntiSlug
        end
        self.lastAntiSlugActive = true
        self.lastAntiSlugReliefPct = reliefPct
        applied = true
    end
    return applied
end

---EN: Scans 2.5m ahead of the active cutting bar for harvestable standing crop using FS25 FSDensityMapUtil
---    and analytically solves the expected harvesting speed before contact (zero runtime table allocations).
---UA: Сканує простір за 2.5 м перед жаткою на наявність зрілого врожаю через FS25 FSDensityMapUtil
---    та аналітично обчислює очікувану швидкість збирання ще до заходу в культуру (без алокацій таблиць).
function RHM_LoadCalculator:predictLookAheadSpeed(vehicle, maxAllowedSpeed, minSpeed, headerHp, maxWorkingSpeed, targetLoad, effectiveHp, demandScale)
    local now = (g_currentMission and g_currentMission.time) or 0
    if self._lookAheadNextScanTime and now < self._lookAheadNextScanTime then
        return self._lookAheadVPred, self._lookAheadHasCrop == true
    end
    self._lookAheadNextScanTime = now + 250

    if not vehicle or not g_fruitTypeManager or not FSDensityMapUtil or not FSDensityMapUtil.getFruitTypeIndexAtWorldPos then
        self._lookAheadVPred = nil
        self._lookAheadHasCrop = false
        self.lastLookAheadStatus = "NO_API"
        self.lastLookAheadCrop = "--"
        return nil, false
    end

    local rhmSpec = vehicle.spec_rhm_Combine
    local machineType = (self.combineMemory and self.combineMemory.machineType) or (rhmSpec and rhmSpec.machineType) or "grain"
    local isPickup = self.isPickup == true
    local isForageCutter = self.isForageCutter == true

    -- Windrow pickups collect cut material from density-height heaps rather than standing fruit rows;
    -- reuse remembered working speed if available without imposing a low artificial entry wall.
    if isPickup then
        local activeCrop = self.currentCrop or (self.combineMemory and self.combineMemory.currentCrop)
        local canonical = activeCrop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName
            and RHM_CombineSettingsDatabase:getCanonicalCropName(activeCrop) or activeCrop
        local remembered = (activeCrop and self.cropHarvestingSpeeds and (self.cropHarvestingSpeeds[canonical] or self.cropHarvestingSpeeds[activeCrop])) or self.lastHarvestingSpeed
        if remembered and remembered > minSpeed then
            remembered = math.max(minSpeed, math.min(maxAllowedSpeed, remembered))
            self.lastVPredicted = remembered
            self._lookAheadVPred = remembered
            self._lookAheadHasCrop = true
            self.lastLookAheadStatus = "PICKUP"
            self.lastLookAheadCrop = tostring(activeCrop or "WINDROW")
            return remembered, true
        end
        self._lookAheadVPred = nil
        self._lookAheadHasCrop = false
        self.lastLookAheadStatus = "PICKUP_NO_MEM"
        self.lastLookAheadCrop = tostring(activeCrop or "WINDROW")
        return nil, false
    end

    local sx, sz = nil, nil
    local wx, wz = nil, nil
    local fx, fz = 0, 1
    local width = self.lastHeaderWidth or 3.0

    local cutters = rhm_Combine and rhm_Combine.getAllAttachedCutters and rhm_Combine.getAllAttachedCutters(vehicle, rhmSpec and rhmSpec._attachedCuttersBuffer)
    local activeCutter = nil
    if cutters then
        for cutter, _ in pairs(cutters) do
            if type(cutter) == "table" then
                local lowered = not (rhm_Combine and rhm_Combine.getIsCutterLowered) or rhm_Combine.getIsCutterLowered(vehicle, cutter)
                local turned = (cutter.getIsTurnedOn and cutter:getIsTurnedOn() == true) or (vehicle.getIsTurnedOn and vehicle:getIsTurnedOn() == true)
                if lowered and turned then
                    activeCutter = cutter
                    break
                end
            end
        end
    end

    if activeCutter then
        local cutterNode = activeCutter.rootNode or (activeCutter.components and activeCutter.components[1] and activeCutter.components[1].node)
        if cutterNode then
            fx, _, fz = localDirectionToWorld(cutterNode, 0, 0, 1)
        end
        if activeCutter.spec_workArea and activeCutter.spec_workArea.workAreas then
            for _, wa in pairs(activeCutter.spec_workArea.workAreas) do
                if wa.start and wa.width then
                    local x1, _, z1 = getWorldTranslation(wa.start)
                    local x2, _, z2 = getWorldTranslation(wa.width)
                    local wLen = MathUtil.vector2Length(x2 - x1, z2 - z1)
                    if wLen > 0.5 then
                        sx, sz, wx, wz = x1, z1, x2, z2
                        width = wLen
                        break
                    end
                end
            end
        end
        if not sx and cutterNode then
            if activeCutter.getWorkingWidth then
                local w = activeCutter:getWorkingWidth()
                if w and w > 0 then width = w end
            elseif activeCutter.spec_cutter and activeCutter.spec_cutter.workingWidth then
                width = activeCutter.spec_cutter.workingWidth
            end
            local rx, _, rz = localDirectionToWorld(cutterNode, 1, 0, 0)
            local kx, _, kz = localToWorld(cutterNode, 0, 0, 2.0)
            local halfW = width * 0.5
            sx, sz = kx - rx * halfW, kz - rz * halfW
            wx, wz = kx + rx * halfW, kz + rz * halfW
        end
    end

    if not sx then
        local vehNode = vehicle.components and vehicle.components[1] and vehicle.components[1].node
        if vehNode then
            fx, _, fz = localDirectionToWorld(vehNode, 0, 0, 1)
            local rx, _, rz = localDirectionToWorld(vehNode, 1, 0, 0)
            local kx, _, kz = localToWorld(vehNode, 0, 0, 2.5)
            local halfW = width * 0.5
            sx, sz = kx - rx * halfW, kz - rz * halfW
            wx, wz = kx + rx * halfW, kz + rz * halfW
        end
    end

    if not sx or not wx then
        self._lookAheadVPred = nil
        self._lookAheadHasCrop = false
        self.lastLookAheadStatus = "NO_POS"
        self.lastLookAheadCrop = "--"
        return nil, false
    end

    local fLen = MathUtil.vector2Length(fx, fz)
    if fLen > 0.001 then
        fx = fx / fLen
        fz = fz / fLen
    else
        fx, fz = 0, 1
    end

    local supportsPrepared = (machineType == "root")
        or (activeCutter ~= nil and activeCutter.spec_fruitPreparer ~= nil)
        or (vehicle.spec_fruitPreparer ~= nil)
    local detectedFruitIdx = nil
    local sawFruitWrongGrowth = false
    for pass = 1, 3 do
        local scanDist = (pass == 1) and 5.5 or ((pass == 2) and 2.5 or 9.0)
        for i = 1, 5 do
            local t = 0.15 + (i - 1) * 0.175
            local px = sx + (wx - sx) * t + fx * scanDist
            local pz = sz + (wz - sz) * t + fz * scanDist
            local fIdx, growthState = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(px, pz)
            if fIdx and fIdx ~= 0 and fIdx ~= FruitType.UNKNOWN then
                local fDesc = g_fruitTypeManager:getFruitTypeByIndex(fIdx)
                if fDesc then
                    local minState = (machineType == "forage" or isForageCutter)
                        and (fDesc.minForageGrowthState or fDesc.minHarvestingGrowthState or 1)
                        or (fDesc.minHarvestingGrowthState or 1)
                    local maxState = fDesc.maxHarvestingGrowthState or 99
                    local isReady = (growthState and growthState >= minState and growthState <= maxState)
                    if (not isReady) and supportsPrepared and growthState and fDesc.minPreparingGrowthState and fDesc.minPreparingGrowthState >= 0 then
                        local prepMax = fDesc.maxPreparingGrowthState or fDesc.minPreparingGrowthState
                        if (growthState >= fDesc.minPreparingGrowthState and growthState <= prepMax)
                            or (fDesc.preparedGrowthState and fDesc.preparedGrowthState >= 0 and growthState == fDesc.preparedGrowthState) then
                            isReady = true
                        end
                    end
                    if isReady then
                        detectedFruitIdx = fIdx
                        break
                    else
                        sawFruitWrongGrowth = true
                    end
                end
            end
        end
        if detectedFruitIdx then
            break
        end
    end

    if not detectedFruitIdx then
        self._lookAheadVPred = nil
        self._lookAheadHasCrop = false
        self.lastVPredicted = 0
        self.lastLookAheadStatus = sawFruitWrongGrowth and "NOT_RIPE" or "NO_FRUIT"
        self.lastLookAheadCrop = "--"
        self._lastLookLogged = false
        return nil, false
    end

    local prevYRef = self.lastYRef
    local prevBaseYield = self.lastBaseYieldTHa
    local prevYieldFactor = self.lastYieldFactor
    local prevHasStraw = self.lastCropHasStraw
    local fDesc = g_fruitTypeManager:getFruitTypeByIndex(detectedFruitIdx)
    local fillIdx = fDesc and fDesc.fillType and fDesc.fillType.index or nil
    local eSpec = self:getCropSpecificEnergy(detectedFruitIdx, fillIdx, machineType, isPickup, isForageCutter) or 4.5
    local yRef = self.lastYRef or 8.0
    local predYieldFactor = self.lastYieldFactor or 1.0
    local predHasStraw = (self.lastCropHasStraw == true)
    self.lastYRef = prevYRef
    self.lastBaseYieldTHa = prevBaseYield
    self.lastYieldFactor = prevYieldFactor
    self.lastCropHasStraw = prevHasStraw

    local cropUpper = (fDesc and fDesc.name and string.upper(fDesc.name)) or ""
    local activeCrop = (cropUpper ~= "" and cropUpper) or self.currentCrop
    if machineType == "forage" and (activeCrop == "MAIZE" or activeCrop == "CORN") then
        activeCrop = "MAIZE_FORAGE"
    end
    local canonical = activeCrop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName
        and RHM_CombineSettingsDatabase:getCanonicalCropName(activeCrop) or activeCrop

    -- Scale reference yield toward real field yield measured earlier for this crop (fertilizer / PF calibration)
    local observedYield = activeCrop and self.cropObservedYields and (self.cropObservedYields[canonical] or self.cropObservedYields[activeCrop])
    if observedYield and observedYield > 0.5 then
        yRef = (yRef * 0.25) + (observedYield * 0.75)
    end

    local eChopper = 0
    local spec_combine = vehicle.spec_combine
    if machineType == "grain" and spec_combine and spec_combine.isSwathActive == false then
        local hasChopper = (spec_combine.chopper ~= nil and spec_combine.chopper.isAvailable == true)
            or (spec_combine.strawChopperNode ~= nil or spec_combine.strawChopperEffect ~= nil or spec_combine.strawChopperAnim ~= nil)
            or (spec_combine.strawEffects ~= nil and #spec_combine.strawEffects > 0)
        if hasChopper then
            eChopper = resolveGrainChopperSpecHp(cropUpper, predHasStraw)
        end
    end

    local baseFrac = (machineType == "root") and 0.10 or ((machineType == "forage") and 0.09 or 0.08)
    local pBase = effectiveHp * baseFrac
    local isSurfaceCrop = (rhmSpec and rhmSpec.data and rhmSpec.data.moistureMode == "surface")
        or isSurfaceVegetableOrCane(cropUpper)

    -- Factor live 3-layer moisture, straw dew, wet soil drag, and calibration efficiency into look-ahead prediction
    local isMoistureEnabled = (not g_realisticHarvestManager or not g_realisticHarvestManager.settings
        or g_realisticHarvestManager.settings.enableMoisture ~= false)
    local predMoistureFactor = 1.0
    local predChopperMult = 1.0
    local predWetSoilMult = 1.0
    local rhmData = rhmSpec and rhmSpec.data
    if isMoistureEnabled and rhmData ~= nil then
        local mMode = rhmData.moistureMode or self.currentMoistureMode or ((machineType == "root") and "soil" or ((machineType == "forage") and (isPickup and "windrow" or "forage") or "grain"))
        local strawRatio = rhmData.strawWetnessRatio or self.currentStrawWetnessRatio or 0.0
        local soilPct = rhmData.soilMoisturePct or self.currentSoilMoisturePct or 18.0
        local curM = rhmData.moisture or self.currentMoisture or 0.0
        local mLim = rhmData.moistureLimit or self.currentMoistureLimit
            or (RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit
                and RHM_MoistureAdapter.getCropMoistureLimit(activeCrop, fillIdx, machineType, isPickup))
            or 14.5
        if (self.lastMoistureFactor or 1.0) > 1.0 and (self.currentCrop == activeCrop or self.currentCrop == canonical) then
            predMoistureFactor = self.lastMoistureFactor
        else
            local mMinDryPred = self.currentMoistureMinDry or 0.0
            local effMode = (machineType == "root" and isSurfaceCrop) and "grain" or mMode
            predMoistureFactor = computeMoistureDragFactor(
                self, curM, mLim, mMinDryPred, strawRatio, soilPct, effMode, machineType, string.upper(tostring(activeCrop or ""))
            )
        end

        if eChopper > 0 and strawRatio > 0.25 then
            predChopperMult = 1.0 + (math.min(1.0, (strawRatio - 0.25) / 0.75) * 0.30)
        end
        if machineType == "root" and not isSurfaceCrop and mMode == "soil" then
            local refSoil = math.max(16.0, mLim)
            if soilPct > refSoil then
                local rawSoilWet = math.min(0.35, (soilPct - refSoil) * 0.025)
                local calibRelief = math.max(0.0, 1.0 - math.min(1.0, (self.settingsClogRisk or 0.0) * 1.25))
                predWetSoilMult = 1.0 + rawSoilWet * (1.0 - calibRelief * 0.15)
            end
        end
    end

    local predEff = math.max(0.25, self.settingsEfficiency or 1.0)
    local predSieveMult = 1.0 + math.max(0.0, self.sieveSpeedBonus or 0.0) * 0.01
    local pSoil = (machineType == "root" and not isSurfaceCrop) and (width * 26.0 * predWetSoilMult * demandScale) or 0
    local pHeaderFixed = (self.headerHp or headerHp or 0) * 0.20 * demandScale
    local pUnload = self.lastPowerUnload or 0
    local pVariable = (effectiveHp * targetLoad) - (pBase + pSoil + pHeaderFixed + pUnload)

    local vPred = minSpeed
    if pVariable > 0 then
        local kHeader = (((self.headerHp or headerHp or 0) * 0.80) / math.max(1.0, maxWorkingSpeed)) * demandScale
        local unitCropHp = ((eSpec * predMoistureFactor) / (predEff * predSieveMult))
            + (eChopper * predYieldFactor * predMoistureFactor * predChopperMult)
        local kCropPred = ((width * yRef) / 10.0) * unitCropHp * demandScale
        vPred = pVariable / math.max(0.5, kHeader + kCropPred)
    end
    vPred = math.max(minSpeed, math.min(maxAllowedSpeed, vPred))

    -- Blend with field-calibrated speed learned for this crop if available
    local remembered = (activeCrop and self.cropHarvestingSpeeds and (self.cropHarvestingSpeeds[canonical] or self.cropHarvestingSpeeds[activeCrop]))
    if remembered and remembered > minSpeed then
        vPred = (vPred * 0.55) + (math.min(maxAllowedSpeed, remembered) * 0.45)
    end

    vPred = math.max(minSpeed, math.min(maxAllowedSpeed, vPred))
    self.lastVPredicted = vPred
    self._lookAheadVPred = vPred
    self._lookAheadHasCrop = true
    self.lastLookAheadStatus = activeCutter and "CROP" or "CROP_VEH"
    self.lastLookAheadCrop = cropUpper ~= "" and cropUpper or tostring(activeCrop or "CROP")
    if (not self._lastLookLogged) and ((now - (self._lastLookLogTime or -99999)) > 3000) then
        self._lastLookLogged = true
        self._lastLookLogTime = now
        local curSpd = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or self.speedLimit or 0
        self:pushGovTrace("LOOK", curSpd, self.speedLimit or 0, (self.engineLoad or 0) * 100, vPred, "(" .. self.lastLookAheadCrop .. ")")
    end
    return vPred, true
end

---EN: Calculates Vehicle Speed Limit based on physical power load and target load.
---UA: Розраховує обмеження швидкості на основі навантаження двигуна та цільового навантаження.
function RHM_LoadCalculator:calculateSpeedLimit(vehicle)
    -- EN: Never calculate harvesting speed limit if vehicle is reversing
    -- UA: Ніколи не розраховуємо ліміт швидкості якщо техніка рухається назад
    if vehicle and (
        (vehicle.getIsDrivingBackward and vehicle:getIsDrivingBackward()) or
        (vehicle.getDrivingDirection and vehicle:getDrivingDirection() < 0) or
        (vehicle.movingDirection and vehicle.movingDirection < 0)
    ) then
        return
    end

    local isArcade = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isArcade = (g_realisticHarvestManager.settings.difficultyMotor == 1)
    end
    if isArcade then
        self.lastGovAction = "ARCADE"
        local isAi = rhm_Combine and rhm_Combine.isAiWorkerActive and rhm_Combine.isAiWorkerActive(vehicle)
        if self:applyClogSpeedLimit(vehicle, self.genuineSpeedLimit or self.maxWorkingSpeed or 10.0, isAi) then
            return
        end
        self.speedLimit = math.huge
        return
    end

    -- EN: Reuse headerHp & maxWorkingSpeed calculated in calculateEngineLoad to avoid duplicate hierarchy/XML scans.
    -- UA: Перевикористовуємо headerHp і maxWorkingSpeed з calculateEngineLoad без повторного сканування ієрархії/XML.
    local maxWorkingSpeed = self.maxWorkingSpeed
    local headerHp = self.headerHp
    if not maxWorkingSpeed or headerHp == nil then
        local hHp, mws = self:getAttachedHeaderInfo(vehicle)
        if headerHp == nil then
            headerHp = hHp
        end
        if not maxWorkingSpeed then
            maxWorkingSpeed = mws or 10.0
        end
    end
    local maxAllowedSpeed = self.genuineSpeedLimit
    if maxAllowedSpeed and maxAllowedSpeed > 0 then
        maxAllowedSpeed = math.min(maxAllowedSpeed, maxWorkingSpeed)
    else
        maxAllowedSpeed = maxWorkingSpeed
    end

    local effectiveHp = self.lastEffectiveHp or self:getEnginePowerHp(vehicle)
    local isLowPower = (effectiveHp > 0 and effectiveHp < 160)
    local minSpeed = 1.8
    if (self.combineMemory and self.combineMemory.machineType == "forage") or self.isForageCutter then
        minSpeed = 1.8
    end

    local dtSec = math.min(1.0, math.max(0.05, (self.lastUpdateInterval or 300) / 1000.0))
    local govMode = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.speedGovernorMode) or 1
    local isAiWorker = rhm_Combine and rhm_Combine.isAiWorkerActive and rhm_Combine.isAiWorkerActive(vehicle)
    local packageTier = (vehicle and vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.packageLevel) or 1
    local demandScale = self.lastDemandScale or 1.0
    local currentSpeed = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or self.speedLimit or 7.0

    -- Graduated electronics-tier speed controller accuracy (zero allocations).
    -- Mode 2 (Tier-Based) never forces manual speed crawling on T1-T2; instead, reaction time,
    -- deadband, lead damping, gentle load breathing, and Look-Ahead unlock progressively from T1 to T4.
    local isGraduated = (govMode == 2) and (not isAiWorker)
    local useLookAhead = (not isGraduated) or (packageTier >= 3)
    local tierTauScale = 1.0
    local tierRateScale = 1.0
    local tierLoadDeadband = 0.02
    local tierLeadSec = 1.60
    local tierDriftAmp = 0.0
    if isGraduated then
        if packageTier <= 1 then
            tierTauScale = 1.60
            tierRateScale = 0.65
            tierLoadDeadband = 0.065
            tierLeadSec = 0.40
            tierDriftAmp = 0.045
        elseif packageTier == 2 then
            tierTauScale = 1.22
            tierRateScale = 0.82
            tierLoadDeadband = 0.035
            tierLeadSec = 0.90
            tierDriftAmp = 0.020
        elseif packageTier == 3 then
            tierTauScale = 1.00
            tierRateScale = 1.00
            tierLoadDeadband = 0.015
            tierLeadSec = 1.60
            tierDriftAmp = 0.0
        else
            tierTauScale = 0.85
            tierRateScale = 1.15
            tierLoadDeadband = 0.008
            tierLeadSec = 1.85
            tierDriftAmp = 0.0
        end
    elseif packageTier >= 4 then
        tierTauScale = 0.90
        tierRateScale = 1.10
        tierLoadDeadband = 0.010
        tierLeadSec = 1.75
    end

    -- If not harvesting, smoothly maintain approach speed (Classic) or predictive look-ahead / reactive release.
    if (self.currentAvgMass or 0) <= 0.01 and (self.tonPerHour or 0) <= 0.05 then
        local activeCrop = self.currentCrop or (self.combineMemory and self.combineMemory.currentCrop)
        local canonical = activeCrop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName and
            RHM_CombineSettingsDatabase:getCanonicalCropName(activeCrop) or activeCrop
        local remembered = (activeCrop and self.cropHarvestingSpeeds and (self.cropHarvestingSpeeds[canonical] or self.cropHarvestingSpeeds[activeCrop])) or self.lastHarvestingSpeed

        -- EN: If the machine was actively harvesting in this pass (< 3.5s idle), hold working speed steady across gaps!
        --     Never accelerate into a tramline, sprayer track, or unseeded patch.
        -- UA: Якщо комбайн щойно косив у цьому проході (< 3.5с простою), стабільно утримуємо робочу швидкість через прогалини!
        --     Ніколи не прискорюємося на коліях, слідах обприскувача чи незасіяних ділянках.
        local isMidPassGap = (self.idleHarvestTime or 0) < 3500 and (self.harvestActiveTime or 0) >= 1500
        if isMidPassGap then
            self.underloadTimer = 0
            self.lastGovAction = "MID_GAP"
            self:applyClogSpeedLimit(vehicle, maxAllowedSpeed, isAiWorker)
            return
        end

        if not useLookAhead then
            local curLim = self.speedLimit or maxAllowedSpeed
            local target = (remembered and remembered > 0) and math.max(minSpeed, math.min(maxAllowedSpeed, remembered)) or maxAllowedSpeed
            local blend = 1.0 - math.exp(-dtSec / 1.10)
            local delta = (target - curLim) * blend
            local maxStep = 2.0 * dtSec
            if delta > maxStep then delta = maxStep end
            if delta < -maxStep then delta = -maxStep end
            self.speedLimit = math.max(minSpeed, math.min(maxAllowedSpeed, curLim + delta))
            self.lastVEquilibrium = target
            self.lastVPredicted = 0
            self.underloadTimer = 0
            self.lastLookAheadStatus = "TIER_REACTIVE"
            self.lastGovAction = "TIER_WAIT"
            self:applyClogSpeedLimit(vehicle, maxAllowedSpeed, isAiWorker)
            return
        end
        local targetLoadPred = self:getEffectiveTargetLoad(vehicle)
        local _perfDiag = RHM_DiagnosticTool
        local _perfT0 = (_perfDiag and _perfDiag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil
        local vPred, hasCropAhead = self:predictLookAheadSpeed(vehicle, maxAllowedSpeed, minSpeed, headerHp, maxWorkingSpeed, targetLoadPred, effectiveHp, demandScale)
        if _perfT0 ~= nil then
            _perfDiag.perfSample("lookAhead", (getTimeSec() - _perfT0) * 1000.0)
        end
        local curLim = self.speedLimit or maxAllowedSpeed
        if hasCropAhead then
            self._lookAheadSeenCrop = true
            self._lookAheadClearTime = 0
        elseif self._lookAheadSeenCrop == true and curLim < (maxAllowedSpeed - 0.25) then
            self._lookAheadClearTime = (self._lookAheadClearTime or 0) + (self.lastUpdateInterval or 300)
            if self._lookAheadClearTime < 2400 then
                self.lastVEquilibrium = curLim
                self.underloadTimer = 0
                self.lastGovAction = "LOOK_HOLD"
                self:applyClogSpeedLimit(vehicle, maxAllowedSpeed, isAiWorker)
                return
            end
            self._lookAheadSeenCrop = false
        end
        local target = (hasCropAhead and vPred) or maxAllowedSpeed
        local isSlowing = target < curLim
        local tauLook = isSlowing and 0.45 or 0.90
        local maxStep = (isSlowing and 4.5 or 2.5) * dtSec
        local blend = 1.0 - math.exp(-dtSec / tauLook)
        local delta = (target - curLim) * blend
        if delta > maxStep then delta = maxStep end
        if delta < -maxStep then delta = -maxStep end
        self.speedLimit = math.max(minSpeed, math.min(maxAllowedSpeed, curLim + delta))
        self.lastVEquilibrium = target
        self.underloadTimer = 0
        self.lastGovAction = hasCropAhead and "LOOK_CROP" or "LOOK_CLR"
        self:applyClogSpeedLimit(vehicle, maxAllowedSpeed, isAiWorker)
        return
    end

    -- Target engine load from combine settings or default to 90% (with optional weed relief)
    local targetLoad = self:getEffectiveTargetLoad(vehicle)

    -- Current vehicle physical speed (km/h)
    local currentSpeed = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or self.speedLimit or 7.0
    currentSpeed = math.max(0.5, currentSpeed)
    local effectiveSpeed = math.max(currentSpeed, self.smoothedSpeed or currentSpeed, 1.0)

    -- Effective engine horsepower & target power capability
    local targetPowerHp = effectiveHp * targetLoad

    -- Fixed zero-speed power (transmission mechanical losses + subsurface soil friction + header baseline)
    local demandScale = self.lastDemandScale or 1.0
    local pBase = self.lastPowerBase or (effectiveHp * 0.08)
    local pSoil = self.lastPowerSoil or 0
    local pHeaderFixed = (self.headerHp or headerHp or 0) * 0.20 * demandScale
    local pUnload = self.lastPowerUnload or 0
    local pFixed = pBase + pSoil + pHeaderFixed + pUnload

    -- Power available for speed-dependent work (header rotation + crop processing)
    local pVariable = targetPowerHp - pFixed

    local vEquilibrium = minSpeed
    if pVariable > 0 then
        -- Header dynamic slope: HP per (km/h)
        local kHeader = (((self.headerHp or headerHp or 0) * 0.80) / math.max(1.0, maxWorkingSpeed)) * demandScale

        -- Crop processing & straw chopper power slope: HP per (km/h)
        -- Use clean base process power without temporary clog friction drag so clogging (>45%)
        -- does not cause vEquilibrium to brake the combine when clogAutoSlowdown is OFF!
        local pProcess = self.lastPowerProcessClean or self.lastPowerProcess or 0
        local pChopper = self.lastPowerChopper or 0
        local instantKCrop = (pProcess + pChopper) / effectiveSpeed
        if instantKCrop < 0.1 then
            instantKCrop = 0.1
        end

        -- Smooth crop power slope ONLY after feederhouse transport ramp (~2.5s) finishes,
        -- so initial low entry-ramp throughput cannot freeze kCrop at a tiny fraction of real demand.
        local pastEntryRamp = (self.harvestActiveTime or 0) >= 2500
        local isCropFlowSteady = pastEntryRamp and (self.rawAvgMass or 0) >= ((self.currentAvgMass or 0) * 0.70) and (self.currentAvgMass or 0) > 0.20
        if isCropFlowSteady and instantKCrop > 0.5 then
            if not self.cropPowerSlope or self.cropPowerSlope < 0.5 then
                self.cropPowerSlope = instantKCrop
            else
                local slopeBlend = 1.0 - math.exp(-dtSec / 3.0)
                self.cropPowerSlope = self.cropPowerSlope + (instantKCrop - self.cropPowerSlope) * slopeBlend
            end
        end

        local kCrop = (pastEntryRamp and self.cropPowerSlope and self.cropPowerSlope > 0.5) and self.cropPowerSlope or instantKCrop
        if instantKCrop > kCrop then
            local rawLoadNow = self.lastRawLoadRatio or (self.engineLoad or 0)
            if (self.engineLoad or 0) >= (targetLoad * 0.85) or rawLoadNow >= (targetLoad * 0.90) then
                kCrop = instantKCrop
            else
                kCrop = kCrop + (instantKCrop - kCrop) * 0.65
            end
        end

        local kTotal = kHeader + kCrop
        vEquilibrium = pVariable / kTotal
    end

    -- Clamp analytical target within physical bounds
    vEquilibrium = math.max(minSpeed, math.min(maxAllowedSpeed, vEquilibrium))
    self.lastVEquilibrium = vEquilibrium

    -- ASYMMETRIC DUAL-LOOP CONTROLLER:
    -- Check if we are in the initial entry phase of a new pass (< 2.8s)
    local isEntry = (self.harvestActiveTime or 0) < 2800

    -- True surge detection:
    -- 1. Engine load MUST be genuinely high (engineLoad >= 1.02, or >= 0.98 for pickups).
    -- 2. Raw mass must exceed the sustained steady-state field capacity, NOT a momentary dip.
    local isOverloaded = (self.engineLoad or 0) >= 1.02
    local isSurge = false
    if isOverloaded and not isEntry then
        local baselineMass = math.max(self.currentAvgMass or 0, self.steadyFieldMass or 0)
        if baselineMass > 0.5 and (self.rawAvgMass or 0) > (baselineMass * 1.30) then
            isSurge = true
        end
    end
    if self.isPickup and not isEntry and (self.engineLoad or 0) >= 0.98 then
        local baselineMass = math.max(self.currentAvgMass or 0, self.steadyFieldMass or 0)
        if baselineMass > 0.4 and (self.rawAvgMass or 0) > (baselineMass * 1.25) then
            isSurge = true
        end
    end

    local currentLimit = self.speedLimit or maxAllowedSpeed

    -- Transient crop dip / tramline detection:
    -- Tighter threshold during low crawl speeds so discrete density grid aliasing doesn't freeze acceleration.
    local dipRatioThreshold = (currentLimit < 3.5) and 0.45 or 0.70
    local isTransientDip = not isEntry and (self.currentAvgMass or 0) > 0.25 and (self.rawAvgMass or 0) < ((self.currentAvgMass or 0) * dipRatioThreshold)

    -- Proportional deadzone scaling:
    -- At high speeds (~7-10 km/h), deadbands are -0.25 .. +0.30 km/h (~3-4%).
    -- At low crawl speeds (~1.8-3.5 km/h), fixed 0.30 km/h is 10-15%, trapping low-power combines!
    -- Scale deadband down proportionally to speed while maintaining minimum 0.08 km/h to prevent flutter.
    local tierDeadbandScale = 1.0 + (tierTauScale - 1.0) * 0.9
    local deadbandBrake = math.min(0.45, math.max(0.08, currentLimit * 0.035 * tierDeadbandScale))
    local deadbandAccel = math.min(0.50, math.max(0.08, currentLimit * 0.040 * tierDeadbandScale))

    -- Track pass entry speed & peak load detector for diagnostics
    if (self.currentAvgMass or 0) > 0.20 or (self.rawAvgMass or 0) > 0.20 then
        self._lookAheadSeenCrop = true
        self._lookAheadClearTime = 0
    end
    local activeLoadPct = (self.engineLoad or 0) * 100
    if not self._inCropPass then
        self._inCropPass = true
        self.entryStartSpeed = currentSpeed
        self.entryPeakLoadPct = activeLoadPct
        self.entryPeakTimeSec = (self.harvestActiveTime or 0) * 0.001
        self._traceBrakeLogged = false
        self._tracePeakLogged = false
        self._tracePeakLoggedVal = 0
        self._traceSettledLogged = false
        self:pushGovTrace("ENTRY", currentSpeed, self.speedLimit or maxAllowedSpeed, activeLoadPct, vEquilibrium,
            string.format("(vPred=%.1f)", tonumber(self.lastVPredicted) or 0))
    elseif activeLoadPct > (self.entryPeakLoadPct or 0) then
        self.entryPeakLoadPct = activeLoadPct
        self.entryPeakTimeSec = (self.harvestActiveTime or 0) * 0.001
    end


    -- Combines:
    --   1. Unlagged raw-mass equilibrium speed (vEqRaw) so entry doesn't target 10 km/h while feederhouse fills.
    --   2. Rate-of-rise lead damper (projectedLoad = curLoad + max(0, dLoad/dt) * T_lead + rawTotalLoad)
    --      so speed finishes settling cleanly AS engineLoad arrives at any chosen targetLoad (70%-100%).
    local effectiveTargetLoad = targetLoad
    if tierDriftAmp > 0 then
        local drift = math.sin(((g_time or 0) * 0.00055) + (self._driftPhase or 0)) * tierDriftAmp
        effectiveTargetLoad = math.max(0.68, math.min(0.96, targetLoad + drift))
    end
    local curLoad = self.engineLoad or 0
    local dLoadDt = math.max(0, self.engineLoadRate or 0)
    local rawTotalLoad = self.lastRawTotalLoad or curLoad
    local leadTimeSec = tierLeadSec
    local projectedLoad = curLoad + (dLoadDt * leadTimeSec)
    local effectiveLoad = math.max(curLoad, projectedLoad, rawTotalLoad * 0.94)
    local loadError = effectiveTargetLoad - curLoad
    local damperError = effectiveTargetLoad - effectiveLoad

    local vEqTarget = vEquilibrium
    if pVariable > 0 and (self.rawAvgMass or 0) > 0.25 and (self.lastPowerCropRaw or 0) > 0.5 then
        local kHeaderEff = (((self.headerHp or headerHp or 0) * 0.80) / math.max(1.0, maxWorkingSpeed)) * demandScale
        local kCropRaw = (self.lastPowerCropRaw or 0) / effectiveSpeed
        local vEqRaw = math.max(minSpeed, math.min(maxAllowedSpeed, pVariable / math.max(0.5, kHeaderEff + kCropRaw)))
        if (self.harvestActiveTime or 0) < 4200 or ((self.currentAvgMass or 0) < (self.rawAvgMass or 0) * 0.88) then
            vEqTarget = math.min(vEquilibrium, vEqRaw)
        else
            local blendedEq = (vEquilibrium * 0.65) + (vEqRaw * 0.35)
            vEqTarget = (vEqRaw > vEquilibrium) and vEquilibrium or blendedEq
        end
    end
    vEqTarget = math.max(minSpeed, math.min(maxAllowedSpeed, vEqTarget))
    self.lastVEquilibrium = vEqTarget

    local isFillSettling = (self.harvestActiveTime or 0) < 4200
        or ((self.currentAvgMass or 0) > 0.05 and (self.rawAvgMass or 0) > ((self.currentAvgMass or 0) * 1.12))
        or dLoadDt > 0.025

    if isTransientDip and curLoad <= effectiveTargetLoad + 0.03 and rawTotalLoad <= effectiveTargetLoad + 0.05 then
        -- Brief tramline / unseeded patch hold: pause acceleration without braking
        self.underloadTimer = math.max(0, (self.underloadTimer or 0) - (self.lastUpdateInterval or 300))
        self.lastGovAction = "PI_DIP"
    elseif isSurge or loadError < -tierLoadDeadband or damperError < -tierLoadDeadband or (vEqTarget < (currentLimit - deadbandBrake) and effectiveLoad > (effectiveTargetLoad - 0.04)) then
        self.underloadTimer = 0
        local worstError = math.min(loadError, damperError)
        local overSeverity = math.max(0, -worstError)
        local isSevere = isSurge or (curLoad > effectiveTargetLoad + 0.12) or (rawTotalLoad > effectiveTargetLoad + 0.18)
        local tauBrake = (isSevere and 0.45 or math.max(0.45, 1.05 - math.min(0.55, overSeverity * 2.4))) * tierTauScale
        local maxBrakeRate = (isSevere and 3.2 or (1.10 + math.min(1.60, overSeverity * 5.0))) * tierRateScale
        local blend = 1.0 - math.exp(-dtSec / tauBrake)
        local delta = (vEqTarget - currentLimit) * blend
        local maxStep = -maxBrakeRate * dtSec
        if delta < maxStep then
            delta = maxStep
        end
        self.speedLimit = math.max(minSpeed, currentLimit + delta)
        self.lastGovAction = isSurge and "PI_SURGE" or ((loadError >= 0 and damperError < -tierLoadDeadband) and "PI_DAMP" or "PI_BRK")
    elseif isFillSettling then
        -- Hold approach/damper speed steady while feederhouse & flywheel finish filling (never surge mid-entry)
        self.underloadTimer = 0
        self.lastGovAction = "PI_ENT"
    elseif loadError > (tierLoadDeadband + 0.01) and damperError > tierLoadDeadband and vEqTarget > (currentLimit + deadbandAccel) then
        local dtMs = self.lastUpdateInterval or 300
        self.underloadTimer = (self.underloadTimer or 0) + dtMs
        local reqUnderloadMs = ((self.rawAvgMass or 0) <= 0.15 or curLoad >= (effectiveTargetLoad * 0.72)) and 2400 or 1400
        if self.underloadTimer >= reqUnderloadMs then
            local accelTarget = vEqTarget
            local isGapOrDip = ((self.rawAvgMass or 0) <= 0.15)
                or (((self.steadyFieldMass or 0) > 0.35) and ((self.rawAvgMass or 0) < ((self.steadyFieldMass or 0) * 0.75)) and (self.underloadTimer < 2800))
            if isGapOrDip and useLookAhead then
                local vPredAhead, hasCropAhead = self:predictLookAheadSpeed(vehicle, maxAllowedSpeed, minSpeed, headerHp, maxWorkingSpeed, effectiveTargetLoad, effectiveHp, demandScale)
                if hasCropAhead then
                    accelTarget = math.min(vEqTarget, vPredAhead or currentLimit)
                end
            end
            if accelTarget <= (currentLimit + deadbandAccel) then
                self.lastGovAction = "PI_GAP_HOLD"
            else
                local underSeverity = math.max(0, math.min(loadError, damperError))
                local tauAccel = math.max(0.85, 1.40 - math.min(0.45, underSeverity * 1.2)) * tierTauScale
                local maxAccelRate = (0.55 + math.min(1.05, underSeverity * 3.0)) * tierRateScale
                local blend = 1.0 - math.exp(-dtSec / tauAccel)
                local delta = (accelTarget - currentLimit) * blend
                local maxStep = maxAccelRate * dtSec
                if delta > maxStep then
                    delta = maxStep
                end
                self.speedLimit = math.min(maxAllowedSpeed, currentLimit + delta)
                self.lastGovAction = "PI_ACC"
            end
        else
            self.lastGovAction = "PI_WAIT"
        end
    else
        self.underloadTimer = 0
        self.lastGovAction = "PI_HOLD"
    end

    -- Emit transition trace events for braking/damping, overload spikes (>=98%), and post-brake load stabilization
    local isBrakeAct = (self.lastGovAction == "PI_BRK" or self.lastGovAction == "PI_DAMP" or self.lastGovAction == "PI_SURGE")
    if isBrakeAct and not self._traceBrakeLogged then
        self._traceBrakeLogged = true
        self:pushGovTrace("BRAKE", currentSpeed, self.speedLimit, activeLoadPct, self.lastVEquilibrium or vEquilibrium, "(" .. tostring(self.lastGovAction) .. ")")
    end
    if activeLoadPct >= 98.0 and ((not self._tracePeakLogged) or (activeLoadPct >= (self._tracePeakLoggedVal or 0) + 5.0)) then
        self._tracePeakLogged = true
        self._tracePeakLoggedVal = activeLoadPct
        self:pushGovTrace("PEAK", currentSpeed, self.speedLimit, activeLoadPct, self.lastVEquilibrium or vEquilibrium, "(" .. tostring(self.lastGovAction) .. ")")
    end
    if (self._traceBrakeLogged or self._tracePeakLogged) and not self._traceSettledLogged and (not isBrakeAct) and math.abs((self.engineLoad or 0) - targetLoad) <= 0.04 then
        self._traceSettledLogged = true
        self:pushGovTrace("SETTLE", currentSpeed, self.speedLimit, activeLoadPct, self.lastVEquilibrium or vEquilibrium, "(" .. tostring(self.lastGovAction) .. ")")
    end

    -- Rolling average of steady-state harvesting speed:
    -- Samples ONLY whenever vehicle is actively harvesting in true steady state.
    -- Strict guards: requires active harvesting time >= 2.8s, real crop flow (mass >= 0.25 kg/s, tph >= 0.5),
    -- and working engine load near target (>= max(0.60, targetLoad - 0.15)).
    -- This guarantees that underloaded crawl speeds (< 60% load) never pollute the remembered working speed!
    local clogLvlSteady = (vehicle and vehicle.spec_rhm_Combine and (
        (vehicle.spec_rhm_Combine.cloggingSystem and vehicle.spec_rhm_Combine.cloggingSystem.clogLevel)
        or (vehicle.spec_rhm_Combine.data and vehicle.spec_rhm_Combine.data.clogLevel)
    )) or 0
    local isSteadyHarvesting = self.isActivelyHarvesting
        and not isEntry
        and not self.lastAntiSlugActive
        and clogLvlSteady < 20.0
        and (self.harvestActiveTime or 0) >= 2800
        and (self.engineLoad or 0) >= math.max(0.60, targetLoad - 0.15)
        and (self.currentAvgMass or 0) >= 0.25
        and (self.tonPerHour or 0) >= 0.50
        and (self.idleHarvestTime or 0) == 0

    if isSteadyHarvesting then
        local actualSpeed = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or currentSpeed
        if actualSpeed >= minSpeed and actualSpeed <= maxAllowedSpeed then
            local activeCrop = self.currentCrop or (self.combineMemory and self.combineMemory.currentCrop)
            if activeCrop then
                local canonical = RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName and RHM_CombineSettingsDatabase:getCanonicalCropName(activeCrop) or activeCrop
                self.cropHarvestingSpeeds = self.cropHarvestingSpeeds or {}
                local prevAvg = self.cropHarvestingSpeeds[canonical] or self.cropHarvestingSpeeds[activeCrop] or self.lastHarvestingSpeed
                if not prevAvg or prevAvg < minSpeed then
                    self.cropHarvestingSpeeds[activeCrop] = actualSpeed
                else
                    -- Smooth exponential moving average across ~3.0s of steady harvesting
                    local blend = 1.0 - math.exp(-dtSec / 3.0)
                    self.cropHarvestingSpeeds[activeCrop] = prevAvg + (actualSpeed - prevAvg) * blend
                end
                if canonical then
                    self.cropHarvestingSpeeds[canonical] = self.cropHarvestingSpeeds[activeCrop]
                end
                self.lastHarvestingSpeed = self.cropHarvestingSpeeds[activeCrop]

                if self.currentYield and self.currentYield > 0.5 then
                    self.cropObservedYields = self.cropObservedYields or {}
                    local prevY = self.cropObservedYields[canonical] or self.cropObservedYields[activeCrop]
                    local newY = prevY and (prevY + (self.currentYield - prevY) * (1.0 - math.exp(-dtSec / 4.0))) or self.currentYield
                    self.cropObservedYields[activeCrop] = newY
                    if canonical then
                        self.cropObservedYields[canonical] = newY
                    end
                end
            end
        end
    end

    -- Final physical clamp
    if maxAllowedSpeed and maxAllowedSpeed > 0 then
        self.speedLimit = math.max(minSpeed, math.min(maxAllowedSpeed, self.speedLimit))
    else
        self.speedLimit = math.max(minSpeed, self.speedLimit)
    end

    -- AI SPEED LIMITER: Automatically cap hired AI workers when speed-controllable loss exceeds farm limit.
    -- Uncontrollable losses (environmental moisture/dew and mechanical blade wear) cannot be reduced by driving slower.
    -- Features hysteresis: preserves brake damping across tramlines and gaps for 1.5s after loss clears to 0.
    if vehicle and rhm_Combine and rhm_Combine.isAiWorkerActive and rhm_Combine.isAiWorkerActive(vehicle) then
        local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
        if tracker then
            local farmId = vehicle.getOwnerFarmId and vehicle:getOwnerFarmId() or 1
            local farm = tracker:getFarmData(farmId)
            if farm and farm.farmSettings and farm.farmSettings.aiSpeedLimiter then
                local maxAllowedLoss = farm.farmSettings.aiMaxLossPct or 2.0
                local uncontrollableLoss = (self.moistureLoss or 0) + (self.wearLoss or 0)
                local controllableLoss = math.max(0, (self.cropLoss or 0) - uncontrollableLoss)
                if controllableLoss > maxAllowedLoss then
                    local excess = controllableLoss - maxAllowedLoss
                    local targetBrake = math.max(0.55, 1.0 - (excess * 0.12))
                    self.aiBrakeFactor = math.min(self.aiBrakeFactor or 1.0, targetBrake)
                    self.aiLossClearTimer = 0
                else
                    -- Hold the brake factor across tramlines / gaps for 1.5 seconds after loss clears
                    self.aiLossClearTimer = (self.aiLossClearTimer or 0) + (self.lastUpdateInterval or 300)
                    if self.aiLossClearTimer > 1500 and self.aiBrakeFactor and self.aiBrakeFactor < 1.0 then
                        local dtSecRecovery = math.min(1.0, (self.lastUpdateInterval or 300) / 1000.0)
                        self.aiBrakeFactor = math.min(1.0, self.aiBrakeFactor + (0.35 * dtSecRecovery))
                    end
                end

                if self.aiBrakeFactor and self.aiBrakeFactor < 0.99 then
                    -- Apply strictly as a dynamic speed ceiling cap, never as a recursive compounding multiplier on self.speedLimit!
                    local aiCeiling = math.max(minSpeed, maxAllowedSpeed * self.aiBrakeFactor)
                    self.speedLimit = math.min(self.speedLimit, aiCeiling)
                end
            else
                self.aiBrakeFactor = 1.0
                self.aiLossClearTimer = 0
            end
        end
    else
        self.aiBrakeFactor = 1.0
        self.aiLossClearTimer = 0
    end

    -- CLOGGING PREVENTION & AUTO-RECOVER HOLD:
    -- Proactively slows AI workers (and player when clogAutoSlowdown is enabled) as clog buildup builds up,
    -- and halts forward feed during active blockage/auto-recover.
    local isAi = rhm_Combine and rhm_Combine.isAiWorkerActive and rhm_Combine.isAiWorkerActive(vehicle)
    self:applyClogSpeedLimit(vehicle, maxAllowedSpeed, isAi)
end

---EN: Returns current engine load factor / UA: Повертає поточне навантаження двигуна

function RHM_LoadCalculator:getSpeedLimit()
    local isArcade = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isArcade = (g_realisticHarvestManager.settings.difficultyMotor == 1)
    end
    if isArcade then
        if self.speedLimit and self.speedLimit > 0 and self.speedLimit < math.huge then
            return self.speedLimit
        end
        return math.huge
    end
    return self.speedLimit or 0
end

---EN: Caches base limit speed boundary / UA: Встановлює оригінальні межі ліміту
function RHM_LoadCalculator:setGenuineSpeedLimit(limit, maxCap)
    -- EN: Cache vanilla speed boundaries for the hydrostatic controller.
    -- UA: Кешуємо межі ванільної швидкості для гідростатичного контролера.
    self.vanillaWorkingSpeed = limit
    self.genuineSpeedLimit = maxCap or limit

    local maxLimit = maxCap or limit
    local defaultEntry = maxLimit

    local activeCrop = self.currentCrop or (self.combineMemory and self.combineMemory.currentCrop)
    local canonical = activeCrop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName and RHM_CombineSettingsDatabase:getCanonicalCropName(activeCrop) or activeCrop
    local remembered = (activeCrop and self.cropHarvestingSpeeds and (self.cropHarvestingSpeeds[canonical] or self.cropHarvestingSpeeds[activeCrop])) or self.lastHarvestingSpeed

    if remembered and remembered > 0 then
        self.speedLimit = math.min(maxLimit, remembered)
    elseif not self.speedLimit or self.speedLimit <= 0 then
        self.speedLimit = defaultEntry
    elseif self.speedLimit > maxLimit then
        self.speedLimit = maxLimit
    end
end

---EN: Fully resets accumulated internal data variables / UA: Повністю очищує змінні бази даних
