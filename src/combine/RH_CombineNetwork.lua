-- EN: Multiplayer initial stream and incremental update stream synchronization for rhm_Combine.
--     Unifies the 37-field HUD telemetry payload across all write/read/skip paths while preserving
--     exact wire bit order for initial connect (6-field settings) and live updates (7-field settings).
-- UA: Мережева синхронізація початкового потоку та інкрементальних оновлень для rhm_Combine.
--     Уніфікує 37-польовий блок телеметрії HUD зі збереженням точного побітового порядку протоколу.

rhm_Combine = rhm_Combine or {}

local rhm_bitAND = RH_BitUtil.band

-- Pre-allocated reason key order (zero allocations in stream serialization loops)
local TRIP_REASON_KEYS = { "speed", "settings", "moisture", "wear", "slope" }

-- Writes the exact 37-field HUD telemetry block. When spec or data is nil, writes exact zero/255 defaults.
local function writeTelemetryPayload(streamId, spec, data)
    if not spec or not data then
        streamWriteFloat32(streamId, 0) -- load
        streamWriteFloat32(streamId, 0) -- cropLoss
        streamWriteFloat32(streamId, 0) -- tonPerHour
        streamWriteFloat32(streamId, 0) -- litersPerHour
        streamWriteFloat32(streamId, 0) -- hectaresPerHour
        streamWriteFloat32(streamId, 0) -- recommendedSpeed
        streamWriteFloat32(streamId, 0) -- yield
        streamWriteUInt8(streamId, 0)   -- overloadLevel
        streamWriteFloat32(streamId, 0) -- moisture
        streamWriteUInt8(streamId, 0)   -- weedRatio
        streamWriteFloat32(streamId, 0) -- effectiveHp
        streamWriteBool(streamId, false) -- isPickup
        streamWriteFloat32(streamId, 0) -- smoothedSlopeAngle
        streamWriteFloat32(streamId, 0) -- wearLoss
        streamWriteBool(streamId, false) -- isStrawChopperActive
        streamWriteFloat32(streamId, 0) -- lastValidYield
        streamWriteFloat32(streamId, 0) -- clogLevel
        streamWriteUInt8(streamId, 0)   -- clogState
        streamWriteUInt8(streamId, 0)   -- clogCause
        streamWriteBool(streamId, false) -- isClogReversing
        streamWriteFloat32(streamId, 0) -- tankMoisturePct
        streamWriteUInt16(streamId, 0)  -- powerBaseHp
        streamWriteUInt16(streamId, 0)  -- powerHeaderHp
        streamWriteUInt16(streamId, 0)  -- powerProcessHp
        streamWriteUInt16(streamId, 0)  -- chopperPowerHp
        streamWriteUInt16(streamId, 0)  -- powerSoilHp
        streamWriteInt16(streamId, 0)   -- bodyRollDeg * 10
        streamWriteInt16(streamId, 0)   -- bodyPitchDeg * 10
        streamWriteUInt8(streamId, 0)   -- tailingsRatio
        streamWriteUInt8(streamId, 0)   -- sepLossPct * 10
        streamWriteUInt8(streamId, 0)   -- clnLossPct * 10
        streamWriteUInt8(streamId, 0)   -- impurityPct * 10
        streamWriteUInt8(streamId, 0)   -- crackedPct * 10
        streamWriteUInt8(streamId, 255) -- tankImpurityPct * 10 (255=nil)
        streamWriteUInt8(streamId, 255) -- tankCrackedPct * 10 (255=nil)
        streamWriteUInt8(streamId, 0)   -- grainGrade
        streamWriteUInt16(streamId, 0)  -- fuelUsageLh * 10
        return
    end

    local lc = spec.loadCalculator
    streamWriteFloat32(streamId, data.load or 0)
    streamWriteFloat32(streamId, data.cropLoss or 0)
    streamWriteFloat32(streamId, data.tonPerHour or 0)
    streamWriteFloat32(streamId, data.litersPerHour or 0)
    streamWriteFloat32(streamId, data.hectaresPerHour or 0)
    streamWriteFloat32(streamId, data.recommendedSpeed or 0)
    streamWriteFloat32(streamId, data.yield or 0)
    streamWriteUInt8(streamId, data.overloadLevel or 0)
    streamWriteFloat32(streamId, data.moisture or 0)
    streamWriteUInt8(streamId, math.floor(math.min(100, math.max(0, (data.weedRatio or 0) * 100)) + 0.5))
    local effHp = (data.effectiveHp and data.effectiveHp > 0 and data.effectiveHp)
        or (lc and lc.lastEffectiveHp) or 0
    streamWriteFloat32(streamId, effHp)
    streamWriteBool(streamId, data.isPickup == true)
    streamWriteFloat32(streamId, (lc and lc.smoothedSlopeAngle) or 0)
    streamWriteFloat32(streamId, (lc and lc.wearLoss) or 0)
    streamWriteBool(streamId, lc and lc.isStrawChopperActive == true or false)
    streamWriteFloat32(streamId, (lc and lc.lastValidYield) or 0)
    streamWriteFloat32(streamId, data.clogLevel or 0)
    streamWriteUInt8(streamId, data.clogState or 0)
    streamWriteUInt8(streamId, data.clogCause or 0)
    streamWriteBool(streamId, data.isClogReversing == true)
    streamWriteFloat32(streamId, spec.tankMoisturePct or 0)
    local pBase = (lc and lc.lastPowerBase) or data.powerBaseHp or 0
    local pHdr = (lc and lc.lastPowerHeader) or data.powerHeaderHp or 0
    local pProc = (lc and lc.lastPowerProcess) or data.powerProcessHp or 0
    local pChop = (lc and lc.lastPowerChopper) or data.chopperPowerHp or 0
    local pSoil = (lc and lc.lastPowerSoil) or data.powerSoilHp or 0
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, pBase)) + 0.5))
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, pHdr)) + 0.5))
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, pProc)) + 0.5))
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, pChop)) + 0.5))
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, pSoil)) + 0.5))
    local bRoll = (lc and lc.smoothedBodyRollDeg) or data.bodyRollDeg or 0
    local bPitch = (lc and lc.smoothedBodyPitchDeg) or data.bodyPitchDeg or 0
    streamWriteInt16(streamId, math.floor(math.max(-3276, math.min(3276, bRoll)) * 10 + 0.5))
    streamWriteInt16(streamId, math.floor(math.max(-3276, math.min(3276, bPitch)) * 10 + 0.5))
    streamWriteUInt8(streamId, math.floor(math.max(0, math.min(100, data.tailingsRatio or 0)) + 0.5))
    streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, (data.sepLossPct or 0) * 10)) + 0.5))
    streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, (data.clnLossPct or 0) * 10)) + 0.5))
    streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, (data.impurityPct or 0) * 10)) + 0.5))
    streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, (data.crackedPct or 0) * 10)) + 0.5))
    local tImp = (spec.tankImpurityPct ~= nil) and math.floor(math.max(0, math.min(250, spec.tankImpurityPct * 10)) + 0.5) or 255
    local tCrk = (spec.tankCrackedPct ~= nil) and math.floor(math.max(0, math.min(250, spec.tankCrackedPct * 10)) + 0.5) or 255
    streamWriteUInt8(streamId, tImp)
    streamWriteUInt8(streamId, tCrk)
    streamWriteUInt8(streamId, math.max(0, math.min(4, data.grainGrade or 0)))
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(6553.5, data.fuelUsageLh or 0)) * 10 + 0.5))
end

