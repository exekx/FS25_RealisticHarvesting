-- EN: Global settings container for the Realistic Harvest Manager mod.
--     Stores difficulty levels, feature toggles, HUD visibility and position,
--     and the unit system preference. RHMSettings are split into server-side (admin only)
--     and client-side (per-player) categories.
-- UA: Глобальний контейнер налаштувань для мода Realistic Harvest Manager.
--     Зберігає рівні складності, перемикачі функцій, видимість та позицію HUD,
--     і систему одиниць вимірювання. Налаштування поділяються на серверні (тільки для адміна)
--     та клієнтські (для кожного гравця окремо).
RHMSettings = {}
local Settings_mt = Class(RHMSettings)

-- EN: Difficulty level constants used for both motor and crop loss settings.
-- UA: Константи рівнів складності, які використовуються як для двигуна, так і для втрат врожаю.
RHMSettings.DIFFICULTY_ARCADE = 1
RHMSettings.DIFFICULTY_NORMAL = 2
RHMSettings.DIFFICULTY_REALISTIC = 3

-- EN: AI helper combine calibration behavior options.
-- UA: Опції поведінки калібрування комбайна помічниками.
RHMSettings.AI_TUNING_KEEP_PLAYER = 1   -- EN: Keep player settings / UA: Зберігати налаштування гравця
RHMSettings.AI_TUNING_ALWAYS_AUTO = 2   -- EN: Always auto-tune / UA: Завжди авто-підлаштовувати
RHMSettings.AI_TUNING_DISABLED = 3      -- EN: Disabled / UA: Вимкнено

-- EN: Power boost values applied to the engine throughput calculation per difficulty level.
--     Higher boost = combine can harvest faster before triggering speed limits.
-- UA: Значення збільшення потужності, що застосовуються до розрахунку пропускної здатності двигуна.
--     Більший буст = комбайн може збирати швидше до досягнення обмежень швидкості.
RHMSettings.POWER_BOOST_ARCADE = 100     -- EN: 100% boost (2x throughput) / UA: 100% буст (2x пропускна здатність)
RHMSettings.POWER_BOOST_NORMAL = 18      -- EN: 18% boost (calibrated gameplay sweet spot) / UA: 18% буст (відкалібрована комфортна гра)
RHMSettings.POWER_BOOST_REALISTIC = 0   -- EN: 0% boost (true-to-life physics) / UA: 0% буст (реалістична фізика)

-- EN: Unit system constants for speed, productivity, area, and yield display.
-- UA: Константи системи одиниць для відображення швидкості, продуктивності, площі та врожайності.
RHMSettings.UNIT_METRIC = 1     -- EN: km/h, t/h, ha / UA: км/год, т/год, га
RHMSettings.UNIT_IMPERIAL = 2   -- EN: mph, ton/h, acres / UA: миль/год, тон/год, акри
RHMSettings.UNIT_BUSHELS = 3    -- EN: mph, bu/h, acres / UA: миль/год, бушелі/год, акри

-- EN: Alarm buzzer mode constants.
-- UA: Константи режиму кабінного зумера перевантаження.
RHMSettings.ALARM_MODE_SMART = 1       -- EN: Smart 3-beep alert + pause / UA: Розумний сигнал (3 імпульси + пауза)
RHMSettings.ALARM_MODE_CONTINUOUS = 2  -- EN: Continuous beeping under overload / UA: Безперервний сигнал при перевантаженні
RHMSettings.ALARM_MODE_OFF = 3         -- EN: Disabled / UA: Вимкнено

-- EN: Auto-reset trip odometer mode constants.
-- UA: Константи режиму авто-скидання одометра сесії.
RHMSettings.AUTO_RESET_SMART = 1       -- EN: Smart (Field or Crop change, merged fields protected) / UA: Розумний (Поле/Культура)
RHMSettings.AUTO_RESET_CROP_ONLY = 2  -- EN: Crop Change Only / UA: Лише зміна культури
RHMSettings.AUTO_RESET_DISABLED = 3   -- EN: Disabled (Manual Only) / UA: Вимкнено (Вручну)

-- EN: Moisture simulation data source constants.
-- UA: Константи джерела даних симуляції вологості.
RHMSettings.MOISTURE_SOURCE_NATIVE = 1   -- EN: Built-in RHM 3-layer engine / UA: Вбудована 3-шарова система RHM
RHMSettings.MOISTURE_SOURCE_EXTERNAL = 2 -- EN: Sync grain from external provider when installed / UA: Синхронізація із зовнішнім провайдером

