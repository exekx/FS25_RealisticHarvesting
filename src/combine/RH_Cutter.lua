-- EN: RH_Cutter — vehicle specialization for cutters / headers.
--     Provides native independent header launch control and header blocking/reverse
--     visuals & animations during harvester clogging events.
-- UA: RH_Cutter — спеціалізація техніки для жаток.
--     Забезпечує роздільний запуск жатки, а також зупинку мотовила/робочої зони
--     та реверсну анімацію шнеків і маси під час забивання/очищення комбайна.

RH_Cutter = {}
RH_Cutter._globalHooksInstalled = false

local function getAttachedCombineState(cutter)
    if cutter == nil then
        return false, false, nil, nil
    end

    local combine = nil
    if cutter.spec_rh_Combine ~= nil then
        combine = cutter
    elseif cutter.spec_cutter ~= nil and cutter.spec_cutter.workAreaParameters ~= nil
        and cutter.spec_cutter.workAreaParameters.combineVehicle ~= nil
        and cutter.spec_cutter.workAreaParameters.combineVehicle.spec_rh_Combine ~= nil then
        combine = cutter.spec_cutter.workAreaParameters.combineVehicle
    elseif cutter.getAttacherVehicle ~= nil then
        local attacher = cutter:getAttacherVehicle()
        if attacher ~= nil then
            if attacher.spec_rh_Combine ~= nil then
                combine = attacher
            elseif attacher.rootVehicle ~= nil and attacher.rootVehicle.spec_rh_Combine ~= nil then
                combine = attacher.rootVehicle
            end
        end
    end
    if combine == nil and cutter.rootVehicle ~= nil and cutter.rootVehicle.spec_rh_Combine ~= nil then
        combine = cutter.rootVehicle
    end
    if combine == nil and cutter.getCombine ~= nil then
        local found = cutter:getCombine()
        if found ~= nil and found.spec_rh_Combine ~= nil then
            combine = found
        end
    end

    local spec = combine and combine.spec_rh_Combine
    if spec == nil or spec.isRhCombine ~= true then
        return false, false, combine, nil
    end

    local cState = (spec.cloggingSystem and spec.cloggingSystem:getState()) or (spec.data and spec.data.clogState) or 0
    local cLevel = (spec.cloggingSystem and spec.cloggingSystem:getLevel()) or (spec.data and spec.data.clogLevel) or 0
    local spd = (combine.getLastSpeed and combine:getLastSpeed()) or 0
    local isClogged = (cState == 3) or (cLevel >= 100.0)
    local isReversing = (cLevel > 0) and (
        (spec.data and spec.data.isClogReversing == true)
        or (spec.cloggingSystem and spec.cloggingSystem.isPlayerReversing == true)
        or (spec.isHoldingReverseFeeder == true and spd < 1.2)
    )
    return isClogged, isReversing, combine, spec
end

local function installGlobalCutterHooks()
    if RH_Cutter._globalHooksInstalled then
        return
    end
    RH_Cutter._globalHooksInstalled = true

    if SpeedRotatingParts ~= nil and SpeedRotatingParts.getSpeedRotatingPartDirection ~= nil then
        SpeedRotatingParts.getSpeedRotatingPartDirection = Utils.overwrittenFunction(
            SpeedRotatingParts.getSpeedRotatingPartDirection,
            function(self, superFunc, speedRotatingPart)
                local baseDir = superFunc(self, speedRotatingPart)
                if type(baseDir) ~= "number" then
                    baseDir = 1
                end
                if self ~= nil and self.spec_rh_Cutter ~= nil then
                    local isClogged, isReversing = getAttachedCombineState(self)
                    if isReversing then
                        return -math.abs(baseDir)
                    elseif isClogged then
                        return 0
                    end
                end
                return baseDir
            end
        )
    end

    if TurnOnVehicle ~= nil and TurnOnVehicle.onUpdate ~= nil then
        TurnOnVehicle.onUpdate = Utils.appendedFunction(
            TurnOnVehicle.onUpdate,
            function(self)
                if self == nil or self.spec_rh_Cutter == nil or self.spec_cutter == nil then
                    return
                end
                local isClogged, isReversing = getAttachedCombineState(self)
                if isClogged or isReversing then
                    RH_Cutter.applyTurnedOnReelPhase(self, isReversing)
                elseif self.spec_rh_Cutter._wasReelControlled then
                    RH_Cutter.restoreTurnedOnReelPhase(self)
                end
            end
        )
    end
