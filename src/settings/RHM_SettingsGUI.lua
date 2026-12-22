-- EN: Provides in-game console commands for controlling the Realistic Harvesting mod settings.
--     Includes commands for difficulty, feature toggles, HUD positioning, and combine settings.
--     Server-side (admin-only) settings are protected with permission checks.
-- UA: Надає консольні команди в грі для керування налаштуваннями мода Realistic Harvesting.
--     Включає команди для складності, перемикачів функцій, позиціонування HUD і налаштувань комбайна.
--     Серверні (тільки адмін) налаштування захищені перевіркою прав доступу.
RHMSettingsGUI = {}
local SettingsGUI_mt = Class(RHMSettingsGUI)

function RHMSettingsGUI.new()
    local self = setmetatable({}, SettingsGUI_mt)
    return self
end

-- EN: Registers all console commands for mod settings and combine control.
--     Called once during initialization. Commands appear in the FS25 console.
-- UA: Реєструє всі консольні команди для налаштувань мода і керування комбайном.
--     Викликається один раз під час ініціалізації. Команди з'являються в консолі FS25.
function RHMSettingsGUI:registerConsoleCommands()
    -- EN: Separate difficulty commands for fine-grained control.
    -- UA: Окремі команди складності для детального керування.
    addConsoleCommand("rhmSetDifficultyMotor", "Set engine load difficulty (1=Arcade, 2=Normal, 3=Realistic)", "consoleCommandSetDifficultyMotor", self)
    addConsoleCommand("rhmSetDifficultyLoss", "Set crop loss difficulty (1=Arcade, 2=Normal, 3=Realistic)", "consoleCommandSetDifficultyLoss", self)

    addConsoleCommand("rhmToggleSpeedLimit", "Toggle speed limiting on/off", "consoleCommandToggleSpeedLimit", self)
    addConsoleCommand("rhmToggleCropLoss", "Toggle crop loss on/off", "consoleCommandToggleCropLoss", self)
    addConsoleCommand("rhmToggleHUD", "Toggle HUD on/off", "consoleCommandToggleHUD", self)
    addConsoleCommand("rhmShowSettings", "Show current settings", "consoleCommandShowSettings", self)

    addConsoleCommand("rhmResetSettings", "Reset all settings to defaults", "consoleCommandResetSettings", self)
    addConsoleCommand("rhmResetHUD", "Reset HUD position to default", "consoleCommandResetHUD", self)

    -- EN: Combine settings commands (require the player to be seated in a combine).
    -- UA: Команди налаштувань комбайна (потребують щоб гравець сидів у комбайні).
    addConsoleCommand("rhm_status", "Show combine settings status", "consoleCommandCombineStatus", self)
    addConsoleCommand("rhm_auto", "Apply one-shot AI calibration (Tier 4)", "consoleCommandCombineAuto", self)
    addConsoleCommand("rhm_set", "Set combine parameter (usage: rhm_set <param> <value>)", "consoleCommandCombineSet", self)
    addConsoleCommand("rhm_load", "Load combine profile (usage: rhm_load <profile>)", "consoleCommandCombineLoad", self)
    addConsoleCommand("rhm_save", "Save combine profile (usage: rhm_save <name>)", "consoleCommandCombineSave", self)
    addConsoleCommand("rhm_profiles", "List all saved profiles", "consoleCommandCombineProfiles", self)
    addConsoleCommand("rhmMoisture", "Inspect native 3-layer moisture status and harvest window forecast", "consoleCommandMoistureStatus", self)
    addConsoleCommand("rhmSetMoisture", "Override 3-layer moisture (usage: rhmSetMoisture <straw 0-1> [grainRain 0-1] [soil 0-1])", "consoleCommandSetMoisture", self)
end

-- EN: Sets engine load (motor) difficulty independently. Admin only.
-- UA: Встановлює складність навантаження двигуна незалежно. Тільки для адміністратора.
function RHMSettingsGUI:consoleCommandSetDifficultyMotor(difficulty)
    if not g_realisticHarvestManager or not g_realisticHarvestManager.settings then
        return "Error: RHM not initialized"
    end
    local settings = g_realisticHarvestManager.settings
    if not settings:canChangeServerSettings() then
        return "Error: Admin only"
    end
    local diff = tonumber(difficulty)
    if not diff or diff % 1 ~= 0 or diff < 1 or diff > 3 then
        return "Invalid value. Use 1 (Arcade), 2 (Normal), or 3 (Realistic)"
    end
    settings.difficultyMotor = diff
    settings:saveAndSync("difficultyMotor")
    local names = {"Arcade", "Normal", "Realistic"}
    return string.format("Difficulty Motor set to: %s", names[diff] or "?")