-- EN: Speed governor algorithm modes.
-- UA: Режими роботи регулятора швидкості.
RHMSettings.SPEED_GOVERNOR_PREDICTIVE = 1 -- EN: Predictive PI (look-ahead + single-loop PI) / UA: Прогнозований PI
RHMSettings.SPEED_GOVERNOR_TIER_BASED = 2 -- EN: Tier-Based (graduated T1-T4 accuracy, Look-Ahead T3-T4) / UA: За рівнем електроніки
RHMSettings.SPEED_GOVERNOR_CLASSIC = 3    -- EN: Classic (legacy fixed entry & dual-loop controller) / UA: Класичний

-- EN: Electronics tier progression mode constants.
-- UA: Константи режиму прогресії датчиків за рівнем електроніки.
RHMSettings.TIER_PROGRESSION_REALISTIC = 1 -- EN: Realistic Progression (HUD sensors gated by tier) / UA: Реалістична прогресія
RHMSettings.TIER_PROGRESSION_FREE = 2      -- EN: Free Telemetry (HUD always visible; tiers affect assists & accuracy) / UA: Вільна телеметрія

-- EN: HUD layout style constants.
-- UA: Константи стилю компонування HUD.
RHMSettings.HUD_STYLE_COMPACT = 1     -- EN: Compact (1 row, 4 cells) / UA: Компактний (1 рядок, 4 комірки)
RHMSettings.HUD_STYLE_EXPANDED = 2    -- EN: Yield Monitor (2 rows, 8 cells) / UA: Монітор врожайності (2 рядки, 8 комірок)

-- EN: HUD cell layout variant constants (rendering style of numbers, labels, and units inside cells).
-- UA: Константи варіантів розмітки комірок HUD (стиль відображення чисел, підписів та одиниць у комірці).
RHMSettings.HUD_LAYOUT_OEM = 1        -- EN: OEM Modern Terminal (inline units, unified baseline) / UA: Сучасний OEM (в один рядок)
RHMSettings.HUD_LAYOUT_CARD = 2       -- EN: Precision Farming Card (micro-header on top, value below) / UA: Картка точного землеробства (підпис зверху)

-- EN: Combine calibration terminal UI style constants (client-side preference).
-- UA: Константи стилю терміналу калібрування комбайна (клієнтське налаштування).
RHMSettings.TERMINAL_STYLE_CLASSIC = 1 -- EN: Classic Tablet (802x603 sliders) / UA: Класичний планшет
RHMSettings.TERMINAL_STYLE_OEM = 2     -- EN: OEM Terminal (802x640, 4-tab unified) / UA: OEM-термінал (4 вкладки)

-- EN: Grain/crop quality & elevator grading mode constants (server-side).
-- UA: Константи режиму якості врожаю та класності елеватора (серверні).
RHMSettings.GRAIN_QUALITY_OFF = 1       -- EN: Disabled / UA: Вимкнено
RHMSettings.GRAIN_QUALITY_ANALYTICS = 2 -- EN: Analytics only (no price impact) / UA: Лише аналітика (без впливу на ціну)
RHMSettings.GRAIN_QUALITY_FULL = 3      -- EN: Full (elevator bonus/penalty) / UA: Повна (вплив на ціну)

