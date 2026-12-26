-- EN: Physics-based engine load and speed limit calculator for combine harvesters.
--     Tracks cut area and harvested mass each tick to compute: engine load (%),
--     dynamic speed limit, productivity (t/h, L/h), yield (t/ha), and crop loss (%)
--     from combine settings deviation. Supports grain, forage, root, and cotton types.
-- UA: Фізичний калькулятор навантаження двигуна та ліміту швидкості для комбайнів.
--     Відстежує площу зрізу та масу врожаю кожен тік для розрахунку: навантаження (%),
--     динамічного ліміту швидкості, продуктивності (т/год, л/год), врожайності (т/га)
--     та втрат врожаю (%) від відхилення налаштувань. Підтримує зернові, форажні, коренеплоди, бавовну.
RHM_LoadCalculator = {}
local LoadCalculator_mt = Class(RHM_LoadCalculator)

local MOISTURE_YELLOW_SPAN = 4.0

local function computeGrainMoistureDrag(excessPct)
    if excessPct <= 0.0 then
        return 0.0
    end
    local yellowPart = math.min(MOISTURE_YELLOW_SPAN, excessPct)
    local redPart = math.max(0.0, excessPct - MOISTURE_YELLOW_SPAN)
    return math.min(0.32, (yellowPart * 0.012) + (redPart * 0.024))
end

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

