-- EN: Core FS25 vehicle specialization façade for the Realistic Harvesting mod.
--     Idempotent when sourced by both src/RH_Main.lua and SpecializationManager.
--     Domain logic lives in src/combine/RH_Combine*.lua (loaded right after this file, before RH_Cutter.lua).
-- UA: Основний фасад спеціалізації транспортного засобу FS25 для мода Realistic Harvesting.
--     Ідемпотентний при завантаженні як із src/RH_Main.lua, так і через SpecializationManager.
--     Предметна логіка винесена у src/combine/RH_Combine*.lua (завантажуються одразу після цього файлу).

RH_Combine = RH_Combine or {}
if RH_Combine._initialized then
    return
end
RH_Combine._initialized = true

-- EN: Checks if the vehicle has the base Combine specialization.
--     Returns true for all machines including modular systems like NEXAT.
-- UA: Перевіряє чи транспортний засіб має базову спеціалізацію Combine.
--     Повертає true для всіх машин, включаючи модульні системи на кшталт NEXAT.
function RH_Combine.prerequisitesPresent(specializations)
    return true
end

-- EN: Natively called by the engine during specialization registration.
--     Safely hooks the global savegame XML schema while it is fully accessible.
--     Fixes the "Path not registered" errors for dynamically added specs.
-- UA: Викликається рушієм нативно під час реєстрації спеціалізації.
--     Безпечно хукає глобальну XML схему збереження поки вона повністю доступна.
function RH_Combine.initSpecialization()
    local schema = Vehicle.xmlSchemaSavegame
    if schema ~= nil then
        local modName = g_currentModName or "FS25_RealisticHarvesting"
        local basePath = string.format("vehicles.vehicle(?).%s.rh_Combine", modName)
        RH_Combine.registerSavegameXMLPaths(schema, basePath)
        -- Legacy savegame XML schema registration for seamless migration from older saves
        local legacyBasePath = string.format("vehicles.vehicle(?).%s.rhm_Combine", modName)
        RH_Combine.registerSavegameXMLPaths(schema, legacyBasePath)
        if type(schema.compile) == "function" then
            schema:compile()
        end
    end

    if RH_DashboardBridge and RH_DashboardBridge.registerXMLPaths then
        RH_DashboardBridge.registerXMLPaths(Vehicle.xmlSchema)
    end
end

-- EN: Registers RH_Combine member functions on the Vehicle class.
-- UA: Реєструє функції-члени RH_Combine на класі Vehicle.
function RH_Combine.registerFunctions(vehicleType)
    SpecializationUtil.registerFunction(vehicleType, "loadFromSavegame", RH_Combine.loadFromSavegame)
end

-- EN: Registers RH_Combine's overwritten (proxied) functions before event listeners.
--     These intercept combine core behaviors to inject our load and speed logic.
-- UA: Реєструє перевизначені (proxy) функції RH_Combine до подій-прислухачів.
--     Ці функції перехоплюють основні поведінки комбайна для вбудованої логіки навантаження і швидкості.
function RH_Combine.registerOverwrittenFunctions(vehicleType)
    rh_log("RH [Combine]: RH: Registering overwritten functions for RH_Combine")
    local function safeRegisterOverwrittenFunction(funcName, targetFunc)
        if vehicleType and vehicleType.functions and vehicleType.functions[funcName] ~= nil then
            SpecializationUtil.registerOverwrittenFunction(vehicleType, funcName, targetFunc)
        end
    end

    safeRegisterOverwrittenFunction("addCutterArea", RH_Combine.addCutterArea)
    safeRegisterOverwrittenFunction("addFillUnitFillLevel", RH_Combine.addFillUnitFillLevel)
    safeRegisterOverwrittenFunction("dischargeToObject", RH_Combine.dischargeToObject)
    safeRegisterOverwrittenFunction("getSpeedLimit", RH_Combine.getSpeedLimit)
    safeRegisterOverwrittenFunction("getMotorLoadPercentage", RH_Combine.getMotorLoadPercentage)
    safeRegisterOverwrittenFunction("startThreshing", RH_Combine.startThreshing)
    safeRegisterOverwrittenFunction("stopThreshing", RH_Combine.stopThreshing)
    safeRegisterOverwrittenFunction("verifyCombine", RH_Combine.verifyCombine)
    safeRegisterOverwrittenFunction("getCanBeTurnedOn", RH_Combine.getCanBeTurnedOn)
    safeRegisterOverwrittenFunction("updateVehiclePhysics", RH_Combine.updateVehiclePhysics)
