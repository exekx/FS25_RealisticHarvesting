-- ============================================================================
-- RHM_MoistureAdapter.lua
-- Realistic Harvesting Mod - Moisture Facade & Optional External Provider Bridge
-- ============================================================================
-- EN: Unified facade prioritizing the native 3-layer RHM_MoistureSystem engine
--     (grain, stalk/dew, subsurface soil + spatial microclimate).
--     When server setting `moistureSource == 2` (External Sync), safely synchronizes
--     grain moisture readings from a detected external environmental moisture provider
--     while preserving native soil and forage moisture channels.
-- UA: Єдиний фасад, що надає пріоритет власній 3-шаровій системі RHM_MoistureSystem
--     (зерно, стебло/роса, ґрунт + просторова мікрокліматика).
--     При серверній опції `moistureSource == 2` (Зовнішня синхронізація) безпечно
--     підтягує вологість зерна від зовнішнього провайдера, зберігаючи нативні канали
--     вологості ґрунту та кормозбирачів.
-- ============================================================================

RHM_MoistureAdapter = {}
RHM_MoistureAdapter.isActive = false
RHM_MoistureAdapter.registeredProviders = {}
RHM_MoistureAdapter._registrationCounter = 0
RHM_MoistureAdapter._scratchSample = {}
RHM_MoistureAdapter._providerCtx = {}

local function isFiniteNumber(val)
    return type(val) == "number" and val == val and val ~= math.huge and val ~= -math.huge
end

local function fillProviderCtx(x, z, preferFieldPosition, machineType, isPickup, vehicle, cropName, moistureMode)
    local ctx = RHM_MoistureAdapter._providerCtx
    ctx.x = x
    ctx.z = z
    ctx.preferFieldPosition = (preferFieldPosition == true)
    ctx.machineType = machineType
    ctx.isPickup = (isPickup == true)
    ctx.vehicle = vehicle
    ctx.cropName = cropName
    ctx.moistureMode = moistureMode
    return ctx
end

local function hasSupportedProviderCallback(provider)
    if type(provider) ~= "table" then
        return false
    end
    return type(provider.getMoistureAtPosition) == "function"
        or type(provider.getVehicleMoisture) == "function"
        or type(provider.getObjectMoisture) == "function"
        or type(provider.getCropMoistureLimit) == "function"
        or type(provider.getCropMoistureMinDry) == "function"
end

local function providerSupportsChannel(provider, kind, mode)
    if provider == nil then
        return false
    end
    if RHM_MoistureSystem ~= nil then
        if mode == RHM_MoistureSystem.MODE_SOIL then
            return kind == "api" and provider.supportsSoil == true
        elseif mode == RHM_MoistureSystem.MODE_FORAGE then
            return kind == "api" and provider.supportsForage == true
        end
    end
    return true
end

local function notifyProviderChanged()
    RHM_MoistureAdapter.getProvider()
    if g_currentMission ~= nil then
        if RHMSettings ~= nil and RHMSettings.refreshAllCombineMoistureTelemetry ~= nil then
            RHMSettings.refreshAllCombineMoistureTelemetry()
        end
    end
end

local function sanitizeExternalMoisture(val)
    if not isFiniteNumber(val) or val <= 0.001 then
        return nil
    end
    local pct = (val <= 1.0) and (val * 100.0) or val
    if pct < 4.0 then
        return 4.0
    elseif pct > 92.0 then
        return 92.0
    end
    return pct
end

local function sanitizeExternalLimit(val)
    if not isFiniteNumber(val) or val <= 0.001 then
        return nil
    end
    local pct = (val <= 1.0) and (val * 100.0) or val
    if pct < 5.0 then
        return 5.0
    elseif pct > 85.0 then
        return 85.0
    end
    return pct
end

---Returns active server moisture source setting (1 = Built-in RHM, 2 = External Sync).
---@return number
function RHM_MoistureAdapter.getMoistureSourceMode()
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if settings and settings.moistureSource == 2 then
        return 2
    end
    return 1
end

---Returns the active native RHM_MoistureSystem instance if initialized.
---@return table|nil
function RHM_MoistureAdapter.getNativeSystem()
    return g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem or nil
end

---Registers an external moisture provider table via the official API.
---Accepts either `(providerTable)` or `(idString, providerTable)`.
---@param idOrProvider string|table
---@param providerOrNil table|nil
---@return boolean ok
---@return string|nil providerId
function RHM_MoistureAdapter.registerProvider(idOrProvider, providerOrNil)
    local id = nil
    local provider = nil
    if type(idOrProvider) == "string" then
        id = idOrProvider
        provider = providerOrNil
    else
        provider = idOrProvider
        if type(provider) == "table" and type(provider.id) == "string" then
            id = provider.id
        end
    end

    if not hasSupportedProviderCallback(provider) then
        local msg = string.format(
            "[RHM_MoistureAdapter] Ignoring invalid moisture provider '%s': expected a table with at least one supported callback.",
            tostring(id or "custom")
        )
        if Logging ~= nil and Logging.warning ~= nil then
            Logging.warning("%s", msg)
        elseif rhm_log ~= nil then
            rhm_log(msg)
        end
        return false, nil
    end

    if type(id) ~= "string" or id == "" then
        if type(provider.id) == "string" and provider.id ~= "" then
            id = provider.id
        else
            id = "custom"
        end
    end

    local priority = (type(provider.priority) == "number") and provider.priority or 100
    RHM_MoistureAdapter._registrationCounter = RHM_MoistureAdapter._registrationCounter + 1
    local counter = RHM_MoistureAdapter._registrationCounter

    local entry = nil
    for _, existing in ipairs(RHM_MoistureAdapter.registeredProviders) do
        if existing.id == id then
            entry = existing
            break
        end
    end
    if entry ~= nil then
        entry.priority = priority
        entry.provider = provider
        entry.order = counter
    else
        table.insert(RHM_MoistureAdapter.registeredProviders, {
            id = id,
            priority = priority,
            provider = provider,
            order = counter,
        })
    end

    table.sort(RHM_MoistureAdapter.registeredProviders, function(a, b)
        if a.priority ~= b.priority then
            return a.priority > b.priority
        end
        return a.order > b.order
    end)

    notifyProviderChanged()
    rhm_log(string.format("[OK] RHM_MoistureAdapter: Registered API moisture provider '%s' (priority=%d).", id, priority))
    return true, id
