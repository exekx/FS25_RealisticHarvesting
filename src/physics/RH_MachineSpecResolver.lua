-- EN: Engine power, attached header PTO/width, and ASABE specific processing energy resolver.
--     Extracted from RHM_LoadCalculator; attaches methods directly for zero-overhead hot-loop calls.
-- UA: Визначення потужності двигуна, параметрів жатки та питомої енергії обмолоту (ASABE).

RH_MachineSpecResolver = {}
local EMPTY_TABLE = {}

local function isSurfaceVegetableOrCane(cropUpper)
    if not cropUpper or cropUpper == "" then
        return false
    end
    return cropUpper == "SPINACH" or cropUpper == "GREENBEAN" or cropUpper == "GREEN_BEAN"
        or cropUpper == "PEA" or cropUpper == "PEAS" or cropUpper == "CABBAGE"
        or cropUpper == "SUGARCANE" or cropUpper == "CANE"
        or cropUpper:find("SPINACH", 1, true) ~= nil
        or cropUpper:find("GREENBEAN", 1, true) ~= nil
        or cropUpper:find("GREEN_BEAN", 1, true) ~= nil
        or cropUpper:find("CABBAGE", 1, true) ~= nil
        or cropUpper:find("SUGARCANE", 1, true) ~= nil
end

local function resolveGrainChopperSpecHp(cropUpper, hasStraw)
    if cropUpper:find("CORN") or cropUpper:find("MAIZE") then
        return 0.0
    end
    if cropUpper:find("SORGHUM") then
        return 0.65
    end
    if cropUpper:find("SUNFLOWER") or cropUpper:find("SAFFLOWER") then
        return 0.50
    end
    if hasStraw then
        if cropUpper:find("OAT") or cropUpper:find("RYE") then
            return 1.08
        end
        return 0.95
    end
    if cropUpper:find("RICE") then
        return 0.95
    end
    return 0.78
end

local function resolveMachineNominalHpPerTph(calc, vehicle)
    local rhmSpec = vehicle and vehicle.spec_rhm_Combine
    local machineType = (calc and calc.combineMemory and calc.combineMemory.machineType)
        or (rhmSpec and rhmSpec.combineMemory and rhmSpec.combineMemory.machineType)
        or (rhmSpec and rhmSpec.machineType)
        or (calc and calc.threshingType)
        or ""

    if machineType == "forage" or (calc and calc.isForageCutter == true) then
        return 1.4
    elseif machineType == "root" then
        return 0.75
    elseif machineType == "cotton" then
        return 18.0
    elseif machineType == "grape" or machineType == "olive" then
        return 3.2
    end

    if vehicle then
        local category = ""
        if vehicle.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename then
            local item = g_storeManager:getItemByXMLFilename(vehicle.configFileName)
            if item and item.categoryName then
                category = tostring(item.categoryName):lower()
            end
        end
        if category == "" and vehicle.xmlFile then
            local rawCat = vehicle.xmlFile:getValue("vehicle.storeData.category")
            if type(rawCat) == "table" then
                category = table.concat(rawCat, " "):lower()
            elseif type(rawCat) == "string" then
                category = rawCat:lower()
            end
        end
        if category:find("forage") ~= nil then
            return 1.4
        elseif category:find("beet") ~= nil or category:find("potato") ~= nil or category:find("vegetable") ~= nil then
            return 0.75
        elseif category:find("cotton") ~= nil then
            return 18.0
        elseif category:find("grape") ~= nil or category:find("olive") ~= nil then
            return 3.2
        end
    end

    return 5.2
end

RH_MachineSpecResolver.isSurfaceVegetableOrCane = isSurfaceVegetableOrCane
RH_MachineSpecResolver.resolveGrainChopperSpecHp = resolveGrainChopperSpecHp
RH_MachineSpecResolver.resolveMachineNominalHpPerTph = resolveMachineNominalHpPerTph

