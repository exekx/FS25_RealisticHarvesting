-- EN: RH_Cutter — vehicle specialization for cutters / headers.
--     Provides native independent header launch control and header blocking/reverse
--     visuals & animations during harvester clogging events.
-- UA: RH_Cutter — спеціалізація техніки для жаток.
--     Забезпечує роздільний запуск жатки, а також зупинку мотовила/робочої зони
--     та реверсну анімацію шнеків і маси під час забивання/очищення комбайна.

RH_Cutter = {}
RH_Cutter._globalHooksInstalled = false
RH_Cutter.REVERSE_ANIM_SPEED_SCALE = -0.55

local function reverseNodeSpeedFunc()
    return RH_Cutter.REVERSE_ANIM_SPEED_SCALE
end

local function stoppedNodeSpeedFunc()
    return 0.0
end

local function isExcludedKnifeName(name)
    if type(name) ~= "string" then
        return false
    end
    local lower = string.lower(name)
    return string.find(lower, "knife", 1, true) ~= nil
        or string.find(lower, "blade", 1, true) ~= nil
        or string.find(lower, "sickle", 1, true) ~= nil
end

local function isHeaderFolded(combine, cutter)
    if RH_Combine and RH_Combine.isCutterFoldedForTransit then
        return RH_Combine.isCutterFoldedForTransit(combine, cutter) == true
    end
    return cutter ~= nil and cutter.spec_foldable ~= nil and cutter.getIsUnfolded ~= nil and not cutter:getIsUnfolded()
end

function RH_Cutter.canReverseHardBlockage()
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if settings ~= nil and settings.cloggingMode ~= nil and RH_CloggingSystem ~= nil then
        return settings.cloggingMode == RH_CloggingSystem.MODE_REVERSE
    end
    return true
end

function RH_Cutter.applyAnimationNodesMode(nodes, mode, isVehicleTurnedOn)
    if type(nodes) ~= "table" or #nodes == 0 then
        return
    end
    if mode == "reverse" then
        for i = 1, #nodes do
            local anim = nodes[i]
            if anim ~= nil then
                local nodeName = (anim.rootNode ~= nil and getName ~= nil) and getName(anim.rootNode) or nil
                local isShake = (ShakeAnimation ~= nil and anim.isa ~= nil and anim:isa(ShakeAnimation))
                if not anim._rhSpeedFuncSaved then
                    anim._rhOrigSpeedFunc = anim.speedFunc
                    anim._rhSpeedFuncSaved = true
                end
                if isExcludedKnifeName(nodeName) or isShake then
                    anim.speedFunc = stoppedNodeSpeedFunc
                else
                    anim.speedFunc = reverseNodeSpeedFunc
                end
            end
        end
        if g_animationManager ~= nil and g_animationManager.startAnimations ~= nil then
            g_animationManager:startAnimations(nodes)
        end
    elseif mode == "stopped" then
        for i = 1, #nodes do
            local anim = nodes[i]
            if anim ~= nil then
                if not anim._rhSpeedFuncSaved then
                    anim._rhOrigSpeedFunc = anim.speedFunc
                    anim._rhSpeedFuncSaved = true
                end
                anim.speedFunc = stoppedNodeSpeedFunc
            end
        end
        if g_animationManager ~= nil and g_animationManager.stopAnimations ~= nil then
            g_animationManager:stopAnimations(nodes)
        end
    else
        for i = 1, #nodes do
            local anim = nodes[i]
            if anim ~= nil and anim._rhSpeedFuncSaved then
                anim.speedFunc = anim._rhOrigSpeedFunc
                anim._rhOrigSpeedFunc = nil
                anim._rhSpeedFuncSaved = nil
            end
        end
        if g_animationManager ~= nil then
            if isVehicleTurnedOn and g_animationManager.startAnimations ~= nil then
                g_animationManager:startAnimations(nodes)
            elseif g_animationManager.stopAnimations ~= nil then
                g_animationManager:stopAnimations(nodes)
            end
        end
    end
