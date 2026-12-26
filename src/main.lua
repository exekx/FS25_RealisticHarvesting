-- EN: Entry point for the Realistic Harvesting mod (FS25).
--     Loads all subsystem scripts in dependency order, registers the rhm_Combine
--     specialization for all combine-type vehicles, and hooks into the game's
--     mission lifecycle (load, update, draw, mouse, delete).
-- UA: Точка входу мода Realistic Harvesting (FS25).
--     Завантажує всі підсистемні скрипти у порядку залежностей, реєструє спеціалізацію
--     rhm_Combine для всіх транспортних засобів типу комбайн, і підключається до
--     життєвого циклу місії гри (завантаження, оновлення, малювання, миша, видалення).

local modDirectory = g_currentModDirectory
local modName = g_currentModName

-- EN: Custom logging function that respects FS25 development warnings setting.
-- UA: Кастомна функція логування, яка поважає налаштування development warnings FS25.
function rhm_log(...)
    -- EN: Only print if -devWarnings is passed to the game or the game is explicitly a development build.
    -- UA: Логуємо тільки якщо грі передано -devWarnings або гра у режимі розробника.
    if g_showDevelopmentWarnings or g_isDevelopmentVersion then
        print(...)
    end
end

-- EN: Load all subsystem scripts in dependency order.
-- UA: Завантажуємо всі підсистемні скрипти у порядку залежностей.
source(modDirectory .. "src/utils/RHM_Debug.lua")
source(modDirectory .. "src/utils/RHM_DiagnosticTool.lua")
source(modDirectory .. "src/settings/RHM_Configuration.lua")
source(modDirectory .. "src/settings/RHM_SettingsManager.lua")
source(modDirectory .. "src/settings/RHM_Settings.lua")
source(modDirectory .. "src/settings/RHM_SettingsGUI.lua")
source(modDirectory .. "src/network/RHM_SettingsSyncEvent.lua")
source(modDirectory .. "src/network/RHM_SettingsSync.lua")
source(modDirectory .. "src/utils/RHM_InputUtil.lua")
source(modDirectory .. "src/utils/RHM_UnitConverter.lua")
source(modDirectory .. "src/utils/RHM_UIColors.lua")
source(modDirectory .. "src/network/RHM_MoistureSyncEvent.lua")
source(modDirectory .. "src/network/RHM_ContainerMoistureEvent.lua")
source(modDirectory .. "src/logic/RHM_MoistureSystem.lua")
source(modDirectory .. "src/integration/RHM_MoistureAdapter.lua")
source(modDirectory .. "src/logic/RHM_FieldScanner.lua")
source(modDirectory .. "src/logic/RHM_MoistureMap.lua")
source(modDirectory .. "src/settings/RHM_SettingsUI.lua")
source(modDirectory .. "src/hud/RHM_NotificationManager.lua")
source(modDirectory .. "src/hud/RHM_DraggableHUD.lua")
source(modDirectory .. "src/gui/RHM_CombineCalibrationGUI.lua")
source(modDirectory .. "src/gui/RHM_CombineOEMTerminal.lua")
source(modDirectory .. "src/data/RHM_CombineSettingsDatabase.lua")
source(modDirectory .. "src/settings/RHM_ProfileManager.lua")
source(modDirectory .. "src/settings/RHM_CombineMemory.lua")
source(modDirectory .. "src/network/RHM_CombineSettingsEvent.lua")
source(modDirectory .. "src/network/RHM_ContainerQualityEvent.lua")
source(modDirectory .. "src/network/RHM_ElevatorReceiptEvent.lua")
source(modDirectory .. "src/logic/RHM_GrainQualityManager.lua")
if RHM_GrainQualityManager and RHM_GrainQualityManager.installGlobalHooks then
    RHM_GrainQualityManager.installGlobalHooks()
