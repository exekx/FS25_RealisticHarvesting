-- EN: Core FS25 vehicle specialization for the Realistic Harvesting mod.
--     Overrides key combine functions (addCutterArea, addFillUnitFillLevel, getSpeedLimit, etc.)
--     to integrate physics-based load calculation, crop-loss simulation, and combine settings.
--     Handles savegame serialization, multiplayer network streams, and input action registration.
--     Supports modular harvesting systems like NEXAT via hierarchy-aware input hooks.
-- UA: Основна спеціалізація транспортного засобу FS25 для мода Realistic Harvesting.
--     Перевизначає ключові функції комбайна (addCutterArea, addFillUnitFillLevel, getSpeedLimit тощо)
--     для інтеграції фізичного розрахунку навантаження, симуляції втрат врожаю та налаштувань комбайна.
--     Обробляє серіалізацію збереження, мережеві потоки мультиплеєра та реєстрацію дій вводу.
--     Підтримує модульні системи збирання як NEXAT через хуки вводу з урахуванням ієрархії.
rhm_Combine = {}
rhm_Combine.debug = false

---EN: Universal bitwise AND helper compatible with GIANTS Engine 10 and all Lua environments
local function rhm_bitAND(a, b)
    if bitAND ~= nil then
        return bitAND(a, b)
    elseif bit32 and bit32.band then
        return bit32.band(a, b)
    elseif bit and bit.band then
        return bit.band(a, b)
    end
    if b and b > 0 then
        return ((math.floor(a / b) % 2) == 1) and b or 0
    end
    return 0
end

---EN: Universal bitwise right shift helper compatible with GIANTS Engine 10 and all Lua environments
local function rhm_bitShiftRight(val, count)
    if bitShiftRight ~= nil then
        return bitShiftRight(val, count)
    elseif bit32 and bit32.rshift then
        return bit32.rshift(val, count)
    elseif bit and bit.rshift then
        return bit.rshift(val, count)
    end
    return math.floor(val / (2 ^ count))
end

-- Pre-allocated reusable table for zero-allocation cutter resolution in hot loops
local _reusableCuttersList = {}

-- EN: Checks if the vehicle has the base Combine specialization.
--     Returns true for all machines including modular systems like NEXAT.
-- UA: Перевіряє чи транспортний засіб має базову спеціалізацію Combine.
--     Повертає true для всіх машин, включаючи модульні системи на кшталт NEXAT.
function rhm_Combine.prerequisitesPresent(specializations)
    return true
end

-- EN: Natively called by the engine during specialization registration.
--     Safely hooks the global savegame XML schema while it is fully accessible.
--     Fixes the "Path not registered" errors for dynamically added specs.
-- UA: Викликається рушієм нативно під час реєстрації спеціалізації.
--     Безпечно хукає глобальну XML схему збереження поки вона повністю доступна.
function rhm_Combine.initSpecialization()
    local schema = Vehicle.xmlSchemaSavegame
    if schema ~= nil then
        local modName = g_currentModName or "FS25_RealisticHarvesting"
        local basePath = string.format("vehicles.vehicle(?).%s.rhm_Combine", modName)
        rhm_Combine.registerSavegameXMLPaths(schema, basePath)
        if type(schema.compile) == "function" then
            schema:compile()
        end
    end

    if RHM_DashboardBridge and RHM_DashboardBridge.registerXMLPaths then
        RHM_DashboardBridge.registerXMLPaths(Vehicle.xmlSchema)
    end
end

-- EN: Registers rhm_Combine member functions on the Vehicle class.
-- UA: Реєструє функції-члени rhm_Combine на класі Vehicle.
function rhm_Combine.registerFunctions(vehicleType)
    SpecializationUtil.registerFunction(vehicleType, "loadFromSavegame", rhm_Combine.loadFromSavegame)
end

-- EN: Registers rhm_Combine's overwritten (proxied) functions before event listeners.
--     These intercept combine core behaviors to inject our load and speed logic.
-- UA: Реєструє перевизначені (proxy) функції rhm_Combine до подій-прислухачів.
--     Ці функції перехоплюють основні поведінки комбайна для вбудованої логіки навантаження і швидкості.
function rhm_Combine.registerOverwrittenFunctions(vehicleType)
    rhm_log("RHM [Combine]: RHM: Registering overwritten functions for rhm_Combine")
    local function safeRegisterOverwrittenFunction(funcName, targetFunc)
        if vehicleType and vehicleType.functions and vehicleType.functions[funcName] ~= nil then
            SpecializationUtil.registerOverwrittenFunction(vehicleType, funcName, targetFunc)
        end
    end

    safeRegisterOverwrittenFunction("addCutterArea", rhm_Combine.addCutterArea)
    safeRegisterOverwrittenFunction("addFillUnitFillLevel", rhm_Combine.addFillUnitFillLevel)
    safeRegisterOverwrittenFunction("dischargeToObject", rhm_Combine.dischargeToObject)
    safeRegisterOverwrittenFunction("getSpeedLimit", rhm_Combine.getSpeedLimit)
    safeRegisterOverwrittenFunction("getMotorLoadPercentage", rhm_Combine.getMotorLoadPercentage)
    safeRegisterOverwrittenFunction("startThreshing", rhm_Combine.startThreshing)
    safeRegisterOverwrittenFunction("stopThreshing", rhm_Combine.stopThreshing)
    safeRegisterOverwrittenFunction("verifyCombine", rhm_Combine.verifyCombine)
    safeRegisterOverwrittenFunction("getCanBeTurnedOn", rhm_Combine.getCanBeTurnedOn)
    safeRegisterOverwrittenFunction("updateVehiclePhysics", rhm_Combine.updateVehiclePhysics)
end