-- Reads and discards the exact 37-field HUD telemetry block.
local function skipTelemetryPayload(streamId)
    for _ = 1, 7 do streamReadFloat32(streamId) end -- load..yield
    streamReadUInt8(streamId)                        -- overloadLevel
    streamReadFloat32(streamId)                      -- moisture
    streamReadUInt8(streamId)                        -- weedRatio
    streamReadFloat32(streamId)                      -- effectiveHp
    streamReadBool(streamId)                         -- isPickup
    streamReadFloat32(streamId)                      -- slopeAngle
    streamReadFloat32(streamId)                      -- wearLoss
    streamReadBool(streamId)                         -- isStrawChopperActive
    streamReadFloat32(streamId)                      -- lastValidYield
    streamReadFloat32(streamId)                      -- clogLevel
    streamReadUInt8(streamId)                        -- clogState
    streamReadUInt8(streamId)                        -- clogCause
    streamReadBool(streamId)                         -- isClogReversing
    streamReadFloat32(streamId)                      -- tankMoisturePct
    for _ = 1, 5 do streamReadUInt16(streamId) end   -- powerBase/Header/Process/Chopper/Soil
    for _ = 1, 2 do streamReadInt16(streamId) end    -- bodyRoll/bodyPitch
    for _ = 1, 8 do streamReadUInt8(streamId) end    -- tailings/sep/cln/imp/crk/tankImp/tankCrk/grade
    streamReadUInt16(streamId)                       -- fuelUsageLh * 10
