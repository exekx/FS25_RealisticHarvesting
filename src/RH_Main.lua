-- EN: Entry point for the Realistic Harvesting mod (FS25).
--     Loads all subsystem scripts in dependency order, registers the RH_Combine
--     specialization for all combine-type vehicles, and hooks into the game's
--     mission lifecycle (load, update, draw, mouse, delete).
-- UA: Точка входу мода Realistic Harvesting (FS25).
--     Завантажує всі підсистемні скрипти у порядку залежностей, реєструє спеціалізацію
--     RH_Combine для всіх транспортних засобів типу комбайн, і підключається до
--     життєвого циклу місії гри (завантаження, оновлення, малювання, миша, видалення).

local modDirectory = g_currentModDirectory
local modName = g_currentModName

-- EN: Load all subsystem scripts in dependency order.
-- UA: Завантажуємо всі підсистемні скрипти у порядку залежностей.
source(modDirectory .. "src/utils/RH_Log.lua")
source(modDirectory .. "src/utils/RH_BitUtil.lua")
source(modDirectory .. "src/utils/RH_VehicleUtil.lua")
source(modDirectory .. "src/utils/RH_PerfProfiler.lua")
source(modDirectory .. "src/utils/RH_Diagnostics.lua")
source(modDirectory .. "src/combine/RH_CombineClassifier.lua")
source(modDirectory .. "src/settings/RH_Configuration.lua")
source(modDirectory .. "src/settings/RH_SettingsSchema.lua")
source(modDirectory .. "src/settings/RH_SettingsManager.lua")
source(modDirectory .. "src/settings/RH_Settings.lua")
source(modDirectory .. "src/core/RH_ConsoleCommands.lua")
source(modDirectory .. "src/network/RH_NetworkAuth.lua")
source(modDirectory .. "src/network/RH_SettingsSyncEvent.lua")
source(modDirectory .. "src/network/RH_SettingsSync.lua")
source(modDirectory .. "src/utils/RH_InputUtil.lua")
source(modDirectory .. "src/utils/RH_UnitConverter.lua")
source(modDirectory .. "src/ui/RH_UIColors.lua")
source(modDirectory .. "src/network/RH_MoistureSyncEvent.lua")
source(modDirectory .. "src/network/RH_ContainerMoistureEvent.lua")
source(modDirectory .. "src/moisture/RH_MoistureSystem.lua")
source(modDirectory .. "src/moisture/RH_MoistureWeatherSim.lua")
source(modDirectory .. "src/integration/RH_MoistureAdapter.lua")
source(modDirectory .. "src/handTools/RH_ProbeGrainSampler.lua")
source(modDirectory .. "src/handTools/RH_ProbeSoilSampler.lua")
source(modDirectory .. "src/handTools/RH_ProbeLcd3D.lua")
source(modDirectory .. "src/moisture/RH_FieldScanner.lua")
source(modDirectory .. "src/moisture/RH_MoistureMap.lua")
source(modDirectory .. "src/moisture/RH_FieldsOverlay.lua")
source(modDirectory .. "src/settings/RH_SettingsUI.lua")
source(modDirectory .. "src/ui/RH_UITheme.lua")
source(modDirectory .. "src/ui/RH_UIWidgets.lua")
source(modDirectory .. "src/ui/hud/RH_DiagnosticOverlay.lua")
source(modDirectory .. "src/ui/hud/RH_NotificationManager.lua")
source(modDirectory .. "src/ui/hud/RH_ProbeReportOverlay.lua")
source(modDirectory .. "src/ui/hud/RH_TutorialTriggers.lua")
source(modDirectory .. "src/ui/hud/RH_DraggableHUD.lua")
source(modDirectory .. "src/ui/hud/RH_HudDocking.lua")
source(modDirectory .. "src/ui/hud/RH_HudCellBuilder.lua")
source(modDirectory .. "src/ui/terminal/RH_CombineTerminalController.lua")
source(modDirectory .. "src/ui/terminal/RH_CombineTerminalView.lua")
source(modDirectory .. "src/ui/terminal/RH_CombineTerminalTabs.lua")
source(modDirectory .. "src/ui/terminal/RH_CombineTerminalSaveModal.lua")
source(modDirectory .. "src/ui/hud/RH_ClogClearHUD.lua")
source(modDirectory .. "src/data/RH_CombineSettingsDatabase.lua")
source(modDirectory .. "src/settings/RH_ProfileManager.lua")
source(modDirectory .. "src/settings/RH_CombineMemory.lua")
source(modDirectory .. "src/settings/RH_CalibrationSolver.lua")
source(modDirectory .. "src/network/RH_CombineSettingsEvent.lua")
source(modDirectory .. "src/network/RH_ContainerQualityEvent.lua")
source(modDirectory .. "src/network/RH_ElevatorReceiptEvent.lua")
source(modDirectory .. "src/quality/RH_GrainQualityManager.lua")
source(modDirectory .. "src/quality/RH_GrainQualityHooks.lua")
if RH_GrainQualityManager and RH_GrainQualityManager.installGlobalHooks then
    RH_GrainQualityManager.installGlobalHooks()
