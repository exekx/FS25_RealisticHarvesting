-- EN: Static database of optimal combine settings and crop profiles.
--     Stores parameter templates (fan, rotor, sieves, feeder) for every supported crop type,
--     maps FS25 FillType enums to internal crop names, and defines which parameters are
--     active for each machine type (grain, forage, root, cotton).
-- UA: Статична база даних оптимальних налаштувань комбайна та профілів культур.
--     Зберігає шаблони параметрів (вентилятор, ротор, решета, подача) для кожного типу культури,
--     відображає FillType enum FS25 на внутрішні назви культур, і визначає які параметри активні
--     для кожного типу машини (зернова, форажна, коренеплоди, бавовна).
RHM_CombineSettingsDatabase = {}

-- EN: Fully dynamic physics-based settings generator.
--     Static hardcoded templates have been replaced by the ASABE / FS25 physical calculation engine
--     in RHM_CombineSettingsDatabase:calculatePhysicalOptimalSettings(cropName, context).
-- UA: Повністю динамічний фізичний генератор налаштувань.
--     Статичні захардкоджені шаблони замінено фізичним розрахунковим модулем
--     в RHM_CombineSettingsDatabase:calculatePhysicalOptimalSettings(cropName, context).
-- EN: Active parameters per machine type. Defines which parameter sliders appear in the calibration GUI.
-- UA: Активні параметри для кожного типу машини. Визначає які повзунки параметрів відображаються в GUI калібрування.

---Active parameters per machine type (defines which sliders appear in GUI)
RHM_CombineSettingsDatabase.machineParams = {
    grain   = { "fan", "rotor", "upperSieve", "lowerSieve", "feeder" },
    forage  = { "fan", "rotor", "feeder" },
    root    = { "fan", "rotor", "feeder" },
    cotton  = { "fan", "rotor", "feeder" },
    grape   = { "rotor", "feeder", "fan" },
    olive   = { "rotor", "feeder", "fan" },
}

---L10n key overrides for parameter labels per machine type
---Falls back to generic "rhm_ui_<param>" if no override defined
RHM_CombineSettingsDatabase.machineParamLabels = {
    grain = {
        fan        = "rhm_ui_fan_speed",
        rotor      = "rhm_ui_rotor_speed",
        upperSieve = "rhm_ui_upper_sieve",
        lowerSieve = "rhm_ui_lower_sieve",
        feeder     = "rhm_ui_feeder_speed",
    },
    forage = {
        fan    = "rhm_ui_forage_fan",
        rotor  = "rhm_ui_forage_drum",
        feeder = "rhm_ui_forage_feeder",
    },
    root = {
        fan    = "rhm_ui_fan_speed",
        rotor  = "rhm_ui_root_roller",
        feeder = "rhm_ui_root_feeder",
    },
    cotton = {
        fan    = "rhm_ui_fan_speed",
        rotor  = "rhm_ui_picker_speed",  -- Picker/spindle
        feeder = "rhm_ui_cotton_doffer", -- Doffer drums
    },
    grape = {
        rotor  = "rhm_ui_grape_shaker",   -- Shaker rods / Струшувачі
        feeder = "rhm_ui_grape_conveyor", -- Bucket conveyor / Конвеєр
        fan    = "rhm_ui_grape_fan",      -- Extractor fans / Очисні вентилятори
    },
    olive = {
        rotor  = "rhm_ui_olive_shaker",   -- Shaker beaters / Бітери струшування
        feeder = "rhm_ui_grape_conveyor", -- Bucket conveyor / Конвеєр
        fan    = "rhm_ui_grape_fan",      -- Extractor fans / Очисні вентилятори
    },
}

-- EN: Returns the ordered list of parameter names active for the given machine type.
--     Used to determine which sliders to display and which RHM_CombineMemory keys to initialize.
-- UA: Повертає впорядкований список назв параметрів активних для заданого типу машини.
--     Використовується для визначення яких повзунки відображати та які ключі RHM_CombineMemory ініціалізувати.
function RHM_CombineSettingsDatabase:getParamsForMachineType(machineType)
    return self.machineParams[machineType] or self.machineParams.grain
end

-- EN: Returns the localization key for a parameter label based on machine type.
--     Falls back to generic "rhm_ui_<param>" if no specific override is defined.
-- UA: Повертає ключ локалізації для підпису параметру залежно від типу машини.
--     Повертається до загального "rhm_ui_<param>" якщо немає специфічного перевизначення.
function RHM_CombineSettingsDatabase:getParamLabel(machineType, paramName)
    local labels = self.machineParamLabels[machineType]
    if labels and labels[paramName] then
        return labels[paramName]
    end
    return "rhm_ui_" .. paramName
end

-- EN: Guard wrapper for FillType values — returns nil if the fill type is missing (DLC/mod not loaded).
-- UA: Захисна обгортка для значень FillType — повертає nil якщо тип врожаю відсутній (DLC/мод не завантажений).
local function safeFillType(ft)
    return (ft ~= nil and ft ~= 0) and ft or nil
end

-- EN: Canonical internal crop keys mapping table. Maps synonyms, aliases, and custom map variants to standard keys.
-- UA: Таблиця канонічних внутрішніх назв культур. Зводить синоніми та альтернативні назви до єдиного ключа.
RHM_CombineSettingsDatabase.canonicalCropNames = {
    ["PEAS"]            = "PEA",
    ["PEA"]             = "PEA",
    ["CORN"]            = "MAIZE",
    ["MAIZE"]           = "MAIZE",
    ["BEAN"]            = "BEANS",
    ["BEANS"]           = "BEANS",
    ["OATS"]            = "OAT",
    ["OAT"]             = "OAT",
    ["FLAX"]            = "LINSEED",
    ["LINSEED"]         = "LINSEED",
    ["LUCERNE"]         = "ALFALFA",
    ["ALFALFA"]         = "ALFALFA",
    ["LUCERNE_WINDROW"] = "ALFALFA_WINDROW",
    ["ALFALFA_WINDROW"] = "ALFALFA_WINDROW",
    ["DRYALFALFA"]      = "ALFALFA_WINDROW",
    ["DRYALFALFA_WINDROW"] = "ALFALFA_WINDROW",
    ["BUCKWHEAT_CUT"]   = "BUCKWHEAT",
    ["RYE_CUT"]         = "RYE",
    ["PEAS_CUT"]        = "PEA",
    ["FLAX_CUT"]        = "LINSEED",
    ["HAY"]             = "DRYGRASS",
    ["HAY_WINDROW"]     = "DRYGRASS_WINDROW",
    ["RICELONGGRAIN"]   = "RICE_LONG_GRAIN",
    ["RICE_LONGGRAIN"]  = "RICE_LONG_GRAIN",
    ["ONION_DIRTY"]     = "ONION",
    ["FABABEAN"]        = "BEANS",
    ["FIELD_BEAN"]      = "BEANS",
    ["STRAW"]           = "STRAW_WINDROW",
    ["GRAPES"]          = "GRAPE",
    ["OLIVES"]          = "OLIVE",
    ["WHITEGRAPE"]      = "GRAPE",
    ["REDGRAPE"]        = "GRAPE",
    ["CANE"]            = "SUGARCANE",
    ["SUGARCANE"]       = "SUGARCANE",
    ["POPLAR"]          = "POPLAR",
    ["WOODCHIPS"]       = "POPLAR",
    ["RED_BEET"]        = "BEETROOT",
    ["REDBEET"]         = "BEETROOT",
    ["GREEN_BEAN"]      = "GREENBEAN",
    ["GREENBEANS"]      = "GREENBEAN",
}

---EN: Returns the canonical internal crop name for any given alias or variation.
---UA: Повертає канонічну внутрішню назву культури для будь-якого аліаса або варіації.
function RHM_CombineSettingsDatabase:getCanonicalCropName(cropName)
    if not cropName then return nil end
    local rawUpper = tostring(cropName):upper()
    return self.canonicalCropNames[rawUpper] or (self.cropAliases and self.cropAliases[rawUpper]) or rawUpper
end

-- EN: Crop synonyms/aliases table. Allows bidirectional matching between common naming conventions
--     (e.g. FLAX <-> LINSEED, MAIZE <-> CORN, LUCERNE <-> ALFALFA).
-- UA: Таблиця синонімів/аліасів культур. Дозволяє двостороннє зіставлення між загальними назвами
--     (напр. FLAX <-> LINSEED, MAIZE <-> CORN, LUCERNE <-> ALFALFA).
RHM_CombineSettingsDatabase.cropAliases = {
    ["FLAX"]            = "LINSEED",
    ["LINSEED"]         = "FLAX",
    ["MAIZE"]           = "CORN",
    ["CORN"]            = "MAIZE",
    ["LUCERNE"]         = "ALFALFA",
    ["ALFALFA"]         = "LUCERNE",
    ["OATS"]            = "OAT",
    ["OAT"]             = "OATS",
    ["HAY"]             = "DRYGRASS",
    ["RICELONGGRAIN"]   = "RICE_LONG_GRAIN",
    ["RICE_LONGGRAIN"]  = "RICE_LONG_GRAIN",
    ["ONION_DIRTY"]     = "ONION",
    ["BEANS"]           = "BEAN",
    ["BEAN"]            = "BEANS",
    ["FABABEAN"]        = "BEANS",
    ["FIELD_BEAN"]      = "BEANS",
    ["PEAS"]            = "PEA",
    ["PEA"]             = "PEAS",
    ["CANE"]            = "SUGARCANE",
    ["SUGARCANE"]       = "CANE",
    ["POPLAR"]          = "WOODCHIPS",
    ["WOODCHIPS"]       = "POPLAR",
    ["RED_BEET"]        = "BEETROOT",
    ["REDBEET"]         = "BEETROOT",
    ["GREEN_BEAN"]      = "GREENBEAN",
    ["GREENBEANS"]      = "GREENBEAN",
}

RHM_CombineSettingsDatabase.crops = {
    -- Зернові
    ["WHEAT"]   = { machineType = "grain", group = "grain",   fillType = safeFillType(FillType.WHEAT) },
    ["BARLEY"]  = { machineType = "grain", group = "grain",   fillType = safeFillType(FillType.BARLEY) },
    ["OAT"]     = { machineType = "grain", group = "grain",   fillType = safeFillType(FillType.OAT) },
    ["SORGHUM"] = { machineType = "grain", group = "grain",   fillType = safeFillType(FillType.SORGHUM) },

    -- Рис
    ["RICE"]            = { machineType = "grain", group = "rice", fillType = safeFillType(FillType.RICE) },
    ["RICE_LONG_GRAIN"] = { machineType = "grain", group = "rice", fillType = safeFillType(FillType.RICELONGGRAIN or FillType.RICE_LONG_GRAIN) },

    -- Олійні
    ["CANOLA"]    = { machineType = "grain", group = "oilseed", fillType = safeFillType(FillType.CANOLA) },
    ["SUNFLOWER"] = { machineType = "grain", group = "oilseed", fillType = safeFillType(FillType.SUNFLOWER) },

    -- Кукурудза
    ["CORN"]  = { machineType = "grain", group = "corn", fillType = safeFillType(FillType.MAIZE) },
    ["MAIZE"] = { machineType = "grain", group = "corn", fillType = safeFillType(FillType.MAIZE) },

    -- Бобові
    ["SOYBEAN"]  = { machineType = "grain", group = "legume", fillType = safeFillType(FillType.SOYBEAN) },
    ["PEA"]      = { machineType = "grain", group = "legume", fillType = safeFillType(FillType.PEA) },
    ["PEAS"]     = { machineType = "grain", group = "legume", fillType = safeFillType(FillType.PEA) },
    ["LENTIL"]   = { machineType = "grain", group = "legume", fillType = safeFillType(FillType.LENTIL) },
    ["CHICKPEA"] = { machineType = "grain", group = "legume", fillType = safeFillType(FillType.CHICKPEA) },
    ["BEANS"]    = { machineType = "grain", group = "legume", fillType = safeFillType(FillType and (FillType.BEANS or FillType.BEAN)) },
    ["BEAN"]     = { machineType = "grain", group = "legume", fillType = safeFillType(FillType and (FillType.BEAN or FillType.BEANS)) },

    -- Додаткові зернові (Mod crops)
    ["RYE"]       = { machineType = "grain", group = "grain", fillType = nil },
    ["SPELT"]     = { machineType = "grain", group = "grain", fillType = nil },
    ["TRITICALE"] = { machineType = "grain", group = "grain", fillType = nil },
    ["OATS"]      = { machineType = "grain", group = "grain", fillType = nil },
    ["MILLET"]    = { machineType = "grain", group = "grain", fillType = nil },
    ["BUCKWHEAT"] = { machineType = "grain", group = "grain", fillType = nil },

    -- Додаткові олійні (Mod crops)
    ["LINSEED"]   = { machineType = "grain", group = "oilseed", fillType = nil },
    ["FLAX"]      = { machineType = "grain", group = "oilseed", fillType = nil },
    ["MUSTARD"]   = { machineType = "grain", group = "oilseed", fillType = nil },
    ["SAFFLOWER"] = { machineType = "grain", group = "oilseed", fillType = nil },
    ["POPPY"]     = { machineType = "grain", group = "oilseed", fillType = nil },

    -- Трави
    ["GRASS_SEED"] = { machineType = "grain", group = "grain", fillType = nil },
    ["CLOVER"]     = { machineType = "grain", group = "grain", fillType = nil },

    -- Волокнисті (Mod crops)
    ["HEMP"] = { machineType = "grain", group = "oilseed", fillType = nil },

    -- Root & Veg (machineType = "root")
    ["POTATO"]    = { machineType = "root", group = "root",      fillType = safeFillType(FillType.POTATO) },
    ["SUGARBEET"] = { machineType = "root", group = "root",      fillType = safeFillType(FillType.SUGARBEET) },
    ["BEETROOT"]  = { machineType = "root", group = "root",      fillType = safeFillType(FillType.BEETROOT) },
    ["CARROT"]    = { machineType = "root", group = "root",      fillType = safeFillType(FillType.CARROT) },
    ["PARSNIP"]   = { machineType = "root", group = "root",      fillType = safeFillType(FillType.PARSNIP) },
    ["ONION"]     = { machineType = "root", group = "root",      fillType = safeFillType(FillType.ONION) },
    ["SPINACH"]   = { machineType = "root", group = "vegetable", fillType = safeFillType(FillType.SPINACH) },
    ["GREENBEAN"] = { machineType = "root", group = "vegetable", fillType = safeFillType(FillType.GREENBEAN) },

    -- Форажні (для кормозбирального комбайна) (machineType = "forage")
    ["GRASS"]            = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.GRASS) },
    ["DRYGRASS"]         = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.DRYGRASS) },
    ["GRASS_WINDROW"]    = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.GRASS_WINDROW) },
    ["DRYGRASS_WINDROW"] = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.DRYGRASS_WINDROW) },
    ["STRAW_WINDROW"]    = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.STRAW) },
    ["ALFALFA"]          = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.ALFALFA) },
    ["LUCERNE"]          = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.ALFALFA) },
    ["ALFALFA_WINDROW"]  = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.ALFALFA_WINDROW) },
    ["LUCERNE_WINDROW"]  = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.ALFALFA_WINDROW) },
    ["CLOVER_WINDROW"]   = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.CLOVER_WINDROW) },
    ["MAIZE_FORAGE"]     = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.MAIZE) },
    ["POPLAR"]           = { machineType = "forage", group = "forage", fillType = safeFillType(FillType.WOODCHIPS) },

    -- Бавовник (machineType = "cotton")
    ["COTTON"] = { machineType = "cotton", group = "cotton", fillType = safeFillType(FillType.COTTON) },

    -- Цукрова тростина (machineType = "root")
    ["SUGARCANE"] = { machineType = "root", group = "root", fillType = safeFillType(FillType.SUGARCANE) },

    -- Виноград та Оливки (machineType = "grape" / "olive")
    ["GRAPE"]  = { machineType = "grape", group = "grape", fillType = safeFillType(FillType.GRAPE) },
    ["OLIVE"]  = { machineType = "olive", group = "olive", fillType = safeFillType(FillType.OLIVE) },
}