-- EN: Registers XML paths for vehicle config (shop/modDesc XML). Persists combine settings per-vehicle.
-- UA: Реєструє шляхи XML для конфігурації засобу (XML магазину/modDesc). Зберігає налаштування комбайна для кожного засобу.
function rhm_Combine.registerXMLPaths(schema, basePath)
    local cur = basePath .. ".combineMemory.current"
    schema:register(XMLValueType.STRING, cur .. "#currentCrop",     "Current crop", "")
    schema:register(XMLValueType.INT,    cur .. "#fan",             "Fan", 50)
    schema:register(XMLValueType.INT,    cur .. "#upperSieve",      "Upper sieve", 50)
    schema:register(XMLValueType.INT,    cur .. "#lowerSieve",      "Lower sieve", 50)
    schema:register(XMLValueType.INT,    cur .. "#rotor",           "Rotor", 50)
    schema:register(XMLValueType.INT,    cur .. "#feeder",          "Feeder", 50)
    schema:register(XMLValueType.INT,    cur .. "#concave",         "Concave clearance", 50)
    schema:register(XMLValueType.STRING, cur .. "#threshingType",   "Threshing system type", "grain")
    schema:register(XMLValueType.INT,    cur .. "#chopLength",      "Forage chop length", 50)
    schema:register(XMLValueType.INT,    cur .. "#kernelProcessor", "Kernel processor clearance", 50)
    schema:register(XMLValueType.INT,    cur .. "#blower",          "Discharge blower accelerator", 50)
    schema:register(XMLValueType.INT,    cur .. "#shakingIntensity","Root shaking intensity", 50)
    schema:register(XMLValueType.INT,    cur .. "#targetEngineLoad", "Target engine load", 90)
    schema:register(XMLValueType.BOOL,   cur .. "#isCalibrated",    "Combine calibration status", true)
    schema:register(XMLValueType.STRING, cur .. "#calibratedCrops", "List of calibrated crops", "")
    schema:register(XMLValueType.BOOL,   cur .. "#playerAutoTrim",  "Player Auto-Trim enabled (Tier 4)", false)
    schema:register(XMLValueType.BOOL,   cur .. "#antiSlugEnabled", "Active Anti-Slug enabled (Tier 4)", false)
    schema:register(XMLValueType.INT,    cur .. "#harvestStrategy", "Tier 4 harvest strategy (1..3)", 1)
    schema:register(XMLValueType.STRING, cur .. "#machineId",       "Persistent machine identifier", "")

    local tripKey = basePath .. ".trip"
    schema:register(XMLValueType.INT,    tripKey .. "#fieldId",          "Active harvest field id", 0)
    schema:register(XMLValueType.STRING, tripKey .. "#cropName",         "Active harvest crop name", "--")
    schema:register(XMLValueType.INT,    tripKey .. "#fillTypeIndex",    "Active harvest fill type index", FillType.UNKNOWN)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#harvestedAreaHa",  "Active harvested area in hectares", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#harvestedLiters",  "Active harvested volume in liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#harvestedMassKg",  "Active harvested mass in kg", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#lostLiters",       "Active grain loss volume in liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#lossMoney",        "Active grain loss in money", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#fuelUsedL",        "Active fuel consumed in liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#sessionDuration",  "Active harvesting duration in seconds", 0)
    schema:register(XMLValueType.STRING, tripKey .. "#efficiencyRank",   "Active efficiency rank", "A")
    schema:register(XMLValueType.BOOL,   tripKey .. "#isActive",         "Active harvesting status", false)
    schema:register(XMLValueType.BOOL,   tripKey .. "#isContract",       "Contract field work flag", false)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#avgSpeedSum",      "Average speed accumulator", 0)
    schema:register(XMLValueType.INT,    tripKey .. "#avgSpeedCount",    "Average speed samples count", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#avgLoadSum",       "Average load accumulator", 0)
    schema:register(XMLValueType.INT,    tripKey .. "#avgLoadCount",     "Average load samples count", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#tankMoisturePct",  "Weighted average moisture of grain in hopper", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#tankImpurityPct",  "Weighted average impurity of crop in hopper", -1)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#tankCrackedPct",   "Weighted average cracked/damaged crop in hopper", -1)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#tankContractRatio","Weighted fraction of contract crop in hopper", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. ".reasons#speed",    "Speed loss liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. ".reasons#settings", "Settings loss liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. ".reasons#moisture", "Moisture loss liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. ".reasons#wear",     "Wear loss liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. ".reasons#slope",    "Slope loss liters", 0)

    local clogKey = basePath .. ".clog"
    schema:register(XMLValueType.FLOAT,  clogKey .. "#level", "Clogging buildup percentage", 0)
    schema:register(XMLValueType.INT,    clogKey .. "#state", "Clogging severity state", 0)
    schema:register(XMLValueType.INT,    clogKey .. "#cause", "Clogging primary cause code", 0)
end

-- EN: Mirrors registerXMLPaths for the savegame vehicles.xml schema.
--     Called automatically by FS25 for every specialization when the savegame schema is registered.
-- UA: Дзеркально дублює registerXMLPaths для схеми vehicles.xml збереження.
--     Викликається автоматично FS25 для кожної спеціалізації при реєстрації схеми збереження.
function rhm_Combine.registerSavegameXMLPaths(schema, basePath)
    rhm_Combine.registerXMLPaths(schema, basePath)
end

-- EN: Registers event listeners for the spec's lifecycle hooks:
--     onLoad, onUpdateTick, onDraw, stream read/write, XML save/load, input actions.
--     Also registers savegame XML schema paths via Vehicle.xmlSchemaSavegame as a critical fix
--     for programmatically-added specializations that are otherwise missed.
-- UA: Реєструє подій-прислухачі для хуків життєвого циклу спец:
--     onLoad, onUpdateTick, onDraw, читання/запис потоків, XML збереження/завантаження, дії вводу.
--     Також реєструє шляхи XML схеми збереження через Vehicle.xmlSchemaSavegame як критичне виправлення
--     для спеціалізацій доданих програмно, які інакше пропускаються.
function rhm_Combine.registerEventListeners(vehicleType)
    rhm_log("RHM [Combine]: RHM: Registering event listeners for rhm_Combine")
    SpecializationUtil.registerEventListener(vehicleType, "onLoad", rhm_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onPostLoad", rhm_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onUpdateTick", rhm_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onDraw", rhm_Combine)

    -- SAVEGAME: Збереження та завантаження стану
    SpecializationUtil.registerEventListener(vehicleType, "onReadStream", rhm_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onWriteStream", rhm_Combine)

    -- SAVEGAME XML: Enabled
    SpecializationUtil.registerEventListener(vehicleType, "saveToXMLFile", rhm_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "loadFromXMLFile", rhm_Combine)

    -- MULTIPLAYER: Синхронізація даних між сервером і клієнтом
    SpecializationUtil.registerEventListener(vehicleType, "onReadUpdateStream", rhm_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onWriteUpdateStream", rhm_Combine)

    -- INPUT: Реєструємо події введення
    SpecializationUtil.registerEventListener(vehicleType, "onRegisterActionEvents", rhm_Combine)

    -- LIFECYCLE: Вхід, вихід та видалення техніки
    SpecializationUtil.registerEventListener(vehicleType, "onEnterVehicle", rhm_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onDelete", rhm_Combine)
    SpecializationUtil.registerEventListener(vehicleType, "onLeaveVehicle", rhm_Combine)

    if Dashboard ~= nil and SpecializationUtil.hasSpecialization(Dashboard, vehicleType.specializations) then
        SpecializationUtil.registerEventListener(vehicleType, "onRegisterDashboardValueTypes", rhm_Combine)
    end
end

-- EN: Global hook for non-combine vehicles in a modular system (e.g. NEXAT main tractor).
--     The standard rhm_Combine:onRegisterActionEvents only fires for vehicles that have spec_rhm_Combine.
--     For NEXAT, the player drives the main tractor which doesn't. We solve this by hooking
--     Vehicle.onRegisterActionEvents globally: if the vehicle doesn't have our spec but IS in
--     a hierarchy that contains one, we still register RHM_OPEN_MENU on it.
-- UA: Глобальний хук для транспортних засобів шо не є комбайнами в модульній системі (напр. головний трактор NEXAT).
--     Стандартний rhm_Combine:onRegisterActionEvents викликається лише для засобів з spec_rhm_Combine.
--     Для NEXAT гравець керує трактором який цього не має. Ми вирішуємо це хуком
--     глобального Vehicle.onRegisterActionEvents: якщо засіб не має нашої спец, але IE в ієрархії з нею, ми все одно реєструємо RHM_OPEN_MENU.

local RHM_EXTERNAL_CONTROL_ACTIONS = {
    RHM_APPLY_AUTO_CALIB  = { type = "applyAuto" },
    RHM_ROTOR_INC         = { param = "rotor", delta = 5, labelKey = "rhm_ui_rotor_speed", fallback = "Rotor Speed" },
    RHM_ROTOR_DEC         = { param = "rotor", delta = -5, labelKey = "rhm_ui_rotor_speed", fallback = "Rotor Speed" },
    RHM_CONCAVE_INC       = { param = "feeder", delta = 5, labelKey = "rhm_ui_feeder_speed", fallback = "Concave Clearance" },
    RHM_CONCAVE_DEC       = { param = "feeder", delta = -5, labelKey = "rhm_ui_feeder_speed", fallback = "Concave Clearance" },
    RHM_FAN_INC           = { param = "fan", delta = 5, labelKey = "rhm_ui_fan_speed", fallback = "Fan Speed" },
    RHM_FAN_DEC           = { param = "fan", delta = -5, labelKey = "rhm_ui_fan_speed", fallback = "Fan Speed" },
    RHM_UPPER_SIEVE_INC   = { param = "upperSieve", delta = 5, labelKey = "rhm_ui_upper_sieve", fallback = "Upper Sieve" },
    RHM_UPPER_SIEVE_DEC   = { param = "upperSieve", delta = -5, labelKey = "rhm_ui_upper_sieve", fallback = "Upper Sieve" },
    RHM_LOWER_SIEVE_INC   = { param = "lowerSieve", delta = 5, labelKey = "rhm_ui_lower_sieve", fallback = "Lower Sieve" },
    RHM_LOWER_SIEVE_DEC   = { param = "lowerSieve", delta = -5, labelKey = "rhm_ui_lower_sieve", fallback = "Lower Sieve" },
    RHM_TARGET_LOAD_INC   = { param = "targetEngineLoad", delta = 2, min = 70, max = 100, labelKey = "rhm_target_load", fallback = "Target Engine Load" },
    RHM_TARGET_LOAD_DEC   = { param = "targetEngineLoad", delta = -2, min = 70, max = 100, labelKey = "rhm_target_load", fallback = "Target Engine Load" }
}

local RHM_EXTERNAL_CONTROL_ACTION_ORDER = {
    "RHM_APPLY_AUTO_CALIB",
    "RHM_ROTOR_INC", "RHM_ROTOR_DEC",
    "RHM_CONCAVE_INC", "RHM_CONCAVE_DEC",
    "RHM_FAN_INC", "RHM_FAN_DEC",
    "RHM_UPPER_SIEVE_INC", "RHM_UPPER_SIEVE_DEC",
    "RHM_LOWER_SIEVE_INC", "RHM_LOWER_SIEVE_DEC",
    "RHM_TARGET_LOAD_INC", "RHM_TARGET_LOAD_DEC"
}

---EN: Handles external keybind / button-box actions for combine calibration parameters.
---UA: Обробляє зовнішні дії (гарячі клавіші / панелі кнопок) для параметрів калібрування комбайна.
function rhm_Combine.handleExternalControlAction(vehicle, actionName, inputValue, callbackState, isAnalog)
    local cfg = RHM_EXTERNAL_CONTROL_ACTIONS[actionName]
    if not cfg then return end

    local combine = (vehicle and vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.isRhmCombine and vehicle)
        or (RHM_Api and RHM_Api.findCombine and RHM_Api.findCombine(vehicle))
    if not combine or not combine.spec_rhm_Combine then return end

    local spec = combine.spec_rhm_Combine
    local mem = spec.combineMemory
    if not mem then return end

    local function showBrief(msg)
        if g_currentMission and g_currentMission.showBlinkingWarning then
            g_currentMission:showBlinkingWarning(msg, 1500)
        end
    end

    if cfg.type == "applyAuto" then
        if (spec.packageLevel or 1) < 4 then
            showBrief("Opti-Harvest AI (Tier 4) required")
            return
        end
        mem:requestAutoSettings()
        return
    end

    local settings = mem.currentSettings
    if not settings then return end

    local curVal = settings[cfg.param]
    if curVal == nil and cfg.param == "feeder" then
        curVal = settings.concave
    end
    if curVal == nil then return end

    local minVal = cfg.min or 0
    local maxVal = cfg.max or 100
    local newVal = math.max(minVal, math.min(maxVal, math.floor(curVal + cfg.delta + 0.5)))

    if mem:updateSetting(cfg.param, newVal) then
        local label = (g_i18n and cfg.labelKey and g_i18n:hasText(cfg.labelKey))
            and g_i18n:getText(cfg.labelKey) or cfg.fallback
        showBrief(string.format("%s: %d%%", label, newVal))
    end
end

---EN: Registers external calibration control actions on the active vehicle (hidden from F1 help box).
---UA: Реєструє зовнішні дії керування калібруванням на активній техніці (приховано з вікна підказок F1).
function rhm_Combine.registerExternalControlActions(vehicle, actionEventsTable)
    if not vehicle or not actionEventsTable then return end
    for _, actionName in ipairs(RHM_EXTERNAL_CONTROL_ACTION_ORDER) do
        local inputAction = InputAction[actionName]
        if inputAction then
            local _, eventId = vehicle:addActionEvent(
                actionEventsTable, inputAction, vehicle,
                rhm_Combine.handleExternalControlAction,
                false, true, false, true, nil, nil, true, true
            )
            if eventId then
                g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_LOW)
                local l10nKey = "input_" .. actionName
                if g_i18n:hasText(l10nKey) then
                    g_inputBinding:setActionEventText(eventId, g_i18n:getText(l10nKey))
                end
                g_inputBinding:setActionEventTextVisibility(eventId, false)
            end
        end
    end
end

local function RHM_globalOnRegisterActionEvents(vehicle, _, isActiveForInputIgnoreSelection)
    -- Skip if this is already a combine with our spec (handled by rhm_Combine:onRegisterActionEvents)
    if not vehicle or vehicle.spec_rhm_Combine or not vehicle.isClient then
        return
    end

    local currentFrame = (g_currentMission and g_currentMission.frameIndex) or (g_currentMission and g_currentMission.time) or g_time or 1
    if vehicle._rhmActionEventsFrame == currentFrame then
        return
    end
    vehicle._rhmActionEventsFrame = currentFrame

    -- Clear existing action events table for non-combine vehicle first
    if vehicle._rhmActionEvents then
        vehicle:clearActionEventsTable(vehicle._rhmActionEvents)
    end

    local root = (vehicle.getRootVehicle and vehicle:getRootVehicle()) or vehicle.rootVehicle or vehicle
    local isEntered = (vehicle.getIsEntered and vehicle:getIsEntered())
        or (vehicle.spec_enterable and vehicle.spec_enterable.isEntered)
        or (root and root.getIsEntered and root:getIsEntered())
        or (root and root.spec_enterable and root.spec_enterable.isEntered)

    -- Only register if the player is actively in this vehicle (even if an automated driver is active)
    local canRegister = isActiveForInputIgnoreSelection
        or vehicle.isActiveForInputIgnoreSelectionIgnoreAI
        or isEntered

    if not canRegister then
        return
    end

    -- Check if there's a combine with our spec in the hierarchy
    local function hasCombineInHierarchy(v, visited)
        if not v or visited[v] then return false end
        visited[v] = true
        if v.spec_rhm_Combine and v.spec_rhm_Combine.isRhmCombine == true then return true end
        local r = (v.getRootVehicle and v:getRootVehicle()) or v.rootVehicle
        if r and hasCombineInHierarchy(r, visited) then return true end
        local a = (v.getAttacherVehicle and v:getAttacherVehicle()) or v.attacherVehicle
        if a and hasCombineInHierarchy(a, visited) then return true end
        if v.getAttachedImplements then
            for _, impl in ipairs(v:getAttachedImplements() or {}) do
                if impl.object and hasCombineInHierarchy(impl.object, visited) then return true end
            end
        end
        return false
    end

    local searchRoot = (vehicle.getRootVehicle and vehicle:getRootVehicle()) or vehicle.rootVehicle or vehicle
    local hasCombine = hasCombineInHierarchy(searchRoot, {})

    -- Register action events for this non-combine vehicle
    if not vehicle._rhmActionEvents then
        vehicle._rhmActionEvents = {}
    end

    if hasCombine then
        if InputAction.RHM_OPEN_MENU then
            local _, eventId = vehicle:addActionEvent(vehicle._rhmActionEvents, InputAction.RHM_OPEN_MENU, vehicle,
                function(self)
                    if g_realisticHarvestManager then
                        g_realisticHarvestManager:toggleMenu(self)
                    end
                end, false, true, false, true, nil, nil, true, true)
            if eventId then
                g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_HIGH)
                if g_i18n:hasText("input_RHM_OPEN_MENU") then
                    g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RHM_OPEN_MENU"))
                end
                g_inputBinding:setActionEventTextVisibility(eventId, true)
            end
            -- RHM_Debug.log("Combine", "RHM: [NEXAT] Registered RHM_OPEN_MENU for non-combine vehicle: " .. tostring(vehicle:getFullName()))
        end
        if InputAction.RHM_TOGGLE_HUD then
            local _, eventId = vehicle:addActionEvent(vehicle._rhmActionEvents, InputAction.RHM_TOGGLE_HUD, vehicle,
                function()
                    if g_realisticHarvestManager then
                        g_realisticHarvestManager:toggleHUD()
                    end
                end, false, true, false, true, nil, nil, true, true)
            if eventId then
                g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_HIGH)
                if g_i18n:hasText("input_RHM_TOGGLE_HUD") then
                    g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RHM_TOGGLE_HUD"))
                end
                g_inputBinding:setActionEventTextVisibility(eventId, true)
            end
        end
    end
    -- Harvest History & Fleet Telemetry Menu is globally accessible in ANY entered vehicle (tractor, car, truck, etc.)
    if InputAction.RHM_OPEN_HARVEST_MENU then
        local _, eventId = vehicle:addActionEvent(vehicle._rhmActionEvents, InputAction.RHM_OPEN_HARVEST_MENU, vehicle,
            function(self)
                if g_realisticHarvestManager then
                    g_realisticHarvestManager:showHarvestHistoryGUI(self)
                end
            end, false, true, false, true, nil, nil, true, true)
        if eventId then
            g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
            if g_i18n:hasText("input_RHM_OPEN_HARVEST_MENU") then
                g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RHM_OPEN_HARVEST_MENU"))
            end
            g_inputBinding:setActionEventTextVisibility(eventId, true)
        end
    end
    if hasCombine then
        if InputAction.RHM_TOGGLE_MOUSE_CURSOR then
            local _, eventId = vehicle:addActionEvent(vehicle._rhmActionEvents, InputAction.RHM_TOGGLE_MOUSE_CURSOR, vehicle,
                function(self)
                    if g_realisticHarvestManager then
                        g_realisticHarvestManager:toggleMouseCursor(self)
                    end
                end, false, true, false, true, nil, nil, true, true)
            if eventId then
                g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
                if g_i18n:hasText("input_RHM_TOGGLE_MOUSE_CURSOR") then
                    g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RHM_TOGGLE_MOUSE_CURSOR"))
                end
                g_inputBinding:setActionEventTextVisibility(eventId, true)
            end
        end
        rhm_Combine.registerExternalControlActions(vehicle, vehicle._rhmActionEvents)
    end

end

---EN: Applies global action event hooks to non-combine vehicles across Enterable, Drivable, and Vehicle classes.
---UA: Застосовує глобальні хуки реєстрації подій для транспорту без спеціалізації комбайна (Enterable, Drivable, Vehicle).
function rhm_Combine.applyGlobalVehicleHooks()
    if rhm_Combine._globalVehicleHooksApplied then
        return
    end

    local hookedAny = false

    -- 1. Hook Enterable specialization object from g_specializationManager (native to all enterable machinery in FS25)
    local enterableSpec = (g_specializationManager and g_specializationManager:getSpecializationObjectByName("enterable"))
        or _G.Enterable
    if enterableSpec and enterableSpec.onRegisterActionEvents then
        enterableSpec.onRegisterActionEvents = Utils.appendedFunction(
            enterableSpec.onRegisterActionEvents,
            RHM_globalOnRegisterActionEvents
        )
        rhm_log("RHM [Combine]: Global Enterable.onRegisterActionEvents hook applied.")
        hookedAny = true
    end
    if enterableSpec and enterableSpec.onLeaveVehicle then
        enterableSpec.onLeaveVehicle = Utils.appendedFunction(
            enterableSpec.onLeaveVehicle,
            function(vehicle)
                if not vehicle or not vehicle.isClient then return end
                if vehicle._rhmActionEvents then
                    vehicle:clearActionEventsTable(vehicle._rhmActionEvents)
                end
                if g_realisticHarvestManager then
                    if g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                        g_realisticHarvestManager.calibrationGUI:close()
                    end
                end
            end
        )
        rhm_log("RHM [Combine]: Global Enterable.onLeaveVehicle hook applied.")
        hookedAny = true
    end

    -- 2. Hook Drivable specialization object from g_specializationManager as reinforcement
    local drivableSpec = (g_specializationManager and g_specializationManager:getSpecializationObjectByName("drivable"))
        or _G.Drivable
    if drivableSpec and drivableSpec.onRegisterActionEvents then
        drivableSpec.onRegisterActionEvents = Utils.appendedFunction(
            drivableSpec.onRegisterActionEvents,
            RHM_globalOnRegisterActionEvents
        )
        rhm_log("RHM [Combine]: Global Drivable.onRegisterActionEvents hook applied.")
        hookedAny = true
    end
    if drivableSpec and drivableSpec.updateVehiclePhysics and not rhm_Combine._drivablePhysicsHooked then
        drivableSpec.updateVehiclePhysics = Utils.overwrittenFunction(
            drivableSpec.updateVehiclePhysics,
            function(vehicle, superFunc, axisForward, axisSide, doHandbrake, dt)
                if vehicle == nil or vehicle.spec_rhm_Combine ~= nil then
                    return superFunc(vehicle, axisForward, axisSide, doHandbrake, dt)
                end
                local attSpec = vehicle.spec_attacherJoints
                if attSpec == nil or attSpec.attachedImplements == nil or #attSpec.attachedImplements == 0 then
                    return superFunc(vehicle, axisForward, axisSide, doHandbrake, dt)
                end
                return rhm_Combine.updateVehiclePhysics(vehicle, superFunc, axisForward, axisSide, doHandbrake, dt)
            end
        )
        rhm_Combine._drivablePhysicsHooked = true
        rhm_log("RHM [Combine]: Global Drivable.updateVehiclePhysics hook applied for trailed/modular carriers.")
        hookedAny = true
    end

    -- 3. Hook Vehicle.registerActionEvents as context-wrapped fallback
    if Vehicle and Vehicle.registerActionEvents then
        Vehicle.registerActionEvents = Utils.appendedFunction(
            Vehicle.registerActionEvents,
            function(vehicle)
                if not vehicle or vehicle.spec_rhm_Combine or not vehicle.isClient then
                    return
                end
                local currentFrame = (g_currentMission and g_currentMission.frameIndex) or (g_currentMission and g_currentMission.time) or g_time or 1
                if vehicle._rhmActionEventsFrame == currentFrame then
                    return
                end
                local canRegister = (vehicle.getIsActiveForInput and vehicle:getIsActiveForInput(true))
                    or (vehicle.getIsEntered and vehicle:getIsEntered())
                    or (vehicle.spec_enterable and vehicle.spec_enterable.isEntered)
                if canRegister and g_inputBinding and InputAction and InputAction.RHM_OPEN_HARVEST_MENU then
                    local contextName = Vehicle.INPUT_CONTEXT_NAME or "VEHICLE"
                    g_inputBinding:beginActionEventsModification(contextName)
                    RHM_globalOnRegisterActionEvents(vehicle, true, true)
                    g_inputBinding:endActionEventsModification()
                end
            end
        )
        rhm_log("RHM [Combine]: Global Vehicle.registerActionEvents context-wrapped fallback hook applied.")
        hookedAny = true
    end

    if hookedAny then
        rhm_Combine._globalVehicleHooksApplied = true
    end
end

-- Try applying global hooks immediately at script load time
rhm_Combine.applyGlobalVehicleHooks()

---EN: Safely gets or lazy-initializes RHM_CombineMemory to guarantee it is never nil.
---UA: Безпечно повертає або ліниво ініціалізує RHM_CombineMemory для гарантії захисту від nil.
function rhm_Combine.getOrInitCombineMemory(vehicle)
    if not vehicle then return nil end
    local spec = vehicle.spec_rhm_Combine
    if not spec then return nil end
    if not spec.combineMemory and RHM_CombineMemory then
        local mType = spec.machineType or "grain"
        spec.combineMemory = RHM_CombineMemory.new(vehicle, mType)
        if spec.loadCalculator then
            spec.loadCalculator.combineMemory = spec.combineMemory
        end
    end
    return spec.combineMemory
end
-- EN: Detects threshing system type (grain, forage, root, specialty)
-- UA: Визначає тип молотильно-сепаруючої системи комбайна
function rhm_Combine.detectThreshingType(vehicle, machineType)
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

---EN: Returns true if a local player, MP player, or AI worker is currently occupying or operating this combine.
---UA: Повертає true, якщо локальний гравець, гравець у МП або ШІ-помічник зараз перебуває в комбайні чи керує ним.
function rhm_Combine.isCombineOccupiedOrActive(vehicle, carrier)
    if vehicle == nil then
        return false
    end
    if (vehicle.getIsEntered ~= nil and vehicle:getIsEntered())
        or (vehicle.spec_enterable ~= nil and vehicle.spec_enterable.isEntered == true)
        or (vehicle.getIsControlled ~= nil and vehicle:getIsControlled())
        or rhm_Combine.isAiWorkerActive(vehicle) then
        return true
    end
    local root = vehicle.rootVehicle
    if root ~= nil and root ~= vehicle then
        if (root.getIsEntered ~= nil and root:getIsEntered())
            or (root.spec_enterable ~= nil and root.spec_enterable.isEntered == true)
            or (root.getIsControlled ~= nil and root:getIsControlled())
            or rhm_Combine.isAiWorkerActive(root) then
            return true
        end
    end
    if carrier ~= nil and carrier ~= vehicle and carrier ~= root then
        if (carrier.getIsEntered ~= nil and carrier:getIsEntered())
            or (carrier.spec_enterable ~= nil and carrier.spec_enterable.isEntered == true)
            or (carrier.getIsControlled ~= nil and carrier:getIsControlled())
            or rhm_Combine.isAiWorkerActive(carrier) then
            return true
        end
    end
    return false
end

function rhm_Combine.hasBunkerCrop(vehicle)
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

function rhm_Combine.clearMoistureTelemetry(spec)
    if spec == nil then
        return
    end
    local d = spec.data
    if d ~= nil then
        d.moisture = 0
        d.strawWetnessPct = 0
        d.strawWetnessRatio = 0
        d.moistureTrend = 0
    end
    local calc = spec.loadCalculator
    if calc ~= nil then
        calc.currentMoisture = 0
        calc.currentStrawWetnessRatio = 0
    end
end

---EN: Synchronizes crop moisture thresholds (limit, minDry, dryLossRate, mode) without sampling terrain.
---    Used on savegame load and while parked with grain in the bunker so UI/grading use real crop limits.
---UA: Синхронізує пороги вологості культури (limit, minDry, dryLossRate, mode) без семплювання рельєфу.
function rhm_Combine.syncCropMoistureThresholds(vehicle, spec)
    if vehicle == nil or spec == nil then
        return
    end
    local cropName = nil
    local fillTypeIdx = nil
    if rhm_Combine.hasBunkerCrop(vehicle) and vehicle.getFillUnitFillType and vehicle.spec_combine and vehicle.spec_combine.fillUnitIndex then
        local ft = vehicle:getFillUnitFillType(vehicle.spec_combine.fillUnitIndex)
        if ft ~= nil and ft ~= FillType.UNKNOWN then
            fillTypeIdx = ft
            if g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex then
                cropName = g_fillTypeManager:getFillTypeNameByIndex(ft)
            end
        end
    end
    if (cropName == nil or cropName == "") and spec.combineMemory and spec.combineMemory.currentCrop then
        cropName = spec.combineMemory.currentCrop
    end
    if (cropName == nil or cropName == "") and spec.lastFillType and spec.lastFillType ~= FillType.UNKNOWN then
        fillTypeIdx = spec.lastFillType
        if g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex then
            cropName = g_fillTypeManager:getFillTypeNameByIndex(spec.lastFillType)
        end
    end
    if cropName == nil or cropName == "" then
        return
    end

    local machineType = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local prof = (mSys and mSys.resolveCropProfile) and mSys:resolveCropProfile(cropName, machineType, false) or nil
    local lim = (prof and prof.limit) or 14.5
    local minDry = (prof and prof.minDry) or 0.0
    local dryRate = (prof and prof.dryLossRate) or 0.0
    local mode = (prof and prof.mode) or ((machineType == "root") and "soil" or "grain")

    if RHM_MoistureAdapter and RHM_MoistureAdapter.getMoistureSourceMode and RHM_MoistureAdapter.getMoistureSourceMode() == 2
        and mode ~= "soil" and mode ~= "forage" then
        if RHM_MoistureAdapter.getCropMoistureLimit then
            local extLim = RHM_MoistureAdapter.getCropMoistureLimit(cropName, fillTypeIdx, machineType, false)
            if extLim ~= nil and extLim > 0 then
                lim = extLim
                if minDry > 0 and minDry >= (extLim - 1.5) then
                    minDry = (extLim >= 6.5) and math.max(0.0, extLim - 2.5) or 0.0
                end
            end
        end
    end

    local d = spec.data
    if d ~= nil then
        d.moistureLimit = lim
        d.moistureMinDry = minDry
        d.dryLossRate = dryRate
        d.moistureMode = mode
    end
    local calc = spec.loadCalculator
    if calc ~= nil then
        calc.currentMoistureLimit = lim
        calc.currentMoistureMinDry = minDry
        calc.currentDryLossRate = dryRate
        calc.currentMoistureMode = mode
    end
    spec._lastThresholdCrop = cropName
end

---EN: Refreshes 3-layer moisture & microclimate telemetry into spec.data and spec.loadCalculator (zero allocations).
---    When preservePrimary is true (MP clients), keeps server-replicated primary moisture while updating local microclimate layers.
---UA: Оновлює 3-шарову телеметрію вологості та мікроклімату в spec.data і spec.loadCalculator (нуль алокацій).
function rhm_Combine.refreshMoistureTelemetry(vehicle, spec, fillTypeOverride, preferFieldPosition, preservePrimary)
    if vehicle == nil or spec == nil then
        return
    end
    local isMoistureEnabled = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false)

    if not isMoistureEnabled then
        if spec.data and not preservePrimary then
            spec.data.moisture = 0
            spec.data.strawWetnessPct = 0
            spec.data.strawWetnessRatio = 0
            spec.data.soilMoisturePct = 0
            spec.data.soilWetnessRatio = 0
            spec.data.moistureTrend = 0
        end
        if spec.loadCalculator then
            spec.loadCalculator.currentMoisture = 0
            spec.loadCalculator.currentStrawWetnessRatio = 0
            spec.loadCalculator.currentSoilMoisturePct = 0
            spec.loadCalculator.currentSoilWetnessRatio = 0
        end
        return
    end

    if not (RHM_MoistureAdapter and RHM_MoistureAdapter.sampleVehicleMoistureInto) then
        return
    end

    local fillType = fillTypeOverride or spec.lastFillType
    if not fillType or fillType == FillType.UNKNOWN then
        if vehicle.getFillUnitFillType and vehicle.spec_combine and vehicle.spec_combine.fillUnitIndex then
            fillType = vehicle:getFillUnitFillType(vehicle.spec_combine.fillUnitIndex)
        end
    end
    if not fillType or fillType == FillType.UNKNOWN then
        fillType = (spec.combineMemory and spec.combineMemory.currentCrop) or FillType.UNKNOWN
    end

    spec._moistureSample = spec._moistureSample or {}
    local sample = RHM_MoistureAdapter.sampleVehicleMoistureInto(spec._moistureSample, vehicle, fillType, preferFieldPosition)
    if sample == nil then
        return
    end

    local d = spec.data
    if d ~= nil then
        if not preservePrimary and sample.primaryMoisturePct and sample.primaryMoisturePct > 0 then
            d.moisture = sample.primaryMoisturePct
        end
        d.moistureLimit = sample.moistureLimitPct or d.moistureLimit or 14.5
        d.moistureMinDry = sample.moistureMinDryPct or 0.0
        d.dryLossRate = sample.dryLossRate or 0.0
        d.drynessIndex = sample.drynessIndex or 0.0
        d.soilFrost = sample.soilFrost or 0.0
        d.ambientTempC = sample.ambientTempC or 18.0
        d.soilTypeIdx = sample.soilTypeIdx or 0
        d.moistureMode = sample.moistureMode or "grain"
        if preservePrimary and (d.moisture or 0) <= 0.1 then
            d.strawWetnessPct = 0
            d.strawWetnessRatio = 0
        else
            d.strawWetnessPct = sample.strawWetnessPct or 0
            d.strawWetnessRatio = sample.strawWetnessRatio or 0
        end
        d.soilMoisturePct = sample.soilMoisturePct or 18.0
        d.soilWetnessRatio = sample.soilWetnessRatio or 0
        d.soilState = sample.soilState or "optimal"
        d.moistureTrend = (preservePrimary and (d.moisture or 0) <= 0.1) and 0 or (sample.trendPerHour or 0)
        d.microTag = sample.microTag or "flat"
        d.moistureSource = sample.source or "rhm"
    end

    local calc = spec.loadCalculator
    if calc ~= nil then
        if not preservePrimary and sample.primaryMoisturePct and sample.primaryMoisturePct > 0 then
            calc.currentMoisture = sample.primaryMoisturePct
        elseif preservePrimary then
            calc.currentMoisture = (d and d.moisture) or 0
        end
        calc.currentMoistureLimit = sample.moistureLimitPct or calc.currentMoistureLimit or 14.5
        calc.currentMoistureMinDry = sample.moistureMinDryPct or 0.0
        calc.currentDryLossRate = sample.dryLossRate or 0.0
        calc.currentDrynessIndex = sample.drynessIndex or 0.0
        calc.currentSoilFrost = sample.soilFrost or 0.0
        calc.currentSoilTypeIdx = sample.soilTypeIdx or 0
        calc.currentMoistureMode = sample.moistureMode or "grain"
        if preservePrimary and (calc.currentMoisture or 0) <= 0.1 then
            calc.currentStrawWetnessRatio = 0
        else
            calc.currentStrawWetnessRatio = sample.strawWetnessRatio or 0
        end
        calc.currentSoilMoisturePct = sample.soilMoisturePct or 18.0
        calc.currentSoilWetnessRatio = sample.soilWetnessRatio or 0
        calc.currentSoilState = sample.soilState or "optimal"
        calc.currentMoistureSource = sample.source or "rhm"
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

-- EN: Called when the combine vehicle is loaded. Creates and wires up all subsystems:
--     RHM_LoadCalculator, machineType detection, RHM_CombineMemory, HUD data table, dirty flags,
--     and network throttling. Loads settings from XML if savegame exists.
-- UA: Викликається при завантаженні комбайна. Створює і підключає всі підсистеми:
--     RHM_LoadCalculator, визначення типу машини, RHM_CombineMemory, таблиця даних HUD, прапорці "dirty",
--     і тротлінг мережі. Завантажує налаштування з XML якщо існує збереження.
function rhm_Combine:onLoad(savegame)
    -- Створюємо spec для нашого моду
    -- НЕ хардкодимо назву моду: при перейменуванні папки/моду specName зміниться
    local modName = g_currentModName 
        or (g_realisticHarvestManager and g_realisticHarvestManager.modName)
        or "FS25_RealisticHarvesting"
    local specName = string.format("spec_%s.rhm_Combine", modName)

    self.spec_rhm_Combine = self[specName]
    local spec = self.spec_rhm_Combine

    if not spec then
        Logging.error("RHM: Failed to initialize spec for combine: %s (specName: %s)", 
            tostring(self:getFullName()), tostring(specName))
        return
    end

    local storeItem = g_storeManager:getItemByXMLFilename(self.configFileName)
    local storeCat = (storeItem and storeItem.categoryName) and storeItem.categoryName:lower() or ""
    local typeLow = (self.typeName and self.typeName:lower()) or ""
    local isCottonHarvester = (self.spec_cottonHarvester ~= nil)
        or (CottonHarvester ~= nil and SpecializationUtil.hasSpecialization(CottonHarvester, self.specializations))
        or (typeLow == "cottonharvester" or typeLow:find("cottonharvester", 1, true) ~= nil)
        or (self.xmlFile and self.xmlFile:hasProperty("vehicle.cottonHarvester"))
        or (storeCat == "cottonharvesters" or storeCat == "cottonvehicles")

    if not isCottonHarvester then
        if self.spec_baler ~= nil
            or self.spec_pelletizer ~= nil
            or self.spec_strawHarvestPelletizer ~= nil
            or self.spec_baleShredder ~= nil
            or (self.typeName and (self.typeName:lower():find("baler") or self.typeName:lower():find("pellet") or self.typeName:lower():find("premos") or
                self.typeName:lower():find("baleshredder") or self.typeName:lower():find("biobaler")))
            or (self.xmlFile and (self.xmlFile:hasProperty("vehicle.baler") or self.xmlFile:hasProperty("vehicle.pelletizer") or self.xmlFile:hasProperty("vehicle.baleShredder"))) then
            spec.isRhmCombine = false
            return
        end
    end

    spec.isRhmCombine = true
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

    -- Синхронізація дебаг-прапорця з основним менеджером — тепер просто rhm_log()
    rhm_log(string.format("RHM [Combine]: RHM: onLoad called for %s (has savegame: %s)", 
        tostring(self:getFullName()), tostring(savegame ~= nil)))

    -- Створюємо RHM_LoadCalculator з modDirectory
    local modDir = g_realisticHarvestManager and g_realisticHarvestManager.modDirectory or g_currentModDirectory

    if not RHM_LoadCalculator then
        Logging.error("RHM: RHM_LoadCalculator class is missing! Check script loading order.")
        return
    end

    spec.loadCalculator = RHM_LoadCalculator.new(modDir)

    if not spec.loadCalculator then
        Logging.error("RHM: Failed to create RHM_LoadCalculator for combine: %s", self:getFullName())
        return
    end

    -- EN: Calculate base throughput from engine horsepower (set before machine type detection).
    -- UA: Розраховуємо базову пропускну здатність з потужності двигуна (встановлюється до визначення типу машини).
    local basePerf = spec.loadCalculator:getBasePerformanceFromPower(self)
    spec.loadCalculator:setBasePerformance(basePerf)

    -- EN: Get the RHM Package level from the store configuration (1=Standard, 4=Opti-Harvest)
    -- UA: Отримуємо рівень RHM Пакету з конфігурації магазину (1=Standard, 4=Opti-Harvest)
    local pkgLevel = 1
    if self.configurations and self.configurations["rhmPackage"] then
        pkgLevel = tonumber(self.configurations["rhmPackage"]) or 1
    end
    spec.packageLevel = pkgLevel
    rhm_log(string.format("RHM [Combine]: RHM: Installed Package Level: %d", pkgLevel))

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
    spec.threshingType = rhm_Combine.detectThreshingType(self, machineType)
    rhm_log(string.format("RHM [Combine]: RHM: [OK] Machine type detected: %s | Threshing: %s (pipe=%s, cutter=%s, rainOK=%s, fruitPrep=%s)",
        machineType,
        tostring(spec.threshingType),
        tostring(self.spec_pipe ~= nil),
        tostring(self.spec_cutter ~= nil),
        tostring(sc and sc.allowThreshingDuringRain),
        tostring(self.spec_fruitPreparer ~= nil)))

    -- EN: Create the combine memory system for current settings. Link it to RHM_LoadCalculator
    --     so that setting adjustments affect the live load and loss calculations.
    -- UA: Створюємо систему пам'яті для поточних налаштувань. Підключаємо до RHM_LoadCalculator
    --     щоб регулювання налаштувань впливало на поточні розрахунки навантаження і втрат.
    if not RHM_CombineMemory then
        Logging.error("RHM: RHM_CombineMemory class is missing! Check script loading order.")
        return
    end

    spec.combineMemory = RHM_CombineMemory.new(self, machineType, spec.threshingType)
    if not spec.combineMemory then
        Logging.error("RHM: Failed to create RHM_CombineMemory for combine: %s", self:getFullName())
        return
    end

    if spec.loadCalculator then
        spec.loadCalculator.combineMemory = spec.combineMemory
        spec.loadCalculator.threshingType = spec.threshingType
    end
    rhm_log("RHM [Combine]: RHM: [OK] Combine RHMSettings System initialized")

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
        moistureSource = "rhm",-- EN: Active moisture data source (rhm / external) / UA: Джерело даних вологості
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
    spec.cloggingSystem = RHM_CloggingSystem and RHM_CloggingSystem.new() or nil
    spec.currentWeedRatio = 0

    -- Pre-allocated cab dashboard telemetry bridge (server + client, zero runtime allocations)
    spec._rhmDashboardBridge = {
        engineLoad = 0,
        loadMultiplier = 100.0,
        tonPerHour = 0,
        yield = 0,
        highMoisture = false
    }
    if self.spec_xpCombine == nil then
        self._rhmOwnsXpBridge = true
        self.spec_xpCombine = { mrCombineLimiter = spec._rhmDashboardBridge }
    end

    if RHM_DashboardBridge and RHM_DashboardBridge.VALUE_SPECS then
        for _, entry in ipairs(RHM_DashboardBridge.VALUE_SPECS) do
            spec[entry.field] = entry.default
        end
    end

    -- Лічильник для збереження площі з addCutterArea
    spec.lastArea = 0
    spec.lastLiters = 0     -- Clean liters added to bunker / Чисті літри додані до бункера
    spec.lastRawLiters = 0  -- Raw intake liters from crop field / Валові літри з поля
    spec.currentLossRatio = 0.0 -- Active physical loss scaling ratio (0.00 - 0.50)
    spec._pendingLostLiters = 0 -- Accumulated discarded grain liters for tracker
    spec._rhmTimeSinceLastHarvest = 999 -- Initialized high so empty combine reports zero flow loss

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

    -- TEST: Прапорець для показу тестового повідомлення
    spec.testMessageShown = false

    -- AUDIO: Звуки перевантаження та навантаження молотарки (клієнт)
    spec.samples = {}
    spec._rhmAlarmTimer = 1500

    if self.isClient then
        local modDir = (g_realisticHarvestManager and g_realisticHarvestManager.modDirectory)
                    or (g_currentModDirectory)
                    or ""
        local soundXmlPath = modDir .. "sounds/rhm_sounds.xml"
        local xmlSoundFile = loadXMLFile("rhmSounds", soundXmlPath)
        if xmlSoundFile ~= nil and xmlSoundFile ~= 0 then
            local soundManager = g_soundManager
            local audioGroup = AudioGroup.VEHICLE

            -- 1. Overload alarm buzzer (audible in both 1st and 3rd person)
            if soundManager.loadSample2DFromXML then
                spec.samples.overloadAlarm = soundManager:loadSample2DFromXML(xmlSoundFile, "sounds", "overloadAlarm", modDir, 1, audioGroup)
            end
            if spec.samples.overloadAlarm == nil then
                local components = self.components or { { node = self.rootNode } }
                spec.samples.overloadAlarm = soundManager:loadSampleFromXML(xmlSoundFile, "sounds", "overloadAlarm", modDir, components, 1, AudioGroup.VEHICLE, self.i3dMappings, self)
            end

            -- 2. Clogging & clearing sound effects (loaded as 2D samples like overloadAlarm so cab/exterior attenuation never mutes them)
            local components = self.components or { { node = self.rootNode } }
            local clogSampleNames = { "clogStrain", "slipClutch", "clogJam", "feederReverse", "manualClear" }
            for _, sName in ipairs(clogSampleNames) do
                local sLoops = (sName == "clogJam") and 1 or 0
                local loadedSample = nil
                if soundManager.loadSample2DFromXML then
                    loadedSample = soundManager:loadSample2DFromXML(xmlSoundFile, "sounds", sName, modDir, sLoops, audioGroup)
                end
                if loadedSample == nil and soundManager.loadSampleFromXML then
                    loadedSample = soundManager:loadSampleFromXML(xmlSoundFile, "sounds", sName, modDir, components, sLoops, AudioGroup.VEHICLE, self.i3dMappings, self)
                end
                spec.samples[sName] = loadedSample
            end

            delete(xmlSoundFile)

            if spec.samples.overloadAlarm == nil then
                Logging.warning("RHM [Sounds]: Failed to load overload alarm audio sample for %s from %s",
                    tostring(self:getFullName()), tostring(soundXmlPath))
            elseif RHM_Debug and RHM_Debug.enabled then
                Logging.info("RHM [Sounds]: Initialized for %s (alarm=true, group=%s)",
                    tostring(self:getFullName()), tostring(audioGroup))
            end
        else
            Logging.warning("RHM [Sounds]: Could not open sound XML at: %s", tostring(soundXmlPath))
        end
    end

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
function rhm_Combine:onPostLoad(savegame)
    if savegame ~= nil and not self._rhmSettingsLoadedFromSavegame then
        self:loadFromSavegame(savegame)
    end
    -- Link persistent trip odometer if already loaded in harvest tracker
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    if tracker then
        local farmId = (self.getOwnerFarmId and self:getOwnerFarmId()) or 1
        local farm = tracker.farms and tracker.farms[farmId]
        local machineKey = (RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey and RHM_HarvestTracker.getMachineKey(self)) or self.configFileName or "Harvester"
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
                self.spec_rhm_Combine.trip = mTrip
            elseif self.spec_rhm_Combine.trip then
                farm.combineTrips[machineKey] = self.spec_rhm_Combine.trip
            end
        elseif farm and self.spec_rhm_Combine.trip then
            farm.combineTrips = farm.combineTrips or {}
            farm.combineTrips[machineKey] = self.spec_rhm_Combine.trip
        end
    end

    if self.spec_rhm_Combine ~= nil then
        rhm_Combine.syncDashboardBridge(self, self.spec_rhm_Combine, true)
    end
end

---EN: Override for addFillUnitFillLevel — scales incoming yield directly at bunker entry and tracks harvested liters.
---    Physical losses (speed overload, improper calibration, moisture, slope) are subtracted on intake,
---    ensuring the grain tank fills cleanly to 100% capacity without post-tick negative deductions or packet jitter.
---UA: Перевизначення addFillUnitFillLevel — масштабує надходження врожаю на вході в бункер та відстежує літри.
---    Фізичні втрати (перевантаження, неточні налаштування, вологість, схил) віднімаються одразу при надходженні,
---    гарантуючи чисте наповнення бункера рівно до 100% без віднімання часток літра постфактум та мережевого тремтіння.
function rhm_Combine:addFillUnitFillLevel(superFunc, farmId, fillUnitIndex, fillLevelDelta, fillTypeIndex, toolType, fillPositionData, ...)
    local spec = self.spec_rhm_Combine
    local rawDelta = fillLevelDelta
    local lostDelta = 0
    local prevFill = 0
    if spec and fillUnitIndex and self.getFillUnitFillLevel then
        prevFill = math.max(0, self:getFillUnitFillLevel(fillUnitIndex) or 0)
    end

    local cSpec = self.spec_combine
    local isDelayedCombineDelivery = false
    if cSpec ~= nil and (cSpec.loadingDelay or 0) > 0
        and fillUnitIndex == cSpec.fillUnitIndex
        and toolType == ToolType.UNDEFINED
        and cSpec.lastCuttersAreaTime ~= nil
        and g_currentMission ~= nil then
        local delayWindow = math.max(cSpec.loadingDelay or 0, cSpec.unloadingDelay or 0) + 4000
        if (g_currentMission.time - cSpec.lastCuttersAreaTime) <= delayWindow then
            isDelayedCombineDelivery = true
        end
    end

    if spec and self.isServer and fillLevelDelta and type(fillLevelDelta) == "number" and fillLevelDelta > 0 then
        local isGrapeOrOlive = (spec.machineType == "grape" or spec.machineType == "olive"
            or (spec.combineMemory and (spec.combineMemory.machineType == "grape" or spec.combineMemory.machineType == "olive")))
        local isHarvestingActive = spec._isInsideAddCutterArea
            or isDelayedCombineDelivery
            or (spec.lastRawArea and spec.lastRawArea > 0)
            or (isGrapeOrOlive and self:getIsTurnedOn())

        if isHarvestingActive then
            local isMassiveTransfer = (fillLevelDelta > 500 and spec.combineMemory and spec.combineMemory.machineType == "cotton")
            local isForage = (spec.combineMemory and spec.combineMemory.machineType == "forage")

            local isLossEnabled = true
            if isMassiveTransfer or isForage then
                isLossEnabled = false
            elseif g_realisticHarvestManager and g_realisticHarvestManager.settings then
                if not g_realisticHarvestManager.settings.enableCropLoss or g_realisticHarvestManager.settings.difficultyLoss == 1 then
                    isLossEnabled = false
                end
            end

            if isLossEnabled then
                local lossRatio = spec.currentLossRatio or 0.0
                if lossRatio > 0.0001 then
                    lossRatio = math.min(0.50, lossRatio)
                    local cleanDelta = rawDelta * (1.0 - lossRatio)
                    lostDelta = rawDelta - cleanDelta
                    fillLevelDelta = cleanDelta
                    spec._pendingLostLiters = (spec._pendingLostLiters or 0) + lostDelta
                end
            end
        end
    end

    local r1, r2, r3, r4, r5, r6 = superFunc(self, farmId, fillUnitIndex, fillLevelDelta, fillTypeIndex, toolType, fillPositionData, ...)
    local actualAdded = r1 -- Base game returns actual delta as first arg

    local cSpecHopper = self.spec_combine
    local isHopperFU = (cSpecHopper == nil or cSpecHopper.fillUnitIndex == nil or fillUnitIndex == cSpecHopper.fillUnitIndex)
    if isHopperFU and rhm_Combine.isNonCropUtilityFillType(fillTypeIndex) then
        isHopperFU = false
    end

    if spec and isHopperFU and actualAdded and type(actualAdded) == "number" and actualAdded > 0 then
        local isGrapeOrOlive = (spec.machineType == "grape" or spec.machineType == "olive"
            or (spec.combineMemory and (spec.combineMemory.machineType == "grape" or spec.combineMemory.machineType == "olive")))
        local isHarvestingActive = spec._isInsideAddCutterArea
            or isDelayedCombineDelivery
            or (spec.lastRawArea and spec.lastRawArea > 0)
            or (isGrapeOrOlive and self:getIsTurnedOn())
        if isHarvestingActive then
            local isMassiveTransfer = (actualAdded > 500 and spec.combineMemory and spec.combineMemory.machineType == "cotton")
            if not isMassiveTransfer then
                spec.lastLiters = (spec.lastLiters or 0) + actualAdded
                spec.lastRawLiters = (spec.lastRawLiters or 0) + (actualAdded + lostDelta)

                if fillTypeIndex and fillTypeIndex ~= FillType.UNKNOWN then
                     spec.lastFillType = fillTypeIndex
                end
                if fillUnitIndex then
                    spec.lastFillUnitIndex = fillUnitIndex
                end
                local curM = spec.data and spec.data.moisture
                local curMode = spec.data and spec.data.moistureMode
                if curMode ~= "soil" and type(curM) == "number" and curM > 0 then
                    if spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0 and prevFill > 0.1 then
                        spec.tankMoisturePct = ((prevFill * spec.tankMoisturePct) + (actualAdded * curM)) / (prevFill + actualAdded)
                    else
                        spec.tankMoisturePct = curM
                    end
                end
                local lcQ = spec.loadCalculator
                local qmEnabled = (g_realisticHarvestManager == nil or g_realisticHarvestManager.settings == nil
                    or (g_realisticHarvestManager.settings.grainQualityMode or 3) > 1)
                local resolvedQMType = (RHM_GrainQualityManager and RHM_GrainQualityManager.resolveQualityMachineType and fillTypeIndex)
                    and RHM_GrainQualityManager.resolveQualityMachineType(fillTypeIndex) or nil
                if qmEnabled and resolvedQMType ~= nil then
                    if (not lcQ or not lcQ.hasQualitySupport) and spec.combineMemory and spec.combineMemory.currentCrop then
                        spec.combineMemory:checkSettingsForCrop(spec.combineMemory.currentCrop)
                    end
                    local curImp = (lcQ and lcQ.hasQualitySupport and lcQ.impurityPct)
                        or (spec.combineMemory and spec.combineMemory.hasQualitySupport and spec.combineMemory.instantImpurityPct)
                        or (spec.tankImpurityPct) or 2.5
                    local curCrk = (lcQ and lcQ.hasQualitySupport and lcQ.crackedPct)
                        or (spec.combineMemory and spec.combineMemory.hasQualitySupport and spec.combineMemory.instantCrackedPct)
                        or (spec.tankCrackedPct) or 2.8
                    if spec.tankImpurityPct ~= nil and prevFill > 0.1 then
                        spec.tankImpurityPct = ((prevFill * spec.tankImpurityPct) + (actualAdded * curImp)) / (prevFill + actualAdded)
                        spec.tankCrackedPct = ((prevFill * (spec.tankCrackedPct or curCrk)) + (actualAdded * curCrk)) / (prevFill + actualAdded)
                    else
                        spec.tankImpurityPct = curImp
                        spec.tankCrackedPct = curCrk
                    end
                    local isCont = (spec.trip and spec.trip.isContract == true) and 1.0 or 0.0
                    if spec.tankContractRatio ~= nil and prevFill > 0.1 then
                        spec.tankContractRatio = ((prevFill * spec.tankContractRatio) + (actualAdded * isCont)) / (prevFill + actualAdded)
                    else
                        spec.tankContractRatio = isCont
                    end
                end
            end
        end
    elseif spec and isHopperFU and actualAdded and type(actualAdded) == "number" and actualAdded < 0 then
        if fillUnitIndex and self.getFillUnitFillLevel then
            local rem = self:getFillUnitFillLevel(fillUnitIndex) or 0
            if rem <= 1.0 then
                spec.tankMoisturePct = nil
                spec.tankImpurityPct = nil
                spec.tankCrackedPct = nil
                spec.tankContractRatio = nil
                spec._rhmDormantIdle = false
                if rhm_Combine and rhm_Combine.raiseDataDirty then
                    rhm_Combine.raiseDataDirty(self)
                end
            end
        end
    end

    return r1, r2, r3, r4, r5, r6
end

---EN: Transfers weighted-average grain tank moisture onto target trailers during unloading.
---UA: Передає зважену середню вологість зерна з бункера на причіп під час вивантаження.
function rhm_Combine:dischargeToObject(superFunc, dischargeNode, emptyLiters, object, targetFillUnitIndex)
    local spec = self.spec_rhm_Combine
    local prevTargetFill = 0
    if object ~= nil and targetFillUnitIndex ~= nil and object.getFillUnitFillLevel ~= nil then
        prevTargetFill = math.max(0, object:getFillUnitFillLevel(targetFillUnitIndex) or 0)
    end

    local srcMoisture = nil
    local mMode = spec ~= nil and spec.data ~= nil and spec.data.moistureMode or "grain"
    if spec ~= nil and mMode ~= "soil" then
        if spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0 then
            srcMoisture = spec.tankMoisturePct
        elseif spec.data ~= nil and spec.data.moisture ~= nil and spec.data.moisture > 0 then
            srcMoisture = spec.data.moisture
        end
    end

    local dischargedLiters = superFunc(self, dischargeNode, emptyLiters, object, targetFillUnitIndex)
    local transferred = math.abs(dischargedLiters or 0)

    if self.isServer and object ~= nil and type(object.isa) == "function" and Vehicle ~= nil and object:isa(Vehicle)
        and transferred > 0.01 and srcMoisture ~= nil and srcMoisture > 0 then
        local ms = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
        local oldM = object.rhmStoredMoisturePct
        if (oldM == nil or oldM <= 0) and ms ~= nil and ms.getContainerMoisture ~= nil and object.uniqueId ~= nil then
            oldM = ms:getContainerMoisture(object.uniqueId)
        end
        local newM = srcMoisture
        if oldM ~= nil and oldM > 0 and prevTargetFill > 1.0 then
            newM = ((prevTargetFill * oldM) + (transferred * srcMoisture)) / (prevTargetFill + transferred)
        end
        object.rhmStoredMoisturePct = newM
        object.rhmStoredMoistureFillUnit = targetFillUnitIndex

        local targetFt = spec.lastFillType or 0
        if targetFillUnitIndex ~= nil and object.getFillUnitFillType ~= nil then
            local ft = object:getFillUnitFillType(targetFillUnitIndex)
            if ft ~= nil and ft ~= FillType.UNKNOWN and ft > 0 then
                targetFt = ft
            end
        end

        if ms ~= nil and ms.setContainerMoisture ~= nil and type(object.uniqueId) == "string" and object.uniqueId ~= "" then
            local now = (g_currentMission and g_currentMission.time) or g_time or 0
            local lastSyncVal = object._rhmLastMoistSyncVal
            local lastSyncTime = object._rhmLastMoistSyncTime or 0
            local shouldBroadcast = (g_server ~= nil) and (
                lastSyncVal == nil
                or math.abs(newM - lastSyncVal) >= 0.25
                or (now - lastSyncTime) >= 1500
            )
            ms:setContainerMoisture(object.uniqueId, newM, targetFt, shouldBroadcast, object)
            if shouldBroadcast then
                object._rhmLastMoistSyncVal = newM
                object._rhmLastMoistSyncTime = now
            end
        end
    end

    return dischargedLiters
end

-- EN: Windrow pickup vs direct rotary/forage cutter — FS often reports GRASS_WINDROW fruit/fill even when
--     using a direct-cut header, which broke load factors (windrow is tuned separately from standing grass).
-- UA: Підбирач валка vs прямий рез — гра може давати GRASS_WINDROW і для стоячої трави.
function rhm_Combine.getForageFeedMode(vehicle)
    if not vehicle or not vehicle.getAttachedImplements then
        return "unknown"
    end
    local hasPickup = false
    local hasForageCutter = false
    for _, implement in pairs(vehicle:getAttachedImplements()) do
        local o = implement.object
        if o then
            local storeItem = g_storeManager:getItemByXMLFilename(o.configFileName)
            local cat = (storeItem and storeItem.categoryName and storeItem.categoryName:lower()) or ""
            if o.spec_forageHarvesterCutter ~= nil or o.spec_forageCutter ~= nil or cat == "forageharvestercutters" then
                hasForageCutter = true
            end
            if o.spec_pickup ~= nil or cat == "pickups" or cat == "slasher" then
                local isVegetableHarvester = false
                if cat == "vegetableharvesters" or cat == "vegetablevehicles"
                    or cat == "onionharvesters" or cat == "rootcropharvesters" then
                    isVegetableHarvester = true
                end
                if not isVegetableHarvester and o.spec_fillUnit then
                    for _, fillUnit in ipairs(o.spec_fillUnit.fillUnits or {}) do
                        if fillUnit.supportedFillTypes then
                            for fillTypeIndex, _ in pairs(fillUnit.supportedFillTypes) do
                                local ft = g_fillTypeManager and g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
                                if ft and ft.name then
                                    local ftName = string.upper(ft.name)
                                    if ftName == "ONION" or ftName == "ONION_DIRTY" or ftName == "CARROT" or ftName == "BEETROOT"
                                        or ftName == "PARSNIP" or ftName == "POTATO" then
                                        isVegetableHarvester = true
                                        break
                                    end
                                end
                            end
                        end
                        if isVegetableHarvester then break end
                    end
                end
                if not isVegetableHarvester then
                    local xml = string.lower(o.configFileName or "")
                    if xml:find("onion") or xml:find("carrot") or xml:find("beetroot") or xml:find("parsnip")
                        or xml:find("ur_") or xml:find("umr_") or xml:find("keiler") then
                        isVegetableHarvester = true
                    end
                end
                if not isVegetableHarvester then
                    hasPickup = true
                end
            end
        end
    end
    if hasPickup then
        return "pickup"
    end
    if hasForageCutter then
        return "direct"
    end
    -- EN: Some mod/vanilla headers only expose spec_cutter (no spec_forageHarvesterCutter).
    if vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.combineMemory
        and vehicle.spec_rhm_Combine.combineMemory.machineType == "forage" then
        for _, implement in pairs(vehicle:getAttachedImplements()) do
            local o = implement.object
            if o and o.spec_cutter and not o.spec_pickup then
                return "direct"
            end
        end
    end
    return "unknown"
end

-- EN: Override for addCutterArea — intercepts the raw (pixel-count) cutting area per tick.
--     Converts pixels to square meters using g_currentMission:getFruitPixelsToSqm().
--     Also captures fallback liters from the return value for forage harvesters without hoppers.
-- UA: Перевизначення addCutterArea — перехоплює сиру (піксельну) площу зрізу за тік.
--     Перетворює пікселі в квадратні метри з допомогою g_currentMission:getFruitPixelsToSqm().
--     Також зберігає запасні літри з поверненого значення для форажних комбайнів без бункера.
function rhm_Combine:addCutterArea(superFunc, ...)
    local area, _, inputFruitType, outputFillType = ...

    local spec = self.spec_rhm_Combine
    if spec then
        spec._isInsideAddCutterArea = true
    end
    local r1, r2, r3, r4, r5, r6, r7, r8, r9, r10 = superFunc(self, ...)
    if spec then
        spec._isInsideAddCutterArea = false
    end
    local retLiters = r1

    if not spec or not spec.loadCalculator then
        return r1, r2, r3, r4, r5, r6, r7, r8, r9, r10
    end

    -- EN: lastMultiplier kept for compatibility with older logic paths.
    -- UA: lastMultiplier збережено для сумісності зі старими логічними шляхами.
    local multiplier = 1.0

    -- EN: Convert 'area' (pixel-count) to real square metres using the mission's pixel-to-sqm ratio.
    --     Calculates physical cut area independently of environmental display scaling.
    -- UA: Конвертуємо 'area' (кількість пікселів) у реальні квадратні метри використовуючи коефіцієнт місії.
    --     Розраховує фізичну площу зрізу незалежно від масштабування інтерфейсу карти.
    -- EN: Pixel→m² factor is constant per mission; avoid calling native every harvest slice.
    -- UA: Коефіцієнт піксель→м² сталий для місії; не тягнемо натив на кожен зріз.
    local sqmMultiplier = 1.0
    local mission = g_currentMission
    if mission and type(mission.getFruitPixelsToSqm) == "function" then
        local cached = mission._rhmFruitPixelsToSqm
        if cached == nil then
            cached = mission:getFruitPixelsToSqm()
            mission._rhmFruitPixelsToSqm = cached
        end
        sqmMultiplier = cached or 1.0
    end

    local areaForYield = area * sqmMultiplier

    -- EN: Accumulate area for RHM_LoadCalculator and yield monitor separately.
    -- UA: Накопичуємо площу окремо для RHM_LoadCalculator і монітора врожайності.
    spec.lastArea = (spec.lastArea or 0) + (areaForYield * multiplier)
    spec.lastRawArea = (spec.lastRawArea or 0) + areaForYield
    spec.lastMultiplier = multiplier

    -- EN: Save fallback liters from the return value for forage harvesters without hoppers.
    --     If there's a hopper, addFillUnitFillLevel will capture precise liters instead.
    -- UA: Зберігаємо запасні літри з поверненого значення для форажних комбайнів без бункера.
    --     Якщо бункер є, addFillUnitFillLevel перехопить точні літри натомість.
    if (retLiters or 0) > 0 then
        spec._fallbackLiters = (spec._fallbackLiters or 0) + retLiters
    end

    -- EN: Store crop type and handle change
    -- UA: Зберігаємо тип культури та обробляємо зміну
    if outputFillType and outputFillType ~= FillType.UNKNOWN then
        spec.lastFillType = outputFillType

        -- === YIELD CALCULATION REMOVED ===
        -- Reason: Calculating yield per-slice (addCutterArea) is statistically wrong because
        -- it treats small slices (partial overlap) equally to large slices in the moving average buffer.
        -- We now rely on 'onUpdateTick' which aggregates Total Mass / Total Area for the frame,
        -- providing a mathematically correct weighted average.

        -- if (retLiters or 0) > 0 and areaForYield > 0.001 then
        --    ...
        -- end

        -- EN: Detect forage harvester feed mode (pickup vs direct cutter)
        -- UA: Визначаємо режим подачі форажного комбайна (підбирач чи прямий різ)
        local feedMode = rhm_Combine.getForageFeedMode(self)
        local isPickup = (feedMode == "pickup")

        -- EN: Determine crop name from RHM_CombineSettingsDatabase — full table including
        --     grain, roots (POTATO/ONION/CARROT), vegetables (SPINACH/GREENBEAN), and forage outputs.
        --     If harvesting windrows/straw or using a pickup header, never let ground fruit (e.g. underlying alfalfa)
        --     override the actual material collected.
        -- UA: Визначаємо назву культури через RHM_CombineSettingsDatabase.
        --     Якщо підбираємо валки/солому або жатка є підбирачем, ґрунтова культура під валком
        --     (напр. люцерна чи бур'ян) ніколи не повинна підміняти реальну зібрану солому.
        local effectiveInputFruitType = inputFruitType
        if isPickup or (outputFillType and (outputFillType == FillType.STRAW or outputFillType == FillType.GRASS_WINDROW or outputFillType == FillType.DRYGRASS_WINDROW)) then
            effectiveInputFruitType = nil
        end

        local cropName = RHM_CombineSettingsDatabase:getCropNameFromFillType(outputFillType, effectiveInputFruitType)

        -- EN: Forage harvester guard: Forage harvesters chop biomass and NEVER harvest grain MAIZE or grain CORN.
        -- UA: Захист для силосозбиральних комбайнів: вони рубають біомасу і НІКОЛИ не збирають зернову кукурудзу (MAIZE/CORN).
        local machineType = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
        if machineType == "forage" and (cropName == "MAIZE" or cropName == "CORN") then
            cropName = "MAIZE_FORAGE"
        end

        -- EN: CHAFF and SILAGE map to MAIZE_FORAGE in the DB — correct for corn silage but WRONG for
        --     direct grass/meadow silage (same output fill types in FS). That used factor ~0.30 and felt like
        --     unlimited speed (~15 km/h). Disambiguate using the combine's INPUT fruit from the cutter.
        -- UA: CHAFF/SILAGE у БД → MAIZE_FORAGE (кукурудза), але пряме косіння трави теж дає CHAFF — інакше фактор 0.3 і «літак».
        if cropName == "MAIZE_FORAGE" and effectiveInputFruitType and effectiveInputFruitType ~= FillType.UNKNOWN and effectiveInputFruitType ~= 0 then
            local inName = nil
            if g_fruitTypeManager then
                local fDesc = g_fruitTypeManager:getFruitTypeByIndex(effectiveInputFruitType)
                if fDesc and fDesc.name then
                    inName = string.upper(fDesc.name)
                end
            end
            if inName then
                if inName == "DRYGRASS" then
                    cropName = "DRYGRASS"
                elseif inName:find("WINDROW") then
                    if inName:find("DRY") then
                        cropName = "DRYGRASS_WINDROW"
                    else
                        cropName = "GRASS_WINDROW"
                    end
                elseif inName == "GRASS" or inName == "MEADOW" or inName == "TALLGRASS" or inName == "ALFALFA" or inName == "CLOVER" then
                    cropName = "GRASS"
                end
            else
                local alt = RHM_CombineSettingsDatabase:getCropNameFromFillType(effectiveInputFruitType)
                if alt == "GRASS" or alt == "DRYGRASS" or alt == "GRASS_WINDROW" or alt == "DRYGRASS_WINDROW" then
                    cropName = alt
                end
            end
        end

        -- EN: Fallback for forage harvesters: they output CHAFF but inputFruitType=MAIZE.
        --     getCropNameFromFillType(CHAFF) returns "MAIZE_FORAGE" usually, but try effectiveInputFruitType if not.
        -- UA: Резервний варіант для форажних комбайнів: вони виводять CHAFF але inputFruitType=MAIZE.
        --     getCropNameFromFillType(CHAFF) зазвичай повертає "MAIZE_FORAGE", але спробуємо effectiveInputFruitType якщо ні.
        if not cropName and effectiveInputFruitType and effectiveInputFruitType ~= FillType.UNKNOWN then
            cropName = RHM_CombineSettingsDatabase:getCropNameFromFillType(effectiveInputFruitType)
        end

        -- EN: Forage harvester feed mode disambiguation.
        --     FS25 reports outputFillType=GRASS_WINDROW for BOTH direct-cut grass AND pickup windrows.
        --     The key difference: direct-cut always has inputFruitType (e.g. GRASS), pickups have inputFruitType=nil.
        --     getForageFeedMode() can fail when pickup lacks spec_pickup, so we use inputFruitType as primary signal.
        -- UA: Визначення режиму подачі форажного комбайна.
        --     FS25 дає outputFillType=GRASS_WINDROW і для прямого різу трави, і для підбору валків.
        --     Ключова різниця: прямий різ завжди має inputFruitType (напр. GRASS), підбирач має inputFruitType=nil.
        --     getForageFeedMode() може помилитись коли підбирач не має spec_pickup, тому inputFruitType — головний сигнал.
        if cropName and spec.combineMemory and spec.combineMemory.machineType == "forage" then
            if cropName == "MAIZE" or cropName == "CORN" then
                cropName = "MAIZE_FORAGE"
            end
            local isPickupMode = isPickup or (effectiveInputFruitType == nil or effectiveInputFruitType == 0)

            if not isPickupMode then
                -- EN: Direct cut: force WINDROW → standing crop name so the heavier factor applies.
                --     FS25 often tags output as GRASS_WINDROW even for standing grass.
                -- UA: Прямий різ: примусово WINDROW → стояча культура для важчого коефіцієнта.
                if cropName == "GRASS_WINDROW" then
                    cropName = "GRASS"
                elseif cropName == "DRYGRASS_WINDROW" then
                    cropName = "DRYGRASS"
                end
            end
            -- EN: Pickup mode: cropName from getCropNameFromFillType(GRASS_WINDROW) is already correct
            --     ("GRASS_WINDROW" with factor 0.380, or "STRAW_WINDROW"). Do NOT override it.
            -- UA: Підбирач: cropName з getCropNameFromFillType вже правильний. НЕ перезаписуємо.
        end

        -- EN: HOPPER GROUND TRUTH:
        --     In FS25, a combine hopper can only hold ONE fill type at a time.
        --     If the hopper already contains grain (e.g. > 50 L of Sorghum), that is the authoritative
        --     crop being harvested. A momentary brush of a wide header against weeds or an adjacent field
        --     (e.g. brushing Field 28 Flax while harvesting Field 26 Sorghum) must NEVER override the active crop.
        --     Forage harvesters have no grain hopper (spec_combine.fillUnitIndex == nil), so never fall back to unit 1 (diesel tank).
        -- UA: БЕЗУМОВНА ІСТИНА БУНКЕРА:
        --     У FS25 бункер комбайна може містити лише один тип врожаю.
        --     Якщо в бункері вже є зерно (> 50 л), це авторитетна культура збирання.
        --     Випадковий дотик краю широкої жатки до бур'янів чи сусіднього поля
        --     НІКОЛИ не повинен підміняти активну культуру.
        local fillUnitIndex = (self.spec_combine and self.spec_combine.fillUnitIndex) or nil
        local tankFillType = nil
        local tankFillLevel = 0
        if fillUnitIndex ~= nil and machineType ~= "forage" then
            tankFillType = self:getFillUnitFillType(fillUnitIndex)
            tankFillLevel = self:getFillUnitFillLevel(fillUnitIndex) or 0
            if (tankFillType == nil or tankFillType == FillType.UNKNOWN) and self.getFillUnitLastValidFillType then
                tankFillType = self:getFillUnitLastValidFillType(fillUnitIndex)
            end
            if tankFillType ~= nil and rhm_Combine.isNonCropUtilityFillType(tankFillType) then
                tankFillType = nil
                tankFillLevel = 0
            end
        end

        local tankCropName = nil
        if tankFillLevel > 50 and tankFillType and tankFillType ~= FillType.UNKNOWN then
            tankCropName = RHM_CombineSettingsDatabase:getCropNameFromFillType(tankFillType)
            if machineType == "forage" and (tankCropName == "MAIZE" or tankCropName == "CORN") then
                tankCropName = "MAIZE_FORAGE"
            end
        end

        if tankCropName then
            cropName = tankCropName
        end

        if cropName then
            -- EN: Update current crop in RHM_LoadCalculator.
            -- UA: Оновлюємо поточну культуру в RHM_LoadCalculator.
            spec.loadCalculator.currentCrop = cropName
            spec._lastHarvestTime = g_currentMission.time

            -- EN: Detect crop change with 2-second debounce to avoid thrash when header
            --     partially overlaps two crop types and flips between them each tick.
            -- UA: Визначаємо зміну культури з 2-секундним захистом від дребезгу щоб уникнути
            --     переключення коли жатка частково перекриває два типи культур і перемикає між ними кожен тік.
            local memory = spec.combineMemory or rhm_Combine.getOrInitCombineMemory(self)
            if memory and cropName ~= memory.currentCrop then
                if tankCropName then
                    -- EN: Hopper has grain -> instant authoritative switch without debounce delay!
                    -- UA: У бункері є зерно -> миттєве авторитетне перемикання без затримки дребезгу!
                    spec._pendingCrop = nil
                    rhm_log(string.format("RHM [Combine]: RHM: [CROP] Hopper contains %d L of %s -> instant sync active crop", math.floor(tankFillLevel), tankCropName))
                    rhm_Combine.onCropTypeChanged(self, tankCropName)
                else
                    -- EN: Empty hopper (or forage machine) -> 2-second debounce to prevent bouncing at borders
                    -- UA: Порожній бункер (або силосний комбайн) -> 2-секундний захист від перемикань на межах
                    local now = g_currentMission.time
                    spec._lastCropSwitchTime = spec._lastCropSwitchTime or 0

                    if spec._pendingCrop ~= cropName then
                        -- EN: New crop candidate detected / UA: Виявлено нового кандидата
                        spec._pendingCrop = cropName
                        spec._lastCropSwitchTime = now
                    elseif (now - spec._lastCropSwitchTime) >= 2000 then
                        -- EN: Confirmed after 2 seconds / UA: Підтверджено після 2 секунд
                        spec._pendingCrop = nil
                        rhm_log(string.format("RHM [Combine]: RHM: [CROP] Detected crop: %s", cropName))
                        rhm_Combine.onCropTypeChanged(self, cropName)
                    end
                end
            else
                -- EN: Same crop, cancel any staged switch.
                -- UA: Та сама культура, скасовуємо заплановане перемикання.
                spec._pendingCrop = nil
            end
        end
    else
        -- EN: Only reset pending crop if harvesting has completely stopped for > 1500 ms.
        --     Do NOT reset on a single empty slice or micro-gap between plants!
        -- UA: Скидаємо плановану культуру тільки якщо збирання повністю припинилося на > 1500 мс.
        --     НЕ скидаємо на окремому порожньому зрізі чи мікро-паузі між стеблами!
        if g_currentMission and spec._lastHarvestTime and (g_currentMission.time - spec._lastHarvestTime > 1500) then
            spec._pendingCrop = nil
        end
    end

    -- DEBUG: Uncomment to see values in console
    -- if (retLiters or 0) > 0 and areaForYield > 0 then
    --    local areaHa = areaForYield / 10000
    --    local yieldL_Ha = retLiters / areaHa
    --    RHM_Debug.log("Combine", string.format("RHM YIELD DEBUG: Liters=%.2f, Area=%.4f m2, Yield=%.0f L/ha", 
    --        retLiters, areaForYield, yieldL_Ha))
    -- end

    return r1, r2, r3, r4, r5, r6, r7, r8, r9, r10
end

-- EN: Called when the detected crop type changes. Delegates to RHM_CombineMemory:switchCrop which
--     updates the active crop and triggers network sync without altering physical settings.
--     Does NOT set currentCrop directly — switchCrop handles all state transitions.
---EN: Resolves the motorized carrier (self or root/attacher tractor) for modular machinery setups.
---UA: Визначає тяговий засіб (себе або кореневий/причіпний тягач) для модульних систем техніки.
function rhm_Combine.getMotorizedCarrier(vehicle)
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
function rhm_Combine.getAllAttachedCutters(vehicle, outTable)
    if RHM_DiagnosticTool and RHM_DiagnosticTool.isPerfEnabled == true then
        RHM_DiagnosticTool.perfCount("cutterScan", 1)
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
    local carrier = rhm_Combine.getMotorizedCarrier(vehicle)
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
function rhm_Combine.isAiWorkerActive(vehicle)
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
    local spec = vehicle.spec_rhm_Combine
    if spec == nil then
        return false
    end
    local cState = (spec.cloggingSystem and spec.cloggingSystem.clogState) or (spec.data and spec.data.clogState) or 0
    if cState >= 2 then
        return false
    end

    local carrier = (rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(vehicle)) or vehicle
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
        if spec._rhmTimeSinceLastHarvest ~= nil and spec._rhmTimeSinceLastHarvest < 0.6 then
            return true
        end
        if g_currentMission and rhm_Combine.getAllAttachedCutters then
            local nowTime = g_currentMission.time
            local cutters = rhm_Combine.getAllAttachedCutters(vehicle, spec._attachedCuttersBuffer)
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
function rhm_Combine.getIsHelperTurning(vehicle)
    if not vehicle or not rhm_Combine.isAiWorkerActive(vehicle) then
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

-- EN: Called when the detected crop type changes. Delegates to RHM_CombineMemory:switchCrop which
--     updates the active crop and triggers network sync without altering physical settings.
--     Does NOT set currentCrop directly — switchCrop handles all state transitions.
-- UA: Викликається при зміні визначеного типу культури. Делегує до RHM_CombineMemory:switchCrop який
--     оновлює активну культуру та запускає мережеву синхронізацію без зміни фізичних налаштувань.
--     НЕ встановлює currentCrop напряму — switchCrop обробляє всі переходи стану.
function rhm_Combine:onCropTypeChanged(newCropName)
    local spec = self.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return
    end

    -- EN: Delegate to switchCrop — updates currentCrop without changing settings.
    -- UA: Делегуємо до switchCrop — оновлює currentCrop без зміни налаштувань.
    spec.combineMemory:switchCrop(newCropName)

    spec._rhmLastValidYield = 0
    if spec.loadCalculator then
        spec.loadCalculator.lastValidYield = 0
        spec.loadCalculator.currentCrop = newCropName
        local canonical = newCropName and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName and
            RHM_CombineSettingsDatabase:getCanonicalCropName(newCropName) or newCropName
        local remembered = spec.loadCalculator.cropHarvestingSpeeds and (spec.loadCalculator.cropHarvestingSpeeds[canonical] or spec.loadCalculator.cropHarvestingSpeeds[newCropName])
        remembered = remembered or spec.loadCalculator.lastHarvestingSpeed or (spec.loadCalculator.speedLimit and spec.loadCalculator.speedLimit > 5.5 and spec.loadCalculator.speedLimit)
        if remembered and remembered > 0 then
            spec.loadCalculator.lastHarvestingSpeed = remembered
            spec.loadCalculator.speedLimit = remembered
            if spec.loadCalculator.cropHarvestingSpeeds then
                spec.loadCalculator.cropHarvestingSpeeds[canonical] = remembered
                spec.loadCalculator.cropHarvestingSpeeds[newCropName] = remembered
            end
        else
            local defaultEntry = 5.5
            if spec.loadCalculator.vanillaWorkingSpeed and spec.loadCalculator.vanillaWorkingSpeed < defaultEntry then
                defaultEntry = spec.loadCalculator.vanillaWorkingSpeed
            end
            if not spec.loadCalculator.speedLimit or spec.loadCalculator.speedLimit <= 0 then
                spec.loadCalculator.speedLimit = defaultEntry
            end
        end
    end

    -- EN: If an automated worker or helper is driving, auto-tune settings for this crop by tier
    -- UA: Якщо керує наймит або автоматичний помічник, автоматично калібруємо налаштування за рівнем обладнання
    if self.isServer and rhm_Combine.isAiWorkerActive(self) then
        spec._lastAiTunedCrop = newCropName
        spec.combineMemory:applyAiWorkerTuning(newCropName)
    end

    -- EN: Sync crop change and settings to clients in multiplayer.
    -- UA: Синхронізуємо зміну культури та налаштувань для клієнтів у мультиплеєрі.
    if self.isServer then
        rhm_Combine.raiseSettingsDirty(self)
    end
end

---EN: Resolves player forward/reverse drive intent accurately across both automatic and manual
---    direction-change modes, reversible cabs, and crab-steering carriers.
---UA: Точно визначає намір руху вперед/назад для автоматичного та ручного перемикання напрямку.
function rhm_Combine.getDriveDirectionIntent(vehicle, axisForwardOverride)
    if not vehicle then
        return false, false, false, nil
    end

    local carrier = (rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(vehicle)) or vehicle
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
function rhm_Combine.getIsVehicleReversing(vehicle)
    if not vehicle then
        return false
    end

    local spec = vehicle.spec_rhm_Combine
    local cState = spec and ((spec.cloggingSystem and spec.cloggingSystem.clogState) or (spec.data and spec.data.clogState)) or 0
    -- Fast exit: If actively harvesting forward while not jammed, the machine is physically moving forward into standing crop!
    if hasRecentForwardCropIntake(vehicle) then
        return false
    end

    local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(vehicle)) or vehicle
    local speedKmh = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or 0
    if speedKmh < 0.2 and carrier and carrier.getLastSpeed then
        speedKmh = carrier:getLastSpeed()
    end

    local target = (carrier.spec_drivable and carrier) or (vehicle.spec_drivable and vehicle)
    local revDir = (target and ((target.getReverserDirection and target:getReverserDirection()) or (target.spec_drivable and target.spec_drivable.reverserDirection))) or 1
    local _, wantsReverse, isManualDir, motor = rhm_Combine.getDriveDirectionIntent(vehicle, nil)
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

---EN: Reliably checks if a cutter/header is truly folded into transport configuration.
---    Handles headers whose working foldAnimTime sits within a non-zero [minLimit, maxLimit] band
---    (e.g. Ropa RR-XL 9x45 with turnOnFoldMaxLimit=0.1) or harvesters where Foldable controls
---    bunkers/pipes separately from an integrated cutting bar.
---UA: Надійно перевіряє чи жатка справді складена в транспортне положення.
---    Коректно обробляє жатки з ненульовим робочим діапазоном складання (наприклад RR-XL 9x45)
---    та самохідні/причіпні комбайни з вбудованим бункером.
function rhm_Combine.isCutterFoldedForTransit(combine, cutter)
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
function rhm_Combine.getIsCutterLowered(combine, cutter)
    if not cutter then
        return false
    end

    -- 1. Helper turning check: Harvesters turning on headlands are NOT lowered for harvesting
    if rhm_Combine.getIsHelperTurning(combine) or rhm_Combine.getIsHelperTurning(cutter) then
        return false
    end

    -- 2. Foldable transit check
    if rhm_Combine.isCutterFoldedForTransit(combine, cutter) then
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
    local spec = combine and combine.spec_rhm_Combine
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

---EN: Queries optional external crop-protection state when late herbicide leaves mature weeds
---    standing in the base-game density map. Returns a multiplier in [0.0, 0.04] while
---    herbicide protection is active on the farmland, or nil when untreated/unavailable.
---UA: Перевіряє опційний зовнішній стан захисту посівів, коли пізній гербіцид лишає
---    дорослі бур'яни видимими на карті щільності гри. Повертає множник [0.0, 0.04]
---    за активного гербіцидного захисту ділянки або nil, якщо поле не оброблене.
local function getExternalHerbicideWeedScale(mission, wx, wz)
    local sfm = mission and mission.soilFertilityManager
    if type(sfm) ~= "table" then
        return nil
    end

    local sfmSettings = sfm.settings
    if type(sfmSettings) == "table" and (sfmSettings.enabled == false or sfmSettings.weedPressure == false) then
        return nil
    end

    local soilSys = sfm.soilSystem
    if type(soilSys) ~= "table" or type(soilSys.fieldData) ~= "table" then
        return nil
    end

    local farmlandMgr = g_farmlandManager
    local farmlandId = (farmlandMgr and farmlandMgr.getFarmlandIdAtWorldPosition)
        and farmlandMgr:getFarmlandIdAtWorldPosition(wx, wz) or nil
    if not farmlandId or farmlandId <= 0 then
        return nil
    end

    local fieldEntry = soilSys.fieldData[farmlandId]
    if type(fieldEntry) ~= "table" then
        return nil
    end

    if (fieldEntry.herbicideDaysLeft or 0) > 0 then
        local pressureFrac = math.max(0.0, math.min(1.0, (fieldEntry.weedPressure or 0.0) / 100.0))
        return math.min(0.04, pressureFrac)
    end

    return nil
end

---EN: Samples live weed density at the cutterbar.
---    Strictly ignores sprayed/withered dead weeds and unweeded/clean ground.
---    Returns weed infestation ratio in range [0.00, 1.00].
---UA: Зчитує щільність живих бур'янів перед ріжучим брусом жатки.
---    Суворо ігнорує засохлі/оприскані бур'яни та чистий ґрунт без бур'янів.
---    Повертає коефіцієнт забур'яненості в діапазоні [0.00, 1.00].
function rhm_Combine.getLiveWeedRatio(vehicle)
    if g_realisticHarvestManager and g_realisticHarvestManager.settings and not g_realisticHarvestManager.settings:getEnableWeedLoad() then
        return 0.0
    end

    local mission = g_currentMission
    if not mission then
        return 0.0
    end
    local weedSystem = mission.weedSystem
    if not weedSystem or not weedSystem:getMapHasWeed() then
        return 0.0
    end
    if mission.missionInfo and mission.missionInfo.weedsEnabled == false then
        return 0.0
    end

    if rhm_Combine.weedLiveStates == nil then
        local liveStates = { [3] = true, [4] = true, [5] = true, [6] = true }
        local deadStates = {}
        local rep = weedSystem.getHerbicideReplacements and weedSystem:getHerbicideReplacements()
        local repTable = nil
        if type(rep) == "table" then
            if rep.weed and rep.weed.replacements then
                repTable = rep.weed.replacements
            elseif rep.replacements then
                repTable = rep.replacements
            else
                repTable = rep
            end
        end

        if repTable then
            liveStates = {}
            for sourceState, targetState in pairs(repTable) do
                if type(sourceState) == "number" and type(targetState) == "number" then
                    -- GIANTS Engine 10: targetState == 0 represents preventative spraying on invisible seedbed states (1 & 2).
                    -- Only targetState ~= 0 represents actual visible growing weeds (states 3, 4, 5, 6).
                    if targetState ~= 0 and sourceState ~= 0 then
                        liveStates[sourceState] = true
                    end
                    if targetState ~= 0 then
                        deadStates[targetState] = true
                    end
                end
            end
        end

        -- Fallback if repTable was empty or unconfigured
        if not next(liveStates) then
            liveStates = { [3] = true, [4] = true, [5] = true, [6] = true }
        end

        -- Strictly remove any withered/dead/sprayed states from liveStates
        for deadState, _ in pairs(deadStates) do
            liveStates[deadState] = nil
        end

        -- Strictly enforce state 0 (clean soil), state 1, and state 2 (invisible seedbed) are NEVER treated as live weeds
        liveStates[0] = nil
        liveStates[1] = nil
        liveStates[2] = nil

        local mapId, firstChannel, numChannels = weedSystem:getDensityMapData()
        rhm_Combine.weedMapId = mapId
        rhm_Combine.weedFirstChannel = firstChannel
        rhm_Combine.weedNumChannels = numChannels
        rhm_Combine.weedChannelMask = 2 ^ numChannels - 1
        rhm_Combine.weedLiveStates = liveStates
    end

    local mapId = rhm_Combine.weedMapId
    if not mapId or mapId == 0 then
        return 0.0
    end

    if RHM_DiagnosticTool and RHM_DiagnosticTool.isPerfEnabled == true then
        RHM_DiagnosticTool.perfCount("weedSample", 1)
    end

    -- 1. Identify primary cutter and cutting geometry
    local activeCutter = nil
    local cutters = rhm_Combine.getAllAttachedCutters(vehicle, vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        if cutter.getIsTurnedOn and cutter:getIsTurnedOn() then
            activeCutter = cutter
            break
        end
        if not activeCutter then
            activeCutter = cutter
        end
    end

    local isCutterOn = false
    local isCutterLowered = false
    if activeCutter then
        if activeCutter.getIsTurnedOn then
            isCutterOn = activeCutter:getIsTurnedOn()
        else
            isCutterOn = true
        end

        isCutterLowered = rhm_Combine.getIsCutterLowered(vehicle, activeCutter)
    end

    if not activeCutter or not isCutterOn or not isCutterLowered then
        return 0.0
    end

    local sx, sy, sz = nil, nil, nil
    local wx, wy, wz = nil, nil, nil
    local cutterWidth = 3.0
    local fx, _, fz = 0, 0, 1

    if activeCutter then
        local cutterNode = activeCutter.rootNode or (activeCutter.components and activeCutter.components[1] and activeCutter.components[1].node)
        if cutterNode then
            fx, _, fz = localDirectionToWorld(cutterNode, 0, 0, 1)
        end

        -- Primary Method: workArea defines exact left (start) and right (width) ends of the knife bar
        if activeCutter.spec_workArea and activeCutter.spec_workArea.workAreas then
            for _, wa in pairs(activeCutter.spec_workArea.workAreas) do
                if wa.start and wa.width then
                    sx, sy, sz = getWorldTranslation(wa.start)
                    wx, wy, wz = getWorldTranslation(wa.width)
                    cutterWidth = MathUtil.vector2Length(wx - sx, wz - sz)
                    if cutterWidth > 0.5 then
                        break
                    end
                end
            end
        end

        -- Fallback: estimate from cutterNode translation and working width
        if not sx and cutterNode then
            if activeCutter.getWorkingWidth then
                cutterWidth = activeCutter:getWorkingWidth() or 3.0
            elseif activeCutter.spec_cutter and activeCutter.spec_cutter.workingWidth then
                cutterWidth = activeCutter.spec_cutter.workingWidth
            end
            local rx, ry, rz = localDirectionToWorld(cutterNode, 1, 0, 0)
            local kx, ky, kz = localToWorld(cutterNode, 0, 0, 2.0)
            local halfW = cutterWidth * 0.5
            sx, sy, sz = kx - rx * halfW, ky - ry * halfW, kz - rz * halfW
            wx, wy, wz = kx + rx * halfW, ky + ry * halfW, kz + rz * halfW
        end
    end

    -- Fallback: self-propelled harvesters without separate header (grapes, olives, specialty)
    if not sx then
        local vehNode = vehicle.components and vehicle.components[1] and vehicle.components[1].node
        if vehNode then
            fx, _, fz = localDirectionToWorld(vehNode, 0, 0, 1)
            local rx, ry, rz = localDirectionToWorld(vehNode, 1, 0, 0)
            if vehicle.spec_workArea and vehicle.spec_workArea.workAreas then
                for _, wa in pairs(vehicle.spec_workArea.workAreas) do
                    if wa.start and wa.width then
                        sx, sy, sz = getWorldTranslation(wa.start)
                        wx, wy, wz = getWorldTranslation(wa.width)
                        cutterWidth = MathUtil.vector2Length(wx - sx, wz - sz)
                        if cutterWidth > 0.5 then
                            break
                        end
                    end
                end
            end
            if not sx then
                cutterWidth = (vehicle.getWorkingWidth and vehicle:getWorkingWidth()) or 3.0
                local kx, ky, kz = localToWorld(vehNode, 0, 0, 2.5)
                local halfW = cutterWidth * 0.5
                sx, sy, sz = kx - rx * halfW, ky - ry * halfW, kz - rz * halfW
                wx, wy, wz = kx + rx * halfW, ky + ry * halfW, kz + rz * halfW
            end
        end
    end

    if not sx or not wx then
        return 0.0
    end

    -- Look-ahead distance: 1.0m ahead of the cutterbar into uncut crop
    local lookAhead = 1.0
    local numSamples = math.max(3, math.min(9, math.ceil(cutterWidth / 1.8)))
    local firstChan = rhm_Combine.weedFirstChannel or 0
    local mask = rhm_Combine.weedChannelMask or 15
    local liveStates = rhm_Combine.weedLiveStates or { [3] = true, [4] = true, [5] = true, [6] = true }

    local liveCount = 0
    local validSamples = 0
    local sampleX, sampleZ = nil, nil
    local terrainRoot = mission.terrainRootNode

    for i = 0, numSamples - 1 do
        -- Sample strictly within the central 70% swath (0.15 to 0.85) to avoid ditch/roadside verge overhang
        local t = (numSamples == 1) and 0.5 or (0.15 + 0.70 * (i / (numSamples - 1)))
        local px = sx + (wx - sx) * t + fx * lookAhead
        local pz = sz + (wz - sz) * t + fz * lookAhead
        local py = (terrainRoot and getTerrainHeightAtWorldPos(terrainRoot, px, 0, pz)) or (sy + (wy - sy) * t)

        -- 1. Ensure sample coordinate is within an authentic cultivated field
        local inField = false
        if g_fieldManager and g_fieldManager.getFieldAtWorldPosition then
            local f = g_fieldManager:getFieldAtWorldPosition(px, pz)
            if f ~= nil then
                inField = true
            end
        end
        if not inField and FSDensityMapUtil and FSDensityMapUtil.getFieldDataAtWorldPosition then
            inField = FSDensityMapUtil.getFieldDataAtWorldPosition(px, py, pz) ~= nil
        end

        if inField then
            validSamples = validSamples + 1
            local d = getDensityAtWorldPos(mapId, px, py, pz)
            local s = rhm_bitAND(rhm_bitShiftRight(d, firstChan), mask)
            if liveStates[s] then
                liveCount = liveCount + 1
                sampleX = px
                sampleZ = pz
            end
        end
    end

    if validSamples == 0 or liveCount == 0 then
        return 0.0
    end

    local rawRatio = liveCount / validSamples
    local cx = (sx + wx) * 0.5 + fx * lookAhead
    local cz = (sz + wz) * 0.5 + fz * lookAhead
    local extScale = getExternalHerbicideWeedScale(mission, cx, cz)
    if extScale == nil and sampleX ~= nil then
        extScale = getExternalHerbicideWeedScale(mission, sampleX, sampleZ)
    end
    if extScale ~= nil then
        return rawRatio * extScale
    end

    return rawRatio
end

-- EN: Override for getSpeedLimit. Returns a dynamically calculated speed cap from RHM_LoadCalculator
--     that maintains ~90% engine load target. Disabled on clients (uses synced recommendedSpeed).
--     Respects the Arcade difficulty mode (no speed limiting), the enableSpeedLimit setting,
--     and only activates when the cutter is actually lowered and working.
-- UA: Перевизначення getSpeedLimit. Повертає динамічний ліміт швидкості від RHM_LoadCalculator
--     який підтримує ~90% навантаження двигуна. Вимкнено на клієнтах (використовує synced recommendedSpeed).
--     Поважає режим складності Arcade (без обмеження швидкості), налаштування enableSpeedLimit,
--     та активується лише коли жатка реально опущена і працює.
function rhm_Combine:getSpeedLimit(superFunc, onlyIfWorking)
    local spec = self.spec_rhm_Combine

    -- EN: Call original to get the game's base speed limit and check flag.
    -- UA: Викликаємо оригінал щоб отримати базовий ліміт швидкості гри і прапорець перевірки.
    local limit, doCheckSpeedLimit = superFunc(self, onlyIfWorking)

    -- EN: If spec not initialized or not genuine RHM combine, return original limit unchanged.
    -- UA: Якщо spec не ініціалізований або не є справжнім комбайном RHM, повертаємо оригінальний ліміт без змін.
    if not spec or not spec.loadCalculator or spec.isRhmCombine ~= true then
        return limit, doCheckSpeedLimit
    end

    -- EN: Skip speed limiting if the thresher is off.
    -- UA: Пропускаємо обмеження швидкості якщо молотарка вимкнена.
    local isTurnedOn = (self.getIsTurnedOn and self:getIsTurnedOn())
        or (self.spec_combine and self.spec_combine.isThreshing)
        or (self.rootVehicle and self.rootVehicle.getIsTurnedOn and self.rootVehicle:getIsTurnedOn())
    if not isTurnedOn then
        spec.isSpeedLimitActive = false
        return limit, doCheckSpeedLimit
    end

    -- EN: If driving in reverse, harvesters NEVER harvest. Return vanilla limit immediately.
    --     Prevents transmission oscillation and jerking while backing up.
    -- UA: При русі заднім ходом комбайн НІКОЛИ не косить. Одразу повертаємо ванільний ліміт.
    --     Запобігає смиканню та розгойдуванню трансмісії при їзді назад.
    if rhm_Combine.getIsVehicleReversing(self) then
        spec.isSpeedLimitActive = false
        return limit, doCheckSpeedLimit
    end

    -- EN: CRITICAL FIX: Check if the cutter is actually WORKING (not just attached).
    --     Uses unified ground-truth checks from rhm_Combine.getIsCutterWorking.
    -- UA: КРИТИЧНЕ ВИПРАВЛЕННЯ: Перевіряємо чи жатка дійсно ПРАЦЮЄ (не просто прикріплена).
    --     Використовує уніфіковані фізичні перевірки з rhm_Combine.getIsCutterWorking.
    local spec_combine = self.spec_combine
    local isHelperTurning = rhm_Combine.getIsHelperTurning(self)
    if isHelperTurning then
        spec.isSpeedLimitActive = false
        return limit, doCheckSpeedLimit
    end

    local cutterIsWorking, isAnyCutterLowered = rhm_Combine.getIsCutterWorking(self)
    local isThreshing = (self.getIsTurnedOn and self:getIsTurnedOn()) or (spec_combine and spec_combine.isThreshing)
    local isCutterGraceActive = (not isHelperTurning) and (not cutterIsWorking) and isThreshing and isAnyCutterLowered
        and ((spec._rhmCutterDisengagedTime or spec._rhmClientDisengagedTime or 0) < 2.0)
        and (spec._rhmSmoothedMotorLimit ~= nil or (spec.data and spec.data.recommendedSpeed and spec.data.recommendedSpeed > 0))

    -- EN: If the cutter is NOT working and the handover/turn grace period has expired, release speed limit immediately.
    -- UA: Якщо жатка НЕ працює і пільговий період передачі керування/розвороту вичерпано - знімаємо обмеження відразу.
    if not cutterIsWorking and not isCutterGraceActive then
        spec.isSpeedLimitActive = false
        return limit, doCheckSpeedLimit
    end

    -- EN: Check if speed limiting is enabled in settings (clogging slowdown at >=65% when clogAutoSlowdown is on, or at 100% hard jam).
    -- UA: Перевіряємо чи увімкнено обмеження швидкості в налаштуваннях (авто-гальмування від забивання >=65% діє коли увімкнено перемикач, або при 100% клині).
    local settingsLimit = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local clogLvlForLimit = ((spec.data and spec.data.clogLevel) or (spec.cloggingSystem and spec.cloggingSystem.clogLevel) or 0)
    local autoSlowSetting = (not settingsLimit) or (settingsLimit.clogAutoSlowdown ~= false)
    local antiSlugForLimit = (spec.packageLevel or 1) >= 4
        and (spec.combineMemory ~= nil and spec.combineMemory.antiSlugEnabled == true)
        and (not settingsLimit or (settingsLimit.cloggingMode or 2) > 1)
        and clogLvlForLimit >= 20.0
    local isClogSlowdown = (clogLvlForLimit >= 100.0) or (autoSlowSetting and clogLvlForLimit >= 65.0) or antiSlugForLimit
    if settingsLimit and not isClogSlowdown then
        if not settingsLimit.enableSpeedLimit then
            spec.isSpeedLimitActive = false
            return limit, doCheckSpeedLimit
        end

        -- EN: In Arcade difficulty mode, don't limit speed (like vanilla game).
        -- UA: В режимі складності Arcade не обмежуємо швидкість (як у ванільній грі).
        if settingsLimit.difficultyMotor == 1 then -- DIFFICULTY_ARCADE
            spec.isSpeedLimitActive = false
            return limit, doCheckSpeedLimit
        end
    end

    -- EN: Resolve primary attached cutter without table allocations (preserving currentCutter when still attached).
    -- UA: Визначаємо основну приєднану жатку без алокацій таблиць (зберігаючи currentCutter, якщо вона ще приєднана).
    local firstAttachedCutter = nil
    if spec_combine and spec_combine.attachedCutters then
        if spec.currentCutter and spec_combine.attachedCutters[spec.currentCutter] then
            firstAttachedCutter = spec.currentCutter
        else
            firstAttachedCutter = next(spec_combine.attachedCutters)
        end
    end
    if firstAttachedCutter == nil then
        local cutters = rhm_Combine.getAllAttachedCutters(self, spec._attachedCuttersBuffer)
        if spec.currentCutter and cutters[spec.currentCutter] then
            firstAttachedCutter = spec.currentCutter
        else
            firstAttachedCutter = next(cutters)
        end
    end

    -- EN: If the cutter changed, reset genuineSpeedLimit to recalibrate for the new header's speed range.
    -- UA: Якщо жатка змінилась, скидаємо genuineSpeedLimit для рекалібрування під новий діапазон швидкостей.
    if firstAttachedCutter ~= spec.currentCutter and firstAttachedCutter ~= nil then
        spec.currentCutter = firstAttachedCutter
        spec.loadCalculator.genuineSpeedLimit = -1 -- EN: Reset to initial value / UA: Скидаємо до початкового значення
        spec.loadCalculator.vanillaWorkingSpeed = nil
    end

    -- EN: Cache genuine working speed ceiling from header design specs or highest valid game limit.
    --     Permits genuineSpeedLimit to rise if external dynamic modifiers initially returned a depressed crawl limit.
    -- UA: Кешуємо справжню межу робочої швидкості з жатки або найвищого валідного ліміту гри,
    --     дозволяючи genuineSpeedLimit піднятись, якщо початково був занижений зовнішнім модифікатором.
    local headerDesignSpeed = nil
    if firstAttachedCutter ~= nil then
        if firstAttachedCutter.spec_cutter and firstAttachedCutter.spec_cutter.maxWorkingSpeed then
            headerDesignSpeed = firstAttachedCutter.spec_cutter.maxWorkingSpeed
        elseif firstAttachedCutter.speedLimit and firstAttachedCutter.speedLimit > 0 and firstAttachedCutter.speedLimit < 50 then
            headerDesignSpeed = firstAttachedCutter.speedLimit
        end
    end

    if limit ~= nil and limit ~= math.huge and limit > 0 then
        if spec.loadCalculator.genuineSpeedLimit == -1 then
            local initialLimit = (headerDesignSpeed and headerDesignSpeed > limit and headerDesignSpeed < 50) and headerDesignSpeed or limit
            spec.loadCalculator:setGenuineSpeedLimit(initialLimit, initialLimit)
        elseif limit > spec.loadCalculator.genuineSpeedLimit and limit < 50 then
            spec.loadCalculator.genuineSpeedLimit = limit
            spec.loadCalculator.vanillaWorkingSpeed = limit
        end
    end

    -- EN: MULTIPLAYER FIX: RHM_LoadCalculator only runs on the server.
    --     Clients must use the synced spec.data.recommendedSpeed value.
    -- UA: ВИПРАВЛЕННЯ МУЛЬТИПЛЕЕРА: RHM_LoadCalculator оновлюється лише на сервері.
    --     Клієнти повинні використовувати синхронізоване значення spec.data.recommendedSpeed.
    if not self.isServer then
        -- CLIENT: Use synced value from server
        if spec.data and spec.data.recommendedSpeed and spec.data.recommendedSpeed > 0 then
            local syncedLimit = spec.data.recommendedSpeed
            if syncedLimit < limit then
                spec.isSpeedLimitActive = true
                limit = syncedLimit
            else
                spec.isSpeedLimitActive = false
            end
        end

        return limit, doCheckSpeedLimit
    end

    -- === SERVER: Continue with normal RHM_LoadCalculator logic ===
    -- EN: Prefer smoothed hydrostatic limit so AI helpers and cruise control never experience discontinuous steps
    -- UA: Надаємо перевагу згладженому гідростатичному ліміту щоб помічники і круїз-контроль не отримували ривків
    local calculatedLimit = spec._rhmSmoothedMotorLimit or spec.loadCalculator:getSpeedLimit()

    -- Діагностика: логуємо розрахунки (рідше)
    if not self._speedLimitLogTime or (g_currentMission.time - self._speedLimitLogTime) > 2000 then
        -- Logging.info("RHM: [getSpeedLimit] Load: %.1f%%, Calc limit: %.1f, Orig limit: %.1f", 
        --     engineLoad, calculatedLimit, limit)
        self._speedLimitLogTime = g_currentMission.time
    end

    -- EN: ALWAYS apply the calculated limit, BUT NEVER exceed vanilla game limits (ModHub requirement).
    --     This ensures specialized harvesters don't exceed their base operating speed.
    -- UA: ЗАВЖДИ застосовуємо розрахований ліміт, АЛЕ НІКОЛИ не перевищуємо ванільні ліміти гри (вимога ModHub).
    --     Це гарантує, що спеціалізовані комбайни не перевищують свою базову робочу швидкість.
    spec.isSpeedLimitActive = true

    -- MODHUB FIX: Cap speed to the game's actual base limit
    limit = math.min(limit, calculatedLimit)

    -- Логуємо тільки коли РЕАЛЬНО обмежуємо
    if not self._lastLimitLog or math.abs(self._lastLimitLog - limit) > 0.5 then
        -- Logging.info("RHM: [getSpeedLimit] *** LIMITING SPEED to %.1f km/h (load: %.1f%%) ***", 
        --     limit, engineLoad)
        self._lastLimitLog = limit
    end

    return limit, doCheckSpeedLimit
end

-- EN: Override for getCanBeTurnedOn. Blocks thresher start if any attached cutter is not ready
--     (e.g. a folded header that hasn't been unfolded). Falls back to vanilla logic if no cutters.
-- UA: Перевизначення getCanBeTurnedOn. Блокує запуск молотарки якщо будь-яка прикріплена жатка
--     не готова (напр. складена жатка що не розкладена). Повертається до ванільної логіки без жаток.
function rhm_Combine:getCanBeTurnedOn(superFunc)
    local spec_rhm = self.spec_rhm_Combine
    if spec_rhm then
        local cState = (spec_rhm.cloggingSystem and spec_rhm.cloggingSystem:getState()) or (spec_rhm.data and spec_rhm.data.clogState) or 0
        if cState == 3 then
            if self.isClient and g_currentMission and g_currentMission.showBlinkingWarning and self.getIsActiveForInput and self:getIsActiveForInput(true) then
                local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
                local isRealistic = settings and settings.cloggingMode == 3
                local key = isRealistic and "rhm_clog_warn_blocked_foot" or "rhm_clog_warn_blocked_reverse"
                local fallback = isRealistic and "Thresher jammed! Exit cab and clear feeder manually!" or "Thresher jammed! Hold RShift+B to reverse feeder!"
                local msg = (g_i18n and g_i18n:hasText(key) and g_i18n:getText(key)) or fallback
                g_currentMission:showBlinkingWarning(msg, 2500)
            end
            return false
        end
    end

    local spec_combine = self.spec_combine
    if not spec_combine then
        return superFunc(self)
    end

    -- EN: Check Independent Launch setting from manager.
    -- UA: Перевіряємо налаштування Незалежного Запуску.
    local isIndependentLaunchEnabled = true
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isIndependentLaunchEnabled = g_realisticHarvestManager.settings.enableIndependentLaunch
    end

    -- EN: If Independent Launch is enabled, combine thresher can turn on freely without waiting for cutter.
    -- UA: Якщо Незалежний Запуск увімкнений, комбайн може вільно запускати молотарку без блокування від жатки (Manual Attach).
    if isIndependentLaunchEnabled then
        return superFunc(self)
    end

    -- EN: No cutters attached — use vanilla logic.
    -- EN: If Independent Launch is disabled (classic combined mode), check each attached cutter.
    -- UA: Якщо Незалежний Запуск вимкнений, перевіряємо готовність прикріплених жаток.
    local cutters = rhm_Combine.getAllAttachedCutters(self, self.spec_rhm_Combine and self.spec_rhm_Combine._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        if cutter ~= self and cutter.getCanBeTurnedOn ~= nil then
            if not cutter:getCanBeTurnedOn() then
                return false
            end
        end
    end

    return superFunc(self)
end

-- EN: Override for getMotorLoadPercentage. Exposes the RHM dynamic engine load (0.0..1.0)
--     to standard engine telemetry, cab dashboards, and external display bridges.
-- UA: Перевизначення getMotorLoadPercentage. Передає динамічне навантаження двигуна RHM (0.0..1.0)
--     у стандартну телеметрію двигуна, прилади кабіни та зовнішні інтерфейси відображення.
function rhm_Combine:getMotorLoadPercentage(superFunc)
    local vanillaLoad = superFunc(self) or 0
    local spec = self.spec_rhm_Combine
    if spec and spec.isRhmCombine and spec.data and spec.data.load and spec.data.load > 0 then
        local rhmLoad = math.max(0, math.min(1.0, spec.data.load / 100.0))
        if rhmLoad > vanillaLoad then
            return rhmLoad
        end
    end
    return vanillaLoad
end

-- EN: Override for updateVehiclePhysics. When the thresher suffers a 100% hard blockage (clogState == 3),
--     forcibly disengages cruise control and brakes forward motion to a full stop (0 km/h),
--     while still allowing the player to back up in reverse if needed.
-- UA: Перевизначення updateVehiclePhysics. При повному клині молотарки на 100% (clogState == 3)
--     примусово вимикає круїз-контроль та гальмує рух уперед до повної зупинки (0 км/год),
--     залишаючи можливість здати назад заднім ходом.
function rhm_Combine:updateVehiclePhysics(superFunc, axisForward, axisSide, doHandbrake, dt)
    local spec_rhm = self.spec_rhm_Combine
    if not (spec_rhm and spec_rhm.isRhmCombine) and self.getAttachedImplements ~= nil then
        local implList = self:getAttachedImplements()
        if implList ~= nil then
            for i = 1, #implList do
                local obj = implList[i] and implList[i].object
                if obj and obj.spec_rhm_Combine and obj.spec_rhm_Combine.isRhmCombine then
                    spec_rhm = obj.spec_rhm_Combine
                    break
                end
            end
        end
    end
    if spec_rhm and spec_rhm.isRhmCombine then
        local cState = (spec_rhm.cloggingSystem and spec_rhm.cloggingSystem.clogState) or (spec_rhm.data and spec_rhm.data.clogState) or 0
        if cState == 3 then
            if self.setCruiseControlState ~= nil and self.getCruiseControlState ~= nil and Drivable ~= nil then
                if self:getCruiseControlState() ~= Drivable.CRUISECONTROL_STATE_OFF then
                    self:setCruiseControlState(Drivable.CRUISECONTROL_STATE_OFF, true)
                end
            end
            local wantsForward, wantsReverse, _, motor = rhm_Combine.getDriveDirectionIntent(self, axisForward)
            local speedKmh = (self.getLastSpeed and self:getLastSpeed()) or 0
            local isMovingForwardNow = (self.movingDirection or 0) > 0 and speedKmh > 0.25
            if wantsReverse and not isMovingForwardNow then
                if motor and motor.getSpeedLimit and motor.setSpeedLimit then
                    local curLim = motor:getSpeedLimit()
                    if curLim ~= nil and curLim < 2.0 then
                        motor:setSpeedLimit(math.huge)
                    end
                end
            elseif wantsForward or isMovingForwardNow then
                axisForward = 0
                doHandbrake = true
            end
        end
    end
    return superFunc(self, axisForward, axisSide, doHandbrake, dt)
end

-- EN: Override for startThreshing. Conditionally starts attached cutters based on settings.
--     If Independent Launch is enabled: cutters only auto-start for AI (not the player).
--     If Independent Launch is disabled: cutters always auto-start (classic vanilla behavior).
--     Always plays threshing animations and sounds regardless of cutter start logic.
-- UA: Перевизначення startThreshing. Умовно запускає прикріплені жатки залежно від налаштувань.
--     Якщо Незалежний Запуск увімкнений: жатки автоматично запускаються лише для AI (не для гравця).
--     Якщо Незалежний Запуск вимкнений: жатки завжди запускаються автоматично (класична ванільна поведінка).
--     Завжди відтворює анімації та звуки молотарки незалежно від логіки запуску жатки.
function rhm_Combine:startThreshing(superFunc)
    local spec_combine = self.spec_combine
    if not spec_combine then
        return superFunc(self)
    end

    -- EN: Read Independent Launch setting from manager.
    -- UA: Читаємо налаштування Незалежного Запуску з менеджера.
    local isIndependentLaunchEnabled = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isIndependentLaunchEnabled = g_realisticHarvestManager.settings.enableIndependentLaunch
    end

    -- EN: Cutter start logic:
    --     - Independent launch OFF → always start cutters (vanilla behavior)
    --     - Independent launch ON  → only start for AI workers
    -- UA: Логіка запуску жатки:
    --     - Незалежний запуск ВИМКНЕНИЙ → завжди запускаємо жатки (ванільна поведінка)
    --     - Незалежний запуск УВІМКНЕНИЙ → запускаємо лише для AI
    local isAIActive = rhm_Combine.isAiWorkerActive(self)
    local shouldStartCutters = (not isIndependentLaunchEnabled) or (isIndependentLaunchEnabled and isAIActive)

    if shouldStartCutters then
        -- EN: Start cutters — always for AI, for player only when Independent Launch is disabled.
        -- UA: Запускаємо жатки — завжди для AI, для гравця лише коли Незалежний Запуск вимкнений.
        local cutters = rhm_Combine.getAllAttachedCutters(self, self.spec_rhm_Combine and self.spec_rhm_Combine._attachedCuttersBuffer)
        for cutter, _ in pairs(cutters) do
            if type(cutter) == "table" and cutter ~= self then
                local isFolded = rhm_Combine.isCutterFoldedForTransit(self, cutter)
                if not isFolded and cutter.setIsTurnedOn then
                    cutter:setIsTurnedOn(true, true)
                end
            end
        end
    end

    spec_combine.isThreshing = true

    -- Анімації та звуки молотарки (завжди)
    if spec_combine.threshingStartAnimation ~= nil and self.playAnimation ~= nil then
        self:playAnimation(spec_combine.threshingStartAnimation, spec_combine.threshingStartAnimationSpeedScale, self:getAnimationTime(spec_combine.threshingStartAnimation), true)
    end

    if self.isClient then
        g_soundManager:stopSample(spec_combine.samples.stop)
        g_soundManager:stopSample(spec_combine.samples.work)
        g_soundManager:playSample(spec_combine.samples.start)
        g_soundManager:playSample(spec_combine.samples.work, 0, spec_combine.samples.start)
    end

    SpecializationUtil.raiseEvent(self, "onStartThreshing")
end

-- EN: Override for stopThreshing. Stops threshing sounds/animations and disables fill mode.
--     Does NOT stop cutters automatically (player controls them independently via Independent Launch).
-- UA: Перевизначення stopThreshing. Зупиняє звуки/анімації молотарки та вимикає режим наповнення.
--     НЕ вимикає жатки автоматично (гравець керує ними незалежно через Незалежний Запуск).
function rhm_Combine:stopThreshing(superFunc)
    local spec_combine = self.spec_combine
    if not spec_combine then
        return superFunc(self)
    end

    if self.isClient then
        g_soundManager:stopSample(spec_combine.samples.start)
        g_soundManager:stopSample(spec_combine.samples.work)
        g_soundManager:playSample(spec_combine.samples.stop)

        local spec_rhm = self.spec_rhm_Combine
        if spec_rhm and spec_rhm.samples and spec_rhm.samples.overloadAlarm and g_soundManager then
            g_soundManager:stopSample(spec_rhm.samples.overloadAlarm)
        end
    end

    self:setCombineIsFilling(false, false, true)
    local isFull = self:getCombineFillLevelPercentage() > 0.999
    if isFull and self.rootVehicle.setCruiseControlState ~= nil then
        self.rootVehicle:setCruiseControlState(Drivable.CRUISECONTROL_STATE_OFF)
    end

    spec_combine.isThreshing = false

    -- EN: Cutter stop logic:
    --     - Independent launch OFF -> always stop cutters (classic vanilla behavior)
    --     - Independent launch ON  -> stop cutters for AI workers, but leave manual control for player
    -- UA: Логіка зупинки жатки:
    --     - Незалежний запуск ВИМКНЕНИЙ -> завжди вимикаємо жатки (класична ванільна поведінка)
    --     - Незалежний запуск УВІМКНЕНИЙ -> вимикаємо для AI помічників, але зберігаємо роздільне керування для гравця
    local isIndependentLaunchEnabled = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isIndependentLaunchEnabled = g_realisticHarvestManager.settings.enableIndependentLaunch
    end
    local isAIActive = rhm_Combine.isAiWorkerActive(self)
    local shouldStopCutters = (not isIndependentLaunchEnabled) or (isIndependentLaunchEnabled and isAIActive)

    if shouldStopCutters then
        local cutters = rhm_Combine.getAllAttachedCutters(self, self.spec_rhm_Combine and self.spec_rhm_Combine._attachedCuttersBuffer)
        for cutter, _ in pairs(cutters) do
            if type(cutter) == "table" and cutter.setIsTurnedOn ~= nil then
                cutter:setIsTurnedOn(false, true)
            end
        end
    end

    if spec_combine.threshingStartAnimation ~= nil and self.playAnimation ~= nil then
        self:playAnimation(spec_combine.threshingStartAnimation, -spec_combine.threshingStartAnimationSpeedScale, self:getAnimationTime(spec_combine.threshingStartAnimation), true)
    end

    SpecializationUtil.raiseEvent(self, "onStopThreshing")
end

-- EN: Override for verifyCombine. Blocks harvesting when the thresher is off
--     (prevents collecting crop when only the cutter is running without the thresher).
--     AI is exempt from this check.
-- UA: Перевизначення verifyCombine. Блокує збирання врожаю коли молотарка вимкнена
--     (запобігає збору культури коли увімкнена лише жатка без молотарки).
--     AI звільнений від цієї перевірки.
function rhm_Combine:verifyCombine(superFunc, fruitType, outputFillType)
    local isAIActive = rhm_Combine.isAiWorkerActive(self)

    -- EN: Block crop intake only when thresher/feeder is 100% hard-jammed (state 3), simultaneously with full vehicle stop.
    --     Below 100%, the header continues cutting without leaving unharvested gaps on the field.
    -- UA: Блокуємо подачу маси лише при 100% повному клині (стан 3), одночасно з повною зупинкою комбайна.
    --     До 100% жатка продовжує косити без пропусків на полі.
    local spec_rhm = self.spec_rhm_Combine
    if spec_rhm then
        local halted = false
        if spec_rhm.cloggingSystem and spec_rhm.cloggingSystem.isIntakeHalted then
            halted = spec_rhm.cloggingSystem:isIntakeHalted()
        else
            local cState = (spec_rhm.data and spec_rhm.data.clogState) or 0
            local cLevel = (spec_rhm.data and spec_rhm.data.clogLevel) or 0
            halted = (cState == 3) or (cLevel >= 100.0)
        end
        if halted then
            return nil
        end
    end

    -- EN: Block harvesting if thresher is off.
    -- UA: Блокуємо збирання якщо молотарка вимкнена.
    if self.spec_turnOnVehicle ~= nil and not self:getIsTurnedOn() then
        if not isAIActive then
            return nil  -- Блокуємо харвестинг для гравця при вимкненій молотарці
        end
    end

    return superFunc(self, fruitType, outputFillType)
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

function rhm_Combine:updateWarnings(dt)
    -- Only for active vehicle
    if not self:getIsActiveForInput(true) then
        return
    end

    local now = g_time
    if self._rhmLastWarningTime and (now - self._rhmLastWarningTime) < 3000 then
        return
    end

    local spec_rhm = self.spec_rhm_Combine
    if spec_rhm and spec_rhm.data then
        local cState = spec_rhm.data.clogState or 0
        if cState == 3 then
            if not spec_rhm._warnedBlockedThisJam then
                spec_rhm._warnedBlockedThisJam = true
                self._rhmLastWarningTime = now
                local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
                local isRealistic = settings and settings.cloggingMode == 3
                local key = isRealistic and "rhm_clog_warn_blocked_foot" or "rhm_clog_warn_blocked_reverse"
                local fallback = isRealistic and "Thresher jammed! Exit cab and clear feeder manually!" or "Thresher jammed! Hold RShift+B to reverse feeder!"
                local msg = (g_i18n and g_i18n:hasText(key) and g_i18n:getText(key)) or fallback
                g_currentMission:showBlinkingWarning(msg, 2500)
            end
            return
        else
            spec_rhm._warnedBlockedThisJam = false
        end
    end

    local isCombineOn = self:getIsTurnedOn()
    local spec_combine = self.spec_combine
    if not spec_combine then
        return
    end

    -- Iterate attached cutters
    local cutters = rhm_Combine.getAllAttachedCutters(self, self.spec_rhm_Combine and self.spec_rhm_Combine._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        local isCutterOn = cutter.getIsTurnedOn and cutter:getIsTurnedOn()
        local isLowered = rhm_Combine.getIsCutterLowered(self, cutter)

        -- CASE 1: Cutter ON but Thresher OFF (Critical)
        if isCutterOn and not isCombineOn then
            self._rhmLastWarningTime = now
            g_currentMission:showBlinkingWarning(g_i18n:getText("rhm_warning_turn_on_combine"), 2000)
            break -- Priority warning
        end

            -- CASE 2: Thresher ON but Cutter OFF and Lowered while moving (Likely forgot to turn on)
            local speed = (self.lastSpeedReal or 0) * 3600
            if isCombineOn and not isCutterOn and isLowered and speed > 1.0 then
                self._rhmLastWarningTime = now
                g_currentMission:showBlinkingWarning(g_i18n:getText("rhm_warning_turn_on_cutter"), 2000)
                break
            end
        end
    end

---Update audio feedback for engine/thresher load and crop loss (Client Side)
---EN: Plays the overload alarm sample with consistent cabin and exterior volume.
---UA: Програє звук зумера перевантаження з однаковою гучністю як у кабіні, так і ззовні.
function rhm_Combine.playAlarmSample(vehicle, spec, soundVolMultiplier)
    local alarmSample = spec.samples and spec.samples.overloadAlarm
    if not alarmSample then return end

    if soundVolMultiplier == nil and g_realisticHarvestManager and g_realisticHarvestManager.settings then
        soundVolMultiplier = g_realisticHarvestManager.settings.soundVolume
    end
    soundVolMultiplier = tonumber(soundVolMultiplier) or 1.0

    -- EN: If muted (0%), do not trigger playback
    -- UA: Якщо звук вимкнено (0%), не відтворюємо семпл
    if soundVolMultiplier <= 0.01 then
        return
    end

    -- EN: Consistent buzzer volume scaled by player's setting (0.0 to 1.0)
    -- UA: Стабільний рівень гучності зумера, масштабований налаштуванням гравця (0.0 до 1.0)
    local alarmVol = math.min(1.0, math.max(0.0, soundVolMultiplier))

    -- EN: Sync sample volume properties using forceUpdate before one-shot alarm playback
    -- UA: Синхронізуємо параметри гучності семпла з примусовим оновленням перед зумером
    rhm_Combine.applySampleVolume(alarmSample, alarmVol, nil, true)

    if g_soundManager then
        if g_soundManager.stopSample then
            g_soundManager:stopSample(alarmSample)
        end
        g_soundManager:playSample(alarmSample)
        if g_soundManager.setSampleVolume then
            g_soundManager:setSampleVolume(alarmSample, alarmVol)
        end
    end
end

---EN: Returns true ONLY when the local client player is physically entered inside this combine
---    (or its carrier / rootVehicle for trailed & modular rigs). Never uses getIsControlled().
---UA: Повертає true ТІЛЬКИ коли локальний гравець сів саме в цей комбайн (або його тягач/носій).
function rhm_Combine.isLocalPlayerEntered(vehicle)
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
    local carrier = rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(vehicle) or nil
    if carrier and carrier ~= vehicle and carrier ~= root then
        if (carrier.getIsEntered and carrier:getIsEntered())
            or (carrier.spec_enterable and carrier.spec_enterable.isEntered == true) then
            return true
        end
    end
    return false
end

function rhm_Combine:updateSounds(dt)
    local spec = self.spec_rhm_Combine
    if not spec or not spec.samples then
        return
    end

    -- EN: Check if in full-screen GUI (Map, Shop, Settings, ESC menu, Calibration GUI) or paused
    -- UA: Перевіряємо чи відкрите повноекранне меню (Карта, Магазин, Налаштування, ESC, GUI калібрування) або пауза
    local isGuiVisible = (g_gui ~= nil and g_gui.getIsGuiVisible ~= nil and g_gui:getIsGuiVisible())
    local isPaused = (g_currentMission ~= nil and g_currentMission.isPaused)

    -- Check user settings
    local alarmMode = 1 -- 1 = Smart (3 beeps), 2 = Continuous, 3 = Off
    local soundVolMultiplier = 1.0
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        local s = g_realisticHarvestManager.settings
        if s.alarmMode then
            alarmMode = s.alarmMode
        elseif s.enableAlarmSound == false then
            alarmMode = 3
        end
        if s.soundVolume ~= nil then
            soundVolMultiplier = tonumber(s.soundVolume) or 1.0
        end
    end

    -- Check ONLY if the local player is entered in this vehicle (or root/carrier in modular rigs)
    local isPlayerEntered = rhm_Combine.isLocalPlayerEntered(self)

    local isTurnedOn = false
    if self.getIsTurnedOn then
        isTurnedOn = self:getIsTurnedOn()
    end
    if not isTurnedOn and self.spec_combine and self.spec_combine.isThreshing then
        isTurnedOn = true
    end
    if not isTurnedOn and self.rootVehicle and self.rootVehicle.getIsTurnedOn then
        isTurnedOn = self.rootVehicle:getIsTurnedOn()
    end

    -- If alarm disabled, muted (0%), player not in vehicle, combine turned off, game paused, or in any GUI/menu: stop active sounds
    if alarmMode == 3 or soundVolMultiplier <= 0.01 or not isPlayerEntered or not isTurnedOn or isGuiVisible or isPaused then
        if spec.samples.overloadAlarm and g_soundManager then
            if g_soundManager.getIsSamplePlaying == nil or g_soundManager:getIsSamplePlaying(spec.samples.overloadAlarm) then
                g_soundManager:stopSample(spec.samples.overloadAlarm)
            end
        end
        spec._rhmAlarmTimer = 1500
        spec._rhmAlarmBurstCount = 0
        spec._rhmAlarmPauseTimer = 0
        return
    end

    local load = (spec.data and spec.data.load) or 0
    local loss = (spec.data and spec.data.cropLoss) or 0

    -- Cabin Warning Alarm / Buzzer (Overload >= 105% or Crop Loss >= 5.0% with Tier 2+ loss sensors)
    local isStrictTierAlarm = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.tierProgressionMode == 2)
    local hasLossSensor = (not isStrictTierAlarm) or ((spec.packageLevel or 1) >= 2)
    local isLossAlarm = hasLossSensor and (loss >= 5.0)
    local isOverloadAlarm = (load >= 105)
    local isAlarmCondition = (isOverloadAlarm or isLossAlarm)

    if not isAlarmCondition then
        -- Hysteresis reset: clear pulse tracking once machine operates safely below 100% load & <4.0% loss
        if load < 100 and loss < 4.0 then
            spec._rhmAlarmBurstCount = 0
            spec._rhmAlarmPauseTimer = 0
            spec._rhmAlarmTimer = 1500
        end
        return
    end

    if not spec.samples.overloadAlarm then
        return
    end

    spec._rhmAlarmTimer = (spec._rhmAlarmTimer or 0) + dt

    if alarmMode == 1 then
        -- SMART MODE: 3 beeps burst, then 18-second pause reminder
        spec._rhmAlarmBurstCount = spec._rhmAlarmBurstCount or 0
        spec._rhmAlarmPauseTimer = spec._rhmAlarmPauseTimer or 0

        if spec._rhmAlarmPauseTimer > 0 then
            spec._rhmAlarmPauseTimer = spec._rhmAlarmPauseTimer - dt
            return
        end

        -- Interval between beeps in burst: 1800ms
        if spec._rhmAlarmTimer >= 1800 then
            spec._rhmAlarmTimer = 0
            spec._rhmAlarmBurstCount = spec._rhmAlarmBurstCount + 1

            rhm_Combine.playAlarmSample(self, spec, soundVolMultiplier)

            if spec._rhmAlarmBurstCount >= 3 then
                -- 3 beeps completed -> pause for 18 seconds before a single gentle reminder
                spec._rhmAlarmPauseTimer = 18000
                spec._rhmAlarmBurstCount = 2 -- next time, only 1 reminder beep
            end
        end
    elseif alarmMode == 2 then
        -- CONTINUOUS MODE: beeps every 2.4s as long as condition persists
        if spec._rhmAlarmTimer >= 2400 then
            spec._rhmAlarmTimer = 0
            rhm_Combine.playAlarmSample(self, spec, soundVolMultiplier)
        end
    end
end

function rhm_Combine.applySampleVolume(sample, targetVol, pitchScale, forceUpdate)
    if sample == nil then return end
    local v = math.min(1.0, math.max(0.0, tonumber(targetVol) or 1.0))
    local p = (pitchScale ~= nil) and tonumber(pitchScale) or sample.pitchScale or 1.0
    if not forceUpdate and sample._rhmLastAppliedVol ~= nil
        and math.abs(sample._rhmLastAppliedVol - v) < 0.005
        and math.abs((sample._rhmLastAppliedPitch or 1.0) - p) < 0.005 then
        return
    end
    sample._rhmLastAppliedVol = v
    sample._rhmLastAppliedPitch = p
    sample.volume = v
    sample.originalVolume = v
    sample.volumeIndoor = v
    sample.originalVolumeIndoor = v
    sample.volumeOutdoor = v
    sample.originalVolumeOutdoor = v
    sample.volumeScale = v
    sample.currentVolume = v
    sample.targetVolume = v
    if pitchScale ~= nil then
        sample.pitchScale = p
    end
    if g_soundManager then
        if RHM_DiagnosticTool and RHM_DiagnosticTool.isPerfEnabled == true then
            RHM_DiagnosticTool.perfCount("sampleAttr", 1)
        end
        if g_soundManager.setSampleVolume then
            g_soundManager:setSampleVolume(sample, v)
        end
        if g_soundManager.setSampleVolumeScale then
            g_soundManager:setSampleVolumeScale(sample, v)
        end
        if g_soundManager.updateSampleAttributes then
            g_soundManager:updateSampleAttributes(sample, true)
        end
    end
end

---EN: Updates clogging mechanical strain, slip clutch, jam, and feeder reverse sounds (client side).
function rhm_Combine.updateClogSounds(vehicle, spec, dt)
    if not spec or not spec.samples or not g_soundManager then
        return
    end

    local isGuiVisible = (g_gui ~= nil and g_gui.getIsGuiVisible ~= nil and g_gui:getIsGuiVisible())
    local isPaused = (g_currentMission ~= nil and g_currentMission.isPaused)

    local soundVolMultiplier = 1.0
    local cloggingEnabled = true
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        local s = g_realisticHarvestManager.settings
        if s.soundVolume ~= nil then
            soundVolMultiplier = tonumber(s.soundVolume) or 1.0
        end
        if s.cloggingMode == 1 then
            cloggingEnabled = false
        end
    end

    local isPlayerEntered = rhm_Combine.isLocalPlayerEntered(vehicle)

    local samples = spec.samples
    local function stopLoop(s)
        if s and g_soundManager.getIsSamplePlaying and g_soundManager:getIsSamplePlaying(s) then
            g_soundManager:stopSample(s)
        end
    end

    local function syncLoop(s, shouldPlay, relVol, pitchScale)
        if not s then return end
        if shouldPlay then
            local vol = math.min(1.0, math.max(0.0, (relVol or 1.0) * soundVolMultiplier))
            if not (g_soundManager.getIsSamplePlaying and g_soundManager:getIsSamplePlaying(s)) then
                rhm_Combine.applySampleVolume(s, vol, pitchScale or 1.0, true)
                g_soundManager:playSample(s)
            else
                rhm_Combine.applySampleVolume(s, vol, pitchScale or 1.0, false)
            end
        else
            stopLoop(s)
        end
    end

    local data = spec.data or {}
    local clogLevel = data.clogLevel or 0
    local clogState = data.clogState or 0

    if not cloggingEnabled or soundVolMultiplier <= 0.01 or isGuiVisible or isPaused or not isPlayerEntered then
        stopLoop(samples.clogStrain)
        stopLoop(samples.slipClutch)
        stopLoop(samples.feederReverse)
        spec._prevClientClogState = clogState
        return
    end

    local isReversing = (data.isClogReversing == true) or (spec.isHoldingReverseFeeder == true and ((vehicle.getLastSpeed and vehicle:getLastSpeed()) or 0) < 1.2)

    -- Trigger one-shot jam thud on transition into STATE_BLOCKED
    if clogState == 3 and (spec._prevClientClogState or 0) < 3 and samples.clogJam then
        local jamVol = math.min(1.0, math.max(0.0, soundVolMultiplier))
        if g_soundManager.stopSample then g_soundManager:stopSample(samples.clogJam) end
        rhm_Combine.applySampleVolume(samples.clogJam, jamVol, 1.0, true)
        g_soundManager:playSample(samples.clogJam)
    end
    spec._prevClientClogState = clogState

    syncLoop(samples.feederReverse, isReversing and clogLevel > 0, 0.95, 1.0)
    syncLoop(samples.slipClutch, (not isReversing) and (clogState == 2), 0.95, 1.0 + math.min(0.12, math.max(0, (clogLevel - 65) / 35) * 0.12))
    local strainVol = math.min(0.90, 0.35 + ((clogLevel - 35) / 30) * 0.55)
    local strainPitch = 0.96 + math.min(0.10, (clogLevel - 35) / 30 * 0.10)
    syncLoop(samples.clogStrain, (not isReversing) and (clogState == 1) and (clogLevel >= 35), strainVol, strainPitch)
end

-- Use the same working-cutter checks on both peers; harvesting physics remain server-only.
-- Returns (cutterIsTurnedOn, isAnyCutterLowered) in a single cutter hierarchy scan.
function rhm_Combine.getIsCutterWorking(self)
    -- Early exit: Automated helpers turning on headlands are NOT actively cutting
    if rhm_Combine.getIsHelperTurning(self) then
        return false, false
    end

    local spec = self.spec_rhm_Combine
    local spec_combine = self.spec_combine
    local hasIncomingCrop = spec and (((spec.lastRawArea or 0) > 0) or ((spec.lastLiters or 0) > 0) or ((spec._fallbackLiters or 0) > 0) or spec._isInsideAddCutterArea)

    -- If crop is actively entering the combine (or was ingested within the brief inter-pixel window), the cutter is working!
    if hasIncomingCrop or hasRecentForwardCropIntake(self) then
        return true, true
    end

    local cutterIsTurnedOn = false
    local isAnyCutterLowered = false
    local cutters = rhm_Combine.getAllAttachedCutters(self, spec and spec._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        local isFolded = rhm_Combine.isCutterFoldedForTransit(self, cutter)
        if not isFolded then
            local cutterSpec = cutter.spec_cutter
            local hasRecentCut = cutterSpec and cutterSpec.lastAreaBiggerZeroTime and g_currentMission and (cutterSpec.lastAreaBiggerZeroTime + 450 >= g_currentMission.time)
            local isLowered = rhm_Combine.getIsCutterLowered(self, cutter)
            if isLowered then
                isAnyCutterLowered = true
            end
            local isTurned = (cutter.getIsTurnedOn and cutter:getIsTurnedOn() == true)
                or (spec_combine and spec_combine.isThreshing)
                or (self.getIsTurnedOn and self:getIsTurnedOn())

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
function rhm_Combine.getIsAnyCutterTurnedOn(self)
    local spec = self and self.spec_rhm_Combine
    local spec_combine = self and self.spec_combine
    local cutters = rhm_Combine.getAllAttachedCutters(self, spec and spec._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        if cutter ~= self then
            local isFolded = rhm_Combine.isCutterFoldedForTransit(self, cutter)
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

-- EN: Called on every game tick. Runs warning checks on client, load/yield/speed calculations on server.
--     Server side: detects if thresher or cutter is off and resets HUD data accordingly.
--     Passes harvested mass and area to RHM_LoadCalculator for physics-based engine load calculation.
-- UA: Викликається кожен тік гри. Запускає перевірки попереджень на клієнті, розрахунки навантаження/врожайності/швидкості на сервері.
--     Серверна сторона: визначає якщо молотарка або жатка вимкнена і скидає дані HUD відповідно.
--     Передає зібрану масу та площу до RHM_LoadCalculator для фізичного розрахунку навантаження двигуна.
function rhm_Combine:onUpdateTick(dt, isActiveForInput, isActiveForInputIgnoreSelection, isSelected)
    local spec = self.spec_rhm_Combine
    if not spec or spec.isRhmCombine ~= true then return end

    local _perfDiag = RHM_DiagnosticTool
    local _perfT0 = (_perfDiag and _perfDiag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil

    -- EN: Client-side: update safety warnings, audio feedback, and quick trip reset hold.
    -- UA: Клієнтська сторона: оновлення попереджень безпеки, звуків та швидкого скидання одометра.
    if self.isClient then
        -- Safety release if the player exited or opened a GUI menu while holding RHM_REVERSE_FEEDER
        if spec.isHoldingReverseFeeder == true and not (self.getIsActiveForInput and self:getIsActiveForInput(true)) then
            spec.isHoldingReverseFeeder = false
            if g_server ~= nil and spec.cloggingSystem then
                spec.cloggingSystem:setPlayerReversing(self, false)
            elseif g_client and g_client:getServerConnection() then
                g_client:getServerConnection():sendEvent(RHM_ClogActionEvent.new(self, RHM_ClogActionEvent.ACTION_SET_REVERSING, false))
            end
        end
        rhm_Combine.updateWarnings(self, dt)
        rhm_Combine.updateSounds(self, dt)
        rhm_Combine.updateClogSounds(self, spec, dt)

        -- Dynamically show/hide feeder reverse F1 action prompt when strain/clog is active
        if spec.actionEvents and InputAction.RHM_REVERSE_FEEDER and spec.actionEvents[InputAction.RHM_REVERSE_FEEDER] then
            local revInfo = spec.actionEvents[InputAction.RHM_REVERSE_FEEDER]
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

                local machineKey = (RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey and RHM_HarvestTracker.getMachineKey(self)) or self.configFileName or ""
                if isDedicatedClient and g_client and g_client:getServerConnection() then
                    spec.pendingQuickTripReset = true
                    g_client:getServerConnection():sendEvent(RHM_HarvestResetTripEvent.new(farmId, self, nil, machineKey))
                else
                    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
                    if tracker then tracker:resetTripForCombine(farmId, self, nil) end
                end

                if not isDedicatedClient and g_currentMission and g_currentMission.showBlinkingWarning then
                    local msg = (g_i18n and g_i18n:hasText("rhm_trip_reset_done") and g_i18n:getText("rhm_trip_reset_done")) or "Harvest Trip Reset!"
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
        local isLocallyEntered = rhm_Combine.isLocalPlayerEntered(self)
        local carrierClient = rhm_Combine.getMotorizedCarrier(self) or self
        local isMovingClient = ((self.getLastSpeed and self:getLastSpeed()) or 0) > 0.25
            or (carrierClient ~= self and carrierClient.getLastSpeed ~= nil and carrierClient:getLastSpeed() > 0.25)
        local hasClientLimit = (spec._rhmLastMotorSpeedLimit ~= nil)

        if isLocallyEntered or isMovingClient or hasClientLimit then
            local isHelperTurning = rhm_Combine.getIsHelperTurning(self)
            local cutterIsWorking = (not isHelperTurning) and rhm_Combine.getIsCutterWorking(self)
            local isReversing = rhm_Combine.getIsVehicleReversing(self)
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
                spec._rhmClientDisengagedTime = 0
                local syncedLimit = spec.data and spec.data.recommendedSpeed
                if speedLimitEnabled and not isArcade and syncedLimit and syncedLimit > 0 and syncedLimit ~= math.huge then
                    local motor = carrierClient and carrierClient.spec_motorized and carrierClient.spec_motorized.motor
                    if motor then
                        local currentMotorLimit = motor:getSpeedLimit()
                        local prev = spec._rhmLastMotorSpeedLimit
                        if prev == nil or currentMotorLimit == nil or currentMotorLimit == math.huge
                            or math.abs(currentMotorLimit - syncedLimit) >= 0.05
                            or math.abs(prev - syncedLimit) >= 0.05 then
                            spec._rhmLastMotorSpeedLimit = syncedLimit
                            motor:setSpeedLimit(syncedLimit)
                        end
                    end
                end
            else
                local isAnyCutterLowered = false
                if not isReversing and not isHelperTurning and isThreshing and ((spec._rhmClientDisengagedTime or 0) < 2.0)
                    and (spec._rhmLastMotorSpeedLimit ~= nil) and speedLimitEnabled and not isArcade then
                    local cutters = rhm_Combine.getAllAttachedCutters(self, spec and spec._attachedCuttersBuffer)
                    for cutter, _ in pairs(cutters) do
                        if rhm_Combine.getIsCutterLowered(self, cutter) then
                            isAnyCutterLowered = true
                            break
                        end
                    end
                end

                if isAnyCutterLowered then
                    -- EN: Client grace period: maintain last governed speed limit during transient disengagement/handover
                    -- UA: Пільговий період клієнта: утримуємо останній ліміт швидкості під час тимчасового перепідключення чи маневру
                    spec._rhmClientDisengagedTime = (spec._rhmClientDisengagedTime or 0) + (dt * 0.001)
                    local motor = carrierClient and carrierClient.spec_motorized and carrierClient.spec_motorized.motor
                    if motor then
                        local currentMotorLimit = motor:getSpeedLimit()
                        if currentMotorLimit == nil or currentMotorLimit == math.huge or math.abs(currentMotorLimit - spec._rhmLastMotorSpeedLimit) >= 0.05 then
                            motor:setSpeedLimit(spec._rhmLastMotorSpeedLimit)
                        end
                    end
                else
                    spec._rhmClientDisengagedTime = nil
                    local motor = carrierClient and carrierClient.spec_motorized and carrierClient.spec_motorized.motor
                    if motor then
                        local currentMotorLimit = motor:getSpeedLimit()
                        if currentMotorLimit ~= nil and currentMotorLimit ~= math.huge then
                            motor:setSpeedLimit(math.huge)
                        end
                    end
                    spec._rhmLastMotorSpeedLimit = nil
                end
            end
        end
    end

    if not self.isServer then
        local curTurnedOn = (self.getIsTurnedOn ~= nil and self:getIsTurnedOn() == true)
            or (self.spec_combine ~= nil and self.spec_combine.isThreshing == true)
        if spec._lastClientBridgeTurnedOn ~= curTurnedOn then
            spec._lastClientBridgeTurnedOn = curTurnedOn
            rhm_Combine.syncDashboardBridge(self, spec)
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
    local isReversing = rhm_Combine.getIsVehicleReversing(self)

    -- EN: Check if combine thresher is on and driving forward; reset load if not.
    -- UA: Перевіряємо чи молотарка увімкнена і рухається вперед; скидаємо навантаження якщо ні.
    local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(self)) or self
    local isTurnedOn = (self.getIsTurnedOn and self:getIsTurnedOn())
        or (self.spec_combine and self.spec_combine.isThreshing)
        or (self.rootVehicle and self.rootVehicle.getIsTurnedOn and self.rootVehicle:getIsTurnedOn())
        or (carrier and carrier.getIsTurnedOn and carrier:getIsTurnedOn())
        or (spec and (((spec.lastRawArea or 0) > 0) or ((spec.lastLiters or 0) > 0) or spec._isInsideAddCutterArea))

    if not isTurnedOn or isReversing then
        local sys = spec.cloggingSystem
        local isOccupied = rhm_Combine.isCombineOccupiedOrActive(self, carrier)
        local isMoving = ((self.getLastSpeed and self:getLastSpeed()) or 0) > 0.35
        local clogNeedsTick = sys ~= nil and (
            sys.isPlayerReversing == true
            or (sys.reingestCooldownTimer or 0) > 0
            or (isTurnedOn and ((sys.clogLevel or 0) > 0 or (sys.clogState or 0) > 0))
        )
        local clogDirty = sys ~= nil and (
            spec._rhmDormantClogLevel ~= sys.clogLevel
            or spec._rhmDormantClogState ~= sys.clogState
        )

        -- Dormant sleep for parked/unattended combines: 0 DblSync, 0 Dirty flags, 0 reset spam
        if spec._rhmDormantIdle == true and not isOccupied and not isMoving and not isReversing and not clogNeedsTick and not clogDirty then
            if _perfT0 ~= nil then
                _perfDiag.perfSample("combineServer", (getTimeSec() - _perfT0) * 1000.0)
            end
            return
        end

        spec.isActivelyHarvesting = false
        spec._rhmCutterWasDisengaged = true
        spec._rhmTimeSinceLastHarvest = (spec._rhmTimeSinceLastHarvest or 0) + (dt * 0.001)
        -- EN: Thresher off or reversing — release motor limit and reset load calculation.
        -- UA: Молотарка вимкнена або рухається назад — відпускаємо ліміт мотора і скидаємо навантаження.
        local motorObj = rhm_Combine.getMotorizedCarrier(self)
        if motorObj and motorObj.spec_motorized and motorObj.spec_motorized.motor then
            local curLim = motorObj.spec_motorized.motor:getSpeedLimit()
            if spec._rhmLastMotorSpeedLimit ~= nil or (curLim ~= nil and curLim < 1.0) then
                motorObj.spec_motorized.motor:setSpeedLimit(math.huge)
            end
        end
        spec._rhmLastMotorSpeedLimit = nil
        spec._rhmSmoothedMotorLimit = nil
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
        if rhm_Combine.hasBunkerCrop(self) then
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
                rhm_Combine.syncCropMoistureThresholds(self, spec)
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
            rhm_Combine.clearMoistureTelemetry(spec)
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
                local hasExtIdle = (RHM_MoistureAdapter and RHM_MoistureAdapter.hasExternalPricingProvider
                    and RHM_MoistureAdapter.hasExternalPricingProvider()) or false
                local isMoistOnIdle = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)
                local mRefIdle = isRootIdle and 0.0 or ((spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0.1) and spec.tankMoisturePct or (spec.data.moisture or 0))
                if RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
                    spec.data.grainGrade = RHM_CombineMemory.computeCropQualityGrade(
                        spec.data.impurityPct, spec.data.crackedPct, mRefIdle, spec.data.moistureLimit or 14.5,
                        isRootIdle or hasExtIdle or not isMoistOnIdle)
                end
            end
        end
        rhm_Combine.updateIdleClogging(self, spec, dt, isTurnedOn)
        rhm_Combine.syncDashboardBridge(self, spec, spec._rhmDormantIdle == false)
        local isClogRev = sys ~= nil and sys.isPlayerReversing == true
        rhm_Combine.raiseThrottledDataDirty(self, spec, isClogRev, isOccupied or isMoving or isReversing, _perfDiag, _perfT0)

        if not isOccupied and not isMoving and not isReversing and not clogNeedsTick and spec.lastSyncedData and spec.lastSyncedData.load ~= nil then
            spec._rhmDormantIdle = true
            spec._rhmDormantClogLevel = sys and sys.clogLevel or 0
            spec._rhmDormantClogState = sys and sys.clogState or 0
        else
            spec._rhmDormantIdle = false
        end
        if _perfT0 ~= nil then
            _perfDiag.perfSample("combineServer", (getTimeSec() - _perfT0) * 1000.0)
        end
        return
    end
    spec._rhmDormantIdle = false

    local cutterIsTurnedOn, isAnyCutterLowered = rhm_Combine.getIsCutterWorking(self)

    -- EN: Field transit and road tracking for smart auto-reset of field trip odometer
    -- UA: Відстеження переїздів та доріг для розумного авто-скидання лічильника поля
    local dtSec = dt * 0.001
    local isHarvestingNow = cutterIsTurnedOn and ((spec.lastLiters or 0) > 0 or (spec._fallbackLiters or 0) > 0)
    if isHarvestingNow then
        spec._rhmTimeSinceLastHarvest = 0
        spec._rhmCutterWasDisengaged = false
        spec._rhmCutterDisengagedTime = 0
    elseif cutterIsTurnedOn then
        spec._rhmCutterDisengagedTime = 0
        spec._rhmTimeSinceLastHarvest = (spec._rhmTimeSinceLastHarvest or 0) + dtSec
    else
        spec._rhmCutterDisengagedTime = (spec._rhmCutterDisengagedTime or 0) + dtSec
        spec._rhmTimeSinceLastHarvest = (spec._rhmTimeSinceLastHarvest or 0) + dtSec
        if not self:getIsTurnedOn() then
            spec._rhmCutterWasDisengaged = true
        end
    end

    -- EN: Continuously refresh motorized carrier fuel reference so driving transit never leaks into harvest tickets
    -- UA: Безперервно оновлюємо показник палива носія, щоб переїзд до поля не потрапляв у лічильник збирання
    local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(self)) or self
    if carrier and carrier.getFillUnitFillLevel and carrier.spec_motorized then
        local fuelIdx = (RHM_HarvestTracker and RHM_HarvestTracker.getFuelFillUnitIndex and RHM_HarvestTracker.getFuelFillUnitIndex(carrier))
        if fuelIdx then
            local currFuel = carrier:getFillUnitFillLevel(fuelIdx) or 0
            if spec._rhmCutterWasDisengaged or (spec._rhmTimeSinceLastHarvest or 0) > 2.0 or carrier._rhmLastHarvestFuel == nil then
                carrier._rhmLastHarvestFuel = currFuel
            end
            carrier._rhmLastFuelLevel = currFuel
        end
    end

    spec._rhmRoadCheckTimer = (spec._rhmRoadCheckTimer or 0) + dt
    if spec._rhmRoadCheckTimer >= 500 then
        spec._rhmRoadCheckTimer = 0
        if spec._rhmCutterWasDisengaged or (spec._rhmTimeSinceLastHarvest or 0) > 3.0 then
            local wx, _, wz = getWorldTranslation(self.rootNode)
            local fid = 0
            if RHM_HarvestTracker and RHM_HarvestTracker.getFieldAtWorldPosition then
                local _, detectedFid = RHM_HarvestTracker.getFieldAtWorldPosition(wx, wz, self)
                fid = (detectedFid and detectedFid ~= 0 and detectedFid) or 0
            end
            if fid == 0 then
                spec._rhmTimeOutsideField = (spec._rhmTimeOutsideField or 0) + 0.5
            else
                spec._rhmTimeOutsideField = 0
            end
        else
            spec._rhmTimeOutsideField = 0
        end
    end

    local isHelperTurning = rhm_Combine.getIsHelperTurning(self)
    if isHelperTurning then
        isAnyCutterLowered = false
    end

    local isCutterGraceActive = (not isHelperTurning) and (not cutterIsTurnedOn) and (not isReversing) and isTurnedOn and isAnyCutterLowered
        and ((spec._rhmCutterDisengagedTime or 0) < 2.0)
        and ((spec._rhmTimeSinceLastHarvest or 0) < 3.0)

    if (not cutterIsTurnedOn or isHelperTurning) and not isCutterGraceActive then
        spec.isActivelyHarvesting = false
        spec._rhmCutterDisengagedTime = nil
        -- EN: Preserve steady working speed only when actively harvesting near target load (never save empty headland cruise!)
        -- UA: Зберігаємо сталу робочу швидкість лише при реальному косінні під навантаженням (ніколи не записуємо холостий хід!)
        if spec.loadCalculator and spec.loadCalculator.speedLimit and spec.loadCalculator.speedLimit > 3.5
            and (spec.loadCalculator.harvestActiveTime or 0) >= 2800
            and (spec.loadCalculator.engineLoad or 0) >= 0.60
            and (spec.loadCalculator.currentAvgMass or 0) >= 0.25 then
            local activeCrop = spec.loadCalculator.currentCrop or (spec.combineMemory and spec.combineMemory.currentCrop)
            local canonical = activeCrop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName and
                RHM_CombineSettingsDatabase:getCanonicalCropName(activeCrop) or activeCrop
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
        local motorObj = rhm_Combine.getMotorizedCarrier(self)
        if motorObj and motorObj.spec_motorized and motorObj.spec_motorized.motor then
            local currentMotorLimit = motorObj.spec_motorized.motor:getSpeedLimit()
            if currentMotorLimit ~= nil and currentMotorLimit ~= math.huge then
                motorObj.spec_motorized.motor:setSpeedLimit(math.huge)
            end
        end
        spec._rhmLastMotorSpeedLimit = nil
        spec._rhmSmoothedMotorLimit = nil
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
            local rhmSettings = g_realisticHarvestManager and g_realisticHarvestManager.settings
            local isArcadeIdle = (rhmSettings and rhmSettings.difficultyMotor == 1)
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
        if (not rhm_Combine.hasBunkerCrop(self)) and (spec._rhmTimeSinceLastHarvest or 999) > 30.0 then
            if (spec.data and (spec.data.moisture or 0) > 0.1)
                or (spec.loadCalculator and (spec.loadCalculator.currentMoisture or 0) > 0.1) then
                rhm_Combine.clearMoistureTelemetry(spec)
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
                local hasExtHdl = (RHM_MoistureAdapter and RHM_MoistureAdapter.hasExternalPricingProvider
                    and RHM_MoistureAdapter.hasExternalPricingProvider()) or false
                local isMoistOnHdl = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)
                local mRefHdl = isRootHdl and 0.0 or ((spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0.1) and spec.tankMoisturePct or (spec.data.moisture or 0))
                if RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
                    spec.data.grainGrade = RHM_CombineMemory.computeCropQualityGrade(
                        spec.data.impurityPct, spec.data.crackedPct, mRefHdl, spec.data.moistureLimit or 14.5,
                        isRootHdl or hasExtHdl or not isMoistOnHdl)
                end
            end
        end
        rhm_Combine.updateIdleClogging(self, spec, dt, isTurnedOn)
        rhm_Combine.syncDashboardBridge(self, spec)
        local isClogRev = spec.cloggingSystem ~= nil and spec.cloggingSystem.isPlayerReversing == true
        rhm_Combine.raiseThrottledDataDirty(self, spec, isClogRev, true, _perfDiag, _perfT0)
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
    --     while feeding instant cutterbar stream (spec._fallbackLiters, in phase with area) to RHM_LoadCalculator.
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
        local densityKgPerL = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter and RHM_UnitConverter.getCropDensityKgPerLiter(spec.lastFillType)) or 0.75
        cleanMassKg = liters * densityKgPerL
        flowMassKg = flowRawLiters * densityKgPerL
        flowCleanMassKg = flowCleanLiters * densityKgPerL
    end

    -- EN: Use lastRawArea (actual geometric area) for yield calculation.
    -- UA: Використовуємо lastRawArea (реальну геометричну площу) для розрахунку врожайності.
    local areaForYield = spec.lastRawArea or spec.lastArea or 0

    local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(self)) or self
    local currentSpeed = (self.getLastSpeed and self:getLastSpeed()) or 0
    if currentSpeed < 0.2 and carrier and carrier.getLastSpeed then
        currentSpeed = carrier:getLastSpeed()
    end

    -- MOISTURE: Update 3-layer sensor ONLY when crop is actively flowing into the cutterbar
    local hasLiveCropInput = (currentSpeed >= 0.5)
        and (liters > 0 or rawLiters > 0 or flowRawLiters > 0 or areaForYield > 0.01)
    if hasLiveCropInput then
        rhm_Combine.refreshMoistureTelemetry(self, spec, nil, true, false)
    elseif (not rhm_Combine.hasBunkerCrop(self)) and (spec._rhmTimeSinceLastHarvest or 999) > 30.0 then
        if (spec.data and (spec.data.moisture or 0) > 0.1)
            or (spec.loadCalculator and (spec.loadCalculator.currentMoisture or 0) > 0.1) then
            rhm_Combine.clearMoistureTelemetry(spec)
        end
    end

    local isPickupOrVine = (spec.loadCalculator and spec.loadCalculator.isPickup == true)
        or (spec.data and spec.data.isPickup == true)
        or machineType == "grape" or machineType == "olive"
    if isPickupOrVine and areaForYield <= 0 and (liters > 0 or rawLiters > 0) and currentSpeed >= 0.5 then
        local pickupWidth = (spec.loadCalculator and spec.loadCalculator.lastHeaderWidth) or (RHM_Api and RHM_Api.getWorkingWidth and RHM_Api.getWorkingWidth(self)) or 3.0
        if pickupWidth <= 0 then pickupWidth = 3.0 end
        areaForYield = pickupWidth * (currentSpeed / 3.6) * (dt * 0.001)
        spec.lastRawArea = areaForYield
        spec.lastArea = areaForYield
    end

    -- WEEDS: Retrieve live weed presence at cutter bar (throttled to 350ms intervals to preserve FPS)
    local isCutterTurnedOn = false
    local cutters = rhm_Combine.getAllAttachedCutters(self, spec and spec._attachedCuttersBuffer)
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
            spec.rawWeedRatio = rhm_Combine.getLiveWeedRatio(self)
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

    -- EN: Pass accumulated MASS to RHM_LoadCalculator (not area) — mass is the main driver now.
    -- UA: Передаємо накопичену МАСУ в RHM_LoadCalculator (не площу) — маса тепер основний показник.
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
        and (liters > 0 or flowRawLiters > 0 or (spec._rhmTimeSinceLastHarvest or 0) < 1.0)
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
        local cutters = rhm_Combine.getAllAttachedCutters(self, spec and spec._attachedCuttersBuffer)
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
                if RHM_HarvestTracker and RHM_HarvestTracker.getFieldAtWorldPosition then
                    local _, fid = RHM_HarvestTracker.getFieldAtWorldPosition(cutX, cutZ, self)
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

    -- EN: Update HUD live data table from RHM_LoadCalculator outputs.
    -- UA: Оновлюємо таблицю живих даних HUD з виводів RHM_LoadCalculator.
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
                spec.data.recommendedSpeed = spec._rhmSmoothedMotorLimit or calcLimit
                spec.data.targetSpeed = spec.data.recommendedSpeed
            else
                spec.data.recommendedSpeed = 0
                spec.data.targetSpeed = 0
            end
        else
            spec.data.recommendedSpeed = spec._rhmSmoothedMotorLimit or calcLimit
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
            if RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
                local isRootAct = (machineType == "root" or spec.data.moistureMode == "soil")
                local hasExtAct = (RHM_MoistureAdapter and RHM_MoistureAdapter.hasExternalPricingProvider
                    and RHM_MoistureAdapter.hasExternalPricingProvider()) or false
                local isMoistOnAct = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)
                local mRefAct = isRootAct and 0.0 or ((spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0.1) and spec.tankMoisturePct or (spec.data.moisture or 0))
                local mLimAct = spec.data.moistureLimit or 14.5
                spec.data.grainGrade = RHM_CombineMemory.computeCropQualityGrade(spec.data.impurityPct, spec.data.crackedPct, mRefAct, mLimAct, isRootAct or hasExtAct or not isMoistOnAct)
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
        if (not mLimit or mLimit <= 0) and RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit then
            mLimit = RHM_MoistureAdapter.getCropMoistureLimit(cropName, spec.lastFillType, mType, spec.data and spec.data.isPickup) or 14.0
        end
        local loadPct = (spec.data and spec.data.load) or (spec.loadCalculator:getEngineLoad()) or 0
        local massKgS = (spec.loadCalculator and spec.loadCalculator.rawAvgMass) or 0
        local moistPct = (spec.data and spec.data.moisture) or 0
        local strawRatio = (spec.data and spec.data.strawWetnessRatio) or 0.0
        local moistMode = (spec.data and spec.data.moistureMode) or ((mType == "root") and "soil" or "grain")
        local weedR = spec.currentWeedRatio or 0
        local effVal = (spec.loadCalculator and spec.loadCalculator.settingsEfficiency) or 1.0
        local isAiWorker = rhm_Combine.isAiWorkerActive(self)

        sys:update(
            self, dt, loadPct, massKgS, moistPct, mLimit, weedR, effVal,
            mType, tType, true, cutterIsTurnedOn, true, currentSpeed,
            isAiWorker, cloggingMode, clogSensitivity, clogFactors,
            true, strawRatio, moistMode
        )
        rhm_Combine.syncCloggingData(self, spec)

        if sys.justHitBlocked or sys.justHitSlipClutch then
            if sys.justHitBlocked then
                -- Stop attached cutters as well when drum jams hard
                local cuttersToStop = rhm_Combine.getAllAttachedCutters(self, spec._attachedCuttersBuffer)
                for cutter, _ in pairs(cuttersToStop) do
                    if cutter ~= self and cutter.setIsTurnedOn and cutter.getIsTurnedOn and cutter:getIsTurnedOn() then
                        cutter:setIsTurnedOn(false, true)
                    end
                end
                -- Immediately disengage cruise control and command full-stop braking on the carrier
                local carrierToStop = rhm_Combine.getMotorizedCarrier(self) or self.rootVehicle or self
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
                end
            end
            rhm_Combine.raiseDataDirty(self)
        end
    end

    rhm_Combine.syncDashboardBridge(self, spec)

    local isAi = rhm_Combine.isAiWorkerActive(self)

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
                if tankFillType and tankFillType ~= FillType.UNKNOWN and not rhm_Combine.isNonCropUtilityFillType(tankFillType) then
                    local tankCrop = RHM_CombineSettingsDatabase:getCropNameFromFillType(tankFillType)
                    if tankCrop and tankCrop ~= spec.combineMemory.currentCrop then
                        rhm_log(string.format("RHM [Combine]: RHM: [TICK] Hopper sync detected: %s (in tank: %d L) vs current %s", tankCrop, math.floor(tankFillLevel),
                            tostring(spec.combineMemory.currentCrop)))
                        rhm_Combine.onCropTypeChanged(self, tankCrop)
                    end
                end
            end
        end

        if spec._rhmLastAiState == nil then
            spec._rhmLastAiState = isAi
        elseif spec._rhmLastAiState ~= isAi then
            -- EN: Driver handover between player and automated helper detected on server
            -- UA: Зафіксовано передачу керування між гравцем та автоматичним помічником на сервері
            spec._rhmLastAiState = isAi
            spec._lastAiTunedCrop = nil
        end

        if isAi then
            local currentCrop = spec.combineMemory and spec.combineMemory.currentCrop
            if currentCrop and currentCrop ~= "" and spec._lastAiTunedCrop ~= currentCrop then
                spec._lastAiTunedCrop = currentCrop
                spec.combineMemory:applyAiWorkerTuning(currentCrop)
                rhm_Combine.raiseSettingsDirty(self)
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
        local motorObj = rhm_Combine.getMotorizedCarrier(self)
        local isAI = rhm_Combine.isAiWorkerActive(self)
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
                    -- EN: In Arcade mode or when speed limiting is disabled, RHM never limits or touches the motor.
                    --     Restore unconstrained limit so modded harvesters can run at any speed (e.g. 100 km/h).
                    -- UA: В режимі Аркада або з вимкненим лімітом RHM взагалі не чіпає мотор.
                    --     Скидаємо обмеження, щоб комбайни з інших модів могли рухатися з будь-якою швидкістю (напр. 100 км/год).
                    if spec._rhmLastMotorSpeedLimit ~= nil then
                        motor:setSpeedLimit(math.huge)
                        spec._rhmLastMotorSpeedLimit = nil
                    end
                    spec._rhmSmoothedMotorLimit = nil
                else
                    local ceiling = spec.loadCalculator.genuineSpeedLimit
                    if ceiling and ceiling > 0 then
                        currentLimit = math.min(currentLimit, ceiling)
                    end

                    if currentLimit and currentLimit > 0 and currentLimit ~= math.huge then
                        -- EN: Continuous frame-level hydrostatic ramping prevents chunky speed staircase steps (Classic mode or active clog braking)
                        -- UA: Безперервне пофреймове згладжування гідростатики запобігає драбинчастим ривкам (Classic або активне забивання)
                        local govSettings = g_realisticHarvestManager and g_realisticHarvestManager.settings
                        local govMode = (govSettings and govSettings.speedGovernorMode) or 1
                        local smoothed = spec._rhmSmoothedMotorLimit
                        if smoothed == nil or (govMode ~= 3 and clogLvlNow < 45.0) then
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
                        spec._rhmSmoothedMotorLimit = smoothed

                        local currentMotorLimit = motor:getSpeedLimit()
                        local prev = spec._rhmLastMotorSpeedLimit
                        if prev == nil or currentMotorLimit == nil or currentMotorLimit == math.huge
                            or math.abs(currentMotorLimit - smoothed) >= 0.05
                            or math.abs(prev - smoothed) >= 0.05 then
                            spec._rhmLastMotorSpeedLimit = smoothed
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
        rhm_Combine.raiseThrottledDataDirty(self, spec, isCombineActiveNow, true, _perfDiag, _perfT0)
    end
    if _perfT0 ~= nil then
        _perfDiag.perfSample("combineServer", (getTimeSec() - _perfT0) * 1000.0)
    end
end

-- EN: Called every frame when the player is in the combine.
--     HUD is drawn centrally in RHM_RealisticHarvestManager:draw() via hierarchy scanning,
--     so we don't draw here to avoid duplication.
-- UA: Викликається кожен кадр коли гравець в комбайні.
--     HUD малюється централізовано в RHM_RealisticHarvestManager:draw() через сканування ієрархії,
--     тому тут не малюємо — щоб уникнути дублювання.
function rhm_Combine:onDraw(isActiveForInput, isActiveForInputIgnoreSelection, isSelected)
end

-- ============================================================================
-- SAVEGAME FUNCTIONS  
-- ============================================================================

-- EN: Saves combine settings (mode, currentCrop, fan/rotor/sieve/feeder values) to the savegame XML file.
--     Directly serializes to the registered savegame XML schema.
-- UA: Зберігає налаштування комбайна (режим, поточна культура, значення вентилятора/ротора/решета/подачі) у XML файл збереження.
--     Безпосередньо записує в зареєстровану XML-схему збереження.
local NON_CROP_UTILITY_NAMES = {
    DIESEL = true,
    DEF = true,
    WATER = true,
    AIR = true,
    SILAGE_ADDITIVE = true,
    METHANE = true,
    ELECTRICCHARGE = true,
    GREASE = true,
}

function rhm_Combine.isNonCropUtilityFillType(fillTypeIndex)
    if fillTypeIndex == nil or (FillType ~= nil and fillTypeIndex == FillType.UNKNOWN) then
        return false
    end
    if FillType ~= nil then
        if fillTypeIndex == FillType.DIESEL or fillTypeIndex == FillType.DEF
            or fillTypeIndex == FillType.SILAGE_ADDITIVE or fillTypeIndex == FillType.WATER
            or fillTypeIndex == FillType.AIR or fillTypeIndex == FillType.METHANE
            or fillTypeIndex == FillType.ELECTRICCHARGE or fillTypeIndex == FillType.GREASE then
            return true
        end
    end
    if g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeNameByIndex ~= nil then
        local name = g_fillTypeManager:getFillTypeNameByIndex(fillTypeIndex)
        if type(name) == "string" and NON_CROP_UTILITY_NAMES[string.upper(name)] then
            return true
        end
    end
    return false
end

function rhm_Combine:saveToXMLFile(xmlFile, key, usedModNames)
    local spec = self.spec_rhm_Combine
    if not spec or not spec.combineMemory then return end

    local cur = key .. ".combineMemory.current"
    local mem = spec.combineMemory
    local settings = mem.currentSettings or {}

    xmlFile:setValue(cur .. "#currentCrop",        mem.currentCrop or "")
    xmlFile:setValue(cur .. "#fan",                settings.fan or 50)
    xmlFile:setValue(cur .. "#upperSieve",         settings.upperSieve or 50)
    xmlFile:setValue(cur .. "#lowerSieve",         settings.lowerSieve or 50)
    xmlFile:setValue(cur .. "#rotor",              settings.rotor or 50)
    local feederVal = settings.feeder or settings.concave or 50
    xmlFile:setValue(cur .. "#feeder",             feederVal)
    xmlFile:setValue(cur .. "#concave",            feederVal)
    xmlFile:setValue(cur .. "#threshingType",      spec.threshingType or "grain")
    if settings.chopLength ~= nil then xmlFile:setValue(cur .. "#chopLength", settings.chopLength) end
    if settings.kernelProcessor ~= nil then xmlFile:setValue(cur .. "#kernelProcessor", settings.kernelProcessor) end
    if settings.blower ~= nil then xmlFile:setValue(cur .. "#blower", settings.blower) end
    if settings.shakingIntensity ~= nil then xmlFile:setValue(cur .. "#shakingIntensity", settings.shakingIntensity) end
    xmlFile:setValue(cur .. "#targetEngineLoad",   settings.targetEngineLoad or 90)

    local isCalib = (mem.isCalibrated == true) or (mem.hasManualTuning == true) or (mem.calibratedCrops ~= nil and mem.currentCrop ~= nil and mem.calibratedCrops[mem.currentCrop] == true)
    xmlFile:setValue(cur .. "#isCalibrated",       isCalib == true)

    local calibList = {}
    if mem.calibratedCrops then
        for crop, flag in pairs(mem.calibratedCrops) do
            if flag then
                table.insert(calibList, crop)
            end
        end
    end
    if #calibList > 0 then
        xmlFile:setValue(cur .. "#calibratedCrops", table.concat(calibList, " "))
    end
    xmlFile:setValue(cur .. "#playerAutoTrim",  mem.playerAutoTrim == true)
    xmlFile:setValue(cur .. "#antiSlugEnabled", mem.antiSlugEnabled == true)
    xmlFile:setValue(cur .. "#harvestStrategy", math.max(1, math.min(3, mem.harvestStrategy or 1)))

    if spec.machineId and spec.machineId ~= "" and not spec.machineId:find("#%d+$") and not spec.machineId:find("_net%d+$") then
        xmlFile:setValue(cur .. "#machineId", spec.machineId)
    end

    -- Persist tank moisture/quality/contract ratio even if spec.trip is nil
    local tKeyTank = key .. ".trip"
    xmlFile:setValue(tKeyTank .. "#tankMoisturePct",  spec.tankMoisturePct or 0)
    xmlFile:setValue(tKeyTank .. "#tankImpurityPct",  (spec.tankImpurityPct ~= nil) and spec.tankImpurityPct or -1)
    xmlFile:setValue(tKeyTank .. "#tankCrackedPct",   (spec.tankCrackedPct ~= nil) and spec.tankCrackedPct or -1)
    xmlFile:setValue(tKeyTank .. "#tankContractRatio",spec.tankContractRatio or 0)

    -- Save active trip odometer directly in vehicles.xml
    local trip = spec.trip
    if trip then
        local tKey = key .. ".trip"
        xmlFile:setValue(tKey .. "#fieldId",          trip.fieldId or 0)
        xmlFile:setValue(tKey .. "#cropName",         trip.cropName or "--")
        xmlFile:setValue(tKey .. "#fillTypeIndex",    trip.fillTypeIndex or FillType.UNKNOWN)
        xmlFile:setValue(tKey .. "#harvestedAreaHa",  trip.harvestedAreaHa or 0)
        xmlFile:setValue(tKey .. "#harvestedLiters",  trip.harvestedLiters or 0)
        xmlFile:setValue(tKey .. "#harvestedMassKg",  trip.harvestedMassKg or 0)
        xmlFile:setValue(tKey .. "#lostLiters",       trip.lostLiters or 0)
        xmlFile:setValue(tKey .. "#lossMoney",        trip.lossMoney or 0)
        xmlFile:setValue(tKey .. "#fuelUsedL",        trip.fuelUsedL or 0)
        xmlFile:setValue(tKey .. "#sessionDuration",  trip.sessionDuration or 0)
        xmlFile:setValue(tKey .. "#efficiencyRank",   trip.efficiencyRank or "A")
        xmlFile:setValue(tKey .. "#isActive",         trip.isActive == true)
        xmlFile:setValue(tKey .. "#isContract",       trip.isContract == true)
        xmlFile:setValue(tKey .. "#avgSpeedSum",      trip.avgSpeedSum or 0)
        xmlFile:setValue(tKey .. "#avgSpeedCount",    trip.avgSpeedCount or 0)
        xmlFile:setValue(tKey .. "#avgLoadSum",       trip.avgLoadSum or 0)
        xmlFile:setValue(tKey .. "#avgLoadCount",     trip.avgLoadCount or 0)
        if trip.reasons then
            xmlFile:setValue(tKey .. ".reasons#speed",    trip.reasons.speed or 0)
            xmlFile:setValue(tKey .. ".reasons#settings", trip.reasons.settings or 0)
            xmlFile:setValue(tKey .. ".reasons#moisture", trip.reasons.moisture or 0)
            xmlFile:setValue(tKey .. ".reasons#wear",     trip.reasons.wear or 0)
            xmlFile:setValue(tKey .. ".reasons#slope",    trip.reasons.slope or 0)
        end
    end

    if spec.cloggingSystem then
        local cKey = key .. ".clog"
        xmlFile:setValue(cKey .. "#level", spec.cloggingSystem.clogLevel or 0)
        xmlFile:setValue(cKey .. "#state", spec.cloggingSystem.clogState or 0)
        xmlFile:setValue(cKey .. "#cause", spec.cloggingSystem.clogCause or 0)
    end

    rhm_log(string.format("RHM [Combine]: RHM: [SAVE] Saved combine state for %s: crop=%s, fan=%s, upper=%s, lower=%s, rotor=%s, feeder=%s, load=%s, tripLiters=%.0f", 
        self:getName() or "?",
        tostring(mem.currentCrop),
        tostring(settings.fan),
        tostring(settings.upperSieve),
        tostring(settings.lowerSieve),
        tostring(settings.rotor),
        tostring(settings.feeder),
        tostring(settings.targetEngineLoad),
        trip and trip.harvestedLiters or 0))
end

---Завантаження стану з savegame
function rhm_Combine:loadFromSavegame(savegame)
    if not savegame or not savegame.xmlFile or not savegame.key then
        return false
    end
    if savegame.resetVehicles then
        return false
    end

    local spec = self.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return false
    end

    local xmlFile = savegame.xmlFile
    local modName = g_currentModName 
        or (g_realisticHarvestManager and g_realisticHarvestManager.modName)
        or "FS25_RealisticHarvesting"

    local function readInt(path, def)
        if not xmlFile:hasProperty(path) then
            return def
        end
        local val = nil
        if xmlFile.getInt then
            val = xmlFile:getInt(path)
        elseif XMLValueType and XMLValueType.INT then
            val = xmlFile:getValue(path, XMLValueType.INT)
        else
            val = xmlFile:getValue(path)
        end
        return (val ~= nil and tonumber(val)) or def
    end

    local function readFloat(path, def)
        if not xmlFile:hasProperty(path) then
            return def
        end
        local val = nil
        if xmlFile.getFloat then
            val = xmlFile:getFloat(path)
        elseif XMLValueType and XMLValueType.FLOAT then
            val = xmlFile:getValue(path, XMLValueType.FLOAT)
        else
            val = xmlFile:getValue(path)
        end
        return (val ~= nil and tonumber(val)) or def
    end

    local function readString(path, def)
        if not xmlFile:hasProperty(path) then
            return def
        end
        local val = nil
        if xmlFile.getString then
            val = xmlFile:getString(path)
        elseif XMLValueType and XMLValueType.STRING then
            val = xmlFile:getValue(path, XMLValueType.STRING)
        else
            val = xmlFile:getValue(path)
        end
        return (val ~= nil and tostring(val)) or def
    end

    local function readBool(path, def)
        if not xmlFile:hasProperty(path) then
            return def
        end
        local val = nil
        if xmlFile.getBool then
            val = xmlFile:getBool(path)
        elseif XMLValueType and XMLValueType.BOOL then
            val = xmlFile:getValue(path, XMLValueType.BOOL)
        else
            val = xmlFile:getValue(path)
        end
        if val == nil then return def end
        if type(val) == "boolean" then return val end
        return tostring(val):lower() == "true"
    end

    local candidateKeys = {
        savegame.key .. ".combineMemory.current",
        string.format("%s.%s.rhm_Combine.combineMemory.current", savegame.key, modName),
        string.format("%s.FS25_RealisticHarvesting.rhm_Combine.combineMemory.current", savegame.key),
        string.format("%s.rhm_Combine.combineMemory.current", savegame.key),
        string.format("%s.combineMemory.current", savegame.key),
    }

    local cur = nil
    for _, path in ipairs(candidateKeys) do
        if xmlFile:hasProperty(path) then
            cur = path
            break
        end
    end

    local tripCandidateKeys = {
        savegame.key .. ".trip",
        string.format("%s.%s.rhm_Combine.trip", savegame.key, modName),
        string.format("%s.FS25_RealisticHarvesting.rhm_Combine.trip", savegame.key),
        string.format("%s.rhm_Combine.trip", savegame.key),
    }

    local tripKey = nil
    for _, path in ipairs(tripCandidateKeys) do
        if xmlFile:hasProperty(path) then
            tripKey = path
            break
        end
    end

    if not cur and not tripKey then
        rhm_log(string.format("RHM [Combine]: RHM: [LOAD] No saved combine settings or trip found for %s in savegame (tested key: %s)",
            self:getFullName() or "?", tostring(candidateKeys[2])))
        return false
    end

    if cur then
        local savedCrop = readString(cur .. "#currentCrop", "")
        if savedCrop and savedCrop ~= "" then
            spec.combineMemory.currentCrop = savedCrop
            if spec.loadCalculator then
                spec.loadCalculator.currentCrop = savedCrop
            end
        end

        local curSettings = spec.combineMemory.currentSettings
        if curSettings then
            local loadedFan = readInt(cur .. "#fan", nil)
            local loadedUpper = readInt(cur .. "#upperSieve", nil)
            local loadedLower = readInt(cur .. "#lowerSieve", nil)
            local loadedRotor = readInt(cur .. "#rotor", nil)
            local loadedFeeder = readInt(cur .. "#feeder", nil)
            local loadedConcave = readInt(cur .. "#concave", nil)
            local loadedChopLength = readInt(cur .. "#chopLength", nil)
            local loadedKernel = readInt(cur .. "#kernelProcessor", nil)
            local loadedBlower = readInt(cur .. "#blower", nil)
            local loadedShaking = readInt(cur .. "#shakingIntensity", nil)
            local loadedTargetLoad = readInt(cur .. "#targetEngineLoad", nil)

            if loadedFan ~= nil then curSettings.fan = loadedFan end
            if loadedUpper ~= nil then curSettings.upperSieve = loadedUpper end
            if loadedLower ~= nil then curSettings.lowerSieve = loadedLower end
            if loadedRotor ~= nil then curSettings.rotor = loadedRotor end
            if loadedFeeder ~= nil then
                curSettings.feeder = loadedFeeder
                curSettings.concave = loadedFeeder
            elseif loadedConcave ~= nil then
                curSettings.concave = loadedConcave
                curSettings.feeder = loadedConcave
            end
            if loadedChopLength ~= nil then curSettings.chopLength = loadedChopLength end
            if loadedKernel ~= nil then curSettings.kernelProcessor = loadedKernel end
            if loadedBlower ~= nil then curSettings.blower = loadedBlower end
            if loadedShaking ~= nil then curSettings.shakingIntensity = loadedShaking end
            if loadedTargetLoad ~= nil then curSettings.targetEngineLoad = loadedTargetLoad end

            local loadedThreshType = readString(cur .. "#threshingType", nil)
            if loadedThreshType and loadedThreshType ~= "" then
                if loadedThreshType == "forage" or loadedThreshType == "root" or loadedThreshType == "cotton" or loadedThreshType == "grape" or loadedThreshType == "olive" then
                    spec.threshingType = loadedThreshType
                else
                    spec.threshingType = "grain"
                end
                if spec.loadCalculator then spec.loadCalculator.threshingType = spec.threshingType end
                if spec.combineMemory then spec.combineMemory.threshingType = spec.threshingType end
            end
        end

        local isCalibrated = readBool(cur .. "#isCalibrated", true)
        spec.combineMemory.isCalibrated = isCalibrated
        spec.combineMemory.hasManualTuning = isCalibrated
        spec.combineMemory.calibratedCrops = spec.combineMemory.calibratedCrops or {}

        if savedCrop and savedCrop ~= "" then
            spec.combineMemory.calibratedCrops[savedCrop] = isCalibrated
            if isCalibrated then
                spec._lastAiTunedCrop = savedCrop
                spec._lastAiClientTunedCrop = savedCrop
            else
                spec._lastAiTunedCrop = nil
                spec._lastAiClientTunedCrop = nil
            end
        end

        local savedCalibCropsStr = readString(cur .. "#calibratedCrops", "")
        if savedCalibCropsStr and savedCalibCropsStr ~= "" then
            for crop in string.gmatch(savedCalibCropsStr, "%S+") do
                spec.combineMemory.calibratedCrops[crop] = true
            end
        end
        spec.combineMemory.playerAutoTrim = readBool(cur .. "#playerAutoTrim", false)
        spec.combineMemory.antiSlugEnabled = readBool(cur .. "#antiSlugEnabled", false)
        spec.combineMemory.harvestStrategy = math.max(1, math.min(3, readInt(cur .. "#harvestStrategy", 1)))

        local savedMachineId = readString(cur .. "#machineId", nil)
        if savedMachineId and savedMachineId ~= "" and not savedMachineId:find("#%d+$") and not savedMachineId:find("_net%d+$") then
            spec.machineId = savedMachineId
        end

        self._rhmSettingsLoadedFromSavegame = true

        Logging.info(string.format("RHM: [SAVEGAME] Restored %s: crop=%s (calibrated=%s)", 
            tostring(self:getFullName()),
            tostring(spec.combineMemory.currentCrop or "none"),
            tostring(spec.combineMemory.isCalibrated == true)))
    end

    if tripKey then
        local savedTrip = {
            fieldId          = readInt(tripKey .. "#fieldId", 0),
            cropName         = readString(tripKey .. "#cropName", "--"),
            fillTypeIndex    = readInt(tripKey .. "#fillTypeIndex", FillType.UNKNOWN),
            harvestedAreaHa  = readFloat(tripKey .. "#harvestedAreaHa", 0),
            harvestedLiters  = readFloat(tripKey .. "#harvestedLiters", 0),
            harvestedMassKg  = readFloat(tripKey .. "#harvestedMassKg", 0),
            lostLiters       = readFloat(tripKey .. "#lostLiters", 0),
            lossMoney        = readFloat(tripKey .. "#lossMoney", 0),
            fuelUsedL        = readFloat(tripKey .. "#fuelUsedL", 0),
            sessionDuration  = readFloat(tripKey .. "#sessionDuration", 0),
            efficiencyRank   = readString(tripKey .. "#efficiencyRank", "A"),
            isActive         = readBool(tripKey .. "#isActive", false),
            isContract       = readBool(tripKey .. "#isContract", false),
            avgSpeedSum      = readFloat(tripKey .. "#avgSpeedSum", 0),
            avgSpeedCount    = readInt(tripKey .. "#avgSpeedCount", 0),
            avgLoadSum       = readFloat(tripKey .. "#avgLoadSum", 0),
            avgLoadCount     = readInt(tripKey .. "#avgLoadCount", 0),
            reasons          = {
                speed    = readFloat(tripKey .. ".reasons#speed", 0),
                settings = readFloat(tripKey .. ".reasons#settings", 0),
                moisture = readFloat(tripKey .. ".reasons#moisture", 0),
                wear     = readFloat(tripKey .. ".reasons#wear", 0),
                slope    = readFloat(tripKey .. ".reasons#slope", 0)
            }
        }
        spec.trip = savedTrip

        local savedTankM = readFloat(tripKey .. "#tankMoisturePct", 0)
        if savedTankM ~= nil and savedTankM > 0 then
            spec.tankMoisturePct = savedTankM
        end
        local savedTankImp = readFloat(tripKey .. "#tankImpurityPct", -1)
        if savedTankImp ~= nil and savedTankImp >= 0 then
            spec.tankImpurityPct = savedTankImp
        end
        local savedTankCrk = readFloat(tripKey .. "#tankCrackedPct", -1)
        if savedTankCrk ~= nil and savedTankCrk >= 0 then
            spec.tankCrackedPct = savedTankCrk
        end
        local savedTankCont = readFloat(tripKey .. "#tankContractRatio", 0)
        if savedTankCont ~= nil and savedTankCont > 0 then
            spec.tankContractRatio = savedTankCont
        end
        if spec.data and spec.tankImpurityPct ~= nil then
            rhm_Combine.syncCropMoistureThresholds(self, spec)
            spec.data.hasQualitySupport = true
            spec.data.impurityPct = spec.tankImpurityPct
            spec.data.crackedPct = spec.tankCrackedPct or 0
            local mTypeLoad = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
            local isRootLoad = (mTypeLoad == "root" or spec.data.moistureMode == "soil")
            local hasExtLoad = (RHM_MoistureAdapter and RHM_MoistureAdapter.hasExternalPricingProvider
                and RHM_MoistureAdapter.hasExternalPricingProvider()) or false
            local isMoistLoad = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
                and g_realisticHarvestManager.settings.enableMoisture == false)
            local mRefLoad = isRootLoad and 0.0 or (spec.tankMoisturePct or 0)
            if RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
                spec.data.grainGrade = RHM_CombineMemory.computeCropQualityGrade(
                    spec.data.impurityPct, spec.data.crackedPct, mRefLoad,
                    spec.data.moistureLimit or 14.5, isRootLoad or hasExtLoad or (not isMoistLoad)
                )
            end
        end

        local farmId = self:getOwnerFarmId()
        local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
        if tracker and farmId and farmId ~= 0 then
            local farmData = tracker:getFarmData(farmId)
            if farmData then
                farmData.combineTrips = farmData.combineTrips or {}
                local machineKey = RHM_HarvestTracker.getMachineKey(self)
                if machineKey then
                    farmData.combineTrips[machineKey] = savedTrip
                end
            end
        end

        rhm_log(string.format("RHM [Combine]: RHM: [LOAD] Restored vehicle trip odometer from savegame for %s: area=%.2f ha, liters=%.0f L, fuel=%.1f L",
            self:getFullName() or "?", savedTrip.harvestedAreaHa or 0, savedTrip.harvestedLiters or 0, savedTrip.fuelUsedL or 0))
    end

    if spec.cloggingSystem then
        local cCandidateKeys = {
            savegame.key .. ".clog",
            string.format("%s.%s.rhm_Combine.clog", savegame.key, modName),
            string.format("%s.FS25_RealisticHarvesting.rhm_Combine.clog", savegame.key),
            string.format("%s.rhm_Combine.clog", savegame.key),
        }
        for _, cKey in ipairs(cCandidateKeys) do
            if xmlFile:hasProperty(cKey) then
                spec.cloggingSystem.clogLevel = math.max(0, math.min(100, readFloat(cKey .. "#level", 0) or 0))
                spec.cloggingSystem.clogState = math.max(0, math.min(3, readInt(cKey .. "#state", 0) or 0))
                spec.cloggingSystem.clogCause = math.max(0, math.min(5, readInt(cKey .. "#cause", 0) or 0))
                rhm_Combine.syncCloggingData(self, spec)
                break
            end
        end
    end

    return true
