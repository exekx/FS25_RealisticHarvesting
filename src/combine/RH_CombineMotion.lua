-- EN: Vehicle motion, hierarchy, cutter geometry/state, and AI-worker helpers for RH_Combine.
-- UA: Допоміжні функції руху, ієрархії, геометрії/стану жаток та ШІ-помічника для RH_Combine.

RH_Combine = RH_Combine or {}

-- Pre-allocated reusable table for zero-allocation cutter resolution in hot loops
local _reusableCuttersList = {}

---EN: Returns true if a local player, MP player, or AI worker is currently occupying or operating this combine.
---UA: Повертає true, якщо локальний гравець, гравець у МП або ШІ-помічник зараз перебуває в комбайні чи керує ним.
function RH_Combine.isCombineOccupiedOrActive(vehicle, carrier)
    if vehicle == nil then
        return false
    end
    if (vehicle.getIsEntered ~= nil and vehicle:getIsEntered())
        or (vehicle.spec_enterable ~= nil and vehicle.spec_enterable.isEntered == true)
        or (vehicle.getIsControlled ~= nil and vehicle:getIsControlled())
        or RH_Combine.isAiWorkerActive(vehicle) then
        return true
    end
    local root = vehicle.rootVehicle
    if root ~= nil and root ~= vehicle then
        if (root.getIsEntered ~= nil and root:getIsEntered())
            or (root.spec_enterable ~= nil and root.spec_enterable.isEntered == true)
            or (root.getIsControlled ~= nil and root:getIsControlled())
            or RH_Combine.isAiWorkerActive(root) then
            return true
        end
    end
    if carrier ~= nil and carrier ~= vehicle and carrier ~= root then
        if (carrier.getIsEntered ~= nil and carrier:getIsEntered())
            or (carrier.spec_enterable ~= nil and carrier.spec_enterable.isEntered == true)
            or (carrier.getIsControlled ~= nil and carrier:getIsControlled())
            or RH_Combine.isAiWorkerActive(carrier) then
            return true
        end
    end
    return false
end

function RH_Combine.hasBunkerCrop(vehicle)
    if vehicle == nil or vehicle.spec_combine == nil or vehicle.getFillUnitFillLevel == nil then
        return false
    end
    local fillUnitIndex = vehicle.spec_combine.fillUnitIndex
    if fillUnitIndex == nil or fillUnitIndex == 0 then
        return false
    end
    if vehicle.getFillUnitCapacity ~= nil and (vehicle:getFillUnitCapacity(fillUnitIndex) or 0) <= 0 then
        return false
    end
    return (vehicle:getFillUnitFillLevel(fillUnitIndex) or 0) > 1.0
end

function RH_Combine.getMotorizedCarrier(vehicle)
    if not vehicle then return nil end
    if vehicle.spec_motorized and vehicle.spec_motorized.motor then
        return vehicle
    end
    local root = vehicle.rootVehicle or (vehicle.getRootVehicle and vehicle:getRootVehicle())
    if root and root.spec_motorized and root.spec_motorized.motor then
        return root
    end
    local attacher = vehicle.attacherVehicle or (vehicle.getAttacherVehicle and vehicle:getAttacherVehicle())
    if attacher and attacher.spec_motorized and attacher.spec_motorized.motor then
        return attacher
    end
    return vehicle
end