function RHM_LoadCalculator.new(modDirectory)
    local self = setmetatable({}, LoadCalculator_mt)

    self.modDirectory = modDirectory or g_currentModDirectory

    -- EN: average load calculation data / UA: Дані для розрахунку середнього навантаження
    self.totalDistance = 0
    self.totalArea = 0
    self.currentTime = 0
    self.avgTime = 800  -- EN: 800ms between measuring / UA: 800мс між вимірами
    self.distanceForMeasuring = 2.0  -- EN: 2.0 meters / UA: 2.0 метри

    -- EN: Base perf (will be set in onLoad) / UA: Базова продуктивність (оновиться в onLoad)
    self.basePerfMass = 0  -- EN: kg per second / UA: кг на секунду
    self.currentAvgMass = 0
    self.lastAvgMass = 0  -- EN: Prior average for acceleration / UA: Попереднє середнє для прискорення
    self.rawAvgMass = 0  -- EN: Raw unsmoothed value for braking / UA: Сире незгладжене для гальмування

    -- EN: Current Load Enum / UA: Поточне навантаження
    self.engineLoad = 0
    self.speedLimit = 5.5  -- EN: Initial approach km/h limit / UA: Початковий ліміт швидкості входу
    self.genuineSpeedLimit = -1  -- EN: Genuine limits from game db / UA: Ліміт з гри
    self.lastCropType = nil  -- EN: Last crop / UA: Остання культура
    self.lastHarvestTime = 0  -- EN: Last harvest time / UA: Час останнього збирання

    -- Crop loss and productivity
    self.cropLoss = 0  -- EN: Current crop loss (%) / UA: Поточні втрати врожаю (%)
    self.cutterWearLoss = 0   -- EN: Loss from cutterbar knife wear (%) / UA: Втрати від зносу жатки (%)
    self.combineWearLoss = 0  -- EN: Loss from thresher wear (%) / UA: Втрати від зносу комбайна (%)
    self.totalWearLoss = 0    -- EN: Total mechanical wear loss (%) / UA: Сумарні втрати від зносу (%)
    self.lastCutterDamage = 0 -- EN: Cached cutter damage (0..1) / UA: Кешований знос жатки
    self.lastCombineDamage = 0 -- EN: Cached combine damage (0..1) / UA: Кешований знос комбайна
    self.currentMoisture = 0
    self.currentMoistureLimit = 14.5
    self.currentMoistureMode = "grain"
    self.currentStrawWetnessRatio = 0
    self.currentSoilMoisturePct = 18.0
    self.currentSoilWetnessRatio = 0
    self.currentSoilState = "optimal"
    self.currentMoistureSource = "rhm"
    self.lastStrawHeaderMult = 1.0
    self.lastStrawChopperMult = 1.0
    self.tonPerHour = 0  -- EN: Yield in T/h / UA: Продуктивність в Т/год
    self.litersPerHour = 0  -- EN: Yield in L/h / UA: Продуктивність в Л/год
    self.hectaresPerHour = 0 -- EN: Area rate in ha/h / UA: Продуктивність в га/год
    self.totalOutputMass = 0  -- EN: Total harvested mass / UA: Загальна маса зібраного врожаю
    self.currentYield = 0     -- EN: Real-time smoothed yield (t/ha) / UA: Поточна згладжена врожайність
    self.lastValidYield = 0   -- EN: Last valid non-zero harvesting yield (t/ha) / UA: Остання валідна врожайність

    -- EN: Yield counters accumulation / UA: Накопичення продуктивності
    self.productivityMass = 0  -- EN: Accumulated mass (kg) / UA: Накопичена маса (кг)
    self.productivityLiters = 0  -- EN: Accumulated volume (L) / UA: Накопичений об'єм (л)
    self.productivityTime = 0  -- EN: Accumulation time (ms) / UA: Час накопичення (мс)
    self.productivityUpdateInterval = 3000  -- EN: Update interval (ms) / UA: Інтервал оновлення

    -- EN: Load accumulator / UA: Накопичувач навантаження
    self.loadAccumulatedMass = 0 -- kg
    self.harvestActiveTime = 0   -- EN: Duration of active harvesting (ms) / UA: Тривалість активного косіння (мс)
    self.underloadTimer = 0      -- EN: Sustained underload confirmation timer (ms) / UA: Таймер підтвердження низького навантаження
    self.idleHarvestTime = 0     -- EN: Time without crop flow (ms) / UA: Час без потоку культури
    self.lastUpdateInterval = 300
    self.cropPowerSlope = 0      -- EN: Rolling crop processing power slope (HP per km/h) / UA: Ковзний нахил потужності обмолоту
    self.steadyFieldMass = 0     -- EN: Rolling baseline field crop intake (kg/s) / UA: Базова продуктивність маси на полі

    -- Combine RHMSettings System
    self.combineMemory = nil  -- EN: Will be set by rhm_Combine / UA: Буде встановлено з rhm_Combine
    self.threshingType = "grain" -- EN: Threshing system type (grain, forage, root, specialty) / UA: Тип молотильної системи
    self.currentCrop = nil    -- EN: Current crop for loss calc / UA: Поточна культура для розрахунку втрат
    self.lastHarvestingSpeed = nil -- EN: Remembered stable harvesting speed / UA: Запам'ятована швидкість збирання
    self.cropHarvestingSpeeds = {} -- EN: Per-crop remembered harvesting speeds / UA: Запам'ятовані швидкості по культурах
    self.cropObservedYields = {}   -- EN: Per-crop observed field yields (t/ha) / UA: Спостережені врожайності по культурах (т/га)
    self.lastRawLoadRatio = 0
    self.lastPowerCropRaw = 0
    self.lastRawTotalLoad = 0
    self.engineLoadRate = 0
    self._lastLookLogTime = -99999
    self._lookAheadClearTime = 0
    self._lookAheadSeenCrop = false
    self._driftPhase = math.random() * 6.283185
    self.lastAntiSlugActive = false
    self.lastAntiSlugReliefPct = 0
    self.isActivelyHarvesting = false
    self.smoothedSlopeAngle = 0
    self.smoothedBodyRollDeg = 0
    self.smoothedBodyPitchDeg = 0
    self.smoothedTerrainSlopeDeg = 0
    self.isSlopeLevelingActive = false
    self.hasSlopeCompensation = false
    self.slopeBodySource = "root"
    self._slopeBodyNode = nil
    self._slopeBodyVehicle = nil
    self._slopeBodyMachineType = nil
    self._slopeUpX = 0
    self._slopeUpY = 1
    self._slopeUpZ = 0
    self._slopeInitialized = false
    self.isStrawChopperActive = false -- EN: Whether straw chopper is actively engaging straw / UA: Чи активний подрібнювач соломи
    self.lastPowerChopper = 0     -- EN: Current straw chopper power consumption (HP) / UA: Споживання подрібнювача (к.с.)
    self.lastPowerForageFeed = 0   -- EN: Forage harvester feed rolls power (HP) / UA: Потужність живильних вальців (к.с.)
    self.lastPowerForageDrum = 0   -- EN: Forage cutterhead drum power (HP) / UA: Потужність подрібнювального барабана (к.с.)
    self.lastPowerForageBlower = 0 -- EN: Forage discharge accelerator power (HP) / UA: Потужність прискорювача викиду (к.с.)
    self.lastPowerUnload = 0       -- EN: Unloading auger/conveyor power draw (HP) / UA: Потужність шнека/транспортера вивантаження (к.с.)
    self.smoothedUnloadPowerHp = 0 -- EN: Clutch-smoothed unloading power draw (HP) / UA: Згладжена потужність вивантаження (к.с.)
    self.tailingsRatio = 0.0       -- EN: Smoothed tailings return elevator load (0..100%) / UA: Завантаження колосового елеватора дообмолоту
    self.impurityPct = 0.0         -- EN: Smoothed tank impurity/trash/dirt/leaves (%) / UA: Сміттєва домішка/земля/листя (%)
    self.crackedPct = 0.0          -- EN: Smoothed cracked/bruised/damaged crop (%) / UA: Бите/пошкоджене зерно (%)
    self.grainGrade = 0            -- EN: Current quality grade (0=N/A, 1..4) / UA: Поточний клас якості (0=Н/Д, 1..4)
    self.hasQualitySupport = false -- EN: True for grain, root, grape, olive / UA: True для зернових, коренеплодів, винограду й оливок

    -- EN: Pre-allocated circular ring buffers for rolling metrics (zero runtime table allocations)
    -- UA: Попередньо виділені кільцеві буфери для ковзних метрик (без виділення пам'яті в рантаймі)
    local PROD_RING_SIZE = 180
    self.prodRingSize = PROD_RING_SIZE
    self.prodRingMass = {}
    self.prodRingLiters = {}
    self.prodRingTime = {}
    self.prodRingArea = {}
    for i = 1, PROD_RING_SIZE do
        self.prodRingMass[i] = 0
        self.prodRingLiters[i] = 0
        self.prodRingTime[i] = 0
        self.prodRingArea[i] = 0
    end
    self.prodRingHead = 1
    self.prodSumMass = 0
    self.prodSumLiters = 0
    self.prodSumTime = 0
    self.prodSumArea = 0

    local YIELD_RING_SIZE = 180
    self.yieldRingSize = YIELD_RING_SIZE
    self.yieldRingMass = {}
    self.yieldRingArea = {}
    for i = 1, YIELD_RING_SIZE do
        self.yieldRingMass[i] = 0
        self.yieldRingArea[i] = 0
    end
    self.yieldRingHead = 1
    self.yieldSumMass = 0
    self.yieldSumArea = 0

    -- EN: Governor & entry-peak diagnostic telemetry (pre-allocated circular trace, zero hot-loop table allocations)
    -- UA: Телеметрія регулятора та детектор піку заходу (попередньо виділений буфер без алокацій у гарячому циклі)
    self.lastGovAction = "IDLE"
    self.lastLookAheadStatus = "OFF"
    self.lastLookAheadCrop = "--"
    self.entryStartSpeed = 0
    self.entryPeakLoadPct = 0
    self.entryPeakTimeSec = 0
    self._inCropPass = false
    self._traceBrakeLogged = false
    self._tracePeakLogged = false
    self._tracePeakLoggedVal = 0
    self._traceSettledLogged = false
    self._lastLookLogged = false
    self.govTraceSize = 6
    self.govTrace = {}
    for i = 1, self.govTraceSize do
        self.govTrace[i] = ""
    end
    self.govTraceHead = 0
    self.govTraceCount = 0

    self.debug = false  -- EN: Kept for compatibility, unused / UA: Залишено для сумісності, не використовується
    rhm_log("RHM [RHM_LoadCalculator]: RHM: RHM_LoadCalculator initialized")

    return self
end

---EN: Resolves engine horsepower (HP) from vehicle motorized spec, configuration, or carrier tractor (NEXAT/towed).
---UA: Визначає потужність двигуна (к.с.) зі специфікації, конфігурації техніки або тягового трактора (NEXAT/причіпні).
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
            local configs = motorObj.configurations or {}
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
    local govMode = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.speedGovernorMode) or 1
    if govMode == 3 and self.lastEffectiveHp and self.lastEffectiveHp < 160 and (not self.speedLimit or self.speedLimit > 3.5) then
        self.speedLimit = 3.5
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
function RHM_LoadCalculator:update(vehicle, dt, mass)
    -- EN: Safety check for vehicle parameter
    -- UA: Перевірка безпеки для параметра vehicle
    if not vehicle then
        return
    end

    self.totalDistance = self.totalDistance + (vehicle.lastMovedDistance or 0)
    self.loadAccumulatedMass = (self.loadAccumulatedMass or 0) + (mass or 0)

    local hasCropFlow = (mass and mass > 0) or ((self.currentAvgMass or 0) > 0.05)
    if hasCropFlow then
        self.harvestActiveTime = (self.harvestActiveTime or 0) + dt
        self.idleHarvestTime = 0
    else
        self.idleHarvestTime = (self.idleHarvestTime or 0) + dt
        if self.idleHarvestTime > 3500 then
            -- Reset entry grace period after 3.5s of no crop intake (e.g. at field turns/headlands)
            self.harvestActiveTime = 0
            self.underloadTimer = 0
            self._inCropPass = false
            self._lastLookLogged = false
        end
    end

    -- EN: Balanced measurement window (800ms / 2.0m) adapts at low crawl speeds to density-map grid pitch
    -- UA: Збалансоване вікно вимірювання (800мс / 2.0м) адаптується на малих швидкостях до кроку сітки карти
    local targetInterval = self.avgTime or 800
    local targetDistance = self.distanceForMeasuring or 2.0
    if (self.harvestActiveTime or 0) < 1500 and (self.lastAvgMass or 0) < 0.1 then
        targetInterval = 350
        targetDistance = 0.8
    end

    local curSpeed = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or self.speedLimit or 5.5
    local sqmPerPixel = (g_currentMission and g_currentMission._rhmFruitPixelsToSqm)
        or (g_currentMission and type(g_currentMission.getFruitPixelsToSqm) == "function" and g_currentMission:getFruitPixelsToSqm())
        or 0.25
    local pixelPitch = math.max(0.5, math.min(2.0, math.sqrt(math.max(0.01, sqmPerPixel))))

    self.currentTime = self.currentTime + dt
    local readyToUpdate = false
    if (self.harvestActiveTime or 0) >= 1500 and curSpeed >= 0.4 and curSpeed < 5.0 and hasCropFlow then
        local minGridDist = math.max(1.1, pixelPitch * 1.5)
        readyToUpdate = (self.totalDistance > targetDistance)
            or (self.currentTime > targetInterval and (self.totalDistance >= minGridDist or self.currentTime >= 2200))
    else
        readyToUpdate = (self.currentTime > targetInterval or self.totalDistance > targetDistance)
    end

    if readyToUpdate then
        self.lastUpdateInterval = self.currentTime
        local _perfDiag = RHM_DiagnosticTool
        local _perfT0 = (_perfDiag and _perfDiag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil
        self:updateSettingsImpact() -- EN: Recalculate settings penalty / UA: Перераховання штрафу налаштувань
        self:calculateEngineLoad(vehicle)
        self:calculateSpeedLimit(vehicle)
        if _perfT0 ~= nil then
            _perfDiag.perfSample("loadCalc", (getTimeSec() - _perfT0) * 1000.0)
        end

        -- EN: Reset tick accumulators / UA: Скидаємо лічильники
        self.currentTime = 0
        self.loadAccumulatedMass = 0
        self.totalDistance = 0
    end
end

---EN: Calculates Engine Load using the physical power-balance model: P_total = P_base + P_header(v) + P_process.
---UA: Розраховує навантаження на двигун за фізичною моделлю балансу потужностей: P_total = P_base + P_header(v) + P_process.
function RHM_LoadCalculator:calculateEngineLoad(vehicle)
    if self.currentTime <= 0 then
        return
    end

    local spec_combine = vehicle.spec_combine
    local rhmSpec = vehicle.spec_rhm_Combine

    if not spec_combine then
        rhm_log("RHM [RHM_LoadCalculator]: WARNING - vehicle.spec_combine is nil, using fallback values")
        self.engineLoad = 0
        return
    end

    -- Keep currentCrop synchronized from combine memory
    if self.combineMemory and self.combineMemory.currentCrop then
        self.currentCrop = self.combineMemory.currentCrop
    end

    local machineType = (rhmSpec and rhmSpec.combineMemory) and rhmSpec.combineMemory.machineType or "grain"

    -- 1. HEADER INFO & POWER CONSUMPTION (PTO)
    local headerHp, maxWorkingSpeed, isCutterActive, isPickup, isForageCutter = self:getAttachedHeaderInfo(vehicle)
    self.headerHp = headerHp
    self.maxWorkingSpeed = maxWorkingSpeed
    self.isCutterActive = isCutterActive
    self.isPickup = isPickup
    self.isForageCutter = isForageCutter

    -- Resolve fruit type and fill type for processing energy lookup
    local inputFruitType = spec_combine.lastValidInputFruitType or 0
    local outputFillType = (rhmSpec and rhmSpec.lastFillType) or 0

    -- Fallback pickup detection: WINDROW, or fruitType 0 only when actively feeding non-root swath mass
    if not isPickup then
        local fruitTypeDesc = g_fruitTypeManager and g_fruitTypeManager:getFruitTypeByIndex(inputFruitType)
        local fruitName = (fruitTypeDesc and fruitTypeDesc.name and string.upper(fruitTypeDesc.name)) or ""
        local hasSwathFeed = (inputFruitType == 0 and machineType ~= "root" and outputFillType ~= 0
            and ((self.loadAccumulatedMass or 0) > 0 or (self.currentAvgMass or 0) > 0.05))
        if fruitName:find("WINDROW") or hasSwathFeed then
            isPickup = true
            self.isPickup = true
        end
    end

    -- 2. SPECIFIC PROCESSING ENERGY (HP per t/h)
    local eSpec = self:getCropSpecificEnergy(inputFruitType, outputFillType, machineType, isPickup, isForageCutter)
    self.lastSpecificEnergy = eSpec

    if self.lastCropType ~= inputFruitType then
        self.lastCropType = inputFruitType
        local mode = isPickup and "PICKUP" or (isForageCutter and "FORAGE_CUTTER" or "DIRECT_CUT")
        rhm_log(string.format("RHM [RHM_LoadCalculator]: RHM: [INPUT] %s (Fruit: %d, Fill: %d, E_spec: %.2f HP/(t/h), Header: %.1f HP)", 
            mode, inputFruitType, outputFillType, eSpec, headerHp))
    end

    -- 3. MOISTURE FACTOR (3-layer: grain/crop, surface dew/stalk wetness, topsoil moisture)
    local moistureFactor = 1.0
    local isMoistureEnabled = true
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isMoistureEnabled = (g_realisticHarvestManager.settings.enableMoisture ~= false)
    end
    local strawWetRatio = 0.0
    local soilMoisturePct = 18.0
    local moistureMinDry = 0.0
    local soilFrost = 0.0
    local soilTypeIdx = 0
    local moistureMode = (machineType == "root") and "soil" or ((machineType == "forage") and (isPickup and "windrow" or "forage") or "grain")
    local moistureLimit = 14.5

    if isMoistureEnabled and rhmSpec and rhmSpec.data then
        local d = rhmSpec.data
        local currentMoisture = d.moisture or self.currentMoisture or 0
        strawWetRatio = d.strawWetnessRatio or self.currentStrawWetnessRatio or 0.0
        soilMoisturePct = d.soilMoisturePct or self.currentSoilMoisturePct or 18.0
        moistureMinDry = d.moistureMinDry or self.currentMoistureMinDry or 0.0
        soilFrost = d.soilFrost or self.currentSoilFrost or 0.0
        soilTypeIdx = d.soilTypeIdx or self.currentSoilTypeIdx or 0
        moistureMode = d.moistureMode or self.currentMoistureMode or moistureMode
        moistureLimit = d.moistureLimit or self.currentMoistureLimit
            or (RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit
                and RHM_MoistureAdapter.getCropMoistureLimit(self.currentCrop, outputFillType, machineType, isPickup))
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

        if machineType == "forage" then
            -- Forage harvesters: wet windrows and rain-soaked standing biomass increase shearing & blower power
            -- (crop loss from moisture remains 0% for forage choppers)
            local excessDrag = 0.0
            if currentMoisture > moistureLimit then
                local rate = (moistureMode == "windrow") and 0.011 or 0.008
                excessDrag = (currentMoisture - moistureLimit) * rate
            end
            local dewDrag = 0.0
            if strawWetRatio > 0.35 then
                local dewNorm = math.min(1.0, (strawWetRatio - 0.35) / 0.65)
                dewDrag = dewNorm * ((moistureMode == "windrow") and 0.10 or 0.07)
            end
            local maxForageDrag = (moistureMode == "windrow") and 0.18 or 0.12
            moistureFactor = 1.0 + math.min(maxForageDrag, excessDrag + dewDrag)
            local cropUpperF = (self.currentCrop and string.upper(self.currentCrop)) or ""
            if moistureMinDry > 0 and currentMoisture > 0.1 and currentMoisture < moistureMinDry and cropUpperF:find("POPLAR") == nil then
                moistureFactor = math.max(0.96, moistureFactor - math.min(0.04, (moistureMinDry - currentMoisture) * 0.008))
            end

        elseif machineType == "root" then
            if moistureMode == "soil" then
                -- Subterranean root crops: sticky/muddy soil increases cleaning-turbine & elevator processing load
                -- (main digging share resistance is applied separately in pSoil below)
                local refSoil = math.max(16.0, moistureLimit)
                if soilMoisturePct > refSoil then
                    local diff = soilMoisturePct - refSoil
                    moistureFactor = 1.0 + math.min(0.22, diff * 0.012)
                end
            elseif currentMoisture > moistureLimit then
                -- Surface vegetables (green beans, peas, spinach)
                local diff = currentMoisture - moistureLimit
                moistureFactor = 1.0 + math.min(0.25, diff * 0.015)
            end

        else
            -- Grain, cotton & specialty crops: progressive 3-zone grain drag + morning-dew straw mat resistance
            local grainDrag = computeGrainMoistureDrag(currentMoisture - moistureLimit)
            local dewMatDrag = 0.0
            if strawWetRatio > 0.35 then
                local dewNorm = math.min(1.0, (strawWetRatio - 0.35) / 0.65)
                local walkerBias = (self.threshingType == "walker") and 0.06 or 0.035
                dewMatDrag = dewNorm * walkerBias
            end
            moistureFactor = 1.0 + grainDrag + dewMatDrag
            if moistureMinDry > 0 and currentMoisture > 0.1 and currentMoisture < moistureMinDry and strawWetRatio < 0.35 then
                -- Brittle over-dry stalks feed slightly lighter while shatter/cracking loss rises
                moistureFactor = math.max(0.92, moistureFactor - math.min(0.08, (moistureMinDry - currentMoisture) * 0.02))
            end
        end
    end

    -- 4. RAW THROUGHPUT RATE (kg/s and t/h)
    local safeTime = math.max(100, self.currentTime)
    local rawKgPerSec = (self.loadAccumulatedMass or 0) * (1000 / safeTime)
    local rawTph = rawKgPerSec * 3.6

    -- Mechanical drum / rotor flywheel inertia:
    -- Massive rotating assemblies (cylinder, rotor, beaters, chopper) store significant angular momentum.
    -- Asymmetric inertia: rising crop load accelerates drum demand (tau = 1.8s),
    -- while temporary drops/tramlines are cushioned by kinetic flywheel energy (tau = 2.4s).
    local dtSec = safeTime / 1000.0
    local tauInertia = ((self.currentAvgMass or 0) > 0 and rawKgPerSec < self.currentAvgMass) and 2.4 or 1.8
    local blend = 1.0 - math.exp(-dtSec / tauInertia)
    local avgMass = rawKgPerSec
    if self.currentAvgMass > 0 then
        avgMass = self.currentAvgMass + (rawKgPerSec - self.currentAvgMass) * blend
    else
        -- Field entry: Feederhouse filling ramp (don't shock drum with 100% of raw mass on tick 1)
        avgMass = rawKgPerSec * 0.40
    end

    -- Keep speed smoothed in phase with drum inertia so deceleration transients don't inflate instantKCrop
    local rawSpeed = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or self.speedLimit or 5.5
    local clampedSpeed = math.max(0.5, rawSpeed)
    if not self.smoothedSpeed or self.smoothedSpeed <= 0.1 then
        self.smoothedSpeed = clampedSpeed
    else
        self.smoothedSpeed = self.smoothedSpeed + (clampedSpeed - self.smoothedSpeed) * blend
    end

    -- Feederhouse transport delay: physical crop transit from cutter bar to threshing rotor takes ~2.0 seconds
    if (self.harvestActiveTime or 0) < 2000 then
        local t = math.min(1.0, math.max(0.0, (self.harvestActiveTime or 0) / 2000.0))
        local entryRamp = 0.15 + 0.85 * (t * t * (3.0 - 2.0 * t))
        avgMass = avgMass * entryRamp
    end

    self.lastAvgMass = self.currentAvgMass
    self.currentAvgMass = avgMass
    self.rawAvgMass = rawKgPerSec

    -- Track baseline steady-state field mass for surge reference
    local isEntryPhase = (self.harvestActiveTime or 0) < 2800
    if not isEntryPhase and (self.harvestActiveTime or 0) >= 2800 and (self.engineLoad or 0) >= 0.45 and avgMass > 0.3 then
        if not self.steadyFieldMass or self.steadyFieldMass < 0.2 then
            self.steadyFieldMass = avgMass
        else
            local steadyBlend = 1.0 - math.exp(-dtSec / 4.0)
            self.steadyFieldMass = self.steadyFieldMass + (avgMass - self.steadyFieldMass) * steadyBlend
        end
    end

    local avgTph = avgMass * 3.6

    -- 5. AVAILABLE ENGINE HORSEPOWER
    -- Keep real physical engine horsepower authentic across all difficulty levels;
    -- engine difficulty scales working load demand (demandScale) instead of inflating displayed HP.
    local engineHp = self:getEnginePowerHp(vehicle)
    local demandScale = self:getMotorDemandScale()
    local effectiveEngineHp = engineHp
    self.lastDemandScale = demandScale

    -- 6. POWER BREAKDOWN (P_base, P_header, P_process, P_chopper, P_forage, P_soil)
    local pBase = 0
    local pHeader = 0
    local pProcess = 0
    local pChopper = 0
    local pChopperRaw = 0
    local pForageFeed = 0
    local pForageDrum = 0
    local pForageBlower = 0
    local pSoil = 0
    local pProcessRaw = 0

    local isActivelyHarvesting = (avgTph > 0.05) or (rawTph > 0.05)
    self.isActivelyHarvesting = isActivelyHarvesting
    self.lastMoistureFactor = moistureFactor
    self.lastStrawHeaderMult = 1.0
    self.lastStrawChopperMult = 1.0
    self.lastWeedHeaderMult = 1.0
    self.lastWeedDrumMult = 1.0
    self.lastClogDragMult = 1.0
    self.lastWetSoilMult = 1.0
    self.lastRotorOverRevMult = 1.0

    if isCutterActive or isActivelyHarvesting then
        -- Base mechanical & driveline losses:
        -- Modern grain straw walker combines: ~8% (efficient belt/chain drives)
        -- Axial rotary combines: ~11% (heavy rotor mass, high inertia, bevel gearboxes)
        -- Hybrid combines (APS + rotors): ~9.5%
        -- Heavy hydrostatic root crop harvesters: ~10%
        -- High-inertia forage harvesters: ~9%
        if machineType == "root" then
            pBase = effectiveEngineHp * 0.10
        elseif machineType == "forage" then
            pBase = effectiveEngineHp * 0.09
        else
            pBase = effectiveEngineHp * 0.08
        end

        -- Header power consumption (scales with ground speed)
        if headerHp > 0 then
            local currentSpeed = (vehicle and vehicle.getLastSpeed and vehicle:getLastSpeed()) or self.speedLimit or 7.0
            local refSpeed = math.max(1.0, maxWorkingSpeed or 10.0)
            local speedRatio = math.min(1.0, math.max(0.0, currentSpeed / refSpeed))
            local dullCutterFactor = 1.0 + 0.15 * math.max(0.0, math.min(1.0, self.lastCutterDamage or 0))
            pHeader = headerHp * (0.20 + 0.80 * speedRatio) * dullCutterFactor

            -- Surface dew / wet stalk resistance at cutterbar: damp tough stems resist knife stroke (+0..14%)
            if isMoistureEnabled and machineType ~= "root" and strawWetRatio > 0.25 then
                local dewNorm = math.min(1.0, (strawWetRatio - 0.25) / 0.75)
                local strawHdrMult = 1.0 + (dewNorm * 0.14)
                self.lastStrawHeaderMult = strawHdrMult
                pHeader = pHeader * strawHdrMult
            end

            -- Weed resistance at cutterbar: heavy weeds resist knife stroke (+0..15%)
            local isWeedLoadEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedLoad ~= false)
            if isWeedLoadEnabled and self.currentWeedRatio and self.currentWeedRatio > 0.02 then
                local hdrWeedMult = 1.0 + math.min(0.15, self.currentWeedRatio * 0.15)
                self.lastWeedHeaderMult = hdrWeedMult
                pHeader = pHeader * hdrWeedMult
            end
        end
    end

    -- Straw chopper power consumption (grain combines with straw residue)
    -- When swath (windrow) is ACTIVE, straw bypasses chopper -> 0 HP.
    -- When swath is INACTIVE, chopper blades shred straw and spread it across working width.
    -- Calibrated to agricultural engineering test standards (DLG / ASABE EP496): ~1.10 - 1.40 HP per (t/h grain).
    local activeCropUpper = (self.currentCrop and string.upper(self.currentCrop)) or ""
    if activeCropUpper == "" or activeCropUpper == "UNKNOWN" then
        local ftIdx = spec_combine and spec_combine.lastValidInputFruitType
        if ftIdx and ftIdx ~= 0 and g_fruitTypeManager then
            local ftDesc = g_fruitTypeManager:getFruitTypeByIndex(ftIdx)
            if ftDesc and ftDesc.name then
                activeCropUpper = string.upper(ftDesc.name)
            end
        end
    end

    local isStrawChopperActive = false
    if machineType == "grain" and spec_combine then
        local hasChopper = false
        if spec_combine.chopper ~= nil and spec_combine.chopper.isAvailable == true then
            hasChopper = true
        elseif spec_combine.strawChopperNode ~= nil or spec_combine.strawChopperEffect ~= nil or spec_combine.strawChopperAnim ~= nil then
            hasChopper = true
        elseif spec_combine.strawEffects ~= nil and #spec_combine.strawEffects > 0 then
            hasChopper = true
        end

        local chopperSpecHp = resolveGrainChopperSpecHp(activeCropUpper, self.lastCropHasStraw == true)
        if hasChopper and spec_combine.isSwathActive == false and chopperSpecHp > 0.0 then
            isStrawChopperActive = true
        end

        if isStrawChopperActive then
            if isActivelyHarvesting then
                -- Wet / dew-soaked straw is tough and fibrous inside the straw chopper (+0..30% extra shredding load);
                -- switching to swath mode bypasses the chopper completely during morning dew.
                local chopperStrawMult = 1.0
                if isMoistureEnabled and strawWetRatio > 0.25 then
                    local dewNorm = math.min(1.0, (strawWetRatio - 0.25) / 0.75)
                    chopperStrawMult = 1.0 + (dewNorm * 0.30)
                end
                local chopperYieldScale = self.lastYieldFactor or 1.0
                self.lastStrawChopperMult = chopperStrawMult
                pChopper = avgTph * chopperSpecHp * chopperYieldScale * moistureFactor * chopperStrawMult
                pChopperRaw = rawTph * chopperSpecHp * chopperYieldScale * moistureFactor * chopperStrawMult
            elseif isCutterActive then
                -- Idle aerodynamic drag and drive friction of high-speed chopper rotor (~2500-3500 RPM)
                pChopper = math.max(1.5, effectiveEngineHp * 0.015)
            end
        end
    end
    self.isStrawChopperActive = isStrawChopperActive
    self.lastPowerChopper = pChopper

    if isActivelyHarvesting then
        -- Crop processing power: Threshing/chopping/cleaning scaled by settings efficiency and sieve throughput bonus
        local eff = math.max(0.25, self.settingsEfficiency or 1.0)
        local sieveBonusMult = 1.0 + math.max(0.0, self.sieveSpeedBonus or 0.0) * 0.01
        local pRotorExtra = 1.0

        -- For non-grain machines keep mild rotor over-rev scaling; grain over-rev HP is already modeled in settingsEfficiency.
        if machineType ~= "grain" and rhmSpec and rhmSpec.combineMemory and rhmSpec.combineMemory.currentSettings then
            local currentRotor = rhmSpec.combineMemory.currentSettings.rotor
            if currentRotor and currentRotor > 75 then
                local overRevRatio = math.min(1.0, (currentRotor - 75) / 25.0)
                pRotorExtra = 1.0 + (0.06 * overRevRatio)
            end
        end

        -- Weed resistance factor: succulent fibrous weeds wrap around drum and increase mechanical drag (up to +25%)
        local weedFactor = 1.0
        local isWeedLoadEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedLoad ~= false)
        if isWeedLoadEnabled and self.currentWeedRatio and self.currentWeedRatio > 0.02 then
            weedFactor = 1.0 + math.min(0.25, self.currentWeedRatio * 0.25)
        end
        self.lastWeedDrumMult = weedFactor
        self.lastRotorOverRevMult = pRotorExtra

        local processUnitHp = ((eSpec * moistureFactor * weedFactor) / (eff * sieveBonusMult)) * pRotorExtra
        local powerDemandFactor = RHM_Api and RHM_Api.getWearProviderValue and RHM_Api.getWearProviderValue("getPowerDemandFactor", vehicle)
        if powerDemandFactor ~= nil then
            processUnitHp = processUnitHp * math.max(1.0, powerDemandFactor)
        end
        pProcess = avgTph * processUnitHp
        pProcessRaw = rawTph * processUnitHp

        self.lastPowerProcessClean = pProcess

        -- Feederhouse & concave mat congestion drag: when clogging builds above 45%,
        -- compressed straw/weed wads rub against the rotor cage and feeder floor, adding up to +16% process power demand.
        local clogSpec = vehicle and vehicle.spec_rhm_Combine
        local activeClogLevel = (clogSpec and ((clogSpec.cloggingSystem and clogSpec.cloggingSystem.clogLevel) or (clogSpec.data and clogSpec.data.clogLevel))) or 0
        if activeClogLevel > 45.0 then
            local clogDragRatio = math.min(1.0, (activeClogLevel - 45.0) / 50.0)
            local clogDragMult = 1.0 + clogDragRatio * 0.16
            self.lastClogDragMult = clogDragMult
            pProcess = pProcess * clogDragMult
        end

        -- Forage harvester stage power decomposition (ASABE S497 / EP496):
        -- 1. Feed rolls (intake compression): ~18%
        -- 2. Chopping drum / cutterhead (shearing): ~62%
        -- 3. Discharge blower / accelerator (kinetic ejection): ~20%
        if machineType == "forage" or isForageCutter then
            pForageFeed = pProcess * 0.18
            pForageDrum = pProcess * 0.62
            pForageBlower = pProcess * 0.20

            -- Swath pickup mechanical bottleneck / choking detection:
            -- In heavy swaths, pickup auger & feed rolls have an intake capacity limit.
            -- When fresh mass exceeds nominal feed capacity, intake resistance rises sharply.
            if isPickup then
                local isDryWindrow = (self.currentCrop and (string.find(string.upper(self.currentCrop), "HAY") or string.find(string.upper(self.currentCrop), "STRAW") or
                    string.find(string.upper(self.currentCrop), "DRYGRASS")))
                local scaledPickupHp = effectiveEngineHp / math.max(0.1, demandScale)
                local pickupIntakeLimitTph = isDryWindrow and math.max(160.0, (scaledPickupHp * 0.24) + 40.0) or math.max(280.0, (scaledPickupHp * 0.40) + 60.0)
                if avgTph > pickupIntakeLimitTph then
                    local surgeRatio = (avgTph - pickupIntakeLimitTph) / pickupIntakeLimitTph
                    local feedChokePenalty = pForageFeed * math.min(1.8, surgeRatio * 2.5)
                    pForageFeed = pForageFeed + feedChokePenalty
                    pProcess = pProcess + feedChokePenalty
                end
            end
        end

        -- Root harvesters: subsurface share soil cutting resistance (ножі-лемеші під землею)
        -- Only for subterranean root crops (carrots, parsnips, potatoes, sugar beets, onions).
        -- Surface vegetables (green beans, peas, spinach) do not cut underground!
        local cropUpper = (self.currentCrop and string.upper(self.currentCrop)) or ""
        local fruitTypeIndex = vehicle.spec_combine and vehicle.spec_combine.lastValidInputFruitType
        if (not cropUpper or cropUpper == "" or cropUpper == "UNKNOWN") and fruitTypeIndex and fruitTypeIndex ~= 0 and g_fruitTypeManager then
            local fruitTypeDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitTypeIndex)
            if fruitTypeDesc and fruitTypeDesc.name then
                cropUpper = string.upper(fruitTypeDesc.name)
            end
        end

        local isSurfaceCrop = (moistureMode == "surface") or isSurfaceVegetableOrCane(cropUpper)
        if machineType == "root" and not isSurfaceCrop then
            local width = 0
            if vehicle.getWorkingWidth then
                local w = vehicle:getWorkingWidth()
                if w and w > 0 then width = w end
            end
            if width == 0 and vehicle.spec_cutter and vehicle.spec_cutter.workingWidth then
                width = vehicle.spec_cutter.workingWidth
            elseif width == 0 then
                local cutters = nil
                if rhm_Combine and rhm_Combine.getAllAttachedCutters then
                    cutters = rhm_Combine.getAllAttachedCutters(vehicle, vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine._attachedCuttersBuffer)
                elseif vehicle.spec_combine and vehicle.spec_combine.attachedCutters then
                    cutters = vehicle.spec_combine.attachedCutters
                end
                if cutters then
                    for cutter, _ in pairs(cutters) do
                        if cutter.getWorkingWidth then
                            local w = cutter:getWorkingWidth()
                            if w and w > 0 then width = w break end
                        end
                        if cutter.spec_cutter and cutter.spec_cutter.workingWidth then
                            width = cutter.spec_cutter.workingWidth
                            break
                        end
                    end
                end
            end
            if width == 0 then width = 3.0 end
            -- U-shaped topsoil share drag:
            --   wet mud (> limit): +0..35% adhesion drag
            --   dry hardpan (< minDry): +0..28% clod drag scaled by soil texture (0.45 sand .. 1.35 clay)
            --   frozen topsoil (soilFrost >= 0.25): +0..50% hard frost resistance
            local wetSoilFactor = 1.0
            local dryClodDrag = 0.0
            local frostDrag = 0.0
            if isMoistureEnabled and moistureMode == "soil" then
                local refSoil = math.max(16.0, moistureLimit or 22.0)
                local rawSoilWet = 0.0
                if soilMoisturePct > refSoil then
                    rawSoilWet = math.min(0.35, (soilMoisturePct - refSoil) * 0.025)
                end
                local minDrySoil = (moistureMinDry and moistureMinDry > 0) and moistureMinDry or 14.0
                if soilMoisturePct > 0.1 and soilMoisturePct < minDrySoil then
                    local clodFactor = (RHM_MoistureSystem and RHM_MoistureSystem.getSoilClodFactor and RHM_MoistureSystem.getSoilClodFactor(soilTypeIdx)) or 1.0
                    dryClodDrag = math.min(0.28, (minDrySoil - soilMoisturePct) * 0.045 * clodFactor)
                end
                if soilFrost >= 0.25 then
                    frostDrag = math.min(0.50, (soilFrost - 0.20) * 0.625)
                end
                local soilBaseExtra = math.max(rawSoilWet, dryClodDrag)
                if soilBaseExtra > 0.0 then
                    local calibRelief = math.max(0.0, 1.0 - math.min(1.0, (self.settingsClogRisk or 0.0) * 1.25))
                    wetSoilFactor = 1.0 + soilBaseExtra * (1.0 - calibRelief * 0.15)
                end
                wetSoilFactor = wetSoilFactor + frostDrag
            end
            self.lastDrySoilBoost = dryClodDrag
            self.lastFrostSoilBoost = frostDrag
            self.lastWetSoilMult = wetSoilFactor
            pSoil = width * 26.0 * wetSoilFactor -- ~26 HP/m dry baseline, scaling up in heavy wet, dry clod, or frozen soil
        end
    end

    local pUnload = self:calculateUnloadingPowerHp(vehicle, dtSec, machineType, effectiveEngineHp)

    if demandScale ~= 1.0 then
        pHeader = pHeader * demandScale
        pProcess = pProcess * demandScale
        pChopper = pChopper * demandScale
        pForageFeed = pForageFeed * demandScale
        pForageDrum = pForageDrum * demandScale
        pForageBlower = pForageBlower * demandScale
        pSoil = pSoil * demandScale
        pUnload = pUnload * demandScale
        if self.lastPowerProcessClean then
            self.lastPowerProcessClean = self.lastPowerProcessClean * demandScale
        end
    end

    local pTotal = 0
    if isActivelyHarvesting then
        pTotal = pBase + pHeader + pProcess + pChopper + pSoil + pUnload
    elseif isCutterActive then
        -- Running empty (cutter spinning, no crop intake)
        self.lastPowerProcessClean = 0
        pTotal = pBase + (pHeader * 0.25) + pChopper + pUnload
    else
        self.lastPowerProcessClean = 0
        pTotal = (pUnload > 0.1) and (pBase * 0.40 + pUnload) or 0
    end

    -- Store diagnostic telemetry
    -- EN: Stored before the Arcade mode leaves, so the power breakdown follows the harvest in every engine mode
    -- UA: Зберігаємо до виходу режиму Аркада, щоб розподіл потужності відповідав збиранню в будь-якому режимі двигуна
    self.lastPowerEngine = effectiveEngineHp
    self.lastPowerBase = pBase
    self.lastPowerHeader = pHeader
    self.lastPowerProcess = pProcess
    self.lastPowerChopper = pChopper
    self.lastPowerForageFeed = pForageFeed
    self.lastPowerForageDrum = pForageDrum
    self.lastPowerForageBlower = pForageBlower
    self.lastPowerSoil = pSoil
    self.lastPowerUnload = pUnload
    self.lastPowerTotal = pTotal
    self.lastEffectiveHp = effectiveEngineHp
    if isActivelyHarvesting then
        self.lastPowerCropRaw = (pProcessRaw + pChopperRaw) * demandScale
        self.lastRawTotalLoad = (pBase + pHeader + self.lastPowerCropRaw + pSoil + pUnload) / math.max(1.0, effectiveEngineHp)
    else
        self.lastPowerCropRaw = 0
        self.lastRawTotalLoad = pTotal / math.max(1.0, effectiveEngineHp)
    end

    -- 7. RESULTING ENGINE LOAD
    local isArcade = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isArcade = (g_realisticHarvestManager.settings.difficultyMotor == 1)
    end

    if isArcade then
        -- EN: In Arcade mode, engine load is completely removed (0.0%).
        -- UA: В режимі Аркада навантаження двигуна повністю прибране (0.0%).
        self.engineLoad = 0.0
        self.lastRawLoadRatio = 0.0
        self.engineLoadRate = 0.0
        return
    else
        local loadRatio = pTotal / math.max(1.0, effectiveEngineHp)
        self.lastRawLoadRatio = loadRatio

        -- Smooth engineLoad transitions and compute filtered dLoad/dt for lead-damped governor control
        if not isActivelyHarvesting and not isCutterActive and pUnload <= 0.1 then
            self.engineLoad = 0
            self.engineLoadRate = 0
        elseif self.engineLoad == 0 then
            self.engineLoad = math.min(0.60, loadRatio)
            self.engineLoadRate = self.engineLoad / math.max(0.10, dtSec)
        else
            -- Asymmetric governor & hydrostatic load smoothing:
            -- Load surges are absorbed smoothly by rotor inertia (tau = 1.20s),
            -- easing off is cushioned as kinetic energy dissipates (tau = 1.50s).
            local prevLoad = self.engineLoad
            local tauLoad = (loadRatio > prevLoad) and 1.20 or 1.50
            local loadBlend = 1.0 - math.exp(-dtSec / tauLoad)
            self.engineLoad = prevLoad + (loadRatio - prevLoad) * loadBlend
            local instRate = (self.engineLoad - prevLoad) / math.max(0.05, dtSec)
            local rateBlend = 1.0 - math.exp(-dtSec / 0.45)
            self.engineLoadRate = (self.engineLoadRate or instRate) + (instRate - (self.engineLoadRate or instRate)) * rateBlend
        end
    end

    -- Dispatch overload event to external API listeners if engine load reaches overload threshold (>= 100%)
    if self.engineLoad >= 1.0 and RHM_Api and RHM_Api.dispatch then
        local now = g_currentMission and g_currentMission.time or 0
        if not self._lastOverloadDispatchTime or (now - self._lastOverloadDispatchTime) > 3000 then
            self._lastOverloadDispatchTime = now
            RHM_Api.dispatch("onOverload", vehicle, self.engineLoad * 100, self.speedLimit)
        end
    end