end

---Завантаження стану з savegame файлу (адаптер для сумісності)
function rhm_Combine:loadFromXMLFile(xmlFile, key, resetVehicles)
    return rhm_Combine.loadFromSavegame(self, {
        xmlFile = xmlFile,
        key = key,
        resetVehicles = resetVehicles
    })
end

-- ============================================================================
-- MULTIPLAYER SYNCHRONIZATION
-- ============================================================================

---Початкова синхронізація: Сервер пише дані коли клієнт підключається
function rhm_Combine:onWriteStream(streamId, connection)
    local spec = self.spec_rhm_Combine
    if spec and connection ~= nil then
        if spec._sentDataRevByConn then spec._sentDataRevByConn[connection] = spec._dataRev or 0 end
        if spec._sentSettingsRevByConn then spec._sentSettingsRevByConn[connection] = spec._settingsRev or 0 end
    end
    streamWriteString(streamId, spec and RHM_HarvestTracker.getMachineKey(self) or "")
    if not spec or not spec.data then
        -- Пишемо нулі якщо немає даних
        streamWriteFloat32(streamId, 0)
        streamWriteFloat32(streamId, 0)
        streamWriteFloat32(streamId, 0)
        streamWriteFloat32(streamId, 0)
        streamWriteFloat32(streamId, 0) -- hectaresPerHour
        streamWriteFloat32(streamId, 0)
        streamWriteFloat32(streamId, 0) -- yield
        streamWriteUInt8(streamId, 0)   -- overloadLevel
        streamWriteFloat32(streamId, 0) -- moisture
        streamWriteUInt8(streamId, 0)   -- weedRatio
        streamWriteFloat32(streamId, 0) -- effective horsepower
        streamWriteBool(streamId, false) -- pickup context
        streamWriteFloat32(streamId, 0) -- tutorial slope context
        streamWriteFloat32(streamId, 0) -- tutorial wear losses
        streamWriteBool(streamId, false) -- straw chopper activity
        streamWriteFloat32(streamId, 0) -- last measured yield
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
        -- RHM_CombineMemory: write defaults
        streamWriteUInt8(streamId, 50)  -- fan
        streamWriteUInt8(streamId, 50)  -- rotor
        streamWriteUInt8(streamId, 50)  -- upperSieve
        streamWriteUInt8(streamId, 50)  -- lowerSieve
        streamWriteUInt8(streamId, 50)  -- feeder
        streamWriteUInt8(streamId, 90)  -- targetEngineLoad
        streamWriteString(streamId, "")      -- currentCrop (empty = nil)
        streamWriteBool(streamId, false) -- crop calibration
        streamWriteBool(streamId, false)  -- playerAutoTrim
        streamWriteBool(streamId, false)  -- antiSlugEnabled
        streamWriteUInt8(streamId, 1)    -- harvestStrategy
        streamWriteBool(streamId, false)     -- hasTrip
        return
    end

    -- HUD data
    streamWriteFloat32(streamId, spec.data.load or 0)
    streamWriteFloat32(streamId, spec.data.cropLoss or 0)
    streamWriteFloat32(streamId, spec.data.tonPerHour or 0)
    streamWriteFloat32(streamId, spec.data.litersPerHour or 0)
    streamWriteFloat32(streamId, spec.data.hectaresPerHour or 0)
    streamWriteFloat32(streamId, spec.data.recommendedSpeed or 0)
    streamWriteFloat32(streamId, spec.data.yield or 0)
    streamWriteUInt8(streamId, spec.data.overloadLevel or 0)
    streamWriteFloat32(streamId, spec.data.moisture or 0)
    streamWriteUInt8(streamId, math.floor(math.min(100, math.max(0, (spec.data.weedRatio or 0) * 100)) + 0.5))
    local initEffHp = (spec.data.effectiveHp and spec.data.effectiveHp > 0 and spec.data.effectiveHp)
        or (spec.loadCalculator and spec.loadCalculator.lastEffectiveHp) or 0
    streamWriteFloat32(streamId, initEffHp)
    streamWriteBool(streamId, spec.data.isPickup == true)
    streamWriteFloat32(streamId, (spec.loadCalculator and spec.loadCalculator.smoothedSlopeAngle) or 0)
    streamWriteFloat32(streamId, (spec.loadCalculator and spec.loadCalculator.wearLoss) or 0)
    streamWriteBool(streamId, spec.loadCalculator and spec.loadCalculator.isStrawChopperActive == true or false)
    streamWriteFloat32(streamId, (spec.loadCalculator and spec.loadCalculator.lastValidYield) or 0)
    streamWriteFloat32(streamId, spec.data.clogLevel or 0)
    streamWriteUInt8(streamId, spec.data.clogState or 0)
    streamWriteUInt8(streamId, spec.data.clogCause or 0)
    streamWriteBool(streamId, spec.data.isClogReversing == true)
    streamWriteFloat32(streamId, spec.tankMoisturePct or 0)
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, (spec.loadCalculator and spec.loadCalculator.lastPowerBase) or spec.data.powerBaseHp or 0)) + 0.5))
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, (spec.loadCalculator and spec.loadCalculator.lastPowerHeader) or spec.data.powerHeaderHp or 0)) + 0.5))
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, (spec.loadCalculator and spec.loadCalculator.lastPowerProcess) or spec.data.powerProcessHp or 0)) + 0.5))
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, (spec.loadCalculator and spec.loadCalculator.lastPowerChopper) or spec.data.chopperPowerHp or 0)) + 0.5))
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, (spec.loadCalculator and spec.loadCalculator.lastPowerSoil) or spec.data.powerSoilHp or 0)) + 0.5))
    streamWriteInt16(streamId, math.floor(math.max(-3276, math.min(3276, (spec.loadCalculator and spec.loadCalculator.smoothedBodyRollDeg) or spec.data.bodyRollDeg or 0)) * 10 + 0.5))
    streamWriteInt16(streamId, math.floor(math.max(-3276, math.min(3276, (spec.loadCalculator and spec.loadCalculator.smoothedBodyPitchDeg) or spec.data.bodyPitchDeg or 0)) * 10 + 0.5))
    streamWriteUInt8(streamId, math.floor(math.max(0, math.min(100, (spec.data and spec.data.tailingsRatio) or 0)) + 0.5))
    streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, ((spec.data and spec.data.sepLossPct) or 0) * 10)) + 0.5))
    streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, ((spec.data and spec.data.clnLossPct) or 0) * 10)) + 0.5))
    streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, ((spec.data and spec.data.impurityPct) or 0) * 10)) + 0.5))
    streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, ((spec.data and spec.data.crackedPct) or 0) * 10)) + 0.5))
    streamWriteUInt8(streamId, (spec.tankImpurityPct ~= nil) and math.floor(math.max(0, math.min(250, spec.tankImpurityPct * 10)) + 0.5) or 255)
    streamWriteUInt8(streamId, (spec.tankCrackedPct ~= nil) and math.floor(math.max(0, math.min(250, spec.tankCrackedPct * 10)) + 0.5) or 255)
    streamWriteUInt8(streamId, math.max(0, math.min(4, spec.data.grainGrade or 0)))
    streamWriteUInt16(streamId, math.floor(math.max(0, math.min(6553.5, spec.data.fuelUsageLh or 0)) * 10 + 0.5))

    -- RHM_CombineMemory settings (sync on initial connect)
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
        for _, reason in ipairs({ "speed", "settings", "moisture", "wear", "slope" }) do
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
        -- Пропускаємо дані якщо немає spec або це не комбайн RHM
        streamReadFloat32(streamId)
        streamReadFloat32(streamId)
        streamReadFloat32(streamId)
        streamReadFloat32(streamId)
        streamReadFloat32(streamId) -- hectaresPerHour
        streamReadFloat32(streamId)
        streamReadFloat32(streamId) -- yield
        streamReadUInt8(streamId)   -- overloadLevel
        streamReadFloat32(streamId) -- moisture
        streamReadUInt8(streamId)   -- weedRatio
        streamReadFloat32(streamId) -- effective horsepower
        streamReadBool(streamId)    -- pickup context
        streamReadFloat32(streamId) -- tutorial slope context
        streamReadFloat32(streamId) -- tutorial wear losses
        streamReadBool(streamId)    -- straw chopper activity
        streamReadFloat32(streamId) -- last measured yield
        streamReadFloat32(streamId) -- clogLevel
        streamReadUInt8(streamId)   -- clogState
        streamReadUInt8(streamId)   -- clogCause
        streamReadBool(streamId)    -- isClogReversing
        streamReadFloat32(streamId) -- tankMoisturePct
        for _ = 1, 5 do streamReadUInt16(streamId) end -- powerBase/Header/Process/Chopper/Soil
        for _ = 1, 2 do streamReadInt16(streamId) end  -- bodyRoll/bodyPitch
        for _ = 1, 8 do streamReadUInt8(streamId) end  -- tailings/sep/cln/imp/crk/tankImp/tankCrk/grade
        streamReadUInt16(streamId)                     -- fuelUsageLh * 10
        -- RHM_CombineMemory defaults (skip)
        streamReadUInt8(streamId)
        streamReadUInt8(streamId)
        streamReadUInt8(streamId)
        streamReadUInt8(streamId)
        streamReadUInt8(streamId)
        streamReadUInt8(streamId)   -- targetEngineLoad
        streamReadString(streamId)
        streamReadBool(streamId)
        streamReadBool(streamId) -- playerAutoTrim
        streamReadBool(streamId) -- antiSlugEnabled
        streamReadUInt8(streamId) -- harvestStrategy
        local hasTrip = streamReadBool(streamId)
        if hasTrip then
            streamReadInt32(streamId)
            streamReadString(streamId)
            streamReadInt32(streamId)
            streamReadFloat32(streamId)
            streamReadFloat32(streamId)
            streamReadFloat32(streamId)
            streamReadFloat32(streamId)
            streamReadFloat32(streamId)
            streamReadFloat32(streamId)
            streamReadFloat32(streamId)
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

    if not spec.data then
        spec.data = {}
    end

    -- HUD data
    spec.data.load = streamReadFloat32(streamId) or 0
    spec.data.cropLoss = streamReadFloat32(streamId) or 0
    spec.data.tonPerHour = streamReadFloat32(streamId) or 0
    spec.data.litersPerHour = streamReadFloat32(streamId) or 0
    spec.data.hectaresPerHour = streamReadFloat32(streamId) or 0
    spec.data.recommendedSpeed = streamReadFloat32(streamId) or 0
    spec.data.yield = streamReadFloat32(streamId) or 0
    spec.data.overloadLevel = streamReadUInt8(streamId) or 0
    spec.data.moisture = streamReadFloat32(streamId) or 0
    spec.data.weedRatio = (streamReadUInt8(streamId) or 0) / 100.0
    spec.data.effectiveHp = streamReadFloat32(streamId) or 0
    spec.data.isPickup = streamReadBool(streamId) == true
    spec.data.slopeAngle = streamReadFloat32(streamId) or 0
    spec.data.wearLoss = streamReadFloat32(streamId) or 0
    spec.data.isStrawChopperActive = streamReadBool(streamId) == true
    spec.data.lastValidYield = streamReadFloat32(streamId) or 0
    spec.data.clogLevel = streamReadFloat32(streamId) or 0
    spec.data.clogState = streamReadUInt8(streamId) or 0
    spec.data.clogCause = streamReadUInt8(streamId) or 0
    spec.data.isClogReversing = streamReadBool(streamId) == true
    local initTankM = streamReadFloat32(streamId)
    spec.tankMoisturePct = (initTankM ~= nil and initTankM > 0.1) and initTankM or nil
    spec.data.powerBaseHp = streamReadUInt16(streamId) or 0
    spec.data.powerHeaderHp = streamReadUInt16(streamId) or 0
    spec.data.powerProcessHp = streamReadUInt16(streamId) or 0
    spec.data.chopperPowerHp = streamReadUInt16(streamId) or 0
    spec.data.powerSoilHp = streamReadUInt16(streamId) or 0
    spec.data.bodyRollDeg = (streamReadInt16(streamId) or 0) * 0.1
    spec.data.bodyPitchDeg = (streamReadInt16(streamId) or 0) * 0.1
    spec.data.tailingsRatio = streamReadUInt8(streamId) or 0
    spec.data.sepLossPct = (streamReadUInt8(streamId) or 0) * 0.1
    spec.data.clnLossPct = (streamReadUInt8(streamId) or 0) * 0.1
    spec.data.impurityPct = (streamReadUInt8(streamId) or 0) * 0.1
    spec.data.crackedPct = (streamReadUInt8(streamId) or 0) * 0.1
    local initTankImp = streamReadUInt8(streamId)
    local initTankCrk = streamReadUInt8(streamId)
    spec.tankImpurityPct = (initTankImp ~= nil and initTankImp < 255) and (initTankImp * 0.1) or nil
    spec.tankCrackedPct = (initTankCrk ~= nil and initTankCrk < 255) and (initTankCrk * 0.1) or nil
    spec.data.grainGrade = streamReadUInt8(streamId) or 0
    spec.data.fuelUsageLh = (streamReadUInt16(streamId) or 0) * 0.1
    local initMT = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
    local initQmOn = (g_realisticHarvestManager == nil or g_realisticHarvestManager.settings == nil or (g_realisticHarvestManager.settings.grainQualityMode or 3) > 1)
    spec.data.hasQualitySupport = initQmOn and (spec.data.grainGrade > 0 or initMT == "grain" or initMT == "root" or initMT == "grape" or initMT == "olive")
    if spec.loadCalculator and (spec.data.lastValidYield or 0) > 0.1 then
        spec.loadCalculator.lastValidYield = spec.data.lastValidYield
    end
    if spec.cloggingSystem then
        spec.cloggingSystem.clogLevel = spec.data.clogLevel
        spec.cloggingSystem.clogState = spec.data.clogState
        spec.cloggingSystem.clogCause = spec.data.clogCause
        spec.cloggingSystem.isPlayerReversing = (spec.data.isClogReversing == true)
    end
    rhm_Combine.notifyBlockedState(self, spec)

    -- RHM_CombineMemory settings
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

    -- Apply to combineMemory if available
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
    local hasTrip = streamReadBool(streamId)
    if hasTrip then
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
        for _, reason in ipairs({ "speed", "settings", "moisture", "wear", "slope" }) do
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
    if connection:getIsServer() then  -- Клієнт читає від сервера
        local spec = self.spec_rhm_Combine
        local _perfDiag = RHM_DiagnosticTool
        local _perfT0 = (_perfDiag and _perfDiag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil

        -- Читаємо прапорці оновлення завжди (навіть при not spec, щоб не зсунути потік на 2 біти)
        local hasDataUpdate = streamReadBool(streamId)
        local hasSettingsUpdate = streamReadBool(streamId)

        if not spec or spec.isRhmCombine == false then
            if hasDataUpdate then
                for _ = 1, 7 do streamReadFloat32(streamId) end
                streamReadUInt8(streamId)
                streamReadFloat32(streamId)
                streamReadUInt8(streamId)
                streamReadFloat32(streamId)
                streamReadBool(streamId)
                streamReadFloat32(streamId)
                streamReadFloat32(streamId)
                streamReadBool(streamId)
                streamReadFloat32(streamId)
                streamReadFloat32(streamId)
                streamReadUInt8(streamId)
                streamReadUInt8(streamId)
                streamReadBool(streamId)
                streamReadFloat32(streamId)
                for _ = 1, 5 do streamReadUInt16(streamId) end
                for _ = 1, 2 do streamReadInt16(streamId) end
                for _ = 1, 8 do streamReadUInt8(streamId) end
                streamReadUInt16(streamId) -- fuelUsageLh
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
            if not spec.data then
                spec.data = {}
            end

            -- HUD data
            spec.data.load = streamReadFloat32(streamId) or 0
            spec.data.cropLoss = streamReadFloat32(streamId) or 0
            spec.data.tonPerHour = streamReadFloat32(streamId) or 0
            spec.data.litersPerHour = streamReadFloat32(streamId) or 0
            spec.data.hectaresPerHour = streamReadFloat32(streamId) or 0
            spec.data.recommendedSpeed = streamReadFloat32(streamId) or 0
            spec.data.yield = streamReadFloat32(streamId) or 0
            spec.data.overloadLevel = streamReadUInt8(streamId) or 0
            spec.data.moisture = streamReadFloat32(streamId) or 0
            spec.data.weedRatio = (streamReadUInt8(streamId) or 0) / 100.0
            spec.data.effectiveHp = streamReadFloat32(streamId) or 0
            spec.data.isPickup = streamReadBool(streamId) == true
            spec.data.slopeAngle = streamReadFloat32(streamId) or 0
            spec.data.wearLoss = streamReadFloat32(streamId) or 0
            spec.data.isStrawChopperActive = streamReadBool(streamId) == true
            spec.data.lastValidYield = streamReadFloat32(streamId) or 0
            local prevClogState = spec.data.clogState or 0
            spec.data.clogLevel = streamReadFloat32(streamId) or 0
            spec.data.clogState = streamReadUInt8(streamId) or 0
            spec.data.clogCause = streamReadUInt8(streamId) or 0
            spec.data.isClogReversing = streamReadBool(streamId) == true
            local updTankM = streamReadFloat32(streamId)
            spec.tankMoisturePct = (updTankM ~= nil and updTankM > 0.1) and updTankM or nil
            spec.data.powerBaseHp = streamReadUInt16(streamId) or 0
            spec.data.powerHeaderHp = streamReadUInt16(streamId) or 0
            spec.data.powerProcessHp = streamReadUInt16(streamId) or 0
            spec.data.chopperPowerHp = streamReadUInt16(streamId) or 0
            spec.data.powerSoilHp = streamReadUInt16(streamId) or 0
            spec.data.bodyRollDeg = (streamReadInt16(streamId) or 0) * 0.1
            spec.data.bodyPitchDeg = (streamReadInt16(streamId) or 0) * 0.1
            spec.data.tailingsRatio = streamReadUInt8(streamId) or 0
            spec.data.sepLossPct = (streamReadUInt8(streamId) or 0) * 0.1
            spec.data.clnLossPct = (streamReadUInt8(streamId) or 0) * 0.1
            spec.data.impurityPct = (streamReadUInt8(streamId) or 0) * 0.1
            spec.data.crackedPct = (streamReadUInt8(streamId) or 0) * 0.1
            local updTankImp = streamReadUInt8(streamId)
            local updTankCrk = streamReadUInt8(streamId)
            spec.tankImpurityPct = (updTankImp ~= nil and updTankImp < 255) and (updTankImp * 0.1) or nil
            spec.tankCrackedPct = (updTankCrk ~= nil and updTankCrk < 255) and (updTankCrk * 0.1) or nil
            spec.data.grainGrade = streamReadUInt8(streamId) or 0
            spec.data.fuelUsageLh = (streamReadUInt16(streamId) or 0) * 0.1
            local updMT = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
            local updQmOn = (g_realisticHarvestManager == nil or g_realisticHarvestManager.settings == nil or (g_realisticHarvestManager.settings.grainQualityMode or 3) > 1)
            spec.data.hasQualitySupport = updQmOn and (spec.data.grainGrade > 0 or updMT == "grain" or updMT == "root" or updMT == "grape" or updMT == "olive")
            if spec.loadCalculator and (spec.data.lastValidYield or 0) > 0.1 then
                spec.loadCalculator.lastValidYield = spec.data.lastValidYield
            end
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
            if spec.cloggingSystem then
                spec.cloggingSystem.clogLevel = spec.data.clogLevel
                spec.cloggingSystem.clogState = spec.data.clogState
                spec.cloggingSystem.clogCause = spec.data.clogCause
                spec.cloggingSystem.isPlayerReversing = (spec.data.isClogReversing == true)
            end
            rhm_Combine.notifyBlockedState(self, spec)

            -- Active machine trip odometer
            local hasTrip = streamReadBool(streamId)
            if hasTrip then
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
            -- RHM_CombineMemory settings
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
end

---Постійна синхронізація: Сервер пише оновлення до клієнта
function rhm_Combine:onWriteUpdateStream(streamId, connection, dirtyMask)
    if not connection:getIsServer() then  -- Сервер пише до клієнта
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
            -- HUD data
            local data = spec.data or {}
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
            local updEffHp = (data.effectiveHp and data.effectiveHp > 0 and data.effectiveHp)
                or (spec.loadCalculator and spec.loadCalculator.lastEffectiveHp) or 0
            streamWriteFloat32(streamId, updEffHp)
            streamWriteBool(streamId, data.isPickup == true)
            streamWriteFloat32(streamId, (spec.loadCalculator and spec.loadCalculator.smoothedSlopeAngle) or 0)
            streamWriteFloat32(streamId, (spec.loadCalculator and spec.loadCalculator.wearLoss) or 0)
            streamWriteBool(streamId, spec.loadCalculator and spec.loadCalculator.isStrawChopperActive == true or false)
            streamWriteFloat32(streamId, (spec.loadCalculator and spec.loadCalculator.lastValidYield) or 0)
            streamWriteFloat32(streamId, data.clogLevel or 0)
            streamWriteUInt8(streamId, data.clogState or 0)
            streamWriteUInt8(streamId, data.clogCause or 0)
            streamWriteBool(streamId, data.isClogReversing == true)
            streamWriteFloat32(streamId, spec.tankMoisturePct or 0)
            streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, (spec.loadCalculator and spec.loadCalculator.lastPowerBase) or data.powerBaseHp or 0)) + 0.5))
            streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, (spec.loadCalculator and spec.loadCalculator.lastPowerHeader) or data.powerHeaderHp or 0)) + 0.5))
            streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, (spec.loadCalculator and spec.loadCalculator.lastPowerProcess) or data.powerProcessHp or 0)) + 0.5))
            streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, (spec.loadCalculator and spec.loadCalculator.lastPowerChopper) or data.chopperPowerHp or 0)) + 0.5))
            streamWriteUInt16(streamId, math.floor(math.max(0, math.min(65535, (spec.loadCalculator and spec.loadCalculator.lastPowerSoil) or data.powerSoilHp or 0)) + 0.5))
            streamWriteInt16(streamId, math.floor(math.max(-3276, math.min(3276, (spec.loadCalculator and spec.loadCalculator.smoothedBodyRollDeg) or data.bodyRollDeg or 0)) * 10 + 0.5))
            streamWriteInt16(streamId, math.floor(math.max(-3276, math.min(3276, (spec.loadCalculator and spec.loadCalculator.smoothedBodyPitchDeg) or data.bodyPitchDeg or 0)) * 10 + 0.5))
            streamWriteUInt8(streamId, math.floor(math.max(0, math.min(100, data.tailingsRatio or 0)) + 0.5))
            streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, (data.sepLossPct or 0) * 10)) + 0.5))
            streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, (data.clnLossPct or 0) * 10)) + 0.5))
            streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, (data.impurityPct or 0) * 10)) + 0.5))
            streamWriteUInt8(streamId, math.floor(math.max(0, math.min(250, (data.crackedPct or 0) * 10)) + 0.5))
            streamWriteUInt8(streamId, (spec.tankImpurityPct ~= nil) and math.floor(math.max(0, math.min(250, spec.tankImpurityPct * 10)) + 0.5) or 255)
            streamWriteUInt8(streamId, (spec.tankCrackedPct ~= nil) and math.floor(math.max(0, math.min(250, spec.tankCrackedPct * 10)) + 0.5) or 255)
            streamWriteUInt8(streamId, math.max(0, math.min(4, data.grainGrade or 0)))
            streamWriteUInt16(streamId, math.floor(math.max(0, math.min(6553.5, data.fuelUsageLh or 0)) * 10 + 0.5))

            -- Active machine trip odometer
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
                local reasons = trip.reasons or {}
                streamWriteFloat32(streamId, reasons.speed or 0)
                streamWriteFloat32(streamId, reasons.settings or 0)
                streamWriteFloat32(streamId, reasons.moisture or 0)
                streamWriteFloat32(streamId, reasons.wear or 0)
                streamWriteFloat32(streamId, reasons.slope or 0)
            end
        end

        if hasSettingsUpdate then
            -- RHM_CombineMemory settings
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
end