---EN: Resolves all active cutting headers attached directly to the combine or to its motorized carrier vehicle.
---UA: Визначає всі активні жатки, приєднані безпосередньо до комбайна або до його тягача-носія.
function RH_Combine.getAllAttachedCutters(vehicle, outTable)
    if RH_DiagnosticTool and RH_DiagnosticTool.isPerfEnabled == true then
        RH_DiagnosticTool.perfCount("cutterScan", 1)
    end
    local result = outTable or _reusableCuttersList
    for k in pairs(result) do
        result[k] = nil
    end

    if not vehicle then
        return result
    end

    -- 1. Direct attached cutters on combine (standard harvester setup)
    local spec_combine = vehicle.spec_combine
    if spec_combine and spec_combine.attachedCutters then
        for cutter, _ in pairs(spec_combine.attachedCutters) do
            if cutter and cutter.rootNode then
                result[cutter] = true
            end
        end
    end

    -- 2. Direct attached implements on combine
    if vehicle.getAttachedImplements then
        for _, impl in pairs(vehicle:getAttachedImplements()) do
            local obj = impl.object
            if obj and (obj.spec_cutter ~= nil or obj.spec_forageHarvesterCutter ~= nil or obj.spec_forageCutter ~= nil) then
                result[obj] = true
            end
        end
    end

    -- 3. Self-propelled integrated cutter (specialized harvesters)
    if vehicle.spec_cutter then
        result[vehicle] = true
    end

    -- 4. Modular carrier and system vehicle traversal (e.g. gantry carrier vehicle with mounted combine module)
    local carrier = RH_Combine.getMotorizedCarrier(vehicle)
    if carrier and carrier ~= vehicle and carrier.getAttachedImplements then
        for _, impl in pairs(carrier:getAttachedImplements()) do
            local obj = impl.object
            if obj and obj ~= vehicle then
                if obj.spec_cutter ~= nil or obj.spec_forageHarvesterCutter ~= nil or obj.spec_forageCutter ~= nil then
                    result[obj] = true
                elseif obj.getAttachedImplements then
                    -- Check for intermediate adapter/feeder frames attached to carrier
                    for _, subImpl in pairs(obj:getAttachedImplements()) do
                        local subObj = subImpl.object
                        if subObj and (subObj.spec_cutter ~= nil or subObj.spec_forageHarvesterCutter ~= nil or subObj.spec_forageCutter ~= nil) then
                            result[subObj] = true
                        end
                    end
                end
            end
        end
    end

    return result
end

local function isUnitExternalAiActive(unit)
    if unit == nil then return false end
    -- Prefer authoritative getter when available so stale table flags cannot override an inactive state.
    if unit.getIsCpActive ~= nil then
        return unit:getIsCpActive() == true
    end
    if unit.cp and (unit.cp.isDriving == true or unit.cp.isFieldWorkActive == true) then
        return true
    end
    if unit.spec_courseplay and (unit.spec_courseplay.isDriving == true or unit.spec_courseplay.isFieldWorkActive == true) then
        return true
    end
    return false
end

local function isUnitVanillaFieldWorkerActive(unit)
    if unit == nil then return false end
    local fieldWorkActive = (unit.getIsFieldWorkActive ~= nil and unit:getIsFieldWorkActive() == true)
        or (unit.spec_aiFieldWorker ~= nil and unit.spec_aiFieldWorker.isActive == true)
    if not fieldWorkActive then
        return false
    end
    return unit.getIsAIActive == nil or unit:getIsAIActive() == true
end

local function isUnitHelperTurning(unit)
    if unit == nil then return false end

    -- GIANTS Engine 10 AI FieldWorker turning state is only valid while its field-work job is active
    -- (AIFieldWorker clears spec.isActive on stop without always clearing spec.isTurning).
    if isUnitVanillaFieldWorkerActive(unit) then
        if unit.getAIFieldWorkerIsTurning and unit:getAIFieldWorkerIsTurning() then
            return true
        end
        if unit.spec_aiFieldWorker and unit.spec_aiFieldWorker.isTurning then
            return true
        end
    end

    -- External automated guidance turning / transitional stages are only valid while that guidance is active.
    if isUnitExternalAiActive(unit) then
        if unit.cp and (unit.cp.isTurning or (unit.cp.turnStage and unit.cp.turnStage > 0) or unit.cp.hasTemporaryCourse or unit.cp.isTemporaryCourse
            or (unit.cp.temporaryCourse ~= nil and unit.cp.temporaryCourse ~= false)) then
            return true
        end
        if unit.spec_courseplay and (unit.spec_courseplay.isTurning or (unit.spec_courseplay.turnStage and unit.spec_courseplay.turnStage > 0)
            or unit.spec_courseplay.hasTemporaryCourse or unit.spec_courseplay.isTemporaryCourse) then
            return true
        end
    end

    return false
end