end
source(modDirectory .. "src/analytics/RH_HarvestTracker.lua")
source(modDirectory .. "src/analytics/RH_FieldOwnership.lua")
source(modDirectory .. "src/analytics/RH_FieldClustering.lua")
source(modDirectory .. "src/analytics/RH_FleetRegistry.lua")
source(modDirectory .. "src/analytics/RH_TripProcessor.lua")
source(modDirectory .. "src/analytics/RH_FieldAnalytics.lua")
source(modDirectory .. "src/analytics/RH_HarvestPersistence.lua")
source(modDirectory .. "src/network/RH_HarvestSyncInitialEvent.lua")
source(modDirectory .. "src/network/RH_HarvestUpdateStatsEvent.lua")
source(modDirectory .. "src/network/RH_HarvestResetTripEvent.lua")
source(modDirectory .. "src/network/RH_HarvestFarmSettingsEvent.lua")
source(modDirectory .. "src/network/RH_ClogActionEvent.lua")
source(modDirectory .. "src/ui/history/RH_TripResolver.lua")
source(modDirectory .. "src/ui/history/frames/RH_HarvestHistoryTrip.lua")
source(modDirectory .. "src/ui/history/RH_FieldsFormatters.lua")
source(modDirectory .. "src/ui/history/frames/RH_HarvestHistoryFields.lua")
source(modDirectory .. "src/ui/history/RH_FieldsDataBuilder.lua")
source(modDirectory .. "src/ui/history/RH_FieldsDossierView.lua")
source(modDirectory .. "src/ui/history/frames/RH_HarvestHistoryAnalytics.lua")
source(modDirectory .. "src/ui/history/frames/RH_HarvestHistoryFleet.lua")
source(modDirectory .. "src/ui/history/RH_FleetDataCollector.lua")
source(modDirectory .. "src/ui/history/frames/RH_HarvestHistoryMoistureMap.lua")
source(modDirectory .. "src/ui/history/RH_HarvestHistoryGUI.lua")
source(modDirectory .. "src/integration/RH_ModCompatibility.lua")
local function getModExportEnv()
    return (getfenv ~= nil and getfenv(0)) or _G
end

local function publishApiGlobals(api)
    if api == nil then return end
    local env = getModExportEnv()
    if env ~= nil then
        env["RH_Api"]  = api
        env["RH_API"]  = api
        env["RHM_Api"] = api
        env["RHM_API"] = api
    end
    RHM_Api = api
end

local function clearApiGlobals()
    local env = getModExportEnv()
    if env ~= nil then
        env["RH_Api"]  = nil
        env["RH_API"]  = nil
        env["RHM_Api"] = nil
        env["RHM_API"] = nil
    end
    RHM_Api = nil
