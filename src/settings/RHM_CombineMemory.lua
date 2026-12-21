-- EN: Manages per-combine settings memory including current crop detection, operating mode (AUTO/MANUAL),
--     and per-parameter settings (fan, rotor, sieves, feeder). Interfaces with RHM_ProfileManager for
--     global persistent profiles, and sends network events when settings change in multiplayer.
-- UA: Керує пам'яттю налаштувань для кожного комбайна: detectування поточної культури,
--     режим роботи (AUTO/MANUAL), і налаштування параметрів (вентилятор, ротор, решета, подача).
--     Взаємодіє з RHM_ProfileManager для глобальних збережених профілів, і надсилає мережеві події
--     при зміні налаштувань у мультиплеєрі.
RHM_CombineMemory = {}
local CombineMemory_mt = Class(RHM_CombineMemory)

-- EN: Tier 4 harvest automation strategy constants.
-- UA: Константи стратегій автоналаштування Tier 4.
RHM_CombineMemory.STRATEGY_BALANCED = 1
RHM_CombineMemory.STRATEGY_PURITY = 2
RHM_CombineMemory.STRATEGY_THROUGHPUT = 3

---EN: Single-source-of-truth crop quality grader (Class 1..4) and elevator price modifier (+5% / 0% / -8% / -16%).
---UA: Єдина функція класифікації якості партії (Клас 1..4) та модифікатора ціни елеватора (+5% / 0% / -8% / -16%).
function RHM_CombineMemory.computeCropQualityGrade(impurityPct, crackedPct, moisturePct, moistureLimit, ignoreMoisture)
    local imp = impurityPct or 0.0
    local crk = crackedPct or 0.0
    local wetEx = 0.0
    if (not ignoreMoisture) and (moisturePct or 0.0) > 0.1 then
        wetEx = math.max(0.0, moisturePct - (moistureLimit or 14.5))
    end
    if imp <= 1.8 and crk <= 2.2 and wetEx <= 0.5 then
        return 1, 0.05
    elseif imp <= 3.8 and crk <= 4.8 and wetEx <= 2.5 then
        return 2, 0.00
    elseif imp <= 7.0 and crk <= 9.0 and wetEx <= 5.5 then
        return 3, -0.08
    else
        return 4, -0.16
    end
end

---EN: Dynamic crop sensitivity multipliers (fragility, buoyancy, chaffLoad) with full modded-crop support.
---UA: Динамічні коефіцієнти чутливості культури (крихкість, летючість, полова) з підтримкою модових культур.
function RHM_CombineMemory.getCropQualitySensitivities(cropName, densityKgL, hasStraw)
    local n = (cropName and string.upper(cropName)) or ""
    local dens = (type(densityKgL) == "number" and densityKgL > 0.05) and densityKgL or 0.75
    if n:find("SOY", 1, true) or n:find("PEA", 1, true) or n:find("BEAN", 1, true)
        or n:find("LENTIL", 1, true) or n:find("CHICKPEA", 1, true) then
        return 1.55, 0.70, 0.90
    elseif n:find("CORN", 1, true) or n:find("MAIZE", 1, true) then
        return 1.45, 0.55, 0.75
    elseif n:find("SUNFLOWER", 1, true) or n:find("SAFFLOWER", 1, true) then
        return 1.25, 1.50, 0.95
    elseif n:find("CANOLA", 1, true) or n:find("RAPESEED", 1, true) or n:find("LINSEED", 1, true)
        or n:find("FLAX", 1, true) or n:find("POPPY", 1, true) or n:find("MUSTARD", 1, true)
        or n:find("GRASS_SEED", 1, true) or n:find("CLOVER", 1, true) then
        return 0.85, 1.60, 1.15
    elseif n:find("RICE", 1, true) then
        return 1.35, 0.90, 1.10
    elseif n:find("BUCKWHEAT", 1, true) then
        return 1.20, 1.15, 1.15
    elseif n:find("OAT", 1, true) then
        return 0.85, 1.35, 1.15
    elseif hasStraw then
        return 1.00, math.max(0.75, math.min(1.30, 0.78 / math.max(0.35, dens))), 1.05
    end
    local frag = (dens >= 0.74) and 1.15 or 0.95
    local buoy = math.max(0.65, math.min(1.55, 0.72 / math.max(0.30, dens)))
    return frag, buoy, 1.00
