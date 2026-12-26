-- EN: Utility module for converting and formatting values between metric, imperial, and bushel unit systems.
--     Handles speed (km/h ↔ mph), productivity (t/h ↔ ton/h ↔ bu/h), area (ha ↔ ac),
--     yield (t/ha ↔ t/ac ↔ bu/ac), and physical unit display for combine settings (RPM, mm).
-- UA: Утилітний модуль для конвертування та форматування значень між метричною, американською та бушельною системами.
--     EN: Handles speed (km/h <-> mph), productivity (t/h <-> ton/h <-> bu/h),
--     UA: Обробляє швидкість (км/год <-> миль/год), продуктивність (т/год <-> тон/год <-> буш/год),
--     EN: area (ha <-> acres), yield (t/ha <-> t/acre <-> bu/acre), and physical combine setting units (RPM, mm).
--     UA: площу (га <-> акри), врожайність (т/га <-> т/акр <-> буш/акр) та фізичні одиниці налаштувань комбайна (RPM, мм).
RHM_UnitConverter = {}

-- EN: Unit system ID constants.
-- UA: Константи ідентифікаторів системи одиниць.
RHM_UnitConverter.SYSTEM_METRIC = 1
RHM_UnitConverter.SYSTEM_IMPERIAL = 2
RHM_UnitConverter.SYSTEM_BUSHELS = 3

-- EN: Base conversion factors between unit systems.
-- UA: Базові коефіцієнти конвертування між системами одиниць.
RHM_UnitConverter.KMH_TO_MPH = 0.621371
RHM_UnitConverter.TONNE_TO_TON = 1.10231
RHM_UnitConverter.HECTARE_TO_ACRE = 2.47105

-- EN: Table of crop-specific bushel coefficients (initialized lazily after mission load).
--     Key = FruitType ID, Value = bushels per tonne.
-- UA: Таблиця коефіцієнтів бушелів для кожної культури (ліниво ініціалізується після завантаження місії).
--     EN: Key = Crop type ID, Value = bushels per ton.
--     UA: Ключ = ID типу врожаю, Значення = бушелі на тонну.
RHM_UnitConverter.BUSHEL_COEFFICIENTS = {}

-- EN: Initializes bushel-per-tonne coefficients using standard USDA bushel weights.
--     Must be called after FruitType data is available (i.e. after mission load).
-- UA: Ініціалізує коефіцієнти бушелі/тонна, використовуючи стандартні ваги бушеля USDA.
--     EN: Must be called after FruitType data becomes available (i.e., after mission load).
--     UA: Має бути викликаний після того, як дані FruitType стануть доступні (тобто після завантаження місії).
function RHM_UnitConverter.initBushelCoefficients()
    if not FruitType then
        return
    end

    RHM_UnitConverter.BUSHEL_COEFFICIENTS = {}

    local function addCoef(name, val)
        if FruitType[name] then RHM_UnitConverter.BUSHEL_COEFFICIENTS[FruitType[name]] = val end
    end

    -- EN: Standard USDA bushel weights for each supported crop (bu/tonne).
    -- UA: Стандартні ваги бушелів USDA для кожної підтримуваної культури (буш/тонна).
    addCoef("WHEAT", 36.76)
    addCoef("BARLEY", 45.87)
    addCoef("OAT", 68.97)
    addCoef("RICE", 49.02)
    addCoef("RICELONGGRAIN", 49.02)
    addCoef("SORGHUM", 39.37)
    addCoef("SOYBEAN", 36.76)
    addCoef("CANOLA", 44.05)
    addCoef("SUNFLOWER", 88.50)
    addCoef("MAIZE", 39.37)
    addCoef("COTTON", 62.89)
    addCoef("SUGARBEET", 44.05)
    addCoef("POTATO", 36.76)
    addCoef("GRASS", 40.0)
    addCoef("DRYGRASS", 40.0)
end

-- EN: Default bushel coefficient used when a crop is not found in the coefficients table (wheat equivalent).
-- UA: Коефіцієнт бушеля за замовчуванням, якщо культура не знайдена в таблиці (еквівалент пшениці).
RHM_UnitConverter.BUSHEL_DEFAULT = 36.76