end

---Unregisters a previously registered API moisture provider by ID or table reference.
---@param idOrProvider string|table
---@return boolean removed
function RHM_MoistureAdapter.unregisterProvider(idOrProvider)
    if idOrProvider == nil then
        return false
    end
    local removed = false
    local list = RHM_MoistureAdapter.registeredProviders
    for i = #list, 1, -1 do
        local entry = list[i]
        if entry.id == idOrProvider or entry.provider == idOrProvider then
            table.remove(list, i)
            removed = true
        end
    end
    if removed then
        notifyProviderChanged()
        rhm_log(string.format("[OK] RHM_MoistureAdapter: Unregistered API moisture provider '%s'.", tostring(idOrProvider)))
    end
    return removed
end

---Returns the highest-priority registered API moisture provider and its ID, if any.
---@return table|nil provider
---@return string|nil providerId
function RHM_MoistureAdapter.getRegisteredProvider()
    local top = RHM_MoistureAdapter.registeredProviders[1]
    if top ~= nil then
        return top.provider, top.id
    end
    return nil, nil
end

---Returns a shallow list of all registered API moisture providers.
---@return table list
function RHM_MoistureAdapter.getRegisteredProviders()
    local result = {}
    for _, entry in ipairs(RHM_MoistureAdapter.registeredProviders) do
        table.insert(result, {
            id = entry.id,
            priority = entry.priority,
            provider = entry.provider,
        })
    end
    return result
end

---Resolves active external environmental moisture provider lazily (API registry, then global/grain providers).
---@return table|nil provider
---@return string|nil providerKind
---@return string|nil providerId
function RHM_MoistureAdapter.getProvider()
    local top = RHM_MoistureAdapter.registeredProviders[1]
    if top ~= nil and top.provider ~= nil then
        RHM_MoistureAdapter.isActive = true
        return top.provider, "api", top.id
    end
    local globalProvider = g_currentMission and g_currentMission.MoistureSystem
    if globalProvider ~= nil then
        RHM_MoistureAdapter.isActive = true
        return globalProvider, "global", "MoistureSystem"
    end
    local grainProvider = g_currentMission and g_currentMission.gsaGrainMoisture
    if grainProvider ~= nil then
        RHM_MoistureAdapter.isActive = true
        return grainProvider, "grain", "gsaGrainMoisture"
    end
    RHM_MoistureAdapter.isActive = false
    return nil, nil, nil
end

---Returns the currently effective moisture source kind, provider ID, and whether external sync is active.
---@return string sourceKind ("rhm", "api", "global", or "grain")
---@return string providerId
---@return boolean isExternalActive
function RHM_MoistureAdapter.getActiveSourceInfo()
    if RHM_MoistureAdapter.getMoistureSourceMode() == 2 then
        local provider, kind, provId = RHM_MoistureAdapter.getProvider()
        if provider ~= nil then
            return kind, provId or kind, true
        end
    end
    return "rhm", "rhm", false
end

---Returns true only when External Sync mode is explicitly selected AND an external provider is loaded.
---@return boolean
function RHM_MoistureAdapter.isUsingExternalProvider()
    if RHM_MoistureAdapter.getMoistureSourceMode() ~= 2 then
        return false
    end
    local provider = RHM_MoistureAdapter.getProvider()
    return provider ~= nil
end

---Returns true when an external moisture provider is responsible for moisture pricing/grading.
---API providers only suppress RHM moisture grading when External Sync (moistureSource == 2) is active.
---@return boolean
function RHM_MoistureAdapter.hasExternalPricingProvider()
    local provider, kind = RHM_MoistureAdapter.getProvider()
    if provider == nil then
        return false
    end
    if kind == "global" or kind == "grain" then
        return true
    end
    if kind == "api" then
        return RHM_MoistureAdapter.getMoistureSourceMode() == 2
    end
    return false
end

---Resolves crop value / moisture range table from active global external provider without hardcoding mod names.
---@param provider table
---@return table|nil cropValueMap
function RHM_MoistureAdapter.getProviderCropValueMap(provider)
    if provider == nil then
        return nil
    end
    local env = (type(provider.getMoistureAtPosition) == "function") and getfenv(provider.getMoistureAtPosition) or nil
    return (env and env.CropValueMap) or CropValueMap
end

---Resolves numeric fillType index from fillType index, fillType name, or crop database alias.
---@param cropOrFillType number|string|nil
---@return number|nil fillTypeIdx
local function resolveFillTypeIndex(cropOrFillType)
    if type(cropOrFillType) == "number" and cropOrFillType > 0 and cropOrFillType ~= FillType.UNKNOWN then
        return cropOrFillType
    elseif type(cropOrFillType) == "string" and cropOrFillType ~= "" and cropOrFillType ~= "--" and cropOrFillType ~= "UNKNOWN"
        and g_fillTypeManager and g_fillTypeManager.getFillTypeIndexByName then
        local upper = cropOrFillType:upper()
        local idx = g_fillTypeManager:getFillTypeIndexByName(upper)
        if not idx and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName then
            local canonical = RHM_CombineSettingsDatabase:getCanonicalCropName(upper)
            if canonical and canonical ~= upper then
                idx = g_fillTypeManager:getFillTypeIndexByName(canonical)
            end
        end
        return idx
    end
    return nil
end

local function resolveCropContextFromVehicle(vehicle, fillType)
    local cropName = (type(fillType) == "string") and fillType or nil
    local fillTypeIdx = (type(fillType) == "number" and fillType ~= FillType.UNKNOWN and fillType > 0) and fillType or nil
    local machineType = "grain"
    local isPickup = false

    if vehicle and vehicle.spec_rhm_Combine then
        local rhmSpec = vehicle.spec_rhm_Combine
        machineType = rhmSpec.machineType or "grain"
        isPickup = (rhmSpec.data and rhmSpec.data.isPickup == true) or false
        if not fillTypeIdx and rhmSpec.lastFillType and rhmSpec.lastFillType ~= FillType.UNKNOWN and rhmSpec.lastFillType > 0 then
            fillTypeIdx = rhmSpec.lastFillType
        end
        if (not cropName or cropName == "" or cropName == "--") and rhmSpec.combineMemory then
            cropName = rhmSpec.combineMemory.currentCrop
        end
    end

    if (not cropName or cropName == "" or cropName == "--" or cropName == "UNKNOWN")
        and fillTypeIdx ~= nil and g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex then
        cropName = g_fillTypeManager:getFillTypeNameByIndex(fillTypeIdx)
    end

    return cropName, fillTypeIdx, machineType, isPickup