---EN: Checks if combine is currently driven by an automated worker or helper.
---UA: Перевіряє чи комбайном зараз керує наймит або автоматичний помічник.
function RH_Combine.isAiWorkerActive(vehicle)
    if not vehicle then return false end
    if (vehicle.getIsAIActive and vehicle:getIsAIActive() == true) or isUnitExternalAiActive(vehicle) then
        return true
    end

    -- Check root or attacher carrier for modular/trailed combines
    local root = vehicle.rootVehicle or (vehicle.getRootVehicle and vehicle:getRootVehicle())
    if root and root ~= vehicle then
        if (root.getIsAIActive and root:getIsAIActive() == true) or isUnitExternalAiActive(root) then
            return true
        end
    end
    local attacher = vehicle.attacherVehicle or (vehicle.getAttacherVehicle and vehicle:getAttacherVehicle())
    if attacher and attacher ~= vehicle and attacher ~= root then
        if (attacher.getIsAIActive and attacher:getIsAIActive() == true) or isUnitExternalAiActive(attacher) then
            return true
        end
    end
    return false
end

---EN: Returns true when the combine is moving forward (not jammed) and has cut/ingested crop recently.
---    Used to prevent brief inter-pixel gaps or stale helper/gear direction flags from resetting load.
---UA: Повертає true, коли комбайн рухається вперед (не заблокований) і нещодавно зрізав/приймав врожай.
---    Захищає від скидання навантаження під час коротких пауз між пікселями або залиплих прапорців реверсу/помічника.
local function hasRecentForwardCropIntake(vehicle)
    if vehicle == nil then
        return false
    end
    local spec = vehicle.spec_rh_Combine
    if spec == nil then
        return false
    end
    local cState = (spec.cloggingSystem and spec.cloggingSystem.clogState) or (spec.data and spec.data.clogState) or 0
    if cState >= 2 then
        return false
    end

    local carrier = (RH_Combine.getMotorizedCarrier and RH_Combine.getMotorizedCarrier(vehicle)) or vehicle
    local physTarget = (carrier ~= vehicle and carrier) or vehicle
    local movDir = physTarget.movingDirection or vehicle.movingDirection or 0
    local speedKmh = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or 0
    if speedKmh < 0.2 and carrier and carrier.getLastSpeed then
        speedKmh = carrier:getLastSpeed()
    end

    if movDir < 0 and speedKmh > 0.5 then
        return false
    end

    if ((spec.lastRawArea or 0) > 0) or ((spec.lastLiters or 0) > 0) or ((spec._fallbackLiters or 0) > 0) or spec._isInsideAddCutterArea then
        return true
    end

    if speedKmh >= 0.8 and movDir >= 0 then
        if spec._rhTimeSinceLastHarvest ~= nil and spec._rhTimeSinceLastHarvest < 0.6 then
            return true
        end
        if g_currentMission and RH_Combine.getAllAttachedCutters then
            local nowTime = g_currentMission.time
            local cutters = RH_Combine.getAllAttachedCutters(vehicle, spec._attachedCuttersBuffer)
            for cutter, _ in pairs(cutters) do
                local cutterSpec = cutter.spec_cutter
                if cutterSpec and cutterSpec.lastAreaBiggerZeroTime and (cutterSpec.lastAreaBiggerZeroTime + 600 >= nowTime) then
                    return true
                end
            end
        end
    end

    return false
end

---EN: Checks if vehicle is currently performing a headland turn or transitional maneuver under automated guidance.
---UA: Перевіряє чи виконує техніка розворот на краю поля або перехідний маневр під автоматичним керуванням.
function RH_Combine.getIsHelperTurning(vehicle)
    if not vehicle or not RH_Combine.isAiWorkerActive(vehicle) then
        return false
    end

    -- EN: Active forward crop intake overrides transitional helper flags (temporary courses or stale turn flags).
    -- UA: Активний прийом врожаю під час руху вперед має пріоритет над перехідними прапорцями помічника.
    if hasRecentForwardCropIntake(vehicle) then
        return false
    end

    if isUnitHelperTurning(vehicle) then
        return true
    end

    local root = vehicle.rootVehicle or (vehicle.getRootVehicle and vehicle:getRootVehicle())
    if root and root ~= vehicle and isUnitHelperTurning(root) then
        return true
    end

    -- Check attacher carrier for modular/trailed combines
    local attacher = vehicle.attacherVehicle or (vehicle.getAttacherVehicle and vehicle:getAttacherVehicle())
    if attacher and attacher ~= vehicle and attacher ~= root and isUnitHelperTurning(attacher) then
        return true
    end

    return false
