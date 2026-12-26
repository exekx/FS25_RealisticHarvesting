-- EN: ISO 8210 overload loss curve, settings/wear/3D-gyro slope/3-zone moisture losses,
--     and tailings/quality EMA smoothing.
-- UA: Модель втрат врожаю (перевантаження, налаштування, знос, 3D-гіроскоп схилів, 3-зонна вологість).

RH_LossAndSlopeModel = {}

local MOISTURE_YELLOW_SPAN = 4.0

function RHM_LoadCalculator:calculateCropLoss()
    if not g_realisticHarvestManager or not g_realisticHarvestManager.settings then return 0 end
    if not g_realisticHarvestManager.settings.enableCropLoss then return 0 end

    -- EN: Forage harvesters collect whole biomass with zero grain loss.
    -- UA: Кормозбиральні комбайни подрібнюють всю біомасу, втрати зерна відсутні.
    local machineType = (self.combineMemory and self.combineMemory.machineType) or ""
    if machineType == "forage" or self.isForageCutter then
        self.cropLoss = 0
        return 0
    end

    local lossMultiplier = g_realisticHarvestManager.settings:getLossMultiplier()

    -- EN: Losses start smoothly from 80% engine load
    -- UA: Втрати починаються плавно з 80% завантаження за стандартами ISO 8210 / DIN 11390
    if self.engineLoad > 0.80 then
        local overload = self.engineLoad - 0.80
        -- UA: Прогресивна крива втрат (ISO 8210 / DIN 11390): 
        -- При 80% (overload=0) -> 0% втрат
        -- При 88% (overload=0.08) -> ~0.29% (номінальна робоча зона комбайна)
        -- При 95% (overload=0.15) -> ~1.01% (стандартний 1% поріг втрат DLG/ISO 8210)
        -- При 100% (overload=0.20) -> ~1.80% (номінальна межа потужності)
        -- При 110% (overload=0.30) -> ~4.05% (перевантаження сепаратора)
        -- При >110% -> лавиноподібне зростання втрат через забивання решіт
        local rawLoss = (overload * overload) * 45

        -- UA: Різке зростання, якщо завантаження перевищило 110% (забита молотарка)
        if self.engineLoad > 1.10 then
            rawLoss = rawLoss + ((self.engineLoad - 1.10) * 120)
        end

        -- FIELD ENTRY LOSS DAMPENER:
        -- When entering crop from empty, feederhouse and cleaning sieves are physically filling up.
        -- Suppress overload losses during the initial transit window while flow stabilizes across sieves.
        local activeTime = self.harvestActiveTime or 0
        local entryGrace = 0
        if activeTime > 1200 then
            local t = math.min(1.0, (activeTime - 1200) / 1800.0)
            entryGrace = t * t * (3.0 - 2.0 * t) -- Smoothstep S-curve
        end
        rawLoss = rawLoss * entryGrace

        local overloadLoss = math.min(rawLoss * lossMultiplier, 50)
        self.overloadLoss = overloadLoss
        self.baseLoss = overloadLoss
        self.cropLoss = overloadLoss
    else
        self.overloadLoss = 0
        self.baseLoss = 0
        self.cropLoss = 0
    end
    return self.baseLoss
end