end
source(modDirectory .. "src/logic/RHM_HarvestTracker.lua")
source(modDirectory .. "src/network/RHM_HarvestSyncInitialEvent.lua")
source(modDirectory .. "src/network/RHM_HarvestUpdateStatsEvent.lua")
source(modDirectory .. "src/network/RHM_HarvestResetTripEvent.lua")
source(modDirectory .. "src/network/RHM_HarvestFarmSettingsEvent.lua")
source(modDirectory .. "src/network/RHM_ClogActionEvent.lua")
source(modDirectory .. "src/gui/frames/RHM_HarvestHistoryTrip.lua")
source(modDirectory .. "src/gui/frames/RHM_HarvestHistoryFields.lua")
source(modDirectory .. "src/gui/frames/RHM_HarvestHistoryAnalytics.lua")
source(modDirectory .. "src/gui/frames/RHM_HarvestHistoryFleet.lua")
source(modDirectory .. "src/gui/frames/RHM_HarvestHistoryMoistureMap.lua")
source(modDirectory .. "src/gui/RHM_HarvestHistoryGUI.lua")
source(modDirectory .. "src/integration/RHM_ModCompatibility.lua")
source(modDirectory .. "src/integration/RHM_Api.lua")
if RHM_Api then
    getfenv(0)["RHM_API"] = RHM_Api
    getfenv(0)["RHM_Api"] = RHM_Api
end
if RHM_ModCompatibility and RHM_ModCompatibility.init then
    RHM_ModCompatibility.init()
end
source(modDirectory .. "src/logic/RHM_CloggingSystem.lua")
source(modDirectory .. "src/logic/RHM_LoadCalculator.lua")
source(modDirectory .. "src/integration/RHM_DashboardBridge.lua")
source(modDirectory .. "src/rhm_Combine.lua")
-- EN: CRITICAL: rhm_Cutter must be loaded AFTER rhm_Combine for independent header launch to work.
-- UA: КРИТИЧНО: rhm_Cutter має бути завантажений ПІСЛЯ rhm_Combine, щоб роздільний запуск жатки працював.
source(modDirectory .. "src/rhm_Cutter.lua")
source(modDirectory .. "src/RHM_RealisticHarvestManager.lua")

if RHM_ModCompatibility and RHM_ModCompatibility.registerIntegrityBaseline then
    RHM_ModCompatibility.registerIntegrityBaseline({
        { name = "RHM_LoadCalculator.getCropSpecificEnergy", tbl = RHM_LoadCalculator, key = "getCropSpecificEnergy", fn = RHM_LoadCalculator and RHM_LoadCalculator.getCropSpecificEnergy },
        { name = "RHM_LoadCalculator.calculateEngineLoad",   tbl = RHM_LoadCalculator, key = "calculateEngineLoad",   fn = RHM_LoadCalculator and RHM_LoadCalculator.calculateEngineLoad },
        { name = "RHM_LoadCalculator.calculateSpeedLimit",   tbl = RHM_LoadCalculator, key = "calculateSpeedLimit",   fn = RHM_LoadCalculator and RHM_LoadCalculator.calculateSpeedLimit },
        { name = "RHM_LoadCalculator.update",                tbl = RHM_LoadCalculator, key = "update",                fn = RHM_LoadCalculator and RHM_LoadCalculator.update },
        { name = "RHMSettings.getPowerBoost",                tbl = RHMSettings,        key = "getPowerBoost",         fn = RHMSettings and RHMSettings.getPowerBoost },
        { name = "RHMDraggableHUD.buildActiveCells",         tbl = RHMDraggableHUD,    key = "buildActiveCells",      fn = RHMDraggableHUD and RHMDraggableHUD.buildActiveCells },
    })
end

-- EN: Global reference to the main mod manager instance (nil = disabled/not loaded).
-- UA: Глобальне посилання на головний екземпляр менеджера мода (nil = вимкнено/не завантажено).
local rhm

-- EN: Returns true if the mod manager has been successfully initialized.
-- UA: Повертає true, якщо менеджер мода успішно ініціалізований.
local function isEnabled()
    return rhm ~= nil
end

-- EN: Helper to construct normalized savegame file paths with guaranteed directory separator
-- UA: Допоміжна функція для побудови нормалізованих шляхів збереження з гарантованим розділювачем директорій
local function getSavegameFilePath(saveDir, filename)
    if not saveDir or saveDir == "" then return nil end
    local cleanDir = tostring(saveDir):gsub("\\", "/")
    if not cleanDir:match("/$") then
        cleanDir = cleanDir .. "/"
    end
    return cleanDir .. filename