end

-- Reads the exact 37-field HUD telemetry block into spec.data and mirrors onto loadCalculator/cloggingSystem.
local function readTelemetryPayload(streamId, spec)
    local data = spec.data
    if not data then
        data = {}
        spec.data = data
    end
    data.load = streamReadFloat32(streamId) or 0
    data.cropLoss = streamReadFloat32(streamId) or 0
    data.tonPerHour = streamReadFloat32(streamId) or 0
    data.litersPerHour = streamReadFloat32(streamId) or 0
    data.hectaresPerHour = streamReadFloat32(streamId) or 0
    data.recommendedSpeed = streamReadFloat32(streamId) or 0
    data.yield = streamReadFloat32(streamId) or 0
    data.overloadLevel = streamReadUInt8(streamId) or 0
    data.moisture = streamReadFloat32(streamId) or 0
    data.weedRatio = (streamReadUInt8(streamId) or 0) / 100.0
    data.effectiveHp = streamReadFloat32(streamId) or 0
    data.isPickup = streamReadBool(streamId) == true
    data.slopeAngle = streamReadFloat32(streamId) or 0
    data.wearLoss = streamReadFloat32(streamId) or 0
    data.isStrawChopperActive = streamReadBool(streamId) == true
    data.lastValidYield = streamReadFloat32(streamId) or 0
    data.clogLevel = streamReadFloat32(streamId) or 0
    data.clogState = streamReadUInt8(streamId) or 0
    data.clogCause = streamReadUInt8(streamId) or 0
    data.isClogReversing = streamReadBool(streamId) == true
    local tankM = streamReadFloat32(streamId)
    spec.tankMoisturePct = (tankM ~= nil and tankM > 0.1) and tankM or nil
    data.powerBaseHp = streamReadUInt16(streamId) or 0
    data.powerHeaderHp = streamReadUInt16(streamId) or 0
    data.powerProcessHp = streamReadUInt16(streamId) or 0
    data.chopperPowerHp = streamReadUInt16(streamId) or 0
    data.powerSoilHp = streamReadUInt16(streamId) or 0
    data.bodyRollDeg = (streamReadInt16(streamId) or 0) * 0.1
    data.bodyPitchDeg = (streamReadInt16(streamId) or 0) * 0.1
    data.tailingsRatio = streamReadUInt8(streamId) or 0
    data.sepLossPct = (streamReadUInt8(streamId) or 0) * 0.1
    data.clnLossPct = (streamReadUInt8(streamId) or 0) * 0.1
    data.impurityPct = (streamReadUInt8(streamId) or 0) * 0.1
    data.crackedPct = (streamReadUInt8(streamId) or 0) * 0.1
    local tankImp = streamReadUInt8(streamId)
    local tankCrk = streamReadUInt8(streamId)
    spec.tankImpurityPct = (tankImp ~= nil and tankImp < 255) and (tankImp * 0.1) or nil
    spec.tankCrackedPct = (tankCrk ~= nil and tankCrk < 255) and (tankCrk * 0.1) or nil
    data.grainGrade = streamReadUInt8(streamId) or 0
    data.fuelUsageLh = (streamReadUInt16(streamId) or 0) * 0.1

    local mt = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
    local qmOn = (g_realisticHarvestManager == nil or g_realisticHarvestManager.settings == nil
        or (g_realisticHarvestManager.settings.grainQualityMode or 3) > 1)
    data.hasQualitySupport = qmOn and (data.grainGrade > 0 or mt == "grain" or mt == "root" or mt == "grape" or mt == "olive")

    if spec.loadCalculator and (data.lastValidYield or 0) > 0.1 then
        spec.loadCalculator.lastValidYield = data.lastValidYield
    end
    if spec.cloggingSystem then
        spec.cloggingSystem.clogLevel = data.clogLevel
        spec.cloggingSystem.clogState = data.clogState
        spec.cloggingSystem.clogCause = data.clogCause
        spec.cloggingSystem.isPlayerReversing = (data.isClogReversing == true)
    end
end

