-- EN: Controls native cutter, pickup, and particle visual effects during clogging and
--     hydraulic feeder reversal. Distinguishes a live crop-filled header table from an
--     already emptied header so partial-clog reversal emits clean dust without spawning
--     ghost stalks or triggering negative-speed fade-in artifacts.
-- UA: Керує штатними візуальними ефектами жатки, підбирача та пилу під час забивання
--     і гідравлічного реверсу. Розрізняє «живий» заповнений стіл і порожню жатку, щоб
--     частковий реверс не породжував «привидів» культури й артефактів fade-in.

RH_CutterReverseEffect = {}

local REVERSE_SPEED_FACTOR = 0.28
local PICKUP_REVERSE_FACTOR = 0.25
local ZERO_EPS = 0.000001
local VISUAL_LIVE_WINDOW_MS = 450

local function isParticleEffect(effect)
    return type(effect) == "table" and effect.particleSystem ~= nil
end

local function isPickupInEffect(effect)
    if type(effect) ~= "table" or effect.effectType == nil then
        return false
    end
    local et = string.upper(tostring(effect.effectType))
    return string.find(et, "PICKUPIN", 1, true) ~= nil
        or string.find(et, "PICKUP_IN", 1, true) ~= nil
end

local function isHeaderActivelyCutting(cutterSpec)
    return cutterSpec ~= nil
        and cutterSpec.lastAreaBiggerZeroTime ~= nil
        and g_currentMission ~= nil
        and (cutterSpec.lastAreaBiggerZeroTime + VISUAL_LIVE_WINDOW_MS >= g_currentMission.time)
end

local function isValidFillType(idx)
    if idx == nil or idx == 0 then
        return false
    end
    if FillType ~= nil and idx == FillType.UNKNOWN then
        return false
    end
    return true
end

local function resolveDustFillType(vis, combineSpec)
    if vis ~= nil and isValidFillType(vis.fillType) then
        return vis.fillType
    end
    if combineSpec ~= nil and isValidFillType(combineSpec.lastFillType) then
        return combineSpec.lastFillType
    end
    return nil
end

local function setParticleEffectsState(effectTable, shouldRun, fillType)
    if type(effectTable) ~= "table" then
        return
    end
    for _, effect in pairs(effectTable) do
        if isParticleEffect(effect) then
            if shouldRun then
                if fillType ~= nil and effect.setFillType ~= nil then
                    effect:setFillType(fillType)
                end
                local running = (effect.isRunning ~= nil and effect:isRunning())
                if not running then
                    if g_effectManager ~= nil and g_effectManager.startEffect ~= nil then
                        g_effectManager:startEffect(effect)
                    elseif effect.start ~= nil then
                        effect:start()
                    end
                end
            else
                if g_effectManager ~= nil and g_effectManager.stopEffect ~= nil then
                    g_effectManager:stopEffect(effect)
                elseif effect.stop ~= nil then
                    effect:stop()
                end
            end
        end
    end
end

local function installMotionPathFreezeHook(effectClass)
    if effectClass == nil or rawget(effectClass, "_rhFreezeHookInstalled") == true then
        return
    end
    local originalUpdate = rawget(effectClass, "update")
    if originalUpdate ~= nil then
        effectClass.update = function(effect, dt, ...)
            if effect ~= nil and effect._rhFreezeMotion == true then
                if effect._rhFreezePriming == true then
                    return originalUpdate(effect, dt, ...)
                end
                if effect._rhFreezeApplied ~= true then
                    effect._rhFreezePriming = true
                    originalUpdate(effect, 0, ...)
                    effect._rhFreezePriming = false
                    effect._rhFreezeApplied = true
                end
                return
            end
            return originalUpdate(effect, dt, ...)
        end
    end
    effectClass._rhFreezeHookInstalled = true
end

function RH_CutterReverseEffect.installHooks()
    installMotionPathFreezeHook(MotionPathEffect)
    installMotionPathFreezeHook(TypedMotionPathEffect)
    installMotionPathFreezeHook(CutterMotionPathEffect)
    installMotionPathFreezeHook(VariableMotionPathEffect)
    installMotionPathFreezeHook(MorphPositionEffect)
end