-- Ensure alias crop keys directly point to the same table reference to avoid divergent state
RHM_CombineSettingsDatabase.crops["PEAS"] = RHM_CombineSettingsDatabase.crops["PEA"]
RHM_CombineSettingsDatabase.crops["CORN"] = RHM_CombineSettingsDatabase.crops["MAIZE"]
RHM_CombineSettingsDatabase.crops["BEAN"] = RHM_CombineSettingsDatabase.crops["BEANS"]
RHM_CombineSettingsDatabase.crops["OATS"] = RHM_CombineSettingsDatabase.crops["OAT"]
RHM_CombineSettingsDatabase.crops["FLAX"] = RHM_CombineSettingsDatabase.crops["LINSEED"]
RHM_CombineSettingsDatabase.crops["LUCERNE"] = RHM_CombineSettingsDatabase.crops["ALFALFA"]
RHM_CombineSettingsDatabase.crops["LUCERNE_WINDROW"] = RHM_CombineSettingsDatabase.crops["ALFALFA_WINDROW"]
RHM_CombineSettingsDatabase.crops["GRAPES"] = RHM_CombineSettingsDatabase.crops["GRAPE"]
RHM_CombineSettingsDatabase.crops["OLIVES"] = RHM_CombineSettingsDatabase.crops["OLIVE"]
RHM_CombineSettingsDatabase.crops["WHITEGRAPE"] = RHM_CombineSettingsDatabase.crops["GRAPE"]
RHM_CombineSettingsDatabase.crops["REDGRAPE"] = RHM_CombineSettingsDatabase.crops["GRAPE"]
RHM_CombineSettingsDatabase.crops["CANE"] = RHM_CombineSettingsDatabase.crops["SUGARCANE"]
RHM_CombineSettingsDatabase.crops["WOODCHIPS"] = RHM_CombineSettingsDatabase.crops["POPLAR"]

