-- EN: Console command registry for Realistic Harvesting settings, combine calibration, and moisture.
--     Cleanly registers and unregisters all 16 commands across mission load/unload cycles.
-- UA: Реєстр консольних команд для налаштувань, калібрування комбайнів та вологості.
--     Коректно реєструє та видаляє всі 16 команд при завантаженні/вивантаженні місії.

RH_ConsoleCommands = {}
local ConsoleCommands_mt = Class(RH_ConsoleCommands)

local REGISTERED_COMMANDS = {
    "rhmSetDifficultyMotor",
    "rhmSetDifficultyLoss",
    "rhmToggleSpeedLimit",
    "rhmToggleCropLoss",
    "rhmToggleHUD",
    "rhmShowSettings",
    "rhmResetSettings",
    "rhmResetHUD",
    "rhm_status",
    "rhm_auto",
    "rhm_set",
    "rhm_load",
    "rhm_save",
    "rhm_profiles",
    "rhmMoisture",
    "rhmSetMoisture",
}

function RH_ConsoleCommands.new()
    return setmetatable({}, ConsoleCommands_mt)
end

function RH_ConsoleCommands:registerConsoleCommands()
    addConsoleCommand("rhmSetDifficultyMotor", "Set engine load difficulty (1=Arcade, 2=Normal, 3=Realistic)", "consoleCommandSetDifficultyMotor", self)
    addConsoleCommand("rhmSetDifficultyLoss", "Set crop loss difficulty (1=Arcade, 2=Normal, 3=Realistic)", "consoleCommandSetDifficultyLoss", self)
    addConsoleCommand("rhmToggleSpeedLimit", "Toggle speed limiting on/off", "consoleCommandToggleSpeedLimit", self)
    addConsoleCommand("rhmToggleCropLoss", "Toggle crop loss on/off", "consoleCommandToggleCropLoss", self)
    addConsoleCommand("rhmToggleHUD", "Toggle HUD on/off", "consoleCommandToggleHUD", self)
    addConsoleCommand("rhmShowSettings", "Show current settings", "consoleCommandShowSettings", self)
    addConsoleCommand("rhmResetSettings", "Reset all settings to defaults", "consoleCommandResetSettings", self)
    addConsoleCommand("rhmResetHUD", "Reset HUD position to default", "consoleCommandResetHUD", self)
    addConsoleCommand("rhm_status", "Show combine settings status", "consoleCommandCombineStatus", self)
    addConsoleCommand("rhm_auto", "Apply one-shot AI calibration (Tier 4)", "consoleCommandCombineAuto", self)
    addConsoleCommand("rhm_set", "Set combine parameter (usage: rhm_set <param> <value>)", "consoleCommandCombineSet", self)
    addConsoleCommand("rhm_load", "Load combine profile (usage: rhm_load <profile>)", "consoleCommandCombineLoad", self)
    addConsoleCommand("rhm_save", "Save combine profile (usage: rhm_save <name>)", "consoleCommandCombineSave", self)
    addConsoleCommand("rhm_profiles", "List all saved profiles", "consoleCommandCombineProfiles", self)
    addConsoleCommand("rhmMoisture", "Inspect native 3-layer moisture status and harvest window forecast", "consoleCommandMoistureStatus", self)
    addConsoleCommand("rhmSetMoisture", "Override 3-layer moisture (usage: rhmSetMoisture <straw 0-1> [grainRain 0-1] [soil 0-1])", "consoleCommandSetMoisture", self)
end

function RH_ConsoleCommands:unregisterConsoleCommands()
    if removeConsoleCommand == nil then
        return
    end
    for _, cmd in ipairs(REGISTERED_COMMANDS) do
        removeConsoleCommand(cmd)
    end
end

function RH_ConsoleCommands:consoleCommandSetDifficultyMotor(difficulty)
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
    local names = { "Arcade", "Normal", "Realistic" }
    return string.format("Difficulty Motor set to: %s", names[diff] or "?")
end

function RH_ConsoleCommands:consoleCommandSetDifficultyLoss(difficulty)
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
    local names = { "Arcade", "Normal", "Realistic" }
    return string.format("Difficulty Loss set to: %s", names[diff] or "?")
end

function RH_ConsoleCommands:consoleCommandToggleSpeedLimit()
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

function RH_ConsoleCommands:consoleCommandToggleCropLoss()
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

