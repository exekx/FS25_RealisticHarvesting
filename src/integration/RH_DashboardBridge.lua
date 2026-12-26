-- ============================================================================
-- RHM_DashboardBridge.lua
-- Realistic Harvesting Mod - Native GIANTS Engine 10 Cab Dashboard Bridge
-- ============================================================================
-- EN: Manages native "rhm.*" DashboardValueType registrations and zero-allocation
--     synchronization of cached `forDBL_*` telemetry properties on combine vehicles.
-- UA: Керує реєстрацією нативних каналів DashboardValueType ("rhm.*") та
--     синхронізацією кешованих полів телеметрії `forDBL_*` для 3D-приладів у кабіні.
-- ============================================================================

RHM_DashboardBridge = {}

-- Static specification for native GIANTS DashboardValueType ("rhm.*") telemetry channels.
-- Getters are allocated once at load time to avoid per-vehicle closures or hot-loop allocations.
RHM_DashboardBridge.VALUE_SPECS = {
    -- Live physics & telemetry
    { name = "load",               field = "forDBL_load",               default = 0 },
    { name = "loadNormalized",     field = "forDBL_loadNormalized",     default = 0 },
    { name = "targetLoad",         field = "forDBL_targetLoad",         default = 90 },
    { name = "cropLoss",           field = "forDBL_cropLoss",           default = 0 },
    { name = "moisture",           field = "forDBL_moisture",           default = 0 },
    { name = "moistureLimit",      field = "forDBL_moistureLimit",      default = 14 },
    { name = "strawWetness",       field = "forDBL_strawWetness",       default = 0 },
    { name = "soilMoisture",       field = "forDBL_soilMoisture",       default = 18 },
    { name = "moistureTrend",      field = "forDBL_moistureTrend",      default = 0 },
    { name = "isSoilMoisture",     field = "forDBL_isSoilMoisture",     default = false },
    { name = "tonPerHour",         field = "forDBL_tonPerHour",         default = 0 },
    { name = "flowRateKgS",        field = "forDBL_flowRateKgS",        default = 0 },
    { name = "litersPerHour",      field = "forDBL_litersPerHour",      default = 0 },
    { name = "hectaresPerHour",    field = "forDBL_hectaresPerHour",    default = 0 },
    { name = "yield",              field = "forDBL_yield",              default = 0 },
    { name = "weedRatio",          field = "forDBL_weedRatio",          default = 0 },
    { name = "recommendedSpeed",   field = "forDBL_recommendedSpeed",   default = 0 },
    { name = "slopeAngle",         field = "forDBL_slopeAngle",         default = 0 },
    { name = "wearLoss",           field = "forDBL_wearLoss",           default = 0 },
    { name = "effectiveHp",        field = "forDBL_effectiveHp",        default = 0 },
    -- Mechanical settings (%)
    { name = "rotor",              field = "forDBL_rotor",              default = 50 },
    { name = "concave",            field = "forDBL_concave",            default = 50 },
    { name = "feeder",             field = "forDBL_feeder",             default = 50 },
    { name = "fan",                field = "forDBL_fan",                default = 50 },
    { name = "upperSieve",         field = "forDBL_upperSieve",         default = 50 },
    { name = "lowerSieve",         field = "forDBL_lowerSieve",         default = 50 },
    -- Mechanical settings (physical units)
    { name = "rotorRpm",           field = "forDBL_rotorRpm",           default = 650 },
    { name = "fanRpm",             field = "forDBL_fanRpm",             default = 750 },
    { name = "feederRpm",          field = "forDBL_feederRpm",          default = 25 },
    { name = "rotorRpmLive",       field = "forDBL_rotorRpmLive",       default = 0 },
    { name = "fanRpmLive",         field = "forDBL_fanRpmLive",         default = 0 },
    { name = "feederRpmLive",      field = "forDBL_feederRpmLive",      default = 0 },
    { name = "concaveMm",          field = "forDBL_concaveMm",          default = 25 },
    { name = "upperSieveMm",       field = "forDBL_upperSieveMm",       default = 15 },
    { name = "lowerSieveMm",       field = "forDBL_lowerSieveMm",       default = 12 },
    -- Status, warnings & machine info
    { name = "overload",           field = "forDBL_overload",           default = false },
    { name = "overloadLevel",      field = "forDBL_overloadLevel",      default = 0 },
    { name = "highMoisture",       field = "forDBL_highMoisture",       default = false },
    { name = "isHarvesting",       field = "forDBL_isHarvesting",       default = false },
    { name = "isCalibrated",       field = "forDBL_isCalibrated",       default = true },
    { name = "strawChopperActive", field = "forDBL_strawChopperActive", default = false },
    { name = "packageLevel",       field = "forDBL_packageLevel",       default = 1 },
    { name = "machineType",        field = "forDBL_machineType",        default = "grain" },
    { name = "cropName",           field = "forDBL_cropName",           default = "--" },
    { name = "clogLevel",          field = "forDBL_clogLevel",          default = 0 },
    { name = "clogState",          field = "forDBL_clogState",          default = 0 },
    { name = "isClogged",          field = "forDBL_isClogged",          default = false },
    -- Trip odometer
    { name = "tripAreaHa",         field = "forDBL_tripAreaHa",         default = 0 },
    { name = "tripMassT",          field = "forDBL_tripMassT",          default = 0 },
    { name = "tripLiters",         field = "forDBL_tripLiters",         default = 0 },
    { name = "tripLostLiters",     field = "forDBL_tripLostLiters",     default = 0 },
    { name = "tripLossPct",        field = "forDBL_tripLossPct",        default = 0 },
    { name = "tripFuelL",          field = "forDBL_tripFuelL",          default = 0 },
    { name = "tripFieldId",        field = "forDBL_tripFieldId",        default = 0 }
}