end

function RH_Cutter.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(Cutter, specializations)
end

function RH_Cutter.initSpecialization()
    installGlobalCutterHooks()
end

function RH_Cutter.registerFunctions(vehicleType)
    SpecializationUtil.registerFunction(vehicleType, "updateIndependentLaunchState", RH_Cutter.updateIndependentLaunchState)
end

function RH_Cutter.registerOverwrittenFunctions(vehicleType)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getIsWorkAreaActive", RH_Cutter.getIsWorkAreaActive)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getIsSpeedRotatingPartActive", RH_Cutter.getIsSpeedRotatingPartActive)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getIsRandomlyMovingPartActive", RH_Cutter.getIsRandomlyMovingPartActive)
end

function RH_Cutter.registerEventListeners(vehicleType)
    SpecializationUtil.registerEventListener(vehicleType, "onLoad", RH_Cutter)
    SpecializationUtil.registerEventListener(vehicleType, "onPostLoad", RH_Cutter)
    SpecializationUtil.registerEventListener(vehicleType, "onUpdateTick", RH_Cutter)
    SpecializationUtil.registerEventListener(vehicleType, "onPostAttach", RH_Cutter)
    SpecializationUtil.registerEventListener(vehicleType, "onPreDetach", RH_Cutter)
end

function RH_Cutter:getIsWorkAreaActive(superFunc, workArea)
    if workArea ~= nil and (workArea.type == WorkAreaType.CUTTER or (workArea.type == WorkAreaType.FRUITPREPARER and self.spec_cutter ~= nil)) then
        local isClogged, isReversing, combine = getAttachedCombineState(self)
        if isClogged or isReversing then
            return false
        end
        if workArea.type == WorkAreaType.FRUITPREPARER and combine ~= nil and combine ~= self then
            local isAIActive = (RH_Combine and RH_Combine.isAiWorkerActive and RH_Combine.isAiWorkerActive(combine))
                or (combine.getIsAIActive and combine:getIsAIActive())
            if not isAIActive and combine.spec_turnOnVehicle ~= nil and combine.getIsTurnedOn and not combine:getIsTurnedOn() then
                return false
            end
        end
    end
    return superFunc(self, workArea)
end

function RH_Cutter:getIsSpeedRotatingPartActive(superFunc, speedRotatingPart)
    local isClogged, isReversing, combine = getAttachedCombineState(self)
    if isReversing then
        local isFolded = false
        if RH_Combine and RH_Combine.isCutterFoldedForTransit then
            isFolded = RH_Combine.isCutterFoldedForTransit(combine, self)
        else
            isFolded = self.spec_foldable ~= nil and self.getIsUnfolded ~= nil and not self:getIsUnfolded()
        end
        if not isFolded then
            return true
        end
    elseif isClogged then
        return false
    end
    return superFunc(self, speedRotatingPart)
end

function RH_Cutter:getIsRandomlyMovingPartActive(superFunc, part)
    local isClogged, isReversing = getAttachedCombineState(self)
    if isClogged and not isReversing then
        return false
    end
    return superFunc(self, part)
end