function RHM_LoadCalculator:getEnginePowerHp(vehicle)
    -- 1. Check motorized spec on vehicle or root/attacher carrier (for trailed harvesters, tractor setups, or NEXAT)
    local motorObj = vehicle
    if not (vehicle.spec_motorized and vehicle.spec_motorized.motor) then
        local root = vehicle.rootVehicle or (vehicle.getRootVehicle and vehicle:getRootVehicle())
        if root and root.spec_motorized and root.spec_motorized.motor then
            motorObj = root
        else
            local attacher = vehicle.attacherVehicle or (vehicle.getAttacherVehicle and vehicle:getAttacherVehicle())
            if attacher and attacher.spec_motorized and attacher.spec_motorized.motor then
                motorObj = attacher
            end
        end
    end

    -- EN: A registered wear provider gives the power the engine has now (tuning, power losses); fallback to towing carrier for trailed harvesters
    -- UA: Зареєстрований провайдер зносу дає потужність, яку двигун має зараз (тюнінг, втрати потужності); для причіпних комбайнів фолбек на тягач
    local providerHp = RHM_Api and RHM_Api.getWearProviderValue and RHM_Api.getWearProviderValue("getEnginePowerHp", vehicle)
    if (providerHp == nil or providerHp <= 0) and motorObj ~= nil and motorObj ~= vehicle then
        providerHp = RHM_Api and RHM_Api.getWearProviderValue and RHM_Api.getWearProviderValue("getEnginePowerHp", motorObj)
    end
    if providerHp ~= nil and providerHp > 0 then
        self.lastEffectiveHp = providerHp
        return providerHp
    end

    local motorInstance = motorObj and motorObj.spec_motorized and motorObj.spec_motorized.motor
    local motorConfigIndex = (motorObj.configurations and tonumber(motorObj.configurations.motor)) or (vehicle.configurations and tonumber(vehicle.configurations.motor)) or 1
    local extraConfigIndex = (motorObj.configurations and (tonumber(motorObj.configurations.enginePower) or tonumber(motorObj.configurations.powertrain) or 0)) or 0
    local carrierConfigIndex = motorConfigIndex
    local motorPowerMult = (motorInstance and tonumber(motorInstance.powerMultiplier)) or 1.0

    if vehicle._rhm_engineHp and vehicle._rhm_engineHpConfig == motorConfigIndex and vehicle._rhm_engineExtraConfig == extraConfigIndex
        and vehicle._rhm_engineMotor == motorInstance and math.abs((vehicle._rhm_enginePowerMult or 1.0) - motorPowerMult) <= 0.001
        and vehicle._rhm_engineHp > 0 then
        self.lastEffectiveHp = vehicle._rhm_engineHp
        return vehicle._rhm_engineHp
    end

    if motorObj._rhm_engineHp and motorObj._rhm_engineHpConfig == motorConfigIndex and motorObj._rhm_engineExtraConfig == extraConfigIndex
        and motorObj._rhm_engineMotor == motorInstance and math.abs((motorObj._rhm_enginePowerMult or 1.0) - motorPowerMult) <= 0.001
        and motorObj._rhm_engineHp > 0 then
        self.lastEffectiveHp = motorObj._rhm_engineHp
        vehicle._rhm_engineHp = motorObj._rhm_engineHp
        vehicle._rhm_engineHpConfig = motorConfigIndex
        vehicle._rhm_engineExtraConfig = extraConfigIndex
        vehicle._rhm_engineMotor = motorInstance
        vehicle._rhm_enginePowerMult = motorPowerMult
        return motorObj._rhm_engineHp
    end

    local resolvedHp = nil

    -- 2. Primary check: Official GIANTS engine shop specification method (Motorized.getSpecValuePower)
    --    Uses the purchased motor configuration's rated HP (never torqueScale-inflated peakMotorPower)
    --    and correctly resolves encrypted DLC vehicles (e.g. modular carriers) where XMLFile cannot inspect files.
    if Motorized and Motorized.getSpecValuePower and motorObj.spec_motorized and motorObj.configFileName and g_storeManager then
        local storeItem = g_storeManager:getItemByXMLFilename(motorObj.configFileName)
        if storeItem then
            local configs = motorObj.configurations or EMPTY_TABLE
            -- Try with returnValues = true (returns raw minPower, maxPower in HP; identical for realItem config)
            local p1, p2 = Motorized.getSpecValuePower(storeItem, motorObj, configs, nil, true)
            if p1 and tonumber(p1) and tonumber(p1) > 0 then
                resolvedHp = tonumber(p1)
            elseif p2 and tonumber(p2) and tonumber(p2) > 0 then
                resolvedHp = tonumber(p2)
            else
                -- Try with returnValues = false (returns formatted string, e.g. "809 kW / 1100 hp" or "1100 hp")
                local pStr = Motorized.getSpecValuePower(storeItem, motorObj, configs, nil, false)
                if type(pStr) == "string" then
                    local hpVal = pStr:match("(%d+[%d%,%.]*)%s*[Hh][Pp]") 
                               or pStr:match("(%d+[%d%,%.]*)%s*[Cc][Hh]")
                               or pStr:match("(%d+[%d%,%.]*)%s*л%.%s*с")
                               or pStr:match("(%d+[%d%,%.]*)%s*[Pp][Ss]")
                    if hpVal then
                        resolvedHp = tonumber(hpVal:gsub(",", "."))
                    else
                        local kwVal = pStr:match("(%d+[%d%,%.]*)%s*[Kk][Ww]") or pStr:match("(%d+[%d%,%.]*)%s*к[Вв][Тт]")
                        if kwVal then
                            resolvedHp = tonumber(kwVal:gsub(",", ".")) * 1.35962
                        end
                    end
                end
            end
        end
    end

    -- 3. Check in-memory spec_motorized.motorConfigurations table
    if not resolvedHp and motorObj.spec_motorized and motorObj.spec_motorized.motorConfigurations then
        local cfgs = motorObj.spec_motorized.motorConfigurations
        local cfg = cfgs[carrierConfigIndex] or cfgs[1]
        if cfg then
            if cfg.hp and tonumber(cfg.hp) and tonumber(cfg.hp) > 0 then
                resolvedHp = tonumber(cfg.hp)
            elseif cfg.maxMotorPower and tonumber(cfg.maxMotorPower) and tonumber(cfg.maxMotorPower) > 0 then
                resolvedHp = tonumber(cfg.maxMotorPower) * 1.35962
            elseif cfg.power and tonumber(cfg.power) and tonumber(cfg.power) > 0 then
                local p = tonumber(cfg.power)
                resolvedHp = (p > 900) and p or (p * 1.35962)
            end
        end
    end

    -- 4. Inspect vehicle XML configuration for rated engine power
    if not resolvedHp and motorObj.configFileName then
        local xmlFile = nil
        local schema = (Vehicle and Vehicle.xmlSchema) or nil
        if XMLFile and XMLFile.loadIfExists then
            xmlFile = XMLFile.loadIfExists("RHM_EngineHpCheck", motorObj.configFileName, schema)
        elseif loadXMLFile then
            xmlFile = loadXMLFile("RHM_EngineHpCheck", motorObj.configFileName)
        end

        if xmlFile then
            local hp = nil
            if xmlFile.getInt then
                hp = xmlFile:getInt(string.format("vehicle.motorized.motorConfigurations.motorConfiguration(%d)#hp", carrierConfigIndex - 1))
                if not hp or hp <= 0 then
                    hp = xmlFile:getInt("vehicle.motorized.motorConfigurations.motorConfiguration(0)#hp")
                end
                if not hp or hp <= 0 then
                    hp = xmlFile:getInt("vehicle.storeData.specs.power")
                end
            elseif xmlFile.getValue and XMLValueType then
                hp = xmlFile:getValue(string.format("vehicle.motorized.motorConfigurations.motorConfiguration(%d)#hp", carrierConfigIndex - 1), XMLValueType.INT)
                if not hp or hp <= 0 then
                    hp = xmlFile:getValue("vehicle.motorized.motorConfigurations.motorConfiguration(0)#hp", XMLValueType.INT)
                end
                if not hp or hp <= 0 then
                    hp = xmlFile:getValue("vehicle.storeData.specs.power", XMLValueType.INT)
                end
            elseif getXMLInt then
                hp = getXMLInt(xmlFile, string.format("vehicle.motorized.motorConfigurations.motorConfiguration(%d)#hp", carrierConfigIndex - 1))
                if not hp or hp <= 0 then
                    hp = getXMLInt(xmlFile, "vehicle.motorized.motorConfigurations.motorConfiguration(0)#hp")
                end
                if not hp or hp <= 0 then
                    hp = getXMLInt(xmlFile, "vehicle.storeData.specs.power")
                end
            end

            if xmlFile.delete then
                xmlFile:delete()
            elseif delete then
                delete(xmlFile)
            end

            if hp and tonumber(hp) and tonumber(hp) > 0 then
                resolvedHp = tonumber(hp)
            end
        end
    end

    -- 5. Direct storeItem.specs fallback
    if not resolvedHp and motorObj.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename then
        local storeItem = g_storeManager:getItemByXMLFilename(motorObj.configFileName)
        if storeItem and storeItem.specs then
            if storeItem.specs.power and tonumber(storeItem.specs.power) and tonumber(storeItem.specs.power) > 0 then
                resolvedHp = tonumber(storeItem.specs.power)
            elseif storeItem.specs.neededPower and tonumber(storeItem.specs.neededPower) and tonumber(storeItem.specs.neededPower) > 0 then
                resolvedHp = tonumber(storeItem.specs.neededPower)
            end
        end
    end

    -- 6. Fallback: Live runtime VehicleMotor instance if rated shop/XML power is unavailable
    if not resolvedHp and motorInstance then
        local kw = nil
        if motorInstance.getPeakMotorPower then
            local val = motorInstance:getPeakMotorPower()
            if val and tonumber(val) and tonumber(val) > 0 then kw = tonumber(val) end
        elseif motorInstance.getMaxMotorPower then
            local val = motorInstance:getMaxMotorPower()
            if val and tonumber(val) and tonumber(val) > 0 then kw = tonumber(val) end
        end

        if not kw then
            if motorInstance.peakMotorPower and tonumber(motorInstance.peakMotorPower) and tonumber(motorInstance.peakMotorPower) > 0 then
                kw = tonumber(motorInstance.peakMotorPower)
            elseif motorInstance.maxMotorPower and tonumber(motorInstance.maxMotorPower) and tonumber(motorInstance.maxMotorPower) > 0 then
                kw = tonumber(motorInstance.maxMotorPower)
            elseif motorInstance.motorPeakPower and tonumber(motorInstance.motorPeakPower) and tonumber(motorInstance.motorPeakPower) > 0 then
                kw = tonumber(motorInstance.motorPeakPower)
            elseif motorInstance.motorPower and tonumber(motorInstance.motorPower) and tonumber(motorInstance.motorPower) > 0 then
                kw = tonumber(motorInstance.motorPower)
            elseif motorInstance.maxPower and tonumber(motorInstance.maxPower) and tonumber(motorInstance.maxPower) > 0 then
                kw = tonumber(motorInstance.maxPower)
            end
        end

        if kw then
            resolvedHp = kw * 1.35962
        elseif motorInstance.hp and tonumber(motorInstance.hp) and tonumber(motorInstance.hp) > 0 then
            resolvedHp = tonumber(motorInstance.hp)
        elseif motorInstance.getHp then
            local val = motorInstance:getHp()
            if val and tonumber(val) and tonumber(val) > 0 then resolvedHp = tonumber(val) end
        end
    end

    -- Apply dynamic runtime powerMultiplier (e.g. external motor scaling) without double-multiplying
    if resolvedHp and resolvedHp > 0 and motorInstance and motorInstance.powerMultiplier then
        local pm = tonumber(motorInstance.powerMultiplier)
        if pm and pm > 0 and math.abs(pm - 1.0) > 0.001 then
            resolvedHp = resolvedHp * pm
        end
    end

    -- 7. Signature recognition for known modular carrier platforms (NEXAT)
    -- Dual 550 HP engines = 1100 HP total system rating
    if not resolvedHp or resolvedHp <= 400 then
        local brandName = ""
        if motorObj.getBrandName then brandName = motorObj:getBrandName() or "" end
        local rawName = (motorObj.getName and motorObj:getName()) or ""
        local fullName = (motorObj.getFullName and motorObj:getFullName()) or ""
        local vehBrand = ""
        if vehicle.getBrandName then vehBrand = vehicle:getBrandName() or "" end
        local vehName = (vehicle.getName and vehicle:getName()) or ""
        local vehFull = (vehicle.getFullName and vehicle:getFullName()) or ""
        local sig = string.format("%s %s %s %s %s %s", brandName, rawName, fullName, vehBrand, vehName, vehFull):upper()
        if sig:find("NEXAT") or sig:find("NEXCO") then
            resolvedHp = 1100
        end
    end

    -- 8. Check basePerfMass back-calculation if cached
    if not resolvedHp and self.basePerfMass and self.basePerfMass > 0 then
        resolvedHp = math.max(150, self.basePerfMass * 3.6 * resolveMachineNominalHpPerTph(self, vehicle))
    end

    resolvedHp = resolvedHp or 400
    self.lastEffectiveHp = resolvedHp
    vehicle._rhm_engineHp = resolvedHp
    vehicle._rhm_engineHpConfig = motorConfigIndex
    vehicle._rhm_engineExtraConfig = extraConfigIndex
    vehicle._rhm_engineMotor = motorInstance
    vehicle._rhm_enginePowerMult = motorPowerMult

    motorObj._rhm_engineHp = resolvedHp
    motorObj._rhm_engineHpConfig = motorConfigIndex
    motorObj._rhm_engineExtraConfig = extraConfigIndex
    motorObj._rhm_engineMotor = motorInstance
    motorObj._rhm_enginePowerMult = motorPowerMult

    rhm_log(string.format("RHM [RHM_LoadCalculator]: Detected engine power for %s: %.0f HP (config #%d)", 
        motorObj.getFullName and motorObj:getFullName() or "Harvester", resolvedHp, motorConfigIndex))

    return resolvedHp