end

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
    if self.currentSettings["feeder"] ~= nil then
        self.currentSettings["concave"] = self.currentSettings["feeder"]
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
    self.harvestStrategy = RHM_CombineMemory.STRATEGY_BALANCED
    self.tailingsRatio = 0.0
    self.sepLossPct = 0.0
    self.clnLossPct = 0.0
    self.sieveSpeedBonus = 0.0
    self.instantImpurityPct = 0.0
    self.instantCrackedPct = 0.0
    self.instantGrainGrade = 0
    self.hasQualitySupport = false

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
                local clamped = math.max(0, math.min(100, profile[paramName]))
                self.currentSettings[paramName] = clamped
                if paramName == "feeder" then
                    self.currentSettings["concave"] = clamped
                end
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
    local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
    if forceOptimal and canAutoOptimal then
        -- EN: AUTO mode (Tier 4): analytical coupled optimizer respecting active strategy.
        -- UA: Режим AUTO (Тір 4): аналітичний оптимізатор з урахуванням активної стратегії.
        local optTarget = self:computeOptimalForStrategy(cropName, context, self.harvestStrategy or 1)
        if optTarget then
            for _, pName in ipairs(activeParams) do
                local optVal = optTarget[pName]
                local clamped = math.max(5, math.min(95, math.floor(((optVal ~= nil) and optVal or 50) + 0.5)))
                self.currentSettings[pName] = clamped
                if pName == "feeder" then
                    self.currentSettings["concave"] = clamped
                end
            end
        end
        self.isCalibrated = true
        if cropName and cropName ~= "" then
            self.calibratedCrops = self.calibratedCrops or {}
            self.calibratedCrops[cropName] = true
        end
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [OK] Opti-Harvest AI coupled settings applied for: %s (strat=%d)", cropName, self.harvestStrategy or 1))
    else
        -- EN: Factory baseline preset (available on all tiers).
        -- UA: Заводський базовий пресет (доступний на всіх тірах).
        local factory = RHM_CombineSettingsDatabase:getFactoryPresetForCrop(cropName, context)
        for _, pName in ipairs(activeParams) do
            local val = (factory and factory[pName] ~= nil) and factory[pName] or 50
            self.currentSettings[pName] = val
            if pName == "feeder" then
                self.currentSettings["concave"] = val
            end
        end
        self.currentSettings["targetEngineLoad"] = 90

        self.isCalibrated = (factory ~= nil)
        self.hasManualTuning = false
        if cropName and cropName ~= "" then
            self.calibratedCrops = self.calibratedCrops or {}
            self.calibratedCrops[cropName] = (factory ~= nil) and true or nil
        end
        rhm_log(string.format("RHM [RHM_CombineMemory]: RHM: [OK] Factory preset applied for: %s", cropName))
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
                    local clamped = math.max(0, math.min(100, savedProfile[pName]))
                    self.currentSettings[pName] = clamped
                    if pName == "feeder" then
                        self.currentSettings["concave"] = clamped
                    end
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

    local targetStrat = (pkgLevel >= 4) and (self.harvestStrategy or 1) or 1
    local optimalTarget = (pkgLevel >= 4)
        and self:computeOptimalForStrategy(cropName, context, targetStrat)
        or (RHM_CombineSettingsDatabase:getFactoryPresetForCrop(cropName, context) or self:computeOptimalForStrategy(cropName, context, 1))
    if not optimalTarget then
        return false
    end

    -- Tier-based variance around target (Tier 1: Factory ±10%, Tier 2: ±6%, Tier 3: ±2%, Tier 4: Exact strategy 0%)
    local varianceRange = 10
    if pkgLevel == 2 then
        varianceRange = 6
    elseif pkgLevel == 3 then
        varianceRange = 2
    elseif pkgLevel >= 4 then
        varianceRange = 0
    end

    local keptCount = 0
    local adjustedCount = 0

    for _, pName in ipairs(activeParams) do
        local optVal = optimalTarget[pName] or 50
        local curVal = self.currentSettings[pName]
        local workerOffset = (varianceRange > 0) and math.random(-varianceRange, varianceRange) or 0
        local workerVal = math.max(5, math.min(95, math.floor(optVal + workerOffset + 0.5)))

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
                if pName == "feeder" then
                    self.currentSettings["concave"] = workerVal
                end
                adjustedCount = adjustedCount + 1
            end
        else
            self.currentSettings[pName] = workerVal
            if pName == "feeder" then
                self.currentSettings["concave"] = workerVal
            end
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
                    local clamped = math.max(0, math.min(100, profile[paramName]))
                    self.currentSettings[paramName] = clamped
                    if paramName == "feeder" then
                        self.currentSettings["concave"] = clamped
                    end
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
-- Helper: fills reusable context table (zero hot-loop allocations).
function RHM_CombineMemory:_fillLiveContext(context)
    if context then
        return context
    end
    local rhmSpec = self.combine and self.combine.spec_rhm_Combine
    if not rhmSpec then
        return nil
    end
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
    ctx.soilWetnessRatio = (rhmSpec.data and rhmSpec.data.soilWetnessRatio) or nil
    ctx.drynessIndex = (rhmSpec.data and rhmSpec.data.drynessIndex) or 0
    ctx.bodyRollDeg = (rhmSpec.data and rhmSpec.data.bodyRollDeg) or 0
    ctx.bodyPitchDeg = (rhmSpec.data and rhmSpec.data.bodyPitchDeg) or 0
    ctx.yield = resolveStableYield(rhmSpec)
    ctx.weedRatio = (rhmSpec.data and rhmSpec.data.weedRatio) or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.currentWeedRatio) or 0
    ctx.isPickup = (rhmSpec.data and rhmSpec.data.isPickup) or false
    ctx.fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex)
    ctx.fruitType = rhmSpec.lastFruitType
    ctx.dayTime = dayTimeHours
    ctx.isRaining = isRaining
    ctx.skipEnvOffsets = false
    return ctx
end

-- Helper: returns dry physical base template (zero hot-loop allocations).
function RHM_CombineMemory:_getDryBaseTemplate(cropName, context)
    self._dryBaseCtx = self._dryBaseCtx or {}
    local bc = self._dryBaseCtx
    bc.machineType = self.machineType
    bc.skipEnvOffsets = true
    bc.fillType = context and context.fillType or nil
    bc.fruitType = context and context.fruitType or nil
    bc.isPickup = context and context.isPickup or nil
    return RHM_CombineSettingsDatabase:getSettingsForCrop(cropName, bc)
end

-- Helper: reads physical scalars for coupled evaluation (zero allocations).
function RHM_CombineMemory:_readEnvScalars(cropName, baseTemplate, context)
    local rhmSpec = self.combine and self.combine.spec_rhm_Combine
    local d = rhmSpec and rhmSpec.data
    local settingsMgr = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local isMoistOn = (settingsMgr == nil) or (settingsMgr.enableMoisture ~= false)
    local moistPct = isMoistOn and ((context and context.moisture) or (d and d.moisture) or 0.0) or 0.0
    local moistLim = (context and context.moistureLimit) or (d and d.moistureLimit) or (baseTemplate and baseTemplate.moistureLimit) or 14.5
    local moistMinDry = (context and context.moistureMinDry) or (d and d.moistureMinDry) or math.max(5.0, moistLim - 4.0)
    local moistMode = (context and context.moistureMode) or (d and d.moistureMode) or "grain"
    local isRootMode = (self.machineType == "root" or moistMode == "soil")
    local wetEx = (isMoistOn and not isRootMode and moistPct > 0.1) and math.max(0.0, moistPct - moistLim) or 0.0
    local dryEx = (isMoistOn and not isRootMode and moistPct > 0.1 and moistMode == "grain") and math.max(0.0, moistMinDry - moistPct) or 0.0

    local dewEx = 0.0
    if isMoistOn then
        local sw = (context and context.strawWetnessRatio)
        if sw == nil and d then sw = d.strawWetnessRatio end
        if sw ~= nil then
            dewEx = math.max(0.0, sw - 0.22)
        else
            local hr = (context and context.dayTime)
            if hr == nil then hr = select(1, getEnvironmentContext()) end
            local diur = math.cos(((hr or 12.0) - 3.0) * 0.2617993877991494)
            dewEx = (diur > 0) and (diur * 0.65) or 0.0
        end
    end

    local rainF = 0.0
    if isMoistOn then
        local rFlag = context and context.isRaining
        if rFlag == nil then rFlag = select(2, getEnvironmentContext()) end
        if rFlag == true then rainF = 1.0 end
    end

    local weedF = math.max(0.0, math.min(1.0, (context and context.weedRatio) or (d and d.weedRatio) or 0.0))
    local roll = (context and context.bodyRollDeg) or (d and d.bodyRollDeg) or 0.0
    local pitch = (context and context.bodyPitchDeg) or (d and d.bodyPitchDeg) or 0.0
    local slopeDeg = math.min(14.0, math.abs(roll) * 0.85 + math.abs(pitch) * 0.45)
    local slopeNorm = math.max(0.0, slopeDeg - 2.0) / 10.0
    local yieldTHa = (context and context.yield) or (d and d.yield) or 7.5
    local flowNorm = math.max(-0.5, math.min(1.2, (yieldTHa - 7.5) / 6.0))
    local isWearOn = (settingsMgr == nil) or (settingsMgr.enableWearLoss ~= false)
    local dmg = (self.combine and self.combine.getDamageAmount and self.combine:getDamageAmount()) or 0.0
    local wearF = isWearOn and math.max(0.0, (dmg - 0.30) / 0.70) or 0.0
    local soilWetRatio = (isMoistOn and ((context and context.soilWetnessRatio) or (d and d.soilWetnessRatio))) or 0.0
    local soilFrost = (isMoistOn and ((context and context.soilFrost) or (d and d.soilFrost))) or 0.0
    local drynessIdx = (isMoistOn and ((context and context.drynessIndex) or (d and d.drynessIndex))) or 0.0
    return moistPct, moistLim, moistMinDry, moistMode, isMoistOn, wetEx, dryEx, dewEx, rainF, weedF, slopeNorm, flowNorm, wearF, soilWetRatio, soilFrost, drynessIdx