---EN: Dynamically derives physical optimal settings for any crop (vanilla or modded) using FS25 properties & ASABE standards.
---UA: Динамічно розраховує фізичні оптимальні налаштування для будь-якої культури за властивостями FS25 та стандартами ASABE.
function RHM_CombineSettingsDatabase:calculatePhysicalOptimalSettings(cropName, context)
    cropName = self:getCanonicalCropName(cropName) or cropName
    context = context or {}
    local machineType = context.machineType
    if not machineType and self.crops[cropName] and self.crops[cropName].machineType then
        machineType = self.crops[cropName].machineType
    end
    machineType = machineType or "grain"

    -- 1. Query GIANTS managers for physical characteristics
    local fillTypeDesc = nil
    if context.fillType and g_fillTypeManager and g_fillTypeManager.getFillTypeByIndex then
        fillTypeDesc = g_fillTypeManager:getFillTypeByIndex(context.fillType)
    elseif g_fillTypeManager and g_fillTypeManager.getFillTypeByName then
        fillTypeDesc = g_fillTypeManager:getFillTypeByName(cropName)
    end

    local fruitTypeDesc = nil
    if context.fruitType and g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex then
        fruitTypeDesc = g_fruitTypeManager:getFruitTypeByIndex(context.fruitType)
    elseif g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByName then
        fruitTypeDesc = g_fruitTypeManager:getFruitTypeByName(cropName)
    end

    -- 2. Bulk Density (kg/L)
    local densityKgPerL = 0.75
    if RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter then
        densityKgPerL = RHM_UnitConverter.getCropDensityKgPerLiter(fillTypeDesc and fillTypeDesc.index or cropName)
    elseif fillTypeDesc and fillTypeDesc.massPerLiter and fillTypeDesc.massPerLiter > 0 then
        densityKgPerL = fillTypeDesc.massPerLiter * 1000
    else

        local knownDensities = {
            WHEAT = 0.78, BARLEY = 0.68, OAT = 0.50, OATS = 0.50,
            CANOLA = 0.60, SUNFLOWER = 0.35, SAFFLOWER = 0.42,
            CORN = 0.80, MAIZE = 0.80, SOYBEAN = 0.70, SORGHUM = 0.85,
            RICE = 0.79, RICE_LONG_GRAIN = 0.77,
            PEA = 0.72, LENTIL = 0.75, CHICKPEA = 0.75,
            BEANS = 0.76, BEAN = 0.76, FABABEAN = 0.78,
            RYE = 0.72, SPELT = 0.53, TRITICALE = 0.72,
            MILLET = 0.65, BUCKWHEAT = 0.60,
            LINSEED = 0.45, FLAX = 0.45, MUSTARD = 0.45, POPPY = 0.40,
            HEMP = 0.50, GRASS_SEED = 0.28, CLOVER = 0.35,
            POTATO = 0.75, SUGARBEET = 0.70, BEETROOT = 0.52,
            CARROT = 0.64, PARSNIP = 0.58, ONION = 0.60,
            SPINACH = 0.13, GREENBEAN = 0.42, COTTON = 0.23,
            SUGARCANE = 0.18, GRAPE = 0.60, OLIVE = 0.60, POPLAR = 0.40,
        }
        densityKgPerL = knownDensities[cropName] or 0.75
    end

    -- 3. Straw / MOG Presence
    local hasStraw = false
    if fruitTypeDesc and fruitTypeDesc.hasWindrow ~= nil then
        hasStraw = fruitTypeDesc.hasWindrow
    elseif cropName == "WHEAT" or cropName == "BARLEY" or cropName == "OAT" or cropName == "OATS"
        or cropName == "RYE" or cropName == "SPELT" or cropName == "TRITICALE"
        or cropName == "RICE" or cropName == "RICE_LONG_GRAIN"
        or cropName == "BEANS" or cropName == "BEAN" or cropName == "FABABEAN" then
        hasStraw = true
    end

    local template = {}

    if machineType == "forage" then
        local isPickup = context.isPickup or false
        if cropName:find("WINDROW") or cropName:find("PICKUP") or cropName == "STRAW" or cropName == "HAY" then
            isPickup = true
        end

        if cropName:find("CORN") or cropName:find("MAIZE") or cropName:find("SILAGE") or cropName:find("CHAFF") or cropName:find("GPS") then
            -- Corn silage: high-speed accelerator blower (75%), fast chopping drum (80%), high intake feedrolls (70%)
            template = {
                fan    = {optimal = 75, min = 55, max = 95, tolerance = 8},
                rotor  = {optimal = 80, min = 60, max = 100, tolerance = 8},
                feeder = {optimal = 70, min = 50, max = 90, tolerance = 8},
                moistureLimit = 70,
            }
        elseif isPickup then
            -- Windrow pickup (pre-wilted/dry grass, hay, or straw): moderate drum, swift feeder
            local pickupLim = 42
            if cropName:find("DRYGRASS") or cropName:find("HAY") then
                pickupLim = 22
            elseif cropName:find("STRAW") then
                pickupLim = 20
            end
            template = {
                fan    = {optimal = 55, min = 35, max = 75, tolerance = 8},
                rotor  = {optimal = 60, min = 40, max = 80, tolerance = 8},
                feeder = {optimal = 65, min = 45, max = 85, tolerance = 8},
                moistureLimit = pickupLim,
            }
        elseif cropName:find("POPLAR") or cropName:find("WOOD") then
            -- Poplar woodchips: heavy chipper drum (78%), discharge accelerator blower (78%), feed rolls (50%)
            template = {
                fan    = {optimal = 78, min = 58, max = 98, tolerance = 8},
                rotor  = {optimal = 78, min = 58, max = 98, tolerance = 8},
                feeder = {optimal = 50, min = 30, max = 70,  tolerance = 8},
                moistureLimit = 54,
            }
        elseif cropName:find("ALFALFA") or cropName:find("LUCERNE") then
            -- Direct-cut lucerne/alfalfa
            template = {
                fan    = {optimal = 65, min = 45, max = 85, tolerance = 8},
                rotor  = {optimal = 65, min = 45, max = 85, tolerance = 8},
                feeder = {optimal = 55, min = 35, max = 75, tolerance = 8},
                moistureLimit = 74,
            }
        else
            -- Direct-cut standing grass/clover: juicy long stems, high cut resistance
            template = {
                fan    = {optimal = 65, min = 45, max = 85, tolerance = 8},
                rotor  = {optimal = 65, min = 45, max = 85, tolerance = 8},
                feeder = {optimal = 55, min = 35, max = 75, tolerance = 8},
                moistureLimit = 76,
            }
        end

    elseif machineType == "root" then
        if cropName:find("SUGARCANE") or cropName:find("CANE") then
            -- Sugar cane: primary extractor fan (80%), billet chopper drums (70%), elevator conveyor (65%)
            template = {
                fan    = {optimal = 80, min = 60, max = 100, tolerance = 8},
                rotor  = {optimal = 70, min = 50, max = 90,  tolerance = 8},
                feeder = {optimal = 65, min = 45, max = 85,  tolerance = 8},
                moistureLimit = 24,
            }
        elseif cropName:find("SPINACH") or cropName:find("LEAF") or cropName:find("HERB") then
            template = {
                fan    = {optimal = 20, min = 5,  max = 40, tolerance = 5},
                rotor  = {optimal = 25, min = 10, max = 45, tolerance = 5},
                feeder = {optimal = 60, min = 40, max = 80, tolerance = 8},
                moistureLimit = 19,
            }
        elseif cropName:find("ONION") or cropName:find("GARLIC") then
            template = {
                fan    = {optimal = 75, min = 55, max = 95, tolerance = 8},
                rotor  = {optimal = 45, min = 25, max = 65, tolerance = 8},
                feeder = {optimal = 55, min = 35, max = 75, tolerance = 8},
                moistureLimit = 18.5,
            }
        elseif cropName:find("POTATO") then
            template = {
                fan    = {optimal = 35, min = 15, max = 55, tolerance = 8},
                rotor  = {optimal = 40, min = 20, max = 60, tolerance = 8},
                feeder = {optimal = 70, min = 50, max = 90, tolerance = 8},
                moistureLimit = 20,
            }
        elseif cropName:find("SUGARBEET") or cropName:find("BEETROOT") then
            template = {
                fan    = {optimal = 40, min = 20, max = 60, tolerance = 8},
                rotor  = {optimal = 55, min = 35, max = 75, tolerance = 8},
                feeder = {optimal = 65, min = 45, max = 85, tolerance = 8},
                moistureLimit = 22,
            }
        elseif cropName:find("GREENBEAN") or cropName:find("PEA") then
            template = {
                fan    = {optimal = 45, min = 25, max = 65, tolerance = 8},
                rotor  = {optimal = 35, min = 15, max = 55, tolerance = 8},
                feeder = {optimal = 65, min = 45, max = 85, tolerance = 8},
                moistureLimit = 18.5,
            }
        else
            -- General Root / Carrot / Parsnip
            template = {
                fan    = {optimal = 38, min = 20, max = 58, tolerance = 8},
                rotor  = {optimal = 45, min = 25, max = 65, tolerance = 8},
                feeder = {optimal = 68, min = 48, max = 88, tolerance = 8},
                moistureLimit = 20,
            }
        end

    elseif machineType == "cotton" then
        template = {
            fan    = {optimal = 80, min = 60, max = 100, tolerance = 10},
            rotor  = {optimal = 70, min = 50, max = 90, tolerance = 10},
            feeder = {optimal = 60, min = 40, max = 80, tolerance = 10},
            moistureLimit = 10,
        }

    elseif machineType == "grape" then
        template = {
            fan    = {optimal = 60, min = 40, max = 80, tolerance = 8},
            rotor  = {optimal = 55, min = 35, max = 75, tolerance = 8},
            feeder = {optimal = 65, min = 45, max = 85, tolerance = 8},
            moistureLimit = 19,
        }

    elseif machineType == "olive" then
        template = {
            fan    = {optimal = 65, min = 45, max = 85, tolerance = 8},
            rotor  = {optimal = 60, min = 40, max = 80, tolerance = 8},
            feeder = {optimal = 60, min = 40, max = 80, tolerance = 8},
            moistureLimit = 19,
        }

    else
        -- GRAIN COMBINE HARVESTER (Aerodynamic & Threshing Physics Engine)
        -- A. Fan Speed: Aerodynamic terminal velocity directly related to bulk density
        local fanOpt = math.floor(math.max(15, math.min(90, 15 + (densityKgPerL * 75) + 0.5)))

        -- Specific aerodynamic corrections for seed geometry, chaff drag & grain density:
        if cropName == "CANOLA" then
            fanOpt = 44 -- ~700 RPM (gentle airflow to prevent loss of light seeds)
        elseif cropName == "MUSTARD" or cropName == "LINSEED" or cropName == "FLAX" then
            fanOpt = 56 -- ~800 RPM
        elseif cropName == "POPPY" then
            fanOpt = 17 -- ~450 RPM (ultra-light seeds)
        elseif cropName == "GRASS_SEED" or cropName == "CLOVER" then
            fanOpt = 17 -- ~450 RPM (minimal airflow)
        elseif cropName == "OAT" or cropName == "OATS" then
            fanOpt = 50 -- ~750 RPM (light hulls)
        elseif cropName == "SUNFLOWER" or cropName == "SAFFLOWER" then
            fanOpt = 50 -- ~750 RPM
        elseif cropName == "WHEAT" or cropName == "RYE" or cropName == "TRITICALE" or cropName == "SPELT" then
            fanOpt = 72 -- ~950 RPM (standard cereal separation)
        elseif cropName == "BARLEY" then
            fanOpt = 78 -- ~1000 RPM (strong airflow for chaff & awn separation)
        elseif cropName == "SORGHUM" then
            fanOpt = 76 -- ~980 RPM (dense seedhead, headroom for wet/dew shifts)
        elseif cropName == "RICE" or cropName == "RICE_LONG_GRAIN" then
            fanOpt = 83 -- ~1050 RPM
        elseif cropName == "SOYBEAN" then
            fanOpt = 75 -- ~980 RPM (heavy beans)
        elseif cropName == "CORN" or cropName == "MAIZE" then
            fanOpt = 72 -- ~950 RPM (heavy kernels + cob trash ejection)
        elseif cropName == "PEA" or cropName == "PEAS" or cropName == "LENTIL" or cropName == "CHICKPEA"
            or cropName == "BEANS" or cropName == "BEAN" or cropName == "FABABEAN" then
            fanOpt = 78 -- ~1000 RPM (heavy pulses)
        elseif cropName == "BUCKWHEAT" then
            fanOpt = 50 -- ~750 RPM
        elseif cropName == "HEMP" then
            fanOpt = 61 -- ~850 RPM
        end

        -- B. Rotor & Concave: Based on straw volume, seed brittleness, and ear architecture
        local rotorOpt = 55
        local concaveOpt = 35
        local feederOpt = 20
        local upperOpt = 47
        local lowerOpt = 28
        local moistLimit = 14

        if cropName == "BARLEY" then
            -- Tough awns: high drum speed (800 RPM / 67%) to de-awn, concave 12 mm (24%), sieves 14/8 mm
            rotorOpt = 67; concaveOpt = 24; upperOpt = 47; lowerOpt = 32; feederOpt = 24; moistLimit = 14.5
        elseif cropName == "WHEAT" or cropName == "RYE" or cropName == "TRITICALE" or cropName == "SPELT" then
            -- Standard cereal grain: rotor 800 RPM (67%), concave 10 mm (20%), sieves 14/7 mm
            rotorOpt = 67; concaveOpt = 20; upperOpt = 47; lowerOpt = 28; feederOpt = 20; moistLimit = 14.5
        elseif cropName == "MILLET" then
            rotorOpt = 67; concaveOpt = 20; upperOpt = 47; lowerOpt = 28; feederOpt = 20; moistLimit = 14.0
        elseif cropName == "OAT" or cropName == "OATS" then
            -- Loose hulls: gentle rotor 700 RPM (55%), concave 15 mm (30%), sieves 15/7 mm
            rotorOpt = 55; concaveOpt = 30; upperOpt = 50; lowerOpt = 28; feederOpt = 30; moistLimit = 14.5
        elseif cropName == "CANOLA" then
            -- Fragile pods: gentle rotor 500 RPM (33%), concave 20 mm (40%), narrow sieves 9/4 mm
            rotorOpt = 33; concaveOpt = 40; upperOpt = 30; lowerOpt = 16; feederOpt = 40; moistLimit = 9.5
        elseif cropName == "MUSTARD" or cropName == "LINSEED" or cropName == "FLAX" then
            -- Tough fibrous flax/mustard straw: high drum 850 RPM (72%), tight concave 11 mm (22%), sieves 9/4 mm
            rotorOpt = 72; concaveOpt = 22; upperOpt = 30; lowerOpt = 16; feederOpt = 22; moistLimit = 9.5
        elseif cropName == "POPPY" then
            -- Fragile heads, ultra-fine seeds: low drum 450 RPM (28%), sieves 7/3 mm
            rotorOpt = 28; concaveOpt = 35; upperOpt = 23; lowerOpt = 12; feederOpt = 35; moistLimit = 9.5
        elseif cropName == "CORN" or cropName == "MAIZE" then
            -- Big cobs, cracking prevention: ultra-low drum 330 RPM (14%), wide concave 30 mm (60%), large sieves 20/12 mm (67/48)
            rotorOpt = 14; concaveOpt = 60; upperOpt = 67; lowerOpt = 48; feederOpt = 60; moistLimit = 22.0
        elseif cropName == "SUNFLOWER" then
            -- Fragile hulls: low drum 350 RPM (17%), wide concave 34 mm (68%), sieves 18/10 mm (60/40)
            rotorOpt = 17; concaveOpt = 68; upperOpt = 60; lowerOpt = 40; feederOpt = 68; moistLimit = 10.5
        elseif cropName == "SAFFLOWER" then
            rotorOpt = 17; concaveOpt = 68; upperOpt = 60; lowerOpt = 40; feederOpt = 68; moistLimit = 10.0
        elseif cropName == "SOYBEAN" then
            -- Brittle embryo: gentle rotor 560 RPM (40%), medium concave 18 mm (36%), sieves 16/9 mm (53/36)
            rotorOpt = 40; concaveOpt = 36; upperOpt = 53; lowerOpt = 36; feederOpt = 36; moistLimit = 13.5
        elseif cropName == "PEA" or cropName == "PEAS"
            or cropName == "BEANS" or cropName == "BEAN" or cropName == "FABABEAN" then
            -- Large pulses: slow drum 430 RPM (26%), wide concave 22 mm (45%), sieves 18/9 mm (60/36)
            rotorOpt = 26; concaveOpt = 45; upperOpt = 60; lowerOpt = 36; feederOpt = 45; moistLimit = 14.5
        elseif cropName == "LENTIL" or cropName == "CHICKPEA" then
            rotorOpt = 26; concaveOpt = 45; upperOpt = 60; lowerOpt = 36; feederOpt = 45; moistLimit = 14.0
        elseif cropName == "SORGHUM" then
            -- Dense head: rotor 600 RPM (44%), concave 18 mm (36%), sieves 15/7.5 mm (50/30)
            rotorOpt = 44; concaveOpt = 36; upperOpt = 50; lowerOpt = 30; feederOpt = 36; moistLimit = 14.5
        elseif cropName == "RICE" or cropName == "RICE_LONG_GRAIN" then
            -- Tough abrasive rice straw: rotor 720 RPM (58%), concave 15 mm (30%), sieves 16/7 mm (53/28)
            rotorOpt = 58; concaveOpt = 30; upperOpt = 53; lowerOpt = 28; feederOpt = 30; moistLimit = 19.5
        elseif cropName == "GRASS_SEED" or cropName == "CLOVER" then
            -- Rubbing tiny heads: high rotor 800 RPM (67%), tight concave 10 mm (20%), sieves 7/3 mm (23/12)
            rotorOpt = 67; concaveOpt = 20; upperOpt = 23; lowerOpt = 12; feederOpt = 20; moistLimit = 12.0
        elseif cropName == "BUCKWHEAT" then
            -- Fragile hulls: gentle rotor 550 RPM (39%), concave 18 mm (36%), sieves 12/6 mm (40/24)
            rotorOpt = 39; concaveOpt = 36; upperOpt = 40; lowerOpt = 24; feederOpt = 36; moistLimit = 14.5
        elseif cropName == "HEMP" then
            -- Tough fiber: rotor 650 RPM (50%), concave 18 mm (36%), sieves 14/7 mm (47/28)
            rotorOpt = 50; concaveOpt = 36; upperOpt = 47; lowerOpt = 28; feederOpt = 36; moistLimit = 11.0
        else
            -- Dynamic calculation for unlisted custom mod crop
            if hasStraw then
                rotorOpt = 67; concaveOpt = 20; upperOpt = 47; lowerOpt = 28; feederOpt = 20; moistLimit = 14.5
            elseif densityKgPerL < 0.50 then
                rotorOpt = 33; concaveOpt = 40; upperOpt = 30; lowerOpt = 16; feederOpt = 40; moistLimit = 10.0
            elseif densityKgPerL >= 0.70 then
                rotorOpt = 20; concaveOpt = 60; upperOpt = 65; lowerOpt = 45; feederOpt = 60; moistLimit = 14.5
            else
                rotorOpt = 45; concaveOpt = 35; upperOpt = 45; lowerOpt = 28; feederOpt = 35; moistLimit = 14.5
            end
        end

        template = {
            fan        = {optimal = fanOpt, min = math.max(10, fanOpt - 20), max = math.min(100, fanOpt + 20), tolerance = 6},
            rotor      = {optimal = rotorOpt, min = math.max(10, rotorOpt - 20), max = math.min(100, rotorOpt + 20), tolerance = 6},
            concave    = {optimal = concaveOpt, min = math.max(10, concaveOpt - 20), max = math.min(100, concaveOpt + 20), tolerance = 6},
            upperSieve = {optimal = upperOpt, min = math.max(10, upperOpt - 20), max = math.min(100, upperOpt + 20), tolerance = 5},
            lowerSieve = {optimal = lowerOpt, min = math.max(5, lowerOpt - 15), max = math.min(100, lowerOpt + 20), tolerance = 5},
            feeder     = {optimal = feederOpt, min = math.max(10, feederOpt - 20), max = math.min(100, feederOpt + 20), tolerance = 6},
            moistureLimit = moistLimit,
        }
    end

    return template
end