RHM_DashboardBridge.XML_NAMES = {}
for i, entry in ipairs(RHM_DashboardBridge.VALUE_SPECS) do
    local fieldName = entry.field
    local defVal = entry.default
    entry.getter = function(vehicle, _)
        local spec = vehicle and vehicle.spec_rhm_Combine
        if spec == nil or spec.isRhmCombine ~= true then
            return defVal
        end
        local v = spec[fieldName]
        return (v ~= nil) and v or defVal
    end
    RHM_DashboardBridge.XML_NAMES[i] = entry.name
end

local function sanitizeDashboardNumber(val, fallback)
    if val == nil or val ~= val then
        return fallback or 0
    end
    return val
end

local function getPhysicalSettingValue(paramName, pctValue, machineType)
    local safeVal = sanitizeDashboardNumber(pctValue, 50)
    if RHM_UnitConverter ~= nil and RHM_UnitConverter.getPhysicalRange ~= nil then
        local range = RHM_UnitConverter.getPhysicalRange(paramName, machineType or "grain")
        if range ~= nil then
            local safePct = math.max(0, math.min(100, safeVal))
            local span = range.max - range.min
            local physVal = range.min + (span * (safePct / 100.0))
            if range.step and range.step > 0 then
                physVal = math.floor((physVal / range.step) + 0.5) * range.step
            end
            return physVal
        end
    end
    return safeVal
end

---EN: Registers XML schema paths for `vehicle.rhm.dashboards`.
---UA: Реєструє XML-схему для `vehicle.rhm.dashboards`.
function RHM_DashboardBridge.registerXMLPaths(schema)
    if schema ~= nil and Dashboard ~= nil and Dashboard.registerDashboardXMLPaths ~= nil then
        Dashboard.registerDashboardXMLPaths(schema, "vehicle.rhm.dashboards", RHM_DashboardBridge.XML_NAMES)
    end
end

---EN: Registers native "rhm.*" GIANTS Engine DashboardValueTypes for in-cab 3D monitors and gauges.
---UA: Реєструє нативні типи приладів "rhm.*" для 3D-дисплеїв та індикаторів у кабіні комбайна.
function RHM_DashboardBridge.registerValueTypes(vehicle)
    if vehicle == nil or vehicle.registerDashboardValueType == nil or DashboardValueType == nil then
        return
    end

    for _, entry in ipairs(RHM_DashboardBridge.VALUE_SPECS) do
        local vt = DashboardValueType.new("rhm", entry.name)
        vt:setXMLKey("vehicle.rhm.dashboards")
        vt:setValue(vehicle, entry.getter)
        vehicle:registerDashboardValueType(vt)
    end
end

