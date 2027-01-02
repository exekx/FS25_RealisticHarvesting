-- ============================================================================
-- RH_MoistureSystem.lua
-- Realistic Harvesting Mod - Native 3-Layer Harvesting Moisture Engine (FS25)
-- ============================================================================
-- EN: Server-authoritative harvesting moisture simulation built on native
--     GIANTS Engine 10 weather, terrain, and soil data.
--     Models three physically distinct moisture layers:
--       1. strawWetness      (0..1) - Fast surface dew & precipitation on stalks/swaths
--       2. cropRainRetention (0..1) - Medium-inertia internal grain/seed rain retention
--       3. soilWetness       (0..1) - Slow subsurface arable-layer soil moisture
--     Combines weather state with cached 8x8m spatial microclimate sampling
--     (local relief hollows/hilltops, N/S slope aspect, per-field seed,
--     smooth 2D noise, and optional Precision Farming soil texture).
-- UA: Серверно-авторитативна система симуляції вологості для жнив на базі
--     нативних даних погоди, рельєфу та ґрунту GIANTS Engine 10.
--     Моделює три фізично окремі шари вологості:
--       1. strawWetness      (0..1) - Швидка роса та поверхнева волога стебла/соломи
--       2. cropRainRetention (0..1) - Внутрішнє утримання дощової вологи зерном
--       3. soilWetness       (0..1) - Повільна вологість орного шару ґрунту
--     Поєднує погодну динаміку з кешованою просторовою мікрокліматикою 8x8 м
--     (низини/пагорби, схили Пн/Пд, зсув поля, 2D-шум, опційний тип ґрунту PF).
-- ============================================================================

RH_MoistureSystem = {}
local RH_MoistureSystem_mt = Class(RH_MoistureSystem)

RH_MoistureSystem.MODE_GRAIN   = "grain"
RH_MoistureSystem.MODE_SOIL    = "soil"
RH_MoistureSystem.MODE_SURFACE = "surface"
RH_MoistureSystem.MODE_FORAGE  = "forage"
RH_MoistureSystem.MODE_WINDROW = "windrow"

RH_MoistureSystem.SOIL_FROZEN  = "frozen"
RH_MoistureSystem.SOIL_DRY     = "dry"
RH_MoistureSystem.SOIL_OPTIMAL = "optimal"
RH_MoistureSystem.SOIL_STICKY  = "sticky"
RH_MoistureSystem.SOIL_MUDDY   = "muddy"

RH_MoistureSystem.SITE_CELL_M = 8.0
RH_MoistureSystem.SITE_CACHE_MAX = 12000

-- Concentric terrain relief rings: { radiusMeters, weight }
local RELIEF_RINGS = {
    { 15.0, 0.50 },
    { 45.0, 0.35 },
    { 90.0, 0.15 },
}

-- Precomputed unit circle directions (8 compass points) to avoid trig in cache-miss loops
local RING_DIRS = {}
for i = 0, 7 do
    local a = i * (math.pi * 0.25)
    RING_DIRS[i + 1] = { math.cos(a), math.sin(a) }
end

-- Soil type moisture retention & adhesion multipliers (indexed 1..4 from Precision Farming soilMap)
-- 1 = Loamy Sand (drains fast), 2 = Sandy Loam, 3 = Loam (baseline), 4 = Silty Clay (holds water)
local SOIL_TYPE_OFFSET_PCT = {
    [0] =  0.0, -- No PF soil map (standard loam baseline)
    [1] = -3.2, -- Loamy Sand
    [2] = -1.2, -- Sandy Loam
    [3] =  0.5, -- Loam
    [4] =  3.4, -- Silty Clay
}

-- Dry hardpan clod resistance factor by soil texture (0 = no PF / Loam baseline)
local SOIL_CLOD_FACTOR = {
    [0] = 1.00, -- No PF soil map (standard loam baseline)
    [1] = 0.45, -- Loamy Sand (friable)
    [2] = 0.75, -- Sandy Loam
    [3] = 1.00, -- Loam
    [4] = 1.35, -- Silty Clay (hard baked clods)
}