end

source(modDirectory .. "src/integration/RH_Api.lua")
if RH_Api then
    publishApiGlobals(RH_Api)
end
if RH_Settings then
    -- Legacy settings table compatibility alias for external integrations
    RHMSettings = RH_Settings
end
if RH_ModCompatibility and RH_ModCompatibility.init then
    RH_ModCompatibility.init()
end
source(modDirectory .. "src/physics/RH_CloggingSystem.lua")
source(modDirectory .. "src/physics/RH_LoadCalculator.lua")
source(modDirectory .. "src/physics/RH_MachineSpecResolver.lua")
source(modDirectory .. "src/physics/RH_PowerBalance.lua")
source(modDirectory .. "src/physics/RH_SpeedGovernor.lua")
source(modDirectory .. "src/physics/RH_LossAndSlopeModel.lua")
source(modDirectory .. "src/physics/RH_ProductivityMeter.lua")
source(modDirectory .. "src/integration/RH_DashboardBridge.lua")
source(modDirectory .. "src/combine/RH_Combine.lua")
source(modDirectory .. "src/combine/RH_CombineMotion.lua")
source(modDirectory .. "src/combine/RH_CombineEnvironment.lua")
source(modDirectory .. "src/combine/RH_CombineTelemetry.lua")
source(modDirectory .. "src/combine/RH_CombineIntake.lua")
source(modDirectory .. "src/combine/RH_CombinePhysicsHooks.lua")
source(modDirectory .. "src/combine/RH_CombineAudio.lua")
source(modDirectory .. "src/combine/RH_CombineTick.lua")
source(modDirectory .. "src/combine/RH_CombinePersistence.lua")
source(modDirectory .. "src/combine/RH_CombineNetwork.lua")
source(modDirectory .. "src/combine/RH_CombineInput.lua")
-- EN: CRITICAL: RH_Cutter must be loaded AFTER RH_Combine for independent header launch to work.
-- UA: КРИТИЧНО: RH_Cutter має бути завантажений ПІСЛЯ RH_Combine, щоб роздільний запуск жатки працював.
source(modDirectory .. "src/combine/RH_CutterReverseEffect.lua")
source(modDirectory .. "src/combine/RH_Cutter.lua")
source(modDirectory .. "src/core/RH_HarvestManager.lua")

if RH_ModCompatibility and RH_ModCompatibility.registerIntegrityBaseline then
    RH_ModCompatibility.registerIntegrityBaseline({
        { name = "RH_LoadCalculator.getCropSpecificEnergy", tbl = RH_LoadCalculator, key = "getCropSpecificEnergy", fn = RH_LoadCalculator and RH_LoadCalculator.getCropSpecificEnergy },
        { name = "RH_LoadCalculator.calculateEngineLoad",   tbl = RH_LoadCalculator, key = "calculateEngineLoad",   fn = RH_LoadCalculator and RH_LoadCalculator.calculateEngineLoad },
        { name = "RH_LoadCalculator.calculateSpeedLimit",   tbl = RH_LoadCalculator, key = "calculateSpeedLimit",   fn = RH_LoadCalculator and RH_LoadCalculator.calculateSpeedLimit },
        { name = "RH_LoadCalculator.update",                tbl = RH_LoadCalculator, key = "update",                fn = RH_LoadCalculator and RH_LoadCalculator.update },
        { name = "RH_Settings.getPowerBoost",                tbl = RH_Settings,        key = "getPowerBoost",         fn = RH_Settings and RH_Settings.getPowerBoost },
        { name = "RH_DraggableHUD.buildActiveCells",         tbl = RH_DraggableHUD,    key = "buildActiveCells",      fn = RH_DraggableHUD and RH_DraggableHUD.buildActiveCells },
    })
end

