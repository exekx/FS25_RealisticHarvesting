-- EN: Manages per-combine settings memory including current crop detection, operating mode (AUTO/MANUAL),
--     and per-parameter settings (fan, rotor, sieves, feeder). Interfaces with RHM_ProfileManager for
--     global persistent profiles, and sends network events when settings change in multiplayer.
-- UA: Керує пам'яттю налаштувань для кожного комбайна: detectування поточної культури,
--     режим роботи (AUTO/MANUAL), і налаштування параметрів (вентилятор, ротор, решета, подача).
--     Взаємодіє з RHM_ProfileManager для глобальних збережених профілів, і надсилає мережеві події
--     при зміні налаштувань у мультиплеєрі.
RHM_CombineMemory = {}
local CombineMemory_mt = Class(RHM_CombineMemory)

local function getEnvironmentContext()
    if RHM_MoistureAdapter and RHM_MoistureAdapter.getEnvironmentContext then
        return RHM_MoistureAdapter.getEnvironmentContext()
    end
    return 12.0, false
end
RHM_CombineMemory.getEnvironmentContext = getEnvironmentContext

---EN: Returns live yield when valid, or falls back to the last valid yield for the active crop
---    so brief gaps/resets never make optimal target bands or auto-trim jump to 0 t/ha.
---UA: Повертає живу врожайність або останнє валідне значення для поточної культури,
---    щоб короткі паузи/скидання не змушували зелені зони та авто-трім стрибати до 0 т/га.
local function resolveStableYield(rhmSpec)
    if not rhmSpec then
        return 0
    end
    local liveYield = (rhmSpec.data and rhmSpec.data.yield) or 0
    if liveYield > 0.1 then
        rhmSpec._rhmLastValidYield = liveYield
        return liveYield
    end
    return (rhmSpec._rhmLastValidYield and rhmSpec._rhmLastValidYield > 0.1 and rhmSpec._rhmLastValidYield)
        or (rhmSpec.data and rhmSpec.data.lastValidYield and rhmSpec.data.lastValidYield > 0.1 and rhmSpec.data.lastValidYield)
        or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.lastValidYield and rhmSpec.loadCalculator.lastValidYield > 0.1 and rhmSpec.loadCalculator.lastValidYield)
        or 0
end

-- EN: Creates a new RHM_CombineMemory instance tied to a specific combine vehicle.
--     Initializes all parameters to 50% and sets AUTO mode as default.
-- UA: Створює новий екземпляр RHM_CombineMemory, прив'язаний до конкретного комбайна.
--     Ініціалізує всі параметри до 50% та встановлює AUTO як режим за замовчуванням.
function RHM_CombineMemory.new(combine, machineType, threshingType)
    local self = setmetatable({}, CombineMemory_mt)

    self.combine = combine
    self.machineType = machineType or "grain"
    self.threshingType = threshingType or "grain"

    self.currentProfile = nil -- EN: Name of the currently active profile / UA: Назва поточного активного профілю
    self.currentCrop = nil    -- EN: Currently detected crop name / UA: Поточна визначена культура

    -- EN: Dynamically initialize only the parameters for this machine type (not all 5 for every type).
    -- UA: Динамічно ініціалізуємо тільки параметри для цього типу машини (не всі 5 для кожного типу).
    self.currentSettings = {}
    local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
    for _, paramName in ipairs(activeParams) do
        -- EN: Factory baseline variation: machines leave dealership with slight mechanical offsets around 50%
        -- UA: Заводська варіація: машини виходять з дилерського центру з невеликими відхиленнями навколо 50%
        local offset = math.random(-8, 8)
        self.currentSettings[paramName] = math.max(25, math.min(75, 50 + offset))
    end
    self.currentSettings["targetEngineLoad"] = 90

    self.currentYieldCalibration = 1.0

    -- EN: Track calibration status per-combine and per-crop to protect player settings from AI helpers
    -- UA: Відстеження статусу калібрування на рівні машини та культур для захисту налаштувань від наймитів
    self.isCalibrated = false
    self.calibratedCrops = {}
    self.hasManualTuning = false
    self.playerAutoTrim = false
    self.antiSlugEnabled = false

    self.showWarnings = true

    return self
end

-- EN: Saves the current settings as a global profile for the given crop in RHM_ProfileManager.
--     Profiles persist across sessions in the user's modSettings folder.
-- UA: Зберігає поточні налаштування як глобальний профіль для заданої культури в RHM_ProfileManager.
--     Профілі зберігаються між сесіями в папці modSettings користувача.
function RHM_CombineMemory:saveCurrentProfile(cropName)
    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    if pm then
        local wasCalibrated = self.calibratedCrops and self.calibratedCrops[cropName]
        pm:saveProfile(cropName, self.currentSettings)
        self.aiTunedCrop = nil
        self.isCalibrated = true
        self.hasManualTuning = true
        if cropName and cropName ~= "" then
            self.calibratedCrops = self.calibratedCrops or {}
            self.calibratedCrops[cropName] = true
        end
        if not wasCalibrated and cropName == self.currentCrop and self.combine then
            if g_server and rhm_Combine and rhm_Combine.raiseSettingsDirty then
                rhm_Combine.raiseSettingsDirty(self.combine)
            elseif g_client then
                local event = RHM_CombineSettingsEvent.new(self.combine, "CALIBRATE", 0, false, nil, cropName)
                g_client:getServerConnection():sendEvent(event)
            end
        end
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [OK] Profile saved globally: %s", cropName))
        return true
    end
    rhm_log("RHM [RHM_CombineMemory]: RHM: [!] Failed to save global profile: RHM_ProfileManager not found")
    return false
end

-- EN: Saves current settings with a custom profile name into RHM_ProfileManager.
-- UA: Зберігає поточні налаштування з власною назвою профілю в RHM_ProfileManager.
function RHM_CombineMemory:saveCurrentProfileNamed(name, cropName)
    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    if pm then
        cropName = cropName or self.currentCrop
        local wasCalibrated = self.calibratedCrops and self.calibratedCrops[cropName]
        pm:saveNamedProfile(name, cropName, self.currentSettings)
        self.aiTunedCrop = nil
        self.isCalibrated = true
        self.hasManualTuning = true
        if cropName and cropName ~= "" then
            self.calibratedCrops = self.calibratedCrops or {}
            self.calibratedCrops[cropName] = true
        end
        if not wasCalibrated and cropName == self.currentCrop and self.combine then
            if g_server and rhm_Combine and rhm_Combine.raiseSettingsDirty then
                rhm_Combine.raiseSettingsDirty(self.combine)
            elseif g_client then
                local event = RHM_CombineSettingsEvent.new(self.combine, "CALIBRATE", 0, false, nil, cropName)
                g_client:getServerConnection():sendEvent(event)
            end
        end
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [OK] Named profile '%s' (%s) saved globally", tostring(name), tostring(cropName)))
        return true
    end
    rhm_log("RHM [RHM_CombineMemory]: RHM: [!] Failed to save named profile: RHM_ProfileManager not found")
    return false
end

-- EN: Applies a full settings profile table directly to the combine memory.
-- UA: Застосовує таблицю повного профілю налаштувань безпосередньо до пам'яті комбайна.
function RHM_CombineMemory:applySettingsProfile(profile, cropName)
    if not profile then return false end
    local targetCrop = cropName or self.currentCrop

    if g_client and self.combine then
        local event = RHM_CombineSettingsEvent.new(self.combine, "", 0, true, profile, targetCrop, "MANUAL")
        if not g_server then
            g_client:getServerConnection():sendEvent(event)
        else
            local conn = g_currentMission and g_currentMission.player and g_currentMission.player.serverConnection or nil
            event:run(conn)
        end
    else
        if targetCrop and targetCrop ~= "" and self.currentCrop ~= targetCrop then
            self:switchCrop(targetCrop)
        end
        self.aiTunedCrop = nil
        local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
        for _, paramName in ipairs(activeParams) do
            if profile[paramName] ~= nil then
                self.currentSettings[paramName] = profile[paramName]
            end
        end
        if profile.targetEngineLoad ~= nil then
            self.currentSettings.targetEngineLoad = profile.targetEngineLoad
        end
        self.isCalibrated = true
        self.hasManualTuning = true
        if targetCrop and targetCrop ~= "" then
            self.calibratedCrops = self.calibratedCrops or {}
            self.calibratedCrops[targetCrop] = true
        end
    end
    return true