end

---Resolves upper acceptable harvest moisture limit (%) for a crop.
---Prioritizes native RHM_MoistureSystem profile; queries external provider only when External Sync is active.
---@param cropName string|nil
---@param fillTypeIndex number|nil
---@param machineType string|nil
---@param isPickup boolean|nil
---@return number limitPct
function RHM_MoistureAdapter.getCropMoistureLimit(cropName, fillTypeIndex, machineType, isPickup)
    local fillTypeIdx = resolveFillTypeIndex(fillTypeIndex) or resolveFillTypeIndex(cropName)

    local resolvedCrop = cropName
    if (not resolvedCrop or resolvedCrop == "" or resolvedCrop == "--" or resolvedCrop == "UNKNOWN")
        and fillTypeIdx ~= nil and g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex then
        resolvedCrop = g_fillTypeManager:getFillTypeNameByIndex(fillTypeIdx)
    end

    local isExtMode = (RHM_MoistureAdapter.getMoistureSourceMode() == 2)
    local extProvider, extKind, extId = nil, nil, nil
    if isExtMode then
        extProvider, extKind, extId = RHM_MoistureAdapter.getProvider()
    end

    -- Protect subterranean root crops and whole-crop forage choppers from grain-style external overrides
    local nativeSys = RHM_MoistureAdapter.getNativeSystem()
    local profile = nil
    if nativeSys ~= nil and nativeSys.resolveCropProfile ~= nil then
        profile = nativeSys:resolveCropProfile(resolvedCrop, machineType, isPickup)
        if profile ~= nil and profile.limit ~= nil
            and (profile.mode == RHM_MoistureSystem.MODE_SOIL or profile.mode == RHM_MoistureSystem.MODE_FORAGE)
            and not (isExtMode and providerSupportsChannel(extProvider, extKind, profile.mode)) then
            return profile.limit
        end
    end

    -- External provider limit lookup ONLY when External Sync mode is explicitly active
    if isExtMode and extProvider ~= nil then
        if extKind == "api" and type(extProvider.getCropMoistureLimit) == "function" then
            local mode = (profile ~= nil and profile.mode) or "grain"
            local ctx = fillProviderCtx(nil, nil, false, machineType, isPickup == true, nil, resolvedCrop, mode)
            local rawLim = extProvider.getCropMoistureLimit(resolvedCrop, fillTypeIdx, ctx)
            local safeLim = sanitizeExternalLimit(rawLim)
            if safeLim ~= nil then
                return safeLim
            end
        elseif extKind == "global" and fillTypeIdx ~= nil then
            local cvm = RHM_MoistureAdapter.getProviderCropValueMap(extProvider)
            if cvm ~= nil and type(cvm.getIdealRange) == "function" then
                local _, idealMax = cvm.getIdealRange(fillTypeIdx)
                if idealMax == nil and type(extProvider.getBaseCropFillType) == "function" then
                    local baseFt = extProvider:getBaseCropFillType(fillTypeIdx)
                    if baseFt ~= nil then
                        _, idealMax = cvm.getIdealRange(baseFt)
                    end
                end
                local safeLim = sanitizeExternalLimit(idealMax)
                if safeLim ~= nil then
                    return safeLim
                end
            end
        elseif extKind == "grain" and type(extProvider.cropByName) == "function"
            and type(resolvedCrop) == "string" and resolvedCrop ~= "" then
            local cropInfo = extProvider.cropByName(resolvedCrop)
            if type(cropInfo) == "table" then
                local limVal = isFiniteNumber(cropInfo.limit) and cropInfo.limit or 0
                local harvVal = isFiniteNumber(cropInfo.harvest) and cropInfo.harvest or 0
                local safeLim = sanitizeExternalLimit(math.max(limVal, harvVal))
                if safeLim ~= nil then
                    return safeLim
                end
            end
        end
    end

    if profile ~= nil and profile.limit ~= nil then
        return profile.limit
    end

    if type(resolvedCrop) == "string" and resolvedCrop ~= "" and resolvedCrop ~= "--" and resolvedCrop ~= "UNKNOWN"
        and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getSettingsForCrop then
        local settings = RHM_CombineSettingsDatabase:getSettingsForCrop(resolvedCrop, nil)
        if settings and settings.moistureLimit then
            return settings.moistureLimit
        end
    end

    return 14.5
end

---Logs moisture engine mode and any detected external moisture provider on mission load.
function RHM_MoistureAdapter.initialize()
    local provider, kind, provId = RHM_MoistureAdapter.getProvider()
    local modeStr = (RHM_MoistureAdapter.getMoistureSourceMode() == 2) and "External Sync" or "Built-in (RHM)"
    if provider ~= nil then
        rhm_log(string.format(
            "[OK] RHM_MoistureAdapter: Mode=%s | External environmental moisture provider detected (%s:%s).",
            modeStr,
            tostring(kind),
            tostring(provId)
        ))
    else
        rhm_log(string.format("[OK] RHM_MoistureAdapter: Mode=%s | Native 3-layer RHM_MoistureSystem active.", modeStr))
    end
end