-- Seasonal daylight curve parameters by calendar month (1=Jan..12=Dec): { sunrise, sunset, peak }
-- Crop moisture profiles across all FS25 harvester categories.
-- base        = dry midday baseline moisture (%)
-- limit       = acceptable upper harvest moisture limit (%)
-- minDry      = lower optimal threshold (%) before over-dry shatter / clod breakage applies
-- dryDrop     = max percentage points dropped at drynessIndex = 1.0 (when surface dew is absent)
-- dryLossRate = crop sensitivity factor for over-dry shatter / breakage losses
-- rain        = max percentage points added at cropRainRetention = 1.0
-- dew         = max percentage points added at strawWetness = 1.0 (morning dew / wet stalks)
RH_MoistureSystem.CROP_PROFILES = {
    -- 1. Cereals
    WHEAT           = { mode = "grain",   base = 12.4, limit = 14.5, minDry = 10.5, dryDrop = 3.1, dryLossRate = 0.75, rain = 6.5, dew = 4.6 },
    BARLEY          = { mode = "grain",   base = 12.3, limit = 14.5, minDry = 10.5, dryDrop = 3.2, dryLossRate = 0.90, rain = 6.5, dew = 4.6 },
    OAT             = { mode = "grain",   base = 12.5, limit = 14.5, minDry = 10.5, dryDrop = 3.2, dryLossRate = 0.90, rain = 6.2, dew = 4.5 },
    RYE             = { mode = "grain",   base = 12.5, limit = 14.5, minDry = 10.5, dryDrop = 3.1, dryLossRate = 0.75, rain = 6.2, dew = 4.5 },
    TRITICALE       = { mode = "grain",   base = 12.5, limit = 14.5, minDry = 10.5, dryDrop = 3.1, dryLossRate = 0.75, rain = 6.2, dew = 4.5 },
    SPELT           = { mode = "grain",   base = 12.5, limit = 14.5, minDry = 10.5, dryDrop = 3.1, dryLossRate = 0.75, rain = 5.8, dew = 4.3 },
    SORGHUM         = { mode = "grain",   base = 12.5, limit = 14.5, minDry = 10.5, dryDrop = 3.1, dryLossRate = 0.75, rain = 5.8, dew = 4.3 },
    MILLET          = { mode = "grain",   base = 12.2, limit = 14.0, minDry = 10.0, dryDrop = 3.0, dryLossRate = 0.90, rain = 5.4, dew = 4.2 },
    BUCKWHEAT       = { mode = "grain",   base = 12.5, limit = 14.5, minDry = 10.5, dryDrop = 3.2, dryLossRate = 0.90, rain = 5.8, dew = 4.3 },

    -- 2. Oilseeds (narrow dry window)
    CANOLA          = { mode = "grain",   base =  7.8, limit =  9.5, minDry =  6.5, dryDrop = 2.6, dryLossRate = 1.35, rain = 5.2, dew = 3.4 },
    SUNFLOWER       = { mode = "grain",   base =  8.5, limit = 10.5, minDry =  6.5, dryDrop = 2.7, dryLossRate = 1.00, rain = 5.4, dew = 3.6 },
    SAFFLOWER       = { mode = "grain",   base =  8.3, limit = 10.0, minDry =  6.5, dryDrop = 2.7, dryLossRate = 1.00, rain = 5.2, dew = 3.5 },
    LINSEED         = { mode = "grain",   base =  7.8, limit =  9.5, minDry =  6.5, dryDrop = 2.6, dryLossRate = 1.35, rain = 5.2, dew = 3.4 },
    POPPY           = { mode = "grain",   base =  7.8, limit =  9.5, minDry =  6.5, dryDrop = 2.6, dryLossRate = 1.35, rain = 5.2, dew = 3.4 },
    MUSTARD         = { mode = "grain",   base =  7.8, limit =  9.5, minDry =  6.5, dryDrop = 2.6, dryLossRate = 1.35, rain = 5.2, dew = 3.4 },
    CAMELINA        = { mode = "grain",   base =  7.8, limit =  9.5, minDry =  6.5, dryDrop = 2.6, dryLossRate = 1.35, rain = 5.2, dew = 3.4 },
    HEMP            = { mode = "grain",   base =  9.2, limit = 11.0, minDry =  7.5, dryDrop = 2.4, dryLossRate = 0.75, rain = 5.2, dew = 3.8 },

    -- 3. Pulses / Legumes
    SOYBEAN         = { mode = "grain",   base = 11.8, limit = 13.5, minDry = 10.0, dryDrop = 3.2, dryLossRate = 1.15, rain = 5.8, dew = 4.1 },
    PEA             = { mode = "grain",   base = 12.5, limit = 14.5, minDry = 10.5, dryDrop = 3.2, dryLossRate = 1.15, rain = 5.6, dew = 4.3 },
    BEANS           = { mode = "grain",   base = 12.5, limit = 14.5, minDry = 10.5, dryDrop = 3.2, dryLossRate = 1.15, rain = 5.6, dew = 4.3 },
    LUPIN           = { mode = "grain",   base = 12.5, limit = 14.5, minDry = 10.5, dryDrop = 3.2, dryLossRate = 1.15, rain = 5.6, dew = 4.3 },
    LENTIL          = { mode = "grain",   base = 12.2, limit = 14.0, minDry = 10.0, dryDrop = 3.2, dryLossRate = 1.15, rain = 5.2, dew = 4.0 },
    CHICKPEA        = { mode = "grain",   base = 12.2, limit = 14.0, minDry = 10.0, dryDrop = 3.2, dryLossRate = 1.15, rain = 5.2, dew = 4.0 },
    QUINOA          = { mode = "grain",   base = 10.8, limit = 12.5, minDry =  9.0, dryDrop = 2.8, dryLossRate = 0.95, rain = 4.8, dew = 3.6 },

    -- 4. High-moisture grain crops
    MAIZE           = { mode = "grain",   base = 19.2, limit = 22.0, minDry = 13.0, dryDrop = 7.2, dryLossRate = 0.55, rain = 7.0, dew = 4.2 },
    RICE            = { mode = "grain",   base = 17.2, limit = 19.5, minDry = 14.0, dryDrop = 4.2, dryLossRate = 0.90, rain = 5.2, dew = 3.6 },
    RICELONGGRAIN   = { mode = "grain",   base = 17.2, limit = 19.5, minDry = 14.0, dryDrop = 4.2, dryLossRate = 0.90, rain = 5.2, dew = 3.6 },
    RICE_LONG_GRAIN = { mode = "grain",   base = 17.2, limit = 19.5, minDry = 14.0, dryDrop = 4.2, dryLossRate = 0.90, rain = 5.2, dew = 3.6 },
    GRASS_SEED      = { mode = "grain",   base = 10.0, limit = 12.0, minDry =  8.0, dryDrop = 2.6, dryLossRate = 1.00, rain = 5.0, dew = 3.5 },

    -- 5. Subterranean root crops (driven by subsurface soil moisture layer)
    SUGARBEET       = { mode = "soil",    base = 18.0, limit = 22.0, minDry = 14.0, dryDrop = 0.0, dryLossRate = 0.40, rain = 0.0, dew = 0.0 },
    BEETROOT        = { mode = "soil",    base = 18.0, limit = 22.0, minDry = 14.0, dryDrop = 0.0, dryLossRate = 0.40, rain = 0.0, dew = 0.0 },
    POTATO          = { mode = "soil",    base = 17.0, limit = 20.0, minDry = 14.0, dryDrop = 0.0, dryLossRate = 0.50, rain = 0.0, dew = 0.0 },
    CARROT          = { mode = "soil",    base = 17.0, limit = 20.0, minDry = 14.5, dryDrop = 0.0, dryLossRate = 0.65, rain = 0.0, dew = 0.0 },
    PARSNIP         = { mode = "soil",    base = 17.0, limit = 20.0, minDry = 14.5, dryDrop = 0.0, dryLossRate = 0.65, rain = 0.0, dew = 0.0 },
    ONION           = { mode = "soil",    base = 16.0, limit = 18.5, minDry = 11.5, dryDrop = 0.0, dryLossRate = 0.25, rain = 0.0, dew = 0.0 },
    PEANUT          = { mode = "soil",    base = 16.0, limit = 19.5, minDry = 11.5, dryDrop = 0.0, dryLossRate = 0.25, rain = 0.0, dew = 0.0 },

    -- 6. Surface vegetables & specialty foliage (driven by surface dew/rain, no underground digging)
    SPINACH         = { mode = "surface", base = 15.0, limit = 19.0, minDry = 11.5, dryDrop = 4.2, dryLossRate = 0.45, rain = 8.0, dew = 4.5 },
    GREENBEAN       = { mode = "surface", base = 15.0, limit = 18.5, minDry = 11.5, dryDrop = 4.2, dryLossRate = 0.45, rain = 7.5, dew = 4.0 },
    CABBAGE         = { mode = "surface", base = 15.0, limit = 19.0, minDry = 11.5, dryDrop = 4.2, dryLossRate = 0.45, rain = 7.5, dew = 4.0 },
    LAVENDER        = { mode = "surface", base = 13.5, limit = 16.5, minDry = 10.0, dryDrop = 4.0, dryLossRate = 0.50, rain = 7.0, dew = 4.0 },
    TOBACCO         = { mode = "surface", base = 16.0, limit = 20.0, minDry = 11.5, dryDrop = 4.2, dryLossRate = 0.45, rain = 8.5, dew = 4.5 },

    -- 7. Forage (direct-cut standing biomass vs pre-wilted windrows)
    MAIZE_FORAGE    = { mode = "forage",  base = 63.0, limit = 70.0, minDry = 54.0, dryDrop =  9.0, dryLossRate = 0.0,  rain = 10.0, dew = 4.0 },
    GREENRYE        = { mode = "forage",  base = 66.0, limit = 74.0, minDry = 56.0, dryDrop = 10.0, dryLossRate = 0.0,  rain = 10.5, dew = 5.0 },
    GRASS           = { mode = "forage",  base = 68.0, limit = 76.0, minDry = 56.0, dryDrop = 10.0, dryLossRate = 0.0,  rain = 11.0, dew = 5.5 },
    CLOVER          = { mode = "forage",  base = 68.0, limit = 76.0, minDry = 56.0, dryDrop = 10.0, dryLossRate = 0.0,  rain = 11.0, dew = 5.5 },
    ALFALFA         = { mode = "forage",  base = 66.0, limit = 74.0, minDry = 56.0, dryDrop = 10.0, dryLossRate = 0.0,  rain = 10.5, dew = 5.0 },
    POPLAR          = { mode = "forage",  base = 46.0, limit = 54.0, minDry =  0.0, dryDrop =  0.0, dryLossRate = 0.0,  rain =  8.0, dew = 2.5 },
    GRASS_WINDROW   = { mode = "windrow", base = 32.0, limit = 42.0, minDry = 18.0, dryDrop = 12.0, dryLossRate = 0.0,  rain = 18.0, dew = 8.0 },
    DRYGRASS_WINDROW= { mode = "windrow", base = 15.0, limit = 22.0, minDry = 10.0, dryDrop =  6.0, dryLossRate = 0.25, rain = 16.0, dew = 6.5 },
    STRAW_WINDROW   = { mode = "windrow", base = 14.0, limit = 20.0, minDry =  0.0, dryDrop =  0.0, dryLossRate = 0.0,  rain = 15.0, dew = 6.0 },

    -- 8. Specialty harvesters
    COTTON          = { mode = "surface", base =  8.0, limit = 10.0, minDry = 5.5, dryDrop = 3.0, dryLossRate = 0.20, rain = 9.0, dew = 5.0 },
    SUGARCANE       = { mode = "surface", base = 18.5, limit = 24.0, minDry = 0.0, dryDrop = 0.0, dryLossRate = 0.0,  rain = 7.0, dew = 3.5 },
    GRAPE           = { mode = "surface", base = 15.0, limit = 19.0, minDry = 0.0, dryDrop = 0.0, dryLossRate = 0.0,  rain = 6.0, dew = 3.0 },
    OLIVE           = { mode = "surface", base = 15.0, limit = 19.0, minDry = 0.0, dryDrop = 0.0, dryLossRate = 0.0,  rain = 5.5, dew = 2.5 },
}