-- EN: Creates and initializes a new RHMSettings instance with default values.
-- UA: Створює та ініціалізує новий екземпляр RHMSettings зі значеннями за замовчуванням.
function RHMSettings.new(manager)
    local self = setmetatable({}, Settings_mt)
    self.manager = manager

    -- EN: Split difficulty system: loss difficulty and motor difficulty are independent.
    -- UA: Система роздільної складності: складність втрат та двигуна є незалежними.
    self.difficultyLoss = RHMSettings.DIFFICULTY_NORMAL
    self.difficultyMotor = RHMSettings.DIFFICULTY_NORMAL
    self.aiHelperTuning = RHMSettings.AI_TUNING_KEEP_PLAYER
    self.tierProgressionMode = RHMSettings.TIER_PROGRESSION_REALISTIC
    self.autoResetTripMode = RHMSettings.AUTO_RESET_SMART

    -- EN: Feature toggle flags (server-side, global for all players).
    -- UA: Прапорці перемикання функцій (серверні, глобальні для всіх гравців).
    self.enableSpeedLimit = true
    self.speedGovernorMode = RHMSettings.SPEED_GOVERNOR_PREDICTIVE
    self.enableUnloadingLoad = true    -- EN: Unloading auger power draw on the go / UA: Навантаження на двигун від шнека при вивантаженні
    self.enableCropLoss = true
    self.grainQualityMode = RHMSettings.GRAIN_QUALITY_FULL -- EN: 1=Off, 2=Analytics only, 3=Full elevator pricing / UA: 1=Вимк, 2=Аналітика, 3=Повна
    self.enableWearLoss = true
    self.enableSlopeLoss = true        -- EN: Slope-induced shoe sieve crop loss / UA: Втрати врожаю від нахилу решітного стану
    self.enableWeedLoad = true         -- EN: Weed resistance and motor load / UA: Опір та навантаження на двигун від бур'янів
    self.enableWeedSlowdown = true     -- EN: Preventive target-load relief in weeds & early AI slowdown / UA: Профілактичне зниження навантаження у бур'янах та раннє пригальмування ШІ
    self.enableMoisture = true
    self.moistureSource = RHMSettings.MOISTURE_SOURCE_NATIVE
    self.enableIndependentLaunch = true -- EN: Separate header start enabled by default / UA: Окремий запуск жатки увімкнено за замовчуванням
    self.cloggingMode = 2               -- EN: 1=Off, 2=Reverse Only, 3=Realistic (Reverse + On-Foot) / UA: 1=Вимкнено, 2=Тільки реверс, 3=Реалістичний
    self.clogSensitivity = 2            -- EN: 1=Low (0.6x), 2=Standard (1.0x), 3=High (1.5x) / UA: 1=Низька, 2=Стандартна, 3=Висока
    self.clogFactors = 2                -- EN: 1=Overload Only, 2=All (Overload + Moisture & Weeds) / UA: 1=Тільки перевантаження, 2=Всі фактори
    self.clogAutoSlowdown = true        -- EN: Automatic speed reduction when clogging >= 65% to prevent hard jam / UA: Авто-зменшення швидкості при забиванні >= 65%
    self.alarmMode = RHMSettings.ALARM_MODE_SMART -- EN: Alarm mode (1=Smart, 2=Continuous, 3=Off) / UA: Режим зумера
    self.enableAlarmSound = true        -- EN: Cabin overload buzzer alarm / UA: Кабінний зумер перевантаження
    self.soundVolume = 1.0              -- EN: Sound volume scale (0.0 to 1.0, 0% to 100%) / UA: Рівень гучності звуків (0.0 до 1.0, 0% до 100%)
    self.enableTutorials = true         -- EN: First-time onboarding tutorial hints / UA: Навчальні підказки для новачків

    -- EN: HUD visibility toggles (client-side, per-player).
    -- UA: Перемикачі видимості HUD (клієнтські, для кожного гравця).
    self.showHUD = true
    self.showYield = true
    self.showLoad = true
    self.showProductivity = true
    self.showCropLoss = true
    self.showSpeed = true
    self.showMoisture = true
    self.hudDocked = true
    self.hudStyle = RHMSettings.HUD_STYLE_EXPANDED -- EN: 1=Compact (4 cells), 2=Yield Monitor (8 cells)
    self.hudLayout = RHMSettings.HUD_LAYOUT_OEM    -- EN: 1=OEM, 2=Card
    self.terminalStyle = RHMSettings.TERMINAL_STYLE_OEM -- EN: 1=Classic Tablet, 2=OEM Terminal

    -- EN: HUD position and per-cell display modes (client-side). nil = automatic positioning / default modes.
    -- UA: Позиція HUD та режими відображення комірок (клієнтські). nil = автоматичне позиціонування / дефолтні режими.
    self.hudPosX = nil
    self.hudPosY = nil
    self.hudCellModes = nil

    -- EN: Display unit system preference (client-side). Auto-detect from game settings if unset.
    -- UA: Перевага системи одиниць відображення (клієнтська). Авто-визначення з налаштувань гри.
    local defaultUnit = RHMSettings.UNIT_METRIC
    if g_gameSettings and g_gameSettings.getValue and GameSettings and GameSettings.SETTING then
        local useMiles = g_gameSettings:getValue(GameSettings.SETTING.USE_MILES)
        local useAcre = g_gameSettings:getValue(GameSettings.SETTING.USE_ACRE)
        if useMiles or useAcre then
            defaultUnit = RHMSettings.UNIT_IMPERIAL
        end
    end
    self.unitSystem = defaultUnit

    Logging.info("RHM: RHMSettings initialized (Split Difficulty)")

    return self