---Fetches the moisture level for a specific fill type in a specific vehicle from an external provider.
---@param vehicle table|number The vehicle instance or unique ID
---@param fillType number|string The FS25 fill type enum or name
---@param fillUnitIndex number|nil Optional fill unit index
---@return number|nil Moisture percentage (0.0 to 100.0) or nil if unavailable
function RHM_MoistureAdapter.getObjectMoisture(vehicle, fillType, fillUnitIndex)
    local provider, kind = RHM_MoistureAdapter.getProvider()
    if provider == nil or not vehicle then return nil end

    if kind == "api" then
        if type(provider.getObjectMoisture) == "function" then
            local ftIdx = resolveFillTypeIndex(fillType)
            local result = provider.getObjectMoisture(vehicle, ftIdx, fillUnitIndex)
            return sanitizeExternalMoisture(result)
        end
        return nil
    end

    if kind == "grain" then
        if type(provider.live) == "table" and type(vehicle) == "table" then
            local liveEntry = provider.live[vehicle]
            if liveEntry ~= nil then
                return sanitizeExternalMoisture(liveEntry.v)
            end
        end
        if type(provider.getLoad) == "function" and type(vehicle) == "table" then
            if fillUnitIndex ~= nil then
                local val = provider.getLoad(vehicle, fillUnitIndex)
                return sanitizeExternalMoisture(val)
            elseif vehicle.getFillUnits ~= nil then
                local targetFtIdx = resolveFillTypeIndex(fillType)
                local fillUnits = vehicle:getFillUnits()
                if type(fillUnits) == "table" then
                    for idx, _ in pairs(fillUnits) do
                        local unitFt = vehicle.getFillUnitFillType ~= nil and vehicle:getFillUnitFillType(idx) or nil
                        local unitLvl = vehicle.getFillUnitFillLevel ~= nil and vehicle:getFillUnitFillLevel(idx) or 0
                        if unitLvl > 0.1 and (targetFtIdx == nil or unitFt == targetFtIdx) then
                            local val = provider.getLoad(vehicle, idx)
                            local safeM = sanitizeExternalMoisture(val)
                            if safeM ~= nil then
                                return safeM
                            end
                        end
                    end
                end
            end
        end
        return nil
    end

    local targetObj = vehicle
    if type(vehicle) == "table" and vehicle.spec_siloExtension ~= nil
        and type(provider.getParentSiloForExtension) == "function" then
        local parentSilo = provider:getParentSiloForExtension(vehicle)
        if parentSilo ~= nil then
            targetObj = parentSilo
        end
    end

    local uniqueId = nil
    if type(targetObj) == "table" then
        uniqueId = (targetObj.getUniqueId and targetObj:getUniqueId()) or targetObj.uniqueId
    elseif type(targetObj) == "string" or type(targetObj) == "number" then
        uniqueId = targetObj
    end

    if uniqueId and provider.objectInfo then
        if provider.ensureObjectMoistureLoaded and type(targetObj) == "table" then
            provider:ensureObjectMoistureLoaded(targetObj)
        end

        local objectData = provider.objectInfo[uniqueId]
        if objectData then
            local fillTypeName = nil
            if type(fillType) == "number" and g_fillTypeManager then
                fillTypeName = g_fillTypeManager:getFillTypeNameByIndex(fillType)
            elseif type(fillType) == "string" then
                fillTypeName = fillType
            end

            if fillTypeName and objectData[fillTypeName] and objectData[fillTypeName].moisture then
                return sanitizeExternalMoisture(objectData[fillTypeName].moisture)
            end

            if fillTypeName then
                local upper = fillTypeName:upper()
                for name, data in pairs(objectData) do
                    if name:upper() == upper and data and data.moisture then
                        return sanitizeExternalMoisture(data.moisture)
                    end
                end
            else
                for _, data in pairs(objectData) do
                    if data and data.moisture and type(data.moisture) == "number" then
                        return sanitizeExternalMoisture(data.moisture)
                    end
                end
            end
        end
    end

    if uniqueId ~= nil and type(provider.getObjectMoisture) == "function" then
        local ftIdx = resolveFillTypeIndex(fillType)
        local result = provider:getObjectMoisture(uniqueId, ftIdx or fillType)
        local safeM = sanitizeExternalMoisture(result)
        if safeM ~= nil then
            return safeM
        end
    end

    return nil
end

-- Queries ONLY an active external moisture provider at world (x, z); returns nil if none or unavailable.
local function queryExternalPositionMoisture(x, z, cropName, fillTypeIdx, machineType, isPickup, vehicle, moistureMode)
    if type(x) ~= "number" or type(z) ~= "number" or RHM_MoistureAdapter.getMoistureSourceMode() ~= 2 then
        return nil
    end
    local provider, kind = RHM_MoistureAdapter.getProvider()
    if provider ~= nil and kind == "api" and type(provider.getMoistureAtPosition) == "function" then
        local ftIdx = resolveFillTypeIndex(fillTypeIdx) or resolveFillTypeIndex(cropName)
        local ctx = fillProviderCtx(x, z, true, machineType, isPickup == true, vehicle, cropName, moistureMode or "grain")
        local val = provider.getMoistureAtPosition(x, z, cropName, ftIdx, ctx)
        local safeM = sanitizeExternalMoisture(val)
        if safeM ~= nil then
            return safeM
        end
    elseif provider ~= nil and kind == "global" and type(provider.getMoistureAtPosition) == "function" then
        local result = provider:getMoistureAtPosition(x, z)
        local safeM = sanitizeExternalMoisture(result)
        if safeM ~= nil then
            return safeM
        end
    elseif provider ~= nil and kind == "grain" and type(provider.cropByName) == "function" and type(provider.moistFor) == "function" then
        local safeCrop = (type(cropName) == "string" and cropName ~= "") and cropName or "WHEAT"
        local cropDef = provider.cropByName(safeCrop)
        if cropDef ~= nil then
            local wet = (type(provider.wetness) == "function" and provider.wetness()) or 0
            local flId = (g_farmlandManager and g_farmlandManager.getFarmlandIdAtWorldPosition)
                and (g_farmlandManager:getFarmlandIdAtWorldPosition(x, z) or 0) or 0
            local val = provider.moistFor(cropDef, wet, flId, x, z)
            local safeM = sanitizeExternalMoisture(val)
            if safeM ~= nil then
                return safeM
            end
        end
    end
    return nil
end