end

-- EN: Applies automatic or default settings for a specified crop.
--     AUTO mode adds a small random deviation around the optimal values (server-only randomness).
--     RESET mode (forceOptimal=false) sets all parameters to neutral 50%.
-- UA: Застосовує автоматичні або стандартні налаштування для заданої культури.
--     AUTO режим додає невелике випадкове відхилення від оптимальних значень (тільки на сервері).
--     Режим RESET (forceOptimal=false) встановлює всі параметри на нейтральні 50%.
function RHM_CombineMemory:autoConfigureForCrop(cropName, forceOptimal, context)
    if not cropName then
        rhm_log("RHM [RHM_CombineMemory]: RHM: [!] autoConfigureForCrop called with nil cropName, skipping")
        return false
    end

    if not context and self.combine and self.combine.spec_rhm_Combine then
        local rhmSpec = self.combine.spec_rhm_Combine
        local dayTimeHours, isRaining = getEnvironmentContext()
        context = {
            machineType = self.machineType,
            moisture = (rhmSpec.data and rhmSpec.data.moisture) or 0,
            moistureLimit = (rhmSpec.data and rhmSpec.data.moistureLimit) or nil,
            moistureMinDry = (rhmSpec.data and rhmSpec.data.moistureMinDry) or nil,
            dryLossRate = (rhmSpec.data and rhmSpec.data.dryLossRate) or nil,
            soilFrost = (rhmSpec.data and rhmSpec.data.soilFrost) or nil,
            soilTypeIdx = (rhmSpec.data and rhmSpec.data.soilTypeIdx) or nil,
            moistureMode = (rhmSpec.data and rhmSpec.data.moistureMode) or nil,
            strawWetnessRatio = (rhmSpec.data and rhmSpec.data.strawWetnessRatio) or nil,
            soilMoisturePct = (rhmSpec.data and rhmSpec.data.soilMoisturePct) or nil,
            yield = resolveStableYield(rhmSpec),
            weedRatio = (rhmSpec.data and rhmSpec.data.weedRatio) or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.currentWeedRatio) or 0,
            isPickup = (rhmSpec.data and rhmSpec.data.isPickup) or false,
            fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex),
            fruitType = rhmSpec.lastFruitType,
            dayTime = dayTimeHours,
            isRaining = isRaining,
        }
    end

    local optimalSettings = RHM_CombineSettingsDatabase:getSettingsForCrop(cropName, context)

    if not optimalSettings then
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [!] No settings found for crop: %s", cropName))
        -- EN: Crop is unknown but we still proceed with defaults.
        -- UA: Культура невідома, але продовжуємо зі значеннями за замовчуванням.
    end

    local pkgLevel = 1
    if self.combine and self.combine.spec_rhm_Combine then
        pkgLevel = self.combine.spec_rhm_Combine.packageLevel or 1
    end
    local canAutoOptimal = (pkgLevel >= 4)

    self.aiTunedCrop = nil
    if forceOptimal and canAutoOptimal and optimalSettings then
        -- EN: AUTO mode: sets calculated optimal values (Opti-Harvest Level 4 exclusive).
        -- UA: AUTO режим: встановлює розраховані оптимальні значення (ексклюзив для Opti-Harvest 4 рівня).
        local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
        for _, pName in ipairs(activeParams) do
            if optimalSettings[pName] then
                self.currentSettings[pName] = optimalSettings[pName].optimal
            else
                self.currentSettings[pName] = 50
            end
        end

        self.isCalibrated = true
        if cropName and cropName ~= "" then
            self.calibratedCrops = self.calibratedCrops or {}
            self.calibratedCrops[cropName] = true
        end
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [OK] Opti-Harvest AI auto settings applied for: %s", cropName))
    else
        -- EN: RESET mode: set all active params to neutral 50% position.
        -- UA: Режим RESET: встановлюємо всі активні параметри на нейтральну позицію 50%.
        local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
        for _, pName in ipairs(activeParams) do
            self.currentSettings[pName] = 50
        end
        self.currentSettings["targetEngineLoad"] = 90

        self.isCalibrated = false
        self.hasManualTuning = false
        if cropName and cropName ~= "" and self.calibratedCrops then
            self.calibratedCrops[cropName] = nil
        end
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [OK] Neutral settings (50%%) applied for: %s", cropName))
    end

    -- EN: Reset yield calibration when switching to a new crop without an existing profile.
    -- UA: Скидаємо калібрування врожайності при переключенні на нову культуру без існуючого профілю.
    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    if not pm or not pm:getProfile(cropName) then
        self.currentYieldCalibration = 1.0
    end

    self.currentCrop = cropName

    if RHM_Api and RHM_Api.dispatch then
        RHM_Api.dispatch("onSettingsChanged", self.combine, self.currentSettings)
    end

    return true
end