---EN: Applies live environmental offsets (time of day, dew, weather, moisture, yield) to optimal settings pins.
---UA: Застосовує живі поправки навколишнього середовища (час доби, роса, погода, вологість, врожайність) до оптимальних налаштувань.
function RHM_CombineSettingsDatabase:applyEnvironmentalOffsets(baseTemplate, context, cropName)
    if not baseTemplate then return baseTemplate end
    context = context or {}

    local machineType = context.machineType or "grain"

    -- EN: Safely extract or resolve environmental factors
    -- UA: Безпечно витягуємо або визначаємо фактори навколишнього середовища
    local dayTimeHours = context.dayTime
    local isRaining = context.isRaining
    if (dayTimeHours == nil or isRaining == nil) and RHM_MoistureAdapter and RHM_MoistureAdapter.getEnvironmentContext then
        local envH, envR = RHM_MoistureAdapter.getEnvironmentContext()
        dayTimeHours = dayTimeHours or envH
        if isRaining == nil then isRaining = envR end
    end
    dayTimeHours = dayTimeHours or 12.0
    isRaining = isRaining or false

    local moisture = context.moisture or 0
    local yield = context.yield or 0
    local isMoistureEnabled = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false)
    local strawWetnessRatio = isMoistureEnabled and context.strawWetnessRatio or nil
    local moistureMode = isMoistureEnabled and (context.moistureMode or "") or ""
    local soilMoisturePct = isMoistureEnabled and (context.soilMoisturePct or 0) or 0
    local moistureMinDry = isMoistureEnabled and (context.moistureMinDry or 0) or 0
    local soilFrost = isMoistureEnabled and (context.soilFrost or 0) or 0
    if not isMoistureEnabled then
        moisture = 0
        isRaining = false
    end

    -- EN: High-performance bucketed caching (Rule 7: zero allocations in hot onDraw/onUpdate loops)
    -- UA: Високопродуктивне кешування за бакетами (нуль алокацій таблиць у гарячих циклах)
    local moistEnabledKey = isMoistureEnabled and 1 or 0
    local rainKey = isRaining and 1 or 0
    local weedRatio = context.weedRatio or 0
    local timeBucket = math.floor(dayTimeHours * 30) -- 2 in-game minutes granularity
    local moistBucket = math.floor(moisture * 5)     -- 0.2% moisture granularity
    local limitBucket = math.floor((context.moistureLimit or 0) * 10)
    local minDryBucket = math.floor(moistureMinDry * 10)
    local frostBucket = math.floor(soilFrost * 20)
    local yieldBucket = math.floor(yield * 5)        -- 0.2 t/ha yield granularity
    local weedBucket = math.floor(weedRatio * 10)    -- 10% weed granularity
    local strawBucket = (strawWetnessRatio ~= nil) and math.floor(strawWetnessRatio * 20) or -1
    local soilBucket = math.floor(soilMoisturePct * 5)

    self._envCache = self._envCache or {}
    local cKey = tostring(cropName or "GENERIC") .. "_" .. tostring(machineType)
    local cached = self._envCache[cKey]
    if cached and cached.moistEnabledKey == moistEnabledKey and cached.timeBucket == timeBucket and cached.moistBucket == moistBucket
        and cached.limitBucket == limitBucket and cached.minDryBucket == minDryBucket and cached.frostBucket == frostBucket
        and cached.yieldBucket == yieldBucket
        and cached.rainKey == rainKey and cached.weedBucket == weedBucket
        and cached.strawBucket == strawBucket and cached.soilBucket == soilBucket and cached.moistureMode == moistureMode then
        return cached.template
    end

    -- Deep copy baseTemplate into a new table for cache storage
    local adjusted = {}
    for k, v in pairs(baseTemplate) do
        if type(v) == "table" then
            adjusted[k] = {
                optimal = v.optimal,
                min = v.min,
                max = v.max,
                tolerance = v.tolerance
            }
        else
            adjusted[k] = v
        end
    end

    -- 1. Diurnal cycle curve: smooth continuous harmonic curve cos((t - 3.0) * 2pi / 24)
    -- Peak night dew at 03:00 (+1.0), peak dry midday sun at 15:00 (-1.0), neutral at 09:00 and 21:00 (0.0)
    local diurnalFactor = math.cos((dayTimeHours - 3.0) * 0.2617993877991494)

    local rotorOffset = 0
    local fanOffset = 0
    local upperOffset = 0
    local lowerOffset = 0
    local feederOffset = 0

    if machineType == "grain" then
        -- A. Surface Dew / Stalk Wetness (prefer physical 3-layer strawWetnessRatio; fallback to diurnal curve)
        if isMoistureEnabled then
            if strawWetnessRatio ~= nil then
                -- Dry brittle afternoon straw (< 0.15) allows gentler RPM; damp morning dew / rain (> 0.25) toughens stalks
                if strawWetnessRatio > 0.25 then
                    local dewNorm = math.min(1.0, (strawWetnessRatio - 0.25) / 0.75)
                    rotorOffset = rotorOffset + (dewNorm * 5.0)
                    fanOffset = fanOffset + (dewNorm * 3.0)
                    upperOffset = upperOffset - (dewNorm * 1.5)
                elseif strawWetnessRatio < 0.15 then
                    local dryNorm = (0.15 - strawWetnessRatio) / 0.15
                    rotorOffset = rotorOffset - (dryNorm * 2.5)
                    fanOffset = fanOffset - (dryNorm * 1.5)
                    upperOffset = upperOffset + (dryNorm * 1.5)
                end
            else
                if diurnalFactor > 0 then
                    rotorOffset = rotorOffset + (diurnalFactor * 4.5)
                    fanOffset = fanOffset + (diurnalFactor * 2.5)
                    upperOffset = upperOffset - (diurnalFactor * 1.5)
                else
                    rotorOffset = rotorOffset + (diurnalFactor * 3.0)
                    fanOffset = fanOffset + (diurnalFactor * 1.5)
                    upperOffset = upperOffset - (diurnalFactor * 2.0)
                end
            end

            -- B. Precipitation / Rain
            if isRaining then
                rotorOffset = rotorOffset + 4.0
                fanOffset = fanOffset + 3.0
                feederOffset = feederOffset + 3.0
            end

            -- C. Physical Crop Moisture (native 3-layer or external sync)
            -- High-moisture harvesting (up to +10..15% above dry limit, e.g. 18-25% corn for grain drying):
            -- Shifts the Green Zone toward higher rotor RPM, stronger fan airflow, and wider chaffer/concave
            -- so operators can actively tune the combine for wet crop and eliminate moisture loss!
            if moisture > 0 then
                local refMoisture = context.moistureLimit
                    or (RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit
                        and RHM_MoistureAdapter.getCropMoistureLimit(cropName, context.fillType, machineType, context.isPickup))
                    or baseTemplate.moistureLimit or 14.0
                local deltaM = math.max(-5.0, math.min(15.0, moisture - refMoisture))
                if deltaM > 0 then
                    rotorOffset = rotorOffset + (deltaM * 1.15)
                    fanOffset = fanOffset + (deltaM * 0.85)
                    upperOffset = upperOffset + (deltaM * 0.60)
                    lowerOffset = lowerOffset + (deltaM * 0.35)
                    feederOffset = feederOffset + (deltaM * 0.40)
                elseif deltaM < -1.5 then
                    local dryDelta = math.abs(deltaM + 1.5)
                    rotorOffset = rotorOffset - (dryDelta * 0.8)
                    fanOffset = fanOffset - (dryDelta * 0.5)
                end
                if moisture > 0.1 and moistureMinDry > 0 and moisture < moistureMinDry then
                    -- Over-dry grain: softer rotor/fan and wider concave to minimize cracking
                    local dryDef = math.min(6.0, moistureMinDry - moisture)
                    rotorOffset = rotorOffset - (dryDef * 1.9)
                    fanOffset = fanOffset - (dryDef * 1.1)
                    feederOffset = feederOffset + (dryDef * 0.85)
                    upperOffset = upperOffset + (dryDef * 0.4)
                end
            end
        end

        -- D. Field Yield & Biomass Stand Density (t/ha)
        if yield > 0 then
            local refYield = 7.5
            local deltaY = math.max(-4.0, math.min(6.0, yield - refYield))
            if deltaY > 0 then
                upperOffset = upperOffset + (deltaY * 0.8)
                lowerOffset = lowerOffset + (deltaY * 0.6)
                feederOffset = feederOffset + (deltaY * 0.8)
            elseif deltaY < -2.0 then
                local lowDelta = math.abs(deltaY + 2.0)
                upperOffset = upperOffset - (lowDelta * 0.6)
                lowerOffset = lowerOffset - (lowDelta * 0.4)
            end
        end

        -- E. Active Weed Infestation (Живі зелені бур'яни)
        -- Green weeds introduce moist leaves, stems, and weed seeds that overload the cleaning shoe.
        -- Requires higher cleaning fan speed to blow green chaff out and slightly wider top sieve.
        if weedRatio > 0.01 then
            fanOffset = fanOffset + (weedRatio * 7.0)     -- e.g. +40 to +70 RPM fan for green weed separation
            upperOffset = upperOffset + (weedRatio * 3.5) -- open upper chaffer slightly to avoid shoe plugging
        end

    elseif machineType == "forage" then
        -- Wet windrow / rain-soaked biomass demands faster accelerator blower & chopping drum speed
        if isMoistureEnabled then
            if strawWetnessRatio ~= nil then
                if strawWetnessRatio > 0.25 then
                    local dewNorm = math.min(1.0, (strawWetnessRatio - 0.25) / 0.75)
                    rotorOffset = rotorOffset + (dewNorm * 5.0)
                    fanOffset = fanOffset + (dewNorm * 6.0)
                elseif strawWetnessRatio < 0.15 then
                    rotorOffset = rotorOffset - 1.5
                    fanOffset = fanOffset - 1.0
                end
            else
                if diurnalFactor > 0 then
                    rotorOffset = rotorOffset + (diurnalFactor * 3.0)
                    fanOffset = fanOffset + (diurnalFactor * 2.0)
                else
                    rotorOffset = rotorOffset + (diurnalFactor * 2.0)
                    fanOffset = fanOffset + (diurnalFactor * 1.0)
                end
            end
            if moisture > 0 then
                local refForage = context.moistureLimit or baseTemplate.moistureLimit or 68.0
                local deltaF = math.max(-6.0, math.min(12.0, moisture - refForage))
                if deltaF > 0 then
                    rotorOffset = rotorOffset + math.min(4.0, deltaF * 0.45)
                    fanOffset = fanOffset + math.min(6.0, deltaF * 0.65)
                end
            end
            if isRaining then
                rotorOffset = rotorOffset + 2.5
                fanOffset = fanOffset + 3.0
            end
        end
        if yield > 0 then
            local refYield = 25.0
            local deltaY = math.max(-10.0, math.min(20.0, yield - refYield))
            feederOffset = feederOffset + (deltaY * 0.3)
        end

    elseif machineType == "root" then
        if isMoistureEnabled then
            if moistureMode == "surface" then
                -- Surface vegetables (spinach, green beans, cabbage): driven by surface dew & foliage wetness, NOT underground soil
                if strawWetnessRatio ~= nil and strawWetnessRatio > 0.25 then
                    local dewNorm = math.min(1.0, (strawWetnessRatio - 0.25) / 0.75)
                    rotorOffset = rotorOffset + (dewNorm * 3.5)
                    fanOffset = fanOffset + (dewNorm * 4.0)
                end
                if moisture > 0 then
                    local refSurf = context.moistureLimit or baseTemplate.moistureLimit or 19.0
                    local deltaSurf = math.max(0.0, math.min(12.0, moisture - refSurf))
                    if deltaSurf > 0 then
                        rotorOffset = rotorOffset + (deltaSurf * 0.45)
                        fanOffset = fanOffset + (deltaSurf * 0.55)
                    end
                end
                if isRaining then
                    rotorOffset = rotorOffset + 2.5
                    fanOffset = fanOffset + 2.0
                end
            elseif moistureMode == "soil" or soilMoisturePct > 0 then
                -- Subterranean root crops: sticky/muddy topsoil shifts cleaning turbines (rotor) & blower (fan) up
                -- and slightly eases intake elevator speed (feeder) to shake off clinging mud clods cleanly.
                -- Driven strictly by subsurface soil moisture (no double-counted rain penalty when ground is still dry).
                local activeSoil = (moistureMode == "soil" and moisture > 0) and moisture or soilMoisturePct
                local refSoil = context.moistureLimit or baseTemplate.moistureLimit or 22.0
                local deltaS = math.max(-8.0, math.min(16.0, activeSoil - refSoil))
                if deltaS > 0 then
                    rotorOffset = rotorOffset + math.min(14.0, deltaS * 1.10)
                    fanOffset = fanOffset + math.min(10.0, deltaS * 0.75)
                    feederOffset = feederOffset - math.min(5.0, deltaS * 0.35)
                elseif deltaS < -4.0 then
                    -- Very dry friable soil: lower turbine speed gently to avoid skin bruising
                    local dryS = math.abs(deltaS + 4.0)
                    rotorOffset = rotorOffset - math.min(4.0, dryS * 0.65)
                end
                if soilFrost >= 0.28 then
                    -- Frozen ground: ease cleaning turbine & elevator speed to protect roots against frozen lumps
                    rotorOffset = rotorOffset - math.min(6.0, soilFrost * 6.0)
                    feederOffset = feederOffset - math.min(6.0, soilFrost * 6.0)
                end
                if moistureMinDry > 0 and activeSoil > 0.1 and activeSoil < moistureMinDry then
                    local dryS = math.min(5.0, moistureMinDry - activeSoil)
                    rotorOffset = rotorOffset - (dryS * 0.9)
                    feederOffset = feederOffset - (dryS * 0.6)
                end
            elseif isRaining then
                rotorOffset = rotorOffset + 2.5
                fanOffset = fanOffset + 2.0
            end
        end
        if yield > 0 then
            local refYield = 40.0
            local deltaY = math.max(-15.0, math.min(30.0, yield - refYield))
            feederOffset = feederOffset + (deltaY * 0.2)
        end

    elseif machineType == "cotton" then
        if isMoistureEnabled then
            if strawWetnessRatio ~= nil then
                if strawWetnessRatio > 0.25 then
                    local dewNorm = math.min(1.0, (strawWetnessRatio - 0.25) / 0.75)
                    rotorOffset = rotorOffset + (dewNorm * 4.0)
                    fanOffset = fanOffset + (dewNorm * 3.5)
                end
            elseif diurnalFactor > 0 then
                rotorOffset = rotorOffset + (diurnalFactor * 3.0)
                fanOffset = fanOffset + (diurnalFactor * 2.0)
            end
            if moisture > 0 then
                local refCotton = context.moistureLimit or baseTemplate.moistureLimit or 12.0
                if moisture > refCotton then
                    local deltaC = math.min(10.0, moisture - refCotton)
                    rotorOffset = rotorOffset + (deltaC * 0.55)
                    fanOffset = fanOffset + (deltaC * 0.45)
                end
            end
            if isRaining then
                rotorOffset = rotorOffset + 4.0
                fanOffset = fanOffset + 3.0
            end
        end

    else
        -- Grape / Olive / Special machinery
        if isMoistureEnabled then
            if strawWetnessRatio ~= nil then
                if strawWetnessRatio > 0.35 or isRaining then
                    rotorOffset = rotorOffset + 2.0
                    fanOffset = fanOffset + 2.0
                end
            elseif diurnalFactor > 0 or isRaining then
                rotorOffset = rotorOffset + 2.0
                fanOffset = fanOffset + 2.0
            end
        end
    end

    -- Apply offsets safely and clamp within valid physical slider range (5..95%)
    -- Expand dynamic min/max bounds when environmental offsets push optimal pins for high-moisture crops
    if adjusted.rotor then
        local newOpt = math.max(5, math.min(95, math.floor(adjusted.rotor.optimal + rotorOffset + 0.5)))
        adjusted.rotor.optimal = newOpt
        adjusted.rotor.min = math.min(adjusted.rotor.min, math.max(5, newOpt - 15))
        adjusted.rotor.max = math.max(adjusted.rotor.max, math.min(98, newOpt + 15))
    end
    if adjusted.fan then
        local newOpt = math.max(5, math.min(95, math.floor(adjusted.fan.optimal + fanOffset + 0.5)))
        adjusted.fan.optimal = newOpt
        adjusted.fan.min = math.min(adjusted.fan.min, math.max(5, newOpt - 15))
        adjusted.fan.max = math.max(adjusted.fan.max, math.min(98, newOpt + 15))
    end
    if adjusted.upperSieve then
        local newOpt = math.max(5, math.min(95, math.floor(adjusted.upperSieve.optimal + upperOffset + 0.5)))
        adjusted.upperSieve.optimal = newOpt
        adjusted.upperSieve.min = math.min(adjusted.upperSieve.min, math.max(5, newOpt - 15))
        adjusted.upperSieve.max = math.max(adjusted.upperSieve.max, math.min(98, newOpt + 15))
    end
    if adjusted.lowerSieve then
        local newOpt = math.max(5, math.min(95, math.floor(adjusted.lowerSieve.optimal + lowerOffset + 0.5)))
        adjusted.lowerSieve.optimal = newOpt
        adjusted.lowerSieve.min = math.min(adjusted.lowerSieve.min, math.max(5, newOpt - 15))
        adjusted.lowerSieve.max = math.max(adjusted.lowerSieve.max, math.min(98, newOpt + 15))
    end
    if adjusted.feeder then
        local newOpt = math.max(5, math.min(95, math.floor(adjusted.feeder.optimal + feederOffset + 0.5)))
        adjusted.feeder.optimal = newOpt
        adjusted.feeder.min = math.min(adjusted.feeder.min, math.max(5, newOpt - 12))
        adjusted.feeder.max = math.max(adjusted.feeder.max, math.min(98, newOpt + 12))
    end
    if adjusted.concave then
        local newOpt = math.max(5, math.min(95, math.floor(adjusted.concave.optimal + feederOffset + 0.5)))
        adjusted.concave.optimal = newOpt
        adjusted.concave.min = math.min(adjusted.concave.min, math.max(5, newOpt - 15))
        adjusted.concave.max = math.max(adjusted.concave.max, math.min(98, newOpt + 15))
    end

    -- Store in cache
    self._envCache[cKey] = {
        template = adjusted,
        moistEnabledKey = moistEnabledKey,
        timeBucket = timeBucket,
        moistBucket = moistBucket,
        limitBucket = limitBucket,
        minDryBucket = minDryBucket,
        frostBucket = frostBucket,
        yieldBucket = yieldBucket,
        rainKey = rainKey,
        weedBucket = weedBucket,
        strawBucket = strawBucket,
        soilBucket = soilBucket,
        moistureMode = moistureMode,
    }

    return adjusted
end

-- EN: Returns the optimal settings template for a crop by internal name (e.g. "WHEAT").
--     If crop is unlisted or custom mod crop, dynamically calculates its physical profile.
--     If context (moisture, yield) is supplied, applies live environmental adjustments.
-- UA: Повертає шаблон оптимальних налаштувань для культури за назвою.
--     Якщо культура невідома чи модова, динамічно генерує фізичний паспорт.
--     Якщо передано контекст (вологість, врожайність), застосовує живі поправки.
function RHM_CombineSettingsDatabase:getSettingsForCrop(cropName, context)
    if not cropName then return nil end

    if not self._mapCropsInitialized then
        self:initMapCrops()
    end

    local rawUpper = cropName:upper()
    local canonical = self:getCanonicalCropName(rawUpper)
    local crop = self.crops[canonical] or self.crops[rawUpper] or self.crops[cropName]
    local baseTemplate = nil

    if crop then
        local reqMachineType = context and context.machineType
        if reqMachineType and reqMachineType ~= crop.machineType then
            crop.templatesByMachineType = crop.templatesByMachineType or {}
            if not crop.templatesByMachineType[reqMachineType] then
                crop.templatesByMachineType[reqMachineType] = self:calculatePhysicalOptimalSettings(canonical, context)
            end
            baseTemplate = crop.templatesByMachineType[reqMachineType]
        else
            if not crop.template then
                crop.template = self:calculatePhysicalOptimalSettings(canonical, context)
            end
            baseTemplate = crop.template
        end
    else
        -- Completely unknown or custom mod crop: dynamically derive physical template
        baseTemplate = self:calculatePhysicalOptimalSettings(canonical, context)
        local fillTypeIdx = (context and context.fillType) or (g_fillTypeManager and g_fillTypeManager.getFillTypeIndexByName and g_fillTypeManager:getFillTypeIndexByName(canonical))
        local resolvedTitle = self:resolveEngineCropTitle(canonical, context and context.fruitType, fillTypeIdx)
        resolvedTitle = resolvedTitle or self:getCropDisplayName(canonical)
        local newRecord = {
            name = resolvedTitle,
            nameEN = resolvedTitle,
            title = resolvedTitle,
            template = baseTemplate,
            machineType = (context and context.machineType) or "grain",
            group = "custom",
            fillType = (fillTypeIdx and fillTypeIdx > 0) and fillTypeIdx or nil,
        }
        self.crops[canonical] = newRecord
        self.crops[rawUpper] = newRecord
        rhm_log(string.format("RHM: [CROP DB] Dynamically generated physical profile for mod crop '%s' ('%s', machine: %s)", canonical, tostring(resolvedTitle), tostring(newRecord.machineType)))
    end

    if context and not context.skipEnvOffsets then
        return self:applyEnvironmentalOffsets(baseTemplate, context, canonical)
    end

    return baseTemplate
end

-- EN: Converts a game FillType integer to the internal crop name used in the database.
--     Prioritizes actively discovered map crops and alias preservation.
-- UA: Перетворює ціле число FillType гри на внутрішню назву культури у базі даних.
--     Пріоритезує активно виявлені культури карти та збереження аліасів.
function RHM_CombineSettingsDatabase:getCropNameFromFillType(fillType, inputFruitType)
    if not self._mapCropsInitialized then
        self:initMapCrops()
    end

    -- 1. Extract string key from FillType index (query engine fillTypeManager first)
    local fillTypeKey = nil
    if fillType and fillType ~= FillType.UNKNOWN and fillType ~= 0 then
        if g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex then
            fillTypeKey = g_fillTypeManager:getFillTypeNameByIndex(fillType)
        end

        if not fillTypeKey then
            for k, v in pairs(FillType) do
                if v == fillType then
                    fillTypeKey = k
                    break
                end
            end
        end

        if fillTypeKey then
            fillTypeKey = fillTypeKey:upper()
        end
    end

    -- 2. Windrow & Straw priority check:
    --    Straw and windrows are collected materials from the ground. They are NEVER standing crops.
    --    Never allow inputFruitType (e.g. underlying alfalfa or weeds under the swath) to override them!
    if fillTypeKey == "STRAW" or fillTypeKey == "STRAW_WINDROW" then
        return "STRAW_WINDROW"
    elseif fillTypeKey == "GRASS_WINDROW" then
        return "GRASS_WINDROW"
    elseif fillTypeKey == "DRYGRASS_WINDROW" or fillTypeKey == "HAY_WINDROW" then
        return "DRYGRASS_WINDROW"
    elseif fillTypeKey == "ALFALFA_WINDROW" or fillTypeKey == "LUCERNE_WINDROW" then
        return "ALFALFA_WINDROW"
    elseif fillTypeKey == "CLOVER_WINDROW" then
        return "CLOVER_WINDROW"
    end

    -- 3. If fillType is generic (CHAFF / SILAGE / GPS) or missing/unknown, consult inputFruitType
    --    to identify what standing crop was chopped.
    local isGenericOrUnknown = (fillTypeKey == nil or fillTypeKey == "CHAFF" or fillTypeKey == "SILAGE" or fillTypeKey == "GPS")
    if isGenericOrUnknown and inputFruitType and inputFruitType ~= FillType.UNKNOWN and inputFruitType ~= 0 then
        if g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex then
            local fDesc = g_fruitTypeManager:getFruitTypeByIndex(inputFruitType)
            if fDesc and fDesc.name then
                local fNameUpper = fDesc.name:upper()
                local canonical = self:getCanonicalCropName(fNameUpper)

                -- EN: When chopped into forage/chaff, standing corn (MAIZE/CORN) is MAIZE_FORAGE, NOT grain MAIZE!
                -- UA: При подрібненні на сінаж/силос, кукурудза (MAIZE/CORN) — це MAIZE_FORAGE, а НЕ зернова кукурудза!
                if canonical == "MAIZE" or canonical == "CORN" or fNameUpper == "MAIZE" or fNameUpper == "CORN" then
                    return "MAIZE_FORAGE"
                end

                -- EN: Standing grass/meadow chopped into chaff -> GRASS
                -- UA: Стояча трава при прямому косінні на силос -> GRASS
                if canonical == "GRASS" or fNameUpper == "GRASS" or fNameUpper == "MEADOW" or fNameUpper == "TALLGRASS" then
                    return "GRASS"
                end

                -- EN: Lucerne / Alfalfa / Clover chopped into chaff
                -- UA: Люцерна / конюшина при подрібненні
                if canonical == "ALFALFA" or canonical == "LUCERNE" or fNameUpper == "ALFALFA" or fNameUpper == "LUCERNE" or fNameUpper == "CLOVER" then
                    return "ALFALFA"
                end

                -- EN: Whole-crop cereals (WHEAT, BARLEY, OAT, RYE, TRITICALE, etc.) chopped into GPS/CHAFF -> MAIZE_FORAGE
                -- UA: Зернові культури прямого скошування на силос (GPS) -> MAIZE_FORAGE
                if canonical == "WHEAT" or canonical == "BARLEY" or canonical == "OAT" or canonical == "RYE" or canonical == "TRITICALE" or canonical == "SPELT" or canonical == "MILLET" then
                    return "MAIZE_FORAGE"
                end

                if self.validMapCrops and (self.validMapCrops[canonical] or self.validMapCrops[fNameUpper]) then
                    return canonical
                end
                local alias = self.cropAliases and self.cropAliases[fNameUpper]
                if alias and self.validMapCrops and (self.validMapCrops[alias] or self.validMapCrops[self:getCanonicalCropName(alias)]) then
                    return self:getCanonicalCropName(alias)
                end
            end
        end
    end

    if not fillTypeKey then
        return nil
    end

    -- 4. If fillTypeKey is directly an active map crop, return canonical
    local canonicalFt = self:getCanonicalCropName(fillTypeKey)
    if self.validMapCrops and (self.validMapCrops[canonicalFt] or self.validMapCrops[fillTypeKey]) then
        return canonicalFt
    end

    -- 5. If fillTypeKey has an alias registered on the map, prefer canonical
    local directAlias = self.cropAliases and self.cropAliases[fillTypeKey]
    if directAlias and self.validMapCrops and (self.validMapCrops[directAlias] or self.validMapCrops[self:getCanonicalCropName(directAlias)]) then
        return self:getCanonicalCropName(directAlias)
    end

    -- 6. Standard fillType to internal crop mapping table (normalized to canonical keys)
    local fillTypeMapping = {
        ["WHEAT"] = "WHEAT",
        ["BARLEY"] = "BARLEY",
        ["OAT"] = "OAT",
        ["OATS"] = "OAT",
        ["CANOLA"] = "CANOLA",
        ["SUNFLOWER"] = "SUNFLOWER",
        ["MAIZE"] = "MAIZE",
        ["CORN"] = "MAIZE",
        ["SOYBEAN"] = "SOYBEAN",
        ["SORGHUM"] = "SORGHUM",
        ["RICE"] = "RICE",
        ["RICE_LONG_GRAIN"] = "RICE_LONG_GRAIN",
        ["RICELONGGRAIN"] = "RICE_LONG_GRAIN",
        ["RICE_LONGGRAIN"] = "RICE_LONG_GRAIN",

        -- FS25 New & Mod Crops
        ["PEA"] = "PEA",
        ["PEAS"] = "PEA",
        ["LENTIL"] = "LENTIL",
        ["CHICKPEA"] = "CHICKPEA",
        ["BEAN"] = "BEANS",
        ["BEANS"] = "BEANS",
        ["FABABEAN"] = "BEANS",
        ["FIELD_BEAN"] = "BEANS",

        ["RYE"] = "RYE",
        ["SPELT"] = "SPELT",
        ["TRITICALE"] = "TRITICALE",
        ["MILLET"] = "MILLET",
        ["BUCKWHEAT"] = "BUCKWHEAT",
        ["BUCKWHEAT_CUT"] = "BUCKWHEAT",
        ["RYE_CUT"] = "RYE",
        ["PEAS_CUT"] = "PEA",
        ["FLAX_CUT"] = "LINSEED",

        ["LINSEED"] = "LINSEED",
        ["FLAX"] = "LINSEED",
        ["MUSTARD"] = "MUSTARD",
        ["POPPY"] = "POPPY",
        ["HEMP"] = "HEMP",

        -- Root/Veg
        ["POTATO"] = "POTATO",
        ["SUGARBEET"] = "SUGARBEET",
        ["BEETROOT"] = "BEETROOT",
        ["CARROT"] = "CARROT",
        ["PARSNIP"] = "PARSNIP",
        ["ONION"] = "ONION",
        ["ONION_DIRTY"] = "ONION",
        ["SPINACH"] = "SPINACH",
        ["GREENBEAN"] = "GREENBEAN",

        -- Forage outputs
        ["CHAFF"] = "MAIZE_FORAGE",
        ["GRASS"] = "GRASS",
        ["DRYGRASS"] = "DRYGRASS",
        ["HAY"] = "DRYGRASS",
        ["HAY_WINDROW"] = "DRYGRASS_WINDROW",
        ["TALLGRASS"] = "GRASS",
        ["GRASS_WINDROW"] = "GRASS_WINDROW",
        ["DRYGRASS_WINDROW"] = "DRYGRASS_WINDROW",
        ["STRAW"] = "STRAW_WINDROW",
        ["STRAW_WINDROW"] = "STRAW_WINDROW",
        ["SILAGE"] = "MAIZE_FORAGE",
        ["GPS"] = "MAIZE_FORAGE",
        ["ALFALFA"] = "ALFALFA",
        ["ALFALFA_WINDROW"] = "ALFALFA_WINDROW",
        ["DRYALFALFA"] = "ALFALFA_WINDROW",
        ["DRYALFALFA_WINDROW"] = "ALFALFA_WINDROW",
        ["LUCERNE"] = "ALFALFA",
        ["LUCERNE_WINDROW"] = "ALFALFA_WINDROW",
        ["CLOVER_WINDROW"] = "CLOVER_WINDROW",

        -- Cotton
        ["COTTON"] = "COTTON",
    }

    local matchedName = fillTypeMapping[fillTypeKey]

    -- If mapped name has an alias on current map, prefer the map's active fruit
    if matchedName and self.validMapCrops then
        local alias = self.cropAliases and self.cropAliases[matchedName]
        if alias and self.validMapCrops[alias] and not self.validMapCrops[matchedName] then
            matchedName = alias
        end
    end

    if not matchedName and fillTypeKey then
        if fillTypeKey:find("_WINDROW") then
            local baseType = fillTypeKey:gsub("_WINDROW", "")
            matchedName = fillTypeMapping[baseType] or baseType
        elseif fillTypeKey:find("CUT_") then
            local baseType = fillTypeKey:gsub("CUT_", "")
            matchedName = fillTypeMapping[baseType] or baseType
        end
    end

    if not matchedName and fillTypeKey then
        -- Dynamic fallback: register unmapped mod fillType directly as crop name
        matchedName = fillTypeKey
        rhm_log(string.format("RHM: [CROP DB] Dynamic crop auto-registered for FillType: '%s' (ID: %d)", tostring(fillTypeKey), fillType))
    end

    return self:getCanonicalCropName(matchedName) or matchedName
end

---EN: Resolves the official localized display name for a crop directly from the map/engine
---    (fillType.title, fruitType.fillType -> fillType.title, or l10n dictionary).
---UA: Отримує офіційну локалізовану назву культури безпосередньо з карти/рушія гри
---    (fillType.title, fruitType.fillType -> fillType.title, або словник l10n).
function RHM_CombineSettingsDatabase:resolveEngineCropTitle(cropName, fruitTypeIndex, fillTypeIndex)
    if not cropName and not fruitTypeIndex and not fillTypeIndex then
        return nil
    end

    local rawNameUpper = cropName and cropName:upper()
    local alias = rawNameUpper and self.cropAliases and self.cropAliases[rawNameUpper]

    local function isValidTitle(title)
        if not title or title == "" then return false end
        local tUpper = title:upper()
        if rawNameUpper and tUpper == rawNameUpper then return false end
        if alias and tUpper == alias:upper() then return false end
        return true
    end

    local function checkTitleStr(str)
        if not str or str == "" then return nil end
        if str:sub(1, 6) == "$l10n_" and g_i18n and g_i18n.hasText then
            local key = str:sub(7)
            if g_i18n:hasText(key) then
                local res = g_i18n:getText(key)
                if isValidTitle(res) then return res end
            end
        end
        if isValidTitle(str) then
            return str
        end
        return nil
    end

    -- 0. Check dedicated mod localization keys first (e.g. rhm_crop_straw_windrow, rhm_crop_grass_windrow, etc.)
    if rawNameUpper and g_i18n and g_i18n.hasText then
        local l10nKey = "rhm_crop_" .. rawNameUpper:lower()
        if g_i18n:hasText(l10nKey) then
            local res = g_i18n:getText(l10nKey)
            if isValidTitle(res) then return res end
        end
        if alias then
            local aKey = "rhm_crop_" .. alias:lower()
            if g_i18n:hasText(aKey) then
                local res = g_i18n:getText(aKey)
                if isValidTitle(res) then return res end
            end
        end
    end

    -- 1. Try explicit fillTypeIndex via g_fillTypeManager
    if fillTypeIndex and fillTypeIndex ~= FillType.UNKNOWN and g_fillTypeManager then
        local ft = g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
        if ft and ft.title then
            local res = checkTitleStr(ft.title)
            if res then return res end
        end
    end

    -- 2. Try fruitTypeIndex -> fruit.fillTypeIndex -> fillType.title
    if fruitTypeIndex and g_fruitTypeManager then
        local fruit = g_fruitTypeManager:getFruitTypeByIndex(fruitTypeIndex)
        if fruit then
            if fruit.fillTypeIndex and fruit.fillTypeIndex ~= FillType.UNKNOWN and g_fillTypeManager then
                local ft = g_fillTypeManager:getFillTypeByIndex(fruit.fillTypeIndex)
                if ft and ft.title then
                    local res = checkTitleStr(ft.title)
                    if res then return res end
                end
            end
            if fruit.title then
                local res = checkTitleStr(fruit.title)
                if res then return res end
            end
        end
    end

    -- 3. Try lookup by cropName in g_fillTypeManager (and alias)
    if rawNameUpper and g_fillTypeManager then
        if g_fillTypeManager.getFillTypeByName then
            local ft = g_fillTypeManager:getFillTypeByName(rawNameUpper)
            if ft and ft.title then
                local res = checkTitleStr(ft.title)
                if res then return res end
            end
            if alias then
                local ftAlias = g_fillTypeManager:getFillTypeByName(alias)
                if ftAlias and ftAlias.title then
                    local res = checkTitleStr(ftAlias.title)
                    if res then return res end
                end
            end
        end
        if g_fillTypeManager.getFillTypeIndexByName then
            local ftIdx = g_fillTypeManager:getFillTypeIndexByName(rawNameUpper)
            if ftIdx and ftIdx > 0 then
                local ft = g_fillTypeManager:getFillTypeByIndex(ftIdx)
                if ft and ft.title then
                    local res = checkTitleStr(ft.title)
                    if res then return res end
                end
            end
            if alias then
                local ftIdxAlias = g_fillTypeManager:getFillTypeIndexByName(alias)
                if ftIdxAlias and ftIdxAlias > 0 then
                    local ft = g_fillTypeManager:getFillTypeByIndex(ftIdxAlias)
                    if ft and ft.title then
                        local res = checkTitleStr(ft.title)
                        if res then return res end
                    end
                end
            end
        end
    end

    -- 4. Try lookup by cropName in g_fruitTypeManager (and alias)
    if rawNameUpper and g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByName then
        local fruit = g_fruitTypeManager:getFruitTypeByName(rawNameUpper)
        if not fruit and alias then
            fruit = g_fruitTypeManager:getFruitTypeByName(alias)
        end
        if fruit then
            if fruit.fillTypeIndex and fruit.fillTypeIndex ~= FillType.UNKNOWN and g_fillTypeManager then
                local ft = g_fillTypeManager:getFillTypeByIndex(fruit.fillTypeIndex)
                if ft and ft.title then
                    local res = checkTitleStr(ft.title)
                    if res then return res end
                end
            end
            if fruit.title then
                local res = checkTitleStr(fruit.title)
                if res then return res end
            end
        end
    end

    -- 5. Try game and map l10n dictionary
    if rawNameUpper and g_i18n and g_i18n.hasText then
        local namesToCheck = { rawNameUpper }
        if alias then table.insert(namesToCheck, alias) end
        for _, n in ipairs(namesToCheck) do
            local low = n:lower()
            if g_i18n:hasText("fillType_" .. low) then
                local res = g_i18n:getText("fillType_" .. low)
                if isValidTitle(res) then return res end
            end
            if g_i18n:hasText("fruitType_" .. low) then
                local res = g_i18n:getText("fruitType_" .. low)
                if isValidTitle(res) then return res end
            end
        end
    end

    -- 6. Dynamic windrow fallback: if cropName ends in _WINDROW, resolve base crop and format
    if rawNameUpper and rawNameUpper:find("_WINDROW$") then
        local baseCrop = rawNameUpper:gsub("_WINDROW$", "")
        local baseTitle = self:resolveEngineCropTitle(baseCrop, fruitTypeIndex, fillTypeIndex)
        if baseTitle and baseTitle ~= "" then
            if g_i18n and g_i18n.hasText and g_i18n:hasText("rhm_windrow_format") then
                return string.format(g_i18n:getText("rhm_windrow_format"), baseTitle)
            end
            return baseTitle .. " (Windrow)"
        end
    end

    -- 7. Loose fallback: return whatever non-empty title was found in fillType or fruit
    if fillTypeIndex and fillTypeIndex ~= FillType.UNKNOWN and g_fillTypeManager then
        local ft = g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
        if ft and ft.title and ft.title ~= "" then
            return ft.title
        end
    end
    if rawNameUpper and g_fillTypeManager and g_fillTypeManager.getFillTypeByName then
        local ft = g_fillTypeManager:getFillTypeByName(rawNameUpper)
        if ft and ft.title and ft.title ~= "" then
            return ft.title
        end
    end
    if fruitTypeIndex and g_fruitTypeManager then
        local fruit = g_fruitTypeManager:getFruitTypeByIndex(fruitTypeIndex)
        if fruit and fruit.title and fruit.title ~= "" then
            return fruit.title
        end
    end

    return nil
end

---EN: Resolves the localized display name for a crop directly from the FS25 engine (fillType.title or fruitType.title).
---UA: Отримує локалізовану назву культури безпосередньо з рушія FS25 (fillType.title або fruitType.title).
function RHM_CombineSettingsDatabase:getCropDisplayName(cropName)
    if not cropName then return "" end

    if not self._mapCropsInitialized then
        self:initMapCrops()
    end

    local rawUpper = cropName:upper()
    local canonical = self:getCanonicalCropName(rawUpper)
    local cropData = self.crops[canonical] or self.crops[rawUpper] or self.crops[cropName]
    local alias = self.cropAliases and (self.cropAliases[cropName] or self.cropAliases[rawUpper] or self.cropAliases[canonical])
    local aliasData = alias and self.crops[alias]

    -- 0. Check stored localized title or name from initMapCrops if genuinely localized (not raw uppercase key)
    if cropData and cropData.title and cropData.title ~= "" and cropData.title:upper() ~= rawUpper and cropData.title:upper() ~= canonical then
        return cropData.title
    end
    if cropData and cropData.name and cropData.name ~= "" and cropData.name:upper() ~= rawUpper and cropData.name:upper() ~= canonical then
        return cropData.name
    end
    if aliasData and aliasData.title and aliasData.title ~= "" and aliasData.title:upper() ~= rawUpper and aliasData.title:upper() ~= canonical then
        return aliasData.title
    end
    if aliasData and aliasData.name and aliasData.name ~= "" and aliasData.name:upper() ~= rawUpper and aliasData.name:upper() ~= canonical then
        return aliasData.name
    end

    -- 1. Try resolving directly from engine (fillType / fruitType / l10n)
    local ftIdx = (cropData and cropData.fillType) or (aliasData and aliasData.fillType)
    local frIdx = (cropData and cropData.fruitType) or (aliasData and aliasData.fruitType)
    local engineTitle = self:resolveEngineCropTitle(canonical, frIdx, ftIdx)
                     or self:resolveEngineCropTitle(cropName, frIdx, ftIdx)
    if engineTitle and engineTitle ~= "" then
        -- Cache into crop record so subsequent calls are instant
        if cropData then
            cropData.title = engineTitle
            cropData.name = engineTitle
        end
        return engineTitle
    end

    -- 2. Clean formatted fallback string (e.g. "Peas", "Greenbean")
    local cleanName = canonical:gsub("_", " ")
    return cleanName:sub(1,1):upper() .. cleanName:sub(2):lower()
end

function RHM_CombineSettingsDatabase:getCropTitle(cropName)
    return self:getCropDisplayName(cropName)
end

-- EN: Returns the full crop data record (template, machineType, group, fillType, names).
-- UA: Повертає повний запис даних культури (шаблон, тип машини, група, fillType, назви).
function RHM_CombineSettingsDatabase:getCropData(cropName)
    if not cropName then return nil end
    if not self._mapCropsInitialized then
        self:initMapCrops()
    end
    local rawUpper = cropName:upper()
    local crop = self.crops[cropName] or self.crops[rawUpper]
    if crop then
        if not crop.template then
            crop.template = self:calculatePhysicalOptimalSettings(cropName)
        end
        -- Dynamic backward compatibility for external consumers expecting .name or .nameEN
        if not crop.name or crop.name:upper() == rawUpper then
            crop.name = self:getCropDisplayName(cropName)
            crop.nameEN = crop.name
            crop.title = crop.name
        end
    end
    return crop
end

-- EN: Returns a sorted list of all registered crop names in the database.
-- UA: Повертає відсортований список всіх зареєстрованих назв культур у базі даних.
function RHM_CombineSettingsDatabase:getAllCropNames()
    local names = {}
    for cropName, _ in pairs(self.crops) do
        table.insert(names, cropName)
    end
    table.sort(names)
    return names
end

---EN: Discovers and registers all harvestable crops from the active map via g_fruitTypeManager.
---UA: Виявляє та реєструє всі культури з поточної карти через g_fruitTypeManager.
function RHM_CombineSettingsDatabase:initMapCrops()
    if self._mapCropsInitialized then
        return
    end
    if not g_fruitTypeManager or not g_fruitTypeManager.getFruitTypes then
        return
    end

    local mapFruitTypes = g_fruitTypeManager:getFruitTypes()
    if not mapFruitTypes or #mapFruitTypes == 0 then
        return
    end

    self._mapCropsInitialized = true
    local validMapCrops = {}

    -- Build lookup sets of fruit indices by category if available
    local grainFruitIndices = {}
    local forageFruitIndices = {}
    if g_fruitTypeManager and g_fruitTypeManager.getFruitTypeIndicesByCategoryNames then
        local grainIndices = g_fruitTypeManager:getFruitTypeIndicesByCategoryNames("GRAINHEADER MAIZECUTTER")
        if grainIndices then
            for _, idx in ipairs(grainIndices) do
                grainFruitIndices[idx] = true
            end
        end
        local forageIndices = g_fruitTypeManager:getFruitTypeIndicesByCategoryNames("DIRECTCUTTER MOWER")
        if forageIndices then
            for _, idx in ipairs(forageIndices) do
                forageFruitIndices[idx] = true
            end
        end
    end

    -- Helper to classify machine type for unknown/mod crops
    local function detectMachineType(nameUpper, fruit)
        if nameUpper == "COTTON" then
            return "cotton"
        elseif nameUpper:find("GRAPE") then
            return "grape"
        elseif nameUpper:find("OLIVE") then
            return "olive"
        elseif nameUpper:find("WEED") or nameUpper:find("OILSEEDRADISH") or nameUpper:find("STONE") then
            return nil -- Not harvestable by standard combines
        elseif nameUpper:find("GREENRYE") or nameUpper:find("GREEN_RYE") or nameUpper:find("SILAGEMAIZE")
            or nameUpper:find("GRASS") or nameUpper:find("ALFALFA") or nameUpper:find("CLOVER")
            or nameUpper:find("SILAGE") or nameUpper:find("CHAFF") or nameUpper:find("FORAGE")
            or nameUpper:find("LUCERNE") or nameUpper:find("POPLAR") or nameUpper:find("MEADOW") then
            return "forage"
        elseif nameUpper:find("POTATO") or nameUpper:find("BEET") or nameUpper:find("CARROT")
            or nameUpper:find("PARSNIP") or nameUpper:find("ONION") or nameUpper:find("GARLIC")
            or nameUpper:find("SPINACH") or nameUpper:find("GREENBEAN") or nameUpper:find("GREEN_BEAN")
            or nameUpper:find("STRINGBEAN") or nameUpper:find("CABBAGE") or nameUpper:find("SUGARCANE") then
            return "root"
        end

        -- Check engine categories if available
        if fruit and fruit.index then
            if grainFruitIndices[fruit.index] then
                return "grain"
            elseif forageFruitIndices[fruit.index] and not grainFruitIndices[fruit.index] then
                return "forage"
            end
        end

        -- Straw producing crops are threshable grain crops
        if fruit and fruit.hasWindrow then
            return "grain"
        end

        return "grain"
    end

    for _, fruit in pairs(mapFruitTypes) do
        local rawName = fruit.name
        if rawName and rawName ~= "" then
            local nameUpper = rawName:upper()
            local canonical = self:getCanonicalCropName(nameUpper)
            local mType = detectMachineType(canonical, fruit) or detectMachineType(nameUpper, fruit)

            if mType ~= nil then
                validMapCrops[nameUpper] = true
                validMapCrops[canonical] = true

                local resolvedTitle = self:resolveEngineCropTitle(canonical, fruit.index, fruit.fillTypeIndex)
                                   or self:resolveEngineCropTitle(nameUpper, fruit.index, fruit.fillTypeIndex)
                resolvedTitle = resolvedTitle or (fruit.title and fruit.title ~= "" and fruit.title) or canonical

                local targetCrop = self.crops[canonical] or self.crops[nameUpper]
                if targetCrop then
                    if fruit.fillTypeIndex then
                        targetCrop.fillType = fruit.fillTypeIndex
                    end
                    if resolvedTitle and resolvedTitle ~= "" and resolvedTitle:upper() ~= canonical and resolvedTitle:upper() ~= nameUpper then
                        targetCrop.title = resolvedTitle
                        targetCrop.name = resolvedTitle
                    end
                    targetCrop.fruitType = fruit.index

                    self.crops[canonical] = targetCrop
                    self.crops[nameUpper] = targetCrop
                else
                    local context = {
                        machineType = mType,
                        fruitType = fruit.index,
                        fillType = fruit.fillTypeIndex
                    }
                    local template = self:calculatePhysicalOptimalSettings(canonical, context)
                    local newRecord = {
                        name = resolvedTitle,
                        nameEN = resolvedTitle,
                        title = resolvedTitle,
                        template = template,
                        machineType = mType,
                        group = "mapCustom",
                        fillType = fruit.fillTypeIndex,
                        fruitType = fruit.index
                    }
                    self.crops[canonical] = newRecord
                    self.crops[nameUpper] = newRecord
                    rhm_log(string.format("RHM: [MAP CROP] Auto-registered map fruit: '%s' ('%s') -> %s", nameUpper, tostring(resolvedTitle), mType))
                end

                -- Also link alias if defined in self.cropAliases (e.g. FLAX <-> LINSEED, MAIZE <-> CORN)
                local alias = self.cropAliases and (self.cropAliases[canonical] or self.cropAliases[nameUpper])
                if alias then
                    validMapCrops[alias] = true
                    if self.crops[alias] == nil then
                        self.crops[alias] = self.crops[canonical]
                    end
                end
            end
        end
    end

    -- Add standard forage windrows/chaff variants if base crop exists
    if validMapCrops["GRASS"] or validMapCrops["MEADOW"] then
        validMapCrops["GRASS_WINDROW"] = true
        validMapCrops["DRYGRASS_WINDROW"] = true
    end
    if validMapCrops["WHEAT"] or validMapCrops["BARLEY"] or validMapCrops["OAT"] then
        validMapCrops["STRAW_WINDROW"] = true
    end
    if validMapCrops["MAIZE"] then
        validMapCrops["MAIZE_FORAGE"] = true
    end
    if validMapCrops["ALFALFA"] or validMapCrops["LUCERNE"] then
        validMapCrops["ALFALFA_WINDROW"] = true
    end
    if validMapCrops["CLOVER"] then
        validMapCrops["CLOVER_WINDROW"] = true
    end

    -- Ensure standard forage and windrow fill types are linked when available in FS25
    if g_fillTypeManager and g_fillTypeManager.getFillTypeIndexByName then
        local windrowFillTypes = {
            STRAW_WINDROW    = "STRAW",
            GRASS_WINDROW    = "GRASS_WINDROW",
            DRYGRASS_WINDROW = "DRYGRASS_WINDROW",
            ALFALFA_WINDROW  = "ALFALFA_WINDROW",
            LUCERNE_WINDROW  = "ALFALFA_WINDROW",
            CLOVER_WINDROW   = "CLOVER_WINDROW",
            MAIZE_FORAGE     = "CHAFF"
        }
        for cropKey, ftName in pairs(windrowFillTypes) do
            local rec = self.crops[cropKey]
            if rec and (not rec.fillType or rec.fillType == 0) then
                local ftIdx = g_fillTypeManager:getFillTypeIndexByName(ftName)
                if ftIdx and ftIdx > 0 then
                    rec.fillType = ftIdx
                end
            end
        end
    end

    -- Pre-resolve titles for windrow & forage crops so they are localized immediately
    local specialCrops = {
        "STRAW_WINDROW",
        "GRASS_WINDROW",
        "DRYGRASS_WINDROW",
        "ALFALFA_WINDROW",
        "LUCERNE_WINDROW",
        "CLOVER_WINDROW",
        "MAIZE_FORAGE",
        "ALFALFA",
        "LUCERNE",
        "GRASS",
        "DRYGRASS"
    }
    for _, cKey in ipairs(specialCrops) do
        local rec = self.crops[cKey]
        if rec then
            local t = self:resolveEngineCropTitle(cKey, rec.fruitType, rec.fillType)
            if t and t ~= "" then
                rec.title = t
                rec.name = t
            end
        end
    end

    self.validMapCrops = validMapCrops
end

-- EN: Returns a sorted list of crop names that match the specified machine type and exist on the current map.
--     Filters precisely by the active vehicle's hopper/bunker supported fill types AND attached cutter fruit types.
-- UA: Повертає відсортований список назв культур що відповідають типу машини та існують на поточній карті.
--     Точно фільтрує за підтримуваними типами бункера техніки ТА культурами під'єднаної жатки/різального апарата.
function RHM_CombineSettingsDatabase:getCropNamesForMachineType(machineType, vehicle)
    self:initMapCrops()

    -- 1. Identify non-cargo fill types (fuels, liquids, chemicals, consumables) to avoid treating fuel tanks as bunkers
    local nonCargoFillTypes = {}
    if FillType then
        local excludedNames = {
            "DIESEL", "DEF", "AIR", "GREASE", "ELECTRICCHARGE", "METHANE",
            "WATER", "SILAGE_ADDITIVE", "HERBICIDE", "FERTILIZER",
            "LIQUIDFERTILIZER", "MINERAL_FEED", "ROUNDBALE", "SQUAREBALE"
        }
        for _, name in ipairs(excludedNames) do
            if FillType[name] then
                nonCargoFillTypes[FillType[name]] = true
            end
        end
    end

    -- 2. Gather supported fillType indices from vehicle hopper/bunker (cargo only)
    local supportedFillTypes = nil
    local hasCargoBunker = false
    if vehicle then
        local fillUnits = (type(vehicle.getFillUnits) == "function" and vehicle:getFillUnits())
                       or (vehicle.spec_fillUnit and vehicle.spec_fillUnit.fillUnits)

        -- If vehicle itself has no fill units, probe attached implements (e.g. trailed harvester attached to carrier)
        if (not fillUnits or #fillUnits == 0) and vehicle.getAttachedImplements then
            for _, impl in pairs(vehicle:getAttachedImplements()) do
                local obj = impl.object
                if obj and (type(obj.getFillUnits) == "function" or obj.spec_fillUnit) then
                    local implFUs = (type(obj.getFillUnits) == "function" and obj:getFillUnits())
                                 or (obj.spec_fillUnit and obj.spec_fillUnit.fillUnits)
                    if implFUs and #implFUs > 0 then
                        fillUnits = implFUs
                        break
                    end
                end
            end
        end

        if fillUnits and #fillUnits > 0 then
            for _, fu in ipairs(fillUnits) do
                if fu.supportedFillTypes and next(fu.supportedFillTypes) ~= nil then
                    for ftIdx, isSupp in pairs(fu.supportedFillTypes) do
                        if isSupp and not nonCargoFillTypes[ftIdx] then
                            supportedFillTypes = supportedFillTypes or {}
                            supportedFillTypes[ftIdx] = true
                            hasCargoBunker = true
                        end
                    end
                end
            end
        end
    end

    -- 3. Gather supported fruitType indices from attached or integrated cutters/headers
    local cutterFruitTypes = nil
    if vehicle then
        local cutters = {}
        if rhm_Combine and rhm_Combine.getAllAttachedCutters then
            local map = rhm_Combine.getAllAttachedCutters(vehicle)
            for c, _ in pairs(map) do
                table.insert(cutters, c)
            end
        else
            -- 3a. Integrated cutter directly on vehicle (e.g. grape/olive/cotton harvesters, self-propelled root harvesters)
            if vehicle.spec_cutter then
                table.insert(cutters, vehicle)
            end
            -- 3b. Attached cutters registered on spec_combine
            if vehicle.spec_combine and vehicle.spec_combine.attachedCutters then
                for c, _ in pairs(vehicle.spec_combine.attachedCutters) do
                    table.insert(cutters, c)
                end
            end
            -- 3c. Attached implements and sub-implements
            local function collectCutters(veh, depth)
                if not veh or not veh.getAttachedImplements or depth > 3 then return end
                for _, impl in pairs(veh:getAttachedImplements()) do
                    local obj = impl.object
                    if obj then
                        if obj.spec_cutter or obj.spec_forageHarvesterCutter or obj.spec_forageCutter or obj.spec_pickup then
                            table.insert(cutters, obj)
                        end
                        collectCutters(obj, depth + 1)
                    end
                end
            end
            collectCutters(vehicle, 1)
        end

        -- Extract fruitTypes from all detected cutters
        for _, cutter in ipairs(cutters) do
            local sc = cutter.spec_cutter or cutter.spec_forageHarvesterCutter or cutter.spec_forageCutter
            if sc and sc.fruitTypes and next(sc.fruitTypes) ~= nil then
                cutterFruitTypes = cutterFruitTypes or {}
                for k, v in pairs(sc.fruitTypes) do
                    if type(k) == "number" and type(v) == "number" then
                        cutterFruitTypes[v] = true
                    elseif type(k) == "number" and (v == true or v == 1) then
                        cutterFruitTypes[k] = true
                    end
                end
            end
        end
    end

    local hasCutterFilter = (cutterFruitTypes ~= nil and next(cutterFruitTypes) ~= nil)

    -- 4. Helper to resolve fillTypeIndex and fruitTypeIndex for any crop
    local function resolveCropIndices(cropName, cropData, canonical)
        local fillTypeIdx = cropData.fillType
        if (not fillTypeIdx or fillTypeIdx == 0) and g_fillTypeManager and g_fillTypeManager.getFillTypeIndexByName then
            fillTypeIdx = g_fillTypeManager:getFillTypeIndexByName(cropName)
                       or (canonical and g_fillTypeManager:getFillTypeIndexByName(canonical))
            if fillTypeIdx and fillTypeIdx > 0 then
                cropData.fillType = fillTypeIdx
            end
        end

        local fruitTypeIdx = cropData.fruitType
        if (not fruitTypeIdx or fruitTypeIdx == 0) and g_fruitTypeManager and g_fruitTypeManager.getFruitTypeIndexByName then
            fruitTypeIdx = g_fruitTypeManager:getFruitTypeIndexByName(cropName)
                        or (canonical and g_fruitTypeManager:getFruitTypeIndexByName(canonical))
            if fruitTypeIdx and fruitTypeIdx > 0 then
                cropData.fruitType = fruitTypeIdx
            end
        end

        -- Forage and windrow mappings
        if not fruitTypeIdx and g_fruitTypeManager and g_fruitTypeManager.getFruitTypeIndexByName then
            if canonical == "MAIZE_FORAGE" then
                fruitTypeIdx = g_fruitTypeManager:getFruitTypeIndexByName("MAIZE")
            elseif canonical == "STRAW_WINDROW" then
                fruitTypeIdx = g_fruitTypeManager:getFruitTypeIndexByName("WHEAT")
            elseif canonical == "GRASS_WINDROW" or canonical == "DRYGRASS_WINDROW" then
                fruitTypeIdx = g_fruitTypeManager:getFruitTypeIndexByName("GRASS")
            elseif canonical == "ALFALFA_WINDROW" then
                fruitTypeIdx = g_fruitTypeManager:getFruitTypeIndexByName("ALFALFA") or g_fruitTypeManager:getFruitTypeIndexByName("LUCERNE")
            elseif canonical == "CLOVER_WINDROW" then
                fruitTypeIdx = g_fruitTypeManager:getFruitTypeIndexByName("CLOVER")
            end
        end

        return fillTypeIdx, fruitTypeIdx
    end

    local names = {}
    local seenCanonical = {}
    local seenDisplayNames = {}

    local function tryAddCrop(cropName, cropData, applyCutterFilter)
        local canonical = self:getCanonicalCropName(cropName)

        -- Machine type compatibility check (strictly separate grape and olive, allow PEA for root and grain)
        local matchMachineType = (cropData.machineType == machineType)
        if not matchMachineType then
            if (canonical == "PEA" or canonical == "PEAS") and (machineType == "root" or machineType == "grain") then
                matchMachineType = true
            end
        end
        if not matchMachineType then
            return
        end

        if self.validMapCrops and not (self.validMapCrops[cropName] or self.validMapCrops[canonical]) then
            return
        end

        local fillTypeIdx, fruitTypeIdx = resolveCropIndices(cropName, cropData, canonical)

        -- Bunker / Hopper filter: if machine has a cargo bunker, crop MUST be accepted by the bunker
        if hasCargoBunker then
            if not fillTypeIdx or not supportedFillTypes[fillTypeIdx] then
                return
            end
        end

        -- Cutter / Header filter: if a header with defined fruitTypes is attached, header MUST support this crop
        if applyCutterFilter and hasCutterFilter then
            local cutterMatch = false
            if fruitTypeIdx and cutterFruitTypes[fruitTypeIdx] then
                cutterMatch = true
            elseif canonical == "STRAW_WINDROW" and g_fruitTypeManager and g_fruitTypeManager.getFruitTypeIndexByName then
                local ftWheat = g_fruitTypeManager:getFruitTypeIndexByName("WHEAT")
                local ftBarley = g_fruitTypeManager:getFruitTypeIndexByName("BARLEY")
                local ftOat = g_fruitTypeManager:getFruitTypeIndexByName("OAT")
                if (ftWheat and cutterFruitTypes[ftWheat]) or (ftBarley and cutterFruitTypes[ftBarley]) or (ftOat and cutterFruitTypes[ftOat]) then
                    cutterMatch = true
                end
            end
            if not cutterMatch then
                return
            end
        end

        if seenCanonical[canonical] then
            return
        end

        local displayName = self:getCropDisplayName(canonical):lower()
        if displayName ~= "" and seenDisplayNames[displayName] then
            return
        end

        seenCanonical[canonical] = true
        if displayName ~= "" then
            seenDisplayNames[displayName] = true
        end
        table.insert(names, canonical)
    end

    -- Run intersection filter (bunker + cutter)
    for cropName, cropData in pairs(self.crops) do
        tryAddCrop(cropName, cropData, true)
    end

    -- Fallback 1: If an attached header produced 0 matches with the bunker (e.g. incompatible header or mod anomaly),
    -- fall back to bunker-compatible crops so player still has valid bunker crops available.
    if #names == 0 and hasCargoBunker and hasCutterFilter then
        seenCanonical = {}
        seenDisplayNames = {}
        for cropName, cropData in pairs(self.crops) do
            tryAddCrop(cropName, cropData, false)
        end
    end

    -- Fallback 2: Generic query without vehicle instance (documentation / preview)
    if #names == 0 and not vehicle then
        seenCanonical = {}
        seenDisplayNames = {}
        for cropName, cropData in pairs(self.crops) do
            if cropData.machineType == machineType then
                local canonical = self:getCanonicalCropName(cropName)
                if not self.validMapCrops or self.validMapCrops[cropName] or self.validMapCrops[canonical] then
                    if not seenCanonical[canonical] then
                        local displayName = self:getCropDisplayName(canonical):lower()
                        if displayName == "" or not seenDisplayNames[displayName] then
                            seenCanonical[canonical] = true
                            if displayName ~= "" then
                                seenDisplayNames[displayName] = true
                            end
                            table.insert(names, canonical)
                        end
                    end
                end
            end
        end
    end

    -- Sort alphabetically by localized display name
    table.sort(names, function(a, b)
        local nameA = self:getCropDisplayName(a):lower()
        local nameB = self:getCropDisplayName(b):lower()
        return nameA < nameB
    end)

    return names
end

-- EN: Calculates a preview of total crop loss for arbitrary settings without applying them.
--     Used in the calibration GUI to show color-coded feedback before the player commits.
--     Loss = 0.15% per unit of deviation above tolerance, capped at 25%.
-- UA: Розраховує попередній перегляд загальних втрат врожаю для довільних налаштувань без їх застосування.
--     Використовується в GUI калібрування для кольорового зворотного зв'язку до підтвердження гравцем.
--     Втрати = 0.15% за одиницю відхилення понад допуск, обмежено до 25%.
function RHM_CombineSettingsDatabase:calcSettingsLossPreview(cropName, settings, context)
    local template = self:getSettingsForCrop(cropName, context)
    if not template then return 0, {} end

    local totalPenalty = 0
    local warnings = {}

    for paramName, paramData in pairs(template) do
        if paramName ~= "concave" or template.feeder == nil then
            local val = settings[paramName]
            if type(paramData) == "table" and val and paramData.optimal then
                local diff = math.abs(val - paramData.optimal)
                local tol = paramData.tolerance or 5
                if diff > tol then
                    local penalty = (diff - tol) * 0.15  -- 0.15% loss per unit above tolerance
                    totalPenalty = totalPenalty + penalty
                    table.insert(warnings, {
                        param = paramName,
                        current = val,
                        optimal = paramData.optimal,
                        diff = diff,
                        penalty = penalty,
                    })
                end
            end
        end
    end

    return math.min(totalPenalty, 25.0), warnings  -- cap at 25%
end

---EN: Single-source crop physical passport (fragility, buoyancy, chaffK, toughness) for all vanilla and modded crops.
---UA: Єдиний фізичний паспорт культури (крихкість, летючість, полова, міцність) для всіх ванільних та модових культур.
function RHM_CombineSettingsDatabase:getCropPhysicalPassport(cropName, densityKgL, hasStraw)
    local n = (cropName and string.upper(cropName)) or ""
    local dens = (type(densityKgL) == "number" and densityKgL > 0.05) and densityKgL or 0.75
    if n:find("SOY", 1, true) or n:find("PEA", 1, true) or n:find("BEAN", 1, true)
        or n:find("LENTIL", 1, true) or n:find("CHICKPEA", 1, true) then
        return 1.55, 0.70, 0.90, 0.90
    elseif n:find("CORN", 1, true) or n:find("MAIZE", 1, true) then
        return 1.45, 0.55, 0.75, 0.95
    elseif n:find("SUNFLOWER", 1, true) or n:find("SAFFLOWER", 1, true) then
        return 1.25, 1.50, 0.95, 0.85
    elseif n:find("LINSEED", 1, true) or n:find("FLAX", 1, true) then
        return 0.85, 1.55, 1.15, 1.20
    elseif n:find("POPPY", 1, true) then
        return 0.85, 1.60, 1.15, 0.80
    elseif n:find("CANOLA", 1, true) or n:find("RAPESEED", 1, true) or n:find("MUSTARD", 1, true)
        or n:find("GRASS_SEED", 1, true) or n:find("CLOVER", 1, true) then
        return 0.85, 1.60, 1.15, 0.85
    elseif n:find("HEMP", 1, true) then
        return 0.95, 1.20, 1.10, 1.15
    elseif n:find("RICE", 1, true) then
        return 1.35, 0.90, 1.10, 1.20
    elseif n:find("BARLEY", 1, true) then
        return 1.00, 1.12, 1.05, 1.15
    elseif n:find("BUCKWHEAT", 1, true) then
        return 1.20, 1.15, 1.15, 0.90
    elseif n:find("OAT", 1, true) then
        return 0.85, 1.35, 1.15, 0.90
    elseif n:find("SORGHUM", 1, true) then
        return 1.05, 0.92, 1.00, 1.00
    elseif hasStraw then
        return 1.00, math.max(0.75, math.min(1.30, 0.78 / math.max(0.35, dens))), 1.05, 1.00
    end
    local frag = (dens >= 0.74) and 1.15 or 0.95
    local buoy = math.max(0.65, math.min(1.55, 0.72 / math.max(0.30, dens)))
    return frag, buoy, 1.00, 1.00
end

---EN: Returns the conservative built-in factory starting preset for a crop (dry physical baseline).
---    Deliberately tuned for average fields (~0.3% loss, Class 2 (0%) on clean field, safe from jamming).
---UA: Повертає консервативний вбудований заводський пресет для культури (суха фізична база).
---    Розрахований на середнє поле (~0.3% втрат, Клас 2 (0%) на чистому полі, безпечно щодо забивання).
function RHM_CombineSettingsDatabase:getFactoryPresetForCrop(cropName, context)
    local canonical = self:getCanonicalCropName(cropName) or cropName
    local mType = (context and context.machineType)
    if not mType and self.crops[canonical] then
        mType = self.crops[canonical].machineType
    end
    mType = mType or "grain"
    self._factoryCtx = self._factoryCtx or {}
    local fCtx = self._factoryCtx
    fCtx.machineType = mType
    fCtx.skipEnvOffsets = true
    fCtx.fillType = context and context.fillType or nil
    fCtx.fruitType = context and context.fruitType or nil
    fCtx.isPickup = context and context.isPickup or nil

    local base = self:getSettingsForCrop(canonical, fCtx)
    if not base then return nil end

    local function cl(v)
        return math.max(5, math.min(95, math.floor(v + 0.5)))
    end

    local r = (base.rotor and base.rotor.optimal) or 50
    local c = (base.feeder and base.feeder.optimal) or (base.concave and base.concave.optimal) or 50
    local f = (base.fan and base.fan.optimal) or 50

    if mType == "grain" then
        local u = (base.upperSieve and base.upperSieve.optimal) or 50
        local l = (base.lowerSieve and base.lowerSieve.optimal) or 30
        local cVal = cl(c + 3)
        return {
            rotor = cl(r - 2),
            feeder = cVal,
            concave = cVal,
            fan = cl(f - 4),
            upperSieve = cl(u + 2),
            lowerSieve = cl(l + 4),
            targetEngineLoad = 90,
        }
    elseif mType == "root" or mType == "grape" or mType == "olive" then
        local cVal = cl(c)
        return {
            rotor = cl(r - 2),
            feeder = cVal,
            concave = cVal,
            fan = cl(f - 3),
            targetEngineLoad = 90,
        }
    else
        local cVal = cl(c)
        return {
            rotor = cl(r - 2),
            feeder = cVal,
            concave = cVal,
            fan = cl(f - 2),
            targetEngineLoad = 90,
        }
    end
end

-- EN: Checks if a parameter value is within the allowed range (min-max) for the crop.
--     Values outside this range are physically unrealistic and blocked by the GUI.
-- UA: Перевіряє чи значення параметру знаходиться в допустимому діапазоні (min-max) для культури.
--     Значення поза цим діапазоном є фізично нереалістичними і блокуються GUI.
function RHM_CombineSettingsDatabase:isValueValid(cropName, paramName, value, context)
    local settings = self:getSettingsForCrop(cropName, context)
    if not settings or not settings[paramName] then
        return false
    end

    local param = settings[paramName]
    return value >= param.min and value <= param.max
end

rhm_log("[OK] RHM_CombineSettingsDatabase loaded with " .. #RHM_CombineSettingsDatabase:getAllCropNames() .. " crops")