-- EN: Global reference to the main mod manager instance (nil = disabled/not loaded).
-- UA: Глобальне посилання на головний екземпляр менеджера мода (nil = вимкнено/не завантажено).
local rh

-- EN: Returns true if the mod manager has been successfully initialized.
-- UA: Повертає true, якщо менеджер мода успішно ініціалізований.
local function isEnabled()
    return rh ~= nil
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
    if RH_UnitConverter and RH_UnitConverter.initBushelCoefficients then
        RH_UnitConverter.initBushelCoefficients()
    end

    if RH_DiagnosticTool and RH_DiagnosticTool.init then
        RH_DiagnosticTool:init()
    end

    if RH_MoistureAdapter and RH_MoistureAdapter.initialize then
        RH_MoistureAdapter.initialize()
    end

    -- EN: Register and localize all map fruit and fill types immediately on mission load
    -- UA: Реєструємо та локалізуємо всі типи культур та врожаїв карти одразу при завантаженні місії
    if RH_CombineSettingsDatabase and RH_CombineSettingsDatabase.initMapCrops then
        RH_CombineSettingsDatabase:initMapCrops()
    end

    -- EN: Register unified RH texture atlas (Help tabs, HUD telemetry, and Shift+J UI icons)
    -- UA: Реєструємо єдиний атлас іконок RH (вкладки довідки, HUD телеметрія та іконки Shift+J)
    if g_dedicatedServer == nil and mission ~= nil and mission:getIsClient() and g_overlayManager ~= nil and g_overlayManager.addTextureConfigFile ~= nil then
        if not (g_overlayManager.textureConfigs and g_overlayManager.textureConfigs["rhUi"] ~= nil) then
            g_overlayManager:addTextureConfigFile(modDirectory .. "textures/rh_atlas.xml", "rhUi")
        end
    end

    rh:onMissionLoaded()

    -- EN: Load persistent harvest trip, fleet statistics, and 3-layer moisture state on the server
    -- UA: Завантажуємо збережені дані одометра, парку техніки та 3-шарової вологості на сервері
    local isServer = (mission and mission.getIsServer and mission:getIsServer()) or (g_server ~= nil)
    local saveDir = resolveSavegameDirectory(mission)
    local moistureSys = (rh and rh.moistureSystem) or (g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem)
    local qualityMgr = (rh and rh.grainQualityManager) or (g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager)
    if isServer and saveDir then
        local xmlPath = getSavegameFilePath(saveDir, "realisticHarvestingData.xml")
        local tracker = (rh and rh.harvestTracker) or (g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker)
        if xmlPath and fileExists(xmlPath) and tracker then
            local xmlFile = loadXMLFile("RH_Data", xmlPath)
            if xmlFile ~= 0 then
                tracker:loadFromXMLFile(xmlFile, "realisticHarvesting")
                if moistureSys and moistureSys.loadFromXMLFile then
                    moistureSys:loadFromXMLFile(xmlFile, "realisticHarvesting")
                end
                if qualityMgr and qualityMgr.loadFromXMLFile then
                    qualityMgr:loadFromXMLFile(xmlFile, "realisticHarvesting")
                end
                delete(xmlFile)
                rh_log(string.format("RH: [LOAD] Successfully restored harvest tracker data from %s", xmlPath))
            end
        else
            rh_log(string.format("RH: [LOAD] No existing realisticHarvestingData.xml found at %s (fresh start or first run)", tostring(xmlPath)))
        end
    end
    if isServer and moistureSys and moistureSys.onMissionLoaded then
        moistureSys:onMissionLoaded()
    end
    if qualityMgr and qualityMgr.onMissionLoaded then
        qualityMgr:onMissionLoaded()
    end

    if RH_ModCompatibility and RH_ModCompatibility.init then
        RH_ModCompatibility.init()
    end

    if g_dedicatedServer == nil and mission ~= nil and mission:getIsClient() and rh ~= nil and rh.moistureMap ~= nil and rh.moistureMap.prewarmOnMissionLoad ~= nil then
        rh.moistureMap:prewarmOnMissionLoad()
    end