---EN: Calculates losses from inaccurate player threshing settings / UA: Розраховує втрати від неправильних налаштувань гравцем
function RHM_LoadCalculator:updateSettingsImpact()
    self.settingsEfficiency = 1.0
    self.settingsLoss = 0
    self.settingsClogRisk = 0.0

    local isArcadeMotor = false
    local isArcadeLoss = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isArcadeMotor = (g_realisticHarvestManager.settings.difficultyMotor == 1)
        isArcadeLoss = (g_realisticHarvestManager.settings.difficultyLoss == 1)
    end

    if isArcadeMotor and isArcadeLoss then
        -- EN: In full Arcade mode, 100% combine efficiency and 0% settings loss
        -- UA: В повному режимі Аркада 100% ефективність комбайну та 0% втрат від налаштувань
        return
    end

    if self.combineMemory and self.combineMemory.currentCrop then
        self.currentCrop = self.combineMemory.currentCrop
    end
    if not self.combineMemory or not self.currentCrop then return end
    local effPenalty, lossPenalty, _ = self.combineMemory:checkSettingsForCrop(self.currentCrop)
    self.settingsClogRisk = self.combineMemory.settingsClogRisk or 0.0

    if not isArcadeMotor then
        local penalty = math.max(0.0, effPenalty or 0)
        self.settingsEfficiency = math.max(0.25, 1.0 - (penalty / 100.0))
    end

    -- EN: Forage harvesters (silage choppers) produce no grain losses — all crop goes to tank/trailer.
    -- UA: Силосні комбайни не мають втрат зерна — весь врожай йде в бак/причеп.
    local machineType = self.combineMemory.machineType
    if machineType == "forage" or isArcadeLoss then
        self.settingsLoss = 0
    else
        self.settingsLoss = math.max(0.0, lossPenalty or 0)
    end

    -- Smooth tailings return load & crop quality metrics (zero allocations)
    local mem = self.combineMemory
    local dtQ = math.max(0.05, math.min(2.0, (self.lastUpdateInterval or 800) / 1000.0))
    local alphaTail = 1.0 - math.exp(-dtQ / 2.0)
    local alphaQual = 1.0 - math.exp(-dtQ / 1.2)
    self.hasQualitySupport = (mem.hasQualitySupport == true)
    self.sepLossPct = (self.sepLossPct or 0.0) + ((mem.sepLossPct or 0.0) - (self.sepLossPct or 0.0)) * alphaTail
    self.clnLossPct = (self.clnLossPct or 0.0) + ((mem.clnLossPct or 0.0) - (self.clnLossPct or 0.0)) * alphaTail
    self.sieveSpeedBonus = mem.sieveSpeedBonus or 0.0
    self.tailingsRatio = (self.tailingsRatio or 0.0) + ((mem.tailingsRatio or 0.0) - (self.tailingsRatio or 0.0)) * alphaTail
    if self.hasQualitySupport then
        self.impurityPct = (self.impurityPct or 0.0) + ((mem.instantImpurityPct or 0.0) - (self.impurityPct or 0.0)) * alphaQual
        self.crackedPct = (self.crackedPct or 0.0) + ((mem.instantCrackedPct or 0.0) - (self.crackedPct or 0.0)) * alphaQual
        local hasExtMoist = (RHM_MoistureAdapter and RHM_MoistureAdapter.hasExternalPricingProvider
            and RHM_MoistureAdapter.hasExternalPricingProvider()) or false
        local isMoistOn = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)
        local isRootOrSoil = (machineType == "root" or self.currentMoistureMode == "soil")
        local ignoreMoist = isRootOrSoil or hasExtMoist or (not isMoistOn)
        local gradeMoist = isRootOrSoil and 0.0 or (self.currentMoisture or 0)
        if RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
            local g = RHM_CombineMemory.computeCropQualityGrade(self.impurityPct, self.crackedPct, gradeMoist, self.currentMoistureLimit or 14.5, ignoreMoist)
            self.grainGrade = g
        else
            self.grainGrade = mem.instantGrainGrade or 1
        end
    else
        self.impurityPct = 0.0
        self.crackedPct = 0.0
        self.grainGrade = 0
    end
end

---EN: Calculates crop loss contribution from cutterbar and thresher mechanical wear
---UA: Розраховує додаткові втрати врожаю від механічного зносу жатки та молотарки
function RHM_LoadCalculator:calculateWearLoss(vehicle)
    if not g_realisticHarvestManager or not g_realisticHarvestManager.settings then
        return 0, 0, 0
    end
    -- Check if wear loss calculation is enabled
    if g_realisticHarvestManager.settings.enableWearLoss == false then
        self.cutterWearLoss = 0
        self.combineWearLoss = 0
        self.totalWearLoss = 0
        self.lastCutterDamage = 0
        self.lastCombineDamage = 0
        return 0, 0, 0
    end

    local cutterDamage = 0
    local combineDamage = 0

    if vehicle then
        if vehicle.getDamageAmount then
            combineDamage = vehicle:getDamageAmount() or 0
        end

        -- Find attached cutter damage
        local spec_combine = vehicle.spec_combine
        local spec_cutter = vehicle.spec_cutter
        local cutters = nil
        if rhm_Combine and rhm_Combine.getAllAttachedCutters then
            cutters = rhm_Combine.getAllAttachedCutters(vehicle, vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine._attachedCuttersBuffer)
        elseif spec_combine and spec_combine.attachedCutters then
            cutters = spec_combine.attachedCutters
        end
        if cutters then
            for cutter, _ in pairs(cutters) do
                if cutter and cutter.getDamageAmount then
                    cutterDamage = math.max(cutterDamage, cutter:getDamageAmount() or 0)
                end
            end
        end
        -- If combine itself has cutter spec (self-propelled mower/cutter)
        if spec_cutter and vehicle.getDamageAmount then
            cutterDamage = math.max(cutterDamage, vehicle:getDamageAmount() or 0)
        end
    end

    self.lastCutterDamage = cutterDamage
    self.lastCombineDamage = combineDamage

    -- 1. Cutter Wear Loss:
    -- Deadzone: first 15% wear produces 0 loss (normal blade sharpness)
    -- Scaling: remaining wear (0.15 .. 1.00) produces up to 3.0% loss (blunt knives shattering grain)
    local cutterLoss = 0
    if cutterDamage > 0.15 then
        local effCutterDmg = (cutterDamage - 0.15) / 0.85
        cutterLoss = math.min(3.0, effCutterDmg * 3.0)
    end

    -- 2. Combine Thresher Wear Loss:
    -- Deadzone: first 20% wear produces 0 loss
    -- Scaling: remaining wear (0.20 .. 1.00) produces up to 3.0% loss (worn rasp bars, sieves, concave)
    -- EN: A registered wear provider gives the thresher loss its own wear model already removes from the yield
    -- UA: Зареєстрований провайдер зносу дає втрати молотарки, які його модель зносу вже вилучила з урожаю
    local providerLoss = RHM_Api and RHM_Api.getWearProviderValue and RHM_Api.getWearProviderValue("getWearLoss", vehicle)
    local combineLoss = 0
    if providerLoss ~= nil then
        combineLoss = math.max(0, providerLoss)
    elseif combineDamage > 0.20 then
        local effCombineDmg = (combineDamage - 0.20) / 0.80
        combineLoss = math.min(3.0, effCombineDmg * 3.0)
    end

    -- 3. Total Wear Loss (capped at 6.0%, at the total crop loss cap with a wear provider)
    local totalWear = math.min(providerLoss ~= nil and 50.0 or 6.0, cutterLoss + combineLoss)

    self.cutterWearLoss = cutterLoss
    self.combineWearLoss = combineLoss
    self.totalWearLoss = totalWear

    return totalWear, cutterLoss, combineLoss