end

-- EN: Helper to reliably locate the active savegame folder across all game modes & dedicated servers
-- UA: Допоміжна функція для надійного визначення директорії збереження в усіх режимах гри та на виділеному сервері
local function resolveSavegameDirectory(context)
    -- Priority 1: missionInfo.savegameDirectory (authentic permanent savegame folder e.g. "savegame6")
    local saveDir = (context and context.missionInfo and context.missionInfo.savegameDirectory)
        or (g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.savegameDirectory)
    -- Priority 2: direct savegameDirectory property (fallback)
    if not saveDir or saveDir == "" or saveDir == "tempsavegame" then
        local direct = (context and context.savegameDirectory)
            or (g_currentMission and g_currentMission.savegameDirectory)
        if direct and direct ~= "" and direct ~= "tempsavegame" then
            saveDir = direct
        end
    end
    -- Priority 3: Fallback to any provided savegameDirectory
    if not saveDir or saveDir == "" then
        saveDir = (context and context.savegameDirectory)
            or (g_currentMission and g_currentMission.savegameDirectory)
    end
    return saveDir
end

-- EN: Called after the mission finishes loading.
--     Initializes unit converter bushel coefficients (requires FruitType to be available),
--     then triggers the manager's post-load routine (HUD setup, etc.).
-- UA: Викликається після завершення завантаження місії.
--     Ініціалізує коефіцієнти бушелів для конвертора одиниць (потрібен FruitType),
--     а потім запускає процедуру після завантаження менеджера (налаштування HUD тощо).
local function loadedMission(mission)
    if not isEnabled() then
        return
    end

    if mission.cancelLoading then
        return
    end

    -- EN: Initialize bushel coefficients safely (FruitType is only available after mission load).
    -- UA: Безпечно ініціалізуємо коефіцієнти бушелів (FruitType доступний тільки після завантаження місії).
    if RHM_UnitConverter and RHM_UnitConverter.initBushelCoefficients then
        RHM_UnitConverter.initBushelCoefficients()
    end

    if RHM_DiagnosticTool and RHM_DiagnosticTool.init then
        RHM_DiagnosticTool:init()
    end

    if RHM_MoistureAdapter and RHM_MoistureAdapter.initialize then
        RHM_MoistureAdapter.initialize()
    end

    -- EN: Register and localize all map fruit and fill types immediately on mission load
    -- UA: Реєструємо та локалізуємо всі типи культур та врожаїв карти одразу при завантаженні місії
    if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.initMapCrops then
        RHM_CombineSettingsDatabase:initMapCrops()
    end

    -- EN: Register unified RHM texture atlas (Help tabs, HUD telemetry, and Shift+J UI icons)
    -- UA: Реєструємо єдиний атлас іконок RHM (вкладки довідки, HUD телеметрія та іконки Shift+J)
    if mission ~= nil and mission:getIsClient() and g_overlayManager ~= nil and g_overlayManager.addTextureConfigFile ~= nil then
        if not (g_overlayManager.textureConfigs and g_overlayManager.textureConfigs["rhmUi"] ~= nil) then
            g_overlayManager:addTextureConfigFile(modDirectory .. "textures/rhm_atlas.xml", "rhmUi")
        end
    end

    rhm:onMissionLoaded()

    -- EN: Load persistent harvest trip, fleet statistics, and 3-layer moisture state on the server
    -- UA: Завантажуємо збережені дані одометра, парку техніки та 3-шарової вологості на сервері
    local isServer = (mission and mission.getIsServer and mission:getIsServer()) or (g_server ~= nil)
    local saveDir = resolveSavegameDirectory(mission)
    local moistureSys = (rhm and rhm.moistureSystem) or (g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem)
    local qualityMgr = (rhm and rhm.grainQualityManager) or (g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager)
    if isServer and saveDir then
        local xmlPath = getSavegameFilePath(saveDir, "realisticHarvestingData.xml")
        local tracker = (rhm and rhm.harvestTracker) or (g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker)
        if xmlPath and fileExists(xmlPath) and tracker then
            local xmlFile = loadXMLFile("RHM_Data", xmlPath)
            if xmlFile ~= 0 then
                tracker:loadFromXMLFile(xmlFile, "realisticHarvesting")
                if moistureSys and moistureSys.loadFromXMLFile then
                    moistureSys:loadFromXMLFile(xmlFile, "realisticHarvesting")
                end
                if qualityMgr and qualityMgr.loadFromXMLFile then
                    qualityMgr:loadFromXMLFile(xmlFile, "realisticHarvesting")
                end
                delete(xmlFile)
                rhm_log(string.format("RHM: [LOAD] Successfully restored harvest tracker data from %s", xmlPath))
            end
        else
            rhm_log(string.format("RHM: [LOAD] No existing realisticHarvestingData.xml found at %s (fresh start or first run)", tostring(xmlPath)))
        end
    end
    if isServer and moistureSys and moistureSys.onMissionLoaded then
        moistureSys:onMissionLoaded()
    end
    if qualityMgr and qualityMgr.onMissionLoaded then
        qualityMgr:onMissionLoaded()
    end

    if RHM_ModCompatibility and RHM_ModCompatibility.init then
        RHM_ModCompatibility.init()
    end

    if mission ~= nil and mission:getIsClient() and rhm ~= nil and rhm.moistureMap ~= nil and rhm.moistureMap.prewarmOnMissionLoad ~= nil then
        rhm.moistureMap:prewarmOnMissionLoad()
    end