end

---EN: Resolves player forward/reverse drive intent accurately across both automatic and manual
---    direction-change modes, reversible cabs, and crab-steering carriers.
---UA: Точно визначає намір руху вперед/назад для автоматичного та ручного перемикання напрямку.
function RH_Combine.getDriveDirectionIntent(vehicle, axisForwardOverride)
    if not vehicle then
        return false, false, false, nil
    end

    local carrier = (RH_Combine.getMotorizedCarrier and RH_Combine.getMotorizedCarrier(vehicle)) or vehicle
    local drvVeh = (carrier and carrier.spec_drivable and carrier)
                or (vehicle and vehicle.spec_drivable and vehicle)
    local motorObj = (carrier and carrier.spec_motorized and carrier.spec_motorized.motor and carrier)
                  or (vehicle and vehicle.spec_motorized and vehicle.spec_motorized.motor and vehicle)
    local motor = motorObj and motorObj.spec_motorized and motorObj.spec_motorized.motor

    local axis = axisForwardOverride
    if axis == nil and drvVeh and drvVeh.spec_drivable then
        axis = drvVeh.spec_drivable.axisForward
    end
    axis = axis or 0

    local revCab = (drvVeh and drvVeh.getReverserDirection and drvVeh:getReverserDirection())
                or (drvVeh and drvVeh.spec_drivable and drvVeh.spec_drivable.reverserDirection)
                or 1
    local isManualDir = (drvVeh and drvVeh.getIsManualDirectionChangeActive and drvVeh:getIsManualDirectionChangeActive() == true) or false
    local hasCrab = (carrier ~= nil and carrier.spec_crabSteering ~= nil) or (vehicle.spec_crabSteering ~= nil)

    local wantsForward = false
    local wantsReverse = false
    if isManualDir then
        local gearDir = (motor and motor.currentDirection) or 1
        if hasCrab and revCab >= 0 then
            gearDir = 1
        end
        local effectiveDir = gearDir * revCab
        wantsForward = (axis > 0.05) and (effectiveDir > 0)
        wantsReverse = (axis > 0.05) and (effectiveDir < 0)
    else
        local signedAxis = axis * revCab
        wantsForward = (signedAxis > 0.05)
        wantsReverse = (signedAxis < -0.05)
    end

    return wantsForward, wantsReverse, isManualDir, motor
end

---EN: Checks if vehicle is driving or maneuvering in reverse. Harvesters NEVER harvest in reverse.
---UA: Перевіряє чи комбайн рухається або маневрує назад. Комбайни НІКОЛИ не збирають врожай заднім ходом.
function RH_Combine.getIsVehicleReversing(vehicle)
    if not vehicle then
        return false
    end

    local spec = vehicle.spec_rh_Combine
    local cState = spec and ((spec.cloggingSystem and spec.cloggingSystem.clogState) or (spec.data and spec.data.clogState)) or 0
    -- Fast exit: If actively harvesting forward while not jammed, the machine is physically moving forward into standing crop!
    if hasRecentForwardCropIntake(vehicle) then
        return false
    end

    local carrier = (RH_Combine and RH_Combine.getMotorizedCarrier and RH_Combine.getMotorizedCarrier(vehicle)) or vehicle
    local speedKmh = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or 0
    if speedKmh < 0.2 and carrier and carrier.getLastSpeed then
        speedKmh = carrier:getLastSpeed()
    end

    local target = (carrier.spec_drivable and carrier) or (vehicle.spec_drivable and vehicle)
    local revDir = (target and ((target.getReverserDirection and target:getReverserDirection()) or (target.spec_drivable and target.spec_drivable.reverserDirection))) or 1
    local _, wantsReverse, isManualDir, motor = RH_Combine.getDriveDirectionIntent(vehicle, nil)
    local hasCrab = (carrier.spec_crabSteering ~= nil) or (vehicle.spec_crabSteering ~= nil)

    if hasCrab then
        if revDir < 0 then
            return true
        end
        if speedKmh < 0.8 and wantsReverse then
            return true
        end
        return false
    end

    if revDir < 0 then
        return true
    end

    local physTarget = (carrier ~= vehicle and carrier) or vehicle
    local movDir = physTarget.movingDirection or vehicle.movingDirection or 0
    if isManualDir and motor and motor.currentDirection and motor.currentDirection < 0 then
        -- Guard against stale reverse gear direction after an automated reverse maneuver while physically moving forward.
        if not (speedKmh > 1.2 and movDir > 0) then
            return true
        end
    end

    if wantsReverse and (speedKmh < 1.8 or movDir <= 0 or cState >= 2) then
        return true
    end

    -- For standard non-crab combines moving backward:
    if vehicle.getIsDrivingBackward and vehicle:getIsDrivingBackward() then
        return true
    end
    if vehicle.getDrivingDirection and vehicle:getDrivingDirection() < 0 and speedKmh > 0.5 then
        return true
    end
    if vehicle.movingDirection and vehicle.movingDirection < 0 and speedKmh > 0.5 then
        return true
    end
    if carrier ~= vehicle then
        if carrier.getIsDrivingBackward and carrier:getIsDrivingBackward() then
            return true
        end
        if carrier.movingDirection and carrier.movingDirection < 0 and speedKmh > 0.5 then
            return true
        end
    end

    return false