end

-- Core zero-allocation coupled 2-stage evaluator for an arbitrary settings table `s`.
function RHM_CombineMemory:_evaluateCoupled(cropName, s, context, out)
    local baseTemplate = self:_getDryBaseTemplate(cropName, context)
    if not baseTemplate or not s then
        return nil
    end
    local rhmSpecQ = self.combine and self.combine.spec_rhm_Combine
    local settingsMgr = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local isQualityOn = (settingsMgr == nil) or ((settingsMgr.grainQualityMode or 3) > 1)
    local mType = self.machineType
    local isGrain = (mType == "grain")
    local isRoot = (mType == "root")
    local isGrapeOrOlive = (mType == "grape" or mType == "olive")
    local isForage = (mType == "forage")
    local canonUpper = (RHM_CombineSettingsDatabase.getCanonicalCropName and RHM_CombineSettingsDatabase:getCanonicalCropName(cropName)) or string.upper(tostring(cropName or ""))
    local isSugarcane = (canonUpper == "SUGARCANE" or canonUpper == "CANE")

    local moistPct, moistLim, _, moistMode, isMoistOn, wetEx, dryEx, dewEx, rainF, weedF, slopeNorm, flowNorm, wearF, soilWetRatio, soilFrost, drynessIdx
        = self:_readEnvScalars(canonUpper, baseTemplate, context)

    local R_b = (baseTemplate.rotor and baseTemplate.rotor.optimal) or 50
    local C_b = (baseTemplate.feeder and baseTemplate.feeder.optimal) or (baseTemplate.concave and baseTemplate.concave.optimal) or 35
    local F_b = (baseTemplate.fan and baseTemplate.fan.optimal) or 60
    local U_b = (baseTemplate.upperSieve and baseTemplate.upperSieve.optimal) or 47
    local L_b = (baseTemplate.lowerSieve and baseTemplate.lowerSieve.optimal) or 28

    local rotor = s.rotor or R_b
    local feeder = s.feeder or s.concave or C_b
    local fan = s.fan or F_b
    local upper = s.upperSieve or U_b
    local lower = s.lowerSieve or L_b

    local sepLossPct = 0.0
    local clnLossPct = 0.0
    local tailingsPct = 0.0
    local impurityPct = 0.0
    local crackedPct = 0.0
    local effPenalty = 0.0
    local lossPenalty = 0.0
    local sieveSpeedBonus = 0.0
    local clogRisk = 0.0
    local hasQual = false
    local ignoreMoist = false

    local hasExtMoist = (RHM_MoistureAdapter and RHM_MoistureAdapter.getProvider and RHM_MoistureAdapter.getProvider() ~= nil) or false

    if isGrain then
        local dens = 0.75
        if RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter then
            dens = RHM_UnitConverter.getCropDensityKgPerLiter((context and context.fillType) or canonUpper) or 0.75
        end
        local hasStraw = (rhmSpecQ and rhmSpecQ.loadCalculator and rhmSpecQ.loadCalculator.lastCropHasStraw == true) or false
        local frag, buoy, chaffK, tough = 1.0, 1.0, 1.0, 1.0
        if RHM_CombineSettingsDatabase.getCropPhysicalPassport then
            frag, buoy, chaffK, tough = RHM_CombineSettingsDatabase:getCropPhysicalPassport(canonUpper, dens, hasStraw)
        end

        -- Stage 1: Coupled Threshing & Separation (rotor <-> concave/feeder)
        local I_act = (rotor - R_b) - (feeder - C_b) * 0.85
        local I_req = (wetEx * 1.45 + dewEx * 6.5 + rainF * 4.5 + weedF * 4.0 + wearF * 6.0 - dryEx * 2.4) * tough
        local uThresh = math.max(0.0, I_req - I_act)
        local oThresh = math.max(0.0, I_act - I_req)

        local cPinch = math.max(0.0, (C_b - 6.0) - feeder)
        local cTooWide = math.max(0.0, feeder - (C_b + 12.0 + wetEx * 0.4 + dryEx * 0.8))
        local rTooLow = math.max(0.0, (R_b - 12.0) - rotor)
        local rOverTip = math.max(0.0, rotor - (R_b + 4.0 + wetEx * 0.6))

        sepLossPct = 0.08 + 0.0095 * (uThresh ^ 1.55) + 0.006 * (cTooWide ^ 1.45) + 0.0045 * (rTooLow ^ 1.45) + slopeNorm * 0.25
        local extraChaff = oThresh * 0.35 * chaffK

        -- Stage 2: Coupled Cleaning Shoe (fan <-> upperSieve <-> lowerSieve + Tailings)
        local F_req = math.max(8.0, math.min(94.0, F_b + wetEx * 0.85 + dewEx * 3.5 + rainF * 3.0 + weedF * 7.5 + flowNorm * 3.0 + extraChaff * 0.35 - dryEx * 1.2))
        local U_req = math.max(10.0, math.min(94.0, U_b + flowNorm * 4.5 + wetEx * 0.55 + weedF * 4.0 + slopeNorm * 3.5 + extraChaff * 0.18))
        local L_req = math.max(6.0, math.min(90.0, L_b + flowNorm * 3.0 + wetEx * 0.35))

        local fanDef = math.max(0.0, F_req - fan)
        local fanExc = math.max(0.0, fan - F_req)
        local uTight = math.max(0.0, U_req - upper)
        local uWide = math.max(0.0, upper - U_req)
        local lTight = math.max(0.0, L_req - lower)
        local lWide = math.max(0.0, lower - L_req)

        tailingsPct = math.max(2.0, math.min(100.0,
            9.0 + math.max(0.0, flowNorm) * 6.0
            + uThresh * 0.60
            + uWide * 1.45 * chaffK
            + lTight * 2.00
            + fanDef * 1.00 * chaffK
            + weedF * 14.0
            + wetEx * 1.6
            + slopeNorm * 5.0
            - math.min(4.5, lWide * 0.45)))

        local matAmp = 1.0 + math.min(0.95, fanDef * 0.025 + weedF * 0.35)
        clnLossPct = 0.07
            + 0.011 * (uTight ^ 1.48) * matAmp
            + 0.010 * (fanExc ^ 1.48) * buoy
            + 0.0045 * (fanDef ^ 1.38) * chaffK
            + math.max(0.0, tailingsPct - 58.0) * 0.095
            + slopeNorm * 0.22 * (1.0 + uTight * 0.04)

        lossPenalty = math.max(0.0, math.min(25.0, (sepLossPct + clnLossPct) - 0.15))
        effPenalty = math.max(0.0, math.min(25.0, cPinch * 0.45 + oThresh * 0.22 + uThresh * 0.18 + rOverTip * 0.08 + math.max(0.0, tailingsPct - 18.0) * 0.20))

        if lWide > 0.5 and uTight < 2.0 and tailingsPct < 24.0 and uThresh < 4.5 then
            sieveSpeedBonus = math.min(5.5, lWide * 0.75 + math.min(2.0, uWide * 0.35))
        end

        -- Honest physical clogging: high fan and wide lower sieve NEVER add clog risk.
        local drumRisk = (math.max(0.0, uThresh - 8.0) / 28.0) * 0.90
            + (math.max(0.0, cPinch - 6.0) / 18.0) * 0.85
            + (math.max(0.0, rTooLow - 6.0) / 22.0) * 0.70
        local shoeRisk = (math.max(0.0, tailingsPct - 55.0) / 35.0) * 1.15
            + ((fanDef > 12.0 and uTight > 6.0) and 0.35 or 0.0)
        clogRisk = math.min(1.5, drumRisk + shoeRisk)

        if isQualityOn then
            hasQual = true
            local impRelief = math.min(0.55, fanExc * 0.065 + lTight * 0.075)
            local weedTerm = (weedF > 0.001) and ((weedF ^ 0.90) * 5.8 * (1.0 + math.min(0.35, wetEx * 0.05))) or 0.0
            impurityPct = math.max(0.25, math.min(18.0,
                0.75 + lWide * 0.22 * chaffK + uWide * 0.11 * chaffK + fanDef * 0.19 * chaffK
                + oThresh * 0.04 * (hasStraw and 1.15 or 0.70)
                + weedTerm + wetEx * 0.18 + wearF * 2.2 + slopeNorm * 0.45 - impRelief))

            local dryAmp = 1.0 + math.min(1.25, dryEx * 0.28)
            local crkRelief = math.min(0.45, math.max(0.0, R_b - rotor) * 0.035 + math.max(0.0, feeder - C_b) * 0.04)
            crackedPct = math.max(0.20, math.min(20.0,
                0.55 * frag * (1.0 + dryEx * 0.16)
                + oThresh * 0.17 * frag * dryAmp
                + cPinch * 0.28 * frag * dryAmp
                + rOverTip * 0.07 * frag * dryAmp
                + math.max(0.0, tailingsPct - 22.0) * 0.055 * frag * dryAmp
                + wearF * 2.2 * frag - crkRelief))
            ignoreMoist = hasExtMoist or (not isMoistOn)
        end

    elseif isRoot then
        -- Root / Veg coupled model: feeder (digger speed) x rotor (roller) x fan (cleaner airflow)
        -- Sticky dirt adhesion ramps only once soil passes optimal moisture (~19.8%, soilWetRatio > 0.30)
        local soilSticky = math.max(0.0, (soilWetRatio - 0.30) / 0.70)
        local R_req = math.max(10.0, math.min(92.0, R_b + soilSticky * 8.0 + weedF * 6.0 - soilFrost * 6.0))
        local F_req = math.max(10.0, math.min(92.0, F_b + soilSticky * 10.0 + weedF * 8.0))
        local C_req = math.max(10.0, math.min(92.0, C_b + flowNorm * 4.0 - soilSticky * 6.0))

        local rDef = math.max(0.0, R_req - rotor)
        local rExc = math.max(0.0, rotor - R_req)
        local fDef = math.max(0.0, F_req - fan)
        local fExc = math.max(0.0, fan - F_req)
        local cDef = math.max(0.0, C_req - feeder)
        local cExc = math.max(0.0, feeder - C_req)

        sepLossPct = 0.06 + 0.008 * (cDef ^ 1.45) + 0.006 * (rDef ^ 1.42)
        clnLossPct = 0.06 + 0.008 * (fExc ^ 1.45) + 0.007 * (rExc ^ 1.42) + 0.005 * (fDef ^ 1.38)
        lossPenalty = math.max(0.0, math.min(25.0, (sepLossPct + clnLossPct) - 0.12))
        effPenalty = math.max(0.0, math.min(25.0, cDef * 0.35 + cExc * 0.25 + rExc * 0.20 + fDef * 0.18))
        clogRisk = math.min(1.5, (math.max(0.0, cExc - 12.0) / 28.0) * 0.75 + (math.max(0.0, rDef - 12.0) / 28.0) * 0.70 + (math.max(0.0, fDef - 14.0) / 30.0) * 0.60)

        if isQualityOn and not isSugarcane then
            hasQual = true
            local isSubterranean = (moistMode == "soil")
            local dirtSoil = isSubterranean and (soilSticky * 6.5) or 0.0
            local frostBruise = isSubterranean and (soilFrost * 4.5) or 0.0
            local impRelief = math.min(0.45, fExc * 0.05 + rExc * 0.04)
            local crkRelief = math.min(0.40, rDef * 0.04)
            impurityPct = math.max(0.25, math.min(18.0, 0.70 + dirtSoil + weedF * 5.0 + fDef * 0.22 + rDef * 0.14 + wearF * 2.2 - impRelief))
            crackedPct = math.max(0.20, math.min(20.0, 0.55 + rExc * 0.28 + frostBruise + drynessIdx * 2.5 + wearF * 2.4 - crkRelief))
            ignoreMoist = true
        end

    elseif isGrapeOrOlive then
        -- Grape / Olive coupled model: rotor (shakers) x feeder (conveyor) x fan (extractor)
        local R_req = math.max(15.0, math.min(92.0, R_b + dewEx * 4.0 + rainF * 3.0))
        local C_req = math.max(15.0, math.min(92.0, C_b + flowNorm * 4.0))
        local Fn_req = math.max(15.0, math.min(92.0, F_b + weedF * 5.0 + dewEx * 3.0))

        local rDef = math.max(0.0, R_req - rotor)
        local rExc = math.max(0.0, rotor - R_req)
        local cDef = math.max(0.0, C_req - feeder)
        local cExc = math.max(0.0, feeder - C_req)
        local fnDef = math.max(0.0, Fn_req - fan)
        local fnExc = math.max(0.0, fan - Fn_req)

        sepLossPct = 0.06 + 0.011 * (rDef ^ 1.48) + 0.005 * (cDef ^ 1.40)
        clnLossPct = 0.06 + 0.011 * (fnExc ^ 1.48) + 0.004 * (fnDef ^ 1.35)
        lossPenalty = math.max(0.0, math.min(25.0, (sepLossPct + clnLossPct) - 0.12))
        effPenalty = math.max(0.0, math.min(25.0, rExc * 0.22 + cDef * 0.30 + cExc * 0.22))
        clogRisk = math.min(1.5, (math.max(0.0, cDef - 12.0) / 28.0) * 0.65 + (math.max(0.0, fnDef - 14.0) / 30.0) * 0.55)

        if isQualityOn then
            hasQual = true
            local impRelief = math.min(0.40, fnExc * 0.05)
            local crkRelief = math.min(0.40, rDef * 0.05)
            impurityPct = math.max(0.25, math.min(18.0, 0.70 + fnDef * 0.25 + wearF * 2.0 - impRelief))
            crackedPct = math.max(0.20, math.min(20.0, 0.60 + rExc * 0.29 + wearF * 2.2 - crkRelief))
            ignoreMoist = hasExtMoist or (not isMoistOn)
        end

    elseif isForage then
        local R_req = math.max(15.0, math.min(95.0, R_b + dewEx * 5.0 + wetEx * 0.35 + rainF * 4.0))
        local Fn_req = math.max(15.0, math.min(95.0, F_b + dewEx * 6.0 + wetEx * 0.45 + rainF * 4.0))
        local C_req = math.max(15.0, math.min(92.0, C_b + flowNorm * 4.0))
        local dR = math.abs(rotor - R_req)
        local dF = math.abs(fan - Fn_req)
        local dC = math.abs(feeder - C_req)
        effPenalty = math.max(0.0, math.min(25.0, math.max(0.0, dR - 6) * 0.24 + math.max(0.0, dF - 6) * 0.22 + math.max(0.0, dC - 6) * 0.28))
        clogRisk = math.min(1.5, (math.max(0.0, R_req - rotor - 8.0) / 28.0) * 0.90 + (math.max(0.0, Fn_req - fan - 8.0) / 28.0) * 0.85)
    else
        -- Cotton / fallback (no grain separation/cleaning loss)
        local dR = math.abs(rotor - R_b)
        local dC = math.abs(feeder - C_b)
        sepLossPct = 0.0
        clnLossPct = 0.0
        lossPenalty = 0.0
        effPenalty = math.max(0.0, math.min(25.0, math.max(0.0, dC - 8) * 0.28 + math.max(0.0, dR - 8) * 0.18))
        clogRisk = math.min(1.5, (math.max(0.0, R_b - rotor - 10.0) / 28.0) * 0.70 + (math.max(0.0, C_b - feeder - 10.0) / 28.0) * 0.65)
    end

    local grade = 0
    if hasQual then
        local gradeMoist = (isRoot or moistMode == "soil") and 0.0 or moistPct
        grade = RHM_CombineMemory.computeCropQualityGrade(impurityPct, crackedPct, gradeMoist, moistLim, ignoreMoist)
    end

    out = out or self._evalOut or {}
    self._evalOut = out
    out.sepLossPct = sepLossPct
    out.clnLossPct = clnLossPct
    out.tailingsPct = tailingsPct
    out.impurityPct = hasQual and impurityPct or 0.0
    out.crackedPct = hasQual and crackedPct or 0.0
    out.grainGrade = grade
    out.hasQualitySupport = hasQual
    out.effPenalty = effPenalty
    out.lossPenalty = lossPenalty
    out.sieveSpeedBonus = sieveSpeedBonus
    out.clogRisk = clogRisk
    return out