---Початкова синхронізація: Сервер пише дані коли клієнт підключається
function rhm_Combine:onWriteStream(streamId, connection)
    local spec = self.spec_rhm_Combine
    if spec and connection ~= nil then
        if spec._sentDataRevByConn then spec._sentDataRevByConn[connection] = spec._dataRev or 0 end
        if spec._sentSettingsRevByConn then spec._sentSettingsRevByConn[connection] = spec._settingsRev or 0 end
    end
    streamWriteString(streamId, spec and RHM_HarvestTracker.getMachineKey(self) or "")
    if not spec or not spec.data then
        writeTelemetryPayload(streamId, nil, nil)
        -- RHM_CombineMemory: write defaults (initial connect uses 6 UInt8s without concave)
        streamWriteUInt8(streamId, 50)   -- fan
        streamWriteUInt8(streamId, 50)   -- rotor
        streamWriteUInt8(streamId, 50)   -- upperSieve
        streamWriteUInt8(streamId, 50)   -- lowerSieve
        streamWriteUInt8(streamId, 50)   -- feeder
        streamWriteUInt8(streamId, 90)   -- targetEngineLoad
        streamWriteString(streamId, "")  -- currentCrop (empty = nil)
        streamWriteBool(streamId, false) -- crop calibration
        streamWriteBool(streamId, false) -- playerAutoTrim
        streamWriteBool(streamId, false) -- antiSlugEnabled
        streamWriteUInt8(streamId, 1)    -- harvestStrategy
        streamWriteBool(streamId, false) -- hasTrip
        return
    end

    -- HUD data (37 fields)
    writeTelemetryPayload(streamId, spec, spec.data)

    -- RHM_CombineMemory settings (initial connect: 6 UInt8s without concave)
    local mem = spec.combineMemory
    if mem then
        streamWriteUInt8(streamId, mem.currentSettings.fan or 50)
        streamWriteUInt8(streamId, mem.currentSettings.rotor or 50)
        streamWriteUInt8(streamId, mem.currentSettings.upperSieve or 50)
        streamWriteUInt8(streamId, mem.currentSettings.lowerSieve or 50)
        streamWriteUInt8(streamId, mem.currentSettings.feeder or 50)
        streamWriteUInt8(streamId, mem.currentSettings.targetEngineLoad or 90)
        streamWriteString(streamId, mem.currentCrop or "")
        streamWriteBool(streamId, mem.calibratedCrops and mem.currentCrop and mem.calibratedCrops[mem.currentCrop] == true or false)
        streamWriteBool(streamId, mem.playerAutoTrim == true)
        streamWriteBool(streamId, mem.antiSlugEnabled == true)
        streamWriteUInt8(streamId, math.max(1, math.min(3, mem.harvestStrategy or 1)))
    else
        streamWriteUInt8(streamId, 50)
        streamWriteUInt8(streamId, 50)
        streamWriteUInt8(streamId, 50)
        streamWriteUInt8(streamId, 50)
        streamWriteUInt8(streamId, 50)
        streamWriteUInt8(streamId, 90)
        streamWriteString(streamId, "")
        streamWriteBool(streamId, false)
        streamWriteBool(streamId, false)
        streamWriteBool(streamId, false)
        streamWriteUInt8(streamId, 1)
    end

    -- spec.trip (sync active vehicle trip odometer to connecting client)
    local trip = spec.trip
    if trip then
        streamWriteBool(streamId, true)
        streamWriteInt32(streamId, trip.fieldId or 0)
        streamWriteString(streamId, trip.cropName or "")
        streamWriteInt32(streamId, trip.fillTypeIndex or 0)
        streamWriteFloat32(streamId, trip.harvestedAreaHa or 0)
        streamWriteFloat32(streamId, trip.harvestedLiters or 0)
        streamWriteFloat32(streamId, trip.harvestedMassKg or 0)
        streamWriteFloat32(streamId, trip.lostLiters or 0)
        streamWriteFloat32(streamId, trip.lossMoney or 0)
        streamWriteFloat32(streamId, trip.fuelUsedL or 0)
        streamWriteFloat32(streamId, trip.sessionDuration or 0)
        streamWriteString(streamId, trip.efficiencyRank or "A")
        streamWriteBool(streamId, trip.isActive == true)
        streamWriteBool(streamId, trip.isContract == true)
        streamWriteFloat32(streamId, trip.avgSpeedSum or 0)
        streamWriteInt32(streamId, trip.avgSpeedCount or 0)
        streamWriteFloat32(streamId, trip.avgLoadSum or 0)
        streamWriteInt32(streamId, trip.avgLoadCount or 0)
        local reasons = trip.reasons or {}
        for _, reason in ipairs(TRIP_REASON_KEYS) do
            streamWriteFloat32(streamId, reasons[reason] or 0)
        end
    else
        streamWriteBool(streamId, false)
    end
end