end

---EN: Returns true when the combine is stationary (< 1.2 km/h) or backing up in reverse,
---    allowing hydraulic feeder/header reversal without driving forward into standing crop.
---UA: Повертає true, коли комбайн стоїть (< 1.2 км/год) або здає назад — дозволяє реверс жатки.
function RH_Combine.canReverseFeederMotion(vehicle)
    if vehicle == nil then
        return false
    end
    local carrier = (RH_Combine.getMotorizedCarrier and RH_Combine.getMotorizedCarrier(vehicle)) or vehicle
    local spd = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or 0
    if spd < 0.2 and carrier ~= vehicle and carrier.getLastSpeed then
        spd = carrier:getLastSpeed() or spd
    end
    if spd < 1.2 then
        return true
    end
    local phys = (carrier ~= vehicle and carrier) or vehicle
    local signedSpd = phys.lastSignedSpeed
    if signedSpd == nil then
        signedSpd = vehicle.lastSignedSpeed
    end
    local movDir = phys.movingDirection or vehicle.movingDirection or 0
    local drvDir = (phys.getDrivingDirection and phys:getDrivingDirection())
        or (vehicle.getDrivingDirection and vehicle:getDrivingDirection()) or 0
    local isBwd = (phys.getIsDrivingBackward and phys:getIsDrivingBackward())
        or (vehicle.getIsDrivingBackward and vehicle:getIsDrivingBackward()) or false
    if isBwd or drvDir < 0 or movDir < 0 or (signedSpd ~= nil and signedSpd < -0.0001) then
        return true
    end
    local _, wantsReverse = RH_Combine.getDriveDirectionIntent(vehicle, nil)
    if wantsReverse and spd < 3.0 then
        return true
    end
    return false
end