local function captureEffectForwardSpeed(effect)
    if type(effect) ~= "table" or isParticleEffect(effect) then
        return
    end
    local runtimeSpeed = effect.effectSpeedScale
    if effect._rhReverseSpeed ~= nil and runtimeSpeed ~= nil
        and math.abs(runtimeSpeed - effect._rhReverseSpeed) <= ZERO_EPS then
        runtimeSpeed = effect.effectSpeedScaleOrig
    end
    if runtimeSpeed == nil or math.abs(runtimeSpeed) <= ZERO_EPS then
        runtimeSpeed = effect.effectSpeedScaleOrig
    end
    if type(runtimeSpeed) == "number" and math.abs(runtimeSpeed) > ZERO_EPS then
        effect._rhForwardEffectSpeedScale = runtimeSpeed
    end
end

local function captureVisualState(cutter, cutterSpec, rhCutterSpec)
    local fruitType = cutterSpec.currentInputFruitType
    if fruitType == nil or (FruitType ~= nil and fruitType == FruitType.UNKNOWN) then
        return
    end
    if cutterSpec.lastValidInputFruitType ~= nil and fruitType ~= cutterSpec.lastValidInputFruitType then
        return
    end
    if not isHeaderActivelyCutting(cutterSpec) then
        return
    end
    if cutter.getTestAreaWidthByWorkAreaIndex == nil then
        return
    end

    local curMinX, curMaxX, testMinX, testMaxX, isValid = cutter:getTestAreaWidthByWorkAreaIndex(1)
    if curMinX == nil or curMaxX == nil
        or curMinX == -math.huge or curMaxX == math.huge
        or isValid == false then
        return
    end

    if (cutterSpec.movingDirection or 0) > 0 then
        curMinX = -curMinX
        curMaxX = -curMaxX
        if curMaxX < curMinX then
            curMinX, curMaxX = curMaxX, curMinX
        end
    end

    local minAlpha = (testMinX ~= nil and testMinX ~= 0) and (curMinX / testMinX) or 0
    local maxAlpha = (testMaxX ~= nil and testMaxX ~= 0) and (curMaxX / testMaxX) or 0

    local vis = rhCutterSpec._rhVisual
    if vis == nil then
        vis = {}
        rhCutterSpec._rhVisual = vis
    end
    vis.fruitType = fruitType
    vis.fillType = cutterSpec.currentInputFillType or (FillType ~= nil and FillType.UNKNOWN) or 0
    vis.growthState = cutterSpec.currentGrowthState or 0
    vis.minX = curMinX
    vis.maxX = curMaxX
    vis.minAlpha = minAlpha
    vis.maxAlpha = maxAlpha
end

function RH_CutterReverseEffect.captureForward(cutter)
    local cutterSpec = cutter ~= nil and cutter.spec_cutter or nil
    local rhCutterSpec = cutter ~= nil and cutter.spec_rh_Cutter or nil
    if cutterSpec == nil or rhCutterSpec == nil then
        return
    end

    if type(cutterSpec.cutterEffects) == "table" then
        for _, effect in pairs(cutterSpec.cutterEffects) do
            captureEffectForwardSpeed(effect)
        end
    end

    if type(cutterSpec.fillEffects) == "table" then
        for _, effect in pairs(cutterSpec.fillEffects) do
            if isPickupInEffect(effect) then
                captureEffectForwardSpeed(effect)
            end
        end
    end

    if isHeaderActivelyCutting(cutterSpec) then
        captureVisualState(cutter, cutterSpec, rhCutterSpec)
        rhCutterSpec._rhTableHasCrop = true
    else
        -- Keep _rhVisual intact so dust_only mode can still tint smokeEmitter by last crop
        rhCutterSpec._rhTableHasCrop = false
    end
end

local function restoreEffectTable(effectTable)
    if type(effectTable) ~= "table" then
        return
    end
    for _, effect in pairs(effectTable) do
        if type(effect) == "table" then
            effect._rhFreezeMotion = false
            effect._rhFreezeApplied = false
            effect._rhFreezePriming = false
            effect._rhReverseSpeed = nil

            if effect._rhForwardEffectSpeedScale ~= nil then
                effect.effectSpeedScale = effect._rhForwardEffectSpeedScale
                effect._rhForwardEffectSpeedScale = nil
            elseif effect.effectSpeedScaleOrig ~= nil then
                effect.effectSpeedScale = effect.effectSpeedScaleOrig
            end

            if effect._rhOriginalSpeedScale ~= nil then
                effect.speedScale = effect._rhOriginalSpeedScale
                effect._rhOriginalSpeedScale = nil
            end

            if effect._rhOriginalLastVehicleSpeed ~= nil then
                if effect.setLastVehicleSpeed ~= nil then
                    effect:setLastVehicleSpeed(effect._rhOriginalLastVehicleSpeed)
                else
                    effect.lastVehicleSpeed = effect._rhOriginalLastVehicleSpeed
                end
                effect._rhOriginalLastVehicleSpeed = nil
            end

            if effect._rhBaseEffectDensityScale ~= nil then
                effect.effectDensityScale = effect._rhBaseEffectDensityScale
                effect._rhBaseEffectDensityScale = nil
            end
            if effect._rhBaseEffectDensityScaleSetting ~= nil then
                effect.effectDensityScaleSetting = effect._rhBaseEffectDensityScaleSetting
                effect._rhBaseEffectDensityScaleSetting = nil
            end
            if effect._rhBaseMinDensity ~= nil then
                effect.minDensity = effect._rhBaseMinDensity
                effect._rhBaseMinDensity = nil
            end
            effect._rhDensityOverrideActive = nil
        end
    end