end

-- EN: Called when the mission starts loading.
--     Creates the main manager instance and initializes the RH_ProfileManager.
-- UA: Викликається при початку завантаження місії.
--     Створює головний екземпляр менеджера та ініціалізує RH_ProfileManager.
local function loadMission(mission)
    if RH_Api ~= nil then
        publishApiGlobals(RH_Api)
    end
    if RH_Settings ~= nil then
        RHMSettings = RH_Settings
    end
    if rh == nil then
        rh = RH_RealisticHarvestManager.new(mission, modDirectory, modName)
        -- EN: Expose manager globally so other scripts can access it via g_realisticHarvestManager.
        -- UA: Робимо менеджер глобально доступним, щоб інші скрипти могли звертатись через g_realisticHarvestManager.
        getfenv(0)["g_realisticHarvestManager"] = rh

        rh.profileManager = RH_ProfileManager.new()
        rh.profileManager:loadProfiles()
    end
end

-- EN: Called when the mission is deleted (game exit, map change).
--     Destroys the manager and removes the global reference.
-- UA: Викликається при видаленні місії (вихід з гри, зміна карти).
--     Знищує менеджер та видаляє глобальне посилання.
local lastSavedDir = nil
local lastSavedTime = 0

local function unload()
    if RH_DiagnosticTool and RH_DiagnosticTool.delete then
        RH_DiagnosticTool:delete()
    end
    if rh ~= nil then
        rh:delete()
        rh = nil
        getfenv(0)["g_realisticHarvestManager"] = nil
        clearApiGlobals()
        RHMSettings = nil
    end
    if RH_Combine ~= nil then
        RH_Combine.weedLiveStates = nil
        RH_Combine.weedMapId = nil
        RH_Combine.weedFirstChannel = nil
        RH_Combine.weedNumChannels = nil
        RH_Combine.weedChannelMask = nil
    end
    if RH_Api ~= nil then
        RH_Api.listeners = {}
    end
    lastSavedDir = nil
    lastSavedTime = 0
end