-- Ordered multi-fruit family pattern matching (more specific / forage / root patterns MUST come before generic grains)
local CROP_FAMILY_PATTERNS = {
    -- Forage / whole-crop silage (must precede RYE / MAIZE / WHEAT / BARLEY)
    { "GREENRYE",       "GREENRYE" },
    { "GREEN_RYE",      "GREENRYE" },
    { "SILAGEMAIZE",    "MAIZE_FORAGE" },
    { "MAIZE_FORAGE",   "MAIZE_FORAGE" },
    { "SILAGE",         "MAIZE_FORAGE" },
    { "FORAGE",         "MAIZE_FORAGE" },
    { "CHAFF",          "MAIZE_FORAGE" },
    { "DRYGRASS",       "DRYGRASS_WINDROW" },
    { "DRYALFALFA",     "DRYGRASS_WINDROW" },
    { "HAY",            "DRYGRASS_WINDROW" },
    { "STRAW",          "STRAW_WINDROW" },
    { "WINDROW",        "GRASS_WINDROW" },
    { "GRASS_SEED",     "GRASS_SEED" },
    { "GRASS",          "GRASS" },
    { "MEADOW",         "GRASS" },
    { "ALFALFA",        "ALFALFA" },
    { "LUCERNE",        "ALFALFA" },
    { "CLOVER",         "CLOVER" },
    { "VETCH",          "CLOVER" },
    { "POPLAR",         "POPLAR" },
    { "WOODCHIPS",      "POPLAR" },

    -- Subterranean root crops
    { "SUGARBEET",      "SUGARBEET" },
    { "BEETROOT",       "BEETROOT" },
    { "REDBEET",        "BEETROOT" },
    { "RED_BEET",       "BEETROOT" },
    { "TURNIP",         "BEETROOT" },
    { "SWEETPOTATO",    "POTATO" },
    { "SWEET_POTATO",   "POTATO" },
    { "POTATO",         "POTATO" },
    { "CARROT",         "CARROT" },
    { "PARSNIP",        "PARSNIP" },
    { "RADISH",         "CARROT" },
    { "CELERY",         "CARROT" },
    { "CHICORY",        "CARROT" },
    { "ONION",          "ONION" },
    { "GARLIC",         "ONION" },
    { "LEEK",           "ONION" },
    { "PEANUT",         "PEANUT" },
    { "SUGARCANE",      "SUGARCANE" },

    -- Surface vegetables & specialty crops
    { "SPINACH",        "SPINACH" },
    { "GREENBEAN",      "GREENBEAN" },
    { "GREEN_BEAN",     "GREENBEAN" },
    { "STRINGBEAN",     "GREENBEAN" },
    { "CABBAGE",        "CABBAGE" },
    { "LETTUCE",        "SPINACH" },
    { "LAVENDER",       "LAVENDER" },
    { "TOBACCO",        "TOBACCO" },
    { "COTTON",         "COTTON" },
    { "GRAPE",          "GRAPE" },
    { "OLIVE",          "OLIVE" },

    -- Cereals, oilseeds & pulses
    { "BUCKWHEAT",      "BUCKWHEAT" },
    { "SOY",            "SOYBEAN" },
    { "CHICKPEA",       "CHICKPEA" },
    { "MILLET",         "MILLET" },
    { "QUINOA",         "QUINOA" },
    { "SAFFLOWER",      "SAFFLOWER" },
    { "LINSEED",        "LINSEED" },
    { "FLAX",           "LINSEED" },
    { "CAMELINA",       "CAMELINA" },
    { "LENTIL",         "LENTIL" },
    { "LUPIN",          "LUPIN" },
    { "FABA",           "BEANS" },
    { "BEAN",           "BEANS" },
    { "PEA",            "PEA" },
    { "POPPY",          "POPPY" },
    { "MUSTARD",        "MUSTARD" },
    { "HEMP",           "HEMP" },
    { "SPELT",          "SPELT" },
    { "EMMER",          "SPELT" },
    { "EINKORN",        "SPELT" },
    { "TRITICALE",      "TRITICALE" },
    { "RYE",            "RYE" },
    { "WHEAT",          "WHEAT" },
    { "DURUM",          "WHEAT" },
    { "BARLEY",         "BARLEY" },
    { "OAT",            "OAT" },
    { "CANOLA",         "CANOLA" },
    { "RAPE",           "CANOLA" },
    { "MAIZE",          "MAIZE" },
    { "CORN",           "MAIZE" },
    { "SUNFLOWER",      "SUNFLOWER" },
    { "SORGHUM",        "SORGHUM" },
    { "RICE",           "RICE" },
}

local DEFAULT_GRAIN_PROFILE   = { mode = "grain",   base = 12.4, limit = 14.5, minDry = 10.5, dryDrop = 3.1, dryLossRate = 0.75, rain = 6.2, dew = 4.5 }
local DEFAULT_SOIL_PROFILE    = { mode = "soil",    base = 17.5, limit = 21.0, minDry = 14.0, dryDrop = 0.0, dryLossRate = 0.45, rain = 0.0, dew = 0.0 }
local DEFAULT_SURFACE_PROFILE = { mode = "surface", base = 15.0, limit = 19.0, minDry = 11.5, dryDrop = 4.0, dryLossRate = 0.40, rain = 7.5, dew = 4.0 }
local DEFAULT_FORAGE_PROFILE  = { mode = "forage",  base = 65.0, limit = 73.0, minDry = 55.0, dryDrop = 9.0, dryLossRate = 0.0,  rain = 10.0, dew = 4.5 }
local DEFAULT_WINDROW_PROFILE = { mode = "windrow", base = 30.0, limit = 40.0, minDry =  0.0, dryDrop = 6.0, dryLossRate = 0.0,  rain = 17.0, dew = 7.5 }
local PEA_SURFACE_PROFILE     = { mode = "surface", base = 15.0, limit = 18.5, minDry = 11.5, dryDrop = 4.0, dryLossRate = 0.45, rain = 7.5, dew = 4.0 }
local CLOVER_SEED_PROFILE     = { mode = "grain",   base = 10.0, limit = 12.0, minDry =  8.0, dryDrop = 2.6, dryLossRate = 1.00, rain = 5.0, dew = 3.5 }

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- Deterministic value hash in [-1.0, 1.0] without any table allocation
local function cellHash(ix, iz, seed)
    local h = (ix * 73856093 + iz * 19349663 + seed * 83492791) % 2147483647
    h = (h * 48271) % 2147483647
    h = (h * 48271) % 2147483647
    return (h % 20001) * 0.0001 - 1.0
end

local function smoothNoise2D(x, z, cellSize, seed)
    local fx = x / cellSize
    local fz = z / cellSize
    local ix = math.floor(fx)
    local iz = math.floor(fz)
    local tx = fx - ix
    local tz = fz - iz
    tx = tx * tx * (3.0 - 2.0 * tx)
    tz = tz * tz * (3.0 - 2.0 * tz)
    local h00 = cellHash(ix, iz, seed)
    local h10 = cellHash(ix + 1, iz, seed)
    local h01 = cellHash(ix, iz + 1, seed)
    local h11 = cellHash(ix + 1, iz + 1, seed)
    local a = h00 + (h10 - h00) * tx
    local b = h01 + (h11 - h01) * tx
    return a + (b - a) * tz
end

-- Multi-scale organic spatial microclimate contours (190m macro + 78m meso + 26m micro)
local function computeSpatialNoise(x, z)
    return smoothNoise2D(x, z, 190.0, 7) * 0.90
         + smoothNoise2D(x, z, 78.0, 17) * 0.55
         + smoothNoise2D(x, z, 26.0, 31) * 0.08
end

local function farmlandSeedOffset(farmlandId)
    if type(farmlandId) ~= "number" or farmlandId <= 0 then
        return 0.0
    end
    local h = (farmlandId * 7919 + 104729) % 1000
    h = (h * 613 + farmlandId * 31) % 1000
    -- Deterministic field microclimate bias in [-0.35, +0.40]
    return -0.35 + (0.75 * (h / 999.0))
end

local function getTerrainRootNode()
    if g_currentMission and g_currentMission.terrainRootNode then
        return g_currentMission.terrainRootNode
    end
    return g_terrainNode
end

function RH_MoistureSystem.new()
    local self = setmetatable({}, RH_MoistureSystem_mt)

    -- Authoritative 3-layer moisture state (0.0 .. 1.0)
    self.strawWetness = 0.15
    self.cropRainRetention = 0.0
    self.soilWetness = 0.24 -- ~18% comfortable dry-optimal baseline
    self.drynessIndex = 0.0 -- 0..1 accumulated drought / over-dry state
    self.soilFrost = 0.0    -- 0..1 thermal-inertia topsoil freezing state

    self.isInitialized = false
    self.loadedFromSave = false
    self.lastGameMinutes = nil

    -- Update & MP broadcast pacing
    self.updateAccumMs = 0
    self.updateIntervalMs = 500
    self.clientSensorAccumMs = 0
    self._clientSensorsSeeded = false
    self.syncAccumMs = 0
    self.syncIntervalMs = 5000
    self.lastSyncedStraw = -1
    self.lastSyncedGrain = -1
    self.lastSyncedSoil = -1
    self.lastSyncedDryness = -1
    self.lastSyncedFrost = -1

    -- Stored trailer / container moisture records keyed by vehicle.uniqueId
    self.containerMoisture = {}
    -- Client-side replicated container moisture records keyed by native NetworkUtil objectId
    self.clientContainerMoistureByNetId = {}

    -- Cached environmental trend snapshot (updated every simulation tick)
    self.lastPrecipIntensity = 0.0
    self.lastIsRaining = false
    self.lastTempC = 18.0
    self.lastWindSpeed = 2.5
    self.lastWeatherType = nil
    self.lastStrawDeltaPerHour = 0.0
    self.lastGrainDeltaPerHour = 0.0
    self.lastSoilDeltaPerHour = 0.0

    -- Spatial microclimate cache (8x8m cells)
    self.siteCache = {}
    self.siteCacheCount = 0

    -- Cached crop profile lookup by normalized uppercase key
    self.profileCache = {}
    self._engineCategoryBuilt = false
    self._engineGrainSet = {}
    self._engineForageSet = {}

    -- Reusable output buffer for zero-allocation queries
    self._scratchSample = {}

    return self