end

local function applyDensityScale(effect, clogNorm, densityFactor)
    if effect._rhBaseEffectDensityScale == nil and effect.effectDensityScale ~= nil then
        effect._rhBaseEffectDensityScale = effect.effectDensityScale
    end
    if effect._rhBaseEffectDensityScaleSetting == nil and effect.effectDensityScaleSetting ~= nil then
        effect._rhBaseEffectDensityScaleSetting = effect.effectDensityScaleSetting
    end
    if effect._rhBaseMinDensity == nil and effect.minDensity ~= nil then
        effect._rhBaseMinDensity = effect.minDensity
    end

    if effect._rhBaseEffectDensityScale ~= nil then
        effect.effectDensityScale = effect._rhBaseEffectDensityScale * densityFactor
    end
    if effect._rhBaseEffectDensityScaleSetting ~= nil then
        effect.effectDensityScaleSetting = effect._rhBaseEffectDensityScaleSetting * densityFactor
    end
    if effect._rhBaseMinDensity ~= nil then
        effect.minDensity = math.min(1.0, effect._rhBaseMinDensity + (1.0 - effect._rhBaseMinDensity) * clogNorm)
    end
    effect.lastDensityReal = densityFactor
    effect.lastDensity = densityFactor
    effect._rhDensityOverrideActive = true
end

local function applyReverseSpeed(effect, factor)
    local forwardSpeed = effect._rhForwardEffectSpeedScale
    if forwardSpeed == nil or math.abs(forwardSpeed) <= ZERO_EPS then
        forwardSpeed = effect.effectSpeedScaleOrig
    end
    if (forwardSpeed == nil or math.abs(forwardSpeed) <= ZERO_EPS)
        and type(effect.effectSpeedScale) == "number"
        and math.abs(effect.effectSpeedScale) > ZERO_EPS then
        forwardSpeed = effect.effectSpeedScale
    end

    if type(forwardSpeed) == "number" and math.abs(forwardSpeed) > ZERO_EPS then
        effect._rhForwardEffectSpeedScale = forwardSpeed
        local revSpeed = -forwardSpeed * factor
        effect._rhReverseSpeed = revSpeed
        effect.effectSpeedScale = revSpeed
        if effect._rhOriginalSpeedScale ~= nil then
            effect.speedScale = effect._rhOriginalSpeedScale
            effect._rhOriginalSpeedScale = nil
        end
        if effect._rhOriginalLastVehicleSpeed ~= nil then
            if effect.setLastVehicleSpeed ~= nil then
                effect:setLastVehicleSpeed(effect._rhOriginalLastVehicleSpeed)
            else
                effect.lastVehicleSpeed = effect._rhOriginalLastVehicleSpeed
            end
            effect._rhOriginalLastVehicleSpeed = nil
        end
        effect._rhFreezeMotion = false
        effect._rhFreezeApplied = false
        effect._rhFreezePriming = false
    else
        -- Effects without effectSpeedScale (e.g. MorphPositionEffect) freeze safely
        effect._rhFreezeMotion = true
    end
end

local function freezeSingleEffect(effect)
    effect._rhFreezeMotion = true
    if effect.lastVehicleSpeed ~= nil and effect._rhOriginalLastVehicleSpeed == nil then
        effect._rhOriginalLastVehicleSpeed = effect.lastVehicleSpeed
    end
    if effect.setLastVehicleSpeed ~= nil then
        effect:setLastVehicleSpeed(0)
    elseif effect.lastVehicleSpeed ~= nil then
        effect.lastVehicleSpeed = 0
    end
    if effect.speedScale ~= nil then
        if effect._rhOriginalSpeedScale == nil then
            effect._rhOriginalSpeedScale = effect.speedScale
        end
        effect.speedScale = 0
    end
