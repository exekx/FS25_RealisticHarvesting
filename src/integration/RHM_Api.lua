-- ============================================================================
-- RHM_Api.lua
-- Realistic Harvesting Mod - Official Public Integration API (FS25)
-- ============================================================================
-- EN: Dedicated, zero-friction public API providing third-party integration
--     (telemetry dashboards, auxiliary wear systems, automated drivers, in-cab displays)
--     direct, read-only access to combine telemetry, load models, moisture,
--     settings, and hardware tiers.
-- UA: Офіційний публічний API для легкої інтеграції сторонніх скриптів
--     (телеметрія, системи зносу, автопілоти, кастомні дисплеї).
--     Надає безпечний доступ тільки для читання (read-only) до телеметрії,
--     навантаження двигуна, вологості, налаштувань та рівнів електроніки.
-- ============================================================================

RHM_Api = {}
RHM_Api.VERSION = "1.6.6.0-beta-4"
RHM_Api.listeners = {}
RHM_Api.wearProvider = nil

-- ============================================================================
-- 1. VEHICLE RESOLUTION & HIERARCHY TRAVERSAL
-- ============================================================================

---EN: Checks if a vehicle node is a genuine harvester, strictly excluding balers, cutting balers, mobile pelletizers, and bale shredders.
---UA: Перевіряє чи є транспортний засіб справжнім комбайном, суворо виключаючи преси, гранулятори та подрібнювачі тюків.
local function isGenuineCombine(node)
    if node == nil then return false end

    local storeItem = node.configFileName and g_storeManager and g_storeManager:getItemByXMLFilename(node.configFileName)
    local storeCat = (storeItem and storeItem.categoryName) and storeItem.categoryName:lower() or ""
    local typeLow = (node.typeName and node.typeName:lower()) or ""
    local isCotton = (node.spec_cottonHarvester ~= nil)
        or (typeLow == "cottonharvester" or typeLow:find("cottonharvester", 1, true) ~= nil)
        or (node.xmlFile and node.xmlFile:hasProperty("vehicle.cottonHarvester"))
        or (storeCat == "cottonharvesters" or storeCat == "cottonvehicles")

    if not isCotton then
        -- Filter out balers, cutting balers (BioBaler WB-55), mobile pelletizers, and bale shredders
        if node.spec_baler ~= nil or node.spec_pelletizer ~= nil or node.spec_strawHarvestPelletizer ~= nil or node.spec_baleShredder ~= nil then
            return false
        end
        if node.typeName then
            local tLower = node.typeName:lower()
            if tLower:find("baler") or tLower:find("pellet") or tLower:find("premos") or tLower:find("baleshredder") or tLower:find("biobaler") then
                return false
            end
        end
        if node.xmlFile and (node.xmlFile:hasProperty("vehicle.baler") or node.xmlFile:hasProperty("vehicle.pelletizer") or node.xmlFile:hasProperty("vehicle.baleShredder")) then
            return false
        end
    end

    -- Must have active RHM combine or authentic base harvester specialization
    return (node.spec_rhm_Combine ~= nil and node.spec_rhm_Combine.isRhmCombine == true)
        or node.spec_combine ~= nil
        or node.spec_forageHarvester ~= nil
        or node.spec_cottonHarvester ~= nil
        or node.spec_sugarCaneHarvester ~= nil
end

---EN: Recursively resolves a combine harvester instance from any passed vehicle,
---    tractor (with trailed root crop harvester), or attached implement.
---    Falls back to current controlled vehicle if vehicle is nil.
---UA: Безпечно знаходить екземпляр комбайна з будь-якого переданого транспорту,
---    трактора (з причіпним комбайном) або жатки. Якщо nil — бере керовану техніку.
---@param vehicle table|nil
---@return table|nil combineVehicle
function RHM_Api.findCombine(vehicle)
    local target = vehicle
    if target == nil and g_currentMission ~= nil then
        target = g_currentMission.controlledVehicle
    end
    -- Fallback 1: check if local player is sitting in an active combine
    if target == nil and RHM_Api.findPlayerEnteredCombine then
        target = RHM_Api.findPlayerEnteredCombine()
    end
    -- Fallback 2: check if any combine is active on player's farm
    if target == nil and RHM_Api.findActiveCombine then
        target = RHM_Api.findActiveCombine()
    end
    if target == nil then
        return nil
    end

    -- Fast-path: target itself is an RHM combine or harvester
    if isGenuineCombine(target) then
        return target
    end

    -- Check root vehicle
    if target.rootVehicle ~= nil and target.rootVehicle ~= target and isGenuineCombine(target.rootVehicle) then
        return target.rootVehicle
    end

    -- Helper for recursive depth search
    local visited = {}
    local function searchNode(node)
        if node == nil or visited[node] then
            return nil
        end
        visited[node] = true

        if isGenuineCombine(node) then
            return node
        end

        -- Check implements attached to this vehicle
        if node.getAttachedImplements ~= nil then
            local implements = node:getAttachedImplements()
            if implements ~= nil then
                for _, implement in ipairs(implements) do
                    local found = searchNode(implement.object)
                    if found ~= nil then
                        return found
                    end
                end
            end
        end

        -- Check attacher vehicle (up the chain)
        local parent = (node.getAttacherVehicle and node:getAttacherVehicle())
            or (node.spec_attachable and node.spec_attachable.attacherVehicle)
            or node.attacherVehicle
        if parent ~= nil then
            local found = searchNode(parent)
            if found ~= nil then
                return found
            end
        end

        return nil
    end

    local resolved = searchNode(target)
    if resolved == nil and target.rootVehicle ~= nil and target.rootVehicle ~= target then
        resolved = searchNode(target.rootVehicle)
    end
    return resolved
end

---EN: Resolves the active player farm ID reliably across FS25 singleplayer, multiplayer, and dedicated server.
---UA: Надійно визначає ID активної ферми поточного гравця в FS25.
---@return number farmId
function RHM_Api.getActiveFarmId()
    local spectatorId = FarmManager and FarmManager.SPECTATOR_FARM_ID
    local isMP = (g_currentMission ~= nil and g_currentMission.missionDynamicInfo ~= nil and g_currentMission.missionDynamicInfo.isMultiplayer == true)
    local function isValidFarm(id)
        return id ~= nil and id ~= 0 and (spectatorId == nil or id ~= spectatorId)
    end
    local function isSpectatorFarm(id)
        return id ~= nil and (id == 0 or (spectatorId ~= nil and id == spectatorId))
    end

    if g_currentMission ~= nil then
        local pFarm = nil
        if g_localPlayer ~= nil then
            pFarm = (g_localPlayer.getFarmId ~= nil and g_localPlayer:getFarmId()) or g_localPlayer.farmId
        end
        if pFarm == nil and g_currentMission.player ~= nil then
            pFarm = (g_currentMission.player.getFarmId ~= nil and g_currentMission.player:getFarmId()) or g_currentMission.player.farmId
        end
        if pFarm == nil and g_currentMission.getFarmId ~= nil then
            pFarm = g_currentMission:getFarmId()
        end
        if isValidFarm(pFarm) then
            return tonumber(pFarm)
        end
        if isMP and isSpectatorFarm(pFarm) then
            return 0
        end
    end
    return 1
end

---EN: Finds any actively operating combine harvester belonging to the farm.
---UA: Знаходить будь-який активний комбайн заданої ферми.
---@param farmId number|nil
---@return table|nil combine
function RHM_Api.findActiveCombine(farmId)
    local targetFarmId = farmId or RHM_Api.getActiveFarmId()
    if g_currentMission and g_currentMission.vehicleSystem then
        local vehicles = (g_currentMission.vehicleSystem.getVehicles and g_currentMission.vehicleSystem:getVehicles())
            or g_currentMission.vehicleSystem.vehicles
            or g_currentMission.vehicles
            or {}
        for _, veh in pairs(vehicles) do
            if type(veh) == "table" and veh.spec_rhm_Combine and (veh.getOwnerFarmId and veh:getOwnerFarmId() == targetFarmId) then
                if veh.spec_rhm_Combine.isActivelyHarvesting or (veh.getIsMotorStarted and veh:getIsMotorStarted()) then
                    return veh
                end
            end
        end
        for _, veh in pairs(vehicles) do
            if type(veh) == "table" and veh.spec_rhm_Combine and (veh.getOwnerFarmId and veh:getOwnerFarmId() == targetFarmId) then
                return veh
            end
        end
    end
    return nil
end

-- ============================================================================
-- 2. STATUS & HARDWARE IDENTIFICATION
-- ============================================================================