end

---EN: Fast O(1) analytical optimal settings solver for Tier 4 strategies (zero allocations).
---UA: Швидкий аналітичний розрахунок оптимальних налаштувань для стратегій Tier 4 (нуль алокацій).
function RHM_CombineMemory:computeOptimalForStrategy(cropName, context, strategy, outTable)
    cropName = cropName or self.currentCrop
    if not cropName then return nil end
    if self.machineType == "forage" and (cropName == "MAIZE" or cropName == "CORN") then
        cropName = "MAIZE_FORAGE"
    end
    local ctx = self:_fillLiveContext(context)
    local baseTemplate = self:_getDryBaseTemplate(cropName, ctx)
    if not baseTemplate then return nil end

    local strat = strategy or self.harvestStrategy or 1
    local canonUpper = (RHM_CombineSettingsDatabase.getCanonicalCropName and RHM_CombineSettingsDatabase:getCanonicalCropName(cropName)) or string.upper(tostring(cropName))
    local _, _, _, _, _, wetEx, dryEx, dewEx, rainF, weedF, slopeNorm, flowNorm, wearF, soilWetRatio, soilFrost, _
        = self:_readEnvScalars(canonUpper, baseTemplate, ctx)

    local mType = self.machineType
    local R_b = (baseTemplate.rotor and baseTemplate.rotor.optimal) or 50
    local C_b = (baseTemplate.feeder and baseTemplate.feeder.optimal) or (baseTemplate.concave and baseTemplate.concave.optimal) or 35
    local F_b = (baseTemplate.fan and baseTemplate.fan.optimal) or 60
    local U_b = (baseTemplate.upperSieve and baseTemplate.upperSieve.optimal) or 47
    local L_b = (baseTemplate.lowerSieve and baseTemplate.lowerSieve.optimal) or 28

    local out = outTable or self._optOut or {}
    if not outTable then self._optOut = out end

    local function cl(v)
        return math.max(5, math.min(95, math.floor(v + 0.5)))
    end

    if mType == "grain" then
        local dens = 0.75
        if RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter then
            dens = RHM_UnitConverter.getCropDensityKgPerLiter((ctx and ctx.fillType) or canonUpper) or 0.75
        end
        local rhmSpecQ = self.combine and self.combine.spec_rhm_Combine
        local hasStraw = (rhmSpecQ and rhmSpecQ.loadCalculator and rhmSpecQ.loadCalculator.lastCropHasStraw == true) or false
        local frag, buoy, chaffK, tough = 1.0, 1.0, 1.0, 1.0
        if RHM_CombineSettingsDatabase.getCropPhysicalPassport then
            frag, buoy, chaffK, tough = RHM_CombineSettingsDatabase:getCropPhysicalPassport(canonUpper, dens, hasStraw)
        end

        local I_req = (wetEx * 1.45 + dewEx * 6.5 + rainF * 4.5 + weedF * 4.0 + wearF * 6.0 - dryEx * 2.4) * tough
        local dC, dR
        if I_req >= 0 then
            dC = -math.min(3.5, (I_req * 0.35) / 0.85)
            dR = I_req + dC * 0.85
        else
            dC = math.min(6.0, (-I_req * 0.35) / 0.85)
            dR = I_req + dC * 0.85
        end

        local rotor = R_b + dR
        local feeder = C_b + dC
        if strat == RHM_CombineMemory.STRATEGY_PURITY then
            rotor = rotor - ((frag >= 1.25) and 2.5 or 1.5)
            feeder = feeder + 2.0
        elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
            rotor = rotor + 2.5
            feeder = feeder - 1.0
        end
        rotor = math.max(5, math.min(95, rotor))
        feeder = math.max(5, math.min(95, feeder))

        local I_act = (rotor - R_b) - (feeder - C_b) * 0.85
        local extraChaff = math.max(0.0, I_act - I_req) * 0.35 * chaffK
        local fan = math.max(8.0, math.min(94.0, F_b + wetEx * 0.85 + dewEx * 3.5 + rainF * 3.0 + weedF * 7.5 + flowNorm * 3.0 + extraChaff * 0.35 - dryEx * 1.2))
        local upper = math.max(10.0, math.min(94.0, U_b + flowNorm * 4.5 + wetEx * 0.55 + weedF * 4.0 + slopeNorm * 3.5 + extraChaff * 0.18))
        local lower = math.max(6.0, math.min(90.0, L_b + flowNorm * 3.0 + wetEx * 0.35))

        if strat == RHM_CombineMemory.STRATEGY_PURITY then
            fan = fan + ((buoy >= 1.4) and 3.0 or 5.0)
            upper = upper - 1.5
            lower = lower - 4.0
        elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
            fan = fan + 1.0
            upper = upper + 4.5
            lower = lower + 5.5
        end

        out.rotor = cl(rotor)
        out.feeder = cl(feeder)
        out.concave = out.feeder
        out.fan = cl(fan)
        out.upperSieve = cl(upper)
        out.lowerSieve = cl(lower)
    elseif mType == "root" then
        local soilSticky = math.max(0.0, (soilWetRatio - 0.30) / 0.70)
        local rotor = R_b + soilSticky * 8.0 + weedF * 6.0 - soilFrost * 6.0
        local fan = F_b + soilSticky * 10.0 + weedF * 8.0
        local feeder = C_b + flowNorm * 4.0 - soilSticky * 6.0
        if strat == RHM_CombineMemory.STRATEGY_PURITY then
            rotor = rotor - 3.0; fan = fan + 4.0
        elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
            rotor = rotor + 2.0; fan = fan - 2.0; feeder = feeder + 3.0
        end
        out.rotor = cl(rotor); out.fan = cl(fan); out.feeder = cl(feeder); out.concave = out.feeder
    elseif mType == "grape" or mType == "olive" then
        local rotor = R_b + dewEx * 4.0 + rainF * 3.0
        local feeder = C_b + flowNorm * 4.0
        local fan = F_b + weedF * 5.0 + dewEx * 3.0
        if strat == RHM_CombineMemory.STRATEGY_PURITY then
            rotor = rotor - 3.0; fan = fan + 4.0
        elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
            rotor = rotor + 3.0; fan = fan - 2.0; feeder = feeder + 3.0
        end
        out.rotor = cl(rotor); out.fan = cl(fan); out.feeder = cl(feeder); out.concave = out.feeder
    elseif mType == "forage" then
        out.rotor = cl(R_b + dewEx * 5.0 + wetEx * 0.35 + rainF * 4.0)
        out.fan = cl(F_b + dewEx * 6.0 + wetEx * 0.45 + rainF * 4.0)
        out.feeder = cl(C_b + flowNorm * 4.0)
        out.concave = out.feeder
    else
        out.rotor = cl(R_b); out.fan = cl(F_b); out.feeder = cl(C_b); out.concave = out.feeder
    end
    return out