-- ============================================================================
-- INPUT MANAGEMENT
-- ============================================================================

-- Реєстрація UserActionEvents при вході в техніку
function rhm_Combine:onRegisterActionEvents(isActiveForInput, isActiveForInputIgnoreSelection)
    if self.isClient then
        local spec = self.spec_rhm_Combine
        if not spec or spec.isRhmCombine ~= true then
            return
        end
        self:clearActionEventsTable(spec.actionEvents)
        spec._lastRevPromptVisible = nil

        -- EN: Allow registration when player is inside the combine, even while an automated worker is operating it.
        -- UA: Дозволяємо реєстрацію коли гравець у комбайні, навіть якщо ним керує автоматичний водій.
        local root = (self.getRootVehicle and self:getRootVehicle()) or self.rootVehicle
        local canRegister = isActiveForInputIgnoreSelection
            or self.isActiveForInputIgnoreSelectionIgnoreAI
            or (self.getIsEntered and self:getIsEntered())
            or (root and root.getIsEntered and root:getIsEntered())

        if canRegister then
            -- Реєструємо дію Відкриття Меню (RShift+K)
            if InputAction.RHM_OPEN_MENU then
                local _, menuEventId = self:addActionEvent(spec.actionEvents, InputAction.RHM_OPEN_MENU, self, rhm_Combine.actionOpenMenu, false, true, false, true, nil, nil, true, true)
                if menuEventId then
                    g_inputBinding:setActionEventTextPriority(menuEventId, GS_PRIO_HIGH)
                    if g_i18n:hasText("input_RHM_OPEN_MENU") then
                        g_inputBinding:setActionEventText(menuEventId, g_i18n:getText("input_RHM_OPEN_MENU"))
                    end
                    g_inputBinding:setActionEventTextVisibility(menuEventId, true)
                end
            end
            -- Реєструємо дію Перемикання HUD (RShift+H)
            if InputAction.RHM_TOGGLE_HUD then
                local _, hudEventId = self:addActionEvent(spec.actionEvents, InputAction.RHM_TOGGLE_HUD, self, rhm_Combine.actionToggleHUD, false, true, false, true, nil, nil, true, true)
                if hudEventId then
                    g_inputBinding:setActionEventTextPriority(hudEventId, GS_PRIO_HIGH)
                    if g_i18n:hasText("input_RHM_TOGGLE_HUD") then
                        g_inputBinding:setActionEventText(hudEventId, g_i18n:getText("input_RHM_TOGGLE_HUD"))
                    end
                    g_inputBinding:setActionEventTextVisibility(hudEventId, true)
                end
            end
            -- Реєструємо дію Відкриття Журналу Врожаю (RShift+J)
            if InputAction.RHM_OPEN_HARVEST_MENU then
                local _, hMenuEventId = self:addActionEvent(spec.actionEvents, InputAction.RHM_OPEN_HARVEST_MENU, self, rhm_Combine.actionOpenHarvestMenu, false, true, false,
                    true, nil, nil, true, true)
                if hMenuEventId then
                    g_inputBinding:setActionEventTextPriority(hMenuEventId, GS_PRIO_NORMAL)
                    if g_i18n:hasText("input_RHM_OPEN_HARVEST_MENU") then
                        g_inputBinding:setActionEventText(hMenuEventId, g_i18n:getText("input_RHM_OPEN_HARVEST_MENU"))
                    end
                    g_inputBinding:setActionEventTextVisibility(hMenuEventId, true)
                end
            end
            -- Реєструємо дію Швидкого Скидання Одометра (Затискання RShift+R)
            if InputAction.RHM_QUICK_RESET_TRIP then
                local _, resetEventId = self:addActionEvent(spec.actionEvents, InputAction.RHM_QUICK_RESET_TRIP, self, rhm_Combine.actionQuickResetTrip, true, true, false, true, nil, nil, true, true)
                if resetEventId then
                    g_inputBinding:setActionEventTextPriority(resetEventId, GS_PRIO_LOW)
                    if g_i18n:hasText("input_RHM_QUICK_RESET_TRIP") then
                        g_inputBinding:setActionEventText(resetEventId, g_i18n:getText("input_RHM_QUICK_RESET_TRIP"))
                    end
                    g_inputBinding:setActionEventTextVisibility(resetEventId, false)
                end
            end
            -- Реєструємо дію Перемикання Курсора Миші (MMB / Middle Mouse Click)
            if InputAction.RHM_TOGGLE_MOUSE_CURSOR then
                local _, cursorEventId = self:addActionEvent(spec.actionEvents, InputAction.RHM_TOGGLE_MOUSE_CURSOR, self, rhm_Combine.actionToggleMouseCursor, false, true, false,
                    true, nil, nil, true, true)
                if cursorEventId then
                    g_inputBinding:setActionEventTextPriority(cursorEventId, GS_PRIO_NORMAL)
                    if g_i18n:hasText("input_RHM_TOGGLE_MOUSE_CURSOR") then
                        g_inputBinding:setActionEventText(cursorEventId, g_i18n:getText("input_RHM_TOGGLE_MOUSE_CURSOR"))
                    end
                    g_inputBinding:setActionEventTextVisibility(cursorEventId, true)
                end
            end
            -- Реєструємо дію Реверсу Жаткового Шнека / Барабана (Утримання RShift+B)
            if InputAction.RHM_REVERSE_FEEDER then
                local _, revEventId = self:addActionEvent(spec.actionEvents, InputAction.RHM_REVERSE_FEEDER, self, rhm_Combine.actionReverseFeeder, true, true, true, true, nil, nil, true, true)
                if revEventId then
                    g_inputBinding:setActionEventTextPriority(revEventId, GS_PRIO_HIGH)
                    if g_i18n:hasText("input_RHM_REVERSE_FEEDER") then
                        g_inputBinding:setActionEventText(revEventId, g_i18n:getText("input_RHM_REVERSE_FEEDER"))
                    end
                    g_inputBinding:setActionEventTextVisibility(revEventId, false)
                    spec._lastRevPromptVisible = false
                end
            end
            rhm_Combine.registerExternalControlActions(self, spec.actionEvents)
        end
    end