---EN: Automatically tunes the combine settings for an active automated worker
---    based on the machine's installed electronics package level (Tiers 1–4).
---UA: Автоматично налаштовує комбайн для наймита або автопілота відповідно до встановленого
---    рівня електроніки (Тір 1–4).
function RHM_CombineMemory:applyAiWorkerTuning(cropName, context, suppliedProfile)
    if not cropName or cropName == "" then
        cropName = self.currentCrop
    end
    if self.machineType == "forage" and (cropName == "MAIZE" or cropName == "CORN") then
        cropName = "MAIZE_FORAGE"
    end
    if not cropName then
        return false
    end

    local aiTuningMode = 1 -- 1 = Keep Player Settings, 2 = Always Auto-Tune, 3 = Disabled
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        aiTuningMode = g_realisticHarvestManager.settings.aiHelperTuning or 1
    end

    if aiTuningMode == 3 then
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [AI WORKER] AI Helper Tuning disabled in settings - skipping tuning for %s", tostring(cropName)))
        return true
    end

    if aiTuningMode == 1 then
        local hasPlayerSettings = (self.hasManualTuning == true)
            or (self.isCalibrated == true and self.aiTunedCrop ~= cropName)
            or (self.calibratedCrops ~= nil and self.calibratedCrops[cropName] == true and self.aiTunedCrop ~= cropName)
            or (self.combine ~= nil and self.combine._rhmSettingsLoadedFromSavegame == true and self.isCalibrated == true and self.aiTunedCrop ~= cropName)

        if hasPlayerSettings then
            self.currentCrop = cropName
            self.aiTunedCrop = nil
            if self.combine and self.combine.spec_rhm_Combine and self.combine.spec_rhm_Combine.loadCalculator then
                self.combine.spec_rhm_Combine.loadCalculator.currentCrop = cropName
            end
            rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [AI WORKER] Keep Player Settings retained manual/profile settings for %s", tostring(cropName)))
            return true
        end

        -- Machine is uncalibrated: check if the player has a saved preset for this crop before falling back to AI tier tuning
        local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
        local savedProfile = suppliedProfile or (pm and pm:getProfile(cropName))
        if savedProfile then
            local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
            for _, pName in ipairs(activeParams) do
                if savedProfile[pName] ~= nil then
                    self.currentSettings[pName] = math.max(0, math.min(100, savedProfile[pName]))
                end
            end
            if savedProfile.targetEngineLoad ~= nil then
                self.currentSettings.targetEngineLoad = math.max(70, math.min(100, savedProfile.targetEngineLoad))
            end
            self.currentCrop = cropName
            self.aiTunedCrop = nil
            self.isCalibrated = true
            self.hasManualTuning = true
            self.calibratedCrops = self.calibratedCrops or {}
            self.calibratedCrops[cropName] = true
            if self.combine and self.combine.spec_rhm_Combine and self.combine.spec_rhm_Combine.loadCalculator then
                self.combine.spec_rhm_Combine.loadCalculator.currentCrop = cropName
            end
            if self.combine and g_server and rhm_Combine and rhm_Combine.raiseSettingsDirty then
                rhm_Combine.raiseSettingsDirty(self.combine)
            end
            rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [AI WORKER] Keep Player Settings loaded saved user profile for %s", tostring(cropName)))
            return true
        end
    end

    -- EN: All AI workers calibrate combine on entry according to their electronics tier.
    -- UA: Усі наймити калібрують комбайн при посадці відповідно до свого рівня електроніки.
    self.currentCrop = cropName
    self.isCalibrated = true
    self.calibratedCrops = self.calibratedCrops or {}
    self.calibratedCrops[cropName] = true

    if self.combine and self.combine.spec_rhm_Combine and self.combine.spec_rhm_Combine.loadCalculator then
        self.combine.spec_rhm_Combine.loadCalculator.currentCrop = cropName
    end

    local pkgLevel = 1
    if self.combine and self.combine.spec_rhm_Combine then
        pkgLevel = self.combine.spec_rhm_Combine.packageLevel or 1
    end

    local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)

    -- Electronics package tier-based tuning for automated workers
    if not context and self.combine and self.combine.spec_rhm_Combine then
        local rhmSpec = self.combine.spec_rhm_Combine
        local dayTimeHours, isRaining = getEnvironmentContext()
        context = {
            machineType = self.machineType,
            moisture = (rhmSpec.data and rhmSpec.data.moisture) or 0,
            moistureLimit = (rhmSpec.data and rhmSpec.data.moistureLimit) or nil,
            moistureMinDry = (rhmSpec.data and rhmSpec.data.moistureMinDry) or nil,
            dryLossRate = (rhmSpec.data and rhmSpec.data.dryLossRate) or nil,
            soilFrost = (rhmSpec.data and rhmSpec.data.soilFrost) or nil,
            soilTypeIdx = (rhmSpec.data and rhmSpec.data.soilTypeIdx) or nil,
            moistureMode = (rhmSpec.data and rhmSpec.data.moistureMode) or nil,
            strawWetnessRatio = (rhmSpec.data and rhmSpec.data.strawWetnessRatio) or nil,
            soilMoisturePct = (rhmSpec.data and rhmSpec.data.soilMoisturePct) or nil,
            yield = resolveStableYield(rhmSpec),
            weedRatio = (rhmSpec.data and rhmSpec.data.weedRatio) or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.currentWeedRatio) or 0,
            isPickup = (rhmSpec.data and rhmSpec.data.isPickup) or false,
            fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex),
            fruitType = rhmSpec.lastFruitType,
            dayTime = dayTimeHours,
            isRaining = isRaining,
        }
    end

    local optimalSettings = RHM_CombineSettingsDatabase:getSettingsForCrop(cropName, context)
    if not optimalSettings then
        return false
    end

    -- Define variance band based on electronics package level:
    -- Tier 1 (Standard): rough baseline (±18%)
    -- Tier 2 (Sensor Kit): improved tuning (±10%)
    -- Tier 3 (Yield & Loss Monitor): high precision (±4%)
    -- Tier 4 (Opti-Harvest AI): 100% optimal (0%) + dynamic auto-trim enabled
    local varianceRange = 18
    if pkgLevel == 2 then
        varianceRange = 10
    elseif pkgLevel == 3 then
        varianceRange = 4
    elseif pkgLevel >= 4 then
        varianceRange = 0
    end

    local keptCount = 0
    local adjustedCount = 0

    for _, pName in ipairs(activeParams) do
        local optVal = optimalSettings[pName] and optimalSettings[pName].optimal or 50
        local curVal = self.currentSettings[pName]
        local workerOffset = (varianceRange > 0) and math.random(-varianceRange, varianceRange) or 0
        local workerVal = math.max(0, math.min(100, math.floor(optVal + workerOffset + 0.5)))

        if curVal ~= nil then
            local curError = math.abs(curVal - optVal)
            local workerError = math.abs(workerVal - optVal)

            -- EN: Smart AI Tuning: If player's existing manual setting is already closer to optimal
            --     or already within the worker's tier variance tolerance, do NOT downgrade it!
            -- UA: Розумне налаштування наймита: якщо поточне налаштування гравця вже ближче до оптимуму
            --     або в межах допустимої похибки наймита, НЕ погіршуємо його!
            local keepPlayerSetting = false
            if pkgLevel >= 4 then
                keepPlayerSetting = (curError == 0)
            else
                keepPlayerSetting = (curError <= workerError) or (curError <= varianceRange)
            end

            if keepPlayerSetting then
                keptCount = keptCount + 1
            else
                self.currentSettings[pName] = workerVal
                adjustedCount = adjustedCount + 1
            end
        else
            self.currentSettings[pName] = workerVal
            adjustedCount = adjustedCount + 1
        end
    end

    local cropTitle = cropName
    if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropTitle then
        cropTitle = RHM_CombineSettingsDatabase:getCropTitle(cropName)
    end

    if pkgLevel >= 4 then
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [AI WORKER] Tier 4 (Opti-Harvest AI) applied perfect settings for %s (%d adjusted, %d retained)", cropName, adjustedCount, keptCount))
    else
        if adjustedCount == 0 then
            rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [AI WORKER] Tier %d kept player's manual settings for %s (all within ±%d%%)", pkgLevel, cropName, varianceRange))
        else
            rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [AI WORKER] Tier %d tuned %s (adjusted %d, kept %d within ±%d%%)", pkgLevel, cropName, adjustedCount, keptCount, varianceRange))
        end
    end

    if self.combine and (self.combine.getIsEntered and self.combine:getIsEntered()) then
        local title = "RHM [AI]"
        local msg = ""
        if pkgLevel >= 4 then
            local t4Text = (g_i18n and g_i18n.hasText and g_i18n:hasText("rhm_ui_btn_ai_auto")) and g_i18n:getText("rhm_ui_btn_ai_auto") or "Auto-Optimize Pro"
            msg = string.format("%s (%s)", t4Text, tostring(cropTitle))
        elseif adjustedCount == 0 then
            title = string.format("RHM [AI Tier %d]", pkgLevel)
            local retainedText = (g_i18n and g_i18n.hasText and g_i18n:hasText("rhm_ai_settings_retained")) and g_i18n:getText("rhm_ai_settings_retained") or "Manual Settings Retained"
            msg = string.format("%s (%s)", retainedText, tostring(cropTitle))
        else
            title = string.format("RHM [AI Tier %d]", pkgLevel)
            local tunedText = (g_i18n and g_i18n.hasText and g_i18n:hasText("rhm_ai_auto_tuned")) and g_i18n:getText("rhm_ai_auto_tuned") or "Auto-Calibrated"
            msg = string.format("%s (%s)", tunedText, tostring(cropTitle))
        end
        if RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
            RHM_NotificationManager.INSTANCE:showNotification(title, msg, 4000)
        elseif g_currentMission and g_currentMission.hud and g_currentMission.hud.showInGameMessage then
            g_currentMission.hud:showInGameMessage("Realistic Harvesting", title .. ": " .. msg, -1)
        end
    end

    self.aiTunedCrop = cropName
    self.isCalibrated = true
    self.calibratedCrops = self.calibratedCrops or {}
    self.calibratedCrops[cropName] = true

    self.currentCrop = cropName
    if self.combine and self.combine.spec_rhm_Combine and self.combine.spec_rhm_Combine.loadCalculator then
        self.combine.spec_rhm_Combine.loadCalculator.currentCrop = cropName
    end

    -- In multiplayer, notify clients of updated helper settings
    if self.combine and g_server and rhm_Combine and rhm_Combine.raiseSettingsDirty then
        rhm_Combine.raiseSettingsDirty(self.combine)
    end

    return true
end