---Fetches moisture level at a specific world coordinate from an external provider (when External Sync is enabled)
---or from the native RHM_MoistureSystem.
---@param x number X coordinate
---@param z number Z coordinate
---@param cropName string|nil Optional crop name for native sampling
---@return number|nil Moisture percentage (0.0 to 100.0)
function RHM_MoistureAdapter.getMoistureAtPosition(x, z, cropName)
    if not x or not z then return nil end

    local extM = queryExternalPositionMoisture(x, z, cropName)
    if extM ~= nil then
        return extM
    end

    local nativeSys = RHM_MoistureAdapter.getNativeSystem()
    if nativeSys ~= nil then
        local sample = nativeSys:sampleAt(x, z, cropName or "WHEAT", "grain", false)
        return sample and sample.primaryMoisturePct or nil
    end

    return nil
end

---EN: Retrieves current environment daytime in hours (0.0 to 24.0) and precipitation status.
---UA: Отримує поточний час доби в годинах (0.0 - 24.0) та статус опадів (чи йде дощ).
---@return number dayTimeHours Current hour in mission time (default 12.0)
---@return boolean isRaining True if precipitation is currently active
function RHM_MoistureAdapter.getEnvironmentContext()
    local dayTimeHours = 12.0
    local isRaining = false
    if g_currentMission and g_currentMission.environment then
        if g_currentMission.environment.dayTime then
            dayTimeHours = g_currentMission.environment.dayTime / 3600000
        elseif g_currentMission.environment.currentHour then
            dayTimeHours = g_currentMission.environment.currentHour + (g_currentMission.environment.currentMinute or 0) / 60
        end
        local weather = g_currentMission.environment.weather
        if weather and weather.getIsRaining
            and (not RHM_MoistureSystem or not RHM_MoistureSystem.isNativeWeatherReady or RHM_MoistureSystem.isNativeWeatherReady(weather)) then
            isRaining = weather:getIsRaining()
        end
    end
    return dayTimeHours, isRaining
end

---EN: Fallback diurnal moisture estimator (used only if RHM_MoistureSystem is not yet instantiated).
---UA: Резервний розрахунок добової вологості (лише якщо RHM_MoistureSystem ще не створено).
---@param dayTimeHours number|nil
---@param isRaining boolean|nil
---@param cropMoistureLimit number|nil
---@return number moisturePct
function RHM_MoistureAdapter.calculateAmbientMoisture(dayTimeHours, isRaining, cropMoistureLimit)
    if dayTimeHours == nil or isRaining == nil then
        local envHours, envRain = RHM_MoistureAdapter.getEnvironmentContext()
        dayTimeHours = dayTimeHours or envHours
        if isRaining == nil then
            isRaining = envRain
        end
    end

    local limit = (type(cropMoistureLimit) == "number" and cropMoistureLimit > 0) and cropMoistureLimit or 14.5
    local diurnalFactor = math.cos((dayTimeHours - 3.0) * 0.2617993877991494)
    local baseMoisture = math.max(5.5, limit - 1.5)
    local dewSwing = (limit < 12.0) and 4.0 or 5.5
    local drySwing = (limit < 12.0) and 1.0 or 1.5
    if diurnalFactor > 0 then
        baseMoisture = baseMoisture + (diurnalFactor * dewSwing)
    else
        baseMoisture = baseMoisture + (diurnalFactor * drySwing)
    end

    if isRaining then
        baseMoisture = math.max(baseMoisture, math.min(30.0, limit + 8.0))
    end

    return baseMoisture
end

---EN: Resolves live sampling coordinates (world X, Z) at the active cutting bar center (with vehicle fallback).
---UA: Визначає поточні світові координати (X, Z) центру активної жатки (або самої машини).
---@param vehicle table|nil
---@return number|nil x
---@return number|nil z
---@return table|nil activeCutter
function RHM_MoistureAdapter.resolveSamplingPosition(vehicle)
    if not vehicle then
        return nil, nil, nil
    end

    local activeCutter = nil
    if rhm_Combine and rhm_Combine.getAllAttachedCutters then
        local spec = vehicle.spec_rhm_Combine
        local cutters = rhm_Combine.getAllAttachedCutters(vehicle, spec and spec._attachedCuttersBuffer)
        local fallbackCutter = nil
        for cutter, _ in pairs(cutters) do
            if cutter then
                if not fallbackCutter then
                    fallbackCutter = cutter
                end
                if cutter.getIsTurnedOn and cutter:getIsTurnedOn() then
                    activeCutter = cutter
                    break
                end
            end
        end
        if not activeCutter then
            activeCutter = fallbackCutter
        end
    end

    if activeCutter ~= nil then
        if activeCutter.spec_workArea and activeCutter.spec_workArea.workAreas then
            for _, wa in pairs(activeCutter.spec_workArea.workAreas) do
                if wa.start and wa.width and (not entityExists or (entityExists(wa.start) and entityExists(wa.width))) then
                    local sx, _, sz = getWorldTranslation(wa.start)
                    local wx, _, wz = getWorldTranslation(wa.width)
                    if wa.height and (not entityExists or entityExists(wa.height)) then
                        local hx, _, hz = getWorldTranslation(wa.height)
                        return (sx + wx + hx) / 3.0, (sz + wz + hz) / 3.0, activeCutter
                    end
                    return (sx + wx) * 0.5, (sz + wz) * 0.5, activeCutter
                end
            end
        end

        local cutterNode = (activeCutter.rootNode and (not entityExists or entityExists(activeCutter.rootNode)) and activeCutter.rootNode)
            or (activeCutter.components and activeCutter.components[1] and activeCutter.components[1].node)
        if cutterNode and (not entityExists or entityExists(cutterNode)) then
            local cx, _, cz = getWorldTranslation(cutterNode)
            return cx, cz, activeCutter
        end
    end

    local vehNode = (vehicle.components and vehicle.components[1] and vehicle.components[1].node) or vehicle.rootNode
    if vehNode and (not entityExists or entityExists(vehNode)) then
        local vx, _, vz = getWorldTranslation(vehNode)
        return vx, vz, activeCutter
    end

    return nil, nil, activeCutter
end

