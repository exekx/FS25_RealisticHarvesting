-- EN: Dashboard bridge, idle clogging updates, fuel telemetry, and dirty-flag sync helpers for rhm_Combine.
-- UA: Міст панелі приладів, простій забиття, телеметрія палива та хелпери dirty-flag для rhm_Combine.

rhm_Combine = rhm_Combine or {}

---EN: Registers native "rhm.*" GIANTS Engine DashboardValueTypes for in-cab 3D monitors and gauges.
---UA: Реєструє нативні типи приладів "rhm.*" для 3D-дисплеїв та індикаторів у кабіні комбайна.
function rhm_Combine:onRegisterDashboardValueTypes()
    if RHM_DashboardBridge and RHM_DashboardBridge.registerValueTypes then
        RHM_DashboardBridge.registerValueTypes(self)
    end
end

---EN: Synchronizes cached cab dashboard bridge fields from replicated RHM telemetry and settings (zero allocations).
---UA: Оновлює кешовані поля містка телеметрії кабінних приладів з даних RHM та налаштувань (без алокацій).
function rhm_Combine.syncDashboardBridge(vehicle, spec, force)
    if vehicle == nil or not vehicle.isClient then
        return
    end
    if not force and not rhm_Combine.isLocalPlayerEntered(vehicle) then
        return
    end
    if RHM_DiagnosticTool and RHM_DiagnosticTool.isPerfEnabled == true then
        RHM_DiagnosticTool.perfCount("dblSync", 1)
    end
    if RHM_DashboardBridge and RHM_DashboardBridge.sync then
        RHM_DashboardBridge.sync(vehicle, spec)
    end
end

---EN: Updates clogging physics while the combine is turned off, reversing, or headlands-disengaged.
---UA: Оновлює фізику забивання коли комбайн вимкнений, рухається назад або підняв жатку на розвороті.
function rhm_Combine.updateIdleClogging(vehicle, spec, dt, isTurnedOn)
    if spec == nil or spec.cloggingSystem == nil then
        return
    end
    local sys = spec.cloggingSystem
    if sys.clogLevel > 0 or sys.clogState > 0 or sys.isPlayerReversing or (sys.reingestCooldownTimer or 0) > 0 then
        local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
        local cloggingMode = (settings and settings.cloggingMode) or 2
        local clogSensitivity = (settings and settings.clogSensitivity) or 2
        local clogFactors = (settings and settings.clogFactors) or 2
        local mType = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
        local tType = spec.threshingType or "grain"
        local isAi = rhm_Combine.isAiWorkerActive(vehicle)
        local spd = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or 0
        local isHeaderTurnedOn = (isTurnedOn == true) and rhm_Combine.getIsAnyCutterTurnedOn(vehicle)
        sys:update(
            vehicle, dt, 0, 0, 0, 14, 0, 1.0, mType, tType,
            isTurnedOn == true, false, false, spd, isAi,
            cloggingMode, clogSensitivity, clogFactors,
            isHeaderTurnedOn
        )
    end
    rhm_Combine.syncCloggingData(vehicle, spec)
end