RHM_UnitConverter.METER_TO_FEET = 3.28084

---EN: Resolves crop density in metric tons per liter (t/L) from g_fillTypeManager.
---    Returns 0.00075 t/L as standard fallback if fillType or massPerLiter is unavailable.
---UA: Визначає густину культури в метричних тоннах на літр (т/л) через g_fillTypeManager.
---    Повертає 0.00075 т/л як стандартне резервне значення, якщо fillType або massPerLiter недоступні.
function RHM_UnitConverter.getCropDensityTonsPerLiter(cropNameOrFillType)
    if not cropNameOrFillType or cropNameOrFillType == "--" or cropNameOrFillType == "UNKNOWN" then
        return 0.00075
    end
    if g_fillTypeManager then
        local ft = nil
        if type(cropNameOrFillType) == "number" then
            ft = g_fillTypeManager:getFillTypeByIndex(cropNameOrFillType)
        elseif type(cropNameOrFillType) == "string" then
            ft = g_fillTypeManager:getFillTypeByName(cropNameOrFillType)
            if not ft and g_fillTypeManager.getFillTypeByName then
                ft = g_fillTypeManager:getFillTypeByName(string.upper(cropNameOrFillType))
            end
            if not ft and g_fillTypeManager.getFillTypeIndexByName then
                local idx = g_fillTypeManager:getFillTypeIndexByName(cropNameOrFillType) or g_fillTypeManager:getFillTypeIndexByName(string.upper(cropNameOrFillType))
                if idx and idx ~= FillType.UNKNOWN then
                    ft = g_fillTypeManager:getFillTypeByIndex(idx)
                end
            end
        end
        if ft and ft.massPerLiter and ft.massPerLiter > 0 then
            return ft.massPerLiter
        end
    end
    return 0.00075
end

---EN: Resolves crop density in kilograms per liter (kg/L) from g_fillTypeManager.
---    Returns 0.75 kg/L as standard fallback if fillType or massPerLiter is unavailable.
---UA: Визначає густину культури в кілограмах на літр (кг/л) через g_fillTypeManager.
---    Повертає 0.75 кг/л як стандартне резервне значення, якщо fillType або massPerLiter недоступні.
function RHM_UnitConverter.getCropDensityKgPerLiter(cropNameOrFillType)
    return RHM_UnitConverter.getCropDensityTonsPerLiter(cropNameOrFillType) * 1000.0
end

-- EN: Returns the currently active unit system (1=Metric, 2=Imperial, 3=Bushels).
--     Checks mod settings first, then falls back to base game settings.
-- UA: Повертає поточно активну систему одиниць (1=Метрична, 2=Імперська, 3=Бушелі).
--     Спочатку перевіряє налаштування мода, потім звертається до налаштувань гри.
function RHM_UnitConverter.getActiveSystem()
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        local sys = g_realisticHarvestManager.settings.unitSystem
        if sys and sys >= 1 and sys <= 3 then
            return sys
        end
    end
    if g_gameSettings and g_gameSettings.getValue and GameSettings and GameSettings.SETTING then
        local useMiles = g_gameSettings:getValue(GameSettings.SETTING.USE_MILES)
        local useAcre = g_gameSettings:getValue(GameSettings.SETTING.USE_ACRE)
        if useMiles or useAcre then
            return RHM_UnitConverter.SYSTEM_IMPERIAL
        end
    end
    return RHM_UnitConverter.SYSTEM_METRIC
end

-- EN: Converts a speed value from km/h to the active unit system.
-- UA: Конвертує значення швидкості з км/год у поточну систему одиниць.
function RHM_UnitConverter.convertSpeed(kmh, system)
    system = system or RHM_UnitConverter.getActiveSystem()
    if system == RHM_UnitConverter.SYSTEM_IMPERIAL or system == RHM_UnitConverter.SYSTEM_BUSHELS then
        return (kmh or 0) * RHM_UnitConverter.KMH_TO_MPH, "mph"
    else
        return (kmh or 0), "km/h"
    end