-- EN: Sends a network request to the server to apply AUTO settings for the current crop.
--     In singleplayer, processes the event locally.
-- UA: Надсилає мережевий запит на сервер для застосування AUTO налаштувань для поточної культури.
--     В однокористувацькій грі обробляє подію локально.
function RHM_CombineMemory:requestAutoSettings()
    local pkgLevel = 1
    if self.combine and self.combine.spec_rhm_Combine then
        pkgLevel = self.combine.spec_rhm_Combine.packageLevel or 1
    end

    if pkgLevel < 4 then
        rhm_log("RHM [RHM_CombineMemory]: [!] requestAutoSettings ignored: requires Tier 4 (Opti-Harvest AI)")
        return
    end

    if not self.currentCrop then
        local text = g_i18n:hasText("rhm_msg_auto_need_crop") and g_i18n:getText("rhm_msg_auto_need_crop") or "Opti-Harvest AI: Harvest a few meters to begin auto-calibration!"
        if RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
            RHM_NotificationManager.INSTANCE:showNotification("Realistic Harvesting", text, 4000)
        elseif g_currentMission and g_currentMission.hud and g_currentMission.hud.showInGameMessage then
            g_currentMission.hud:showInGameMessage("Realistic Harvesting", text, -1)
        end
        return
    end

    if not self.combine or not (g_client or g_server) then return false end
    local event = RHM_CombineSettingsEvent.new(self.combine, "AUTO_SET", 1, false, nil, self.currentCrop)
    if g_server then
        event:run(nil)
    else
        g_client:getServerConnection():sendEvent(event)
    end
    return true
end

-- Show success only after the server has applied the requested calibration.
function RHM_CombineMemory:showAutoSettingsApplied()
    local cropTitle = self.currentCrop
    if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropTitle then
        cropTitle = RHM_CombineSettingsDatabase:getCropTitle(self.currentCrop)
    end
    local formatStr = g_i18n:hasText("rhm_msg_auto_calibrated") and g_i18n:getText("rhm_msg_auto_calibrated") or "Opti-Harvest AI: Auto-calibrated for %s!"
    local msg = string.format(formatStr, tostring(cropTitle))
    if RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
        RHM_NotificationManager.INSTANCE:showNotification("Realistic Harvesting", msg, 4000)
    elseif g_currentMission and g_currentMission.hud and g_currentMission.hud.showInGameMessage then
        g_currentMission.hud:showInGameMessage("Realistic Harvesting", msg, -1)
    end
end

-- EN: Sends a network request to the server to reset all settings to 50%.
-- UA: Надсилає мережевий запит на сервер для скидання всіх налаштувань до 50%.
function RHM_CombineMemory:requestResetSettings()
    if not self.currentCrop then return end

    if g_client and self.combine then
        local event = RHM_CombineSettingsEvent.new(self.combine, "RESET_SET", 1)
        if not g_server then
            g_client:getServerConnection():sendEvent(event)
        else
            event:run(nil)
        end
        rhm_log("RHM [RHM_CombineMemory]: RHM: [Sync] Requested RESET settings from server")
    end
end

-- EN: Loads the global user-saved profile for the current crop from RHM_ProfileManager.
--     If in multiplayer (client), sends a RHM_CombineSettingsEvent with the full profile.
--     Returns false if no profile exists.
-- UA: Завантажує глобально збережений профіль користувача для поточної культури з RHM_ProfileManager.
--     У мультиплеєрі (клієнт) надсилає RHM_CombineSettingsEvent з повним профілем.
--     Повертає false якщо профіль відсутній.
function RHM_CombineMemory:loadUserPreset(forAiWorker)
    if not self.currentCrop then return false end

    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    if not pm then return false end

    local profile = pm:getProfile(self.currentCrop)
    if profile then
        if g_client and self.combine then
            local event = RHM_CombineSettingsEvent.new(self.combine, forAiWorker and "AI_PRESET" or "",
                0, true, profile, self.currentCrop, "MANUAL")
            if not g_server then
                g_client:getServerConnection():sendEvent(event)
            else
                local conn = g_currentMission and g_currentMission.player and g_currentMission.player.serverConnection or nil
                event:run(conn)
            end
        else
            -- EN: Direct application (single player without g_client). Dynamically apply all active params.
            -- UA: Пряме застосування (однокористувацька гра без g_client). Динамічно застосовуємо всі активні параметри.
            local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
            for _, paramName in ipairs(activeParams) do
                if profile[paramName] ~= nil then
                    self.currentSettings[paramName] = profile[paramName]
                end
            end
            self.currentSettings.targetEngineLoad = profile.targetEngineLoad or 90
            self.isCalibrated = true
            if self.currentCrop and self.currentCrop ~= "" then
                self.calibratedCrops = self.calibratedCrops or {}
                self.calibratedCrops[self.currentCrop] = true
            end
        end
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [OK] Global profile applied for %s", self.currentCrop))
        return true
    else
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: No global user preset found for %s", self.currentCrop))
        return false
    end
end