end

-- EN: Called when the mission starts loading.
--     Creates the main manager instance and initializes the RHM_ProfileManager.
-- UA: Викликається при початку завантаження місії.
--     Створює головний екземпляр менеджера та ініціалізує RHM_ProfileManager.
local function loadMission(mission)
    if RHM_Api ~= nil then
        getfenv(0)["RHM_API"] = RHM_Api
        getfenv(0)["RHM_Api"] = RHM_Api
    end
    if rhm == nil then
        rhm = RHM_RealisticHarvestManager.new(mission, modDirectory, modName)
        -- EN: Expose manager globally so other scripts can access it via g_realisticHarvestManager.
        -- UA: Робимо менеджер глобально доступним, щоб інші скрипти могли звертатись через g_realisticHarvestManager.
        getfenv(0)["g_realisticHarvestManager"] = rhm

        rhm.profileManager = RHM_ProfileManager.new()
        rhm.profileManager:loadProfiles()
    end
end

-- EN: Called when the mission is deleted (game exit, map change).
--     Destroys the manager and removes the global reference.
-- UA: Викликається при видаленні місії (вихід з гри, зміна карти).
--     Знищує менеджер та видаляє глобальне посилання.
local function unload()
    if RHM_DiagnosticTool and RHM_DiagnosticTool.delete then
        RHM_DiagnosticTool:delete()
    end
    if rhm ~= nil then
        rhm:delete()
        rhm = nil
        getfenv(0)["g_realisticHarvestManager"] = nil
        getfenv(0)["RHM_API"] = nil
        getfenv(0)["RHM_Api"] = nil
    end
end