end

-- EN: Converts productivity from tonnes/hour to the active unit system.
--     Preferred method uses liters/hour directly for bushel conversion (avoids density approximations).
-- UA: Конвертує продуктивність з тонн/год у поточну систему одиниць.
--     EN: Preferred method uses liters/h directly for bushel conversion (avoids density approximation).
--     UA: Переважний метод використовує літри/год напряму для бушельної конвертації (уникає наближення густини).
function RHM_UnitConverter.convertProductivity(tonnesPerHour, system, fruitType, litersPerHour)
    system = system or RHM_UnitConverter.getActiveSystem()
    if system == RHM_UnitConverter.SYSTEM_BUSHELS then
        -- EN: Direct conversion from liters to bushels (1 US Bushel = 35.2391 L).
        -- UA: Пряма конвертація з літрів у бушелі (1 американський бушель = 35.2391 л).
        if litersPerHour and litersPerHour > 0 then
            return litersPerHour / 35.2391, "bu/h"
        end

        -- EN: Fallback: convert from mass using crop-specific bushel coefficient.
        -- UA: Резервний метод: конвертація з маси з використанням коефіцієнту бушеля для культури.
        local coefficient = RHM_UnitConverter.BUSHEL_DEFAULT
        if fruitType and RHM_UnitConverter.BUSHEL_COEFFICIENTS[fruitType] then
            coefficient = RHM_UnitConverter.BUSHEL_COEFFICIENTS[fruitType]
        end
        return (tonnesPerHour or 0) * coefficient, "bu/h"

    elseif system == RHM_UnitConverter.SYSTEM_IMPERIAL then
        return (tonnesPerHour or 0) * RHM_UnitConverter.TONNE_TO_TON, "ton/h"
    else
        return (tonnesPerHour or 0), "t/h"
    end
end

-- EN: Converts instantaneous mass flow rate (throughput) from metric tonnes/hr to active unit system.
--     Metric: kg/s (or t/h)
--     Imperial: lbs/s (or ton/h)
--     Bushels: bu/min (or bu/h)
-- UA: Конвертує миттєвий потік маси (витрату) з метричних т/год у активну систему одиниць.
function RHM_UnitConverter.convertFlowRate(tonnesPerHour, system, fruitType, litersPerHour)
    system = system or RHM_UnitConverter.getActiveSystem()
    local tph = tonnesPerHour or 0
    if system == RHM_UnitConverter.SYSTEM_BUSHELS then
        local buPerHour, _ = RHM_UnitConverter.convertProductivity(tph, system, fruitType, litersPerHour)
        return buPerHour / 60.0, "bu/min"
    elseif system == RHM_UnitConverter.SYSTEM_IMPERIAL then
        local lbsPerSec = (tph * 1000.0 / 3600.0) * 2.20462
        return lbsPerSec, "lbs/s"
    else
        local kgPerSec = (tph * 1000.0 / 3600.0)
        return kgPerSec, "kg/s"
    end
end

-- EN: Formats instantaneous mass flow rate with unit suffix.
-- UA: Форматує миттєвий потік маси з позначенням одиниці.
function RHM_UnitConverter.formatFlowRate(tonnesPerHour, system, fruitType, litersPerHour)
    local val, suffix = RHM_UnitConverter.convertFlowRate(tonnesPerHour, system, fruitType, litersPerHour)
    return string.format("%.1f %s", val, suffix)
end

-- EN: Converts an area value from hectares to the active unit system.
-- UA: Конвертує значення площі з гектарів у поточну систему одиниць.
function RHM_UnitConverter.convertArea(hectares, system)
    system = system or RHM_UnitConverter.getActiveSystem()
    if system == RHM_UnitConverter.SYSTEM_IMPERIAL or system == RHM_UnitConverter.SYSTEM_BUSHELS then
        return (hectares or 0) * RHM_UnitConverter.HECTARE_TO_ACRE, "ac"
    else
        return (hectares or 0), "ha"
    end
end