end

-- EN: Returns the power boost percentage based on the current motor difficulty level.
--     Used by RHM_LoadCalculator to scale the maximum engine throughput.
-- UA: Повертає відсоток збільшення потужності залежно від поточного рівня складності двигуна.
--     Використовується RHM_LoadCalculator для масштабування максимальної пропускної здатності двигуна.
function RHMSettings:getPowerBoost()
    if self.difficultyMotor == RHMSettings.DIFFICULTY_ARCADE then
        return RHMSettings.POWER_BOOST_ARCADE
    elseif self.difficultyMotor == RHMSettings.DIFFICULTY_REALISTIC then
        return RHMSettings.POWER_BOOST_REALISTIC
    else
        return RHMSettings.POWER_BOOST_NORMAL
    end
end

-- EN: Returns the crop loss multiplier based on the current loss difficulty level.
--     Applied to the calculated crop loss percentage in RHM_LoadCalculator.
-- UA: Повертає множник втрат врожаю залежно від поточного рівня складності втрат.
--     Застосовується до розрахованого відсотка втрат в RHM_LoadCalculator.
function RHMSettings:getLossMultiplier()
    if self.difficultyLoss == RHMSettings.DIFFICULTY_ARCADE then
        return 0.0 -- EN: Zero losses in Arcade mode / UA: Нульові втрати в режимі Аркада
    elseif self.difficultyLoss == RHMSettings.DIFFICULTY_REALISTIC then
        return 2.0 -- EN: Doubled losses for realism / UA: Подвоєні втрати для реалізму
    else
        return 1.0 -- EN: Normal losses / UA: Нормальні втрати
    end
end

-- EN: Returns the currently active unit system setting.
-- UA: Повертає поточно активну систему одиниць вимірювання.
function RHMSettings:getUnitSystem()
    return self.unitSystem or RHMSettings.UNIT_METRIC
end

-- EN: Sets the loss difficulty level. Must be in range [ARCADE, REALISTIC].
-- UA: Встановлює рівень складності втрат. Має бути в діапазоні [ARCADE, REALISTIC].
function RHMSettings:setDifficultyLoss(difficulty)
    if difficulty >= RHMSettings.DIFFICULTY_ARCADE and difficulty <= RHMSettings.DIFFICULTY_REALISTIC then
        self.difficultyLoss = difficulty
        Logging.info("RHM: Loss Difficulty changed to: %d", self.difficultyLoss)
    end
end

-- EN: Sets the motor difficulty level. Must be in range [ARCADE, REALISTIC].
-- UA: Встановлює рівень складності двигуна. Має бути в діапазоні [ARCADE, REALISTIC].
function RHMSettings:setDifficultyMotor(difficulty)
    if difficulty >= RHMSettings.DIFFICULTY_ARCADE and difficulty <= RHMSettings.DIFFICULTY_REALISTIC then
        self.difficultyMotor = difficulty
        Logging.info("RHM: Motor Difficulty changed to: %d", self.difficultyMotor)
    end
end

-- EN: Returns a human-readable string showing the current difficulty settings (for console output).
-- UA: Повертає зрозумілий рядок з поточними налаштуваннями складності (для виводу в консоль).
function RHMSettings:getDifficultyName()
    local loss = "Normal"
    local motor = "Normal"

    if self.difficultyLoss == 1 then loss = "Arcade" elseif self.difficultyLoss == 3 then loss = "Real" end
    if self.difficultyMotor == 1 then motor = "Arcade" elseif self.difficultyMotor == 3 then motor = "Real" end

    return string.format("Loss:%s / Motor:%s", loss, motor)
end