end

-- EN: Sets crop loss difficulty independently. Admin only.
-- UA: Встановлює складність втрат врожаю незалежно. Тільки для адміністратора.
function RHMSettingsGUI:consoleCommandSetDifficultyLoss(difficulty)
    if not g_realisticHarvestManager or not g_realisticHarvestManager.settings then
        return "Error: RHM not initialized"
    end
    local settings = g_realisticHarvestManager.settings
    if not settings:canChangeServerSettings() then
        return "Error: Admin only"
    end
    local diff = tonumber(difficulty)
    if not diff or diff % 1 ~= 0 or diff < 1 or diff > 3 then
        return "Invalid value. Use 1 (Arcade), 2 (Normal), or 3 (Realistic)"
    end
    settings.difficultyLoss = diff
    settings:saveAndSync("difficultyLoss")
    local names = {"Arcade", "Normal", "Realistic"}
    return string.format("Difficulty Loss set to: %s", names[diff] or "?")
end

-- EN: Toggles the speed limiting feature on/off. Admin only (server-side setting).
-- UA: Перемикає функцію обмеження швидкості вкл/викл. Тільки адмін (серверне налаштування).
function RHMSettingsGUI:consoleCommandToggleSpeedLimit()
    if not g_realisticHarvestManager or not g_realisticHarvestManager.settings then
        return "Error: RHM not initialized"
    end

    local settings = g_realisticHarvestManager.settings

    if not settings:canChangeServerSettings() then
        return "Error: Admin only - you cannot change server settings"
    end

    settings.enableSpeedLimit = not settings.enableSpeedLimit
    settings:saveAndSync("enableSpeedLimit")
    return string.format("Speed Limiting: %s", settings.enableSpeedLimit and "ON" or "OFF")
end

-- EN: Toggles crop loss simulation on/off. Admin only (server-side setting).
-- UA: Перемикає симуляцію втрат врожаю вкл/викл. Тільки адмін (серверне налаштування).
function RHMSettingsGUI:consoleCommandToggleCropLoss()
    if not g_realisticHarvestManager or not g_realisticHarvestManager.settings then
        return "Error: RHM not initialized"
    end

    local settings = g_realisticHarvestManager.settings

    if not settings:canChangeServerSettings() then
        return "Error: Admin only - you cannot change server settings"
    end

    settings.enableCropLoss = not settings.enableCropLoss
    settings:saveAndSync("enableCropLoss")
    return string.format("Crop Loss: %s", settings.enableCropLoss and "ON" or "OFF")
end

-- EN: Toggles HUD visibility on/off. Client-side setting, doesn't need admin.
-- UA: Перемикає видимість HUD вкл/викл. Клієнтське налаштування, не потребує прав адміна.
function RHMSettingsGUI:consoleCommandToggleHUD()
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        local settings = g_realisticHarvestManager.settings
        settings.showHUD = not settings.showHUD
        settings:save()
        return string.format("HUD: %s", settings.showHUD and "ON" or "OFF")
    end

    return "Error: RHM not initialized"
end

-- EN: Prints a full summary of all current settings to the console.
-- UA: Виводить повний огляд всіх поточних налаштувань у консоль.
function RHMSettingsGUI:consoleCommandShowSettings()
    if not g_realisticHarvestManager or not g_realisticHarvestManager.settings then
        return "Error: RHM not initialized"
    end

    local settings = g_realisticHarvestManager.settings
    local userRole = settings:isAdmin() and "Administrator" or "User"

    local diffNames = {"Arcade", "Normal", "Realistic"}
    local motorName = diffNames[settings.difficultyMotor] or tostring(settings.difficultyMotor)
    local lossName = diffNames[settings.difficultyLoss] or tostring(settings.difficultyLoss)
    local moistSourceName = (settings.moistureSource == 2) and "External Sync" or "Built-in (RHM)"

    local info = string.format(
        "=== Realistic Harvesting Settings ===\n" ..
        "Role: %s\n" ..
        "\n[Server Settings]\n" ..
        "Difficulty Motor: %s\n" ..
        "Difficulty Loss: %s\n" ..
        "Speed Limiting: %s\n" ..
        "Crop Loss: %s\n" ..
        "Wear Loss: %s\n" ..
        "Moisture System: %s (%s)\n" ..
        "Independent Header Launch: %s\n" ..
        "\n[Client Settings]\n" ..
        "Show HUD: %s\n" ..
        "Unit System: %s",
        userRole,
        motorName,
        lossName,
        settings.enableSpeedLimit and "ON" or "OFF",
        settings.enableCropLoss and "ON" or "OFF",
        settings.enableWearLoss and "ON" or "OFF",
        settings.enableMoisture and "ON" or "OFF",
        moistSourceName,
        (settings.enableIndependentLaunch ~= false) and "ON" or "OFF",
        settings.showHUD and "ON" or "OFF",
        settings.unitSystem == 1 and "Metric" or (settings.unitSystem == 2 and "Imperial" or "Bushels")
    )
    return info