end

-- Evaluates current settings via the coupled 2-stage model (zero allocations on hot path).
function RHM_CombineMemory:checkSettingsForCrop(cropName, context, returnWarnings)
    if not cropName then
        return 0, 0, returnWarnings and {} or nil
    end
    if self.machineType == "forage" and (cropName == "MAIZE" or cropName == "CORN") then
        cropName = "MAIZE_FORAGE"
    end
    local ctx = self:_fillLiveContext(context)
    local res = self:_evaluateCoupled(cropName, self.currentSettings, ctx, self._evalOut)
    if not res then
        return 0, 0, returnWarnings and {} or nil
    end

    self.settingsClogRisk = res.clogRisk
    self.sepLossPct = res.sepLossPct
    self.clnLossPct = res.clnLossPct
    self.tailingsRatio = res.tailingsPct
    self.sieveSpeedBonus = res.sieveSpeedBonus
    self.hasQualitySupport = res.hasQualitySupport
    self.instantImpurityPct = res.impurityPct
    self.instantCrackedPct = res.crackedPct
    self.instantGrainGrade = res.grainGrade

    local warnings = nil
    if returnWarnings then
        warnings = {}
        local opt = self:computeOptimalForStrategy(cropName, ctx, self.harvestStrategy or 1)
        if opt then
            local activeParamsList = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
            for _, param in ipairs(activeParamsList) do
                local cur = self.currentSettings[param]
                local target = opt[param]
                if cur ~= nil and target ~= nil then
                    local dev = math.abs(cur - target)
                    if dev > 6 then
                        table.insert(warnings, {
                            param = param,
                            current = cur,
                            optimal = target,
                            deviation = dev,
                            penalty = (dev - 6) * 0.25,
                        })
                    end
                end
            end
        end
    end

    return res.effPenalty, res.lossPenalty, warnings