-- EN: Returns true if the current player is an administrator (server or master user).
--     In single player, always returns true.
-- UA: Повертає true, якщо поточний гравець є адміністратором (сервер або майстер-користувач).
--     В однокористувацькій грі завжди повертає true.
function RHMSettings:isAdmin()
    if g_currentMission == nil then
        return false
    end
    if not (g_currentMission.missionDynamicInfo and g_currentMission.missionDynamicInfo.isMultiplayer) then
        return true
    end

    if g_currentMission:getIsServer() then
        return true
    end

    if g_currentMission.isMasterUser then
        return true
    end

    if g_currentMission.getHasAdminRights and g_currentMission:getHasAdminRights() then
        return true
    end

    if g_currentMission.isServerAdmin then
        return true
    end

    return false
end

-- EN: Returns true if the current player has permission to change server-side settings.
-- UA: Повертає true, якщо поточний гравець має дозвіл на зміну серверних налаштувань.
function RHMSettings:canChangeServerSettings()
    return self:isAdmin()
end

-- EN: Loads settings from XML files via the RHMSettingsManager. Validates types after loading.
-- UA: Завантажує налаштування з XML-файлів через RHMSettingsManager. Перевіряє типи після завантаження.
function RHMSettings:load()
    self.manager:loadSettings(self)

    -- EN: Ensure numeric types are valid after XML load (safeguard against corrupted saves).
    -- UA: Гарантуємо, що числові типи дійсні після завантаження XML (захист від пошкоджених збережень).
    if type(self.difficultyLoss) ~= "number" then self.difficultyLoss = RHMSettings.DIFFICULTY_NORMAL end
    if type(self.difficultyMotor) ~= "number" then self.difficultyMotor = RHMSettings.DIFFICULTY_NORMAL end
    if type(self.moistureSource) ~= "number" or (self.moistureSource ~= 1 and self.moistureSource ~= 2) then
        self.moistureSource = RHMSettings.MOISTURE_SOURCE_NATIVE
    end
end