end

---EN: Returns engine power demand scale derived from motor difficulty setting.
---UA: Повертає коефіцієнт масштабування потреби потужності відповідно до складності двигуна.
function RHM_LoadCalculator:getMotorDemandScale()
    local powerBoost = 0
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        powerBoost = g_realisticHarvestManager.settings:getPowerBoost()
    end
    local boostFactor = 1.0 + 0.01 * powerBoost
    return 1.0 / math.max(0.1, boostFactor)
end

---EN: Calculates smoothed mechanical power draw (HP) from an active unloading auger or conveyor (excludes forage harvesters).
---UA: Розраховує згладжений механічний відбір потужності (к.с.) активним вивантажувальним шнеком або транспортером (крім кормозбиральних).
function RHM_LoadCalculator:calculateUnloadingPowerHp(vehicle, dtSec, machineType, effectiveEngineHp)
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local enabled = (settings == nil) or (settings.enableUnloadingLoad ~= false)
    local targetHp = 0.0

    if enabled
        and machineType ~= "forage"
        and vehicle ~= nil
        and Dischargeable ~= nil
        and vehicle.spec_dischargeable ~= nil
        and vehicle.getDischargeState ~= nil then
        local dState = vehicle:getDischargeState()
        if dState ~= nil and dState ~= Dischargeable.DISCHARGE_STATE_OFF then
            local dNode = vehicle.spec_dischargeable.currentDischargeNode
            local fillUnitIdx = dNode and dNode.fillUnitIndex
            local fillLvl = 1.0
            if fillUnitIdx and vehicle.getFillUnitFillLevel then
                fillLvl = vehicle:getFillUnitFillLevel(fillUnitIdx) or 0
            end
            if fillLvl > 0.5 then
                local emptySpeedLps = (dNode and dNode.emptySpeed and dNode.emptySpeed > 0) and (dNode.emptySpeed * 1000.0) or 100.0
                emptySpeedLps = math.max(25.0, math.min(350.0, emptySpeedLps))

                local densityMult = 1.0
                if fillUnitIdx and vehicle.getFillUnitFillType and g_fillTypeManager and g_fillTypeManager.getFillTypeByIndex then
                    local ftIdx = vehicle:getFillUnitFillType(fillUnitIdx)
                    if ftIdx and ftIdx > 0 then
                        local ft = g_fillTypeManager:getFillTypeByIndex(ftIdx)
                        if ft and ft.massPerLiter and ft.massPerLiter > 0 then
                            densityMult = math.max(0.65, math.min(1.25, (ft.massPerLiter * 1000.0) / 0.75))
                        end
                    end
                end

                local moistMult = 1.0
                if machineType ~= "root" and (self.currentMoisture or 0) > 15.0 then
                    moistMult = 1.0 + math.min(0.20, (self.currentMoisture - 15.0) * 0.02)
                end

                local hpPerLps = (machineType == "root") and 0.20 or 0.34
                local maxHp = math.max(1.0, effectiveEngineHp or 400.0) * 0.22
                targetHp = math.min(maxHp, emptySpeedLps * hpPerLps * densityMult * moistMult)
            end
        end
    end

    local prev = self.smoothedUnloadPowerHp or 0.0
    local dtClamped = math.max(0.0, math.min(1.5, dtSec or 0.05))
    local tau = (targetHp > prev) and 0.80 or 0.60
    local blend = 1.0 - math.exp(-dtClamped / tau)
    local cur = prev + (targetHp - prev) * blend
    if targetHp <= 0.01 and cur < 0.2 then
        cur = 0.0
    end
    self.smoothedUnloadPowerHp = cur
    return cur