---EN: Captures spike-filtered live fuel consumption (L/h) on the server for MP client telemetry.
---UA: Зчитує відфільтровану від спайків поточну витрату палива (л/год) на сервері для MP-клієнтів.
function rhm_Combine.updateFuelUsageTelemetry(vehicle, spec)
    if vehicle == nil or not vehicle.isServer or spec == nil or spec.data == nil then
        return
    end
    local carrier = (rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(vehicle))
        or vehicle.rootVehicle or vehicle
    local mSpec = carrier and carrier.spec_motorized
    local isMotorStarted = (carrier ~= nil and carrier.getIsMotorStarted ~= nil and carrier:getIsMotorStarted() == true)
        or (mSpec ~= nil and MotorState ~= nil and mSpec.motorState == MotorState.ON)
    if mSpec == nil or not isMotorStarted then
        spec.data.fuelUsageLh = 0
        return
    end
    local maxValidLh = spec._rhmMaxValidFuelLh
    if maxValidLh == nil then
        local bestUsage = 0
        local consumers = mSpec.consumers
        if consumers ~= nil then
            for _, c in pairs(consumers) do
                if c ~= nil and c.permanentConsumption and (c.usage or 0) > bestUsage then
                    local ft = c.fillType
                    if ft == FillType.DIESEL or ft == FillType.ELECTRICCHARGE or ft == FillType.METHANE then
                        bestUsage = c.usage
                    end
                end
            end
        end
        maxValidLh = math.max(450.0, bestUsage * 3600000.0 * 4.5)
        spec._rhmMaxValidFuelLh = maxValidLh
    end

    local raw = mSpec.lastFuelUsage or 0
    local disp = mSpec.lastFuelUsageDisplay or 0
    if raw > maxValidLh then
        if (spec.data.fuelUsageLh or 0) <= 0 then
            spec.data.fuelUsageLh = (disp > 0 and disp <= maxValidLh) and disp or 0
        end
    elseif raw < 0.001 then
        if (spec.data.fuelUsageLh or 0) > 1.0 and disp > 0.1 then
            -- Hold previous value across single-frame helperBuyFuel 0 L/h dip
        else
            spec.data.fuelUsageLh = 0
        end
    else
        spec.data.fuelUsageLh = raw
    end
end

---EN: Throttled server dirty-flag synchronization shared across active, headland, and idle states.
---UA: Тротлінгова синхронізація dirty-прапорців сервера, спільна для активного, розворотного та неактивного станів.
function rhm_Combine.raiseThrottledDataDirty(vehicle, spec, isActiveNow, allowIdleHeartbeat, perfDiag, perfT0)
    if vehicle == nil or not vehicle.isServer or spec == nil then
        return false
    end
    rhm_Combine.updateFuelUsageTelemetry(vehicle, spec)
    local now = g_currentMission and g_currentMission.time or g_time or 0
    local interval = spec.dataUpdateInterval or 200
    local lastUpdate = spec.lastDataUpdateTime or 0
    spec.lastSyncedData = spec.lastSyncedData or {}
    local data = spec.data or {}
    local last = spec.lastSyncedData

    local urgentClogFlip = (last.load == nil)
        or (data.clogState ~= last.clogState)
        or (data.clogCause ~= last.clogCause)
        or (data.isClogReversing ~= last.isClogReversing)

    if not urgentClogFlip and (now - lastUpdate) < interval then
        return false
    end

    local hasSignificantChange = urgentClogFlip
    if not hasSignificantChange then
        if math.abs((data.load or 0) - (last.load or 0)) > 2.0 then hasSignificantChange = true
        elseif math.abs((data.cropLoss or 0) - (last.cropLoss or 0)) > 0.5 then hasSignificantChange = true
        elseif math.abs((data.recommendedSpeed or 0) - (last.recommendedSpeed or 0)) > 0.2 then hasSignificantChange = true
        elseif math.abs((data.yield or 0) - (last.yield or 0)) > 0.1 then hasSignificantChange = true
        elseif math.abs((data.hectaresPerHour or 0) - (last.hectaresPerHour or 0)) > 0.05 then hasSignificantChange = true
        elseif data.overloadLevel ~= last.overloadLevel then hasSignificantChange = true
        elseif math.abs((data.moisture or 0) - (last.moisture or 0)) > 0.5 then hasSignificantChange = true
        elseif math.abs((spec.tankMoisturePct or 0) - (last.tankMoisturePct or 0)) > 0.3 then hasSignificantChange = true
        elseif math.abs((data.clogLevel or 0) - (last.clogLevel or 0)) > 0.8 then hasSignificantChange = true
        elseif math.abs((data.tailingsRatio or 0) - (last.tailingsRatio or 0)) > 1.5 then hasSignificantChange = true
        elseif math.abs((data.sepLossPct or 0) - (last.sepLossPct or 0)) > 0.15 then hasSignificantChange = true
        elseif math.abs((data.clnLossPct or 0) - (last.clnLossPct or 0)) > 0.15 then hasSignificantChange = true
        elseif math.abs((spec.tankImpurityPct or -1) - (last.tankImpurityPct or -1)) > 0.15 then hasSignificantChange = true
        elseif math.abs((spec.tankCrackedPct or -1) - (last.tankCrackedPct or -1)) > 0.15 then hasSignificantChange = true
        elseif data.grainGrade ~= last.grainGrade then hasSignificantChange = true
        elseif math.abs((data.fuelUsageLh or 0) - (last.fuelUsageLh or 0)) > 0.8 then hasSignificantChange = true
        end
    end

    local shouldHeartbeat = isActiveNow or allowIdleHeartbeat
    local heartbeatMs = isActiveNow and 1000 or 15000
    if hasSignificantChange or (shouldHeartbeat and (now - lastUpdate) >= heartbeatMs) then
        spec.lastDataUpdateTime = now
        last.load = data.load
        last.cropLoss = data.cropLoss
        last.recommendedSpeed = data.recommendedSpeed
        last.yield = data.yield
        last.hectaresPerHour = data.hectaresPerHour
        last.overloadLevel = data.overloadLevel
        last.moisture = data.moisture
        last.tankMoisturePct = spec.tankMoisturePct or 0
        last.clogLevel = data.clogLevel
        last.clogState = data.clogState
        last.clogCause = data.clogCause
        last.isClogReversing = data.isClogReversing
        last.tailingsRatio = data.tailingsRatio or 0
        last.sepLossPct = data.sepLossPct or 0
        last.clnLossPct = data.clnLossPct or 0
        last.tankImpurityPct = spec.tankImpurityPct or -1
        last.tankCrackedPct = spec.tankCrackedPct or -1
        last.grainGrade = data.grainGrade or 0
        last.fuelUsageLh = data.fuelUsageLh or 0

        local flag = spec.dirtyFlag
        if type(flag) == "number" and flag > 0 and flag <= 2147483648 then
            if perfT0 ~= nil and perfDiag ~= nil then
                perfDiag.perfCount("dirtyRaise", 1)
            end
            rhm_Combine.raiseDataDirty(vehicle)
        end
        return true
    end
    return false