-- EN: Converts mass (metric tonnes) to active unit system (tonnes, US short tons, or bushels).
-- UA: Конвертує масу (метричні тонни) у активну систему (тонни, короткі тонни США або бушелі).
function RHM_UnitConverter.convertMass(tonnes, system, fruitType, liters)
    system = system or RHM_UnitConverter.getActiveSystem()
    if system == RHM_UnitConverter.SYSTEM_BUSHELS then
        if liters and liters > 0 then
            return liters / 35.2391, "bu"
        end
        local coefficient = RHM_UnitConverter.BUSHEL_DEFAULT
        if fruitType and RHM_UnitConverter.BUSHEL_COEFFICIENTS[fruitType] then
            coefficient = RHM_UnitConverter.BUSHEL_COEFFICIENTS[fruitType]
        end
        return (tonnes or 0) * coefficient, "bu"
    elseif system == RHM_UnitConverter.SYSTEM_IMPERIAL then
        return (tonnes or 0) * RHM_UnitConverter.TONNE_TO_TON, "tn"
    else
        return (tonnes or 0), "t"
    end
end

-- EN: Formats a mass value with its unit suffix.
-- UA: Форматує значення маси з позначенням одиниці.
function RHM_UnitConverter.formatMass(tonnes, system, fruitType, liters)
    local val, suffix = RHM_UnitConverter.convertMass(tonnes, system, fruitType, liters)
    if suffix == "bu" then
        return string.format("%.0f %s", val, suffix)
    else
        return string.format("%.1f %s", val, suffix)
    end
end

-- EN: Converts cutter/header width from meters to feet when using imperial/bushel units.
-- UA: Конвертує ширину жатки з метрів у фути при використанні імперської/бушельної системи.
function RHM_UnitConverter.convertWidth(meters, system)
    system = system or RHM_UnitConverter.getActiveSystem()
    if system == RHM_UnitConverter.SYSTEM_IMPERIAL or system == RHM_UnitConverter.SYSTEM_BUSHELS then
        return (meters or 0) * RHM_UnitConverter.METER_TO_FEET, "ft"
    else
        return (meters or 0), "m"
    end
end

-- EN: Formats a header width value with its unit suffix.
-- UA: Форматує ширину жатки з позначенням одиниці.
function RHM_UnitConverter.formatWidth(meters, system)
    local val, suffix = RHM_UnitConverter.convertWidth(meters, system)
    return string.format("%.1f %s", val, suffix)
end

-- EN: Formats a speed value with its unit suffix.
-- UA: Форматує значення швидкості з позначенням одиниці.
function RHM_UnitConverter.formatSpeed(kmh, system)
    local value, suffix = RHM_UnitConverter.convertSpeed(kmh, system)
    return string.format("%.1f %s", value, suffix)
end

-- EN: Formats a productivity value with its unit suffix.
-- UA: Форматує значення продуктивності з позначенням одиниці.
function RHM_UnitConverter.formatProductivity(tonnesPerHour, system, fruitType, litersPerHour)
    local value, suffix = RHM_UnitConverter.convertProductivity(tonnesPerHour, system, fruitType, litersPerHour)
    return string.format("%.1f %s", value, suffix)
end

-- EN: Formats an area value with its unit suffix.
-- UA: Форматує значення площі з позначенням одиниці.
function RHM_UnitConverter.formatArea(hectares, system)
    local value, suffix = RHM_UnitConverter.convertArea(hectares, system)
    return string.format("%.2f %s", value, suffix)
end

-- EN: Returns a human-readable name for the unit system.
-- UA: Повертає зрозумілу назву системи одиниць.
function RHM_UnitConverter.getSystemName(system)
    system = system or RHM_UnitConverter.getActiveSystem()
    if system == RHM_UnitConverter.SYSTEM_METRIC then
        return "Metric"
    elseif system == RHM_UnitConverter.SYSTEM_IMPERIAL then
        return "Imperial"
    elseif system == RHM_UnitConverter.SYSTEM_BUSHELS then
        return "Imperial (Bushels)"
    else
        return "Unknown"
    end
end