---EN: Synchronizes cached cab dashboard bridge fields from replicated RHM telemetry and settings (zero allocations).
---UA: Оновлює кешовані поля містка телеметрії кабінних приладів з даних RHM та налаштувань (без алокацій).
function RHM_DashboardBridge.sync(vehicle, spec)
    if vehicle == nil or spec == nil or spec.isRhmCombine ~= true then
        return
    end

    local data = spec.data
    local memory = spec.combineMemory
    local settings = memory and memory.currentSettings
    local calc = spec.loadCalculator
    local mType = spec.machineType or "grain"

    local loadPct = sanitizeDashboardNumber(data and data.load, 0)
    local cropLoss = sanitizeDashboardNumber(data and data.cropLoss, 0)
    local moisturePct = sanitizeDashboardNumber(data and data.moisture, 0)
    local tonPerHour = sanitizeDashboardNumber(data and data.tonPerHour, 0)
    local litersPerHour = sanitizeDashboardNumber(data and data.litersPerHour, 0)
    local hectaresPerHour = sanitizeDashboardNumber(data and data.hectaresPerHour, 0)
    local yieldTha = sanitizeDashboardNumber(data and data.yield, 0)
    local weedRatio = sanitizeDashboardNumber(data and data.weedRatio, 0)
    local recSpeed = sanitizeDashboardNumber(data and data.recommendedSpeed, 0)
    local slopeAngle = sanitizeDashboardNumber((data and data.slopeAngle) or (calc and calc.smoothedSlopeAngle), 0)
    local wearLoss = sanitizeDashboardNumber((data and data.wearLoss) or (calc and calc.wearLoss), 0)
    local effectiveHp = sanitizeDashboardNumber((data and data.effectiveHp) or (calc and calc.lastEffectiveHp), 0)
    local overloadLevel = sanitizeDashboardNumber(data and data.overloadLevel, 0)

    local cropName = memory and memory.currentCrop
    local fillType = spec.lastFillType
    local isPickup = (data and data.isPickup == true) or false
    local srcMode = (RHM_MoistureAdapter and RHM_MoistureAdapter.getMoistureSourceMode and RHM_MoistureAdapter.getMoistureSourceMode()) or 1
    if spec._rhmBridgeLimitVal == nil or spec._rhmBridgeLimitCrop ~= cropName or spec._rhmBridgeLimitFillType ~= fillType
        or spec._rhmBridgeLimitSource ~= srcMode or spec._rhmBridgeLimitPickup ~= isPickup then
        spec._rhmBridgeLimitCrop = cropName
        spec._rhmBridgeLimitFillType = fillType
        spec._rhmBridgeLimitSource = srcMode
        spec._rhmBridgeLimitPickup = isPickup
        if RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit then
            spec._rhmBridgeLimitVal = RHM_MoistureAdapter.getCropMoistureLimit(cropName, fillType, mType, isPickup) or 14.0
        else
            spec._rhmBridgeLimitVal = 14.0
        end
    end

    local limitVal = sanitizeDashboardNumber((data and data.moistureLimit) or spec._rhmBridgeLimitVal, 14.0)
    local strawWetPct = sanitizeDashboardNumber(data and data.strawWetnessPct, 0)
    local soilMoistPct = sanitizeDashboardNumber(data and data.soilMoisturePct, 18.0)
    local moistTrend = sanitizeDashboardNumber(data and data.moistureTrend, 0)
    local isSoilMoist = (data and data.moistureMode == "soil") == true
    local highMoisture = (moisturePct > 0 and limitVal > 0 and moisturePct > limitVal)

    local rotorPct = sanitizeDashboardNumber(settings and settings.rotor, 50)
    local concavePct = sanitizeDashboardNumber(settings and (settings.feeder or settings.concave), 50)
    local feederPct = sanitizeDashboardNumber(settings and (settings.feeder or settings.concave), 50)
    local fanPct = sanitizeDashboardNumber(settings and settings.fan, 50)
    local upperPct = sanitizeDashboardNumber(settings and settings.upperSieve, 50)
    local lowerPct = sanitizeDashboardNumber(settings and settings.lowerSieve, 50)
    local targetLoadPct = sanitizeDashboardNumber(settings and settings.targetEngineLoad, 90)

    local isStrawChopperActive = ((data and data.isStrawChopperActive == true)
        or (calc and calc.isStrawChopperActive == true)) and true or false

    local trip = spec.trip
    local tripAreaHa = sanitizeDashboardNumber(trip and trip.harvestedAreaHa, 0)
    local tripMassT = sanitizeDashboardNumber(trip and trip.harvestedMassKg, 0) * 0.001
    local tripLiters = sanitizeDashboardNumber(trip and trip.harvestedLiters, 0)
    local tripLostLiters = sanitizeDashboardNumber(trip and trip.lostLiters, 0)
    local tripTotalLiters = tripLiters + tripLostLiters
    local tripLossPct = (tripTotalLiters > 0.01) and ((tripLostLiters / tripTotalLiters) * 100.0) or 0
    local tripFuelL = sanitizeDashboardNumber(trip and trip.fuelUsedL, 0)
    local tripFieldId = sanitizeDashboardNumber(trip and trip.fieldId, 0)

    -- Live physics & telemetry
    spec.forDBL_load = loadPct
    spec.forDBL_loadNormalized = loadPct * 0.01
    spec.forDBL_targetLoad = targetLoadPct
    spec.forDBL_cropLoss = cropLoss
    spec.forDBL_moisture = moisturePct
    spec.forDBL_moistureLimit = limitVal
    spec.forDBL_strawWetness = strawWetPct
    spec.forDBL_soilMoisture = soilMoistPct
    spec.forDBL_moistureTrend = moistTrend
    spec.forDBL_isSoilMoisture = isSoilMoist
    spec.forDBL_tonPerHour = tonPerHour
    spec.forDBL_flowRateKgS = tonPerHour / 3.6
    spec.forDBL_litersPerHour = litersPerHour
    spec.forDBL_hectaresPerHour = hectaresPerHour
    spec.forDBL_yield = yieldTha
    spec.forDBL_weedRatio = weedRatio * 100.0
    spec.forDBL_recommendedSpeed = recSpeed
    spec.forDBL_slopeAngle = slopeAngle
    spec.forDBL_wearLoss = wearLoss
    spec.forDBL_effectiveHp = effectiveHp

    -- Mechanical settings (%)
    spec.forDBL_rotor = rotorPct
    spec.forDBL_concave = concavePct
    spec.forDBL_feeder = feederPct
    spec.forDBL_fan = fanPct
    spec.forDBL_upperSieve = upperPct
    spec.forDBL_lowerSieve = lowerPct

    -- Mechanical settings (physical units)
    local isThreshingActive = (vehicle.getIsTurnedOn ~= nil and vehicle:getIsTurnedOn() == true)
        or (vehicle.spec_combine ~= nil and vehicle.spec_combine.isThreshing == true)
    local rotorRpmVal = getPhysicalSettingValue("rotor", rotorPct, mType)
    local fanRpmVal = getPhysicalSettingValue("fan", fanPct, mType)
    local feederRpmVal = getPhysicalSettingValue("feeder", feederPct, mType)
    spec.forDBL_rotorRpm = rotorRpmVal
    spec.forDBL_fanRpm = fanRpmVal
    spec.forDBL_feederRpm = feederRpmVal
    spec.forDBL_rotorRpmLive = isThreshingActive and rotorRpmVal or 0
    spec.forDBL_fanRpmLive = isThreshingActive and fanRpmVal or 0
    spec.forDBL_feederRpmLive = isThreshingActive and feederRpmVal or 0
    spec.forDBL_concaveMm = (mType == "grain") and getPhysicalSettingValue("feeder", concavePct, "grain") or 0
    spec.forDBL_upperSieveMm = (mType == "grain") and getPhysicalSettingValue("upperSieve", upperPct, "grain") or 0
    spec.forDBL_lowerSieveMm = (mType == "grain") and getPhysicalSettingValue("lowerSieve", lowerPct, "grain") or 0

    -- Status, warnings & machine info
    spec.forDBL_overload = (overloadLevel > 0)
    spec.forDBL_overloadLevel = overloadLevel
    spec.forDBL_highMoisture = highMoisture
    spec.forDBL_isHarvesting = (tonPerHour > 0.01 or loadPct > 1.0)
    spec.forDBL_isCalibrated = (memory and memory.isCalibrated == true) or false
    spec.forDBL_strawChopperActive = isStrawChopperActive
    spec.forDBL_packageLevel = spec.packageLevel or 1
    spec.forDBL_machineType = mType
    spec.forDBL_cropName = cropName or "--"
    local cLevel = sanitizeDashboardNumber(data and data.clogLevel, 0)
    local cState = sanitizeDashboardNumber(data and data.clogState, 0)
    spec.forDBL_clogLevel = cLevel
    spec.forDBL_clogState = cState
    spec.forDBL_isClogged = (cState >= 2)

    -- Trip odometer
    spec.forDBL_tripAreaHa = tripAreaHa
    spec.forDBL_tripMassT = tripMassT
    spec.forDBL_tripLiters = tripLiters
    spec.forDBL_tripLostLiters = tripLostLiters
    spec.forDBL_tripLossPct = tripLossPct
    spec.forDBL_tripFuelL = tripFuelL
    spec.forDBL_tripFieldId = tripFieldId

    if vehicle._rhmOwnsXpBridge == true and vehicle.spec_xpCombine ~= nil and vehicle.spec_xpCombine.mrCombineLimiter ~= nil then
        local mr = vehicle.spec_xpCombine.mrCombineLimiter
        mr.engineLoad = loadPct / 100.0
        mr.loadMultiplier = 100.0
        mr.tonPerHour = tonPerHour
        mr.yield = yieldTha
        mr.highMoisture = highMoisture
    end
end