end

---EN: Records discrete governor transition events into the pre-allocated 6-entry circular trace buffer.
---UA: Записує дискретні переходи регулятора у попередньо виділений кільцевий буфер на 6 подій.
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
        elseif machineType == "forage" then
            local excessDrag = (curM > mLim) and ((curM - mLim) * ((mMode == "windrow") and 0.011 or 0.008)) or 0.0
            local dewDrag = (strawRatio > 0.35) and (math.min(1.0, (strawRatio - 0.35) / 0.65) * ((mMode == "windrow") and 0.10 or 0.07)) or 0.0
            local maxFD = (mMode == "windrow") and 0.18 or 0.12
            predMoistureFactor = 1.0 + math.min(maxFD, excessDrag + dewDrag)
        elseif machineType == "root" then
            if mMode == "soil" and not isSurfaceCrop then
                local refSoil = math.max(16.0, mLim)
                if soilPct > refSoil then
                    predMoistureFactor = 1.0 + math.min(0.22, (soilPct - refSoil) * 0.012)
                end
            elseif curM > mLim then
                predMoistureFactor = 1.0 + math.min(0.25, (curM - mLim) * 0.015)
            end
        else
            local grainDrag = computeGrainMoistureDrag(curM - mLim)
            local dewBias = (self.threshingType == "walker") and 0.06 or 0.035
            local dewMat = (strawRatio > 0.35) and (math.min(1.0, (strawRatio - 0.35) / 0.65) * dewBias) or 0.0
            predMoistureFactor = 1.0 + grainDrag + dewMat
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

    local usePredictivePI = (govMode ~= 3)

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

        if usePredictivePI then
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
            local targetLoadPred = self:getEffectiveTargetLoad()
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

        self.lastGovAction = "CLS_WAIT"
        self.lastLookAheadStatus = "CLASSIC"

        local defaultEntry = isLowPower and 3.5 or 5.5
        if self.vanillaWorkingSpeed and self.vanillaWorkingSpeed < defaultEntry then
            defaultEntry = self.vanillaWorkingSpeed
        end

        if (not remembered or remembered < defaultEntry) and self.speedLimit and self.speedLimit > defaultEntry then
            remembered = self.speedLimit
        end
        local target = remembered or defaultEntry
        target = math.max(minSpeed, math.min(maxAllowedSpeed, target))

        -- Smooth hydrostatic easing towards target entry speed (tau = 1.6s)
        local blend = 1.0 - math.exp(-dtSec / 1.6)
        local delta = (target - self.speedLimit) * blend
        local maxStep = 0.60 * dtSec
        if delta > maxStep then delta = maxStep end
        if delta < -maxStep then delta = -maxStep end
        self.speedLimit = self.speedLimit + delta
        self.underloadTimer = 0
        self:applyClogSpeedLimit(vehicle, maxAllowedSpeed, isAiWorker)
        return
    end

    -- Target engine load from combine settings or default to 90% (with optional weed relief)
    local targetLoad = self:getEffectiveTargetLoad()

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

    if usePredictivePI then
        -- PREDICTIVE LEAD-DAMPED PI CONTROLLER (graduated by tier in Mode 2):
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
    elseif isEntry then
        self.lastGovAction = "CLS_ENT"
        -- GENTLE ROW ENTRY:
        -- While entering standing crop, the feederhouse and drum are still filling up (~2.5s - 3.0s).
        -- The measured engine load during this filling phase is artificially low.
        -- NEVER accelerate above the approach speed during entry!
        -- ONLY allow smooth braking if the crop is unexpectedly dense/heavy and starts overloading.
        self.underloadTimer = 0
        if vEquilibrium < (currentLimit - deadbandBrake) and (self.engineLoad or 0) > 0.95 then
            local blend = 1.0 - math.exp(-dtSec / 1.4)
            local delta = (vEquilibrium - currentLimit) * blend
            local maxStep = -0.70 * dtSec
            if delta < maxStep then delta = maxStep end
            self.speedLimit = currentLimit + delta
            self.lastGovAction = "CLS_BRK"
        else
            -- Hold the remembered approach/average speed steady — no surging into crop!
        end
    elseif isTransientDip then
        self.lastGovAction = "CLS_DIP"
        -- TRAMLINE / GAP HOLD:
        -- Hold current cruise speed steady across tramlines and unseeded patches.
        -- Decay underload timer gradually at low load so grid aliasing cannot permanently trap crawl speeds.
        if (self.engineLoad or 0) < (targetLoad * 0.70) then
            self.underloadTimer = math.max(0, (self.underloadTimer or 0) - (self.lastUpdateInterval or 300))
        else
            self.underloadTimer = 0
        end
    elseif isSurge or vEquilibrium < (currentLimit - deadbandBrake) then
        self.lastGovAction = isSurge and "CLS_SURGE" or "CLS_BRK"
        -- BRAKING / OVERLOAD / SURGE:
        -- Reset underload confirmation timer immediately
        self.underloadTimer = 0

        -- Differentiated hydrostatic braking:
        -- Normal crop variation adapts gently (tau = 1.6s, max -0.70 km/h/s).
        -- Acute surge or severe overload (>115% load) decelerates decisively (tau = 0.8s, max -1.4 km/h/s)
        -- to protect the cylinder without jarring camera lurches.
        local isSevereOverload = isSurge or ((self.engineLoad or 0) > 1.15)
        local tauBrake = isSevereOverload and 0.8 or 1.6
        local maxBrakeRate = isSevereOverload and 1.4 or 0.70
        local blend = 1.0 - math.exp(-dtSec / tauBrake)
        local delta = (vEquilibrium - currentLimit) * blend
        local maxStep = -maxBrakeRate * dtSec
        if delta < maxStep then
            delta = maxStep
        end
        self.speedLimit = currentLimit + delta
    elseif vEquilibrium > (currentLimit + deadbandAccel) then
        -- ACCELERATION / UNDERLOAD:
        -- Accumulate confirmed underload time
        local dtMs = self.lastUpdateInterval or 300
        self.underloadTimer = (self.underloadTimer or 0) + dtMs

        -- Responsive confirmation window:
        -- In acute underload (engineLoad < targetLoad * 0.75, e.g. < 62% when target is 83%),
        -- confirm in 1.5s so the combine promptly escapes low crawl speeds after overload.
        -- In mild underload, confirm in 2.5s to filter transient tramlines and micro-dips.
        local reqUnderloadTime = 2500
        local curLoad = self.engineLoad or 0
        if curLoad < (targetLoad * 0.75) then
            reqUnderloadTime = 1500
        end

        if self.underloadTimer >= reqUnderloadTime then
            -- Target acceleration: reach vEquilibrium directly when heavily underloaded
            local targetSpeed = vEquilibrium
            local activeCrop = self.currentCrop or (self.combineMemory and self.combineMemory.currentCrop)
            local canonical = activeCrop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName and
                RHM_CombineSettingsDatabase:getCanonicalCropName(activeCrop) or activeCrop
            local remembered = (activeCrop and self.cropHarvestingSpeeds and (self.cropHarvestingSpeeds[canonical] or self.cropHarvestingSpeeds[activeCrop])) or self.lastHarvestingSpeed

            -- Only bound acceleration to remembered speed if machine is already operating near target load.
            -- If heavily underloaded (< 80% of target load), allow accelerating directly towards vEquilibrium!
            if remembered and remembered > minSpeed and curLoad >= (targetLoad * 0.80) then
                targetSpeed = math.min(targetSpeed, remembered + 1.2)
            end

            -- Smooth hydrostatic acceleration (tau = 2.0s) with slew-rate cap (+0.45 km/h per sec)
            local blend = 1.0 - math.exp(-dtSec / 2.0)
            local speedDelta = (targetSpeed - currentLimit) * blend
            local maxStep = 0.45 * dtSec
            if speedDelta > maxStep then
                speedDelta = maxStep
            end
            self.speedLimit = currentLimit + speedDelta
            self.lastGovAction = "CLS_ACC"
        else
            self.lastGovAction = "CLS_ACC_WAIT"
        end
    else
        -- Stable deadzone within [-deadbandBrake .. +deadbandAccel]: hold steady!
        self.underloadTimer = 0
        self.lastGovAction = "CLS_HOLD"
    end

    -- Emit transition trace events for braking/damping, overload spikes (>=98%), and post-brake load stabilization
    local isBrakeAct = (self.lastGovAction == "PI_BRK" or self.lastGovAction == "PI_DAMP" or self.lastGovAction == "PI_SURGE" or self.lastGovAction == "CLS_BRK" or self.lastGovAction == "CLS_SURGE")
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
function RHM_LoadCalculator:getEngineLoad()
    local isArcade = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isArcade = (g_realisticHarvestManager.settings.difficultyMotor == 1)
    end
    if isArcade then
        return 0.0
    end
    return self.engineLoad * 100