-- EN: Converts a yield value from t/ha to the active unit system.
--     For bushels: t/ha → bu/ac using crop-specific bushel weight.
--     For imperial: t/ha → t/ac.
-- UA: Конвертує значення врожайності з т/га у поточну систему одиниць.
--     EN: For bushels: t/ha -> bu/acre using crop specific bushel weight.
--     UA: Для бушелів: т/га -> буш/акр з використанням ваги бушеля для культури.
--     EN: For US: t/ha -> t/acre.
--     UA: Для американської: т/га -> т/акр.
function RHM_UnitConverter.convertYield(tPerHa, system, fruitType)
    system = system or RHM_UnitConverter.getActiveSystem()
    if system == RHM_UnitConverter.SYSTEM_BUSHELS then
        local buPerTonne = RHM_UnitConverter.BUSHEL_DEFAULT
        if fruitType and RHM_UnitConverter.BUSHEL_COEFFICIENTS[fruitType] then
            buPerTonne = RHM_UnitConverter.BUSHEL_COEFFICIENTS[fruitType]
        end

        local buPerHa = (tPerHa or 0) * buPerTonne
        local buPerAc = buPerHa / RHM_UnitConverter.HECTARE_TO_ACRE

        return buPerAc, "bu/ac"

    elseif system == RHM_UnitConverter.SYSTEM_IMPERIAL then
        return ((tPerHa or 0) * RHM_UnitConverter.TONNE_TO_TON) / RHM_UnitConverter.HECTARE_TO_ACRE, "t/ac"
    else
        return (tPerHa or 0), "t/ha"
    end
end

-- EN: Formats a yield value with its unit suffix.
-- UA: Форматує значення врожайності з позначенням одиниці.
function RHM_UnitConverter.formatYield(tPerHa, system, fruitType)
    local value, suffix = RHM_UnitConverter.convertYield(tPerHa, system, fruitType)
    return string.format("%.1f %s", value, suffix)
end

-- ===================================================================
-- EN: PHYSICAL SETTINGS DISPLAY — maps backend 0-100 range to real units (RPM, mm).
--     Used in the GUI to show realistic values instead of raw percentages.
-- UA: ВІДОБРАЖЕННЯ ФІЗИЧНИХ НАЛАШТУВАНЬ — відображає діапазон 0-100 у реальні одиниці (RPM, мм).
--     EN: Used in GUI to display realistic values instead of percentages.
--     UA: Використовується в GUI для відображення реалістичних значень замість відсотків.
-- ===================================================================