end

-- EN: Resets all settings to factory defaults and refreshes the UI and HUD position.
-- UA: Скидає всі налаштування до заводських значень та оновлює UI і позицію HUD.
function RHMSettingsGUI:consoleCommandResetSettings()
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        g_realisticHarvestManager.settings:resetToDefaults()

        if RHMSettingsUI and RHMSettingsUI.refreshUI then
            RHMSettingsUI.refreshUI(g_realisticHarvestManager.settings)
        end

        return "RHM: RHMSettings reset to defaults! UI refreshed. HUD position reset."
    end

    return "Error: RHM not initialized"
end

-- EN: Resets the HUD position to its default auto-calculated position.
-- UA: Скидає позицію HUD до її автоматично розрахованої позиції за замовчуванням.
function RHMSettingsGUI:consoleCommandResetHUD()
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        local settings = g_realisticHarvestManager.settings
        settings.hudPosX = nil -- EN: nil = automatic placement / UA: nil = автоматичне позиціонування
        settings.hudPosY = nil
        settings:save()

        if g_realisticHarvestManager.hud then
            g_realisticHarvestManager.hud.isSnapped = true
            if g_realisticHarvestManager.hud.updateLayout then
                g_realisticHarvestManager.hud:updateLayout()
            end
        end

        return "RHM: HUD position reset to default."
    end
    return "Error: RHM not initialized"
end

-- ============================================================================
-- EN: COMBINE SETTINGS CONSOLE COMMANDS — require the player to be seated in a combine.
-- UA: КОНСОЛЬНІ КОМАНДИ НАЛАШТУВАНЬ КОМБАЙНА — потребують щоб гравець сидів у комбайні.
-- ============================================================================

-- EN: Returns the current combine vehicle the player is seated in, or nil.
-- UA: Повертає поточний комбайн, в якому сидить гравець, або nil.
function RHMSettingsGUI:getCurrentCombine()
    local vehicle = nil

    if g_realisticHarvestManager and g_realisticHarvestManager.getControlledVehicle then
        vehicle = g_realisticHarvestManager:getControlledVehicle()
    elseif g_localPlayer and g_localPlayer.getCurrentVehicle then
        vehicle = g_localPlayer:getCurrentVehicle()
    elseif g_currentMission then
        if g_currentMission.getControlledVehicle then
            vehicle = g_currentMission:getControlledVehicle()
        elseif g_currentMission.controlledVehicle then
            vehicle = g_currentMission.controlledVehicle
        end
    end

    if not vehicle then return nil end

    local specName = "spec_FS25_RealisticHarvesting.rhm_Combine"
    if vehicle[specName] or vehicle.spec_rhm_Combine then
        return vehicle
    end

    return nil
end

-- EN: Prints combine settings status to the console without opening any GUI.
-- UA: Виводить стан налаштувань комбайна у консоль без відкриття GUI.
function RHMSettingsGUI:consoleCommandCombineStatus()
    local vehicle = self:getCurrentCombine()
    if not vehicle then
        return "[X] You must be in a combine to use this command"
    end

    local spec = vehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return "[X] Combine Memory not found"
    end

    local mem = spec.combineMemory
    local settings = mem.currentSettings

    local info = string.format(
        "=== RHM Combine Status ===\n" ..
        "Crop:   %s\n" ..
        "Fan:    %d%%\n" ..
        "Rotor:  %d%%\n" ..
        "Upper:  %d%%\n" ..
        "Lower:  %d%%\n" ..
        "Feeder: %d%%\n" ..
        "Profiles: %d saved",
        mem.currentCrop or "NONE",
        settings.fan or 0,
        settings.rotor or 0,
        settings.upperSieve or 0,
        settings.lowerSieve or 0,
        settings.feeder or 0,
        mem:getProfileCount()
    )

    return info