end


local HEADER_OBJECTS_TO_SCAN = {}
local HEADER_SCANNED = {}

local function addHeaderScanObj(obj)
    if obj and not HEADER_SCANNED[obj] then
        HEADER_SCANNED[obj] = true
        table.insert(HEADER_OBJECTS_TO_SCAN, obj)
    end
end

---EN: Resolves attached cutter power requirements (HP) and properties dynamically from FS25 XML/specs.
---    Seamlessly supports standard combines, NEXAT modular systems, self-propelled harvesters with integrated
---    cutters (e.g. potato/carrot/cotton), and multi-implement tractor trains (front topper + rear harvester).
---UA: Динамічно визначає вимоги жатки до потужності (к.с.) та її властивості з XML/специфікацій FS25.
---    Повністю підтримує стандартні комбайни, модульні системи NEXAT, самохідні комбайни з вбудованими жатками
---    (картопля/морква/бавовна) та зв'язки знарядь на тракторі (передній гичкозрізувач + задній комбайн).
function RHM_LoadCalculator:getAttachedHeaderInfo(vehicle)
    local headerHp = 0
    local maxWorkingSpeed = nil
    local isCutterActive = false
    local isPickup = false
    local isForageCutter = false
    local cutterCount = 0

    if not vehicle then
        return headerHp, 10.0, isCutterActive, isPickup, isForageCutter, cutterCount
    end

    -- Find the motorized carrier / tractor if vehicle is attached (e.g. NEXAT, tractor with front/rear implements)
    local motorCarrier = nil
    if vehicle.spec_motorized and vehicle.spec_motorized.motor then
        motorCarrier = vehicle
    else
        local root = vehicle.rootVehicle or (vehicle.getRootVehicle and vehicle:getRootVehicle())
        if root and root.spec_motorized and root.spec_motorized.motor then
            motorCarrier = root
        else
            local attacher = vehicle.attacherVehicle or (vehicle.getAttacherVehicle and vehicle:getAttacherVehicle())
            if attacher and attacher.spec_motorized and attacher.spec_motorized.motor then
                motorCarrier = attacher
            end
        end
    end

    -- Collect all objects in the harvesting train (reusing pre-allocated tables to eliminate GC allocations):
    for k in pairs(HEADER_SCANNED) do HEADER_SCANNED[k] = nil end
    for i = #HEADER_OBJECTS_TO_SCAN, 1, -1 do HEADER_OBJECTS_TO_SCAN[i] = nil end

    addHeaderScanObj(vehicle)

    if vehicle.getAttachedImplements then
        for _, implement in pairs(vehicle:getAttachedImplements()) do
            addHeaderScanObj(implement.object)
        end
    end

    if motorCarrier and motorCarrier ~= vehicle then
        addHeaderScanObj(motorCarrier)
        if motorCarrier.getAttachedImplements then
            for _, implement in pairs(motorCarrier:getAttachedImplements()) do
                addHeaderScanObj(implement.object)
            end
        end
    end

    -- Traverse collected equipment
    for _, obj in ipairs(HEADER_OBJECTS_TO_SCAN) do
        local isCutter = (obj.spec_cutter ~= nil or obj.spec_forageHarvesterCutter ~= nil 
                       or obj.spec_forageCutter ~= nil or obj.spec_pickup ~= nil)

        -- In trailed setups, a separate harvester implement consumes PTO power.
        -- Must NOT be the vehicle running RHM itself.
        local isTrailedHarvester = (obj ~= motorCarrier and obj ~= vehicle and obj.spec_combine ~= nil)
        local isGrapeOrOliveMachine = (obj == vehicle and self.combineMemory and (self.combineMemory.machineType == "grape" or self.combineMemory.machineType == "olive"))

        if isCutter or isTrailedHarvester or isGrapeOrOliveMachine then
            cutterCount = cutterCount + 1

            -- Check active state
            if obj.getIsTurnedOn and obj:getIsTurnedOn() then
                isCutterActive = true
            elseif vehicle.getIsTurnedOn and vehicle:getIsTurnedOn() then
                isCutterActive = true
            elseif vehicle.spec_combine and vehicle.spec_combine.isThreshing then
                isCutterActive = true
            end

            local objItem = obj.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename and g_storeManager:getItemByXMLFilename(obj.configFileName)
            local objCat = (objItem and objItem.categoryName) or ""
            local objCatLower = tostring(objCat):lower()
            local objTypeName = (obj.typeName or (obj.type and obj.type.name) or ""):lower()

            if obj.spec_forageHarvesterCutter ~= nil or obj.spec_forageCutter ~= nil or objCatLower:find("forage") ~= nil or objTypeName:find("forage") ~= nil then
                isForageCutter = true
            end
            if obj.spec_pickup ~= nil or objCatLower:find("pickup") ~= nil or objTypeName:find("pickup") ~= nil then
                isPickup = true
            end

            -- Working speed limit of the header/tool
            -- CRITICAL FIX: NEVER call obj:getSpeedLimit(true) on the vehicle itself,
            -- because vehicle:getSpeedLimit is hooked by RHM and returns our own dynamic speedLimit (locking it to 5 km/h)!
            local limit = nil
            if obj ~= vehicle then
                if obj.spec_cutter and obj.spec_cutter.maxWorkingSpeed then
                    limit = obj.spec_cutter.maxWorkingSpeed
                elseif obj.speedLimit and obj.speedLimit > 0 and obj.speedLimit < 50 then
                    limit = obj.speedLimit
                elseif obj.getSpeedLimit then
                    limit = obj:getSpeedLimit(true)
                end
                if limit and limit > 0 and limit < 50 then
                    obj._rhmDesignMaxSpeed = math.max(obj._rhmDesignMaxSpeed or 0, limit)
                    limit = obj._rhmDesignMaxSpeed
                elseif obj._rhmDesignMaxSpeed and obj._rhmDesignMaxSpeed > 0 then
                    limit = obj._rhmDesignMaxSpeed
                end
            else
                -- For self-propelled machines with integrated/built-in cutters (obj == vehicle):
                -- Use the genuine vanilla working speed captured before RHM limiting,
                -- or read directly from spec_cutter.maxWorkingSpeed or obj.speedLimit.
                if self.vanillaWorkingSpeed and self.vanillaWorkingSpeed > 0 then
                    limit = self.vanillaWorkingSpeed
                elseif self.genuineSpeedLimit and self.genuineSpeedLimit > 0 then
                    limit = self.genuineSpeedLimit
                elseif obj.spec_cutter and obj.spec_cutter.maxWorkingSpeed then
                    limit = obj.spec_cutter.maxWorkingSpeed
                elseif obj.speedLimit and obj.speedLimit > 0 and obj.speedLimit < 50 then
                    limit = obj.speedLimit
                end
            end

            if limit and limit > 0 and limit < 50 then
                if maxWorkingSpeed == nil then
                    maxWorkingSpeed = limit
                else
                    maxWorkingSpeed = math.min(maxWorkingSpeed, limit)
                end
            end

            -- Power consumption of the tool (HP)
            local ptoHp = 0
            if obj ~= motorCarrier then
                -- A: Check spec_powerConsumer
                if obj.spec_powerConsumer then
                    local pc = obj.spec_powerConsumer
                    local kw = pc.neededPtoPower or pc.neededMaxPtoPower or pc.neededMinPtoPower or pc.neededPower or 0
                    if kw and kw > 0 then
                        ptoHp = kw * 1.35962 -- kW to HP
                    end
                end
                -- B: Check getNeededPtoPower / getNeededPower methods
                if ptoHp == 0 then
                    if obj.getNeededPtoPower then
                        local kw = obj:getNeededPtoPower()
                        if kw and kw > 0 then ptoHp = kw * 1.35962 end
                    end
                end
                if ptoHp == 0 and obj.getNeededPower then
                    local kw = obj:getNeededPower()
                    if kw and kw > 0 then ptoHp = kw * 1.35962 end
                end
                -- C: Store item XML specs fallback
                if ptoHp == 0 and obj.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename then
                    local item = g_storeManager:getItemByXMLFilename(obj.configFileName)
                    if item and item.specs and item.specs.neededPower then
                        ptoHp = tonumber(item.specs.neededPower) or 0
                    end
                end
            end

            -- D: Resolve physical working width (including string store specs and 3D workAreas) before PTO bounds
            local width = obj._rhmCachedHeaderWidth or 0
            if width <= 0 and obj.getWorkingWidth then
                local w = tonumber(obj:getWorkingWidth())
                if w and w > 0 then width = w end
            end
            if width <= 0 and obj.spec_cutter and obj.spec_cutter.workingWidth then
                local w = tonumber(obj.spec_cutter.workingWidth)
                if w and w > 0 then width = w end
            end
            if width <= 0 and obj.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename then
                local item = g_storeManager:getItemByXMLFilename(obj.configFileName)
                if item and item.specs and item.specs.workingWidth then
                    local matchStr = string.match(tostring(item.specs.workingWidth), "%d+%.?%d*")
                    local parsed = matchStr and tonumber(matchStr) or nil
                    if parsed and parsed > 0 then width = parsed end
                end
            end
            if width <= 0 and obj.xmlFile and obj.xmlFile.getValue then
                local rawW = obj.xmlFile:getValue("vehicle.storeData.specs.workingWidth")
                if rawW then
                    local matchStr = string.match(tostring(rawW), "%d+%.?%d*")
                    local parsed = matchStr and tonumber(matchStr) or nil
                    if parsed and parsed > 0 then width = parsed end
                end
            end
            if width <= 0 and obj.spec_workArea and obj.spec_workArea.workAreas and MathUtil and getWorldTranslation then
                for _, wa in pairs(obj.spec_workArea.workAreas) do
                    if wa.start and wa.width then
                        local sx, _, sz = getWorldTranslation(wa.start)
                        local wx, _, wz = getWorldTranslation(wa.width)
                        local areaWidth = MathUtil.vector2Length(wx - sx, wz - sz)
                        if areaWidth > width then width = areaWidth end
                    end
                end
            end
            if width > 0 then
                obj._rhmCachedHeaderWidth = width
                self.lastHeaderWidth = width
            else
                width = 6.0
            end

            -- D: Enforce physical min/max power bounds based on working width and cutter type
            --    Prevents XML store "neededPower" (often combine engine recommendations) from over-penalizing small grain combines
            local minHpPerM = 5.5 -- Standard grain/draper cutter (cutterbar, reel, auger)
            local maxHpPerM = 8.5
            if isPickup then
                minHpPerM = 12.0 -- Windrow pickup reel
                maxHpPerM = 18.0
            elseif isForageCutter then
                minHpPerM = 11.0 -- Rotary row-independent forage header (~11-16 HP/m; avoids XML neededMaxPtoPower double-counting chop load)
                maxHpPerM = 16.0
            elseif isTrailedHarvester then
                minHpPerM = 22.0
                maxHpPerM = 32.0
            end

            local cropUpper = (self.currentCrop and string.upper(self.currentCrop)) or ""
            local fruitTypeIndex = vehicle.spec_combine and vehicle.spec_combine.lastValidInputFruitType
            if (not cropUpper or cropUpper == "" or cropUpper == "UNKNOWN") and fruitTypeIndex and fruitTypeIndex ~= 0 and g_fruitTypeManager then
                local fruitTypeDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitTypeIndex)
                if fruitTypeDesc and fruitTypeDesc.name then
                    cropUpper = string.upper(fruitTypeDesc.name)
                end
            end

            local mType = (self.combineMemory and self.combineMemory.machineType)
                or (vehicle and vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.machineType)
                or "grain"
            if cropUpper:find("CORN") or cropUpper:find("MAIZE") then
                if not isForageCutter then
                    minHpPerM = 16.0 -- Chopping corn header with stalk shredders
                    maxHpPerM = 22.0
                end
            elseif mType == "root" and (cropUpper == "PEA" or cropUpper == "PEAS"
                or cropUpper:find("GREENBEAN") or cropUpper:find("GREEN_BEAN") or cropUpper:find("SPINACH")) then
                minHpPerM = 24.0 -- Vegetable pod stripper / spinach cutter
                maxHpPerM = 32.0
            elseif mType == "root" and (cropUpper:find("POTATO") or cropUpper:find("BEET") or cropUpper:find("CARROT")
                or cropUpper:find("PARSNIP") or cropUpper:find("ONION") or cropUpper:find("GARLIC")) then
                minHpPerM = 20.0 -- Root intake & lifting knives / topper
                maxHpPerM = 30.0
            end

            ptoHp = math.min(width * maxHpPerM, math.max(ptoHp, width * minHpPerM))
            headerHp = headerHp + ptoHp
        end
    end

    -- If self-propelled machine with built-in cutter/shaker and no separate PTO consumer was registered:
    if headerHp == 0 and vehicle == motorCarrier and (vehicle.spec_cutter ~= nil or vehicle.getWorkingWidth ~= nil or vehicle.spec_combine ~= nil) then
        local width = 0
        if vehicle.getWorkingWidth then
            local w = vehicle:getWorkingWidth()
            if w and w > 0 then width = w end
        end
        if width == 0 and vehicle.spec_cutter and vehicle.spec_cutter.workingWidth then
            width = vehicle.spec_cutter.workingWidth
        end
        if width == 0 and vehicle.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename then
            local item = g_storeManager:getItemByXMLFilename(vehicle.configFileName)
            if item and item.specs and item.specs.workingWidth then
                width = tonumber(item.specs.workingWidth) or width
            end
        end

        local cropUpper = (self.currentCrop and string.upper(self.currentCrop)) or ""
        local isGrapeOrOlive = (cropUpper:find("GRAPE") or cropUpper:find("OLIVE")
            or (self.combineMemory and (self.combineMemory.machineType == "grape" or self.combineMemory.machineType == "olive")))

        if width == 0 then
            width = isGrapeOrOlive and 2.5 or 3.0
        end

        local fruitTypeIndex = vehicle.spec_combine and vehicle.spec_combine.lastValidInputFruitType
        if (not cropUpper or cropUpper == "" or cropUpper == "UNKNOWN") and fruitTypeIndex and fruitTypeIndex ~= 0 and g_fruitTypeManager then
            local fruitTypeDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitTypeIndex)
            if fruitTypeDesc and fruitTypeDesc.name then
                cropUpper = string.upper(fruitTypeDesc.name)
            end
        end

        local selfMType = (self.combineMemory and self.combineMemory.machineType)
            or (vehicle and vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.machineType)
            or "grain"
        local isStripper = (selfMType == "root") and (cropUpper == "PEA" or cropUpper == "PEAS"
            or cropUpper:find("GREENBEAN") or cropUpper:find("GREEN_BEAN") or cropUpper:find("SPINACH"))
        local hpPerMeter = 22.0
        if isStripper then
            hpPerMeter = 28.0
        elseif isGrapeOrOlive then
            hpPerMeter = 14.0 -- Shaker tunnel rods and extractor turbines (~35 HP total)
        end
        headerHp = width * hpPerMeter
        self.lastHeaderWidth = width

        if vehicle.getIsTurnedOn and vehicle:getIsTurnedOn() then
            isCutterActive = true
            cutterCount = math.max(1, cutterCount)
        end
    end

    maxWorkingSpeed = maxWorkingSpeed or self.vanillaWorkingSpeed or (self.genuineSpeedLimit > 0 and self.genuineSpeedLimit) or 10.0
    return headerHp, maxWorkingSpeed, isCutterActive, isPickup, isForageCutter, cutterCount