end

-- EN: Registers event listeners for the spec's lifecycle hooks:
--     onLoad, onPostLoad, onUpdateTick, stream read/write, XML save, input actions, vehicle enter/leave/delete.
-- UA: Реєструє слухачі подій для хуків життєвого циклу спеціалізації комбайна.
function RH_Combine.registerEventListeners(vehicleType)
    rh_log("RH [Combine]: RH: Registering event listeners for RH_Combine")
    SpecializationUtil.registerEventListener(vehicleType, "onLoad", RH_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onPostLoad", RH_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onUpdateTick", RH_Combine)

    -- SAVEGAME: Збереження стану
    SpecializationUtil.registerEventListener(vehicleType, "onReadStream", RH_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onWriteStream", RH_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "saveToXMLFile", RH_Combine)

    -- MULTIPLAYER: Синхронізація даних між сервером і клієнтом
    SpecializationUtil.registerEventListener(vehicleType, "onReadUpdateStream", RH_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onWriteUpdateStream", RH_Combine)

    -- INPUT: Реєструємо події введення
    SpecializationUtil.registerEventListener(vehicleType, "onRegisterActionEvents", RH_Combine)

    -- LIFECYCLE: Вхід, вихід та видалення техніки
    SpecializationUtil.registerEventListener(vehicleType, "onEnterVehicle", RH_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onDelete", RH_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onLeaveVehicle", RH_Combine)

    if Dashboard ~= nil and SpecializationUtil.hasSpecialization(Dashboard, vehicleType.specializations) then
        SpecializationUtil.registerEventListener(vehicleType, "onRegisterDashboardValueTypes", RH_Combine)
    end
end

---EN: Safely gets or lazy-initializes RH_CombineMemory to guarantee it is never nil.
---UA: Безпечно повертає або ліниво ініціалізує RH_CombineMemory для гарантії захисту від nil.
function RH_Combine.getOrInitCombineMemory(vehicle)
    if not vehicle then return nil end
    local spec = vehicle.spec_rh_Combine
    if not spec then return nil end
    if not spec.combineMemory and RH_CombineMemory then
        local mType = spec.machineType or "grain"
        spec.combineMemory = RH_CombineMemory.new(vehicle, mType)
        if spec.loadCalculator then
            spec.loadCalculator.combineMemory = spec.combineMemory
        end
    end
    return spec.combineMemory
end
-- EN: Detects threshing system type (grain, forage, root, specialty)
-- UA: Визначає тип молотильно-сепаруючої системи комбайна
function RH_Combine.detectThreshingType(vehicle, machineType)
    if machineType == "forage" then
        return "forage"
    elseif machineType == "root" then
        return "root"
    elseif machineType == "cotton" or machineType == "grape" or machineType == "olive" then
        return machineType
    end

    -- Grain Combine Harvester: Unified conventional grain threshing system
    return "grain"
end

-- EN: Called when the combine vehicle is loaded. Creates and wires up all subsystems:
--     RH_LoadCalculator, machineType detection, RH_CombineMemory, HUD data table, dirty flags,
--     and network throttling. Loads settings from XML if savegame exists.
-- UA: Викликається при завантаженні комбайна. Створює і підключає всі підсистеми:
--     RH_LoadCalculator, визначення типу машини, RH_CombineMemory, таблиця даних HUD, прапорці "dirty",
--     і тротлінг мережі. Завантажує налаштування з XML якщо існує збереження.
function RH_Combine:onLoad(savegame)
    -- Створюємо spec для нашого моду
    -- НЕ хардкодимо назву моду: при перейменуванні папки/моду specName зміниться
    local modName = g_currentModName 
        or (g_realisticHarvestManager and g_realisticHarvestManager.modName)
        or "FS25_RealisticHarvesting"
    local specName = string.format("spec_%s.rh_Combine", modName)

    self.spec_rh_Combine = self[specName]
    self.spec_rhm_Combine = self.spec_rh_Combine -- legacy external compat alias
    local spec = self.spec_rh_Combine

    if not spec then
        Logging.error("RH: Failed to initialize spec for combine: %s (specName: %s)", 
            tostring(self:getFullName()), tostring(specName))
        return
    end

    if not RH_CombineClassifier.isGenuineCombineVehicle(self, false) then
        spec.isRhCombine = false
        return
    end

    spec.isRhCombine = true
    spec.trip = {
        fieldId = 0,
        cropName = "--",
        fillTypeIndex = FillType.UNKNOWN,
        harvestedAreaHa = 0,
        harvestedLiters = 0,
        harvestedMassKg = 0,
        lostLiters = 0,
        lossMoney = 0,
        sessionDuration = 0,
        avgSpeedSum = 0,
        avgSpeedCount = 0,
        avgLoadSum = 0,
        avgLoadCount = 0,
        efficiencyRank = "A",
        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
        isActive = false
    }

    -- Синхронізація дебаг-прапорця з основним менеджером — тепер просто rh_log()
    rh_log(string.format("RH [Combine]: RH: onLoad called for %s (has savegame: %s)", 
        tostring(self:getFullName()), tostring(savegame ~= nil)))

    -- Створюємо RH_LoadCalculator з modDirectory
    local modDir = g_realisticHarvestManager and g_realisticHarvestManager.modDirectory or g_currentModDirectory

    if not RH_LoadCalculator then
        Logging.error("RH: RH_LoadCalculator class is missing! Check script loading order.")
        return
    end

    spec.loadCalculator = RH_LoadCalculator.new(modDir)

    if not spec.loadCalculator then
        Logging.error("RH: Failed to create RH_LoadCalculator for combine: %s", self:getFullName())
        return
    end

    -- EN: Calculate base throughput from engine horsepower (set before machine type detection).
    -- UA: Розраховуємо базову пропускну здатність з потужності двигуна (встановлюється до визначення типу машини).
    local basePerf = spec.loadCalculator:getBasePerformanceFromPower(self)
    spec.loadCalculator:setBasePerformance(basePerf)

    -- EN: Get the RH Package level from the store configuration (1=Standard, 4=Opti-Harvest)
    -- UA: Отримуємо рівень RH Пакету з конфігурації магазину (1=Standard, 4=Opti-Harvest)
    local pkgLevel = 1
    if self.configurations then
        pkgLevel = tonumber(self.configurations["rhPackage"] or self.configurations["rhmPackage"]) or 1
    end
    spec.packageLevel = pkgLevel
    rh_log(string.format("RH [Combine]: RH: Installed Package Level: %d", pkgLevel))

    -- EN: Detect machine type from FS25 specialization signals (verified from log analysis).
    --     Grain:  allowThreshingDuringRain=false and strawEffects.n>0
    --     Root:   spec_fruitPreparer present OR (cutter present, no pipe)
    --     Forage: allowThreshingDuringRain=true AND pipe AND no cutter
    --     Cotton: grain spec but fill unit stores FillType.COTTON
    -- UA: Визначаємо тип машини за сигналами спеціалізацій FS25 (підтверджено аналізом логів).
    --     Зернова: allowThreshingDuringRain=false і strawEffects.n>0
    --     Коренеплід: є spec_fruitPreparer АБО (є cutter, немає pipe)
    --     Форажна: allowThreshingDuringRain=true І pipe І немає cutter
    --     Бавовна: spec зернової але fill unit зберігає FillType.COTTON

    local machineType = "grain"  -- safe default
    local sc = self.spec_combine

    -- EN: 1. Check Store Item Category (Primary authority for machine classification)
    -- UA: 1. Перевіряємо категорію магазину (головний авторитет для класифікації техніки)
    local storeItem = g_storeManager:getItemByXMLFilename(self.configFileName)
    local category = storeItem and storeItem.categoryName or ""
    local catLower = category:lower()
    local isSugarcane = (catLower == "sugarcaneharvesters" or catLower == "sugarcanevehicles"
        or catLower == "sugarcaneharvesting" or catLower:find("sugarcane", 1, true) ~= nil)
    local fullName = (self.getFullName and self:getFullName()) or ""
    local typeName = (self.typeName or (self.type and self.type.name) or ""):lower()

    if fullName:upper():find("NEXCO") or (self.configFileName and self.configFileName:lower():find("nexco")) then
        -- NEXAT NEXCO combine module is a grain combine harvester
        machineType = "grain"
    elseif catLower == "combines" or catLower == "combinevehicles" or catLower == "harvesters"
        or catLower == "riceharvesters" then
        -- Grain combine harvesters: always grain, regardless of custom hopper fill types
        machineType = "grain"
    elseif catLower == "forageharvesters" or catLower == "forageharvestervehicles"
        or catLower == "forageharvesting" or catLower:find("forage", 1, true) ~= nil
        or typeName:find("forage", 1, true) ~= nil then
        machineType = "forage"
    elseif catLower == "cottonharvesters" or catLower == "cottonvehicles" or catLower == "cottonharvesting"
        or typeName:find("cottonharvester", 1, true) ~= nil or self.spec_cottonHarvester ~= nil then
        machineType = "cotton"
    elseif catLower == "beetharvesters" or catLower == "beetvehicles" or catLower == "beetharvesting"
       or catLower == "potatovehicles" or catLower == "potatoharvesting" or catLower == "potatoharvesters"
       or catLower == "vegetableharvesters" or catLower == "vegetablevehicles" or catLower == "vegetableharvesting"
       or catLower == "peaharvesters" or catLower:find("pea", 1, true) ~= nil
       or catLower == "greenbeanharvesters" or catLower:find("greenbean", 1, true) ~= nil
       or catLower:find("spinach", 1, true) ~= nil
       or isSugarcane then
        machineType = "root"
    elseif catLower == "grapeharvesters" or catLower == "grapevehicles" or catLower == "grapeharvesting" then
        if fullName:upper():find("OLIVE") or (self.configFileName and self.configFileName:lower():find("olive")) then
            machineType = "olive"
        else
            machineType = "grape"
        end
    elseif catLower == "oliveharvesters" or catLower == "olivevehicles" or catLower == "oliveharvesting" then
        machineType = "olive"
    else
        -- EN: 2. Fallback for unclassified / mod vehicles without standard store category
        -- UA: 2. Запасна перевірка для модової техніки без стандартної категорії магазину
        local hasGrainStraw = sc and sc.strawEffects and #sc.strawEffects > 0
        local isForageSpec = SpecializationUtil.hasSpecialization(ForageHarvester, self.specializations) or self.spec_forageHarvester ~= nil or typeName:find("forage") ~= nil
        local isFruitPrep = self.spec_fruitPreparer ~= nil

        if isForageSpec then
            machineType = "forage"
        elseif isFruitPrep then
            machineType = "root"
        elseif hasGrainStraw then
            machineType = "grain"
        else
            -- Check hopper/tank supported fill types
            local hasGrainFill = false
            local hasRootFill = false
            local hasCottonFill = false
            local hasGrapeFill = false
            local hasOliveFill = false
            local fillUnits = (type(self.getFillUnits) == "function" and self:getFillUnits()) 
                           or (self.spec_fillUnit and self.spec_fillUnit.fillUnits)
            if fillUnits then
                for _, fillUnit in ipairs(fillUnits) do
                    if fillUnit.supportedFillTypes then
                        for ftIndex, isSupp in pairs(fillUnit.supportedFillTypes) do
                            if isSupp then
                                local ft = g_fillTypeManager and g_fillTypeManager:getFillTypeByIndex(ftIndex)
                                if ft and ft.name then
                                    local name = string.upper(ft.name)
                                    if name == "WHEAT" or name == "BARLEY" or name == "OAT" or name == "CANOLA"
                                       or name == "SUNFLOWER" or name == "SOYBEAN" or name == "MAIZE" or name == "SORGHUM"
                                       or name == "RYE" or name == "TRITICALE" or name == "BUCKWHEAT" or name == "MILLET" then
                                        hasGrainFill = true
                                        break
                                    elseif name:find("SUGARCANE") then
                                        hasRootFill = true
                                        isSugarcane = true
                                    elseif name:find("POTATO") or name:find("BEET") or name:find("CARROT")
                                       or name:find("PARSNIP") or name:find("ONION") or name:find("GARLIC")
                                       or name:find("SPINACH") or name:find("GREENBEAN") or name:find("GREEN_BEAN")
                                       or name:find("CABBAGE")
                                       or name == "PEA" or name == "PEAS" then
                                        hasRootFill = true
                                    elseif name == "COTTON" then
                                        hasCottonFill = true
                                    elseif name:find("GRAPE") then
                                        hasGrapeFill = true
                                    elseif name:find("OLIVE") then
                                        hasOliveFill = true
                                    end
                                end
                            end
                        end
                    end
                    if hasGrainFill then break end
                end
            end

            if hasGrainFill then
                machineType = "grain"
            elseif hasCottonFill and not hasRootFill then
                machineType = "cotton"
            elseif hasRootFill then
                machineType = "root"
            elseif hasGrapeFill and not hasOliveFill then
                machineType = "grape"
            elseif hasOliveFill and not hasGrapeFill then
                machineType = "olive"
            elseif hasGrapeFill and hasOliveFill then
                if fullName:upper():find("OLIVE") or (self.configFileName and self.configFileName:lower():find("olive")) then
                    machineType = "olive"
                else
                    machineType = "grape"
                end
            elseif sc and sc.allowThreshingDuringRain and self.spec_pipe ~= nil and self.spec_cutter == nil then
                machineType = "forage"
            else
                machineType = "grain"
            end
        end
    end

    spec.machineType = machineType
    spec.isSugarcaneHarvester = isSugarcane
    spec.threshingType = RH_Combine.detectThreshingType(self, machineType)
    rh_log(string.format("RH [Combine]: RH: [OK] Machine type detected: %s | Threshing: %s (pipe=%s, cutter=%s, rainOK=%s, fruitPrep=%s)",
        machineType,
        tostring(spec.threshingType),
        tostring(self.spec_pipe ~= nil),
        tostring(self.spec_cutter ~= nil),
        tostring(sc and sc.allowThreshingDuringRain),
        tostring(self.spec_fruitPreparer ~= nil)))

    -- EN: Create the combine memory system for current settings. Link it to RH_LoadCalculator
    --     so that setting adjustments affect the live load and loss calculations.
    -- UA: Створюємо систему пам'яті для поточних налаштувань. Підключаємо до RH_LoadCalculator
    --     щоб регулювання налаштувань впливало на поточні розрахунки навантаження і втрат.
    if not RH_CombineMemory then
        Logging.error("RH: RH_CombineMemory class is missing! Check script loading order.")
        return
    end

    spec.combineMemory = RH_CombineMemory.new(self, machineType, spec.threshingType)
    if not spec.combineMemory then
        Logging.error("RH: Failed to create RH_CombineMemory for combine: %s", self:getFullName())
        return
    end

    if spec.loadCalculator then
        spec.loadCalculator.combineMemory = spec.combineMemory
        spec.loadCalculator.threshingType = spec.threshingType
    end
    rh_log("RH [Combine]: RH: [OK] Combine RH_Settings System initialized")

    -- EN: HUD live data table — all fields are updated every tick on the server and synced to clients.
    -- UA: Таблиця живих даних HUD — всі поля оновлюються кожний тік на сервері і синхронізуються на клієнти.
    local initMoistureMode = "grain"
    if machineType == "root" then
        initMoistureMode = "soil"
    elseif machineType == "forage" then
        initMoistureMode = "forage"
    elseif machineType == "cotton" or machineType == "grape" or machineType == "olive" then
        initMoistureMode = "surface"
    end
    spec.data = {
        speed = 0,
        load = 0,
        cropLoss = 0,
        tonPerHour = 0,
        litersPerHour = 0,
        hectaresPerHour = 0,
        yield = 0,
        recommendedSpeed = 0,  -- EN: Updated by server tick, synced to clients / UA: Оновлюється сервером, синхронізується на клієнти
        overloadLevel = 0,     -- EN: 0=normal, 1=HIGH (120%+), 2=CRITICAL (150%+) — synced for warning display / UA: 0=норма, 1=ВИСОКЕ (120%+), 2=КРИТИЧНЕ (150%+)
        moisture = 0,          -- EN: Primary crop or soil moisture (%) / UA: Основна вологість культури або ґрунту (%)
        moistureLimit = 14.5,  -- EN: Active crop/soil safe moisture threshold (%) / UA: Поріг безпечної вологості культури/ґрунту (%)
        moistureMinDry = 0.0,  -- EN: Lower optimal threshold (%) before over-dry loss / UA: Нижня межа оптимуму (%) до пересихання
        dryLossRate = 0.0,     -- EN: Over-dry shatter/breakage sensitivity factor / UA: Чутливість до втрат від пересихання
        drynessIndex = 0.0,    -- EN: Drought / over-dry state (0..1) / UA: Індекс засухи / пересихання (0..1)
        soilFrost = 0.0,       -- EN: Topsoil freezing index (0..1) / UA: Індекс промерзання ґрунту (0..1)
        ambientTempC = 18.0,   -- EN: Live ambient air temperature (°C) / UA: Поточна температура повітря (°C)
        soilTypeIdx = 0,       -- EN: PF soil type index (0=no PF/Loam..4=Silty Clay) / UA: Індекс типу ґрунту PF
        moistureMode = initMoistureMode,-- EN: Active layer mode (grain, soil, surface, forage, windrow) / UA: Активний режим шару вологості
        strawWetnessPct = 0,   -- EN: Surface dew / stalk wetness (0-100%) / UA: Поверхнева роса / вологість стебла (0-100%)
        strawWetnessRatio = 0, -- EN: Surface dew / stalk wetness ratio (0.0-1.0) / UA: Коефіцієнт вологості стебла (0.0-1.0)
        soilMoisturePct = 18.0,-- EN: Topsoil moisture (%) / UA: Вологість ґрунту (%)
        soilWetnessRatio = 0,  -- EN: Topsoil wetness ratio (0.0-1.0) / UA: Коефіцієнт вологості ґрунту (0.0-1.0)
        soilState = "optimal", -- EN: Topsoil condition (dry, optimal, sticky, muddy) / UA: Стан ґрунту
        moistureTrend = 0,     -- EN: Moisture change trend (%/h) / UA: Тренд зміни вологості (%/год)
        microTag = "flat",     -- EN: Microclimate terrain tag / UA: Мікрокліматична мітка рельєфу
        moistureSource = "rh",-- EN: Active moisture data source (rh / external) / UA: Джерело даних вологості
        weedRatio = 0,         -- EN: Active live weed ratio at cutter (0.00-1.00) / UA: Рівень живих бур'янів (0.00-1.00)
        clogLevel = 0,         -- EN: Feeder/drum clogging buildup (0-100%) / UA: Рівень забивання молотарки (0-100%)
        clogState = 0,         -- EN: 0=normal, 1=warning, 2=slipClutch, 3=blocked / UA: 0=норма, 1=попередження, 2=муфта, 3=забито
        clogCause = 0,         -- EN: Primary clogging cause code / UA: Код причини забивання
        isClogReversing = false,
        fuelUsageLh = 0        -- EN: Server-synced live fuel burn rate (L/h) / UA: Синхронізована витрата палива (л/год)
    }
    spec._moistureSample = {}
    spec._idleMoistureTimer = 0
    spec._clientMoistureTimer = 0
    spec.cloggingSystem = RH_CloggingSystem and RH_CloggingSystem.new() or nil
    spec.currentWeedRatio = 0

    -- Pre-allocated cab dashboard telemetry bridge (server + client, zero runtime allocations)
    spec._rhDashboardBridge = {
        engineLoad = 0,
        loadMultiplier = 100.0,
        tonPerHour = 0,
        yield = 0,
        highMoisture = false
    }
    if self.spec_xpCombine == nil then
        self._rhOwnsXpBridge = true
        self.spec_xpCombine = { mrCombineLimiter = spec._rhDashboardBridge }
    end

    if RH_DashboardBridge and RH_DashboardBridge.VALUE_SPECS then
        for _, entry in ipairs(RH_DashboardBridge.VALUE_SPECS) do
            spec[entry.field] = entry.default
        end
    end

    -- Лічильник для збереження площі з addCutterArea
    spec.lastArea = 0
    spec.lastLiters = 0     -- Clean liters added to bunker / Чисті літри додані до бункера
    spec.lastRawLiters = 0  -- Raw intake liters from crop field / Валові літри з поля
    spec.currentLossRatio = 0.0 -- Active physical loss scaling ratio (0.00 - 0.50)
    spec._pendingLostLiters = 0 -- Accumulated discarded grain liters for tracker
    spec._rhTimeSinceLastHarvest = 999 -- Initialized high so empty combine reports zero flow loss

    -- Відстеження поточної жатки для визначення зміни
    spec.currentCutter = nil
    spec._attachedCuttersBuffer = {}
    spec._lastAiTunedCrop = nil
    spec._lastAiClientTunedCrop = nil

    -- Прапорець чи активне обмеження швидкості
    spec.isSpeedLimitActive = false

    -- MULTIPLAYER: Single shared dirtyFlag (conserves FS25's 32-flag vehicle limit)
    -- with per-connection revision tracking for telemetry vs settings updates.
    if type(self.getNextDirtyFlag) == "function" then
        local flag = self:getNextDirtyFlag()
        if type(flag) == "number" and flag > 0 and flag <= 2147483648 then
            spec.dirtyFlag = flag
        else
            spec.dirtyFlag = nil
        end
    end
    spec.dataDirtyFlag = spec.dirtyFlag
    spec.settingsDirtyFlag = spec.dirtyFlag
    spec._dataRev = 0
    spec._settingsRev = 0
    spec._sentDataRevByConn = setmetatable({}, { __mode = "k" })
    spec._sentSettingsRevByConn = setmetatable({}, { __mode = "k" })

    -- Тротлінг мережевих оновлень (MP/DS)
    spec.lastDataUpdateTime = 0
    spec.dataUpdateInterval = 200 -- 5 разів на секунду
    spec.lastSyncedData = {}

    -- INPUT: Таблиця для подій введення
    spec.actionEvents = {}

    -- AUDIO: Звуки перевантаження та навантаження молотарки (клієнт)
    RH_Combine.loadSoundSamples(self, spec)

    -- EN: Restore saved combine settings from savegame if loading a saved game
    -- UA: Відновлюємо збережені налаштування комбайна з savegame при завантаженні збереження
    if savegame ~= nil then
        self:loadFromSavegame(savegame)
    end
end

-- EN: Post-load hook called after all vehicle components and attached implements are loaded.
--     Ensures savegame settings are restored if not already loaded during onLoad.
-- UA: Хук post-load, що викликається після завантаження всіх компонентів засобу та навісного обладнання.
--     Гарантує відновлення налаштувань збереження, якщо вони ще не були завантажені в onLoad.
function RH_Combine:onPostLoad(savegame)
    if savegame ~= nil and not self._rhSettingsLoadedFromSavegame then
        self:loadFromSavegame(savegame)
    end
    -- Link persistent trip odometer if already loaded in harvest tracker
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    if tracker then
        local farmId = (self.getOwnerFarmId and self:getOwnerFarmId()) or 1
        local farm = tracker.farms and tracker.farms[farmId]
        local machineKey = (RH_HarvestTracker and RH_HarvestTracker.getMachineKey and RH_HarvestTracker.getMachineKey(self)) or self.configFileName or "Harvester"
        if farm and farm.combineTrips then
            local mTrip = farm.combineTrips[machineKey]
            if not mTrip and self.configFileName then
                for k, v in pairs(farm.combineTrips) do
                    if k:sub(1, #self.configFileName) == self.configFileName then
                        mTrip = v
                        break
                    end
                end
            end
            if mTrip then
                self.spec_rh_Combine.trip = mTrip
            elseif self.spec_rh_Combine.trip then
                farm.combineTrips[machineKey] = self.spec_rh_Combine.trip
            end
        elseif farm and self.spec_rh_Combine.trip then
            farm.combineTrips = farm.combineTrips or {}
            farm.combineTrips[machineKey] = self.spec_rh_Combine.trip
        end
    end

    if self.spec_rh_Combine ~= nil then
        RH_Combine.syncDashboardBridge(self, self.spec_rh_Combine, true)
    end
end

-- EN: Clean up sound samples and resources when vehicle is deleted.
-- UA: Очищення звукових семплів та ресурсів при видаленні комбайна.
function RH_Combine:onDelete()
    local spec = self.spec_rh_Combine
    if spec then
        spec._lastReportedBlocked = false
    end
    if g_realisticHarvestManager ~= nil and g_realisticHarvestManager.setCombineBlocked ~= nil then
        g_realisticHarvestManager:setCombineBlocked(self, false)
    end
    if spec and spec.samples and g_soundManager then
        for _, s in pairs(spec.samples) do
            if s then g_soundManager:stopSample(s) end
        end
        g_soundManager:deleteSamples(spec.samples)
        spec.samples = nil
    end
    if self._rhOwnsXpBridge then
        self.spec_xpCombine = nil
        self._rhOwnsXpBridge = nil
    end
end