end

---EN: Returns calculated speed limit target / UA: Повертає остаточний ліміт швидкості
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
    local govMode = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.speedGovernorMode) or 1
    local effHp = self.lastEffectiveHp or (self.basePerfMass and self.basePerfMass > 0 and (self.basePerfMass * 3.6 * resolveMachineNominalHpPerTph(self, nil))) or 0
    local baseEntry = (effHp > 0 and effHp < 160) and 3.5 or 5.5
    local defaultEntry = (govMode == 3) and math.min(baseEntry, maxLimit) or maxLimit

    local activeCrop = self.currentCrop or (self.combineMemory and self.combineMemory.currentCrop)
    local canonical = activeCrop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName and RHM_CombineSettingsDatabase:getCanonicalCropName(activeCrop) or activeCrop
    local remembered = (activeCrop and self.cropHarvestingSpeeds and (self.cropHarvestingSpeeds[canonical] or self.cropHarvestingSpeeds[activeCrop])) or self.lastHarvestingSpeed
    if govMode == 3 and (not remembered or remembered < defaultEntry) and self.speedLimit and self.speedLimit > defaultEntry then
        remembered = self.speedLimit
    end

    if remembered and remembered > 0 then
        self.speedLimit = math.min(maxLimit, remembered)
    elseif not self.speedLimit or self.speedLimit <= 0 then
        self.speedLimit = defaultEntry
    elseif self.speedLimit > maxLimit then
        self.speedLimit = maxLimit
    end