-- EN: Evaluates all current settings against the crop's optimal database values.
--     Returns separate efficiency (speed) and loss penalties, plus a warnings table.
--     Feeder/Rotor affect efficiency (throughput), Fan/Sieves affect crop loss (separation quality).
-- UA: Оцінює всі поточні налаштування відносно оптимальних значень бази даних для культури.
--     Повертає окремо штрафи за ефективність (швидкість) і втрати врожаю, плюс таблицю попереджень.
--     Подача/Ротор впливають на ефективність (пропускну здатність), Вентилятор/Решета — на втрати (якість очищення).
function RHM_CombineMemory:checkSettingsForCrop(cropName, context, returnWarnings)
    if self.machineType == "forage" and (cropName == "MAIZE" or cropName == "CORN") then
        cropName = "MAIZE_FORAGE"
    end
    if not context and self.combine and self.combine.spec_rhm_Combine then
        local rhmSpec = self.combine.spec_rhm_Combine
        self._cachedContext = self._cachedContext or {}
        local ctx = self._cachedContext
        local dayTimeHours, isRaining = getEnvironmentContext()
        ctx.machineType = self.machineType
        ctx.moisture = (rhmSpec.data and rhmSpec.data.moisture) or 0
        ctx.moistureLimit = (rhmSpec.data and rhmSpec.data.moistureLimit) or nil
        ctx.moistureMinDry = (rhmSpec.data and rhmSpec.data.moistureMinDry) or nil
        ctx.dryLossRate = (rhmSpec.data and rhmSpec.data.dryLossRate) or nil
        ctx.soilFrost = (rhmSpec.data and rhmSpec.data.soilFrost) or nil
        ctx.soilTypeIdx = (rhmSpec.data and rhmSpec.data.soilTypeIdx) or nil
        ctx.moistureMode = (rhmSpec.data and rhmSpec.data.moistureMode) or nil
        ctx.strawWetnessRatio = (rhmSpec.data and rhmSpec.data.strawWetnessRatio) or nil
        ctx.soilMoisturePct = (rhmSpec.data and rhmSpec.data.soilMoisturePct) or nil
        ctx.yield = resolveStableYield(rhmSpec)
        ctx.weedRatio = (rhmSpec.data and rhmSpec.data.weedRatio) or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.currentWeedRatio) or 0
        ctx.isPickup = (rhmSpec.data and rhmSpec.data.isPickup) or false
        ctx.fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex)
        ctx.fruitType = rhmSpec.lastFruitType
        ctx.dayTime = dayTimeHours
        ctx.isRaining = isRaining
        context = ctx
    end

    local optimalSettings = RHM_CombineSettingsDatabase:getSettingsForCrop(cropName, context)

    if not optimalSettings then
        return 0, 0, returnWarnings and {} or nil
    end

    local warnings = returnWarnings and {} or nil
    local efficiencyScore = 0  -- EN: Impacts throughput/speed / UA: Впливає на пропускну здатність/швидкість
    local lossScore = 0        -- EN: Impacts direct crop loss / UA: Впливає на прямі втрати врожаю
    local clogRiskSum = 0      -- EN: Proportional green-zone exit clogging risk / UA: Пропорційний ризик забивання при виході з зеленої зони

    local effParamCount = 0
    local lossParamCount = 0
    local activeParamsList = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
    local totalActiveParams = math.max(1, #activeParamsList)

    for _, param in ipairs(activeParamsList) do
        local value = self.currentSettings[param]
        if value ~= nil and optimalSettings[param] then
            local optimal   = optimalSettings[param].optimal
            local tolerance = optimalSettings[param].tolerance
            local deviation = math.abs(value - optimal)

            local score = 0
            if deviation <= tolerance then
                -- EN: GREEN ZONE: Within tolerance = 100% factory efficiency, 0 penalty, 0 bonus, 0 clogging risk.
                -- UA: ЗЕЛЕНА ЗОНА: У межах допуску = 100% заводський ККД, 0 штрафу, 0 бонусу, 0 ризику забивання.
                score = 0.0
            else
                -- EN: RED ZONE: Maladjustment penalty only, capped at 6.0 per parameter.
                -- UA: ЧЕРВОНА ЗОНА: Тільки штраф за розрегулювання, обмежений до 6.0 на параметр.
                local excess = deviation - tolerance
                score = math.min(6.0, excess * 0.33)

                -- Proportional green-zone exit clogging contribution:
                -- Small deviations just outside the green band produce gentle risk; large deviations scale up smoothly.
                -- Physical direction weighting:
                --   LOW rotor RPM (stalling inertia), LOW concave clearance (pinched throat),
                --   and LOW sieve/fan (choked tailings elevator & shoe mat) choke mass directly (weight 1.0 - 1.15).
                --   HIGH settings (over-speed or wide-open clearance/sieves) pass straw more easily (weight 0.45).
                local isLow = (value < optimal)
                local dirWeight = isLow and 1.05 or 0.45
                if param == "rotor" and isLow then
                    dirWeight = 1.25
                elseif (param == "concave" or param == "feeder") and isLow then
                    dirWeight = 1.15
                elseif (param == "lowerSieve" or param == "upperSieve") and isLow then
                    dirWeight = 1.00
                elseif param == "fan" and isLow then
                    dirWeight = 0.85
                end
                local maxSpan = math.max(20.0, (isLow and (optimal - tolerance) or (100.0 - (optimal + tolerance))))
                local normExcess = math.min(1.25, excess / maxSpan)
                local paramClogRisk = (normExcess ^ 1.20) * dirWeight
                clogRiskSum = clogRiskSum + paramClogRisk

                if warnings then
                    table.insert(warnings, {
                        param    = param,
                        current  = value,
                        optimal  = optimal,
                        deviation = deviation,
                        penalty  = score,
                    })
                end
            end

            -- EN: Route penalty to the appropriate physical effect based on parameter type.
            --     GRAIN: rotor/concave → efficiency (threshing) | fan/upperSieve/lowerSieve → loss (cleaning)
            --     FORAGE: all params → efficiency only (silage choppers have no grain to lose)
            --     ROOT: all params → efficiency only (no fan, no sieve losses)
            -- UA: Направляємо штраф до відповідного фізичного ефекту залежно від параметру.
            local isForage = (self.machineType == "forage")
            local isRoot   = (self.machineType == "root")
            local isGrapeOrOlive = (self.machineType == "grape" or self.machineType == "olive")

            if isForage then
                -- EN: FORAGE: drum/feeder/blower govern chopping & discharge efficiency; silage choppers have 0% grain loss
                efficiencyScore = efficiencyScore + score
                effParamCount = effParamCount + 1
            elseif isRoot then
                -- EN: ROOT: cleaning turbines (rotor) and shaker webs (fan) govern both soil drag efficiency and root bruising/drop loss
                if param == "feeder" then
                    efficiencyScore = efficiencyScore + score
                    effParamCount = effParamCount + 1
                else
                    efficiencyScore = efficiencyScore + (score * 0.60)
                    lossScore = lossScore + (score * 0.40)
                    effParamCount = effParamCount + 0.60
                    lossParamCount = lossParamCount + 0.40
                end
            elseif isGrapeOrOlive then
                -- EN: GRAPE/OLIVE:
                --     rotor (shakers): under-shaking leaves fruit on vine; over-shaking crushes fruit & increases drag
                --     fan (extractors): over-suction pulls berries/olives into fan exhaust (direct crop loss)
                --     feeder (conveyor): bucket speed governs flow capacity (efficiency)
                if param == "rotor" then
                    efficiencyScore = efficiencyScore + (score * 0.5)
                    lossScore = lossScore + (score * 0.5)
                    effParamCount = effParamCount + 0.5
                    lossParamCount = lossParamCount + 0.5
                elseif param == "fan" then
                    lossScore = lossScore + score
                    lossParamCount = lossParamCount + 1
                elseif param == "feeder" then
                    efficiencyScore = efficiencyScore + score
                    effParamCount = effParamCount + 1
                else
                    efficiencyScore = efficiencyScore + (score * 0.5)
                    lossScore = lossScore + (score * 0.5)
                    effParamCount = effParamCount + 0.5
                    lossParamCount = lossParamCount + 0.5
                end
            elseif param == "rotor" or param == "concave" or param == "feeder" then
                -- EN: GRAIN: rotor/concave/feeder control threshing & intake → primarily efficiency
                efficiencyScore = efficiencyScore + score
                effParamCount = effParamCount + 1
            elseif param == "fan" or param == "upperSieve" or param == "lowerSieve" then
                -- EN: GRAIN: fan/sieves control cleaning → primarily crop loss
                lossScore = lossScore + score
                lossParamCount = lossParamCount + 1
            else
                -- EN: Unknown param — split penalty evenly
                efficiencyScore = efficiencyScore + (score * 0.5)
                lossScore = lossScore + (score * 0.5)
                effParamCount = effParamCount + 0.5
                lossParamCount = lossParamCount + 0.5
            end
        end
    end

    -- EN: Normalize scores so that machines with fewer parameters (e.g., forage/root)
    --     can still reach the same max penalty as 5-parameter grain combines.
    -- UA: Нормалізуємо бали, щоб машини з меншою кількістю параметрів (напр., форажні/бурякові)
    --     могли досягати тих же максимальних штрафів, що й 5-параметрові зернові комбайни.
    if effParamCount > 0 then
        -- Grain combines have 2 efficiency params (feeder, rotor). We scale to 2.
        efficiencyScore = efficiencyScore * (2.0 / effParamCount)
    end

    if lossParamCount > 0 then
        -- Grain combines have 3 loss params (fan, upperSieve, lowerSieve). We scale to 3.
        lossScore = lossScore * (3.0 / lossParamCount)
    end

    -- EN: Clamp penalties strictly to [0.0, 25.0] (no negative/bonus values).
    -- UA: Обмежуємо штрафи строго до [0.0, 25.0] (жодних від'ємних значень/бонусів).
    local efficiencyPenalty = math.max(0.0, math.min(efficiencyScore, 25.0))
    local lossPenalty = math.max(0.0, math.min(lossScore, 25.0))

    -- Normalize clogging risk across active machine parameters (0.0 in green zone, up to ~1.5 when all sliders are severely misadjusted)
    self.settingsClogRisk = math.min(1.5, (clogRiskSum / totalActiveParams) * 1.45)

    return efficiencyPenalty, lossPenalty, warnings
end

---EN: Evaluates physical subsystem symptom diagnostics for SEPARATION (threshing/intake) and CLEANING (fan/sieves).
---    Helps operators (especially on Tier 1 without green-zone markers) diagnose whether drag/loss comes from
---    over-tight/slow threshing or excessive airflow/pinched sieves.
---UA: Оцінює фізичну діагностику вузлів SEPARATION (обмолот/подача) та CLEANING (вентилятор/решета).
---    Допомагає комбайнерам (особливо на Tier 1 без зелених зон) зрозуміти причину опору або втрат.
function RHM_CombineMemory:getSubsystemDiagnostics(cropName, context)
    cropName = cropName or self.currentCrop
    if not cropName then return nil end

    if not context and self.combine and self.combine.spec_rhm_Combine then
        local rhmSpec = self.combine.spec_rhm_Combine
        self._cachedContext = self._cachedContext or {}
        local ctx = self._cachedContext
        local dayTimeHours, isRaining = getEnvironmentContext()
        ctx.machineType = self.machineType
        ctx.moisture = (rhmSpec.data and rhmSpec.data.moisture) or 0
        ctx.moistureLimit = (rhmSpec.data and rhmSpec.data.moistureLimit) or nil
        ctx.moistureMinDry = (rhmSpec.data and rhmSpec.data.moistureMinDry) or nil
        ctx.dryLossRate = (rhmSpec.data and rhmSpec.data.dryLossRate) or nil
        ctx.soilFrost = (rhmSpec.data and rhmSpec.data.soilFrost) or nil
        ctx.soilTypeIdx = (rhmSpec.data and rhmSpec.data.soilTypeIdx) or nil
        ctx.moistureMode = (rhmSpec.data and rhmSpec.data.moistureMode) or nil
        ctx.strawWetnessRatio = (rhmSpec.data and rhmSpec.data.strawWetnessRatio) or nil
        ctx.soilMoisturePct = (rhmSpec.data and rhmSpec.data.soilMoisturePct) or nil
        ctx.yield = resolveStableYield(rhmSpec)
        ctx.weedRatio = (rhmSpec.data and rhmSpec.data.weedRatio) or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.currentWeedRatio) or 0
        ctx.isPickup = (rhmSpec.data and rhmSpec.data.isPickup) or false
        ctx.fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex)
        ctx.fruitType = rhmSpec.lastFruitType
        ctx.dayTime = dayTimeHours
        ctx.isRaining = isRaining
        context = ctx
    end

    local optimalSettings = RHM_CombineSettingsDatabase:getSettingsForCrop(cropName, context)
    if not optimalSettings then return nil end

    local cur = self.currentSettings or {}

    local function diagText(key, fallback)
        if g_i18n ~= nil and g_i18n.hasText ~= nil and g_i18n:hasText(key) then
            return g_i18n:getText(key)
        end
        return fallback
    end

    -- 1. SEPARATION Subsystem (Rotor + Concave/Feeder)
    local sepStatus = diagText("rhm_diag_optimal", "OPTIMAL")
    local sepSeverity = 0 -- 0=Optimal, 1=Mild, 2=Critical
    local rOpt = optimalSettings.rotor and optimalSettings.rotor.optimal
    local rTol = (optimalSettings.rotor and optimalSettings.rotor.tolerance) or 6
    local rVal = cur.rotor or rOpt or 50
    local rExcess = rOpt and (math.abs(rVal - rOpt) - rTol) or 0

    local cParam = optimalSettings.feeder and "feeder" or (optimalSettings.concave and "concave" or nil)
    local cOpt = cParam and optimalSettings[cParam] and optimalSettings[cParam].optimal
    local cTol = (cParam and optimalSettings[cParam] and optimalSettings[cParam].tolerance) or 6
    local cVal = (cParam and cur[cParam]) or cur.feeder or cur.concave or cOpt or 50
    local cExcess = cOpt and (math.abs(cVal - cOpt) - cTol) or 0

    if (rExcess > 0) or (cExcess > 0) then
        local maxExc = math.max(rExcess, cExcess)
        sepSeverity = (maxExc > 10) and 2 or 1
        if rExcess >= cExcess and rOpt then
            if rVal < rOpt then
                sepStatus = diagText("rhm_diag_sep_under", "UNDER-THRESH / SLUG RISK")
            else
                sepStatus = diagText("rhm_diag_sep_over", "OVER-SPEED / GRAIN CRACK")
            end
        elseif cOpt then
            if cVal < cOpt then
                sepStatus = diagText("rhm_diag_sep_tight", "TIGHT CONCAVE / HIGH DRAG")
            else
                sepStatus = diagText("rhm_diag_sep_wide", "WIDE CLEARANCE / UNTHRESHED")
            end
        end
    end

    -- 2. CLEANING Subsystem (Fan + Upper/Lower Sieves)
    local clnStatus = diagText("rhm_diag_optimal", "OPTIMAL")
    local clnSeverity = 0
    local fOpt = optimalSettings.fan and optimalSettings.fan.optimal
    local fTol = (optimalSettings.fan and optimalSettings.fan.tolerance) or 6
    local fVal = cur.fan or fOpt or 50
    local fExcess = fOpt and (math.abs(fVal - fOpt) - fTol) or 0

    local uOpt = optimalSettings.upperSieve and optimalSettings.upperSieve.optimal
    local uTol = (optimalSettings.upperSieve and optimalSettings.upperSieve.tolerance) or 6
    local uVal = cur.upperSieve or uOpt or 50
    local uExcess = uOpt and (math.abs(uVal - uOpt) - uTol) or 0

    local lOpt = optimalSettings.lowerSieve and optimalSettings.lowerSieve.optimal
    local lTol = (optimalSettings.lowerSieve and optimalSettings.lowerSieve.tolerance) or 6
    local lVal = cur.lowerSieve or lOpt or 50
    local lExcess = lOpt and (math.abs(lVal - lOpt) - lTol) or 0

    if (fExcess > 0) or (uExcess > 0) or (lExcess > 0) then
        local maxExc = math.max(fExcess, uExcess, lExcess)
        clnSeverity = (maxExc > 10) and 2 or 1
        if fExcess >= uExcess and fExcess >= lExcess and fOpt then
            if fVal > fOpt then
                clnStatus = diagText("rhm_diag_cln_high_air", "HIGH AIRFLOW / BLOWOUT LOSS")
            else
                clnStatus = diagText("rhm_diag_cln_low_air", "LOW AIRFLOW / CHAFF MAT")
            end
        else
            local isSieveTight = (uExcess >= lExcess and uOpt and uVal < uOpt) or (lExcess > uExcess and lOpt and lVal < lOpt)
            if isSieveTight then
                clnStatus = diagText("rhm_diag_cln_tight", "SIEVES TIGHT / TAILINGS OVERFLOW")
            else
                clnStatus = diagText("rhm_diag_cln_wide", "SIEVES WIDE / TRASH IN TANK")
            end
        end
    end

    self._cachedDiagResult = self._cachedDiagResult or {}
    local res = self._cachedDiagResult
    res.sepStatus = sepStatus
    res.sepSeverity = sepSeverity
    res.clnStatus = clnStatus
    res.clnSeverity = clnSeverity
    return res