---Початкова синхронізація: Клієнт читає дані при підключенні
function rhm_Combine:onReadStream(streamId, connection)
    local spec = self.spec_rhm_Combine
    local machineId = streamReadString(streamId)
    if spec and machineId ~= nil and machineId ~= "" then spec.machineId = machineId end
    if not spec or spec.isRhmCombine == false then
        skipTelemetryPayload(streamId)
        -- RHM_CombineMemory defaults (skip 6 UInt8s without concave)
        for _ = 1, 6 do streamReadUInt8(streamId) end
        streamReadString(streamId)
        streamReadBool(streamId)
        streamReadBool(streamId) -- playerAutoTrim
        streamReadBool(streamId) -- antiSlugEnabled
        streamReadUInt8(streamId) -- harvestStrategy
        if streamReadBool(streamId) then
            streamReadInt32(streamId)
            streamReadString(streamId)
            streamReadInt32(streamId)
            for _ = 1, 7 do streamReadFloat32(streamId) end
            streamReadString(streamId)
            streamReadBool(streamId)
            streamReadBool(streamId)
            streamReadFloat32(streamId)
            streamReadInt32(streamId)
            streamReadFloat32(streamId)
            streamReadInt32(streamId)
            for _ = 1, 5 do streamReadFloat32(streamId) end
        end
        return
    end

    -- HUD data (37 fields)
    readTelemetryPayload(streamId, spec)
    rhm_Combine.notifyBlockedState(self, spec)

    -- RHM_CombineMemory settings (initial connect: 6 UInt8s without concave)
    local fan = streamReadUInt8(streamId) or 50
    local rotor = streamReadUInt8(streamId) or 50
    local upperSieve = streamReadUInt8(streamId) or 50
    local lowerSieve = streamReadUInt8(streamId) or 50
    local feeder = streamReadUInt8(streamId) or 50
    local targetEngineLoad = streamReadUInt8(streamId) or 90
    local currentCrop = streamReadString(streamId)
    local cropCalibrated = streamReadBool(streamId) == true
    local initAutoTrim = streamReadBool(streamId) == true
    local initAntiSlug = streamReadBool(streamId) == true
    local initStrategy = math.max(1, math.min(3, streamReadUInt8(streamId) or 1))

    if machineId == nil or currentCrop == nil then
        local vName = (self.getFullName and self:getFullName()) or tostring(self.configFileName or "unknown")
        Logging.warning("RHM: Network stream mismatch detected while syncing '%s' (another mod or 32-dirtyFlag limit shifted the packet).", tostring(vName))
    end

    if spec.combineMemory then
        spec.combineMemory.currentSettings.fan = fan
        spec.combineMemory.currentSettings.rotor = rotor
        spec.combineMemory.currentSettings.upperSieve = upperSieve
        spec.combineMemory.currentSettings.lowerSieve = lowerSieve
        spec.combineMemory.currentSettings.feeder = feeder
        spec.combineMemory.currentSettings.concave = feeder
        spec.combineMemory.currentSettings.targetEngineLoad = targetEngineLoad or 90
        spec.combineMemory.currentCrop = (currentCrop ~= nil and currentCrop ~= "" and currentCrop) or nil
        if spec.loadCalculator then
            spec.loadCalculator.currentCrop = spec.combineMemory.currentCrop
        end
        spec.combineMemory.isCalibrated = cropCalibrated
        spec.combineMemory.playerAutoTrim = initAutoTrim
        spec.combineMemory.antiSlugEnabled = initAntiSlug
        spec.combineMemory.harvestStrategy = initStrategy
        spec.combineMemory.calibratedCrops = spec.combineMemory.calibratedCrops or {}
        if currentCrop ~= nil and currentCrop ~= "" then
            spec.combineMemory.calibratedCrops[currentCrop] = cropCalibrated or nil
        end
    end

    -- spec.trip initial connect sync
    if streamReadBool(streamId) then
        local trip = {
            fieldId          = streamReadInt32(streamId) or 0,
            cropName         = streamReadString(streamId) or "--",
            fillTypeIndex    = streamReadInt32(streamId) or 0,
            harvestedAreaHa  = streamReadFloat32(streamId) or 0,
            harvestedLiters  = streamReadFloat32(streamId) or 0,
            harvestedMassKg  = streamReadFloat32(streamId) or 0,
            lostLiters       = streamReadFloat32(streamId) or 0,
            lossMoney        = streamReadFloat32(streamId) or 0,
            fuelUsedL        = streamReadFloat32(streamId) or 0,
            sessionDuration  = streamReadFloat32(streamId) or 0,
            efficiencyRank   = streamReadString(streamId) or "A",
            isActive         = streamReadBool(streamId) == true,
            isContract       = streamReadBool(streamId) == true,
            avgSpeedSum      = streamReadFloat32(streamId) or 0,
            avgSpeedCount    = streamReadInt32(streamId) or 0,
            avgLoadSum       = streamReadFloat32(streamId) or 0,
            avgLoadCount     = streamReadInt32(streamId) or 0,
        }
        trip.reasons = {}
        for _, reason in ipairs(TRIP_REASON_KEYS) do
            trip.reasons[reason] = streamReadFloat32(streamId) or 0
        end
        spec.trip = trip

        local farmId = self:getOwnerFarmId()
        local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
        if tracker and farmId and farmId ~= 0 then
            local farmData = tracker:getFarmData(farmId)
            if farmData then
                farmData.combineTrips = farmData.combineTrips or {}
                local machineKey = RHM_HarvestTracker.getMachineKey(self)
                if machineKey then
                    farmData.combineTrips[machineKey] = trip
                end
            end
        end
    end

    rhm_Combine.refreshMoistureTelemetry(self, spec, nil, false, true)
    rhm_Combine.syncDashboardBridge(self, spec)