function RH_Cutter.applyTurnedOnReelPhase(vehicle, isReversing)
    local rhCutterSpec = vehicle.spec_rh_Cutter
    local turnOnSpec = vehicle.spec_turnOnVehicle
    if rhCutterSpec == nil or turnOnSpec == nil or turnOnSpec.turnedOnAnimations == nil or vehicle.setAnimationSpeed == nil then
        return
    end

    local targetMode = isReversing and "reverse" or "stopped"
    local prevMode = rhCutterSpec._reelPhaseMode
    rhCutterSpec._wasReelControlled = true
    rhCutterSpec._reelPhaseMode = targetMode

    for _, anim in ipairs(turnOnSpec.turnedOnAnimations) do
        local name = anim ~= nil and anim.name or nil
        if name ~= nil then
            local lower = string.lower(name)
            if string.find(lower, "reel", 1, true) ~= nil or string.find(lower, "spike", 1, true) ~= nil or string.find(lower, "turn", 1, true) ~= nil then
                if anim._rhOrigSpeed == nil then
                    anim._rhOrigSpeed = anim.speedScale or anim.turnedOnSpeedScale or 1.0
                end
                if isReversing then
                    local revSpd = -math.max(0.25, math.abs(anim._rhOrigSpeed) * 0.65)
                    local needsStart = (prevMode ~= "reverse")
                        or (vehicle.getIsAnimationPlaying ~= nil and not vehicle:getIsAnimationPlaying(name))
                    if needsStart and vehicle.playAnimation ~= nil and vehicle.getAnimationTime ~= nil then
                        vehicle:playAnimation(name, revSpd, vehicle:getAnimationTime(name), true, false)
                    end
                    vehicle:setAnimationSpeed(name, revSpd)
                else
                    vehicle:setAnimationSpeed(name, 0)
                end
            end
        end
    end
end

function RH_Cutter.restoreTurnedOnReelPhase(vehicle)
    local rhCutterSpec = vehicle.spec_rh_Cutter
    local turnOnSpec = vehicle.spec_turnOnVehicle
    if rhCutterSpec == nil or turnOnSpec == nil or turnOnSpec.turnedOnAnimations == nil or vehicle.setAnimationSpeed == nil then
        if rhCutterSpec then
            rhCutterSpec._wasReelControlled = false
            rhCutterSpec._reelPhaseMode = nil
        end
        return
    end
    local isVehicleTurnedOn = (vehicle.getIsTurnedOn ~= nil and vehicle:getIsTurnedOn() == true)
    for _, anim in ipairs(turnOnSpec.turnedOnAnimations) do
        local name = anim ~= nil and anim.name or nil
        if name ~= nil and anim._rhOrigSpeed ~= nil then
            if isVehicleTurnedOn then
                vehicle:setAnimationSpeed(name, anim._rhOrigSpeed)
            else
                vehicle:setAnimationSpeed(name, 0)
                if vehicle.stopAnimation ~= nil and vehicle.getIsAnimationPlaying ~= nil and vehicle:getIsAnimationPlaying(name) then
                    vehicle:stopAnimation(name, true)
                end
            end
        end
    end
    rhCutterSpec._wasReelControlled = false
    rhCutterSpec._reelPhaseMode = nil
end

local function freezeCutterEffectsTable(effectTable, shouldFreeze)
    if type(effectTable) ~= "table" then
        return
    end
    for _, effect in pairs(effectTable) do
        if type(effect) == "table" and (effect.effectSpeedScale ~= nil or effect.effectSpeedScaleOrig ~= nil) then
            if shouldFreeze then
                if not effect._rhWasFrozen then
                    local orig = effect.effectSpeedScaleOrig or effect.effectSpeedScale
                    if type(orig) == "number" and orig > 0.0001 then
                        effect._rhOrigEffectSpeed = orig
                    end
                    effect._rhWasFrozen = true
                end
                effect.effectSpeedScale = 0
            elseif effect._rhWasFrozen then
                effect.effectSpeedScale = effect._rhOrigEffectSpeed or effect.effectSpeedScaleOrig or 0.5
                effect._rhOrigEffectSpeed = nil
                effect._rhWasFrozen = false
            end
        end
    end
end