-- EN: Called once during type validation by the TypeManager.
--     Registers the rhm_Combine specialization and adds it to all vehicle types
--     that already have the base Combine specialization.
-- UA: Викликається один раз TypeManager при валідації типів.
--     Реєструє спеціалізацію rhm_Combine і додає її до всіх типів транспортних засобів,
--     які вже мають базову спеціалізацію Combine.
local function validateTypes(manager)
    if manager.typeName == "vehicle" then
        -- EN: Add the specialization to genuine harvesters (grain, forage, root, specialty)
        --     while strictly excluding non-combines (balers, cutting balers, mobile pelletizers, bale shredders).
        -- UA: Додаємо спеціалізацію лише до справжніх комбайнів (зернових, силосних, коренеплодів, спецтехніки),
        --     суворо виключаючи не-комбайни (тюкопреси, гранулятори, подрібнювачі тюків).
        for typeName, typeEntry in pairs(g_vehicleTypeManager:getTypes()) do
            local hasCombine = SpecializationUtil.hasSpecialization(Combine, typeEntry.specializations)
            local hasForage = (ForageHarvester ~= nil and SpecializationUtil.hasSpecialization(ForageHarvester, typeEntry.specializations))
            local hasCotton = (CottonHarvester ~= nil and SpecializationUtil.hasSpecialization(CottonHarvester, typeEntry.specializations))
                or (typeName and typeName:lower():find("cottonharvester", 1, true) ~= nil)
                or (typeEntry.specializationsByName and (typeEntry.specializationsByName["cottonharvester"] ~= nil or typeEntry.specializationsByName["cottonHarvester"] ~= nil))

            if hasCombine or hasForage or hasCotton then
                local isExcludedNonCombine = false

                if not hasCotton then
                    -- 1. Check if vehicle has Baler specialization (e.g. cutting balers like BioBaler WB-55, round/square balers)
                    if Baler ~= nil and SpecializationUtil.hasSpecialization(Baler, typeEntry.specializations) then
                        isExcludedNonCombine = true
                    end

                    -- 2. Check typeName string for known non-combine processing equipment
                    if not isExcludedNonCombine and typeName then
                        local tLower = typeName:lower()
                        if tLower:find("baler") or tLower:find("pellet") or tLower:find("premos") or tLower:find("baleshredder") or tLower:find("biobaler") then
                            isExcludedNonCombine = true
                        end
                    end

                    -- 3. Check specializationsByName / specializationNames using short spec names so auxiliary drivable helper specs never trigger false exclusion
                    if not isExcludedNonCombine then
                        local function isExcludedSpecName(sName)
                            local sLower = tostring(sName):lower()
                            local shortName = sLower:match("([^%.]+)$") or sLower
                            return shortName == "baler"
                                or shortName:sub(-5) == "baler"
                                or shortName:find("pelletizer") ~= nil
                                or shortName:find("baleshredder") ~= nil
                        end

                        if typeEntry.specializationsByName then
                            for sName, _ in pairs(typeEntry.specializationsByName) do
                                if isExcludedSpecName(sName) then
                                    isExcludedNonCombine = true
                                    break
                                end
                            end
                        end

                        if not isExcludedNonCombine and typeEntry.specializationNames then
                            for _, sName in ipairs(typeEntry.specializationNames) do
                                if isExcludedSpecName(sName) then
                                    isExcludedNonCombine = true
                                    break
                                end
                            end
                        end
                    end
                end

                if not isExcludedNonCombine then
                    g_vehicleTypeManager:addSpecialization(typeName, modName .. ".rhm_Combine")
                end
            end

            -- EN: Register rhm_Cutter specialization on all genuine cutters
            -- UA: Реєструємо спеціалізацію rhm_Cutter на всіх жатках
            local hasCutter = (Cutter ~= nil and SpecializationUtil.hasSpecialization(Cutter, typeEntry.specializations))
            local hasTurnOn = (TurnOnVehicle ~= nil and SpecializationUtil.hasSpecialization(TurnOnVehicle, typeEntry.specializations))
            if hasCutter and hasTurnOn then
                g_vehicleTypeManager:addSpecialization(typeName, modName .. ".rhm_Cutter")
            end
        end
    end
end

-- EN: Hook into the mission lifecycle using FS25's Utils.appendedFunction/prependedFunction pattern.
-- UA: Підключаємось до життєвого циклу місії через Utils.appendedFunction/prependedFunction від FS25.
Mission00.load = Utils.prependedFunction(Mission00.load, loadMission)
Mission00.loadMission00Finished = Utils.appendedFunction(Mission00.loadMission00Finished, loadedMission)
FSBaseMission.delete = Utils.appendedFunction(FSBaseMission.delete, unload)

-- EN: Helper to persist realisticHarvestingData.xml on server or career save using native GIANTS Engine XML API
-- UA: Допоміжна функція для запису realisticHarvestingData.xml через нативний GIANTS XML API (без блокованих пісочницею copyFile/deleteFile)
local lastSavedDir = nil
local lastSavedTime = 0