end

---EN: Verifies whether a candidate i3d node belongs to the vehicle hierarchy.
---UA: Перевіряє, чи належить вузол i3d до ієрархії комбайна.
local function isNodeUnderVehicle(node, vehicle)
    if node == nil or node == 0 or not entityExists(node) or not vehicle then
        return false
    end
    local rootNode = vehicle.rootNode
    local comps = vehicle.components
    local cur = node
    for _ = 1, 24 do
        if cur == nil or cur == 0 then
            return false
        end
        if rootNode ~= nil and cur == rootNode then
            return true
        end
        if comps ~= nil then
            for i = 1, #comps do
                if cur == comps[i].node then
                    return true
                end
            end
        end
        cur = getParent(cur)
    end
    return false
end

---EN: Maps vehicle root +Y onto the candidate node's nearest cardinal axis, rejecting tilted/non-orthogonal meshes.
---UA: Визначає кардинальну вісь вузла-кандидата, що відповідає +Y шасі, відкидаючи похилі меші.
local function trySnapCardinalUp(rootNode, candidateNode)
    if rootNode == nil or rootNode == 0 or candidateNode == nil or candidateNode == 0 then
        return false, 0, 1, 0
    end
    if candidateNode == rootNode then
        return true, 0, 1, 0
    end
    local ux, uy, uz = localDirectionToLocal(rootNode, candidateNode, 0, 1, 0)
    local len = math.sqrt(ux * ux + uy * uy + uz * uz)
    if len < 0.0001 then
        return false, 0, 1, 0
    end
    ux, uy, uz = ux / len, uy / len, uz / len
    local ax, ay, az = math.abs(ux), math.abs(uy), math.abs(uz)
    local maxAbs = ax
    if ay > maxAbs then maxAbs = ay end
    if az > maxAbs then maxAbs = az end
    if maxAbs < 0.78 then
        return false, 0, 1, 0
    end
    if ay >= ax and ay >= az then
        return true, 0, (uy >= 0) and 1 or -1, 0
    elseif ax >= ay and ax >= az then
        return true, (ux >= 0) and 1 or -1, 0, 0
    else
        return true, 0, 0, (uz >= 0) and 1 or -1
    end
end

---EN: Returns the parent TransformGroup of the first interior camera (safely ignoring mouse look & smoothing nodes).
---UA: Повертає батьківський вузол внутрішньої камери (не залежить від обертання мишею та згладжування).
local function findIndoorCabParent(vehicle)
    local cams = vehicle and vehicle.spec_enterable and vehicle.spec_enterable.cameras
    if cams == nil then return nil end
    for i = 1, #cams do
        local cam = cams[i]
        if cam and cam.isInside == true then
            local ref = cam.cameraPositionNode or cam.cameraNode
            if ref ~= nil and ref ~= 0 and entityExists(ref) then
                local parent = getParent(ref)
                if parent ~= nil and parent ~= 0 and entityExists(parent) then
                    return parent
                end
            end
        end
    end
    return nil
end