end

local function applyCapturedVisual(cutterSpec, vis)
    if vis == nil or cutterSpec.cutterEffects == nil or g_effectManager == nil then
        return
    end
    if vis.fruitType == nil or (FruitType ~= nil and vis.fruitType == FruitType.UNKNOWN) then
        return
    end
    if g_effectManager.setEffectTypeInfo ~= nil then
        g_effectManager:setEffectTypeInfo(
            cutterSpec.cutterEffects,
            vis.fillType or (FillType ~= nil and FillType.UNKNOWN) or 0,
            vis.fruitType,
            vis.growthState or 0
        )
    end
    if vis.minX ~= nil and vis.maxX ~= nil and g_effectManager.setMinMaxWidth ~= nil then
        g_effectManager:setMinMaxWidth(
            cutterSpec.cutterEffects,
            vis.minX,
            vis.maxX,
            vis.minAlpha or 0,
            vis.maxAlpha or 0,
            false
        )
    end
    if g_effectManager.startEffects ~= nil then
        g_effectManager:startEffects(cutterSpec.cutterEffects)
    end
end

local function hasPickupInEffects(fillEffects)
    if type(fillEffects) ~= "table" then
        return false
    end
    for _, effect in pairs(fillEffects) do
        if isPickupInEffect(effect) then
            return true
        end
    end
    return false
end

local function resolveClogLevel(combineSpec)
    local clogLevel = 50
    if combineSpec ~= nil then
        if combineSpec.cloggingSystem ~= nil and combineSpec.cloggingSystem.getLevel ~= nil then
            clogLevel = combineSpec.cloggingSystem:getLevel() or clogLevel
        elseif combineSpec.cloggingSystem ~= nil
            and type(combineSpec.cloggingSystem.clogLevel) == "number" then
            clogLevel = combineSpec.cloggingSystem.clogLevel
        elseif combineSpec.data ~= nil and type(combineSpec.data.clogLevel) == "number" then
            clogLevel = combineSpec.data.clogLevel
        end
    end
    return clogLevel
end

function RH_CutterReverseEffect.restore(cutter, resetEffects, skipEngineEffects)
    local cutterSpec = cutter ~= nil and cutter.spec_cutter or nil
    local rhCutterSpec = cutter ~= nil and cutter.spec_rh_Cutter or nil
    local skipEngine = (skipEngineEffects == true)
        or (cutter ~= nil and (cutter.isDeleting == true or cutter.isDeleted == true))
    if cutterSpec ~= nil then
        if not skipEngine then
            setParticleEffectsState(cutterSpec.cutterEffects, false, nil)
            setParticleEffectsState(cutterSpec.fillEffects, false, nil)
        end
        restoreEffectTable(cutterSpec.cutterEffects)
        restoreEffectTable(cutterSpec.fillEffects)
        if resetEffects and not skipEngine and g_effectManager ~= nil and g_effectManager.resetEffects ~= nil then
            if cutterSpec.cutterEffects ~= nil then
                g_effectManager:resetEffects(cutterSpec.cutterEffects)
            end
            if cutterSpec.fillEffects ~= nil then
                g_effectManager:resetEffects(cutterSpec.fillEffects)
            end
        end
    end
    if rhCutterSpec ~= nil then
        rhCutterSpec._rhEffectOverrideActive = false
        rhCutterSpec._rhFillStoppedForReverse = false
        rhCutterSpec._rhReverseMode = nil
        rhCutterSpec._rhWasFrozenTable = false
        rhCutterSpec._rhTableHasCrop = false
    end
end

function RH_CutterReverseEffect.stop(cutter, resetEffects)
    RH_CutterReverseEffect.restore(cutter, resetEffects)
end

function RH_CutterReverseEffect.delete(cutter)
    RH_CutterReverseEffect.restore(cutter, true)
    local rhCutterSpec = cutter ~= nil and cutter.spec_rh_Cutter or nil
    if rhCutterSpec ~= nil then
        rhCutterSpec._rhVisual = nil
    end
end