-- Queries an external provider for grain moisture at the active cutter position or vehicle tank
local function queryExternalVehicleMoisture(
    vehicle, fillType, cropName, preferFieldPosition, cx, cz, activeCutter, machineType, isPickup, moistureMode
)
    local provider, kind = RHM_MoistureAdapter.getProvider()
    if provider == nil or vehicle == nil then
        return nil
    end

    if kind == "api" then
        local ftIdx = resolveFillTypeIndex(fillType) or resolveFillTypeIndex(cropName)
        local ctx = fillProviderCtx(
            cx, cz, preferFieldPosition == true, machineType, isPickup == true, vehicle, cropName, moistureMode or "grain"
        )
        if type(provider.getVehicleMoisture) == "function" then
            local val = provider.getVehicleMoisture(vehicle, ftIdx, ctx)
            local safeM = sanitizeExternalMoisture(val)
            if safeM ~= nil then
                return safeM
            end
        end
        if preferFieldPosition and type(cx) == "number" and type(cz) == "number"
            and type(provider.getMoistureAtPosition) == "function" then
            local val = provider.getMoistureAtPosition(cx, cz, cropName, ftIdx, ctx)
            local safeM = sanitizeExternalMoisture(val)
            if safeM ~= nil then
                return safeM
            end
        end
        if type(provider.getObjectMoisture) == "function" then
            local objM = RHM_MoistureAdapter.getObjectMoisture(vehicle, ftIdx, nil)
            if objM ~= nil then
                return objM
            end
        end
        if type(cx) == "number" and type(cz) == "number"
            and type(provider.getMoistureAtPosition) == "function" then
            local val = provider.getMoistureAtPosition(cx, cz, cropName, ftIdx, ctx)
            local safeM = sanitizeExternalMoisture(val)
            if safeM ~= nil then
                return safeM
            end
        end
    elseif kind == "global" then
        if preferFieldPosition and type(cx) == "number" and type(cz) == "number" then
            -- Swath pile properties if picking up a windrow
            if activeCutter ~= nil and ((activeCutter.spec_cutter and activeCutter.spec_cutter.useWindrow) or activeCutter.spec_pickup ~= nil) then
                local tracker = g_currentMission and g_currentMission.groundPropertyTracker
                if tracker ~= nil and type(tracker.getPilePropertiesAtPosition) == "function" then
                    local fillTypeIdx = resolveFillTypeIndex(fillType)
                    if not fillTypeIdx and activeCutter.spec_cutter and activeCutter.spec_cutter.currentInputFillType then
                        fillTypeIdx = activeCutter.spec_cutter.currentInputFillType
                    end
                    if fillTypeIdx and fillTypeIdx ~= FillType.UNKNOWN then
                        local props = tracker:getPilePropertiesAtPosition(cx, cz, fillTypeIdx)
                        local safeM = props ~= nil and sanitizeExternalMoisture(props.moisture) or nil
                        if safeM ~= nil then
                            return safeM
                        end
                    end
                end
            end
            if type(provider.getMoistureAtPosition) == "function" then
                local val = provider:getMoistureAtPosition(cx, cz)
                local safeM = sanitizeExternalMoisture(val)
                if safeM ~= nil then
                    return safeM
                end
            end
        end

        if fillType and fillType ~= FillType.UNKNOWN then
            local objM = RHM_MoistureAdapter.getObjectMoisture(vehicle, fillType)
            if objM ~= nil then
                return objM
            end
        end

        if type(cx) == "number" and type(cz) == "number" and type(provider.getMoistureAtPosition) == "function" then
            local val = provider:getMoistureAtPosition(cx, cz)
            local safeM = sanitizeExternalMoisture(val)
            if safeM ~= nil then
                return safeM
            end
        end
    elseif kind == "grain" then
        if type(provider.cropByName) == "function" and type(provider.moistFor) == "function"
            and type(cx) == "number" and type(cz) == "number" then
            local safeCrop = (type(cropName) == "string" and cropName ~= "") and cropName or "WHEAT"
            local cropDef = provider.cropByName(safeCrop)
            if cropDef ~= nil then
                local wet = (type(provider.wetness) == "function" and provider.wetness()) or 0
                local flId = (g_farmlandManager and g_farmlandManager.getFarmlandIdAtWorldPosition)
                    and (g_farmlandManager:getFarmlandIdAtWorldPosition(cx, cz) or 0) or 0
                local val = provider.moistFor(cropDef, wet, flId, cx, cz)
                local safeM = sanitizeExternalMoisture(val)
                if safeM ~= nil then
                    return safeM
                end
            end
        end
        local objM = RHM_MoistureAdapter.getObjectMoisture(vehicle, fillType)
        if objM and objM > 0 then
            return objM
        end
    end

    return nil
end