end

-- EN: Sets a single parameter value (0-100) and switches to MANUAL mode.
-- UA: Встановлює значення одного параметру (0-100) і перемикає в MANUAL режим.
function RHM_CombineMemory:setParameter(paramName, value)
    -- Symmetrical concave / feeder mapping for grain combine clearance
    local altParam = nil
    if paramName == "concave" and self.currentSettings["feeder"] ~= nil then
        altParam = "feeder"
    elseif paramName == "feeder" and self.currentSettings["concave"] ~= nil then
        altParam = "concave"
    end

    if self.currentSettings[paramName] ~= nil or (altParam and self.currentSettings[altParam] ~= nil) then
        self.aiTunedCrop = nil
        if paramName == "targetEngineLoad" then
            self.currentSettings[paramName] = math.max(70, math.min(100, value))
            return true
        end
        local clamped = math.max(0, math.min(100, value))
        if self.currentSettings[paramName] ~= nil then
            self.currentSettings[paramName] = clamped
        end
        if altParam and self.currentSettings[altParam] ~= nil then
            self.currentSettings[altParam] = clamped
        end
        self.aiTunedCrop = nil
        self.hasManualTuning = true
        self.manualTunedCrop = self.currentCrop
        self.isCalibrated = true
        if self.currentCrop and self.currentCrop ~= "" then
            self.calibratedCrops = self.calibratedCrops or {}
            self.calibratedCrops[self.currentCrop] = true
        end
        return true
    end
    return false
end

---EN: Loads a saved named profile from RHM_ProfileManager into the current combine.
---UA: Завантажує збережений іменований профіль із RHM_ProfileManager у поточний комбайн.
function RHM_CombineMemory:loadProfile(profileName)
    if not profileName or profileName == "" then
        return false
    end
    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    if not pm then
        return false
    end
    local list = pm.getNamedProfiles and pm:getNamedProfiles() or {}
    local targetLower = string.lower(tostring(profileName))
    for _, prof in ipairs(list) do
        if prof and prof.name and string.lower(tostring(prof.name)) == targetLower then
            if self.applyNamedProfile then
                self:applyNamedProfile(prof)
            elseif prof.settings then
                for k, v in pairs(prof.settings) do
                    self.currentSettings[k] = v
                end
                if self.currentSettings.feeder ~= nil then
                    self.currentSettings.concave = self.currentSettings.feeder
                end
                self.currentProfile = prof.name
                if self.combine and rhm_Combine and rhm_Combine.raiseSettingsDirty then
                    rhm_Combine.raiseSettingsDirty(self.combine)
                end
            end
            return true
        end
    end
    return false
end