end

---EN: Dynamically calculates the physical specific processing energy (HP per t/h) from authentic FS25 FruitTypeDesc & FillTypeDesc data
---    using an agricultural two-component biomass model (ASABE D497.7 / EP496: harvested product stream + MOG/stem biomass stream).
---UA: Динамічно розраховує питому енергію обмолоту/подрібнення (к.с. на т/год) з реальних даних FruitTypeDesc та FillTypeDesc у FS25
---    за двокомпонентною фізичною моделлю біомаси (ASABE D497.7 / EP496: потік продукту в бункер + потік стебел/соломи MOG).
function RHM_LoadCalculator:getCropSpecificEnergy(fruitTypeIndex, fillTypeIndex, machineType, isPickup, isForageCutter)
    machineType = machineType or "grain"

    local fruitTypeDesc = nil
    if g_fruitTypeManager then
        if fruitTypeIndex and fruitTypeIndex ~= 0 and fruitTypeIndex ~= FruitType.UNKNOWN then
            fruitTypeDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitTypeIndex)
        end
        -- Reverse lookup for windrow/cut fillTypes when picking up swaths (where inputFruitType == 0)
        if not fruitTypeDesc and fillTypeIndex and fillTypeIndex ~= 0 and fillTypeIndex ~= FillType.UNKNOWN then
            local revIdx = (g_fruitTypeManager.windrowCutFillTypeIndexToFruitTypeIndex and g_fruitTypeManager.windrowCutFillTypeIndexToFruitTypeIndex[fillTypeIndex])
                or (g_fruitTypeManager.getFruitTypeIndexByFillTypeIndex and g_fruitTypeManager:getFruitTypeIndexByFillTypeIndex(fillTypeIndex))
            if revIdx and revIdx ~= 0 then
                fruitTypeDesc = g_fruitTypeManager:getFruitTypeByIndex(revIdx)
            end
        end
    end

    local fillTypeDesc = nil
    if g_fillTypeManager and fillTypeIndex and fillTypeIndex ~= 0 and fillTypeIndex ~= FillType.UNKNOWN then
        fillTypeDesc = g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
    end
    if not fillTypeDesc and fruitTypeDesc and fruitTypeDesc.fillType then
        fillTypeDesc = fruitTypeDesc.fillType
    end

    local cropName = "UNKNOWN"
    if fruitTypeDesc and fruitTypeDesc.name then
        cropName = string.upper(fruitTypeDesc.name)
    elseif fillTypeDesc and fillTypeDesc.name then
        cropName = string.upper(fillTypeDesc.name)
    elseif self.currentCrop then
        cropName = string.upper(self.currentCrop)
    end

    if not fruitTypeDesc and g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByName and cropName ~= "UNKNOWN" then
        local cleanCrop = cropName:gsub("_WINDROW$", ""):gsub("_CUT$", ""):gsub("_FORAGE$", "")
        fruitTypeDesc = g_fruitTypeManager:getFruitTypeByName(cleanCrop) or g_fruitTypeManager:getFruitTypeByName(cropName)
    end

    -- 1. Resolve product bulk density (kg/L = t/m^3) directly from FS25 FillTypeManager
    local density = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter
        and RHM_UnitConverter.getCropDensityKgPerLiter((fillTypeDesc and fillTypeDesc.index) or (fruitTypeDesc and fruitTypeDesc.fillType and fruitTypeDesc.fillType.index) or cropName)) or 0.75

    -- 2. Resolve base harvest litersPerSqm and windrow litersPerSqm from FS25 FruitTypeDesc
    local lpsqm = 0.85
    local windrowLpsqm = 0.0
    local hasStraw = false
    if fruitTypeDesc then
        if fruitTypeDesc.literPerSqm and fruitTypeDesc.literPerSqm > 0 then
            lpsqm = fruitTypeDesc.literPerSqm
        elseif fruitTypeDesc.harvest and fruitTypeDesc.harvest.literPerSqm and fruitTypeDesc.harvest.literPerSqm > 0 then
            lpsqm = fruitTypeDesc.harvest.literPerSqm
        elseif fruitTypeDesc.litersPerSqm and fruitTypeDesc.litersPerSqm > 0 then
            lpsqm = fruitTypeDesc.litersPerSqm
        end
        if fruitTypeDesc.hasWindrow ~= nil then
            hasStraw = (fruitTypeDesc.hasWindrow == true)
        end
        if hasStraw and fruitTypeDesc.windrowLiterPerSqm and fruitTypeDesc.windrowLiterPerSqm > 0 then
            windrowLpsqm = fruitTypeDesc.windrowLiterPerSqm
        end
    else
        hasStraw = (cropName == "WHEAT" or cropName == "BARLEY" or cropName == "OAT" or cropName == "OATS"
                 or cropName == "RYE" or cropName == "SPELT" or cropName == "TRITICALE" or cropName:find("RICE") ~= nil)
        if hasStraw then
            windrowLpsqm = 3.68
        end
    end

    -- 3. Resolve FORAGEHARVESTER converter multiplier when operating as a forage chopper (e.g. MAIZE -> CHAFF 7.8x, cereals -> CHAFF 4.0x, POPLAR -> WOODCHIPS 3.0x)
    local convFactor = 1.0
    if (machineType == "forage" or isForageCutter) and not isPickup and g_fruitTypeManager and g_fruitTypeManager.getConverterDataByName then
        local forageConv = g_fruitTypeManager:getConverterDataByName("FORAGEHARVESTER")
        local fIdx = (fruitTypeDesc and fruitTypeDesc.index) or fruitTypeIndex
        if forageConv and fIdx and forageConv[fIdx] and forageConv[fIdx].conversionFactor and forageConv[fIdx].conversionFactor > 0 then
            convFactor = forageConv[fIdx].conversionFactor
            if forageConv[fIdx].fillTypeIndex and g_fillTypeManager then
                local convFill = g_fillTypeManager:getFillTypeByIndex(forageConv[fIdx].fillTypeIndex)
                if convFill and convFill.massPerLiter and convFill.massPerLiter > 0 then
                    density = convFill.massPerLiter * 1000.0
                end
            end
        elseif cropName == "MAIZE" or cropName == "CORN" or cropName == "MAIZE_FORAGE" then
            convFactor = 7.8
        elseif cropName:find("SUNFLOWER") then
            convFactor = 6.0
        elseif cropName:find("POPLAR") or cropName:find("WOOD") then
            convFactor = 3.0
        elseif hasStraw then
            convFactor = 4.0
        end
    end

    -- Effective liters per sqm entering the machine's processing stream
    local effectiveLpsqm = lpsqm * convFactor
    if isPickup and (machineType == "forage" or isForageCutter) and windrowLpsqm > lpsqm then
        effectiveLpsqm = windrowLpsqm
    end

    -- Base unfertilized yield (t/ha) and reference mid-fertilized field yield yRef (t/ha)
    local baseYieldTHa = math.max(0.5, effectiveLpsqm * 10.0 * density)
    local yRef = math.max(1.0, baseYieldTHa * 1.15)
    self.lastBaseYieldTHa = baseYieldTHa
    self.lastYRef = yRef

    -- 4. Physical Two-Component Specific Energy Calculation (HP per t/h of harvested output)
    --    Zero hardcoded per-crop eSpec constants: derived dynamically from FS25 product density (kg/L),
    --    effectiveLpsqm (L/m^2), baseYieldTHa (t/ha), windrowLiterPerSqm, and cutHeight!
    local cutHeight = (fruitTypeDesc and fruitTypeDesc.cutHeight) or 0.15
    local rawSpecificEnergy = 5.0
    local alpha = 0.68
    local minFactor = 0.45

    if machineType == "forage" or isForageCutter then
        -- FORAGE HARVESTERS (ASABE D497.7 cutterhead + kernel processor + accelerator blower):
        -- Entire above-ground biomass enters the chopping drum.
        -- Specific shearing + acceleration work scales inversely with bulk density (fibrous/woody mass vs wet silage)
        -- and proportionally with dry-matter / stem height.
        alpha = 0.15
        minFactor = 0.75
        if isPickup then
            -- Swath pickup: pre-cut windrow, kernel processor disengaged.
            -- Low-density dry swaths (straw 0.043 kg/L, hay 0.07 kg/L) are volume-limited in cutterhead & blower.
            local densityRelief = math.max(0.55, math.min(3.80, math.pow(0.20 / math.max(0.04, density), 0.85)))
            rawSpecificEnergy = 1.75 + (0.95 * densityRelief)
        else
            -- Direct-cut standing forage (corn/sorghum silage, whole-crop cereal GPS, standing grass, or short-rotation woodchips):
            -- Woody chipper crops (convFactor <= 3.1 with high dry density >= 0.38 kg/L and high yield > 20 t/ha) draw high cutterhead shear power;
            -- Kernel-processed high-conversion crops (convFactor >= 5.0) draw drum + cracker roll power;
            -- Direct-cut grass/legumes draw disc mower + wet stem shear power.
            local isWoodyChip = (convFactor >= 2.5 and convFactor <= 3.2 and baseYieldTHa >= 20.0 and density >= 0.35)
            if isWoodyChip then
                rawSpecificEnergy = 2.20 + (185.0 / math.max(15.0, baseYieldTHa))
            else
                local kpPower = (convFactor >= 5.0) and 0.40 or 0.0
                local stemShear = 1.10 + (13.0 / math.max(8.0, baseYieldTHa))
                rawSpecificEnergy = stemShear + kpPower
            end
        end

    elseif machineType == "root" then
        -- ROOT, TUBER, CANE & VEGETABLE HARVESTERS:
        -- Combines mass-proportional lifting/cleaning/conveying work with area-proportional vine/soil separation:
        --   E_spec = e_mass + (P_area_separation / baseYieldTHa)
        -- Automatically adapts across 3 t/ha leafy/pod vegetables, 20 t/ha cane, and 30-50 t/ha subterranean root crops!
        alpha = 0.22
        minFactor = 0.75
        local eMass = 1.48
        local areaSeparationHp = 56.0
        if isSurfaceVegetableOrCane(cropName) then
            if density <= 0.25 then
                -- Low-density stalk/leaf biomass (sugarcane 0.18 kg/L, spinach 0.13 kg/L): extractor fans + cutter bars
                eMass = 2.70 + (0.72 / math.max(0.10, density))
                areaSeparationHp = 63.0
            else
                -- Surface pod/vine strippers (peas, green beans, cabbage)
                eMass = 2.05
                areaSeparationHp = 60.0
            end
        end
        rawSpecificEnergy = eMass + (areaSeparationHp / math.max(2.2, baseYieldTHa))

    elseif machineType == "cotton" then
        -- High-speed spindle picking drums + pneumatic air ducts + on-board bale compaction chamber:
        -- Automatically derived from low lint bulk density (0.23 kg/L) and base lint yield per hectare (~1.14 t/ha)
        alpha = 0.15
        minFactor = 0.75
        rawSpecificEnergy = (1.60 / math.max(0.15, density)) + (54.0 / math.max(0.8, baseYieldTHa))

    elseif machineType == "grape" or machineType == "olive" then
        -- Straddle shaker rods + pneumatic leaf extractors + sorting conveyors:
        -- Scales automatically with fruit yield per hectare (baseYieldTHa ~ 11 t/ha)
        alpha = 0.15
        minFactor = 0.75
        local shakerWorkPerHa = (machineType == "grape") and 22.0 or 14.0
        rawSpecificEnergy = 1.55 + (shakerWorkPerHa / math.max(4.0, baseYieldTHa))

    else
        -- GRAIN COMBINE HARVESTERS (Two-Component Grain + MOG Threshing Physics):
        -- Fertilized FS25 grain/oilseed fields typically yield ~1.55x-1.95x unfertilized baseYieldTHa;
        -- anchor yRef at 1.55x with alpha = 0.50 so specific energy stays authentic on 11-16 t/ha fields
        -- without altering forage, root, cotton, grape, or olive branches.
        yRef = math.max(1.0, baseYieldTHa * 1.60)
        self.lastYRef = yRef
        alpha = 0.56

        -- 1. Pure kernel threshing, auger elevation, and cleaning shoe load: eGrain = 1.35 HP per (t/h of grain).
        -- 2. Straw & chaff (MOG) deformation, walker/rotor transport: derived directly from FS25 crop traits
        --    (windrowLiterPerSqm, cutHeight, hasWindrow, and baseYieldTHa) without any crop-name table!
        local eGrain = 1.35

        -- Base MOG power per hectare derived from physical FS25 foliage properties:
        --   a) Crops with windrow straw (hasStraw / windrowLpsqm > 0): scales with windrowLiterPerSqm relative to 3.68 L/m^2.
        --   b) High-cut row crops without straw windrow (cutHeight >= 0.50m, e.g. sunflower 1.0m): only upper heads enter drum.
        --   c) Ear-snapping row crops without straw windrow and dense grain (density >= 0.78 kg/L, hasStraw == false, cutHeight >= 0.18m, e.g. maize):
        --      stalks are pulled down by snapping rolls under the header; only cobs enter the rotor!
        --   d) Low-cut pod/pulse crops without cereal straw windrow: moderate vine volume.
        local isRowHeadCrop = cropName:find("CORN") or cropName:find("MAIZE")
            or cropName:find("SORGHUM") or cropName:find("SUNFLOWER") or cropName:find("SAFFLOWER")
        self.lastCropHasStraw = (not isRowHeadCrop) and (hasStraw == true)
        local mogPowerPerBaseHa = 18.5
        if cropName:find("SUNFLOWER") or cropName:find("SAFFLOWER") then
            mogPowerPerBaseHa = 17.5
        elseif cropName:find("CORN") or cropName:find("MAIZE") or cropName:find("SORGHUM") then
            mogPowerPerBaseHa = 19.0
        elseif hasStraw and windrowLpsqm > 0 then
            local strawRatio = math.max(0.70, math.min(1.25, windrowLpsqm / 3.68))
            -- Light oilseeds/hulls with full windrow (density < 0.65 kg/L) have branched pod/hull volume in the drum
            local podCanopyFactor = (density < 0.65) and 1.06 or 1.00
            mogPowerPerBaseHa = 18.5 * strawRatio * podCanopyFactor
        elseif not hasStraw then
            if cropName:find("RICE") then
                mogPowerPerBaseHa = 25.0
            elseif cutHeight >= 0.50 then
                mogPowerPerBaseHa = 17.5
            elseif density >= 0.78 then
                mogPowerPerBaseHa = 19.0
            else
                mogPowerPerBaseHa = 22.0
            end
        end

        rawSpecificEnergy = eGrain + (mogPowerPerBaseHa / math.max(1.2, baseYieldTHa))

        -- Swath pickup header on grain combine: pre-cut sun-cured windrow reduces cylinder threshing resistance by ~35%
        if isPickup then
            rawSpecificEnergy = rawSpecificEnergy * 0.65
        end
    end

    -- 5. DYNAMIC HARVEST INDEX & FIELD YIELD ADAPTATION (Precision Farming / Fertilization / Bee Bonus):
    -- As local field yield rises above yRef, grain mass grows faster than straw mass (Harvest Index improvement),
    -- so specific energy per ton of grain decreases smoothly along (yRef / actualYield)^alpha, while total power (avgTph * eSpec) still rises!
    local actualYield = self.currentYield or 0
    if actualYield < 0.5 then
        actualYield = yRef
    end

    local yieldRatio = yRef / actualYield
    local yieldFactor = math.pow(yieldRatio, alpha)
    yieldFactor = math.max(minFactor, math.min(1.25, yieldFactor))
    self.lastYieldFactor = yieldFactor

    return rawSpecificEnergy * yieldFactor