function RH_ConsoleCommands:consoleCommandToggleHUD()
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        local settings = g_realisticHarvestManager.settings
        settings.showHUD = not settings.showHUD
        settings:save()
        return string.format("HUD: %s", settings.showHUD and "ON" or "OFF")
    end
    return "Error: RHM not initialized"
end

function RH_ConsoleCommands:consoleCommandShowSettings()
    if not g_realisticHarvestManager or not g_realisticHarvestManager.settings then
        return "Error: RHM not initialized"
    end
    local settings = g_realisticHarvestManager.settings
    local userRole = settings:isAdmin() and "Administrator" or "User"
    local diffNames = { "Arcade", "Normal", "Realistic" }
    local motorName = diffNames[settings.difficultyMotor] or tostring(settings.difficultyMotor)
    local lossName = diffNames[settings.difficultyLoss] or tostring(settings.difficultyLoss)
    local moistSourceName = (settings.moistureSource == 2) and "External Sync" or "Built-in (RHM)"

    return string.format(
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
end

function RH_ConsoleCommands:consoleCommandResetSettings()
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        g_realisticHarvestManager.settings:resetToDefaults()
        if RHMSettingsUI and RHMSettingsUI.refreshUI then
            RHMSettingsUI.refreshUI(g_realisticHarvestManager.settings)
        end
        return "RHM: Settings reset to defaults! UI refreshed. HUD position reset."
    end
    return "Error: RHM not initialized"
end

function RH_ConsoleCommands:consoleCommandResetHUD()
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        local settings = g_realisticHarvestManager.settings
        settings.hudPosX = nil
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

function RH_ConsoleCommands:getCurrentCombine()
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
    if vehicle["spec_FS25_RealisticHarvesting.rhm_Combine"] or vehicle.spec_rhm_Combine then
        return vehicle
    end
    return nil
end

function RH_ConsoleCommands:consoleCommandCombineStatus()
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
    return string.format(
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
end

function RH_ConsoleCommands:consoleCommandCombineAuto()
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

function RH_ConsoleCommands:consoleCommandCombineSet(param, value)
    local vehicle = self:getCurrentCombine()
    if not vehicle then
        return "[X] You must be in a combine to use this command"
    end
    if not param or not value then
        return "[X] Usage: rhm_set <param> <value>\n   Valid params: fan, upperSieve, lowerSieve, rotor, feeder"
    end
    local spec = vehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return "[X] Combine Memory not found"
    end
    local val = tonumber(value)
    if not val or val % 1 ~= 0 then
        return "[X] Value must be an integer"
    end
    if spec.combineMemory:updateSetting(param, val) then
        return string.format("[OK] %s set to %d%%", param, val)
    end
    return string.format("[X] Failed to set %s. Invalid parameter?", param)
end

function RH_ConsoleCommands:consoleCommandCombineLoad(profileName)
    local vehicle = self:getCurrentCombine()
    if not vehicle then
        return "[X] You must be in a combine to use this command"
    end
    if not profileName then
        return "[X] Usage: rhm_load <profile>\n   Use rhm_profiles to see available profiles"
    end
    local spec = vehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then
        return "[X] Combine Memory not found"
    end
    if spec.combineMemory:loadProfile(profileName) then
        return string.format("[OK] Profile loaded: %s", profileName)
    end
    return string.format("[X] Profile not found: %s", profileName)
end

function RH_ConsoleCommands:consoleCommandCombineSave(profileName)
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
    local success = (spec.combineMemory.saveCurrentProfileNamed
        and spec.combineMemory:saveCurrentProfileNamed(profileName, currentCrop))
        or spec.combineMemory:saveCurrentProfile(currentCrop, profileName)
    if success then
        return string.format("[OK] Profile saved: %s", profileName)
    end
    return "[X] Failed to save profile"
end

function RH_ConsoleCommands:consoleCommandCombineProfiles()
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

function RH_ConsoleCommands:consoleCommandMoistureStatus()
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
    local dryStr = forecast.dryAtHour
        and string.format("%02d:%02d (+%.1fh)", math.floor(forecast.dryAtHour), math.floor((forecast.dryAtHour % 1) * 60), forecast.hoursUntilDry or 0)
        or "--"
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

function RH_ConsoleCommands:consoleCommandSetMoisture(strawStr, grainStr, soilStr)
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

-- Temporary compatibility alias (removed in Phase 7)
RHMSettingsGUI = RH_ConsoleCommands