end

function rhm_Combine:actionOpenMenu(actionName, inputValue, callbackState, isAnalog)
    if g_realisticHarvestManager then
        g_realisticHarvestManager:toggleMenu(self)
    end
end

function rhm_Combine:actionOpenHarvestMenu(actionName, inputValue, callbackState, isAnalog)
    if g_realisticHarvestManager then
        g_realisticHarvestManager:showHarvestHistoryGUI(self)
    end
end

function rhm_Combine:actionQuickResetTrip(actionName, inputValue, callbackState, isAnalog)
    local spec = self.spec_rhm_Combine
    if not spec then return end
    if inputValue > 0 then
        spec.isHoldingReset = true
    else
        spec.isHoldingReset = false
        spec.resetHoldTimer = 0
        spec.resetHoldProgress = 0
    end
end

function rhm_Combine:actionToggleHUD(actionName, inputValue, callbackState, isAnalog)
    if g_realisticHarvestManager then
        g_realisticHarvestManager:toggleHUD()
    end
end

function rhm_Combine:actionToggleMouseCursor(actionName, inputValue, callbackState, isAnalog)
    if g_realisticHarvestManager then
        g_realisticHarvestManager:toggleMouseCursor(self)
    end
end

function rhm_Combine:actionReverseFeeder(actionName, inputValue, callbackState, isAnalog)
    local spec = self.spec_rhm_Combine
    if not spec or not spec.cloggingSystem then return end

    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if settings and settings.cloggingMode == 1 then
        spec.isHoldingReverseFeeder = false
        return
    end

    local isDown = (inputValue or 0) > 0
    if spec.isHoldingReverseFeeder == isDown then
        return
    end
    spec.isHoldingReverseFeeder = isDown

    if isDown then
        local cState = (spec.data and spec.data.clogState) or 0
        if cState == 3 and settings and settings.cloggingMode == 3 then
            local msg = (g_i18n and g_i18n:hasText("rhm_clog_warn_need_onfoot") and g_i18n:getText("rhm_clog_warn_need_onfoot"))
                or "Hard blockage! Exit cab and clear blockage near feeder manually!"
            if g_currentMission and g_currentMission.showBlinkingWarning then
                g_currentMission:showBlinkingWarning(msg, 2500)
            end
        elseif ((self.getLastSpeed and self:getLastSpeed()) or 0) >= 1.2 and ((spec.data and spec.data.clogLevel) or 0) > 0 then
            local msg = (g_i18n and g_i18n:hasText("rhm_clog_warn_stop_first") and g_i18n:getText("rhm_clog_warn_stop_first"))
                or "Stop the combine completely before reversing the feeder!"
            if g_currentMission and g_currentMission.showBlinkingWarning then
                g_currentMission:showBlinkingWarning(msg, 2000)
            end
        end
    end

    if g_server ~= nil then
        spec.cloggingSystem:setPlayerReversing(self, isDown)
    elseif g_client and g_client:getServerConnection() then
        g_client:getServerConnection():sendEvent(RHM_ClogActionEvent.new(self, RHM_ClogActionEvent.ACTION_SET_REVERSING, isDown))
    end