end

---EN: Fully resets accumulated internal data variables / UA: Повністю очищує змінні бази даних
function RHM_LoadCalculator:reset()
    self.totalDistance = 0
    self.totalArea = 0
    self.currentTime = 0
    self.loadAccumulatedMass = 0
    self.currentAvgMass = 0
    self.rawAvgMass = 0
    self.smoothedSpeed = nil
    self.engineLoad = 0
    self.cropLoss = 0
    self.cutterWearLoss = 0
    self.combineWearLoss = 0
    self.totalWearLoss = 0
    self.wearLoss = 0
    self.aiBrakeFactor = 1.0
    self.aiLossClearTimer = 0
    local activeCrop = self.currentCrop or (self.combineMemory and self.combineMemory.currentCrop)
    local canonical = activeCrop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName and RHM_CombineSettingsDatabase:getCanonicalCropName(activeCrop) or activeCrop
    local remembered = (activeCrop and self.cropHarvestingSpeeds and (self.cropHarvestingSpeeds[canonical] or self.cropHarvestingSpeeds[activeCrop])) or self.lastHarvestingSpeed

    -- EN: If speedLimit was cruising at working speed, preserve it so header lifts don't collapse to defaultEntry
    -- UA: Якщо speedLimit вже мав робочу швидкість, зберігаємо її щоб підйом жатки на розвороті не скидав до defaultEntry
    local govMode = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.speedGovernorMode) or 1
    local effHp = self.lastEffectiveHp or (self.basePerfMass and self.basePerfMass > 0 and (self.basePerfMass * 3.6 * resolveMachineNominalHpPerTph(self, nil))) or 0
    local baseEntry = (effHp > 0 and effHp < 160) and 3.5 or 5.5
    if govMode == 3 and (not remembered or remembered < baseEntry) and self.speedLimit and self.speedLimit > baseEntry and self.speedLimit <= 7.5 then
        remembered = self.speedLimit
        self.lastHarvestingSpeed = remembered
        if activeCrop then
            self.cropHarvestingSpeeds = self.cropHarvestingSpeeds or {}
            self.cropHarvestingSpeeds[activeCrop] = remembered
            if canonical then self.cropHarvestingSpeeds[canonical] = remembered end
        end
    end

    local fullLimit = (self.genuineSpeedLimit and self.genuineSpeedLimit > 0 and self.genuineSpeedLimit)
        or (self.vanillaWorkingSpeed and self.vanillaWorkingSpeed > 0 and self.vanillaWorkingSpeed)
        or 10.0
    local defaultEntry = (govMode == 3) and baseEntry or fullLimit
    if self.vanillaWorkingSpeed and self.vanillaWorkingSpeed < defaultEntry then
        defaultEntry = self.vanillaWorkingSpeed
    end
    self.speedLimit = (govMode == 3) and (remembered or defaultEntry) or defaultEntry
    -- NOTE: self.lastHarvestingSpeed and self.cropHarvestingSpeeds are intentionally PRESERVED across headland turns!
    self.productivityMass = 0
    self.productivityLiters = 0
    self.productivityTime = 0
    self.tonPerHour = 0
    self.litersPerHour = 0
    self.hectaresPerHour = 0

    self.prodRingHead = 1
    self.prodSumMass = 0
    self.prodSumLiters = 0
    self.prodSumTime = 0
    self.prodSumArea = 0
    if self.prodRingMass then
        for i = 1, (self.prodRingSize or 180) do
            self.prodRingMass[i] = 0
            self.prodRingLiters[i] = 0
            self.prodRingTime[i] = 0
            self.prodRingArea[i] = 0
        end
    end

    self.yieldRingHead = 1
    self.yieldSumMass = 0
    self.yieldSumArea = 0
    if self.yieldRingMass then
        for i = 1, (self.yieldRingSize or 180) do
            self.yieldRingMass[i] = 0
            self.yieldRingArea[i] = 0
        end
    end

    self.currentYield = 0
    self.instantYield = 0
    self.harvestActiveTime = 0
    self.underloadTimer = 0
    self.idleHarvestTime = 0
    self.cropPowerSlope = 0
    self.steadyFieldMass = 0
    self.isStrawChopperActive = false
    self.lastPowerBase = 0
    self.lastPowerHeader = 0
    self.lastPowerProcess = 0
    self.lastPowerProcessClean = 0
    self.lastPowerSoil = 0
    self.lastPowerUnload = 0
    self.lastPowerTotal = 0
    self.tailingsRatio = 0.0
    self.sepLossPct = 0.0
    self.clnLossPct = 0.0
    self.sieveSpeedBonus = 0.0
    self.impurityPct = 0.0
    self.crackedPct = 0.0
    self.grainGrade = 0
    self.lastPowerChopper = 0
    self.lastPowerForageFeed = 0
    self.lastPowerForageDrum = 0
    self.lastPowerForageBlower = 0
    self.baseLoss = 0
    self.settingsLoss = 0
    self.moistureLoss = 0
    self.slopeLoss = 0
    self.lastWeedHeaderMult = 1.0
    self.lastWeedDrumMult = 1.0
    self.lastClogDragMult = 1.0
    self.lastWetSoilMult = 1.0
    self.lastMoistureFactor = 1.0
    self.lastRotorOverRevMult = 1.0
    self.lastClogLossPct = 0
    self.lastVEquilibrium = 0
    self.lastVPredicted = 0
    self._lookAheadVPred = nil
    self._lookAheadHasCrop = false
    self._lookAheadClearTime = 0
    self._lookAheadSeenCrop = false
    self.lastGovAction = "IDLE"
    self.lastLookAheadStatus = "OFF"
    self.lastLookAheadCrop = "--"
    self.lastRawLoadRatio = 0
    self.lastPowerCropRaw = 0
    self.lastRawTotalLoad = 0
    self.engineLoadRate = 0
    self._inCropPass = false
    self._lastLookLogged = false