end

RHM_CombineMemory.evaluateCalibration = RHM_CombineMemory.checkSettingsForCrop

---EN: Zero-allocation Tier 3+ live Advisor using +-5% coupled directional probes.
---    Returns top 1-2 parameter adjustments (dir = +1 or -1) and concise root-cause advice.
---UA: Живий радник Tier 3+ без алокацій: +-5% зондування пов'язаної фізики.
---    Повертає 1-2 головні підказки напрямку (+1/-1) та коротку причину.
function RHM_CombineMemory:computeAdvisorHints(cropName, context)
    cropName = cropName or self.currentCrop
    if not cropName then return nil end
    if self.machineType == "forage" and (cropName == "MAIZE" or cropName == "CORN") then
        cropName = "MAIZE_FORAGE"
    end
    local ctx = self:_fillLiveContext(context)
    self._advTmpS = self._advTmpS or {}
    self._advRes = self._advRes or { dirs = {}, gains = {}, msgKey = "rhm_adv_optimal", msgFallback = "Balanced", topCount = 0 }
    local adv = self._advRes
    for k, _ in pairs(adv.dirs) do adv.dirs[k] = nil end
    for k, _ in pairs(adv.gains) do adv.gains[k] = nil end
    adv.topCount = 0

    local cur = self.currentSettings or {}
    local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
    local tmpS = self._advTmpS
    for _, p in ipairs(activeParams) do tmpS[p] = cur[p] end
    tmpS.concave = tmpS.feeder

    local strat = self.harvestStrategy or RHM_CombineMemory.STRATEGY_BALANCED
    local stratOpt = self:computeOptimalForStrategy(cropName, ctx, strat)

    local function scoreEval(r)
        if not r then return 0.0 end
        if strat == RHM_CombineMemory.STRATEGY_PURITY then
            return r.sepLossPct * 1.4 + r.clnLossPct * 1.4
                + math.max(0.0, r.impurityPct - 1.0) * 2.2
                + math.max(0.0, r.crackedPct - 1.0) * 2.2
                + math.max(0.0, r.tailingsPct - 22.0) * 0.08
                + r.effPenalty * 0.18
        elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
            return r.sepLossPct * 2.0 + r.clnLossPct * 2.0
                + math.max(0.0, r.impurityPct - 1.5) * 0.9
                + math.max(0.0, r.crackedPct - 1.8) * 0.9
                + math.max(0.0, r.tailingsPct - 22.0) * 0.14
                + r.effPenalty * 0.45
                - (r.sieveSpeedBonus or 0.0) * 6.0
        end
        return r.sepLossPct * 2.4 + r.clnLossPct * 2.4
            + math.max(0.0, r.impurityPct - 1.5) * 1.1
            + math.max(0.0, r.crackedPct - 1.8) * 1.1
            + math.max(0.0, r.tailingsPct - 22.0) * 0.08
            + r.effPenalty * 0.22
    end

    self._advEvalBuf = self._advEvalBuf or {}
    local baseEval = self:_evaluateCoupled(cropName, tmpS, ctx, self._advEvalBuf)
    if not baseEval then return adv end
    local baseScore = scoreEval(baseEval)
    local best1Param, best1Gain, best1Dir = nil, 0.25, 0
    local best2Param, best2Gain, best2Dir = nil, 0.25, 0

    for _, p in ipairs(activeParams) do
        local orig = tmpS[p] or 50
        local tgt = stratOpt and stratOpt[p] or nil
        if tgt == nil or math.abs(orig - tgt) > 2 then
            tmpS[p] = math.min(95, orig + 5)
            if p == "feeder" then tmpS.concave = tmpS[p] end
            local upR = self:_evaluateCoupled(cropName, tmpS, ctx, self._advEvalBuf)
            local gUp = baseScore - scoreEval(upR)

            tmpS[p] = math.max(5, orig - 5)
            if p == "feeder" then tmpS.concave = tmpS[p] end
            local dnR = self:_evaluateCoupled(cropName, tmpS, ctx, self._advEvalBuf)
            local gDn = baseScore - scoreEval(dnR)

            tmpS[p] = orig
            if p == "feeder" then tmpS.concave = orig end

            local dir, gain = 0, 0.0
            if gUp >= gDn and gUp > 0.25 then
                dir, gain = 1, gUp
            elseif gDn > gUp and gDn > 0.25 then
                dir, gain = -1, gDn
            end
            if tgt ~= nil and ((dir > 0 and tgt < orig - 2) or (dir < 0 and tgt > orig + 2)) then
                dir, gain = 0, 0.0
            end
            if dir ~= 0 then
                if gain > best1Gain then
                    best2Param, best2Gain, best2Dir = best1Param, best1Gain, best1Dir
                    best1Param, best1Gain, best1Dir = p, gain, dir
                elseif gain > best2Gain then
                    best2Param, best2Gain, best2Dir = p, gain, dir
                end
            end
        end
    end

    if best1Param then
        adv.dirs[best1Param] = best1Dir
        adv.gains[best1Param] = best1Gain
        adv.topCount = 1
    end
    if best2Param then
        adv.dirs[best2Param] = best2Dir
        adv.gains[best2Param] = best2Gain
        adv.topCount = 2
    end

    -- Root-cause advice key tailored by machine type
    local mType = self.machineType
    if not best1Param then
        adv.msgKey = "rhm_adv_optimal"
        adv.msgFallback = "Settings balanced for current field"
    elseif mType == "root" then
        if best1Param == "fan" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_root_fan_up" or "rhm_adv_root_fan_dn"
            adv.msgFallback = (best1Dir > 0) and "Dirt tare high: raise airflow" or "Excess loss: reduce airflow"
        elseif best1Param == "rotor" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_root_rot_up" or "rhm_adv_root_rot_dn"
            adv.msgFallback = (best1Dir > 0) and "Dirty tubers: speed up rollers" or "Bruising high: slow rollers"
        else
            adv.msgKey = (best1Dir > 0) and "rhm_adv_root_fdr_up" or "rhm_adv_root_fdr_dn"
            adv.msgFallback = (best1Dir > 0) and "Increase intake flow" or "Reduce intake speed"
        end
    elseif mType == "grape" or mType == "olive" then
        if best1Param == "rotor" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_spec_rot_up" or "rhm_adv_spec_rot_dn"
            adv.msgFallback = (best1Dir > 0) and "Unpicked fruit: raise shaker" or "Bruised fruit: soften shaker"
        elseif best1Param == "fan" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_spec_fan_up" or "rhm_adv_spec_fan_dn"
            adv.msgFallback = (best1Dir > 0) and "Leaves high: raise extractor fan" or "Fruit blowout: lower fan"
        else
            adv.msgKey = (best1Dir > 0) and "rhm_adv_spec_fdr_up" or "rhm_adv_spec_fdr_dn"
            adv.msgFallback = (best1Dir > 0) and "Raise conveyor speed" or "Slow conveyor speed"
        end
    elseif mType == "forage" then
        adv.msgKey = (best1Dir > 0) and "rhm_adv_forage_up" or "rhm_adv_forage_dn"
        adv.msgFallback = (best1Dir > 0) and "Raise speed for current biomass" or "Lower speed to save power"
    else
        -- Grain
        if best1Param == "fan" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_fan_up" or "rhm_adv_fan_dn"
            adv.msgFallback = (best1Dir > 0) and "Chaff/trash high: raise fan" or "Blowout loss: lower fan"
        elseif best1Param == "rotor" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_rot_up" or "rhm_adv_rot_dn"
            adv.msgFallback = (best1Dir > 0) and "Under-threshed: raise rotor" or "Cracked grain: lower rotor"
        elseif best1Param == "feeder" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_conc_up" or "rhm_adv_conc_dn"
            adv.msgFallback = (best1Dir > 0) and "Pinched grain: widen concave" or "Unthreshed heads: tighten concave"
        elseif best1Param == "upperSieve" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_up_open" or "rhm_adv_up_close"
            adv.msgFallback = (best1Dir > 0) and "Shoe spill: open upper sieve" or "High tailings: close upper sieve"
        else
            adv.msgKey = (best1Dir > 0) and "rhm_adv_lo_open" or "rhm_adv_lo_close"
            adv.msgFallback = (best1Dir > 0) and "Tailings high: open lower sieve" or "Impurity high: close lower sieve"
        end
    end
    return adv