---EN: Resolves the world-space threshing-body sensor node independent of wheels or specific leveling implementations.
---UA: Визначає вузол-сенсор нахилу корпусу молотарки незалежно від коліс і типу системи вирівнювання.
function RHM_LoadCalculator:resolveSlopeBodySensor(vehicle)
    if not vehicle or not vehicle.rootNode or not entityExists(vehicle.rootNode) then
        return nil, 0, 1, 0
    end

    local mType = (self.combineMemory and self.combineMemory.machineType)
        or (vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.machineType)
        or "grain"

    if self._slopeBodyVehicle == vehicle
        and self._slopeBodyMachineType == mType
        and self._slopeBodyNode ~= nil
        and entityExists(self._slopeBodyNode) then
        return self._slopeBodyNode, self._slopeUpX, self._slopeUpY, self._slopeUpZ
    end

    self.hasSlopeCompensation = (vehicle.spec_slopeCompensation ~= nil
        and vehicle.spec_slopeCompensation.compensationNodes ~= nil
        and #vehicle.spec_slopeCompensation.compensationNodes > 0)

    local chosenNode, ux, uy, uz, source = nil, 0, 1, 0, "root"

    if mType == "grain" then
        local fillUnitIndex = (vehicle.spec_combine and vehicle.spec_combine.fillUnitIndex) or 1

        -- 1a. Primary fillVolume matching combine tank
        local fvSpec = vehicle.spec_fillVolume
        if fvSpec and fvSpec.volumes then
            for i = 1, #fvSpec.volumes do
                local vol = fvSpec.volumes[i]
                if vol and vol.fillUnitIndex == fillUnitIndex and isNodeUnderVehicle(vol.baseNode, vehicle) then
                    local ok, sx, sy, sz = trySnapCardinalUp(vehicle.rootNode, vol.baseNode)
                    if ok then
                        chosenNode, ux, uy, uz, source = vol.baseNode, sx, sy, sz, "fillVolume"
                        break
                    end
                end
            end
            if chosenNode == nil then
                for i = 1, #fvSpec.volumes do
                    local vol = fvSpec.volumes[i]
                    if vol and isNodeUnderVehicle(vol.baseNode, vehicle) then
                        local ok, sx, sy, sz = trySnapCardinalUp(vehicle.rootNode, vol.baseNode)
                        if ok then
                            chosenNode, ux, uy, uz, source = vol.baseNode, sx, sy, sz, "fillVolume"
                            break
                        end
                    end
                end
            end
        end

        -- 1b. exactFillRootNode of primary combine fillUnit
        if chosenNode == nil and vehicle.spec_fillUnit and vehicle.spec_fillUnit.fillUnits then
            local fu = vehicle.spec_fillUnit.fillUnits[fillUnitIndex]
            if fu and isNodeUnderVehicle(fu.exactFillRootNode, vehicle) then
                local ok, sx, sy, sz = trySnapCardinalUp(vehicle.rootNode, fu.exactFillRootNode)
                if ok then
                    chosenNode, ux, uy, uz, source = fu.exactFillRootNode, sx, sy, sz, "exactFill"
                end
            end
        end

        -- 1c. Interior cab camera parent
        if chosenNode == nil then
            local cabParent = findIndoorCabParent(vehicle)
            if isNodeUnderVehicle(cabParent, vehicle) then
                local ok, sx, sy, sz = trySnapCardinalUp(vehicle.rootNode, cabParent)
                if ok then
                    chosenNode, ux, uy, uz, source = cabParent, sx, sy, sz, "cabParent"
                end
            end
        end
    else
        -- Root / specialty harvesters often tip their hoppers during unloading; prefer cab parent
        local cabParent = findIndoorCabParent(vehicle)
        if isNodeUnderVehicle(cabParent, vehicle) then
            local ok, sx, sy, sz = trySnapCardinalUp(vehicle.rootNode, cabParent)
            if ok then
                chosenNode, ux, uy, uz, source = cabParent, sx, sy, sz, "cabParent"
            end
        end
    end

    if chosenNode == nil then
        chosenNode, ux, uy, uz, source = vehicle.rootNode, 0, 1, 0, "root"
    end

    self._slopeBodyNode = chosenNode
    self._slopeUpX, self._slopeUpY, self._slopeUpZ = ux, uy, uz
    self.slopeBodySource = source
    self._slopeBodyVehicle = vehicle
    self._slopeBodyMachineType = mType

    return chosenNode, ux, uy, uz
end

---EN: Samples 3D threshing-body Roll/Pitch & ground slope (zero allocations) and updates smoothed slope state.
---UA: Вимірює 3D-крен (Roll) і тангаж (Pitch) корпусу молотарки та ухил ґрунту без алокацій пам'яті.
function RHM_LoadCalculator:updateSlopeTelemetry(vehicle, dtSec)
    if not vehicle or not vehicle.rootNode or not entityExists(vehicle.rootNode) then
        self.smoothedSlopeAngle = 0
        self.smoothedBodyRollDeg = 0
        self.smoothedBodyPitchDeg = 0
        self.smoothedTerrainSlopeDeg = 0
        self.isSlopeLevelingActive = false
        self._slopeInitialized = false
        return 0, 0, 0
    end

    local bodyNode, upX, upY, upZ = self:resolveSlopeBodySensor(vehicle)
    if bodyNode == nil or not entityExists(bodyNode) then
        bodyNode, upX, upY, upZ = vehicle.rootNode, 0, 1, 0
    end

    -- World-space UP vector of the leveling threshing body
    local ux, uy, uz = localDirectionToWorld(bodyNode, upX, upY, upZ)
    local uLen = math.sqrt(ux * ux + uy * uy + uz * uz)
    if uLen > 0.0001 then
        ux, uy, uz = ux / uLen, uy / uLen, uz / uLen
    else
        ux, uy, uz = 0, 1, 0
    end

    -- Horizontal heading (forward XZ) and perpendicular lateral axis (left/right XZ)
    local fx, _, fz = localDirectionToWorld(vehicle.rootNode, 0, 0, 1)
    local fLen = math.sqrt(fx * fx + fz * fz)
    local hfx, hfz = 0, 1
    if fLen > 0.001 then
        hfx, hfz = fx / fLen, fz / fLen
    end
    local hrx, hrz = hfz, -hfx

    local latComp = ux * hrx + uz * hrz
    local lonComp = ux * hfx + uz * hfz
    local clampedUy = math.max(0.001, uy)

    local rawRollDeg = math.deg(math.atan2(math.abs(latComp), clampedUy))
    local rawPitchDeg = math.deg(math.atan2(math.abs(lonComp), clampedUy))
    local rawBodyTotalDeg = math.deg(math.acos(math.min(1.0, math.max(-1.0, uy))))

    -- Chassis tilt (detects 3D ramps/bridges in addition to terrain heightmap)
    local _, rootUpY, _ = localDirectionToWorld(vehicle.rootNode, 0, 1, 0)
    local rawRootDeg = math.deg(math.acos(math.min(1.0, math.max(-1.0, rootUpY))))

    -- True ground terrain slope independent of wheels/chassis leveling, combined with chassis ramp tilt
    local rawTerrainDeg = math.max(rawBodyTotalDeg, rawRootDeg)
    local terrainNode = g_terrainNode or (g_currentMission and g_currentMission.terrainRootNode)
    if terrainNode ~= nil and terrainNode ~= 0 and getTerrainHeightAtWorldPos ~= nil then
        local wx, _, wz = getWorldTranslation(vehicle.rootNode)
        local span = 2.0
        local hR = getTerrainHeightAtWorldPos(terrainNode, wx + hrx * span, 0, wz + hrz * span)
        local hL = getTerrainHeightAtWorldPos(terrainNode, wx - hrx * span, 0, wz - hrz * span)
        local hF = getTerrainHeightAtWorldPos(terrainNode, wx + hfx * span, 0, wz + hfz * span)
        local hB = getTerrainHeightAtWorldPos(terrainNode, wx - hfx * span, 0, wz - hfz * span)
        if type(hR) == "number" and type(hL) == "number" and type(hF) == "number" and type(hB) == "number" then
            local dLat = (hR - hL) * 0.25
            local dLon = (hF - hB) * 0.25
            local terrainHeightDeg = math.deg(math.atan(math.sqrt(dLat * dLat + dLon * dLon)))
            rawTerrainDeg = math.max(terrainHeightDeg, rawRootDeg)
        end
    end

    if not self._slopeInitialized then
        self.smoothedBodyRollDeg = rawRollDeg
        self.smoothedBodyPitchDeg = rawPitchDeg
        self.smoothedTerrainSlopeDeg = rawTerrainDeg
        self._slopeInitialized = true
    else
        local dtClamped = math.min(0.25, math.max(0.016, dtSec or 0.1))
        local blend = 1.0 - math.exp(-dtClamped / 1.8)
        self.smoothedBodyRollDeg = self.smoothedBodyRollDeg + (rawRollDeg - self.smoothedBodyRollDeg) * blend
        self.smoothedBodyPitchDeg = self.smoothedBodyPitchDeg + (rawPitchDeg - self.smoothedBodyPitchDeg) * blend
        self.smoothedTerrainSlopeDeg = self.smoothedTerrainSlopeDeg + (rawTerrainDeg - self.smoothedTerrainSlopeDeg) * blend
    end

    local rollExcess = math.max(0.0, self.smoothedBodyRollDeg - 4.0)
    local pitchExcess = math.max(0.0, self.smoothedBodyPitchDeg - 6.5) * 0.45
    local effectiveExcess = math.sqrt(rollExcess * rollExcess + pitchExcess * pitchExcess)

    if effectiveExcess > 0 then
        self.smoothedSlopeAngle = 4.0 + effectiveExcess
    else
        self.smoothedSlopeAngle = math.max(self.smoothedBodyRollDeg, self.smoothedBodyPitchDeg * 0.6)
    end

    local smoothedBodyTotal = math.sqrt(self.smoothedBodyRollDeg * self.smoothedBodyRollDeg + self.smoothedBodyPitchDeg * self.smoothedBodyPitchDeg)
    self.isSlopeLevelingActive = (self.smoothedTerrainSlopeDeg >= 4.0 and (self.smoothedTerrainSlopeDeg - smoothedBodyTotal) >= 2.0)

    return effectiveExcess, self.smoothedBodyRollDeg, self.smoothedBodyPitchDeg
end

function RHM_LoadCalculator:computeMoistureLossPct(vehicle, settingsLossOverride, settingsClogRiskOverride, contextOverride)
    local isForageMachine = (self.combineMemory and self.combineMemory.machineType == "forage")
    local activeMType = (vehicle and vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.machineType)
        or (self.combineMemory and self.combineMemory.machineType)
        or "grain"
    local isCottonMachine = (activeMType == "cotton")
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if isForageMachine or not settings or settings.enableMoisture == false then
        return 0
    end

    local rhmSpec = vehicle and vehicle.spec_rhm_Combine
    local rhmData = rhmSpec and rhmSpec.data
    local currentMoisture = (contextOverride and contextOverride.moisture ~= nil and contextOverride.moisture)
        or ((self.currentMoisture ~= nil and self.currentMoisture > 0.01) and self.currentMoisture or nil)
        or (rhmData and rhmData.moisture)
        or 0
    local mMode = (contextOverride and contextOverride.moistureMode)
        or (rhmData and rhmData.moistureMode)
        or self.currentMoistureMode
        or ((activeMType == "root") and "soil" or "grain")

    local outputFillType = (rhmSpec and rhmSpec.lastFillType) or (contextOverride and contextOverride.fillType) or nil
    local isPickup = (contextOverride and contextOverride.isPickup) or (rhmData and rhmData.isPickup)
    local moistureLimit = (contextOverride and contextOverride.moistureLimit)
        or (rhmData and rhmData.moistureLimit)
        or self.currentMoistureLimit
        or (RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit
            and RHM_MoistureAdapter.getCropMoistureLimit(self.currentCrop, outputFillType, activeMType, isPickup))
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

    local moistureMinDry = (contextOverride and contextOverride.moistureMinDry)
        or ((rhmData and rhmData.moistureMinDry ~= nil and rhmData.moistureMinDry > 0) and rhmData.moistureMinDry or nil)
        or ((self.currentMoistureMinDry ~= nil and self.currentMoistureMinDry > 0) and self.currentMoistureMinDry or nil)
        or 0
    local dryLossRate = (contextOverride and contextOverride.dryLossRate)
        or ((rhmData and rhmData.dryLossRate ~= nil and rhmData.dryLossRate > 0) and rhmData.dryLossRate or nil)
        or ((self.currentDryLossRate ~= nil and self.currentDryLossRate > 0) and self.currentDryLossRate or nil)
        or 0
    local soilFrost = (contextOverride and contextOverride.soilFrost)
        or ((rhmData and rhmData.soilFrost ~= nil and rhmData.soilFrost > 0) and rhmData.soilFrost or nil)
        or ((self.currentSoilFrost ~= nil and self.currentSoilFrost > 0) and self.currentSoilFrost or nil)
        or 0
    local soilTypeIdx = (contextOverride and contextOverride.soilTypeIdx)
        or ((rhmData and rhmData.soilTypeIdx ~= nil and rhmData.soilTypeIdx > 0) and rhmData.soilTypeIdx or nil)
        or ((self.currentSoilTypeIdx ~= nil and self.currentSoilTypeIdx > 0) and self.currentSoilTypeIdx or nil)
        or 0
    if (moistureMinDry <= 0 or dryLossRate <= 0) then
        local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
        if mSys and mSys.resolveCropProfile and self.currentCrop then
            local prof = mSys:resolveCropProfile(self.currentCrop, activeMType, isPickup)
            if prof then
                if moistureMinDry <= 0 then moistureMinDry = prof.minDry or 0.0 end
                if dryLossRate <= 0 then dryLossRate = prof.dryLossRate or 0.0 end
            end
        end
    end

    local clogRisk = (settingsClogRiskOverride ~= nil) and settingsClogRiskOverride or (self.settingsClogRisk or 0.0)
    local sLoss = (settingsLossOverride ~= nil) and settingsLossOverride or (self.settingsLoss or 0.0)
    local miscalibNorm = math.min(1.0, (clogRisk * 1.15) + (sLoss / 14.0))
    local wetCalibFactor = math.max(0.0, 1.0 - miscalibNorm)

    local moistureLoss = 0
    if mMode == "soil" then
        -- Subterranean root crops: mud bruising (> limit + 4%), dry hard clod breakage (< minDry), frost snapping
        local soilPct = (contextOverride and contextOverride.soilMoisturePct)
            or (rhmData and rhmData.soilMoisturePct)
            or self.currentSoilMoisturePct
            or currentMoisture
        local mudThreshold = moistureLimit + MOISTURE_YELLOW_SPAN
        if soilPct > mudThreshold then
            local mudExcess = soilPct - mudThreshold
            local cropUpper = (self.currentCrop and string.upper(self.currentCrop)) or ""
            local mudRate = (cropUpper:find("POTATO") ~= nil) and 0.14 or 0.09
            local effMudExcess = mudExcess * (1.0 - wetCalibFactor * 0.70)
            moistureLoss = math.min(1.5, effMudExcess * mudRate)
        end

        local drySoilLoss = 0.0
        if moistureMinDry > 0 and soilPct > 0.1 and soilPct < moistureMinDry then
            local clodFactor = (RHM_MoistureSystem and RHM_MoistureSystem.getSoilClodFactor and RHM_MoistureSystem.getSoilClodFactor(soilTypeIdx)) or 1.0
            local dryDef = moistureMinDry - soilPct
            drySoilLoss = math.min(2.2, dryDef * (dryLossRate > 0 and dryLossRate or 0.45) * clodFactor * (1.0 - wetCalibFactor * 0.45))
        end

        local frostLoss = 0.0
        if soilFrost >= 0.28 then
            local frostNorm = math.min(1.0, (soilFrost - 0.25) / 0.75)
            frostLoss = math.min(3.5, frostNorm * (1.2 + (dryLossRate > 0 and dryLossRate or 0.45) * 3.2))
        end

        moistureLoss = math.min(5.0, moistureLoss + drySoilLoss + frostLoss)
        if moistureLoss < 0.05 then
            moistureLoss = 0.0
        end
    else
        -- Grain & surface crops: 3-zone wet moisture loss model (skipped for cotton)
        if not isCottonMachine then
            if currentMoisture > moistureLimit then
                local excessMoisture = currentMoisture - moistureLimit
                local yellowExcess = math.min(MOISTURE_YELLOW_SPAN, excessMoisture)
                local redExcess = math.max(0.0, excessMoisture - MOISTURE_YELLOW_SPAN)
                local yellowLoss = yellowExcess * 0.35 * (1.0 - wetCalibFactor * 0.82)
                local redLoss = redExcess * 0.45 * (1.0 - wetCalibFactor * 0.55)
                moistureLoss = math.min(8.0, yellowLoss + redLoss)
                if moistureLoss < 0.05 then
                    moistureLoss = 0.0
                end
            end

            -- Extra wet weather penalty if actively raining on exposed grain / surface crops
            local weather = g_currentMission and g_currentMission.environment and g_currentMission.environment.weather
            local isRaining = (contextOverride and contextOverride.isRaining == true)
                or (weather and weather.getIsRaining
                    and (not RHM_MoistureSystem or not RHM_MoistureSystem.isNativeWeatherReady or RHM_MoistureSystem.isNativeWeatherReady(weather))
                    and weather:getIsRaining() == true)
            if isRaining then
                moistureLoss = math.min(10.0, moistureLoss + 1.8)
            end
        end

        -- Over-dry shatter (unrecoverable header loss) + cracking (mostly mitigated by Shift+K soft calibration)
        if moistureMinDry > 0 and currentMoisture > 0.1 and currentMoisture < moistureMinDry and dryLossRate > 0 then
            local dryDef = moistureMinDry - currentMoisture
            local rawDryLoss = dryDef * 0.75 * dryLossRate
            local shatterPart = rawDryLoss * 0.35
            local crackPart = rawDryLoss * 0.65 * (1.0 - wetCalibFactor * 0.78)
            local dryCap = isCottonMachine and 0.7 or 5.0
            local dryLoss = math.min(dryCap, shatterPart + crackPart)
            if dryLoss >= 0.05 then
                moistureLoss = math.min(10.0, moistureLoss + dryLoss)
            end
        end
    end

    return moistureLoss
end

function RHM_LoadCalculator:calculateTotalCropLoss(vehicle)
    -- EN: If crop loss simulation is disabled or Arcade loss mode, strictly 0% total loss
    -- UA: Якщо симуляцію втрат вимкнено або режим Аркада — строго 0% втрат
    if not g_realisticHarvestManager or not g_realisticHarvestManager.settings or not g_realisticHarvestManager.settings.enableCropLoss or g_realisticHarvestManager.settings.difficultyLoss == 1 then
        self.cropLoss = 0
        self.baseLoss = 0
        self.settingsAddedLoss = 0
        self.wearLoss = 0
        self.cutterWearLoss = 0
        self.combineWearLoss = 0
        self.totalWearLoss = 0
        self.slopeLoss = 0
        self.moistureLoss = 0
        return 0
    end

    -- EN: Cotton and forage harvesters never have crop loss — bypass all calculations.
    -- UA: Бавовняні та кормозбиральні комбайни не мають втрат врожаю — пропускаємо розрахунки.
    local mTypeLoss = self.combineMemory and self.combineMemory.machineType
    if mTypeLoss == "cotton" or mTypeLoss == "forage" then
        self.cropLoss = 0
        self.baseLoss = 0
        self.settingsAddedLoss = 0
        self.wearLoss = 0
        self.cutterWearLoss = 0
        self.combineWearLoss = 0
        self.totalWearLoss = 0
        self.slopeLoss = 0
        self.moistureLoss = 0
        self.lastClogLossPct = 0
        return 0
    end
    if self.combineMemory and self.combineMemory.currentCrop then
        self.currentCrop = self.combineMemory.currentCrop
    end
    self._lastSettingsCrop = self.currentCrop
    self:updateSettingsImpact()
    local wearLoss = 0
    if vehicle then
        wearLoss = self:calculateWearLoss(vehicle)
    else
        wearLoss = self.totalWearLoss or 0
    end

    -- EN: Zero live crop losses when no crop is actively flowing through the combine.
    --     (Predicted miscalibration loss stays visible inside the calibration terminal.)
    -- UA: Нульові живі втрати врожаю, коли через комбайн не проходить культура.
    --     (Прогноз втрат від розрегулювання залишається видимим у терміналі калібрування.)
    local speedKmh = (vehicle and vehicle.getLastSpeed and vehicle:getLastSpeed()) or 1.0
    local timeSinceCrop = (vehicle and vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine._rhmTimeSinceLastHarvest) or 0
    local hasActiveFlow = ((self.loadAccumulatedMass or 0) > 0.001)
        or ((self.rawAvgMass or 0) > 0.05)
        or ((self.tonPerHour or 0) > 0.15)
        or (timeSinceCrop < 2.0)
    if speedKmh < 0.4 or not hasActiveFlow then
        self.cropLoss = 0
        self.totalLoss = 0
        self.totalCropLoss = 0
        self.baseLoss = 0
        self.overloadLoss = 0
        self.settingsAddedLoss = 0
        self.wearLoss = 0
        self.cutterWearLoss = 0
        self.combineWearLoss = 0
        self.totalWearLoss = 0
        self.slopeLoss = 0
        self.moistureLoss = 0
        self.lastClogLossPct = 0
        return 0
    end

    local baseLoss = self:calculateCropLoss()
    local settingsAddedLoss = self.settingsLoss or 0

    -- 4. Slope Loss: 3D gyroscope tracks real threshing-body Roll (lateral) & Pitch (longitudinal),
    --    automatically rewarding hillside self-leveling and manual leveling systems.
    -- Damped with low-pass filter (tau = 1.8s) so terrain suspension bumps don't flicker the loss gauge
    local isForageMachine = (self.combineMemory and self.combineMemory.machineType == "forage")
    local slopeLoss = 0
    local isSlopeLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableSlopeLoss ~= false)
    if not isForageMachine and isSlopeLossEnabled and vehicle and vehicle.rootNode then
        local dtSec = math.min(0.2, (self.lastUpdateInterval or 300) / 1000.0)
        local effectiveExcess = self:updateSlopeTelemetry(vehicle, dtSec)
        if effectiveExcess > 0 then
            slopeLoss = math.min(5.0, effectiveExcess * 0.35)
        end
    else
        self.smoothedSlopeAngle = 0
        self.smoothedBodyRollDeg = 0
        self.smoothedBodyPitchDeg = 0
        self.smoothedTerrainSlopeDeg = 0
        self.isSlopeLevelingActive = false
        self._slopeInitialized = false
    end

    -- 5. Moisture & Dew Loss (3-zone progressive model synced across HUD, Tablet, and simulation)
    local moistureLoss = self:computeMoistureLossPct(vehicle)

    -- 6. Clogging Matting Loss: Partially choked concave and feeder wads (50%..99%) prevent grain
    -- from separating through the dense straw mat, adding up to +7.0% walker/rotor carry-over loss.
    local clogLoss = 0
    local clogSpec = vehicle and vehicle.spec_rhm_Combine
    local activeClogLevel = (clogSpec and ((clogSpec.cloggingSystem and clogSpec.cloggingSystem.clogLevel) or (clogSpec.data and clogSpec.data.clogLevel))) or 0
    if activeClogLevel > 50.0 then
        local lossMult = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings:getLossMultiplier()) or 1.0
        local clogNorm = math.min(1.0, (activeClogLevel - 50.0) / 45.0)
        clogLoss = (clogNorm ^ 1.15) * 7.0 * lossMult
    end

    self.lastClogLossPct = clogLoss
    local isRealisticLoss = (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.difficultyLoss == 3) == true
    local envLossMult = isRealisticLoss and 1.35 or 1.0
    if envLossMult ~= 1.0 then
        settingsAddedLoss = math.min(30.0, settingsAddedLoss * envLossMult)
        slopeLoss = math.min(6.75, slopeLoss * envLossMult)
        moistureLoss = math.min(13.5, moistureLoss * envLossMult)
    end

    self.baseLoss = baseLoss + clogLoss
    self.overloadLoss = self.baseLoss
    self.settingsAddedLoss = settingsAddedLoss
    self.wearLoss = wearLoss
    self.slopeLoss = slopeLoss
    self.moistureLoss = moistureLoss

    local totalLoss = self.baseLoss + settingsAddedLoss + wearLoss + slopeLoss + moistureLoss
    totalLoss = math.min(totalLoss, 50)
    self.totalLoss = totalLoss
    self.totalCropLoss = totalLoss
    self.cropLoss = totalLoss
    return totalLoss
end

---EN: Returns instantaneous breakdown of loss causes in percentage (zero hot-loop allocations)
---UA: Повертає моментальний розподіл причин втрат у відсотках (без алокацій)
function RHM_LoadCalculator:getLossBreakdown()
    self._lossBreakdown = self._lossBreakdown or {}
    local b = self._lossBreakdown
    b.speedPct = self.baseLoss or 0
    b.settingsPct = self.settingsAddedLoss or 0
    b.moisturePct = self.moistureLoss or 0
    b.wearPct = self.wearLoss or 0
    b.slopePct = self.slopeLoss or 0
    return b
end

---EN: Returns instantaneous processed metric tonnes per clock hour / UA: Перерахунок в тонни на годину