local function saveRealisticHarvestingData(savegameDirectory)
    if not savegameDirectory or savegameDirectory == "" then return end
    local tracker = (rhm and rhm.harvestTracker) or (g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker)
    if not tracker then return end

    local now = g_time or 0
    -- EN: Prevent duplicate saves within the same save cycle (uses real unpaused g_time so paused ESC saves never collide)
    -- UA: Запобігаємо подвійному запису протягом одного сейв-циклу (через g_time, бо mission.time стоїть на паузі в меню)
    if lastSavedDir == savegameDirectory and math.abs(now - lastSavedTime) < 1500 then
        return
    end

    if tracker.flushActiveCombineBuffers then
        tracker:flushActiveCombineBuffers()
    end

    local xmlPath = getSavegameFilePath(savegameDirectory, "realisticHarvestingData.xml")
    if not xmlPath then return end

    local xmlFile = createXMLFile("RHM_Data", xmlPath, "realisticHarvesting")
    if xmlFile ~= 0 then
        local env = g_currentMission and g_currentMission.environment
        local missionInfo = g_currentMission and g_currentMission.missionInfo
        if env then
            setXMLInt(xmlFile, "realisticHarvesting#savedYear", env.currentYear or 1)
            setXMLInt(xmlFile, "realisticHarvesting#savedDay", env.currentDay or 1)
            setXMLInt(xmlFile, "realisticHarvesting#savedPeriod", env.currentPeriod or 1)
        end
        if missionInfo and missionInfo.playTime ~= nil then
            setXMLFloat(xmlFile, "realisticHarvesting#savedPlayTime", missionInfo.playTime or 0)
        end
        tracker:saveToXMLFile(xmlFile, "realisticHarvesting")
        local moistureSys = (rhm and rhm.moistureSystem) or (g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem)
        if moistureSys and moistureSys.saveToXMLFile then
            moistureSys:saveToXMLFile(xmlFile, "realisticHarvesting")
        end
        local qualityMgr = (rhm and rhm.grainQualityManager) or (g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager)
        if qualityMgr and qualityMgr.saveToXMLFile then
            qualityMgr:saveToXMLFile(xmlFile, "realisticHarvesting")
        end
        saveXMLFile(xmlFile)
        delete(xmlFile)
        lastSavedDir = savegameDirectory
        lastSavedTime = now
        rhm_log(string.format("RHM: [SAVE] Successfully saved realisticHarvestingData.xml to %s", xmlPath))
    else
        Logging.devWarning(string.format("RHM: [SAVE] Failed to create XML file at %s", xmlPath))
    end
end

-- EN: Hook interactive menu saving (Single Player / Client Host)
-- UA: Підключаємось до збереження через меню (Одиночна гра / Клієнт-хост)
local function onSaveSavegame(self)
    local isServer = (self and self.getIsServer and self:getIsServer())
        or (g_currentMission and g_currentMission.getIsServer and g_currentMission:getIsServer())
        or (g_server ~= nil)
    local saveDir = resolveSavegameDirectory(self)
    if isServer and saveDir then
        saveRealisticHarvestingData(saveDir)
    end
end
if FSBaseMission and FSBaseMission.saveSavegame then
    FSBaseMission.saveSavegame = Utils.appendedFunction(FSBaseMission.saveSavegame, onSaveSavegame)
end
if Mission00 and Mission00.saveSavegame and Mission00.saveSavegame ~= FSBaseMission.saveSavegame then
    Mission00.saveSavegame = Utils.appendedFunction(Mission00.saveSavegame, onSaveSavegame)
end

-- EN: Hook dedicated server autosave & career XML serialization (Dedicated Server)
-- UA: Підключаємось до збереження виділеного сервера (Dedicated Server)
local function onCareerMissionInfoSaveToXMLFile(missionInfo, customSavegameDirectory)
    local isServer = (g_server ~= nil) or (g_currentMission ~= nil and g_currentMission.getIsServer ~= nil and g_currentMission:getIsServer())
    if not isServer then
        return
    end
    local saveDir = (customSavegameDirectory and customSavegameDirectory ~= "" and customSavegameDirectory)
        or resolveSavegameDirectory(missionInfo)
    if saveDir then
        saveRealisticHarvestingData(saveDir)
    end
end
if FSCareerMissionInfo and FSCareerMissionInfo.saveToXMLFile then
    FSCareerMissionInfo.saveToXMLFile = Utils.appendedFunction(FSCareerMissionInfo.saveToXMLFile, onCareerMissionInfoSaveToXMLFile)