end

function RH_MoistureSystem:delete()
    self.siteCache = {}
    self.siteCacheCount = 0
    self.profileCache = {}
    self.containerMoisture = {}
    self.clientContainerMoistureByNetId = {}
    self._engineCategoryBuilt = false
    self._engineGrainSet = {}
    self._engineForageSet = {}
end

---EN: Seeds initial moisture layers from native FS25 weather sensors on first run (no saved XML yet).
---UA: Ініціалізує початкові шари вологості з нативних сенсорів погоди FS25 при першому запуску.
function RH_MoistureSystem:broadcastState()
    if g_server == nil or RH_MoistureSyncEvent == nil then
        return
    end
    self.lastSyncedStraw = self.strawWetness
    self.lastSyncedGrain = self.cropRainRetention
    self.lastSyncedSoil = self.soilWetness
    self.lastSyncedDryness = self.drynessIndex or 0.0
    self.lastSyncedFrost = self.soilFrost or 0.0
    g_server:broadcastEvent(RH_MoistureSyncEvent.new(
        self.strawWetness, self.cropRainRetention, self.soilWetness,
        self.lastStrawDeltaPerHour, self.lastGrainDeltaPerHour, self.lastSoilDeltaPerHour,
        self.drynessIndex or 0.0, self.soilFrost or 0.0
    ))
end

local getVehicleNetObjId = RH_VehicleUtil.getNetObjId
local findVehicleByUniqueId = RH_VehicleUtil.findVehicleByUniqueId

function RH_MoistureSystem:sendInitialStateToClient(connection)
    if connection == nil or RH_MoistureSyncEvent == nil then
        return
    end
    connection:sendEvent(RH_MoistureSyncEvent.new(
        self.strawWetness, self.cropRainRetention, self.soilWetness,
        self.lastStrawDeltaPerHour, self.lastGrainDeltaPerHour, self.lastSoilDeltaPerHour,
        self.drynessIndex or 0.0, self.soilFrost or 0.0
    ))
    if RH_ContainerMoistureEvent ~= nil and self.containerMoisture ~= nil then
        self:pruneContainerMoisture()
        local batch = {}
        for uid, entry in pairs(self.containerMoisture) do
            if type(entry) == "table" and (entry.moisture or 0) > 0 then
                local veh = findVehicleByUniqueId(uid)
                local netId = getVehicleNetObjId(veh)
                if netId ~= nil and netId > 0 then
                    table.insert(batch, {
                        netObjId = netId,
                        moisture = entry.moisture,
                        fillType = entry.fillType or 0
                    })
                end
            end
        end
        if #batch > 0 then
            connection:sendEvent(RH_ContainerMoistureEvent.new(batch))
        end
    end
end

function RH_MoistureSystem:applySyncedState(strawWetness, cropRainRetention, soilWetness, strawDelta, grainDelta, soilDelta, drynessIndex, soilFrost)
    self.strawWetness = clamp(tonumber(strawWetness) or 0.0, 0.0, 1.0)
    self.cropRainRetention = clamp(tonumber(cropRainRetention) or 0.0, 0.0, 1.0)
    self.soilWetness = clamp(tonumber(soilWetness) or 0.24, 0.0, 1.0)
    if type(strawDelta) == "number" then
        self.lastStrawDeltaPerHour = strawDelta
    end
    if type(grainDelta) == "number" then
        self.lastGrainDeltaPerHour = grainDelta
    end
    if type(soilDelta) == "number" then
        self.lastSoilDeltaPerHour = soilDelta
    end
    if type(drynessIndex) == "number" then
        self.drynessIndex = clamp(drynessIndex, 0.0, 1.0)
    end
    if type(soilFrost) == "number" then
        self.soilFrost = clamp(soilFrost, 0.0, 1.0)
    end
    if not self._clientSensorsSeeded and RH_MoistureSystem.isNativeWeatherReady() then
        self._clientSensorsSeeded = true
        local precip, isRaining, tempC, weatherType, windSpeed = RH_MoistureWeatherSim.readNativeWeatherSensors()
        self.lastPrecipIntensity = precip
        self.lastIsRaining = isRaining
        self.lastTempC = tempC
        self.lastWindSpeed = windSpeed
        self.lastWeatherType = weatherType
    end
    self.isInitialized = true
    local mm = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mm ~= nil and mm.onMoistureStateChanged ~= nil then
        mm:onMoistureStateChanged()
    end
end


function RH_MoistureSystem:applySyncedContainerMoisture(uniqueId, moisturePct, fillTypeIdx, vehicleObj)
    if type(uniqueId) ~= "string" or uniqueId == "" then
        return
    end
    self.containerMoisture = self.containerMoisture or {}
    local m = tonumber(moisturePct) or 0.0
    local ft = tonumber(fillTypeIdx) or 0
    local veh = vehicleObj or findVehicleByUniqueId(uniqueId)
    if m <= 0.01 then
        self.containerMoisture[uniqueId] = nil
        if veh ~= nil then
            veh.rhStoredMoisturePct = nil
        end
    else
        self.containerMoisture[uniqueId] = {
            moisture = m,
            fillType = ft
        }
        if veh ~= nil then
            veh.rhStoredMoisturePct = m
        end
    end
end

function RH_MoistureSystem:applySyncedContainerMoistureByNetId(netObjId, moisturePct, fillTypeIdx)
    if netObjId == nil or netObjId <= 0 then
        return
    end
    self.clientContainerMoistureByNetId = self.clientContainerMoistureByNetId or {}
    self.containerMoisture = self.containerMoisture or {}
    local m = tonumber(moisturePct) or 0.0
    local ft = tonumber(fillTypeIdx) or 0
    if m <= 0.01 then
        self.clientContainerMoistureByNetId[netObjId] = nil
    else
        self.clientContainerMoistureByNetId[netObjId] = {
            moisture = m,
            fillType = ft
        }
    end
    local veh = (NetworkUtil ~= nil and NetworkUtil.getObject ~= nil) and NetworkUtil.getObject(netObjId) or nil
    if veh ~= nil then
        veh.rhStoredMoisturePct = (m > 0.01) and m or nil
        if type(veh.uniqueId) == "string" and veh.uniqueId ~= "" then
            if m <= 0.01 then
                self.containerMoisture[veh.uniqueId] = nil
            else
                self.containerMoisture[veh.uniqueId] = {
                    moisture = m,
                    fillType = ft
                }
            end
        end
    end
end

function RH_MoistureSystem:setContainerMoisture(uniqueId, moisturePct, fillTypeIdx, shouldBroadcast, vehicleObj)
    if type(uniqueId) ~= "string" or uniqueId == "" then
        return
    end
    local m = tonumber(moisturePct) or 0.0
    local ft = tonumber(fillTypeIdx) or 0
    self:applySyncedContainerMoisture(uniqueId, m, ft, vehicleObj)
    if shouldBroadcast and g_server ~= nil and RH_ContainerMoistureEvent ~= nil then
        local veh = vehicleObj or findVehicleByUniqueId(uniqueId)
        local netId = getVehicleNetObjId(veh)
        if netId ~= nil and netId > 0 then
            g_server:broadcastEvent(RH_ContainerMoistureEvent.new(netId, m, ft))
        end
    end
end

function RH_MoistureSystem:getContainerMoisture(uniqueId)
    if type(uniqueId) ~= "string" or uniqueId == "" or self.containerMoisture == nil then
        return nil, nil
    end
    local entry = self.containerMoisture[uniqueId]
    if type(entry) == "table" and (entry.moisture or 0) > 0.01 then
        return entry.moisture, entry.fillType
    end
    return nil, nil
end