end

---EN: Calculates engine load based crop losses / UA: Розраховує втрати врожаю від перевантаження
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
        or self.currentMoisture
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
        or (rhmData and rhmData.moistureMinDry)
        or self.currentMoistureMinDry
        or 0.0
    local dryLossRate = (contextOverride and contextOverride.dryLossRate)
        or (rhmData and rhmData.dryLossRate)
        or self.currentDryLossRate
        or 0.0
    local soilFrost = (contextOverride and contextOverride.soilFrost)
        or (rhmData and rhmData.soilFrost)
        or self.currentSoilFrost
        or 0.0
    local soilTypeIdx = (contextOverride and contextOverride.soilTypeIdx)
        or (rhmData and rhmData.soilTypeIdx)
        or self.currentSoilTypeIdx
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
function RHM_LoadCalculator:getTonPerHour()
    return self.tonPerHour
end

---EN: Returns yield in L/h / UA: Розрахунок літрів на годину
function RHM_LoadCalculator:getLitersPerHour()
    return self.litersPerHour or 0
end

---EN: Returns calculated area rate in hectares per hour / UA: Повертає продуктивність у гектарах на годину
function RHM_LoadCalculator:getHectaresPerHour()
    return self.hectaresPerHour or 0
end

---EN: Updates sliding window rolling averages for metric evaluations (O(1) circular ring buffer)
---UA: Оновлює ковзні середні продуктивності (O(1) кільцевий буфер без виділення пам'яті)
function RHM_LoadCalculator:updateProductivity(mass, liters, dt, area)
    self.totalOutputMass = self.totalOutputMass + (mass or 0)

    if not self.prodRingMass then
        self.prodRingSize = 180
        self.prodRingMass = {}
        self.prodRingLiters = {}
        self.prodRingTime = {}
        self.prodRingArea = {}
        for i = 1, self.prodRingSize do
            self.prodRingMass[i] = 0
            self.prodRingLiters[i] = 0
            self.prodRingTime[i] = 0
            self.prodRingArea[i] = 0
        end
        self.prodRingHead = 1
        self.prodSumMass = 0
        self.prodSumLiters = 0
        self.prodSumTime = 0
        self.prodSumArea = 0
    end

    local head = self.prodRingHead
    local oldM = self.prodRingMass[head]
    local oldL = self.prodRingLiters[head]
    local oldT = self.prodRingTime[head]
    local oldA = self.prodRingArea[head]

    local m = mass or 0
    local l = liters or 0
    local t = dt or 0
    local a = area or 0

    self.prodSumMass = math.max(0, self.prodSumMass - oldM + m)
    self.prodSumLiters = math.max(0, self.prodSumLiters - oldL + l)
    self.prodSumTime = math.max(0, self.prodSumTime - oldT + t)
    self.prodSumArea = math.max(0, self.prodSumArea - oldA + a)

    self.prodRingMass[head] = m
    self.prodRingLiters[head] = l
    self.prodRingTime[head] = t
    self.prodRingArea[head] = a

    self.prodRingHead = (head % self.prodRingSize) + 1

    local dtSec = math.min(0.2, math.max(0.001, (dt or 16) / 1000.0))
    if self.prodSumTime > 100 and self.prodSumMass > 0.001 then
        local hours = self.prodSumTime / 3600000
        local rawTonPerHour = (self.prodSumMass / 1000) / hours
        local rawLitersPerHour = self.prodSumLiters / hours
        local rawHectaresPerHour = (self.prodSumArea / 10000) / hours

        -- Physical inertia time constant for grain separator, sieves, and elevator (tau = 1.8s)
        local tauTph = 1.8
        local blendTph = 1.0 - math.exp(-dtSec / tauTph)

        if (self.tonPerHour or 0) <= 0.01 then
            self.tonPerHour = rawTonPerHour * 0.5
        else
            self.tonPerHour = self.tonPerHour + (rawTonPerHour - self.tonPerHour) * blendTph
        end

        if (self.litersPerHour or 0) <= 0.1 then
            self.litersPerHour = rawLitersPerHour * 0.5
        else
            self.litersPerHour = self.litersPerHour + (rawLitersPerHour - self.litersPerHour) * blendTph
        end

        if (self.hectaresPerHour or 0) <= 0.001 then
            self.hectaresPerHour = rawHectaresPerHour * 0.5
        else
            self.hectaresPerHour = self.hectaresPerHour + (rawHectaresPerHour - self.hectaresPerHour) * blendTph
        end
    else
        -- Smooth fade-out between passes / headland turns
        local fadeBlend = 1.0 - math.exp(-dtSec / 0.8)
        self.tonPerHour = (self.tonPerHour or 0) * (1.0 - fadeBlend)
        self.litersPerHour = (self.litersPerHour or 0) * (1.0 - fadeBlend)
        self.hectaresPerHour = (self.hectaresPerHour or 0) * (1.0 - fadeBlend)
        if (self.tonPerHour or 0) < 0.05 then
            self.tonPerHour = 0
            self.litersPerHour = 0
            self.hectaresPerHour = 0
        end
    end
end

---EN: Processes complete physical output block calculations (O(1) running sum, zero GC allocations)
---UA: Виконує розрахунки врожайності (O(1) ковзна сума, нуль алокацій у GC)
function RHM_LoadCalculator:updateProductivityAndYield(mass, liters, area, dt)
    self:updateProductivity(mass, liters, dt, area)
    if (area or 0) <= 0.0001 and (mass or 0) <= 0.001 then
        self.currentYield = self.currentYield or 0
        return
    end

    if not self.yieldRingMass then
        self.yieldRingSize = 180
        self.yieldRingMass = {}
        self.yieldRingArea = {}
        for i = 1, self.yieldRingSize do
            self.yieldRingMass[i] = 0
            self.yieldRingArea[i] = 0
        end
        self.yieldRingHead = 1
        self.yieldSumMass = 0
        self.yieldSumArea = 0
    end

    local head = self.yieldRingHead
    local oldM = self.yieldRingMass[head]
    local oldA = self.yieldRingArea[head]

    local m = mass or 0
    local a = area or 0

    self.yieldSumMass = math.max(0, self.yieldSumMass - oldM + m)
    self.yieldSumArea = math.max(0, self.yieldSumArea - oldA + a)

    self.yieldRingMass[head] = m
    self.yieldRingArea[head] = a

    self.yieldRingHead = (head % self.yieldRingSize) + 1

    if self.yieldSumArea > 0.1 then
        local rawYield = (self.yieldSumMass / self.yieldSumArea) * 10
        local alpha = 0.03
        if not self.currentYield or self.currentYield == 0 then self.currentYield = rawYield end
        self.currentYield = self.currentYield * (1 - alpha) + rawYield * alpha
        if self.currentYield > 0.1 then
            self.lastValidYield = self.currentYield
        end
    end
end

function RHM_LoadCalculator:setRealTimeYield(yieldTha)
    self.currentYield = yieldTha or 0
    if self.currentYield > 0.1 then
        self.lastValidYield = self.currentYield
    end
end

---EN: Returns formatted yield string / UA: Отримує форматований рядок врожайності
function RHM_LoadCalculator:getYieldText(unitSystem)
    local yield = self.currentYield or 0
    if yield < 0.1 then return "0.0", "t/ha" end

    if unitSystem == 2 then 
        return string.format("%.2f", yield * 0.446), "t/ac"
    elseif unitSystem == 3 then 
        return string.format("%.0f", yield * 15), "bu/ac"
    else 
        return string.format("%.1f", yield), "t/ha"
    end
end