-- EN: Physical value ranges for each combine parameter, grouped by machine type.
--     These define the real-world operating range that the 0-100% backend maps to.
-- UA: Діапазони фізичних значень для кожного параметру комбайна, згруповані за типом машини.
--     EN: These define the real working range mapped by the 0-100% backend.
--     UA: Вони визначають реальний робочий діапазон, до якого відображується бекенд 0-100%.
RHM_UnitConverter.PHYSICAL_RANGES = {
    grain = {
        fan        = { min = 300,  max = 1200, unit = "RPM", decimals = 0, step = 10 },
        rotor      = { min = 200,  max = 1100, unit = "RPM", decimals = 0, step = 10 },
        upperSieve = { min = 0,    max = 30,   unit = "mm",  decimals = 0, step = 1  },
        lowerSieve = { min = 0,    max = 25,   unit = "mm",  decimals = 0, step = 1  },
        feeder     = { min = 0,    max = 50,   unit = "mm",  decimals = 0, step = 1  },
    },
    forage = {
        fan    = { min = 800,  max = 1500, unit = "RPM", decimals = 0, step = 10 }, -- EN: Intake blower / UA: Вентилятор подачі
        rotor  = { min = 1000, max = 1200, unit = "RPM", decimals = 0, step = 10 }, -- EN: Chopping drum / UA: Барабан подрібнення
        feeder = { min = 200,  max = 600,  unit = "RPM", decimals = 0, step = 10 }, -- EN: Feed rolls / UA: Подавальні ролики
    },
    root = {
        fan    = { min = 400, max = 1000, unit = "RPM", decimals = 0, step = 10 }, -- EN: Separation blower / UA: Відокремлювальний вентилятор
        rotor  = { min = 100, max = 350,  unit = "RPM", decimals = 0, step = 10 }, -- EN: Cleaning rollers / UA: Очищувальні ролики
        feeder = { min = 100, max = 400,  unit = "RPM", decimals = 0, step = 10 }, -- EN: Elevator belt / UA: Стрічка елеватора
    },
    cotton = {
        fan    = { min = 2500, max = 4000, unit = "RPM", decimals = 0, step = 10 }, -- EN: Air system blower / UA: Вентилятор повітряної системи
        rotor  = { min = 150,  max = 250,  unit = "RPM", decimals = 0, step = 10 }, -- EN: Spindle drums / UA: Барабани шпинделів
        feeder = { min = 100,  max = 300,  unit = "RPM", decimals = 0, step = 10 }, -- EN: Feeder / UA: Подача
    },
    grape = {
        rotor  = { min = 350,  max = 550,  unit = "RPM", decimals = 0, step = 5  }, -- EN: Shaking rods / UA: Струшувальні стрижні
        feeder = { min = 50,   max = 150,  unit = "RPM", decimals = 0, step = 5  }, -- EN: Noria bucket conveyor / UA: Ковшовий конвеєр
        fan    = { min = 800,  max = 1600, unit = "RPM", decimals = 0, step = 10 }, -- EN: Extractor fans / UA: Очисні турбіни
    },
    olive = {
        rotor  = { min = 400,  max = 650,  unit = "RPM", decimals = 0, step = 5  }, -- EN: Shaker beaters / UA: Бітери струшування
        feeder = { min = 50,   max = 150,  unit = "RPM", decimals = 0, step = 5  }, -- EN: Noria bucket conveyor / UA: Ковшовий конвеєр
        fan    = { min = 800,  max = 1600, unit = "RPM", decimals = 0, step = 10 }, -- EN: Extractor fans / UA: Очисні турбіни
    }
}

-- EN: Returns the physical range definition for a parameter and machine type combination.
-- UA: Повертає визначення фізичного діапазону для комбінації параметру та типу машини.
function RHM_UnitConverter.getPhysicalRange(paramName, machineType)
    machineType = machineType or "grain"
    local typeRanges = RHM_UnitConverter.PHYSICAL_RANGES[machineType]
    if typeRanges and typeRanges[paramName] then
        return typeRanges[paramName]
    end
    return nil
end

-- EN: Converts a backend percentage (0-100) to the real physical value for the given parameter.
--     Returns raw percentage as fallback if the parameter has no range definition.
-- UA: Конвертує бекенд-відсоток (0-100) у реальне фізичне значення для заданого параметру.
--     EN: Returns raw percentage as fallback if the parameter has no range definition.
--     UA: Повертає сирий відсоток як резервне значення, якщо параметр не має визначення діапазону.
function RHM_UnitConverter.percentToPhysical(paramName, percentage, machineType)
    local range = RHM_UnitConverter.getPhysicalRange(paramName, machineType)
    if not range then
        return percentage
    end
    local safePct = math.max(0, math.min(100, percentage))
    local span = range.max - range.min
    return range.min + (span * (safePct / 100))
end

-- EN: Converts a real physical value back to backend percentage (0-100).
-- UA: Конвертує реальне фізичне значення назад у бекенд-відсоток (0-100).
function RHM_UnitConverter.physicalToPercent(paramName, physicalValue, machineType)
    local range = RHM_UnitConverter.getPhysicalRange(paramName, machineType)
    if not range then
        return physicalValue
    end
    local safeVal = math.max(range.min, math.min(range.max, physicalValue))
    local span = range.max - range.min
    if span <= 0 then return 0 end
    return ((safeVal - range.min) / span) * 100
end