end
if FSMissionInfo and FSMissionInfo.saveToXMLFile and FSMissionInfo.saveToXMLFile ~= FSCareerMissionInfo.saveToXMLFile then
    FSMissionInfo.saveToXMLFile = Utils.appendedFunction(FSMissionInfo.saveToXMLFile, onCareerMissionInfoSaveToXMLFile)
end

-- EN: Hook initial client state transmission in multiplayer to sync farm data & settings to joining player
-- UA: Передаємо повний стан ферм та налаштування гравцю, який приєднується до сесії мультиплеєра
local function onSendInitialClientState(mission, connection)
    local manager = rhm or g_realisticHarvestManager
    local tracker = manager and manager.harvestTracker
    if mission and connection and tracker and mission:getIsServer() and not connection:getIsServer() then
        -- Sync authoritative 3-layer moisture state before settings so moisture telemetry refreshes with live data
        if manager.moistureSystem and manager.moistureSystem.sendInitialStateToClient then
            manager.moistureSystem:sendInitialStateToClient(connection)
        end
        -- Sync active global physics & farm settings
        if manager.settings and RHM_SettingsSyncEvent then
            connection:sendEvent(RHM_SettingsSyncEvent.new(manager.settings))
        end
        -- Sync authoritative container & storage crop quality batches
        if manager.grainQualityManager and manager.grainQualityManager.sendInitialStateToClient then
            manager.grainQualityManager:sendInitialStateToClient(connection)
        end
        -- Sync all farm statistics, combine trips, and season history
        if tracker.farms then
            for farmId, farmData in pairs(tracker.farms) do
                if farmData and RHM_HarvestSyncInitialEvent then
                    connection:sendEvent(RHM_HarvestSyncInitialEvent.new(farmId, farmData))
                end
            end
        end
    end
end
FSBaseMission.sendInitialClientState = Utils.appendedFunction(FSBaseMission.sendInitialClientState, onSendInitialClientState)

-- EN: Update hook — runs every game frame to update HUD data and calibration GUI state.
--     Hooked directly onto FSBaseMission.update to avoid Mission00 superClass re-entry without sticky latches.
-- UA: Хук оновлення — виконується кожен кадр для оновлення даних HUD та стану GUI калібрування.
--     Підключається напряму до FSBaseMission.update без повторного виклику Mission00 superClass та без липких прапорців.
local function onMissionUpdate(_, dt)
    local diag = RHM_DiagnosticTool
    local perfOn = diag and diag.isPerfEnabled == true and getTimeSec ~= nil

    if rhm then
        if perfOn then
            local t0 = getTimeSec()
            rhm:update(dt)
            diag.perfSample("mgrUpdate", (getTimeSec() - t0) * 1000.0)
        else
            rhm:update(dt)
        end
    end

    if diag and diag.update then
        diag:update(dt)
    end
end
if FSBaseMission ~= nil then
    FSBaseMission.update = Utils.appendedFunction(FSBaseMission.update, onMissionUpdate)
elseif Mission00 ~= nil then
    Mission00.update = Utils.appendedFunction(Mission00.update, onMissionUpdate)
end

-- EN: Draw hook — runs every game frame to render HUD overlays.
--     IMPORTANT: renderOverlay() only works within draw callbacks, not update!
-- UA: Хук малювання — виконується кожен кадр для рендерингу HUD оверлеїв.
--     ВАЖЛИВО: renderOverlay() працює ТІЛЬКИ в draw callbacks, не в update!
local function onMissionDraw()
    local diag = RHM_DiagnosticTool
    local perfOn = diag and diag.isPerfEnabled == true and getTimeSec ~= nil

    if rhm then
        if perfOn then
            local t0 = getTimeSec()
            rhm:draw()
            diag.perfSample("mgrDraw", (getTimeSec() - t0) * 1000.0)
        else
            rhm:draw()
        end
    end

    if diag and diag.draw then
        if perfOn then
            local t0 = getTimeSec()
            diag:draw()
            diag.perfSample("diagDraw", (getTimeSec() - t0) * 1000.0)
        else
            diag:draw()
        end
    end