end

---EN: Evaluates physical subsystem symptom diagnostics for SEPARATION and CLEANING.
---UA: Оцінює фізичну діагностику вузлів SEPARATION та CLEANING.
function RHM_CombineMemory:getSubsystemDiagnostics(cropName, context)
    cropName = cropName or self.currentCrop
    if not cropName then return nil end
    local ctx = self:_fillLiveContext(context)
    local res = self:_evaluateCoupled(cropName, self.currentSettings, ctx, self._evalOut)
    if not res then return nil end
    local adv = self:computeAdvisorHints(cropName, ctx)

    local function diagText(key, fallback)
        if g_i18n ~= nil and g_i18n.hasText ~= nil and g_i18n:hasText(key) then
            return g_i18n:getText(key)
        end
        return fallback
    end

    local sepSev = (res.sepLossPct >= 1.5) and 2 or ((res.sepLossPct >= 0.45) and 1 or 0)
    local clnSev = (res.clnLossPct >= 1.5 or res.tailingsPct >= 60) and 2 or ((res.clnLossPct >= 0.45 or res.tailingsPct >= 30) and 1 or 0)

    self._cachedDiagResult = self._cachedDiagResult or {}
    local out = self._cachedDiagResult
    out.sepSeverity = sepSev
    out.clnSeverity = clnSev
    if sepSev == 0 then
        out.sepStatus = diagText("rhm_diag_optimal", "OPTIMAL")
    elseif adv and (adv.dirs.rotor == 1 or adv.dirs.feeder == -1) then
        out.sepStatus = diagText("rhm_diag_sep_under", "UNDER-THRESH / SLUG RISK")
    elseif adv and (adv.dirs.rotor == -1 or adv.dirs.feeder == 1) then
        out.sepStatus = diagText("rhm_diag_sep_over", "OVER-SPEED / GRAIN CRACK")
    else
        out.sepStatus = diagText("rhm_diag_sep_wide", "SEP LOSS ELEVATED")
    end
    if clnSev == 0 then
        out.clnStatus = diagText("rhm_diag_optimal", "OPTIMAL")
    elseif adv and adv.dirs.fan == -1 then
        out.clnStatus = diagText("rhm_diag_cln_high_air", "HIGH AIRFLOW / BLOWOUT LOSS")
    elseif adv and adv.dirs.fan == 1 then
        out.clnStatus = diagText("rhm_diag_cln_low_air", "LOW AIRFLOW / CHAFF MAT")
    elseif adv and (adv.dirs.upperSieve == 1 or adv.dirs.lowerSieve == 1) then
        out.clnStatus = diagText("rhm_diag_cln_tight", "SIEVES TIGHT / TAILINGS OVERFLOW")
    else
        out.clnStatus = diagText("rhm_diag_cln_wide", "SIEVES WIDE / TRASH IN TANK")
    end
    return out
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
        local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(self.combine)) or self.combine
        local speed = (self.combine and self.combine.getLastSpeed and self.combine:getLastSpeed()) or 0
        if speed < 0.5 and carrier and carrier ~= self.combine and carrier.getLastSpeed then
            speed = carrier:getLastSpeed() or 0
        end
        if not forceImmediate then
            if speed < 1.0 then
                return
            end
            self.autoTrimTimer = (self.autoTrimTimer or 0) + dt
            if self.autoTrimTimer < 1500 then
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
        if aiTuningMode == 3 then
            return
        end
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

    local context = self:_fillLiveContext(nil)
    local optTarget = self:computeOptimalForStrategy(self.currentCrop, context, self.harvestStrategy or 1)
    if not optTarget then return end

    local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
    local changed = false

    for _, pName in ipairs(activeParams) do
        local target = optTarget[pName]
        if target ~= nil then
            target = math.max(5, math.min(95, target))
            local cur = self.currentSettings[pName] or 50
            local diff = math.abs(cur - target)
            -- +-2% deadband hysteresis prevents oscillation
            if diff >= 2 then
                local stepSize = 1
                if diff >= 18 then
                    stepSize = 5
                elseif diff >= 10 then
                    stepSize = 3
                elseif diff >= 5 then
                    stepSize = 2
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