-- EN: Returns the number of profiles currently available.
-- UA: Повертає кількість поточно доступних профілів.
function RHM_CombineMemory:getProfileCount()
    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    if pm and pm.getNamedProfiles then
        local list = pm:getNamedProfiles()
        return list and #list or 0
    end
    return self.profileCount or 0
end

-- EN: Returns an alphabetically sorted list of all saved profile names.
-- UA: Повертає алфавітно відсортований список всіх збережених назв профілів.
function RHM_CombineMemory:getProfileNames()
    local names = {}
    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    if pm and pm.getNamedProfiles then
        local list = pm:getNamedProfiles()
        for _, prof in ipairs(list or {}) do
            if prof and prof.name then
                table.insert(names, tostring(prof.name))
            end
        end
    elseif self.savedProfiles then
        for profileName, _ in pairs(self.savedProfiles) do
            table.insert(names, profileName)
        end
    end
    table.sort(names)
    return names
end

-- EN: Updates harvesting statistics for the current profile: total harvested and rolling average loss.
--     Uses the crop's actual fill type density from g_fillTypeManager for accurate mass calculation.
-- UA: Оновлює статистику збирання для поточного профілю: загальний збір і ковзаюче середнє втрат.
--     Використовує реальну густину типу врожаю з g_fillTypeManager для точного розрахунку маси.
function RHM_CombineMemory:updateStatistics(harvestedLiters, cropLoss, cropName)
    if self.currentProfile and self.savedProfiles and self.savedProfiles[self.currentProfile] then
        local profile = self.savedProfiles[self.currentProfile]

        -- EN: Get density from fill type manager, fallback to 0.75 kg/L if not available.
        -- UA: Отримуємо густину з менеджера типів врожаю, запасний варіант 0.75 кг/л.
        local density = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter and RHM_UnitConverter.getCropDensityKgPerLiter(cropName)) or 0.75

        local tons = harvestedLiters * density / 1000
        profile.stats.totalHarvested = profile.stats.totalHarvested + tons

        -- EN: Update rolling average loss (5% blend toward new value).
        -- UA: Оновлюємо ковзаюче середнє втрат (5% змішування до нового значення).
        if profile.stats.averageLoss == 0 then
            profile.stats.averageLoss = cropLoss
        else
            profile.stats.averageLoss = profile.stats.averageLoss * 0.95 + cropLoss * 0.05
        end
    end
end

-- EN: Switches to a new crop: updates the active crop name and synchronizes with server.
--     Does NOT auto-save or auto-load profiles, and does NOT alter combine settings.
--     The combine's mechanical settings remain untouched until the player manually adjusts them,
--     loads a saved preset via [Load Preset], or triggers AUTO calibration (Tier 4).
-- UA: Перемикається на нову культуру: оновлює активну назву культури та синхронізує з сервером.
--     НЕ зберігає та НЕ завантажує профілі автоматично, і НЕ змінює налаштування комбайна.
--     Механічні налаштування комбайна залишаються незмінними, доки гравець вручну не налаштує їх,
--     не завантажить збережений пресет через [Load Preset], або не запустить AUTO калібрування (Тір 4).
function RHM_CombineMemory:switchCrop(newCropName)
    if not newCropName then
        return
    end

    -- EN: Normalize alias to canonical crop key (e.g. PEAS -> PEA, CORN -> MAIZE)
    -- UA: Нормалізуємо аліас до канонічного ключа культури (напр. PEAS -> PEA, CORN -> MAIZE)
    if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName then
        newCropName = RHM_CombineSettingsDatabase:getCanonicalCropName(newCropName) or newCropName
    end

    if self.machineType == "forage" and (newCropName == "MAIZE" or newCropName == "CORN") then
        newCropName = "MAIZE_FORAGE"
    end

    -- EN: Normalize alias to active map crop name if needed (e.g. LINSEED -> FLAX if map uses FLAX)
    -- UA: Нормалізуємо аліас до активної назви культури карти якщо потрібно (напр. LINSEED -> FLAX якщо карта має FLAX)
    if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.validMapCrops then
        if not RHM_CombineSettingsDatabase.validMapCrops[newCropName] then
            local alias = RHM_CombineSettingsDatabase.cropAliases and RHM_CombineSettingsDatabase.cropAliases[newCropName]
            if alias and RHM_CombineSettingsDatabase.validMapCrops[alias] then
                newCropName = alias
            end
        end
    end

    if newCropName == self.currentCrop then
        return
    end

    self.currentCrop = newCropName
    self.aiTunedCrop = nil
    if self.combine and self.combine.spec_rhm_Combine then
        self.combine.spec_rhm_Combine._lastAiTunedCrop = nil
        self.combine.spec_rhm_Combine._rhmLastValidYield = 0
        if self.combine.spec_rhm_Combine.loadCalculator then
            self.combine.spec_rhm_Combine.loadCalculator.lastValidYield = 0
            self.combine.spec_rhm_Combine.loadCalculator.currentCrop = newCropName
        end
    end
    if self.calibratedCrops and self.calibratedCrops[newCropName] then
        self.isCalibrated = true
    else
        self.isCalibrated = false
    end

    -- EN: Reset yield calibration for new crop
    -- UA: Скидаємо калібрування врожайності для нової культури
    self.currentYieldCalibration = 1.0

    rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: Detected crop: %s (current settings retained)", newCropName))

    -- EN: Synchronize with server if in multiplayer
    -- UA: Синхронізуємо з сервером у мультиплеєрі
    if self.combine then
        if g_client and not g_server then
            local event = RHM_CombineSettingsEvent.new(self.combine, "CROP", 0, false, nil, newCropName)
            g_client:getServerConnection():sendEvent(event)
        elseif g_server and rhm_Combine and rhm_Combine.raiseSettingsDirty then
            rhm_Combine.raiseSettingsDirty(self.combine)
        end
    end

    if RHM_Api and RHM_Api.dispatch then
        RHM_Api.dispatch("onCropChanged", self.combine, newCropName)
    end
end

-- ============================================================================
-- EN: GUI HELPER WRAPPERS — simplify interaction between GUI and memory.
-- UA: ОБГОРТКИ ДЛЯ GUI — спрощують взаємодію між GUI і пам'яттю.
-- ============================================================================

-- EN: Updates a single setting and sends a network event to the server in multiplayer.
-- UA: Оновлює одне налаштування і надсилає мережеву подію серверу в мультиплеєрі.
function RHM_CombineMemory:updateSetting(param, value)
    local success = self:setParameter(param, value)
    if success then

        if RHM_Api and RHM_Api.dispatch then
            RHM_Api.dispatch("onSettingsChanged", self.combine, self.currentSettings)
        end

        if (g_client or g_server) and self.combine then
            local event = RHM_CombineSettingsEvent.new(self.combine, param, self.currentSettings[param], false, nil)
            if not g_server then
                g_client:getServerConnection():sendEvent(event)
            else
                local conn = g_currentMission and g_currentMission.player and g_currentMission.player.serverConnection or nil
                event:run(conn)
            end
        end
    end
    return success
end

-- EN: Alias for saveCurrentProfile for backward compatibility with GUI code.
-- UA: Псевдонім для saveCurrentProfile для зворотної сумісності з кодом GUI.
function RHM_CombineMemory:saveProfile(cropName)
    return self:saveCurrentProfile(cropName)
end