end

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
    local reverseLocked = isClogged and not RH_Cutter.canReverseHardBlockage()
    local canRevMotion = (RH_Combine ~= nil and RH_Combine.canReverseFeederMotion ~= nil
        and RH_Combine.canReverseFeederMotion(combine) == true) or (spd < 1.2)
    local isReversing = (not reverseLocked) and (cLevel > 0) and (
        (spec.data and spec.data.isClogReversing == true)
        or (spec.cloggingSystem and spec.cloggingSystem.isActivelyReversing == true)
        or (spec.isHoldingReverseFeeder == true and canRevMotion)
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
                        return -baseDir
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
                if self == nil or not self.isClient or self.spec_rh_Cutter == nil or self.spec_cutter == nil then
                    return
                end
                local isClogged, isReversing, combine = getAttachedCombineState(self)
                local allowReverse = isReversing and not isHeaderFolded(combine, self)
                if isClogged or allowReverse then
                    RH_Cutter.applyTurnedOnReelPhase(self, allowReverse)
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
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getCanBeTurnedOn", RH_Cutter.getCanBeTurnedOn)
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
    SpecializationUtil.registerEventListener(vehicleType, "onDelete", RH_Cutter)
end

function RH_Cutter:getCanBeTurnedOn(superFunc)
    local isClogged = getAttachedCombineState(self)
    if isClogged then
        if self.isClient and g_currentMission and g_currentMission.showBlinkingWarning
            and self.getIsActiveForInput and self:getIsActiveForInput(true) then
            local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
            local isRealistic = settings and settings.cloggingMode == 3
            local key = isRealistic and "rh_clog_warn_blocked_foot" or "rh_clog_warn_blocked_reverse"
            local fallback = isRealistic
                and "Thresher jammed! Exit cab and clear feeder manually!"
                or "Thresher jammed! Hold RShift+B to reverse feeder!"
            local msg = (g_i18n and g_i18n:hasText(key) and g_i18n:getText(key)) or fallback
            g_currentMission:showBlinkingWarning(msg, 2500)
        end
        return false
    end
    return superFunc(self)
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
        if not isHeaderFolded(combine, self) then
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
        if name ~= nil and not isExcludedKnifeName(name) then
            local lower = string.lower(name)
            if string.find(lower, "reel", 1, true) ~= nil
                or string.find(lower, "spike", 1, true) ~= nil
                or string.find(lower, "auger", 1, true) ~= nil
                or string.find(lower, "drum", 1, true) ~= nil
                or string.find(lower, "belt", 1, true) ~= nil
                or string.find(lower, "feeder", 1, true) ~= nil
                or string.find(lower, "chain", 1, true) ~= nil
                or string.find(lower, "turn", 1, true) ~= nil then
                if anim._rhOrigSpeed == nil then
                    anim._rhOrigSpeed = anim.speedScale or anim.turnedOnSpeedScale or 1.0
                end
                if isReversing then
                    local revSpd = -math.max(0.25, math.abs(anim._rhOrigSpeed) * math.abs(RH_Cutter.REVERSE_ANIM_SPEED_SCALE))
                    local needsStart = (prevMode ~= "reverse")
                        or (vehicle.getIsAnimationPlaying ~= nil and not vehicle:getIsAnimationPlaying(name))
                    if needsStart and vehicle.playAnimation ~= nil and vehicle.getAnimationTime ~= nil then
                        local curT = vehicle:getAnimationTime(name) or 0.0
                        if curT <= 0.001 then
                            curT = 1.0
                        end
                        vehicle:playAnimation(name, revSpd, curT, true, false)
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
                if vehicle.playAnimation ~= nil and vehicle.getIsAnimationPlaying ~= nil and not vehicle:getIsAnimationPlaying(name) then
                    local curT = (vehicle.getAnimationTime ~= nil and vehicle:getAnimationTime(name)) or 0.0
                    vehicle:playAnimation(name, anim._rhOrigSpeed, curT, true, false)
                end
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

function RH_Cutter:onUpdateTick(dt, isActiveForInput, isActiveForInputIgnoreSelection, isSelected)
    if not self.isClient then
        return
    end
    local cutterSpec = self.spec_cutter
    local rhCutterSpec = self.spec_rh_Cutter
    if cutterSpec == nil or rhCutterSpec == nil then
        return
    end
    -- Skip parked/unattached idle headers with no active reel/effect/animation overrides
    if self.getAttacherVehicle ~= nil and self:getAttacherVehicle() == nil
        and not rhCutterSpec._nativeReelStopped
        and not rhCutterSpec._animNodesMode
        and not rhCutterSpec._rhEffectOverrideActive then
        return
    end
    local _perfDiag = RH_DiagnosticTool
    local _perfT0 = (_perfDiag and _perfDiag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil

    local isClogged, isReversing, combine, combineSpec = getAttachedCombineState(self)
    local machineType = (combineSpec and combineSpec.machineType) or "grain"
    local allowReverse = isReversing and not isHeaderFolded(combine, self)

    -- Reverse/stop/restore FS25 AnimationManager nodes (drums, augers, conveyor belts, corn rollers)
    local desiredAnimMode = nil
    if allowReverse then
        desiredAnimMode = "reverse"
    elseif isClogged then
        desiredAnimMode = "stopped"
    end
    local turnOnSpec = self.spec_turnOnVehicle
    local cutterNodes = cutterSpec.animationNodes
    local turnOnNodes = turnOnSpec and turnOnSpec.animationNodes or nil
    local needReapplyReverse = (desiredAnimMode == "reverse")
        and (g_animationManager ~= nil and g_animationManager.areAnimationsRunning ~= nil)
        and (cutterNodes ~= nil and #cutterNodes > 0 and not g_animationManager:areAnimationsRunning(cutterNodes))
    if desiredAnimMode ~= rhCutterSpec._animNodesMode or needReapplyReverse then
        local modeToApply = desiredAnimMode or "normal"
        local isTurnedOn = (self.getIsTurnedOn ~= nil and self:getIsTurnedOn() == true)
        RH_Cutter.applyAnimationNodesMode(cutterNodes, modeToApply, isTurnedOn)
        RH_Cutter.applyAnimationNodesMode(turnOnNodes, modeToApply, isTurnedOn)
        rhCutterSpec._animNodesMode = desiredAnimMode
    end

    -- Native grain reel lifecycle control when clogged or clearing
    if machineType == "grain" then
        if isClogged and not allowReverse then
            if not rhCutterSpec._nativeReelStopped then
                if self.onStopReel ~= nil then
                    self:onStopReel()
                end
                rhCutterSpec._nativeReelStopped = true
            end
            if self.reelStarted ~= nil then self.reelStarted = false end
            if cutterSpec.reelStarted ~= nil then cutterSpec.reelStarted = false end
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

    -- Control native full-width cutter/pickup motion-path effects (freeze when jammed,
    -- reverse captured direction & growth state when clearing, restore cleanly once free).
    if RH_CutterReverseEffect ~= nil then
        RH_CutterReverseEffect.update(self, combine, combineSpec, isClogged, allowReverse)
    end
    if (isClogged or allowReverse)
        and cutterSpec.samples ~= nil and cutterSpec.samples.cut ~= nil
        and g_soundManager ~= nil and g_soundManager:getIsSamplePlaying(cutterSpec.samples.cut) then
        g_soundManager:stopSample(cutterSpec.samples.cut)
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

local function resetCutterAnimOverrides(self)
    local spec = self.spec_rh_Cutter
    if spec == nil then
        return
    end
    if spec._animNodesMode ~= nil then
        local isTurnedOn = (self.getIsTurnedOn ~= nil and self:getIsTurnedOn() == true)
        if self.spec_cutter ~= nil then
            RH_Cutter.applyAnimationNodesMode(self.spec_cutter.animationNodes, "normal", isTurnedOn)
        end
        if self.spec_turnOnVehicle ~= nil then
            RH_Cutter.applyAnimationNodesMode(self.spec_turnOnVehicle.animationNodes, "normal", isTurnedOn)
        end
        spec._animNodesMode = nil
    end
    if spec._wasReelControlled then
        RH_Cutter.restoreTurnedOnReelPhase(self)
    end
end

function RH_Cutter:onPreDetach(attacherVehicle, implement)
    resetCutterAnimOverrides(self)
    if RH_CutterReverseEffect ~= nil then
        RH_CutterReverseEffect.restore(self, true)
    end
    if self.spec_rh_Cutter ~= nil then
        self.spec_rh_Cutter._rhVisual = nil
    end
    local spec = self.spec_rh_Cutter
    if spec and self.spec_turnOnVehicle and spec.originalTurnedOnByAttacherVehicle ~= nil then
        self.spec_turnOnVehicle.turnedOnByAttacherVehicle = spec.originalTurnedOnByAttacherVehicle
    end
end

function RH_Cutter:onDelete()
    resetCutterAnimOverrides(self)
    if RH_CutterReverseEffect ~= nil then
        RH_CutterReverseEffect.restore(self, false, true)
    end
    if self.spec_rh_Cutter ~= nil then
        self.spec_rh_Cutter._rhVisual = nil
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