end
if FSBaseMission ~= nil then
    FSBaseMission.draw = Utils.appendedFunction(FSBaseMission.draw, onMissionDraw)
elseif Mission00 ~= nil then
    Mission00.draw = Utils.appendedFunction(Mission00.draw, onMissionDraw)
end

-- EN: Mouse event hook — captures mouse input for calibration GUI and HUD dragging.
--     Hooks Mission00 (or FSBaseMission fallback) to avoid recursive double delta handling.
-- UA: Хук події миші — перехоплює введення миші для GUI калібрування та перетягування HUD.
--     Підключається до Mission00 (або FSBaseMission фолбек), уникаючи подвійної обробки дельт миші.
local function onMissionMouseEvent(mission, superFunc, posX, posY, isDown, isUp, button)
    if RHM_DiagnosticTool and RHM_DiagnosticTool.mouseEvent then
        local usedDiag = RHM_DiagnosticTool:mouseEvent(posX, posY, isDown, isUp, button)
        if usedDiag then
            return true
        end
    end

    if rhm then
        local wasUsed = rhm:mouseEvent(posX, posY, isDown, isUp, button)
        if wasUsed then
            return true
        end
    end
    if superFunc ~= nil then
        return superFunc(mission, posX, posY, isDown, isUp, button)
    end
end
if Mission00 ~= nil then
    Mission00.mouseEvent = Utils.overwrittenFunction(Mission00.mouseEvent, onMissionMouseEvent)
elseif FSBaseMission ~= nil then
    FSBaseMission.mouseEvent = Utils.overwrittenFunction(FSBaseMission.mouseEvent, onMissionMouseEvent)
end

-- EN: Key event hook — captures keyboard input (e.g. ESC to close calibration GUI).
-- UA: Хук клавіатури — перехоплює клавіші (наприклад ESC для закриття GUI калібрування).
local function onMissionKeyEvent(mission, superFunc, unicode, sym, modifier, isDown)
    if rhm and rhm.keyEvent then
        local wasUsed = rhm:keyEvent(unicode, sym, modifier, isDown)
        if wasUsed then
            return true
        end
    end
    if superFunc ~= nil then
        return superFunc(mission, unicode, sym, modifier, isDown)
    end
end
if Mission00 ~= nil then
    Mission00.keyEvent = Utils.overwrittenFunction(Mission00.keyEvent, onMissionKeyEvent)
elseif FSBaseMission ~= nil then
    FSBaseMission.keyEvent = Utils.overwrittenFunction(FSBaseMission.keyEvent, onMissionKeyEvent)
end

-- EN: Suppress pause-menu toggle at load time before FSBaseMission:registerActionEvents captures the reference.
-- UA: Блокуємо відкриття меню паузи на рівні завантаження скрипту до того, як FSBaseMission:registerActionEvents зафіксує посилання.
if FSBaseMission ~= nil and FSBaseMission.onToggleMenu ~= nil then
    FSBaseMission.onToggleMenu = Utils.overwrittenFunction(
        FSBaseMission.onToggleMenu,
        function(mission, superFunc, ...)
            if rhm ~= nil and rhm.shouldSuppressPauseMenu ~= nil and rhm:shouldSuppressPauseMenu() then
                return
            end
            return superFunc(mission, ...)
        end
    )
end

if Gui ~= nil and Gui.changeScreen ~= nil then
    Gui.changeScreen = Utils.overwrittenFunction(
        Gui.changeScreen,
        function(gui, superFunc, sourceScreen, screenClass, returnScreenClass)
            if sourceScreen == nil and gui.currentGui == nil and InGameMenu ~= nil and screenClass == InGameMenu then
                if rhm ~= nil and rhm.shouldSuppressPauseMenu ~= nil and rhm:shouldSuppressPauseMenu() then
                    return nil
                end
            end
            return superFunc(gui, sourceScreen, screenClass, returnScreenClass)
        end
    )
end

-- EN: Register the specialization before vehicle types are validated.
-- UA: Реєструємо спеціалізацію до валідації типів транспортних засобів.
TypeManager.validateTypes = Utils.prependedFunction(TypeManager.validateTypes, validateTypes)