end

-- EN: Self-healing check on vehicle enter: ensure indoor cameras keep allowTranslation = false.
-- UA: Самозцілення при вході в комбайн: гарантуємо, що салонні камери мають allowTranslation = false.
function rhm_Combine:onEnterVehicle(isControlling)
    if self.isClient and self.spec_rhm_Combine ~= nil then
        rhm_Combine.syncDashboardBridge(self, self.spec_rhm_Combine, true)
    end
    if self.isClient and self.spec_enterable and self.spec_enterable.cameras then
        for _, camera in pairs(self.spec_enterable.cameras) do
            local isIndoor = camera.isInside or (camera.rotateNode ~= nil and camera.rotateNode == camera.cameraNode)
            if isIndoor then
                if camera.allowTranslation then
                    camera.allowTranslation = false
                end
                if camera.origTransX ~= nil and camera.origTransY ~= nil and camera.origTransZ ~= nil then
                    if camera.transX ~= camera.origTransX or camera.transY ~= camera.origTransY or camera.transZ ~= camera.origTransZ then
                        camera.transX = camera.origTransX
                        camera.transY = camera.origTransY
                        camera.transZ = camera.origTransZ
                        if camera.cameraNode and entityExists(camera.cameraNode) then
                            setTranslation(camera.cameraNode, camera.origTransX, camera.origTransY, camera.origTransZ)
                        end
                    end
                end
            end
        end
    end