---EN: Reliably checks if a cutter/header is truly folded into transport configuration.
---    Handles headers whose working foldAnimTime sits within a non-zero [minLimit, maxLimit] band
---    (e.g. Ropa RR-XL 9x45 with turnOnFoldMaxLimit=0.1) or harvesters where Foldable controls
---    bunkers/pipes separately from an integrated cutting bar.
---UA: Надійно перевіряє чи жатка справді складена в транспортне положення.
---    Коректно обробляє жатки з ненульовим робочим діапазоном складання (наприклад RR-XL 9x45)
---    та самохідні/причіпні комбайни з вбудованим бункером.
function RH_Combine.isCutterFoldedForTransit(combine, cutter)
    if not cutter or not cutter.spec_foldable then
        return false
    end

    local fSpec = cutter.spec_foldable
    if fSpec.hasFoldingParts == false then
        return false
    end
    if fSpec.foldingParts and #fSpec.foldingParts == 0 then
        return false
    end

    local foldAnimTime = (cutter.getFoldAnimTime and cutter:getFoldAnimTime()) or fSpec.foldAnimTime
    if type(foldAnimTime) == "number" then
        -- 1. If cutter is actively turned on and allows cutting at this fold state, respect turnOn limits
        if cutter.getIsTurnedOn and cutter:getIsTurnedOn() == true then
            local tMin = fSpec.turnOnFoldMinLimit or 0
            local tMax = fSpec.turnOnFoldMaxLimit or 1
            if (tMax - tMin) < 0.99 and foldAnimTime >= (tMin - 0.02) and foldAnimTime <= (tMax + 0.02) then
                return false
            end
            if cutter == combine then
                return false
            end
        end

        -- 2. Tight turnOnFold working window (e.g. RR-XL 9x45 [0..0.1], HR6 [0..0.15], Ventor [0..0.1], Evo290 [0..0.2])
        if fSpec.turnOnFoldMinLimit ~= nil and fSpec.turnOnFoldMaxLimit ~= nil then
            if (fSpec.turnOnFoldMaxLimit - fSpec.turnOnFoldMinLimit) < 0.99 then
                if foldAnimTime >= (fSpec.turnOnFoldMinLimit - 0.02) and foldAnimTime <= (fSpec.turnOnFoldMaxLimit + 0.02) then
                    return false
                end
            end
        end

        -- 3. Tight cutter workArea folding band
        local waSpec = cutter.spec_workArea
        if waSpec and waSpec.workAreas then
            for _, wa in ipairs(waSpec.workAreas) do
                if wa.type == WorkAreaType.CUTTER and wa.foldMinLimit ~= nil and wa.foldMaxLimit ~= nil then
                    if (wa.foldMaxLimit - wa.foldMinLimit) < 0.99 then
                        if foldAnimTime >= (wa.foldMinLimit - 0.02) and foldAnimTime <= (wa.foldMaxLimit + 0.02) then
                            return false
                        end
                    end
                end
            end
        end

        -- 4. Fold-middle working range (liftable root/potato/onion harvesters like Ventor 4150, Evo 290, Keiler 2)
        if fSpec.foldMiddleAnimTime ~= nil then
            local dir = fSpec.turnOnFoldDirection or -1
            if (dir == -1 and foldAnimTime < fSpec.foldMiddleAnimTime + 0.02)
                or (dir == 1 and foldAnimTime > fSpec.foldMiddleAnimTime - 0.02) then
                return false
            end
        else
            -- 5. Unfolded endpoint with small epsilon for slight motor creep (e.g. 0.0001 on RR-XL)
            local dir = fSpec.turnOnFoldDirection or -1
            if (dir == -1 and foldAnimTime <= 0.02) or (dir == 1 and foldAnimTime >= 0.98) then
                return false
            end
        end
    end

    if cutter.getIsUnfolded and not cutter:getIsUnfolded() then
        return true
    end
    if cutter.getIsFolded and cutter:getIsFolded() then
        return true
    end

    return false
end