-- EN: Called once during type validation by the TypeManager.
--     Registers the RH_Combine specialization and adds it to all vehicle types
--     that already have the base Combine specialization.
-- UA: Викликається один раз TypeManager при валідації типів.
--     Реєструє спеціалізацію RH_Combine і додає її до всіх типів транспортних засобів,
--     які вже мають базову спеціалізацію Combine.
local function validateTypes(manager)
    if manager.typeName == "vehicle" then
        -- EN: Add the specialization to genuine harvesters (grain, forage, root, specialty)
        --     while strictly excluding non-combines (balers, cutting balers, mobile pelletizers, bale shredders).
        -- UA: Додаємо спеціалізацію лише до справжніх комбайнів (зернових, силосних, коренеплодів, спецтехніки),
        --     суворо виключаючи не-комбайни (тюкопреси, гранулятори, подрібнювачі тюків).
        for typeName, typeEntry in pairs(g_vehicleTypeManager:getTypes()) do
            if RH_CombineClassifier.isCombineTypeEntry(typeName, typeEntry) then
                g_vehicleTypeManager:addSpecialization(typeName, modName .. ".rh_Combine")
            end

            -- EN: Register RH_Cutter specialization on all genuine cutters
            -- UA: Реєструємо спеціалізацію RH_Cutter на всіх жатках
            local hasCutter = (Cutter ~= nil and SpecializationUtil.hasSpecialization(Cutter, typeEntry.specializations))
            local hasTurnOn = (TurnOnVehicle ~= nil and SpecializationUtil.hasSpecialization(TurnOnVehicle, typeEntry.specializations))
            if hasCutter and hasTurnOn then
                g_vehicleTypeManager:addSpecialization(typeName, modName .. ".rh_Cutter")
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
local function saveRealisticHarvestingData(savegameDirectory)
    if not savegameDirectory or savegameDirectory == "" then return end
    local tracker = (rh and rh.harvestTracker) or (g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker)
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

    local xmlFile = createXMLFile("RH_Data", xmlPath, "realisticHarvesting")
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
        local moistureSys = (rh and rh.moistureSystem) or (g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem)
        if moistureSys and moistureSys.saveToXMLFile then
            moistureSys:saveToXMLFile(xmlFile, "realisticHarvesting")
        end
        local qualityMgr = (rh and rh.grainQualityManager) or (g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager)
        if qualityMgr and qualityMgr.saveToXMLFile then
            qualityMgr:saveToXMLFile(xmlFile, "realisticHarvesting")
        end
        saveXMLFile(xmlFile)
        delete(xmlFile)
        lastSavedDir = savegameDirectory
        lastSavedTime = now
        rh_log(string.format("RH: [SAVE] Successfully saved realisticHarvestingData.xml to %s", xmlPath))
    else
        Logging.devWarning(string.format("RH: [SAVE] Failed to create XML file at %s", xmlPath))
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
    local manager = rh or g_realisticHarvestManager
    local tracker = manager and manager.harvestTracker
    if mission and connection and tracker and mission:getIsServer() and not connection:getIsServer() then
        -- Sync active global physics & farm settings BEFORE moisture state so client enableMoisture is authoritative
        if manager.settings and RH_SettingsSyncEvent then
            connection:sendEvent(RH_SettingsSyncEvent.new(manager.settings))
        end
        -- Sync authoritative 3-layer moisture state after settings so background bake sees live enableMoisture
        if manager.moistureSystem and manager.moistureSystem.sendInitialStateToClient then
            manager.moistureSystem:sendInitialStateToClient(connection)
        end
        -- Sync authoritative container & storage crop quality batches
        if manager.grainQualityManager and manager.grainQualityManager.sendInitialStateToClient then
            manager.grainQualityManager:sendInitialStateToClient(connection)
        end
        -- Sync all farm statistics, combine trips, and season history
        if tracker.farms then
            for farmId, farmData in pairs(tracker.farms) do
                if farmData and RH_HarvestSyncInitialEvent then
                    connection:sendEvent(RH_HarvestSyncInitialEvent.new(farmId, farmData))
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
    local diag = RH_DiagnosticTool
    local perfOn = diag and diag.isPerfEnabled == true and getTimeSec ~= nil

    if rh then
        if perfOn then
            local t0 = getTimeSec()
            rh:update(dt)
            diag.perfSample("mgrUpdate", (getTimeSec() - t0) * 1000.0)
        else
            rh:update(dt)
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
    local diag = RH_DiagnosticTool
    local perfOn = diag and diag.isPerfEnabled == true and getTimeSec ~= nil

    if rh then
        if perfOn then
            local t0 = getTimeSec()
            rh:draw()
            diag.perfSample("mgrDraw", (getTimeSec() - t0) * 1000.0)
        else
            rh:draw()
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
    if RH_DiagnosticTool and RH_DiagnosticTool.mouseEvent then
        local usedDiag = RH_DiagnosticTool:mouseEvent(posX, posY, isDown, isUp, button)
        if usedDiag then
            return true
        end
    end

    if rh then
        local wasUsed = rh:mouseEvent(posX, posY, isDown, isUp, button)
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
    if rh and rh.keyEvent then
        local wasUsed = rh:keyEvent(unicode, sym, modifier, isDown)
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
            if rh ~= nil and rh.shouldSuppressPauseMenu ~= nil and rh:shouldSuppressPauseMenu() then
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
                if rh ~= nil and rh.shouldSuppressPauseMenu ~= nil and rh:shouldSuppressPauseMenu() then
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