---EN: Returns true if the target vehicle is a functional combine managed by RHM.
---UA: Повертає true, якщо транспорт є активним комбайном під керуванням RHM.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isRHMActive(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    return combine ~= nil and combine.spec_rhm_Combine ~= nil
end

---EN: Returns the active version string of Realistic Harvesting mod.
---UA: Повертає версію Realistic Harvesting.
---@return string
function RHM_Api.getVersion()
    return RHM_Api.VERSION
end

---EN: Returns the machine harvester category: "grain", "forage", "root", "cotton", "grape", "olive", or "unknown".
---UA: Повертає категорію комбайна: "grain", "forage", "root", "cotton", "grape", "olive" або "unknown".
---@param vehicle table|nil
---@return string|nil machineType ("grain", "forage", "root", "cotton", "grape", "olive") or nil if unmanaged
function RHM_Api.getMachineType(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.combineMemory then
        return combine.spec_rhm_Combine.combineMemory.machineType or "grain"
    end
    return "unknown"
end

---EN: Returns the threshing mechanism type: "grain", "forage", "root", or "specialty".
---UA: Повертає тип молотильної системи: "grain", "forage", "root" або "specialty".
---@param vehicle table|nil
---@return string threshingType ("grain", "forage", "root", "specialty")
function RHM_Api.getThreshingType(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        return combine.spec_rhm_Combine.threshingType
            or (combine.spec_rhm_Combine.combineMemory and combine.spec_rhm_Combine.combineMemory.threshingType)
            or (combine.spec_rhm_Combine.loadCalculator and combine.spec_rhm_Combine.loadCalculator.threshingType)
            or "grain"
    end
    return "grain"
end

---EN: Returns true if target combine is a specialized grape harvester.
---UA: Повертає true, якщо комбайн є виноградозбиральним.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isGrapeHarvester(vehicle)
    return RHM_Api.getMachineType(vehicle) == "grape"
end

---EN: Returns true if target combine is a specialized olive harvester.
---UA: Повертає true, якщо комбайн є оливкозбиральним.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isOliveHarvester(vehicle)
    return RHM_Api.getMachineType(vehicle) == "olive"
end

---EN: Returns the installed electronic package level (1..4):
---    1: Mechanical, 2: Sensors, 3: Opti-Clean, 4: Opti-Harvest AI.
---UA: Повертає встановлений пакет електроніки (1..4).
---@param vehicle table|nil
---@return integer packageLevel (1..4)
function RHM_Api.getPackageLevel(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        return combine.spec_rhm_Combine.packageLevel or 1
    end
    return 1
end

-- ============================================================================
-- 3. ENGINE LOAD & POWER BREAKDOWN (FOR WEAR & TELEMETRY)
-- ============================================================================

---EN: Returns real physical engine load percentage (0.0 to 150.0+ %).
---    Reflects true mechanical resistance and cylinder power demand.
---    Returns nil if the vehicle is not an RHM-managed combine harvester.
---UA: Повертає реальне фізичне навантаження (0.0 .. 150.0+ %).
---@param vehicle table|nil
---@return number engineLoadPct
function RHM_Api.getEngineLoad(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        if spec.data and spec.data.load then
            return spec.data.load
        end
        if spec.loadCalculator then
            return spec.loadCalculator:getEngineLoad() or 0.0
        end
    end
    return 0.0
end

---EN: Returns normalized engine load factor strictly clamped between 0.0 and 1.0.
---    Essential for external damage, telemetry, and wear monitoring systems
---    that expect standard GIANTS 0.0..1.0 load domain.
---UA: Повертає нормалізоване навантаження суворо від 0.0 до 1.0 (0% .. 100%).
---@param vehicle table|nil
---@return number normalizedLoad (0.0 .. 1.0)
function RHM_Api.getNormalizedEngineLoad(vehicle)
    local raw = RHM_Api.getEngineLoad(vehicle) or 0.0
    return math.max(0.0, math.min(1.0, raw / 100.0))
end

---EN: Returns user-configured target engine load percentage (e.g., 90%).
---UA: Повертає задане цільове навантаження у відсотках.
---@param vehicle table|nil
---@return number targetLoadPct
function RHM_Api.getTargetEngineLoad(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.combineMemory then
        local mem = combine.spec_rhm_Combine.combineMemory
        if mem.currentSettings and mem.currentSettings.targetEngineLoad then
            return mem.currentSettings.targetEngineLoad
        end
    end
    return 90.0
end

---EN: Returns physical power distribution table in Horsepower (HP):
---    { pTotal, effectiveHp, pBase, pHeader, pProcess, pSoil }.
---UA: Повертає розкладку потужностей у кінських силах (к.с.):
---    { pTotal, effectiveHp, pBase, pHeader, pProcess, pChopper, pSoil }.
---@param vehicle table|nil
---@return table
function RHM_Api.getPowerBreakdown(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data then
            local d = spec.data
            return {
                pTotal      = d.totalDemandHp or 0.0,
                effectiveHp = d.effectiveEngineHp or 0.0,
                pBase       = d.basePowerHp or 0.0,
                pHeader     = d.headerPowerHp or 0.0,
                pProcess    = d.processPowerHp or 0.0,
                pChopper    = d.chopperPowerHp or 0.0,
                pSoil       = d.soilPowerHp or 0.0
            }
        end
        if spec.loadCalculator then
            local calc = spec.loadCalculator
            return {
                pTotal      = calc.lastPowerTotal or 0.0,
                effectiveHp = calc.lastEffectiveHp or calc.lastPowerEngine or 0.0,
                pBase       = calc.lastPowerBase or 0.0,
                pHeader     = calc.lastPowerHeader or 0.0,
                pProcess    = calc.lastPowerProcess or 0.0,
                pChopper    = calc.lastPowerChopper or 0.0,
                pSoil       = calc.lastPowerSoil or 0.0
            }
        end
    end
    return {
        pTotal      = 0.0,
        effectiveHp = 0.0,
        pBase       = 0.0,
        pHeader     = 0.0,
        pProcess    = 0.0,
        pChopper    = 0.0,
        pSoil       = 0.0
    }
end

---EN: Returns true if straw chopper is actively engaging and shredding crop residue.
---UA: Повертає true, якщо подрібнювач соломи активно подрібнює та розкидає солому.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isStrawChopperActive(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data then return spec.data.isStrawChopperActive == true end
        return spec.loadCalculator.isStrawChopperActive == true
    end
    return false
end

---EN: Returns instantaneous straw chopper power consumption in horsepower (HP).
---UA: Повертає поточну потужність подрібнювача соломи в кінських силах (к.с.).
---@param vehicle table|nil
---@return number chopperHp
function RHM_Api.getChopperPowerHp(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        return combine.spec_rhm_Combine.loadCalculator.lastPowerChopper or 0.0
    end
    return 0.0
end

---EN: Returns true if the vehicle is a self-propelled or trailed forage harvester (silage chopper).
---UA: Повертає true, якщо транспортний засіб є кормозбиральним комбайном (силосорізкою).
---@param vehicle table|nil
---@return boolean
function RHM_Api.isForageHarvester(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        local mType = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or ""
        return mType == "forage"
    end
    return false
end

---EN: Returns true if the attached harvesting tool is a grass/swath pickup header.
---UA: Повертає true, якщо підключене робоче знаряддя є підбирачем валків з землі.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isPickupActive(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        return combine.spec_rhm_Combine.data and combine.spec_rhm_Combine.data.isPickup == true or false
    end
    return false
end

---EN: Returns internal power distribution table for forage harvester stages in Horsepower (HP):
---    { feedPower, drumPower, blowerPower, totalProcessPower }.
---UA: Повертає розкладку потужностей механічних вузлів кормозбирального комбайна (к.с.):
---    { feedPower, drumPower, blowerPower, totalProcessPower }.
---@param vehicle table|nil
---@return table
function RHM_Api.getForagePowerBreakdown(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        local calc = combine.spec_rhm_Combine.loadCalculator
        return {
            feedPower         = calc.lastPowerForageFeed or 0.0,
            drumPower         = calc.lastPowerForageDrum or 0.0,
            blowerPower       = calc.lastPowerForageBlower or 0.0,
            totalProcessPower = calc.lastPowerProcess or 0.0
        }
    end
    return {
        feedPower         = 0.0,
        drumPower         = 0.0,
        blowerPower       = 0.0,
        totalProcessPower = 0.0
    }
end

---EN: Returns instantaneous harvested fresh matter throughput in metric tonnes per hour (t/h).
---UA: Повертає поточну продуктивність збирання свіжої маси в тоннах за годину (т/год).
---@param vehicle table|nil
---@return number freshMatterTph
function RHM_Api.getFreshMatterThroughput(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data then return spec.data.tonPerHour or 0.0 end
        return combine.spec_rhm_Combine.loadCalculator:getTonPerHour() or 0.0
    end
    return 0.0
end

---EN: Returns rated engine horsepower (HP) of the combine or motorized carrier (e.g. NEXAT).
---UA: Повертає номінальну потужність двигуна (к.с.) комбайна або тягача (наприклад, NEXAT).
---@param vehicle table|nil
---@return number engineHp
function RHM_Api.getEnginePowerHp(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        return combine.spec_rhm_Combine.loadCalculator:getEnginePowerHp(combine) or 0.0
    end
    return 0.0
end

-- ============================================================================
-- 4. HARVESTING STATE & SPEED CONTROLLER
-- ============================================================================

---EN: Returns true if there is an active flow of crop biomass entering the thresher.
---UA: Повертає true, якщо через молотарку зараз іде активний потік культури.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isActivelyHarvesting(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data then
            return (spec.data.tonPerHour or 0) > 0.05
        end
        if spec.loadCalculator then
            return spec.loadCalculator.isActivelyHarvesting == true
        end
    end
    return false
end

---EN: Returns true if attached header/cutter is turned on and lowered in working position.
---UA: Повертає true, якщо жатка увімкнена та опущена в робоче положення.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isCutterActive(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        if not combine.isServer then
            if combine.getIsTurnedOn and combine:getIsTurnedOn() then
                return (spec.data and (spec.data.tonPerHour or 0) > 0.01) or (combine.isLowered == true)
            end
            return false
        end
        if spec.loadCalculator then
            return spec.loadCalculator.isCutterActive == true
        end
    end
    return false
end

---EN: Returns dynamic RHM recommended speed limit (km/h) computed by hydrostatic controller.
---UA: Повертає динамічний рекомендований ліміт швидкості (км/год).
---@param vehicle table|nil
---@return number speedKmh
function RHM_Api.getRecommendedSpeed(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data and spec.data.recommendedSpeed ~= nil then
            return spec.data.recommendedSpeed
        end
        if spec.loadCalculator then
            return spec.loadCalculator:getSpeedLimit() or 0.0
        end
    end
    return 0.0
end

---EN: Returns header working width in meters.
---UA: Повертає робочу ширину жатки в метрах.
---@param vehicle table|nil
---@return number widthMeters
function RHM_Api.getWorkingWidth(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if not combine or not combine.spec_rhm_Combine then
        return 0.0
    end

    local function resolveObjWidth(obj)
        if not obj then return 0 end
        local w = 0
        if obj.getWorkingWidth then
            local raw = obj:getWorkingWidth()
            local num = raw and tonumber(raw) or nil
            if num and num > 0 then
                w = num
            end
        end
        if w == 0 and obj.spec_cutter and obj.spec_cutter.workingWidth then
            local raw = obj.spec_cutter.workingWidth
            local num = raw and tonumber(raw) or nil
            if num and num > 0 then
                w = num
            end
        end
        if w == 0 and obj.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename then
            local item = g_storeManager:getItemByXMLFilename(obj.configFileName)
            if item and item.specs and item.specs.workingWidth then
                local rawW = tostring(item.specs.workingWidth)
                local matchStr = string.match(rawW, "%d+%.?%d*")
                local parsed = matchStr and tonumber(matchStr) or nil
                if parsed and parsed > 0 then
                    w = parsed
                end
            end
        end
        if w == 0 and obj.xmlFile and obj.xmlFile.getValue then
            local rawW = obj.xmlFile:getValue("vehicle.storeData.specs.workingWidth")
            if rawW then
                local matchStr = string.match(tostring(rawW), "%d+%.?%d*")
                local parsed = matchStr and tonumber(matchStr) or nil
                if parsed and parsed > 0 then
                    w = parsed
                end
            end
        end
        if w == 0 and obj.spec_workArea and obj.spec_workArea.workAreas and MathUtil and getWorldTranslation then
            for _, wa in pairs(obj.spec_workArea.workAreas) do
                if wa.start and wa.width then
                    local sx, _, sz = getWorldTranslation(wa.start)
                    local wx, _, wz = getWorldTranslation(wa.width)
                    local areaWidth = MathUtil.vector2Length(wx - sx, wz - sz)
                    if areaWidth > w then w = areaWidth end
                end
            end
        end
        return w
    end

    local bestWidth = 0
    local cutters = nil
    if rhm_Combine and rhm_Combine.getAllAttachedCutters then
        cutters = rhm_Combine.getAllAttachedCutters(combine)
    elseif combine.spec_combine and combine.spec_combine.attachedCutters then
        cutters = combine.spec_combine.attachedCutters
    end
    if cutters then
        for cutter, _ in pairs(cutters) do
            local cw = resolveObjWidth(cutter)
            if cw > bestWidth then bestWidth = cw end
        end
    end
    if bestWidth == 0 and combine.getAttachedImplements then
        for _, imp in pairs(combine:getAttachedImplements()) do
            local obj = imp.object
            if obj then
                local cw = resolveObjWidth(obj)
                if cw > bestWidth then bestWidth = cw end
            end
        end
    end
    if bestWidth == 0 then
        bestWidth = resolveObjWidth(combine)
    end
    return bestWidth > 0 and bestWidth or 0.0
end

-- ============================================================================
-- 5. TELEMETRY, THROUGHPUT & YIELD
-- ============================================================================

---EN: Returns instantaneous processed throughput in metric tonnes per hour (t/h).
---UA: Повертає поточну продуктивність комбайна в тоннах за годину (т/год).
---@param vehicle table|nil
---@return number tonPerHour
function RHM_Api.getTonPerHour(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        local currentSpeed = (combine.getLastSpeed and combine:getLastSpeed()) or 0
        if currentSpeed < 0.5 then
            return 0.0
        end
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data then return spec.data.tonPerHour or 0.0 end
        return combine.spec_rhm_Combine.loadCalculator:getTonPerHour() or 0.0
    end
    return 0.0
end

---EN: Returns instantaneous mass flow rate in active or specified unit system (kg/s, lbs/s, or bu/min).
---UA: Повертає миттєвий потік маси у вказаній або активній системі одиниць (кг/с, фунт/с або буш/хв).
---@param vehicle table|nil
---@param system number|nil Optional unit system (1=Metric, 2=Imperial, 3=Bushels)
---@return number flowRate
---@return string unitSuffix
function RHM_Api.getFlowRate(vehicle, system)
    local tph = RHM_Api.getTonPerHour(vehicle)
    if tph > 0 and RHM_UnitConverter and RHM_UnitConverter.convertFlowRate then
        local combine = RHM_Api.findCombine(vehicle)
        local fruitType = combine and combine.spec_combine and combine.spec_combine.lastValidInputFruitType
        local lph = RHM_Api.getLitersPerHour(vehicle) or 0
        return RHM_UnitConverter.convertFlowRate(tph, system, fruitType, lph)
    end
    return 0.0, (system == 2 and "lbs/s") or (system == 3 and "bu/min") or "kg/s"
end

---EN: Returns instantaneous processed throughput in liters per hour (L/h).
---UA: Повертає об'ємну продуктивність у літрах за годину (л/год).
---@param vehicle table|nil
---@return number litersPerHour
function RHM_Api.getLitersPerHour(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        local currentSpeed = (combine.getLastSpeed and combine:getLastSpeed()) or 0
        if currentSpeed < 0.5 then
            return 0.0
        end
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data then return spec.data.litersPerHour or 0.0 end
        return combine.spec_rhm_Combine.loadCalculator:getLitersPerHour() or 0.0
    end
    return 0.0
end

---EN: Returns harvested area productivity rate in hectares per hour (ha/h).
---UA: Повертає продуктивність обробки площі в гектарах за годину (га/год).
---@param vehicle table|nil
---@return number hectaresPerHour
function RHM_Api.getHectaresPerHour(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        local currentSpeed = (combine.getLastSpeed and combine:getLastSpeed()) or 0
        if currentSpeed < 0.5 then
            return 0.0
        end
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data then return spec.data.hectaresPerHour or 0.0 end
        return combine.spec_rhm_Combine.loadCalculator:getHectaresPerHour() or 0.0
    end
    return 0.0
end

---EN: Returns cumulative trip session average area productivity rate in hectares per hour (ha/h).
---UA: Повертає середньозмінну продуктивність поїздки в гектарах за годину (га/год).
---@param vehicle table|nil
---@return number avgHectaresPerHour
function RHM_Api.getAverageHectaresPerHour(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local trip = combine.spec_rhm_Combine.trip
        if trip and (trip.harvestedAreaHa or 0) > 0.005 and (trip.sessionDuration or 0) > 10 then
            return (trip.harvestedAreaHa) / (trip.sessionDuration / 3600.0)
        end
    end
    return 0.0
end

---EN: Returns rolling field yield monitor in metric tonnes per hectare (t/ha).
---UA: Повертає середню врожайність поля в тоннах на гектар (т/га).
---@param vehicle table|nil
---@return number yieldTonPerHa
function RHM_Api.getYield(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data then return spec.data.yield or 0.0 end
        return combine.spec_rhm_Combine.loadCalculator.currentYield or 0.0
    end
    return 0.0
end

---EN: Returns last valid non-zero field yield in metric tonnes per hectare (t/ha).
---UA: Повертає останню валідну ненульову врожайність поля в тоннах на гектар (т/га).
---@param vehicle table|nil
---@return number lastValidYield
function RHM_Api.getLastValidYield(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data then return spec.data.lastValidYield or 0.0 end
        return spec.loadCalculator.lastValidYield or 0.0
    end
    return 0.0
end

---EN: Returns total accumulated harvested mass for this session in kilograms (kg).
---UA: Повертає загальну накопичену зібрану масу за сесію в кілограмах (кг).
---@param vehicle table|nil
---@return number massKg
function RHM_Api.getTotalHarvestedMass(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.trip and spec.trip.harvestedMassKg ~= nil then
            return spec.trip.harvestedMassKg
        end
        if spec.loadCalculator then
            return spec.loadCalculator.totalOutputMass or 0.0
        end
    end
    return 0.0
end

---EN: Returns full synced telemetry data table (load, moisture, cropLoss, tonPerHour, yield, etc.).
---UA: Повертає повну синхронізовану таблицю живої телеметрії.
---@param vehicle table|nil
---@return table
function RHM_Api.getTelemetry(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        return combine.spec_rhm_Combine.data or {}
    end
    return {}
end

-- ============================================================================
-- 6. CROP & MOISTURE SYSTEM
-- ============================================================================

---EN: Returns active crop name (e.g. "WHEAT", "BARLEY", "CORN").
---UA: Повертає назву поточної культури (наприклад, "WHEAT", "CORN").
---@param vehicle table|nil
---@return string
function RHM_Api.getCurrentCrop(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.combineMemory then
        return combine.spec_rhm_Combine.combineMemory.currentCrop or "--"
    end
    return "--"
end

---EN: Returns live moisture percentage of standing crop (0.0 to 100.0 %).
---UA: Повертає поточну вологість культури (%).
---@param vehicle table|nil
---@return number moisturePct
function RHM_Api.getMoisture(vehicle)
    if g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false then
        return 0.0
    end
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.data then
        local m = combine.spec_rhm_Combine.data.moisture or 0.0
        if m <= 0.0 and RHM_MoistureAdapter and RHM_MoistureAdapter.getStandingCropMoisture then
            local fillType = combine.spec_rhm_Combine.lastFillType or (combine.spec_rhm_Combine.combineMemory and combine.spec_rhm_Combine.combineMemory.currentCrop)
            m = RHM_MoistureAdapter.getStandingCropMoisture(combine, fillType) or 0.0
        end
        return m
    end
    return 0.0
end

---EN: Returns live field moisture percentage sampled directly at the active cutting bar position
---    when an environmental moisture provider is active, or nil if unavailable.
---UA: Повертає живу вологість культури у точці під активною жаткою (якщо доступний провайдер вологості) або nil.
---@param vehicle table|nil
---@param fillType number|string|nil
---@return number|nil moisturePct
function RHM_Api.getLiveFieldMoisture(vehicle, fillType)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and RHM_MoistureAdapter and RHM_MoistureAdapter.getLiveFieldMoisture then
        local specRhm = combine.spec_rhm_Combine
        local fallbackCrop = specRhm and (specRhm.lastFillType or (specRhm.combineMemory and specRhm.combineMemory.currentCrop))
        local targetFill = fillType or fallbackCrop
        return RHM_MoistureAdapter.getLiveFieldMoisture(combine, targetFill)
    end
    return nil
end

---EN: Returns upper moisture limit (%) before drying penalty applies for this crop.
---UA: Повертає гранично допустиму вологість культури (%).
---@param vehicle table|nil
---@return number limitPct
function RHM_Api.getMoistureLimit(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        if spec.data and spec.data.moistureLimit and spec.data.moistureLimit > 0 then
            return spec.data.moistureLimit
        end
        local crop = RHM_Api.getCurrentCrop(combine)
        local fillType = spec.lastFillType
        local mType = spec.machineType or "grain"
        local isPickup = (spec.data and spec.data.isPickup == true) or false
        if RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit then
            return RHM_MoistureAdapter.getCropMoistureLimit(crop, fillType, mType, isPickup)
        end
        if crop and crop ~= "" and crop ~= "--" and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getSettingsForCrop then
            local settings = RHM_CombineSettingsDatabase:getSettingsForCrop(crop)
            if settings and settings.moistureLimit then
                return settings.moistureLimit
            end
        end
    end
    return 14.0
end

---EN: Returns true if current moisture exceeds acceptable threshing threshold.
---UA: Повертає true, якщо вологість перевищує норму.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isMoistureExceeded(vehicle)
    local m = RHM_Api.getMoisture(vehicle)
    local lim = RHM_Api.getMoistureLimit(vehicle)
    if m <= 0.0 or lim <= 0.0 then return false end
    return m > lim
end

---EN: Returns lower optimal moisture threshold (minDry %) before over-dry shatter/clod losses apply.
---UA: Повертає нижню оптимальну межу вологості (minDry %) до початку втрат від пересихання.
---@param vehicle table|nil
---@return number minDryPct
function RHM_Api.getMoistureMinDry(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        if spec.data and spec.data.moistureMinDry and spec.data.moistureMinDry > 0 then
            return spec.data.moistureMinDry
        end
        local crop = RHM_Api.getCurrentCrop(combine)
        local fillType = spec.lastFillType
        local mType = spec.machineType or "grain"
        local isPickup = (spec.data and spec.data.isPickup == true) or false
        if RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureMinDry then
            return RHM_MoistureAdapter.getCropMoistureMinDry(crop, fillType, mType, isPickup)
        end
    end
    return 0.0
end

---EN: Returns current topsoil frost index (0.0 .. 1.0) from the native moisture engine.
---UA: Повертає поточний індекс промерзання ґрунту (0.0 .. 1.0).
---@return number soilFrost
function RHM_Api.getSoilFrost()
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    return (mSys and mSys.soilFrost) or 0.0
end

---EN: Returns current accumulated drought / over-dry index (0.0 .. 1.0) from the native moisture engine.
---UA: Повертає поточний індекс накопиченої засухи / пересихання (0.0 .. 1.0).
---@return number drynessIndex
function RHM_Api.getDrynessIndex()
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    return (mSys and mSys.drynessIndex) or 0.0
end

---EN: Returns live ambient air temperature (°C) tracked by the native moisture engine.
---UA: Повертає поточну температуру повітря (°C), зафіксовану системою вологості.
---@return number tempC
function RHM_Api.getAmbientTemperature()
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    return (mSys and mSys.lastTempC) or 18.0
end

---EN: Returns configured moisture source mode (1 = Built-in RHM, 2 = External Sync).
---UA: Повертає налаштоване джерело вологості (1 = Вбудована RHM, 2 = Зовнішня синхронізація).
---@return number mode
function RHM_Api.getMoistureSource()
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    return (settings and settings.moistureSource == 2) and 2 or 1
end

---EN: Returns complete 3-layer moisture snapshot at the harvester's cutting position (grain, straw/dew, soil, microclimate).
---UA: Повертає повний 3-шаровий знімок вологості у позиції комбайна (зерно, стебло/роса, ґрунт, мікроклімат).
---@param vehicle table|nil
---@param fillType number|string|nil
---@return table|nil snapshot
function RHM_Api.getMoistureSnapshot(vehicle, fillType)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and RHM_MoistureAdapter and RHM_MoistureAdapter.sampleVehicleMoistureInto then
        local specRhm = combine.spec_rhm_Combine
        local fallbackCrop = specRhm and (specRhm.lastFillType or (specRhm.combineMemory and specRhm.combineMemory.currentCrop))
        return RHM_MoistureAdapter.sampleVehicleMoistureInto({}, combine, fillType or fallbackCrop, true)
    end
    return nil
end

---EN: Returns local stalk/straw surface wetness percentage (0.0 to 100.0 %) at the harvester position.
---UA: Повертає локальну вологість стебла/соломи (роса/дощ, 0..100%) у позиції комбайна.
---@param vehicle table|nil
---@return number strawWetnessPct
function RHM_Api.getStrawWetness(vehicle)
    if g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false then
        return 0.0
    end
    local combine = RHM_Api.findCombine(vehicle)
    local data = combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.data
    if data and data.strawWetnessPct ~= nil then
        return data.strawWetnessPct
    end
    local snap = RHM_Api.getMoistureSnapshot(combine)
    return (snap and snap.strawWetnessPct) or 0.0
end

---EN: Returns local subsurface soil moisture percentage (10.0 to 42.0 %) at the harvester position.
---UA: Повертає локальну вологість ґрунту (%) у позиції комбайна.
---@param vehicle table|nil
---@return number soilMoisturePct
function RHM_Api.getSoilMoisture(vehicle)
    if g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false then
        return 0.0
    end
    local combine = RHM_Api.findCombine(vehicle)
    local data = combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.data
    if data and data.soilMoisturePct ~= nil then
        return data.soilMoisturePct
    end
    local snap = RHM_Api.getMoistureSnapshot(combine)
    return (snap and snap.soilMoisturePct) or 18.0
end

---EN: Returns active moisture channel mode for the harvester ("grain", "soil", "surface", "forage", "windrow").
---UA: Повертає активний режим вологості для комбайна ("grain", "soil", "surface", "forage", "windrow").
---@param vehicle table|nil
---@return string mode
function RHM_Api.getMoistureMode(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    local data = combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.data
    if data and data.moistureMode ~= nil then
        return data.moistureMode
    end
    local snap = RHM_Api.getMoistureSnapshot(combine)
    return (snap and snap.moistureMode) or "grain"
end

---EN: Returns harvest drying window forecast for the harvester's current crop and position.
---UA: Повертає прогноз вікна висихання для поточної культури та позиції комбайна.
---@param vehicle table|nil
---@return table|nil forecast
function RHM_Api.getHarvestWindowForecast(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and RHM_MoistureAdapter and RHM_MoistureAdapter.getHarvestWindowForecast then
        local specRhm = combine.spec_rhm_Combine
        local fallbackCrop = specRhm and (specRhm.lastFillType or (specRhm.combineMemory and specRhm.combineMemory.currentCrop))
        return RHM_MoistureAdapter.getHarvestWindowForecast(combine, fallbackCrop)
    end
    return nil
end

---EN: Returns current live weed infestation ratio at cutterbar (0.00 to 1.00).
---UA: Повертає поточний рівень забур'яненості на жатці (від 0.00 до 1.00).
---@param vehicle table|nil
---@return number weedRatio
function RHM_Api.getWeedRatio(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.data then
        return combine.spec_rhm_Combine.data.weedRatio or 0.0
    end
    return 0.0
end

-- ============================================================================
-- 7. CROP LOSSES
-- ============================================================================

---EN: Returns total crop loss percentage (0.0 to 50.0 %).
---UA: Повертає загальний відсоток втрат врожаю (0.0 .. 50.0 %).
---@param vehicle table|nil
---@return number totalLossPct
function RHM_Api.getTotalCropLoss(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.data then
        return combine.spec_rhm_Combine.data.cropLoss or 0.0
    end
    return 0.0
end

---EN: Alias for getTotalCropLoss. Returns total crop loss percentage (0.0 to 50.0 %).
---UA: Псевдонім для getTotalCropLoss. Повертає загальний відсоток втрат врожаю (0.0 .. 50.0 %).
---@param vehicle table|nil
---@return number cropLossPct
function RHM_Api.getCropLoss(vehicle)
    return RHM_Api.getTotalCropLoss(vehicle)
end

---EN: Returns crop loss percentage caused purely by engine & thresher overload.
---UA: Повертає втрати від фізичного перевантаження молотарки (%).
---@param vehicle table|nil
---@return number overloadLossPct
function RHM_Api.getOverloadLoss(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        local calc = combine.spec_rhm_Combine.loadCalculator
        return calc.baseLoss or calc.overloadLoss or 0.0
    end
    return 0.0
end

---EN: Returns instantaneous moisture-induced crop loss percentage (%).
---UA: Повертає моментальні втрати від надмірної вологості культури (%).
---@param vehicle table|nil
---@return number moistureLossPct
function RHM_Api.getMoistureLoss(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        return combine.spec_rhm_Combine.loadCalculator.moistureLoss or 0.0
    end
    return 0.0
end

---EN: Returns crop loss percentage caused by misaligned operator threshing settings.
---UA: Повертає втрати від неточних налаштувань обмолоту (%).
---@param vehicle table|nil
---@return number settingsLossPct
function RHM_Api.getSettingsLoss(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        return combine.spec_rhm_Combine.loadCalculator.settingsLoss or 0.0
    end
    return 0.0
end

---EN: Returns mechanical wear crop loss breakdown: totalWearLoss (%), cutterWearLoss (%), combineWearLoss (%).
---UA: Повертає втрати від механічного зносу: загальні (%), від жатки (%), від молотарки (%).
---@param vehicle table|nil
---@return number totalWearLoss
---@return number cutterWearLoss
---@return number combineWearLoss
function RHM_Api.getWearLoss(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        local calc = combine.spec_rhm_Combine.loadCalculator
        return calc.totalWearLoss or 0.0, calc.cutterWearLoss or 0.0, calc.combineWearLoss or 0.0
    end
    return 0.0, 0.0, 0.0
end

---EN: Returns instantaneous slope-induced crop loss percentage (%).
---UA: Повертає моментальні втрати від нахилу комбайна (%).
---@param vehicle table|nil
---@return number slopeLossPct
function RHM_Api.getSlopeLoss(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        return combine.spec_rhm_Combine.loadCalculator.slopeLoss or 0.0
    end
    return 0.0
end

---EN: Returns effective threshing-body slope angle (deg), accounting for hillside leveling.
---UA: Повертає ефективний кут нахилу корпусу молотарки (град.) з урахуванням автовирівнювання.
---@param vehicle table|nil
---@return number slopeAngleDeg
function RHM_Api.getSlopeAngle(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        local calc = spec.loadCalculator
        if calc and calc.smoothedSlopeAngle ~= nil then
            return calc.smoothedSlopeAngle
        end
        return (spec.data and spec.data.slopeAngle) or 0.0
    end
    return 0.0
end

---EN: Returns full 3D body gyroscope slope telemetry without allocating tables.
---UA: Повертає повну телеметрію 3D-гіроскопа нахилу молотарки без виділення таблиць.
---@param vehicle table|nil
---@return number effectiveDeg
---@return number rollDeg
---@return number pitchDeg
---@return number terrainDeg
---@return boolean isLevelingActive
function RHM_Api.getSlopeTelemetry(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        local calc = spec.loadCalculator
        if calc and calc._slopeInitialized then
            return calc.smoothedSlopeAngle or 0.0,
                calc.smoothedBodyRollDeg or 0.0,
                calc.smoothedBodyPitchDeg or 0.0,
                calc.smoothedTerrainSlopeDeg or 0.0,
                calc.isSlopeLevelingActive == true
        end
        local synced = (spec.data and spec.data.slopeAngle) or 0.0
        return synced, synced, 0.0, synced, false
    end
    return 0.0, 0.0, 0.0, 0.0, false
end

---EN: Returns attached cutter mechanical damage amount (0.0 to 1.0).
---UA: Повертає рівень механічного зносу приєднаної жатки (0.0 .. 1.0).
---@param vehicle table|nil
---@return number cutterDamage
function RHM_Api.getCutterDamage(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        return combine.spec_rhm_Combine.loadCalculator.lastCutterDamage or 0.0
    end
    return 0.0
end

---EN: Returns combine harvester base chassis/thresher damage amount (0.0 to 1.0).
---UA: Повертає рівень механічного зносу самого комбайна/молотарки (0.0 .. 1.0).
---@param vehicle table|nil
---@return number combineDamage
function RHM_Api.getCombineDamage(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        return combine.spec_rhm_Combine.loadCalculator.lastCombineDamage or 0.0
    end
    if combine and combine.getDamageAmount then
        return combine:getDamageAmount() or 0.0
    end
    return 0.0
end

-- ============================================================================
-- 8. THRESHING SETTINGS & PRESETS
-- ============================================================================

---EN: Returns table of current operator threshing settings:
---    { drumSpeed, concaveGap, fanSpeed, upperSieve, lowerSieve, targetEngineLoad }.
---UA: Повертає поточні налаштування обмолоту.
---@param vehicle table|nil
---@return table
function RHM_Api.getSettings(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.combineMemory then
        return combine.spec_rhm_Combine.combineMemory.currentSettings or {}
    end
    return {}
end

---EN: Returns optimal factory preset settings for the active crop.
---EN: Returns optimal combine settings template for the current crop with live environmental adjustments.
---UA: Повертає рекомендовані налаштування для поточної культури з урахуванням живих поправок середовища.
---@param vehicle table|nil
---@return table|nil
function RHM_Api.getOptimalSettings(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    local crop = RHM_Api.getCurrentCrop(combine)
    if crop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getSettingsForCrop then
        local context = nil
        if combine and combine.spec_rhm_Combine then
            local rhmSpec = combine.spec_rhm_Combine
            local dayTimeHours, isRaining = 12.0, false
            if RHM_MoistureAdapter and RHM_MoistureAdapter.getEnvironmentContext then
                dayTimeHours, isRaining = RHM_MoistureAdapter.getEnvironmentContext()
            end
            local m = (rhmSpec.data and rhmSpec.data.moisture) or 0
            local mLimit = rhmSpec.data and rhmSpec.data.moistureLimit
            local mMinDry = rhmSpec.data and rhmSpec.data.moistureMinDry
            local sFrost = rhmSpec.data and rhmSpec.data.soilFrost
            local mMode = rhmSpec.data and rhmSpec.data.moistureMode
            local strawRatio = rhmSpec.data and rhmSpec.data.strawWetnessRatio
            local soilPct = rhmSpec.data and rhmSpec.data.soilMoisturePct
            if m <= 0 and RHM_MoistureAdapter and RHM_MoistureAdapter.sampleVehicleMoistureInto then
                local fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex) or (rhmSpec.combineMemory and rhmSpec.combineMemory.currentCrop)
                local sample = RHM_MoistureAdapter.sampleVehicleMoistureInto(nil, combine, fillType, false)
                if sample then
                    m = sample.primaryMoisturePct or 0
                    mLimit = sample.moistureLimitPct or mLimit
                    mMinDry = sample.moistureMinDryPct or mMinDry
                    sFrost = sample.soilFrost or sFrost
                    mMode = sample.moistureMode or mMode
                    strawRatio = sample.strawWetnessRatio or strawRatio
                    soilPct = sample.soilMoisturePct or soilPct
                end
            end
            context = {
                machineType = rhmSpec.machineType or "grain",
                moisture = m,
                moistureLimit = mLimit,
                moistureMinDry = mMinDry,
                soilFrost = sFrost,
                moistureMode = mMode,
                strawWetnessRatio = strawRatio,
                soilMoisturePct = soilPct,
                yield = (rhmSpec.data and rhmSpec.data.yield) or 0,
                weedRatio = (rhmSpec.data and rhmSpec.data.weedRatio) or 0,
                isPickup = (rhmSpec.data and rhmSpec.data.isPickup) or false,
                fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex),
                fruitType = rhmSpec.lastFruitType,
                dayTime = dayTimeHours,
                isRaining = isRaining,
            }
        end
        return RHM_CombineSettingsDatabase:getSettingsForCrop(crop, context)
    end
    return nil
end

---EN: Returns threshing efficiency coefficient (0.25 to 1.0) based on setting alignment.
---UA: Повертає коефіцієнт ефективності обмолоту (0.25 .. 1.0).
---@param vehicle table|nil
---@return number|nil efficiency or nil if unmanaged
function RHM_Api.getSettingsEfficiency(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine then
        local spec = combine.spec_rhm_Combine
        if not combine.isServer and spec.data and spec.data.settingsEfficiency ~= nil then
            return spec.data.settingsEfficiency
        end
        if spec.loadCalculator then
            return spec.loadCalculator.settingsEfficiency or 1.0
        end
    end
    return nil
end

---EN: Returns effective setting control mode: "AUTO" when an AI worker operates a Tier 4 combine, otherwise "MANUAL".
---UA: Повертає ефективний режим керування: "AUTO" коли комбайном Tier 4 керує ШІ-помічник, інакше "MANUAL".
---@param vehicle table|nil
---@return string|nil mode ("MANUAL", "AUTO") or nil if unmanaged
function RHM_Api.getSettingsMode(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.combineMemory then
        local pkgLevel = combine.spec_rhm_Combine.packageLevel or 1
        local isAi = rhm_Combine and rhm_Combine.isAiWorkerActive and rhm_Combine.isAiWorkerActive(combine)
        local isAutoTrim = combine.spec_rhm_Combine.combineMemory.playerAutoTrim == true
        return (pkgLevel >= 4 and (isAi or isAutoTrim)) and "AUTO" or "MANUAL"
    end
    return nil
end

-- ============================================================================
-- 9. AI & AUTOMATION INTEGRATION
-- ============================================================================

---EN: Returns true if the combine is actively driven by an automated worker or navigation system.
---UA: Повертає true, якщо комбайн керується наймитом або системою автопілота.
---@param vehicle table|nil
---@return boolean|nil isAiActive or nil if unmanaged
function RHM_Api.isAiWorkerActive(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if not combine or not combine.spec_rhm_Combine then
        return nil
    end
    if rhm_Combine and rhm_Combine.isAiWorkerActive then
        return rhm_Combine.isAiWorkerActive(combine)
    end
    if combine.getIsAIActive then
        return combine:getIsAIActive()
    end
    return false
end

-- ============================================================================
-- 10. EVENT DISPATCHER & LISTENER SUBSCRIPTIONS
-- ============================================================================

---EN: Registers a callback listener for RHM events.
---    Supported events: "onOverload", "onCropChanged", "onSettingsChanged".
---UA: Реєструє функцію зворотного виклику (callback) на події RHM.
---@param eventName string
---@param callback function
function RHM_Api.registerEventListener(eventName, callback)
    if type(eventName) ~= "string" or type(callback) ~= "function" then
        return
    end
    RHM_Api.listeners[eventName] = RHM_Api.listeners[eventName] or {}
    table.insert(RHM_Api.listeners[eventName], callback)
end

---EN: Lets a mod that simulates machine wear replace the wear RH reads from the game.
---    The provider is a table of optional functions, each called with the combine and returning nil to keep RH's own value:
---    getWearLoss(vehicle): grain lost to the wear of the machine, in percent, already removed from the yield;
---    getEnginePowerHp(vehicle): engine power available now in HP, tuning and power losses included;
---    getPowerDemandFactor(vehicle): factor (1 or more) on the processing power that worn parts demand.
---UA: Дозволяє моду, що симулює знос техніки, замінити знос, який RH читає з гри.
---    Провайдер — таблиця необов'язкових функцій; кожна отримує комбайн і повертає nil, щоб залишити значення RH.
---@param provider table|nil nil removes the provider
function RHM_Api.registerWearProvider(provider)
    RHM_Api.wearProvider = provider
end

---EN: Returns a value of the registered wear provider, nil without a provider or a value.
---UA: Повертає значення зареєстрованого провайдера зносу або nil.
---@param name string provider function name
---@param vehicle table combine
---@return number|nil
function RHM_Api.getWearProviderValue(name, vehicle)
    local provider = RHM_Api.wearProvider
    if provider == nil or type(provider[name]) ~= "function" then
        return nil
    end
    return provider[name](vehicle)
end

---EN: Registers an external moisture provider table used when Moisture Source is set to External Sync.
---    Accepts either (providerTable) or (idString, providerTable). Higher `priority` wins (default 100).
---    Optional callbacks: getMoistureAtPosition, getVehicleMoisture, getObjectMoisture,
---    getCropMoistureLimit, getCropMoistureMinDry. Return nil from any callback to fall back to RHM.
---    Native SOIL and FORAGE channels stay protected unless supportsSoil / supportsForage is true.
---UA: Реєструє таблицю зовнішнього провайдера вологості для режиму External Sync.
---    Приймає (providerTable) або (idString, providerTable). Вищий `priority` має перевагу (за замовч. 100).
---    Необов'язкові callback-и повертають nil для fallback на RHM; канали SOIL/FORAGE захищені без прапорців.
---@param idOrProvider string|table
---@param provider table|nil
---@return boolean ok
---@return string|nil providerId
function RHM_Api.registerMoistureProvider(idOrProvider, provider)
    if RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.registerProvider ~= nil then
        return RHM_MoistureAdapter.registerProvider(idOrProvider, provider)
    end
    return false, nil
end

---EN: Unregisters a previously registered external moisture provider by ID or table reference.
---UA: Видаляє раніше зареєстрованого зовнішнього провайдера вологості за ID або посиланням на таблицю.
---@param idOrProvider string|table
---@return boolean removed
function RHM_Api.unregisterMoistureProvider(idOrProvider)
    if RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.unregisterProvider ~= nil then
        return RHM_MoistureAdapter.unregisterProvider(idOrProvider)
    end
    return false
end

---EN: Returns the highest-priority registered API moisture provider and its ID, or nil if none.
---UA: Повертає найпріоритетнішого зареєстрованого API-провайдера вологості та його ID, або nil.
---@return table|nil provider
---@return string|nil providerId
function RHM_Api.getMoistureProvider()
    if RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.getRegisteredProvider ~= nil then
        return RHM_MoistureAdapter.getRegisteredProvider()
    end
    return nil, nil
end

---EN: Returns the currently active moisture source kind, provider ID, and whether External Sync is active.
---UA: Повертає тип активного джерела вологості, ID провайдера та чи активний режим External Sync.
---@return string sourceKind ("rhm", "api", "global", or "grain")
---@return string providerId
---@return boolean isExternalActive
function RHM_Api.getActiveMoistureSource()
    if RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.getActiveSourceInfo ~= nil then
        return RHM_MoistureAdapter.getActiveSourceInfo()
    end
    return "rhm", "rhm", false
end

---EN: Unregisters an existing callback listener.
---UA: Видаляє раніше зареєстрований callback.
---@param eventName string
---@param callback function
function RHM_Api.unregisterEventListener(eventName, callback)
    if RHM_Api.listeners[eventName] == nil then return end
    for i, fn in ipairs(RHM_Api.listeners[eventName]) do
        if fn == callback then
            table.remove(RHM_Api.listeners[eventName], i)
            break
        end
    end
end

---EN: Dispatches an internal event to registered listeners; errors remain visible in the game log.
---UA: Безпечно розсилає подію зареєстрованим слухачам.
---@param eventName string
---@param ... any
function RHM_Api.dispatch(eventName, ...)
    local list = RHM_Api.listeners[eventName]
    if list == nil then return end
    for _, callback in ipairs(list) do
        callback(...)
    end
end

-- ============================================================================
-- 10. HARVEST TRACKER & FIELD TRIP TELEMETRY API
-- ============================================================================

---EN: Returns the singleton HarvestTracker instance.
---UA: Повертає синглтон-екземпляр трекера збору врожаю.
function RHM_Api.getHarvestTracker()
    return g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
end

---EN: Returns the active field trip odometer data for a given farm.
---UA: Повертає дані активного одометра поля для заданої ферми.
function RHM_Api.getFarmTrip(farmId)
    local tracker = RHM_Api.getHarvestTracker()
    if tracker then
        local farm = tracker:getFarmData(farmId or RHM_Api.getActiveFarmId())
        return farm and farm.currentTrip
    end
    return nil
end

---EN: Returns the active field trip odometer data for a specific combine.
---UA: Повертає дані одометра поля для конкретного комбайна.
---@param vehicle table|nil
---@return table|nil trip
function RHM_Api.getCombineTrip(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if not combine then return nil end
    local sTrip = combine.spec_rhm_Combine and combine.spec_rhm_Combine.trip
    if sTrip and ((sTrip.harvestedLiters and sTrip.harvestedLiters > 0) or (sTrip.harvestedAreaHa and sTrip.harvestedAreaHa > 0.001) or (sTrip.sessionDuration and sTrip.sessionDuration > 0)) then
        return sTrip
    end
    local tracker = RHM_Api.getHarvestTracker()
    if tracker then
        local farmId = (combine.getOwnerFarmId and combine:getOwnerFarmId()) or RHM_Api.getActiveFarmId()
        local farm = tracker:getFarmData(farmId)
        local machineKey = (RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey and RHM_HarvestTracker.getMachineKey(combine)) or combine.configFileName or
            (combine.getFullName and combine:getFullName()) or "Harvester"
        if farm and farm.combineTrips then
            if farm.combineTrips[machineKey] then
                if combine.spec_rhm_Combine then
                    combine.spec_rhm_Combine.trip = farm.combineTrips[machineKey]
                end
                return farm.combineTrips[machineKey]
            end
        end
        if farm and farm.currentTrip and farm.currentTrip.lastMachineKey == machineKey
            and ((farm.currentTrip.harvestedLiters and farm.currentTrip.harvestedLiters > 0) or (farm.currentTrip.harvestedAreaHa and
            farm.currentTrip.harvestedAreaHa > 0.001)) then
            return farm.currentTrip
        end
    end
    return sTrip
end

---EN: Resolves the combine harvester currently occupied or driven by the local player.
---UA: Визначає комбайн, в якому зараз сидить або яким керує локальний гравець.
---@return table|nil combine
function RHM_Api.findPlayerEnteredCombine()
    if RHM_HarvestTracker and RHM_HarvestTracker.findPlayerEnteredCombine then
        return RHM_HarvestTracker.findPlayerEnteredCombine()
    end
    return nil
end

---EN: Returns fleet statistics for all harvesters of a given farm.
---UA: Повертає статистику парку комбайнів для заданої ферми.
function RHM_Api.getFarmFleetStats(farmId)
    local tracker = RHM_Api.getHarvestTracker()
    if tracker then
        local farm = tracker:getFarmData(farmId or RHM_Api.getActiveFarmId())
        return farm and farm.fleetStats
    end
    return nil
end

---EN: Returns whether a combine is rented via contract mission or leased from dealership.
---UA: Повертає, чи орендовано комбайн під контракт чи взято в лізинг у магазині.
function RHM_Api.getVehicleRentalState(vehicle)
    if RHM_HarvestTracker and RHM_HarvestTracker.getVehicleRentalState then
        return RHM_HarvestTracker.getVehicleRentalState(vehicle)
    end
    return false, false
end

---EN: Returns true if combine belongs to a contract mission.
---UA: Повертає true, якщо комбайн належить до контрактної місії.
function RHM_Api.isMissionCombine(vehicle)
    if RHM_HarvestTracker and RHM_HarvestTracker.isMissionCombine then
        return RHM_HarvestTracker.isMissionCombine(vehicle)
    end
    return false
end

---EN: Returns historical multi-season field harvest entries for a given farm.
---UA: Повертає історію збору врожаю за попередні сезони для заданої ферми.
function RHM_Api.getFarmHistory(farmId)
    local tracker = RHM_Api.getHarvestTracker()
    if tracker then
        local farm = tracker:getFarmData(farmId or RHM_Api.getActiveFarmId())
        return farm and farm.seasonHistory
    end
    return nil
end

---EN: Calculates efficiency rank grade (A, B, C, D) from loss percentage.
---UA: Розраховує ранг ефективності (A, B, C, D) за відсотком втрат.
function RHM_Api.getEfficiencyRank(lossPct)
    return RHM_HarvestTracker.calculateEfficiencyRank(lossPct)
end

---EN: Requests a reset of the trip odometer for a given farm.
---UA: Запитує скидання одометра поля для заданої ферми.
function RHM_Api.resetFarmTrip(farmId)
    local tracker = RHM_Api.getHarvestTracker()
    if tracker then
        local resolvedFarmId = farmId or RHM_Api.getActiveFarmId()
        if resolvedFarmId == nil or resolvedFarmId <= 0
            or (FarmManager ~= nil and resolvedFarmId == FarmManager.SPECTATOR_FARM_ID) then
            return false
        end
        if g_currentMission and not g_currentMission:getIsServer() then
            local connection = g_client and g_client:getServerConnection()
            if not connection then return false end
            connection:sendEvent(RHM_HarvestResetTripEvent.new(resolvedFarmId, nil))
            return true
        end
        return tracker:resetTrip(resolvedFarmId, nil)
    end
    return false
end

---EN: Returns recorded precision GPS telemetry points for field yield & loss heatmap.
---UA: Повертає записані GPS-точки для теплової карти врожайності та втрат поля.
function RHM_Api.getFieldHeatmap(farmId, fieldId)
    local tracker = RHM_Api.getHarvestTracker()
    if tracker and fieldId and fieldId > 0 then
        local farm = tracker:getFarmData(farmId or RHM_Api.getActiveFarmId())
        if farm and farm.fieldHeatmaps and farm.fieldHeatmaps[fieldId] then
            return farm.fieldHeatmaps[fieldId].points
        end
    end
    return nil
end

---EN: Returns list of recorded season years plus 'ALL' for a given farm.
---UA: Повертає список доступних сезонів та 'ALL' для заданої ферми.
function RHM_Api.getAvailableSeasons(farmId)
    local tracker = RHM_Api.getHarvestTracker()
    if tracker and tracker.getAvailableYears then
        return tracker:getAvailableYears(farmId or RHM_Api.getActiveFarmId())
    end
    return { 1, "ALL" }
end

---EN: Returns comprehensive aggregate telemetry, harvest throughput, and finances for a specific season.
---UA: Повертає повний підсумок намолоту, площі, втрат та телеметрії для обраного сезону.
function RHM_Api.getFarmSeasonSummary(farmId, year)
    local tracker = RHM_Api.getHarvestTracker()
    if tracker and tracker.getSeasonSummary then
        return tracker:getSeasonSummary(farmId or RHM_Api.getActiveFarmId(), year)
    end
    return nil
end

---EN: Returns all-time historical harvest totals and performance metrics across all seasons.
---UA: Повертає агреговані підсумки жнив за весь час (усі сезони разом) для заданої ферми.
function RHM_Api.getFarmAllTimeSummary(farmId)
    local tracker = RHM_Api.getHarvestTracker()
    if tracker and tracker.getSeasonSummary then
        return tracker:getSeasonSummary(farmId or RHM_Api.getActiveFarmId(), "ALL")
    end
    return nil
end

---EN: Checks if a given field is currently under an active contract/mission for the specified farm.
---UA: Перевіряє, чи виконуються зараз на полі контрактні роботи (місія) для вказаної ферми.
---@param fieldId number
---@param farmId number|nil
---@return boolean
function RHM_Api.isContractField(fieldId, farmId)
    if RHM_HarvestTracker and RHM_HarvestTracker.isContractField then
        return RHM_HarvestTracker.isContractField(fieldId, farmId or RHM_Api.getActiveFarmId())
    end
    return false
end

---EN: Returns list of owned farm fields and contract operations with cumulative harvest telemetry.
---UA: Повертає список полів ферми та контрактних місій із накопиченою телеметрією збору врожаю.
---@param farmId number|nil
---@return table
function RHM_Api.getFarmFields(farmId)
    local tracker = RHM_Api.getHarvestTracker()
    if tracker and tracker.getFarmFields then
        return tracker:getFarmFields(farmId or RHM_Api.getActiveFarmId())
    end
    return {}
end

---EN: Returns cumulative harvest statistics for a specific field, including yield, losses, and loss reasons breakdown.
---UA: Повертає накопичену статистику збору врожаю для вказаного поля, включаючи врожайність, втрати та розбивку причин.
---@param fieldId number
---@param farmId number|nil
---@return table|nil
function RHM_Api.getFieldStats(fieldId, farmId)
    local tracker = RHM_Api.getHarvestTracker()
    local resolvedFarmId = farmId or RHM_Api.getActiveFarmId()
    if tracker and fieldId and fieldId > 0 then
        local farm = tracker:getFarmData(resolvedFarmId)
        if farm and farm.fieldStats and farm.fieldStats[fieldId] then
            return farm.fieldStats[fieldId]
        end
        if farm and farm.fieldClusterMembers and farm.fieldClusterMembers[fieldId] then
            local masterId = farm.fieldClusterMembers[fieldId]
            if farm.fieldStats and farm.fieldStats[masterId] then
                return farm.fieldStats[masterId]
            end
        end
        if tracker.getFarmFields then
            local fields = tracker:getFarmFields(resolvedFarmId)
            for _, f in ipairs(fields) do
                if f.fieldId == fieldId then
                    return f
                end
            end
        end
    end
    return nil
end

---EN: Returns the dominant loss factor ("speed", "moisture", "wear", "slope", or "none") for a specific field.
---UA: Повертає домінуючий фактор втрат ("speed", "moisture", "wear", "slope" або "none") для вказаного поля.
---@param fieldId number
---@param farmId number|nil
---@return string factor Dominant loss factor or "none"
function RHM_Api.getFieldDominantLossFactor(fieldId, farmId)
    local fStat = RHM_Api.getFieldStats(fieldId, farmId)
    if fStat and fStat.reasons and RHM_HarvestTracker and RHM_HarvestTracker.getDominantLossFactor then
        return RHM_HarvestTracker.getDominantLossFactor(fStat.reasons) or "none"
    end
    return "none"
end

---EN: Resolves field, fieldId, and farmlandId for world coordinates (wx, wz).
---UA: Визначає поле, ID поля та ID ділянки для світових координат (wx, wz).
---@param wx number
---@param wz number
---@param vehicle table|nil
---@return table|nil field
---@return number fieldId
---@return number farmlandId
function RHM_Api.getFieldAtWorldPosition(wx, wz, vehicle)
    if RHM_HarvestTracker and RHM_HarvestTracker.getFieldAtWorldPosition then
        return RHM_HarvestTracker.getFieldAtWorldPosition(wx, wz, vehicle)
    end
    return nil, 0, 0
end

---EN: Returns total diesel fuel consumed (in liters) by a specific combine harvester during current trip.
---UA: Повертає загальну витрату дизельного пального (у літрах) конкретним комбайном за поточну сесію.
---@param vehicle table|nil
---@return number fuelUsedL
function RHM_Api.getCombineFuelUsed(vehicle)
    local trip = RHM_Api.getCombineTrip(vehicle)
    if trip then
        return trip.fuelUsedL or 0
    end
    return 0
end

---EN: Returns fuel consumption rates per hectare and per metric ton for a specific combine.
---UA: Повертає питому витрату пального на гектар (л/га) та на тонну (л/т) для комбайна.
---@param vehicle table|nil
---@return number lPerHa
---@return number lPerTon
function RHM_Api.getCombineFuelRate(vehicle)
    local trip = RHM_Api.getCombineTrip(vehicle)
    if trip then
        local fuelL = trip.fuelUsedL or 0
        local areaHa = trip.harvestedAreaHa or 0.0
        local cDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(trip.fillTypeIndex or trip.cropName)) or 0.00075
        local massTons = (trip.harvestedMassKg and trip.harvestedMassKg > 0) and (trip.harvestedMassKg / 1000.0) or ((trip.harvestedLiters or 0) * cDensity)
        local lPerHa = (areaHa > 0.01) and (fuelL / areaHa) or 0
        local lPerTon = (massTons > 0.01) and (fuelL / massTons) or 0
        return lPerHa, lPerTon
    end
    return 0, 0
end

---EN: Returns the master field ID and member list for any clustered / merged field.
---UA: Повертає майстер-номер поля та список об'єднаних контурів для заданого поля.
---@param fieldId number
---@param farmId number|nil
---@return number masterFieldId
---@return table members
function RHM_Api.getFieldCluster(fieldId, farmId)
    local tracker = RHM_Api.getHarvestTracker()
    if tracker and fieldId and fieldId > 0 then
        local farm = tracker:getFarmData(farmId or RHM_Api.getActiveFarmId())
        if farm then
            local masterId = (farm.fieldClusterMembers and farm.fieldClusterMembers[fieldId]) or fieldId
            local members = (farm.fieldClusters and farm.fieldClusters[masterId] and farm.fieldClusters[masterId].members) or { [masterId] = true }
            local memberList = {}
            for mId, _ in pairs(members) do
                table.insert(memberList, mId)
            end
            table.sort(memberList)
            return masterId, memberList
        end
    end
    return fieldId or 0, { fieldId or 0 }
end

---EN: Returns authentic nominal area of a field in hectares (aggregated if part of a cluster).
---UA: Повертає номінальну площу поля в гектарах (об'єднану якщо це кластер).
---@param fieldId number
---@param farmId number|nil
---@return number nominalAreaHa
function RHM_Api.getFieldNominalArea(fieldId, farmId)
    if RHM_HarvestTracker and RHM_HarvestTracker.getFieldNominalAreaHa then
        return RHM_HarvestTracker.getFieldNominalAreaHa(fieldId, nil, nil, farmId or RHM_Api.getActiveFarmId()) or 0
    end
    return 0
end

---EN: Returns economic ledger metrics (gross revenue, fuel expense, grain loss money, net operating margin) for a field.
---UA: Повертає фінансовий баланс поля (валовий дохід, витрати на пальне, вартість втрат, чистий операційний прибуток).
---@param fieldId number
---@param farmId number|nil
---@return table ledger
function RHM_Api.getFieldEconomicLedger(fieldId, farmId)
    local fStat = RHM_Api.getFieldStats(fieldId, farmId)
    if fStat then
        return {
            grossRevenue = fStat.grossRevenue or 0,
            fuelExpense = fStat.fuelExpense or 0,
            fuelUsedL = fStat.fuelUsedL or 0,
            lossMoney = fStat.lossMoney or 0,
            netMargin = fStat.netMargin or 0
        }
    end
    return {
        grossRevenue = 0,
        fuelExpense = 0,
        fuelUsedL = 0,
        lossMoney = 0,
        netMargin = 0
    }
end

-- ============================================================================
-- 10. UNIT SYSTEM & FORMATTING HELPERS
-- ============================================================================

---EN: Returns the currently active unit system (1=Metric, 2=Imperial, 3=Bushels).
---UA: Повертає поточно активну систему одиниць вимірювання (1=Метрична, 2=Імперська, 3=Бушелі).
---@return number
function RHM_Api.getUnitSystem()
    if RHM_UnitConverter and RHM_UnitConverter.getActiveSystem then
        return RHM_UnitConverter.getActiveSystem()
    end
    return 1
end

---EN: Formats a speed value with unit label ("km/h" or "mph").
---UA: Форматує швидкість з підписом одиниці ("км/год" або "миль/год").
function RHM_Api.formatSpeed(kmh, system)
    if RHM_UnitConverter and RHM_UnitConverter.formatSpeed then
        return RHM_UnitConverter.formatSpeed(kmh, system)
    end
    return string.format("%.1f km/h", kmh or 0)
end

---EN: Formats an area value with unit label ("ha" or "ac").
---UA: Форматує площу з підписом одиниці ("га" або "акр").
function RHM_Api.formatArea(hectares, system)
    if RHM_UnitConverter and RHM_UnitConverter.formatArea then
        return RHM_UnitConverter.formatArea(hectares, system)
    end
    return string.format("%.2f ha", hectares or 0)
end

---EN: Formats a yield value with unit label ("t/ha", "t/ac", or "bu/ac").
---UA: Форматує врожайність з підписом одиниці ("т/га", "т/акр" або "буш/акр").
function RHM_Api.formatYield(tPerHa, system, fruitType)
    if RHM_UnitConverter and RHM_UnitConverter.formatYield then
        return RHM_UnitConverter.formatYield(tPerHa, system, fruitType)
    end
    return string.format("%.2f t/ha", tPerHa or 0)
end

---EN: Formats a mass value with unit label ("t", "tn", or "bu").
---UA: Форматує масу з підписом одиниці ("т", "тон" або "буш").
function RHM_Api.formatMass(tonnes, system, fruitType, liters)
    if RHM_UnitConverter and RHM_UnitConverter.formatMass then
        return RHM_UnitConverter.formatMass(tonnes, system, fruitType, liters)
    end
    return string.format("%.1f t", tonnes or 0)
end

---EN: Formats a cutter/header width with unit label ("m" or "ft").
---UA: Форматує ширину жатки з підписом одиниці ("м" або "фут").
function RHM_Api.formatWidth(meters, system)
    if RHM_UnitConverter and RHM_UnitConverter.formatWidth then
        return RHM_UnitConverter.formatWidth(meters, system)
    end
    return string.format("%.1f m", meters or 0)
end

-- ============================================================================
-- 11. FEATURE TOGGLES & CONFIGURATION STATE
-- ============================================================================

---EN: Returns true if dynamic crop loss simulation is enabled in mod settings.
---UA: Повертає true, якщо симуляція втрат врожаю увімкнена в налаштуваннях.
---@return boolean
function RHM_Api.isCropLossEnabled()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss ~= false) or false
end

---EN: Returns true if moisture difficulty simulation is enabled.
---UA: Повертає true, якщо симуляція вологості увімкнена.
---@return boolean
function RHM_Api.isMoistureEnabled()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture ~= false) or false
end

---EN: Returns true if dynamic motor speed limit enforcement is enabled.
---UA: Повертає true, якщо динамічне обмеження швидкості увімкнено.
---@return boolean
function RHM_Api.isSpeedLimitEnabled()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableSpeedLimit ~= false) or false
end

---EN: Returns the active speed governor mode (1=Predictive PI, 2=Tier-Based, 3=Classic).
---UA: Повертає активний режим регулятора швидкості (1=Predictive PI, 2=Tier-Based, 3=Classic).
---@return number speedGovernorMode
function RHM_Api.getSpeedGovernorMode()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.speedGovernorMode) or 1
end

---EN: Returns electronics tier progression mode (1=Realistic Progression, 2=Free Telemetry).
---UA: Повертає режим прогресії датчиків по тірах (1=Реалістична прогресія, 2=Вільна телеметрія).
---@return number tierProgressionMode
function RHM_Api.getTierProgressionMode()
    local s = g_realisticHarvestManager and g_realisticHarvestManager.settings
    return (s and s.tierProgressionMode == 2) and 2 or 1
end

---EN: Returns calibration terminal style (always 2=OEM Terminal; Classic removed).
---UA: Повертає стиль терміналу калібрування (завжди 2=OEM-термінал; Classic видалено).
---@return number terminalStyle
function RHM_Api.getTerminalStyle()
    return 2
end

---EN: Returns motor power difficulty (1=Arcade, 2=Normal, 3=Realistic).
---UA: Повертає складність потужності двигуна (1=Аркада, 2=Нормальна, 3=Реалістична).
---@return number
function RHM_Api.getMotorDifficulty()
    local s = g_realisticHarvestManager and g_realisticHarvestManager.settings
    return (s and s.difficultyMotor) or 2
end

---EN: Returns crop loss penalty difficulty (1=Arcade, 2=Normal, 3=Realistic).
---UA: Повертає складність штрафу втрат врожаю (1=Аркада, 2=Нормальна, 3=Реалістична).
---@return number
function RHM_Api.getLossDifficulty()
    local s = g_realisticHarvestManager and g_realisticHarvestManager.settings
    return (s and s.difficultyLoss) or 2
end

---EN: Returns AI helper tuning mode (1=Keep Player Settings, 2=Always Auto-Tune, 3=Disabled).
---UA: Повертає режим налаштування комбайна ШІ (1=Зберігати гравця, 2=Авто, 3=Вимкнено).
---@return number
function RHM_Api.getAiHelperTuning()
    local s = g_realisticHarvestManager and g_realisticHarvestManager.settings
    return (s and s.aiHelperTuning) or 1
end

---EN: Returns trip auto-reset mode (1=Smart Field/Crop, 2=Crop Only, 3=Disabled).
---UA: Повертає режим автоскидання одометра (1=Розумне, 2=Тільки культура, 3=Вимкнено).
---@return number
function RHM_Api.getAutoResetTripMode()
    local s = g_realisticHarvestManager and g_realisticHarvestManager.settings
    return (s and s.autoResetTripMode) or 1
end

---EN: Returns true if independent header launch is enabled.
---UA: Повертає true, якщо увімкнено незалежний запуск жатки.
---@return boolean
function RHM_Api.isIndependentLaunchEnabled()
    local s = g_realisticHarvestManager and g_realisticHarvestManager.settings
    return (s and s.enableIndependentLaunch == true) or false
end

---EN: Returns combine clogging mode (1=Off, 2=Reverse Only, 3=Realistic).
---UA: Повертає режим забивання комбайна (1=Вимкнено, 2=Реверс, 3=Реалістичний).
---@return number
function RHM_Api.getCloggingMode()
    local s = g_realisticHarvestManager and g_realisticHarvestManager.settings
    return (s and s.cloggingMode) or 2
end

---EN: Returns clogging accumulation sensitivity (1=Low, 2=Standard, 3=High).
---UA: Повертає чутливість накопичення забивання (1=Низька, 2=Стандарт, 3=Висока).
---@return number
function RHM_Api.getClogSensitivity()
    local s = g_realisticHarvestManager and g_realisticHarvestManager.settings
    return (s and s.clogSensitivity) or 2
end

---EN: Returns clogging factor mode (1=Overload Only, 2=All Factors).
---UA: Повертає режим факторів забивання (1=Лише перевантаження, 2=Усі фактори).
---@return number
function RHM_Api.getClogFactors()
    local s = g_realisticHarvestManager and g_realisticHarvestManager.settings
    return (s and s.clogFactors) or 2
end

---EN: Returns true if player Auto-Trim is active on a Tier 4 combine.
---UA: Повертає true, якщо увімкнений Auto-Trim для гравця на комбайні Tier 4.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isPlayerAutoTrimEnabled(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    local spec = combine and combine.spec_rhm_Combine
    if not spec or (spec.packageLevel or 1) < 4 then return false end
    return spec.combineMemory ~= nil and spec.combineMemory.playerAutoTrim == true
end

---EN: Returns true if Active Anti-Slug protection is enabled on a Tier 4 combine.
---UA: Повертає true, якщо увімкнений захист Anti-Slug на комбайні Tier 4.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isAntiSlugEnabled(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    local spec = combine and combine.spec_rhm_Combine
    if not spec or (spec.packageLevel or 1) < 4 then return false end
    return spec.combineMemory ~= nil and spec.combineMemory.antiSlugEnabled == true
end

---EN: Toggles player Auto-Trim on a Tier 4 combine (synced via server event).
---UA: Вмикає/вимикає Auto-Trim для гравця на комбайні Tier 4 (синхронізується через сервер).
---@param vehicle table|nil
---@param enabled boolean
---@return boolean ok
function RHM_Api.setPlayerAutoTrim(vehicle, enabled)
    local combine = RHM_Api.findCombine(vehicle)
    local mem = combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.combineMemory
    if mem and mem.requestSetPlayerAutoTrim then
        return mem:requestSetPlayerAutoTrim(enabled == true) == true
    end
    return false
end

---EN: Toggles Active Anti-Slug protection on a Tier 4 combine (synced via server event).
---UA: Вмикає/вимикає захист Anti-Slug на комбайні Tier 4 (синхронізується через сервер).
---@param vehicle table|nil
---@param enabled boolean
---@return boolean ok
function RHM_Api.setAntiSlug(vehicle, enabled)
    local combine = RHM_Api.findCombine(vehicle)
    local mem = combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.combineMemory
    if mem and mem.requestSetAntiSlug then
        return mem:requestSetAntiSlug(enabled == true) == true
    end
    return false
end

---EN: Returns true if mechanical wear loss simulation is enabled.
---UA: Повертає true, якщо додаткові втрати від зносу техніки увімкнені.
---@return boolean
function RHM_Api.isWearLossEnabled()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWearLoss ~= false) or false
end

---EN: Returns true if slope loss simulation is enabled.
---UA: Повертає true, якщо симуляція втрат від нахилу рельєфу увімкнена.
---@return boolean
function RHM_Api.isSlopeLossEnabled()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableSlopeLoss ~= false) or false
end

---EN: Returns true if weed resistance on engine load is enabled.
---UA: Повертає true, якщо опір та додаткове навантаження від бур'янів увімкнені.
---@return boolean
function RHM_Api.isWeedLoadEnabled()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedLoad ~= false) or false
end

---EN: Returns true if unloading auger power draw on engine load is enabled.
---UA: Повертає true, якщо навантаження на двигун від шнека при вивантаженні увімкнено.
---@return boolean
function RHM_Api.isUnloadingLoadEnabled()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableUnloadingLoad ~= false) or false
end

---EN: Returns true if preventive target-load relief in weeds and early AI slowdown are enabled.
---UA: Повертає true, якщо увімкнено профілактичне зниження цільового навантаження у бур'янах та раннє пригальмування ШІ.
---@return boolean
function RHM_Api.isWeedSlowdownEnabled()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedSlowdown ~= false) or false
end

---EN: Returns true if in-cab interactive mouse cursor mode is currently active.
---UA: Повертає true, якщо режим інтерактивного курсора миші в кабіні активний.
---@return boolean
function RHM_Api.isMouseCursorVisible()
    return (g_realisticHarvestManager and g_realisticHarvestManager.isCursorVisible == true) or false
end

---EN: Returns unified UI color palette database
---UA: Повертає базу єдиної кольорової палітри інтерфейсу
---@return table|nil
function RHM_Api.getUIColors()
    return RHM_UIColors
end

---EN: Returns active HUD display style (1=Compact 4 cells, 2=Yield Monitor 8 cells).
---UA: Повертає активний стиль відображення HUD (1=Компактний 4 комірки, 2=Монітор врожайності 8 комірок).
---@return number
function RHM_Api.getHudStyle()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.hudStyle) or 2
end

---EN: Sets active HUD display style (1=Compact 4 cells, 2=Yield Monitor 8 cells).
---UA: Встановлює активний стиль відображення HUD (1=Компактний 4 комірки, 2=Монітор врожайності 8 комірок).
---@param style number
function RHM_Api.setHudStyle(style)
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        g_realisticHarvestManager.settings:setHudStyle(style)
    end
end

---EN: Returns active HUD layout variant (1=OEM Modern, 2=Precision Card, 3=Minimalist Clean, 4=Classic Stacked).
---UA: Повертає активний варіант розкладки HUD (1=OEM Modern, 2=Precision Card, 3=Minimalist Clean, 4=Classic Stacked).
---@return number
function RHM_Api.getHudLayout()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.hudLayout) or 1
end

---EN: Sets active HUD layout variant (1=OEM Modern, 2=Precision Card, 3=Minimalist Clean, 4=Classic Stacked).
---UA: Встановлює активний варіант розкладки HUD (1=OEM Modern, 2=Precision Card, 3=Minimalist Clean, 4=Classic Stacked).
---@param layout number
function RHM_Api.setHudLayout(layout)
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        g_realisticHarvestManager.settings:setHudLayout(layout)
    end
end

-- ============================================================================
-- 9B. CLOGGING & FEEDER STATUS
-- ============================================================================

---EN: Returns current clogging buildup percentage (0.0 to 100.0).
---UA: Повертає поточний рівень забивання комбайна (0.0 .. 100.0%).
---@param vehicle table|nil
---@return number clogLevel
function RHM_Api.getClogLevel(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.data then
        return combine.spec_rhm_Combine.data.clogLevel or 0.0
    end
    return 0.0
end

---EN: Returns clogging state code (0=Normal, 1=Slug Warning, 2=Slip Clutch, 3=Hard Blockage).
---UA: Повертає код стану забивання (0=Норма, 1=Попередження, 2=Запобіжна муфта, 3=Повне забивання).
---@param vehicle table|nil
---@return number clogState
function RHM_Api.getClogState(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.data then
        return combine.spec_rhm_Combine.data.clogState or 0
    end
    return 0
end

---EN: Returns true when combine feeder/drum is slip-clutching or blocked (clogState >= 2).
---UA: Повертає true якщо комбайн забуксував на запобіжній муфті або повністю забитий.
---@param vehicle table|nil
---@return boolean
function RHM_Api.isClogged(vehicle)
    return RHM_Api.getClogState(vehicle) >= 2
end

---EN: Returns active primary clogging cause code (0=None, 1=Overload, 2=Moisture, 3=Weeds, 4=Settings, 5=Surge).
---UA: Повертає код основної причини забивання.
---@param vehicle table|nil
---@return number clogCause
function RHM_Api.getClogCause(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.data then
        return combine.spec_rhm_Combine.data.clogCause or 0
    end
    return 0
end

---EN: Returns true if automatic speed reduction at >=65% clogging is enabled in global server settings.
---UA: Повертає true, якщо авто-зменшення швидкості при забиванні >=65% увімкнено в серверних налаштуваннях.
---@return boolean
function RHM_Api.isClogAutoSlowdownEnabled()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.clogAutoSlowdown ~= false) or false
end

-- ============================================================================
-- 9C. GRAIN QUALITY, TAILINGS & TIER 4 HARVEST STRATEGY
-- ============================================================================

---EN: Returns global grain/crop quality mode (1=Off, 2=Analytics only, 3=Full elevator pricing).
---UA: Повертає глобальний режим якості врожаю (1=Вимк, 2=Аналітика, 3=Повна).
---@return number mode
function RHM_Api.getGrainQualityMode()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.grainQualityMode) or 3
end

---EN: Returns true if grain/crop quality tracking is enabled (mode > 1).
---UA: Повертає true, якщо відстеження якості врожаю увімкнено (mode > 1).
---@return boolean
function RHM_Api.isGrainQualityEnabled()
    return RHM_Api.getGrainQualityMode() > 1
end

---EN: Returns active Tier 4 harvest strategy (1=Balanced, 2=Purity, 3=Throughput).
---UA: Повертає активну стратегію збирання Tier 4 (1=Баланс, 2=Чистота, 3=Продуктивність).
---@param vehicle table|nil
---@return number strategy
function RHM_Api.getHarvestStrategy(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    local mem = combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.combineMemory
    return (mem and mem.harvestStrategy) or 1
end

---EN: Requests setting Tier 4 harvest strategy (1=Balanced, 2=Purity, 3=Throughput).
---UA: Надсилає запит на зміну стратегії збирання Tier 4.
---@param vehicle table|nil
---@param strategy number
---@return boolean success
function RHM_Api.setHarvestStrategy(vehicle, strategy)
    local combine = RHM_Api.findCombine(vehicle)
    local mem = combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.combineMemory
    if mem and mem.requestSetHarvestStrategy then
        return mem:requestSetHarvestStrategy(strategy) == true
    end
    return false
end

---EN: Returns current tailings return elevator load (0..100%).
---UA: Повертає поточне завантаження колосового елеватора дообмолоту (0..100%).
---@param vehicle table|nil
---@return number tailingsPct
function RHM_Api.getTailingsLoad(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.data then
        return combine.spec_rhm_Combine.data.tailingsRatio or 0.0
    end
    return 0.0
end

---EN: Returns current tank/instant impurity (trash/dirt/leaves) percentage.
---UA: Повертає поточний відсоток сміття/домішок (або землі/листя).
---@param vehicle table|nil
---@return number impurityPct
function RHM_Api.getGrainImpurity(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    local spec = combine and combine.spec_rhm_Combine
    if not spec then return 0.0 end
    if spec.tankImpurityPct ~= nil and spec.tankImpurityPct > 0 then
        return spec.tankImpurityPct
    end
    return (spec.data and spec.data.impurityPct) or 0.0
end

---EN: Returns current tank/instant cracked or bruised crop percentage.
---UA: Повертає поточний відсоток битого/пошкодженого врожаю.
---@param vehicle table|nil
---@return number crackedPct
function RHM_Api.getCrackedGrain(vehicle)
    local combine = RHM_Api.findCombine(vehicle)
    local spec = combine and combine.spec_rhm_Combine
    if not spec then return 0.0 end
    if spec.tankCrackedPct ~= nil and spec.tankCrackedPct > 0 then
        return spec.tankCrackedPct
    end
    return (spec.data and spec.data.crackedPct) or 0.0
end

---EN: Returns current crop quality grade (1..4, 0=N/A) and elevator price modifier fraction.
---UA: Повертає поточний клас якості (1..4, 0=Н/Д) та коефіцієнт ціни елеватора.
---@param vehicle table|nil
---@return number grade
---@return number priceMod
function RHM_Api.getGrainGrade(vehicle)
    local qm = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
    if qm ~= nil and qm.getQualityMode ~= nil and qm:getQualityMode() <= 1 then
        return 0, 0.0
    end
    local combine = RHM_Api.findCombine(vehicle)
    local spec = combine and combine.spec_rhm_Combine
    if not spec or not spec.data or spec.data.hasQualitySupport ~= true then
        return 0, 0.0
    end
    local g = spec.data.grainGrade or 0
    if g == 1 then return 1, 0.05
    elseif g == 2 then return 2, 0.0
    elseif g == 3 then return 3, -0.08
    elseif g == 4 then return 4, -0.16
    end
    return 0, 0.0
end

---EN: Returns tracked crop quality batch for a combine or trailer/wagon compartment.
---UA: Повертає відстежувану якість партії в бункері комбайна або секції причепа/вагона.
---@param vehicle table
---@param fillUnitIndex number|nil
---@return table|nil quality `{ fillType, moisture, impurity, cracked, grade, priceModifier, machineType }`
function RHM_Api.getContainerQuality(vehicle, fillUnitIndex)
    if vehicle == nil then
        return nil
    end
    local qm = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
    if qm ~= nil and qm.getQualityMode ~= nil and qm:getQualityMode() <= 1 then
        return nil
    end
    local hasExtMoist = (RHM_MoistureAdapter ~= nil
        and RHM_MoistureAdapter.hasExternalPricingProvider ~= nil
        and RHM_MoistureAdapter.hasExternalPricingProvider())
    local isMoistOn = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)

    if vehicle.spec_rhm_Combine ~= nil then
        local spec = vehicle.spec_rhm_Combine
        if spec.data == nil or spec.data.hasQualitySupport ~= true then
            return nil
        end
        local ft = spec.lastFillType or 0
        if ft == 0 then
            return nil
        end
        local cSpec = vehicle.spec_combine
        if cSpec and cSpec.fillUnitIndex and vehicle.getFillUnitFillLevel then
            if (vehicle:getFillUnitFillLevel(cSpec.fillUnitIndex) or 0) <= 0.1 then
                return nil
            end
        end
        local rawMT = (RHM_GrainQualityManager and RHM_GrainQualityManager.resolveQualityMachineType(ft)) or spec.machineType or "grain"
        local mType = (rawMT == "grape" or rawMT == "olive") and "specialty" or rawMT
        local isRootOrSoil = (mType == "root" or spec.data.moistureMode == "soil")
        local moist = isRootOrSoil and 0.0 or ((spec.tankMoisturePct ~= nil and spec.tankMoisturePct > 0.1) and spec.tankMoisturePct or (spec.data.moisture or 0.0))
        local imp = (spec.tankImpurityPct ~= nil and spec.tankImpurityPct) or (spec.data.impurityPct or 0.0)
        local crk = (spec.tankCrackedPct ~= nil and spec.tankCrackedPct) or (spec.data.crackedPct or 0.0)
        local ftName = (g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex and ft > 0) and g_fillTypeManager:getFillTypeNameByIndex(ft) or nil
        local limit = (RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit)
            and RHM_MoistureAdapter.getCropMoistureLimit(ftName, ft, mType, false) or 14.5
        local grade, priceMod = 0, 0.0
        if RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
            grade, priceMod = RHM_CombineMemory.computeCropQualityGrade(imp, crk, moist, limit, isRootOrSoil or hasExtMoist or not isMoistOn)
        end
        return {
            fillType = ft,
            moisture = moist,
            impurity = imp,
            cracked = crk,
            grade = grade,
            priceModifier = priceMod,
            machineType = mType,
        }
    end

    if qm == nil then
        return nil
    end
    local batch = nil
    if fillUnitIndex ~= nil then
        batch = (qm.getVehicleBatchForObject ~= nil)
            and qm:getVehicleBatchForObject(vehicle, fillUnitIndex)
            or qm:getVehicleBatch(vehicle.uniqueId, fillUnitIndex)
    else
        batch = (qm.getFirstVehicleBatchForObject ~= nil)
            and qm:getFirstVehicleBatchForObject(vehicle)
            or qm:getFirstVehicleBatch(vehicle.uniqueId)
    end
    if batch == nil then
        return nil
    end
    local ft = batch.fillType or 0
    local mType = batch.machineType or "grain"
    local ftName = (g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex and ft > 0) and g_fillTypeManager:getFillTypeNameByIndex(ft) or nil
    local limit = (RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit)
        and RHM_MoistureAdapter.getCropMoistureLimit(ftName, ft, mType, false) or 14.5
    local grade, priceMod = 0, 0.0
    if RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
        grade, priceMod = RHM_CombineMemory.computeCropQualityGrade(
            batch.impurity, batch.cracked, batch.moisture, limit,
            mType == "root" or hasExtMoist or not isMoistOn
        )
    end
    return {
        fillType = ft,
        moisture = batch.moisture or 0.0,
        impurity = batch.impurity or 0.0,
        cracked = batch.cracked or 0.0,
        grade = grade,
        priceModifier = priceMod,
        machineType = mType,
    }
end

-- ============================================================================
-- 10. ACTIVE FARM & UTILITY HELPERS
-- ============================================================================

---EN: Resolves crop density in kg per liter (kg/L) through RHM_UnitConverter.
---UA: Визначає густину культури в кг на літр (кг/л) через RHM_UnitConverter.
---@param cropNameOrFillType string|number
---@return number densityKgPerL
function RHM_Api.getCropDensityKgPerLiter(cropNameOrFillType)
    if RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter then
        return RHM_UnitConverter.getCropDensityKgPerLiter(cropNameOrFillType)
    end
    return 0.75
end

---EN: Resolves crop density in metric tons per liter (t/L) through RHM_UnitConverter.
---UA: Визначає густину культури в метричних тоннах на літр (т/л) через RHM_UnitConverter.
---@param cropNameOrFillType string|number
---@return number densityTonsPerL
function RHM_Api.getCropDensityTonsPerLiter(cropNameOrFillType)
    if RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter then
        return RHM_UnitConverter.getCropDensityTonsPerLiter(cropNameOrFillType)
    end
    return 0.00075
end