---EN: Reliably checks if a cutter or cutting implement is in lowered working position.
---    Prioritizes active cutting continuity, attacher joint lowering state, Foldable foldMiddle state,
---    and native Cutter getIsLowered(true) for trailed/integrated root, potato, and onion harvesters.
---UA: Надійно перевіряє чи опущена жатка в робоче положення.
---    Враховує неперервність зрізу між пікселями ряду, шарнір навіски, foldMiddleAnimTime та причіпні/вбудовані агрегати.
function RH_Combine.getIsCutterLowered(combine, cutter)
    if not cutter then
        return false
    end

    -- 1. Helper turning check: Harvesters turning on headlands are NOT lowered for harvesting
    if RH_Combine.getIsHelperTurning(combine) or RH_Combine.getIsHelperTurning(cutter) then
        return false
    end

    -- 2. Foldable transit check
    if RH_Combine.isCutterFoldedForTransit(combine, cutter) then
        return false
    end

    -- 3. Resolve attacher joint descriptor first so explicit raised joint is respected
    local jDesc = nil
    if cutter ~= combine then
        local attacherVeh = (cutter.getAttacherVehicle and cutter:getAttacherVehicle()) or combine
        if attacherVeh and attacherVeh.getAttacherJointDescFromObject then
            jDesc = attacherVeh:getAttacherJointDescFromObject(cutter)
        end
        if jDesc == nil and combine and combine.getAttachedImplements then
            for _, impl in pairs(combine:getAttachedImplements()) do
                if impl.object == cutter and impl.jointDescIndex then
                    jDesc = combine.spec_attacherJoints and combine.spec_attacherJoints.attacherJoints and combine.spec_attacherJoints.attacherJoints[impl.jointDescIndex]
                    break
                end
            end
        end
    end

    -- 4. Fast-path: If crop is actively being cut/harvested OR within GIANTS inter-row pixel gap (<= 450ms)
    local spec = combine and combine.spec_rh_Combine
    if spec and (((spec.lastRawArea or 0) > 0) or ((spec.lastLiters or 0) > 0) or ((spec._fallbackLiters or 0) > 0) or spec._isInsideAddCutterArea) then
        return true
    end
    local cutterSpec = cutter.spec_cutter
    local isCutterTurnedOn = (cutter.getIsTurnedOn and cutter:getIsTurnedOn() == true)
    local lastCutTime = cutterSpec and cutterSpec.lastAreaBiggerZeroTime
    if isCutterTurnedOn and lastCutTime and g_currentMission and (lastCutTime + 450 >= g_currentMission.time) then
        if not (jDesc and jDesc.allowsLowering and jDesc.moveDown == false) then
            return true
        end
    end

    -- 5. Attacher joint lowering state (if attached implement explicitly supports hitch lowering)
    if jDesc ~= nil and (jDesc.allowsLowering or jDesc.isDefaultLowered) then
        if jDesc.moveDown ~= true then
            return false
        end
        if cutter.getIsLowered then
            local isLowered = cutter:getIsLowered(true)
            if isLowered ~= nil then
                return isLowered
            end
        end
        return true
    end

    -- 6. Integrated / trailer-hitched harvesters without hitch lowering (e.g. Evo 290, Keiler 2, Ventor 4150, onion harvesters)
    local fSpec = cutter.spec_foldable
    if fSpec and fSpec.foldMiddleAnimTime ~= nil and cutter.getIsLowered then
        local isFoldLowered = cutter:getIsLowered(true)
        if isFoldLowered ~= nil then
            return isFoldLowered
        end
    end

    -- Check ground reference contact on cutter workAreas if present
    local waSpec = cutter.spec_workArea
    if waSpec and waSpec.workAreas and cutter.getIsGroundReferenceNodeActive then
        for _, wa in ipairs(waSpec.workAreas) do
            if wa.type == WorkAreaType.CUTTER and wa.requiresGroundContact ~= false and wa.groundReferenceNode ~= nil then
                return cutter:getIsGroundReferenceNodeActive(wa.groundReferenceNode) == true
            end
        end
    end

    -- If cutter has allowCuttingWhileRaised or does not allow lowering at all (GIANTS Cutter.lua pattern)
    if cutterSpec and cutterSpec.allowCuttingWhileRaised then
        return true
    end
    if cutter.getAllowsLowering and not cutter:getAllowsLowering() then
        return true
    end

    -- 7. Fallback to native getIsLowered(true) (matches GIANTS Cutter:getIsWorkAreaActive)
    if cutter.getIsLowered then
        if cutter == combine then
            -- Base Vehicle:getIsLowered() ignores default and returns false when self-propelled lacks foldMiddle
            return isCutterTurnedOn or (combine.getIsTurnedOn and combine:getIsTurnedOn() == true)
        end
        local isLowered = cutter:getIsLowered(true)
        if isLowered ~= nil then
            return isLowered
        end
    end

    return false
end

---EN: Returns true ONLY when the local client player is physically entered inside this combine
---    (or its carrier / rootVehicle for trailed & modular rigs). Never uses getIsControlled().
---UA: Повертає true ТІЛЬКИ коли локальний гравець сів саме в цей комбайн (або його тягач/носій).
function RH_Combine.isLocalPlayerEntered(vehicle)
    if not vehicle then
        return false
    end
    if (vehicle.getIsEntered and vehicle:getIsEntered())
        or (vehicle.spec_enterable and vehicle.spec_enterable.isEntered == true) then
        return true
    end
    local root = vehicle.rootVehicle
    if root and root ~= vehicle then
        if (root.getIsEntered and root:getIsEntered())
            or (root.spec_enterable and root.spec_enterable.isEntered == true) then
            return true
        end
    end
    local carrier = RH_Combine.getMotorizedCarrier and RH_Combine.getMotorizedCarrier(vehicle) or nil
    if carrier and carrier ~= vehicle and carrier ~= root then
        if (carrier.getIsEntered and carrier:getIsEntered())
            or (carrier.spec_enterable and carrier.spec_enterable.isEntered == true) then
            return true
        end
    end
    return false