function RH_MoistureSystem:getContainerMoistureForVehicle(vehicle)
    if vehicle == nil then
        return nil, nil
    end
    local m, ft = self:getContainerMoisture(vehicle.uniqueId)
    if m ~= nil then
        return m, ft
    end
    local netId = getVehicleNetObjId(vehicle)
    if netId ~= nil and self.clientContainerMoistureByNetId ~= nil then
        local entry = self.clientContainerMoistureByNetId[netId]
        if type(entry) == "table" and (entry.moisture or 0) > 0.01 then
            return entry.moisture, entry.fillType
        end
    end
    return nil, nil
end

function RH_MoistureSystem:clearContainerMoistureForVehicle(vehicle, shouldBroadcast)
    if vehicle == nil then
        return
    end
    vehicle.rhStoredMoisturePct = nil
    local netId = getVehicleNetObjId(vehicle)
    if netId ~= nil and self.clientContainerMoistureByNetId ~= nil then
        self.clientContainerMoistureByNetId[netId] = nil
    end
    if type(vehicle.uniqueId) == "string" and vehicle.uniqueId ~= "" then
        self:setContainerMoisture(vehicle.uniqueId, 0, 0, shouldBroadcast, vehicle)
    end
end

function RH_MoistureSystem:pruneContainerMoisture()
    if self.containerMoisture == nil then
        return
    end
    local vehicles = (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
        or (g_currentMission and g_currentMission.vehicles)
    if vehicles == nil then
        return
    end
    local byUid = {}
    for _, v in ipairs(vehicles) do
        if v ~= nil and type(v.uniqueId) == "string" and v.uniqueId ~= "" then
            byUid[v.uniqueId] = v
        end
    end
    for uid, _ in pairs(self.containerMoisture) do
        local veh = byUid[uid]
        local keep = false
        if veh ~= nil and veh.getFillUnits ~= nil then
            local fus = veh:getFillUnits()
            if fus ~= nil then
                for _, fu in ipairs(fus) do
                    if fu ~= nil and (fu.fillLevel or 0) > 1.0 and fu.fillType ~= nil and fu.fillType ~= FillType.UNKNOWN then
                        local ftDesc = g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex and g_fillTypeManager:getFillTypeNameByIndex(fu.fillType)
                        if ftDesc ~= nil and ftDesc ~= "DIESEL" and ftDesc ~= "DEF" and ftDesc ~= "AIR" and ftDesc ~= "ELECTRICCHARGE" then
                            keep = true
                            break
                        end
                    end
                end
            end
        end
        if not keep then
            self.containerMoisture[uid] = nil
            if veh ~= nil then
                veh.rhStoredMoisturePct = nil
            end
        end
    end
end

-- ============================================================================
-- CROP PROFILE RESOLUTION (MULTI-FRUIT READY)
-- ============================================================================

function RH_MoistureSystem:ensureEngineCategorySets()
    if self._engineCategoryBuilt then
        return
    end
    if g_fruitTypeManager == nil or g_fruitTypeManager.getFruitTypeIndicesByCategoryNames == nil then
        return
    end
    self._engineCategoryBuilt = true

    local grainIndices = g_fruitTypeManager:getFruitTypeIndicesByCategoryNames("GRAINHEADER MAIZECUTTER", nil)
    if grainIndices ~= nil then
        for i = 1, #grainIndices do
            self._engineGrainSet[grainIndices[i]] = true
        end
    end

    local forageIndices = g_fruitTypeManager:getFruitTypeIndicesByCategoryNames("DIRECTCUTTER MOWER FORAGEHARVESTER", nil)
    if forageIndices ~= nil then
        for i = 1, #forageIndices do
            self._engineForageSet[forageIndices[i]] = true
        end
    end
end

---EN: Classifies unknown modded map crops using FS25 FruitTypeManager categories, windrow flags,
---    haulm-preparing root flags, and RH_CombineSettingsDatabase map crop registry.
function RH_MoistureSystem:classifyUnknownMapCrop(keyName)
    if keyName == nil or keyName == "" then
        return nil
    end

    -- 1. Check native FS25 windrow fillType registry (handles any modded *_WINDROW fillType)
    if g_fillTypeManager ~= nil and g_fruitTypeManager ~= nil
        and g_fillTypeManager.getFillTypeByName ~= nil and g_fruitTypeManager.isFillTypeWindrow ~= nil then
        local ft = g_fillTypeManager:getFillTypeByName(keyName)
        if ft ~= nil and ft.index ~= nil and g_fruitTypeManager:isFillTypeWindrow(ft.index) then
            return DEFAULT_WINDROW_PROFILE
        end
    end

    -- 2. Check native FS25 FruitTypeDesc properties & engine harvester categories
    if g_fruitTypeManager ~= nil and g_fruitTypeManager.getFruitTypeByName ~= nil then
        local fruitDesc = g_fruitTypeManager:getFruitTypeByName(keyName)
        if fruitDesc ~= nil then
            -- Haulm-toppable underground root crops (potatoes, beets, carrots, parsnips, modded roots)
            if fruitDesc.minPreparingGrowthState ~= nil and fruitDesc.minPreparingGrowthState >= 0 then
                return DEFAULT_SOIL_PROFILE
            end

            self:ensureEngineCategorySets()
            local idx = fruitDesc.index
            if idx ~= nil then
                if self._engineForageSet[idx] and not self._engineGrainSet[idx] then
                    return DEFAULT_FORAGE_PROFILE
                elseif self._engineGrainSet[idx] then
                    return DEFAULT_GRAIN_PROFILE
                end
            end
        end
    end

    -- 3. Check RH_CombineSettingsDatabase dynamic map crop classification (initMapCrops)
    if RH_CombineSettingsDatabase ~= nil and RH_CombineSettingsDatabase.crops ~= nil then
        local dbCrop = RH_CombineSettingsDatabase.crops[keyName]
        if dbCrop ~= nil and dbCrop.machineType ~= nil then
            local dm = string.lower(dbCrop.machineType)
            if dm == "root" then
                return DEFAULT_SOIL_PROFILE
            elseif dm == "forage" then
                return DEFAULT_FORAGE_PROFILE
            elseif dm == "cotton" then
                return RH_MoistureSystem.CROP_PROFILES.COTTON
            elseif dm == "grape" or dm == "olive" or dm == "specialty" then
                return DEFAULT_SURFACE_PROFILE
            elseif dm == "grain" then
                return DEFAULT_GRAIN_PROFILE
            end
        end
    end

    return nil
end

function RH_MoistureSystem:resolveCropProfile(cropName, machineType, isPickup)
    local keyName = type(cropName) == "string" and string.upper(cropName) or ""
    local mType = type(machineType) == "string" and string.lower(machineType) or ""
    local cacheKey = keyName .. "|" .. mType .. "|" .. (isPickup and "1" or "0")

    local cached = self.profileCache[cacheKey]
    if cached ~= nil then
        return cached
    end

    local profile = nil
    if isPickup then
        if keyName:find("HAY", 1, true) or keyName:find("DRYGRASS", 1, true) then
            profile = RH_MoistureSystem.CROP_PROFILES.DRYGRASS_WINDROW
        elseif keyName:find("STRAW", 1, true) then
            profile = RH_MoistureSystem.CROP_PROFILES.STRAW_WINDROW
        elseif keyName ~= "" and not keyName:find("GRASS", 1, true) then
            profile = RH_MoistureSystem.CROP_PROFILES[keyName]
            if profile == nil and RH_CombineSettingsDatabase and RH_CombineSettingsDatabase.getCanonicalCropName then
                local canonical = RH_CombineSettingsDatabase:getCanonicalCropName(keyName)
                if canonical and RH_MoistureSystem.CROP_PROFILES[canonical] then
                    profile = RH_MoistureSystem.CROP_PROFILES[canonical]
                end
            end
            if profile == nil then
                for i = 1, #CROP_FAMILY_PATTERNS do
                    local pat = CROP_FAMILY_PATTERNS[i]
                    if keyName:find(pat[1], 1, true) then
                        profile = RH_MoistureSystem.CROP_PROFILES[pat[2]]
                        break
                    end
                end
            end
        end
        if profile == nil then
            profile = RH_MoistureSystem.CROP_PROFILES.GRASS_WINDROW
        end
    elseif keyName ~= "" then
        profile = RH_MoistureSystem.CROP_PROFILES[keyName]
        if profile == nil then
            -- Match canonical alias from RH_CombineSettingsDatabase if available
            if RH_CombineSettingsDatabase and RH_CombineSettingsDatabase.getCanonicalCropName then
                local canonical = RH_CombineSettingsDatabase:getCanonicalCropName(keyName)
                if canonical and RH_MoistureSystem.CROP_PROFILES[canonical] then
                    profile = RH_MoistureSystem.CROP_PROFILES[canonical]
                end
            end
        end
        if profile == nil then
            for i = 1, #CROP_FAMILY_PATTERNS do
                local pat = CROP_FAMILY_PATTERNS[i]
                if keyName:find(pat[1], 1, true) then
                    profile = RH_MoistureSystem.CROP_PROFILES[pat[2]]
                    break
                end
            end
        end
        if profile == nil then
            -- Dynamic engine classification for completely custom map fruits
            profile = self:classifyUnknownMapCrop(keyName)
        end
    end

    -- Machine-type fallback for unknown mod fruits
    if profile == nil then
        if mType == "root" then
            profile = DEFAULT_SOIL_PROFILE
        elseif mType == "forage" then
            profile = isPickup and DEFAULT_WINDROW_PROFILE or DEFAULT_FORAGE_PROFILE
        elseif mType == "cotton" then
            profile = RH_MoistureSystem.CROP_PROFILES.COTTON
        elseif mType == "specialty" or mType == "grape" or mType == "olive" then
            profile = DEFAULT_SURFACE_PROFILE
        else
            profile = DEFAULT_GRAIN_PROFILE
        end
    elseif mType == "forage" and profile.mode == "grain" then
        -- Whole-crop silage (e.g. maize/barley/wheat harvested with forage harvester)
        profile = RH_MoistureSystem.CROP_PROFILES.MAIZE_FORAGE
    elseif mType == "grain" and profile.mode == "forage" then
        -- Grain combine threshing grass/clover seed instead of wet forage biomass
        if keyName:find("CLOVER") or keyName:find("GRASS") then
            profile = CLOVER_SEED_PROFILE
        else
            profile = DEFAULT_GRAIN_PROFILE
        end
    elseif mType == "root" and (keyName == "PEA" or keyName == "PEAS") then
        -- Fresh vining pea harvester operates on surface green pods, not dried combine peas
        profile = PEA_SURFACE_PROFILE
    end

    self.profileCache[cacheKey] = profile
    return profile
end

---EN: Resolves the canonical machine type ("grain", "root", "forage", "specialty") for any vanilla or modded crop.
function RH_MoistureSystem:resolveMachineTypeForCrop(cropName, isPickup)
    local profile = self:resolveCropProfile(cropName, nil, isPickup)
    if profile ~= nil then
        if profile.mode == RH_MoistureSystem.MODE_SOIL then
            return "root"
        elseif profile.mode == RH_MoistureSystem.MODE_FORAGE or profile.mode == RH_MoistureSystem.MODE_WINDROW then
            return "forage"
        elseif profile.mode == RH_MoistureSystem.MODE_SURFACE then
            return "specialty"
        end
    end
    return "grain"
end

-- ============================================================================
-- SPATIAL MICROCLIMATE ENGINE (8x8m CACHED: RELIEF, N/S SLOPE, FIELD, PF SOIL)
-- ============================================================================

local function queryPrecisionFarmingSoilType(x, z)
    if g_precisionFarming ~= nil and g_precisionFarming.soilMap ~= nil
        and type(g_precisionFarming.soilMap.getTypeIndexAtWorldPos) == "function" then
        local idx = g_precisionFarming.soilMap:getTypeIndexAtWorldPos(x, z)
        if type(idx) == "number" and idx >= 1 and idx <= 4 then
            return idx
        end
    end
    return 0
end

---EN: Returns true when an external soil-type map provider is active.
function RH_MoistureSystem.hasExternalSoilMap()
    return g_precisionFarming ~= nil
        and g_precisionFarming.soilMap ~= nil
        and type(g_precisionFarming.soilMap.getTypeIndexAtWorldPos) == "function"
end

---EN: Queries external soil-type index (1..4) at world position, or 0 if unavailable.
function RH_MoistureSystem.queryExternalSoilTypeIndex(x, z)
    return queryPrecisionFarmingSoilType(x, z)
end

local function computeSiteReliefAndAspect(cx, cz)
    local relief = 0.0
    local northSlope = 0.0
    local centerHeight = 0.0
    local terrainNode = getTerrainRootNode()

    if terrainNode ~= nil and terrainNode ~= 0 and getTerrainHeightAtWorldPos ~= nil then
        local h0 = getTerrainHeightAtWorldPos(terrainNode, cx, 0, cz)
        if type(h0) == "number" then
            centerHeight = h0
            local relSum = 0.0
            local weightSum = 0.0
            for rIdx = 1, #RELIEF_RINGS do
                local ring = RELIEF_RINGS[rIdx]
                local rad = ring[1]
                local w = ring[2]
                local sumH = 0.0
                for dIdx = 1, 8 do
                    local dir = RING_DIRS[dIdx]
                    sumH = sumH + getTerrainHeightAtWorldPos(terrainNode, cx + rad * dir[1], 0, cz + rad * dir[2])
                end
                relSum = relSum + (h0 - (sumH * 0.125)) * w
                weightSum = weightSum + w
            end
            if weightSum > 0.0 then
                relief = relSum / weightSum -- < 0 hollow/lowland, > 0 hilltop
            end

            -- North in FS25 world space is -Z; rising south means north-facing slope (cooler/damper)
            local hNorth = getTerrainHeightAtWorldPos(terrainNode, cx, 0, cz - 20.0)
            local hSouth = getTerrainHeightAtWorldPos(terrainNode, cx, 0, cz + 20.0)
            if type(hNorth) == "number" and type(hSouth) == "number" then
                northSlope = clamp((hSouth - hNorth) / 3.2, -1.0, 1.0)
            end
        end
    end

    local farmlandId = 0
    if g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil then
        farmlandId = g_farmlandManager:getFarmlandIdAtWorldPosition(cx, cz) or 0
    end

    local soilTypeIdx = queryPrecisionFarmingSoilType(cx, cz)
    return relief, northSlope, farmlandSeedOffset(farmlandId), soilTypeIdx, centerHeight
end

function RH_MoistureSystem.classifyMicroTag(relief, northSlope)
    local r = relief or 0.0
    local ns = northSlope or 0.0
    if r < -0.55 then
        return "lowland"
    elseif r > 0.55 then
        return "hilltop"
    elseif ns > 0.40 then
        return "north_slope"
    elseif ns < -0.40 then
        return "south_slope"
    end
    return "flat"
end

function RH_MoistureSystem:computeSiteCell(cx, cz)
    local relief, northSlope, fieldBias, soilTypeIdx = computeSiteReliefAndAspect(cx, cz)
    local microTag = RH_MoistureSystem.classifyMicroTag(relief, northSlope)

    return {
        relief = relief,
        northSlope = northSlope,
        fieldBias = fieldBias,
        soilTypeIdx = soilTypeIdx,
        shadeFactor = 0.0, -- Reserved extension hook for future tree/hedgerow shade
        microTag = microTag,
    }
end

---EN: Zero-allocation terrain/soil site metric sampler for map heatmap baking.
---UA: Без-алокаційний метод збору метрик рельєфу й ґрунту для теплової карти вологості.
function RH_MoistureSystem:computeTerrainReliefAndSoil(cx, cz)
    local relief, northSlope, _, soilTypeIdx, h0 = computeSiteReliefAndAspect(cx, cz)
    return relief, northSlope, soilTypeIdx, h0
end

function RH_MoistureSystem:sampleSpatialNoise(x, z)
    return computeSpatialNoise(x, z)
end

function RH_MoistureSystem:getSiteData(x, z)
    if type(x) ~= "number" or type(z) ~= "number" then
        return nil
    end
    local cs = RH_MoistureSystem.SITE_CELL_M
    local ix = math.floor(x / cs)
    local iz = math.floor(z / cs)
    local key = ix .. ":" .. iz

    local site = self.siteCache[key]
    if site == nil then
        if self.siteCacheCount >= RH_MoistureSystem.SITE_CACHE_MAX then
            self.siteCache = {}
            self.siteCacheCount = 0
        end
        site = self:computeSiteCell((ix + 0.5) * cs, (iz + 0.5) * cs)
        self.siteCache[key] = site
        self.siteCacheCount = self.siteCacheCount + 1
    end
    return site
end

-- ============================================================================
-- UNIFIED SAMPLING API (ZERO-ALLOCATION HOT-LOOP SUPPORT)
-- ============================================================================

-- Single shared moisture evaluation core (zero table allocations).
local function evaluateMoistureAtSite(self, profile, relief, northSlope, fieldBias, soilTypeIdx, shadeFactor, spotNoise, minStrawFloor)
    -- Relief contribution: hollows (-relief > 0) hold dew & runoff water; hilltops dry out faster
    local dip = clamp(-relief, -2.5, 2.5)
    local reliefTerm = (dip > 0.0) and (dip * 0.78) or (dip * 0.45)
    local slopeTerm = northSlope * 0.62
    local shadeTerm = shadeFactor * 1.10

    -- Active wetness amplification (microclimate differences are strongest when damp/drying)
    local wetAmp = 0.55 + 0.90 * math.max(self.strawWetness, self.cropRainRetention)
    local cropSiteOffsetPct = clamp((reliefTerm + slopeTerm + shadeTerm) * wetAmp, -1.8, 3.6)
    if (self.drynessIndex or 0.0) > 0.2 and cropSiteOffsetPct < 0.0 then
        cropSiteOffsetPct = cropSiteOffsetPct * (1.0 + 0.45 * self.drynessIndex)
    end
    local cropFieldOffsetPct = fieldBias * (0.60 + 0.75 * math.max(self.strawWetness, self.cropRainRetention))
    local cropNoisePct = spotNoise * (0.95 + 0.85 * self.strawWetness)

    -- Layer 1: Local Straw / Stalk Surface Wetness (0..100%)
    local localStrawRatio = clamp(
        self.strawWetness + (cropSiteOffsetPct * 0.045) + (spotNoise * 0.03),
        0.0, 1.0
    )
    if minStrawFloor and minStrawFloor > 0.0 and localStrawRatio < minStrawFloor then
        localStrawRatio = minStrawFloor
    end
    local strawWetnessPct = localStrawRatio * 100.0

    -- Diurnal ambient temperature/sun shift for grain/surface crops (not subterranean soil)
    local ambientShiftPct = 0.0
    if not self.lastIsRaining then
        local sun = RH_MoistureWeatherSim.solarCurveAt(RH_MoistureWeatherSim.getCurrentHour(), RH_MoistureWeatherSim.getCurrentMonth()) * RH_MoistureWeatherSim.cloudSunFactor(self.lastWeatherType)
        local tempC = self.lastTempC or 18.0
        if sun > 0.55 and tempC > 22.0 then
            ambientShiftPct = -clamp((tempC - 22.0) * 0.06, 0.0, 0.6) * sun
        elseif WeatherType ~= nil and self.lastWeatherType == WeatherType.CLOUDY and tempC < 15.0 then
            ambientShiftPct = 0.45
        end
    end

    -- Over-dry reduction masked out by surface dew
    local dryMask = 1.0 - clamp(localStrawRatio * 1.35, 0.0, 1.0)
    local drynessDropPct = (profile.dryDrop or 0.0) * (self.drynessIndex or 0.0) * dryMask

    -- Layer 2: Local Grain / Crop Internal Moisture (%)
    local grainMoisturePct = clamp(
        profile.base
            + (profile.rain * self.cropRainRetention)
            + (profile.dew * localStrawRatio)
            - drynessDropPct
            + ambientShiftPct
            + cropFieldOffsetPct
            + cropSiteOffsetPct
            + cropNoisePct,
        4.0, 85.0
    )

    -- Layer 3: Local Subsurface Soil Moisture (10..42% SOIL scale)
    local soilReliefPct = (dip > 0.0) and (dip * 2.15) or (dip * 1.15)
    local soilSlopePct = northSlope * 1.15
    local soilTexturePct = SOIL_TYPE_OFFSET_PCT[soilTypeIdx] or 0.0
    local soilMoisturePct = clamp(
        12.0 + (self.soilWetness * 26.0) + soilReliefPct + soilSlopePct + soilTexturePct + (fieldBias * 1.1) + (spotNoise * 2.45),
        10.0, 42.0
    )

    local soilState = RH_MoistureSystem.SOIL_OPTIMAL
    if (self.soilFrost or 0.0) >= 0.28 then
        soilState = RH_MoistureSystem.SOIL_FROZEN
    elseif soilMoisturePct < 14.5 then
        soilState = RH_MoistureSystem.SOIL_DRY
    elseif soilMoisturePct >= 30.0 then
        soilState = RH_MoistureSystem.SOIL_MUDDY
    elseif soilMoisturePct >= 23.0 then
        soilState = RH_MoistureSystem.SOIL_STICKY
    end

    -- Select primary displayed & active physics moisture channel for this crop/machine
    local mode = profile.mode
    local primaryPct = grainMoisturePct
    local trendPerHour = (profile.rain * self.lastGrainDeltaPerHour) + (profile.dew * self.lastStrawDeltaPerHour)

    if mode == RH_MoistureSystem.MODE_SOIL then
        primaryPct = soilMoisturePct
        trendPerHour = 26.0 * self.lastSoilDeltaPerHour
    elseif mode == RH_MoistureSystem.MODE_SURFACE or mode == RH_MoistureSystem.MODE_WINDROW then
        -- Surface crops & windrows respond strongly to both rain retention and surface dew
        primaryPct = clamp(
            profile.base
                + (profile.rain * math.max(self.cropRainRetention, localStrawRatio * 0.75))
                + (profile.dew * localStrawRatio)
                - drynessDropPct
                + ambientShiftPct
                + cropFieldOffsetPct + cropSiteOffsetPct + cropNoisePct,
            4.5, 82.0
        )
        trendPerHour = (profile.rain * self.lastGrainDeltaPerHour) + (profile.dew * self.lastStrawDeltaPerHour)
    elseif mode == RH_MoistureSystem.MODE_FORAGE then
        primaryPct = clamp(
            profile.base
                + (profile.rain * self.cropRainRetention)
                + (profile.dew * localStrawRatio)
                - drynessDropPct
                + (cropSiteOffsetPct * 0.8) + cropNoisePct,
            35.0, 88.0
        )
        trendPerHour = (profile.rain * self.lastGrainDeltaPerHour) + (profile.dew * self.lastStrawDeltaPerHour)
    end

    return primaryPct, profile.limit, grainMoisturePct, strawWetnessPct, localStrawRatio, soilMoisturePct, soilState, trendPerHour, mode
end

---EN: Zero-allocation moisture evaluator for cached terrain/soil metrics in map heatmap baking.
---UA: Без-алокаційна оцінка вологості по кешованих метриках клітинки для теплової карти.
function RH_MoistureSystem.getSoilTypeOffsetPct(soilTypeIdx)
    return SOIL_TYPE_OFFSET_PCT[soilTypeIdx or 0] or 0.0
end

---EN: Zero-allocation helper returning dry hardpan clod factor for a given soil index (0 = no PF / Loam baseline).
function RH_MoistureSystem.getSoilClodFactor(soilTypeIdx)
    return SOIL_CLOD_FACTOR[soilTypeIdx or 0] or 1.0
end

---EN: Zero-allocation static spatial offset evaluator (time-invariant per terrain/soil cell).
---UA: Без-алокаційна оцінка статичних просторових зсувів рельєфу й ґрунту для кешування карти.
function RH_MoistureSystem.evaluateStaticLandscapeOffsets(relief, northSlope, soilTypeIdx, spotNoise, elevDelta, soilTexOverride)
    local r = relief or 0.0
    local ns = northSlope or 0.0
    local st = soilTypeIdx or 0
    local noise = spotNoise or 0.0
    local elev = clamp(elevDelta or 0.0, -1.0, 1.0)

    local dip = clamp(-r, -2.5, 2.5)
    local reliefNorm = (dip > 0.0) and (dip * 0.19) or (dip * 0.13)
    local slopeNorm = ns * 0.14
    local elevNorm = elev * 0.24
    local soilTexPct = (soilTexOverride ~= nil) and soilTexOverride or (SOIL_TYPE_OFFSET_PCT[st] or 0.0)

    local staticSurf = reliefNorm + slopeNorm + elevNorm + (soilTexPct * 0.018) + (noise * 0.09)

    local soilReliefPct = (dip > 0.0) and (dip * 3.0) or (dip * 1.8)
    local soilSlopePct = ns * 1.6
    local soilElevPct = elev * 3.8
    local staticSoil = soilReliefPct + soilSlopePct + soilElevPct + soilTexPct + (noise * 1.5)

    return staticSurf, staticSoil
end

---EN: Combines precomputed static spatial offsets with live global weather wetness scalars.
---UA: Поєднує статичні просторові зсуви з поточними глобальними параметрами погоди.
function RH_MoistureSystem:evaluateLandscapeFromStatic(staticSurf, staticSoil)
    local baseSurface = 0.15 + clamp((self.strawWetness * 0.56) + (self.cropRainRetention * 0.54), 0.0, 0.85)
    local wetAmp = 0.78 + 0.42 * math.max(self.strawWetness, self.cropRainRetention)
    local surfaceIndex = clamp(baseSurface + (staticSurf or 0.0) * wetAmp, 0.0, 1.0)
    local soilPct = clamp(12.0 + (self.soilWetness * 26.0) + (staticSoil or 0.0), 10.0, 42.0)
    return surfaceIndex, soilPct
end

---EN: Zero-allocation crop-independent landscape surface and soil moisture evaluator for the heatmap.
---UA: Без-алокаційна оцінка загальної поверхневої та ґрунтової вологості для теплової карти без прив'язки до культури.
function RH_MoistureSystem:evaluateLandscapeMoisture(relief, northSlope, soilTypeIdx, spotNoise, elevDelta, soilTexOverride)
    local staticSurf, staticSoil = RH_MoistureSystem.evaluateStaticLandscapeOffsets(
        relief, northSlope, soilTypeIdx, spotNoise, elevDelta, soilTexOverride
    )
    return self:evaluateLandscapeFromStatic(staticSurf, staticSoil)
end

---EN: Samples all 3 moisture layers & spatial microclimate at world (x, z) into `out` table.
---    Safe for per-tick combine loops and handheld grain/soil meters (zero allocations when `out` is reused).
---UA: Визначає всі 3 шари вологості та мікрокліматику в точці (x, z) у таблицю `out` без алокацій.
function RH_MoistureSystem:sampleInto(out, x, z, cropName, machineType, isPickup)
    local target = out or self._scratchSample
    local profile = self:resolveCropProfile(cropName, machineType, isPickup)

    local site = (x ~= nil and z ~= nil) and self:getSiteData(x, z) or nil
    local relief = site and site.relief or 0.0
    local northSlope = site and site.northSlope or 0.0
    local fieldBias = site and site.fieldBias or 0.0
    local soilTypeIdx = site and site.soilTypeIdx or 0
    local shadeFactor = site and site.shadeFactor or 0.0
    local microTag = site and site.microTag or "flat"

    -- Smooth spatial contours shared with map heatmap, zero table allocation
    local spotNoise = 0.0
    if type(x) == "number" and type(z) == "number" then
        spotNoise = computeSpatialNoise(x, z)
    end

    -- Check ground snow cover strictly in cold air before evaluating dependent moisture outputs
    local minStrawFloor = 0.0
    if (self.lastTempC or 18.0) <= 2.0 and x ~= nil and z ~= nil
        and g_currentMission ~= nil and g_currentMission.snowSystem ~= nil
        and g_currentMission.snowSystem.getSnowHeightAtArea ~= nil then
        local snowH = g_currentMission.snowSystem:getSnowHeightAtArea(x, z, x + 0.1, z, x, z + 0.1) or 0
        if snowH > 0.01 then
            minStrawFloor = 0.55
        end
    end

    local primaryPct, limitPct, grainMoisturePct, strawWetnessPct, localStrawRatio, soilMoisturePct, soilState, trendPerHour, mode =
        evaluateMoistureAtSite(self, profile, relief, northSlope, fieldBias, soilTypeIdx, shadeFactor, spotNoise, minStrawFloor)

    target.primaryMoisturePct = primaryPct
    target.moistureMode = mode
    target.moistureLimitPct = limitPct
    target.moistureMinDryPct = profile.minDry or 0.0
    target.dryLossRate = profile.dryLossRate or 0.0
    target.drynessIndex = self.drynessIndex or 0.0
    target.soilFrost = self.soilFrost or 0.0
    target.ambientTempC = self.lastTempC or 18.0
    target.soilClodFactor = SOIL_CLOD_FACTOR[soilTypeIdx] or 1.0
    target.grainMoisturePct = grainMoisturePct
    target.strawWetnessPct = strawWetnessPct
    target.strawWetnessRatio = localStrawRatio
    target.soilMoisturePct = soilMoisturePct
    target.soilWetnessRatio = clamp((soilMoisturePct - 12.0) / 26.0, 0.0, 1.0)
    target.soilState = soilState
    target.soilTypeIdx = soilTypeIdx
    target.trendPerHour = trendPerHour
    target.microTag = microTag
    target.isRaining = self.lastIsRaining
    target.source = "rh"

    return target
end

---EN: Convenience wrapper returning the reusable sample buffer (do not store reference across frames).
function RH_MoistureSystem:sampleAt(x, z, cropName, machineType, isPickup)
    return self:sampleInto(self._scratchSample, x, z, cropName, machineType, isPickup)
end

-- ============================================================================
-- HARVEST WINDOW FORECAST (USING NATIVE FS25 WEATHER FORECAST ITEMS)
-- ============================================================================

-- Resolves predicted weather type at `futureDayTimeMs` (day offset + ms) from native weather.forecastItems
function RH_MoistureSystem:saveToXMLFile(xmlFile, baseKey)
    if xmlFile == nil or xmlFile == 0 then
        return
    end
    local key = (baseKey or "realisticHarvesting") .. ".moisture"
    setXMLFloat(xmlFile, key .. "#strawWetness", self.strawWetness or 0.0)
    setXMLFloat(xmlFile, key .. "#cropRainRetention", self.cropRainRetention or 0.0)
    setXMLFloat(xmlFile, key .. "#soilWetness", self.soilWetness or 0.24)
    setXMLFloat(xmlFile, key .. "#drynessIndex", self.drynessIndex or 0.0)
    setXMLFloat(xmlFile, key .. "#soilFrost", self.soilFrost or 0.0)
    setXMLFloat(xmlFile, key .. "#lastGameMinutes", self.lastGameMinutes or RH_MoistureWeatherSim.getCurrentGameMinutes())

    self:pruneContainerMoisture()
    if self.containerMoisture ~= nil then
        local idx = 0
        for uid, entry in pairs(self.containerMoisture) do
            if type(uid) == "string" and uid ~= "" and type(entry) == "table" and (entry.moisture or 0) > 0.01 then
                local cKey = string.format("%s.containers.container(%d)", key, idx)
                setXMLString(xmlFile, cKey .. "#uniqueId", uid)
                setXMLFloat(xmlFile, cKey .. "#moisture", entry.moisture)
                setXMLInt(xmlFile, cKey .. "#fillType", math.floor(entry.fillType or 0))
                idx = idx + 1
            end
        end
    end
end

function RH_MoistureSystem:loadFromXMLFile(xmlFile, baseKey)
    if xmlFile == nil or xmlFile == 0 then
        return false
    end
    local key = (baseKey or "realisticHarvesting") .. ".moisture"
    if not hasXMLProperty(xmlFile, key .. "#strawWetness") then
        return false
    end
    self.strawWetness = clamp(getXMLFloat(xmlFile, key .. "#strawWetness") or 0.15, 0.0, 1.0)
    self.cropRainRetention = clamp(getXMLFloat(xmlFile, key .. "#cropRainRetention") or 0.0, 0.0, 1.0)
    self.soilWetness = clamp(getXMLFloat(xmlFile, key .. "#soilWetness") or 0.24, 0.0, 1.0)
    self.drynessIndex = clamp(getXMLFloat(xmlFile, key .. "#drynessIndex") or 0.0, 0.0, 1.0)
    self.soilFrost = clamp(getXMLFloat(xmlFile, key .. "#soilFrost") or 0.0, 0.0, 1.0)
    local savedMin = getXMLFloat(xmlFile, key .. "#lastGameMinutes")
    if type(savedMin) == "number" and savedMin > 0 then
        self.lastGameMinutes = savedMin
    end

    self.containerMoisture = {}
    local idx = 0
    while true do
        local cKey = string.format("%s.containers.container(%d)", key, idx)
        if not hasXMLProperty(xmlFile, cKey .. "#uniqueId") then
            break
        end
        local uid = getXMLString(xmlFile, cKey .. "#uniqueId")
        local m = getXMLFloat(xmlFile, cKey .. "#moisture")
        local ft = getXMLInt(xmlFile, cKey .. "#fillType") or 0
        if type(uid) == "string" and uid ~= "" and type(m) == "number" and m > 0.01 then
            self.containerMoisture[uid] = {
                moisture = clamp(m, 4.0, 92.0),
                fillType = ft
            }
        end
        idx = idx + 1
    end

    self.loadedFromSave = true
    self.isInitialized = true
    rh_log(string.format(
        "RH [Moisture]: Restored 3-layer state from savegame (straw=%.2f, grainRain=%.2f, soil=%.2f)",
        self.strawWetness, self.cropRainRetention, self.soilWetness
    ))
    return true
end