end

---EN: Raises the shared dirtyFlag and increments telemetry revision for multiplayer sync.
function rhm_Combine.raiseDataDirty(vehicle)
    local spec = vehicle and vehicle.spec_rhm_Combine
    if not spec then return end
    spec._dataRev = (spec._dataRev or 0) + 1
    local flag = spec.dirtyFlag
    if type(flag) == "number" and flag > 0 and flag <= 2147483648 and vehicle.raiseDirtyFlags then
        vehicle:raiseDirtyFlags(flag)
    end
end

---EN: Raises the shared dirtyFlag and increments settings revision for multiplayer sync.
function rhm_Combine.raiseSettingsDirty(vehicle)
    local spec = vehicle and vehicle.spec_rhm_Combine
    if not spec then return end
    spec._settingsRev = (spec._settingsRev or 0) + 1
    local flag = spec.dirtyFlag
    if type(flag) == "number" and flag > 0 and flag <= 2147483648 and vehicle.raiseDirtyFlags then
        vehicle:raiseDirtyFlags(flag)
    end
end

function rhm_Combine.notifyBlockedState(vehicle, spec)
    if spec == nil or spec.data == nil then
        return
    end
    local isBlocked = (spec.data.clogState == 3)
    if spec._lastReportedBlocked ~= isBlocked then
        spec._lastReportedBlocked = isBlocked
        local mgr = g_realisticHarvestManager
        if mgr ~= nil and mgr.setCombineBlocked ~= nil then
            mgr:setCombineBlocked(vehicle, isBlocked)
        end
    end
end

---Check for safety warnings (Client Side)
function rhm_Combine.syncCloggingData(vehicle, spec)
    if spec == nil or spec.data == nil or spec.cloggingSystem == nil then
        return
    end
    local sys = spec.cloggingSystem
    spec.data.clogLevel = sys.clogLevel or 0
    spec.data.clogState = sys.clogState or 0
    spec.data.clogCause = sys.clogCause or 0
    spec.data.isClogReversing = (sys.isActivelyReversing == true)
    rhm_Combine.notifyBlockedState(vehicle, spec)
end