---EN: Dynamic auto-trim active settings towards live optimal targets on Tier 4 Opti-Harvest AI
---    (for AI workers following aiHelperTuning, and for player-driven combines when playerAutoTrim is enabled).
---UA: Динамічне підлаштування активних налаштувань до живих оптимальних цілей на комбайні Tier 4 Opti-Harvest AI
---    (для AI-помічника з урахуванням aiHelperTuning, та для гравця коли увімкнений playerAutoTrim).
function RHM_CombineMemory:updateAutoTrim(dt, forceImmediate)
    if not self.currentCrop then
        return
    end
    local rhmSpec = self.combine and self.combine.spec_rhm_Combine
    if not rhmSpec or (rhmSpec.packageLevel or 1) < 4 then
        return
    end

    local isAi = (self.combine and rhm_Combine and rhm_Combine.isAiWorkerActive and rhm_Combine.isAiWorkerActive(self.combine)) == true
    local playerTrimOn = (self.playerAutoTrim == true)

    if playerTrimOn then
        -- Player explicitly enabled Auto-Trim on this Tier 4 combine: works under both player & AI control
        if not forceImmediate then
            self.autoTrimTimer = (self.autoTrimTimer or 0) + dt
            if self.autoTrimTimer < 1200 then
                return
            end
            self.autoTrimTimer = 0
        else
            self.autoTrimTimer = 0
        end
    elseif isAi then
        local aiTuningMode = 1
        if g_realisticHarvestManager and g_realisticHarvestManager.settings then
            aiTuningMode = g_realisticHarvestManager.settings.aiHelperTuning or 1
        end
        -- Never auto-trim when AI helper tuning is Disabled (3)
        if aiTuningMode == 3 then
            return
        end
        -- Under Keep Player Settings (1), never overwrite player-adjusted or loaded profile settings
        if aiTuningMode == 1 and ((self.hasManualTuning == true) or (self.aiTunedCrop ~= self.currentCrop)) then
            return
        end
        local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(self.combine)) or self.combine
        local speed = (self.combine and self.combine.getLastSpeed and self.combine:getLastSpeed()) or 0
        if speed < 0.5 and carrier and carrier ~= self.combine and carrier.getLastSpeed then
            speed = carrier:getLastSpeed() or 0
        end
        if speed < 1.0 then
            return
        end
        self.autoTrimTimer = (self.autoTrimTimer or 0) + dt
        if self.autoTrimTimer < 2500 then
            return
        end
        self.autoTrimTimer = 0
    else
        return
    end

    local dayTimeHours, isRaining = getEnvironmentContext()
    self._cachedContext = self._cachedContext or {}
    local context = self._cachedContext
    context.machineType = self.machineType
    context.moisture = (rhmSpec.data and rhmSpec.data.moisture) or 0
    context.moistureLimit = (rhmSpec.data and rhmSpec.data.moistureLimit) or nil
    context.moistureMinDry = (rhmSpec.data and rhmSpec.data.moistureMinDry) or nil
    context.dryLossRate = (rhmSpec.data and rhmSpec.data.dryLossRate) or nil
    context.soilFrost = (rhmSpec.data and rhmSpec.data.soilFrost) or nil
    context.soilTypeIdx = (rhmSpec.data and rhmSpec.data.soilTypeIdx) or nil
    context.moistureMode = (rhmSpec.data and rhmSpec.data.moistureMode) or nil
    context.strawWetnessRatio = (rhmSpec.data and rhmSpec.data.strawWetnessRatio) or nil
    context.soilMoisturePct = (rhmSpec.data and rhmSpec.data.soilMoisturePct) or nil
    context.yield = resolveStableYield(rhmSpec)
    context.weedRatio = (rhmSpec.data and rhmSpec.data.weedRatio) or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.currentWeedRatio) or 0
    context.isPickup = (rhmSpec.data and rhmSpec.data.isPickup) or false
    context.fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex)
    context.fruitType = rhmSpec.lastFruitType
    context.dayTime = dayTimeHours
    context.isRaining = isRaining

    local optimalSettings = RHM_CombineSettingsDatabase:getSettingsForCrop(self.currentCrop, context)
    if not optimalSettings then return end

    local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
    local changed = false

    for _, pName in ipairs(activeParams) do
        if optimalSettings[pName] and optimalSettings[pName].optimal then
            local target = optimalSettings[pName].optimal
            local cur = self.currentSettings[pName] or 50
            local diff = math.abs(cur - target)
            if diff >= 1 then
                -- EN: Proportional trim step: fast convergence on large discrepancy, fine 1% step when close
                -- UA: Пропорційний крок підлаштування: швидке виправлення великих похибок, тонкий крок 1% поблизу оптимуму
                local stepSize = 1
                if diff >= 20 then
                    stepSize = math.min(8, math.floor(diff * 0.4))
                elseif diff >= 5 then
                    stepSize = math.min(3, math.floor(diff * 0.25))
                end
                local direction = (target > cur) and 1 or -1
                local nextVal = cur + (direction * stepSize)
                self.currentSettings[pName] = nextVal
                if pName == "feeder" then
                    self.currentSettings["concave"] = nextVal
                end
                changed = true
            end
        end
    end

    if changed then
        self.lastAutoTrimTime = g_time or 0
        if self.combine and rhm_Combine and rhm_Combine.raiseSettingsDirty then
            rhm_Combine.raiseSettingsDirty(self.combine)
        end
    end
end

---EN: Requests enabling/disabling player Auto-Trim on Tier 4 combines (server-authoritative).
---UA: Надсилає запит на увімкнення/вимкнення Auto-Trim для гравця на комбайні Tier 4.
function RHM_CombineMemory:requestSetPlayerAutoTrim(enabled)
    local rhmSpec = self.combine and self.combine.spec_rhm_Combine
    if not rhmSpec or (rhmSpec.packageLevel or 1) < 4 then
        return false
    end
    if not self.combine or not (g_client or g_server) then return false end
    local val = (enabled == true) and 1 or 0
    local event = RHM_CombineSettingsEvent.new(self.combine, "AUTO_TRIM", val)
    if g_server then
        event:run(nil)
    else
        g_client:getServerConnection():sendEvent(event)
    end
    return true
end

---EN: Requests enabling/disabling Active Anti-Slug speed protection on Tier 4 combines (server-authoritative).
---UA: Надсилає запит на увімкнення/вимкнення захисту Anti-Slug на комбайні Tier 4.
function RHM_CombineMemory:requestSetAntiSlug(enabled)
    local rhmSpec = self.combine and self.combine.spec_rhm_Combine
    if not rhmSpec or (rhmSpec.packageLevel or 1) < 4 then
        return false
    end
    if not self.combine or not (g_client or g_server) then return false end
    local val = (enabled == true) and 1 or 0
    local event = RHM_CombineSettingsEvent.new(self.combine, "ANTI_SLUG", val)
    if g_server then
        event:run(nil)
    else
        g_client:getServerConnection():sendEvent(event)
    end
    return true
end

---EN: Computes displayed sweet-spot center & tolerance for a given electronics tier (zero allocations).
---    Tier 1: hidden (nil, nil).
---    Tier 2: wide approximate factory guide without live weather/moisture offset + stable per-crop bias (-5..+5).
---    Tier 3-4: exact live optimal target and tolerance.
---UA: Обчислює центр і ширину зеленої зони для заданого рівня електроніки (без алокацій таблиць).
function RHM_CombineMemory:getDisplayOptimalForTier(cropName, paramName, packageLevel, exactOptimal, exactTolerance)
    local lvl = packageLevel or 1
    if lvl < 2 then
        return nil, nil
    end
    if lvl >= 3 then
        return exactOptimal, exactTolerance
    end

    local baseOpt = exactOptimal or 50
    if cropName and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getSettingsForCrop then
        self._t2BaseCtx = self._t2BaseCtx or {}
        self._t2BaseCtx.machineType = self.machineType
        self._t2BaseCtx.skipEnvOffsets = true
        local baseSet = RHM_CombineSettingsDatabase:getSettingsForCrop(cropName, self._t2BaseCtx)
        local entry = baseSet and baseSet[paramName]
        if type(entry) == "table" and entry.optimal ~= nil then
            baseOpt = tonumber(entry.optimal) or baseOpt
        elseif type(entry) == "number" then
            baseOpt = entry
        end
    end

    -- Deterministic per-crop/per-parameter offset (-5..+5) so the Tier 2 guide stays stable (never flickers).
    local keyStr = tostring(cropName or "") .. ":" .. tostring(paramName or "")
    local h = 0
    for i = 1, #keyStr do
        h = (h * 31 + string.byte(keyStr, i)) % 100000
    end
    local bias = (h % 11) - 5

    local dispOpt = math.max(5, math.min(95, math.floor(baseOpt + bias + 0.5)))
    local dispTol = math.max(12, math.floor(((exactTolerance or 5) * 2.3) + 0.5))
    return dispOpt, dispTol
end

rhm_log("RHM [RHM_CombineMemory]: [OK] RHM_CombineMemory class loaded")