-- EN: Formats a backend percentage into a human-readable string with physical units.
--     Example: 50% fan → "750 RPM". Falls back to "50%" if no range defined.
-- UA: Форматує бекенд-відсоток у зрозумілий рядок з фізичними одиницями.
--     EN: Example: 50% fan -> "750 RPM". Fallback is "50%" if range missing.
--     UA: Приклад: 50% вентилятор -> "750 RPM". Резервне значення "50%" якщо діапазон не визначено.
function RHM_UnitConverter.formatSetting(paramName, percentage, machineType)
    local range = RHM_UnitConverter.getPhysicalRange(paramName, machineType)
    if not range then
        return string.format("%.0f%%", percentage)
    end

    local physVal = RHM_UnitConverter.percentToPhysical(paramName, percentage, machineType)

    -- EN: Apply rounding step if defined
    -- UA: Застосовуємо крок округлення, якщо він заданий
    if range.step and range.step > 0 then
        physVal = math.floor((physVal / range.step) + 0.5) * range.step
    end

    local fmt = "%." .. tostring(range.decimals) .. "f %s"
    return string.format(fmt, physVal, range.unit)
end

-- Shared localized unit lookup tables (zero allocations per call)
local LOCALIZED_UNITS_UK = {
    ["t/ha"] = "т/га", ["t/h"] = "т/год", ["ha/h"] = "га/год", ["km/h"] = "км/год",
    ["kg/s"] = "кг/с", ["lbs/s"] = "фунт/с", ["bu/min"] = "буш/хв", ["bu/h"] = "буш/год",
    ["bu/ac"] = "буш/акр", ["ac/h"] = "акр/год", ["t"] = "т", ["ha"] = "га",
    ["ac"] = "акр", ["bu"] = "буш", ["kL"] = "кЛ", ["L"] = "л",
    ["h"] = "год", ["min"] = "хв", ["HP"] = "к.с.",
}
local LOCALIZED_UNITS_RU = {
    ["t/ha"] = "т/га", ["t/h"] = "т/ч", ["ha/h"] = "га/ч", ["km/h"] = "км/ч",
    ["kg/s"] = "кг/с", ["lbs/s"] = "фунт/с", ["bu/min"] = "буш/мин", ["bu/h"] = "буш/ч",
    ["bu/ac"] = "буш/акр", ["ac/h"] = "акр/ч", ["t"] = "т", ["ha"] = "га",
    ["ac"] = "акр", ["bu"] = "буш", ["kL"] = "кЛ", ["L"] = "л",
    ["h"] = "ч", ["min"] = "мин", ["HP"] = "л.с.",
}

function RHM_UnitConverter.getLocalizedUnit(unitKey)
    if not unitKey or unitKey == "" then return "" end
    local lang = g_languageShort or (g_i18n and g_i18n.languageShort) or "en"
    if lang == "uk" then
        local loc = LOCALIZED_UNITS_UK[unitKey]
        if loc then return loc end
    elseif lang == "ru" then
        local loc = LOCALIZED_UNITS_RU[unitKey]
        if loc then return loc end
    end
    if unitKey == "t/h" and g_i18n and g_i18n:hasText("rhm_unit_t_per_hour") then
        return g_i18n:getText("rhm_unit_t_per_hour")
    elseif unitKey == "ha/h" and g_i18n and g_i18n:hasText("rhm_unit_ha_per_hour") then
        return g_i18n:getText("rhm_unit_ha_per_hour")
    end
    return unitKey
end

function RHM_UnitConverter.formatMoneySigned(val)
    local v = tonumber(val) or 0
    if g_i18n and g_i18n.formatMoney then
        if v >= 0 then
            return "+" .. g_i18n:formatMoney(v, nil, true, true)
        end
        return "-" .. g_i18n:formatMoney(math.abs(v), nil, true, true)
    end
    return string.format("%s$%.0f", (v >= 0 and "+" or "-"), math.abs(v))
end

function RHM_UnitConverter.formatDurationStr(totalSecs)
    local s = math.floor(math.max(0, tonumber(totalSecs) or 0))
    local hrs = math.floor(s / 3600)
    local mins = math.floor((s % 3600) / 60)
    local secs = math.floor(s % 60)
    if hrs > 0 then
        return string.format("%02d:%02d:%02d", hrs, mins, secs)
    end
    return string.format("%02d:%02d", mins, secs)
end
