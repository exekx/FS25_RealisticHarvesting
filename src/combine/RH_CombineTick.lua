-- EN: Main per-tick combine simulation loop (client safety, idle/reversing, active 4-gate harvest) for RH_Combine.
-- UA: Головний тіковий цикл симуляції комбайна (безпека клієнта, простій/реверс, активний 4-гейт) для RH_Combine.

RH_Combine = RH_Combine or {}

function RH_Combine.updateFeederReverseAnimations(vehicle, spec)
    if vehicle == nil or spec == nil or RH_Cutter == nil or RH_Cutter.applyAnimationNodesMode == nil then
        return
    end
    local combineSpec = vehicle.spec_combine
    if combineSpec == nil or type(combineSpec.animationNodes) ~= "table" then
        return
    end

    local feederNodes = spec._rhFeederAnimNodes
    if feederNodes == nil then
        feederNodes = {}
        local animNodes = combineSpec.animationNodes
        for i = 1, #animNodes do
            local anim = animNodes[i]
            local nodeName = (anim ~= nil and anim.rootNode ~= nil and getName ~= nil) and getName(anim.rootNode) or nil
            if type(nodeName) == "string" then
                local lower = string.lower(nodeName)
                if string.find(lower, "feeder", 1, true) ~= nil or string.find(lower, "intake", 1, true) ~= nil then
                    feederNodes[#feederNodes + 1] = anim
                end
            end
        end
        spec._rhFeederAnimNodes = feederNodes
    end
    if #feederNodes == 0 then
        return
    end

    local sys = spec.cloggingSystem
    local cState = (sys and sys:getState()) or (spec.data and spec.data.clogState) or 0
    local cLevel = (sys and sys:getLevel()) or (spec.data and spec.data.clogLevel) or 0
    local isClogged = (cState == 3) or (cLevel >= 100.0)
    local reverseLocked = isClogged and not RH_Cutter.canReverseHardBlockage()
    local isReversing = (not reverseLocked) and (cLevel > 0) and (
        (spec.data and spec.data.isClogReversing == true)
        or (sys and sys.isActivelyReversing == true)
        or (spec.isHoldingReverseFeeder == true and RH_Combine.canReverseFeederMotion(vehicle))
    )

    local desiredMode = nil
    if isReversing then
        desiredMode = "reverse"
    elseif isClogged then
        desiredMode = "stopped"
    end
    local needReapplyReverse = (desiredMode == "reverse")
        and (g_animationManager ~= nil and g_animationManager.areAnimationsRunning ~= nil)
        and (not g_animationManager:areAnimationsRunning(feederNodes))
    if desiredMode ~= spec._rhFeederAnimMode or needReapplyReverse then
        local isTurnedOn = (vehicle.getIsTurnedOn ~= nil and vehicle:getIsTurnedOn() == true)
        RH_Cutter.applyAnimationNodesMode(feederNodes, desiredMode or "normal", isTurnedOn)
        spec._rhFeederAnimMode = desiredMode
    end
end

-- EN: Called on every game tick. Runs warning checks on client, load/yield/speed calculations on server.
--     Server side: detects if thresher or cutter is off and resets HUD data accordingly.
--     Passes harvested mass and area to RH_LoadCalculator for physics-based engine load calculation.
-- UA: Викликається кожен тік гри. Запускає перевірки попереджень на клієнті, розрахунки навантаження/врожайності/швидкості на сервері.
--     Серверна сторона: визначає якщо молотарка або жатка вимкнена і скидає дані HUD відповідно.
--     Передає зібрану масу та площу до RH_LoadCalculator для фізичного розрахунку навантаження двигуна.
function RH_Combine:onUpdateTick(dt, isActiveForInput, isActiveForInputIgnoreSelection, isSelected)
    local spec = self.spec_rh_Combine
    if not spec or spec.isRhCombine ~= true then return end

    local _perfDiag = RH_DiagnosticTool
    local _perfT0 = (_perfDiag and _perfDiag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil

    -- EN: Client-side: update safety warnings, audio feedback, and quick trip reset hold.
    -- UA: Клієнтська сторона: оновлення попереджень безпеки, звуків та швидкого скидання одометра.
    if self.isClient then
        -- Safety release if the player exited or opened a GUI menu while holding RH_REVERSE_FEEDER
        if spec.isHoldingReverseFeeder == true and not (self.getIsActiveForInput and self:getIsActiveForInput(true)) then
            spec.isHoldingReverseFeeder = false
            if g_server ~= nil and spec.cloggingSystem then
                spec.cloggingSystem:setPlayerReversing(self, false)
            elseif g_client and g_client:getServerConnection() then
                g_client:getServerConnection():sendEvent(RH_ClogActionEvent.new(self, RH_ClogActionEvent.ACTION_SET_REVERSING, false))
            end
        end
        RH_Combine.updateWarnings(self, dt)
        RH_Combine.updateSounds(self, dt)
        RH_Combine.updateClogSounds(self, spec, dt)
        RH_Combine.updateFeederReverseAnimations(self, spec)

        -- Dynamically show/hide feeder reverse F1 action prompt when strain/clog is active
        if spec.actionEvents and InputAction.RH_REVERSE_FEEDER and spec.actionEvents[InputAction.RH_REVERSE_FEEDER] then
            local revInfo = spec.actionEvents[InputAction.RH_REVERSE_FEEDER]
            local revId = revInfo.actionEventId
            if revId and g_inputBinding and g_inputBinding.setActionEventTextVisibility then
                local cLevel = (spec.data and spec.data.clogLevel) or 0
                local cState = (spec.data and spec.data.clogState) or 0
                local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
                local enabled = not settings or (settings.cloggingMode ~= 1)
                local showPrompt = enabled and (cLevel >= 15 or cState >= 2)
                if spec._lastRevPromptVisible ~= showPrompt then
                    spec._lastRevPromptVisible = showPrompt
                    if _perfT0 ~= nil then
                        _perfDiag.perfCount("actionVis", 1)
                    end
                    g_inputBinding:setActionEventTextVisibility(revId, showPrompt)
                end
            end
        end

        -- CLIENT: Quick Trip Reset Hold Handling (1.5 seconds)
        if spec.isHoldingReset then
            spec.resetHoldTimer = (spec.resetHoldTimer or 0) + dt
            spec.resetHoldProgress = math.min(1.0, spec.resetHoldTimer / 1500)
            if spec.resetHoldTimer >= 1500 then
                spec.isHoldingReset = false
                spec.resetHoldTimer = 0
                spec.resetHoldProgress = 0

                local farmId = self:getOwnerFarmId() or 1
                local isMultiplayer = g_currentMission and g_currentMission.missionDynamicInfo.isMultiplayer
                local isDedicatedClient = isMultiplayer and not g_currentMission:getIsServer()

                local machineKey = (RH_HarvestTracker and RH_HarvestTracker.getMachineKey and RH_HarvestTracker.getMachineKey(self)) or self.configFileName or ""
                if isDedicatedClient and g_client and g_client:getServerConnection() then
                    spec.pendingQuickTripReset = true
                    g_client:getServerConnection():sendEvent(RH_HarvestResetTripEvent.new(farmId, self, nil, machineKey))
                else
                    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
                    if tracker then tracker:resetTripForCombine(farmId, self, nil) end
                end

                if not isDedicatedClient and g_currentMission and g_currentMission.showBlinkingWarning then
                    local msg = (g_i18n and g_i18n:hasText("rh_trip_reset_done") and g_i18n:getText("rh_trip_reset_done")) or "Harvest Trip Reset!"
                    g_currentMission:showBlinkingWarning(msg, 2000)
                end
            end
        elseif not spec.isHoldingReset then
            spec.resetHoldTimer = 0
            spec.resetHoldProgress = 0
        end
    end

    -- EN: Dedicated Server Client Speed Enforcement:
    --     When an automated worker or cruise control operates on the client, apply the synced recommended speed directly to the motor.
    -- UA: Примусове обмеження швидкості на клієнті для виділеного сервера:
    --     Коли автоматичний помічник чи круїз-контроль керують комбайном на клієнті, застосовуємо синхронізовану швидкість безпосередньо до мотора.
    if not self.isServer and self.isClient then
        local isLocallyEntered = RH_Combine.isLocalPlayerEntered(self)
        local carrierClient = RH_Combine.getMotorizedCarrier(self) or self
        local isMovingClient = ((self.getLastSpeed and self:getLastSpeed()) or 0) > 0.25
            or (carrierClient ~= self and carrierClient.getLastSpeed ~= nil and carrierClient:getLastSpeed() > 0.25)
        local hasClientLimit = (spec._rhLastMotorSpeedLimit ~= nil)

        if isLocallyEntered or isMovingClient or hasClientLimit then
            local isHelperTurning = RH_Combine.getIsHelperTurning(self)
            local cutterIsWorking = (not isHelperTurning) and RH_Combine.getIsCutterWorking(self)
            local isReversing = RH_Combine.getIsVehicleReversing(self)
            local isThreshing = (self.getIsTurnedOn and self:getIsTurnedOn()) or (self.spec_combine and self.spec_combine.isThreshing)
            local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
            local clogLvlClient = (spec.data and spec.data.clogLevel) or 0
            local antiSlugClient = (spec.packageLevel or 1) >= 4
                and (spec.combineMemory ~= nil and spec.combineMemory.antiSlugEnabled == true)
                and (not settings or (settings.cloggingMode or 2) > 1)
                and clogLvlClient >= 20.0
            local isClogSlowdownClient = (clogLvlClient >= 100.0)
                or (((not settings) or settings.clogAutoSlowdown ~= false) and clogLvlClient >= 65.0)
                or antiSlugClient
            local speedLimitEnabled = (not settings or settings.enableSpeedLimit) or isClogSlowdownClient
            local isArcade = (settings and settings.difficultyMotor == 1) and (not isClogSlowdownClient)

            if cutterIsWorking and not isReversing and not isHelperTurning then
                spec._rhClientDisengagedTime = 0
                local syncedLimit = spec.data and spec.data.recommendedSpeed
                if speedLimitEnabled and not isArcade and syncedLimit and syncedLimit > 0 and syncedLimit ~= math.huge then
                    local motor = carrierClient and carrierClient.spec_motorized and carrierClient.spec_motorized.motor
                    if motor then
                        local currentMotorLimit = motor:getSpeedLimit()
                        local prev = spec._rhLastMotorSpeedLimit
                        if prev == nil or currentMotorLimit == nil or currentMotorLimit == math.huge
                            or math.abs(currentMotorLimit - syncedLimit) >= 0.05
                            or math.abs(prev - syncedLimit) >= 0.05 then
                            spec._rhLastMotorSpeedLimit = syncedLimit
                            motor:setSpeedLimit(syncedLimit)
                        end
                    end
                end
            else
                local isAnyCutterLowered = false
                if not isReversing and not isHelperTurning and isThreshing and ((spec._rhClientDisengagedTime or 0) < 2.0)
                    and (spec._rhLastMotorSpeedLimit ~= nil) and speedLimitEnabled and not isArcade then
                    local cutters = RH_Combine.getAllAttachedCutters(self, spec and spec._attachedCuttersBuffer)
                    for cutter, _ in pairs(cutters) do
                        if RH_Combine.getIsCutterLowered(self, cutter) then
                            isAnyCutterLowered = true
                            break
                        end
                    end
                end

                if isAnyCutterLowered then
                    -- EN: Client grace period: maintain last governed speed limit during transient disengagement/handover
                    -- UA: Пільговий період клієнта: утримуємо останній ліміт швидкості під час тимчасового перепідключення чи маневру
                    spec._rhClientDisengagedTime = (spec._rhClientDisengagedTime or 0) + (dt * 0.001)
                    local motor = carrierClient and carrierClient.spec_motorized and carrierClient.spec_motorized.motor
                    if motor then
                        local currentMotorLimit = motor:getSpeedLimit()
                        if currentMotorLimit == nil or currentMotorLimit == math.huge or math.abs(currentMotorLimit - spec._rhLastMotorSpeedLimit) >= 0.05 then
                            motor:setSpeedLimit(spec._rhLastMotorSpeedLimit)
                        end
                    end
                else
                    spec._rhClientDisengagedTime = nil
                    local motor = carrierClient and carrierClient.spec_motorized and carrierClient.spec_motorized.motor
                    if motor then
                        local currentMotorLimit = motor:getSpeedLimit()
                        if currentMotorLimit ~= nil and currentMotorLimit ~= math.huge then
                            motor:setSpeedLimit(math.huge)
                        end
                    end
                    spec._rhLastMotorSpeedLimit = nil
                end
            end
        end
    end

    if not self.isServer then
        local curTurnedOn = (self.getIsTurnedOn ~= nil and self:getIsTurnedOn() == true)
            or (self.spec_combine ~= nil and self.spec_combine.isThreshing == true)
        if spec._lastClientBridgeTurnedOn ~= curTurnedOn then
            spec._lastClientBridgeTurnedOn = curTurnedOn
            RH_Combine.syncDashboardBridge(self, spec)
        end
        if _perfT0 ~= nil then
            _perfDiag.perfSample("combineClient", (getTimeSec() - _perfT0) * 1000.0)
        end
        return
    end
    if _perfT0 ~= nil then
        local nowSec = getTimeSec()
        _perfDiag.perfSample("combineClient", (nowSec - _perfT0) * 1000.0)
        _perfT0 = nowSec
    end

    if not spec or not spec.loadCalculator then
        if _perfT0 ~= nil then
            _perfDiag.perfSample("combineServer", (getTimeSec() - _perfT0) * 1000.0)
        end
        return
    end

    -- EN: Check if driving in reverse. Harvesters NEVER harvest while reversing.
    -- UA: Перевірка руху заднім ходом. Комбайни НІКОЛИ не збирають врожай заднім ходом.
    local isReversing = RH_Combine.getIsVehicleReversing(self)

    -- EN: Check if combine thresher is on and driving forward; reset load if not.
    -- UA: Перевіряємо чи молотарка увімкнена і рухається вперед; скидаємо навантаження якщо ні.
    local carrier = (RH_Combine and RH_Combine.getMotorizedCarrier and RH_Combine.getMotorizedCarrier(self)) or self
    local isTurnedOn = (self.getIsTurnedOn and self:getIsTurnedOn())
        or (self.spec_combine and self.spec_combine.isThreshing)
        or (self.rootVehicle and self.rootVehicle.getIsTurnedOn and self.rootVehicle:getIsTurnedOn())
        or (carrier and carrier.getIsTurnedOn and carrier:getIsTurnedOn())
        or (spec and (((spec.lastRawArea or 0) > 0) or ((spec.lastLiters or 0) > 0) or spec._isInsideAddCutterArea))

    local sysTop = spec.cloggingSystem
    if sysTop ~= nil and sysTop.isPlayerReversing == true
        and not RH_Combine.isCombineOccupiedOrActive(self, carrier) then
        sysTop:setPlayerReversing(self, false)
        RH_Combine.syncCloggingData(self, spec)
        RH_Combine.raiseDataDirty(self)
    end

    if not isTurnedOn or isReversing then
        local sys = spec.cloggingSystem
        local isOccupied = RH_Combine.isCombineOccupiedOrActive(self, carrier)
        local isMoving = ((self.getLastSpeed and self:getLastSpeed()) or 0) > 0.35
        local clogNeedsTick = sys ~= nil and (
            sys.isPlayerReversing == true
            or (sys.reingestCooldownTimer or 0) > 0
            or (isTurnedOn and ((sys.clogLevel or 0) > 0 or (sys.clogState or 0) > 0))
        )
        local clogDirty = sys ~= nil and (
            spec._rhDormantClogLevel ~= sys.clogLevel
            or spec._rhDormantClogState ~= sys.clogState
        )

        -- Dormant sleep for parked/unattended combines: 0 DblSync, 0 Dirty flags, 0 reset spam
        if spec._rhDormantIdle == true and not isOccupied and not isMoving and not isReversing and not clogNeedsTick and not clogDirty then
            if _perfT0 ~= nil then
                _perfDiag.perfSample("combineServer", (getTimeSec() - _perfT0) * 1000.0)
            end
            return
        end

        spec.isActivelyHarvesting = false
        spec._rhCutterWasDisengaged = true
        spec._rhTimeSinceLastHarvest = (spec._rhTimeSinceLastHarvest or 0) + (dt * 0.001)
        -- EN: Thresher off or reversing — release motor limit and reset load calculation.
        -- UA: Молотарка вимкнена або рухається назад — відпускаємо ліміт мотора і скидаємо навантаження.
        local motorObj = RH_Combine.getMotorizedCarrier(self)
        if motorObj and motorObj.spec_motorized and motorObj.spec_motorized.motor then
            local curLim = motorObj.spec_motorized.motor:getSpeedLimit()
            if spec._rhLastMotorSpeedLimit ~= nil or (curLim ~= nil and curLim < 1.0) then
                motorObj.spec_motorized.motor:setSpeedLimit(math.huge)
            end
        end
        spec._rhLastMotorSpeedLimit = nil
        spec._rhSmoothedMotorLimit = nil
        spec.lastArea = 0
        spec.lastRawArea = 0
        spec.lastLiters = 0
        spec.lastRawLiters = 0
        spec._fallbackLiters = 0
        spec.loadCalculator:reset()
        spec.currentWeedRatio = 0
        if spec.data then
            spec.data.load = 0
            spec.data.cropLoss = 0
            spec.data.tonPerHour = 0
            spec.data.litersPerHour = 0
            spec.data.yield = 0
            -- Preserve moisture across stops / reversing
            spec.data.weedRatio = 0
            spec.data.recommendedSpeed = 0
            spec.data.targetSpeed = spec.loadCalculator:getSpeedLimit() or 0
        end
        if spec.loadCalculator then
            spec.loadCalculator.currentWeedRatio = 0
        end
        spec.isSpeedLimitActive = false
        if RH_Combine.hasBunkerCrop(self) then
            local bunkerCrop = nil
            if self.getFillUnitFillType and self.spec_combine and self.spec_combine.fillUnitIndex
                and g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex then
                local bFt = self:getFillUnitFillType(self.spec_combine.fillUnitIndex)
                if bFt ~= nil and bFt ~= FillType.UNKNOWN then
                    bunkerCrop = g_fillTypeManager:getFillTypeNameByIndex(bFt)
                end
            end
            local wantCrop = bunkerCrop or (spec.combineMemory and spec.combineMemory.currentCrop)
            if spec._lastThresholdCrop == nil
                or (spec.data and (spec.data.moistureMinDry or 0) <= 0)
                or (wantCrop ~= nil and spec._lastThresholdCrop ~= wantCrop) then
                RH_Combine.syncCropMoistureThresholds(self, spec)
            end
            -- Hold grain-tank moisture reading while stationary/parked with grain onboard (never sample asphalt)
            if spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0.1
                and spec.data and spec.data.moistureMode ~= "soil" then
                spec.data.moisture = spec.tankMoisturePct
                if spec.loadCalculator then
                    spec.loadCalculator.currentMoisture = spec.tankMoisturePct
                end
            end
        elseif (spec.data and (spec.data.moisture or 0) > 0.1)
            or (spec.loadCalculator and (spec.loadCalculator.currentMoisture or 0) > 0.1) then
            RH_Combine.clearMoistureTelemetry(spec)
        end
        if isOccupied then
            if spec.loadCalculator then
                local isSlopeLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableSlopeLoss ~= false)
                local mTypeIdle = (spec.loadCalculator.combineMemory and spec.loadCalculator.combineMemory.machineType) or spec.machineType or "grain"
                if isSlopeLossEnabled and mTypeIdle ~= "forage" and self.rootNode then
                    spec.loadCalculator:updateSlopeTelemetry(self, (dt or 16) / 1000.0)
                else
                    spec.loadCalculator.smoothedSlopeAngle = 0
                    spec.loadCalculator.smoothedBodyRollDeg = 0
                    spec.loadCalculator.smoothedBodyPitchDeg = 0
                    spec.loadCalculator.smoothedTerrainSlopeDeg = 0
                    spec.loadCalculator.isSlopeLevelingActive = false
                    spec.loadCalculator._slopeInitialized = false
                end
                if spec.data then
                    spec.data.slopeAngle = spec.loadCalculator.smoothedSlopeAngle or 0
                end
            end
        end
        if isOccupied and spec.combineMemory and spec.combineMemory.playerAutoTrim == true and spec.combineMemory.updateAutoTrim then
            spec.combineMemory:updateAutoTrim(dt)
        end
        if spec.data then
            spec.data.tailingsRatio = 0
            spec.data.sepLossPct = 0
            spec.data.clnLossPct = 0
            if spec.tankImpurityPct ~= nil then
                spec.data.hasQualitySupport = true
                spec.data.impurityPct = spec.tankImpurityPct
                spec.data.crackedPct = spec.tankCrackedPct or 0
                local mTypeIdle = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
                local isRootIdle = (mTypeIdle == "root" or spec.data.moistureMode == "soil")
                local hasExtIdle = (RH_MoistureAdapter and RH_MoistureAdapter.hasExternalPricingProvider
                    and RH_MoistureAdapter.hasExternalPricingProvider()) or false
                local isMoistOnIdle = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)
                local mRefIdle = isRootIdle and 0.0 or ((spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0.1) and spec.tankMoisturePct or (spec.data.moisture or 0))
                if RH_CombineMemory and RH_CombineMemory.computeCropQualityGrade then
                    spec.data.grainGrade = RH_CombineMemory.computeCropQualityGrade(
                        spec.data.impurityPct, spec.data.crackedPct, mRefIdle, spec.data.moistureLimit or 14.5,
                        isRootIdle or hasExtIdle or not isMoistOnIdle)
                end
            end
        end
        RH_Combine.updateIdleClogging(self, spec, dt, isTurnedOn)
        RH_Combine.syncDashboardBridge(self, spec, spec._rhDormantIdle == false)
        local isClogRev = sys ~= nil and sys.isPlayerReversing == true
        RH_Combine.raiseThrottledDataDirty(self, spec, isClogRev, isOccupied or isMoving or isReversing, _perfDiag, _perfT0)

        if not isOccupied and not isMoving and not isReversing and not clogNeedsTick and spec.lastSyncedData and spec.lastSyncedData.load ~= nil then
            spec._rhDormantIdle = true
            spec._rhDormantClogLevel = sys and sys.clogLevel or 0
            spec._rhDormantClogState = sys and sys.clogState or 0
        else
            spec._rhDormantIdle = false
        end
        if _perfT0 ~= nil then
            _perfDiag.perfSample("combineServer", (getTimeSec() - _perfT0) * 1000.0)
        end
        return
    end
    spec._rhDormantIdle = false

    local cutterIsTurnedOn, isAnyCutterLowered = RH_Combine.getIsCutterWorking(self)

    -- EN: Field transit and road tracking for smart auto-reset of field trip odometer
    -- UA: Відстеження переїздів та доріг для розумного авто-скидання лічильника поля
    local dtSec = dt * 0.001
    local isHarvestingNow = cutterIsTurnedOn and ((spec.lastLiters or 0) > 0 or (spec._fallbackLiters or 0) > 0)
    if isHarvestingNow then
        spec._rhTimeSinceLastHarvest = 0
        spec._rhCutterWasDisengaged = false
        spec._rhCutterDisengagedTime = 0
    elseif cutterIsTurnedOn then
        spec._rhCutterDisengagedTime = 0
        spec._rhTimeSinceLastHarvest = (spec._rhTimeSinceLastHarvest or 0) + dtSec
    else
        spec._rhCutterDisengagedTime = (spec._rhCutterDisengagedTime or 0) + dtSec
        spec._rhTimeSinceLastHarvest = (spec._rhTimeSinceLastHarvest or 0) + dtSec
        if not self:getIsTurnedOn() then
            spec._rhCutterWasDisengaged = true
        end
    end

    -- EN: Continuously refresh motorized carrier fuel reference so driving transit never leaks into harvest tickets
    -- UA: Безперервно оновлюємо показник палива носія, щоб переїзд до поля не потрапляв у лічильник збирання
    local carrier = (RH_Combine and RH_Combine.getMotorizedCarrier and RH_Combine.getMotorizedCarrier(self)) or self
    if carrier and carrier.getFillUnitFillLevel and carrier.spec_motorized then
        local fuelIdx = (RH_HarvestTracker and RH_HarvestTracker.getFuelFillUnitIndex and RH_HarvestTracker.getFuelFillUnitIndex(carrier))
        if fuelIdx then
            local currFuel = carrier:getFillUnitFillLevel(fuelIdx) or 0
            if spec._rhCutterWasDisengaged or (spec._rhTimeSinceLastHarvest or 0) > 2.0 or carrier._rhLastHarvestFuel == nil then
                carrier._rhLastHarvestFuel = currFuel
            end
            carrier._rhLastFuelLevel = currFuel
        end
    end

    spec._rhRoadCheckTimer = (spec._rhRoadCheckTimer or 0) + dt
    if spec._rhRoadCheckTimer >= 500 then
        spec._rhRoadCheckTimer = 0
        if spec._rhCutterWasDisengaged or (spec._rhTimeSinceLastHarvest or 0) > 3.0 then
            local wx, _, wz = getWorldTranslation(self.rootNode)
            local fid = 0
            if RH_HarvestTracker and RH_HarvestTracker.getFieldAtWorldPosition then
                local _, detectedFid = RH_HarvestTracker.getFieldAtWorldPosition(wx, wz, self)
                fid = (detectedFid and detectedFid ~= 0 and detectedFid) or 0
            end
            if fid == 0 then
                spec._rhTimeOutsideField = (spec._rhTimeOutsideField or 0) + 0.5
            else
                spec._rhTimeOutsideField = 0
            end
        else
            spec._rhTimeOutsideField = 0
        end
    end

    local isHelperTurning = RH_Combine.getIsHelperTurning(self)
    if isHelperTurning then
        isAnyCutterLowered = false
    end

    local isCutterGraceActive = (not isHelperTurning) and (not cutterIsTurnedOn) and (not isReversing) and isTurnedOn and isAnyCutterLowered
        and ((spec._rhCutterDisengagedTime or 0) < 2.0)
        and ((spec._rhTimeSinceLastHarvest or 0) < 3.0)

    if (not cutterIsTurnedOn or isHelperTurning) and not isCutterGraceActive then
        spec.isActivelyHarvesting = false
        spec._rhCutterDisengagedTime = nil
        -- EN: Preserve steady working speed only when actively harvesting near target load (never save empty headland cruise!)
        -- UA: Зберігаємо сталу робочу швидкість лише при реальному косінні під навантаженням (ніколи не записуємо холостий хід!)
        if spec.loadCalculator and spec.loadCalculator.speedLimit and spec.loadCalculator.speedLimit > 3.5
            and (spec.loadCalculator.harvestActiveTime or 0) >= 2800
            and (spec.loadCalculator.engineLoad or 0) >= 0.60
            and (spec.loadCalculator.currentAvgMass or 0) >= 0.25 then
            local activeCrop = spec.loadCalculator.currentCrop or (spec.combineMemory and spec.combineMemory.currentCrop)
            local canonical = activeCrop and RH_CombineSettingsDatabase and RH_CombineSettingsDatabase.getCanonicalCropName and
                RH_CombineSettingsDatabase:getCanonicalCropName(activeCrop) or activeCrop
            spec.loadCalculator.lastHarvestingSpeed = spec.loadCalculator.speedLimit
            if activeCrop then
                spec.loadCalculator.cropHarvestingSpeeds = spec.loadCalculator.cropHarvestingSpeeds or {}
                spec.loadCalculator.cropHarvestingSpeeds[activeCrop] = spec.loadCalculator.speedLimit
                if canonical then
                    spec.loadCalculator.cropHarvestingSpeeds[canonical] = spec.loadCalculator.speedLimit
                end
            end
        end

        -- EN: Cutter not working or turning — release motor speed limit and reset indicators so they don't stay visible.
        -- UA: Жатка не працює або розворот — відпускаємо ліміт швидкості мотора та скидаємо індикатори щоб вони не висіли.
        local motorObj = RH_Combine.getMotorizedCarrier(self)
        if motorObj and motorObj.spec_motorized and motorObj.spec_motorized.motor then
            local currentMotorLimit = motorObj.spec_motorized.motor:getSpeedLimit()
            if currentMotorLimit ~= nil and currentMotorLimit ~= math.huge then
                motorObj.spec_motorized.motor:setSpeedLimit(math.huge)
            end
        end
        spec._rhLastMotorSpeedLimit = nil
        spec._rhSmoothedMotorLimit = nil
        spec.lastArea = 0
        spec.lastRawArea = 0
        spec.lastLiters = 0
        spec.lastRawLiters = 0
        spec._fallbackLiters = 0
        spec.loadCalculator:reset() 
        spec.currentWeedRatio = 0
        if spec.data then
            spec.data.load = 0 
            spec.data.cropLoss = 0
            spec.data.cutterWearLoss = 0
            spec.data.combineWearLoss = 0
            spec.data.totalWearLoss = 0
            spec.data.tonPerHour = 0
            spec.data.litersPerHour = 0
            spec.data.yield = 0
            -- Preserve valid measured moisture when cutter is off so gauges and terminal don't flicker
            spec.data.weedRatio = 0
            spec.data.recommendedSpeed = 0 -- EN: Hide "/ X.X" from speed display / UA: Приховуємо "/ X.X" з відображення швидкості
            spec.data.targetSpeed = spec.loadCalculator:getSpeedLimit() or 0
        end
        local isDischargingIdle = (self.spec_dischargeable ~= nil and self.getDischargeState ~= nil and Dischargeable ~= nil
            and self:getDischargeState() ~= Dischargeable.DISCHARGE_STATE_OFF)
        local prevUnloadHp = (spec.loadCalculator and spec.loadCalculator.smoothedUnloadPowerHp) or 0
        if isDischargingIdle or prevUnloadHp > 0.1 then
            local rhSettings = g_realisticHarvestManager and g_realisticHarvestManager.settings
            local isArcadeIdle = (rhSettings and rhSettings.difficultyMotor == 1)
            local machineTypeIdle = (spec.combineMemory and spec.combineMemory.machineType) or "grain"
            local effHpIdle = spec.loadCalculator:getEnginePowerHp(self)
            local demandScaleIdle = spec.loadCalculator:getMotorDemandScale()
            local pUnloadIdle = spec.loadCalculator:calculateUnloadingPowerHp(self, (dt or 16) / 1000.0, machineTypeIdle, effHpIdle) * demandScaleIdle
            if (not isArcadeIdle) and pUnloadIdle > 0.1 then
                local idleLoadRatio = math.min(1.0, (effHpIdle * 0.032 + pUnloadIdle) / math.max(1.0, effHpIdle))
                spec.loadCalculator.lastPowerUnload = pUnloadIdle
                spec.loadCalculator.engineLoad = idleLoadRatio
                if spec.data then
                    spec.data.load = idleLoadRatio * 100.0
                end
            end
        end
        if spec.loadCalculator then
            spec.loadCalculator.currentWeedRatio = 0
        end
        spec.isSpeedLimitActive = false
        -- Hold last measured crop moisture during headland turns; clear to '--' if bunker is empty > 30s
        if (not RH_Combine.hasBunkerCrop(self)) and (spec._rhTimeSinceLastHarvest or 999) > 30.0 then
            if (spec.data and (spec.data.moisture or 0) > 0.1)
                or (spec.loadCalculator and (spec.loadCalculator.currentMoisture or 0) > 0.1) then
                RH_Combine.clearMoistureTelemetry(spec)
            end
        end
        if spec.combineMemory and spec.combineMemory.playerAutoTrim == true and spec.combineMemory.updateAutoTrim then
            spec.combineMemory:updateAutoTrim(dt)
        end
        if spec.data then
            spec.data.tailingsRatio = 0
            spec.data.sepLossPct = 0
            spec.data.clnLossPct = 0
            if spec.tankImpurityPct ~= nil then
                spec.data.hasQualitySupport = true
                spec.data.impurityPct = spec.tankImpurityPct
                spec.data.crackedPct = spec.tankCrackedPct or 0
                local mTypeHdl = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
                local isRootHdl = (mTypeHdl == "root" or spec.data.moistureMode == "soil")
                local hasExtHdl = (RH_MoistureAdapter and RH_MoistureAdapter.hasExternalPricingProvider
                    and RH_MoistureAdapter.hasExternalPricingProvider()) or false
                local isMoistOnHdl = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)
                local mRefHdl = isRootHdl and 0.0 or ((spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0.1) and spec.tankMoisturePct or (spec.data.moisture or 0))
                if RH_CombineMemory and RH_CombineMemory.computeCropQualityGrade then
                    spec.data.grainGrade = RH_CombineMemory.computeCropQualityGrade(
                        spec.data.impurityPct, spec.data.crackedPct, mRefHdl, spec.data.moistureLimit or 14.5,
                        isRootHdl or hasExtHdl or not isMoistOnHdl)
                end
            end
        end
        RH_Combine.updateIdleClogging(self, spec, dt, isTurnedOn)
        RH_Combine.syncDashboardBridge(self, spec)
        local isClogRev = spec.cloggingSystem ~= nil and spec.cloggingSystem.isPlayerReversing == true
        RH_Combine.raiseThrottledDataDirty(self, spec, isClogRev, true, _perfDiag, _perfT0)
        if _perfT0 ~= nil then
            _perfDiag.perfSample("combineServer", (getTimeSec() - _perfT0) * 1000.0)
        end
        return
    end

    -- EN: Crop detection was moved to addCutterArea with 2s debounce.
    --     Removed from onUpdateTick to prevent detection conflicts after bunker dump (false positives).
    -- UA: Детекція культури перенесена в addCutterArea з 2-сек захистом від дребезгу.
    --     Видалено з onUpdateTick щоб уникнути конфліктів після скидання бункера (хибні позитиви).

    -- EN: Calculate harvested mass from liters + fillType density. Forage harvesters use fallback liters.
    -- UA: Розраховуємо зібрану масу з літрів + густини fillType. Форажні комбайни використовують запасні літри.
    local liters = spec.lastLiters or 0
    local rawLiters = spec.lastRawLiters or liters

    -- EN: Fall back to liters captured by addCutterArea for forage harvesters (no hopper).
    --     ALSO DO THIS FOR COTTON HARVESTERS to bypass massive internal chamber volume transfers!
    -- UA: Використовуємо запасні літри з addCutterArea для форажних комбайнів (без бункера).
    --     ТАКОЖ ДЛЯ БАВОВНЯНИХ щоб обійти масивні внутрішні переміщення об'єму!
    local machineType = (spec.combineMemory and spec.combineMemory.machineType) or "grain"
    local hasLoadingDelay = (self.spec_combine ~= nil and (self.spec_combine.loadingDelay or 0) > 0)
    local isHopperForeignCrop = false
    if self.getFillUnitFillType and self.spec_combine and self.spec_combine.fillUnitIndex and (spec._fallbackLiters or 0) > 0 then
        local hopperFillType = self:getFillUnitFillType(self.spec_combine.fillUnitIndex)
        if hopperFillType and hopperFillType ~= FillType.UNKNOWN and hopperFillType ~= spec.lastFillType then
            isHopperForeignCrop = true
        end
    end

    if machineType == "forage" or machineType == "cotton" then
        liters = spec._fallbackLiters or 0
        rawLiters = liters
    elseif (not hasLoadingDelay) and liters <= 0 and (spec._fallbackLiters or 0) > 0 then
        -- EN: Grain/root harvesters with hoppers only use fallback if hopper is empty or accepts this crop.
        --     Never attribute foreign border crop that was rejected by the grain tank!
        -- UA: Зернові/коренезбиральні з бункером беруть запасні літри лише якщо бункер порожній або приймає цю культуру.
        --     Ніколи не зараховуємо чужу культуру з межі поля, яку бункер відкинув!
        if not isHopperForeignCrop then
            liters = spec._fallbackLiters
            rawLiters = liters
        else
            liters = 0
            rawLiters = 0
            spec._fallbackLiters = 0
        end
    end

    -- EN: For loadingDelay > 0 combines, keep delayed bunker delivery for tracker/losses/tank moisture,
    --     while feeding instant cutterbar stream (spec._fallbackLiters, in phase with area) to RH_LoadCalculator.
    -- UA: Для комбайнів із loadingDelay > 0 бункерний потік іде у статистику/втрати,
    --     а миттєвий потік жатки (_fallbackLiters, синхронний із площею) — у калькулятор навантаження та врожайності.
    local flowRawLiters = rawLiters
    local flowCleanLiters = liters
    if hasLoadingDelay and machineType ~= "forage" and machineType ~= "cotton" then
        if isHopperForeignCrop then
            flowRawLiters = 0
            flowCleanLiters = 0
            spec._fallbackLiters = 0
        else
            flowRawLiters = spec._fallbackLiters or 0
            local lossRatio = math.max(0.0, math.min(0.50, spec.currentLossRatio or 0.0))
            flowCleanLiters = flowRawLiters * (1.0 - lossRatio)
        end
    end

    local cleanMassKg = 0
    local flowMassKg = 0
    local flowCleanMassKg = 0
    if liters > 0 or rawLiters > 0 or flowRawLiters > 0 or flowCleanLiters > 0 then
        local densityKgPerL = (RH_UnitConverter and RH_UnitConverter.getCropDensityKgPerLiter and RH_UnitConverter.getCropDensityKgPerLiter(spec.lastFillType)) or 0.75
        cleanMassKg = liters * densityKgPerL
        flowMassKg = flowRawLiters * densityKgPerL
        flowCleanMassKg = flowCleanLiters * densityKgPerL
    end

    -- EN: Use lastRawArea (actual geometric area) for yield calculation.
    -- UA: Використовуємо lastRawArea (реальну геометричну площу) для розрахунку врожайності.
    local areaForYield = spec.lastRawArea or spec.lastArea or 0

    local carrier = (RH_Combine and RH_Combine.getMotorizedCarrier and RH_Combine.getMotorizedCarrier(self)) or self
    local currentSpeed = (self.getLastSpeed and self:getLastSpeed()) or 0
    if currentSpeed < 0.2 and carrier and carrier.getLastSpeed then
        currentSpeed = carrier:getLastSpeed()
    end

    -- MOISTURE: Update 3-layer sensor ONLY when crop is actively flowing into the cutterbar
    local hasLiveCropInput = (currentSpeed >= 0.5)
        and (liters > 0 or rawLiters > 0 or flowRawLiters > 0 or areaForYield > 0.01)
    if hasLiveCropInput then
        RH_Combine.refreshMoistureTelemetry(self, spec, nil, true, false)
    elseif (not RH_Combine.hasBunkerCrop(self)) and (spec._rhTimeSinceLastHarvest or 999) > 30.0 then
        if (spec.data and (spec.data.moisture or 0) > 0.1)
            or (spec.loadCalculator and (spec.loadCalculator.currentMoisture or 0) > 0.1) then
            RH_Combine.clearMoistureTelemetry(spec)
        end
    end

    local isPickupOrVine = (spec.loadCalculator and spec.loadCalculator.isPickup == true)
        or (spec.data and spec.data.isPickup == true)
        or machineType == "grape" or machineType == "olive"
    if isPickupOrVine and areaForYield <= 0 and (liters > 0 or rawLiters > 0) and currentSpeed >= 0.5 then
        local pickupWidth = (spec.loadCalculator and spec.loadCalculator.lastHeaderWidth) or (RH_Api and RH_Api.getWorkingWidth and RH_Api.getWorkingWidth(self)) or 3.0
        if pickupWidth <= 0 then pickupWidth = 3.0 end
        areaForYield = pickupWidth * (currentSpeed / 3.6) * (dt * 0.001)
        spec.lastRawArea = areaForYield
        spec.lastArea = areaForYield
    end

    -- WEEDS: Retrieve live weed presence at cutter bar (throttled to 350ms intervals to preserve FPS)
    local isCutterTurnedOn = false
    local cutters = RH_Combine.getAllAttachedCutters(self, spec and spec._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        if (cutter.getIsTurnedOn and cutter:getIsTurnedOn()) or (self.spec_combine and self.spec_combine.isThreshing) then
            isCutterTurnedOn = true
            break
        end
    end

    if not isCutterTurnedOn or currentSpeed < 0.5 then
        spec.rawWeedRatio = 0.0
        spec.currentWeedRatio = 0.0
    else
        spec.weedSampleTimer = (spec.weedSampleTimer or 0) + dt
        if spec.weedSampleTimer >= 350 or spec.rawWeedRatio == nil then
            spec.weedSampleTimer = 0
            spec.rawWeedRatio = RH_Combine.getLiveWeedRatio(self)
        end
    end
    local rawWeed = spec.rawWeedRatio or 0.0
    local prevWeed = spec.currentWeedRatio or 0
    local alphaWeed = 1.0 - math.exp(-dt / 1500.0)
    local smoothedWeed = prevWeed + (rawWeed - prevWeed) * alphaWeed
    if smoothedWeed < 0.02 and rawWeed == 0 then
        smoothedWeed = 0.0
    end
    spec.currentWeedRatio = smoothedWeed
    if spec.data then
        spec.data.weedRatio = smoothedWeed
    end
    if spec.loadCalculator then
        spec.loadCalculator.currentWeedRatio = smoothedWeed
    end

    -- EN: Suppress stationary mass flow (< 0.5 km/h) so lowering header while waiting doesn't generate false t/h
    -- UA: Блокуємо розрахунок потоку при зупинці (< 0.5 км/год) щоб опускання жатки на місці не давало хибних т/год
    if currentSpeed < 0.5 then
        cleanMassKg = 0
        flowMassKg = 0
        flowCleanMassKg = 0
        liters = 0
        rawLiters = 0
        flowRawLiters = 0
        flowCleanLiters = 0
        areaForYield = 0
    end

    -- EN: Pass accumulated MASS to RH_LoadCalculator (not area) — mass is the main driver now.
    -- UA: Передаємо накопичену МАСУ в RH_LoadCalculator (не площу) — маса тепер основний показник.
    spec.loadCalculator:update(self, dt, flowMassKg)

    -- EN: Update productivity and yield rolling average. Called even when not cutting
    --     so the t/h display smoothly fades to 0 between passes.
    -- UA: Оновлюємо ковзне середнє продуктивності та врожайності. Викликається навіть без косіння
    --     щоб показник т/год плавно падав до 0 між проходами.
    spec.loadCalculator:updateProductivityAndYield(flowCleanMassKg, flowCleanLiters, areaForYield, dt)

    -- EN: Calculate total crop loss percentage (speed overload, mechanical settings, slope, moisture).
    -- UA: Розраховуємо загальний відсоток втрат врожаю (перевантаження, налаштування, схил, вологість).
    local totalCropLossThisTick = spec.loadCalculator:calculateTotalCropLoss(self)

    -- EN: Accumulate telemetry deltas across frames so pulsed cutter deliveries conserve all area, time and grain.
    -- UA: Накопичуємо дельти телеметрії між кадрами, щоб дискретні імпульси жатки зберігали всю площу, час та зерно.
    local isActivelyHarvesting = isCutterTurnedOn and currentSpeed >= 0.5
        and (liters > 0 or flowRawLiters > 0 or (spec._rhTimeSinceLastHarvest or 0) < 1.0)
    spec.isActivelyHarvesting = (isActivelyHarvesting == true)
    if isActivelyHarvesting then
        spec._trackerDtBuffer = (spec._trackerDtBuffer or 0) + dt
        spec._trackerAreaBuffer = (spec._trackerAreaBuffer or 0) + (areaForYield or 0)
        spec._trackerLitersBuffer = (spec._trackerLitersBuffer or 0) + (liters or 0)
        spec._trackerMassBuffer = (spec._trackerMassBuffer or 0) + (cleanMassKg or 0)
    else
        -- If machine is stopped or disengaged, discard empty idle delta if no pending grain remains
        if (spec._trackerLitersBuffer or 0) <= 0 then
            spec._trackerDtBuffer = 0
            spec._trackerAreaBuffer = 0
            spec._trackerLitersBuffer = 0
            spec._trackerMassBuffer = 0
            spec._pendingLostLiters = 0
        end
    end

    if liters > 0 and self.isServer then
        -- EN: Update machine crop history and average loss statistics.
        -- UA: Оновлюємо статистику культури та середній відсоток втрат техніки.
        local cropLoss = totalCropLossThisTick
        spec.combineMemory:updateStatistics(liters, cropLoss, spec.combineMemory.currentCrop)
    end

    -- EN: Update active physical loss ratio for incoming grain scaling in addFillUnitFillLevel.
    --     Mechanical wear loss is already reduced natively by FS25 GIANTS yield logic.
    -- UA: Оновлюємо активний коефіцієнт фізичних втрат для масштабування зерна на вході в addFillUnitFillLevel.
    --     Втрати від зносу вже нативно зменшені логікою врожайності FS25 GIANTS.
    if self.isServer then
        if g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss and g_realisticHarvestManager.settings.difficultyLoss ~= 1 then
            local wearLossPct = (spec.loadCalculator and spec.loadCalculator.totalWearLoss) or 0
            local physicalLossPct = math.max(0, totalCropLossThisTick - wearLossPct)
            spec.currentLossRatio = math.min(0.50, physicalLossPct / 100.0)
        else
            spec.currentLossRatio = 0.0
        end
    end

    -- HARVEST TRACKER & FIELD TRIP TELEMETRY INTEGRATION
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    if tracker and self.isServer and (spec._trackerLitersBuffer or 0) > 0 then
        local areaSqmThisTick = spec._trackerAreaBuffer or 0
        local areaHaThisTick = areaSqmThisTick / 10000.0
        local isActivelyCutting = (areaSqmThisTick > 0.01)

        -- EN: Sample world position strictly from the active cutting bar center (not the chassis rootNode),
        --     preventing combine rear overhang from falsely sampling neighbor fields or road verges during headland turns.
        -- UA: Знімаємо координати суворо з центру активної жатки (не з rootNode корпусу),
        --     щоб занос корми комбайна на розворотах не фіксував сусідні поля чи узбіччя доріг.
        local cutX, cutZ = nil, nil
        local cutters = RH_Combine.getAllAttachedCutters(self, spec and spec._attachedCuttersBuffer)
        for cutter, _ in pairs(cutters) do
            if cutter.rootNode and entityExists(cutter.rootNode) then
                cutX, _, cutZ = getWorldTranslation(cutter.rootNode)
                break
            end
        end
        if not cutX and self.rootNode and entityExists(self.rootNode) then
            cutX, _, cutZ = getWorldTranslation(self.rootNode)
        end

        spec._fieldCheckTimer = (spec._fieldCheckTimer or 0) + dt

        -- EN: Update detected field ID ONLY when actively cutting standing crop on the ground.
        --     When turning on headlands, roads, or verges with 0 area, field identity stays locked to
        --     the harvested field so leftover flushing grain stays with the authentic field!
        -- UA: Оновлюємо ID поля ТІЛЬКИ коли йде активний зріз рослин на землі.
        --     Під час розвороту на хедленді чи дорозі з 0 площею ID зафіксовано за поточним полем,
        --     щоб залишки зерна при зсипанні зараховувалися справжньому полю!
        if isActivelyCutting and cutX ~= nil and cutZ ~= nil then
            local distMovedSq = (cutX - (spec._lastFieldCheckX or 0))^2 + (cutZ - (spec._lastFieldCheckZ or 0))^2
            if spec._fieldCheckTimer >= 800 or distMovedSq >= 25.0 or spec._lastDetectedFieldId == nil or spec._lastDetectedFieldId == 0 then
                spec._fieldCheckTimer = 0
                spec._lastFieldCheckX = cutX
                spec._lastFieldCheckZ = cutZ
                if RH_HarvestTracker and RH_HarvestTracker.getFieldAtWorldPosition then
                    local _, fid = RH_HarvestTracker.getFieldAtWorldPosition(cutX, cutZ, self)
                    local detectedId = (fid and fid ~= 0 and fid) or 0
                    if detectedId ~= 0 then
                        spec._lastDetectedFieldId = detectedId
                        spec._lastHarvestFieldId = detectedId
                    end
                end
            end
        end

        local fieldId = (isActivelyCutting and spec._lastDetectedFieldId and spec._lastDetectedFieldId ~= 0 and spec._lastDetectedFieldId)
                     or (spec._lastHarvestFieldId and spec._lastHarvestFieldId ~= 0 and spec._lastHarvestFieldId)
                     or (spec._lastDetectedFieldId and spec._lastDetectedFieldId ~= 0 and spec._lastDetectedFieldId)
                     or 0

        local farmId = self:getOwnerFarmId() or 1
        local lossReasons = spec.loadCalculator:getLossBreakdown()
        local speedKmh = currentSpeed
        local loadRatio = spec.loadCalculator.engineLoad or 0
        local flushLiters = spec._trackerLitersBuffer
        local flushMassKg = spec._trackerMassBuffer
        local flushDt = spec._trackerDtBuffer or dt

        local wearLossPct = (lossReasons and lossReasons.wearPct) or 0
        local physicalLossPct = math.max(0, totalCropLossThisTick - wearLossPct)
        local flushLostLiters = (spec._pendingLostLiters and spec._pendingLostLiters > 0) and spec._pendingLostLiters or (flushLiters * (physicalLossPct / 100.0))
        spec._pendingLostLiters = 0

        -- Clear buffers once transferred to tracker
        spec._trackerLitersBuffer = 0
        spec._trackerMassBuffer = 0
        spec._trackerAreaBuffer = 0
        spec._trackerDtBuffer = 0

        tracker:onCombineHarvestTick(self, farmId, flushLiters, flushMassKg, areaHaThisTick, fieldId, totalCropLossThisTick, lossReasons, speedKmh, loadRatio, flushDt, flushLostLiters)

    end
    -- ========================================================================

    -- EN: Reset all per-tick accumulators after processing.
    -- UA: Скидаємо всі накопичувачі за тік після обробки.
    spec.lastArea = 0
    spec.lastRawArea = 0
    spec.lastLiters = 0
    spec.lastRawLiters = 0
    spec._fallbackLiters = 0

    -- EN: Update HUD live data table from RH_LoadCalculator outputs.
    -- UA: Оновлюємо таблицю живих даних HUD з виводів RH_LoadCalculator.
    if spec.data then
        spec.data.weedRatio = spec.currentWeedRatio or spec.data.weedRatio or 0
        spec.data.load = spec.loadCalculator:getEngineLoad()
        spec.data.effectiveHp = spec.loadCalculator.lastEffectiveHp or 0
        spec.data.slopeAngle = spec.loadCalculator.smoothedSlopeAngle or 0
        spec.data.cropLoss = totalCropLossThisTick
        spec.data.cutterWearLoss = spec.loadCalculator.cutterWearLoss or 0
        spec.data.combineWearLoss = spec.loadCalculator.combineWearLoss or 0
        spec.data.totalWearLoss = spec.loadCalculator.totalWearLoss or 0
        spec.data.cutterDamage = spec.loadCalculator.lastCutterDamage or 0
        spec.data.combineDamage = spec.loadCalculator.lastCombineDamage or 0
        if currentSpeed < 0.5 then
            spec.data.tonPerHour = 0
            spec.data.litersPerHour = 0
            spec.data.hectaresPerHour = 0
        else
            spec.data.tonPerHour = spec.loadCalculator:getTonPerHour()
            spec.data.litersPerHour = spec.loadCalculator:getLitersPerHour() -- NEW: Volume flow
            spec.data.hectaresPerHour = spec.loadCalculator:getHectaresPerHour() -- NEW: Area rate (ha/h)
        end
        local isArcade = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.difficultyMotor == 1)
        local calcLimit = spec.loadCalculator:getSpeedLimit()
        if isArcade then
            spec.data.load = 0
            if calcLimit ~= nil and calcLimit > 0 and calcLimit < math.huge then
                spec.data.recommendedSpeed = spec._rhSmoothedMotorLimit or calcLimit
                spec.data.targetSpeed = spec.data.recommendedSpeed
            else
                spec.data.recommendedSpeed = 0
                spec.data.targetSpeed = 0
            end
        else
            spec.data.recommendedSpeed = spec._rhSmoothedMotorLimit or calcLimit
            spec.data.targetSpeed = spec.data.recommendedSpeed
        end
        -- Power balance & chassis attitude telemetry for MP clients
        spec.data.powerBaseHp = (spec.loadCalculator and spec.loadCalculator.lastPowerBase) or 0
        spec.data.powerHeaderHp = (spec.loadCalculator and spec.loadCalculator.lastPowerHeader) or 0
        spec.data.powerProcessHp = (spec.loadCalculator and spec.loadCalculator.lastPowerProcess) or 0
        spec.data.powerSoilHp = (spec.loadCalculator and spec.loadCalculator.lastPowerSoil) or 0
        spec.data.bodyRollDeg = (spec.loadCalculator and spec.loadCalculator.smoothedBodyRollDeg) or 0
        spec.data.bodyPitchDeg = (spec.loadCalculator and spec.loadCalculator.smoothedBodyPitchDeg) or 0
        -- NEW: Yield Monitor Data
        spec.data.yield = spec.loadCalculator.currentYield or 0
        -- NEW: Straw Chopper Telemetry
        spec.data.isStrawChopperActive = (spec.loadCalculator and spec.loadCalculator.isStrawChopperActive) or false
        spec.data.chopperPowerHp = (spec.loadCalculator and spec.loadCalculator.lastPowerChopper) or 0
        -- NEW: Forage Harvester & Swath Pickup Telemetry
        spec.data.isForageHarvester = (machineType == "forage")
        spec.data.isPickup = (spec.loadCalculator and spec.loadCalculator.isPickup) or false
        spec.data.forageFeedPowerHp = (spec.loadCalculator and spec.loadCalculator.lastPowerForageFeed) or 0
        spec.data.forageDrumPowerHp = (spec.loadCalculator and spec.loadCalculator.lastPowerForageDrum) or 0
        spec.data.forageBlowerPowerHp = (spec.loadCalculator and spec.loadCalculator.lastPowerForageBlower) or 0
        -- Tailings, stage losses & unified crop quality telemetry
        local lcT = spec.loadCalculator
        spec.data.tailingsRatio = (lcT and lcT.tailingsRatio) or 0
        spec.data.sepLossPct = (lcT and lcT.sepLossPct) or 0
        spec.data.clnLossPct = (lcT and lcT.clnLossPct) or 0
        local qmOnAct = (g_realisticHarvestManager == nil or g_realisticHarvestManager.settings == nil
            or (g_realisticHarvestManager.settings.grainQualityMode or 3) > 1)
        spec.data.hasQualitySupport = qmOnAct and (((lcT and lcT.hasQualitySupport == true) or (spec.combineMemory and spec.combineMemory.hasQualitySupport == true)) or false)
        if spec.data.hasQualitySupport then
            spec.data.impurityPct = (spec.tankImpurityPct ~= nil and spec.tankImpurityPct) or (lcT and lcT.impurityPct) or (spec.combineMemory and spec.combineMemory.instantImpurityPct) or 0
            spec.data.crackedPct = (spec.tankCrackedPct ~= nil and spec.tankCrackedPct) or (lcT and lcT.crackedPct) or (spec.combineMemory and spec.combineMemory.instantCrackedPct) or 0
            if RH_CombineMemory and RH_CombineMemory.computeCropQualityGrade then
                local isRootAct = (machineType == "root" or spec.data.moistureMode == "soil")
                local hasExtAct = (RH_MoistureAdapter and RH_MoistureAdapter.hasExternalPricingProvider
                    and RH_MoistureAdapter.hasExternalPricingProvider()) or false
                local isMoistOnAct = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)
                local mRefAct = isRootAct and 0.0 or ((spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0.1) and spec.tankMoisturePct or (spec.data.moisture or 0))
                local mLimAct = spec.data.moistureLimit or 14.5
                spec.data.grainGrade = RH_CombineMemory.computeCropQualityGrade(spec.data.impurityPct, spec.data.crackedPct, mRefAct, mLimAct, isRootAct or hasExtAct or not isMoistOnAct)
            else
                spec.data.grainGrade = 0
            end
        else
            spec.data.impurityPct = 0
            spec.data.crackedPct = 0
            spec.data.grainGrade = 0
        end
    end

    if self.isServer and spec.cloggingSystem then
        local sys = spec.cloggingSystem
        local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
        local cloggingMode = (settings and settings.cloggingMode) or 2
        local clogSensitivity = (settings and settings.clogSensitivity) or 2
        local clogFactors = (settings and settings.clogFactors) or 2

        local mType = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
        local tType = spec.threshingType or "grain"
        local cropName = (spec.combineMemory and spec.combineMemory.currentCrop) or ""
        local mLimit = (spec.data and spec.data.moistureLimit) or 14.0
        if (not mLimit or mLimit <= 0) and RH_MoistureAdapter and RH_MoistureAdapter.getCropMoistureLimit then
            mLimit = RH_MoistureAdapter.getCropMoistureLimit(cropName, spec.lastFillType, mType, spec.data and spec.data.isPickup) or 14.0
        end
        local loadPct = (spec.data and spec.data.load) or (spec.loadCalculator:getEngineLoad()) or 0
        local massKgS = (spec.loadCalculator and spec.loadCalculator.rawAvgMass) or 0
        local moistPct = (spec.data and spec.data.moisture) or 0
        local strawRatio = (spec.data and spec.data.strawWetnessRatio) or 0.0
        local moistMode = (spec.data and spec.data.moistureMode) or ((mType == "root") and "soil" or "grain")
        local weedR = spec.currentWeedRatio or 0
        local effVal = (spec.loadCalculator and spec.loadCalculator.settingsEfficiency) or 1.0
        local isAiWorker = RH_Combine.isAiWorkerActive(self)

        local isHeaderTurnedOn = (RH_Combine.getIsAnyCutterTurnedOn ~= nil and RH_Combine.getIsAnyCutterTurnedOn(self) == true) or cutterIsTurnedOn
        sys:update(
            self, dt, loadPct, massKgS, moistPct, mLimit, weedR, effVal,
            mType, tType, true, cutterIsTurnedOn, true, currentSpeed,
            isAiWorker, cloggingMode, clogSensitivity, clogFactors,
            isHeaderTurnedOn, strawRatio, moistMode
        )
        RH_Combine.syncCloggingData(self, spec)

        if sys.justHitBlocked or sys.justHitSlipClutch then
            if sys.justHitBlocked then
                -- Stop attached cutters as well when drum jams hard
                local cuttersToStop = RH_Combine.getAllAttachedCutters(self, spec._attachedCuttersBuffer)
                for cutter, _ in pairs(cuttersToStop) do
                    if cutter ~= self and cutter.setIsTurnedOn and cutter.getIsTurnedOn and cutter:getIsTurnedOn() then
                        cutter:setIsTurnedOn(false, true)
                    end
                end
                -- Immediately disengage cruise control and command full-stop braking on the carrier
                local carrierToStop = RH_Combine.getMotorizedCarrier(self) or self.rootVehicle or self
                if carrierToStop then
                    if carrierToStop.setCruiseControlState ~= nil and Drivable ~= nil then
                        carrierToStop:setCruiseControlState(Drivable.CRUISECONTROL_STATE_OFF)
                    end
                    if carrierToStop.brakeToStop ~= nil then
                        carrierToStop:brakeToStop()
                    end
                    if carrierToStop.brake ~= nil then
                        carrierToStop:brake(1.0)
                    end
                    if carrierToStop.spec_motorized and carrierToStop.spec_motorized.motor then
                        carrierToStop.spec_motorized.motor:setSpeedLimit(math.huge)
                    end
                end
                spec._rhLastMotorSpeedLimit = nil
                spec._rhSmoothedMotorLimit = nil
            end
            RH_Combine.raiseDataDirty(self)
        end
    end

    RH_Combine.syncDashboardBridge(self, spec)

    local isAi = RH_Combine.isAiWorkerActive(self)

    -- EN: Auto-trim active settings in background on Tier 4 combines (server-authoritative for both AI & player).
    -- UA: Фонове автопідлаштування налаштувань на комбайнах Tier 4 (серверне, для AI і для гравця).
    if self.isServer and spec.combineMemory and spec.combineMemory.updateAutoTrim and (cutterIsTurnedOn or isCutterGraceActive) then
        spec.combineMemory:updateAutoTrim(dt)
    end

    -- EN: Auto-tune settings when an automated worker operates the combine.
    --     Applies once upon starting or switching crop, preserving manual control when player drives.
    -- UA: Автоналаштування коли технікою керує автоматичний помічник.
    --     Застосовується один раз при старті або зміні культури, зберігаючи повністю ручне керування для гравця.
    if self.isServer and (cutterIsTurnedOn or isCutterGraceActive) then
        -- EN: Hopper sanity check during active harvesting: if the hopper contains grain of a different crop type
        --     than currentCrop while cutting crop, synchronize currentCrop to match what is in the tank.
        -- UA: Перевірка бункера під час активного збирання: якщо під час скошування в бункері вже є зерно іншого типу,
        --     негайно синхронізуємо currentCrop, щоб налаштування відповідали зерну в бункері.
        if isHarvestingNow and spec.combineMemory and spec.combineMemory.machineType ~= "forage" then
            local fillUnitIndex = (self.spec_combine and self.spec_combine.fillUnitIndex) or nil
            local tankFillLevel = (fillUnitIndex ~= nil and self:getFillUnitFillLevel(fillUnitIndex)) or 0
            if fillUnitIndex ~= nil and tankFillLevel > 50 then
                local tankFillType = self:getFillUnitFillType(fillUnitIndex)
                if (tankFillType == nil or tankFillType == FillType.UNKNOWN) and self.getFillUnitLastValidFillType then
                    tankFillType = self:getFillUnitLastValidFillType(fillUnitIndex)
                end
                if tankFillType and tankFillType ~= FillType.UNKNOWN and not RH_Combine.isNonCropUtilityFillType(tankFillType) then
                    local tankCrop = RH_CombineSettingsDatabase:getCropNameFromFillType(tankFillType)
                    if tankCrop and tankCrop ~= spec.combineMemory.currentCrop then
                        rh_log(string.format("RH [Combine]: RH: [TICK] Hopper sync detected: %s (in tank: %d L) vs current %s", tankCrop, math.floor(tankFillLevel),
                            tostring(spec.combineMemory.currentCrop)))
                        RH_Combine.onCropTypeChanged(self, tankCrop)
                    end
                end
            end
        end

        if spec._rhLastAiState == nil then
            spec._rhLastAiState = isAi
        elseif spec._rhLastAiState ~= isAi then
            -- EN: Driver handover between player and automated helper detected on server
            -- UA: Зафіксовано передачу керування між гравцем та автоматичним помічником на сервері
            spec._rhLastAiState = isAi
            spec._lastAiTunedCrop = nil
        end

        if isAi then
            local currentCrop = spec.combineMemory and spec.combineMemory.currentCrop
            if currentCrop and currentCrop ~= "" and spec._lastAiTunedCrop ~= currentCrop then
                spec._lastAiTunedCrop = currentCrop
                spec.combineMemory:applyAiWorkerTuning(currentCrop)
                RH_Combine.raiseSettingsDirty(self)
            end
        else
            -- EN: Player is manually driving. Only reset tracking if the crop changed or combine is uncalibrated,
            --     so that already configured combine settings are not repeatedly re-evaluated.
            -- UA: Гравець керує вручну. Скидаємо трекінг тільки якщо змінилася культура або комбайн не налаштований,
            --     щоб уже налаштовані параметри не смикалися даремно.
            local currentCrop = spec.combineMemory and spec.combineMemory.currentCrop
            if spec._lastAiTunedCrop ~= currentCrop or not (spec.combineMemory and spec.combineMemory.isCalibrated) then
                spec._lastAiTunedCrop = nil
            end
        end
    end

    -- === SPEED LIMIT ENFORCEMENT (Server Side) ===
    -- Certain automated drivers and auxiliary controllers can bypass `getSpeedLimit()`.
    -- Enforce the dynamic cap directly on the motor for both:
    --  - AI vehicles
    --  - player-controlled vehicles (so in-cab cruise reacts to load)
    if self.isServer and (cutterIsTurnedOn or isCutterGraceActive) and not isReversing then
        local motorObj = RH_Combine.getMotorizedCarrier(self)
        local isAI = RH_Combine.isAiWorkerActive(self)
        local isPlayerControlled = (type(self.getIsControlled) == "function" and self:getIsControlled())
        if not isPlayerControlled and motorObj ~= nil and motorObj ~= self and type(motorObj.getIsControlled) == "function" then
            isPlayerControlled = motorObj:getIsControlled()
        end
        local isMoving = (self.getLastSpeed and self:getLastSpeed() > 0.3)

        if isAI or isPlayerControlled or isMoving then
            if motorObj and motorObj.spec_motorized and motorObj.spec_motorized.motor then
                local motor = motorObj.spec_motorized.motor
                local currentLimit = spec.loadCalculator:getSpeedLimit()

                local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
                local clogLvlNow = (spec.cloggingSystem and spec.cloggingSystem.clogLevel) or (spec.data and spec.data.clogLevel) or 0
                local antiSlugServer = (spec.packageLevel or 1) >= 4
                    and (spec.combineMemory ~= nil and spec.combineMemory.antiSlugEnabled == true)
                    and (not settings or (settings.cloggingMode or 2) > 1)
                    and clogLvlNow >= 20.0
                local isClogSlowdownServer = (not isAI) and ((clogLvlNow >= 100.0)
                    or (((not settings) or settings.clogAutoSlowdown ~= false) and clogLvlNow >= 65.0)
                    or antiSlugServer)
                local speedLimitEnabled = (settings and settings.enableSpeedLimit) or isClogSlowdownServer
                local isArcade = (settings and settings.difficultyMotor == 1) and (not isClogSlowdownServer) -- DIFFICULTY_ARCADE

                if (not speedLimitEnabled) or isArcade then
                    -- EN: In Arcade mode or when speed limiting is disabled, RH never limits or touches the motor.
                    --     Restore unconstrained limit so modded harvesters can run at any speed (e.g. 100 km/h).
                    -- UA: В режимі Аркада або з вимкненим лімітом RH взагалі не чіпає мотор.
                    --     Скидаємо обмеження, щоб комбайни з інших модів могли рухатися з будь-якою швидкістю (напр. 100 км/год).
                    if spec._rhLastMotorSpeedLimit ~= nil then
                        motor:setSpeedLimit(math.huge)
                        spec._rhLastMotorSpeedLimit = nil
                    end
                    spec._rhSmoothedMotorLimit = nil
                else
                    local ceiling = spec.loadCalculator.genuineSpeedLimit
                    if ceiling and ceiling > 0 then
                        currentLimit = math.min(currentLimit, ceiling)
                    end

                    if currentLimit and currentLimit > 0 and currentLimit ~= math.huge then
                        -- EN: Continuous frame-level hydrostatic ramping during active clog braking
                        -- UA: Безперервне пофреймове згладжування гідростатики під час активного забивання
                        local smoothed = spec._rhSmoothedMotorLimit
                        if smoothed == nil or clogLvlNow < 45.0 then
                            smoothed = currentLimit
                        else
                            local dtSec = math.min(0.1, dt * 0.001)
                            if currentLimit < smoothed then
                                local isHighLoad = (spec.data and spec.data.load and spec.data.load > 115)
                                local maxDecelRate = isHighLoad and 1.4 or 0.65
                                if clogLvlNow >= 65.0 then
                                    maxDecelRate = 2.4
                                elseif clogLvlNow >= 45.0 then
                                    maxDecelRate = math.max(maxDecelRate, 1.4)
                                end
                                local maxStep = maxDecelRate * dtSec
                                smoothed = math.max(currentLimit, smoothed - maxStep)
                            elseif currentLimit > smoothed then
                                local maxAccelRate = 0.35
                                local maxStep = maxAccelRate * dtSec
                                smoothed = math.min(currentLimit, smoothed + maxStep)
                            end
                        end
                        spec._rhSmoothedMotorLimit = smoothed

                        local currentMotorLimit = motor:getSpeedLimit()
                        local prev = spec._rhLastMotorSpeedLimit
                        if prev == nil or currentMotorLimit == nil or currentMotorLimit == math.huge
                            or math.abs(currentMotorLimit - smoothed) >= 0.05
                            or math.abs(prev - smoothed) >= 0.05 then
                            spec._rhLastMotorSpeedLimit = smoothed
                            motor:setSpeedLimit(smoothed)
                        end
                    end
                end
            end
        end
    end

    -- EN: OVERLOAD LEVEL: Server calculates level for network sync (0=normal, 1=HIGH 120%+, 2=CRITICAL 150%+).
    -- UA: РІВЕНЬ ПЕРЕВАНТАЖЕННЯ: Сервер обраховує рівень для мережевої синхронізації.
    if self.isServer and spec.data then
        local load = spec.data.load
        if load >= 150 then
            spec.data.overloadLevel = 2
        elseif load >= 120 then
            spec.data.overloadLevel = 1
        else
            spec.data.overloadLevel = 0
        end
    end

    -- EN: MULTIPLAYER: Throttled dirty flag raising — only sync when data has changed significantly
    --     or on active/occupied heartbeat. Sensitivity thresholds reduce network traffic.
    if self.isServer then
        local data = spec.data or {}
        local isCombineActiveNow = (isTurnedOn == true)
            or (spec.isActivelyHarvesting == true)
            or ((data.load or 0) > 0.5)
            or ((data.clogLevel or 0) > 0.1)
            or ((data.tonPerHour or 0) > 0.05)
        RH_Combine.raiseThrottledDataDirty(self, spec, isCombineActiveNow, true, _perfDiag, _perfT0)
    end
    if _perfT0 ~= nil then
        _perfDiag.perfSample("combineServer", (getTimeSec() - _perfT0) * 1000.0)
    end
end