---EN: Samples complete 3-layer moisture & microclimate state for a combine into `out` (zero allocations when reused).
---    Always computes native straw/dew and soil layers; overrides grain % only when External Sync mode is selected.
---UA: Визначає повний 3-шаровий стан вологості для комбайна у таблицю `out` (нуль алокацій).
---@param out table|nil Reusable output table
---@param vehicle table|nil
---@param fillType number|string|nil
---@param preferFieldPosition boolean|nil
---@return table sample
function RHM_MoistureAdapter.sampleVehicleMoistureInto(out, vehicle, fillType, preferFieldPosition)
    local target = out or RHM_MoistureAdapter._scratchSample
    local cropName, fillTypeIdx, machineType, isPickup = resolveCropContextFromVehicle(vehicle, fillType)
    local cx, cz, activeCutter = RHM_MoistureAdapter.resolveSamplingPosition(vehicle)

    if activeCutter ~= nil and ((activeCutter.spec_cutter and activeCutter.spec_cutter.useWindrow) or activeCutter.spec_pickup ~= nil) then
        isPickup = true
    end

    if preferFieldPosition == nil and vehicle ~= nil and rhm_Combine ~= nil and rhm_Combine.getIsCutterWorking ~= nil then
        preferFieldPosition = (rhm_Combine.getIsCutterWorking(vehicle) == true)
    end

    local nativeSys = RHM_MoistureAdapter.getNativeSystem()
    if nativeSys ~= nil then
        nativeSys:sampleInto(target, cx, cz, cropName, machineType, isPickup)
    else
        local dayTimeHours, isRaining = RHM_MoistureAdapter.getEnvironmentContext()
        local limit = RHM_MoistureAdapter.getCropMoistureLimit(cropName, fillTypeIdx, machineType, isPickup)
        local fallbackM = RHM_MoistureAdapter.calculateAmbientMoisture(dayTimeHours, isRaining, limit)
        target.primaryMoisturePct = fallbackM
        target.moistureMode = (machineType == "root") and "soil" or "grain"
        target.moistureLimitPct = limit
        target.moistureMinDryPct = 0.0
        target.dryLossRate = 0.0
        target.drynessIndex = 0.0
        target.soilFrost = 0.0
        target.ambientTempC = 18.0
        target.soilClodFactor = 1.0
        target.grainMoisturePct = fallbackM
        target.strawWetnessPct = isRaining and 90.0 or 15.0
        target.strawWetnessRatio = isRaining and 0.90 or 0.15
        target.soilMoisturePct = isRaining and 28.0 or 18.0
        target.soilWetnessRatio = isRaining and 0.62 or 0.24
        target.soilState = isRaining and "sticky" or "optimal"
        target.soilTypeIdx = 0
        target.trendPerHour = 0.0
        target.microTag = "flat"
        target.isRaining = isRaining
        target.source = "rhm"
    end

    -- Optional External Sync: apply external provider readings ONLY when explicitly enabled in server settings.
    -- Native RHM soil & forage layers remain protected unless an API provider opts in via supportsSoil/supportsForage.
    if RHM_MoistureAdapter.getMoistureSourceMode() == 2 then
        local provider, kind = RHM_MoistureAdapter.getProvider()
        if provider ~= nil and providerSupportsChannel(provider, kind, target.moistureMode) then
            local extM = queryExternalVehicleMoisture(
                vehicle,
                fillType,
                cropName,
                preferFieldPosition,
                cx,
                cz,
                activeCutter,
                machineType,
                isPickup,
                target.moistureMode
            )
            if extM ~= nil and extM > 0.1 then
                target.primaryMoisturePct = extM
                if RHM_MoistureSystem ~= nil and target.moistureMode == RHM_MoistureSystem.MODE_SOIL then
                    target.soilMoisturePct = extM
                else
                    target.grainMoisturePct = extM
                end
                local extLim = RHM_MoistureAdapter.getCropMoistureLimit(cropName, fillTypeIdx, machineType, isPickup)
                target.moistureLimitPct = extLim
                if (kind == "api" and type(provider.getCropMoistureMinDry) == "function") or kind == "global" then
                    target.moistureMinDryPct = RHM_MoistureAdapter.getCropMoistureMinDry(cropName, fillTypeIdx, machineType, isPickup)
                end
                if (target.moistureMinDryPct or 0) > 0 and extLim and target.moistureMinDryPct >= (extLim - 1.5) then
                    target.moistureMinDryPct = (extLim >= 6.5) and math.max(0.0, extLim - 2.5) or 0.0
                end
                target.source = "external"
            end
        end
    end

    return target
end

---EN: Samples complete 3-layer moisture & microclimate state at world (x, z) into `out` (zero allocations when reused).
---    Respects Moisture Source setting: applies external grain moisture & limit when External Sync is active.
function RHM_MoistureAdapter.samplePositionInto(out, x, z, cropName, machineType, isPickup, fillTypeIdx)
    local target = out or RHM_MoistureAdapter._scratchSample
    local resolvedIdx = resolveFillTypeIndex(fillTypeIdx) or resolveFillTypeIndex(cropName)
    local nativeSys = RHM_MoistureAdapter.getNativeSystem()

    if nativeSys ~= nil then
        nativeSys:sampleInto(target, x, z, cropName, machineType, isPickup)
    else
        local dayTimeHours, isRaining = RHM_MoistureAdapter.getEnvironmentContext()
        local limit = RHM_MoistureAdapter.getCropMoistureLimit(cropName, resolvedIdx, machineType, isPickup)
        local fallbackM = RHM_MoistureAdapter.calculateAmbientMoisture(dayTimeHours, isRaining, limit)
        target.primaryMoisturePct = fallbackM
        target.moistureMode = (machineType == "root") and "soil" or "grain"
        target.moistureLimitPct = limit
        target.moistureMinDryPct = 0.0
        target.dryLossRate = 0.0
        target.drynessIndex = 0.0
        target.soilFrost = 0.0
        target.ambientTempC = 18.0
        target.soilClodFactor = 1.0
        target.grainMoisturePct = fallbackM
        target.strawWetnessPct = isRaining and 90.0 or 15.0
        target.strawWetnessRatio = isRaining and 0.90 or 0.15
        target.soilMoisturePct = isRaining and 28.0 or 18.0
        target.soilWetnessRatio = isRaining and 0.62 or 0.24
        target.soilState = isRaining and "sticky" or "optimal"
        target.soilTypeIdx = 0
        target.trendPerHour = 0.0
        target.microTag = "flat"
        target.isRaining = isRaining
        target.source = "rhm"
    end

    if RHM_MoistureAdapter.getMoistureSourceMode() == 2 and x ~= nil and z ~= nil then
        local provider, kind = RHM_MoistureAdapter.getProvider()
        if provider ~= nil and providerSupportsChannel(provider, kind, target.moistureMode) then
            local extM = nil
            if isPickup == true and kind == "global" and resolvedIdx ~= nil then
                local tracker = g_currentMission and g_currentMission.groundPropertyTracker
                if tracker ~= nil and type(tracker.getPilePropertiesAtPosition) == "function" then
                    local props = tracker:getPilePropertiesAtPosition(x, z, resolvedIdx)
                    extM = props ~= nil and sanitizeExternalMoisture(props.moisture) or nil
                end
            end
            if extM == nil then
                extM = queryExternalPositionMoisture(x, z, cropName, resolvedIdx, machineType, isPickup, nil, target.moistureMode)
            end
            if extM ~= nil then
                target.primaryMoisturePct = extM
                if RHM_MoistureSystem ~= nil and target.moistureMode == RHM_MoistureSystem.MODE_SOIL then
                    target.soilMoisturePct = extM
                else
                    target.grainMoisturePct = extM
                end
                local extLim = RHM_MoistureAdapter.getCropMoistureLimit(cropName, resolvedIdx, machineType, isPickup)
                target.moistureLimitPct = extLim
                if (kind == "api" and type(provider.getCropMoistureMinDry) == "function") or kind == "global" then
                    target.moistureMinDryPct = RHM_MoistureAdapter.getCropMoistureMinDry(cropName, resolvedIdx, machineType, isPickup)
                end
                if (target.moistureMinDryPct or 0) > 0 and extLim and target.moistureMinDryPct >= (extLim - 1.5) then
                    target.moistureMinDryPct = (extLim >= 6.5) and math.max(0.0, extLim - 2.5) or 0.0
                end
                target.source = "external"
            end
        end
    end

    return target