end

-- EN: Applies one-shot optimal calibration for the current combine (Tier 4).
-- UA: Застосовує разове оптимальне калібрування для поточного комбайна (Tier 4).
function RHMSettingsGUI:consoleCommandCombineAuto()
    local vehicle = self:getCurrentCombine()
    if not vehicle then
        return "[X] You must be in a combine to use this command"
    end

    if not g_realisticHarvestManager then
        return "[X] Realistic Harvest Manager not initialized"
    end

    local spec = vehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return "[X] Combine Memory not found"
    end

    if spec.combineMemory:requestAutoSettings() then return "[OK] AI calibration requested" end
    return "[X] AI calibration unavailable for the current machine or crop"
end

-- EN: Sets a single combine parameter to the given value via console.
-- UA: Встановлює один параметр комбайна на задане значення через консоль.
function RHMSettingsGUI:consoleCommandCombineSet(param, value)
    local vehicle = self:getCurrentCombine()
    if not vehicle then
        return "[X] You must be in a combine to use this command"
    end

    if not param or not value then
        return "[X] Usage: rhm_set <param> <value>\\n   Valid params: fan, upperSieve, lowerSieve, rotor, feeder"
    end

    local spec = vehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return "[X] Combine Memory not found"
    end

    local val = tonumber(value)
    if not val or val % 1 ~= 0 then
        return "[X] Value must be an integer"
    end

    local success = spec.combineMemory:updateSetting(param, val)
    if success then
        return string.format("[OK] %s set to %d%%", param, val)
    else
        return string.format("[X] Failed to set %s. Invalid parameter?", param)
    end
end

-- EN: Loads a saved profile by name into the current combine memory.
-- UA: Завантажує збережений профіль за назвою до пам'яті поточного комбайна.
function RHMSettingsGUI:consoleCommandCombineLoad(profileName)
    local vehicle = self:getCurrentCombine()
    if not vehicle then
        return "[X] You must be in a combine to use this command"
    end

    if not profileName then
        return "[X] Usage: rhm_load <profile>\\n   Use rhm_profiles to see available profiles"
    end

    local spec = vehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return "[X] Combine Memory not found"
    end

    local success = spec.combineMemory:loadProfile(profileName)
    if success then
        return string.format("[OK] Profile loaded: %s", profileName)
    else
        return string.format("[X] Profile not found: %s", profileName)
    end
end

-- EN: Saves the current combine settings as a named profile for the active crop.
-- UA: Зберігає поточні налаштування комбайна як іменований профіль для активної культури.
function RHMSettingsGUI:consoleCommandCombineSave(profileName)
    local vehicle = self:getCurrentCombine()
    if not vehicle then
        return "[X] You must be in a combine to use this command"
    end

    if not profileName then
        return "[X] Usage: rhm_save <name>"
    end

    local spec = vehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return "[X] Combine Memory not found"
    end

    local currentCrop = spec.combineMemory.currentCrop or "UNKNOWN"
    local success = (spec.combineMemory.saveCurrentProfileNamed and spec.combineMemory:saveCurrentProfileNamed(profileName, currentCrop))
        or spec.combineMemory:saveCurrentProfile(currentCrop, profileName)

    if success then
        return string.format("[OK] Profile saved: %s", profileName)
    else
        return "[X] Failed to save profile"
    end
end

-- EN: Lists all saved profiles for the current combine to the console.
-- UA: Виводить список всіх збережених профілів для поточного комбайна у консоль.
function RHMSettingsGUI:consoleCommandCombineProfiles()
    local vehicle = self:getCurrentCombine()
    if not vehicle then
        return "[X] You must be in a combine to use this command"
    end

    local spec = vehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return "[X] Combine Memory not found"
    end

    local names = spec.combineMemory:getProfileNames()
    local info = "=== Saved Profiles ===\n"
    if #names == 0 then
        info = info .. "No profiles found."
    else
        for _, name in ipairs(names) do
            info = info .. "- " .. name .. "\n"
        end
    end

    return info
end