end

---EN: Sets base performance mass / UA: Встановлює базову продуктивність (маса)

function RHM_LoadCalculator:setBasePerformance(basePerfMass)
    self.basePerfMass = basePerfMass
    if not self.lastEffectiveHp and basePerfMass and basePerfMass > 0 then
        self.lastEffectiveHp = math.max(100, basePerfMass * 3.6 * resolveMachineNominalHpPerTph(self, nil))
    end

    rhm_log(string.format("RHM [RHM_LoadCalculator]: RHM: Base performance set to %.2f kg/s (%.1f t/h)", 
        self.basePerfMass, self.basePerfMass * 3.6))
end

---EN: Calculates nominal base throughput capacity (kg/s) based on engine horsepower and machine type.
---UA: Розраховує номінальну базову пропускну здатність (кг/с) на основі потужності двигуна та типу машини.
function RHM_LoadCalculator:getBasePerformanceFromPower(vehicle)
    local hp = self:getEnginePowerHp(vehicle)
    local hpPerTph = resolveMachineNominalHpPerTph(self, vehicle)
    local nominalTph = hp / hpPerTph

    local nominalKgPerSec = (nominalTph * 1000) / 3600
    rhm_log(string.format("RHM [RHM_LoadCalculator]: Nominal base capacity for %s (%d HP): %.1f t/h (%.2f kg/s)", 
        vehicle:getFullName(), hp, nominalTph, nominalKgPerSec))
    return nominalKgPerSec
end

---EN: Updates load calculation variables / UA: Оновлює дані для розрахунку навантаження