end

---EN: Resolves live field moisture (%) directly at the active cutter position.
---UA: Отримує живу вологість (%) безпосередньо у точці під активною жаткою.
---@param vehicle table|nil
---@param fillType number|string|nil
---@return number|nil moisturePct
function RHM_MoistureAdapter.getLiveFieldMoisture(vehicle, fillType)
    if vehicle == nil then
        return nil
    end
    local sample = RHM_MoistureAdapter.sampleVehicleMoistureInto(RHM_MoistureAdapter._scratchSample, vehicle, fillType, true)
    return sample and sample.primaryMoisturePct or nil
end

---EN: Resolves standing crop or soil moisture (%) for a combine vehicle.
---UA: Визначає вологість культури або ґрунту (%) для комбайна.
---@param vehicle table|nil
---@param fillType number|string|nil
---@param preferFieldPosition boolean|nil
---@return number moisturePct
function RHM_MoistureAdapter.getStandingCropMoisture(vehicle, fillType, preferFieldPosition)
    local sample = RHM_MoistureAdapter.sampleVehicleMoistureInto(RHM_MoistureAdapter._scratchSample, vehicle, fillType, preferFieldPosition)
    return (sample and sample.primaryMoisturePct) or 14.0
end

---EN: Returns harvest drying window forecast at the vehicle's current cutting position.
---UA: Повертає прогноз вікна висихання в поточній позиції комбайна.
---@param vehicle table|nil
---@param fillType number|string|nil
---@return table|nil forecast
function RHM_MoistureAdapter.getHarvestWindowForecast(vehicle, fillType)
    local nativeSys = RHM_MoistureAdapter.getNativeSystem()
    if nativeSys == nil or vehicle == nil then
        return nil
    end
    local cropName, _, machineType, isPickup = resolveCropContextFromVehicle(vehicle, fillType)
    local cx, cz, activeCutter = RHM_MoistureAdapter.resolveSamplingPosition(vehicle)
    if activeCutter ~= nil and ((activeCutter.spec_cutter and activeCutter.spec_cutter.useWindrow) or activeCutter.spec_pickup ~= nil) then
        isPickup = true
    end
    local overridePct, overrideLimit = nil, nil
    if RHM_MoistureAdapter.getMoistureSourceMode() == 2 then
        local sample = RHM_MoistureAdapter.sampleVehicleMoistureInto(RHM_MoistureAdapter._scratchSample, vehicle, fillType, nil)
        if sample ~= nil and sample.source == "external" then
            overridePct = sample.primaryMoisturePct
            overrideLimit = sample.moistureLimitPct
        end
    end
    return nativeSys:getHarvestWindowForecast(cx, cz, cropName, machineType, isPickup, overridePct, overrideLimit)
end

---EN: Returns the lower optimal moisture threshold (minDry %) for a crop before over-dry losses apply.
---UA: Повертає нижню межу оптимальної вологості культури (minDry %) до початку втрат від пересихання.
---@param cropName string|nil
---@param fillType number|string|nil
---@param machineType string|nil
---@param isPickup boolean|nil
---@return number minDryPct
function RHM_MoistureAdapter.getCropMoistureMinDry(cropName, fillType, machineType, isPickup)
    local resolvedName = cropName
    local resolvedIdx = resolveFillTypeIndex(fillType) or resolveFillTypeIndex(cropName)
    if (resolvedName == nil or resolvedName == "") and resolvedIdx ~= nil and g_fillTypeManager ~= nil then
        local ft = g_fillTypeManager:getFillTypeByIndex(resolvedIdx)
        resolvedName = ft and ft.name or nil
    end

    local nativeSys = RHM_MoistureAdapter.getNativeSystem()
    local profile = nil
    if nativeSys ~= nil and nativeSys.resolveCropProfile ~= nil then
        profile = nativeSys:resolveCropProfile(resolvedName, machineType, isPickup)
    end

    if RHM_MoistureAdapter.getMoistureSourceMode() == 2 then
        local provider, kind = RHM_MoistureAdapter.getProvider()
        local mode = (profile ~= nil and profile.mode) or "grain"
        if provider ~= nil and kind == "api"
            and type(provider.getCropMoistureMinDry) == "function"
            and providerSupportsChannel(provider, kind, mode) then
            local ctx = fillProviderCtx(nil, nil, false, machineType, isPickup == true, nil, resolvedName, mode)
            local raw = provider.getCropMoistureMinDry(resolvedName, resolvedIdx, ctx)
            if isFiniteNumber(raw) and raw >= 0 then
                local pct = (raw > 0 and raw <= 1.0) and (raw * 100.0) or raw
                return math.max(0.0, math.min(50.0, pct))
            end
        elseif provider ~= nil and kind == "global"
            and resolvedIdx ~= nil
            and providerSupportsChannel(provider, kind, mode) then
            local cvm = RHM_MoistureAdapter.getProviderCropValueMap(provider)
            if cvm ~= nil and type(cvm.getIdealRange) == "function" then
                local idealMin = cvm.getIdealRange(resolvedIdx)
                if idealMin == nil and type(provider.getBaseCropFillType) == "function" then
                    local baseFt = provider:getBaseCropFillType(resolvedIdx)
                    if baseFt ~= nil then
                        idealMin = cvm.getIdealRange(baseFt)
                    end
                end
                if isFiniteNumber(idealMin) and idealMin >= 0 then
                    local pct = (idealMin > 0 and idealMin <= 1.0) and (idealMin * 100.0) or idealMin
                    return math.max(0.0, math.min(50.0, pct))
                end
            end
        end
    end

    if profile ~= nil and type(profile.minDry) == "number" then
        return profile.minDry
    end
    return 0.0
end