end

-- EN: Clean up cursor, camera states, and audio when leaving the vehicle.
-- UA: Очищаємо стани курсора, камери та звуків при виході з транспортного засобу.
function rhm_Combine:onLeaveVehicle(wasEntered)
    if self.isClient then
        local spec_rhm = self.spec_rhm_Combine
        if spec_rhm then
            spec_rhm.isHoldingReverseFeeder = false
            if spec_rhm.samples and g_soundManager then
                for _, s in pairs(spec_rhm.samples) do
                    if s then g_soundManager:stopSample(s) end
                end
            end
        end
        if g_server ~= nil and spec_rhm and spec_rhm.cloggingSystem then
            spec_rhm.cloggingSystem:setPlayerReversing(self, false)
        elseif g_client and g_client:getServerConnection() and spec_rhm and spec_rhm.cloggingSystem and spec_rhm.cloggingSystem.isPlayerReversing then
            g_client:getServerConnection():sendEvent(RHM_ClogActionEvent.new(self, RHM_ClogActionEvent.ACTION_SET_REVERSING, false))
        end

        if g_realisticHarvestManager then
            if g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                g_realisticHarvestManager.calibrationGUI:close()
            end
            if g_realisticHarvestManager.isCursorVisible then
                g_realisticHarvestManager:setMouseCursorVisible(false, self)
            end
        end
        if self.spec_enterable and self.spec_enterable.cameras then
            for _, camera in pairs(self.spec_enterable.cameras) do
                camera.isRotatable = true
                local isIndoor = camera.isInside or (camera.rotateNode ~= nil and camera.rotateNode == camera.cameraNode)
                if isIndoor then
                    camera.allowTranslation = false
                    if camera.origTransX ~= nil and camera.origTransY ~= nil and camera.origTransZ ~= nil then
                        camera.transX = camera.origTransX
                        camera.transY = camera.origTransY
                        camera.transZ = camera.origTransZ
                        if camera.cameraNode and entityExists(camera.cameraNode) then
                            setTranslation(camera.cameraNode, camera.origTransX, camera.origTransY, camera.origTransZ)
                        end
                    end
                else
                    camera.allowTranslation = true
                end
                camera.allowZoom = true
                if camera.rotSpeed == 0 and camera._rhmSavedRotSpeed then
                    camera.rotSpeed = camera._rhmSavedRotSpeed
                    camera._rhmSavedRotSpeed = nil
                end
            end
        end
    end