-- EN: Propagates live independent header launch setting to all currently loaded cutters.
-- UA: Оновлює налаштування роздільного запуску жатки для всіх поточних жаток у світі.
function RHMSettings.refreshAllCutterLaunchStates()
    local vehicles = (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
        or (g_currentMission and g_currentMission.vehicles)
    if vehicles ~= nil then
        for _, v in ipairs(vehicles) do
            if v ~= nil and v.spec_rhm_Cutter ~= nil and v.updateIndependentLaunchState ~= nil then
                v:updateIndependentLaunchState()
            end
        end
    end
end

-- EN: Invalidates database environmental cache and refreshes telemetry on active combines when moisture settings change.
-- UA: Скидає кеш середовища та оновлює телеметрію на всіх комбайнах при зміні налаштувань вологості.
function RHMSettings.refreshAllCombineMoistureTelemetry()
    if RHM_CombineSettingsDatabase ~= nil then
        RHM_CombineSettingsDatabase._envCache = {}
    end
    local isEnabled = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false)
    local vehicles = (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
        or (g_currentMission and g_currentMission.vehicles)
    if vehicles ~= nil and rhm_Combine ~= nil then
        for _, v in ipairs(vehicles) do
            if v ~= nil and v.spec_rhm_Combine ~= nil and v.spec_rhm_Combine.isRhmCombine == true then
                local rhmSpec = v.spec_rhm_Combine
                if not isEnabled then
                    if rhm_Combine.clearMoistureTelemetry ~= nil then
                        rhm_Combine.clearMoistureTelemetry(rhmSpec)
                    end
                elseif rhmSpec.isActivelyHarvesting == true and rhm_Combine.refreshMoistureTelemetry ~= nil then
                    rhm_Combine.refreshMoistureTelemetry(v, rhmSpec, nil, true, false)
                end
                if rhm_Combine.syncDashboardBridge ~= nil then
                    rhm_Combine.syncDashboardBridge(v, rhmSpec, true)
                end
            end
        end
    end
end

-- EN: Saves settings to XML files via the RHMSettingsManager.
--     In multiplayer, if the caller is admin, broadcasts server settings to all clients.
-- UA: Зберігає налаштування у XML-файли через RHMSettingsManager.
--     В мультиплеєрі, якщо викликач є адміном, транслює серверні налаштування всім клієнтам.
function RHMSettings:save()
    self.manager:saveSettings(self)
end

function RHMSettings:saveAndSync(settingName)
    if self:isAdmin() and (settingName == nil or settingName == "autoResetTripMode") then
        local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
        for _, farm in pairs(tracker and tracker.farms or {}) do
            if farm.farmSettings then
                farm.farmSettings.autoResetMode = self.autoResetTripMode
                farm.farmSettings.autoResetOnFieldChange = self.autoResetTripMode ~= 3
            end
        end
    end
    if self:isAdmin() then
        if settingName == nil or settingName == "enableIndependentLaunch" then
            RHMSettings.refreshAllCutterLaunchStates()
        end
        if settingName == nil or settingName == "moistureSource" or settingName == "enableMoisture" then
            RHMSettings.refreshAllCombineMoistureTelemetry()
        end
    end
    self:save()
    if g_currentMission and g_currentMission.missionDynamicInfo and g_currentMission.missionDynamicInfo.isMultiplayer and
       self:isAdmin() and
       RHM_SettingsSync then
        RHM_SettingsSync:sendToClients(self, settingName)
    end
end

-- EN: Resets all settings to their factory default values and saves immediately.
-- UA: Скидає всі налаштування до заводських значень за замовчуванням і негайно зберігає.
function RHMSettings:resetToDefaults()
    if self:canChangeServerSettings() then
        self.difficultyLoss = RHMSettings.DIFFICULTY_NORMAL
        self.difficultyMotor = RHMSettings.DIFFICULTY_NORMAL
        self.aiHelperTuning = RHMSettings.AI_TUNING_KEEP_PLAYER
        self.tierProgressionMode = RHMSettings.TIER_PROGRESSION_REALISTIC
        self.autoResetTripMode = RHMSettings.AUTO_RESET_SMART
        self.enableSpeedLimit = true
        self.speedGovernorMode = RHMSettings.SPEED_GOVERNOR_PREDICTIVE
        self.enableUnloadingLoad = true
        self.enableCropLoss = true
        self.grainQualityMode = RHMSettings.GRAIN_QUALITY_FULL
        self.enableWearLoss = true
        self.enableSlopeLoss = true
        self.enableWeedLoad = true
        self.enableWeedSlowdown = true
        self.enableMoisture = true
        self.moistureSource = RHMSettings.MOISTURE_SOURCE_NATIVE
        self.enableIndependentLaunch = true
        self.cloggingMode = 2
        self.clogSensitivity = 2
        self.clogFactors = 2
        self.clogAutoSlowdown = true
    end
    self.showHUD = true
    self.showYield = true
    self.showLoad = true
    self.showProductivity = true
    self.showCropLoss = true
    self.showSpeed = true
    self.showMoisture = true
    self.enableTutorials = true
    self.alarmMode = RHMSettings.ALARM_MODE_SMART
    self.enableAlarmSound = true
    self.soundVolume = 1.0
    self.hudStyle = RHMSettings.HUD_STYLE_EXPANDED
    self.hudDocked = true
    self.hudLayout = RHMSettings.HUD_LAYOUT_OEM
    self.terminalStyle = RHMSettings.TERMINAL_STYLE_OEM
    self.hudPosX = nil -- EN: Reset to automatic HUD positioning / UA: Скидаємо на автоматичну позицію HUD
    self.hudPosY = nil
    self.hudCellModes = nil
    if g_realisticHarvestManager and g_realisticHarvestManager.hud and g_realisticHarvestManager.hud.resetDisplayModes then
        g_realisticHarvestManager.hud:resetDisplayModes()
    end

    self:saveAndSync()

    rhm_log("RHM [RHMSettings]: RHM: RHMSettings reset to defaults")
end

---EN: Gets whether wear-based crop loss is enabled
---UA: Повертає чи увімкнено втрати від зносу техніки
function RHMSettings:getEnableWearLoss()
    return self.enableWearLoss ~= false
end

---EN: Sets whether wear-based crop loss is enabled
---UA: Встановлює чи увімкнено втрати від зносу техніки
function RHMSettings:setEnableWearLoss(enabled)
    if not self:canChangeServerSettings() then return end
    self.enableWearLoss = enabled
    self:saveAndSync("enableWearLoss")
end

---EN: Gets whether tutorial hints are enabled
---UA: Повертає чи увімкнено навчальні підказки
function RHMSettings:getEnableTutorials()
    return self.enableTutorials ~= false
end

---EN: Sets whether tutorial hints are enabled
---UA: Встановлює чи увімкнено навчальні підказки
function RHMSettings:setEnableTutorials(enabled)
    self.enableTutorials = enabled
    if self.save then
        self:save()
    end
end

---EN: Gets whether slope loss simulation is enabled
---UA: Повертає чи увімкнено втрати від нахилу рельєфу
function RHMSettings:getEnableSlopeLoss()
    return self.enableSlopeLoss ~= false
end

---EN: Sets whether slope loss simulation is enabled
---UA: Встановлює чи увімкнено втрати від нахилу рельєфу
function RHMSettings:setEnableSlopeLoss(enabled)
    if not self:canChangeServerSettings() then return end
    self.enableSlopeLoss = enabled
    self:saveAndSync("enableSlopeLoss")
end

---EN: Gets whether weed resistance on engine load is enabled
---UA: Повертає чи увімкнено опір та навантаження від бур'янів
function RHMSettings:getEnableWeedLoad()
    return self.enableWeedLoad ~= false
end

---EN: Sets whether weed resistance on engine load is enabled
---UA: Встановлює чи увімкнено опір та навантаження від бур'янів
function RHMSettings:setEnableWeedLoad(enabled)
    if not self:canChangeServerSettings() then return end
    self.enableWeedLoad = enabled
    self:saveAndSync("enableWeedLoad")
end

---EN: Gets whether unloading auger power draw is enabled
---UA: Повертає чи увімкнено навантаження на двигун від шнека при вивантаженні
function RHMSettings:getEnableUnloadingLoad()
    return self.enableUnloadingLoad ~= false
end

---EN: Sets whether unloading auger power draw is enabled
---UA: Встановлює чи увімкнено навантаження на двигун від шнека при вивантаженні
function RHMSettings:setEnableUnloadingLoad(enabled)
    if not self:canChangeServerSettings() then return end
    self.enableUnloadingLoad = enabled
    self:saveAndSync("enableUnloadingLoad")
end

---EN: Gets active grain/crop quality mode (1=Off, 2=Analytics only, 3=Full elevator pricing)
---UA: Повертає активний режим якості врожаю (1=Вимк, 2=Аналітика, 3=Повна)
function RHMSettings:getGrainQualityMode()
    return self.grainQualityMode or RHMSettings.GRAIN_QUALITY_FULL
end

---EN: Sets active grain/crop quality mode (1=Off, 2=Analytics only, 3=Full elevator pricing)
---UA: Встановлює активний режим якості врожаю (1=Вимк, 2=Аналітика, 3=Повна)
function RHMSettings:setGrainQualityMode(mode)
    if not self:canChangeServerSettings() then return end
    local m = math.max(1, math.min(3, math.floor((tonumber(mode) or 3) + 0.5)))
    self.grainQualityMode = m
    self:saveAndSync("grainQualityMode")
end

---EN: Gets whether preventive target-load relief in weeds and early AI slowdown are enabled
---UA: Повертає чи увімкнено профілактичне зниження навантаження у бур'янах та раннє пригальмування ШІ
function RHMSettings:getEnableWeedSlowdown()
    return self.enableWeedSlowdown ~= false
end

---EN: Sets whether preventive target-load relief in weeds and early AI slowdown are enabled
---UA: Встановлює чи увімкнено профілактичне зниження навантаження у бур'янах та раннє пригальмування ШІ
function RHMSettings:setEnableWeedSlowdown(enabled)
    if not self:canChangeServerSettings() then return end
    self.enableWeedSlowdown = enabled
    self:saveAndSync("enableWeedSlowdown")
end

---EN: Gets active moisture source mode (1=Built-in RHM, 2=External Sync)
---UA: Повертає активне джерело вологості (1=Вбудована RHM, 2=Зовнішній провайдер)
function RHMSettings:getMoistureSource()
    return self.moistureSource or RHMSettings.MOISTURE_SOURCE_NATIVE
end

---EN: Sets active moisture source mode (1=Built-in RHM, 2=External Sync). Admin only.
---UA: Встановлює активне джерело вологості (1=Вбудована RHM, 2=Зовнішній провайдер). Тільки адмін.
function RHMSettings:setMoistureSource(mode)
    if not self:canChangeServerSettings() then return end
    local val = (mode == RHMSettings.MOISTURE_SOURCE_EXTERNAL)
        and RHMSettings.MOISTURE_SOURCE_EXTERNAL
        or RHMSettings.MOISTURE_SOURCE_NATIVE
    self.moistureSource = val
    self:saveAndSync("moistureSource")
end

---EN: Gets HUD layout style (1=Compact, 2=Yield Monitor)
---UA: Повертає стиль HUD (1=Компактний, 2=Монітор врожайності)
function RHMSettings:getHudStyle()
    return self.hudStyle or RHMSettings.HUD_STYLE_EXPANDED
end

---EN: Sets HUD layout style (1=Compact, 2=Yield Monitor)
---UA: Встановлює стиль HUD (1=Компактний, 2=Монітор врожайності)
function RHMSettings:setHudStyle(style)
    self.hudStyle = style or RHMSettings.HUD_STYLE_EXPANDED
    if self.save then
        self:save()
    end
end

---EN: Gets HUD cell layout variant (1=OEM Modern, 2=Precision Card)
---UA: Повертає варіант розмітки комірок HUD (1=Сучасний OEM, 2=Картка точного землеробства)
function RHMSettings:getHudLayout()
    return (self.hudLayout == 2) and 2 or 1
end

---EN: Sets HUD cell layout variant (1=OEM Modern, 2=Precision Card)
---UA: Встановлює варіант розмітки комірок HUD (1=Сучасний OEM, 2=Картка точного землеробства)
function RHMSettings:setHudLayout(layout)
    self.hudLayout = (layout == 2) and 2 or 1
    if self.save then
        self:save()
    end
    if g_realisticHarvestManager and g_realisticHarvestManager.hud and g_realisticHarvestManager.hud.updateLayout then
        g_realisticHarvestManager.hud:updateLayout()
    end
end

---EN: Gets electronics tier progression mode (1=Realistic Progression, 2=Free Telemetry)
---UA: Повертає режим прогресії датчиків за тіром (1=Реалістична, 2=Вільна телеметрія)
function RHMSettings:getTierProgressionMode()
    return (self.tierProgressionMode == 2) and RHMSettings.TIER_PROGRESSION_FREE or RHMSettings.TIER_PROGRESSION_REALISTIC
end

---EN: Sets electronics tier progression mode (1=Realistic Progression, 2=Free Telemetry)
---UA: Встановлює режим прогресії датчиків за тіром (1=Реалістична, 2=Вільна телеметрія)
function RHMSettings:setTierProgressionMode(mode)
    if not self:canChangeServerSettings() then return end
    self.tierProgressionMode = (mode == 2) and RHMSettings.TIER_PROGRESSION_FREE or RHMSettings.TIER_PROGRESSION_REALISTIC
    self:saveAndSync("tierProgressionMode")
    if g_realisticHarvestManager and g_realisticHarvestManager.hud then
        g_realisticHarvestManager.hud.cachedCells = nil
    end
end

---EN: Returns true when strict realistic tier sensor gating is active
---UA: Повертає true, коли увімкнена реалістична прогресія датчиків по тірах
function RHMSettings:isRealisticTierProgression()
    return (self.tierProgressionMode or RHMSettings.TIER_PROGRESSION_REALISTIC) == RHMSettings.TIER_PROGRESSION_REALISTIC
end

---EN: Gets combine calibration terminal style (1=Classic Tablet, 2=OEM Terminal)
---UA: Повертає стиль терміналу калібрування (1=Класичний планшет, 2=OEM-термінал)
function RHMSettings:getTerminalStyle()
    return (self.terminalStyle == RHMSettings.TERMINAL_STYLE_CLASSIC) and RHMSettings.TERMINAL_STYLE_CLASSIC or RHMSettings.TERMINAL_STYLE_OEM
end

---EN: Sets combine calibration terminal style (1=Classic Tablet, 2=OEM Terminal)
---UA: Встановлює стиль терміналу калібрування (1=Класичний планшет, 2=OEM-термінал)
function RHMSettings:setTerminalStyle(style)
    self.terminalStyle = (style == RHMSettings.TERMINAL_STYLE_CLASSIC) and RHMSettings.TERMINAL_STYLE_CLASSIC or RHMSettings.TERMINAL_STYLE_OEM
    if self.save then
        self:save()
    end
    if g_realisticHarvestManager and g_realisticHarvestManager.calibrationGUI then
        g_realisticHarvestManager.calibrationGUI.hasCustomPosition = false
    end
end