---EN: Returns true when Tier 4 Auto-Trim is enabled and any active param differs >= 2% from strategy target.
---UA: Повертає true якщо Auto-Trim Tier 4 увімкнений і будь-який параметр відрізняється на >= 2% від цілі стратегії.
function RHM_CombineMemory:isAutoTrimAdjusting(cropName, context)
    local rhmSpec = self.combine and self.combine.spec_rhm_Combine
    if not rhmSpec or (rhmSpec.packageLevel or 1) < 4 or self.playerAutoTrim ~= true then
        return false
    end
    cropName = cropName or self.currentCrop
    if not cropName then return false end
    local opt = self:computeOptimalForStrategy(cropName, context, self.harvestStrategy or 1)
    if not opt then return false end
    local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
    for _, p in ipairs(activeParams) do
        local cur = self.currentSettings[p]
        local tgt = opt[p]
        if cur ~= nil and tgt ~= nil and math.abs(cur - tgt) >= 2 then
            return true
        end
    end
    return false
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

---EN: Returns signed parameter target offset for active Tier 4 harvest strategy (0 for Balanced or Tier < 4).
---UA: Повертає знаковий зсув цільового параметра для стратегії Tier 4.
function RHM_CombineMemory:getStrategyOffset(paramName)
    local rhmSpec = self.combine and self.combine.spec_rhm_Combine
    if not rhmSpec or (rhmSpec.packageLevel or 1) < 4 then
        return 0
    end
    local strat = self.harvestStrategy or 1
    if strat == RHM_CombineMemory.STRATEGY_PURITY then
        if self.machineType == "grain" then
            if paramName == "rotor" then return -3
            elseif paramName == "feeder" or paramName == "concave" then return 2
            elseif paramName == "fan" then return 4
            elseif paramName == "upperSieve" then return -2
            elseif paramName == "lowerSieve" then return -3
            end
        elseif self.machineType == "root" or self.machineType == "grape" or self.machineType == "olive" then
            if paramName == "rotor" then return -3
            elseif paramName == "fan" then return 4
            end
        end
    elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
        if self.machineType == "grain" then
            if paramName == "rotor" then return 3
            elseif paramName == "feeder" or paramName == "concave" then return -1
            elseif paramName == "fan" then return -2
            elseif paramName == "upperSieve" then return 5
            elseif paramName == "lowerSieve" then return 2
            end
        elseif self.machineType == "root" or self.machineType == "grape" or self.machineType == "olive" then
            if paramName == "rotor" then return 3
            elseif paramName == "fan" then return -2
            end
        end
    end
    return 0
end

---EN: Requests setting Tier 4 harvest strategy (1=Balanced, 2=Purity, 3=Throughput), server-authoritative.
---UA: Надсилає запит на зміну стратегії збирання Tier 4 (1=Баланс, 2=Чистота, 3=Швидкість).
function RHM_CombineMemory:requestSetHarvestStrategy(strategy)
    local rhmSpec = self.combine and self.combine.spec_rhm_Combine
    if not rhmSpec or (rhmSpec.packageLevel or 1) < 4 then
        return false
    end
    if not self.combine or not (g_client or g_server) then return false end
    local val = math.max(1, math.min(3, math.floor((tonumber(strategy) or 1) + 0.5)))
    local event = RHM_CombineSettingsEvent.new(self.combine, "STRATEGY", val)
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