function RH_Cutter:onUpdateTick(dt, isActiveForInput, isActiveForInputIgnoreSelection, isSelected)
    if not self.isClient then
        return
    end
    local cutterSpec = self.spec_cutter
    local rhCutterSpec = self.spec_rh_Cutter
    if cutterSpec == nil or rhCutterSpec == nil then
        return
    end
    -- Skip parked/unattached idle headers with no active reel/effect overrides
    if self.getAttacherVehicle ~= nil and self:getAttacherVehicle() == nil
        and not rhCutterSpec._nativeReelStopped
        and not rhCutterSpec._effectsSuppressedForClog
        and not rhCutterSpec._effectsStoppedForReverse then
        return
    end
    local _perfDiag = RH_DiagnosticTool
    local _perfT0 = (_perfDiag and _perfDiag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil

    local isClogged, isReversing, _, combineSpec = getAttachedCombineState(self)
    local machineType = (combineSpec and combineSpec.machineType) or "grain"

    -- Native grain reel lifecycle control when clogged or clearing
    if machineType == "grain" then
        if isClogged and not isReversing then
            if not rhCutterSpec._nativeReelStopped then
                if self.onStopReel ~= nil then
                    self:onStopReel()
                end
                rhCutterSpec._nativeReelStopped = true
            end
            if self.reelStarted ~= nil then self.reelStarted = false end
            if cutterSpec.reelStarted ~= nil then cutterSpec.reelStarted = false end

            if Utils ~= nil and Utils.updateRotationNodes ~= nil then
                if self.cutterTurnedOnRotationNodes ~= nil then
                    Utils.updateRotationNodes(self.cutterTurnedOnRotationNodes, dt or 0, false)
                end
                if cutterSpec.cutterTurnedOnRotationNodes ~= nil and cutterSpec.cutterTurnedOnRotationNodes ~= self.cutterTurnedOnRotationNodes then
                    Utils.updateRotationNodes(cutterSpec.cutterTurnedOnRotationNodes, dt or 0, false)
                end
            end
            if Utils ~= nil and Utils.updateScrollers ~= nil then
                if self.cutterTurnedOnScrollers ~= nil then
                    Utils.updateScrollers(self.cutterTurnedOnScrollers, dt or 0, false)
                end
                if cutterSpec.cutterTurnedOnScrollers ~= nil and cutterSpec.cutterTurnedOnScrollers ~= self.cutterTurnedOnScrollers then
                    Utils.updateScrollers(cutterSpec.cutterTurnedOnScrollers, dt or 0, false)
                end
            end
        elseif rhCutterSpec._nativeReelStopped and not isClogged then
            local shouldRestart = self.getIsTurnedOn ~= nil and self:getIsTurnedOn()
            if shouldRestart then
                if self.onStartReel ~= nil then
                    self:onStartReel()
                end
                if self.reelStarted ~= nil then self.reelStarted = true end
                if cutterSpec.reelStarted ~= nil then cutterSpec.reelStarted = true end
            else
                if self.onStopReel ~= nil then
                    self:onStopReel()
                end
                if self.reelStarted ~= nil then self.reelStarted = false end
                if cutterSpec.reelStarted ~= nil then cutterSpec.reelStarted = false end
            end
            rhCutterSpec._nativeReelStopped = false
        end
    end

    -- Freeze crop ears/stalks inside the header at 0 speed while jammed, smoothly clear
    -- at positive speed during feeder reverse (no negative speed or startEffects spam),
    -- and reset shader state once when clearing completes so forage corn never glitches.
    if isClogged and not isReversing then
        freezeCutterEffectsTable(cutterSpec.cutterEffects, true)
        freezeCutterEffectsTable(cutterSpec.fillEffects, true)
        if cutterSpec.samples ~= nil and cutterSpec.samples.cut ~= nil and g_soundManager ~= nil and g_soundManager:getIsSamplePlaying(cutterSpec.samples.cut) then
            g_soundManager:stopSample(cutterSpec.samples.cut)
        end
        rhCutterSpec._effectsSuppressedForClog = true
    elseif isReversing then
        freezeCutterEffectsTable(cutterSpec.cutterEffects, false)
        freezeCutterEffectsTable(cutterSpec.fillEffects, false)
        if g_effectManager ~= nil then
            local recentCutActive = (cutterSpec.lastAreaBiggerZeroTime ~= nil and g_currentMission ~= nil and (cutterSpec.lastAreaBiggerZeroTime + 350 >= g_currentMission.time))
            if (not rhCutterSpec._effectsStoppedForReverse) or recentCutActive then
                if cutterSpec.cutterEffects ~= nil then
                    g_effectManager:stopEffects(cutterSpec.cutterEffects)
                end
                if cutterSpec.fillEffects ~= nil then
                    g_effectManager:stopEffects(cutterSpec.fillEffects)
                end
                rhCutterSpec._effectsStoppedForReverse = true
            end
        end
        if cutterSpec.samples ~= nil and cutterSpec.samples.cut ~= nil and g_soundManager ~= nil and g_soundManager:getIsSamplePlaying(cutterSpec.samples.cut) then
            g_soundManager:stopSample(cutterSpec.samples.cut)
        end
        rhCutterSpec._effectsSuppressedForClog = true
    elseif rhCutterSpec._effectsSuppressedForClog then
        rhCutterSpec._effectsSuppressedForClog = false
        rhCutterSpec._effectsStoppedForReverse = false
        freezeCutterEffectsTable(cutterSpec.cutterEffects, false)
        freezeCutterEffectsTable(cutterSpec.fillEffects, false)
        if g_effectManager ~= nil and g_effectManager.resetEffects ~= nil then
            if cutterSpec.cutterEffects ~= nil then
                g_effectManager:resetEffects(cutterSpec.cutterEffects)
            end
            if cutterSpec.fillEffects ~= nil then
                g_effectManager:resetEffects(cutterSpec.fillEffects)
            end
        end
    end
    if _perfT0 ~= nil then
        _perfDiag.perfSample("cutterTick", (getTimeSec() - _perfT0) * 1000.0)
    end
end

function RH_Cutter:onLoad(savegame)
    local modName = g_currentModName
        or (g_realisticHarvestManager and g_realisticHarvestManager.modName)
        or "FS25_RealisticHarvesting"
    local specName = string.format("spec_%s.rh_Cutter", modName)
    local spec = self[specName] or self.spec_rh_Cutter
    if spec == nil then
        spec = {}
    end
    self.spec_rh_Cutter = spec
    self.spec_rhm_Cutter = spec -- legacy external compat alias

    spec.originalTurnedOnByAttacherVehicle = true
    if self.spec_turnOnVehicle ~= nil then
        spec.originalTurnedOnByAttacherVehicle = self.spec_turnOnVehicle.turnedOnByAttacherVehicle
    end
end

function RH_Cutter:onPostLoad(savegame)
    self:updateIndependentLaunchState()
end

function RH_Cutter:onPostAttach(attacherVehicle, inputJointDescIndex, jointDescIndex)
    self:updateIndependentLaunchState(attacherVehicle)
end

function RH_Cutter:onPreDetach(attacherVehicle, implement)
    local spec = self.spec_rh_Cutter
    if spec and self.spec_turnOnVehicle and spec.originalTurnedOnByAttacherVehicle ~= nil then
        self.spec_turnOnVehicle.turnedOnByAttacherVehicle = spec.originalTurnedOnByAttacherVehicle
    end
end

function RH_Cutter:updateIndependentLaunchState(attacherVehicle)
    local spec = self.spec_rh_Cutter
    if not spec or not self.spec_turnOnVehicle then
        return
    end

    local isIndependentLaunchEnabled = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isIndependentLaunchEnabled = g_realisticHarvestManager.settings.enableIndependentLaunch == true
    end

    local carrier = attacherVehicle or (self.getRootVehicle and self:getRootVehicle())
    local isAttachedToCombine = false
    if carrier and carrier.spec_rh_Combine ~= nil then
        isAttachedToCombine = true
    elseif self.getAttacherVehicle and self:getAttacherVehicle() then
        local directAttacher = self:getAttacherVehicle()
        if directAttacher and (directAttacher.spec_rh_Combine ~= nil or (directAttacher.getRootVehicle and directAttacher:getRootVehicle().spec_rh_Combine ~= nil)) then
            isAttachedToCombine = true
        end
    end
    if not isAttachedToCombine and carrier and RH_Api and RH_Api.findCombine then
        local combine = RH_Api.findCombine(carrier)
        if combine ~= nil and (combine.spec_rh_Combine ~= nil or combine.spec_combine ~= nil) then
            isAttachedToCombine = true
        end
    end

    if isIndependentLaunchEnabled and isAttachedToCombine then
        self.spec_turnOnVehicle.turnedOnByAttacherVehicle = false
    else
        if spec.originalTurnedOnByAttacherVehicle ~= nil then
            self.spec_turnOnVehicle.turnedOnByAttacherVehicle = spec.originalTurnedOnByAttacherVehicle
        end
    end
end

rh_log("RH [Cutter]: RH: RH_Cutter specialization loaded!")