end

-- Use the same working-cutter checks on both peers; harvesting physics remain server-only.
-- Returns (cutterIsTurnedOn, isAnyCutterLowered) in a single cutter hierarchy scan.
function RH_Combine.getIsCutterWorking(self)
    -- Early exit: Automated helpers turning on headlands are NOT actively cutting
    if RH_Combine.getIsHelperTurning(self) then
        return false, false
    end

    local spec = self.spec_rh_Combine
    local spec_combine = self.spec_combine
    local hasIncomingCrop = spec and (((spec.lastRawArea or 0) > 0) or ((spec.lastLiters or 0) > 0) or ((spec._fallbackLiters or 0) > 0) or spec._isInsideAddCutterArea)

    -- If crop is actively entering the combine (or was ingested within the brief inter-pixel window), the cutter is working!
    if hasIncomingCrop or hasRecentForwardCropIntake(self) then
        return true, true
    end

    local cutterIsTurnedOn = false
    local isAnyCutterLowered = false
    local cutters = RH_Combine.getAllAttachedCutters(self, spec and spec._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        local isFolded = RH_Combine.isCutterFoldedForTransit(self, cutter)
        if not isFolded then
            local cutterSpec = cutter.spec_cutter
            local hasRecentCut = cutterSpec and cutterSpec.lastAreaBiggerZeroTime and g_currentMission and (cutterSpec.lastAreaBiggerZeroTime + 450 >= g_currentMission.time)
            local isLowered = RH_Combine.getIsCutterLowered(self, cutter)
            if isLowered then
                isAnyCutterLowered = true
            end
            local isTurned
            if cutter ~= self and cutter.getIsTurnedOn ~= nil then
                isTurned = (cutter:getIsTurnedOn() == true)
            else
                isTurned = (cutter.getIsTurnedOn and cutter:getIsTurnedOn() == true)
                    or (spec_combine and spec_combine.isThreshing)
                    or (self.getIsTurnedOn and self:getIsTurnedOn())
            end

            if (isLowered and isTurned) or (hasRecentCut and isTurned) then
                cutterIsTurnedOn = true
                if isAnyCutterLowered then
                    break
                end
            end
        end
    end

    -- EN: Support self-propelled grape, olive, and straddle harvesters with integrated shaker tunnels
    -- UA: Підтримка самохідних виноградо- та оливкозбиральних комбайнів із вбудованими струшувачами
    if not cutterIsTurnedOn and (spec and (spec.machineType == "grape" or spec.machineType == "olive")
        or (spec_combine and not next(cutters) and self.spec_cutter == nil)) then
        local isTurned = (self.getIsTurnedOn and self:getIsTurnedOn())
            or (spec_combine and spec_combine.isThreshing)
        if isTurned then
            cutterIsTurnedOn = true
        end
    end

    return cutterIsTurnedOn, isAnyCutterLowered
end

---EN: Returns true if any attached cutter (or integrated harvester unit) is turned ON regardless of raised/lowered state.
function RH_Combine.getIsAnyCutterTurnedOn(self)
    local spec = self and self.spec_rh_Combine
    local spec_combine = self and self.spec_combine
    local cutters = RH_Combine.getAllAttachedCutters(self, spec and spec._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        if cutter ~= self then
            local isFolded = RH_Combine.isCutterFoldedForTransit(self, cutter)
            if not isFolded and cutter.getIsTurnedOn and cutter:getIsTurnedOn() == true then
                return true
            end
        elseif self.getIsTurnedOn and self:getIsTurnedOn() == true then
            return true
        end
    end
    if spec and (spec.machineType == "grape" or spec.machineType == "olive" or spec.machineType == "cotton" or self.spec_cutter ~= nil) then
        if (self.getIsTurnedOn and self:getIsTurnedOn() == true) or (spec_combine and spec_combine.isThreshing) then
            return true
        end
    end
    return false
end