function RH_CutterReverseEffect.update(cutter, combine, combineSpec, isClogged, allowReverse)
    if cutter == nil or not cutter.isClient then
        return
    end
    local cutterSpec = cutter.spec_cutter
    local rhCutterSpec = cutter.spec_rh_Cutter
    if cutterSpec == nil or rhCutterSpec == nil then
        return
    end

    RH_CutterReverseEffect.installHooks()

    -- Case 1: Normal operation — restore BEFORE capturing forward baseline
    if not isClogged and not allowReverse then
        if rhCutterSpec._rhEffectOverrideActive then
            local shouldReset = (rhCutterSpec._rhReverseMode == "live")
                or (rhCutterSpec._rhWasFrozenTable == true)
            RH_CutterReverseEffect.restore(cutter, shouldReset)
        end
        RH_CutterReverseEffect.captureForward(cutter)
        return
    end

    rhCutterSpec._rhEffectOverrideActive = true
    local vis = rhCutterSpec._rhVisual
    local dustFill = resolveDustFillType(vis, combineSpec)

    -- Case 2: Actively reversing (Right Shift + B)
    if allowReverse then
        -- Latch reverse mode ONCE on entry so state stays coherent for the whole hold
        if rhCutterSpec._rhReverseMode == nil then
            local hasLiveTable = (rhCutterSpec._rhTableHasCrop == true)
                or isHeaderActivelyCutting(cutterSpec)
            rhCutterSpec._rhReverseMode = hasLiveTable and "live" or "dust_only"
        end

        if rhCutterSpec._rhReverseMode == "live" then
            rhCutterSpec._rhFillStoppedForReverse = false
            applyCapturedVisual(cutterSpec, vis)

            local clogLevel = resolveClogLevel(combineSpec)
            local clogNorm = math.max(0.0, math.min(1.0, clogLevel / 100.0))
            local densityFactor = 0.45 + 1.35 * (clogNorm ^ 0.9)

            if type(cutterSpec.cutterEffects) == "table" then
                for _, effect in pairs(cutterSpec.cutterEffects) do
                    if type(effect) == "table" and not isParticleEffect(effect) then
                        applyDensityScale(effect, clogNorm, densityFactor)
                        applyReverseSpeed(effect, REVERSE_SPEED_FACTOR)
                    end
                end
            end

            if cutterSpec.fillEffects ~= nil then
                if hasPickupInEffects(cutterSpec.fillEffects) then
                    if g_effectManager ~= nil and g_effectManager.startEffects ~= nil then
                        g_effectManager:startEffects(cutterSpec.fillEffects)
                    end
                    for _, effect in pairs(cutterSpec.fillEffects) do
                        if isPickupInEffect(effect) then
                            applyReverseSpeed(effect, PICKUP_REVERSE_FACTOR)
                        end
                    end
                elseif not rhCutterSpec._rhFillStoppedForReverse and g_effectManager ~= nil then
                    local clearFn = g_effectManager.resetEffects or g_effectManager.stopEffects
                    if clearFn ~= nil then
                        clearFn(g_effectManager, cutterSpec.fillEffects)
                    end
                    rhCutterSpec._rhFillStoppedForReverse = true
                end
            end
        end

        -- Both "live" and "dust_only" emit native header dust/chaff ParticleEffects cleanly
        setParticleEffectsState(cutterSpec.cutterEffects, true, dustFill)
        setParticleEffectsState(cutterSpec.fillEffects, true, dustFill)
        return
    end

    -- Case 3: Blocked and stationary (100% hard jam)
    rhCutterSpec._rhReverseMode = nil
    local hasLiveTable = (rhCutterSpec._rhTableHasCrop == true)
        or isHeaderActivelyCutting(cutterSpec)

    if hasLiveTable then
        rhCutterSpec._rhTableHasCrop = true
        rhCutterSpec._rhWasFrozenTable = true
        applyCapturedVisual(cutterSpec, vis)
    end

    if type(cutterSpec.cutterEffects) == "table" then
        for _, effect in pairs(cutterSpec.cutterEffects) do
            if type(effect) == "table" and not isParticleEffect(effect) then
                freezeSingleEffect(effect)
            end
        end
    end
    setParticleEffectsState(cutterSpec.cutterEffects, false, nil)

    if cutterSpec.fillEffects ~= nil then
        for _, effect in pairs(cutterSpec.fillEffects) do
            if isPickupInEffect(effect) then
                freezeSingleEffect(effect)
                if effect.effectSpeedScale ~= nil then
                    effect.effectSpeedScale = 0
                end
            end
        end
        setParticleEffectsState(cutterSpec.fillEffects, false, nil)
        if hasLiveTable and g_effectManager ~= nil and g_effectManager.stopEffects ~= nil then
            g_effectManager:stopEffects(cutterSpec.fillEffects)
        end
    end
end

RH_CutterReverseEffect.installHooks()
rh_log("RH [CutterReverseEffect]: live-vs-empty motion-path controller loaded!")