-- EN: Prints live 3-layer moisture state, spatial microclimate, and forecast at current vehicle or player position.
-- UA: Виводить стан 3-шарової вологості, мікрокліматику поля та прогноз у поточній позиції.
function RHMSettingsGUI:consoleCommandMoistureStatus()
    local manager = g_realisticHarvestManager
    local ms = manager and manager.moistureSystem
    if not ms then
        return "[X] RHM_MoistureSystem is not initialized"
    end

    local x, z = nil, nil
    local cropName = "WHEAT"
    local machineType = "grain"
    local isPickup = false

    local vehicle = self:getCurrentCombine()
    if vehicle then
        if RHM_MoistureAdapter and RHM_MoistureAdapter.resolveSamplingPosition then
            x, z = RHM_MoistureAdapter.resolveSamplingPosition(vehicle)
        end
        local spec = vehicle.spec_rhm_Combine
        if spec then
            machineType = spec.machineType or "grain"
            isPickup = (spec.data and spec.data.isPickup == true)
            cropName = (spec.combineMemory and spec.combineMemory.currentCrop) or "WHEAT"
        end
    elseif g_localPlayer and g_localPlayer.getPosition then
        local px, _, pz = g_localPlayer:getPosition()
        x, z = px, pz
    end

    local sample = (RHM_MoistureAdapter and RHM_MoistureAdapter.samplePositionInto)
        and RHM_MoistureAdapter.samplePositionInto({}, x, z, cropName, machineType, isPickup)
        or ms:sampleInto({}, x, z, cropName, machineType, isPickup)
    local extOverride = (sample and sample.source == "external") and sample.primaryMoisturePct or nil
    local extLimit = (sample and sample.source == "external") and sample.moistureLimitPct or nil
    local forecast = ms:getHarvestWindowForecast(x, z, cropName, machineType, isPickup, extOverride, extLimit)
    local dryStr = forecast.dryAtHour and string.format("%02d:%02d (+%.1fh)", math.floor(forecast.dryAtHour), math.floor((forecast.dryAtHour % 1) * 60), forecast.hoursUntilDry or 0) or "--"
    local rainStr = forecast.nextRainInHours and string.format("in %.1fh", forecast.nextRainInHours) or "none (18h)"

    return string.format(
        "RHM Moisture [cfg=%s | active=%s | crop=%s | mode=%s]\n"
        .. "  Global layers: straw=%.2f | grainRain=%.2f | soil=%.2f | temp=%.1fC | wind=%.1fm/s\n"
        .. "  Local sample:  primary=%.1f%% (limit=%.1f%%) | grain=%.1f%% | straw=%.0f%% | soil=%.1f%% (%s, pfSoil=%d)\n"
        .. "  Microclimate:  tag=%s | trend=%+.2f%%/h | status=%s | dryAt=%s | nextRain=%s",
        tostring((manager.settings and manager.settings.moistureSource == 2) and "ExternalSync" or "RHM_Native"),
        tostring(sample.source or "rhm"),
        tostring(cropName), tostring(sample.moistureMode),
        ms.strawWetness, ms.cropRainRetention, ms.soilWetness, ms.lastTempC or 0, ms.lastWindSpeed or 0,
        sample.primaryMoisturePct, sample.moistureLimitPct, sample.grainMoisturePct, sample.strawWetnessPct,
        sample.soilMoisturePct, tostring(sample.soilState), sample.soilTypeIdx or 0,
        tostring(sample.microTag), sample.trendPerHour or 0, tostring(forecast.status), dryStr, rainStr
    )
end

-- EN: Admin/server testing command to set all three native moisture layers directly (0.0 to 1.0).
-- UA: Тестова команда адміна/сервера для прямого встановлення 3 шарів вологості (0.0 .. 1.0).
function RHMSettingsGUI:consoleCommandSetMoisture(strawStr, grainStr, soilStr)
    local manager = g_realisticHarvestManager
    local ms = manager and manager.moistureSystem
    if not ms or not manager.settings then
        return "[X] RHM_MoistureSystem is not initialized"
    end
    if g_server == nil then
        return "[X] Server/host only (run on server console)"
    end
    if not manager.settings:canChangeServerSettings() then
        return "[X] Admin/server only"
    end
    local straw = tonumber(strawStr)
    local grain = tonumber(grainStr)
    local soil = tonumber(soilStr)
    if straw == nil then
        return "Usage: rhmSetMoisture <straw 0-1> [grainRain 0-1] [soil 0-1]"
    end
    ms:applySyncedState(
        straw,
        (grain ~= nil) and grain or ms.cropRainRetention,
        (soil ~= nil) and soil or ms.soilWetness
    )
    ms:broadcastState()
    return string.format("[OK] Moisture layers set: straw=%.2f, grainRain=%.2f, soil=%.2f",
        ms.strawWetness, ms.cropRainRetention, ms.soilWetness)
end