end

---Постійна синхронізація: Клієнт читає оновлення від сервера
function rhm_Combine:onReadUpdateStream(streamId, timestamp, connection)
    if not connection:getIsServer() then
        return
    end

    local spec = self.spec_rhm_Combine
    local _perfDiag = RHM_DiagnosticTool
    local _perfT0 = (_perfDiag and _perfDiag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil

    -- Читаємо прапорці оновлення завжди (навіть при not spec, щоб не зсунути потік на 2 біти)
    local hasDataUpdate = streamReadBool(streamId)
    local hasSettingsUpdate = streamReadBool(streamId)

    if not spec or spec.isRhmCombine == false then
        if hasDataUpdate then
            skipTelemetryPayload(streamId)
            if streamReadBool(streamId) then
                for _ = 1, 4 do streamReadFloat32(streamId) end
                streamReadInt32(streamId)
                for _ = 1, 9 do streamReadFloat32(streamId) end
            end
        end
        if hasSettingsUpdate then
            for _ = 1, 7 do streamReadUInt8(streamId) end
            streamReadString(streamId)
            streamReadBool(streamId)
            streamReadBool(streamId)
            streamReadBool(streamId)
            streamReadUInt8(streamId)
        end
        return
    end

    if hasDataUpdate then
        local prevClogState = (spec.data and spec.data.clogState) or 0
        readTelemetryPayload(streamId, spec)
        if spec.data.clogState == 3 and prevClogState ~= 3 then
            local carrierToStop = rhm_Combine.getMotorizedCarrier(self) or self.rootVehicle or self
            if carrierToStop then
                if carrierToStop.setCruiseControlState ~= nil and Drivable ~= nil then
                    carrierToStop:setCruiseControlState(Drivable.CRUISECONTROL_STATE_OFF, true)
                end
                if carrierToStop.brakeToStop ~= nil then
                    carrierToStop:brakeToStop()
                end
            end
        end
        rhm_Combine.notifyBlockedState(self, spec)

        -- Active machine trip odometer (compact 14-field update block)
        if streamReadBool(streamId) then
            spec.trip = spec.trip or {}
            spec.trip.harvestedAreaHa = streamReadFloat32(streamId) or 0
            spec.trip.harvestedLiters = streamReadFloat32(streamId) or 0
            spec.trip.harvestedMassKg = streamReadFloat32(streamId) or 0
            spec.trip.sessionDuration = streamReadFloat32(streamId) or 0
            spec.trip.fieldId = streamReadInt32(streamId) or 0
            spec.trip.lostLiters = streamReadFloat32(streamId) or 0
            spec.trip.fuelUsedL = streamReadFloat32(streamId) or 0
            local avgSpd = streamReadFloat32(streamId) or 0
            local avgLd = streamReadFloat32(streamId) or 0
            spec.trip.avgSpeedSum = avgSpd
            spec.trip.avgSpeedCount = 1
            spec.trip.avgLoadSum = avgLd
            spec.trip.avgLoadCount = 1
            spec.trip.reasons = spec.trip.reasons or {}
            spec.trip.reasons.speed = streamReadFloat32(streamId) or 0
            spec.trip.reasons.settings = streamReadFloat32(streamId) or 0
            spec.trip.reasons.moisture = streamReadFloat32(streamId) or 0
            spec.trip.reasons.wear = streamReadFloat32(streamId) or 0
            spec.trip.reasons.slope = streamReadFloat32(streamId) or 0
        end
    end

    if hasSettingsUpdate then
        -- RHM_CombineMemory settings (update stream: 7 UInt8s including concave)
        local fan = streamReadUInt8(streamId) or 50
        local rotor = streamReadUInt8(streamId) or 50
        local upperSieve = streamReadUInt8(streamId) or 50
        local lowerSieve = streamReadUInt8(streamId) or 50
        local feeder = streamReadUInt8(streamId) or 50
        local concave = streamReadUInt8(streamId) or 50
        local targetEngineLoad = streamReadUInt8(streamId) or 90
        local currentCrop = streamReadString(streamId)
        local cropCalibrated = streamReadBool(streamId) == true
        local updAutoTrim = streamReadBool(streamId) == true
        local updAntiSlug = streamReadBool(streamId) == true
        local updStrategy = math.max(1, math.min(3, streamReadUInt8(streamId) or 1))

        if spec.combineMemory then
            spec.combineMemory.currentSettings.fan = fan
            spec.combineMemory.currentSettings.rotor = rotor
            spec.combineMemory.currentSettings.upperSieve = upperSieve
            spec.combineMemory.currentSettings.lowerSieve = lowerSieve
            spec.combineMemory.currentSettings.feeder = feeder
            spec.combineMemory.currentSettings.concave = concave
            spec.combineMemory.currentSettings.targetEngineLoad = targetEngineLoad or 90
            spec.combineMemory.currentCrop = (currentCrop ~= nil and currentCrop ~= "" and currentCrop) or nil
            if spec.loadCalculator then
                spec.loadCalculator.currentCrop = spec.combineMemory.currentCrop
            end
            spec.combineMemory.isCalibrated = cropCalibrated
            spec.combineMemory.playerAutoTrim = updAutoTrim
            spec.combineMemory.antiSlugEnabled = updAntiSlug
            spec.combineMemory.harvestStrategy = updStrategy
            spec.combineMemory.calibratedCrops = spec.combineMemory.calibratedCrops or {}
            if currentCrop ~= nil and currentCrop ~= "" then
                spec.combineMemory.calibratedCrops[currentCrop] = cropCalibrated or nil
            end
        end
    end

    if hasDataUpdate or hasSettingsUpdate then
        local nowMs = g_time or 0
        if (nowMs - (spec._clientMoistureTimer or 0)) >= 1200 or spec.data == nil or spec.data.moistureMode == nil then
            spec._clientMoistureTimer = nowMs
            rhm_Combine.refreshMoistureTelemetry(self, spec, nil, false, true)
        end
        rhm_Combine.syncDashboardBridge(self, spec)
        if _perfT0 ~= nil then
            _perfDiag.perfCount("netReadPkts", 1)
            _perfDiag.perfSample("netRead", (getTimeSec() - _perfT0) * 1000.0)
        end
    end
end

---Постійна синхронізація: Сервер пише оновлення до клієнта
function rhm_Combine:onWriteUpdateStream(streamId, connection, dirtyMask)
    if connection:getIsServer() then
        return
    end

    local spec = self.spec_rhm_Combine
    if not spec then
        streamWriteBool(streamId, false)
        streamWriteBool(streamId, false)
        return
    end
    local _perfDiag = RHM_DiagnosticTool
    local _perfT0 = (_perfDiag and _perfDiag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil

    -- Перевіряємо чи є зміни (GIANTS Engine 10: single shared dirtyFlag + revision tracking)
    local isOurFlagDirty = false
    if type(spec.dirtyFlag) == "number" and spec.dirtyFlag > 0 and spec.dirtyFlag <= 2147483648 then
        isOurFlagDirty = rhm_bitAND(dirtyMask, spec.dirtyFlag) ~= 0
    end

    local hasDataUpdate = false
    local hasSettingsUpdate = false
    if isOurFlagDirty then
        local dataRev = spec._dataRev or 0
        local settingsRev = spec._settingsRev or 0
        local sentDataRev = (spec._sentDataRevByConn and connection ~= nil and spec._sentDataRevByConn[connection]) or -1
        local sentSettingsRev = (spec._sentSettingsRevByConn and connection ~= nil and spec._sentSettingsRevByConn[connection]) or -1
        hasDataUpdate = (dataRev > 0 and sentDataRev ~= dataRev)
        hasSettingsUpdate = (settingsRev > 0 and sentSettingsRev ~= settingsRev)
        if not hasDataUpdate and not hasSettingsUpdate then
            hasDataUpdate = true
        end
        if hasDataUpdate and spec._sentDataRevByConn and connection ~= nil then
            spec._sentDataRevByConn[connection] = dataRev
        end
        if hasSettingsUpdate and spec._sentSettingsRevByConn and connection ~= nil then
            spec._sentSettingsRevByConn[connection] = settingsRev
        end
    end

    streamWriteBool(streamId, hasDataUpdate)
    streamWriteBool(streamId, hasSettingsUpdate)

    if hasDataUpdate then
        writeTelemetryPayload(streamId, spec, spec.data)

        -- Active machine trip odometer (compact 14-field update block)
        local trip = spec.trip
        local hasTrip = (trip ~= nil)
        streamWriteBool(streamId, hasTrip)
        if hasTrip then
            streamWriteFloat32(streamId, trip.harvestedAreaHa or 0)
            streamWriteFloat32(streamId, trip.harvestedLiters or 0)
            streamWriteFloat32(streamId, trip.harvestedMassKg or 0)
            streamWriteFloat32(streamId, trip.sessionDuration or 0)
            streamWriteInt32(streamId, trip.fieldId or 0)
            streamWriteFloat32(streamId, trip.lostLiters or 0)
            streamWriteFloat32(streamId, trip.fuelUsedL or 0)
            local avgSpd = (trip.avgSpeedCount and trip.avgSpeedCount > 0) and (trip.avgSpeedSum / trip.avgSpeedCount) or 0
            local avgLd = (trip.avgLoadCount and trip.avgLoadCount > 0) and (trip.avgLoadSum / trip.avgLoadCount) or 0
            streamWriteFloat32(streamId, avgSpd)
            streamWriteFloat32(streamId, avgLd)
            local reasons = trip.reasons
            streamWriteFloat32(streamId, (reasons and reasons.speed) or 0)
            streamWriteFloat32(streamId, (reasons and reasons.settings) or 0)
            streamWriteFloat32(streamId, (reasons and reasons.moisture) or 0)
            streamWriteFloat32(streamId, (reasons and reasons.wear) or 0)
            streamWriteFloat32(streamId, (reasons and reasons.slope) or 0)
        end
    end

    if hasSettingsUpdate then
        -- RHM_CombineMemory settings (update stream: 7 UInt8s including concave)
        local mem = spec.combineMemory
        if mem then
            streamWriteUInt8(streamId, mem.currentSettings.fan or 50)
            streamWriteUInt8(streamId, mem.currentSettings.rotor or 50)
            streamWriteUInt8(streamId, mem.currentSettings.upperSieve or 50)
            streamWriteUInt8(streamId, mem.currentSettings.lowerSieve or 50)
            streamWriteUInt8(streamId, mem.currentSettings.feeder or 50)
            streamWriteUInt8(streamId, mem.currentSettings.concave or mem.currentSettings.feeder or 50)
            streamWriteUInt8(streamId, mem.currentSettings.targetEngineLoad or 90)
            streamWriteString(streamId, mem.currentCrop or "")
            streamWriteBool(streamId, mem.calibratedCrops and mem.currentCrop and mem.calibratedCrops[mem.currentCrop] == true or false)
            streamWriteBool(streamId, mem.playerAutoTrim == true)
            streamWriteBool(streamId, mem.antiSlugEnabled == true)
            streamWriteUInt8(streamId, math.max(1, math.min(3, mem.harvestStrategy or 1)))
        else
            streamWriteUInt8(streamId, 50)
            streamWriteUInt8(streamId, 50)
            streamWriteUInt8(streamId, 50)
            streamWriteUInt8(streamId, 50)
            streamWriteUInt8(streamId, 50)
            streamWriteUInt8(streamId, 50)
            streamWriteUInt8(streamId, 90)
            streamWriteString(streamId, "")
            streamWriteBool(streamId, false)
            streamWriteBool(streamId, false)
            streamWriteBool(streamId, false)
            streamWriteUInt8(streamId, 1)
        end
    end

    if _perfT0 ~= nil and (hasDataUpdate or hasSettingsUpdate) then
        _perfDiag.perfCount("netWritePkts", 1)
        _perfDiag.perfSample("netWrite", (getTimeSec() - _perfT0) * 1000.0)
    end
end