end

-- EN: Clean up sound samples and resources when vehicle is deleted.
-- UA: Очищення звукових семплів та ресурсів при видаленні комбайна.
function rhm_Combine:onDelete()
    local spec = self.spec_rhm_Combine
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
    if self._rhmOwnsXpBridge then
        self.spec_xpCombine = nil
        self._rhmOwnsXpBridge = nil
    end
end

---EN: Resets the trip odometer for this specific combine
---UA: Скидає лічильник сесії/поля для цього конкретного комбайна
function rhm_Combine:resetTrip()
    local spec = self.spec_rhm_Combine
    if not spec then return end
    spec.trip = {
        fieldId = spec.trip and spec.trip.fieldId or 0,
        cropName = spec.trip and spec.trip.cropName or "--",
        fillTypeIndex = spec.trip and spec.trip.fillTypeIndex or FillType.UNKNOWN,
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
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    if tracker then
        local farmId = (self.getOwnerFarmId and self:getOwnerFarmId()) or 1
        local farm = tracker:getFarmData(farmId)
        local machineKey = (RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey and RHM_HarvestTracker.getMachineKey(self)) or self.configFileName or "Harvester"
        if farm and farm.combineTrips and farm.combineTrips[machineKey] then
            farm.combineTrips[machineKey] = spec.trip
        end
    end
end
